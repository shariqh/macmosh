import MacMoshKit
import SwiftUI

/// A regular app (regular-app design rule 1): "an ordinary app that appears in the Dock and may have a user interface"
/// (regular-app design [S2]), with its own menu bar, the MacMosh window, which opens at launch, and the M, an extra in
/// the menu bar that a person may remove (rule 9). `App/Info.plist` has no `LSUIElement` key.
@main
struct MacMoshApp: App {
    /// The only object the app and the menu observe: the menu on screen and its notice, and whether the M is in the
    /// menu bar (issue #107).
    /// The refresher it follows publishes more, for the main window, and none of that reaches the menu.
    @StateObject private var screen: MenuOnScreen
    /// Keeps the app running when its last window closes, and runs `AppStart`'s work once launching is done; see
    /// `AppDelegate`.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    /// The window's own object, which only the window's views observe. It is not a state object of the
    /// app, so a new board never makes the app's scenes, and with them the menu, draw again.
    private let board: BoardOnScreen
    private let actions: MenuActionRunner
    /// The window's New desk, Rename and Remove (step 4). The app's, so an action started just before the
    /// window closes still finishes.
    private let forms: WindowActionRunner
    /// The Settings page's saves (issue 157), the app's like `forms`.
    private let settings: SettingsRunner
    /// The in-app updates (issue #231): the Settings page's About rows and the menu's update line follow it.
    private let updates: UpdateController

    init() {
        MenuLog.write(MenuLog.started(version: MacMoshInfo.version))
        #if DEBUG
        // Debug builds only (issue #113): a sample menu for CI's pictures, with no workhorse checked.
        if let name = SampleMenu.requested {
            guard let sample = SampleRun.named(name) else {
                FileHandle.standardError.write(Data("MacMosh: no sample menu is named \(name)\n".utf8))
                exit(64)
            }
            MenuLog.write(sample.startedLine)
            SampleMarkSheet.writeIfAsked()
            let refresher = sample.refresher
            // The sample's updater, made with its own start-up result; a sample never runs `UpdateStartup`.
            updates = sample.updates
            // Made before the runner, which is handed it: the box and the M start from the sample's own settings.
            let sampleStore = WorkhorseStore(paths: sample.settingsPaths)
            let sampleInMenuBar = AppSettings.inMenuBar(in: sampleStore)
            let menuScreen = MenuOnScreen(refresher: refresher, inMenuBar: sampleInMenuBar)
            menuScreen.follow(updateOffers: sample.updates.$menuOffer)
            _screen = StateObject(wrappedValue: menuScreen)
            let sampleBoard = BoardOnScreen(refresher: refresher, load: sample.load)
            board = sampleBoard
            actions = sample.actions
            let sampleForms = WindowActionRunner(refresher: refresher, commands: sample.ssh, paths: sample.paths,
                                                 menuActions: sample.actions)
            forms = sampleForms
            // The sample's stand-in store, never the person's saved list or settings.
            settings = Self.settingsRunner(sampleStore, board: sampleBoard, loginItem: sample.loginItem,
                                           showsInMenuBar: sampleInMenuBar,
                                           setInMenuBar: { [menuScreen] on in menuScreen.setInMenuBar(on) })
            // A sample checks every second and its check takes most of one, so a background check asked for while
            // another runs would keep that one's loop going (`MenuRefresher.refresh` runs one more for every ask),
            // and a window action whose check owns the loop would wait for its result line behind them (look step 1,
            // pull request 173: the result of New desk and Start again came a minute late on macOS 26). So the
            // sample's next background check waits until none runs. The app's own checks are 30 seconds apart.
            let samplePause: @Sendable (Duration) async -> Void = { _ in
                try? await Task.sleep(for: SampleMenu.lookEvery)
                // At most ten seconds, so a check that never ends cannot stop the background checks.
                for _ in 0..<100 {
                    guard await MainActor.run(body: { refresher.isRefreshing }) else { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            AppStart.whenLaunched(Self.launchWork(refresher: refresher, updates: sample.updates, forms: sampleForms,
                                                  pause: samplePause))
            return
        }
        #endif
        // In-app updates design 4.5: what an update left behind is met once, before anything about updates is shown.
        // A way back that swapped the old app in again quits here, before any interface exists.
        let runningVersion = UpdateVersion(MacMoshInfo.version)!
        let bundleID = Bundle.main.bundleIdentifier ?? MacMoshInfo.bundleID
        let startup = UpdateStartup(
            paths: Paths.standard(), runningApp: Bundle.main.bundleURL, runningVersion: runningVersion,
            bundleID: bundleID, renamer: SystemRenamer(), launcher: ProcessWaiterLauncher(),
            installedIsRunning: { url in
                NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains {
                    $0.processIdentifier != getpid()
                        && $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path
                }
            }).run()
        if startup == .quit {
            MenuLog.write(MenuLog.quitting)
            exit(0)
        }
        // The menu's object and the window's follow this one refresher. That relies on `@main` making the app once:
        // each init hands `AppStart` its own launch work, so a second init would start a second refresher's checks
        // loop and a second update schedule, and with it a second automatic update check.
        let refresher = MenuRefresher.standard()
        let realBoard = BoardOnScreen(refresher: refresher, load: { try WorkhorseStore(paths: Paths.standard()).load() })
        board = realBoard
        actions = MenuActionRunner(
            macmoshPath: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/macmosh").path,
            tabs: AppTabs(),
            runner: ProcessRunner(),
            records: TabRecordStore(paths: Paths.standard()))
        let realForms = WindowActionRunner(refresher: refresher, commands: ProcessRunner(), paths: Paths.standard(),
                                           menuActions: actions)
        forms = realForms
        // Before the runner, which is handed it (regular-app design 3.5): the saved setting, on when the file is
        // absent or unreadable (rule 15).
        let realStore = WorkhorseStore(paths: Paths.standard())
        let realInMenuBar = AppSettings.inMenuBar(in: realStore)
        let menuScreen = MenuOnScreen(refresher: refresher, inMenuBar: realInMenuBar)
        settings = Self.settingsRunner(realStore, board: realBoard, loginItem: SystemLoginItem(),
                                       showsInMenuBar: realInMenuBar,
                                       setInMenuBar: { [menuScreen] on in menuScreen.setInMenuBar(on) })
        let realUpdates = UpdateController(
            parts: .standard(installedApp: Bundle.main.bundleURL, runningVersion: runningVersion, bundleID: bundleID,
                             paths: Paths.standard(),
                             automatic: { AppSettings.checksAutomatically(in: WorkhorseStore(paths: Paths.standard())) },
                             windowBusy: { realForms.anyActionRunning },
                             open: { NSWorkspace.shared.open($0) },
                             quit: { NSApplication.shared.terminate(nil) }),
            startup: startup)
        updates = realUpdates
        menuScreen.follow(updateOffers: realUpdates.$menuOffer)
        _screen = StateObject(wrappedValue: menuScreen)
        AppStart.whenLaunched(Self.launchWork(refresher: refresher, updates: realUpdates, forms: realForms,
                                              pause: { try? await Task.sleep(for: $0) }))
        #if DEBUG
        // GitHub's runner only (regular-app design 7.2, risk 8): one real registration of the login item, to show what an
        // ad hoc build gets from `SMAppService.mainApp`. It runs only when the variable is exactly `1`, only on the real
        // path (a sample never reaches this line, rule 14), and never on a person's Mac: nobody sets the variable there,
        // and a release build does not contain this code. After the launch work above, in the same launch order.
        if ProcessInfo.processInfo.environment["MACMOSH_LOGIN_TRIAL"] == "1" {
            AppStart.whenLaunched { Self.loginTrial(SystemLoginItem()) }
        }
        #endif
    }

    /// What the app starts once it has finished launching (regular-app design 3.3), in this order: the activation-policy
    /// line, the key reader, the checks, the update schedule. They were tied to views before: the checks and the update
    /// schedule were `.task`s on the M's label, and the key reader started when the window first appeared. Apple: "If
    /// the task doesn’t finish before SwiftUI removes the view or the view changes identity, SwiftUI cancels the task"
    /// (regular-app design [S28]); a person may now remove the M (rule 9), and a start may show no window. Started here
    /// they are tied to no view, and they run until the app stops.
    ///
    /// The two synchronous parts come first. The policy line says what the app finished launching as. The key reader
    /// is installed inside `applicationDidFinishLaunching(_:)`, which Apple says runs "before it has processed any
    /// events" (regular-app design [S32]), so the first key press already finds it. The checks and the update
    /// schedule each start in a task of their own, on the main actor, as the label's `.task`s did.
    private static func launchWork(refresher: MenuRefresher, updates: UpdateController, forms: WindowActionRunner,
                                   pause: @escaping @Sendable (Duration) async -> Void) -> @MainActor () -> Void {
        {
            MenuLog.write(MenuLog.activationPolicy(AppPolicy(NSApp.activationPolicy())))
            // Paste, copy, cut, select all, undo, redo and Command-W in the window (issue #147), and Command-Q, which
            // hides the app (regular-app design rule 6).
            WindowKeysMonitor.shared.start(making: { !forms.making.isEmpty })
            // The checks follow the schedule in `PollSchedule`.
            Task { await refresher.runInBackground(sleep: pause) }
            // The automatic update check's schedule (in-app updates design 4.1): a look 30 seconds after the start,
            // then every hour.
            Task { await updates.runSchedule(sleep: { try? await Task.sleep(for: $0) }) }
        }
    }

    #if DEBUG
    /// The runner's one real registration (regular-app design 7.2, risk 8): `register()`, `status()`, `unregister()`,
    /// `status()`, each answer written to the log in `MenuLog`'s fixed words, then the app quits, so the step that
    /// started it reads the four lines. GitHub's runner only; see the call.
    private static func loginTrial(_ item: LoginItemService) {
        MenuLog.write(MenuLog.loginItem(on: true, ok: item.register().isWhatWasAsked))
        MenuLog.write(MenuLog.loginItemStatus(item.status()))
        MenuLog.write(MenuLog.loginItem(on: false, ok: item.unregister().isWhatWasAsked))
        MenuLog.write(MenuLog.loginItemStatus(item.status()))
        NSApp.terminate(nil)
    }
    #endif

    /// The Settings page's runner on that store: a key file is looked for on this Mac, Pick for me is `TabOpener`'s
    /// rule with no setting, and after each save the window's board reads the saved list again, so the sidebar and
    /// the page's heading show a new name at once. After a connection or terminal save it asks the refresher for one
    /// ordinary check, which nothing waits for (`refresh` folds a request made during a check into one more), so a
    /// desk's window lines follow the new connection.
    ///
    /// `loginItem` is macOS's login-item service on the real path and a sample's stand-in on the sample path (rule 14).
    /// `showsInMenuBar` is the saved setting the app started with and `setInMenuBar` puts the M in or takes it out of the
    /// menu bar (`MenuOnScreen.setInMenuBar(_:)`), so the box and the M follow each other (regular-app design 3.5).
    private static func settingsRunner(_ store: WorkhorseStore, board: BoardOnScreen, loginItem: LoginItemService,
                                       showsInMenuBar: Bool = true,
                                       setInMenuBar: @escaping @MainActor @Sendable (Bool) -> Void = { _ in }) -> SettingsRunner {
        SettingsRunner(
            store: store, home: FileManager.default.homeDirectoryForCurrentUser.path,
            keyFileExists: { path in
                var folder: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
            },
            pickForMe: { TabOpener.terminal(settings: AppSettings(), fileExists: { FileManager.default.fileExists(atPath: $0) }) },
            saved: { await board.reloadList() },
            check: {
                let refresher = board.refresher
                Task { await refresher.refresh() }
            },
            loginItem: loginItem, showsInMenuBar: showsInMenuBar, setInMenuBar: setInMenuBar)
    }

    /// Whether the M is in the menu bar (regular-app design 3.5, rule 9). Apple, MenuBarExtra
    /// `init(isInserted:content:label:)`: "If the user removes the item from the menu bar, the binding will be set to
    /// false." (regular-app design [S18]). The M is an extra now, beside the Dock icon and the window, so removing it
    /// no longer quits the app: the setter hands the value to `MenuOnScreen.bindingSet(_:)`, which publishes it at once
    /// (so the M leaves the menu bar before anything is saved) and logs `menu-bar icon removed`, and the getter reads it
    /// back. Only when that says the value was a person's change, not SwiftUI's echo of one the box made, the setter
    /// then saves the setting through `SettingsRunner.setShowsInMenuBar(_:)` (rule 9, design 3.5 step 3), so the box
    /// follows the M.
    ///
    /// Apple also says "An app that only shows in the menu bar will be automatically terminated if the user removes the
    /// extra from the menu bar." (regular-app design [S18]). With a Dock icon MacMosh is not such an app, but Apple
    /// does not say how SwiftUI judges that; CI's sample with the M removed and the window closed and step 8 of the
    /// sitting on a real Mac settle it (regular-app design risk 11).
    private var inserted: Binding<Bool> {
        let screen = screen, settings = settings
        return Binding(get: { screen.inMenuBar }, set: { value in
            if screen.bindingSet(value) { Task { await settings.setShowsInMenuBar(value) } }
        })
    }

    var body: some Scene {
        // The menu-bar item stays the first scene. Apple, Window
        // (https://developer.apple.com/documentation/swiftui/window): "If your app uses a single window
        // as its primary scene, the app quits when the window closes." The window is the second scene.
        MenuBarExtra(isInserted: inserted) {
            MenuContent(screen: screen, actions: actions, showPage: { [board] id in board.ask(.workhorse(id)) },
                        showSettings: { [board] in board.askAbout() })
        } label: {
            // The checks and the update schedule are no longer the label's: the app starts them (`launchWork`).
            MenuBarLabel(icon: screen.shown.menu.icon)
                // AppKit says when a menu starts being tracked, which is when a person opens it. (The menu content's
                // `onAppear` runs once, when the app starts, so it can't tell.) The app now has its own menu bar too.
                // Apple: the notice's object "is the main menu bar ([NSApp mainMenu]) or the root menu of a popup
                // button" (regular-app design [S31]), so a menu of the app's menu bar carries the main menu, and it
                // does not count (rule 17): it starts no check and holds nothing still. Apple does not say which of
                // the two objects the M's own menu carries; the required check's click on the M settles it (Gate A2,
                // regular-app design risk 13). The window has no context menu, `Menu` or toolbar, and a pop-up only for
                // the Clone Repository sheet's Mac (main window design 7.2, amended 2026-12-01), but a right-click in
                // a text field or that pop-up would still show a menu and count here. The tracking line is written for
                // every beginning, counted or not, and logs which object came.
                // On the trial's runners one begin came per opening and none when a submenu opened.
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { note in
                    let object = MenuTrackingObject.of(note.object as AnyObject?, mainMenu: NSApp.mainMenu)
                    MenuLog.write(MenuLog.tracking(object))
                    guard object.countsAsMenuOpen else { return }
                    screen.menuBegan()
                    Task { await screen.refresher.menuOpened() }
                }
                // Apple: "Posted when menu tracking ends, even if no action is sent."
                // (https://developer.apple.com/documentation/appkit/nsmenu/didendtrackingnotification)
                // A change held while the menu was open is not shown now: on the trial's runners this
                // notice came about 2 ms before the clicked line's action (question 6), so it is shown
                // 300 milliseconds later (`MenuOnScreen.closingWait`), unless the menu opens again first.
                // The regular-app design quotes Apple on the object of the beginning notice only [S31], so the end is
                // paired with its beginning in `MenuOnScreen.menuEnded(_:)`, not judged by its own object alone: the
                // M's menu's end counts whatever object it carries, and the end of a main-menu-bar menu does nothing
                // (rule 17).
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { note in
                    screen.menuEnded(MenuTrackingObject.of(note.object as AnyObject?, mainMenu: NSApp.mainMenu))
                }
        }

        // Apple, Window: "A scene that presents its content in a single, unique window." … "If the
        // window is already open when you call this action, the action brings the open window to the
        // front." (macOS 13.0, https://developer.apple.com/documentation/swiftui/window)
        Window(WindowWords.title, id: WindowWords.windowID) {
            MainWindow(screen: board, actions: actions, forms: forms, settings: settings, updates: updates)
        }
        // The window opens at launch (regular-app design 3.2 A, rule 1). Apple, SceneLaunchBehavior.presented: "The
        // scene will present itself in the absence of any previously restored scenes." (regular-app design [S6]). With
        // the restoration below disabled, "The scene’s windows will not be restored." (regular-app design [S7]), so
        // there never is a restored one. That is not the whole condition: Apple's page for the modifier says the
        // behaviour applies "in the absence of any previously saved state" (regular-app design [S5]), and with saved
        // state a direct start of the program inside the bundle presents no window, while a start through `open`
        // (Finder, the Dock, Spotlight) presents it (the note in regular-app design 3.2). Apple,
        // defaultLaunchBehavior(_:): "On macOS, this behavior will also be used to determine which scene is presented
        // when clicking on the icon of a running application with no visible windows." (regular-app design [S5]), so
        // a Dock click with the window closed presents it too. That the runners present it is shown by the required
        // check's `window opened` at launch (Gate A1); whether a second open from Spotlight or with `open` does is
        // not documented (regular-app design risk 1, Gate A4).
        .defaultLaunchBehavior(.presented)
        // "The disabled behavior. The scene's windows will not be restored." (SceneRestorationBehavior
        // .disabled, macOS 15.0, https://developer.apple.com/documentation/swiftui/scenerestorationbehavior/disabled ;
        // https://developer.apple.com/documentation/swiftui/scene/restorationbehavior(_:))
        .restorationBehavior(.disabled)
        // "Sets a default width and height for a window." (macOS 13.0,
        // https://developer.apple.com/documentation/swiftui/scene/defaultsize(width:height:)). It fits
        // the CI runners' 1024 by 768 screen, with room for the foot under one open detail strip.
        .defaultSize(width: 880, height: 680)
        // contentMinSize: "A minimum size that matches the minimum size of the window's content." and
        // "No maximum size." (macOS 13.0, https://developer.apple.com/documentation/swiftui/windowresizability/contentminsize ;
        // https://developer.apple.com/documentation/swiftui/scene/windowresizability(_:)). The minimum is
        // the frame `MainWindow` sets.
        .windowResizability(.contentMinSize)
        // MacMosh's own menu bar (regular-app design 1.2): About, Settings…, Quit MacMosh with no key, File > Close.
        .commands { AppCommands(board: board) }
    }
}

/// The app's delegate, for the AppKit moments SwiftUI leaves open: the end of launching, the window's close, the last
/// window's close, a second open and the quit.
///
/// It has no method of its own for the question AppKit asks before a quit, applicationShouldTerminate(_:), and it
/// never answers terminateCancel (regular-app design rule 7, approach 3.1 A). Apple: "To abort the termination
/// sequence, implement this method and return NSTerminateCancel; otherwise, termination of your application continues
/// normally." (regular-app design [S14]). So every quit that reaches `terminate(_:)` is a real one: the app menu's
/// Quit MacMosh, the M's, the Dock's, a quit Apple event from another process, a logout, restart or shutdown, and the
/// updater's restart (Question Q12). Command-Q does not reach it while no menu item holds ⌘Q: the key monitor hides
/// the app instead (rule 6). The debug main-menu line shows that no item holds it (the window run's main-menu line
/// check, no `cmd-q`); the line is written when the window opens and again at each Command-Q, so it is read with the
/// window closed too. `AppBundleTests.theAppNeverCancelsAQuit` keeps the delegate without a cancelling method.
///
/// On GitHub's macOS 15 and 26 runners, with the window scene added, the app quit with nothing on
/// stderr when the menu closed after a click on a desk's line (with no window open), and when the
/// MacMosh window was closed (pull request #126, first run). MacMosh must outlive both. AppKit
/// asks this each time the menu closes too, so it writes no log line.
/// Apple, `applicationShouldTerminateAfterLastWindowClosed(_:)`
/// (https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldterminateafterlastwindowclosed(_:)):
/// "If your implementation returns false, control returns to the main event loop and the application
/// is not terminated." Apple, NSApplicationDelegateAdaptor
/// (https://developer.apple.com/documentation/swiftui/nsapplicationdelegateadaptor): "SwiftUI
/// instantiates the delegate and calls the delegate's methods in response to life cycle events."
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The observer of the window's close, kept for the app's life.
    private var closeObserver: NSObjectProtocol?
    /// The observer that hides the View and Help menus again each time AppKit finishes updating its windows
    /// (`MainMenuTrim`, regular-app design [S47] and [S49]), kept for the app's life.
    private var updateObserver: NSObjectProtocol?
    /// The observers of the app's active and hidden state, kept for the app's life (issue #241).
    private var appStateObservers: [NSObjectProtocol] = []
    /// Set in `applicationWillTerminate(_:)`, so a window closed after that does not hide the app on its way out. A
    /// close earlier in the quit still hides it; when SwiftUI does its own work at the quit is not documented.
    private var quitting = false

    /// Hides MacMosh when its window closes, then runs the work `AppStart` holds: the checks, the update schedule, the
    /// key reader and the activation-policy line (regular-app design 3.3).
    ///
    /// Closing the window hides the app (regular-app design rule 5): the close button, Command-W and File > Close all
    /// close it, the last two through `WindowKeysMonitor.closeWindow()`, so the one place that sees all three is the
    /// window's close itself. Apple, NSWindow `willCloseNotification`: "A notification that the window object is about
    /// to close."; "The notification object is the NSWindow object that’s about to close." (regular-app design [S37]).
    /// The MacMosh window is the one titled `WindowWords.title`, the title CI's tools and the key monitor find it by.
    /// Apple's page does not say whether a sheet's dismissal (a form, the Remove confirmation) posts this notice, or
    /// whether the sheet's `sheetParent` is still set then (regular-app design [S37]). The two tests are there so a
    /// sheet's close hides nothing: the title test passes over a window with another title, and the `sheetParent`
    /// test over a sheet still attached. A sheet titled like the main window and already detached would pass both;
    /// the window run's form checks (the app is not hidden after a form's Cancel) show whether that happens. Apple,
    /// `hide(_:)`: "Hides all the receiver’s windows, and the next app in line is activated." (regular-app design
    /// [S12]). The app keeps running, because the last window's close does not quit it (below, regular-app design
    /// [S27]). Closing logs nothing (CI reads the hidden state instead).
    ///
    /// Apple's page does not say on which thread the notice is posted (regular-app design [S37]). This code reads the
    /// `queue: nil` form as running the block on the thread that posts the notice, while the window is about to
    /// close; Foundation's page on it is not among the design's sources. AppKit closes its windows on the main thread,
    /// and if the block were ever run off it, `MainActor.assumeIsolated` would stop the app rather than let it race.
    /// CI's drives that close the window show it. Apple does not say whether SwiftUI closes its windows while the app
    /// quits; if it does once `applicationWillTerminate(_:)` has run, the app does not hide on its way out.
    func applicationDidFinishLaunching(_ notification: Notification) {
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: nil
        ) { [weak self] note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, !self.quitting, let closing, closing.title == WindowWords.title,
                      closing.sheetParent == nil else { return }
                NSApp.hide(nil)
            }
        }
        // The View and Help menus leave the bar (Gate A3, `MainMenuTrim`), before the launch work, so the first event
        // already meets the bar trimmed if SwiftUI has built it by now; the observer catches it if not. Apple,
        // `didUpdateNotification`: "The notification object is `NSApp`."; "The system posts this notification on the
        // main actor." (regular-app design [S47]).
        MainMenuTrim.apply()
        updateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didUpdateNotification, object: NSApp, queue: nil
        ) { _ in
            MainActor.assumeIsolated { MainMenuTrim.apply() }
        }
        // Installed in `applicationWillFinishLaunching(_:)` already when SwiftUI passes that call on; see there.
        installAppStateLines()
        AppStart.launched()
    }

    /// Installs the app-state lines before the open event, so a start at login's hide is logged too
    /// (`installAppStateLines()`). `applicationDidFinishLaunching(_:)` calls the same function, because Apple does not
    /// document that SwiftUI's delegate adaptor passes `applicationWillFinishLaunching(_:)` on; the lines are evidence
    /// the picture run and the owner's sitting read, so they are never missing, and never installed twice.
    func applicationWillFinishLaunching(_ notification: Notification) {
        installAppStateLines()
    }

    /// The app's active and hidden state goes to the log, so a run that finds the app not in front can say when it
    /// became active, gave that up, hid or showed again (issue #241). Apple, each notification: "Posted immediately
    /// after the app becomes active." (`didBecomeActiveNotification`, regular-app design [S50]); "Posted immediately
    /// after the app gives up its active status to another app." (`didResignActiveNotification`, [S51]); "Posted at
    /// the end of the hide(_:) method to indicate that the app is now hidden." (`didHideNotification`, [S52]);
    /// "Posted at the end of the unhideWithoutActivation() method to indicate that the app is now visible."
    /// (`didUnhideNotification`, [S53]); and for all four: "The system posts this notification on the main actor."
    /// Does nothing when they are already installed.
    private func installAppStateLines() {
        guard appStateObservers.isEmpty else { return }
        let appStateLines: [(Notification.Name, String)] = [
            (NSApplication.didBecomeActiveNotification, MenuLog.appBecameActive),
            (NSApplication.didResignActiveNotification, MenuLog.appResignedActive),
            (NSApplication.didHideNotification, MenuLog.appDidHide),
            (NSApplication.didUnhideNotification, MenuLog.appDidUnhide),
        ]
        appStateObservers = appStateLines.map { name, line in
            NotificationCenter.default.addObserver(forName: name, object: NSApp, queue: nil) { _ in
                MainActor.assumeIsolated { MenuLog.write(line) }
            }
        }
    }

    /// A second open while MacMosh runs: a click on the Dock icon, or opening it again from Finder (regular-app design
    /// rules 3 and 4). Apple: "These events are sent whenever the Finder reactivates an already running application
    /// because someone double-clicked it again or used the dock to activate it."; "If you implement this method in your
    /// application delegate, it will be called before any of the default behavior happens." (regular-app design [S9]).
    ///
    /// - Shows MacMosh again if it is hidden. Apple, `unhide(_:)`: "Restores hidden windows to the screen and makes the
    ///   receiver active." (regular-app design [S12]). No Apple page says the reopen event unhides an app by itself
    ///   (regular-app design risk 2), so it does it here.
    /// - Brings a minimized window back out of the Dock. Apple: "Miniaturized windows, windows in the Dock, are
    ///   considered visible by this method" (regular-app design [S9]), so SwiftUI would not present the window then;
    ///   NSWindow `deminiaturize(_:)`: "Invoke this method to programmatically deminimize a minimized window in the
    ///   Dock." (regular-app design [S36]). The lookup is `bringBackMinimizedWindow()`, which `showMacMosh` uses too.
    /// - Returns true, so the default behaviour goes on, and with the window closed SwiftUI presents it. Apple,
    ///   `defaultLaunchBehavior(_:)`: "On macOS, this behavior will also be used to determine which scene is presented
    ///   when clicking on the icon of a running application with no visible windows." (regular-app design [S5]).
    ///   Apple's pages quoted here do not say what SwiftUI does with the answer; CI's second open with the window
    ///   closed (Gate A4) and step 3 of the owner's sitting show it.
    ///
    /// Apple's pages do not say that a second open from Spotlight or with `open` arrives here (regular-app design risk
    /// 1): CI's `open` checks (Gate A4) and steps 6 and 7 of the owner's sitting settle it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MenuLog.write(MenuLog.appReopened)
        if NSApp.isHidden { NSApp.unhide(nil) }
        bringBackMinimizedWindow()
        return true
    }

    /// A start at login (regular-app design 3.2 A): hides the app, and writes `started at login`, when the event being
    /// handled says so. Apple's archived guide: "The open application (or launch) Apple event is received when the
    /// application is launched."; "The application determines if a new, untitled document should be created by
    /// invoking the application delegate’s applicationShouldOpenUntitledFile: method."; "an open application Apple event
    /// may contain information about whether the application was launched as a login item" (regular-app design [S13]).
    /// `hide(_:)`: "Hides all the receiver’s windows, and the next app in line is activated." (regular-app design [S12]).
    /// MacMosh installs no handler of its own for the open-application event: the same guide says a handler installed
    /// for an event AppKit handles "will replace the Application Kit version" ([S13]).
    ///
    /// It returns `true` whatever the event says, for Gate B2: Apple documents the answer only as whether "the application
    /// should open a new, untitled file" (regular-app design [S39]). Apple does not document whether SwiftUI passes this
    /// call to the delegate, or what each return value does to a `.presented` window (risk 3). The required check's
    /// `window opened` settles the first, and Gate B2 the rest; the return value is the coordinator's to change.
    ///
    /// Apple does not document that `currentAppleEvent` is the open-application event during this call ([S15] covers
    /// handlers registered with `setEventHandler`), nor that a start through `SMAppService.mainApp` carries 'lgit'
    /// (risk 3); step 9 of the sitting settles both.
    ///
    /// A check that finds no start at login writes `LoginStart.missLine`'s line first (issue #325), so a sitting whose
    /// login start did not hide the app tells from the log whether there was no event or which event came.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if let miss = LoginStart.missLine(event) { MenuLog.write(miss) }
        if LoginStart.wasLoginStart(event) {
            MenuLog.write(MenuLog.startedAtLogin)
            NSApp.hide(nil)
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        MenuLog.write(MenuLog.quitting)
    }
}

/// Work to run once the app has finished launching (regular-app design [S32]): at once if it already has, else from
/// AppDelegate.applicationDidFinishLaunching(_:). So the order of App.init and the delegate's call does not matter.
///
/// Apple: `applicationDidFinishLaunching(_:)` "is called after the application’s main run loop has been started but
/// before it has processed any events." (regular-app design [S32]). Apple does not say whether SwiftUI makes the app
/// (`MacMoshApp.init`) before or after that call; this holds the work either way, so each piece runs once.
@MainActor enum AppStart {
    /// Whether the delegate has said the app finished launching.
    private static var finished = false
    /// Work handed in before then, in the order it came.
    private static var waiting: [@MainActor () -> Void] = []

    static func whenLaunched(_ work: @escaping @MainActor () -> Void) {
        if finished {
            work()
        } else {
            waiting.append(work)
        }
    }

    /// Called by the delegate only.
    static func launched() {
        finished = true
        let work = waiting
        waiting = []
        for piece in work { piece() }
    }
}

/// The activation policy in `MenuLog`'s fixed words. Apple, `NSApplication.activationPolicy()`: "Returns the app’s
/// activation policy." (regular-app design [S38]).
private extension AppPolicy {
    init(_ policy: NSApplication.ActivationPolicy) {
        switch policy {
        case .regular: self = .regular
        case .accessory: self = .accessory
        case .prohibited: self = .prohibited
        @unknown default: self = .unknown
        }
    }
}

/// Opens a tab the way `macmosh open` does: the saved terminal choice, the same temporary folder
/// for the fallback file, and the real file check. Built on each use, so a changed setting counts.
/// Bringing a tab forward goes the same way, from this app's own process, which holds the Automation
/// permission (menu design 6.2).
struct AppTabs: TabOpening {
    func open(_ command: TabCommand, title: String) async throws -> String? {
        try await opener().open(command, title: title)
    }

    func select(tty: String, terminal: TabRecord.Terminal) async throws -> TabSelection {
        try await opener().select(tty: tty, terminal: terminal)
    }

    private func opener() -> TabOpener {
        let settings = (try? WorkhorseStore(paths: Paths.standard()).loadSettings()) ?? AppSettings()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-tabs", isDirectory: true)
        return TabOpener(runner: ProcessRunner(), settings: settings, temporaryFolder: folder,
                         fileExists: { FileManager.default.fileExists(atPath: $0) })
    }
}
