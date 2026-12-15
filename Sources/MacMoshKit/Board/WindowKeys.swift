import Foundation

/// The keys the app answers itself: in the MacMosh window (issue #147), Command-V, C, X, A, Z and Shift-Command-Z in
/// its text fields and Command-W to close it; and Command-Q, the app's own key, which hides MacMosh. On GitHub's
/// runners, while the app had no Dock icon and no menu bar of its own, a posted Command-V left a text field empty
/// although typed keys reached it, even with an Edit menu in the app's main menu (main window design, "Changes since
/// approval", item 8). This is the rule; the app's key monitor (`WindowKeysMonitor`) reads each press, asks
/// `action(for:)` and `handles(_:active:windowHasKeyboard:)`, and then acts by the key: an editing key's standard
/// action goes to the first responder; Command-W closes the window through the monitor's `closeWindow()`, which asks
/// `closes(sheetOpen:making:)` and which File > Close uses too; Command-Q hides the app, sent to no responder.
///
/// 2026-12-06 (issue #241): the app is regular now; Command-Q hides it (design 3.1 A) and File > Close follows
/// closes(sheetOpen:making:).
public enum WindowKeys {
    public enum Action: String, Sendable, CaseIterable {
        case undo, redo, cut, copy, paste, selectAll, close, hide
    }

    /// A key, always with Command: its character in lower case, and whether Shift is part of it.
    public struct Key: Sendable, Equatable {
        public let character: String
        public let shift: Bool
    }

    /// One of the app's keys: what it does, its title (an Edit menu's for the editing keys), its key, and its
    /// selector. An editing key's selector is the standard action the monitor sends to the first responder (the field
    /// that has the keyboard). Close's is the window's own `performClose:`, which the app sends to the MacMosh window
    /// itself (`WindowKeysMonitor.closeWindow()`), and only when `closes` says so. Hide's is `hide:`, the app's own
    /// action: the app calls `NSApplication.hide(_:)` itself and sends nothing to a first responder.
    public struct Item: Sendable, Equatable {
        public let action: Action
        public let title: String
        public let key: Key
        /// The Objective-C selector's name, as `NSSelectorFromString` takes it.
        public let selector: String
    }

    /// In the order of a Mac's Edit menu, then Close, then Hide. Hide is Command-Q: it is the app's own key, and the
    /// app acts on it by hiding itself (`NSApplication.hide(_:)`: "Hides all the receiver’s windows, and the next
    /// app in line is activated." (regular-app design [S12])). Its title is the table's own name, never shown to a
    /// person.
    public static let items: [Item] = [
        Item(action: .undo, title: "Undo", key: Key(character: "z", shift: false), selector: "undo:"),
        Item(action: .redo, title: "Redo", key: Key(character: "z", shift: true), selector: "redo:"),
        Item(action: .cut, title: "Cut", key: Key(character: "x", shift: false), selector: "cut:"),
        Item(action: .copy, title: "Copy", key: Key(character: "c", shift: false), selector: "copy:"),
        Item(action: .paste, title: "Paste", key: Key(character: "v", shift: false), selector: "paste:"),
        Item(action: .selectAll, title: "Select All", key: Key(character: "a", shift: false), selector: "selectAll:"),
        Item(action: .close, title: "Close", key: Key(character: "w", shift: false), selector: "performClose:"),
        Item(action: .hide, title: "Hide", key: Key(character: "q", shift: false), selector: "hide:"),
    ]

    /// A key press as AppKit reports it: the character it is matched by (`matchText(characters:ignoringModifiers:)`),
    /// and which modifiers were held.
    public struct Press: Sendable, Equatable {
        public var character: String
        public var command: Bool
        public var shift: Bool
        public var option: Bool
        public var control: Bool

        public init(character: String, command: Bool, shift: Bool, option: Bool, control: Bool) {
            self.character = character
            self.command = command
            self.shift = shift
            self.option = option
            self.control = control
        }
    }

    /// The text a press is matched by (issue #263), from AppKit's two texts of the key: `characters`, with the
    /// modifiers applied, when it is one character, and otherwise `ignoringModifiers` (`charactersIgnoringModifiers`).
    /// Under a layout that types other letters (Russian, Greek, Hebrew, Arabic, Ukrainian) or "Dvorak - QWERTY ⌘",
    /// the key gives a QWERTY letter only with Command held, so the plain text names no key of the table or the wrong
    /// one. Under U.S., German, French and Dvorak, Command changes the text of none of the measured keys, so nothing
    /// changes there. Those values come from each layout's own data, read with `UCKeyTranslate` on macOS 27.3 on
    /// 15 December 2026, with no key pressed; whether a real key press reports the same texts is unverified. An empty
    /// text (a dead key) falls back to the plain text, as before.
    public static func matchText(characters: String, ignoringModifiers: String) -> String {
        characters.count == 1 ? characters : ignoringModifiers
    }

    /// What a press asks of the window, or nil when it is not one of its keys, which then goes on as before:
    /// Command must be held, Option and Control must not, and Shift must be as the key has it.
    public static func action(for press: Press) -> Action? {
        guard press.command, !press.option, !press.control, press.character.count == 1 else { return nil }
        let character = press.character.lowercased()
        return items.first { $0.key.character == character && $0.key.shift == press.shift }?.action
    }

    /// Whether the app acts on `action` now: `.hide` whenever MacMosh is the active app, with or without a window
    /// (design 3.4); every other key only while the MacMosh window or a sheet on it has the keyboard, as today.
    public static func handles(_ action: Action, active: Bool, windowHasKeyboard: Bool) -> Bool {
        guard active else { return false }
        return action == .hide || windowHasKeyboard
    }

    /// Whether Command-W, and File > Close, close the main window now: only when no sheet or dialog is open on it
    /// and no desk is being made. With a form open it closes nothing, neither the form (whose Cancel and Escape do
    /// that, and lose what was typed only when asked) nor the window under it.
    public static func closes(sheetOpen: Bool, making: Bool) -> Bool {
        !sheetOpen && !making
    }

    // MARK: what the app's main menu holds, for the log

    /// One top-level menu of the app's main menu: its title and its items' keys (`keyName`).
    public struct MenuSummary: Sendable, Equatable {
        public let title: String
        public let keys: [String]

        public init(title: String, keys: [String]) {
            self.title = title
            self.keys = keys
        }
    }

    /// `cmd-v`, `shift-cmd-z`, `opt-cmd-h`; `none` for an item with no key.
    public static func keyName(_ character: String, command: Bool, shift: Bool, option: Bool, control: Bool) -> String {
        guard !character.isEmpty else { return "none" }
        var parts: [String] = []
        if control { parts.append("ctrl") }
        if option { parts.append("opt") }
        if shift { parts.append("shift") }
        if command { parts.append("cmd") }
        return (parts + [character.lowercased()]).joined(separator: "-")
    }
}

extension MenuLog {
    /// `main menu: none`, or `main menu: MacMosh[cmd-h] Edit[cmd-z,shift-cmd-z]`: what `NSApp.mainMenu` holds,
    /// its top-level titles (the app's own and AppKit's fixed words) and their items' keys. Debug builds write it
    /// when the window opens (issue #147).
    public static func mainMenu(_ menus: [WindowKeys.MenuSummary]?) -> String {
        guard let menus else { return "main menu: none" }
        if menus.isEmpty { return "main menu: empty" }
        return "main menu: " + menus.map { "\($0.title.isEmpty ? "?" : $0.title)[\($0.keys.joined(separator: ","))]" }
            .joined(separator: " ")
    }
}
