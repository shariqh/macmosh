import Foundation
import Security
import Testing
@testable import MacMoshKit

@Suite final class UpdateCheckersTests {
    let identifier = "identifier \"io.github.shariqh.macmosh\""

    /// The folders `freshApp()` made, removed when the suite's instance goes at the end of each test (a run of this
    /// suite on 15 December 2026 left none behind).
    private var folders: [URL] = []

    deinit {
        folders.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// `<tmp>/macmosh-test-<uuid>/MacMosh.app`, not made yet.
    func freshApp() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        folders.append(folder)
        return folder.appendingPathComponent("MacMosh.app")
    }

    /// What Security says of `app` with rule 3's flags and no requirement, asked on a thread of its own (issue #441).
    func validity(_ app: URL) async throws -> OSStatus {
        let status = try await runOnOwnThread { () -> OSStatus? in
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
            return SecStaticCodeCheckValidityWithErrors(code, CodeSignatureChecker.flags, nil, nil)
        }
        return try #require(status, "SecStaticCodeCreateWithPath failed")
    }

    @Test func theRequirementAndFlagsAreTheDesigns() {
        #expect(CodeSignatureChecker.developerIDRequirement == "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists")
        #expect(CodeSignatureChecker.flags.rawValue == SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSSingleThreaded).rawValue)
    }

    @Test func theTestProcessIsNotADeveloperIDBuild() async throws {
        let developerID = try await runOnOwnThread { CodeSignatureChecker().runningIsDeveloperID() }
        #expect(!developerID)
    }

    @Test func theShippingCheckerRefusesAnAdHocApp() async throws {
        // The branch the app uses: the running process's own designated requirement, which an ad hoc copy never meets.
        let adHocApp = try freshApp()
        try await TestApps.make(at: adHocApp, version: "1.1.0", sign: .adHoc)
        let satisfied = try await runOnOwnThread { CodeSignatureChecker().satisfiesRunningApp(adHocApp) }
        #expect(!satisfied)
    }

    @Test func anUnsignedAppWithTheIdentifierIsRefused() async throws {
        // The bundle names the identifier, and its executable's own signature (the copied tool's, under another
        // identifier) is taken off, so being unsigned is the one reason left to refuse it.
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0")
        let executable = app.appendingPathComponent("Contents/MacOS/MacMosh")
        let result = await ProcessRunner().run("/usr/bin/codesign", ["--remove-signature", executable.path],
                                               environment: [:], stdin: nil, timeout: .seconds(60))
        try #require(result.exitCode == 0 && !result.timedOut)
        let status = try await validity(app)
        #expect(status == OSStatus(errSecCSUnsigned))
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let satisfied = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfied)
    }

    @Test func anAdHocAppWithAnotherIdentifierIsRefused() async throws {
        // The signature itself is sound, so the identifier is the one reason left to refuse it.
        let app = try freshApp()
        try await TestApps.make(at: app, id: "io.example.macmosh", version: "1.1.0", sign: .adHoc)
        let status = try await validity(app)
        #expect(status == errSecSuccess)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let satisfied = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfied)
    }

    @Test func anAdHocAppIsRefusedByAnAppleAnchor() async throws {
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text("anchor apple generic and \(identifier)"))
        let satisfied = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfied)
    }

    @Test func anAdHocAppPassesItsIdentifierUntilItIsChanged() async throws {
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let satisfiedBefore = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(satisfiedBefore)

        let handle = try FileHandle(forWritingTo: app.appendingPathComponent("Contents/Resources/version.txt"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x0A]))
        try handle.close()
        let satisfiedAfter = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!satisfiedAfter)
    }

    @Test func aMissingAppOrARequirementThatDoesNotCompileIsRefused() async throws {
        let app = try freshApp()
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        let missingSatisfied = try await runOnOwnThread { checker.satisfiesRunningApp(app) }
        #expect(!missingSatisfied)
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let broken = CodeSignatureChecker(requirement: .text("not a requirement ("))
        let brokenSatisfied = try await runOnOwnThread { broken.satisfiesRunningApp(app) }
        #expect(!brokenSatisfied)
    }

    @Test func spctlIsAskedExactlyAndOnlyZeroAccepts() async {
        let app = URL(fileURLWithPath: "/private/tmp/Attic/.MacMosh-update-0123456789abcdef/MacMosh.app")
        let answers = [
            CommandResult(exitCode: 0, stdout: "out 0", stderr: "err 0", timedOut: false),
            CommandResult(exitCode: 3, stdout: "out 3", stderr: "err 3", timedOut: false),
            CommandResult(exitCode: 1, stdout: "out 1", stderr: "err 1", timedOut: false),
            CommandResult(exitCode: 0, stdout: "out t", stderr: "err t", timedOut: true),
        ]
        var accepted: [Bool] = []
        for answer in answers {
            let runner = FakeRunner { _ in answer }
            let result = await SpctlChecker(runner: runner).assess(app)
            accepted.append(result.accepted)
            #expect(result.exitCode == answer.exitCode)
            #expect(result.output.contains(answer.stdout) && result.output.contains(answer.stderr))
            #expect(runner.calls == [FakeRunner.Call(argv: ["/usr/sbin/spctl", "--assess", "--type", "execute", app.path],
                                                     environment: [:], stdin: nil, timeout: .seconds(60))])
        }
        #expect(accepted == [true, false, false, false])
        #expect(SpctlChecker.timeout == .seconds(60))
    }
}
