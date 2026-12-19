import AppKit
import MacMoshKit

/// Takes the View and Help menus out of MacMosh's menu bar (Gate A3, issue #241; the owner chose on 7 December 2026 to
/// remove both). `AppCommands` replaces their groups with nothing, and GitHub's run printed the bar as
/// `MacMosh File Edit View Window Help` with an empty View and an empty Help on macOS 15 and 26.
///
/// SwiftUI documents no way to take a top-level menu out of the bar. CommandGroup `init(replacing:addition:)`: "A value
/// describing the complete replacement of the contents of the indicated group with the given views." (regular-app
/// design [S25]); `commandsRemoved()`: "Removes all commands defined by the modified scene." (regular-app design
/// [S48]). No page says whether a menu whose groups are all replaced keeps its title, or whether SwiftUI rebuilds the
/// main menu over a change made through AppKit.
///
/// - Hidden, not deleted. The app did not make these items (SwiftUI builds the menu bar from the scene's commands), so
///   it treats the list of top-level items as SwiftUI's and leaves it as it is; no page says what SwiftUI does when an
///   item it made is gone. Hiding sets one property of the item and takes nothing out of the menu's items. Apple,
///   NSMenuItem `isHidden`: "Hidden menu items (or items with a hidden superitem) do not appear in a menu and do not
///   participate in command key matching." (regular-app design [S44]). The bar is `NSApp.mainMenu`: "The app’s main
///   menu bar." (regular-app design [S45]).
/// - The Help menu stays the app's `helpMenu`. Apple: "When the value is `nil`, AppKit installs Spotlight menu items on
///   the menu of its choosing. To suppress Spotlight help items altogether, specify a menu that doesn’t appear on the
///   menu bar." (regular-app design [S46]). So the item titled Help keeps its menu as `helpMenu`, and the item holding
///   `helpMenu` is hidden whatever its title. This reads a menu whose top-level item is hidden as one that "doesn’t
///   appear on the menu bar"; no page says so in those words.
/// - Looked at again each time AppKit finishes updating its windows (`AppDelegate`,
///   `NSApplication.didUpdateNotification`, "Posted at the end of the updateWindows() method", regular-app design
///   [S47]). Apple, `updateWindows()`: "This method is invoked automatically in the main event loop after each event
///   when running in `NSDefaultRunLoopMode` or `NSModalRunLoopMode`. This method is not invoked automatically when
///   running in `NSEventTrackingRunLoopMode`." (regular-app design [S49]). So the app looks again after each event in
///   the default and modal run-loop modes, and not while the event-tracking mode runs. No page says whether SwiftUI
///   later shows the items again, makes new ones, or assigns a new main menu; one observer covers all three. The cost
///   is reading the bar's handful of items after each such event, and writing only when one of the two is showing.
///
/// Debug builds write `main menu hid: View, Help` (`MenuLog.mainMenuHid`) each time a call hides an item. The picture
/// run counts these lines, which shows whether SwiftUI brings the menus back.
@MainActor enum MainMenuTrim {
    static func apply() {
        guard let bar = NSApp.mainMenu else { return }
        let items = bar.items
        // Read the way `WindowKeysMonitor.summary` reads a top-level title.
        let titles = items.map { $0.submenu?.title ?? $0.title }
        let helpIndex = NSApp.helpMenu.flatMap { help in items.firstIndex { $0.submenu === help } }
        if let index = helpIndex ?? titles.firstIndex(of: "Help"), let help = items[index].submenu,
           NSApp.helpMenu !== help {
            NSApp.helpMenu = help
        }
        let showing = AppMenuWords.menusToHide(titles: titles, helpIndex: helpIndex).filter { !items[$0].isHidden }
        for index in showing { items[index].isHidden = true }
        #if DEBUG
        if !showing.isEmpty { MenuLog.write(MenuLog.mainMenuHid(showing.map { titles[$0] })) }
        #endif
    }
}
