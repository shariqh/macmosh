import Foundation
import Testing
@testable import MacMoshKit

/// True when an argv's program is ssh, ssh-keyscan, ssh-copy-id, mosh or mosh-client.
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
    }

    @Test func noFlowBuildsARemoteLineForThisMac() async throws {
        let f = try SweepFixture()
        try await f.runEveryFlow()
        for argv in f.argvs { #expect(!isRemoteLine(argv), "\(argv)") }
        // Every refusal comes before any program runs, so nothing at all is recorded.
        #expect(f.argvs.isEmpty)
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
