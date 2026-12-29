import AppKit
import Foundation
import Testing
@testable import MacMoshKit

/// Collects the lines a refresher wrote to its log.
private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

@MainActor @Suite struct MenuLogTests {
    private static let path = "/Applications/MacMosh.app/Contents/Helpers/macmosh"

    private func actions(tabs: RecordingTabs = RecordingTabs(),
                         fake: FakeRunner = FakeRunner { _ in FakeRunner.ok() },
                         path: String = MenuLogTests.path) -> MenuActionRunner {
        MenuActionRunner(macmoshPath: path, tabs: tabs, runner: fake, records: scratchTabRecords())
    }

    // MARK: the lines

    /// Look step 7 (issue 200): a state line shows its Mac's page; the log names the action, never the Mac.
    @Test func aPageIsLoggedWithoutItsMac() {
        #expect(MenuLog.asked(.showPage(workhorse: "spare"), from: .line) == "menu action: page (line)")
        #expect(MenuLog.asked(.showPage(workhorse: "spare"), from: .row) == "menu action: page (row)")
        #expect(MenuLog.finished(.showPage(workhorse: "spare"), summary: "nothing to run")
                == "menu action done: page: nothing to run")
        #expect(MenuAction.showPage(workhorse: "spare").words == ["spare"] && MenuAction.refresh.shownPage == nil)
        #expect(MenuAction.showPage(workhorse: "spare").shownPage == "spare")
    }

    @Test func theStartLineHasTheVersion() {
        #expect(MenuLog.started(version: "0.1.0") == "MacMosh 0.1.0 started")
    }

    @Test func theRefreshLineHasTheSymbolAndTheCounts() {
        #expect(MenuLog.refreshed(MenuModel.build([]), workhorses: 0)
                == "menu refreshed: symbol=plus.circle workhorses=0 lines=2")
    }

    /// The main window's line (main window design, section 7.3). CI reads it, and checks that it is not
    /// there at launch.
    @Test func theWindowOpenedLineIsFixedWords() {
        #expect(MenuLog.windowOpened == "window opened")
    }

    /// Step 4: one line when a window action ends, the kind and ok or failed, never a desk or a command.
    @Test func theWindowActionLinesAreFixedWords() {
        #expect(MenuLog.windowAction(.newDesk, ok: true) == "window action: newDesk ok")
        #expect(MenuLog.windowAction(.rename, ok: false) == "window action: rename failed")
        #expect(MenuLog.windowAction(.remove, ok: true) == "window action: remove ok")
        #expect(MenuLog.windowAction(.startAgain, ok: true) == "window action: startAgain ok")
        #expect(MenuLog.windowAction(.startAgain, ok: false) == "window action: startAgain failed")
        #expect(MenuLog.windowAction(.forget, ok: true) == "window action: forget ok")
    }

    /// Issue 157: one line per change saved or refused on the Settings page, never the setting or its value.
    @Test func theSettingLinesAreFixedWords() {
        #expect(MenuLog.windowSetting(ok: true) == "window action: setting ok")
        #expect(MenuLog.windowSetting(ok: false) == "window action: setting failed")
    }

    /// The quit line, and the line for the menu-bar icon removed.
    @Test func theQuitLinesAreFixedWords() {
        #expect(MenuLog.iconRemoved == "menu-bar icon removed")
        #expect(MenuLog.quitting == "app quitting")
    }

    @Test func theRegularAppsLinesAreFixedWords() {
        #expect(MenuLog.appHidden == "app hidden")
        #expect(MenuLog.appReopened == "app reopened")
        #expect(AppPolicy.allCases.map(MenuLog.activationPolicy) == ["activation policy: regular", "activation policy: accessory",
                                                                     "activation policy: prohibited", "activation policy: unknown"])
    }

    /// Issue #241: the lines for the app becoming active, giving that up, hiding and showing, and the one `showMacMosh`
    /// writes. None is read by the picture run as the menu's summary, Command-Q's line or the window's.
    @Test func theAppStateLinesAreFixedWords() {
        #expect(MenuLog.appBecameActive == "app state: active")
        #expect(MenuLog.appResignedActive == "app state: not active")
        #expect(MenuLog.appDidHide == "app state: hidden")
        #expect(MenuLog.appDidUnhide == "app state: shown")
        #expect(MenuLog.showing(hidden: true, active: false) == "show MacMosh: hidden=true active=false")
        #expect(MenuLog.showing(hidden: false, active: true) == "show MacMosh: hidden=false active=true")
        // Issue #265: the window not found to order in front, and the debug sample that leaves out the request.
        #expect(MenuLog.showNoWindow == "show MacMosh: no window to order front")
        #expect(MenuLog.showNoActivate == "show MacMosh: no activation request (sample)")
        let all = [MenuLog.appBecameActive, MenuLog.appResignedActive, MenuLog.appDidHide, MenuLog.appDidUnhide,
                   MenuLog.showing(hidden: true, active: false), MenuLog.showing(hidden: false, active: true),
                   MenuLog.showNoWindow, MenuLog.showNoActivate]
        for line in all {
            #expect(!line.contains("main menu: "))
            #expect(!line.contains("app hidden"))
            #expect(!line.contains("window opened"))
        }
    }

    /// Issue #241: the lines for Open at login and for a start at login. Fixed words only: no name, path or address.
    @Test func theLoginLinesAreFixedWords() {
        #expect(MenuLog.startedAtLogin == "started at login")
        #expect([MenuLog.loginItem(on: true, ok: true), MenuLog.loginItem(on: false, ok: true), MenuLog.loginItem(on: true, ok: false),
                 MenuLog.loginItem(on: false, ok: false)] == ["login item: on ok", "login item: off ok", "login item: failed", "login item: failed"])
        #expect(MenuLog.loginItemStatus(.requiresApproval) == "login item status: requiresApproval")
        let all = [MenuLog.startedAtLogin, MenuLog.loginItem(on: true, ok: true), MenuLog.loginItem(on: false, ok: true),
                   MenuLog.loginItem(on: true, ok: false)] + LoginItemStatus.allCases.map(MenuLog.loginItemStatus)
        for line in all {
            #expect(!line.contains("main menu: "))
            #expect(!line.contains("app hidden"))
            #expect(!line.contains("window opened"))
        }
    }

    /// Issue #325: one line each time the login check runs. A start at login writes today's `started at login` line;
    /// the other answers write `login check: ` lines with four-character codes only, which never hold `started at login`
    /// (CI counts that text: .github/workflows/ci.yml and scripts/ci/drive-window.sh).
    @Test func theLoginCheckLinesAreFixedWords() {
        let aevt: UInt32 = 0x6165_7674, oapp: UInt32 = 0x6F61_7070, prdt: UInt32 = 0x7072_6474
        #expect(MenuLog.loginCheck(.atLogin(.parameter)) == "started at login")
        #expect(MenuLog.loginCheck(.atLogin(.propertyData)) == "started at login")
        #expect(MenuLog.loginCheck(.noEvent) == "login check: no event")
        #expect(MenuLog.loginCheck(.notAtLogin(eventClass: aevt, eventID: oapp, keys: []))
                == "login check: not at login (event aevt/oapp, keys none)")
        #expect(MenuLog.loginCheck(.notAtLogin(eventClass: aevt, eventID: oapp, keys: [prdt]))
                == "login check: not at login (event aevt/oapp, keys prdt)")
        #expect(MenuLog.loginCheck(.notAtLogin(eventClass: aevt, eventID: oapp, keys: [0x2D2D_2D2D, prdt]))
                == "login check: not at login (event aevt/oapp, keys ----,prdt)")
        // A code with a byte that is not printable ASCII is written as hexadecimal digits.
        #expect(MenuLog.loginCheck(.notAtLogin(eventClass: 0, eventID: 0x6F61_70FF, keys: [0x0A6C_6774]))
                == "login check: not at login (event 0x00000000/0x6f6170ff, keys 0x0a6c6774)")
        let new = [MenuLog.loginCheck(.noEvent),
                   MenuLog.loginCheck(.notAtLogin(eventClass: aevt, eventID: oapp, keys: [])),
                   MenuLog.loginCheck(.notAtLogin(eventClass: aevt, eventID: oapp, keys: [prdt, 0x6C67_6974])),
                   MenuLog.loginCheck(.notAtLogin(eventClass: 0, eventID: 0xFFFF_FFFF, keys: [0x2020_2020]))]
        for line in new {
            #expect(line.hasPrefix("login check: "))
            #expect(!line.contains("started at login"))
            #expect(!line.contains("main menu: "))
            #expect(!line.contains("app hidden"))
            #expect(!line.contains("window opened"))
            #expect(!line.contains("login item"))
        }
    }

    /// Issue #107: a change held back while the menu is open with a submenu, and when it was shown.
    @Test func theHeldChangeLinesAreFixedWords() {
        #expect(MenuLog.held(.open) == "menu held a change: open with a submenu")
        #expect(MenuLog.held(.closing) == "menu held a change: closing with a submenu")
        #expect(MenuLog.heldShown(.closed) == "menu showed the held change: closed")
        #expect(MenuLog.heldShown(.opened) == "menu showed the held change: opened")
    }

    @Test func theTrackingLineNamesTheMenuInOneOfFourFixedWords() {
        #expect(MenuLog.tracking(.mainMenu) == "menu tracking: object=mainMenu")
        #expect(MenuLog.tracking(.statusMenu) == "menu tracking: object=statusMenu")
        #expect(MenuLog.tracking(.popUp) == "menu tracking: object=popUp")
        #expect(MenuLog.tracking(.other) == "menu tracking: object=other")
        #expect(MenuTrackingObject.allCases.map(\.rawValue) == ["mainMenu", "statusMenu", "popUp", "other"])
    }

    /// Gate A3 (issue #241): the line is not read as the menu's summary, which starts `main menu: `.
    @Test func theHidLineNamesTheHiddenMenus() {
        #expect(MenuLog.mainMenuHid(["View", "Help"]) == "main menu hid: View, Help")
        #expect(!MenuLog.mainMenuHid(["View", "Help"]).hasPrefix("main menu: "))
    }

    @Test func onlyTheMainMenuItselfCountsAsTheMainMenu() {
        let main = NSMenu(title: "Main")
        let sameTitle = NSMenu(title: "Main")
        #expect(MenuTrackingObject.of(main, mainMenu: main) == .mainMenu)
        #expect(MenuTrackingObject.of(sameTitle, mainMenu: main) == .other)
        #expect(MenuTrackingObject.of(NSMenu(title: "Other"), mainMenu: nil) == .other)
        #expect(MenuTrackingObject.of(nil, mainMenu: main) == .other)
        #expect(MenuTrackingObject.of(nil, mainMenu: nil) == .other)
    }

    /// Rule 17 (regular-app design): only the app's main menu bar is left out of what opens the M's menu.
    @Test func onlyMenusOutsideTheMainMenuCount() {          // Review Focus 5
        #expect(!MenuTrackingObject.mainMenu.countsAsMenuOpen)
        #expect([MenuTrackingObject.statusMenu, .popUp, .other].allSatisfy { $0.countsAsMenuOpen })
    }

    @Test func anActionLineNamesOnlyTheSubcommand() {
        #expect(MenuLog.asked(.tab(["connect", "workhorse", "website"]), from: .line) == "menu action: tab connect (line)")
        #expect(MenuLog.asked(.run(["desk", "window", "workhorse", "website"]), from: .line) == "menu action: run desk (line)")
        #expect(MenuLog.asked(.tab([]), from: .line) == "menu action: tab (line)")
        #expect(MenuLog.asked(.refresh, from: .line) == "menu action: refresh (line)")
        #expect(MenuLog.asked(.none, from: .line) == "menu action: none (line)")
        #expect(MenuLog.finished(.tab(["connect", "workhorse", "website"]), summary: "tab opened")
                == "menu action done: tab connect: tab opened")
    }

    /// Where the click was (issue #128): a row that opens a submenu and was clicked itself, or a line, inside a
    /// submenu or at the top level. Fixed words, never the row's title.
    @Test func anActionLineSaysWhetherARowOrALineWasClicked() {
        let open = ["connect", "workhorse", "website", "--window", "@3"]
        #expect(MenuLog.asked(.tab(open), from: .row) == "menu action: tab connect (row)")
        #expect(MenuLog.asked(.tab(open), from: .line) == "menu action: tab connect (line)")
        #expect(MenuLog.asked(.focus(label: "9f3a1c2e", orOpen: open), from: .row) == "menu action: focus connect (row)")
        #expect(MenuLog.asked(.tab(open), from: .window) == "menu action: tab connect (window)")
        #expect(MenuClick.row.rawValue == "row")
        #expect(MenuClick.line.rawValue == "line")
        #expect(MenuClick.window.rawValue == "window")
    }

    /// The two tab actions of issue #120: the subcommand of the first tab, never a desk, a window or a label.
    @Test func theTabsAndFocusLinesNameOnlyTheSubcommand() {
        let open = ["connect", "workhorse", "website", "--window", "@3"]
        #expect(MenuLog.asked(.tabs([open, open]), from: .line) == "menu action: tabs connect (line)")
        #expect(MenuLog.asked(.tabs([]), from: .line) == "menu action: tabs (line)")
        #expect(MenuLog.asked(.focus(label: "9f3a1c2e", orOpen: open), from: .line) == "menu action: focus connect (line)")
        #expect(MenuLog.asked(.focus(label: "9f3a1c2e", orOpen: []), from: .line) == "menu action: focus (line)")
        #expect(MenuLog.finished(.focus(label: "9f3a1c2e", orOpen: open), summary: "tab selected")
                == "menu action done: focus connect: tab selected")
        #expect(MenuLog.finished(.tabs([open]), summary: "tabs opened: 1")
                == "menu action done: tabs connect: tabs opened: 1")
    }

    /// Each way a focus action ends, in fixed words: never a label, a device, a desk or a terminal's text.
    @Test func theFocusSummariesAreFixedWords() {
        #expect(MenuLog.tabSelected == "tab selected")
        #expect(MenuLog.tabGone(.noRecord, then: "opened a new one") == "tab gone (no record), opened a new one")
        #expect(MenuLog.tabGone(.processEnded, then: "opened a new one") == "tab gone (process ended), opened a new one")
        #expect(MenuLog.tabGone(.noDevice, then: "opened a new one") == "tab gone (no terminal device), opened a new one")
        #expect(MenuLog.tabGone(.notInTerminal, then: "then tab did not open")
                == "tab gone (not in the terminal), then tab did not open")
        let fromITerm = "31:99: execution error: iTerm got an error: Can’t get window 1 of workhorse. (-1719)"
        #expect(MenuLog.selectFailure(fromITerm) == "tab not selected (error -1719)")
        #expect(MenuLog.selectFailure("Terminal did not answer in time.") == "tab not selected (no answer in time)")
        #expect(MenuLog.selectFailure("something about workhorse") == "tab not selected")
        #expect(MenuLog.selectFailure("") == "tab not selected")
        // A select script that stopped at a step (issue #129): the step's letter and the error number.
        #expect(MenuLog.selectStopped(.a, error: -1728) == "tab not selected (step A, error -1728)")
        #expect(MenuLog.selectStopped(.b, error: -1719) == "tab not selected (step B, error -1719)")
        #expect(MenuLog.selectStopped(.c, error: -10006) == "tab not selected (step C, error -10006)")
    }

    @Test func clearedRecordsAreCountedNotNamed() {
        #expect(MenuLog.recordsCleared(2) == "tab records cleared: 2")
    }

    @Test func theTabsSummariesAreNumbersAndFixedWords() {
        #expect(MenuLog.tabsOpened(3, anotherWay: 0) == "tabs opened: 3")
        #expect(MenuLog.tabsOpened(3, anotherWay: 2) == "tabs opened: 3 (another way: 2)")
        #expect(MenuLog.tabsStopped(opened: 1, of: 3, then: "tab did not open (error -1728)")
                == "tabs opened: 1 of 3, then tab did not open (error -1728)")
    }

    @Test func aTabFailureKeepsOnlyTheErrorNumber() {
        let fromITerm = "31:99: execution error: iTerm got an error: Can’t get window 1 of workhorse. (-1719)"
        #expect(MenuLog.tabFailure(fromITerm) == "tab did not open (error -1719)")
        #expect(MenuLog.tabFailure("iTerm2 did not answer in time.") == "tab did not open (no answer in time)")
        #expect(MenuLog.tabFailure("something about workhorse (not a number)") == "tab did not open")
        #expect(MenuLog.tabFailure("") == "tab did not open")
    }

    // MARK: what an action came to

    @Test func aTabThatOpenedSaysSo() async {
        let outcome = await actions().outcome(of: .tab(["pair"]), title: "Add a Mac…")
        #expect(outcome == ActionOutcome(summary: "tab opened", notice: nil))
    }

    @Test func aTabOpenedTheOtherWayKeepsItsSentenceOutOfTheSummary() async {
        let tabs = RecordingTabs(notice: "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
        let outcome = await actions(tabs: tabs).outcome(of: .tab(["pair"]), title: "Add a Mac…")
        #expect(outcome.summary == "tab opened another way")
        #expect(outcome.notice == "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
    }

    @Test func aTabThatDidNotOpenIsSummedUpWithoutItsWords() async {
        let failed = RecordingTabs(failure: LaunchError.failed("execution error: workhorse said no. (-1728)"))
        let outcome = await actions(tabs: failed).outcome(of: .tab(["connect", "workhorse", "website"]), title: "website")
        #expect(outcome.summary == "tab did not open (error -1728)")
        #expect(outcome.notice == "The tab didn't open. execution error: workhorse said no. (-1728)")

        let denied = RecordingTabs(failure: LaunchError.automationDenied(.iterm2))
        #expect(await actions(tabs: denied).outcome(of: .tab(["pair"]), title: "Add a Mac…").summary
                == "not allowed to control the terminal app")

        struct Other: Error {}
        let other = RecordingTabs(failure: Other())
        #expect(await actions(tabs: other).outcome(of: .tab(["pair"]), title: "Add a Mac…").summary
                == "tab did not open")
    }

    @Test func anAppPathATabCantCarryIsSummedUp() async {
        let moved = actions(path: "/Users/alex/My\nApps/MacMosh.app/Contents/Helpers/macmosh")
        #expect(await moved.outcome(of: .tab(["pair"]), title: "Add a Mac…").summary
                == "the app's path can't go in a tab")
    }

    @Test func aBackgroundCommandIsSummedUpByItsExitCode() async {
        #expect(await actions().outcome(of: .run(["screen", "workhorse"]), title: "Share screen")
                == ActionOutcome(summary: "ran", notice: nil))
        let fake = FakeRunner { _ in FakeRunner.failed(4, stderr: "macmosh: Can't reach workhorse.\n") }
        let outcome = await actions(fake: fake).outcome(of: .run(["screen", "workhorse"]), title: "Share screen")
        #expect(outcome.summary == "run failed (exit code 4)")
        #expect(outcome.notice == "macmosh: Can't reach workhorse.")
    }

    @Test func anActionWithNothingToRunSaysSo() async {
        #expect(await actions().outcome(of: .refresh, title: "Check now")
                == ActionOutcome(summary: "nothing to run", notice: nil))
        #expect(await actions().outcome(of: .none, title: "x").summary == "nothing to run")
    }

    // MARK: what the refresher writes

    @Test func aRefreshIsLoggedOnlyWhenTheMenuChanges() async {
        let lines = Lines()
        let r = MenuRefresher(load: { [] }, gather: { _ in [] }, save: { _ in }, log: { lines.add($0) })
        await r.refresh()
        await r.refresh()
        #expect(lines.all == ["menu refreshed: symbol=plus.circle workhorses=0 lines=2"])
    }

    @Test func aDamagedListIsLoggedWithoutItsWords() async {
        let lines = Lines()
        let r = MenuRefresher(load: { throw StoreError.unreadable("workhorses.json: not JSON") },
                              gather: { _ in [] }, save: { _ in }, log: { lines.add($0) })
        await r.refresh()
        await r.refresh()
        #expect(lines.all == ["menu refreshed: the saved list can't be read"])
    }

    @Test func anActionIsLoggedBeforeAndAfterWithNoNamesInIt() async {
        let lines = Lines()
        let r = MenuRefresher(load: { [.sample(id: "workhorse", name: "Workhorse Mac")] },
                              gather: { list in list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) } },
                              save: { _ in }, log: { lines.add($0) })
        await r.perform(.line("website (1 window)", .tab(["connect", "workhorse", "website"])), using: actions())
        #expect(lines.all == [
            "menu action: tab connect (line)",
            "menu action done: tab connect: tab opened",
            MenuLog.refreshed(r.menu, workhorses: 1),
        ])
        #expect(lines.all.last?.hasPrefix("menu refreshed: symbol=checkmark.circle workhorses=1 lines=") == true)
        #expect(!lines.all.contains { $0.localizedCaseInsensitiveContains("workhorse ") || $0.contains("website") })
    }

    /// A desk's row clicked itself says `(row)` (issue #128).
    @Test func aRowsOwnClickIsLoggedAsTheRow() async {
        let lines = Lines()
        let r = MenuRefresher(load: { [] }, gather: { _ in [] }, save: { _ in }, log: { lines.add($0) })
        await r.perform(.tab(["connect", "workhorse", "website"]), title: "website", from: .row, using: actions())
        #expect(lines.all.prefix(2) == ["menu action: tab connect (row)", "menu action done: tab connect: tab opened"])
    }

    @Test func openingTheMenuIsLoggedAndChecksAgain() async {
        let lines = Lines()
        let r = MenuRefresher(load: { [] }, gather: { _ in [] }, save: { _ in }, log: { lines.add($0) })
        await r.menuOpened()
        #expect(lines.all == ["menu opened", "menu refreshed: symbol=plus.circle workhorses=0 lines=2"])
        #expect(r.menu.items.map(\.title) == ["No remote Macs yet", "Add a Mac…"])
    }
}
