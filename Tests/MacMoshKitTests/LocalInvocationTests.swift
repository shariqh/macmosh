import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): where the host script lives on this Mac, the argument
/// list and environment it runs with, and how its result is read.
@Suite struct LocalInvocationTests {
    private static let alexPaths = Paths(supportDir: URL(fileURLWithPath: "/Users/alex/Library/Application Support/MacMosh"),
                                         sshDir: URL(fileURLWithPath: "/Users/alex/.ssh"),
                                         hostHome: URL(fileURLWithPath: "/Users/alex/.macmosh"))

    /// Fresh temporary paths whose host folder holds a script file (its content is never run here).
    private func pathsWithScript() throws -> Paths {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: home.appendingPathComponent("macmosh-host"))
        return paths
    }

    // MARK: Paths.hostHome

    @Test func hostHomeSitsBesideTheSSHFolderByDefault() {
        let p = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"))
        #expect(p.hostHome?.path == "/x/.macmosh")
    }

    @Test func hostHomeCanBeGivenOrLeftOut() {
        let given = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"),
                          hostHome: URL(fileURLWithPath: "/y/host"))
        #expect(given.hostHome?.path == "/y/host")
        let none = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"),
                         hostHome: nil)
        #expect(none.hostHome == nil)
    }

    @Test func theRealHostHomeIsDotMacmoshInTheHomeFolder() {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        #expect(Paths.forHome(home, environment: [:]).hostHome?.path == "/Users/alex/.macmosh")
        #expect(Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": ""]).hostHome?.path == "/Users/alex/.macmosh")
    }

    /// Trying the command with its own support folder must never run the real script or reach the real socket.
    @Test func aNamedSupportFolderMeansNoHostHome() {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        #expect(Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": "/tmp/macmosh-try"]).hostHome == nil)
    }

    @Test func testPathsKeepTheHostHomeInsideTheirOwnFolder() throws {
        let real = Paths.forHome(FileManager.default.homeDirectoryForCurrentUser, environment: [:]).hostHome?.path
        for paths in [try temporaryPaths(), try temporaryPaths(withSpaceInPath: true), Paths.test,
                      try temporaryPathsWithoutKey()] {
            let home = try #require(paths.hostHome)
            let root = paths.supportDir.deletingLastPathComponent().path
            #expect(home.path.hasPrefix(root + "/"))
            #expect(home.path != real)
        }
    }

    // MARK: LocalInvocation

    @Test func theArgumentListRunsTheScriptWithBashAndNoShellString() {
        let argv = LocalInvocation.argv(Self.alexPaths, ["desk-new", "it's a \"Den\" $HOME"])
        #expect(argv == ["/bin/bash", "/Users/alex/.macmosh/macmosh-host", "desk-new", "it's a \"Den\" $HOME"])
    }

    @Test func noHostHomeMeansNoArgumentListAndNoEnvironment() {
        let paths = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"),
                          hostHome: nil)
        #expect(LocalInvocation.argv(paths, ["status"]) == nil)
        #expect(LocalInvocation.environment(paths) == nil)
    }

    @Test func theEnvironmentPinsTheHostFolderAndTheSocket() {
        #expect(LocalInvocation.environment(Self.alexPaths)
                == ["MACMOSH_HOME": "/Users/alex/.macmosh", "MACMOSH_SOCKET": "macmosh"])
        #expect(LocalInvocation.environment(Self.alexPaths, socket: "macmosh-test-ab12cd34")
                == ["MACMOSH_HOME": "/Users/alex/.macmosh", "MACMOSH_SOCKET": "macmosh-test-ab12cd34"])
    }

    @Test func theRemovedVariablesAreTmuxsAndTheHookDelay() {
        #expect(LocalInvocation.removing == ["TMUX", "TMUX_PANE", "TMUX_TMPDIR", "XDG_CONFIG_HOME", "MACMOSH_HOOK_DELAY"])
    }

    @Test func theTimeLimitsMatchTheRemoteCalls() {
        #expect(LocalInvocation.statusTimeLimit == .seconds(15))
        #expect(LocalInvocation.deskTimeLimit == .seconds(15))
        #expect(LocalInvocation.agentTimeLimit == .seconds(30))
    }

    @Test func aRunPassesTheListTheEnvironmentAndNoStandardInput() async throws {
        let paths = try pathsWithScript()
        let runner = FakeRunner { _ in FakeRunner.ok("report\n") }
        let outcome = await LocalInvocation.run(paths, ["status"], runner: runner, timeout: .seconds(15))
        #expect(outcome == .ok(stdout: "report\n"))
        let home = try #require(paths.hostHome).path
        #expect(runner.calls == [FakeRunner.Call(argv: ["/bin/bash", home + "/macmosh-host", "status"],
                                                 environment: ["MACMOSH_HOME": home, "MACMOSH_SOCKET": "macmosh"],
                                                 removing: LocalInvocation.removing,
                                                 stdin: nil, timeout: .seconds(15))])
    }

    @Test func aRunGivesTheSocketItIsTold() async throws {
        let paths = try pathsWithScript()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        _ = await LocalInvocation.run(paths, ["status"], runner: runner, timeout: .seconds(15), socket: "macmosh-test-ab12cd34")
        #expect(runner.calls.map { $0.environment["MACMOSH_SOCKET"] } == ["macmosh-test-ab12cd34"])
    }

    @Test func aMissingScriptRunsNothing() async throws {
        let paths = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await LocalInvocation.run(paths, ["status"], runner: runner, timeout: .seconds(15))
        #expect(outcome == .scriptMissing)
        #expect(runner.calls.isEmpty)
    }

    @Test func noHostHomeRunsNothing() async {
        let paths = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"),
                          hostHome: nil)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await LocalInvocation.run(paths, ["status"], runner: runner, timeout: .seconds(15))
        #expect(outcome == .scriptMissing)
        #expect(runner.calls.isEmpty)
    }

    @Test func aRunsResultIsReadByTheLocalProbe() async throws {
        let paths = try pathsWithScript()
        let runner = FakeRunner { _ in FakeRunner.failed(4, stderr: "no desk\n") }
        let outcome = await LocalInvocation.run(paths, ["desk-remove", "Den"], runner: runner, timeout: .seconds(15))
        #expect(outcome == .scriptFailed(exitCode: 4, stderr: "no desk\n"))
    }

    // MARK: LocalProbe

    @Test func exitZeroIsOkWithTheOutput() {
        #expect(LocalProbe.classify(FakeRunner.ok("report\n")) == .ok(stdout: "report\n"))
    }

    @Test func aTimedOutRunIsTimedOut() {
        let r = CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true)
        #expect(LocalProbe.classify(r) == .timedOut)
        let zero = CommandResult(exitCode: 0, stdout: "report\n", stderr: "", timedOut: true)
        #expect(LocalProbe.classify(zero) == .timedOut)
    }

    @Test(arguments: [Int32(1), 3, 4, 9, 126, 127, 255])
    func anyOtherExitCodeIsTheScriptFailingWithItsOwnMessage(_ code: Int32) {
        let r = FakeRunner.failed(code, stderr: "the script's own words\n")
        #expect(LocalProbe.classify(r) == .scriptFailed(exitCode: code, stderr: "the script's own words\n"))
    }

    /// ssh's error text means nothing here: no ssh ran.
    @Test func sshsWordsInStandardErrorAreNotRead() {
        for words in ["Connection refused", "Host key verification failed", "Permission denied (publickey)",
                      "Could not resolve hostname", "Operation timed out"] {
            #expect(LocalProbe.classify(FakeRunner.failed(255, stderr: words + "\n"))
                    == .scriptFailed(exitCode: 255, stderr: words + "\n"))
            #expect(LocalProbe.classify(CommandResult(exitCode: 0, stdout: "x", stderr: words, timedOut: false))
                    == .ok(stdout: "x"))
        }
    }
}
