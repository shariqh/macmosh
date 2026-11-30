import MacMoshKit
import SwiftUI

/// The menu: the notice line, the rows `MenuLines.rows` gives (look step 7: one line per Mac, its desks under it),
/// Open MacMosh and Quit. It observes only
/// `MenuOnScreen`, which changes when `HoldStill` lets a different menu through (issue #107). Every
/// choice about a row is made in `MenuRow`, where it is tested; this only draws it.
struct MenuContent: View {
    @ObservedObject var screen: MenuOnScreen
    let actions: MenuActionRunner
    /// Asks the window for that Mac's page (`BoardOnScreen.ask`), for a state line's click (look step 7).
    let showPage: @MainActor (String) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            // What the last action said, until the next one.
            if let notice = screen.shown.notice {
                Text(verbatim: notice)
                Divider()
            }
            MenuRows(rows: screen.shown.menu.rows, run: run)
            Divider()
            // A plain button like Quit, not a line of the menu's model, so the menu's lines and the log's
            // "lines=" count do not change (main window design 7.2).
            Button { openMacMosh() } label: { Text(verbatim: WindowWords.openLine) }
            Button("Quit MacMosh") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        // No `onAppear` here: macOS runs it once, when the app starts, not each time the menu
        // opens (seen on the first run, Task 20). The label in `MacMoshApp` hears the menu open.
    }

    /// Opens the MacMosh window, or brings it to the front, then asks for the app to come forward.
    /// Apple, openWindow (macOS 13.0, https://developer.apple.com/documentation/swiftui/environmentvalues/openwindow):
    /// "If the targeted scene is a Window, the system orders it to the front." An app with no Dock icon
    /// is not made active by that, so: Apple, NSApplication `activate()` (macOS 14.0,
    /// https://developer.apple.com/documentation/appkit/nsapplication/activate()): "Use this method to
    /// request app activation; calling this method doesn't guarantee app activation." Whether it comes
    /// in front of the terminal on a real Mac is for the sitting (design, section 11).
    private func openMacMosh() {
        openWindow(id: WindowWords.windowID)
        NSApp.activate()
    }

    /// Does what a line or a row asks, then checks again. `click` says which, for the log. A state line's action
    /// asks the window for its Mac's page first, then opens the window (look step 7).
    private func run(_ action: MenuAction, _ row: MenuRow, _ click: MenuClick) {
        #if DEBUG
        SampleMenu.rowRan(row.id)   // a sample menu's log line for CI (issue #113); nothing otherwise
        #endif
        if let id = action.shownPage {
            showPage(id)
            openMacMosh()
        }
        let refresher = screen.refresher, actions = actions, title = row.title
        Task { await refresher.perform(action, title: title, from: click, using: actions) }
    }
}

/// A list of rows, keyed by their ids. A row that opens a submenu is a SwiftUI `Menu` inside the menu.
///
/// Apple, Menus and commands (https://developer.apple.com/documentation/swiftui/menus-and-commands):
/// "Create submenus by nesting Menu instances inside others".
/// Apple, Menu (https://developer.apple.com/documentation/swiftui/menu): "The primary action will be
/// performed when the user taps or clicks on the body of the control, and the menu presentation will
/// happen on a secondary gesture". On GitHub's macOS 15 and 26 runners (the `trial-submenus` branch,
/// posted pointer events, not a real trackpad), the pointer resting on such a row opened its submenu,
/// and a click on the row ran the primary action and closed the menu. A `Text` row was grey and a
/// click on it did nothing. None of this has been tried in MacMosh itself on a real Mac yet.
struct MenuRows: View {
    let rows: [MenuRow]
    /// The row's own click (a submenu row's primary action) is `.row`; every other click is `.line`.
    let run: @MainActor (MenuAction, MenuRow, MenuClick) -> Void

    var body: some View {
        ForEach(rows) { row in
            switch row.kind {
            case .separator:
                Divider()
            case .text:
                MenuRowLabel(row: row)
            case .button(let action):
                Button { run(action, row, .line) } label: { MenuRowLabel(row: row) }
            case .submenu(let lines, nil):
                Menu { MenuRows(rows: lines, run: run) } label: { MenuRowLabel(row: row) }
            case .submenu(let lines, let primary?):
                Menu { MenuRows(rows: lines, run: run) } label: { MenuRowLabel(row: row) } primaryAction: {
                    run(primary, row, .row)
                }
            }
        }
    }
}

/// A row's words, with its mark in front when it has one (look step 7 after the owner's look, issue 200), and grey
/// when the model says so. Every choice is `MenuRow`'s.
///
/// Apple, Label (macOS 11.0, https://developer.apple.com/documentation/swiftui/label): "A standard label for user
/// interface items, consisting of an icon with a title." The macOS 27 release notes
/// (https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes), SwiftUI: "Use the
/// labelStyle(_:) view modifier with the .titleAndIcon style to indicate that a menu item Label's icon should always
/// be shown". The trial on look/7-trial showed a `Label`'s picture in this menu on GitHub's macOS 15, 26 and 27 runners,
/// and that on macOS 27 with the macOS 27 SDK it shows only with `.titleAndIcon`. The marks are not template images,
/// so macOS draws their own colours; whether it does in this menu is what CI's pictures show.
struct MenuRowLabel: View {
    let row: MenuRow

    var body: some View {
        if let mark = row.mark {
            Label { words } icon: { Image(nsImage: MenuMarkImage.image(for: mark, words: row.markWords)) }
                .labelStyle(.titleAndIcon)
        } else {
            words
        }
    }

    /// Apple, HierarchicalShapeStyle.secondary (https://developer.apple.com/documentation/swiftui/hierarchicalshapestyle/secondary):
    /// "A shape style that maps to the second level of the current content style." Whether a menu line keeps it is
    /// what CI's pictures show.
    @ViewBuilder private var words: some View {
        if row.isDimmed {
            Text(verbatim: row.label).foregroundStyle(.secondary)
        } else {
            Text(verbatim: row.label)
        }
    }
}

/// The words VoiceOver says for the menu's lines (look step 7 after the owner's look, issue 200), set on AppKit's
/// items each time the menu opens, because SwiftUI's `accessibilityLabel(_:)` on a line did not change what CI's
/// runners read for it (Menu pictures run 46490171119). Which item gets which words is `MenuLines.spokenWords`.
/// Apple, NSMenuItem (https://developer.apple.com/documentation/appkit/nsmenuitem) conforms to NSAccessibilityProtocol;
/// setAccessibilityLabel(_:) (macOS 10.10, https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/setaccessibilitylabel(_:)):
/// "Sets a short description of the accessibility element."
@MainActor enum MenuSpokenWords {
    static func apply(_ lines: MenuLines, to menu: NSMenu) {
        let items = menu.items
        let words = lines.spokenWords(forItemTitles: items.map(\.title))
        for (index, spoken) in words {
            items[index].setAccessibilityLabel(spoken)
        }
        #if DEBUG
        // For CI's reading (look step 7): whether the words found their items.
        MenuLog.write("menu spoken words: \(words.count) of \(items.count) items")
        #endif
    }
}
