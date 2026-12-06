# MacMosh as a regular app Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** MacMosh becomes a regular app with a Dock icon: its window opens at every open, closing the window or pressing Command-Q hides it, Quit in the M's menu, the app menu and the Dock quits for real, removing the M no longer quits it, and two Settings boxes (Open at login, Show in menu bar) are added (issue #241).

**Architecture:** Every rule a test can reach lives in MacMoshKit: the words (`AppMenuWords`, `SettingsWords`), the log lines (`MenuLog`), the keys (`WindowKeys`), the menu-open filter (`MenuTrackingObject`), the M's place (`MenuOnScreen.inMenuBar`), the saved setting (`AppSettings.showsInMenuBar`), the login rule (`LoginRule`, behind the `LoginItemService` protocol) and the login-start test (`LoginStart`). The app only wires them: the plist loses `LSUIElement`, the window scene becomes `.presented`, the app delegate starts the checks and the key reader and hides, unhides and reopens, the commands replace SwiftUI's menus, and a thin `SystemLoginItem` wraps `SMAppService.mainApp`. CI's required check and the picture runs change in the same pull request as the behaviour they pin.

**Tech Stack:** Swift 6 (MacMoshKit, the SwiftUI app), Swift Testing, AppKit (`NSApplication`, `NSWindow`, `NSEvent`, `NSAppleEventManager`, `NSRunningApplication`), SwiftUI (`MenuBarExtra`, `Window`, `Commands`), ServiceManagement (`SMAppService`), bash and AppleScript for CI, GitHub Actions YAML.

**Spec:** docs/superpowers/specs/2026-12-06-regular-app-design.md (approved by the owner on 6 December 2026 with every recommendation of its section 9). Every word a person sees and every value below is copied from it; where this plan and the design differ, the design wins and the builder stops and says so. "Design [Sn]" below is the design's source n (its section 12).

## Global Constraints

- **Pull requests, in this order.** PR A `feat/241-regular-app` (Tasks 1 to 10), PR B `feat/241-login-and-menu-bar` (Tasks 11 to 16, made from `main` after PR A merged), PR C `docs/241-words` (Task 17), PR D `release/241-cask-desc` (Task 18). Never `main`. Tests first, one commit per task unless a task says otherwise; a change after review is a new commit. `main` is protected (up to date with `main`, `check (macos-15)` and `check (macos-26)` passing); bring a branch up to date with `git merge origin/main`. The required check's job name `check (${{ matrix.os }})` never changes.
- **Only these paths change.**
  - PR A: `App/Info.plist`; `Sources/MacMoshKit/Board/AppMenuWords.swift` (new), `Sources/MacMoshKit/Board/WindowKeys.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`, `Sources/MacMoshKit/Menu/MenuOnScreen.swift`; `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/AppCommands.swift` (new), `Sources/MacMoshApp/MenuContent.swift`, `Sources/MacMoshApp/Window/MainWindow.swift`, `Sources/MacMoshApp/Window/WindowKeysMonitor.swift`; `Tests/MacMoshKitTests/{AppBundleTests,AppMenuWordsTests,WindowKeysTests,MenuLogTests,MenuOnScreenTests}.swift`; `.github/workflows/ci.yml`, `.github/workflows/menu-pictures.yml` (comments only); `scripts/ci-open-menu.applescript`, `scripts/ci/menu-ax.applescript`, `scripts/ci/windowtool.swift`, `scripts/ci/drive-window.sh`, `scripts/ci/drive-menu.sh`, `scripts/ci/drive-menu-bar.sh`; the dated notes of design section 6 in `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`, `2026-11-23-main-window-design.md`, `2026-11-25-look-design.md`, and this design's status line.
  - PR B: `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Board/SettingsRunner.swift`, `Sources/MacMoshKit/Board/SettingsPage.swift`, `Sources/MacMoshKit/Board/LoginItem.swift` (new), `Sources/MacMoshKit/Board/SampleLoginItem.swift` (new), `Sources/MacMoshKit/Board/SampleWindow.swift`, `Sources/MacMoshKit/Board/SampleSettings.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`; `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/SystemLoginItem.swift` (new), `Sources/MacMoshApp/Window/SettingsPageView.swift`; `Tests/MacMoshKitTests/{ModelTests,SettingsRunnerTests,SettingsPageTests,LoginRuleTests,MenuLogTests,SampleWindowTests}.swift`, `Tests/MacMoshKitTests/Support/FakeLoginItem.swift` (new); `scripts/ci/drive-window.sh`, `.github/workflows/menu-pictures.yml` (comments only).
  - PR C: `README.md`, `marketing/index.html`, `Tests/MacMoshKitTests/MarketingPageTests.swift`.
  - PR D: `.github/workflows/macos-release-protected.yml` (one line), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (one line).
  - Never: `Sources/MacMoshKit/Update/`, `scripts/release*.sh`, `scripts/sign-app.sh`, `scripts/notarize.sh`, `scripts/import-signing.sh`, `scripts/build-app.sh`, `scripts/check.sh`, `.github/workflows/macos-release.yml`, `host/macmosh-host`, `App/MacMosh.entitlements`, `Package.swift`; the protected workflow and its test only in PR D.
- **No new dependency.** Apple's frameworks only (Foundation, AppKit, SwiftUI, ServiceManagement); no package, no entitlement, no second program.
- **Commands for builders.** Every build and test as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/241-t<N>-<what>.txt` (scratch names carry the task number, because builders share one scratch folder), reading only the failing tail. Only `swift build` and focused `swift test --filter …`; never the whole suite and never `scripts/check.sh` (GitHub runs both). After any change to a shell script, `shellcheck <script>` as `scripts/check.sh` does.
- **Never start the MacMosh app**, and never run `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux`, `sudo`, `spctl`, `brew` or `gh`. The CI scripts that do so run only on GitHub's runners. Never touch `~/Library/Application Support`, `/Applications` or `~/.macmosh`. Tests keep state in `temporaryPaths()` or `FileManager.default.temporaryDirectory` only; no test or sample calls `SMAppService` (design rule 14, anti-goal: no test touches a person's login items).
- **No `rm`** (move to `~/.Trash` with `mv`), **no inline `bash -c` or `sh -c`, no `kill`** in a builder's own commands. No network. **No push and no pull request**: a builder commits and stops; pushing, opening the pull request, waiting on CI and showing pictures are the coordinator's. Never amend, rebase, reset or stash.
- **Commits** end with the attribution lines of the builder's own session and use the repository's no-reply address (repo-local git config, already set).
- **Words.** Every word a person sees is one of design section 1.9, defined once and pinned by a test; no other words, no help sentence, no VoiceOver label beyond them. In the app: `About MacMosh`, `Settings…`, `Quit MacMosh` (app menu and the M, no ⌘Q on either), `Close`, `Open at login`, `Show in menu bar`, the button `Allow in Login Items…`, the line `Couldn't change Open at login.` `…` is U+2026; the apostrophe is the straight `'`, as the design writes it. "Remote Mac", never the old word, in anything a person reads. Sample names only (alex, Attic, Spare, Den); no real names, host names or home paths, and the bundle identifier is read from the built app in scripts rather than written out.
- **Comments.** Every statement in a code comment about macOS, AppKit or SwiftUI behaviour cites the design's source number, as `(regular-app design [S12])`, with Apple's quoted words where the comment rests on them. Comments that say "menu-bar app", "no Dock icon" or "the window never opens at launch" are corrected where the task's files hold them.
- **Exact values, from the design:**
  - `App/Info.plist` has no `LSUIElement` key; the activation policy logged at start is `activation policy: regular`.
  - The window scene: `.defaultLaunchBehavior(.presented)`, `.restorationBehavior(.disabled)` kept, `Window(WindowWords.title, id: WindowWords.windowID)` kept; the M stays the first scene.
  - Log lines (fixed words only): `menu-bar icon removed` (was `menu-bar icon removed: quitting`), `app hidden`, `app reopened`, `started at login`, `activation policy: regular` (or the value found), `login item: on ok`, `login item: off ok`, `login item: failed`; `app quitting` stays.
  - `settings.json`: one optional key `showsInMenuBar`, absent meaning on; nothing about login is stored.
  - CI's required check: `window opened` and `activation policy: regular` within its 30 seconds after the start; `menu opened` absent before the click on the M, present after it.

## Review Focus

Five inputs that would bite a person, most likely first. Each has a test in the task that owns it.

1. **A logout, restart or shutdown with MacMosh running.** It must never be held up: no delegate method cancels a quit (anti-goal; rule 7). Task 4 `theAppNeverCancelsAQuit`; owner's step 14.
2. **Command-Q with no window open** (after closing the window, or after a start at login). It must hide MacMosh, not do nothing. Task 2 `commandQHidesWithOrWithoutAWindow`; Task 8's check "Command-Q with no window hides MacMosh".
3. **Command-W or File > Close while a form, the Remove confirmation or a desk being made is on the window.** Nothing closes. Task 2 `fileCloseFollowsCommandWsRule`; Task 8's check "File > Close with the form open closes nothing".
4. **A damaged `settings.json` when the M is dragged out or the box is clicked.** Nothing is written, the M follows for this run, and it shows again at the next start. Task 11 `aDamagedFileSavesNothingAndTheMStillFollows`.
5. **A click in MacMosh's own menu bar (File, Edit, Window).** It must not start a check or hold the M's menu still. Task 3 `onlyMenusOutsideTheMainMenuCount`; Task 7's check "a click in MacMosh's menu bar logs no menu opened".

## What the reading settled (2026-12-06, read only)

- `App/Info.plist` holds `LSUIElement` true, pinned by `Tests/MacMoshKitTests/AppBundleTests.swift:82`. No `CODEOWNERS` file exists.
- `Sources/MacMoshApp/MacMoshApp.swift`: the checks (`screen.refresher.runInBackground(sleep: pause)`, :161) and the update schedule (`updates.runSchedule`, :166) are `.task`s on the M's label; the M's binding (`inserted`, :141-148) has the getter `true` and quits on false; the tracking `.onReceive` (:178-190) calls `menuBegan` and `menuOpened` for every object; the window is `.defaultLaunchBehavior(.suppressed)` (:204); `AppDelegate` (:233-241) answers false to `applicationShouldTerminateAfterLastWindowClosed` and logs `app quitting`. `SettingsRunner` is made before `MenuOnScreen` (:97, :107).
- `MainWindow.onAppear` (:126-135) calls `screen.opened()`, which logs `window opened` (`BoardOnScreen.swift:158`), logs the main menu in debug builds, and starts `WindowKeysMonitor`. So a window presented at launch logs `window opened` with no other change.
- `MenuContent.swift:36-37`: `Button("Quit MacMosh") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")`; `openMacMosh()` (:50-53) is `openWindow` then `NSApp.activate()`.
- `WindowKeys` has no Command-Q, and `WindowKeysTests` pins that (`keysItMustNotOwn`, `theItemsAreTheTableInTheEditMenusOrder`). `WindowKeysMonitor.perform` (:60-78) acts only while `NSApp.isActive` and the MacMosh window or its sheet is key.
- `SettingsRunner.setChecksForUpdates` (:244-249) is the pattern for a box: `Task.detached` save, `log(MenuLog.windowSetting(ok:))`, `reload()`. `WorkhorseStore.saveSettings` refuses a damaged file (`WorkhorseStore.swift:100`). `SettingsRunner(` is called at `MacMoshApp.swift:119`, `SettingsRunnerTests.swift:27` and `:207`.
- CI: `.github/workflows/ci.yml` fails on `window opened` at launch; `scripts/ci-open-menu.applescript` and `scripts/ci/menu-ax.applescript` (:27, :32, :105) take the M as item 1 of the last menu bar. `drive-window.sh` `start_app` (:268-292) fails when the window opens at launch, `open_window` (:304) waits for `window opened` after Open MacMosh, `window_keys` (:1926-2005) reports Command-Q as DIFFERS, the full-screen picture `keys-screen` is at :1448. `drive-menu.sh` `start_app` is at :155, `drive-menu-bar.sh` starts the app at :229. Every drive reads the log through `log show` with the app's subsystem.
- Samples: `SampleRun.named` (`SampleWindow.swift:195`) builds every sample; `SampleSettings.paths(forSample:list:)` gives each a folder of its own.
- Words outside the app: `README.md:5`, `:84`, `:89`, `:97` (the "If something's off" list of First use); `marketing/index.html:7`, `:382`, `:492`; the cask's `desc` at `.github/workflows/macos-release-protected.yml:327`, pinned at `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift:675`.

## Not planned here, and where other work meets this plan

- **Not planned:** the disk image beside the zip (#246, designed in its own worktree), the New desk bug (#243, being fixed in its own worktree), the clipboard line in the remote Mac's script (#244).
- **Shared files, for ordering the merges:**
  - `host/macmosh-host`: #243 changes it (with `Sources/MacMoshKit/Host/HostScriptSource.swift`), and so will #244. **This plan does not touch it**; no ordering is needed.
  - `.github/workflows/macos-release-protected.yml` and `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`: PR D changes one line of each; #246 changes Sign, Notarize, Publish and the notes in the same files. Whichever lands second merges `main` in and the builder checks the `desc` line and its test again. Both must land before the release that ships PRs A and B.
  - `README.md` and `marketing/index.html`: PR C changes README lines 5, 84, 89 and the If something's off list, and landing-page lines 7, 382 and 492; #246 changes README lines 65 and 69 and landing-page line 491, next to 492, and its own design says its README lines wait for the disk-image release. A README-only branch, `docs/242-readme-note`, removes the note just under README line 5. Whichever lands second merges `main` in and checks section 1.9's words again.

## Open points for the coordinator

Each says what this plan does and why; none is the owner's unless it says so.

1. **"Exactly the menus and keys of 1.2."** Design 7.2 asks the debug main-menu line to list exactly 1.2's menus and keys, but 1.2 itself says macOS adds its own items to Edit and Window, some with keys, which differ between macOS versions. Planned (Task 7): the top-level titles must be exactly `MacMosh File Edit Window`, File must hold exactly one key, `cmd-w`, the MacMosh menu must hold `cmd-,`, and no `cmd-q` may appear anywhere; the whole line goes into the check's detail.
2. **`menutool.swift` and `bartool.swift`** are listed in design section 5 for 7.2, but 7.2 names no change that needs them. Planned: neither changes; `windowtool` gains one read-only command, `app`.
3. **Risk 20's fallback is built up front.** Both AppleScripts pick the last menu bar that holds exactly one item (the M's), and fall back to the last bar, logging every bar's count. Waiting for the first CI run to show the order would leave the required check red on that run.
4. **Log lines beyond design section 5's list.** `activation policy:` takes `accessory`, `prohibited` or `unknown` when the value found is not regular; the runner's one real registration (7.2) writes `login item status: <enabled|requiresApproval|notRegistered|notFound>`, debug builds only. A `register()` that macOS refuses for approval (`kSMErrorLaunchDeniedByUser`) logs `login item: failed`, the only one of the three lines that fits.
5. **How long `Couldn't change Open at login.` stays.** The design does not say. Planned: until the next change of the box, or until the Settings page is opened again; the background re-reads every check leave it.
6. **drive-menu.sh and drive-menu-bar.sh close the window with its close button**, not Command-W as design 7.2 says, because a posted Command-W reaches only the active app and an app started from its executable may not be active (risk 21). The close button goes through the same rule 5.
7. **Closing the window logs nothing.** Rule 6 names `app hidden` for Command-Q only; CI reads the hidden state of a closed window through `windowtool app` instead of a log line.
8. **Pictures of MacMosh's own menus.** 7.2 asks for none, but 1.2 is new surface the owner approves on sight. Planned: four whole-screen pictures, one per menu (Task 7).
9. **Login-start detection lands in PR B**, with Open at login, not in PR A, although design section 8 puts all of section 5 in one pull request: it is only reachable through the box, and its one undocumented risk (the return value of `applicationShouldOpenUntitledFile(_:)`, risk 3) then has its own gate.
10. **Between PR A and PR B a removed M stays away until the next start** (design 3.5 B), because the box that brings it back is in PR B. No release should be cut between them.
11. **The "checks still log" sample** (7.2, Show in menu bar off): `menu refreshed` is written only when the menu changes, so the `window-no-m` sample alternates Attic between Ready and Locked at each check, so every check writes one line.
12. **The README's new line** is written in the form of its list, `- **MacMosh is still running after Command-Q**: Command-Q hides it. Quit from the M's menu or the Dock.`; the words are design 1.9's.
13. **When PR C merges.** GitHub shows `main`'s README, and the landing page goes out at the next published release. Planned: PR C merges together with the version pull request of the release that ships PRs A and B, so `main`'s README never describes an app no release has.
14. **Owner's step 15 cannot start "with Open at login ticked" on a 1.1.x copy**, which has no such box. Either the registration made by the sitting's build at step 9 is left in place when the 1.1.x copy is put back, or risk 7 is settled at the release after next. **The owner's to choose**, at the sitting.
15. **The design and this plan** sit on `docs/241-regular-app-design`. PR A can carry them, as the in-app updates' PR A did, or they can land first as a docs pull request; the builder's branch is made from whichever the coordinator picks.

## Gates: where work stops and the coordinator asks

| Gate | Task | What stops it | Who decides, and what is asked |
|---|---|---|---|
| A1 | 6, 10 | The required check sees no `window opened` at launch | The coordinator: `.presented` did not present on the runner. No fallback is in the design; report the log, build nothing else |
| A2 | 6, 10 | The click on the M logs no `menu opened` (risk 13: the M's own menu reports itself as the main menu, so rule 17 drops it) | **The owner**: the design has no fallback. Asked: keep rule 17 and find the M's menu another way, or drop rule 17 and accept that the app's menus start a check |
| A3 | 7, 10 | The main-menu line shows a `View` or `Help` menu SwiftUI kept (risk 15) | **The owner**, under Q10: keep the empty menu SwiftUI leaves, or something else. The picture of the menu goes with the question |
| A4 | 7, 10 | `open` while running shows no window or starts a second process (risks 1, 21) | The coordinator: whether to build the design's named fallback (the delegate opens the window through the Window menu's entry, risk 25), or to treat it as the runner's (risk 21) and leave it to steps 6 and 7 |
| A5 | 10 | Before PR A merges | **The owner** sees the pictures listed in Task 10 and says yes |
| B1 | 16 | In `window-no-m`, the app quits when the M is removed with the window closed (risk 11) | **The owner**: the builder stops before building any way around it. The design's only fallback (never honouring a drag) is unproven and goes against the decision that MacMosh keeps running |
| B2 | 15, 16 | `applicationShouldOpenUntitledFile(_:)` stops the window opening at an ordinary start, with either return value (risk 3) | **The owner**, under Q1 (c): drop the login-start detection, so a start at login shows the window like any start |
| B3 | 16 | Before PR B merges | **The owner** sees the pictures listed in Task 16 and says yes |
| C1 | 17 | Before PR C merges | **The owner**: the diff is design 1.9's words, which he approved; the merge goes with the release (open point 13) |
| D1 | 18 | Before PR D merges | **The owner**: it edits the protected release workflow (Q11). The coordinator first reads Homebrew's documentation on `desc` and runs the tap's own checks on the line (risk 24); if they refuse it, the owner picks other words |
| R1 | sitting | Step 8: MacMosh quits when the M is dragged out (risk 11) | **The owner**, as B1 |
| R2 | sitting | Step 9: the window shows for a moment at a start at login (risk 4) | **The owner** chooses again under Q1 (c), knowing what it looks like |
| R3 | sitting | Step 14: the restart waits on MacMosh | Release-blocking: no release until fixed |
| R4 | sitting | Steps 6, 7: no window after a second open (risk 1) | As A4 |

## The owner's steps on a real Mac (design 7.3)

The owner's hands and eyes only; the agent installs the build, reads the app's log, the activation policy line and the version over ssh, and asks only for a click, a look or a password.

| Step of 7.3 | Possible after |
|---|---|
| 1 to 7, 11 to 14 | PR A merged: a build of `main` installed on the daily Mac |
| 8, 9, 10 | PR B merged: a build of `main` with both boxes |
| 15 | The next release, from a 1.1.x copy (open point 14) |

Planned: one sitting after PR B merges and before the version pull request, steps 1 to 14 in the design's order; afterwards the agent puts the published 1.1.x copy back in Applications, so step 15 can run at the release. Gates R1 to R4 apply.

---

## Pull request A: a regular app

### Task 1: The app menu's words and the new log lines

**Files:** Create `Sources/MacMoshKit/Board/AppMenuWords.swift`. Modify `Sources/MacMoshKit/Menu/MenuLog.swift`. Test: `Tests/MacMoshKitTests/AppMenuWordsTests.swift` (new, suite `AppMenuWordsTests`), `Tests/MacMoshKitTests/MenuLogTests.swift`.

**Interfaces.** Produces, for Tasks 4, 5 and 7:
```swift
public enum AppMenuWords {
    public static let about = "About MacMosh"
    public static let settings = "Settings…"
    public static let quit = "Quit MacMosh"      // the app menu's item and the M's line
    public static let close = "Close"
}
/// The app's activation policy, in fixed words (regular-app design [S38]).
public enum AppPolicy: String, Sendable, CaseIterable { case regular, accessory, prohibited, unknown }
extension MenuLog {
    public static let iconRemoved = "menu-bar icon removed"     // changed; the app no longer quits
    public static let appHidden = "app hidden"
    public static let appReopened = "app reopened"
    public static func activationPolicy(_ policy: AppPolicy) -> String   // "activation policy: regular"
}
```

- [ ] **Step 1: Write the failing tests.**
```swift
@Suite struct AppMenuWordsTests {
    @Test func theAppMenusWordsAreTheDesigns() {
        #expect([AppMenuWords.about, AppMenuWords.settings, AppMenuWords.quit, AppMenuWords.close]
                == ["About MacMosh", "Settings\u{2026}", "Quit MacMosh", "Close"])
    }
}
// MenuLogTests: theQuitLinesAreFixedWords becomes
@Test func theQuitLinesAreFixedWords() {
    #expect(MenuLog.iconRemoved == "menu-bar icon removed")
    #expect(MenuLog.quitting == "app quitting")
}
@Test func theRegularAppsLinesAreFixedWords() {
    #expect(MenuLog.appHidden == "app hidden")
    #expect(MenuLog.appReopened == "app reopened")
    #expect(AppPolicy.allCases.map(MenuLog.activationPolicy) == ["activation policy: regular", "activation policy: accessory",
                                                                 "activation policy: prohibited", "activation policy: unknown"])
}
```
- [ ] **Step 2: Run** `swift test --filter "AppMenuWordsTests|MenuLogTests"` · Expected: FAIL (no `AppMenuWords`, old `iconRemoved`).
- [ ] **Step 3: Implement.** `iconRemoved`'s comment loses "so the app quits".
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/AppMenuWords.swift Sources/MacMoshKit/Menu/MenuLog.swift Tests/MacMoshKitTests/AppMenuWordsTests.swift Tests/MacMoshKitTests/MenuLogTests.swift && git commit -m "Regular app: the app menu's words and the new log lines (issue #241)"`

### Task 2: Command-Q hides; File > Close follows Command-W's rule (design 3.1 A, 3.4)

**Files:** Modify `Sources/MacMoshKit/Board/WindowKeys.swift`. Test: `Tests/MacMoshKitTests/WindowKeysTests.swift`.

**Interfaces.** Produces, for Task 5:
```swift
public enum Action: String, Sendable, CaseIterable { case undo, redo, cut, copy, paste, selectAll, close, hide }
// items gains, last: Item(action: .hide, title: "Hide", key: Key(character: "q", shift: false), selector: "hide:")
/// Whether the app acts on `action` now: `.hide` whenever MacMosh is the active app, with or without a window
/// (design 3.4); every other key only while the MacMosh window or a sheet on it has the keyboard, as today.
public static func handles(_ action: Action, active: Bool, windowHasKeyboard: Bool) -> Bool
```
`closes(sheetOpen:making:)` is unchanged and is now also File > Close's rule. The type's comment loses "The app has no Dock icon and no menu bar of its own" and "Command-Q is not one of them", and gains a dated note: `2026-12-06 (issue #241): the app is regular now; Command-Q hides it (design 3.1 A) and File > Close follows closes(sheetOpen:making:).`

- [ ] **Step 1: Change the tests first.** In `keysItMustNotOwn` the doc comment's first sentence ("Command-Q is not the window's …") becomes "Command-Q is the app's: it hides MacMosh (issue #241, design 3.1 A)." and the test drops `"q"` from the loop (keep `h, m, n, o, s, ",", "\r", "", "vv"`) and keep the two lines that Shift-Command-Q and Option-Command-Q are nil. In `theItemsAreTheTableInTheEditMenusOrder` the four lists gain `.hide`, `"Hide"`, `"hide:"`, `"q"`, `false`, and the last line becomes `#expect(WindowKeys.items.filter { $0.key.character == "q" }.map(\.action) == [.hide])`. New:
```swift
@Test func commandQHidesWithOrWithoutAWindow() {          // Review Focus 2
    #expect(WindowKeys.action(for: press("q")) == .hide)
    #expect(WindowKeys.action(for: press("Q")) == .hide)    // Caps Lock, no Shift
    #expect(WindowKeys.handles(.hide, active: true, windowHasKeyboard: false))
    #expect(WindowKeys.handles(.hide, active: true, windowHasKeyboard: true))
    #expect(!WindowKeys.handles(.hide, active: false, windowHasKeyboard: false))
}
@Test func theOtherKeysStillNeedTheWindow() {
    for action in WindowKeys.Action.allCases where action != .hide {
        #expect(WindowKeys.handles(action, active: true, windowHasKeyboard: true), "\(action)")
        #expect(!WindowKeys.handles(action, active: true, windowHasKeyboard: false), "\(action)")
        #expect(!WindowKeys.handles(action, active: false, windowHasKeyboard: true), "\(action)")
    }
}
@Test func fileCloseFollowsCommandWsRule() {               // Review Focus 3
    // the same four cases as commandWClosesTheWindowOnlyWithNothingOpenOnIt: only (false, false) closes
    #expect([(false, false), (true, false), (true, true), (false, true)].map { WindowKeys.closes(sheetOpen: $0.0, making: $0.1) }
            == [true, false, false, false])
}
```
- [ ] **Step 2: Run** `swift test --filter WindowKeysTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/WindowKeys.swift Tests/MacMoshKitTests/WindowKeysTests.swift && git commit -m "Regular app: Command-Q is the app's key, hide (issue #241)"`

### Task 3: The menu-open filter and the M's place (rule 17, design 3.5)

**Files:** Modify `Sources/MacMoshKit/Menu/MenuLog.swift` (`MenuTrackingObject`), `Sources/MacMoshKit/Menu/MenuOnScreen.swift`. Test: `MenuLogTests.swift`, `MenuOnScreenTests.swift`.

**Interfaces.** Produces, for Tasks 4 and 15:
```swift
extension MenuTrackingObject {
    /// False only for the app's main menu bar (rule 17, regular-app design [S31]); every other object opens the M's menu.
    public var countsAsMenuOpen: Bool { get }
}
// MenuOnScreen
/// Whether the M is in the menu bar. Apart from `shown`: it never passes through HoldStill, and nothing the refresher
/// or the updater publishes changes it (issue #107).
@Published public private(set) var inMenuBar: Bool
public init(refresher: MenuRefresher, inMenuBar: Bool = true,
            log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) },
            sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) })
/// Publishes only a change.
public func setInMenuBar(_ on: Bool)
```

- [ ] **Step 1: Write the failing tests.**
```swift
// MenuLogTests
@Test func onlyMenusOutsideTheMainMenuCount() {           // Review Focus 5
    #expect(!MenuTrackingObject.mainMenu.countsAsMenuOpen)
    #expect([MenuTrackingObject.statusMenu, .popUp, .other].allSatisfy(\.countsAsMenuOpen))
}
// MenuOnScreenTests, with the suite's own refresher helpers
@Test func theMIsApartFromTheMenu() async {
    // MenuOnScreen(refresher: r, inMenuBar: false, log:, sleep:) → inMenuBar false.
    // A sink on $inMenuBar.dropFirst() counts publications. setInMenuBar(true) twice → inMenuBar true, one publication,
    // shown equal to what it was before.
    // Then a refresh that gives a different menu → shown changes, inMenuBar still true, still one publication.
}
```
- [ ] **Step 2: Run** `swift test --filter "MenuLogTests|MenuOnScreenTests"` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MenuLogTests|MenuOnScreenTests|HoldStillTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Menu Tests/MacMoshKitTests/MenuLogTests.swift Tests/MacMoshKitTests/MenuOnScreenTests.swift && git commit -m "Regular app: the main menu starts no check; the M's place apart from the menu (issue #241)"`

### Task 4: The plist, the window at launch, and the start of the checks (rules 1, 7, 9; design 3.2 A, 3.3)

**Files:** Modify `App/Info.plist`, `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/Window/MainWindow.swift`. Test: `Tests/MacMoshKitTests/AppBundleTests.swift`.

**Interfaces.** Consumes Tasks 1 and 3. Produces, in `MacMoshApp.swift`, for Tasks 5 and 15:
```swift
/// Work to run once the app has finished launching (regular-app design [S32]): at once if it already has, else from
/// AppDelegate.applicationDidFinishLaunching(_:). So the order of App.init and the delegate's call does not matter.
@MainActor enum AppStart {
    static func whenLaunched(_ work: @escaping @MainActor () -> Void)
    static func launched()          // called by the delegate only
}
```
In `MacMoshApp`: both paths of `init` (sample and real) end with `AppStart.whenLaunched { … }`, which starts `Task { await refresher.runInBackground(sleep: pause) }`, `Task { await updates.runSchedule(sleep: { try? await Task.sleep(for: $0) }) }`, `WindowKeysMonitor.shared.start(making: { !forms.making.isEmpty })`, and writes `MenuLog.activationPolicy(…)` from `NSApp.activationPolicy()` (`.regular`, `.accessory`, `.prohibited`, `@unknown default` → `.unknown`). The label's two `.task`s go. The window scene becomes `.defaultLaunchBehavior(.presented)`, its comment quoting [S5] and [S6]. The binding: getter `screen.inMenuBar`; setter, on false, `MenuLog.write(MenuLog.iconRemoved)` and `screen.setInMenuBar(false)`; it never calls `terminate` (its comment quotes [S18] and says the M is an extra now). The tracking `.onReceive`s keep writing `MenuLog.tracking(…)` for every notice, but call `screen.menuBegan()`, `refresher.menuOpened()` and `screen.menuEnded()` only when `MenuTrackingObject.of(note.object as AnyObject?, mainMenu: NSApp.mainMenu).countsAsMenuOpen`. `AppDelegate.applicationDidFinishLaunching(_:)` calls `AppStart.launched()`. The file's opening comment says what the app is now (a regular app with a Dock icon and the M as an extra). `MainWindow.onAppear` no longer starts `WindowKeysMonitor`; it keeps `screen.opened()` and the debug main-menu line. `Info.plist` loses `LSUIElement`.

- [ ] **Step 1: Change the tests first.** In `theInfoPlistSaysWhatTheDesignSays`, `#expect(plist?["LSUIElement"] == nil)` replaces the `true`. New:
```swift
/// Anti-goal and rule 7 of the regular-app design: no delegate cancels a quit, so a logout is never held up.
@Test func theAppNeverCancelsAQuit() throws {                // Review Focus 1
    // every .swift file under Sources/MacMoshApp (FileManager enumerator on repoRoot()), read as UTF-8:
    // none contains "func applicationShouldTerminate(" or ".terminateCancel"; at least one file was read
}
```
- [ ] **Step 2: Run** `swift test --filter AppBundleTests` · Expected: FAIL (the plist still has the key).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift build` · Expected: success. Then `swift test --filter "AppBundleTests|MenuOnScreenTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add App/Info.plist Sources/MacMoshApp/MacMoshApp.swift Sources/MacMoshApp/Window/MainWindow.swift Tests/MacMoshKitTests/AppBundleTests.swift && git commit -m "Regular app: a Dock icon, the window at launch, checks started by the app (issue #241)"`

### Task 5: Hiding, reopening, quitting and MacMosh's menu bar (rules 3 to 7; design 1.2, 3.1 A)

**Files:** Create `Sources/MacMoshApp/AppCommands.swift`. Modify `Sources/MacMoshApp/MacMoshApp.swift` (`AppDelegate`, `.commands`), `Sources/MacMoshApp/MenuContent.swift`, `Sources/MacMoshApp/Window/WindowKeysMonitor.swift`.

**Interfaces.** Consumes Tasks 1, 2 and 4. Produces:
```swift
// MenuContent.swift
/// Shows MacMosh again if it is hidden [S12], opens the window or brings it forward [S4], and asks to come forward,
/// which "doesn't guarantee app activation" [S26]. Every way of opening the window uses it (design 1.2).
@MainActor func showMacMosh(_ openWindow: OpenWindowAction)
// AppCommands.swift
struct AppCommands: Commands { let board: BoardOnScreen }
/// A menu item that runs `before`, then showMacMosh, reading openWindow from its own environment [S8].
struct OpenWindowButton: View { let title: String; let before: @MainActor () -> Void }
// WindowKeysMonitor
/// File > Close's action: what Command-W does, under WindowKeys.closes. True when the window closed.
@discardableResult func closeWindow() -> Bool
```
- `AppCommands.body`: `CommandGroup(replacing: .appInfo)` with `OpenWindowButton(title: AppMenuWords.about, before: { board.askAbout() })` (Q7); `CommandGroup(replacing: .appSettings)` with `OpenWindowButton(title: AppMenuWords.settings, before: { board.ask(.settings) })` and `.keyboardShortcut(",")`; `CommandGroup(replacing: .appTermination)` with `Button(AppMenuWords.quit) { NSApp.terminate(nil) }` and no key (Q5); `CommandGroup(replacing: .saveItem)` with `Button(AppMenuWords.close) { WindowKeysMonitor.shared.closeWindow() }.keyboardShortcut("w")`; `.newItem`, `.importExport`, `.printItem`, `.help`, `.sidebar` and `.toolbar` replaced with nothing (Q10, [S25]). `.appVisibility`, the Edit groups and the Window groups stay SwiftUI's. Attached to the `Window` scene with `.commands { AppCommands(board: board) }`.
- `MenuContent`: the Quit line is `Button(AppMenuWords.quit) { NSApplication.shared.terminate(nil) }` with no `.keyboardShortcut` (Q8); `openMacMosh()` calls `showMacMosh(openWindow)`.
- `WindowKeysMonitor.perform`: reads the action, then `WindowKeys.handles(action, active: NSApp.isActive, windowHasKeyboard: keyWindow() != nil)`; for `.hide` it writes `MenuLog.appHidden`, calls `NSApp.hide(nil)` [S12] and consumes the key; `.close` goes through `closeWindow()`; the rest as today. The long comment gains a dated note (2026-12-06, issue #241): the app has a menu bar now, the monitor stays (design 3.4) and also reads Command-Q, which no menu item holds; [S30] still means Command-Q does nothing while a menu is open.
- `AppDelegate` gains `applicationShouldHandleReopen(_:hasVisibleWindows:)`: writes `MenuLog.appReopened`; `NSApp.unhide(nil)` when `NSApp.isHidden` [S12]; `deminiaturize(nil)` on the window titled `WindowWords.title` when it `isMiniaturized` [S36]; returns true so SwiftUI presents a closed window [S5][S9]. In `applicationDidFinishLaunching(_:)`, before `AppStart.launched()`, an observer of `NSWindow.willCloseNotification` [S37]: when the closing window's title is `WindowWords.title` and it has no `sheetParent`, `NSApp.hide(nil)` (rule 5). The delegate's comment says why it has no `applicationShouldTerminate(_:)` (rule 7, [S14]).

- [ ] **Step 1: The check is the build and Task 2's tests** (this repository has no view tests; Tasks 7 and 8 pin the behaviour on GitHub's runners).
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run** `swift build` · Expected: success. Then `swift test --filter "WindowKeysTests|AppMenuWordsTests|AppBundleTests"` · Expected: PASS.
- [ ] **Step 4: Commit.** `git add Sources/MacMoshApp && git commit -m "Regular app: hide on close and Command-Q, reopen, Quit without a key, the app's menus (issue #241)"`

### Task 6: The required check, and the M found among two menu bars (design 7.2, risk 20)

**Files:** Modify `.github/workflows/ci.yml` (step "Build the app and check that it starts"), `scripts/ci-open-menu.applescript`, `scripts/ci/menu-ax.applescript`.

**Interfaces.** Consumes the log lines of Tasks 1 and 4. Produces, for Tasks 7 to 9 and 16, three commands of `menu-ax.applescript`, all read-only:
- `bars`: `bars <n1> <n2> …`, each menu bar's item count in System Events' order.
- `appbar <title>`: `appbar <x> <y>`, the centre of that top-level item in MacMosh's own menu bar (the bar that is not the M's), or `notfound`.
- `appitem <title> <prefix>`: `found <x> <y> <name>`, the centre of the first item whose name starts with `<prefix>` in that open menu, or `notfound`.

The M's bar, in both scripts: the last menu bar holding exactly one item, else the last bar; every bar's count is logged (`ci-open-menu.applescript`) or printed (`barpos` gains `chosen=<index>`). `barpos`, `barinfo` and every `<place>` read the M through one handler, `mBar()`. The comment "the only one for an app with no Dock icon" becomes what the scripts do now, citing risk 20.

`ci.yml`, in order:
1. Start as today; after 5 seconds the process must be alive.
2. Within the check's 30 seconds (the existing six reads, 5 seconds apart) the log must hold all three of `menu refreshed: symbol=plus.circle workhorses=0 lines=2`, `window opened` (the window opens at launch, on Add a Mac) and `activation policy: regular`. A missing one fails the step, naming it, with the log (Gate A1).
3. `menu opened` must still be absent (the window's opening does not log it, and a main-menu tracking notice no longer counts).
4. The click on the M and the wait for `menu opened`, as today (Gate A2 when it never comes).
5. The step's comments: "The MacMosh window never opens at launch" becomes "The window opens at launch (regular-app design rule 1)".

- [ ] **Step 1: The check is CI itself** (this task changes no Swift and no shell script; the required check runs only on GitHub). The strings it greps for are pinned by Task 1's and Task 4's tests.
- [ ] **Step 2: Implement.** Then read the edited step back and check that every `grep -qF` string above is spelled exactly as `MenuLog` writes it.
- [ ] **Step 3: Run** `swift test --filter MenuLogTests` · Expected: PASS (the strings the check greps for). `shellcheck` does not apply (YAML and AppleScript).
- [ ] **Step 4: Commit.** `git add .github/workflows/ci.yml scripts/ci-open-menu.applescript scripts/ci/menu-ax.applescript && git commit -m "CI: the window opens at launch and the app is regular; the M among two menu bars (issue #241)"`

### Task 7: The window run: start, the app's menus, hiding, a second open, quitting (design 7.2)

**Files:** Modify `scripts/ci/windowtool.swift`, `scripts/ci/drive-window.sh`.

**Interfaces.** Consumes Task 6's `bars`, `appbar`, `appitem`. Produces, for Tasks 8 and 16:
- `windowtool <pid> app` prints `app policy=<regular|accessory|prohibited|unknown> hidden=<true|false> active=<true|false>` from `NSRunningApplication(processIdentifier:)` (`isHidden`, [S12]). Read-only, added to its usage line and header.
- `drive-window.sh`: `start_app <sample> [keep]`. It now checks **"the window opens at launch"** (FAIL unless `window opened` is in the log and `windows` is 1 within 15 seconds), then, without `keep`, clicks the close button (`wax close`) and waits for `windows` 0, so every later step opens the window from the menu as today. The support folder is kept in the global `support_dir`. `app_state` prints `wax app`'s line.

New function `regular_app` on the `no-workhorses` sample, first in the run list. Each check FAILs on a miss unless it says otherwise; every picture is `snap_screen`:
1. `start_app no-workhorses keep`. **"MacMosh is a regular app at launch"**: `app_state` says `policy=regular`, the log holds `activation policy: regular`, and `max bars` lists two bars, one of them with one item. Picture `launch`.
2. **"the main menu is the design's"** (Gate A3): the newest `main menu:` line's titles are exactly `MacMosh File Edit Window`, File's keys are exactly `cmd-w` (with its action), MacMosh's include `cmd-,`, and the line holds no `cmd-q`; the line is the detail.
3. For each of `MacMosh`, `File`, `Edit`, `Window`: `max appbar <title>`, a posted click, one second, picture `<macmosh|file|edit|window>-menu`, Escape. Then **"a click in MacMosh's menu bar logs no menu opened"** (Review Focus 5): no `menu opened` since the first click; whether `menu tracking: object=mainMenu` came is a DIFFERS finding only.
4. **"About MacMosh opens Settings at About"**: the MacMosh menu, `max appitem MacMosh "About MacMosh"`, a click; `settings.about.heading` is found within 5 seconds.
5. **"closing the window hides MacMosh"**: the close button; `windows` 0, `app_state` `hidden=true`, the process alive. Picture `after-close`.
6. **"a second open shows the window (closed)"** (Gate A4): `open --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR="$support_dir" "$APP"` (no `-n`, [S40]); `windows` 1 within 10 seconds, `app reopened` in the log, and exactly one MacMosh process (`pgrep -x MacMosh`). A second process FAILs with "a second MacMosh started, with the sample's settings", and the driver ends that process by its recorded id. Picture `reopened-closed`.
7. **"Command-Q hides MacMosh and leaves it running"**: a click on the title bar, Command-Q; after 3 seconds the process is alive, `hidden=true`, and the log holds `app hidden`. Picture `after-command-q`.
8. **"a second open shows the window (hidden)"**: as 6, from the hidden state; also `hidden=false`. Picture `reopened-hidden`.
9. **"Command-Q with no window hides MacMosh"** (Review Focus 2): Command-W; then `osascript -e "tell application id \"$bundle_id\" to activate"` (`bundle_id` read with PlistBuddy from `$APP/Contents/Info.plist`); once `active=true` with `windows` 0 (NOT-SHOWN, with what happened, when a window shows), Command-Q; `hidden=true`, `app hidden` in the log, the process alive.
10. **"the M's Quit MacMosh has no key"**: open the M's menu, `max attrs top <n>` on the `Quit MacMosh` row; `AXMenuItemCmdChar` is empty. **"the M's Quit MacMosh quits"**: click it; the process ends within 5 seconds and the log holds `app quitting`.
11. `start_app no-workhorses`; **"a quit Apple event quits"**: `osascript -e "tell application id \"$bundle_id\" to quit"`; the process ends within 10 seconds, `app quitting` in the log.

The header gains a paragraph for issue #241 naming these checks and pictures, and the paragraph "The job fails only when … the window shows at launch" becomes "… the window does not open at launch".

- [ ] **Step 1: Implement** both files.
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings. Then `swiftc -typecheck scripts/ci/windowtool.swift` · Expected: no errors. (The drive runs only on GitHub's runners.)
- [ ] **Step 3: Commit.** `git add scripts/ci/windowtool.swift scripts/ci/drive-window.sh && git commit -m "Pictures: the window at launch, the app's menus, hiding, a second open and Quit (issue #241)"`

### Task 8: The window run's keys and forms under the new rules

**Files:** Modify `scripts/ci/drive-window.sh` (`window_keys`, `forms_sample`, `six_desks`).

**Interfaces.** Consumes Task 7's `app_state`, `start_app`, `appbar`, `appitem`.

- `window_keys`: "after Command-W the app keeps running" stays and gains **"Command-W hides MacMosh"** (`hidden=true`). The last check, today a DIFFERS, becomes **"Command-Q with the window in front hides MacMosh"**: FAIL unless the process is alive, `hidden=true` and `app hidden` is logged. "the menu still opens after Command-W" stays (the M's menu opens with MacMosh hidden).
- `forms_sample`: after "Command-W with the form open closes nothing", **"File > Close with the form open closes nothing"** (Review Focus 3): `appbar File`, click, `appitem File "Close"`, click; the window and `form.newDesk` are still there. At the `keys-screen` picture, **"the full-screen picture shows MacMosh's Dock icon and menu bar"**: `app_state` `policy=regular active=true` and `max bars` with two bars; the comment "no Dock icon and no menu bar of the app's" goes.
- `six_desks`: "closing the window keeps the app running" stays and gains `hidden=true` in its detail.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh && git commit -m "Pictures: Command-W and Command-Q hide, File > Close under a form (issue #241)"`

### Task 9: The menu runs and the workflow's words

**Files:** Modify `scripts/ci/drive-menu.sh`, `scripts/ci/drive-menu-bar.sh`, `.github/workflows/menu-pictures.yml` (comments only).

- `drive-menu.sh`: `WTOOL=${WINDOW_TOOL:-$root/dist/debug/windowtool}`; `start_app` waits up to 15 seconds for `window opened`, then clicks the window's close button (`windowtool <pid> close`, a posted click with menutool) and waits until `windowtool <pid> windows` says 0: **"the window opens at start and closes"** (FAIL otherwise; open point 6). The two "a click on the … line opens the window" checks are unchanged.
- `drive-menu-bar.sh`: the same close right after the start, before any picture; its header says the bar's pictures may now show MacMosh's menus when it is in front.
- `menu-pictures.yml`: the header's "fails when the window shows at launch" becomes "fails when the window does not open at launch", and a paragraph: `Regular app (issue #241): the window opens at launch; drive-window.sh checks the app's own menus, that closing the window and Command-Q hide MacMosh, that a second open shows the window with one process, that the M's Quit and a quit Apple event quit, and pictures each; drive-menu.sh and drive-menu-bar.sh close the window first.` Its `on:`, jobs and steps do not change.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-menu.sh scripts/ci/drive-menu-bar.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-menu.sh scripts/ci/drive-menu-bar.sh .github/workflows/menu-pictures.yml && git commit -m "Pictures: the menu runs close the window that opens at start (issue #241)"`

### Task 10: The earlier designs' notes, and pull request A

**Files:** Modify `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`, `2026-11-23-main-window-design.md`, `2026-11-25-look-design.md` (one dated note each, design section 6), and the status line of `2026-12-06-regular-app-design.md`.

**Words.** Each note starts `Note (2026-12-06, issue #241):` and says, in the design's own words, what section 6 lists for that file: the v1 design is no longer "no Dock icon"; the main window design's non-goal "A Dock icon or app-switcher entry", "Quit when the icon is removed" and "The window never opens at launch" are replaced (it opens at launch and is still never restored), and its 5.3's Settings scene remark is answered by Settings… opening the window's page; the look design's "a Dock icon" under Out is gone. Each note names `docs/superpowers/specs/2026-12-06-regular-app-design.md`. If a test pins a sentence a note sits beside, the note goes after it.

- [ ] **Step 1:** Make the edits.
- [ ] **Step 2: Run** `swift test --filter "AppBundleTests|WindowKeysTests|MenuLogTests|MenuOnScreenTests|AppMenuWordsTests"` and `swift build` · Expected: PASS; success.
- [ ] **Step 3: Commit.** `git add docs/superpowers/specs && git commit -m "Docs: the earlier designs say the app is regular now (issue #241)"`
- [ ] **Step 4 (the coordinator):** push, open PR A ("Part of #241"; body: what a person sees, the CI checks, the open points of this plan that touch it), wait on `gh pr checks --watch`. Gates A1 to A4 read the required check's log and `results.tsv`. **Gate A5:** the owner sees, from both macOS versions in light and dark, `window-no-workhorses-*-launch`, `-macmosh-menu`, `-file-menu`, `-edit-menu`, `-window-menu`, `-after-close`, `-after-command-q`, `-reopened-closed`, `-reopened-hidden`, one menu picture of `drive-menu.sh` showing Quit MacMosh without ⌘Q, and the `drive-menu-bar.sh` pictures; he says yes before the merge.

## Pull request B: Show in menu bar and Open at login

### Task 11: The `showsInMenuBar` setting and its one function (design 3.5, rules 9, 15, 16)

**Files:** Modify `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Board/SettingsRunner.swift`. Test: `ModelTests.swift`, `SettingsRunnerTests.swift`.

**Interfaces.** Produces, for Tasks 13 to 15:
```swift
public struct AppSettings: Codable, Sendable, Equatable {
    public var showsInMenuBar: Bool?          // absent means on (regular-app design 3.5)
    public init(terminal: TerminalApp? = nil, checksForUpdates: Bool? = nil, showsInMenuBar: Bool? = nil)
    public var inMenuBar: Bool { get }        // showsInMenuBar ?? true
    /// A missing or unreadable settings.json is on (rule 15).
    public static func inMenuBar(in store: WorkhorseStore) -> Bool
}
// SettingsWriter
public func saveShowsInMenuBar(_ on: Bool) -> Bool        // loadSettings, set, saveSettings; false on any error
// SettingsRunner
public init(store:home:keyFileExists:pickForMe:log:saved:check:,    // as today, then:
            showsInMenuBar: Bool = true, setInMenuBar: @escaping @MainActor @Sendable (Bool) -> Void = { _ in })
/// The box as this run knows it, which an unreadable file cannot keep (rule 15).
@Published public private(set) var showsInMenuBar: Bool
/// The box's click and the M's drag both come here: saves off the main thread, then sets `showsInMenuBar` and calls
/// `setInMenuBar` once with `on` whether or not the save worked, logs MenuLog.windowSetting(ok:), reloads.
public func setShowsInMenuBar(_ on: Bool) async
```
- [ ] **Step 1: Write the failing tests.**
```swift
// ModelTests
@Test func anAbsentMenuBarKeyMeansOn() throws {
    // decode {"terminal":"iterm2"} → showsInMenuBar nil, inMenuBar true; AppSettings(showsInMenuBar: false) encodes and
    // decodes back to false; the encoding of AppSettings() has no "showsInMenuBar"
}
@Test func unknownKeysAreNotKept() throws {     // rule 16: an older copy drops the key the same way
    // decode {"terminal":"iterm2","showsInMenuBar":false,"later":true}, encode → the object's keys == ["showsInMenuBar","terminal"]
}
// SettingsRunnerTests, the rig with showsInMenuBar: true and setInMenuBar recording into a Box<[Bool]>
@Test func theMenuBarBoxSavesOnlyItsKeyAndMovesTheM() async throws {
    // settings.json {"terminal":"iterm2"}; setShowsInMenuBar(false) → the file decodes terminal .iterm2, showsInMenuBar false;
    // recorded == [false]; runner.showsInMenuBar false; log == ["window action: setting ok"]; runner.lines.isEmpty
}
@Test func aDamagedFileSavesNothingAndTheMStillFollows() async throws {   // Review Focus 4
    // settings.json "not JSON": setShowsInMenuBar(false) → log == ["window action: setting failed"]; the bytes unchanged;
    // recorded == [false]; runner.showsInMenuBar false; AppSettings.inMenuBar(in: store) == true
}
@Test func choosingATerminalKeepsTheMenuBarBox() async throws // after setShowsInMenuBar(false), chooseTerminal("terminal") → showsInMenuBar still false in the file
```
- [ ] **Step 2: Run** `swift test --filter "ModelTests|SettingsRunnerTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ModelTests|SettingsRunnerTests|SettingsPageTests|SetTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Model/AppSettings.swift Sources/MacMoshKit/Board/SettingsRunner.swift Tests/MacMoshKitTests/ModelTests.swift Tests/MacMoshKitTests/SettingsRunnerTests.swift && git commit -m "Settings: showsInMenuBar, absent meaning on, and its one function (issue #241)"`

### Task 12: The login rule, its words and lines, and the login start (rule 12; design 1.6, 3.2)

**Files:** Create `Sources/MacMoshKit/Board/LoginItem.swift`. Modify `Sources/MacMoshKit/Board/SettingsPage.swift` (`SettingsWords`), `Sources/MacMoshKit/Menu/MenuLog.swift`. Test: `Tests/MacMoshKitTests/LoginRuleTests.swift` (new, suite `LoginRuleTests`), `MenuLogTests.swift`.

**Interfaces.** Produces, for Tasks 13 to 15:
```swift
/// SMAppService.Status's four answers (regular-app design [S19]).
public enum LoginItemStatus: String, Sendable, Equatable, CaseIterable { case enabled, requiresApproval, notRegistered, notFound }
/// How a register() or unregister() ended [S19].
public enum LoginItemChange: Sendable, Equatable { case done, alreadyRegistered, launchDeniedByUser, jobNotFound, failed }
/// SMAppService.mainApp, or a stand-in in tests and samples (rule 14).
public protocol LoginItemService: Sendable {
    func status() -> LoginItemStatus
    func register() -> LoginItemChange
    func unregister() -> LoginItemChange
    func openSystemSettingsLoginItems()
}
public enum LoginLine: Sendable, Equatable { case allow, failed; public var words: String { get } }
public enum LoginRule {
    public static func isOn(_ status: LoginItemStatus) -> Bool                    // enabled, requiresApproval
    /// At most one line; the approval button wins over the refusal line (rule 12).
    public static func line(status: LoginItemStatus, change: LoginItemChange?) -> LoginLine?
}
public enum LoginStart {
    /// keyAELaunchedAsLogInItem, 'lgit' (regular-app design [S16]).
    public static let launchedAsLogInItem: UInt32 = 0x6C67_6974
    /// Whether the Apple event being handled carries that field [S13][S15][S16].
    public static func wasLoginStart(_ event: NSAppleEventDescriptor?) -> Bool
}
// SettingsWords
public static let openAtLogin = "Open at login"
public static let showInMenuBar = "Show in menu bar"
public static let allowInLoginItems = "Allow in Login Items…"
public static let loginFailed = "Couldn't change Open at login."
// MenuLog
public static let startedAtLogin = "started at login"
/// "login item: on ok", "login item: off ok"; "login item: failed" whenever ok is false.
public static func loginItem(on: Bool, ok: Bool) -> String
/// "login item status: enabled": the runner's one real registration only (open point 4).
public static func loginItemStatus(_ status: LoginItemStatus) -> String
```
`line`: `.allow` when the status is `.requiresApproval` or the change is `.launchDeniedByUser`; else `.failed` when the change is `.failed`; else nil.

- [ ] **Step 1: Write the failing tests.**
```swift
@Suite struct LoginRuleTests {
    @Test func eachStatusGivesTheBox() {
        #expect(LoginItemStatus.allCases.map(LoginRule.isOn) == [true, true, false, false])
    }
    @Test func eachAnswerOfRule12GivesItsLine() {
        let rows: [(LoginItemStatus, LoginItemChange?, LoginLine?)] = [
            (.enabled, nil, nil), (.requiresApproval, nil, .allow), (.notRegistered, nil, nil), (.notFound, nil, nil),
            (.enabled, .done, nil), (.enabled, .alreadyRegistered, nil), (.requiresApproval, .launchDeniedByUser, .allow),
            (.notRegistered, .done, nil), (.notRegistered, .jobNotFound, nil), (.notRegistered, .failed, .failed),
            (.enabled, .failed, .failed), (.requiresApproval, .failed, .allow), (.notRegistered, .launchDeniedByUser, .allow)]
        for (status, change, line) in rows {
            #expect(LoginRule.line(status: status, change: change) == line, "\(status) \(String(describing: change))") }
    }
    @Test func theWordsAreTheDesigns() {
        #expect([SettingsWords.openAtLogin, SettingsWords.showInMenuBar, SettingsWords.allowInLoginItems, SettingsWords.loginFailed]
                == ["Open at login", "Show in menu bar", "Allow in Login Items\u{2026}", "Couldn't change Open at login."])
        #expect(LoginLine.allow.words == SettingsWords.allowInLoginItems && LoginLine.failed.words == SettingsWords.loginFailed)
    }
    @Test func aStartAtLoginIsKnownByItsField() {
        // an NSAppleEventDescriptor (any class and id) with a parameter set at LoginStart.launchedAsLogInItem → true;
        // the same event without it → false; nil → false; LoginStart.launchedAsLogInItem == 0x6C676974
    }
}
// MenuLogTests
@Test func theLoginLinesAreFixedWords() {
    #expect(MenuLog.startedAtLogin == "started at login")
    #expect([MenuLog.loginItem(on: true, ok: true), MenuLog.loginItem(on: false, ok: true), MenuLog.loginItem(on: true, ok: false),
             MenuLog.loginItem(on: false, ok: false)] == ["login item: on ok", "login item: off ok", "login item: failed", "login item: failed"])
    #expect(MenuLog.loginItemStatus(.requiresApproval) == "login item status: requiresApproval")
}
```
- [ ] **Step 2: Run** `swift test --filter "LoginRuleTests|MenuLogTests"` · Expected: FAIL.
- [ ] **Step 3: Implement**, with a header comment on `LoginItemStatus` quoting each status's sentence from [S19], and on `LoginStart` quoting [S16] and saying it is read where AppKit asks `applicationShouldOpenUntitledFile(_:)` [S13][S39].
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/LoginItem.swift Sources/MacMoshKit/Board/SettingsPage.swift Sources/MacMoshKit/Menu/MenuLog.swift Tests/MacMoshKitTests/LoginRuleTests.swift Tests/MacMoshKitTests/MenuLogTests.swift && git commit -m "Open at login: the rule, its words and lines, and the login start (issue #241)"`

### Task 13: The samples' stand-ins (rule 14; design 7.2)

**Files:** Create `Sources/MacMoshKit/Board/SampleLoginItem.swift` (inside `#if DEBUG`). Modify `Sources/MacMoshKit/Board/SampleWindow.swift`, `Sources/MacMoshKit/Board/SampleSettings.swift`. Test: `SampleWindowTests.swift`.

**Interfaces.** Consumes Tasks 11 and 12. Produces, for Tasks 14 to 16:
```swift
/// Answers in turn; when a list runs out, register gives (.done, .enabled) and unregister (.done, .notRegistered).
/// openSystemSettingsLoginItems writes the log line "sample login item: opened Login Items". Never SMAppService.
public final class SampleLoginItem: LoginItemService, @unchecked Sendable {
    public init(status: LoginItemStatus = .notRegistered,
                registers: [(LoginItemChange, LoginItemStatus)] = [], unregisters: [(LoginItemChange, LoginItemStatus)] = [])
}
// SampleWindow gains
case login = "window-login"              // Attic; Open at login's stand-in answers through every row of rule 12
case noMenuBarIcon = "window-no-m"       // Attic, alternating Ready and Locked at each check; settings.json has showsInMenuBar false
// SampleRun gains
public let loginItem: LoginItemService   // window-login's script below; every other sample SampleLoginItem()
```
`window-login`'s stand-in: status `.notRegistered`; registers `[(.done, .enabled), (.launchDeniedByUser, .requiresApproval), (.failed, .notRegistered)]`; unregisters `[(.done, .notRegistered), (.done, .notRegistered)]`. `window-no-m`'s folder is `SampleSettings.paths(forSample:list:)` with a `settings.json` of `{"showsInMenuBar": false}` written through `WorkhorseStore.saveSettings`; its `gathered(check:)` gives Attic Ready at even checks and Locked after a restart at odd ones (open point 11).

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func theLoginSampleAnswersAsTheDriveExpects() {
    // SampleRun.named("window-login")!.loginItem: status .notRegistered; register .done then status .enabled;
    // unregister .done, .notRegistered; register .launchDeniedByUser, .requiresApproval; unregister .done;
    // register .failed, status .notRegistered
}
@Test func everyOtherSampleHasALoginStandIn() {
    // every SampleMenu and SampleWindow name but window-login: loginItem is SampleLoginItem and status() == .notRegistered
}
@Test func theNoMSampleStartsWithTheBoxClearAndChangesAtEachCheck() {
    // AppSettings.inMenuBar(in: WorkhorseStore(paths: run.settingsPaths)) == false for window-no-m, true for window-settings;
    // SampleWindow.noMenuBarIcon.gathered(check: 0) != .gathered(check: 1)
}
```
- [ ] **Step 2: Run** `swift test --filter SampleWindowTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "SampleWindowTests|SampleMenuTests"` · Expected: PASS (the existing loops over `allCases` cover the two new cases).
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/SampleLoginItem.swift Sources/MacMoshKit/Board/SampleWindow.swift Sources/MacMoshKit/Board/SampleSettings.swift Tests/MacMoshKitTests/SampleWindowTests.swift && git commit -m "Samples: a stand-in for Open at login, and a start with the M off (issue #241)"`

### Task 14: The runner's Open at login, the page's two rows, and the real login item

**Files:** Create `Sources/MacMoshApp/SystemLoginItem.swift`, `Tests/MacMoshKitTests/Support/FakeLoginItem.swift`. Modify `Sources/MacMoshKit/Board/SettingsRunner.swift`, `Sources/MacMoshKit/Board/SettingsPage.swift`, `Sources/MacMoshApp/MacMoshApp.swift` (`settingsRunner(…)` and its two callers only). Test: `SettingsRunnerTests.swift`, `SettingsPageTests.swift`.

**Interfaces.** Consumes Tasks 11 to 13. Produces, for Task 15:
```swift
// SettingsRunner
public init(store:home:keyFileExists:pickForMe:log:saved:check:loginItem: LoginItemService, showsInMenuBar:setInMenuBar:)
@Published public private(set) var openAtLogin: Bool      // LoginRule.isOn(status), read in every reload
@Published public private(set) var loginLine: LoginLine?   // LoginRule.line(status:, change: the last change)
/// register() or unregister() then status(), off the main thread; logs MenuLog.loginItem(on:ok:), where ok is .done,
/// .alreadyRegistered or .jobNotFound. Writes nothing to settings.json.
public func setOpenAtLogin(_ on: Bool) async
public func allowInLoginItems()                            // loginItem.openSystemSettingsLoginItems()
// reload(clearingLines:) also reads status() in its detached read; clearingLines forgets the last change (open point 5).
// SettingsPage
public struct LoginBox: Sendable, Equatable { public var isOn: Bool; public var line: LoginLine?
                                              public init(isOn: Bool = false, line: LoginLine? = nil) }
public init(list:listProblem:settings:settingsProblem:pickForMe:lines:login: LoginBox = LoginBox(), showsInMenuBar: Bool = true)
// ThisMacSettings gains
public var openAtLoginLabel = SettingsWords.openAtLogin
public var openAtLogin: Bool
public var loginLine: LoginLine?
public var showInMenuBarLabel = SettingsWords.showInMenuBar
public var showInMenuBar: Bool
// SettingsRunner.page passes LoginBox(isOn: openAtLogin, line: loginLine) and showsInMenuBar.
// MacMoshApp target
struct SystemLoginItem: LoginItemService   // SMAppService.mainApp [S19]
```
`SystemLoginItem`: `status()` maps `SMAppService.mainApp.status` (`@unknown default` → `.notFound`); `register()` and `unregister()` call the throwing methods and map the error's code: `kSMErrorAlreadyRegistered` → `.alreadyRegistered`, `kSMErrorLaunchDeniedByUser` → `.launchDeniedByUser`, `kSMErrorJobNotFound` → `.jobNotFound`, any other → `.failed`; `openSystemSettingsLoginItems()` calls `SMAppService.openSystemSettingsLoginItems()`. `MacMoshApp.settingsRunner(_:board:loginItem:showsInMenuBar:setInMenuBar:)`: the real path passes `SystemLoginItem()`, the sample path `sample.loginItem`; `showsInMenuBar` and `setInMenuBar` take their defaults until Task 15.

`FakeLoginItem` (test support): `final class FakeLoginItem: LoginItemService, @unchecked Sendable`, `init(status: LoginItemStatus, register: LoginItemChange = .done, registered: LoginItemStatus = .enabled, unregister: LoginItemChange = .done, unregistered: LoginItemStatus = .notRegistered)`, recording `calls: [String]` (`"status"`, `"register"`, `"unregister"`, `"open"`); a `.failed` or `.launchDeniedByUser` register leaves the status as `registered` says.

- [ ] **Step 1: Write the failing tests.** The suite's `rig` and the test at `:207` pass `loginItem: FakeLoginItem(status: .notRegistered)`.
```swift
@Test func theBoxReadsMacOSsRecordWhenThePageOpens() async throws
    // status .enabled → after reload(clearingLines: true) openAtLogin true, loginLine nil; .requiresApproval → true, .allow;
    // .notFound → false, nil; calls hold no "register" or "unregister"
@Test func tickingRegistersAndClearingUnregisters() async throws
    // .notRegistered: setOpenAtLogin(true) → calls end ["register", "status"], openAtLogin true, loginLine nil,
    // log == ["login item: on ok"]; then setOpenAtLogin(false) → "unregister", false, log adds "login item: off ok"
@Test func approvalShowsTheButton() async throws
    // register .launchDeniedByUser, registered .requiresApproval → openAtLogin true, loginLine .allow, log ["login item: failed"];
    // allowInLoginItems() → calls.last == "open"
@Test func aRefusalShowsItsLineUntilThePageOpensAgain() async throws
    // register .failed, registered .notRegistered → openAtLogin false, loginLine .failed; reload() → still .failed;
    // reload(clearingLines: true) → nil
@Test func alreadyAskedIsNoLine() async throws
    // register .alreadyRegistered → nil, "login item: on ok"; unregister .jobNotFound → nil, "login item: off ok"
@Test func nothingAboutLoginIsSaved() async throws
    // settings.json's bytes are the same before and after setOpenAtLogin(true) and (false); with settings.json "not JSON"
    // setOpenAtLogin(true) still registers and openAtLogin is true
// SettingsPageTests (its helper gains login: and showsInMenuBar:)
@Test func thisMacHasTheTwoBoxesInTheDesignsWords() // labels "Open at login", "Show in menu bar"; defaults off, on, no line;
                                                     // LoginBox(isOn: true, line: .allow) and showsInMenuBar false come through
@Test func anUnreadableSettingsFileKeepsBothBoxes()  // settings nil with a problem: thisMac.line is the store's sentence,
                                                     // showInMenuBar and the login box as given
```
- [ ] **Step 2: Run** `swift test --filter "SettingsRunnerTests|SettingsPageTests"` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift build` · Expected: success. Then `swift test --filter "SettingsRunnerTests|SettingsPageTests|LoginRuleTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board Sources/MacMoshApp/SystemLoginItem.swift Sources/MacMoshApp/MacMoshApp.swift Tests/MacMoshKitTests && git commit -m "Settings: Open at login through SMAppService, and This Mac's two rows (issue #241)"`

### Task 15: The app's wiring: the boxes, the M's setting, the login start, the runner's trial

**Files:** Modify `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/Window/SettingsPageView.swift` (the This Mac panel and `SettingsMarks`).

**Interfaces.** Consumes Tasks 3, 11 to 14.
- `init`, both paths: `let inMenuBar = AppSettings.inMenuBar(in: WorkhorseStore(paths: <the store's paths>))`; `MenuOnScreen(refresher:, inMenuBar: inMenuBar)` made **before** the runner; the runner gets `showsInMenuBar: inMenuBar` and `setInMenuBar: { [menuScreen] on in menuScreen.setInMenuBar(on) }`.
- The M's binding setter: on false, `MenuLog.write(MenuLog.iconRemoved)`; for any value, `Task { await settings.setShowsInMenuBar(value) }` (rule 9). No other change to the binding.
- `AppDelegate.applicationShouldOpenUntitledFile(_:)`: when `LoginStart.wasLoginStart(NSAppleEventManager.shared().currentAppleEvent)`, writes `MenuLog.startedAtLogin` and calls `NSApp.hide(nil)` [S12]. It returns `true` first; if the required check then misses `window opened`, it returns `false`; if neither keeps the window opening, the builder removes the method and stops (Gate B2). No handler of its own for the open-application event ([S13]).
- Debug builds only, real path only (never with a sample, rule 14): when the environment variable `MACMOSH_LOGIN_TRIAL` is `1`, the `AppStart.whenLaunched` work also runs `SystemLoginItem()`'s `register()`, `status()`, `unregister()`, `status()`, writing `MenuLog.loginItem(on: true, ok:)`, `MenuLog.loginItemStatus(_:)`, `MenuLog.loginItem(on: false, ok:)`, `MenuLog.loginItemStatus(_:)`, then calls `NSApp.terminate(nil)`. Its comment: CI's runner only, design 7.2 and risk 8.
- `SettingsPageView.thisMac`: under the pick-for-me line, `Toggle(isOn:) { Text(verbatim: section.openAtLoginLabel) }.toggleStyle(.checkbox)` bound to `settings.openAtLogin` and `settings.setOpenAtLogin(_:)`; under it only when `section.loginLine` is `.allow`, a secondary button (`LookButtonStyle(kind: .secondary)`) with `LoginLine.allow.words` calling `settings.allowInLoginItems()`, and only when `.failed`, `LoginLine.failed.words` in `LookColor.text(.cannot, on: .surface)` at `LookSize.tagFont`; then `Toggle` for `section.showInMenuBarLabel`, bound to `settings.showsInMenuBar` and `settings.setShowsInMenuBar(_:)`. `SettingsMarks` gains `openAtLogin = "settings.thisMac.openAtLogin"`, `loginAllow = "settings.thisMac.openAtLogin.allow"`, `loginLine = "settings.thisMac.openAtLogin.line"`, `showInMenuBar = "settings.thisMac.showInMenuBar"`. The file's opening comment, which lists the controls, names the two checkboxes.

- [ ] **Step 1: The check is the build** and Tasks 11 to 14's tests; Task 16 pins the behaviour on the runners.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run** `swift build` · Expected: success. Then `swift test --filter "SettingsRunnerTests|SettingsPageTests|SampleWindowTests|AppBundleTests"` · Expected: PASS.
- [ ] **Step 4: Commit.** `git add Sources/MacMoshApp && git commit -m "App: the two boxes, the M follows its setting, a start at login hides (issue #241)"`

### Task 16: The window run for both boxes, and pull request B

**Files:** Modify `scripts/ci/drive-window.sh`, `.github/workflows/menu-pictures.yml` (comments only).

**Interfaces.** Consumes Task 7's `start_app`, `app_state`, `bars`; Task 13's samples; Task 15's marks. Three functions, after `settings_sample` in the run list; each check FAILs on a miss unless it says otherwise; no `menu opened` line may come from their clicks.
- `login_sample` (`window-login`): Settings, `into_view settings.thisMac.openAtLogin`; `checked` 0 for Open at login and 1 for Show in menu bar, no `loginAllow` and no `loginLine`; picture `login-off` (`snap`). Click the box: `login item: on ok`, checked 1, no line; picture `login-on`. Click: `login item: off ok`, checked 0. Click: `login item: failed`, checked 1, the button `Allow in Login Items…` there; picture `login-approval`. Click it: the log line `sample login item: opened Login Items`. Click the box: off ok, no line. Click: `login item: failed`, checked 0, `settings.thisMac.openAtLogin.line` reads `Couldn't change Open at login.`; picture `login-failed`. The sample's `settings.json` holds nothing about login.
- `no_m_sample` (`window-no-m`): `start_app window-no-m keep`; **"with Show in menu bar off the app runs and its window opens"**: alive, `window opened`, and `max bars` has no bar with one item; two `menu refreshed` lines within 5 seconds; picture `no-m-launch` (`snap_screen`). Settings, the box `checked` 0; click it: within 5 seconds a bar with one item, `showsInMenuBar` true in the sample's `settings.json` (`settings_file`), `window action: setting ok`; picture `no-m-ticked`. Click it again: the one-item bar goes; close the window (close button). **"removing the M with the window closed keeps MacMosh running"** (risk 11, **Gate B1**): after 5 seconds the process is alive and two more `menu refreshed` lines come within 5 seconds; picture `no-m-removed-closed`.
- `login_trial`: the app's executable with `MACMOSH_LOGIN_TRIAL=1` and `MACMOSH_SUPPORT_DIR` a new temporary folder, no sample; within 30 seconds the log has `login item: ` twice and `login item status: ` twice, and the process ended. PASS with the four lines as detail, whatever they say (risk 8: a refusal there is the truth for ad hoc builds); FAIL only when the lines are missing. The header names it as the runner's one real registration, never run on a person's Mac.

The workflow's header gains: `Show in menu bar and Open at login (issue #241): drive-window.sh pictures This Mac's two boxes through each answer of the login rule with a stand-in (window-login), starts with the M off and brings it back and removes it with the window closed (window-no-m), and makes the runner's one real registration of the ad hoc debug app (login_trial).`

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh .github/workflows/menu-pictures.yml && git commit -m "Pictures: This Mac's two boxes, a start with the M off, and one real registration on the runner (issue #241)"`
- [ ] **Step 4 (the coordinator):** push, open PR B ("Part of #241"), `gh pr checks --watch`. Gates B1 and B2 read `results.tsv` and the required check's log; report `login_trial`'s four lines on the pull request. **Gate B3:** the owner sees, from both macOS versions in light and dark, `window-window-login-*-login-off`, `-login-on`, `-login-approval`, `-login-failed`, and `window-window-no-m-*-no-m-launch`, `-no-m-ticked`, `-no-m-removed-closed`, and says yes before the merge. Then the sitting of steps 1 to 14 (the table above).

## Pull request C: the words

### Task 17: The README and the landing page (design 1.9, Q4)

**Files:** Modify `README.md`, `marketing/index.html`. Test: `Tests/MacMoshKitTests/MarketingPageTests.swift`.

**Words**, exactly:
- README:5, the second sentence: `You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands.`
- README:84, step 6, from "Open it.": `Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar.`
- README:89, First use step 2: ``2. **On the daily Mac**, choose `Add a Mac…` in the window. A terminal tab opens.``
- README, First use's If something's off, a new last line: `- **MacMosh is still running after Command-Q**: Command-Q hides it. Quit from the M's menu or the Dock.` (open point 12).
- `index.html:7`, the meta description: `… driven from a window on your daily Mac. …` in place of `… driven from a menu-bar icon on your daily Mac. …`.
- `index.html:382`, the hero paragraph: the README's new sentence in place of the old one.
- `index.html:492`: `Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens.`
- The caption "The menu under the M in the menu bar shows the same states and desks." stays.

- [ ] **Step 1: Write the failing test.**
```swift
@Test func theWordsSayTheAppHasAWindow() throws {
    let html = try page(), text = readableText(html)
    let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
    let sentence = "You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands."
    #expect(readme.contains(sentence) && text.contains(sentence))
    #expect(readme.contains("Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar."))
    #expect(readme.contains("choose `Add a Mac…` in the window. A terminal tab opens."))
    #expect(readme.contains("Command-Q hides it. Quit from the M's menu or the Dock."))
    #expect(html.contains("driven from a window on your daily Mac."))
    #expect(text.contains("Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens."))
    for gone in ["No window opens", "menu-bar icon"] { #expect(!readme.contains(gone) && !html.contains(gone), "\(gone)") }
}
```
- [ ] **Step 2: Run** `swift test --filter MarketingPageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MarketingPageTests|UpdateRowsTests"` · Expected: PASS (the README's update sentence is unchanged).
- [ ] **Step 5: Commit.** `git add README.md marketing/index.html Tests/MacMoshKitTests/MarketingPageTests.swift && git commit -m "Docs: the README and the landing page say MacMosh has a window (issue #241)"`
- [ ] **Step 6 (the coordinator):** Gate C1; merge with the version pull request of the release that ships PRs A and B (open point 13), after merging `main` in if #246's or #242's words landed first.

## Pull request D: the cask's description

### Task 18: `App for mosh and tmux sessions on another Mac` (Q11 a)

**Files:** Modify `.github/workflows/macos-release-protected.yml` (line 327, step "Write the notes and the cask"), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (line 675, `theNotesAndTheCaskAreWritten`).

- [ ] **Step 1: Change the test first:** the expected cask's line becomes `  desc "App for mosh and tmux sessions on another Mac"`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the one line `'  desc "App for mosh and tmux sessions on another Mac"' \`.
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseRunbookTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Release: the cask's description no longer says menu bar app (issue #241)"`
- [ ] **Step 6 (the coordinator):** Gate D1; order with #246 (the section above); merge before the release that ships PRs A and B; then change the tap's copy of the cask by hand, once.

## After the merges: the coordinator's part

1. Sync the local `main` by fast-forward after each merge.
2. The sitting (steps 1 to 14) after PR B, then the 1.1.x copy back in Applications; open point 14 asked of the owner there.
3. The version pull request, with PR C; the release; step 15 at that release, and the outcome of every risk the sitting and the release settled recorded on issue #241.
