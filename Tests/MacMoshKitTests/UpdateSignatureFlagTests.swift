import Foundation
import Security
import Testing
@testable import MacMoshKit

/// Rule 3's validation flags each change what is refused (#232). Each test builds a bundle, ad hoc signed only, that
/// Security accepts without one flag and refuses with it, then shows that `satisfiesRunningApp` refuses it. The
/// refusal codes are those of CSCommon.h in the macOS SDK; the bundles were shown to behave so by a run of these
/// tests on macOS 27.3 (15 December 2026).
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

    /// What Security says of `app` with `flags` and no requirement.
    func validity(_ app: URL, _ flags: UInt32) throws -> OSStatus {
        var code: SecStaticCode?
        try #require(SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess)
        return SecStaticCodeCheckValidityWithErrors(try #require(code), SecCSFlags(rawValue: flags), nil, nil)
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
        #expect(checker.satisfiesRunningApp(app))

        // The helper's own seal no longer matches its contents. The outer signature alone still holds.
        try appendLine(to: helper.appendingPathComponent("Contents/Resources/version.txt"))
        let withoutNested = CodeSignatureChecker.flags.rawValue & ~kSecCSCheckNestedCode
        #expect(try validity(app, withoutNested) == errSecSuccess)
        #expect(try validity(app, CodeSignatureChecker.flags.rawValue) == OSStatus(errSecCSBadResource))
        #expect(!checker.satisfiesRunningApp(app))
    }

    @Test func aFileAddedAtTheBundleRootIsRefusedByTheStrictFlag() async throws {
        let folder = try freshFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        #expect(checker.satisfiesRunningApp(app))

        // A file beside `Contents`, which no seal covers.
        try Data("x".utf8).write(to: app.appendingPathComponent("extra.txt"))
        let withoutStrict = CodeSignatureChecker.flags.rawValue & ~kSecCSStrictValidate
        #expect(try validity(app, withoutStrict) == errSecSuccess)
        #expect(try validity(app, CodeSignatureChecker.flags.rawValue) == OSStatus(errSecCSUnsealedAppRoot))
        #expect(!checker.satisfiesRunningApp(app))
    }
}
