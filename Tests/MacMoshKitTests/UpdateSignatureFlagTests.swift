import Foundation
import Security
import Testing
@testable import MacMoshKit

/// Rule 3's validation flags each change what is refused (#232). Each test builds a bundle, ad hoc signed only, that
/// Security accepts without one flag and refuses with it, then shows that `satisfiesRunningApp` refuses it. The
/// refusal codes are those of CSCommon.h in the macOS SDK; the bundles were shown to behave so by a run of these
/// tests on macOS 27.3 (15 December 2026). The last test judges no flag: it prints how long the check takes with and
/// without `kSecCSSingleThreaded` (#458).
@Suite struct UpdateSignatureFlagTests {
    let identifier = "identifier \"io.github.shariqh.macmosh\""

    /// A fresh folder in the system's temporary folder, which the test removes when it ends.
    func freshFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    /// Ad hoc signs `app` alone (`codesign --force --sign -`, no `--deep`, so nested code keeps its own signature).
    /// What codesign prints goes to `codesign.txt` in `folder`, never to the test's output.
    func signAdHoc(_ app: URL, in folder: URL) async throws {
        let result = await ProcessRunner().run("/usr/bin/codesign", ["--force", "--sign", "-", app.path],
                                               environment: [:], stdin: nil, timeout: .seconds(60))
        try Data((result.stdout + result.stderr).utf8).write(to: folder.appendingPathComponent("codesign.txt"))
        guard result.exitCode == 0, !result.timedOut else { throw Failure(description: "codesign exited \(result.exitCode)") }
    }

    /// What Security says of `app` with `flags` and no requirement, asked on a thread of its own (issue #441).
    func validity(_ app: URL, _ flags: UInt32) async throws -> OSStatus {
        let status = try await runOnOwnThread { () -> OSStatus? in
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
            return SecStaticCodeCheckValidityWithErrors(code, SecCSFlags(rawValue: flags), nil, nil)
        }
        return try #require(status, "SecStaticCodeCreateWithPath failed")
    }

    func appendLine(to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x0A]))
        try handle.close()
    }

    @Test func aNestedAppChangedAfterSigningIsRefusedByTheNestedCodeFlag() async throws {
        let folder = try freshFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, version: "1.1.0")
        let helper = app.appendingPathComponent("Contents/Library/LoginItems/Helper.app")
        try await TestApps.make(at: helper, id: "io.example.macmosh.helper", version: "1.1.0", sign: .adHoc)
        try await signAdHoc(app, in: folder)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let satisfiedBefore = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(satisfiedBefore)

        // The helper's own seal no longer matches its contents. The outer signature alone still holds.
        try appendLine(to: helper.appendingPathComponent("Contents/Resources/version.txt"))
        let withoutNested = CodeSignatureChecker.flags.rawValue & ~kSecCSCheckNestedCode
        let statusWithout = try await validity(app, withoutNested)
        #expect(statusWithout == errSecSuccess)
        let statusWith = try await validity(app, CodeSignatureChecker.flags.rawValue)
        #expect(statusWith == OSStatus(errSecCSBadResource))
        let satisfiedAfter = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfiedAfter)
    }

    @Test func aFileAddedAtTheBundleRootIsRefusedByTheStrictFlag() async throws {
        let folder = try freshFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let satisfiedBefore = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(satisfiedBefore)

        // A file beside `Contents`, which no seal covers.
        try Data("x".utf8).write(to: app.appendingPathComponent("extra.txt"))
        let withoutStrict = CodeSignatureChecker.flags.rawValue & ~kSecCSStrictValidate
        let statusWithout = try await validity(app, withoutStrict)
        #expect(statusWithout == errSecSuccess)
        let statusWith = try await validity(app, CodeSignatureChecker.flags.rawValue)
        #expect(statusWith == OSStatus(errSecCSUnsealedAppRoot))
        let satisfiedAfter = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfiedAfter)
    }

    /// How long rule 3's check takes with and without `kSecCSSingleThreaded` (issue #458), printed for GitHub's runners'
    /// logs and never judged: a busy Mac makes any limit flaky. What is asserted is the verdict: both accept the bundle.
    /// In Security's published source the check without the flag spreads its work over threads only when the bundle's
    /// disk reports itself as solid state; on any other disk both variants run the same way, and the printed lines do
    /// not say which way ran.
    /// The bundle holds 64 sealed resource files of 128 KiB each. The released app seals three files beside its
    /// executable (`Contents/Resources/Assets.car`, `Contents/Resources/AppIcon.icns` and `Contents/Helpers/macmosh`,
    /// per `scripts/build-app.sh`), so 64 is well above its count and gives the parallel path many files to spread over
    /// threads; the size only makes each check long enough to time.
    @Test func theTimeOfCheckingOnOneThreadIsPrinted() async throws {
        let folder = try freshFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, version: "1.1.0")
        let resources = app.appendingPathComponent("Contents/Resources")
        let block = Data((0..<(128 * 1024)).map { UInt8(truncatingIfNeeded: $0) })
        for index in 0..<64 {
            try (Data("\(index)\n".utf8) + block).write(to: resources.appendingPathComponent("sealed-\(index).bin"))
        }
        try await signAdHoc(app, in: folder)

        let with = CodeSignatureChecker.flags.rawValue | kSecCSSingleThreaded
        let without = CodeSignatureChecker.flags.rawValue & ~kSecCSSingleThreaded
        let repeats = 5
        var times: [UInt32: [Duration]] = [with: [], without: []]
        var verdicts: [UInt32: Set<OSStatus>] = [with: [], without: []]
        let clock = ContinuousClock()
        // Alternated, so a change in the Mac's load falls on both variants alike.
        for _ in 0..<repeats {
            for flags in [with, without] {
                let start = clock.now
                let status = try await validity(app, flags)
                times[flags, default: []].append(clock.now - start)
                verdicts[flags, default: []].insert(status)
            }
        }

        func summary(_ flags: UInt32) -> String {
            let sorted = (times[flags] ?? []).sorted()
            let median = sorted[sorted.count / 2], fastest = sorted[0]
            let statuses = (verdicts[flags] ?? []).sorted().map(String.init).joined(separator: ",")
            return "median \(median), fastest \(fastest) of \(repeats), status \(statuses)"
        }
        print("UpdateSignatureFlagTests.theTimeOfCheckingOnOneThreadIsPrinted: with kSecCSSingleThreaded \(summary(with)) (issue #458)")
        print("UpdateSignatureFlagTests.theTimeOfCheckingOnOneThreadIsPrinted: without kSecCSSingleThreaded \(summary(without)) (issue #458)")
        #expect(verdicts[with] == [errSecSuccess])
        #expect(verdicts[without] == [errSecSuccess])
    }
}
