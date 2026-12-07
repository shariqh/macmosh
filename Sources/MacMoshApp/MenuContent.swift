import MacMoshKit
import SwiftUI

/// The menu: the notice line, the rows `MenuLines.rows` gives (look step 7: one line per Mac, its desks under it),
/// the update line while an update is offered, Open MacMosh and Quit. It observes only
/// `MenuOnScreen`, which changes when `HoldStill` lets a different menu through (issue #107). Every
/// choice about a row is made in `MenuRow`, where it is tested; this only draws it.
struct MenuContent: View {
    @ObservedObject var screen: MenuOnScreen
    let actions: MenuActionRunner
    /// Asks the window for that Mac's page (`BoardOnScreen.ask`), for a state line's click (look step 7).
    let showPage: @MainActor (String) -> Void
    /// Asks the window for the Settings page at its About panel, for the update line (`BoardOnScreen.askAbout`, issue
    /// #231).
    let showSettings: @MainActor () -> Void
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
            // `Update to 1.1.0…` while an update is offered, the only sign outside Settings (in-app updates design,
            // section 1); it opens the window on Settings, at the About panel where the update rows are, as a state
            // line opens its Mac's page.
            if let update = screen.shown.update {
                Button { showSettings(); openMacMosh() } label: { Text(verbatim: update) }
            }
            // A plain button like Quit, not a line of the menu's model, so the menu's lines and the log's
            // "lines=" count do not change (main window design 7.2).
            Button { openMacMosh() } label: { Text(verbatim: WindowWords.openLine) }
            // A real quit through `terminate(_:)` (regular-app design rule 7), with no ⌘Q beside it: Command-Q hides
            // MacMosh (rule 6), so the line no longer shows it (Question Q8).
            Button(AppMenuWords.quit) { NSApplication.shared.terminate(nil) }
        }
        // No `onAppear` here: macOS runs it once, when the app starts, not each time the menu
        // opens (seen on the first run, Task 20). The label in `MacMoshApp` hears the menu open.
    }

    /// Opens the MacMosh window the way every way of opening it from MacMosh's own items does (`showMacMosh`).
    private func openMacMosh() {
        showMacMosh(openWindow)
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

/// Shows MacMosh again if it is hidden [S12], opens the window or brings it forward [S4], and asks to come forward,
/// which "doesn't guarantee app activation" [S26]. Every way of opening the window from MacMosh's own items uses it
/// (design 1.2).
///
/// In the order of design 1.2, "first shows MacMosh again if it is hidden": Apple, `unhide(_:)`: "Restores hidden
/// windows to the screen and makes the receiver active." (regular-app design [S12]). Then a minimized window comes
/// back out of the Dock: Apple's pages on the window and on `openWindow` (regular-app design [S4][S8]) do not say
/// whether opening it does that, so the function does it itself (`bringBackMinimizedWindow()`, regular-app design
/// [S36]). Then the window: Apple, Window: "If the window is already open when you call this action, the action
/// brings the open window to the front." (regular-app design [S4]); OpenWindowAction: "If the targeted scene is a
/// Window, the system orders it to the front." (regular-app design [S8]). Apple does not say whether ordering the
/// window to the front also makes the app active, so it then asks: NSApplication `activate()`: "Use this method to
/// request app activation; calling this method doesn’t guarantee app activation." (regular-app design [S26]).
/// Whether MacMosh comes in front of the terminal on a real Mac is for the owner's sitting (regular-app design 7.3).
///
/// It first writes `MenuLog.showing(hidden:active:)`, what it found, because the picture run of 7 December 2026 in two
/// of about 63 tries found the app not active about 3 seconds after this ran, and the log could not say why
/// (regular-app design, notes from building). Apple, `isActive`: "A Boolean value indicating whether this is the
/// active app."; `isHidden`: "A Boolean value indicating whether the app is hidden." (regular-app design [S54][S55]).
///
/// Between opening the window and asking to come forward, it orders the window to the front of its level itself
/// (issue #265). Apple: "In macOS 14, app activation is driven by user intent. It is treated by the system as a request
/// and is not always guaranteed to be honored or to succeed." (regular-app design [S61]). When macOS did not grant the
/// request, a window already open behind another app's window stayed there: on the owner's Mac, and in issue #265's
/// probe on GitHub's macOS 15 and 26 runners with the request left out (0 of 5 in front, 5 of 5 with the order).
/// `orderFrontRegardless()`: "Moves the window to the front of its level, even if its application isn’t active,
/// without changing either the key window or the main window." (regular-app design [S62]). So when macOS does not
/// grant the request, the window is in front but not key; a click in it makes MacMosh active, as the picture runs show
/// at every start (the driver's click on the title bar, then app_state's active=true). The window is
/// found as `bringBackMinimizedWindow()` finds it (`orderMacMoshWindowFront(look:)`); the request is sent at once and
/// does not wait for it.
///
/// In debug builds only, with `MACMOSH_SAMPLE_NO_ACTIVATE` set to `1`, it leaves the request out and logs
/// `MenuLog.showNoActivate`: CI's stand-in for a request macOS does not grant, which GitHub's runners never showed.
@MainActor func showMacMosh(_ openWindow: OpenWindowAction) {
    MenuLog.write(MenuLog.showing(hidden: NSApp.isHidden, active: NSApp.isActive))
    if NSApp.isHidden { NSApp.unhide(nil) }
    bringBackMinimizedWindow()
    openWindow(id: WindowWords.windowID)
    orderMacMoshWindowFront(look: 1)
    #if DEBUG
    if ProcessInfo.processInfo.environment["MACMOSH_SAMPLE_NO_ACTIVATE"] == "1" {
        MenuLog.write(MenuLog.showNoActivate)
        return
    }
    #endif
    NSApp.activate()
}

/// Orders the MacMosh window to the front of its level with `orderFrontRegardless()` (regular-app design [S62]), for
/// `showMacMosh`. The window is the one `bringBackMinimizedWindow()` finds: titled `WindowWords.title`, not a sheet.
/// When it is not there yet, it looks again on the main queue every 50 ms, at most 20 more times; look 1 is the first,
/// right after `openWindow` returned. In issue #265's probe the window was there at the first look in all 40 tries.
/// Nothing is logged when it is ordered; `MenuLog.showNoWindow` when the last look finds none.
@MainActor private func orderMacMoshWindowFront(look: Int) {
    if let window = NSApp.windows.first(where: { $0.title == WindowWords.title && $0.sheetParent == nil }) {
        window.orderFrontRegardless()
        return
    }
    guard look < 21 else {
        MenuLog.write(MenuLog.showNoWindow)
        return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) {
        MainActor.assumeIsolated { orderMacMoshWindowFront(look: look + 1) }
    }
}

/// Brings the MacMosh window back out of the Dock when it is minimized; nothing otherwise. The one lookup of the
/// window that `showMacMosh` and the reopen handler (`AppDelegate`) share: the window titled `WindowWords.title`, the
/// title CI's tools and the key monitor find it by, that is not a sheet (no `sheetParent`). Apple, NSWindow
/// `isMiniaturized`: "A Boolean value that indicates whether the window is minimized."; `deminiaturize(_:)`: "Invoke
/// this method to programmatically deminimize a minimized window in the Dock." (regular-app design [S36]).
@MainActor func bringBackMinimizedWindow() {
    guard let window = NSApp.windows.first(where: { $0.title == WindowWords.title && $0.sheetParent == nil }),
          window.isMiniaturized else { return }
    window.deminiaturize(nil)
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
            Label { words } icon: { Image(nsImage: MenuMarkImage.image(for: mark)) }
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
