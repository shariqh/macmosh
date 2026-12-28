import Foundation
import Testing
@testable import MacMoshKit

/// Paths under a made-up home folder. Nothing is read or written there; the tests only look at the text.
private let alex = Paths(supportDir: URL(fileURLWithPath: "/Users/alex/Library/Application Support/MacMosh"),
                         sshDir: URL(fileURLWithPath: "/Users/alex/.ssh"))

/// The same made-up folders with no script folder, as under `MACMOSH_SUPPORT_DIR`.
private let alexWithoutHostHome = Paths(supportDir: alex.supportDir, sshDir: alex.sshDir, hostHome: nil)

@Suite struct LocalInvocationTests {
    // MARK: the script's folder

    @Test func hostHomeIsBesideTheSshFolder() {
        #expect(alex.hostHome?.path == "/Users/alex/.macmosh")
    }

    @Test func aNamedSupportFolderHasNoHostHome() {
        let home = URL(fileURLWithPath: "/Users/alex")
        #expect(Paths.forHome(home, environment: [:]).hostHome?.path == "/Users/alex/.macmosh")
        #expect(Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": ""]).hostHome?.path == "/Users/alex/.macmosh")
        #expect(Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": "/tmp/x"]).hostHome == nil)
    }

    @Test func temporaryPathsKeepHostHomeInsideTheirFolder() throws {
        let p = try temporaryPaths()
        #expect(p.hostHome!.path.hasPrefix(p.sshDir.deletingLastPathComponent().path))
    }

    // MARK: the local line

    @Test func theLocalLineIsOneArgumentList() {
        #expect(LocalInvocation.argv(alex, ["desk-new", "Den"]) == [
            "/usr/bin/env", "-u", "TMUX", "-u", "TMUX_PANE", "-u", "TMUX_TMPDIR", "-u", "XDG_CONFIG_HOME",
            "-u", "MACMOSH_HOOK_DELAY", "MACMOSH_HOME=/Users/alex/.macmosh", "MACMOSH_SOCKET=macmosh",
            "/bin/bash", "/Users/alex/.macmosh/macmosh-host", "desk-new", "Den"])
    }

    @Test func theLocalLineRemovesTmuxsVariables() throws {
        let argv = try #require(LocalInvocation.argv(alex, ["status"]))
        let pairs = zip(argv, argv.dropFirst()).map { [$0, $1] }
        for name in LocalInvocation.removed {
            #expect(pairs.contains(["-u", name]), "\(name) is not removed")
        }
        #expect(!argv.contains { $0.contains("=") && $0.hasPrefix("TMUX") })
        #expect(LocalInvocation.argv(alex, ["status"], socket: "macmosh-test-1")!.contains("MACMOSH_SOCKET=macmosh-test-1"))
    }

    @Test func aDeskNameIsOneArgumentAsItStands() {
        #expect(LocalInvocation.argv(alex, ["desk-new", "Den; rm -rf ~"])?.last == "Den; rm -rf ~")
    }

    @Test func withNoHostHomeThereIsNoLocalLine() async {
        #expect(LocalInvocation.scriptFile(alexWithoutHostHome) == nil)
        #expect(LocalInvocation.argv(alexWithoutHostHome, ["status"]) == nil)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let result = await LocalInvocation.run(alexWithoutHostHome, ["status"], runner: runner,
                                               timeout: LocalInvocation.statusTimeLimit)
        #expect(result == nil)
        #expect(runner.calls.isEmpty)
    }

    @Test func aMissingScriptRunsNothing() async throws {
        let p = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let result = await LocalInvocation.run(p, ["status"], runner: runner, timeout: LocalInvocation.statusTimeLimit)
        #expect(result == nil)
        #expect(runner.calls.isEmpty)
    }

    @Test func aPresentScriptRunsOnceWithNoInput() async throws {
        let p = try temporaryPaths()
        let script = try #require(LocalInvocation.scriptFile(p))
        try FileManager.default.createDirectory(at: p.hostHome!, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: script)
        let runner = FakeRunner { _ in FakeRunner.ok("x") }
        let result = await LocalInvocation.run(p, ["desk-new", "Den"], runner: runner,
                                               timeout: LocalInvocation.deskTimeLimit)
        #expect(result == FakeRunner.ok("x"))
        #expect(runner.calls == [FakeRunner.Call(argv: LocalInvocation.argv(p, ["desk-new", "Den"])!,
                                                 environment: [:], stdin: nil, timeout: .seconds(15))])
    }

    // MARK: reading the result

    @Test(arguments: [(FakeRunner.ok("x"), ProbeOutcome.ok(stdout: "x")),
                      (FakeRunner.failed(4, stderr: "Connection refused"),
                       .remoteFailed(exitCode: 4, stderr: "Connection refused")),
                      (FakeRunner.failed(255, stderr: "ssh: connect"), .remoteFailed(exitCode: 255, stderr: "ssh: connect")),
                      (CommandResult(exitCode: 0, stdout: "", stderr: "", timedOut: true), .timedOut)])
    func theLocalProbeReadsOnlyTheExitCode(_ r: CommandResult, _ o: ProbeOutcome) {
        #expect(LocalProbe.classify(r) == o)
    }

    // MARK: what the app looks at

    @Test func tmuxIsLookedForInHomebrewsFoldersThenTheScripts() throws {
        let p = try temporaryPaths()
        #expect(LocalInvocation.tmuxFolders(p) == ["/opt/homebrew/bin", "/usr/local/bin", p.hostHome!.path + "/tools/bin"])
        #expect(LocalInvocation.tmuxFolders(alexWithoutHostHome) == [])
    }

    @Test func theTimeLimitsAreTheRemoteOnes() {
        #expect(LocalInvocation.statusTimeLimit == .seconds(15) && LocalInvocation.deskTimeLimit == .seconds(15)
                && LocalInvocation.installTimeLimit == .seconds(30))
    }
}
