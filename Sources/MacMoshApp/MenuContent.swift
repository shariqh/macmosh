import MacMoshKit
import SwiftUI

/// The menu: the notice line, the groups `MenuLines.groups` gives (look step 7: each Mac's lines under its name),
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
            MenuGroups(groups: screen.shown.menu.groups, run: run)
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

/// The menu's top level as `MenuLines.groups` gives it (look step 7, issue 200): a lone row as `MenuRows` draws it, and
/// each Mac's rows in a `Section` with its name as the header. Apple, Section `init(content:header:)` (macOS 10.15,
/// https://developer.apple.com/documentation/swiftui/section/init(content:header:)): "Creates a section with a header
/// and the provided section content." Apple's page does not say what a Section becomes in a `MenuBarExtra` menu; on
/// GitHub's macOS 15, 26 and 27 runners (the trial on look/7-trial, runs 46167870382 and 46172380877) the header
/// was a small grey caption with the Mac's name.
struct MenuGroups: View {
    let groups: [MenuGroup]
    let run: @MainActor (MenuAction, MenuRow, MenuClick) -> Void

    var body: some View {
        ForEach(groups) { group in
            switch group {
            case .row(let row):
                MenuRows(rows: [row], run: run)
            case .section(let title, let rows):
                Section {
                    MenuRows(rows: rows, run: run)
                } header: {
                    Text(verbatim: title.label)
                }
            }
        }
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
            case .text, .sectionTitle:
                Text(verbatim: row.label)
            case .button(let action):
                Button { run(action, row, .line) } label: { Text(verbatim: row.label) }
            case .submenu(let lines, nil):
                Menu { MenuRows(rows: lines, run: run) } label: { Text(verbatim: row.label) }
            case .submenu(let lines, let primary?):
                Menu { MenuRows(rows: lines, run: run) } label: { Text(verbatim: row.label) } primaryAction: {
                    run(primary, row, .row)
                }
            }
        }
    }
}
