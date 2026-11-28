import MacMoshKit
import SwiftUI

/// The menu: the notice line, the rows `MenuLines.rows` gives, Open MacMosh and Quit. It observes only
/// `MenuOnScreen`, which changes when `HoldStill` lets a different menu through (issue #107). Every
/// choice about a row is made in `MenuRow`, where it is tested; this only draws it.
struct MenuContent: View {
    @ObservedObject var screen: MenuOnScreen
    let actions: MenuActionRunner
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

    /// Does what a line or a row asks, then checks again. `click` says which, for the log.
    private func run(_ action: MenuAction, _ row: MenuRow, _ click: MenuClick) {
        #if DEBUG
        SampleMenu.rowRan(row.id)   // a sample menu's log line for CI (issue #113); nothing otherwise
        #endif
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
    /// TRIAL ONLY (look/7-trial): the menu's top level is split into blocks with section titles and marks;
    /// a submenu's rows are drawn as before.
    var topLevel = true

    var body: some View {
        if topLevel {
            ForEach(TrialBlock.split(rows)) { block in
                if let separator = block.separator {
                    MenuRowView(row: separator, mark: nil, run: run)
                } else if let title = block.title {
                    Section {
                        ForEach(block.rows) { row in MenuRowView(row: row, mark: block.mark(row), run: run) }
                    } header: {
                        Text(verbatim: title)
                    }
                } else {
                    ForEach(block.rows) { row in MenuRowView(row: row, mark: block.mark(row), run: run) }
                }
            }
        } else {
            ForEach(rows) { row in MenuRowView(row: row, mark: nil, run: run) }
        }
    }
}

/// TRIAL ONLY: the top level's rows between two separators (or one separator on its own). A block whose first row's
/// label holds " · " gets the words before it as its title and its first row the words after it.
struct TrialBlock: Identifiable {
    let id: String
    var separator: MenuRow?
    var title: String?
    var rows: [MenuRow]

    static func split(_ rows: [MenuRow]) -> [TrialBlock] {
        var blocks: [TrialBlock] = []
        var current: [MenuRow] = []
        func flush() {
            guard let first = current.first else { return }
            var block = TrialBlock(id: "block:\(first.id)", separator: nil, title: nil, rows: current)
            if let cut = first.label.range(of: " · ") {
                block.title = String(first.label[..<cut.lowerBound])
                block.rows[0].label = String(first.label[cut.upperBound...])
            }
            blocks.append(block)
            current = []
        }
        for row in rows {
            if row.kind == .separator {
                flush()
                blocks.append(TrialBlock(id: "sep:\(row.id)", separator: row, title: nil, rows: []))
            } else {
                current.append(row)
            }
        }
        flush()
        return blocks
    }

    /// The state line of a titled block, and a desk's own row (`desk:<workhorse>:<desk>`), get a mark.
    func mark(_ row: MenuRow) -> TrialMark? {
        if title != nil, row.id == rows.first?.id { return TrialMark.state(words: row.label) }
        let parts = row.id.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 3, parts[0] == "desk" { return TrialMark.desk(label: row.label) }
        return nil
    }
}

/// One row, as `MenuRows` drew it before the trial; with a mark, its label is a `Label` with the mark as its icon.
struct MenuRowView: View {
    let row: MenuRow
    let mark: TrialMark?
    let run: @MainActor (MenuAction, MenuRow, MenuClick) -> Void

    var body: some View {
        switch row.kind {
        case .separator:
            Divider()
        case .text:
            label
        case .button(let action):
            Button { run(action, row, .line) } label: { label }
        case .submenu(let lines, nil):
            Menu { MenuRows(rows: lines, run: run, topLevel: false) } label: { label }
        case .submenu(let lines, let primary?):
            Menu { MenuRows(rows: lines, run: run, topLevel: false) } label: { label } primaryAction: {
                run(primary, row, .row)
            }
        }
    }

    /// TRIAL ONLY: with MACMOSH_TRIAL_PLAIN_LABEL set, a marked row keeps the menu's default label style, so a run
    /// can show what macOS does to the picture when the app does not ask to keep it.
    private static let plainLabel = ProcessInfo.processInfo.environment["MACMOSH_TRIAL_PLAIN_LABEL"] != nil

    @ViewBuilder private var label: some View {
        if let mark, Self.plainLabel {
            Label { Text(verbatim: row.label) } icon: { Image(nsImage: TrialMarks.image(mark)) }
        } else if let mark {
            Label { Text(verbatim: row.label) } icon: { Image(nsImage: TrialMarks.image(mark)) }
                .labelStyle(.titleAndIcon)
        } else {
            Text(verbatim: row.label)
        }
    }
}
