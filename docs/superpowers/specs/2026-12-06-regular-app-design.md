# MacMosh as a regular app: design

Draft for the owner's approval, 6 December 2026. Issue #241.

Nothing here is built until the owner approves it. Section 9 holds the questions that are his to decide; each one is also marked where it comes up, as **(Question Qn)**, with the designer's recommendation. Every statement about macOS, AppKit or SwiftUI cites a source in section 12; where Apple's documentation does not say, the text says so and section 10 lists it as a risk to settle on a real Mac.

## 0. What was asked, and what is decided

MacMosh today is a menu-bar-only app: no Dock icon, no window at launch, and everything starts from the M in the menu bar. On one person's Mac the M was not shown, and the app, though running, had nothing to click (issue #240). Apple documents why that can happen: a menu bar item "may or may not be visible, depending on the number of items present" [S18], and "When necessary, the system hides menu bar extras to make room for app menus" [S23].

The owner decided on 5 December 2026, and this design does not reopen it:

- **One program.** No separate helper process.
- **A Dock icon** while MacMosh runs.
- **Opening it shows the window**: at the first start, on a click on the Dock icon, and when it is opened again while running.
- **The M stays, as an extra.** The app does not depend on it. If macOS does not show it, or a person removes it, MacMosh keeps running. (Today the app quits when the M is removed.)
- **Closing the window or pressing Command-Q hides MacMosh.** It does not quit.
- **Quit** is in the M's menu and on the Dock icon.
- **An option to start MacMosh at login**, read as a setting a person can switch on.
- **Untouched:** the in-app updater's logic (`Sources/MacMoshKit/Update/`), the release checks and the signing scripts.

The model is the owner's other Mac app, which behaves this way for a person. MacMosh copies the behaviour, not how that app is built.

Standing rules that shape this design: few words and standard macOS controls; no help sentence under a control; a message only when something is wrong; "remote Mac", never the old word; no third-party library.

## 1. What a person sees

Names below are examples: a remote Mac called **Attic**.

### 1.1 Opening MacMosh

He opens MacMosh from Applications, Launchpad, Spotlight or the Dock. MacMosh's icon (the M made of violet squares, the icon it already has) appears in the Dock, MacMosh's own menus appear at the left of the menu bar, the M appears at the right as today, and the **MacMosh** window opens in front. The window is the one that exists today, on its usual first page: the first remote Mac, or Add a Mac when none is saved. Nothing in the window is new except two rows on the Settings page (1.6).

With no remote Mac saved, the window opens on the Add a Mac page exactly as today, with today's words. **(Question Q2)**

### 1.2 MacMosh's menu bar

A regular app gets a menu bar of its own [S2][S3]. This is new surface, so here is all of it. Words in `this style` are MacMosh's own and need the owner's yes; the rest are macOS's standard items, which macOS names and localizes, listed so the owner sees what appears. **(Question Q10)**

```
MacMosh                 File            Edit                        Window
  About MacMosh           Close  ⌘W       Undo                ⌘Z      Minimize        ⌘M
  ─────────               (nothing else)  Redo               ⇧⌘Z      Zoom
  Settings…   ⌘,                          ─────────                   (macOS's own tiling items)
  ─────────                               Cut                 ⌘X      ─────────
  Services ▸                              Copy                ⌘C      MacMosh
  ─────────                               Paste               ⌘V      ─────────
  Hide MacMosh  ⌘H                        Paste and Match Style        Bring All to Front
  Hide Others  ⌥⌘H                        Delete
  Show All                                Select All          ⌘A
  ─────────                               (macOS adds its own items
  Quit MacMosh                             at the foot)
```

- **About MacMosh** opens the window on Settings, at its About section, where the version, the update rows and the credits already are. **(Question Q7)**
- **Settings…** (Command-comma) opens the window on Settings.
- **Quit MacMosh** quits for real, and has no Command-Q beside it, because Command-Q hides (1.4). **(Question Q5)**
- **File** has only **Close**, which closes the window under the same rule Command-W follows today: it closes nothing while a form or the Remove confirmation is open, or while a desk is being made.
- **Edit** is SwiftUI's standard editing group; the fields already take these keys today.
- **Window** has Minimize and Zoom, which Apple asks for "even if your app has only one window" [S23], and **MacMosh**, the entry macOS shows for a single window [S4]; choosing it opens the window.
- **No View menu and no Help menu item.** MacMosh has no full-screen layout, no toolbar, no sidebar that hides and no help book. Apple's guidance asks for a View menu "even if your app supports only a subset of the standard view functions" [S23]; this design leaves it out as nothing a person needs, and the owner decides. Whether SwiftUI drops a View menu left empty, and what the Help menu shows with no help item, is not in Apple's documentation (section 10, risk 9). **(Question Q10)**

### 1.3 The Dock icon

While MacMosh runs it has a Dock icon, and it is in the app switcher (Command-Tab).

- **A click on the Dock icon** brings MacMosh forward. If the window is closed it opens; if MacMosh was hidden it shows again with the window as it was.
- **The Dock icon's menu** (a Control-click or a long press) is macOS's own [S24]. MacMosh adds nothing to it. Its **Quit** quits MacMosh for real.

### 1.4 Closing the window, Command-Q and Quit

| What he does | What happens |
|---|---|
| Clicks the window's close button, presses Command-W, or chooses File > Close | The window closes. MacMosh keeps running, with its Dock icon and the M. **(Question Q6)** |
| Presses Command-Q while MacMosh is in front | MacMosh hides: its window goes out of view and the app he used before comes forward [S12]. Nothing stops; checks and any desk being made carry on. A click on the Dock icon or the M's Open MacMosh brings it back. |
| Chooses **Quit MacMosh** in the M's menu | MacMosh quits, as today. The line no longer shows ⌘Q beside it. **(Question Q8)** |
| Chooses **Quit** in the Dock icon's menu | MacMosh quits. |
| Chooses **Quit MacMosh** in MacMosh's own menu | MacMosh quits. **(Question Q5)** |
| Logs out, restarts or shuts down the Mac | MacMosh quits and never holds the logout up. |

Nothing new is said on screen for any of these: hiding and quitting are the normal case.

### 1.5 The M

The M and its menu are as today, with one difference: removing the M no longer quits MacMosh.

- **He removes the M** (holding Command and dragging it out of the menu bar, as Apple's support page describes for status menus [S22]). MacMosh keeps running. The Settings page's **Show in menu bar** box is now clear. Ticking it puts the M back. **(Question Q3)**
- **macOS does not show the M** (a crowded menu bar, MacMosh's own menus taking the space [S23], or the system's Menu Bar settings [S21]). MacMosh runs as normal; the window and the Dock icon reach everything. The app cannot tell this case apart and shows nothing about it.
- **Open MacMosh** in the M's menu also brings MacMosh back when it is hidden.

### 1.6 Settings: two new rows under This Mac

The Settings page's **This Mac** section, which holds Terminal today, gains two checkboxes. No line under them while all is well.

```
This Mac
  Terminal      (•) Pick for me  ( ) iTerm2  ( ) Terminal
                Pick for me opens tabs in iTerm2 when …
                [ ] Open at login
                [x] Show in menu bar
```

- **Open at login**, clear at first. Ticked, MacMosh starts when he logs in to this Mac. The box shows what macOS has recorded, read each time the page opens, so a change made in System Settings shows here too. **(Question Q1)**
- **Show in menu bar**, ticked at first. Clear, the M leaves the menu bar; ticked, it comes back. Removing the M by hand clears it. **(Question Q3)**

Only when something is wrong, one line under **Open at login**:

| When | The line |
|---|---|
| macOS recorded it but needs his approval in System Settings [S19] | `Allow MacMosh in Login Items.` with a button `Open Login Items…`, which opens System Settings at Login Items [S19] |
| macOS refused the change | `Couldn't change Open at login.` |

### 1.7 Starting at login

With **Open at login** ticked, MacMosh starts when he logs in. Recommended: it starts quietly, with its Dock icon and the M but no window, because he did not ask to see it; a click on the Dock icon opens the window. **(Question Q1)** If the app cannot tell that it was started at login (section 10, risk 3), the window opens as at any other start.

macOS may show its own notice when an app becomes a login item; Apple's documentation does not say what it shows for this kind of login item (section 10, risk 4). In System Settings > General > Login Items & Extensions [S20], MacMosh is listed among the apps that open at login, and he can remove it there.

### 1.8 After Install and Restart

An update ends as today: MacMosh closes and opens again as the new version. Because opening shows the window, it comes back with its window open, on its usual first page (not on Settings). **(Question Q9)**

### 1.9 Every new or changed word, exactly

In the app:

| Where | Words | New or changed |
|---|---|---|
| MacMosh menu | `About MacMosh` | New (the item is macOS's standard; it opens MacMosh's own About section) |
| MacMosh menu | `Settings…` | New |
| MacMosh menu | `Quit MacMosh` | New in this menu (same words as the M's line) |
| File menu | `Close` | New (macOS's standard word) |
| The M's menu | `Quit MacMosh` without ⌘Q | Changed: the shortcut beside it goes |
| Settings, This Mac | `Open at login` | New |
| Settings, This Mac | `Show in menu bar` | New |
| Settings, This Mac, only when wrong | `Allow MacMosh in Login Items.` and the button `Open Login Items…` | New |
| Settings, This Mac, only when wrong | `Couldn't change Open at login.` | New |

Hide MacMosh, Hide Others, Show All, Services, the Edit items, Minimize, Zoom, Bring All to Front and the window's entry in the Window menu are macOS's own words.

Outside the app (proposals; **Question Q4**):

| Where | Today | Proposed |
|---|---|---|
| The cask's `desc` (`.github/workflows/macos-release-protected.yml`, its test in `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`, and the tap's copy) | `Menu bar app for mosh and tmux sessions on another Mac` | `App for mosh and tmux sessions on another Mac` |
| README, first paragraph | `You drive it from your daily Mac using a menu-bar icon instead of memorised commands.` | `You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands.` |
| README, Build it from source, step 6 | "Open it. No window opens: look for the M in the menu bar. Its menu says No remote Macs yet and offers Add a Mac…. Open MacMosh opens the window." (the three names in code style) | "Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar." |
| README, First use, step 2 | "choose Add a Mac… in the menu. A terminal tab opens." (Add a Mac… in code style) | "choose Add a Mac… in the window. A terminal tab opens." (Add a Mac… in code style) |
| README, First use, "If something's off" (a new line) | none | `MacMosh is still running after Command-Q: Command-Q hides it. Quit from the M's menu or the Dock.` |
| Landing page, `<meta name="description">` | `… driven from a menu-bar icon on your daily Mac. …` | `… driven from a window on your daily Mac. …` |
| Landing page, hero paragraph | the README's first-paragraph sentence | the README's new sentence |
| Landing page, Download the release | `Download the zip, open it and move MacMosh.app to Applications. No window opens: look for the M in the menu bar.` | `Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens.` |

The README's and landing page's caption "The menu under the M in the menu bar shows the same states and desks." stays true and is unchanged.

## 2. Goals, non-goals, anti-goals

**Goals**

1. MacMosh can always be reached, with or without the M: from the Dock, the app switcher, Spotlight and Finder.
2. Opening MacMosh shows its window, every time it is opened by a person.
3. Hiding is never quitting: Command-Q and closing the window leave every check and action running.
4. A real quit is always one click away (the M's menu, the Dock) and logout is never held up.
5. Start at login is a setting he switches on, and System Settings stays the record.

**Non-goals**

- A second program, a helper or a login agent of our own.
- A Dock menu with items of our own, a badge on the Dock icon, or notifications.
- A menu of desks or Macs in the app's menu bar; the window and the M already have them.
- Changing what the window shows, beyond the two Settings rows.
- Removing the editing-keys monitor (approach 3.4 keeps it for now).

**Anti-goals** (failures even if it works)

- Holding up a logout, restart or shutdown. Apple: returning `NSTerminateCancel` from `applicationShouldTerminate:` aborts "the termination sequence" [S14].
- The updater's restart not quitting the old app.
- Checks that stop when the M is removed or hidden.
- A sample run, a test or a CI run that touches the person's real login items.
- More words in the app than 1.9 lists.

## 3. Approaches

### 3.1 How Command-Q hides while every other Quit quits

All of these reach the app through `terminate(_:)` and the delegate's `applicationShouldTerminate(_:)`: the app menu's Quit item, any call of `terminate` [S10], a quit Apple event from another process [S13], and a logout, restart or shutdown [S14]. Apple's documentation gives no supported way to tell, inside `applicationShouldTerminate(_:)`, a Command-Q from the Dock's Quit: it says the Dock's reopen arrives as an Apple event [S13] but says nothing about which event the Dock's Quit sends.

| | What it is | What it means for a person | Trade-off |
|---|---|---|---|
| A. Command-Q never reaches `terminate` (recommended) | The app menu's termination group is replaced [S25]: its Quit MacMosh item quits and has no key. Command-Q is read by the key monitor the app already has and hides MacMosh [S12]. Every `terminate` is then a real quit, so the delegate never cancels one | Exactly the decided behaviour. The app menu's Quit MacMosh says what it does | Command-Q appears in no menu. Apple's guidance pairs Quit with Command-Q [S23]; that convention gives way to the owner's decision. The monitor does not see keys while a menu is open [S30], so Command-Q with the M's menu open does nothing (1.4, the M's line loses its ⌘Q) |
| B. One gate in `applicationShouldTerminate(_:)` | The standard Quit item and Command-Q stay. The delegate cancels and hides, unless the M's Quit set a flag, or the current Apple event [S15] is a quit event (taken to be the Dock's Quit), or a logout was announced [S17] | The app menu's "Quit MacMosh ⌘Q" would hide, not quit | Rests on things Apple does not document: that the Dock's Quit is a quit Apple event and that it is current at that moment. A wrong guess cancels a logout [S14]; the quit-reason parameter exists only in an SDK header [S16] |
| C. Two programs | A helper shows the M and a main app shows the window | As decided | Ruled out by the owner: one program |

A is taken: it needs no guess about how macOS delivers a quit, and it cannot block a logout.

### 3.2 How opening shows the window

| | What it is | Trade-off |
|---|---|---|
| A. SwiftUI presents it (recommended) | The window scene's launch behaviour becomes `.presented`: "The scene will present itself in the absence of any previously restored scenes" [S6]. Restoration stays off [S7], so there never is one. Apple: on macOS the same behaviour "will also be used to determine which scene is presented when clicking on the icon of a running application with no visible windows" [S5]. The delegate's `applicationShouldHandleReopen(_:hasVisibleWindows:)`, called "before any of the default behavior happens" [S9], shows MacMosh again when it is hidden and lets SwiftUI go on | Uses the documented path for launch and the Dock click. Apple's page names only the Dock click, not a second open from Finder or Spotlight, which reach the app as the same reopen event [S9][S13] (section 10, risk 1) |
| B. The app opens it itself | Launch stays `.suppressed`; the delegate opens the window at launch and on reopen | `openWindow` is a SwiftUI action read from a view's environment [S8]; with the window closed and the M removed there may be no view to read it from (section 10, risk 13) |

A is taken.

### 3.3 Where the checks start

Today the remote Macs' checks and the update schedule start as `.task` on the M's label. Apple: "If the task doesn't finish before SwiftUI removes the view or the view changes identity, SwiftUI cancels the task" [S28]. With the M removable, that would stop them.

| | Trade-off |
|---|---|
| Start both once when the app has finished launching, from the app delegate (recommended) | Called "after the application's main run loop has been started but before it has processed any events" [S32]; tied to no view |
| A task the app object starts in its initializer | Runs before the run loop; the refresher and the updater are main-actor objects, so the builder would have to hop to the main actor anyway |

### 3.4 The editing-keys monitor

`WindowKeysMonitor` exists because an accessory app "doesn't have a menu bar" [S3] and CI showed the keys did not reach SwiftUI's menu. A regular app has one, but Apple's pages still do not say that the Edit menu's key equivalents then reach the fields, and only a CI run can show it.

| | Trade-off |
|---|---|
| Keep the monitor in this change, add Command-Q to it (recommended) | No risk to paste and the other keys; the menus duplicate them harmlessly. A later pull request may remove the monitor once CI shows the Edit menu doing the work alone |
| Remove it now | Fewer lines, but paste could break again, and Command-Q needs a reader anyway (3.1 A) |

One interaction the builder must handle: today the monitor leaves Command-W alone when a form is open, and the key then goes on. With a File > Close item on Command-W, the key would reach that item and close the window under the form. So File > Close follows the same rule (`WindowKeys.closes`): off while a sheet is open or a desk is being made.

### 3.5 Showing and hiding the M

| | What it is | Trade-off |
|---|---|---|
| A. A Settings checkbox, Show in menu bar (recommended) | The M's `isInserted` binding is a saved setting: removing the M by hand sets it false [S18]; ticking the box brings the M back | Apple's guidance: "Let people — not your app — decide whether to put your menu bar extra in the menu bar. Typically, people add a menu bar extra to the menu bar by changing a setting in an app's settings window." [S23] Two words of new surface |
| B. No setting | Removing the M lasts until the next start | No words, but a removed M has no way back short of quitting |
| C. A View menu item | Same as A, in the menu bar | Adds a View menu only for this |

## 4. Rules of behaviour

1. **Launch by a person** (Finder, Dock, Spotlight, `open`): the window opens on its usual first page (rule 11 for none saved), MacMosh is a regular app with a Dock icon and its menu bar [S2], and the M is shown when **Show in menu bar** is on. The checks and the update schedule start once (3.3).
2. **Launch at login**: as rule 1 but no window, when the app can tell (section 10, risk 3). The checks and the update schedule start as in rule 1.
3. **Second open while running** (Finder, Spotlight, `open`, a Dock click): if hidden, MacMosh shows again; if the window is closed, it opens; if it is open, it comes to the front [S8][S4]. One window only; a second open never makes a second one.
4. **Dock click**: as rule 3. Minimized windows count as visible to AppKit [S9]; a minimized window is brought back from the Dock by macOS as usual.
5. **Closing the window** (close button, Command-W, File > Close): the window closes and MacMosh keeps running [S27]. An action started in the window still finishes, as today. Command-W and File > Close close nothing while a sheet or the Remove confirmation is open or a desk is being made (3.4). **(Question Q6)**
6. **Command-Q** while MacMosh is the active app: MacMosh hides [S12]. It never calls `terminate`. Nothing is cancelled and nothing is logged as quitting. While a menu is open, Command-Q does nothing [S30].
7. **Quit**, every one of them (the M's Quit MacMosh, the app menu's Quit MacMosh, the Dock's Quit, a quit Apple event, logout, restart, shutdown, the updater): a real quit through `terminate(_:)`. The delegate never answers `terminateCancel` [S11][S14]. The log keeps `app quitting`.
8. **The M removed by a person**: the binding turns false [S18]; MacMosh saves **Show in menu bar** as off, logs `menu-bar icon removed`, and keeps running. Nothing on screen says so.
9. **The M not shown by macOS**: nothing happens and nothing is shown; the app cannot know.
10. **Start at login**: the checkbox registers or unregisters `SMAppService.mainApp` [S19]. Registering means "the application launches on subsequent logins"; unregistering leaves MacMosh running [S19]. The box reads `status` each time the Settings page opens: `enabled` is ticked, `requiresApproval` is ticked with the approval line, anything else is clear [S19]. A failure shows the refusal line and the box shows what macOS reports. Nothing about login is stored in MacMosh's own files: macOS's record is the only one.
11. **First start with no remote Mac saved**: the window opens on Add a Mac (`WindowSelection.resolve`, unchanged). **(Question Q2)**
12. **The updater's restart**: unchanged in `Sources/MacMoshKit/Update/`. Install and Restart's quit stays `NSApplication.shared.terminate(nil)`, which rule 7 makes a real quit. The waiter's `/usr/bin/open` then launches the new app, which follows rule 1 and opens its window. A way back that `UpdateStartup` handles still quits before any scene exists, so no window flashes. **(Question Q9)**
13. **Debug samples** follow every rule, except that **Open at login** talks to a stand-in and never to `SMAppService`, and **Show in menu bar** is saved in the sample's own settings folder. No test registers a login item.
14. **The menu-open signal** counts only menus that are not the app's main menu bar: a menu of MacMosh's menu bar must not start a check or hold the M's menu still. Apple: the tracking notice's object "is the main menu bar ([NSApp mainMenu]) or the root menu of a popup button" [S31].

## 5. What changes in the code

No new package, framework outside Apple's, entitlement or second program. Apple's `SMAppService` pages name no entitlement [S19]; the entitlements file and its test stay as they are.

- **`App/Info.plist`**: the `LSUIElement` key, which marks "an agent app that runs in the background and doesn’t appear in the Dock" [S1], is removed. `.regular` "is the default for bundled apps, unless overridden in the Info.plist" [S2].
- **`Tests/MacMoshKitTests/AppBundleTests.swift`**: expects no `LSUIElement` key instead of `true`.
- **`Sources/MacMoshApp/MacMoshApp.swift`**:
  - The M stays the first scene and the window the second, so the window is never the app's single primary scene, which "quits when the window closes" [S4].
  - The window: `.defaultLaunchBehavior(.presented)` in place of `.suppressed`; `.restorationBehavior(.disabled)` stays.
  - The M's `isInserted` binding reads and writes **Show in menu bar** in `AppSettings`; its setter no longer calls `terminate`.
  - The two `.task`s move off the M's label to a start the delegate makes once (3.3).
  - The tracking `.onReceive` stays on the label but ignores the main menu (rule 14).
  - `.commands`: About (opens the window on Settings at About, as the update line does today through `BoardOnScreen.askAbout`), Settings… on Command-comma (the window on Settings), the termination group replaced by Quit MacMosh without a key, Close on Command-W following `WindowKeys.closes`, the help item removed, and no View menu if SwiftUI allows it [S25].
  - `AppDelegate` gains: the start of the checks and the update schedule; `applicationShouldHandleReopen(_:hasVisibleWindows:)`, which unhides when hidden and returns true [S9]; the login-start check (the open-application Apple event's `keyAELaunchedAsLogInItem` [S13][S16]), which keeps the window from showing. It does not implement a cancelling `applicationShouldTerminate(_:)`.
  - Comments that say "menu-bar app" or "no Dock icon" are corrected.
- **`Sources/MacMoshApp/MenuContent.swift`**: the Quit line loses `.keyboardShortcut("q")`; `openMacMosh` unhides MacMosh before opening the window, and keeps its request to come forward, which Apple says "doesn’t guarantee app activation" [S26].
- **`Sources/MacMoshKit/Board/WindowKeys.swift` and `Sources/MacMoshApp/Window/WindowKeysMonitor.swift`**: Command-Q becomes the app's key: "hide", while MacMosh is the active app, with or without its window. The rule that no other key with Command is the window's stays. The monitor's long comment gains a dated note.
- **`Sources/MacMoshKit/Menu/MenuLog.swift` and `MenuLogTests`**: `menu-bar icon removed: quitting` becomes `menu-bar icon removed`; new fixed lines `app hidden` (Command-Q), `app reopened`, `started at login`, `login item: on ok`, `login item: off ok`, `login item: failed`. No paths, no names.
- **`Sources/MacMoshKit/Model/AppSettings.swift`** (`settings.json`): one optional key, `showsInMenuBar`, absent meaning on, read and written like `checksForUpdates`.
- **`Sources/MacMoshKit/Board/SettingsPage.swift`**: `SettingsWords` gains the four strings of 1.9; `ThisMacSettings` gains the two rows and the login line, from a pure rule that maps a status to the box and the line, under test.
- **A new thin wrapper in `MacMoshApp`** over `SMAppService.mainApp` (`register()`, `unregister()`, `status`, `openSystemSettingsLoginItems()` [S19]) behind a protocol in MacMoshKit, so tests and samples use a stand-in.
- **`Sources/MacMoshApp/Window/SettingsPageView.swift`**: draws the two rows with `Toggle` as a checkbox, and the line and its button only when the rule says so.
- **`scripts/ci/drive-window.sh`, `drive-menu.sh`, `drive-menu-bar.sh`, `try-select.sh`, `try-title.sh`, and the tools `menutool.swift`, `windowtool.swift`, `bartool.swift`**: section 7.
- **`.github/workflows/menu-pictures.yml`**: its comments about the window not showing at launch.
- **Words** (1.9): `README.md`, `marketing/index.html`, and in a pull request of its own the cask's `desc` in `.github/workflows/macos-release-protected.yml` with `ReleaseWorkflowTests` and the tap's copy by hand.

Untouched: `Sources/MacMoshKit/Update/`, `scripts/release*.sh`, `scripts/sign-app.sh`, `scripts/notarize.sh`, `scripts/import-signing.sh`, and the release checks.

## 6. Changes to earlier designs

Once this is approved, dated notes in these say what changed, as the main window design does for its own amendments:

- `2026-11-18-macmosh-v1-design.md`: the app is no longer "the native menu-bar app (SwiftUI `MenuBarExtra`, no Dock icon)".
- `2026-11-23-main-window-design.md`: section 4's non-goal "A Dock icon or app-switcher entry while the window is open"; section 6's "Quit when the icon is removed, as today" and "The window never opens at launch and is never restored" (it now opens at launch and is still never restored); section 5.3's "A Settings scene would have no menu to open it from" (the app menu now has Settings…, which opens the window's page, not a Settings scene).
- `2026-11-25-look-design.md`: "a Dock icon" under Out.

## 7. Testing

### 7.1 Automated, in MacMoshKit

- `WindowKeys`: Command-Q is "hide"; Command-W's rule, now also File > Close's.
- The login rule: each `SMAppService.Status` value [S19] and a thrown error give the box's state and exactly the words of 1.6.
- `AppSettings`: `showsInMenuBar` absent means on, false round-trips, an unknown key is kept as the file's rules already say.
- `SettingsPage`: the two rows and their words.
- `MenuLog`: the changed and new lines.
- `AppBundleTests`: no `LSUIElement`.
- The menu-open filter: the main menu is ignored, any other object counts.

### 7.2 The picture runs on GitHub

CI starts the app by running its executable with a sample, not through Finder. What changes:

- `drive-window.sh`: "the window does not open at launch" becomes "the window opens at launch" (`window opened` in the log and one MacMosh window). The full-screen picture now expects MacMosh's Dock icon and its menu bar, where it checked for neither. New checks: Command-W with a form open leaves the window and the form (File > Close too); Command-Q hides (the app is still running and reports itself hidden) and logs `app hidden`; a second start through `open` on the runner shows the hidden or closed window; the M's Quit quits; a quit Apple event sent on the runner quits (the nearest a runner gets to the Dock's Quit); the debug log's main-menu line lists exactly the menus and keys of 1.2; and a click in MacMosh's menu bar logs no `menu opened`.
- `drive-menu.sh` and `drive-menu-bar.sh`: the window now opens at start, so each closes it before its menu pictures. The menu-bar pictures change: with MacMosh in front its menus take part of the bar.
- One sample start with **Show in menu bar** off checks that the app runs, that the checks still log, and that the window opens; then the box is ticked and the M appears.
- **Open at login** in a sample: the stand-in only, with each status pictured.

What a runner cannot show: a real Dock click, the Dock menu's Quit, a logout, a login start, Command-dragging the M out, what System Settings shows, and the update from a 1.1.x copy.

### 7.3 On a real Mac

The agent installs the build and reads the app's log over ssh; the owner's hands and eyes do the steps, on his daily Mac.

1. **Open MacMosh from Applications.** Expect: the Dock icon, MacMosh's menus at the left of the menu bar, the M at the right, and the window in front.
2. **Close the window.** Expect: MacMosh stays in the Dock and the M stays.
3. **Click the Dock icon.** Expect: the window opens again.
4. **Press Command-Q.** Expect: MacMosh goes out of view, the app before it comes forward, and its Dock icon stays.
5. **Double-click MacMosh in Applications.** Expect: MacMosh comes back with its window.
6. **Hold Command and drag the M out of the menu bar.** Expect: MacMosh keeps running and its window still works; on Settings, **Show in menu bar** is clear. Tick it. Expect: the M comes back.
7. **Tick Open at login, then log out and log in.** Expect: MacMosh's Dock icon and the M, no window (if Q1 is answered as recommended). Look in System Settings > General > Login Items & Extensions. Expect: MacMosh in the list of apps that open at login.
8. **Choose Quit in the Dock icon's menu.** Expect: MacMosh quits (the Dock icon goes).
9. **Open it again and choose Quit MacMosh in the M's menu.** Expect: it quits.
10. **With MacMosh running, choose Restart in the Apple menu and confirm.** Expect: the Mac restarts without waiting on MacMosh.
11. **At the next release, Install and Restart from a 1.1.x copy.** Expect: MacMosh opens again as the new version, with a Dock icon and its window.

If something's off:

- **No Dock icon after step 1, or after step 11**: the agent reads which version is running and whether macOS still treats it as an agent app (section 10, risk 10).
- **The window does not open at step 3 or 5**: the agent reads the log for `app reopened` (section 10, risks 1 and 2).
- **The window opens at step 7**: the login start was not recognised (section 10, risk 3); harmless, and reported.
- **Step 10 waits or asks about MacMosh**: a release-blocking defect (anti-goal); the agent reads the log.

## 8. Order of work

1. The app: everything in section 5 except the words outside the app and the cask, with section 7's tests and CI changes. Version unchanged.
2. The README and the landing page (1.9), after the owner's yes on Q4.
3. The cask's `desc`, in its own pull request, because it changes the protected release workflow and its test, and the tap's copy by hand; only after the owner's yes.
4. Section 7.3 on the owner's Mac, with the next release for step 11.

## 9. Questions for the owner

Each has the designer's recommendation first.

- **Q1. Start at login.** (a) Off at first. (b) Where and in what words: a checkbox `Open at login` under This Mac on the Settings page (recommended), or in the M's menu, or in the app menu. (c) A login start shows the Dock icon and the M but no window (recommended), or the window as at any start.
- **Q2. The first start with no remote Mac.** The window opens on today's Add a Mac page with today's words (recommended), or a new first page.
- **Q3. Removing the M and getting it back.** A checkbox `Show in menu bar` under This Mac, cleared when the M is dragged out and ticked to bring it back (recommended); or no setting, so the M comes back at the next start; or a View menu item.
- **Q4. The words outside the app**: the cask's `desc`, the README's first paragraph, step 6, First use step 2 and a new "If something's off" line, and the landing page's three passages, as 1.9 proposes. The cask line touches the protected release workflow: it goes in its own pull request.
- **Q5. The app menu's Quit item and Command-Q.** (i) The app menu has `Quit MacMosh` with no key, which quits; Command-Q hides through the key monitor and appears in no menu (recommended: no item says Quit and hides). (ii) The standard `Quit MacMosh ⌘Q`, which hides; the words would say Quit and the item would not quit. (iii) No Quit item in the app menu at all, strictly "Quit is in the M's menu and on the Dock"; Command-Q hides.
- **Q6. Closing the window.** The window closes and MacMosh stays the app in front, as most Mac apps with a Dock icon do (recommended); or closing also hides MacMosh, so the app before it comes forward, as Command-Q does.
- **Q7. About MacMosh** in the app menu opens the window's Settings at its About section, where the version and updates already are (recommended); or macOS's standard About panel, a second place for the version.
- **Q8. The M's Quit line loses its ⌘Q**, since Command-Q now hides (recommended); or keep it, so Command-Q with the M's menu open quits.
- **Q9. After Install and Restart**, the new version opens with its window, as any open does (recommended); or quietly, without it.
- **Q10. The app's menu bar** as 1.2 lists it: MacMosh, File (Close only), Edit, Window; no View menu and no Help item (recommended); or keep SwiftUI's View menu and Help item.

## 10. Risks and open points

1. **A second open from Finder or Spotlight.** Apple says the launch behaviour decides which scene is presented when "clicking on the icon of a running application with no visible windows" [S5]; a Finder double-click arrives as the same reopen event [S9], but Apple does not say SwiftUI presents the window for it. CI's `open` check and step 5 of 7.3 settle it. If it does not, the delegate opens the window through the Window menu's own entry for it [S4].
2. **A Dock click on a hidden app.** Apple's guidance says clicking the Dock icon brings an app's windows to the front [S23] and that `unhide(_:)` "Restores hidden windows to the screen and makes the receiver active" [S12], but no page says the reopen event unhides. The delegate unhides itself; step 3 and 5 of 7.3 settle it.
3. **Knowing a start was at login.** The SDK says the open-application event carries `keyAELaunchedAsLogInItem` when an app "was launched as a login item" [S16], and the archived guide says such an event "may contain" it [S13]. Neither says that a start through `SMAppService.mainApp` carries it. If it does not, the window opens at login too: harmless, and step 7 shows it.
4. **What macOS shows when MacMosh becomes a login item**, and under which heading of Login Items & Extensions it is listed: Apple's `SMAppService` pages do not say [S19], and the support page names the Open at Login list without saying how an app's own registration appears there [S20]. Step 7 settles it, and the words of 1.7 follow what is seen.
5. **System Settings > Menu Bar > Allow in the Menu Bar.** Apple's support page says only "Some applications provide menu bar items for extra functionality." and "Select to show in the menu bar." [S21]; it does not say what an app is told when its switch is off. MacMosh no longer depends on the M either way; whether **Show in menu bar** follows that switch is unknown.
6. **The M hidden while MacMosh is in front.** With its own menus in the bar, macOS may hide the M to make room [S23]. Harmless now; worth knowing when reading a report like #240.
7. **The menu-open signal.** Apple names two objects for the tracking notice [S31]. Which one the M's own menu carries is not documented; the log line has recorded it since the main window design. If it is the main menu bar, rule 14 would also drop the M's menu; CI's log shows which before merge.
8. **The Edit menu in a regular app.** Whether its key equivalents now reach the fields without the monitor is not documented (3.4). Kept as is; a later pull request may remove the monitor.
9. **An empty View menu and the Help menu.** Apple's pages do not say whether SwiftUI drops a View menu whose groups are all replaced, or what the Help menu shows with no help item [S25]. CI's main-menu line shows it.
10. **Turning off `LSUIElement` across an update.** The first copy to get this change by Install and Restart is an agent app swapping in a regular one. Apple's documentation does not say when macOS reads the new value for a bundle replaced at the same path. Step 11 of 7.3 settles it.
11. **The window as the primary scene.** Apple: a single-window app "quits when the window closes" [S4]. The M stays the first scene so this does not apply, and the delegate already answers false to closing the last window [S27]; whether SwiftUI treats the window as primary once the M is removed is not documented. The sample with **Show in menu bar** off closes the window in CI.
12. **Conventions this gives up.** Apple's guidance lists Command-Q with "Quits your app" [S23], and the Mac App Store's rules (which do not bind MacMosh, sold outside it) ask that apps not "spawn processes that continue to run without consent after a user has quit the app" [S29]. The owner's decision is to hide on Command-Q; the README line of 1.9 tells a person how to quit.
13. **Opening the window from outside a view.** Approach 3.2 B was not taken partly because `openWindow` comes from a view's environment [S8]; if risk 1 forces the app to open the window itself, the Window menu's entry is the fallback, not a view that may not exist.
14. **CI does not start the app the way a person does.** Its executable start may not get the same launch events as a start through Finder. One check in 7.2 uses `open` on the runner.
15. **The cask's description.** Homebrew's rules for `desc` were not read (the research for this design was limited to Apple's documentation); the builder runs the tap's own checks on the new line before the release pull request.

## 11. Left to the builder

- The names of types and files beyond section 5.
- How the two checkboxes sit in the This Mac grid, within the look's sizes.
- How the delegate reaches the refresher and the updater to start them (closures handed to it, or a shared object).
- How the window is kept from showing at a login start (closing it or never presenting it), as long as nothing flashes on screen.

## 12. Sources

Read on 6 December 2026, from Apple's documentation data and pages. The three Apple support pages and the App Review Guidelines were read through a fetch tool that returns quoted passages, not the raw page.

- [S1] Apple, `LSUIElement`: "A Boolean value indicating whether the app is an agent app that runs in the background and doesn’t appear in the Dock." https://developer.apple.com/documentation/bundleresources/information-property-list/lsuielement
- [S2] Apple, `NSApplication.ActivationPolicy.regular`: "The application is an ordinary app that appears in the Dock and may have a user interface."; "This policy is the default for bundled apps, unless overridden in the Info.plist." https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/regular
- [S3] Apple, `NSApplication.ActivationPolicy.accessory`: "The application doesn’t appear in the Dock and doesn’t have a menu bar, but it may be activated programmatically or by clicking on one of its windows."; "This corresponds to value of the LSUIElement key in the application’s Info.plist being 1." https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory
- [S4] Apple, `Window` (macOS 13.0): "The system uses the title to identify the window to people using your app in the window’s title bar or in the list of available singleton windows that the Windows menu displays automatically."; "People open the window by selecting it in the Windows menu, but you can also open the window programmatically using the openWindow action"; "If the window is already open when you call this action, the action brings the open window to the front."; "If your app uses a single window as its primary scene, the app quits when the window closes." https://developer.apple.com/documentation/swiftui/window
- [S5] Apple, `defaultLaunchBehavior(_:)` (macOS 15.0): "This behavior can be used to define if a scene is shown on application launch in the absence of any previously saved state."; "On macOS, this behavior will also be used to determine which scene is presented when clicking on the icon of a running application with no visible windows." https://developer.apple.com/documentation/swiftui/scene/defaultlaunchbehavior(_:)
- [S6] Apple, `SceneLaunchBehavior.presented` (macOS 15.0): "The presented behavior. The scene will present itself in the absence of any previously restored scenes."; `.suppressed`: "The suppressed behavior. The scene will not present itself in the absence of any previously restored scenes." https://developer.apple.com/documentation/swiftui/scenelaunchbehavior/presented , https://developer.apple.com/documentation/swiftui/scenelaunchbehavior/suppressed
- [S7] Apple, `restorationBehavior(_:)` (macOS 15.0): "The value you specify determines how the system will restore windows from a previous run of your application."; `SceneRestorationBehavior.disabled`: "The disabled behavior. The scene’s windows will not be restored." https://developer.apple.com/documentation/swiftui/scene/restorationbehavior(_:) , https://developer.apple.com/documentation/swiftui/scenerestorationbehavior/disabled
- [S8] Apple, `OpenWindowAction` (macOS 13.0): "Use the openWindow environment value to get the instance of this structure for a given Environment."; "If the targeted scene is a Window, the system orders it to the front." https://developer.apple.com/documentation/swiftui/openwindowaction
- [S9] Apple, `applicationShouldHandleReopen(_:hasVisibleWindows:)`: "These events are sent whenever the Finder reactivates an already running application because someone double-clicked it again or used the dock to activate it."; "If you implement this method in your application delegate, it will be called before any of the default behavior happens."; "Miniaturized windows, windows in the Dock, are considered visible by this method". https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldhandlereopen(_:hasvisiblewindows:)
- [S10] Apple, `applicationShouldTerminate(_:)`: "This method is called after the application’s Quit menu item has been selected, or after the terminate(_:) method has been called." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldterminate(_:)
- [S11] Apple, `terminate(_:)`: "If applicationShouldTerminate(_:) returns NSApplication.TerminateReply.terminateCancel, the termination process is aborted and control is handed back to the main event loop." https://developer.apple.com/documentation/appkit/nsapplication/terminate(_:)
- [S12] Apple, `hide(_:)`: "Hides all the receiver’s windows, and the next app in line is activated."; `unhide(_:)`: "Restores hidden windows to the screen and makes the receiver active." https://developer.apple.com/documentation/appkit/nsapplication/hide(_:) , https://developer.apple.com/documentation/appkit/nsapplication/unhide(_:)
- [S13] Apple, Cocoa Scripting Guide (archived), "How Cocoa Applications Handle Apple Events": "These events can also be sent by other applications and by users executing scripts."; "Starting in OS X version 10.4, an open application Apple event may contain information about whether the application was launched as a login item or as a service item."; "The reopen (or reopen application) Apple event is received when the application is reopened—for example, when the application is open but not frontmost, and the user clicks its icon in the Dock."; "The quit (or quit application) Apple event is received when your application is terminated."; "If the application is not NSDocument-based, the application delegate is sent this message (if it is implemented): applicationShouldTerminate:". https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/ScriptableCocoaApplications/SApps_handle_AEs/SAppsHandleAEs.html
- [S14] Apple, Daemons and Services Programming Guide (archived), "The Life Cycle of a Daemon": "For Cocoa applications, termination is partly handled by the Application Kit, which calls the applicationShouldTerminate: delegate method. To abort the termination sequence, implement this method and return NSTerminateCancel; otherwise, termination of your application continues normally." https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/Lifecycle.html
- [S15] Apple, `NSAppleEventManager.currentAppleEvent`: "Returns the descriptor for currentAppleEvent if an Apple event is being handled on the current thread." https://developer.apple.com/documentation/foundation/nsappleeventmanager/currentappleevent
- [S16] Apple, macOS 27.2 SDK, `AE.framework/Headers/AERegistry.h`: `keyAELaunchedAsLogInItem = 'lgit'`, "If present in a kAEOpenApplication event, application was launched as a login item and probably shouldn't open up untitled documents, etc. Mac OS X 10.4 and later."; `kAEQuitReason = 'why?'`, "in a kAEQuitApplication event, this parameter if present is the reason the quit is being sent. The possible values are kAEQuitAll, kAEShutDown, kAERestart, kAEReallyLogOut".
- [S17] Apple, `NSWorkspace.willPowerOffNotification`: "A notification that the workspace posts when the user requests a logout or powers off the device." https://developer.apple.com/documentation/appkit/nsworkspace/willpoweroffnotification
- [S18] Apple, `MenuBarExtra` (macOS 13.0): "An app that only shows in the menu bar will be automatically terminated if the user removes the extra from the menu bar."; "For apps that only show in the menu bar, a common behavior is for the app to not display its icon in either the Dock or the application switcher. To enable this behavior, set the LSUIElement flag in your app’s Information Property List file to true." `init(isInserted:content:label:)`: "If the user removes the item from the menu bar, the binding will be set to false."; its parameter: "Whether the item is inserted in the menu bar. The item may or may not be visible, depending on the number of items present." `init(content:label:)`: "When this item is removed from the system menu bar by the user, the application will be automatically quit. As such, it should not be used in conjunction with other scene types in your App." https://developer.apple.com/documentation/swiftui/menubarextra , https://developer.apple.com/documentation/swiftui/menubarextra/init(isinserted:content:label:) , https://developer.apple.com/documentation/swiftui/menubarextra/init(content:label:)
- [S19] Apple, `SMAppService` (macOS 13.0). `mainApp`: "Use this SMAppService to configure the main app to launch at login." `register()`: "If the service corresponds to the main application, the application launches on subsequent logins."; "If the service isn’t approved by the user, this method returns kSMErrorLaunchDeniedByUser." `unregister()`: "If the service corresponds to the main application, it continues running, but becomes unregistered to prevent future launches at login." `Status.enabled`: "The service has been successfully registered and is eligible to run." `Status.requiresApproval`: "The Service Management framework successfully registered this service, but the user needs to take action in System Settings before the service is eligible to run. The framework also returns this status if the user revokes consent for the service to run in System Settings." `openSystemSettingsLoginItems()`: "Opens System Settings to the Login Items control panel." https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp , https://developer.apple.com/documentation/servicemanagement/smappservice/register() , https://developer.apple.com/documentation/servicemanagement/smappservice/unregister() , https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum/requiresapproval , https://developer.apple.com/documentation/servicemanagement/smappservice/opensystemsettingsloginitems()
- [S20] Apple Support, "Change Login Items & Extensions settings on Mac": "To change these settings, choose Apple menu > System Settings, click General in the sidebar, then click Login Items & Extensions."; "Choose login items that open automatically when you log in."; "If you see a yellow triangle next to an item, the item won't open automatically because it was moved or deleted." https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac
- [S21] Apple Support, "Change Menu Bar settings on Mac": "To change these settings, choose Apple menu > System Settings, then click Menu Bar in the sidebar."; "Some applications provide menu bar items for extra functionality."; "Select to show in the menu bar." https://support.apple.com/guide/mac-help/change-menu-bar-settings-mchlad96d366/mac
- [S22] Apple Support, "What’s in the menu bar on Mac?": "To quickly remove a status menu, press and hold the Command key while you drag the icon out of the menu bar."; "App menus are located next to the Apple menu." https://support.apple.com/guide/mac-help/whats-in-the-menu-bar-mchlp1446/mac
- [S23] Apple, Human Interface Guidelines, "The menu bar": app menu, "Hide YourAppName … Hides your app and all of its windows, and then activates the most recently used app."; "Quit YourAppName | Quits your app."; File menu, "If your app doesn’t handle any types of files, you can rename or eliminate this menu."; "Provide a View menu even if your app supports only a subset of the standard view functions."; Window menu, "to close a window, people choose Close in the File menu."; "Provide a Window menu even if your app has only one window. Include the Minimize and Zoom menu items so people using Full Keyboard Access can use the keyboard to invoke these functions."; "Bring All to Front … (Clicking the app icon in the Dock has the same effect.)"; menu bar extras, "When necessary, the system hides menu bar extras to make room for app menus."; "Let people — not your app — decide whether to put your menu bar extra in the menu bar. Typically, people add a menu bar extra to the menu bar by changing a setting in an app’s settings window."; "Avoid relying on the presence of menu bar extras." https://developer.apple.com/design/human-interface-guidelines/the-menu-bar
- [S24] Apple, Human Interface Guidelines, "Dock menus": "On a Mac, people can secondary click an app’s or game’s icon in the Dock to reveal a Dock menu, which presents both system-provided and custom items." https://developer.apple.com/design/human-interface-guidelines/dock-menus
- [S25] Apple, `CommandGroupPlacement` and `CommandGroup`: "The standard locations that you can place new command groups relative to."; `appTermination`: "By default, this group includes the following command in macOS: Quit App"; `appVisibility`: "Hide App, Hide Others, Show All"; `appInfo`: "About App"; `appSettings`: "Preferences"; `saveItem`: "Close, Save, Save As/Duplicate, Revert to Saved"; `pasteboard`: "Cut, Copy, Paste, Paste and Match Style, Delete, Select All"; `undoRedo`: "Undo, Redo"; `windowSize`: "Minimize, Zoom"; `windowArrangement`: "Bring All to Front"; `help`: "App Help"; `sidebar`: "Show/Hide Sidebar, Enter/Exit Full Screen"; `init(replacing:addition:)`: "A value describing the complete replacement of the contents of the indicated group with the given views." Apple's pages do not say what happens to a menu whose groups are all replaced with nothing. https://developer.apple.com/documentation/swiftui/commandgroupplacement , https://developer.apple.com/documentation/swiftui/commandgroup/init(replacing:addition:)
- [S26] Apple, `NSApplication.activate()` (macOS 14.0): "Use this method to request app activation; calling this method doesn’t guarantee app activation." https://developer.apple.com/documentation/appkit/nsapplication/activate()
- [S27] Apple, `applicationShouldTerminateAfterLastWindowClosed(_:)`: "If your implementation returns false, control returns to the main event loop and the application is not terminated." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldterminateafterlastwindowclosed(_:)
- [S28] Apple, `task(name:priority:file:line:_:)`: "If the task doesn’t finish before SwiftUI removes the view or the view changes identity, SwiftUI cancels the task." https://developer.apple.com/documentation/swiftui/view/task(name:priority:file:line:_:)
- [S29] Apple, App Review Guidelines, 2.4.5 (iii): "They may not auto-launch or have other code run automatically at startup or login without consent nor spawn processes that continue to run without consent after a user has quit the app." https://developer.apple.com/app-store/review/guidelines/
- [S30] Apple, `NSEvent.addLocalMonitorForEvents(matching:handler:)`: "Installs an event monitor that receives copies of events the system posts to this app prior to their dispatch."; "Your handler will not be called for events that are consumed by nested event-tracking loops such as control tracking, menu tracking, or window dragging". https://developer.apple.com/documentation/appkit/nsevent/addlocalmonitorforevents(matching:handler:)
- [S31] Apple, `NSMenu.didBeginTrackingNotification`: "Posted when menu tracking begins."; "The notification object is the main menu bar ([NSApp mainMenu]) or the root menu of a popup button." https://developer.apple.com/documentation/appkit/nsmenu/didbegintrackingnotification
- [S32] Apple, `applicationDidFinishLaunching(_:)`: "This method is called after the application’s main run loop has been started but before it has processed any events." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationdidfinishlaunching(_:)
