import AppKit
import MacMoshKit

/// The keys the app handles itself: the window's editing keys and Command-W (issue #147), while the MacMosh window or
/// a sheet on it has the keyboard, and Command-Q, the app's own key, whenever MacMosh is the active app (regular-app
/// design rule 6). Every rule is in `WindowKeys`, where it is tested; this only reads the key press and asks
/// `WindowKeys`. Then it sends an editing key's standard action to the first responder, closes the window for
/// Command-W through `closeWindow()`, which File > Close uses too, and hides the app for Command-Q.
///
/// Why not the main menu (way A). Apple's Event Handling Guide, "Handling Key Events" (archived,
/// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/HandlingKeyEvents/HandlingKeyEvents.html),
/// says "If no object in the view hierarchy handles the key equivalent, NSApp then sends performKeyEquivalent: to
/// the menus in the menu bar." On GitHub's macOS 15 and 26 runners the app already had a main menu, SwiftUI's,
/// whose Edit menu sends `undo:`, `redo:`, `cut:`, `copy:`, `paste:` and `selectAll:` on Command-Z, Shift-Command-Z,
/// X, C, V and A (run 45541029198). A posted Command-V still left a field empty, and so it did with the same items
/// added by the app (run 45543907012), while the menu bar on screen stayed Finder's. Apple,
/// `NSApplication.ActivationPolicy.accessory`
/// (https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory), says the
/// app "doesn't appear in the Dock and doesn't have a menu bar", but no Apple page says whether such an app sends
/// key equivalents to its main menu. The keys are taken here because of what those two CI runs showed.
///
/// Apple, NSEvent `addLocalMonitorForEvents(matching:handler:)` (macOS 10.6,
/// https://developer.apple.com/documentation/appkit/nsevent/addlocalmonitorforevents(matching:handler:)): "Installs
/// an event monitor that receives copies of events the system posts to this app prior to their dispatch." and "Your
/// handler will not be called for events that are consumed by nested event-tracking loops such as control tracking,
/// menu tracking, or window dragging". So with the menu-bar menu open these keys do nothing new, and another app's
/// keys never come here.
///
/// 2026-12-06 (issue #241): MacMosh is a regular app now, "an ordinary app that appears in the Dock and may have a
/// user interface" (regular-app design [S2]), with a menu bar of its own (`AppCommands`). Apple's pages still do not
/// say whether the Edit menu's key equivalents then reach the fields, and only a CI run can show it (regular-app
/// design 3.4, risk 14), so the monitor stays, and the app starts it once it has finished launching (design 3.3). It
/// also reads Command-Q, which no menu item holds: the app menu's Quit MacMosh has no key (design 3.1 A). Whenever
/// MacMosh is the active app, with or without its window, Command-Q hides it (rule 6). Apple's sentence about nested
/// event-tracking loops, quoted above, still holds (regular-app design [S30]): while a menu is open, Command-Q does
/// nothing.
@MainActor final class WindowKeysMonitor {
    static let shared = WindowKeysMonitor()

    private var monitor: Any?
    /// Whether a desk is being made (`WindowActionRunner.making`); Command-W and File > Close close nothing then.
    private var making: () -> Bool = { false }

    /// Starts listening, once; the app calls it once it has finished launching (`AppStart`, regular-app design 3.3).
    /// Later calls only take the newest `making`. Command-Q acts whenever MacMosh is the active app; the other keys
    /// only while the MacMosh window or a sheet on it is the key window of the active app.
    func start(making: @escaping () -> Bool) {
        self.making = making
        guard monitor == nil else { return }
        // The monitor's handler runs on the main thread. Apple, `addLocalMonitorForEvents`: "only events that are
        // dispatched through the applications sendEvent(_:) method will be passed to your handler", and NSApplication
        // `sendEvent(_:)` (https://developer.apple.com/documentation/appkit/nsapplication/sendevent(_:)): "sendEvent(_:)
        // messages are sent from the main event loop (the run() method)." The event goes on as before (it is
        // returned) unless `perform` handled its press.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let press = Self.press(event)
            return MainActor.assumeIsolated { WindowKeysMonitor.shared.perform(press) } ? nil : event
        }
    }

    /// The key press as `WindowKeys` reads it. The key is matched by the text it gives with the modifiers applied
    /// (`characters`) when that is one character, and otherwise by `charactersIgnoringModifiers`, as before
    /// (`WindowKeys.matchText`, issue #263). Apple, NSEvent `characters`
    /// (https://developer.apple.com/documentation/appkit/nsevent/characters): "These characters are derived from a
    /// keyboard mapping that associates various key combinations with Unicode characters." and "This property is set
    /// to an empty string for dead keys, such as Option-e." Apple, NSEvent `charactersIgnoringModifiers`
    /// (https://developer.apple.com/documentation/appkit/nsevent/charactersignoringmodifiers): "The characters
    /// generated by a key event as if no modifier key (except for Shift) applies."
    ///
    /// Why. Under a layout whose keys type other letters, such as Russian, the plain text of the V key is "м" and
    /// Command-V matched nothing; under "Dvorak - QWERTY ⌘" it is the Dvorak letter, so a key could even do another
    /// key's action. Each layout's own data, read with `UCKeyTranslate` on macOS 27.3 on 15 December 2026 with no key
    /// pressed, gives the QWERTY letter with Command held under Russian, Greek, Hebrew, Arabic, Ukrainian and
    /// "Dvorak - QWERTY ⌘", and the same text with Command as without it under U.S., German, French and Dvorak, so
    /// those four do what they did before. Whether a real key press reports the same texts in these two properties is
    /// unverified.
    private nonisolated static func press(_ event: NSEvent) -> WindowKeys.Press {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let character = WindowKeys.matchText(characters: event.characters ?? "",
                                             ignoringModifiers: event.charactersIgnoringModifiers ?? "")
        return WindowKeys.Press(character: character,
                                command: flags.contains(.command), shift: flags.contains(.shift),
                                option: flags.contains(.option), control: flags.contains(.control))
    }

    /// Does what the press asks and says true, or says false when it is not the app's to handle now, and the key then
    /// goes on as before.
    private func perform(_ press: WindowKeys.Press) -> Bool {
        // Apple, NSApplication `isActive` (https://developer.apple.com/documentation/appkit/nsapplication/isactive):
        // "A Boolean value indicating whether this is the active app."
        guard let action = WindowKeys.action(for: press),
              WindowKeys.handles(action, active: NSApp.isActive, windowHasKeyboard: keyWindow() != nil)
        else { return false }
        switch action {
        case .hide:
            // Command-Q (regular-app design rule 6). The line is written first, so it is in the log however the hide
            // goes. Apple, `hide(_:)`: "Hides all the receiver’s windows, and the next app in line is activated."
            // (regular-app design [S12]). It never calls `terminate`, and the key is consumed, so it reaches nothing
            // else. Debug builds also write the main-menu line here, before the hide, so the menu can be read while the
            // window is closed, which Apple's pages on scene commands do not cover; the window run's check after
            // Command-Q with the window closed shows it.
            MenuLog.write(MenuLog.appHidden)
            #if DEBUG
            Self.logMainMenu()
            #endif
            NSApp.hide(nil)
            return true
        case .close:
            // Taken whenever `handles` let it through (the MacMosh window or a sheet on it has the keyboard), whether
            // or not `closeWindow()` closes anything, so with a form open or a desk being made Command-W stays silent
            // (design 3.4). File > Close is off then (`CloseButton`), and Apple's pages read for the regular-app design
            // do not say what a key press does when its menu item is disabled, so the key never gets that far.
            closeWindow()
            return true
        default:
            guard let item = WindowKeys.items.first(where: { $0.action == action }) else { return false }
            // Apple, NSApplication `sendAction(_:to:from:)`
            // (https://developer.apple.com/documentation/appkit/nsapplication/sendaction(_:to:from:)): "If aTarget is
            // nil, shared looks for an object that can respond to the message ... It begins with the first responder
            // of the key window." It returns false when nothing took it, and the key then goes on as before.
            return NSApp.sendAction(NSSelectorFromString(item.selector), to: nil, from: nil)
        }
    }

    /// File > Close's action: what Command-W does, under WindowKeys.closes. True when it asked the window to close
    /// (`performClose`), which the window may still refuse; false when it asked nothing.
    ///
    /// The window is the MacMosh window while it or a sheet on it has the keyboard (`keyWindow()`), the one Command-W
    /// closes; with none, nothing closes. Closing it hides the app: `AppDelegate` hides MacMosh when the window is
    /// about to close (regular-app design rule 5), so this does not hide it itself.
    @discardableResult func closeWindow() -> Bool {
        guard let found = keyWindow(), WindowKeys.closes(sheetOpen: found.sheetOpen, making: making())
        else { return false }
        // Apple, NSWindow `performClose(_:)` (https://developer.apple.com/documentation/appkit/nswindow/performclose(_:)):
        // "Simulates the user clicking the close button by momentarily highlighting the button and then
        // closing the window."
        found.window.performClose(nil)
        return true
    }

    /// The MacMosh window, when it or a sheet on it (or a sheet on that sheet) has the keyboard, and whether a sheet
    /// is open on it. The window's title is always `WindowWords.title`, the one CI's tools find it by.
    private func keyWindow() -> (window: NSWindow, sheetOpen: Bool)? {
        guard let key = NSApp.keyWindow else { return nil }
        var window = key
        while let parent = window.sheetParent { window = parent }
        guard window.title == WindowWords.title else { return nil }
        return (window, window !== key || window.attachedSheet != nil)
    }

    // MARK: the log

    /// What the main menu holds: nil when there is none. Apple, NSApplication `mainMenu`
    /// (https://developer.apple.com/documentation/appkit/nsapplication/mainmenu): "The app's main menu bar."
    /// Each key is followed by its item's action: `cmd-v>paste:`. Top-level items that are hidden are left out, so the
    /// line says what the bar shows (`MainMenuTrim`). Apple, NSMenuItem `isHidden`: "Hidden menu items (or items with
    /// a hidden superitem) do not appear in a menu and do not participate in command key matching." (regular-app
    /// design [S44]).
    static func summary(_ menu: NSMenu?) -> [WindowKeys.MenuSummary]? {
        guard let menu else { return nil }
        return menu.items.filter { !$0.isHidden }.map { top in
            WindowKeys.MenuSummary(title: top.submenu?.title ?? top.title,
                                   keys: (top.submenu?.items ?? []).filter { !$0.keyEquivalent.isEmpty }.map { item in
                                       keyName(item) + (item.action.map { ">" + NSStringFromSelector($0) } ?? "")
                                   })
        }
    }

    /// An item's key as `WindowKeys.keyName` writes it. A capital letter as the key means Shift is part of it.
    private static func keyName(_ item: NSMenuItem) -> String {
        let mask = item.keyEquivalentModifierMask
        let key = item.keyEquivalent
        let capital = key.count == 1 && key != key.lowercased()
        return WindowKeys.keyName(key, command: mask.contains(.command), shift: mask.contains(.shift) || capital,
                                  option: mask.contains(.option), control: mask.contains(.control))
    }

    #if DEBUG
    /// Debug builds: one log line with what the main menu holds now, and another a moment later, once the app is
    /// active when the window has just opened. CI reads them (issue #147). It is also written at Command-Q, before the
    /// hide, so the menu can be read with the window closed; the second line then comes while the app is hidden.
    static func logMainMenu() {
        MenuLog.write(MenuLog.mainMenu(summary(NSApp.mainMenu)))
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            MenuLog.write(MenuLog.mainMenu(summary(NSApp.mainMenu)))
        }
    }
    #endif
}
