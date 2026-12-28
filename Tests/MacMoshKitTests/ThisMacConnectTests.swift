import Foundation
import Testing
@testable import MacMoshKit

/// `macmosh connect` for This Mac (design part 7): the script's `attach` run directly on this Mac, whatever the
/// mode, with no mosh, no mode line and no intro. Nothing here starts a program: the terminal hand-over is
/// `FakeInteractive`, and the tab records go to a temporary folder.
@Suite struct ThisMacConnectTests {
    private static let label = "0123456789abcdef"
    private let den = DeskName("Den")!

    private func runner(_ interactive: FakeInteractive) -> ConnectRunner {
        ConnectRunner(interactive: interactive, sleep: { _ in }, stateNow: { .ready(signIns: true) })
    }

    private func noting(_ paths: Paths, label: String = Self.label) -> TabNoting {
        TabNoting(store: TabRecordStore(paths: paths, probe: FakeProcessProbe(running: [777: 1_800_000_000_000_001])),
                  makeLabel: { label }, pid: 777, started: 1_800_000_000_000_001, tty: "/dev/ttys009",
                  now: { Date(timeIntervalSince1970: 1_800_000_100) })
    }

    private func thisMac(_ state: WorkhorseState = .ready(signIns: true)) -> CheckResult {
        .sample(state, workhorse: .thisMac(user: "alex"))
    }

    // MARK: The local attach

    @Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
    func thisMacAttachesLocallyWhateverTheMode(_ mode: ConnectionMode) async throws {
        let paths = try temporaryPaths()
        let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: ["y"])
        let installs = Box(0)
        let lookedForMosh = Box(0)
        let code = await runner(interactive).connect(
            thisMac(), desk: den, requestedMode: mode, paths: paths,
            environment: ["TERM_PROGRAM": "Apple_Terminal"], findMosh: { lookedForMosh.value += 1; return nil },
            ui: ui, standardInputIsTerminal: true, installMosh: { installs.value += 1; return true })
        #expect(code == 0)
        #expect(interactive.calls == [try #require(LocalInvocation.argv(paths, ["attach", "Den"]))])
        #expect(!ui.said.contains { $0.contains("Tabs mode") || $0.contains("mosh") || $0.contains("ssh") })
        #expect(ui.asked.isEmpty)
        #expect(installs.value == 0)
        #expect(lookedForMosh.value == 0)
    }

    @Test func theTabPrintsNothingBeforeTheDesk() async throws {
        let paths = try temporaryPaths()
        let ui = ScriptedInteraction()
        let before = Box<[String]>([])
        let interactive = FakeInteractive(onRun: { _ in before.value = ui.said })
        _ = await runner(interactive).connect(thisMac(), desk: den, requestedMode: nil, paths: paths,
                                              environment: [:], findMosh: { nil }, ui: ui)
        #expect(before.value == [TabTitle.escape("Den")])
        #expect(ui.said == [TabTitle.escape("Den")])
    }

    @Test func aWindowOptionIsPassedOnLocally() async throws {
        let paths = try temporaryPaths()
        // A valid label, so the tab's record is written and the line is the one the script accepts.
        let label = "5e1f0c2a9d3b7486"
        let records = Box<[TabRecord]>([])
        let interactive = FakeInteractive(onRun: { _ in records.value = TabRecordStore(paths: paths).records() })
        _ = await runner(interactive).connect(thisMac(), desk: den, requestedMode: nil, paths: paths,
                                              environment: [:], findMosh: { nil }, ui: ScriptedInteraction(),
                                              tab: .window("@3"), noting: noting(paths, label: label))
        #expect(records.value.map(\.label) == [label])
        let words = TabRequest(label: label, target: .window("@3")).attachArguments
        #expect(words == ["--label", label, "--window", "@3"])
        #expect(interactive.calls == [try #require(LocalInvocation.argv(paths, ["attach"] + words + ["Den"]))])
        // The same words a remote Mac's mosh line passes before the desk's name.
        let remote = ConnectPlanner.plan(workhorse: .sample(id: "attic", name: "Attic"), desk: den, mode: .mosh,
                                         address: "192.168.1.20", paths: paths, moshPath: "/opt/homebrew/bin/mosh",
                                         localeEnvironment: [:], tab: TabRequest(label: label, target: .window("@3")))
        #expect(Array(remote.argv.suffix(5)) == words + ["Den"])
        #expect(Array(try #require(interactive.calls.first).suffix(5)) == words + ["Den"])
    }

    @Test func thePlanIsTheLocalLineWhateverItIsGiven() throws {
        let paths = try temporaryPaths()
        for mode in [ConnectionMode.mosh, .tabs, .ssh] {
            let p = ConnectPlanner.plan(workhorse: .thisMac(user: "alex"), desk: den, mode: mode,
                                        address: "192.168.1.20", paths: paths, moshPath: "/opt/homebrew/bin/mosh",
                                        localeEnvironment: [:])
            #expect(p == ConnectPlan(argv: try #require(LocalInvocation.argv(paths, ["attach", "Den"])),
                                     environment: [:], retryOnDrop: false, intro: ""))
        }
        // With no script folder the plan runs nothing that could connect anywhere (connect refuses first).
        let none = Paths(supportDir: paths.supportDir, sshDir: paths.sshDir, hostHome: nil)
        let p = ConnectPlanner.plan(workhorse: .thisMac(user: "alex"), desk: den, mode: .mosh, address: "",
                                    paths: none, moshPath: "", localeEnvironment: [:])
        #expect(p.argv == ["/usr/bin/false"])
    }

    // MARK: How the tab ends

    @Test func exit4NamesThisMac() async throws {
        let paths = try temporaryPaths()
        let interactive = FakeInteractive(exitCodes: [4]); let ui = ScriptedInteraction()
        let code = await runner(interactive).connect(thisMac(), desk: den, requestedMode: nil, paths: paths,
                                                     environment: [:], findMosh: { nil }, ui: ui)
        #expect(code == 4)
        #expect(ui.said.last == "This Mac has no desk named Den now. If it was renamed or removed, open it again from the menu.")
        #expect(ui.waits == 1)
        #expect(interactive.calls.count == 1)
    }

    @Test(arguments: [Int32(1), 255])
    func anotherCodeNamesTheDesk(_ code: Int32) async throws {
        let paths = try temporaryPaths()
        let interactive = FakeInteractive(exitCodes: [code]); let ui = ScriptedInteraction()
        let ended = await runner(interactive).connect(thisMac(), desk: den, requestedMode: nil, paths: paths,
                                                      environment: [:], findMosh: { nil }, ui: ui)
        #expect(ended == code)
        #expect(ui.said.last == "Den ended with exit code \(code).")
        #expect(ui.waits == 1)
        // A local attach is never tried again: no connection was made, so none dropped.
        #expect(interactive.calls.count == 1)
    }

    @Test func aRemoteTabStillSaysItsIntro() async throws {
        let paths = try temporaryPaths()
        let attic = Workhorse.sample(id: "attic", name: "Attic", mainAddress: "192.168.1.20")
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await runner(interactive).connect(.sample(.ready(signIns: true), workhorse: attic, answeredAt: "192.168.1.20"),
                                              desk: den, requestedMode: .mosh, paths: paths, environment: [:],
                                              findMosh: { "/opt/homebrew/bin/mosh" }, ui: ui)
        #expect(ui.said == ["Opening \"Den\" on Attic over mosh. If the network drops, this tab picks up by itself.",
                            TabTitle.escape("Den")])
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
    }

    @Test func thisMacsTabRecordIsNotARemoteThisMacs() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        let named = Workhorse.sample(id: "this-mac", name: "This Mac", mainAddress: "192.168.1.20")
        try store.upsert(named)
        var seen: [String] = []
        for check in [thisMac(), .sample(.ready(signIns: true), workhorse: named, answeredAt: "192.168.1.20")] {
            let records = Box<[TabRecord]>([])
            let interactive = FakeInteractive(onRun: { _ in records.value = TabRecordStore(paths: paths).records() })
            _ = await runner(interactive).connect(check, desk: den, requestedMode: .ssh, paths: paths,
                                                  environment: [:], findMosh: { nil }, ui: ScriptedInteraction(),
                                                  tab: .view, noting: noting(paths))
            seen += records.value.map(\.workhorse)
            #expect(TabRecordStore(paths: paths).records().isEmpty)
        }
        #expect(seen == ["@this-mac", "this-mac"])
    }
}
