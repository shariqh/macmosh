import MacMoshKit
import SwiftUI

/// MacMosh's own menu bar (regular-app design 1.2, Question Q10). Apple says an accessory app, which MacMosh was,
/// "doesn’t appear in the Dock and doesn’t have a menu bar" (regular-app design [S3]), and a regular app is "an
/// ordinary app that appears in the Dock and may have a user interface" (regular-app design [S2]); design 1.2 reads
/// the two as a regular app getting a menu bar of its own. These are the only items MacMosh puts in it or takes out
/// of it. Apple, CommandGroup `init(replacing:addition:)`: "A value describing the complete replacement of the
/// contents of the indicated group with the given views." (regular-app design [S25]).
///
/// - The app menu: About MacMosh (Question Q7) and Settings… (Command-comma) open the window on Settings, at its About
///   section for About; Quit MacMosh quits for real and has no key, because Command-Q hides (rule 6, Question Q5).
///   Apple: `appTermination` "By default, this group includes the following command in macOS: Quit App"
///   (regular-app design [S25]); replacing it takes Command-Q off the Quit item, so the key reaches no menu item and
///   the key monitor reads it (`WindowKeysMonitor`, approach 3.1 A).
/// - File holds only Close, on Command-W, which closes the window under the rule Command-W follows
///   (`WindowKeysMonitor.closeWindow()`, design 3.4). Under the same rule the item is off: it is on only while the
///   MacMosh window is the active scene and no form or Remove confirmation is open on it and no desk is being made
///   (`CloseButton`).
/// - New, Import and Export, Print, the Help item, and the sidebar and toolbar items are replaced with nothing: MacMosh
///   has no documents, no full-screen layout, no toolbar, no sidebar that hides and no help book (design 1.2).
///   Apple's pages do not say whether SwiftUI then drops a View menu left empty, or what the Help menu shows with no
///   help item (regular-app design [S25], risk 15). GitHub's run showed both kept in the bar, empty, on macOS 15 and
///   26 (Gate A3); `MainMenuTrim` hides the two.
/// - Hide MacMosh, Hide Others and Show All (`appVisibility`), the Edit menu and the Window menu stay SwiftUI's.
struct AppCommands: Commands {
    let board: BoardOnScreen

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            OpenWindowButton(title: AppMenuWords.about, before: { board.askAbout() })
        }
        CommandGroup(replacing: .appSettings) {
            OpenWindowButton(title: AppMenuWords.settings, before: { board.ask(.settings) })
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .appTermination) {
            Button(AppMenuWords.quit) { NSApp.terminate(nil) }
        }
        CommandGroup(replacing: .saveItem) {
            CloseButton()
                .keyboardShortcut("w")
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .importExport) {}
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .help) {}
        CommandGroup(replacing: .sidebar) {}
        CommandGroup(replacing: .toolbar) {}
    }
}

/// Whether File > Close would close the window now: `WindowKeys.closes` for the MacMosh window, which the window's
/// root view publishes for its scene (`MainWindow`). Apple, `focusedSceneValue(_:_:)`: "Modifies this view by
/// injecting a value that you provide for use by other views whose state depends on the focused scene."; "Use this
/// method instead of focusedValue(_:_:) for values that must be visible regardless of where focus is located in the
/// active scene." (regular-app design [S56]).
struct WindowClosesKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var windowCloses: Bool? {
        get { self[WindowClosesKey.self] }
        set { self[WindowClosesKey.self] = newValue }
    }
}

/// File > Close: on exactly when the MacMosh window is the active scene and `WindowKeys.closes` is true for it (design
/// 3.4, rule 5); its action is `WindowKeysMonitor.closeWindow()`. Apple, `FocusedValue`: "A property wrapper for
/// observing values from the focused view or one of its ancestors." (regular-app design [S57]); `disabled(_:)`: "Adds a
/// condition that controls whether someone can interact with this view." (regular-app design [S58]). No value, when
/// no MacMosh window is the active scene, means off.
///
/// Apple's pages do not say what `@FocusedValue` reads while a sheet on the window has the keyboard, or that
/// `disabled(_:)` on a command's button greys the menu item. With `!= true`, a missing value while a sheet is open
/// gives the wanted state too. The picture run's two File > Close checks and the owner's sitting show it.
struct CloseButton: View {
    @FocusedValue(\.windowCloses) private var closes

    var body: some View {
        Button(AppMenuWords.close) { WindowKeysMonitor.shared.closeWindow() }
            .disabled(closes != true)
    }
}

/// A menu item that runs `before`, then showMacMosh, reading openWindow from its own environment [S8].
///
/// Apple, OpenWindowAction: "Use the openWindow environment value to get the instance of this structure for a given
/// Environment." (regular-app design [S8]). A view reads it, so each item that opens the window is a view of its own.
/// `before` asks the window for its page first (`BoardOnScreen.ask`), as the M's lines do: a window watching gets the
/// ask at once, and one opened by `showMacMosh` gets it when it starts watching.
struct OpenWindowButton: View {
    let title: String
    let before: @MainActor () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            before()
            showMacMosh(openWindow)
        } label: {
            Text(verbatim: title)
        }
    }
}
