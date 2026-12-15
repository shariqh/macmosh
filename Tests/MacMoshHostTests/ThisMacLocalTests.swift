import Foundation
import Testing
@testable import MacMoshKit

extension HostScriptTests {
/// Desks on the Mac you sit at (issue #136, design "How it is tested"): the app's own local command lines, from
/// `LocalInvocation` and `ConnectPlanner`, run through the app's own `ProcessRunner` against the real script and real
/// tmux. They run on the harness's throwaway socket, passed as `socket:`, and in its temporary home, with its
/// stand-in `launchctl` and `stat` first on `PATH`; never the person's own tmux server or `~/.macmosh`.
///
/// The harness's `launchctl` exits 1, so the script's `mm_require_server` cannot have the login agent start the desk
/// server. Each test starts it first with the script's own `start`, which the app never does in real use.
@Suite struct ThisMacLocalTests {
    /// The app's real runner, with the harness's `HOME` and `PATH` put on top of what it is given. It runs nothing
    /// unless the socket it is given is one of the harness's throwaway ones.
    struct HarnessRunner: CommandRunner {
        let home: String
        let path: String

        init(_ h: HostHarness) {
            home = h.home.path
            path = h.stubFolder.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        }

        func run(_ executable: String, _ arguments: [String], environment: [String: String],
                 stdin: Data?, timeout: Duration) async -> CommandResult {
            await run(executable, arguments, environment: environment, removing: [], stdin: stdin, timeout: timeout)
        }

        func run(_ executable: String, _ arguments: [String], environment: [String: String],
                 removing: Set<String>, stdin: Data?, timeout: Duration) async -> CommandResult {
            guard environment["MACMOSH_SOCKET"]?.hasPrefix("macmosh-test-") == true else {
                return CommandResult(exitCode: 99, stdout: "", stderr: "not a test socket", timedOut: false)
            }
            var env = environment
            env["HOME"] = home
            env["PATH"] = path
            return await ProcessRunner().run(executable, arguments, environment: env, removing: removing,
                                             stdin: stdin, timeout: timeout)
        }
    }

    /// Paths whose host folder is the harness's `<home>/.macmosh`, where `installScriptInHome` puts the script and
    /// where the harness's own `start` keeps the desk list.
    private func paths(_ h: HostHarness) -> Paths {
        Paths(supportDir: h.home.appendingPathComponent("support"), sshDir: h.home.appendingPathComponent("ssh"),
              hostHome: h.home.appendingPathComponent(".macmosh"))
    }

    private func runHere(_ h: HostHarness, _ arguments: [String]) async -> LocalOutcome {
        await LocalInvocation.run(paths(h), arguments, runner: HarnessRunner(h), timeout: LocalInvocation.deskTimeLimit,
                                  socket: h.socket)
    }

    /// The report from `status`, run the app's way; nil (and a recorded issue) when it did not exit 0 or did not parse.
    private func status(_ h: HostHarness) async -> HostStatus? {
        let outcome = await LocalInvocation.run(paths(h), ["status"], runner: HarnessRunner(h),
                                                timeout: LocalInvocation.statusTimeLimit, socket: h.socket)
        guard case .ok(let text) = outcome else {
            Issue.record("status ended \(outcome)")
            return nil
        }
        do { return try HostStatus.parse(text) } catch {
            Issue.record("status did not parse: \(error)\n\(text)")
            return nil
        }
    }

    @Test func theLocalCommandLineIsTheScriptInTheHostFolder() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let script = h.home.appendingPathComponent(".macmosh/macmosh-host").path
        #expect(LocalInvocation.argv(paths(h), ["status"]) == ["/bin/bash", script, "status"])
        #expect(LocalInvocation.environment(paths(h), socket: h.socket)
                == ["MACMOSH_HOME": h.home.appendingPathComponent(".macmosh").path, "MACMOSH_SOCKET": h.socket])
    }

    /// Nothing runs before the script is there.
    @Test func noScriptRunsNothing() async throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(await runHere(h, ["status"]) == .scriptMissing)
    }

    /// status, desk-new, the desk list in the report, and desk-remove, each the app's way, on real tmux.
    @Test func statusAndADesksLifeRunHere() async throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.installScriptInHome()
        #expect(h.run(["start"]).exitCode == 0)

        let before = try #require(await status(h))
        #expect(before.serverUp && before.consoleUser == "tester")
        #expect(before.scriptVersion == h.scriptVersion)
        #expect(before.desks.isEmpty && before.definitions.isEmpty)
        #expect(LocalStateResolver.resolve(.ok(stdout: ""), status: .success(before), tmuxFound: true).isReady)

        let den = DeskName("Den")!
        let made = await runHere(h, HostCommands.newDeskArguments(name: den, folder: h.home.path, reopen: true,
                                                                   keep: false, permanent: false, command: nil))
        #expect(made == .ok(stdout: ""), "desk-new ended \(made)")
        #expect(h.sessionNames() == ["Den"])
        let listed = try #require(await status(h))
        #expect(listed.desks.map(\.name.value) == ["Den"])
        #expect(listed.definitions.map(\.name.value) == ["Den"])

        let removed = await runHere(h, ["desk-remove", "Den", "--kill"])
        #expect(removed == .ok(stdout: ""), "desk-remove ended \(removed)")
        let after = try #require(await status(h))
        #expect(after.desks.isEmpty && after.definitions.isEmpty)
        #expect(h.sessionNames().isEmpty)
    }

    /// The script's own exit codes come back as they are: 4 for a desk that isn't there.
    @Test func noSuchDeskIsExitFour() async throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.installScriptInHome()
        #expect(h.run(["start"]).exitCode == 0)
        guard case .scriptFailed(let code, let stderr) = await runHere(h, ["desk-remove", "Loft"]) else {
            Issue.record("desk-remove of a desk that isn't there did not fail")
            return
        }
        #expect(code == 4, "stderr: \(stderr)")
    }

    /// The connect plan's own line, with `--dry-run` after `attach` so no terminal is needed: the script finds the
    /// desk and would attach to it.
    @Test func theConnectPlansAttachFindsTheDesk() async throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.installScriptInHome()
        #expect(h.run(["start"]).exitCode == 0)
        let den = DeskName("Den")!
        _ = await runHere(h, HostCommands.newDeskArguments(name: den, folder: h.home.path, reopen: true, keep: false,
                                                           permanent: false, command: nil))
        let plan = ConnectPlanner.plan(workhorse: .thisMac, desk: den, mode: .mosh, address: "", paths: paths(h),
                                       moshPath: "", localeEnvironment: [:])
        #expect(Array(plan.argv.suffix(2)) == ["attach", "Den"])
        let script = Array(plan.argv.dropFirst().prefix(1))
        var env = plan.environment
        env["MACMOSH_SOCKET"] = h.socket
        let dry = await HarnessRunner(h).run(plan.argv[0], script + ["attach", "--dry-run", "Den"], environment: env,
                                             removing: plan.removing, stdin: nil, timeout: .seconds(15))
        #expect(dry.exitCode == 0 && dry.stdout == "ok\n", "attach --dry-run: \(dry)")
    }
}
}

private extension WorkhorseState {
    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}
