import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): every flow that must never run on This Mac refuses it before it builds
/// a command, and nothing run for This Mac starts ssh or mosh (design part 8, "the sweep test").
@Suite struct ThisMacSweepTests {
    /// Stand-ins that would let each flow go all the way to ssh: a usable key, a public key, a check that says
    /// Ready at 192.168.1.20 with a report, and a runner that answers every call with that report.
    struct Sweep {
        let paths: Paths
        let store: WorkhorseStore
        let runner: FakeRunner
        let interactive: FakeInteractive
        let checker: ScriptedChecker
        let ui: ScriptedInteraction

        init(answers: [String] = []) throws {
            paths = try temporaryPaths()
            try writePublicKey(blob: sampleKeyBlob, in: paths)
            store = WorkhorseStore(paths: paths)
            let report = HostStatus.recoveryReady(desks: ["Den"]).reportText
            runner = FakeRunner { _ in FakeRunner.ok(report) }
            interactive = FakeInteractive()
            checker = ScriptedChecker([ScriptedCheck(.ready(signIns: true), status: .recoveryReady(desks: ["Den"]),
                                                     answeredAt: "192.168.1.20")])
            ui = ScriptedInteraction(answers: answers)
        }

        var keys: KeyManager { KeyManager(paths: paths, runner: runner) }
        var removal: Removal { Removal(store: store, paths: paths, runner: runner, keys: keys, checker: checker) }
        var power: PowerFlow { PowerFlow(checker: checker, store: store, paths: paths, interactive: interactive, keys: keys) }
        var pairing: Pairing { Pairing(store: store, paths: paths, runner: runner, interactive: interactive, keys: keys) }
        var recovery: Recovery { Recovery(checker: checker, paths: paths, interactive: interactive, sleep: { _ in }) }
        var installer: HostInstaller { HostInstaller(runner: runner, paths: paths, token: { "ab12cd34" }) }
        var statusChecker: StatusChecker { StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine)) }
        var checklist: Checklist {
            Checklist(runner: runner, paths: paths, store: store,
                      checker: StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine)),
                      keys: keys, hints: FixedHints(.allFine),
                      local: fakeLocalMac(programs: ["/opt/homebrew/bin/brew", "/opt/homebrew/bin/mosh"]))
        }

        /// Every argument list handed to a runner, either kind, oldest first.
        var argvs: [[String]] { runner.calls.map(\.argv) + interactive.calls }

        /// Refused before anything ran: no command, no terminal hand-over and no check.
        func expectNothingRan(sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(argvs.isEmpty, "ran: \(argvs)", sourceLocation: sourceLocation)
            #expect(checker.checks == 0, sourceLocation: sourceLocation)
        }
    }

    /// ssh, ssh-copy-id, ssh-keyscan, mosh: by the program's own name, wherever it was found.
    static func startsSSHOrMosh(_ argv: [String]) -> Bool {
        let program = URL(fileURLWithPath: argv.first ?? "").lastPathComponent
        return program.hasPrefix("ssh") || program.hasPrefix("mosh")
    }

    // MARK: The refusals, one by one

    @Test func removeThrowsTheRefusal() async throws {
        for forgetOnly in [false, true] {
            let s = try Sweep(answers: ["remove"])
            await #expect(throws: ThisMacError.notOnThisMac) {
                try await s.removal.remove(.thisMac, forgetOnly: forgetOnly, skipQuestion: true, ui: s.ui)
            }
            s.expectNothingRan()
        }
    }

    @Test func powerFinishesWithTheRefusal() async throws {
        for setting in PowerSetting.allCases {
            let s = try Sweep(answers: ["yes"])
            let code = await s.power.power(.thisMac, setting: setting, ui: s.ui)
            #expect(code == 1)
            #expect(s.ui.said == [ThisMac.refusal])
            s.expectNothingRan()
        }
    }

    @Test func addAndPairThrowTheRefusal() async throws {
        let s = try Sweep(answers: ["yes"])
        await #expect(throws: ThisMacError.notOnThisMac) {
            _ = try await s.pairing.add(target: ThisMac.id, name: nil)
        }
        await #expect(throws: ThisMacError.notOnThisMac) {
            _ = try await s.pairing.pair(ThisMac.id, confirmedFingerprint: nil, ui: s.ui)
        }
        s.expectNothingRan()
        #expect(try s.store.load().isEmpty)
    }

    /// `macmosh pair @this-mac` and `macmosh add @this-mac` print `Pairing.explain`'s words: the refusal alone,
    /// not a line that asks to run the refused command again.
    @Test func pairAndAddExplainTheRefusal() {
        #expect(Pairing.explain(ThisMacError.notOnThisMac, target: ThisMac.id) == ThisMac.refusal)
    }

    @Test func unlockRestartAndScreenFinishWithTheRefusal() async throws {
        let unlock = try Sweep()
        #expect(await unlock.recovery.unlock(.thisMac, ui: unlock.ui) == 1)
        #expect(unlock.ui.said == [ThisMac.refusal])
        unlock.expectNothingRan()

        for full in [false, true] {
            let restart = try Sweep(answers: ["restart"])
            #expect(await restart.recovery.restart(.thisMac, full: full, ui: restart.ui) == 1)
            #expect(restart.ui.said == [ThisMac.refusal])
            restart.expectNothingRan()
        }

        let screen = try Sweep()
        #expect(await screen.recovery.screen(.thisMac, runner: screen.runner, ui: screen.ui) == 1)
        #expect(screen.ui.said == [ThisMac.refusal])
        screen.expectNothingRan()
    }

    @Test func thereIsNoScreenSharingAddress() {
        let r = CheckResult(workhorse: .thisMac, state: .ready(signIns: true), status: .recoveryReady(), probes: ProbeSet(),
                            answeredAt: "192.168.1.20", homeReachable: nil, checkedAt: Date())
        #expect(Recovery.screenSharingURL(for: r) == nil)
    }

    @Test func theChecklistHasNothingForThisMac() async throws {
        let s = try Sweep()
        #expect(await s.checklist.run(for: .thisMac).isEmpty)
        let progress = ProgressLines()
        #expect(await s.checklist.applyAutomaticFixes(for: .thisMac, progress: { progress.add($0) }).isEmpty)
        #expect(progress.all.isEmpty)
        s.expectNothingRan()
    }

    @Test func theChecklistNeverRestartsThisMacsDeskServer() async throws {
        let s = try Sweep(answers: ["restart"])
        #expect(await s.checklist.restartDeskServer(for: .thisMac, ui: s.ui) == false)
        s.expectNothingRan()
    }

    @Test func theChecklistNeverInstallsHomebrewOnThisMac() async throws {
        let s = try Sweep(answers: ["yes"])
        #expect(await s.checklist.installHomebrew(for: .thisMac, interactive: s.interactive, ui: s.ui) == 1)
        #expect(s.ui.said == [ThisMac.refusal])
        s.expectNothingRan()
    }

    @Test func theRemoteInstallerRefusesThisMac() async throws {
        let s = try Sweep()
        await #expect(throws: ThisMacError.notOnThisMac) {
            try await s.installer.install(on: .thisMac, address: "")
        }
        #expect(await s.installer.replaceScript(on: .thisMac, address: "") == .failed(exitCode: 1))
        s.expectNothingRan()
    }

    // MARK: The sweep

    /// Everything above, run one after another on one set of stand-ins, with a status check and every desk command
    /// while the script is there: no argument list starts ssh or mosh.
    @Test func nothingForThisMacStartsSSHOrMosh() async throws {
        let s = try Sweep(answers: Array(repeating: "yes", count: 4) + ["remove", "restart", "restart"])
        let home = try #require(s.paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: home.appendingPathComponent("macmosh-host"))
        _ = await s.statusChecker.check(.thisMac)
        #expect(s.runner.calls.map { $0.argv.first } == ["/bin/bash"])
        let commands = HostCommands(runner: s.runner, paths: s.paths)
        let den = DeskName("Den")!
        var withProjects = Workhorse.thisMac
        withProjects.projectsFolder = "~/Projects"
        try? await commands.newDesk(on: .thisMac, address: "", name: den, folder: "/a", reopen: true, keep: false,
                                    permanent: false, command: nil, clone: "git@example.com:alex/den.git")
        try? await commands.removeDesk(on: .thisMac, address: "", name: den, kill: true)
        try? await commands.renameDesk(on: .thisMac, address: "", from: den, to: DeskName("Loft")!)
        try? await commands.newWindow(on: .thisMac, address: "", desk: den)
        try? await commands.nameWindow(on: .thisMac, address: "", desk: den, window: "@3", to: .afterItsProgram)
        _ = try? await commands.folders(on: withProjects, address: "")
        #expect(s.runner.calls.count == 7, "every desk command ran: \(s.runner.calls.map(\.argv))")
        let connect = ConnectRunner(interactive: s.interactive, sleep: { _ in }, stateNow: { .ready(signIns: true) })
        let ready = CheckResult(workhorse: .thisMac, state: .ready(signIns: true), status: .recoveryReady(desks: ["Den"]),
                                probes: ProbeSet(), answeredAt: nil, homeReachable: nil, checkedAt: Date())
        for mode in [ConnectionMode.mosh, .tabs, .ssh] {
            _ = await connect.connect(ready, desk: den, requestedMode: mode, paths: s.paths,
                                      environment: ["TERM_PROGRAM": "iTerm.app"], findMosh: { "/opt/homebrew/bin/mosh" }, ui: s.ui)
        }
        #expect(s.interactive.calls.count == 3, "every connect ran: \(s.interactive.calls)")
        _ = try? await s.removal.remove(.thisMac, forgetOnly: false, skipQuestion: true, ui: s.ui)
        for setting in PowerSetting.allCases { _ = await s.power.power(.thisMac, setting: setting, ui: s.ui) }
        _ = try? await s.pairing.add(target: ThisMac.id, name: nil)
        _ = try? await s.pairing.pair(ThisMac.id, confirmedFingerprint: nil, ui: s.ui)
        _ = await s.recovery.unlock(.thisMac, ui: s.ui)
        _ = await s.recovery.restart(.thisMac, full: false, ui: s.ui)
        _ = await s.recovery.screen(.thisMac, runner: s.runner, ui: s.ui)
        _ = await s.checklist.run(for: .thisMac)
        _ = await s.checklist.applyAutomaticFixes(for: .thisMac, progress: { _ in })
        _ = await s.checklist.restartDeskServer(for: .thisMac, ui: s.ui)
        _ = await s.checklist.installHomebrew(for: .thisMac, interactive: s.interactive, ui: s.ui)
        _ = try? await s.installer.install(on: .thisMac, address: "")
        _ = await s.installer.replaceScript(on: .thisMac, address: "")
        let local = LocalInstaller(runner: s.runner, paths: s.paths, findTool: { _ in "/opt/homebrew/bin/tmux" })
        var agentMissing = HostStatus.recoveryReady()
        agentMissing.agentInstalled = false
        _ = await local.ensure(last: .sample(.notSetUp(.deskServerDown), workhorse: .thisMac, status: agentMissing))
        _ = await local.update()

        let remote = s.argvs.filter(Self.startsSSHOrMosh)
        #expect(remote.isEmpty, "ssh or mosh for This Mac: \(remote)")
    }

    /// The sweep's own check catches each program it is about, wherever it was found.
    @Test func theSweepRecognisesSSHAndMosh() {
        for argv in [["ssh", "-o", "BatchMode=yes"], ["/usr/bin/ssh"], ["ssh-copy-id", "-i", "k.pub"],
                     ["ssh-keyscan", "192.168.1.20"], ["mosh", "alex@192.168.1.20"], ["/opt/homebrew/bin/mosh"]] {
            #expect(Self.startsSSHOrMosh(argv))
        }
        for argv in [["/bin/bash", "/tmp/host/macmosh-host", "status"], ["/usr/bin/open", "vnc://192.168.1.20"], []] {
            #expect(!Self.startsSSHOrMosh(argv))
        }
    }
}
