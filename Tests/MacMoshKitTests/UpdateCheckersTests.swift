import Foundation
import Security
import Testing
@testable import MacMoshKit

@Suite struct UpdateCheckersTests {
    let identifier = "identifier \"io.github.shariqh.macmosh\""

    /// `<tmp>/macmosh-test-<uuid>/MacMosh.app`, not made yet.
    func freshApp() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("MacMosh.app")
    }

    @Test func theRequirementAndFlagsAreTheDesigns() {
        #expect(CodeSignatureChecker.developerIDRequirement == "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists")
        #expect(CodeSignatureChecker.flags.rawValue == SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate).rawValue)
    }

    @Test func theTestProcessIsNotADeveloperIDBuild() {
        #expect(!CodeSignatureChecker().runningIsDeveloperID())
    }

    @Test func theShippingCheckerRefusesAnAdHocApp() async throws {
        // The branch the app uses: the running process's own designated requirement, which an ad hoc copy never meets.
        let adHocApp = try freshApp()
        try await TestApps.make(at: adHocApp, version: "1.1.0", sign: .adHoc)
        #expect(!CodeSignatureChecker().satisfiesRunningApp(adHocApp))
    }

    @Test func anUnsignedAppIsRefused() async throws {
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0")
        #expect(!CodeSignatureChecker(requirement: .text(identifier)).satisfiesRunningApp(app))
    }

    @Test func anAdHocAppIsRefusedByAnAppleAnchor() async throws {
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text("anchor apple generic and \(identifier)"))
        #expect(!checker.satisfiesRunningApp(app))
    }

    @Test func anAdHocAppPassesItsIdentifierUntilItIsChanged() async throws {
        let app = try freshApp()
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        let checker = CodeSignatureChecker(requirement: .text(identifier))
        #expect(checker.satisfiesRunningApp(app))

        let handle = try FileHandle(forWritingTo: app.appendingPathComponent("Contents/Resources/version.txt"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x0A]))
        try handle.close()
        #expect(!checker.satisfiesRunningApp(app))
    }

    @Test func aMissingAppOrARequirementThatDoesNotCompileIsRefused() async throws {
        let app = try freshApp()
        #expect(!CodeSignatureChecker(requirement: .text(identifier)).satisfiesRunningApp(app))
        try await TestApps.make(at: app, version: "1.1.0", sign: .adHoc)
        #expect(!CodeSignatureChecker(requirement: .text("not a requirement (")).satisfiesRunningApp(app))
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
