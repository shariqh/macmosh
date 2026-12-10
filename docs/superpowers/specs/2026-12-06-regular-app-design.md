# MacMosh as a regular app: design

Approved by the owner on 6 December 2026 ("Approve with every recommendation"). Issue #241. The plan is `docs/superpowers/plans/2026-12-06-regular-app.md`.

Being built on the branch feat/241-regular-app, as one pull request in two stages (the plan's Tasks 1 to 17).

Section 9 holds the questions that were the owner's to decide; each one is also marked where it comes up, as **(Question Qn)**, with the designer's recommendation. He took every recommendation, so wherever the text offers a choice, the recommended answer is the decision. Every statement about macOS, AppKit or SwiftUI cites a source in section 12; where Apple's documentation does not say, the text says so and section 10 lists it as a risk, with the step that settles it.

Revised the same day after a builder's check (fifteen findings, all taken in).

## 0. What was asked, and what is decided

MacMosh today is a menu-bar-only app: no Dock icon, no window at launch, and everything starts from the M in the menu bar. On one person's Mac the M was not shown, and the app, though running, had nothing to click (issue #240). Apple documents three ways that can happen: a menu bar item "may or may not be visible, depending on the number of items present" [S18]; "When necessary, the system hides menu bar extras to make room for app menus" [S23]; and System Settings has a per-app list under Menu Bar, where "Some applications provide menu bar items for extra functionality" and a person can "Select to show in the menu bar" [S21].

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

Two of the proposals below would touch what was decided, and are put to the owner rather than assumed: the cask's description lives in the protected release workflow, which the last point says stays untouched (**Question Q11**); and the decided "closing the window hides MacMosh" is the rule, with any other behaviour only offered as a departure (**Question Q6**).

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
- **No View menu and no Help menu item.** MacMosh has no full-screen layout, no toolbar, no sidebar that hides and no help book. Two Apple pages argue the other way, and the owner should see them: the guidelines ask for a View menu "even if your app supports only a subset of the standard view functions" [S23], and the support page says "Each app has a Help menu to make it easy to get information about using the app." [S22] Whether SwiftUI drops a View menu left empty, and what the Help menu shows with no help item, is not in Apple's documentation (section 10, risk 15). **(Question Q10)**

Every way of opening the window (the M's Open MacMosh, a state line or the update line in the M's menu, About MacMosh, Settings…, Window > MacMosh, the Dock icon, a second open) first shows MacMosh again if it is hidden. The M's Open MacMosh, its state and update lines, About MacMosh and Settings… then put the window in front of other apps' windows, whether or not macOS makes MacMosh the active app (issue #265, section 5).

### 1.3 The Dock icon

While MacMosh runs it has a Dock icon, and it is in the app switcher (Command-Tab).

- **A click on the Dock icon** brings MacMosh forward. If the window is closed it opens; if MacMosh was hidden it shows again; if the window was minimized it comes back out of the Dock.
- **The Dock icon's menu** (a Control-click, which shows an item's "shortcut menu" [S34]) is macOS's own. MacMosh adds nothing to it. **(Question Q14)** The decided point says Quit is there; Apple's pages do not list the items of a running app's Dock menu (section 10, risk 19). Its Quit quits MacMosh for real.

### 1.4 Closing the window, Command-Q and Quit

| What he does | What happens |
|---|---|
| Clicks the window's close button, presses Command-W, or chooses File > Close | The window closes and MacMosh hides: the app he used before comes forward [S12]. MacMosh keeps running, with its Dock icon and the M. A click on the Dock icon opens the window again. **(Question Q6)** |
| Presses Command-Q while MacMosh is in front | MacMosh hides: its window goes out of view and the app he used before comes forward [S12]. Nothing stops; checks and any desk being made carry on. A click on the Dock icon or the M's Open MacMosh brings it back. |
| Chooses **Quit MacMosh** in the M's menu | MacMosh quits, as today. The line no longer shows ⌘Q beside it. **(Question Q8)** |
| Chooses **Quit** in the Dock icon's menu | MacMosh quits. |
| Chooses **Quit MacMosh** in MacMosh's own menu | MacMosh quits. **(Question Q5)** |
| Quits MacMosh from outside it (another app, Activity Monitor, a script, the app switcher if it offers one) | MacMosh quits. **(Question Q12)** |
| Logs out, restarts or shuts down the Mac | MacMosh quits and never holds the logout up. |

Nothing new is said on screen for any of these: hiding and quitting are the normal case.

### 1.5 The M

The M and its menu are as today, with one difference: removing the M no longer quits MacMosh.

- **He removes the M** (holding Command and dragging it out of the menu bar, as Apple's support page describes for status menus [S22]). MacMosh keeps running. The Settings page's **Show in menu bar** box is now clear, at once if the page is open. Ticking it puts the M back. **(Question Q3)** One Apple sentence casts doubt on this when no window is open; section 10, risk 11 says how it is settled.
- **macOS does not show the M** (a crowded menu bar, MacMosh's own menus taking the space [S23], or the per-app switch in System Settings > Menu Bar [S21]). MacMosh runs as normal; the window and the Dock icon reach everything. The app cannot tell this case apart and shows nothing about it.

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
| macOS recorded it but needs his approval in System Settings [S19] | A button, `Allow in Login Items…`, which opens System Settings at Login Items [S19]. No sentence beside it. **(Question Q13)** |
| macOS refused the change for any other reason | `Couldn't change Open at login.` |

When `settings.json` cannot be read, the This Mac section already shows the store's sentence under Terminal (`ThisMacSettings`); the two boxes add nothing to it (rule 15).

### 1.7 Starting at login

With **Open at login** ticked, MacMosh starts when he logs in. Recommended: it starts hidden, with its Dock icon and the M; a click on the Dock icon shows the window. **(Question Q1)** The window may show for a moment before MacMosh hides: Apple's documentation does not say whether SwiftUI has drawn it by the time the app learns it was started at login (section 10, risk 4). If the app cannot tell that it was started at login (section 10, risk 3), the window stays open as at any other start.

macOS may show its own notice when an app becomes a login item, and MacMosh should then appear in System Settings > General > Login Items & Extensions [S20], where he can remove it. Apple's documentation does not say what the notice says or under which heading this kind of login item is listed (section 10, risk 5).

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
| Settings, This Mac, only when approval is needed | the button `Allow in Login Items…` | New (**Question Q13**) |
| Settings, This Mac, only when a change failed | `Couldn't change Open at login.` | New |

Hide MacMosh, Hide Others, Show All, Services, the Edit items, Minimize, Zoom, Bring All to Front and the window's entry in the Window menu are macOS's own words.

Outside the app, proposals:

| Where | Today | Proposed | Question |
|---|---|---|---|
| README, first paragraph | `You drive it from your daily Mac using a menu-bar icon instead of memorised commands.` | `You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands.` | Q4 |
| README, Build it from source, step 6 | "Open it. No window opens: look for the M in the menu bar. Its menu says No remote Macs yet and offers Add a Mac…. Open MacMosh opens the window." (the three names in code style) | "Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar." | Q4 |
| README, First use, step 2 | "choose Add a Mac… in the menu. A terminal tab opens." (Add a Mac… in code style) | "choose Add a Mac… in the window. A terminal tab opens." (Add a Mac… in code style) | Q4 |
| README, First use, "If something's off" (a new line) | none | `MacMosh is still running after Command-Q: Command-Q hides it. Quit from the M's menu or the Dock.` | Q4 |
| Landing page, `<meta name="description">` | `… driven from a menu-bar icon on your daily Mac. …` | `… driven from a window on your daily Mac. …` | Q4 |
| Landing page, hero paragraph | the README's first-paragraph sentence | the README's new sentence | Q4 |
| Landing page, Download the release | `Download the zip, open it and move MacMosh.app to Applications. No window opens: look for the M in the menu bar.` | `Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens.` | Q4 |
| The cask's `desc` (in `.github/workflows/macos-release-protected.yml`, pinned by `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`, and the tap's copy) | `Menu bar app for mosh and tmux sessions on another Mac` | `App for mosh and tmux sessions on another Mac`, or left as it is | Q11 |

The README's and landing page's caption "The menu under the M in the menu bar shows the same states and desks." stays true and is unchanged.

## 2. Goals, non-goals, anti-goals

**Goals**

1. MacMosh can always be reached, with or without the M: from the Dock, the app switcher, Spotlight and Finder.
2. Opening MacMosh shows its window, every time a person opens it.
3. Hiding is never quitting: Command-Q and closing the window leave every check and action running.
4. A real quit is always one click away (the M's menu, the Dock) and logout is never held up.
5. Start at login is a setting he switches on, and System Settings stays the record.

**Non-goals**

- A second program, a helper or a login agent of our own.
- A badge on the Dock icon, or notifications. (A Dock menu of MacMosh's own is the owner's question, **Q14**.)
- A menu of desks or Macs in the app's menu bar; the window and the M already have them.
- Changing what the window shows, beyond the two Settings rows.
- Removing the editing-keys monitor (approach 3.4 keeps it for now).
- Changing the cask beyond its description: `uninstall quit:` and login-item clean-up are section 10, risk 24.

**Anti-goals** (failures even if it works)

- Holding up a logout, restart or shutdown. Apple: for a Cocoa app, to "abort the termination sequence, implement this method and return NSTerminateCancel" [S14]; MacMosh never does.
- The updater's restart not quitting the old app.
- Checks that stop when the M is removed or hidden.
- A sample run, a test or a CI run that touches a person's real login items. (A throwaway CI runner is not a person's Mac; 7.2 uses one.)
- More words in the app than 1.9 lists.

## 3. Approaches

### 3.1 How Command-Q hides while every other Quit quits

All of these reach the app through `terminate(_:)` and the delegate's `applicationShouldTerminate(_:)`: the app menu's Quit item, any call of `terminate` [S10], a quit Apple event from another process [S13], and a logout, restart or shutdown [S14]. Apple's documentation gives no supported way to tell, inside `applicationShouldTerminate(_:)`, a Command-Q from the Dock's Quit: it says a Dock click arrives as the reopen Apple event [S13] but says nothing about what the Dock's Quit sends.

| | What it is | What it means for a person | Trade-off |
|---|---|---|---|
| A. Command-Q never reaches `terminate` (recommended) | The app menu's termination group is replaced [S25]: its Quit MacMosh item quits and has no key. Command-Q is read by the key monitor the app already has (started at launch, 3.4) and hides MacMosh [S12]. Every `terminate` is then a real quit, so the delegate never cancels one | The decided behaviour for Command-Q, the M and the Dock. The app menu's Quit MacMosh says what it does. A quit from outside the app also quits (**Question Q12**) | Command-Q appears in no menu, and does something other than what people expect: Apple's keyboard guidelines list "Command-Q | Quit the app." and say "In general, don’t repurpose standard keyboard shortcuts for custom actions. People can get confused when the shortcuts they know work differently in your app or game." [S33]; Apple's support page says "Command-Q: Quit the current app." [S35]. The owner decided otherwise; he should see these sentences. The monitor does not see keys while a menu is open [S30], so Command-Q with the M's menu open does nothing (the M's line loses its ⌘Q, **Question Q8**) |
| B. One gate in `applicationShouldTerminate(_:)` | The standard Quit item and Command-Q stay. The delegate cancels and hides, unless the M's Quit set a flag, or the current Apple event [S15] is a quit event (taken to be the Dock's Quit), or a logout was announced [S17] | The app menu's "Quit MacMosh ⌘Q" would hide, not quit | Rests on things Apple does not document: that the Dock's Quit is a quit Apple event and that it is current at that moment. A wrong guess cancels a logout [S14]; the quit-reason parameter exists only in an SDK header [S16] |
| C. Two programs | A helper shows the M and a main app shows the window | As decided | Ruled out by the owner: one program |

A is taken: it needs no guess about how macOS delivers a quit, and it cannot block a logout.

### 3.2 How opening shows the window, and how a start at login stays out of view

| | What it is | Trade-off |
|---|---|---|
| A. SwiftUI presents it; a login start hides (recommended) | The window scene's launch behaviour becomes `.presented`: "The scene will present itself in the absence of any previously restored scenes" [S6]. Restoration stays off [S7], so there never is one. Apple: on macOS the same behaviour "will also be used to determine which scene is presented when clicking on the icon of a running application with no visible windows" [S5]. The delegate's `applicationShouldHandleReopen(_:hasVisibleWindows:)`, called "before any of the default behavior happens" [S9], shows MacMosh again when it is hidden, brings a minimized window back [S36], and lets SwiftUI go on. A login start is found while AppKit handles the open-application event (below) and the app then hides itself [S12] | Uses Apple's documented path for launch and the Dock click. Two parts are not documented: whether a second open from Spotlight or with `open` presents the window (section 10, risk 1), and whether the window is already on screen when the app hides at a login start (risk 4) |
| B. The app opens it itself | Launch stays `.suppressed`; the delegate opens the window when the start is not a login start, and on every reopen | A login start would be quiet for certain, since nothing is presented at launch [S6]. But `.suppressed` also stops SwiftUI presenting the window on a Dock click [S5], so every Dock click and every start depends on the app opening a SwiftUI window from outside a view: `openWindow` is read from a view's environment [S8], and with the window closed and the M removed there may be no view to read it from. The only other way is to invoke the Window menu's entry for the window [S4] by its title, which Apple does not document as an interface |

A is taken: it keeps every ordinary start and every Dock click on Apple's documented path, and confines what is not documented to the login start, where a failure only shows the window.

**Note (2026-12-06, issue #241, from the first picture runs and three probe runs on GitHub's macOS 15.8.2 and 26.7.2 machines).** A's sentence "Restoration stays off [S7], so there never is one" is true of restored scenes and is not the whole condition. Apple's page for the modifier says the behaviour applies "in the absence of any previously saved state" [S5]. What the runs showed, the same on both machines unless a line says otherwise:

- macOS holds saved state for MacMosh at a launch in two cases. One is after the app ran for a while and did not quit normally: 75 seconds and a kill in the probe (a few seconds were not enough), and by the same reading a crash or a force quit. The other is after a normal quit when the person has turned off "Close windows when quitting an application", whose description is "Close app windows when you quit an app. The windows don't reopen automatically the next time you open the app." [S41].
- With saved state, **a direct start of the program inside the bundle presents no window**, at the start or later: restoration is off, so nothing is restored, and SwiftUI presents nothing either. CI's drives start the app that way and end it with a kill after a minute or more, which is why every start after a job's first showed no window.
- With saved state, **a start through Launch Services presents the window**: `open` [S40], which is how Finder, the Dock, Spotlight and the updater's reopen start MacMosh. This was tried after the kill and with windows kept at quit. So what a person sees is what rule 1 says, and the app does not change.
- A second open of the running app presents the window in that state too [S5].
- A direct start with the arguments `-ApplePersistenceIgnoreState YES` presents the window in both cases. Two searches of developer.apple.com and support.apple.com found no Apple page for that argument, so the only evidence is the runs.
- The Window menu holds no entry for the window while it is closed: its items were Minimize, Zoom and Bring All to Front. Apple says of a `Window` scene that "People open the window by selecting it in the Windows menu" [S42]; the entry is not there before the window has been opened. So the fallback that risks 1 and 25 name does not exist.

What follows (the coordinator's ruling of 6 December 2026, the plan's Task 20): the product stays as approach A describes. CI's drives pass `-ApplePersistenceIgnoreState YES` at their direct starts, and the pictures workflow gains one check of a person's start in that state: a start through `open` with windows kept at quit. The workflow turns that setting on and off on the runner; no script writes it.

A way for the app to open the window itself was probed and is not taken: half a second after launch, with no window, the app asked macOS to open it again (`NSWorkspace.shared.openApplication` on its own bundle, which by default opens "the already running app when present" [S43]). Written without a completion handler, that brought the window in every start with saved state on both machines, 0.1 to 0.5 seconds after the ask. With a completion handler the app stopped on macOS 15.8.2 right after the ask reached it, and not on macOS 26.7.2; Apple says AppKit runs that handler on a concurrent queue [S43], and the probe's handler was written in main-actor code. No crash report was found, so that cause is inferred. It would also sit in the launch path of every start for the sake of a start no person makes, and at a login start the app failed to recognise (risk 3) it could open the window that is meant to stay closed. If a person ever reports a launch with no window, this is where to look first.

**How the login start is found, in A.** Apple's archived guide says the open-application event is how an app learns it was launched, that it "may contain information about whether the application was launched as a login item" [S13], and that while handling it AppKit asks the delegate's `applicationShouldOpenUntitledFile:` [S13][S39]. The SDK names the field: `keyAELaunchedAsLogInItem`, "If present in a kAEOpenApplication event, application was launched as a login item" [S16]. `NSAppleEventManager.currentAppleEvent` returns the event being handled while "a handler that was registered with setEventHandler(_:andSelector:forEventClass:andEventID:) is being messaged" [S15]; Apple does not say that AppKit's own open-application handler is one (risk 3). So the delegate implements `applicationShouldOpenUntitledFile(_:)`, reads the current event there, notes whether it carries `keyAELaunchedAsLogInItem`, and, for a login start, logs `started at login` and calls `NSApp.hide(nil)` [S12]. It does not install its own handler for the open-application event: the guide says one installed in `applicationWillFinishLaunching:` "will replace the Application Kit version" [S13], and SwiftUI's own launch work may rest on AppKit's. What the method returns must leave SwiftUI's own launch as it was: Apple documents the answer only as whether "the application should open a new, untitled file" [S39], not what SwiftUI does with it, so the builder returns the value that keeps the window opening at an ordinary start, and the required check in 7.2, which now demands `window opened` at launch, proves it. Three more things are not documented: that SwiftUI's delegate adaptor passes `applicationShouldOpenUntitledFile(_:)` to MacMosh's delegate, that a start through `SMAppService.mainApp` carries the field, and when SwiftUI draws the window relative to this call. If either of the first two fails, the login start shows the window, as any start does. Step 9 of 7.3 settles all three.

### 3.3 Where the checks and the key reader start

Today the remote Macs' checks and the update schedule start as `.task` on the M's label, and the key reader starts when the window first appears (`MainWindow.onAppear`). Apple: "If the task doesn't finish before SwiftUI removes the view or the view changes identity, SwiftUI cancels the task" [S28]. With the M removable, the checks would stop; with a start that shows no window, Command-Q would do nothing.

| | Trade-off |
|---|---|
| Start all three once when the app has finished launching, from the app delegate (recommended) | Called "after the application's main run loop has been started but before it has processed any events" [S32]; tied to no view |
| A task the app object starts in its initializer | Runs before the run loop; the refresher and the updater are main-actor objects, so the builder would have to hop to the main actor anyway |

The key reader takes "is a desk being made" from the app's own `WindowActionRunner` (`forms.making`), which the app already holds, so it needs nothing from the window.

### 3.4 The editing-keys monitor

`WindowKeysMonitor` exists because an accessory app "doesn't have a menu bar" [S3] and CI showed the keys did not reach SwiftUI's menu. A regular app has one, but Apple's pages still do not say that the Edit menu's key equivalents then reach the fields, and only a CI run can show it.

| | Trade-off |
|---|---|
| Keep the monitor, start it at launch, add Command-Q to it (recommended) | No risk to paste and the other keys; the menus duplicate them harmlessly. A later pull request may remove the monitor once CI shows the Edit menu doing the work alone |
| Remove it now | Fewer lines, but paste could break again, and Command-Q needs a reader anyway (3.1 A) |

What the monitor does after the change: Command-Q is handled whenever MacMosh is the active app (`NSApp.isActive`), with or without a window; the editing keys and Command-W still act only when the MacMosh window or a sheet on it has the keyboard, as today.

One interaction the builder must handle: today the monitor leaves Command-W alone when a form is open, and the key then goes on. With a File > Close item on Command-W, the key would reach that item and close the window under the form. So File > Close follows the same rule (`WindowKeys.closes`): off while a sheet is open or a desk is being made.

### 3.5 Showing and hiding the M

| | What it is | Trade-off |
|---|---|---|
| A. A Settings checkbox, Show in menu bar (recommended) | The M's `isInserted` binding follows a saved setting: removing the M by hand sets it false [S18]; ticking the box brings the M back | Apple's guidance: "Let people — not your app — decide whether to put your menu bar extra in the menu bar. Typically, people add a menu bar extra to the menu bar by changing a setting in an app's settings window." [S23] Three words of new surface |
| B. No setting | Removing the M lasts until the next start | No words, but a removed M has no way back short of quitting |
| C. A View menu item | Same as A, in the menu bar | Adds a View menu only for this |

**How the setting reaches the M, in A.** Today the app observes only `MenuOnScreen`, so that nothing else redraws its scenes (issue #107), and the binding's getter is the constant `true`.

1. The value lives in `settings.json` as `showsInMenuBar` (absent means on), next to `checksForUpdates`.
2. `MenuOnScreen` gains one more published value, `inMenuBar`, set once from the file when the app starts (an unreadable file counts as on). It is separate from `shown` and does not pass through `HoldStill`: it changes only when a person ticks the box or drags the M out, never while the M's menu is open, so the scenes redraw only then. Nothing the window or the checks publish reaches it, which keeps #107's rule.
3. The binding's getter reads `inMenuBar`. Its setter, which macOS calls with false when a person drags the M out [S18], calls the same function the checkbox calls.
4. That one function, `SettingsRunner.setShowsInMenuBar(_:)`, works like today's `setChecksForUpdates(_:)`: it saves the value off the main thread, sets `MenuOnScreen.inMenuBar` through a closure the app hands it, logs, and reloads the Settings page. So an open Settings page shows the box cleared the moment the M is dragged out, and a tick on the box shows the M.
5. If the file cannot be read, `WorkhorseStore.saveSettings` refuses to write it ("refuse to overwrite a damaged file"); `inMenuBar` still changes, so the M follows for this run, and at the next start it shows again.

## 4. Rules of behaviour

1. **Launch by a person** (Finder, Dock, Spotlight, `open`): the window opens on its usual first page (rule 11 for none saved), MacMosh is a regular app with a Dock icon and its menu bar [S2], and the M is shown when **Show in menu bar** is on. The checks, the update schedule and the key reader start once (3.3). The app logs its activation policy [S38] once at start.
2. **Launch at login**: as rule 1, then MacMosh hides itself as soon as it learns it was started at login (3.2). If it cannot tell, the window stays open. The window may show for a moment first (section 10, risk 4).
3. **Second open while running** (Finder, a Dock click; Spotlight and `open` as far as risk 1 allows): if hidden, MacMosh shows again [S12]; if the window is closed, SwiftUI presents it [S5]; if it is minimized, it is brought back [S36]; if it is open, MacMosh comes to the front. The delegate's reopen handler does the first and third [S9] and logs `app reopened`. One window only: a `Window` scene is "a single, unique window" [S4].
4. **Dock click**: as rule 3. Apple counts a minimized window as visible here ("Miniaturized windows, windows in the Dock, are considered visible by this method" [S9]), so SwiftUI would not present the window; the handler brings it out of the Dock itself.
5. **Closing the window** (close button, Command-W, File > Close): the window closes and MacMosh hides [S12], as decided; it keeps running [S27]. The app does this when the MacMosh window is about to close [S37]. An action started in the window still finishes, as today. Command-W and File > Close close nothing while a sheet or the Remove confirmation is open or a desk is being made (3.4). **(Question Q6)**
6. **Command-Q** while MacMosh is the active app, with or without its window: MacMosh hides [S12] and logs `app hidden`. It never calls `terminate`. Nothing is cancelled. While a menu is open, Command-Q does nothing [S30].
7. **Quit**, every one of them (the M's Quit MacMosh, the app menu's Quit MacMosh, the Dock's Quit, a quit Apple event from any other process, logout, restart, shutdown, the updater): a real quit through `terminate(_:)`. The delegate never answers `terminateCancel` [S11][S14]. The log keeps `app quitting`. **(Question Q12)**
8. **A quit while the window is running an action** (making, renaming or removing a desk, naming a window): the app quits at once, as a quit from the M does today; the ssh call ends with it, and nothing on the remote Mac is undone. The next check, at the next start, shows whether the desk was made. A logout is not held for it (section 10, risk 22).
9. **The M removed by a person**: the binding turns false [S18]; MacMosh saves **Show in menu bar** as off through 3.5's one function, logs `menu-bar icon removed`, and keeps running. Nothing on screen says so.
10. **The M not shown by macOS**: nothing happens and nothing is shown; the app cannot know.
11. **First start with no remote Mac saved**: the window opens on Add a Mac (`WindowSelection.resolve`, unchanged). **(Question Q2)**
12. **Start at login**, the checkbox: ticking calls `register()` on `SMAppService.mainApp`, clearing calls `unregister()` [S19]. After either, and each time the Settings page opens, the box reads `status`. Each of Apple's documented answers [S19]:

    | Answer | Box | Line |
    |---|---|---|
    | `register()` succeeds | as `status` says | none |
    | `register()`: "If the service is already registered, this method returns kSMErrorAlreadyRegistered." | as `status` says | none: it is what he asked for |
    | `register()`: "If the service isn’t approved by the user, this method returns kSMErrorLaunchDeniedByUser." | as `status` says | `Allow in Login Items…` |
    | `unregister()` succeeds | as `status` says | none |
    | `unregister()`: "If the service is already unregistered, this method returns kSMErrorJobNotFound." | as `status` says | none: it is what he asked for |
    | any other error from either | as `status` says | `Couldn't change Open at login.` |
    | `status` is `.enabled`: "The service has been successfully registered and is eligible to run." | ticked | none |
    | `status` is `.requiresApproval`: "the user needs to take action in System Settings before the service is eligible to run" | ticked | `Allow in Login Items…` |
    | `status` is `.notRegistered` or `.notFound` ("An error occurred and the framework couldn’t find this service.") | clear | none |

    At most one line shows; the approval button wins over the refusal line. Registering means "the application launches on subsequent logins"; unregistering leaves MacMosh running [S19]. Nothing about login is stored in MacMosh's own files: macOS's record is the only one.
13. **The updater's restart**: unchanged in `Sources/MacMoshKit/Update/`. Install and Restart's quit stays `NSApplication.shared.terminate(nil)`, which rule 7 makes a real quit. The waiter's `/usr/bin/open` then launches the new app, which follows rule 1 and opens its window. A way back that `UpdateStartup` handles still quits in the app's initializer, before any scene exists, so no window shows; the Dock icon may show for that moment (section 10, risk 17). **(Question Q9)**
14. **Debug samples** follow every rule, except that **Open at login** talks to a stand-in and never to `SMAppService`, and **Show in menu bar** is saved in the sample's own settings folder. No unit test registers a login item.
15. **`settings.json` cannot be read**: the M shows (absent and unreadable both mean on), **Show in menu bar** shows the value in memory, a change to it lasts until the app quits (3.5, step 5), and the This Mac section shows the store's sentence as today. **Open at login** does not use the file and works as rule 12 says.
16. **An older MacMosh writing `settings.json`** (one the updater's way back started again, or one installed by hand): `AppSettings` is a plain `Codable` struct and `WorkhorseStore.saveSettings` writes only the fields that version knows, so its next save drops `showsInMenuBar`. The newer version then reads it as absent, which means on: the M comes back. Login is unaffected (rule 12).
17. **The menu-open signal** counts only menus that are not the app's main menu bar: a menu of MacMosh's menu bar must not start a check or hold the M's menu still. Apple: the tracking notice's object "is the main menu bar ([NSApp mainMenu]) or the root menu of a popup button" [S31].

## 5. What changes in the code

No new package, framework outside Apple's, entitlement or second program. Apple's `SMAppService` pages name no entitlement [S19]; the entitlements file and its test stay as they are.

- **`App/Info.plist`**: the `LSUIElement` key, which marks "an agent app that runs in the background and doesn’t appear in the Dock" [S1], is removed. `.regular` "is the default for bundled apps, unless overridden in the Info.plist" [S2].
- **`Tests/MacMoshKitTests/AppBundleTests.swift`**: expects no `LSUIElement` key instead of `true`.
- **`Sources/MacMoshApp/MacMoshApp.swift`**:
  - The M stays the first scene and the window the second, so the window is never the app's single primary scene, which "quits when the window closes" [S4].
  - The window: `.defaultLaunchBehavior(.presented)` in place of `.suppressed`; `.restorationBehavior(.disabled)` stays.
  - The M's `isInserted` binding: getter `screen.inMenuBar`, setter `SettingsRunner.setShowsInMenuBar(_:)`; it no longer calls `terminate` (3.5).
  - The two `.task`s move off the M's label to the delegate's start (3.3).
  - The tracking `.onReceive` stays on the label but ignores the main menu (rule 17).
  - `.commands`: About (opens the window on Settings at About, as the update line does today through `BoardOnScreen.askAbout`), Settings… on Command-comma (the window on Settings), the termination group replaced by Quit MacMosh without a key, Close on Command-W following `WindowKeys.closes`, the help item removed, and no View menu if SwiftUI allows it [S25].
  - `AppDelegate` gains: the start of the checks, the update schedule and the key reader, and the activation-policy log line [S38] (`applicationDidFinishLaunching(_:)` [S32]); `applicationShouldOpenUntitledFile(_:)`, which finds a login start and hides (3.2); `applicationShouldHandleReopen(_:hasVisibleWindows:)`, which unhides, brings a minimized MacMosh window back [S36] and returns true [S9]; an observer of the MacMosh window's `willCloseNotification` [S37] that hides the app (rule 5). It does not implement a cancelling `applicationShouldTerminate(_:)`.
  - The app makes `MenuOnScreen` before `SettingsRunner`, reads `showsInMenuBar` once for `inMenuBar`, and hands the runner a closure that sets it.
  - Comments that say "menu-bar app" or "no Dock icon" are corrected.
- **`Sources/MacMoshApp/MenuContent.swift`**: the Quit line loses `.keyboardShortcut("q")`; `openMacMosh` unhides MacMosh before opening the window, and keeps its request to come forward, which Apple says "doesn’t guarantee app activation" [S26]. Since issue #265, `showMacMosh` (which `openMacMosh` and every other way of opening the window from MacMosh's own items call) also orders the window to the front of its level with `orderFrontRegardless()` [S62] after opening it and before that request, so the window is in front whether or not macOS grants the request to become the active app [S61]; when it does not, the window is in front but not key, and a click in it makes MacMosh active, as the picture runs show (after the drive's click on the window's title bar the next read says `active=true`: in the run of 7 December 2026, 7 of 7 such reads on macOS 15 and 6 of 7 on macOS 26, where the one that still said `active=false` came after that run's click outside the window).
- **`Sources/MacMoshApp/Window/MainWindow.swift`**: no longer starts `WindowKeysMonitor` in `onAppear` (the delegate does, 3.3).
- **`Sources/MacMoshKit/Board/WindowKeys.swift` and `Sources/MacMoshApp/Window/WindowKeysMonitor.swift`**: Command-Q becomes the app's key, "hide", handled whenever MacMosh is the active app; the other keys keep today's guard on the MacMosh key window (3.4). The monitor's long comment gains a dated note.
- **`Sources/MacMoshKit/Menu/MenuOnScreen.swift`**: the published `inMenuBar` (3.5).
- **`Sources/MacMoshKit/Board/SettingsRunner.swift`**: `setShowsInMenuBar(_:)`, and the login checkbox's calls through the stand-in protocol below.
- **`Sources/MacMoshKit/Menu/MenuLog.swift` and `MenuLogTests`**: `menu-bar icon removed: quitting` becomes `menu-bar icon removed`; new fixed lines `app hidden`, `app reopened`, `started at login`, `activation policy: regular` (or the value found), `login item: on ok`, `login item: off ok`, `login item: failed`. No paths, no names.
- **`Sources/MacMoshKit/Model/AppSettings.swift`** (`settings.json`): one optional key, `showsInMenuBar`, absent meaning on (rules 15 and 16).
- **`Sources/MacMoshKit/Board/SettingsPage.swift`**: `SettingsWords` gains the four strings of 1.9; `ThisMacSettings` gains the two rows and the login line, from a pure rule that maps each answer of rule 12 to the box and the line, under test.
- **A new thin wrapper in `MacMoshApp`** over `SMAppService.mainApp` (`register()`, `unregister()`, `status`, `openSystemSettingsLoginItems()` [S19]) behind a protocol in MacMoshKit, so tests and samples use a stand-in.
- **`Sources/MacMoshApp/Window/SettingsPageView.swift`**: draws the two rows with `Toggle` as a checkbox, and the line or the button only when the rule says so.
- **`.github/workflows/ci.yml`**: the required check's app start (7.2).
- **`scripts/ci-open-menu.applescript`**: its comment "the only one for an app with no Dock icon" (7.2).
- **`scripts/ci/drive-window.sh`, `drive-menu.sh`, `drive-menu-bar.sh`, `menu-ax.applescript`, and the tools `menutool.swift`, `windowtool.swift`, `bartool.swift`**: 7.2. (`try-select.sh` and `try-title.sh` drive terminal apps and the host script, not MacMosh, and do not change.)
- **`.github/workflows/menu-pictures.yml`**: its comments about the window not showing at launch.
- **Words** (1.9): `README.md` and `marketing/index.html`, after **Q4**. The cask's `desc` only after **Q11**.

Untouched: `Sources/MacMoshKit/Update/`, `scripts/release*.sh`, `scripts/sign-app.sh`, `scripts/notarize.sh`, `scripts/import-signing.sh`, and, unless the owner answers Q11 with a change, `.github/workflows/macos-release-protected.yml` and `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.

## 6. Changes to earlier designs

Once this is approved, dated notes in these say what changed, as the main window design does for its own amendments:

- `2026-11-18-macmosh-v1-design.md`: the app is no longer "the native menu-bar app (SwiftUI `MenuBarExtra`, no Dock icon)".
- `2026-11-23-main-window-design.md`: section 4's non-goal "A Dock icon or app-switcher entry while the window is open"; section 6's "Quit when the icon is removed, as today" and "The window never opens at launch and is never restored" (it now opens at launch and is still never restored); section 5.3's "A Settings scene would have no menu to open it from" (the app menu now has Settings…, which opens the window's page, not a Settings scene).
- `2026-11-25-look-design.md`: "a Dock icon" under Out.

## 7. Testing

### 7.1 Automated, in MacMoshKit

- `WindowKeys`: Command-Q is "hide" with or without a window; Command-W's rule, now also File > Close's.
- The login rule: every row of rule 12's table gives the box's state and exactly the words of 1.6, with a stand-in for `SMAppService`.
- `AppSettings`: `showsInMenuBar` absent means on; false round-trips. A file written by today's `AppSettings` (without the key) reads as on. Unknown keys are not kept: the test pins that, so rule 16 stays true.
- `SettingsRunner.setShowsInMenuBar`: saves, sets the closure's value and reloads the page; with an unreadable file it saves nothing and still sets the value.
- `MenuOnScreen`: a change of `inMenuBar` does not change `shown`, and a new menu does not change `inMenuBar`.
- `SettingsPage`: the two rows and their words.
- `MenuLog`: the changed and new lines.
- `AppBundleTests`: no `LSUIElement`.
- The menu-open filter: the main menu is ignored, any other object counts.

### 7.2 On GitHub's runners

**The required check, `.github/workflows/ci.yml`.** It builds the app ad hoc, starts its executable on an empty support folder, and today fails if the log has `window opened` ("The MacMosh window never opens at launch") or `menu opened` before the M is clicked, then clicks the M with `scripts/ci-open-menu.applescript` and expects `menu opened`. After the change:

- `window opened` must appear within the check's 30 seconds after the start (the window opens at launch, on Add a Mac with no remote Mac saved). Its absence fails the check.
- The log must have `activation policy: regular` [S38], which proves the plist change reached the running app.
- `menu opened` must still be absent before the click. The window opening at launch must not log it, and a main-menu tracking notice no longer counts (rule 17), so this check now also proves the filter.
- The click on the M stays. `ci-open-menu.applescript` clicks the first item of the process's last menu bar. With its own menus MacMosh's process has more than one menu bar in System Events; the script already logs the count. Apple's pages do not say how System Events numbers an app's menu bars (section 10, risk 20); the comment "the only one for an app with no Dock icon" is corrected, and the count it logs shows the order on the first run.
- The check still ends the app with a signal, which no rule here changes.

**The picture runs (`menu-pictures.yml`).** CI starts the app by running its executable with a sample. What changes:

- `drive-window.sh`:
  - "the window does not open at launch" becomes "the window opens at launch" (`window opened` in the log and one MacMosh window).
  - The full-screen picture now expects MacMosh's Dock icon and its menu bar, where it checked for neither.
  - The check "Command-Q with the window in front leaves the app running", today reported and never failed, becomes "Command-Q hides MacMosh and leaves it running": it fails unless the app is still running, reports itself hidden [S12] and logs `app hidden`. A second Command-Q check after the window is closed proves the key works with no window (3.3).
  - New checks: Command-W with a form open leaves the window and the form (File > Close too); Command-W with no form closes the window and hides MacMosh (rule 5); the M's Quit quits; a quit Apple event sent on the runner quits (the nearest a runner gets to the Dock's Quit); the debug log's main-menu line lists exactly the menus and keys of 1.2; a click in MacMosh's menu bar logs no `menu opened`.
  - **A second open.** `open` with the sample's two variables passed as `--env` (the manual: "Adds VAR to the environment of the launched application.", and `-n` is the flag that opens "a new instance of the application(s) even if one is already running" [S40]) while the sample runs hidden, then with its window closed. Each must show the window, log `app reopened`, and leave exactly one MacMosh process. If a second process appears, it has the sample's settings rather than the runner's own, and the check fails and says so.
- `drive-menu.sh`: the window now opens at start, so it is closed (Command-W) right after the start, before the menu pictures. The two checks that a click on a state line "opens the window" (they wait for `window opened`) then still see that line, because the window is closed when they click. The same close goes first in `drive-menu-bar.sh`. The menu-bar pictures change: with MacMosh in front its menus take part of the bar.
- `menu-ax.applescript` reads the M as the first item of the last menu bar, like `ci-open-menu.applescript`; it has no comment about the Dock to change, but the same risk 20 applies.
- One sample start with **Show in menu bar** off checks that the app runs, that the checks still log, and that the window opens; then the box is ticked and the M appears; then the M is removed by setting the box and the window closed, and the app must still be running (the nearest a runner gets to risk 11).
- **Open at login** in a sample: the stand-in only, with each row of rule 12 pictured.
- **One real registration on the runner**, never on a person's Mac: the ad hoc build calls `register()`, logs `status`, calls `unregister()`, logs `status` again. This settles for ad hoc builds what risk 8 asks.

What a runner cannot show: a real Dock click, the Dock menu, a logout, a login start, Command-dragging the M out, what System Settings shows, and the update from a 1.1.x copy.

### 7.3 On a real Mac

The agent installs the build and reads the app's log over ssh; the owner's hands and eyes do the steps, on his daily Mac.

1. **Open MacMosh from Applications.** Expect: the Dock icon, MacMosh's menus at the left of the menu bar, the M at the right, and the window in front.
2. **Close the window.** Expect: the window closes, the app before it comes forward, and MacMosh stays in the Dock with the M.
3. **Click the Dock icon.** Expect: the window opens again.
4. **Minimize the window (Window > Minimize), then click the Dock icon.** Expect: the window comes back out of the Dock.
5. **Press Command-Q.** Expect: MacMosh goes out of view, the app before it comes forward, and its Dock icon stays.
6. **Double-click MacMosh in Applications.** Expect: MacMosh comes back with its window.
7. **Press Command-Q again, then open MacMosh from Spotlight.** Expect: MacMosh comes back with its window (risk 1).
8. **Close the window, then hold Command and drag the M out of the menu bar.** Expect: MacMosh keeps running and its Dock icon stays (risk 11). Click the Dock icon, open Settings: **Show in menu bar** is clear. Tick it. Expect: the M comes back.
9. **Tick Open at login, then log out and log in.** Expect: MacMosh's Dock icon and the M, no window (if Q1 is answered as recommended). Watch for the window showing for a moment and say how long (risk 4). The agent reads `started at login` in the log (risk 3). Look in System Settings > General > Login Items & Extensions. Expect: MacMosh among the apps that open at login, and note where and under what heading, and any notice macOS showed when the box was ticked (risk 5).
10. **Control-click the Dock icon and open its Options.** Note whether it has an Open at Login item. If it does, choose it, then open MacMosh's Settings: the **Open at login** box should match (risk 6).
11. **Choose Quit in the Dock icon's menu.** Expect: MacMosh quits (the Dock icon goes) (risk 19).
12. **Open it again and choose Quit MacMosh in the M's menu.** Expect: it quits.
13. **Open it again, press Command-Tab to MacMosh in the app switcher and, still holding Command, press Q.** Note what happens; if Q12 is answered as recommended, MacMosh quits.
14. **With MacMosh running, choose Restart in the Apple menu and confirm.** Expect: the Mac restarts without waiting on MacMosh.
15. **At the next release, with Open at login ticked, Install and Restart from a 1.1.x copy.** Expect: MacMosh opens again as the new version, with a Dock icon and its window, and any Dock icon of the old copy goes at once (risks 10 and 17). Then log out and log in. Expect: MacMosh starts (risk 7).
16. **With another app's window over MacMosh's window, click Open MacMosh in the M's menu.** Expect: MacMosh's window in front (issue #265). Note whether typing reaches it at once or only after a click in it.

If something's off:

- **No Dock icon after step 1, or after step 15**: the agent reads the `activation policy` log line and which version is running (section 10, risk 16).
- **The window does not open at step 3, 4, 6 or 7**: the agent reads the log for `app reopened` (risks 1 and 2).
- **MacMosh quits at step 8**: risk 11 happened; the fallback there applies.
- **The window opens and stays at step 9**: the login start was not recognised (risk 3); harmless, and reported.
- **Step 14 waits or asks about MacMosh**: a release-blocking defect (anti-goal); the agent reads the log.

## 8. Order of work

1. The app: everything in section 5 except the words outside the app and the cask, with section 7's tests and CI changes. Version unchanged.
2. The README and the landing page (1.9), after the owner's yes on Q4.
3. The cask's `desc`, only if the owner answers Q11 with a change: its own pull request, because it edits the protected release workflow and its test, plus the tap's copy by hand. Issue #246 (a disk image beside the zip) will change the same workflow and the README's and landing page's install words; whichever of the two lands second is rebased on the first and its words checked again. Neither is designed around the other here.
4. Section 7.3 on the owner's Mac, with the next release for step 15.

## 9. Questions for the owner

Answered on 6 December 2026: the owner took the recommendation in every question below, so each recommended answer is now a decision. The questions stay here as the record of what was asked.

Each has the designer's recommendation first.

- **Q1. Start at login.** (a) Off at first. (b) Where and in what words: a checkbox `Open at login` under This Mac on the Settings page (recommended), or in the M's menu, or in the app menu. (c) A login start hides MacMosh, so only the Dock icon and the M show, accepting that the window may show for a moment first (recommended); or the window as at any start.
- **Q2. The first start with no remote Mac.** The window opens on today's Add a Mac page with today's words (recommended), or a new first page.
- **Q3. Removing the M and getting it back.** A checkbox `Show in menu bar` under This Mac, cleared when the M is dragged out and ticked to bring it back (recommended); or no setting, so the M comes back at the next start; or a View menu item.
- **Q4. The words in the README and on the landing page**: the README's first paragraph, step 6, First use step 2 and a new "If something's off" line; the landing page's description, hero paragraph and Download the release text; all as 1.9 proposes (recommended), or other words.
- **Q5. The app menu's Quit item and Command-Q.** (i) The app menu has `Quit MacMosh` with no key, which quits; Command-Q hides and appears in no menu (recommended: no item says Quit and hides). (ii) The standard `Quit MacMosh ⌘Q`, which hides; the words would say Quit and the item would not quit. (iii) No Quit item in the app menu at all, strictly "Quit is in the M's menu and on the Dock"; Command-Q hides. Whichever he picks, Apple's guidance is against repurposing Command-Q [S33].
- **Q6. Closing the window: a departure from what was decided on 5 December, offered only so it is seen.** The decision is the rule: closing the window hides MacMosh, so the app before it comes forward. The departure would be that the window only closes and MacMosh stays the app in front, as most Mac apps with a Dock icon do, so a person can choose Settings… or Window > MacMosh straight away. Recommendation: keep the decision.
- **Q7. About MacMosh** in the app menu opens the window's Settings at its About section, where the version and updates already are (recommended); or macOS's standard About panel, a second place for the version.
- **Q8. The M's Quit line loses its ⌘Q**, since Command-Q now hides (recommended); or keep it, so Command-Q with the M's menu open quits.
- **Q9. After Install and Restart**, the new version opens with its window, as any open does (recommended); or quietly, without it.
- **Q10. The app's menu bar** as 1.2 lists it: MacMosh, File (Close only), Edit, Window; no View menu and no Help item (recommended). Or keep SwiftUI's View menu and Help item, as Apple's guidance ("Provide a View menu even if your app supports only a subset of the standard view functions." [S23]) and support page ("Each app has a Help menu to make it easy to get information about using the app." [S22]) lean.
- **Q11. The cask's description.** Changing it edits `.github/workflows/macos-release-protected.yml` and `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`, which the decided points said stay untouched. (a) Change it to `App for mosh and tmux sessions on another Mac`, in its own pull request ordered with issue #246's change to the same workflow (recommended: "Menu bar app" will no longer be true). (b) Leave it as it is.
- **Q12. A quit from outside MacMosh** (another app or script sending a quit, Activity Monitor's Quit, and the app switcher's Q if it sends one). Apple's documentation gives no supported way to tell these from the Dock's Quit (3.1), and does not document what the app switcher does on Q at all. (a) They quit, like the Dock's Quit (recommended: the alternative needs approach 3.1 B, whose wrong guess blocks a logout [S14]). (b) They hide, as Command-Q does, accepting that approach.
- **Q13. The words when macOS needs his approval for Open at login.** (a) One button, `Allow in Login Items…`, with no sentence (recommended: it names the place and the action). (b) A sentence and a button, `Allow MacMosh in Login Items.` and `Open Login Items…`.
- **Q14. A Dock menu of MacMosh's own.** Apple suggests one where a menu bar extra may be hidden: "People can hide or choose not to use your menu bar extra, but a Dock menu is aways available when your app is running." [S23] (a) None: a click on the Dock icon already opens the window, which holds everything (recommended). (b) One item, `Open MacMosh`, in the Dock icon's menu, which would add those words to 1.9.

## 10. Risks and open points

1. **A second open from Spotlight or with `open`.** Apple says the launch behaviour decides which scene is presented when "clicking on the icon of a running application with no visible windows" [S5], and that reopen events are "sent whenever the Finder reactivates an already running application because someone double-clicked it again or used the dock to activate it" [S9]. Neither page mentions Spotlight or `open`; that they arrive the same way is unverified. CI's `open` check and steps 6 and 7 of 7.3 settle it. If the window does not show, the delegate opens it through the Window menu's entry for it [S4]. (Note, 2026-12-06: that entry does not exist while the window is closed; see the note in 3.2. In the probe runs a second open presented the window on both machines, so the fallback is not needed.)
2. **A Dock click on a hidden app.** Apple's guidance says clicking the Dock icon brings an app's windows to the front [S23] and that `unhide(_:)` "Restores hidden windows to the screen and makes the receiver active" [S12], but no page says the reopen event unhides. The delegate unhides itself; steps 3, 6 and 7 settle it.
3. **Knowing a start was at login** (3.2). Not documented: that SwiftUI's delegate adaptor passes `applicationShouldOpenUntitledFile(_:)` on, and that a start through `SMAppService.mainApp` carries `keyAELaunchedAsLogInItem` [S16][S13]. Also not documented: that `currentAppleEvent` returns the launch event while AppKit handles it. Apple's sentence covers a handler "registered with setEventHandler(_:andSelector:forEventClass:andEventID:)" [S15] and does not say that AppKit's own open-application handler is one. If any of the three fails, the window shows at login. Step 9 settles it.
4. **The window showing for a moment at a login start.** Apple does not document when SwiftUI draws a `.presented` window relative to the open-application event. Step 9 shows whether, and for how long; if it is visible, the owner chooses again under Q1 (c), knowing what it looks like.
5. **What macOS shows when MacMosh becomes a login item**, and under which heading of Login Items & Extensions it is listed: Apple's `SMAppService` pages do not say [S19], and the support page names the list of items that open at login without saying how an app's own registration appears there [S20]. Step 9 settles it.
6. **The Dock menu's Options and Open at Login.** Apple's Dock page names only "Options > Keep in Dock" [S34]. Whether a running regular app's Dock menu also offers an Open at Login item, and whether `SMAppService.mainApp.status` follows it, is not documented. Step 10 settles it; if the box does not follow, the box shows only what `status` says, which is still macOS's record for this kind of registration.
7. **The registration across an update.** Apple's pages do not say how `SMAppService.mainApp` identifies the app (by its path, its identifier or its signature), so whether a registration survives the updater's swap of the bundle is unknown. Step 15 settles it; if it does not survive, the box reads clear after the update, which is at least true.
8. **Builds signed ad hoc** (the README's source build). Apple's pages name no signing requirement for `SMAppService.mainApp`. The runner's one real registration (7.2) shows what an ad hoc build gets; if `register()` fails there, a source build shows `Couldn't change Open at login.`, which is true.
9. **System Settings > Menu Bar's per-app switch.** Apple's support page says only "Some applications provide menu bar items for extra functionality." and "Select to show in the menu bar." [S21]; it does not say what an app is told when its switch is off. MacMosh no longer depends on the M either way; whether **Show in menu bar** follows that switch is unknown.
10. **The M hidden while MacMosh is in front.** With its own menus in the bar, macOS may hide the M to make room [S23]. Harmless now; worth knowing when reading a report like #240.
11. **Removing the M with no window open.** Apple's `MenuBarExtra` page says "An app that only shows in the menu bar will be automatically terminated if the user removes the extra from the menu bar." [S18], while the `isInserted:` initializer's page says only that "the binding will be set to false" [S18]. With a Dock icon MacMosh is not an app that only shows in the menu bar, but Apple does not say how SwiftUI judges that: by the scenes, by the open windows, or by the activation policy. CI's sample with the box cleared and the window closed (7.2) and step 8 of 7.3 settle it. If MacMosh quits there, the fallback is that a drag of the M out is not honoured (the binding's getter stays true for the run, so the M comes back) and the box is the only way to hide it. That fallback is itself unproven: nothing Apple documents says a getter that stays true stops SwiftUI from quitting the app. It would also go against what the owner decided, that MacMosh keeps running when a person removes the M. So if step 8 shows MacMosh quitting, the builder stops there and the owner decides before any fallback is built.
12. **The window as the primary scene.** Apple: a single-window app "quits when the window closes" [S4]. The M stays the first scene so this does not apply, and the delegate already answers false to closing the last window [S27]. Settled with risk 11.
13. **The menu-open signal.** Apple names two objects for the tracking notice [S31]. Which one the M's own menu carries is not documented; the log line has recorded it since the main window design. If it is the main menu bar, rule 17 would also drop the M's menu; the required check's click on the M (7.2) shows it before merge.
14. **The Edit menu in a regular app.** Whether its key equivalents now reach the fields without the monitor is not documented (3.4). Kept as is; a later pull request may remove the monitor.
15. **An empty View menu and the Help menu.** Apple's pages do not say whether SwiftUI drops a View menu whose groups are all replaced, or what the Help menu shows with no help item [S25]. CI's main-menu line shows it. What it showed, and what the app now does, is in the note "Gate A3: the View and Help menus" under Notes from building.
16. **Turning off `LSUIElement` across an update.** The first copy to get this change by Install and Restart is an agent app swapping in a regular one. Apple's documentation does not say when macOS reads the new value for a bundle replaced at the same path. The `activation policy` log line and step 15 settle it.
17. **A Dock icon for a moment when the app quits at start.** A regular app gets a Dock icon when it starts [S2]; `UpdateStartup` may quit it in the initializer (the way back, or an old copy whose bundle was already replaced), and Apple does not document whether the icon then shows briefly. Harmless; step 15 watches for it.
18. **Conventions this gives up.** Apple's keyboard guidelines list Command-Q as "Quit the app." and say not to repurpose standard shortcuts [S33]; Apple's support page says "Command-Q: Quit the current app." [S35]; the menu-bar guidelines list "Quit YourAppName | Quits your app." [S23]; and the Mac App Store's rules (which do not bind MacMosh, sold outside it) ask that apps not "spawn processes that continue to run without consent after a user has quit the app" [S29]. The owner decided to hide on Command-Q; the README line of 1.9 tells a person how to quit.
19. **The Dock menu's Quit.** The decided point relies on it, but Apple's pages do not list the items of a running app's Dock menu: the Dock page names its "shortcut menu", "Force Quit" and "Options > Keep in Dock" [S34], and the guidelines say only that it "presents both system-provided and custom items" [S24]. Step 11 settles it; whatever it sends reaches `terminate`, which rule 7 makes a real quit.
20. **How System Events numbers a regular app's menu bars.** `ci-open-menu.applescript` and `menu-ax.applescript` click the first item of the process's last menu bar, which was its only one. Apple's pages read for this design do not say whether the menu bar extras stay last once the app has its own menu bar. The count both scripts log settles it on the first CI run; if the order differs, both pick the bar that holds one item, the M.
21. **CI does not start the app the way a person does.** Its executable start may not get the same launch events as a start through Finder. The second-open checks use `open` on the runner, with the sample's variables, and fail if a second copy starts.
22. **A logout while a desk is being made.** Install and Restart waits for the window's actions; a logout does not and must not (anti-goal). The ssh call ends with the app, as when he quits from the M today. Whether the desk was made is not known until the next check; nothing on the remote Mac is left half-made by MacMosh itself, since the script does each step there.
23. **Settings written by an older copy** drop `showsInMenuBar` (rule 16), and an unreadable `settings.json` cannot keep a change (rule 15). Both end with the M shown, which is the safe side.
24. **The cask.** Homebrew's rules for `desc` were not read (the research for this design was limited to Apple's documentation); the builder runs the tap's own checks on any new line. The cask has no `uninstall quit:` and no clean-up of a login item, so `brew uninstall` while MacMosh runs leaves it running, and a login item whose app was removed stays listed: Apple's support page says "If you see a yellow triangle next to an item, the item won't open automatically because it was moved or deleted." [S20]. Not changed here; the cask's own pull request (Q11, or #246's) is the place to read Homebrew's documentation and decide.
25. **Opening the window from outside a view.** If risk 1 forces the app to open the window itself, the Window menu's entry is the fallback, not a view that may not exist (3.2 B). (Note, 2026-12-06: the probe found no such entry while the window is closed; the way that did open it from outside a view is a second open of the app, see the note in 3.2.)

## 11. Left to the builder

- The names of types and files beyond section 5.
- How the two checkboxes sit in the This Mac grid, within the look's sizes.
- How the delegate reaches the refresher, the updater and the key reader to start them (closures handed to it, or a shared object).

## Notes from building (7 December 2026)

**Gate A3: the View and Help menus.** GitHub's picture run on 4f3ff00 printed the main menu as `MacMosh File Edit View Window Help` on macOS 15 and on macOS 26, with View and Help both empty (no item with a key): replacing a menu's groups with nothing [S25] empties the menu and keeps its title in the bar. Asked on 7 December 2026, the owner chose to remove both, as approved in 1.2. The SwiftUI pages read for this design document no way to take a top-level menu out of the bar: `init(replacing:addition:)` is "the complete replacement of the contents of the indicated group" [S25], and no page says whether a menu whose groups are all replaced keeps its title. So the app hides the two top-level items itself (`MainMenuTrim`, called once when launching ends and again on every `NSApplication.didUpdateNotification`), for three reasons:

- Hidden, not deleted. The app did not make these items (SwiftUI builds the menu bar from the scene's commands), so it treats the list of top-level items in the app's main menu bar [S45] as SwiftUI's and leaves it as it is; no page says what SwiftUI does when an item it made is gone. Hiding sets one property of the item and takes nothing out of the menu's items, and Apple says "Hidden menu items (or items with a hidden superitem) do not appear in a menu and do not participate in command key matching." [S44].
- Looked at again each time AppKit finishes updating its windows. No page says whether SwiftUI later shows the items again, makes new ones, or assigns a new main menu [S45]. The notice is "Posted at the end of the updateWindows() method" [S47], and that method "is invoked automatically in the main event loop after each event when running in `NSDefaultRunLoopMode` or `NSModalRunLoopMode`. This method is not invoked automatically when running in `NSEventTrackingRunLoopMode`." [S49]. So the app looks again after each event in the default and modal run-loop modes, and not while the event-tracking mode runs. One observer covers all three; the cost is reading the bar's handful of items after each such event, and writing only when one of the two is showing.
- The Help menu stays the app's `helpMenu`. Apple: "When the value is `nil`, AppKit installs Spotlight menu items on the menu of its choosing. To suppress Spotlight help items altogether, specify a menu that doesn’t appear on the menu bar." [S46]. The app reads a Help menu whose top-level item is hidden as such a menu; no page says so in those words.

No page states whether SwiftUI shows the two again, or whether it rebuilds the main menu over a change made through AppKit. The picture run shows it: "the app hid the View and Help menus" (the `main menu hid:` lines since the start name both), "the main menu is the design's" (hidden items are now left out of the `main menu:` line, so with both hidden it reads `MacMosh File Edit Window`), and, at the end of the sample, "the View and Help menus stayed hidden", whose detail counts the sample's `main menu hid:` lines, so a reader sees how many times the app had to hide them again. The four AppKit pages [S44] to [S47] were read on 6 and 7 December 2026, and [S48] and [S49] on 7 December 2026.

**`Open MacMosh` did not always bring the app forward on macOS 26 (run of 7 December 2026).** In the picture run on the Gate A3 change, the check "Open MacMosh brings the app forward with its window focused" differed twice in about 63 tries on macOS 26 and never on macOS 15: after the launch window was closed (which hides MacMosh), `Open MacMosh` in the M's menu opened the window, and about 3 seconds later the app was not the active one. The same steps passed in the same sample's later starts. The call is the one section 5 keeps, `activate()`, which "doesn’t guarantee app activation" [S26]; release 1.1.0 makes the same call. No cause is known and no fix is proposed here. The app now logs `app state: active`, `app state: not active`, `app state: hidden` and `app state: shown` when AppKit posts the four notices [S50][S51][S52][S53], and `show MacMosh: hidden=… active=…` when it is asked to show itself [S54][S55]; the drive notes the app's state before it opens the M's menu and in the finding's detail. The next run's log is read for the state before each case. Whether it happens on a real Mac is for section 7.3. Apple's release notes say activation is a request that macOS does not always honour [S61], which fits these cases, though no run showed it for them; what this note measured, MacMosh not active after `Open MacMosh`, is not changed by the fix, and where the window stands is answered in the next paragraph (issue #265).

**Answered by issue #265's probe: the window is now ordered in front whether or not the request is granted.** On release 1.1.1 (macOS 27.2.1), the owner found that with MacMosh's window open behind another app, `Open MacMosh` in the M's menu left the window in the background; his Mac's log showed macOS made MacMosh the front app once in five clicks. Apple: "In macOS 14, app activation is driven by user intent. It is treated by the system as a request and is not always guaranteed to be honored or to succeed." [S61]. The probe on GitHub's runners (run 47919160557, a Finder window over MacMosh's window before each click, five tries each) found that without the request the window came in front in 0 of 5 tries, and with `orderFrontRegardless()` on the window in 5 of 5, on macOS 15 and on macOS 26 alike. `orderFrontRegardless()`: "Moves the window to the front of its level, even if its application isn’t active, without changing either the key window or the main window." [S62]. So `showMacMosh` now orders the window in front with it after opening the window and before the request (section 5): when macOS grants the request, nothing changes; when it does not, the window is in front but not key, and a click in it makes MacMosh active, as the picture runs show (after the drive's click on the window's title bar the next read says `active=true`: in the run of 7 December 2026, 7 of 7 such reads on macOS 15 and 6 of 7 on macOS 26, where the one that still said `active=false` came after that run's click outside the window). The picture run's "window-behind" sample checks it with the request left out (the debug app's `MACMOSH_SAMPLE_NO_ACTIVATE`), reading the windows' order with windowtool's `order` [S63]; step 16 of section 7.3 checks it on a real Mac.

**File > Close is off when it closes nothing.** The item was always enabled, and with a form or the Remove confirmation open, or while a desk was being made, a click on it did nothing (3.4, rule 5). It is now enabled exactly when the MacMosh window is the active scene and `WindowKeys.closes` is true for it: the window publishes that value for its scene with `focusedSceneValue(_:_:)` [S56], the Close item reads it with `@FocusedValue` [S57] and is `disabled(_:)` [S58] when it is not true. Command-W with a form open is taken by the key monitor, which calls the same close and closes nothing, so it stays silent; Apple's pages do not say what `@FocusedValue` reads while a sheet has the keyboard, or that `disabled(_:)` greys a command's menu item, and the picture run's two File > Close checks and the owner's sitting show both.

## 12. Sources

Read on 6 and 7 December 2026, from Apple's documentation data and pages. The four Apple Support pages and the App Review Guidelines were read through a fetch tool that returns quoted passages, not the raw page; [S16] and [S40] were read from the files on this Mac.

- [S1] Apple, `LSUIElement`: "A Boolean value indicating whether the app is an agent app that runs in the background and doesn’t appear in the Dock." https://developer.apple.com/documentation/bundleresources/information-property-list/lsuielement
- [S2] Apple, `NSApplication.ActivationPolicy.regular`: "The application is an ordinary app that appears in the Dock and may have a user interface."; "This policy is the default for bundled apps, unless overridden in the Info.plist." https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/regular
- [S3] Apple, `NSApplication.ActivationPolicy.accessory`: "The application doesn’t appear in the Dock and doesn’t have a menu bar, but it may be activated programmatically or by clicking on one of its windows."; "This corresponds to value of the LSUIElement key in the application’s Info.plist being 1." https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory
- [S4] Apple, `Window` (macOS 13.0): "A scene that presents its content in a single, unique window."; "The system uses the title to identify the window to people using your app in the window’s title bar or in the list of available singleton windows that the Windows menu displays automatically."; "People open the window by selecting it in the Windows menu, but you can also open the window programmatically using the openWindow action"; "If the window is already open when you call this action, the action brings the open window to the front."; "If your app uses a single window as its primary scene, the app quits when the window closes." https://developer.apple.com/documentation/swiftui/window
- [S5] Apple, `defaultLaunchBehavior(_:)` (macOS 15.0): "This behavior can be used to define if a scene is shown on application launch in the absence of any previously saved state."; "On macOS, this behavior will also be used to determine which scene is presented when clicking on the icon of a running application with no visible windows." https://developer.apple.com/documentation/swiftui/scene/defaultlaunchbehavior(_:)
- [S6] Apple, `SceneLaunchBehavior.presented` (macOS 15.0): "The presented behavior. The scene will present itself in the absence of any previously restored scenes."; `.suppressed`: "The suppressed behavior. The scene will not present itself in the absence of any previously restored scenes." https://developer.apple.com/documentation/swiftui/scenelaunchbehavior/presented , https://developer.apple.com/documentation/swiftui/scenelaunchbehavior/suppressed
- [S7] Apple, `restorationBehavior(_:)` (macOS 15.0): "The value you specify determines how the system will restore windows from a previous run of your application."; `SceneRestorationBehavior.disabled`: "The disabled behavior. The scene’s windows will not be restored." https://developer.apple.com/documentation/swiftui/scene/restorationbehavior(_:) , https://developer.apple.com/documentation/swiftui/scenerestorationbehavior/disabled
- [S8] Apple, `OpenWindowAction` (macOS 13.0): "Use the openWindow environment value to get the instance of this structure for a given Environment."; "If the targeted scene is a Window, the system orders it to the front." https://developer.apple.com/documentation/swiftui/openwindowaction
- [S9] Apple, `applicationShouldHandleReopen(_:hasVisibleWindows:)`: "These events are sent whenever the Finder reactivates an already running application because someone double-clicked it again or used the dock to activate it."; "If you implement this method in your application delegate, it will be called before any of the default behavior happens."; "Miniaturized windows, windows in the Dock, are considered visible by this method, and cause flag to return true, despite the fact that miniaturized windows return false when sent an isVisible message." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldhandlereopen(_:hasvisiblewindows:)
- [S10] Apple, `applicationShouldTerminate(_:)`: "This method is called after the application’s Quit menu item has been selected, or after the terminate(_:) method has been called." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldterminate(_:)
- [S11] Apple, `terminate(_:)`: "If applicationShouldTerminate(_:) returns NSApplication.TerminateReply.terminateCancel, the termination process is aborted and control is handed back to the main event loop." https://developer.apple.com/documentation/appkit/nsapplication/terminate(_:)
- [S12] Apple, `hide(_:)`: "Hides all the receiver’s windows, and the next app in line is activated."; `unhide(_:)`: "Restores hidden windows to the screen and makes the receiver active."; `isHidden`: "A Boolean value indicating whether the app is hidden." https://developer.apple.com/documentation/appkit/nsapplication/hide(_:) , https://developer.apple.com/documentation/appkit/nsapplication/unhide(_:) , https://developer.apple.com/documentation/appkit/nsapplication/ishidden
- [S13] Apple, Cocoa Scripting Guide (archived), "How Cocoa Applications Handle Apple Events": "These events can also be sent by other applications and by users executing scripts."; "The open application (or launch) Apple event is received when the application is launched."; "The application determines if a new, untitled document should be created by invoking the application delegate’s applicationShouldOpenUntitledFile: method."; "Starting in OS X version 10.4, an open application Apple event may contain information about whether the application was launched as a login item or as a service item."; "The reopen (or reopen application) Apple event is received when the application is reopened—for example, when the application is open but not frontmost, and the user clicks its icon in the Dock."; "The quit (or quit application) Apple event is received when your application is terminated."; "If the application is not NSDocument-based, the application delegate is sent this message (if it is implemented): applicationShouldTerminate:"; "A good place to install event handlers is in the applicationWillFinishLaunching: method of the application delegate. At that point, the Application Kit has installed its default event handlers, so if you install a handler for one of the same events, it will replace the Application Kit version." https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/ScriptableCocoaApplications/SApps_handle_AEs/SAppsHandleAEs.html
- [S14] Apple, Daemons and Services Programming Guide (archived), "The Life Cycle of a Daemon": "For Cocoa applications, termination is partly handled by the Application Kit, which calls the applicationShouldTerminate: delegate method. To abort the termination sequence, implement this method and return NSTerminateCancel; otherwise, termination of your application continues normally." https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/Lifecycle.html
- [S15] Apple, `NSAppleEventManager.currentAppleEvent`: "Returns the descriptor for currentAppleEvent if an Apple event is being handled on the current thread."; "An Apple event is being handled on the current thread if a handler that was registered with setEventHandler(_:andSelector:forEventClass:andEventID:) is being messaged at this instant". https://developer.apple.com/documentation/foundation/nsappleeventmanager/currentappleevent
- [S16] Apple, macOS 27.2 SDK, `AE.framework/Headers/AERegistry.h`: `keyAELaunchedAsLogInItem = 'lgit'`, "If present in a kAEOpenApplication event, application was launched as a login item and probably shouldn't open up untitled documents, etc. Mac OS X 10.4 and later."; `kAEQuitReason = 'why?'`, "in a kAEQuitApplication event, this parameter if present is the reason the quit is being sent. The possible values are kAEQuitAll, kAEShutDown, kAERestart, kAEReallyLogOut".
- [S17] Apple, `NSWorkspace.willPowerOffNotification`: "A notification that the workspace posts when the user requests a logout or powers off the device." https://developer.apple.com/documentation/appkit/nsworkspace/willpoweroffnotification
- [S18] Apple, `MenuBarExtra` (macOS 13.0): "An app that only shows in the menu bar will be automatically terminated if the user removes the extra from the menu bar."; "For apps that only show in the menu bar, a common behavior is for the app to not display its icon in either the Dock or the application switcher. To enable this behavior, set the LSUIElement flag in your app’s Information Property List file to true." `init(isInserted:content:label:)`: "If the user removes the item from the menu bar, the binding will be set to false."; its parameter: "Whether the item is inserted in the menu bar. The item may or may not be visible, depending on the number of items present." `init(content:label:)`: "When this item is removed from the system menu bar by the user, the application will be automatically quit. As such, it should not be used in conjunction with other scene types in your App." https://developer.apple.com/documentation/swiftui/menubarextra , https://developer.apple.com/documentation/swiftui/menubarextra/init(isinserted:content:label:) , https://developer.apple.com/documentation/swiftui/menubarextra/init(content:label:)
- [S19] Apple, `SMAppService` (macOS 13.0). `mainApp`: "Use this SMAppService to configure the main app to launch at login." `register()`: "If the service corresponds to the main application, the application launches on subsequent logins."; "If the service is already registered, this method returns kSMErrorAlreadyRegistered."; "If the service isn’t approved by the user, this method returns kSMErrorLaunchDeniedByUser." `unregister()`: "If the service corresponds to the main application, it continues running, but becomes unregistered to prevent future launches at login."; "If the service is already unregistered, this method returns kSMErrorJobNotFound." `Status.enabled`: "The service has been successfully registered and is eligible to run." `Status.requiresApproval`: "The Service Management framework successfully registered this service, but the user needs to take action in System Settings before the service is eligible to run. The framework also returns this status if the user revokes consent for the service to run in System Settings." `Status.notRegistered`: "The service hasn’t registered with the Service Management framework, or the service attempted to reregister after it was already registered." `Status.notFound`: "An error occurred and the framework couldn’t find this service." `openSystemSettingsLoginItems()`: "Opens System Settings to the Login Items control panel." https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp , https://developer.apple.com/documentation/servicemanagement/smappservice/register() , https://developer.apple.com/documentation/servicemanagement/smappservice/unregister() , https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum , https://developer.apple.com/documentation/servicemanagement/smappservice/opensystemsettingsloginitems()
- [S20] Apple Support, "Change Login Items & Extensions settings on Mac": "To change these settings, choose Apple menu > System Settings, click General in the sidebar, then click Login Items & Extensions."; "Choose login items that open automatically when you log in."; "If you see a yellow triangle next to an item, the item won't open automatically because it was moved or deleted." https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac
- [S21] Apple Support, "Change Menu Bar settings on Mac": "To change these settings, choose Apple menu > System Settings, then click Menu Bar in the sidebar."; "Some applications provide menu bar items for extra functionality."; "Select to show in the menu bar." https://support.apple.com/guide/mac-help/change-menu-bar-settings-mchlad96d366/mac
- [S22] Apple Support, "What’s in the menu bar on Mac?": "To quickly remove a status menu, press and hold the Command key while you drag the icon out of the menu bar."; "App menus are located next to the Apple menu."; "Each app has a Help menu to make it easy to get information about using the app." https://support.apple.com/guide/mac-help/whats-in-the-menu-bar-mchlp1446/mac
- [S23] Apple, Human Interface Guidelines, "The menu bar": app menu, "Hide YourAppName … Hides your app and all of its windows, and then activates the most recently used app."; "Quit YourAppName | Quits your app."; File menu, "If your app doesn’t handle any types of files, you can rename or eliminate this menu."; "Provide a View menu even if your app supports only a subset of the standard view functions."; Window menu, "to close a window, people choose Close in the File menu."; "Provide a Window menu even if your app has only one window. Include the Minimize and Zoom menu items so people using Full Keyboard Access can use the keyboard to invoke these functions."; "Bring All to Front … (Clicking the app icon in the Dock has the same effect.)"; menu bar extras, "When necessary, the system hides menu bar extras to make room for app menus."; "Let people — not your app — decide whether to put your menu bar extra in the menu bar. Typically, people add a menu bar extra to the menu bar by changing a setting in an app’s settings window."; "Avoid relying on the presence of menu bar extras."; "People can hide or choose not to use your menu bar extra, but a Dock menu is aways available when your app is running." https://developer.apple.com/design/human-interface-guidelines/the-menu-bar
- [S24] Apple, Human Interface Guidelines, "Dock menus": "On a Mac, people can secondary click an app’s or game’s icon in the Dock to reveal a Dock menu, which presents both system-provided and custom items." https://developer.apple.com/design/human-interface-guidelines/dock-menus
- [S25] Apple, `CommandGroupPlacement` and `CommandGroup`: "The standard locations that you can place new command groups relative to."; `appTermination`: "By default, this group includes the following command in macOS: Quit App"; `appVisibility`: "Hide App, Hide Others, Show All"; `appInfo`: "About App"; `appSettings`: "Preferences"; `saveItem`: "Close, Save, Save As/Duplicate, Revert to Saved"; `pasteboard`: "Cut, Copy, Paste, Paste and Match Style, Delete, Select All"; `undoRedo`: "Undo, Redo"; `windowSize`: "Minimize, Zoom"; `windowArrangement`: "Bring All to Front"; `help`: "App Help"; `sidebar`: "Show/Hide Sidebar, Enter/Exit Full Screen"; `init(replacing:addition:)`: "A value describing the complete replacement of the contents of the indicated group with the given views." Apple's pages do not say what happens to a menu whose groups are all replaced with nothing. https://developer.apple.com/documentation/swiftui/commandgroupplacement , https://developer.apple.com/documentation/swiftui/commandgroup/init(replacing:addition:)
- [S26] Apple, `NSApplication.activate()` (macOS 14.0): "Use this method to request app activation; calling this method doesn’t guarantee app activation." https://developer.apple.com/documentation/appkit/nsapplication/activate()
- [S27] Apple, `applicationShouldTerminateAfterLastWindowClosed(_:)`: "If your implementation returns false, control returns to the main event loop and the application is not terminated." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldterminateafterlastwindowclosed(_:)
- [S28] Apple, `task(name:priority:file:line:_:)`: "If the task doesn’t finish before SwiftUI removes the view or the view changes identity, SwiftUI cancels the task." https://developer.apple.com/documentation/swiftui/view/task(name:priority:file:line:_:)
- [S29] Apple, App Review Guidelines, 2.4.5 (iii): "They may not auto-launch or have other code run automatically at startup or login without consent nor spawn processes that continue to run without consent after a user has quit the app." https://developer.apple.com/app-store/review/guidelines/
- [S30] Apple, `NSEvent.addLocalMonitorForEvents(matching:handler:)`: "Installs an event monitor that receives copies of events the system posts to this app prior to their dispatch."; "Your handler will not be called for events that are consumed by nested event-tracking loops such as control tracking, menu tracking, or window dragging". https://developer.apple.com/documentation/appkit/nsevent/addlocalmonitorforevents(matching:handler:)
- [S31] Apple, `NSMenu.didBeginTrackingNotification`: "Posted when menu tracking begins."; "The notification object is the main menu bar ([NSApp mainMenu]) or the root menu of a popup button." https://developer.apple.com/documentation/appkit/nsmenu/didbegintrackingnotification
- [S32] Apple, `applicationDidFinishLaunching(_:)`: "This method is called after the application’s main run loop has been started but before it has processed any events." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationdidfinishlaunching(_:)
- [S33] Apple, Human Interface Guidelines, "Keyboards": "In general, don’t repurpose standard keyboard shortcuts for custom actions. People can get confused when the shortcuts they know work differently in your app or game."; the table of standard shortcuts: "Q | Command-Q | Quit the app." https://developer.apple.com/design/human-interface-guidelines/keyboards
- [S34] Apple Support, "Use the Dock on Mac": "Control-click an item to display its shortcut menu"; "If an app stops responding, Control-click the app's icon, then choose Force Quit (you may lose unsaved changes)."; "Control-click the app’s icon, then choose Options > Keep in Dock." The page does not mention Quit (other than Force Quit) or Open at Login. https://support.apple.com/guide/mac-help/open-apps-from-the-dock-mh35859/mac
- [S35] Apple Support, "Mac keyboard shortcuts": "Command-Q: Quit the current app."; "Command-Tab: Switch to the next most recently used app among your open apps." The page does not say what a key pressed while the app switcher is shown does. https://support.apple.com/en-us/102650
- [S36] Apple, `NSWindow.deminiaturize(_:)`: "Invoke this method to programmatically deminimize a minimized window in the Dock."; `isMiniaturized`: "A Boolean value that indicates whether the window is minimized." https://developer.apple.com/documentation/appkit/nswindow/deminiaturize(_:) , https://developer.apple.com/documentation/appkit/nswindow/isminiaturized
- [S37] Apple, `NSWindow.willCloseNotification`: "A notification that the window object is about to close."; "The notification object is the NSWindow object that’s about to close." https://developer.apple.com/documentation/appkit/nswindow/willclosenotification
- [S38] Apple, `NSApplication.activationPolicy()`: "Returns the app’s activation policy." https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy()
- [S39] Apple, `applicationShouldOpenUntitledFile(_:)`: "Use this method to decide whether the application should open a new, untitled file." https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationshouldopenuntitledfile(_:)
- [S40] `man open`, macOS 27.3: "-n Open a new instance of the application(s) even if one is already running."; "--env VAR Adds VAR to the environment of the launched application."
- [S41] Apple, Mac User Guide, "Change Desktop & Dock settings on Mac", the option "Close windows when quitting an application": "Close app windows when you quit an app. The windows don’t reopen automatically the next time you open the app." The page does not state the option's default. https://support.apple.com/guide/mac-help/change-desktop-dock-settings-mchlp1119/mac
- [S42] Apple, SwiftUI `Window`: "People open the window by selecting it in the Windows menu, but you can also open the window programmatically using the `openWindow` action that you read from the environment."; "If the window is already open when you call this action, the action brings the open window to the front." https://developer.apple.com/documentation/swiftui/window
- [S43] Apple, `NSWorkspace.openApplication(at:configuration:completionHandler:)` (macOS 10.15): "Launches the app at the specified URL and asynchronously reports back on the app's status."; "AppKit executes the completion handler on a concurrent queue." `NSWorkspace.OpenConfiguration.createsNewApplicationInstance`: "The default value of this property is false, which causes the system to open the already running app when present."; `activates`: "The default value of this property is true, which causes the system to bring the app to the foreground." https://developer.apple.com/documentation/appkit/nsworkspace/openapplication(at:configuration:completionhandler:) and https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration
- [S44] Apple, `NSMenuItem.isHidden`: "A Boolean value that indicates whether the menu item is hidden."; "Hidden menu items (or items with a hidden superitem) do not appear in a menu and do not participate in command key matching." https://developer.apple.com/documentation/appkit/nsmenuitem/ishidden
- [S45] Apple, `NSApplication.mainMenu`: "The app’s main menu bar."; "Use this property to assign a new menu bar for your app or to access the current menu bar." https://developer.apple.com/documentation/appkit/nsapplication/mainmenu
- [S46] Apple, `NSApplication.helpMenu`: "Use this property to specify your app’s Help menu. When this property contains a valid menu, the system installs its Spotlight-related menu items on that menu. When the value is `nil`, AppKit installs Spotlight menu items on the menu of its choosing. To suppress Spotlight help items altogether, specify a menu that doesn’t appear on the menu bar." https://developer.apple.com/documentation/appkit/nsapplication/helpmenu
- [S47] Apple, `NSApplication.didUpdateNotification`: "Posted at the end of the updateWindows() method to indicate that the app has finished updating its windows."; "The notification object is `NSApp`. This notification doesn’t contain a `userInfo` dictionary. The system posts this notification on the main actor." https://developer.apple.com/documentation/appkit/nsapplication/didupdatenotification
- [S48] Apple, `Scene.commandsRemoved()`: "Removes all commands defined by the modified scene." https://developer.apple.com/documentation/swiftui/scene/commandsremoved()
- [S49] Apple, `NSApplication.updateWindows()`: "This method is invoked automatically in the main event loop after each event when running in `NSDefaultRunLoopMode` or `NSModalRunLoopMode`. This method is not invoked automatically when running in `NSEventTrackingRunLoopMode`." https://developer.apple.com/documentation/appkit/nsapplication/updatewindows()
- [S50] Apple, `NSApplication.didBecomeActiveNotification`: "Posted immediately after the app becomes active."; "The system posts this notification on the main actor." https://developer.apple.com/documentation/appkit/nsapplication/didbecomeactivenotification
- [S51] Apple, `NSApplication.didResignActiveNotification`: "Posted immediately after the app gives up its active status to another app."; "The system posts this notification on the main actor." https://developer.apple.com/documentation/appkit/nsapplication/didresignactivenotification
- [S52] Apple, `NSApplication.didHideNotification`: "Posted at the end of the hide(_:) method to indicate that the app is now hidden."; "The system posts this notification on the main actor." https://developer.apple.com/documentation/appkit/nsapplication/didhidenotification
- [S53] Apple, `NSApplication.didUnhideNotification`: "Posted at the end of the unhideWithoutActivation() method to indicate that the app is now visible."; "The system posts this notification on the main actor." https://developer.apple.com/documentation/appkit/nsapplication/didunhidenotification
- [S54] Apple, `NSApplication.isActive`: "A Boolean value indicating whether this is the active app." https://developer.apple.com/documentation/appkit/nsapplication/isactive
- [S55] Apple, `NSApplication.isHidden`: "A Boolean value indicating whether the app is hidden." https://developer.apple.com/documentation/appkit/nsapplication/ishidden
- [S56] Apple, `focusedSceneValue(_:_:)` (macOS 12.0): "Modifies this view by injecting a value that you provide for use by other views whose state depends on the focused scene."; "Use this method instead of focusedValue(_:_:) for values that must be visible regardless of where focus is located in the active scene."; "it could use this modifier to publish a button action that’s visible to command views as long as the scene is active, and regardless of where focus happens to be in it." https://developer.apple.com/documentation/swiftui/view/focusedscenevalue(_:_:)
- [S57] Apple, `FocusedValue` (macOS 11.0): "A property wrapper for observing values from the focused view or one of its ancestors." https://developer.apple.com/documentation/swiftui/focusedvalue
- [S58] Apple, `disabled(_:)` (macOS 10.15): "Adds a condition that controls whether someone can interact with this view." https://developer.apple.com/documentation/swiftui/view/disabled(_:)
- [S59] GitHub, "Variables reference": "RUNNER_ENVIRONMENT: The environment of the runner executing the job. Possible values are: github-hosted for GitHub-hosted runners provided by GitHub, and self-hosted for self-hosted runners configured by the repository owner."; "GITHUB_ACTIONS: Always set to true when GitHub Actions is running the workflow." https://docs.github.com/en/actions/reference/workflows-and-actions/variables
- [S60] GitHub, "Workflow syntax", `jobs.<job_id>.timeout-minutes`: "The maximum number of minutes to let a job run before GitHub automatically cancels it."; and "Expressions", `always`: "Causes the step to always execute, and returns true, even when canceled." GitHub's pages do not say how long a step with `always()` gets once a job's own limit has cancelled it. https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax and https://docs.github.com/en/actions/reference/workflows-and-actions/expressions
- [S61] Apple, AppKit release notes for macOS 14: "In macOS 14, app activation is driven by user intent. It is treated by the system as a request and is not always guaranteed to be honored or to succeed."; "NSApplication.activate(ignoringOtherApps:) and NSApplication.ActivationOptions.ignoringOtherApps are deprecated in macOS 14 and should not be used." Read on 7 December 2026. https://developer.apple.com/documentation/macos-release-notes/appkit-release-notes-for-macos-14
- [S62] Apple, `NSWindow.orderFrontRegardless()`: "Moves the window to the front of its level, even if its application isn’t active, without changing either the key window or the main window." Read on 7 December 2026. https://developer.apple.com/documentation/appkit/nswindow/orderfrontregardless()
- [S63] Apple, `CGWindowListOption.optionOnScreenOnly`: "List all windows that are currently onscreen. Windows are returned in order from front to back." Read on 7 December 2026. https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optiononscreenonly
