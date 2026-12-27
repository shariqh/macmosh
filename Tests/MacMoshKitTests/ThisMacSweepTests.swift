import Foundation
import Testing
@testable import MacMoshKit

/// True when an argv's program, by the last part of its path, starts with "ssh" or "mosh": ssh, ssh-keyscan,
/// ssh-copy-id, mosh and mosh-client among them.
func isRemoteLine(_ argv: [String]) -> Bool {
    let tool = (argv.first.map { ($0 as NSString).lastPathComponent }) ?? ""
    return tool.hasPrefix("ssh") || tool.hasPrefix("mosh")
}

/// Every flow that only a remote Mac has, over stand-ins that record what would run. The check is the real
/// `StatusChecker` over the same `FakeRunner`, so a flow that got as far as checking would record an ssh line.
/// The store holds one remote Mac, Attic, and the key and its .pub file are there, so no flow stops at the key.
private struct SweepFixture {
    let paths: Paths
    let store: WorkhorseStore
    let runner: FakeRunner
    let interactive: FakeInteractive
    let ui: RecoveryInteraction
    let checker: StatusChecker

    init(hostHome: Bool = true) throws {
        let t = try temporaryPaths()
        paths = hostHome ? t : Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: nil)
        try writePublicKey(blob: sampleKeyBlob, in: paths)
        store = WorkhorseStore(paths: paths)
        try store.upsert(.sample(id: "attic", name: "Attic"))
        runner = FakeRunner { _ in FakeRunner.ok() }
        let ui = RecoveryInteraction(answers: ["yes", "remove", "restart", "yes"])
        self.ui = ui
        interactive = FakeInteractive(onRun: { argv in ui.noteRun(argv) })
        checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine))
    }

    var keys: KeyManager { KeyManager(paths: paths, runner: runner) }

    var removal: Removal {
        Removal(store: store, paths: paths, runner: runner, keys: keys, checker: checker)
    }

    var power: PowerFlow {
        PowerFlow(checker: checker, store: store, paths: paths, interactive: interactive, keys: keys)
    }

    var recovery: Recovery {
        Recovery(checker: checker, paths: paths, interactive: interactive, sleep: { _ in })
    }

    var checklist: Checklist {
        Checklist(runner: runner, paths: paths, store: store, checker: checker, keys: keys,
                  hints: FixedHints(.allFine), network: FakeNetwork([:]),
                  local: fakeLocalMac(programs: ["/opt/homebrew/bin/brew", "/opt/homebrew/bin/mosh"]))
    }

    var pairing: Pairing {
        Pairing(store: store, paths: paths, runner: runner, interactive: interactive, keys: keys)
    }

    var installer: HostInstaller { HostInstaller(runner: runner, paths: paths) }

    var connectRunner: ConnectRunner {
        ConnectRunner(interactive: interactive, sleep: { _ in }, stateNow: { .ready(signIns: true) })
    }

    /// Notes tabs in this fixture's own support folder, as a process that is running.
    var noting: TabNoting {
        TabNoting(store: TabRecordStore(paths: paths, probe: FakeProcessProbe(running: [777: 1_800_000_000_000_001])),
                  makeLabel: { "0123456789abcdef" }, pid: 777, started: 1_800_000_000_000_001, tty: "/dev/ttys009",
                  now: { Date(timeIntervalSince1970: 1_800_000_100) })
    }

    /// Every program line recorded: the runner's calls, then the terminal hand-overs.
    var argvs: [[String]] { runner.calls.map(\.argv) + interactive.calls }

    /// The saved list as it is on disk.
    var savedList: Data? { try? Data(contentsOf: paths.workhorsesFile) }

    /// Runs every flow of the table on This Mac and checks each refusal. Throws only when the store does.
    func runEveryFlow() async throws {
        let m = Workhorse.thisMac(user: "alex")
        let before = savedList
        for forgetOnly in [false, true] {
            await #expect(throws: ThisMacError.notOnThisMac) {
                try await removal.remove(m, forgetOnly: forgetOnly, ui: ui)
            }
        }
        #expect(await power.power(m, setting: .awake, ui: ui) == 1)
        #expect(await recovery.unlock(m, ui: ui) == 1)
        #expect(await recovery.restart(m, full: false, ui: ui) == 1)
        #expect(await recovery.restart(m, full: true, ui: ui) == 1)
        #expect(await recovery.screen(m, runner: runner, ui: ui) == 1)
        #expect(Recovery.screenSharingURL(for: .sample(.ready(signIns: true), workhorse: m,
                                                       answeredAt: "192.168.1.20")) == nil)
        #expect(await checklist.run(for: m) == [])
        #expect(await checklist.applyAutomaticFixes(for: m, progress: { _ in }) == [])
        #expect(await checklist.restartDeskServer(for: m, ui: ui) == false)
        #expect(await checklist.installHomebrew(for: m, interactive: interactive, ui: ui) == 1)
        await #expect(throws: ThisMacError.notOnThisMac) { try await installer.install(on: m, address: "") }
        #expect(await installer.replaceScript(on: m, address: "") == .failed(exitCode: 1))
        await #expect(throws: ThisMacError.notOnThisMac) {
            _ = try await pairing.pair(Workhorse.thisMacID, confirmedFingerprint: nil, ui: ui)
        }
        for name in ["This Mac", " this mac "] {
            await #expect(throws: ThisMacError.reservedName) {
                _ = try await pairing.add(target: "alex@192.168.1.20", name: name)
            }
        }
        #expect(savedList == before)
    }
}

@Suite struct ThisMacSweepTests {
    @Test func removeRefusesBeforeAnything() async throws {
        for forgetOnly in [false, true] {
            let f = try RemovalFixture(answers: ["remove"])
            let before = try Data(contentsOf: f.paths.workhorsesFile)
            await #expect(throws: ThisMacError.notOnThisMac) {
                try await f.removal.remove(.thisMac(user: "alex"), forgetOnly: forgetOnly, ui: f.ui)
            }
            #expect(f.runner.calls.isEmpty)
            #expect(f.checker.checks == 0)
            #expect(f.ui.events.isEmpty)
            #expect(try Data(contentsOf: f.paths.workhorsesFile) == before)
        }
    }

    @Test func powerUnlockRestartAndScreenFinishWithTheRefusal() async throws {
        let m = Workhorse.thisMac(user: "alex")
        let p = try PowerFixture(answers: ["yes"])
        #expect(await p.flow.power(m, setting: .awake, ui: p.ui) == 1)
        #expect(p.ui.said == ["MacMosh doesn't do that on This Mac."])
        #expect(p.ui.waits == 1)
        #expect(p.checker.checks == 0)
        #expect(p.interactive.calls.isEmpty)

        let runner = FakeRunner { _ in FakeRunner.ok() }
        let flows: [@Sendable (Recovery, RecoveryInteraction) async -> Int32] = [
            { r, ui in await r.unlock(m, ui: ui) },
            { r, ui in await r.restart(m, full: false, ui: ui) },
            { r, ui in await r.restart(m, full: true, ui: ui) },
            { r, ui in await r.screen(m, runner: runner, ui: ui) },
        ]
        for flow in flows {
            let f = RecoveryFixture(state: .ready(signIns: true), answers: ["restart"])
            #expect(await flow(f.recovery, f.ui) == 1)
            #expect(f.ui.said == [ThisMac.refusal])
            #expect(f.ui.waits == 1)
            #expect(f.checker.checks == 0)
            #expect(f.interactive.calls.isEmpty)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func screenSharingHasNoAddressForThisMac() {
        #expect(Recovery.screenSharingURL(for: .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"))) == nil)
        // Not even with an address that answered: This Mac never gets a vnc:// address.
        #expect(Recovery.screenSharingURL(for: .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"),
                                                       answeredAt: "192.168.1.20")) == nil)
    }

    @Test func theChecklistDoesNothingForThisMac() async {
        let f = ChecklistFixture(report: .everythingWrong)
        let m = Workhorse.thisMac(user: "alex")
        let ui = RecoveryInteraction(answers: ["restart", "yes"])
        let interactive = FakeInteractive()
        #expect(await f.checklist.run(for: m) == [])
        #expect(await f.checklist.applyAutomaticFixes(for: m, progress: { _ in }) == [])
        #expect(await f.checklist.restartDeskServer(for: m, ui: ui) == false)
        #expect(await f.checklist.installHomebrew(for: m, interactive: interactive, ui: ui) == 1)
        #expect(f.runner.calls.isEmpty)
        #expect(interactive.calls.isEmpty)
        #expect(ui.asked.isEmpty)
    }

    @Test func theRemoteInstallerRefusesThisMac() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let installer = HostInstaller(runner: runner, paths: .test)
        await #expect(throws: ThisMacError.notOnThisMac) {
            try await installer.install(on: .thisMac(user: "alex"), address: "")
        }
        #expect(await installer.replaceScript(on: .thisMac(user: "alex"), address: "") == .failed(exitCode: 1))
        #expect(runner.calls.isEmpty)
    }

    @Test func pairingRefusesTheNameThisMac() async throws {
        let f = try PairingFixture(answers: ["yes"])
        for name in ["This Mac", " this mac "] {
            await #expect(throws: ThisMacError.reservedName) {
                _ = try await f.pairing.add(target: "alex@192.168.1.20", name: name)
            }
        }
        await #expect(throws: ThisMacError.notOnThisMac) {
            _ = try await f.pairing.pair("@this-mac", confirmedFingerprint: nil, ui: f.ui)
        }
        #expect(f.runner.calls.isEmpty)
        #expect(f.interactive.calls.isEmpty)
        #expect(try f.store.load().isEmpty)

        let reserved = Pairing.explain(ThisMacError.reservedName, target: "alex@192.168.1.20")
        #expect(reserved == "\"This Mac\" is the name of the Mac you sit at. Choose another name.")
        #expect(reserved == ThisMac.reservedNameRefusal)
        let notHere = Pairing.explain(ThisMacError.notOnThisMac, target: "@this-mac")
        #expect(notHere == "MacMosh doesn't do that on This Mac.")
        #expect(!reserved.contains("Pairing stopped:") && !notHere.contains("Pairing stopped:"))
    }

    @Test func theComputerNameThisMacIsNotTakenAsAName() async throws {
        // A remote Mac whose ComputerName is "This Mac" keeps the name it was given from its address.
        let f = try PairingFixture(answers: ["yes"], probe: FakeRunner.ok("This Mac\n"))
        let w = try await f.pairing.pair("alex@192.168.1.20", confirmedFingerprint: nil, ui: f.ui)
        #expect(w.name == "192.168.1.20")
        #expect(w.paired)
    }

    @Test func theStoreMessageNamesEachRefusal() {
        #expect(StatusFormat.storeMessage(ThisMacError.reservedName) == ThisMac.reservedNameRefusal)
        #expect(StatusFormat.storeMessage(ThisMacError.notOnThisMac) == ThisMac.refusal)
    }

    @Test func aRemoteMacCantBeRenamedThisMac() throws {
        for value in ["This Mac", "this mac", "  THIS MAC  "] {
            var w = Workhorse.sample(id: "attic", name: "Attic")
            #expect(throws: SettingError.badValue(
                key: "name", message: "\"This Mac\" is the name of the Mac you sit at. Choose another name.")) {
                try WorkhorseSetting.apply(key: "name", value: value, to: &w)
            }
            #expect(w.name == "Attic")
        }
        // A name that only holds the words is still allowed.
        var w = Workhorse.sample(id: "attic", name: "Attic")
        try WorkhorseSetting.apply(key: "name", value: "This Mac mini", to: &w)
        #expect(w.name == "This Mac mini")
    }

    @Test func aRemoteMacAlreadyNamedThisMacKeepsItsName() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.upsert(.sample(id: "this-mac", name: "This Mac"))
        let list = try store.load()
        #expect(list.map(\.id) == ["this-mac"])
        #expect(list.map(\.name) == ["This Mac"])
    }

    @Test func everyLocalPathRefusesWithNoHostHome() async throws {
        let f = try SweepFixture(hostHome: false)
        #expect(f.paths.hostHome == nil)
        try await f.runEveryFlow()
        #expect(f.argvs.isEmpty)

        // connect refuses at once: no attach, and no tab record written.
        let ui = ScriptedInteraction()
        let code = await f.connectRunner.connect(
            .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex")), desk: DeskName("Den")!,
            requestedMode: .mosh, paths: f.paths, environment: [:], findMosh: { "/opt/homebrew/bin/mosh" }, ui: ui,
            tab: .view, noting: f.noting)
        #expect(code == 1)
        #expect(ui.said == [ThisMac.refusal])
        #expect(ui.waits == 1)
        #expect(f.argvs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: f.paths.tabsDir.path))
    }

    @Test func connectBuildsNoRemoteLineForThisMac() async throws {
        let f = try SweepFixture()
        for mode in [ConnectionMode?.none, .mosh, .tabs, .ssh] {
            for tab in [TabTarget?.none, .window("@3"), .newWindow, .view] {
                for code in [Int32(0), 4, 255] {
                    let interactive = FakeInteractive(exitCodes: [code])
                    _ = await ConnectRunner(interactive: interactive, sleep: { _ in }, checkNow: { await f.checker.check(.thisMac(user: "alex")) })
                        .connect(.sample(.ready(signIns: true), workhorse: .thisMac(user: "alex")), desk: DeskName("Den")!,
                                 requestedMode: mode, paths: f.paths, environment: [:],
                                 findMosh: { "/opt/homebrew/bin/mosh" }, ui: ScriptedInteraction(answers: ["y"]),
                                 tab: tab, noting: f.noting, standardInputIsTerminal: true, installMosh: { true })
                    #expect(interactive.calls.count == 1)
                    for argv in interactive.calls + f.runner.calls.map(\.argv) {
                        #expect(!isRemoteLine(argv), "\(argv)")
                        #expect(argv.first == "/usr/bin/env", "\(argv)")
                    }
                }
            }
        }
        #expect(f.runner.calls.isEmpty)
    }

    @Test func noFlowBuildsARemoteLineForThisMac() async throws {
        let f = try SweepFixture()
        try await f.runEveryFlow()
        for argv in f.argvs { #expect(!isRemoteLine(argv), "\(argv)") }
        // Every refusal comes before any program runs, so nothing at all is recorded.
        #expect(f.argvs.isEmpty)
    }

    // MARK: status (Task 4)

    /// Key-less paths with the script written in `hostHome`, and a checker whose look finds the script on disk and
    /// never looks for a real tmux.
    private func thisMacChecker(_ runner: FakeRunner) throws -> (Paths, StatusChecker) {
        let paths = try temporaryPathsWithoutKey()
        let script = try #require(LocalInvocation.scriptFile(paths))
        try FileManager.default.createDirectory(at: try #require(paths.hostHome), withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: script)
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in nil })
        let checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine),
                                    now: { Date(timeIntervalSince1970: 1_800_000_000) }, look: look)
        return (paths, checker)
    }

    @Test func thisMacIsOneLocalRunWithNoKeyCheck() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok((try? fixture("status/full.txt")) ?? "") }
        let (paths, checker) = try thisMacChecker(runner)
        #expect(!FileManager.default.fileExists(atPath: paths.defaultIdentity.path))
        let m = Workhorse.thisMac(user: "alex")
        let r = await checker.check(m)
        #expect(runner.calls.count == 1)
        let call = try #require(runner.calls.first)
        #expect(!isRemoteLine(call.argv), "\(call.argv)")
        #expect(call.argv == LocalInvocation.argv(paths, ["status"]))
        #expect(call.timeout == .seconds(15) && call.stdin == nil && call.environment == [:])
        #expect(r.state == .ready(signIns: true))
        #expect(r.status != nil)
        #expect(r.answeredAt == nil && r.homeReachable == nil)
        #expect(r.probes == ProbeSet())
        // The report's home address, local name and system are not copied into the record.
        #expect(r.workhorse == m)
        #expect(r.workhorse.homeAddress == nil && r.workhorse.lastSeen == nil)
    }

    @Test func thisMacsCheckKeepsTheHeaderVersion() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok("macmosh-host\t2\t0.18.0\nend\n") }
        let (_, checker) = try thisMacChecker(runner)
        let r = await checker.check(.thisMac(user: "alex"))
        #expect(r.state == .notSetUp(.newerScript))
        #expect(r.reportedScriptVersion == "0.18.0")
        #expect(r.status == nil)
    }

    @Test func withNoScriptThisMacsCheckRunsNothing() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let paths = try temporaryPaths()
        for (tmux, state) in [(nil, WorkhorseState.notSetUp(.tmuxMissing)),
                              ("/opt/homebrew/bin/tmux", .notSetUp(.hostScriptMissing))] {
            let look = LocalLook(scriptExists: { _ in false }, tmuxPath: { _ in tmux })
            let r = await StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine), look: look)
                .check(.thisMac(user: "alex"))
            #expect(r.state == state)
        }
        #expect(runner.calls.isEmpty)
    }

    /// This Mac's look runs on a thread of its own, never one of Swift's shared threads: the real `tmuxPath` searches
    /// every `PATH` folder and more (`awaitOnOwnThread`).
    @Test func thisMacsLookRunsOnAThreadOfItsOwn() async throws {
        let threads = Box<[String?]>([])
        let look = LocalLook(scriptExists: { _ in threads.value.append(Thread.current.name); return false },
                             tmuxPath: { _ in threads.value.append(Thread.current.name); return nil })
        let r = await StatusChecker(runner: FakeRunner { _ in FakeRunner.ok() }, paths: try temporaryPaths(),
                                    hints: FixedHints(.allFine), look: look).check(.thisMac(user: "alex"))
        #expect(r.state == .notSetUp(.tmuxMissing))
        #expect(threads.value == ["MacMoshKit.awaitOnOwnThread", "MacMoshKit.awaitOnOwnThread"])
    }

    @Test func theWordsForTheNewProblems() {
        #expect(StatusFormat.headline(.sample(.notSetUp(.tmuxMissing), workhorse: .thisMac(user: "alex")))
                == "This Mac · Needs tmux")
        #expect(StatusFormat.title(.notSetUp(.newerScript)) == "Needs a newer MacMosh")
        #expect(StatusFormat.reasonName(.notSetUp(.tmuxMissing)) == "tmuxMissing")
        #expect(StatusFormat.reasonName(.notSetUp(.newerScript)) == "newerScript")
    }

    @Test func thisMacHasNoRunHint() {
        let m = Workhorse.thisMac(user: "alex")
        for problem in [SetupProblem.hostScriptMissing, .hostScriptOutdated, .deskServerDown, .unreadableReport,
                        .tmuxMissing, .newerScript] {
            #expect(StatusFormat.hint(.sample(.notSetUp(problem), workhorse: m)) == nil, "\(problem)")
        }
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        for problem in [SetupProblem.hostScriptMissing, .hostScriptOutdated, .deskServerDown] {
            #expect(StatusFormat.hint(.sample(.notSetUp(problem), workhorse: attic))
                    == "Run: macmosh prepare attic --fix")
        }
        #expect(StatusFormat.hint(.sample(.notSetUp(.unreadableReport), workhorse: attic))
                == "It answered, but its status report was incomplete. MacMosh will try again. If this stays, run: macmosh prepare attic --fix")
        for problem in [SetupProblem.tmuxMissing, .newerScript] {
            #expect(StatusFormat.hint(.sample(.notSetUp(problem), workhorse: attic)) == nil)
        }
    }

    @Test func neitherNewProblemCanUninstall() {
        #expect(Removal.canUninstall(.notSetUp(.tmuxMissing)) == false)
        #expect(Removal.canUninstall(.notSetUp(.newerScript)) == false)
    }

    // MARK: desk commands (Task 5)

    /// Listing the desks (the status check), and new, new window, remove, rename, name-window and folders, all on This
    /// Mac. The key is there, so only This Mac's own branch keeps ssh from running.
    @Test func noDeskCommandBuildsARemoteLine() async throws {
        let paths = try temporaryPaths()
        #expect(KeyManager(paths: paths, runner: FakeRunner { _ in FakeRunner.ok() }).identityState(for: .sample()) == .usable)
        try FileManager.default.createDirectory(at: try #require(paths.hostHome), withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: try #require(LocalInvocation.scriptFile(paths)))
        let full = try fixture("status/full.txt")
        let runner = FakeRunner { argv in argv.last == "status" ? FakeRunner.ok(full) : FakeRunner.ok("alpha\n") }
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in nil })
        var m = Workhorse.thisMac(user: "alex")
        m.projectsFolder = "/Users/alex/Projects"
        let den = DeskName("Den")!
        let commands = HostCommands(runner: runner, paths: paths)
        let r = await StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine), look: look).check(m)
        #expect(r.state == .ready(signIns: true))
        try await commands.newDesk(on: m, address: "", name: den, folder: "/Users/alex/Projects/Den", reopen: true,
                                   keep: false, permanent: false, command: nil)
        try await commands.newWindow(on: m, address: "", desk: den)
        try await commands.removeDesk(on: m, address: "", name: den, kill: true)
        try await commands.renameDesk(on: m, address: "", from: den, to: DeskName("Loft")!)
        try await commands.nameWindow(on: m, address: "", desk: den, window: "@3", to: .afterItsProgram)
        #expect(try await commands.folders(on: m, address: "") == ["alpha"])
        #expect(runner.calls.count == 7)
        for call in runner.calls {
            #expect(!isRemoteLine(call.argv), "\(call.argv)")
            #expect(call.argv.first == "/usr/bin/env" && call.stdin == nil, "\(call.argv)")
        }
    }

    // MARK: the installer (Task 7a)

    /// The first install, the agent, and an update over an older script: the key is there, so only the local line
    /// keeps ssh from running.
    @Test func installAndUpdateBuildNoRemoteLine() async throws {
        let paths = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in nil })
        let installer = LocalInstaller(paths: paths, runner: runner, look: look, token: { "0123456789abcdef" })
        try installer.firstInstall()
        #expect(await installer.installAgent())
        try Data("#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n".utf8)
            .write(to: try #require(LocalInvocation.scriptFile(paths)))
        #expect(await installer.update() == .ok)
        #expect(runner.calls.count == 1)
        for call in runner.calls {
            #expect(!isRemoteLine(call.argv), "\(call.argv)")
            #expect(call.argv.first == "/usr/bin/env" && call.stdin == nil, "\(call.argv)")
        }
    }

    // MARK: the refresher's rounds (Task 7b)

    /// Three rounds with This Mac listed, through the copier `MenuRefresher.standard()` uses: the first install and
    /// the agent (which fails), the agent again, then the tracker's update over an older script. The key is there,
    /// so only This Mac's own branches keep ssh from running.
    @MainActor @Test func aRoundWithThisMacBuildsNoRemoteLine() async throws {
        let paths = try temporaryPaths()
        let agentRuns = Box(0)
        let runner = FakeRunner { argv in
            guard argv.last == "install-agent" else { return FakeRunner.ok() }
            agentRuns.value += 1
            return agentRuns.value == 1 ? FakeRunner.failed(1) : FakeRunner.ok()
        }
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in "/opt/homebrew/bin/tmux" })
        let local = LocalInstaller(paths: paths, runner: runner, look: look, token: { "0123456789abcdef" })
        let remote = HostInstaller(runner: runner, paths: paths)
        func found(agent: Bool, version: String) -> [Gathered] {
            var s = HostStatus()
            s.agentInstalled = agent
            s.serverUp = true
            s.consoleUser = "alex"
            return [.checked(.sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"), status: s,
                                     reportedScriptVersion: version))]
        }
        let rounds = Box([found(agent: false, version: HostScript.version), found(agent: false, version: HostScript.version),
                          found(agent: true, version: "0.1.0")])
        let r = MenuRefresher(load: { [.thisMac(user: "alex")] },
                              gather: { _ in
                                  let all = rounds.value
                                  rounds.value = Array(all.dropFirst())
                                  return all.first ?? []
                              },
                              save: { _ in }, log: { _ in }, pause: { _ in },
                              copyScript: MenuRefresher.scriptCopier(remote: remote, local: local),
                              thisMacSetup: local)
        let script = try #require(LocalInvocation.scriptFile(paths))
        await r.refresh()   // the first install, then the agent, which fails
        await r.thisMacSetupEnded()
        #expect(FileManager.default.contents(atPath: script.path) == Data(HostScript.source.utf8))
        await r.refresh()   // the agent again
        await r.thisMacSetupEnded()
        try Data("#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n".utf8).write(to: script)
        await r.refresh()   // the report reads 0.1.0: the tracker orders This Mac's copy
        await r.copiesEnded()
        await r.thisMacSetupEnded()
        #expect(FileManager.default.contents(atPath: script.path) == Data(HostScript.source.utf8))
        #expect(agentRuns.value == 2)
        #expect(runner.calls.count == 2)
        for call in runner.calls {
            #expect(!isRemoteLine(call.argv), "\(call.argv)")
            #expect(call.argv.first == "/usr/bin/env" && call.stdin == nil, "\(call.argv)")
        }
        #expect(r.scripts.failed.isEmpty)
    }

    @Test func theRemoteLineTestKnowsEachRemoteProgram() {
        for tool in ["ssh", "/usr/bin/ssh", "ssh-keyscan", "ssh-copy-id", "mosh", "/opt/homebrew/bin/mosh-client"] {
            #expect(isRemoteLine([tool, "x"]))
        }
        for tool in ["/usr/bin/env", "/bin/bash", "/usr/bin/open", ""] {
            #expect(!isRemoteLine([tool]))
        }
        #expect(!isRemoteLine([]))
    }
}
