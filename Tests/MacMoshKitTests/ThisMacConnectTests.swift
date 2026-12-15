import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): `connect` opens a desk on This Mac with a plain attach through the
/// script here, whatever mode is asked for, says nothing before it, and words its end for This Mac (design part 7).
/// Nothing here starts a program: the terminal hand-over is `FakeInteractive`.
@Suite struct ThisMacConnectTests {
    private static let den = DeskName("Den")!
    private static let label = "0123456789abcdef"

    private static func ready(_ state: WorkhorseState = .ready(signIns: true)) -> CheckResult {
        .sample(state, workhorse: .thisMac, status: ThisMacStatusTests.report)
    }

    private static func runner(_ interactive: FakeInteractive) -> ConnectRunner {
        ConnectRunner(interactive: interactive, sleep: { _ in }, stateNow: { .ready(signIns: true) })
    }

    private static func noting(_ paths: Paths) -> TabNoting {
        TabNoting(store: TabRecordStore(paths: paths, probe: FakeProcessProbe(running: [777: 1_800_000_000_000_001])),
                  makeLabel: { label }, pid: 777, started: 1_800_000_000_000_001, tty: "/dev/ttys009",
                  now: { Date(timeIntervalSince1970: 1_800_000_100) })
    }

    // MARK: The plan

    /// Whatever mode and address it is given: the script here, `attach` and the desk, its folder and socket pinned
    /// and the tmux variables taken out, no retry and nothing to say first.
    @Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
    func thePlanIsAPlainAttachHere(_ mode: ConnectionMode) throws {
        let paths = try temporaryPaths()
        let script = try #require(LocalInvocation.script(paths))
        let plan = ConnectPlanner.plan(workhorse: .thisMac, desk: Self.den, mode: mode, address: "192.168.1.20",
                                       paths: paths, moshPath: "/opt/homebrew/bin/mosh",
                                       localeEnvironment: ["LANG": "C"], path: "/usr/bin:/bin")
        #expect(plan == ConnectPlan(argv: ["/bin/bash", script.path, "attach", "Den"],
                                    environment: try #require(LocalInvocation.environment(paths)),
                                    removing: LocalInvocation.removing, retryOnDrop: false, intro: ""))
    }

    @Test func aTabsOptionsGoBeforeTheDesksName() throws {
        let paths = try temporaryPaths()
        let script = try #require(LocalInvocation.script(paths))
        let plan = ConnectPlanner.plan(workhorse: .thisMac, desk: Self.den, mode: .ssh, address: "", paths: paths,
                                       moshPath: "", localeEnvironment: [:],
                                       tab: TabRequest(label: Self.label, target: .window("@3")))
        #expect(plan.argv == ["/bin/bash", script.path, "attach", "--label", Self.label, "--window", "@3", "Den"])
    }

    /// A remote Mac's plans take nothing out of the environment, as before.
    @Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
    func aRemoteMacsPlanRemovesNothing(_ mode: ConnectionMode) {
        let plan = ConnectPlanner.plan(workhorse: .sample(), desk: Self.den, mode: mode, address: "192.168.1.20",
                                       paths: .test, moshPath: "/opt/homebrew/bin/mosh", localeEnvironment: [:])
        #expect(plan.removing.isEmpty)
        #expect(!plan.intro.isEmpty)
    }

    // MARK: Connecting

    /// mosh, or Tabs inside or outside iTerm2, with no mosh on this Mac: the local attach, and no line about the mode
    /// or mosh. The tab hears only its title.
    @Test(arguments: [ConnectionMode.mosh, .tabs])
    func anyModeOpensTheLocalAttachWithNothingSaid(_ mode: ConnectionMode) async throws {
        for terminal in ["Apple_Terminal", "iTerm.app"] {
            let paths = try temporaryPaths()
            let script = try #require(LocalInvocation.script(paths))
            let interactive = FakeInteractive(); let ui = ScriptedInteraction()
            let code = await Self.runner(interactive).connect(Self.ready(), desk: Self.den, requestedMode: mode, paths: paths,
                                                              environment: ["TERM_PROGRAM": terminal], findMosh: { nil },
                                                              ui: ui)
            #expect(code == 0)
            #expect(interactive.calls == [["/bin/bash", script.path, "attach", "Den"]])
            #expect(interactive.given == [FakeInteractive.Given(environment: try #require(LocalInvocation.environment(paths)),
                                                                removing: LocalInvocation.removing)])
            #expect(ui.said == [TabTitle.escape("Den")])
            #expect(ui.waits == 0)
        }
    }

    /// Tabs mode refuses a window option on a remote Mac; This Mac has no Tabs mode, so the option goes through. The
    /// tab's record is there while it is open, as for a remote Mac, so "Go to" finds it, and gone after.
    @Test func aWindowOptionInTabsModeStillOpensHere() async throws {
        let paths = try temporaryPaths()
        let seen = Box<[TabRecord]>([])
        let interactive = FakeInteractive(onRun: { _ in seen.value = TabRecordStore(paths: paths).records() })
        let ui = ScriptedInteraction()
        let code = await Self.runner(interactive).connect(Self.ready(), desk: Self.den, requestedMode: .tabs, paths: paths,
                                                          environment: ["TERM_PROGRAM": "iTerm.app"], findMosh: { nil },
                                                          ui: ui, tab: .window("@3"), noting: Self.noting(paths))
        #expect(code == 0)
        #expect(interactive.calls.first?.suffix(6) == ["attach", "--label", Self.label, "--window", "@3", "Den"])
        #expect(ui.said == [TabTitle.escape("Den")])
        #expect(seen.value.map { [$0.workhorse, $0.desk, $0.askedWindow] } == [[ThisMac.id, "Den", "@3"]])
        #expect(TabRecordStore(paths: paths).records().isEmpty)
    }

    /// The desk server being off still lets the attach through, as for a remote Mac: the script asks the agent.
    @Test func aDeskServerThatIsOffIsLetThrough() async throws {
        let paths = try temporaryPaths()
        let script = try #require(LocalInvocation.script(paths))
        let interactive = FakeInteractive()
        let code = await Self.runner(interactive).connect(Self.ready(.notSetUp(.deskServerDown)), desk: Self.den,
                                                          requestedMode: nil, paths: paths, environment: [:],
                                                          findMosh: { nil }, ui: ScriptedInteraction())
        #expect(code == 0)
        #expect(interactive.calls == [["/bin/bash", script.path, "attach", "Den"]])
    }

    @Test func thisMacThatIsntReadyGoesNowhere() async throws {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await Self.runner(interactive).connect(Self.ready(.notSetUp(.tmuxMissing)), desk: Self.den,
                                                          requestedMode: nil, paths: try temporaryPaths(), environment: [:],
                                                          findMosh: { nil }, ui: ui)
        #expect(code == 1 && interactive.calls.isEmpty)
        #expect(ui.said.first == "This Mac · Needs tmux")
    }

    /// Without a host folder there is no script to run (`MACMOSH_SUPPORT_DIR`); nothing is handed the terminal.
    @Test func noHostFolderRunsNothing() async throws {
        let root = try temporaryFolder()
        let paths = Paths(supportDir: root.appendingPathComponent("support"), sshDir: root.appendingPathComponent("ssh"),
                          hostHome: nil)
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await Self.runner(interactive).connect(Self.ready(), desk: Self.den, requestedMode: nil, paths: paths,
                                                          environment: [:], findMosh: { nil }, ui: ui)
        #expect(code == 1 && interactive.calls.isEmpty)
        #expect(ui.said == [ThisMac.refusal])
    }

    // MARK: How it ends

    @Test func aDeskThatIsGoneSaysSoForThisMac() async throws {
        let interactive = FakeInteractive(exitCodes: [4]); let ui = ScriptedInteraction()
        let code = await Self.runner(interactive).connect(Self.ready(), desk: Self.den, requestedMode: nil,
                                                          paths: try temporaryPaths(), environment: [:],
                                                          findMosh: { nil }, ui: ui)
        #expect(code == 4)
        #expect(ui.said.last == "This Mac has no desk named Den now. If it was renamed or removed, open it again from the menu.")
        #expect(ui.waits == 1)
    }

    /// No connection was made, so there is no sentence about one, even for 255.
    @Test(arguments: [Int32(1), 255])
    func anotherEndNamesTheDesk(_ exit: Int32) async throws {
        let interactive = FakeInteractive(exitCodes: [exit]); let ui = ScriptedInteraction()
        let code = await Self.runner(interactive).connect(Self.ready(), desk: Self.den, requestedMode: nil,
                                                          paths: try temporaryPaths(), environment: [:],
                                                          findMosh: { nil }, ui: ui)
        #expect(code == exit && interactive.calls.count == 1)
        #expect(ui.said.last == "Den ended with exit code \(exit).")
    }

    // MARK: Running a plan

    /// An empty intro says nothing, not an empty line; the plan's removals reach the hand-over.
    @Test func anEmptyIntroIsNotSaid() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let plan = ConnectPlan(argv: ["/bin/bash", "macmosh-host", "attach", "Den"], environment: ["MACMOSH_SOCKET": "macmosh"],
                               removing: ["TMUX"], retryOnDrop: false, intro: "")
        _ = await Self.runner(interactive).run(plan, title: "Den", ui: ui)
        #expect(ui.said == [TabTitle.escape("Den")])
        #expect(interactive.given == [FakeInteractive.Given(environment: ["MACMOSH_SOCKET": "macmosh"], removing: ["TMUX"])])
    }
}
