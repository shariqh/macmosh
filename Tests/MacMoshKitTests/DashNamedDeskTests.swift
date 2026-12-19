import Foundation
import Testing
@testable import MacMoshKit

/// A desk whose name starts with a dash, made before such names were refused (issue #155): the menu's lines put
/// `--` before its name, so `macmosh` reads it as a name and not as an option, and the script's calls do the same
/// for a name that starts with `--`. Every other name gives exactly the arguments it gave before.
@Suite struct DashNamedDeskTests {
    private static let path = "/Applications/MacMosh.app/Contents/Helpers/macmosh"

    private func action(_ buttons: [ActionButton], _ key: String) -> MenuAction? {
        buttons.first { $0.key == key }?.action
    }

    // MARK: the menu's lines

    @Test(arguments: ["--old", "-x", "--"])
    func aDeskNamedWithADashGetsDoubleDashBeforeItsName(_ name: String) {
        let buttons = ButtonRules.forDesk(workhorse: "attic", desk: name, isOpen: true, canNameWindows: true)
        #expect(action(buttons, "open") == .tab(["connect", "attic", "--", name]))
        #expect(action(buttons, "window") == .run(["desk", "window", "attic", "--", name]))
        #expect(action(buttons, ButtonRules.nameWindowKey) == .tab(["desk", "name-window", "attic", "--", name]))
        #expect(action(buttons, "rename") == .tab(["desk", "rename", "attic", "--", name]))
        // After --, every word is read as a name, so --ask goes before it.
        #expect(action(buttons, "remove") == .tab(["desk", "remove", "attic", "--ask", "--", name]))
        #expect(ButtonRules.connect(workhorse: "attic", desk: name) == .tab(["connect", "attic", "--", name]))
    }

    @Test(arguments: ["web", "web-2", "a--b"])
    func anyOtherNameGivesTodaysLines(_ name: String) {
        let buttons = ButtonRules.forDesk(workhorse: "attic", desk: name, isOpen: true, canNameWindows: true)
        #expect(action(buttons, "open") == .tab(["connect", "attic", name]))
        #expect(action(buttons, "window") == .run(["desk", "window", "attic", name]))
        #expect(action(buttons, ButtonRules.nameWindowKey) == .tab(["desk", "name-window", "attic", name]))
        #expect(action(buttons, "rename") == .tab(["desk", "rename", "attic", name]))
        #expect(action(buttons, "remove") == .tab(["desk", "remove", "attic", name, "--ask"]))
    }

    /// The window still does Rename and Remove in its own forms, for the desk the line names.
    @Test(arguments: ["--old", "-x", "--", "web"])
    func theWindowStillTakesRenameAndRemoveAsItsOwnForms(_ name: String) {
        let buttons = ButtonRules.forDesk(workhorse: "attic", desk: name, isOpen: false)
        #expect(BoardAction(action(buttons, "rename")!) == .window(.rename(workhorse: "attic", desk: name)))
        #expect(BoardAction(action(buttons, "remove")!) == .window(.remove(workhorse: "attic", desk: name)))
    }

    /// A line the window can't read as its own stays the menu's.
    @Test func aRemoveWithoutAskOrWithWordsAfterTheNameStaysTheMenus() {
        for args in [["desk", "remove", "attic", "--", "--old"], ["desk", "rename", "attic", "--", "--old", "x"],
                     ["desk", "remove", "attic", "--ask", "--", "--old", "x"]] {
            #expect(BoardAction(.tab(args)) == .menu(.tab(args)), "\(args)")
        }
    }

    @Test func aWindowLineOfADashNamedDeskPutsItsOptionBeforeTheDoubleDash() throws {
        let desk = detailedDesk("--old", [detailedWindow(0, "@1", "zsh", tabs: 0), detailedWindow(1, "@2", "vim", tabs: 0)])
        let lines = try #require(windowsOf(desk))
        #expect(lines.first.action == .tabs([["connect", "attic", "--window", "@1", "--", "--old"],
                                             ["connect", "attic", "--window", "@2", "--", "--old"]]))
        #expect(lines.newWindow?.action == .tab(["connect", "attic", "--new-window", "--", "--old"]))
    }

    // MARK: reading a line back

    @Test func aTabIsNamedForTheDeskAfterTheDoubleDash() {
        #expect(MenuActionRunner.tabTitle(for: ["connect", "attic", "--", "--old"]) == "--old")
        #expect(MenuActionRunner.tabTitle(for: ["connect", "attic", "--window", "@3", "--", "--old"]) == "--old")
        #expect(MenuActionRunner.tabTitle(for: ["connect", "attic", "web", "--window", "@3"]) == "web")
    }

    @Test func aFreshTabOfADashNamedDeskIsBroughtForward() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let started: Int64 = 1_800_000_000_123_456
        let store = scratchTabRecords(running: [4242: started])
        try store.write(sampleTabRecord(label: "9f3a1c2e9f3a1c2e", workhorse: "attic", desk: "--old", askedWindow: "@3",
                                        pid: 4242, started: started, openedAt: now.addingTimeInterval(-5)))
        let tabs = RecordingTabs()
        let runner = MenuActionRunner(macmoshPath: Self.path, tabs: tabs, runner: FakeRunner { _ in FakeRunner.ok() },
                                      records: store, pause: { _ in }, now: { now })
        let outcome = await runner.outcome(of: .tab(["connect", "attic", "--window", "@3", "--", "--old"]), title: "zsh")
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(outcome.summary == "tab already open, selected")
    }

    // MARK: the script's calls

    private func remote(_ runner: FakeRunner, _ index: Int = 0) -> String? { runner.calls[index].argv.last }

    @Test func removingADeskNamedWithTwoDashesSendsDoubleDashBeforeItsName() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let hc = HostCommands(runner: runner, paths: .test)
        try await hc.removeDesk(on: .sample(), address: "workhorse", name: DeskName("--old")!, kill: false)
        try await hc.removeDesk(on: .sample(), address: "workhorse", name: DeskName("--old")!, kill: true)
        #expect(remote(runner, 0) == "~/.macmosh/macmosh-host desk-remove -- --old")
        #expect(remote(runner, 1) == "~/.macmosh/macmosh-host desk-remove --kill -- --old")
    }

    /// Every script reads a word that starts with one dash and no second one as a name, so such a name goes as it
    /// did, and a script older than 0.15.0, which refuses `--`, keeps removing it.
    @Test func aNameWithOneLeadingDashGoesToTheScriptAsItDid() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let hc = HostCommands(runner: runner, paths: .test)
        try await hc.removeDesk(on: .sample(), address: "workhorse", name: DeskName("-x")!, kill: true)
        try await hc.renameDesk(on: .sample(), address: "workhorse", from: DeskName("--old")!, to: DeskName("old")!)
        try await hc.newWindow(on: .sample(), address: "workhorse", desk: DeskName("--old")!)
        try await hc.nameWindow(on: .sample(), address: "workhorse", desk: DeskName("--old")!, window: "@3", to: .afterItsProgram)
        #expect(remote(runner, 0) == "~/.macmosh/macmosh-host desk-remove -x --kill")
        // These three read their words by place, in every version, so a name that starts with -- needs no --.
        #expect(remote(runner, 1) == "~/.macmosh/macmosh-host desk-rename --old old")
        #expect(remote(runner, 2) == "~/.macmosh/macmosh-host window-new --old")
        #expect(remote(runner, 3) == "~/.macmosh/macmosh-host window-name --old @3 --auto")
    }

    /// A script older than 0.15.0 refuses `desk-remove -- --old` with its usage line and exit code 2, as it refused
    /// `desk-remove --old` before: the same failure, in the script's own words.
    @Test func anOlderScriptRefusesADeskNamedWithTwoDashesAsBefore() async {
        let runner = FakeRunner { _ in
            CommandResult(exitCode: 2, stdout: "", stderr: "macmosh-host: unknown option --\n", timedOut: false)
        }
        var status = HostStatus.sampleReady
        status.scriptVersion = "0.14.3"
        let check = CheckResult.sample(.ready(signIns: true), status: status, answeredAt: "workhorse")
        let result = await DeskFlow(commands: HostCommands(runner: runner, paths: .test))
            .removeDesk(check, name: "--old", kill: false, ui: ScriptedInteraction())
        #expect(result == .failure("Unknown option --."))
        #expect(runner.calls.count == 1)
    }

    @Test func attachingADeskNamedWithTwoDashesSendsDoubleDashBeforeItsName() throws {
        let paths = try temporaryPaths()
        func plan(_ mode: ConnectionMode, _ name: String, tab: TabRequest? = nil) -> [String] {
            ConnectPlanner.plan(workhorse: .sample(id: "mbp", name: "MacBook Pro", user: "alex"), desk: DeskName(name)!,
                                mode: mode, address: "workhorse", paths: paths, moshPath: "/opt/homebrew/bin/mosh",
                                localeEnvironment: ["LANG": "en_GB.UTF-8"], path: "/usr/bin:/bin", tab: tab).argv
        }
        let all = "exec \"$HOME/.macmosh/macmosh-host\" attach \"$@\""
        #expect(Array(plan(.mosh, "--old").suffix(7)) == ["alex@workhorse", "--", "/bin/sh", "-c", all, "macmosh-host", "--", "--old"].suffix(7))
        let tab = TabRequest(label: "0123456789abcdef", target: .window("@3"))
        #expect(Array(plan(.mosh, "--old", tab: tab).suffix(9))
                == ["-c", all, "macmosh-host", "--label", "0123456789abcdef", "--window", "@3", "--", "--old"])
        #expect(plan(.ssh, "--old").last == "~/.macmosh/macmosh-host attach -- --old")
        // Tabs mode never carries a tab request (`ConnectRunner` refuses one, and the script refuses --cc with
        // --label), so the two are pinned apart: the options of a tab over ssh, and --cc alone.
        #expect(plan(.ssh, "--old", tab: tab).last
                == "~/.macmosh/macmosh-host attach --label 0123456789abcdef --window @3 -- --old")
        #expect(plan(.tabs, "--old").last == "~/.macmosh/macmosh-host attach --cc -- --old")
        // One leading dash: as it was, so an older script still opens it.
        #expect(plan(.ssh, "-x").last == "~/.macmosh/macmosh-host attach -x")
        #expect(Array(plan(.mosh, "-x").suffix(3)) == ["exec \"$HOME/.macmosh/macmosh-host\" attach \"$1\"", "macmosh-host", "-x"])
    }
}
