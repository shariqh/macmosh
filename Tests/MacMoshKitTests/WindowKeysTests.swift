import Foundation
import Testing
@testable import MacMoshKit

/// A key press: the character AppKit reads with the modifiers ignored (Shift still applies), then the modifiers.
private func press(_ c: String, command: Bool = true, shift: Bool = false, option: Bool = false,
                   control: Bool = false) -> WindowKeys.Press {
    WindowKeys.Press(character: c, command: command, shift: shift, option: option, control: control)
}

/// What the window does for a press whose key gives `characters` with the modifiers applied and `plain` without them.
private func layoutAction(characters: String, plain: String, shift: Bool = false, option: Bool = false,
                          control: Bool = false) -> WindowKeys.Action? {
    WindowKeys.action(for: press(WindowKeys.matchText(characters: characters, ignoringModifiers: plain),
                                 shift: shift, option: option, control: control))
}

/// One key of a layout: its text with no modifier, with Command, and with Shift and Command.
private struct LayoutKey {
    let plain: String
    let command: String
    let commandShift: String

    init(_ plain: String, _ command: String, _ commandShift: String) {
        self.plain = plain
        self.command = command
        self.commandShift = commandShift
    }
}

/// A layout's eight keys, in the order of `keyNames`, and the action each one should give with Command and with
/// Shift and Command.
private struct MeasuredLayout {
    let name: String
    let keys: [LayoutKey]
    let command: [WindowKeys.Action?]
    let commandShift: [WindowKeys.Action?]
}

/// The keys by their place on a U.S. keyboard (key codes 6, 7, 8, 9, 0, 13, 12 and 43).
private let keyNames = ["Z", "X", "C", "V", "A", "W", "Q", "comma"]

/// The keys at the QWERTY letters' places, for a layout that gives those letters with Command held.
private let qwertyCommand: [WindowKeys.Action?] = [.undo, .cut, .copy, .paste, .selectAll, .close, .hide, nil]
private let qwertyCommandShift: [WindowKeys.Action?] = [.redo, nil, nil, nil, nil, nil, nil, nil]

/// The texts of each key, read from the layouts' own data on macOS 27.3 on 15 December 2026 with `UCKeyTranslate`
/// (no key was pressed). Whether a real key press reports the same texts in `characters` and
/// `charactersIgnoringModifiers` is unverified. Text other than ASCII is written by its code point.
private let measuredLayouts: [MeasuredLayout] = [
    MeasuredLayout(name: "U.S.", keys: [
        LayoutKey("z", "z", "z"), LayoutKey("x", "x", "x"), LayoutKey("c", "c", "c"), LayoutKey("v", "v", "v"),
        LayoutKey("a", "a", "a"), LayoutKey("w", "w", "w"), LayoutKey("q", "q", "q"), LayoutKey(",", ",", ","),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Russian", keys: [
        LayoutKey("\u{44F}", "z", "Z"), LayoutKey("\u{447}", "x", "X"), LayoutKey("\u{441}", "c", "C"),
        LayoutKey("\u{43C}", "v", "V"), LayoutKey("\u{444}", "a", "A"), LayoutKey("\u{446}", "w", "W"),
        LayoutKey("\u{439}", "q", "Q"), LayoutKey("\u{431}", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Greek", keys: [
        LayoutKey("\u{3B6}", "z", "Z"), LayoutKey("\u{3C7}", "x", "X"), LayoutKey("\u{3C8}", "c", "C"),
        LayoutKey("\u{3C9}", "v", "V"), LayoutKey("\u{3B1}", "a", "A"), LayoutKey("\u{3C2}", "w", "W"),
        LayoutKey(";", "q", "Q"), LayoutKey(",", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Dvorak - QWERTY \u{2318}", keys: [
        LayoutKey(";", "z", "z"), LayoutKey("q", "x", "x"), LayoutKey("j", "c", "c"), LayoutKey("k", "v", "v"),
        LayoutKey("a", "a", "a"), LayoutKey(",", "w", "w"), LayoutKey("'", "q", "q"), LayoutKey("w", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Dvorak", keys: [
        LayoutKey(";", ";", ";"), LayoutKey("q", "q", "q"), LayoutKey("j", "j", "j"), LayoutKey("k", "k", "k"),
        LayoutKey("a", "a", "a"), LayoutKey(",", ",", ","), LayoutKey("'", "'", "'"), LayoutKey("w", "w", "w"),
    ], command: [nil, .hide, nil, nil, .selectAll, nil, nil, .close],
       commandShift: [nil, nil, nil, nil, nil, nil, nil, nil]),
    MeasuredLayout(name: "French", keys: [
        LayoutKey("w", "w", "W"), LayoutKey("x", "x", "X"), LayoutKey("c", "c", "C"), LayoutKey("v", "v", "V"),
        LayoutKey("q", "q", "Q"), LayoutKey("z", "z", "Z"), LayoutKey("a", "a", "A"), LayoutKey(";", ";", "."),
    ], command: [.close, .cut, .copy, .paste, .hide, .undo, .selectAll, nil],
       commandShift: [nil, nil, nil, nil, nil, .redo, nil, nil]),
    MeasuredLayout(name: "German", keys: [
        LayoutKey("y", "y", "y"), LayoutKey("x", "x", "x"), LayoutKey("c", "c", "c"), LayoutKey("v", "v", "v"),
        LayoutKey("a", "a", "a"), LayoutKey("w", "w", "w"), LayoutKey("q", "q", "q"), LayoutKey(",", ",", ";"),
    ], command: [nil, .cut, .copy, .paste, .selectAll, .close, .hide, nil],
       commandShift: [nil, nil, nil, nil, nil, nil, nil, nil]),
    MeasuredLayout(name: "Hebrew", keys: [
        LayoutKey("\u{5D6}", "z", "Z"), LayoutKey("\u{5E1}", "x", "X"), LayoutKey("\u{5D1}", "c", "C"),
        LayoutKey("\u{5D4}", "v", "V"), LayoutKey("\u{5E9}", "a", "A"), LayoutKey("\u{5F3}", "w", "W"),
        LayoutKey("/", "q", "Q"), LayoutKey("\u{5EA}", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Arabic", keys: [
        LayoutKey("\u{638}", "z", "Z"), LayoutKey("\u{637}", "x", "X"), LayoutKey("\u{630}", "c", "C"),
        LayoutKey("\u{62F}", "v", "V"), LayoutKey("\u{634}", "a", "A"), LayoutKey("\u{635}", "w", "W"),
        LayoutKey("\u{636}", "q", "Q"), LayoutKey("\u{60C}", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
    MeasuredLayout(name: "Ukrainian", keys: [
        LayoutKey("\u{44F}", "z", "Z"), LayoutKey("\u{447}", "x", "X"), LayoutKey("\u{441}", "c", "C"),
        LayoutKey("\u{43C}", "v", "V"), LayoutKey("\u{444}", "a", "A"), LayoutKey("\u{446}", "w", "W"),
        LayoutKey("\u{439}", "q", "Q"), LayoutKey("\u{431}", ",", "<"),
    ], command: qwertyCommand, commandShift: qwertyCommandShift),
]

/// The keys the MacMosh window answers in its text fields and for closing (issue #147): which key does what.
@Suite struct WindowKeysTests {
    // MARK: the table

    @Test func eachEditingKeyWithCommandIsItsAction() {
        #expect(WindowKeys.action(for: press("v")) == .paste)
        #expect(WindowKeys.action(for: press("c")) == .copy)
        #expect(WindowKeys.action(for: press("x")) == .cut)
        #expect(WindowKeys.action(for: press("a")) == .selectAll)
        #expect(WindowKeys.action(for: press("z")) == .undo)
        #expect(WindowKeys.action(for: press("w")) == .close)
    }

    /// Shift-Command-Z is Redo, whether AppKit hands over "Z" or "z" with Shift held.
    @Test func shiftCommandZIsRedo() {
        #expect(WindowKeys.action(for: press("Z", shift: true)) == .redo)
        #expect(WindowKeys.action(for: press("z", shift: true)) == .redo)
    }

    /// A capital letter from Caps Lock, with no Shift, is still the plain key.
    @Test func aCapitalWithoutShiftIsThePlainKey() {
        #expect(WindowKeys.action(for: press("V")) == .paste)
        #expect(WindowKeys.action(for: press("Z")) == .undo)
    }

    @Test func withoutCommandNoKeyIsOwned() {
        for c in ["v", "c", "x", "a", "z", "w", "q"] {
            #expect(WindowKeys.action(for: press(c, command: false)) == nil, "\(c)")
            #expect(WindowKeys.action(for: press(c, command: false, shift: true)) == nil, "shift \(c)")
        }
    }

    /// Option or Control with Command is another shortcut (Option-Command-V is Paste and Match Style elsewhere).
    @Test func optionOrControlWithCommandIsNotOwned() {
        for c in ["v", "c", "x", "a", "z", "w"] {
            #expect(WindowKeys.action(for: press(c, option: true)) == nil, "option \(c)")
            #expect(WindowKeys.action(for: press(c, control: true)) == nil, "control \(c)")
        }
    }

    /// Shift turns every key but Z into another shortcut: Shift-Command-V is not Paste.
    @Test func shiftWithAnotherKeyIsNotOwned() {
        for c in ["v", "c", "x", "a", "w"] {
            #expect(WindowKeys.action(for: press(c, shift: true)) == nil, "shift \(c)")
            #expect(WindowKeys.action(for: press(c.uppercased(), shift: true)) == nil, "shift \(c.uppercased())")
        }
    }

    /// Command-Q is the app's: it hides MacMosh (issue #241, design 3.1 A). Other letters, Command-H, Command-M,
    /// Command-comma and a plain Return are not owned.
    @Test func keysItMustNotOwn() {
        for c in ["h", "m", "n", "o", "s", ",", "\r", "", "vv"] {
            #expect(WindowKeys.action(for: press(c)) == nil, "command \(c)")
        }
        #expect(WindowKeys.action(for: press("q", shift: true)) == nil)
        #expect(WindowKeys.action(for: press("q", option: true)) == nil)
    }

    /// The table's items: one per action, each with its key, and the standard action each one sends.
    @Test func theItemsAreTheTableInTheEditMenusOrder() {
        #expect(WindowKeys.items.map(\.action) == [.undo, .redo, .cut, .copy, .paste, .selectAll, .close, .hide])
        #expect(WindowKeys.items.map(\.title) == ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All", "Close", "Hide"])
        #expect(WindowKeys.items.map(\.selector) == ["undo:", "redo:", "cut:", "copy:", "paste:", "selectAll:",
                                                     "performClose:", "hide:"])
        #expect(WindowKeys.items.map(\.key.character) == ["z", "z", "x", "c", "v", "a", "w", "q"])
        #expect(WindowKeys.items.map(\.key.shift) == [false, true, false, false, false, false, false, false])
        // Every item's own key finds that item.
        for item in WindowKeys.items {
            #expect(WindowKeys.action(for: press(item.key.character, shift: item.key.shift)) == item.action)
        }
        #expect(WindowKeys.items.filter { $0.key.character == "q" }.map(\.action) == [.hide])
    }

    // MARK: Command-Q

    @Test func commandQHidesWithOrWithoutAWindow() {          // Review Focus 2
        #expect(WindowKeys.action(for: press("q")) == .hide)
        #expect(WindowKeys.action(for: press("Q")) == .hide)    // Caps Lock, no Shift
        #expect(WindowKeys.handles(.hide, active: true, windowHasKeyboard: false))
        #expect(WindowKeys.handles(.hide, active: true, windowHasKeyboard: true))
        #expect(!WindowKeys.handles(.hide, active: false, windowHasKeyboard: false))
    }

    @Test func theOtherKeysStillNeedTheWindow() {
        for action in WindowKeys.Action.allCases where action != .hide {
            #expect(WindowKeys.handles(action, active: true, windowHasKeyboard: true), "\(action)")
            #expect(!WindowKeys.handles(action, active: true, windowHasKeyboard: false), "\(action)")
            #expect(!WindowKeys.handles(action, active: false, windowHasKeyboard: true), "\(action)")
        }
    }

    // MARK: Command-W

    /// Command-W closes the main window only when nothing is open on it: with a sheet or a dialog open it closes
    /// nothing (Cancel or Escape closes the sheet), and never while a desk is being made.
    @Test func commandWClosesTheWindowOnlyWithNothingOpenOnIt() {
        #expect(WindowKeys.closes(sheetOpen: false, making: false))
        #expect(!WindowKeys.closes(sheetOpen: true, making: false))
        #expect(!WindowKeys.closes(sheetOpen: true, making: true))
        // A desk being made with its sheet already gone (it closes once the desk is made): still nothing.
        #expect(!WindowKeys.closes(sheetOpen: false, making: true))
    }

    // MARK: other keyboard layouts (issue #263)

    /// The text a press is matched by: the text with the modifiers applied when it is one character, else the plain
    /// text.
    @Test func theTextWithTheModifiersDecidesWhenItIsOneCharacter() {
        #expect(WindowKeys.matchText(characters: "v", ignoringModifiers: "м") == "v")
        #expect(WindowKeys.matchText(characters: "x", ignoringModifiers: "q") == "x")
        #expect(WindowKeys.matchText(characters: "v", ignoringModifiers: "v") == "v")
    }

    /// An empty text with the modifiers (Apple: `characters` is empty for a dead key), or one of more than one
    /// character: the plain text decides, as before.
    @Test func otherwiseThePlainTextDecides() {
        #expect(WindowKeys.matchText(characters: "", ignoringModifiers: "v") == "v")
        #expect(WindowKeys.matchText(characters: "", ignoringModifiers: "м") == "м")
        #expect(WindowKeys.matchText(characters: "vv", ignoringModifiers: "c") == "c")
        #expect(layoutAction(characters: "", plain: "v") == .paste)
        #expect(layoutAction(characters: "", plain: "м") == nil)
    }

    /// Every key of the table, under each of the ten layouts measured, gives the action the layout's user means:
    /// under a layout that types other letters, or Dvorak while Command is held, the key at the QWERTY letter's
    /// place; under U.S., German, French and Dvorak, the key the letter is on, as before.
    @Test func eachLayoutGivesTheIntendedAction() {
        for layout in measuredLayouts {
            for (index, key) in layout.keys.enumerated() {
                #expect(layoutAction(characters: key.command, plain: key.plain) == layout.command[index],
                        "\(layout.name) command \(keyNames[index])")
                #expect(layoutAction(characters: key.commandShift, plain: key.plain, shift: true)
                        == layout.commandShift[index], "\(layout.name) shift-command \(keyNames[index])")
            }
        }
    }

    /// Under "Dvorak - QWERTY ⌘" the plain text names another key: the key that types "q" is Cut with Command held,
    /// not Hide, and the key that types "w" gives "," with Command held and is not Close.
    @Test func dvorakQwertyCommandIsMatchedByTheQwertyLetter() {
        #expect(layoutAction(characters: "x", plain: "q") == .cut)
        #expect(layoutAction(characters: ",", plain: "w") == nil)
    }

    /// Under U.S., German, French and Dvorak, Command does not change the text, so every key does what it did when
    /// the plain text decided.
    @Test func latinLayoutsDoWhatTheyDidBefore() {
        for layout in measuredLayouts where ["U.S.", "German", "French", "Dvorak"].contains(layout.name) {
            for (index, key) in layout.keys.enumerated() {
                #expect(layoutAction(characters: key.command, plain: key.plain)
                        == WindowKeys.action(for: press(key.plain)), "\(layout.name) \(keyNames[index])")
            }
        }
    }

    /// With Option or Control held the text with the modifiers may be a symbol or a control character: still no
    /// action, as before.
    @Test func optionOrControlStillOwnsNothing() {
        #expect(layoutAction(characters: "√", plain: "v", option: true) == nil)
        #expect(layoutAction(characters: "v", plain: "v", option: true) == nil)
        #expect(layoutAction(characters: "\u{16}", plain: "v", control: true) == nil)
        #expect(layoutAction(characters: "v", plain: "м", control: true) == nil)
        #expect(layoutAction(characters: "q", plain: "й", option: true) == nil)
    }

    // MARK: the log line

    @Test func theMainMenuLineNamesItsMenusAndKeys() {
        #expect(MenuLog.mainMenu(nil) == "main menu: none")
        #expect(MenuLog.mainMenu([]) == "main menu: empty")
        let menus = [WindowKeys.MenuSummary(title: "MacMosh", keys: ["cmd-q"]),
                     WindowKeys.MenuSummary(title: "Edit", keys: ["cmd-z", "shift-cmd-z", "cmd-v"]),
                     WindowKeys.MenuSummary(title: "", keys: [])]
        #expect(MenuLog.mainMenu(menus) == "main menu: MacMosh[cmd-q] Edit[cmd-z,shift-cmd-z,cmd-v] ?[]")
    }

    @Test func aKeyIsNamedWithItsModifiers() {
        #expect(WindowKeys.keyName("v", command: true, shift: false, option: false, control: false) == "cmd-v")
        #expect(WindowKeys.keyName("Z", command: true, shift: true, option: false, control: false) == "shift-cmd-z")
        #expect(WindowKeys.keyName("h", command: true, shift: false, option: true, control: false) == "opt-cmd-h")
        #expect(WindowKeys.keyName("f", command: true, shift: false, option: false, control: true) == "ctrl-cmd-f")
        #expect(WindowKeys.keyName("", command: false, shift: false, option: false, control: false) == "none")
    }
}
