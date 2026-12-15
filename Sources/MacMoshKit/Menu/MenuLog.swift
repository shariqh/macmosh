import Foundation
import os

/// What MacMosh did, written to the Mac's system log so that a problem can be read
/// afterwards without a screenshot. To read the last hour on that Mac:
///
///     /usr/bin/log show --last 1h --predicate 'subsystem == "io.github.shariqh.macmosh"'
///
/// Every line is fixed words and numbers. A remote Mac's name, address and user never go in, and
/// neither do the sentences the menu shows, because a failed command's last line can name the
/// remote Mac. Of a menu action only the subcommand is kept (`connect`, not the desk).
public enum MenuLog {
    public static let subsystem = MacMoshInfo.bundleID
    private static let logger = Logger(subsystem: subsystem, category: "menu")

    /// Writes one line. It is marked public, which is safe because of the rule above.
    public static func write(_ line: String) {
        logger.log("\(line, privacy: .public)")
    }

    static let opened = "menu opened"
    /// The MacMosh window came on screen (main window design, section 7.3). CI checks it is there at launch (regular-app design rule 1).
    public static let windowOpened = "window opened"
    /// `window action: newDesk ok`, `window action: remove failed`: one of the window's desk actions ended
    /// (main window design, section 7.3). Never the desk, the workhorse or a command.
    public static func windowAction(_ kind: WindowActionKind, ok: Bool) -> String {
        "window action: \(kind.rawValue) \(ok ? "ok" : "failed")"
    }
    /// `window action: setting ok` or `failed`: a change on the Settings page was saved, or refused (issue 157).
    /// Never the setting, its value or the workhorse. A field left as it was writes nothing.
    public static func windowSetting(ok: Bool) -> String {
        "window action: setting \(ok ? "ok" : "failed")"
    }
    /// The person removed the menu-bar icon (main window design, section 7.2). The app no longer quits for it.
    public static let iconRemoved = "menu-bar icon removed"
    /// Command-Q hid the app instead of quitting it (regular-app design rule 6).
    public static let appHidden = "app hidden"
    /// A second open (a Dock click, for one) reached the app's reopen handler (regular-app design rule 3).
    public static let appReopened = "app reopened"
    /// AppKit posted `didBecomeActiveNotification`: the app is the active one (issue #241, regular-app design [S50]).
    public static let appBecameActive = "app state: active"
    /// AppKit posted `didResignActiveNotification`: the app gave up being the active one (regular-app design [S51]).
    public static let appResignedActive = "app state: not active"
    /// AppKit posted `didHideNotification`: the app is hidden (regular-app design [S52]).
    public static let appDidHide = "app state: hidden"
    /// AppKit posted `didUnhideNotification`: the app is visible again (regular-app design [S53]).
    public static let appDidUnhide = "app state: shown"
    /// `show MacMosh: hidden=true active=false`: what `showMacMosh` found when it was asked to show the app, before it
    /// changed anything (issue #241, regular-app design [S54][S55]). Two flags and fixed words, nothing else.
    public static func showing(hidden: Bool, active: Bool) -> String {
        "show MacMosh: hidden=\(hidden) active=\(active)"
    }
    /// `showMacMosh` found no MacMosh window to order in front at its last look, about a second after it opened the
    /// window (issue #265, regular-app design [S62]). Fixed words only.
    public static let showNoWindow = "show MacMosh: no window to order front"
    /// `showMacMosh` left out its request to become the active app, because the debug app was started with
    /// `MACMOSH_SAMPLE_NO_ACTIVATE=1`, CI's stand-in for a request macOS does not grant (issue #265); debug builds only.
    public static let showNoActivate = "show MacMosh: no activation request (sample)"
    /// The open-application event said the app was started at login (regular-app design [S16]); the delegate then hides the app.
    public static let startedAtLogin = "started at login"
    /// The login check found no current Apple event (issue #325). Never the words CI searches for, `started at login`.
    public static let loginCheckNoEvent = "login check: no event"
    /// `login check: at login (event aevt/oapp, keys lgit)`, `login check: not at login (event aevt/oapp, keys
    /// prdt=enum:serv)`: what the login check found in the event, written at every check (issue #325). It names the
    /// event's class, ID and parameter keywords, and after a keyword's `=` the codes given for its value, all as
    /// four-character codes. They are codes, not values, so no name or path goes in. A code that is not four printable
    /// characters is in hexadecimal. Never the words CI searches for, `started at login`.
    public static func loginCheck(atLogin: Bool, eventClass: UInt32, eventID: UInt32,
                                  keys: [(key: UInt32, value: [UInt32])]) -> String {
        let named = keys.isEmpty ? "none" : keys.map { key, value in
            code(key) + (value.isEmpty ? "" : "=" + value.map(code).joined(separator: ":")) }.joined(separator: " ")
        return "login check: \(atLogin ? "at login" : "not at login") (event \(code(eventClass))/\(code(eventID)), keys \(named))"
    }
    private static func code(_ value: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return String(format: "0x%08X", value) }
        return String(decoding: bytes, as: UTF8.self)
    }
    /// `login item: on ok`, `login item: off ok`; `login item: failed` whenever `ok` is false (regular-app design rule 12).
    public static func loginItem(on: Bool, ok: Bool) -> String {
        ok ? "login item: \(on ? "on" : "off") ok" : "login item: failed"
    }
    /// `login item status: enabled`: what macOS answered after the runner's one real registration; debug builds only (issue #241, ruling 4).
    public static func loginItemStatus(_ status: LoginItemStatus) -> String {
        "login item status: \(status.rawValue)"
    }
    /// `activation policy: regular`: the policy found at start, in the fixed words of `AppPolicy` (regular-app design [S38]).
    public static func activationPolicy(_ policy: AppPolicy) -> String {
        "activation policy: \(policy.rawValue)"
    }
    /// `main menu hid: View, Help`: the top-level menus the app hid from its menu bar (Gate A3, issue #241), in debug
    /// builds. It never starts `main menu: `, because the picture run reads lines that do as the menu's summary.
    public static func mainMenuHid(_ titles: [String]) -> String {
        "main menu hid: " + titles.joined(separator: ", ")
    }
    /// The app is about to quit, by whatever path.
    public static let quitting = "app quitting"
    static let listUnreadable = "menu refreshed: the saved list can't be read"

    /// The app's first line, so one run can be told from the next.
    public static func started(version: String) -> String {
        "MacMosh \(version) started"
    }

    /// `menu refreshed: symbol=plus.circle workhorses=0 lines=2`
    static func refreshed(_ menu: MenuLines, workhorses: Int) -> String {
        "menu refreshed: symbol=\(menu.symbol) workhorses=\(workhorses) lines=\(menu.items.count)"
    }

    /// `menu tracking: object=other`: which menu AppKit says began tracking. Every notice but the
    /// main menu's counts as the M's menu opening (regular-app design rule 17, [S31]), and once it has a window a
    /// pop-up in it would send one too; this line shows which object came, so the two can be told apart (main window design 7.3).
    public static func tracking(_ object: MenuTrackingObject) -> String {
        "menu tracking: object=\(object.rawValue)"
    }

    /// When a change was held back: the menu was open, or had just closed and the moment after the
    /// close had not passed yet (`HoldStill.Phase.closing`).
    enum HeldWhen: String {
        case open = "open with a submenu"
        case closing = "closing with a submenu"
    }

    /// The menu on screen had a submenu, and a different menu or notice was held back (`HoldStill`):
    /// `menu held a change: open with a submenu` or `menu held a change: closing with a submenu`.
    static func held(_ when: HeldWhen) -> String {
        "menu held a change: \(when.rawValue)"
    }

    /// When a held menu was shown: the moment after the menu closed had passed, or it began to open
    /// again (with no close heard, or before that moment had passed).
    enum HeldShown: String { case closed, opened }

    /// `menu showed the held change: closed`
    static func heldShown(_ when: HeldShown) -> String {
        "menu showed the held change: \(when.rawValue)"
    }

    /// `menu action: tab connect (row)`: the action, and whether a row that opens a submenu was clicked itself
    /// or a line was (issue #128).
    static func asked(_ action: MenuAction, from click: MenuClick) -> String {
        "menu action: \(name(action)) (\(click.rawValue))"
    }

    /// `menu action done: tab connect: tab opened`
    static func finished(_ action: MenuAction, summary: String) -> String {
        "menu action done: \(name(action)): \(summary)"
    }

    /// A tab that didn't open, in fixed words. The reason is the terminal app's own text and can
    /// carry the command line, so only what it ends with is kept: AppleScript's error number.
    static func tabFailure(_ reason: String) -> String {
        failure("tab did not open", reason)
    }

    /// A tab that couldn't be brought forward, in fixed words, as `tabFailure` does.
    static func selectFailure(_ reason: String) -> String {
        failure("tab not selected", reason)
    }

    /// `tab not selected (step B, error -1728)`: a select script that stopped at a step (issue #129).
    static func selectStopped(_ step: SelectStep, error: Int) -> String {
        "tab not selected (step \(step.rawValue), error \(error))"
    }

    private static func failure(_ words: String, _ reason: String) -> String {
        if reason.hasSuffix("did not answer in time.") { return "\(words) (no answer in time)" }
        if let number = errorNumber(in: reason) { return "\(words) (error \(number))" }
        return words
    }

    /// A focus action that found its tab and brought it forward.
    static let tabSelected = "tab selected"

    /// A tab action that found a tab opened a moment ago for the same window (or view) and brought it
    /// forward instead of opening another.
    static let tabAlreadyOpen = "tab already open, selected"

    /// Why a focus action counted its tab as gone.
    enum TabGone: String {
        case noRecord = "no record"
        case processEnded = "process ended"
        case noDevice = "no terminal device"
        case notInTerminal = "not in the terminal"
    }

    /// `tab gone (no record), opened a new one`: `then` says what came of the new tab.
    static func tabGone(_ why: TabGone, then: String) -> String {
        "tab gone (\(why.rawValue)), \(then)"
    }

    /// `tab records cleared: 2`: how many tab records the refresher removed after good reports.
    static func recordsCleared(_ count: Int) -> String {
        "tab records cleared: \(count)"
    }

    /// `tabs opened: 3`, then `(another way: 1)` when some were opened with a command file, and
    /// `(already open: 1)` when some were tabs opened a moment ago and brought forward instead.
    static func tabsOpened(_ count: Int, anotherWay: Int, alreadyOpen: Int = 0) -> String {
        var line = "tabs opened: \(count)"
        if anotherWay > 0 { line += " (another way: \(anotherWay))" }
        if alreadyOpen > 0 { line += " (already open: \(alreadyOpen))" }
        return line
    }

    /// `tabs opened: 1 of 3, then tab did not open (error -1728)`: `then` is the failed tab's own summary.
    static func tabsStopped(opened: Int, of total: Int, then failure: String) -> String {
        "tabs opened: \(opened) of \(total), then \(failure)"
    }

    private static func name(_ action: MenuAction) -> String {
        switch action {
        case .tab(let arguments): return (["tab"] + arguments.prefix(1)).joined(separator: " ")
        case .tabs(let list): return (["tabs"] + (list.first ?? []).prefix(1)).joined(separator: " ")
        // Never the label: it is a word that names one tab.
        case .focus(_, let orOpen): return (["focus"] + orOpen.prefix(1)).joined(separator: " ")
        case .run(let arguments): return (["run"] + arguments.prefix(1)).joined(separator: " ")
        case .refresh: return "refresh"
        // Never the Mac's id, as a tab's label is never logged.
        case .showPage: return "page"
        case .none: return "none"
        }
    }

    /// The number in a trailing `(-1719)`, the way osascript ends an error.
    private static func errorNumber(in reason: String) -> Int? {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasSuffix(")"), let open = text.lastIndex(of: "(") else { return nil }
        return Int(text[text.index(after: open)..<text.index(before: text.endIndex)])
    }
}

/// Where a menu action's click was (issue #128): `row` when a row that opens a submenu was clicked itself (its
/// primary action), `line` for a line inside a submenu or at the top level, and `window` for a button in the
/// MacMosh window, which runs its action the same way.
public enum MenuClick: String, Sendable {
    case row, line, window
}

/// The menu a `NSMenu.didBeginTrackingNotification` was sent for, in four fixed words, never a title.
/// Today only sameness with `NSApp.mainMenu` is used; `statusMenu` and `popUp` are picked once a real
/// Mac has shown how to tell them apart (main window design, step 3). Apple says the
/// object is "the main menu bar (`[NSApp mainMenu]`) or the root menu of a popup button"; how the
/// menu-bar item's own menu shows up is read on a real Mac later, and until then it is `other`.
public enum MenuTrackingObject: String, Sendable, CaseIterable {
    case mainMenu, statusMenu, popUp, other

    /// `mainMenu` when the notice's object is the app's main menu bar itself (the same object, not
    /// one with the same title), and `other` for anything else, a missing object included.
    public static func of(_ object: AnyObject?, mainMenu: AnyObject?) -> MenuTrackingObject {
        guard let object, let mainMenu, object === mainMenu else { return .other }
        return .mainMenu
    }

    /// False only for the app's main menu bar (rule 17, regular-app design [S31]); every other object opens the M's menu.
    ///
    /// A regular app has a main menu bar of its own, and a click on it posts the same tracking notice as the M's
    /// menu; it must not start a check or hold the M's menu still. Apple: the notice's object "is the main menu
    /// bar ([NSApp mainMenu]) or the root menu of a popup button" (regular-app design [S31]). Apple does not
    /// say which of the two the M's own menu carries; if it is the main menu bar, this drops the M's menu too
    /// (regular-app design risk 13), and the required check's click on the M shows it.
    public var countsAsMenuOpen: Bool { self != .mainMenu }
}
