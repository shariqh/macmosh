# MacMosh as a regular app Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** MacMosh becomes a regular app with a Dock icon: its window opens at every open, closing the window or pressing Command-Q hides it, Quit in the M's menu, the app menu and the Dock quits for real, removing the M no longer quits it, and two Settings boxes (Open at login, Show in menu bar) are added (issue #241).

**Architecture:** Every rule a test can reach lives in MacMoshKit: the words (`AppMenuWords`, `SettingsWords`), the log lines (`MenuLog`), the keys (`WindowKeys`), the menu-open filter (`MenuTrackingObject`), the M's place and what its binding does (`MenuOnScreen.inMenuBar`, `bindingSet(_:)`), the saved setting (`AppSettings.showsInMenuBar`), the login rule (`LoginRule`, behind the `LoginItemService` protocol) and the login-start test (`LoginStart`). The app only wires them: the plist loses `LSUIElement`, the window scene becomes `.presented`, the app delegate starts the checks and the key reader and hides, unhides and reopens, the commands replace SwiftUI's menus, and a thin `SystemLoginItem` wraps `SMAppService.mainApp`. CI's required check and the picture runs change in the same pull request as the behaviour they pin.

**Tech Stack:** Swift 6 (MacMoshKit, the SwiftUI app), Swift Testing, AppKit (`NSApplication`, `NSWindow`, `NSEvent`, `NSAppleEventManager`, `NSRunningApplication`), SwiftUI (`MenuBarExtra`, `Window`, `Commands`), ServiceManagement (`SMAppService`), bash and AppleScript for CI, GitHub Actions YAML.

**Spec:** docs/superpowers/specs/2026-12-06-regular-app-design.md (approved by the owner on 6 December 2026 with every recommendation of its section 9). Every word a person sees and every value below is copied from it; where this plan and the design differ, the design wins and the builder stops and says so. "Design [Sn]" below is the design's source n (its section 12).

## Global Constraints

- **Pull requests, in this order.**
  - **The app: one pull request**, branch `feat/241-regular-app`, made from `main` once the design and this plan have landed (docs pull request #247), as design section 8 item 1 says. It is built in two stages on that one branch: **stage A** (Tasks 1 to 11: the regular app) and then **stage B** (Tasks 12 to 17: Show in menu bar, Open at login and the start at login). Nothing merges between the stages. At the end of each stage the coordinator pushes the branch; at the end of stage A it opens the pull request as a draft ("Part of #241"), because the required check (`ci.yml`) runs only on `pull_request` and on a push to `main`. The pull request leaves draft and merges only when every gate of both stages is settled, the owner has said yes to both sets of pictures, and the sitting on a real Mac is done (the section on the owner's steps).
  - **The words**, branch `docs/241-words` (Task 18), its own pull request, merged with the version pull request of the release that ships the app.
  - **The cask's description**, branch `release/241-cask-desc` (Task 19), its own pull request, ordered with #246.
  - Never `main`. Tests first, one commit per task unless a task says otherwise; a change after review is a new commit. `main` is protected (up to date with `main`, `check (macos-15)` and `check (macos-26)` passing); bring a branch up to date with `git merge origin/main`. The required check's job name `check (${{ matrix.os }})` never changes.
- **Only these paths change.**
  - Stage A: `App/Info.plist`; `Sources/MacMoshKit/Board/AppMenuWords.swift` (new), `Sources/MacMoshKit/Board/WindowKeys.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`, `Sources/MacMoshKit/Menu/MenuOnScreen.swift`, `Sources/MacMoshKit/Menu/MenuModel.swift` (one comment); `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/AppCommands.swift` (new), `Sources/MacMoshApp/MenuContent.swift`, `Sources/MacMoshApp/Window/MainWindow.swift`, `Sources/MacMoshApp/Window/WindowKeysMonitor.swift`; `Tests/MacMoshKitTests/{AppBundleTests,AppMenuWordsTests,WindowKeysTests,MenuLogTests,MenuOnScreenTests}.swift`; `.github/workflows/ci.yml`, `.github/workflows/menu-pictures.yml` (comments and four `timeout-minutes` values, Task 10); `scripts/ci-open-menu.applescript`, `scripts/ci/menu-ax.applescript`, `scripts/ci/windowtool.swift`, `scripts/ci/drive-window.sh`, `scripts/ci/drive-menu.sh`, `scripts/ci/drive-menu-bar.sh`; the dated notes of design section 6 in `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`, `2026-11-23-main-window-design.md`, `2026-11-25-look-design.md`, and one line in `2026-12-06-regular-app-design.md` (Task 11).
  - Stage B: `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Board/SettingsRunner.swift`, `Sources/MacMoshKit/Board/SettingsPage.swift`, `Sources/MacMoshKit/Board/LoginItem.swift` (new), `Sources/MacMoshKit/Board/SampleLoginItem.swift` (new), `Sources/MacMoshKit/Board/SampleWindow.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`; `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/SystemLoginItem.swift` (new), `Sources/MacMoshApp/Window/SettingsPageView.swift`; `Tests/MacMoshKitTests/{ModelTests,SettingsRunnerTests,SettingsPageTests,LoginRuleTests,MenuLogTests,SampleWindowTests}.swift`, `Tests/MacMoshKitTests/Support/FakeLoginItem.swift` (new); `scripts/ci/drive-window.sh`, `.github/workflows/menu-pictures.yml` (comments only).
  - The words: `README.md`, `marketing/index.html`, `docs/first-run.md`, `Tests/MacMoshKitTests/MarketingPageTests.swift`.
  - The cask: `.github/workflows/macos-release-protected.yml` (one line), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (one line).
  - Never: `Sources/MacMoshKit/Update/`, `scripts/release*.sh`, `scripts/sign-app.sh`, `scripts/notarize.sh`, `scripts/import-signing.sh`, `scripts/build-app.sh`, `scripts/check.sh`, `.github/workflows/macos-release.yml`, `.github/workflows/icon-pictures.yml`, `host/macmosh-host`, `App/MacMosh.entitlements`, `Package.swift`; the protected workflow and its test only in Task 19. No builder touches the Homebrew tap.
- **Workflows that run on the app's pull request:** the required check (`ci.yml`), Menu pictures (`menu-pictures.yml`), and Icon pictures (`icon-pictures.yml`, because `App/**` matches `App/Info.plist`). Icon pictures only builds the app and draws its icon; it never starts the app, and nothing here changes it.
- **No new dependency.** Apple's frameworks only (Foundation, AppKit, SwiftUI, ServiceManagement); no package, no entitlement, no second program.
- **Commands for builders.** Every build, test and type check as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/241-t<N>-<what>.txt` (scratch names carry the task number, because builders share one scratch folder), reading only the failing tail. Only `swift build`, focused `swift test --filter …`, and `swiftc -typecheck scripts/ci/windowtool.swift` for a change to that tool; never the whole suite and never `scripts/check.sh` (GitHub runs both). After any change to a shell script, `shellcheck <script>` as `scripts/check.sh` does.
- **Never start the MacMosh app**, and never run `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux`, `sudo`, `spctl`, `brew` or `gh`. The CI scripts that do so run only on GitHub's runners. (`MenuBarPicturesTests` runs `drive-menu-bar.sh --verdict` with bash on the builder's Mac; that branch only prints a verdict, which is why it stays first in that script.) Never touch `~/Library/Application Support`, `/Applications` or `~/.macmosh`. Tests keep state in `temporaryPaths()` or `FileManager.default.temporaryDirectory` only; no test or sample calls `SMAppService` (design rule 14, anti-goal: no test touches a person's login items).
- **No `rm`** (move to `~/.Trash` with `mv`), **no inline `bash -c` or `sh -c`, no `kill`** in a builder's own commands. No network. **No push and no pull request**: a builder commits and stops; pushing, the pull request, reading CI and showing pictures are the coordinator's. A builder never decides a gate: where a task names one, the builder writes what the task says and stops. Never amend, rebase, reset or stash.
- **Commits** end with the attribution lines of the builder's own session and use the repository's no-reply address (repo-local git config, already set).
- **Words.** Every word a person sees is one of design section 1.9, defined once and pinned by a test; no other words, no help sentence, no VoiceOver label beyond them. In the app: `About MacMosh`, `Settings…`, `Quit MacMosh` (app menu and the M, no ⌘Q on either), `Close`, `Open at login`, `Show in menu bar`, the button `Allow in Login Items…`, the line `Couldn't change Open at login.` `…` is U+2026; the apostrophe is the straight `'`, as the design writes it. "Remote Mac", never the old word, in anything a person reads. Sample names only (alex, Attic, Spare, Den); no real names, host names or home paths, and the bundle identifier is read from the built app in scripts rather than written out.
- **Comments.** Every statement in a code comment about macOS, AppKit or SwiftUI behaviour cites the design's source number, as `(regular-app design [S12])`, with Apple's quoted words where the comment rests on them. Where Apple's documentation does not say, the comment says so and names the design's risk or the owner's step that settles it. Comments that say "menu-bar app", "no Dock icon" or "the window never opens at launch" are corrected by the task that owns their file.
- **Exact values, from the design:**
  - `App/Info.plist` has no `LSUIElement` key; the activation policy logged at start is `activation policy: regular`.
  - The window scene: `.defaultLaunchBehavior(.presented)`, `.restorationBehavior(.disabled)` kept, `Window(WindowWords.title, id: WindowWords.windowID)` kept; the M stays the first scene.
  - Log lines (fixed words only): `menu-bar icon removed` (was `menu-bar icon removed: quitting`), `app hidden`, `app reopened`, `started at login`, `activation policy: regular` (or the value found), `login item: on ok`, `login item: off ok`, `login item: failed`; `app quitting` stays.
  - `settings.json`: one optional key `showsInMenuBar`, absent meaning on; nothing about login is stored.
  - CI's required check: `window opened` and `activation policy: regular` within its 30 seconds after the start; `menu opened` absent before the click on the M, present after it.

## Review Focus

Five inputs that would bite a person, most likely first. Each has a test in the task that owns it.

1. **A logout, restart or shutdown with MacMosh running.** It must never be held up: no delegate method cancels a quit (anti-goal; rule 7). Task 4 `theAppNeverCancelsAQuit`; owner's step 14.
2. **Command-Q with no window open** (after closing the window, or after a start at login). It must hide MacMosh, not do nothing. Task 2 `commandQHidesWithOrWithoutAWindow`; Task 8 step 9, the check "Command-Q with no window hides MacMosh".
3. **Command-W or File > Close while a form, the Remove confirmation or a desk being made is on the window.** Nothing closes. Task 2 `fileCloseFollowsCommandWsRule`; Task 9's check "File > Close with the form open closes nothing".
4. **A damaged `settings.json` when the M is dragged out or the box is clicked.** Nothing is written, the M follows for this run, and it shows again at the next start. Task 12 `aDamagedFileSavesNothingAndTheMStillFollows`.
5. **A click in MacMosh's own menu bar (File, Edit, Window).** It must not start a check or hold the M's menu still. Task 3 `onlyMenusOutsideTheMainMenuCount`; Task 8 step 3, the check "a click in MacMosh's menu bar logs no menu opened".

## What the reading settled (2026-12-06, read only)

- `App/Info.plist` holds `LSUIElement` true, pinned by `Tests/MacMoshKitTests/AppBundleTests.swift:82`. No `CODEOWNERS` file exists.
- `Sources/MacMoshApp/MacMoshApp.swift`: the checks (`screen.refresher.runInBackground(sleep: pause)`, :161) and the update schedule (`updates.runSchedule`, :166) are `.task`s on the M's label; the M's binding (`inserted`, :141-148) has the getter `true` and quits on false; the tracking `.onReceive` (:178-190) calls `menuBegan` and `menuOpened` for every object; the window is `.defaultLaunchBehavior(.suppressed)` (:204); `AppDelegate` (:233-241) answers false to `applicationShouldTerminateAfterLastWindowClosed` and logs `app quitting`. `SettingsRunner` is made before `MenuOnScreen` (:97, :107).
- `MainWindow.onAppear` (:126-135) calls `screen.opened()`, which logs `window opened` (`BoardOnScreen.swift:158`), logs the main menu in debug builds, and starts `WindowKeysMonitor`. So a window presented at launch logs `window opened` with no other change.
- `MenuContent.swift:36-37`: `Button("Quit MacMosh") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")`; `openMacMosh()` (:50-53) is `openWindow` then `NSApp.activate()`.
- `WindowKeys` has no Command-Q, and `WindowKeysTests` pins that (`keysItMustNotOwn`, `theItemsAreTheTableInTheEditMenusOrder`). `WindowKeysMonitor.perform` (:60-78) acts only while `NSApp.isActive` and the MacMosh window or its sheet is key. The debug main-menu line (`WindowKeysMonitor.summary`, :95-103) writes each key followed by its item's action: `File[cmd-w>performClose:]`.
- `SettingsRunner.setChecksForUpdates` (:244-249) is the pattern for a box: `Task.detached` save, `log(MenuLog.windowSetting(ok:))`, `reload()`. `WorkhorseStore.saveSettings(_:)` refuses a damaged file (`WorkhorseStore.swift:98-100`). `SettingsRunner(` is called at `MacMoshApp.swift:119`, `SettingsRunnerTests.swift:27` and `:207`.
- CI: `.github/workflows/ci.yml` and `menu-pictures.yml` run on `pull_request` (ci.yml also on a push to `main`; `menu-pictures.yml` and `icon-pictures.yml` can also be started by hand, `workflow_dispatch`); `ci.yml` fails on `window opened` at launch; `scripts/ci-open-menu.applescript` and `scripts/ci/menu-ax.applescript` (:27, :32, :105) take the M as item 1 of the last menu bar. `Tests/MacMoshKitTests/MenuBarPicturesTests.swift:20-23` pins text of `menu-ax.applescript` (`value of attribute "AXDescription"`, `barinfo pos=`, `value of attribute "AXTitle"`) and of `drive-menu-bar.sh` (its `samples="six-desks …"` line and `[ "$title" = "$want" ]`), and :30 runs `drive-menu-bar.sh --verdict` with bash (the branch at :55-58). `drive-window.sh`: `start_app` (:268-292) fails when the window opens at launch; `open_window` (:304) waits for `window opened` after Open MacMosh and clicks the title bar (:349-355); `window_keys` (:1923-2005) reports Command-Q as DIFFERS and checks "the menu still opens after Command-W" (:1977); the full-screen picture `keys-screen` is at :1448. Nine checks count every `menu opened` and `menu tracking` line in a measured stretch (:546, :754, :1526, :1963, :2719, :2761, :2844, :2940, :3022). `drive-menu.sh` `start_app` is at :155, `drive-menu-bar.sh` starts the app at :229; neither has a `WTOOL` variable. Neither picture step's time is pinned by a test; the last full run (release/1.1.0, 4 December 2026) took up to 25.3 of the window steps' 32 minutes.
- Samples: `SampleRun.named` (`SampleWindow.swift:195`) builds every sample; a window sample other than settings, forms and repository gets `SampleSettings.paths(forSample:list:)`, a temporary folder of its own. `SampleSettings.attic` (internal) is the settings samples' Attic; `SampleWindow.readyThenLocked` is the pattern for a sample whose check changes.
- `AERegistry.h` (the SDK on this Mac, line 1052) declares `keyAELaunchedAsLogInItem = 'lgit'` as an `AEKeyword`, "If present in a kAEOpenApplication event, application was launched as a login item". It does not say whether the field is a parameter of its own or the value of the event's `keyAEPropData` parameter, and the coordinator found no Apple page that does (6 December 2026).
- Words outside the app, on `main` (by text, since #245 moved the lines): the README's first paragraph, Build it from source step 6 ("Open it. No window opens: …"), First use step 2 ("choose `Add a Mac…` in the menu"), First use's `### If something's off` list; `marketing/index.html:7`, `:382`, `:492`; `docs/first-run.md:15` ("You should see a new icon in the menu bar. …") and `:55` ("Quit MacMosh from its menu"); the cask's `desc` at `.github/workflows/macos-release-protected.yml:327`, pinned at `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift:675`.

## Not planned here, and where other work meets this plan

- **Not planned:** the disk image beside the zip (#246, designed in its own worktree), the New desk bug (#243, being fixed in its own worktree), the clipboard line in the remote Mac's script (#244).
- **Shared files, for ordering the merges:**
  - `host/macmosh-host`: #243 changes it (with `Sources/MacMoshKit/Host/HostScriptSource.swift`), and so will #244. **This plan does not touch it**; no ordering is needed.
  - `.github/workflows/macos-release-protected.yml` and `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`: Task 19 changes one line of each; #246 changes Sign, Notarize, Publish and the notes in the same files. Whichever lands second merges `main` in and its builder checks the `desc` line and its test again. Both must land before the release that ships the app.
  - `README.md` and `marketing/index.html`: Task 18 changes the README's first paragraph, step 6, First use step 2 and the If something's off list, and landing-page lines 7, 382 and 492; #246 changes the README's install lines and landing-page line 491, next to 492, and its own design says its README lines wait for the disk-image release. Whichever lands second merges `main` in and checks section 1.9's words again.

## Rulings

The coordinator's decisions on the points this plan raised, in the order raised. A builder or reviewer follows them as written.

1. **The main-menu line.** Design 7.2's "exactly the menus and keys of 1.2" is read as: the top-level titles are exactly `MacMosh File Edit Window`; File holds exactly one key, `cmd-w` followed by any action; the line includes design 1.2's keys (Edit `cmd-z`, `shift-cmd-z`, `cmd-x`, `cmd-c`, `cmd-v`, `cmd-a`; Window `cmd-m`; MacMosh `cmd-,`, `cmd-h`, `opt-cmd-h`), each followed by any action; and no key is `cmd-q`. macOS's own extra items with keys are allowed (design 1.2). Task 8 step 2.
2. **`menutool.swift` and `bartool.swift` do not change**; `windowtool` gains one read-only command, `app` (Task 7).
3. **Risk 20's fallback is built from the start**: both AppleScripts take the last menu bar that holds exactly one item (the M's), else the last bar, and log every bar's count (Task 6). Gate A2 first confirms from those counts that the click landed on a one-item bar.
4. **Extra log lines**: `activation policy:` takes `accessory`, `prohibited` or `unknown` when the value found is not regular; the runner's one real registration writes `login item status: <enabled|requiresApproval|notRegistered|notFound>`, debug builds only. A `register()` refused for approval (`kSMErrorLaunchDeniedByUser`) logs `login item: failed`.
5. **`Couldn't change Open at login.` stays** until the next change of the box, or until the Settings page is opened again; the background re-reads leave it (Task 15).
6. **`drive-menu.sh` and `drive-menu-bar.sh` close the window with its close button**, not Command-W as design 7.2 says, because a posted Command-W reaches only the active app and an app started from its executable may not be active (risk 21). The close button goes through the same rule 5 (Task 10).
7. **Closing the window logs nothing**; CI reads the hidden state through `windowtool app` (Task 7).
8. **Four pictures of MacMosh's own menus are taken** (Task 8), although 7.2 asks for none, because 1.2 is new surface the owner approves on sight. Their CI time is covered by Task 10's new step limits.
9. **One pull request, two stages** (design section 8 item 1): Tasks 1 to 17 land on `feat/241-regular-app`; stage B (Tasks 12 to 17, with the login-start detection in Task 16) follows stage A on the same branch, and nothing merges between them.
10. **No half-built `main`**: because of ruling 9, `main` never has stage A's behaviour without stage B's box (design 3.5 B, which the owner turned down under Q3).
11. **The "checks still log" sample**: `menu refreshed` is written only when the menu changes, so the `window-no-m` sample alternates Attic between Ready and Locked at each check, as `ready-then-locked` does, so every check writes one line (Task 14).
12. **The README's new line** is written in the form of its list: `- **MacMosh is still running after Command-Q**: Command-Q hides it. Quit from the M's menu or the Dock.`; the words are design 1.9's (Task 18).
13. **The words merge with the release**: Task 18's pull request merges together with the version pull request of the release that ships the app, so `main`'s README never describes an app no release has.
14. **Step 15 "with Open at login ticked" on a 1.1.x copy**, which has no such box, is **the owner's**, asked at the sitting: either the sitting's registration (step 9) is left in place when the 1.1.x copy is put back, or risk 7 is settled at the release after next.
15. **The design and this plan land first**, as the docs pull request #247; the app's branch is made from `main` after it.

## Gates: where work stops, and who decides

A builder never decides a gate. The coordinator reads the runners' evidence; where the table says "the owner", the coordinator asks him with the evidence and waits.

| Gate | Task | What stops it | Who decides, and what is asked |
|---|---|---|---|
| A1 | 6, 11 | The required check sees no `window opened` at launch: `.presented` did not present on the runner | **The owner.** The only other way the design names is approach 3.2 B. Asked: build 3.2 B, or something else. The log goes with the question |
| A2 | 6, 11 | The click on the M logs no `menu opened` (risk 13: the M's own menu reports itself as the main menu, so rule 17 drops it) | The coordinator first checks the logged bar counts: if the click did not land on a one-item bar, it is Task 6's bug, not risk 13. Otherwise **the owner**: the design has no fallback. Asked: keep rule 17 and find the M's menu another way, or drop rule 17 and accept that the app's menus start a check |
| A3 | 8, 11 | The main-menu line shows a `View` or `Help` menu SwiftUI kept (risk 15) | **The owner**, under Q10: keep the empty menu SwiftUI leaves, or something else. The picture of the menu goes with the question |
| A4 | 8, 11 | `open` while running shows no window or starts a second process (risks 1, 21) | **The coordinator**: whether to build the design's named fallback (the delegate opens the window through the Window menu's entry, risk 25), or to treat it as the runner's (risk 21) and leave it to steps 6 and 7 |
| A5 | 11 | End of stage A | **The owner** sees stage A's pictures (Task 11 step 4) and says yes |
| A6 | 9, 10, 11 | The M's menu does not open while MacMosh is hidden. Every drive now closes the window at start, which hides MacMosh (rule 5), then opens the M's menu; no cited Apple page says a status menu opens for a hidden app. The check that names it is `window_keys`' "the menu still opens after Command-W" (Task 9); `drive-menu.sh`'s first sample, which runs earlier in the job, fails on it too | **The owner**: rule 5 (closing hides) and section 1.5 (the M always works) would then conflict. Asked which gives way |
| B1 | 17 | In `window-no-m`, the app quits when the M is removed with the window closed (risk 11) | **The owner**: the builder stops before building any way around it. The design's only fallback (never honouring a drag) is unproven and goes against the decision that MacMosh keeps running |
| B2 | 16, 17 | `applicationShouldOpenUntitledFile(_:)` returning `true` stops the window opening at an ordinary start | **The coordinator** reads the required check. If `window opened` is missing, a new small dispatch switches the return value to `false` on the coordinator's word. If neither value keeps the window opening, **the owner**, under Q1 (c): remove the method, so a start at login shows the window like any start. The method is removed only after his answer |
| B3 | 17 | End of stage B | **The owner** sees stage B's pictures (Task 17 step 4) and says yes |
| C1 | 18 | Before the words merge | **The owner**: the diff is design 1.9's words, which he approved, plus the two lines of `docs/first-run.md` built from them (Task 18), which are outside Q4 and are shown to him by name; the merge goes with the release (ruling 13) |
| D1 | 19 | Before the cask's description merges | **The owner**: it edits the protected release workflow (Q11). Then, only after his explicit yes, the coordinator opens a pull request on the tap with the same line; the tap's own GitHub checks are its checks (risk 24). If they refuse the line, the owner picks other words |
| R1 | sitting | Step 8: MacMosh quits when the M is dragged out (risk 11) | **The owner**, as B1 |
| R2 | sitting | Step 9: the window shows for a moment at a start at login (risk 4), or `started at login` is missing (risk 3) | **The owner** chooses again under Q1 (c), knowing what it looks like |
| R3 | sitting | Step 14: the restart waits on MacMosh | Release-blocking: no merge and no release until fixed. The coordinator holds it |
| R4 | sitting | Steps 6, 7: no window after a second open (risk 1) | **The coordinator**, as A4 |
| R5 | sitting | Step 11: the Dock icon's menu has no Quit, or it does not quit MacMosh (risk 19) | **The owner**: rule 7 says the Dock's Quit quits; the runner can only send a quit Apple event (Task 8 step 11) |

## The owner's steps on a real Mac (design 7.3)

The owner's hands and eyes only; the agent installs the build, reads the app's log, the activation policy line and the version over ssh, and asks only for a click, a look or a password.

| Step of 7.3 | Possible after |
|---|---|
| 1 to 14 | Stage B pushed, gates A1 to A6 and B1 to B3 settled: a build of the branch's head installed on the daily Mac |
| 15 | The next release, from a 1.1.x copy (ruling 14) |

Planned: one sitting before the pull request leaves draft, steps 1 to 14 in the design's order, so a defect it finds is fixed on the same branch before anything merges. Gates R1 to R5 apply. Afterwards the agent puts the published 1.1.x copy back in Applications, so step 15 can run at the release.

---

## Stage A: a regular app (branch `feat/241-regular-app`)

### Task 1: The app menu's words, the new log lines, and the comments they make stale

**Files:** Create `Sources/MacMoshKit/Board/AppMenuWords.swift`. Modify `Sources/MacMoshKit/Menu/MenuLog.swift`, `Sources/MacMoshKit/Menu/MenuModel.swift` (one comment). Test: `Tests/MacMoshKitTests/AppMenuWordsTests.swift` (new, suite `AppMenuWordsTests`), `Tests/MacMoshKitTests/MenuLogTests.swift`.

**Interfaces.** Produces, for Tasks 4, 5 and 8:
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
**Comments this task corrects:** `MenuLog.swift:4` ("What the menu-bar app did") becomes "What MacMosh did"; `:22`, on `windowOpened`, "CI checks it is not there at launch" becomes "CI checks it is there at launch (regular-app design rule 1)"; `:50-52`, on `tracking(_:)`, "The app opens the menu-bar menu on every such notice" becomes "Every notice but the main menu's counts as the M's menu opening (regular-app design rule 17, [S31])", keeping the rest; `iconRemoved`'s comment loses "so the app quits". `MenuModel.swift:86` "Built for the native menu-bar app." becomes "Built for the M's menu."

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
- [ ] **Step 3: Implement**, with the comments above.
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/AppMenuWords.swift Sources/MacMoshKit/Menu/MenuLog.swift Sources/MacMoshKit/Menu/MenuModel.swift Tests/MacMoshKitTests/AppMenuWordsTests.swift Tests/MacMoshKitTests/MenuLogTests.swift && git commit -m "Regular app: the app menu's words and the new log lines (issue #241)"`

### Task 2: Command-Q hides; File > Close follows Command-W's rule (design 3.1 A, 3.4)

**Files:** Modify `Sources/MacMoshKit/Board/WindowKeys.swift`. Test: `Tests/MacMoshKitTests/WindowKeysTests.swift`.

**Interfaces.** Produces, for Task 5:
```swift
public enum Action: String, Sendable, CaseIterable { case undo, redo, cut, copy, paste, selectAll, close, hide }
// items gains, last: Item(action: .hide, title: "Hide", key: Key(character: "q", shift: false), selector: "hide:")
// (Item titles are the table's own names, never shown to a person.)
/// Whether the app acts on `action` now: `.hide` whenever MacMosh is the active app, with or without a window
/// (design 3.4); every other key only while the MacMosh window or a sheet on it has the keyboard, as today.
public static func handles(_ action: Action, active: Bool, windowHasKeyboard: Bool) -> Bool
```
`closes(sheetOpen:making:)` is unchanged and is now also File > Close's rule. The type's comment loses "The app has no Dock icon and no menu bar of its own" and "Command-Q is not one of them", and gains a dated note: `2026-12-06 (issue #241): the app is regular now; Command-Q hides it (design 3.1 A) and File > Close follows closes(sheetOpen:making:).`

- [ ] **Step 1: Change the tests first.** In `keysItMustNotOwn` the doc comment's first sentence ("Command-Q is not the window's …") becomes "Command-Q is the app's: it hides MacMosh (issue #241, design 3.1 A)." and the test drops `"q"` from the loop (keep `h, m, n, o, s, ",", "\r", "", "vv"`) and keeps the two lines that Shift-Command-Q and Option-Command-Q are nil. In `theItemsAreTheTableInTheEditMenusOrder` the five lists gain `.hide`, `"Hide"`, `"hide:"`, `"q"`, `false`, and the last line becomes `#expect(WindowKeys.items.filter { $0.key.character == "q" }.map(\.action) == [.hide])`. New:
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

### Task 3: The menu-open filter, the M's place, and what its binding does (rule 17, design 3.5, rule 9)

**Files:** Modify `Sources/MacMoshKit/Menu/MenuLog.swift` (`MenuTrackingObject`), `Sources/MacMoshKit/Menu/MenuOnScreen.swift`. Test: `MenuLogTests.swift`, `MenuOnScreenTests.swift`.

**Interfaces.** Consumes Task 1's `MenuLog.iconRemoved`. Produces, for Tasks 4 and 16:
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
/// Publishes only a change. What Settings' box and the saved setting use.
public func setInMenuBar(_ on: Bool)
/// The M's isInserted binding's setter (regular-app design [S18], rule 9). A value equal to `inMenuBar` is ignored and
/// gives false: that is SwiftUI echoing a change the app made itself, such as clearing the box. Any other value is
/// published at once, writes MenuLog.iconRemoved when it is false, and gives true, meaning "save it".
@discardableResult public func bindingSet(_ on: Bool) -> Bool
```

- [ ] **Step 1: Write the failing tests.**
```swift
// MenuLogTests
@Test func onlyMenusOutsideTheMainMenuCount() {           // Review Focus 5
    #expect(!MenuTrackingObject.mainMenu.countsAsMenuOpen)
    #expect([MenuTrackingObject.statusMenu, .popUp, .other].allSatisfy(\.countsAsMenuOpen))
}
// MenuOnScreenTests, with the suite's own refresher helpers and a log recorded into a Box<[String]>
@Test func theMIsApartFromTheMenu() async {
    // MenuOnScreen(refresher: r, inMenuBar: false, log:, sleep:) → inMenuBar false.
    // A sink on $inMenuBar.dropFirst() counts publications. setInMenuBar(true) twice → inMenuBar true, one publication,
    // shown equal to what it was before.
    // Then a refresh that gives a different menu → shown changes, inMenuBar still true, still one publication.
}
@Test func theBindingSavesOnlyAPersonsChange() {
    // inMenuBar true: bindingSet(true) == false, log empty. bindingSet(false) == true, inMenuBar false,
    // log == ["menu-bar icon removed"]. bindingSet(false) again == false, log unchanged (the echo of a change).
    // setInMenuBar(true), then bindingSet(true) == false and nothing logged. inMenuBar false via setInMenuBar(false)
    // (the box cleared), then bindingSet(false) == false and nothing logged. Then, inMenuBar still false,
    // bindingSet(true) == true, inMenuBar true, and nothing more logged (a person turning it back on is saved).
}
```
- [ ] **Step 2: Run** `swift test --filter "MenuLogTests|MenuOnScreenTests"` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MenuLogTests|MenuOnScreenTests|HoldStillTests|BoardOnScreenTests"` · Expected: PASS (`MenuOnScreenTests:94` and `BoardOnScreenTests:365` call the init without `inMenuBar:` and still compile).
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Menu Tests/MacMoshKitTests/MenuLogTests.swift Tests/MacMoshKitTests/MenuOnScreenTests.swift && git commit -m "Regular app: the main menu starts no check; the M's place apart from the menu (issue #241)"`

### Task 4: The plist, the window at launch, and the start of the checks (rules 1, 7, 9; design 3.2 A, 3.3)

**Files:** Modify `App/Info.plist`, `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/Window/MainWindow.swift`. Test: `Tests/MacMoshKitTests/AppBundleTests.swift`.

**Interfaces.** Consumes Tasks 1 and 3. Produces, in `MacMoshApp.swift`, for Tasks 5 and 16:
```swift
/// Work to run once the app has finished launching (regular-app design [S32]): at once if it already has, else from
/// AppDelegate.applicationDidFinishLaunching(_:). So the order of App.init and the delegate's call does not matter.
@MainActor enum AppStart {
    static func whenLaunched(_ work: @escaping @MainActor () -> Void)
    static func launched()          // called by the delegate only
}
```
In `MacMoshApp`: both paths of `init` (sample and real) end with `AppStart.whenLaunched { … }`, which starts `Task { await refresher.runInBackground(sleep: pause) }`, `Task { await updates.runSchedule(sleep: { try? await Task.sleep(for: $0) }) }`, `WindowKeysMonitor.shared.start(making: { !forms.making.isEmpty })`, and writes `MenuLog.activationPolicy(…)` from `NSApp.activationPolicy()` (`.regular`, `.accessory`, `.prohibited`, `@unknown default` → `.unknown`). The label's two `.task`s go. The window scene becomes `.defaultLaunchBehavior(.presented)`, its comment quoting [S5] and [S6]. The M's binding: getter `screen.inMenuBar`; setter `screen.bindingSet(value)` and nothing else; it never calls `terminate` (its comment quotes [S18] and says the M is an extra now; Task 16 adds the save). The tracking `.onReceive`s keep writing `MenuLog.tracking(…)` for every notice, but call `screen.menuBegan()`, `refresher.menuOpened()` and `screen.menuEnded()` only when `MenuTrackingObject.of(note.object as AnyObject?, mainMenu: NSApp.mainMenu).countsAsMenuOpen`; their comment (:170-177), which says "The app has one menu, this one" and "Only the main menu bar is recognised yet", is rewritten: the app now has its own menu bar too, whose notices carry the main menu as their object [S31] and do not count (rule 17), and which object the M's own menu carries is settled by the required check (Gate A2). `AppDelegate.applicationDidFinishLaunching(_:)` calls `AppStart.launched()`. The file's opening comment says what the app is now (a regular app with a Dock icon and the M as an extra). `MainWindow.onAppear` no longer starts `WindowKeysMonitor`; it keeps `screen.opened()` and the debug main-menu line. `Info.plist` loses `LSUIElement`.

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

**Before you write a comment:** Task 4's test `theAppNeverCancelsAQuit` fails on any file of `Sources/MacMoshApp` that contains `func applicationShouldTerminate(` or `.terminateCancel`, comments included. A comment quoting [S11] or [S14] writes the constant without the leading dot ("never answers terminateCancel") and names the method without `func`.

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
- `AppDelegate` gains `applicationShouldHandleReopen(_:hasVisibleWindows:)`: writes `MenuLog.appReopened`; `NSApp.unhide(nil)` when `NSApp.isHidden` [S12]; `deminiaturize(nil)` on the window titled `WindowWords.title` when it `isMiniaturized` [S36]; returns true so SwiftUI presents a closed window [S5][S9]. In `applicationDidFinishLaunching(_:)`, before `AppStart.launched()`, an observer of `NSWindow.willCloseNotification` [S37]: when the closing window's title is `WindowWords.title` and it has no `sheetParent`, `NSApp.hide(nil)` (rule 5). The delegate's comment says why it has no quit-cancelling method (rule 7, [S14]), in the words the warning above allows.

- [ ] **Step 1: The check is the build and Tasks 2 and 4's tests** (this repository has no view tests; Tasks 8 and 9 pin the behaviour on GitHub's runners).
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run** `swift build` · Expected: success. Then `swift test --filter "WindowKeysTests|AppMenuWordsTests|AppBundleTests"` · Expected: PASS.
- [ ] **Step 4: Commit.** `git add Sources/MacMoshApp && git commit -m "Regular app: hide on close and Command-Q, reopen, Quit without a key, the app's menus (issue #241)"`

### Task 6: The required check, and the M found among two menu bars (design 7.2, risk 20)

**Files:** Modify `.github/workflows/ci.yml` (step "Build the app and check that it starts"), `scripts/ci-open-menu.applescript`, `scripts/ci/menu-ax.applescript`. Test (run only): `Tests/MacMoshKitTests/MenuBarPicturesTests.swift`.

**Interfaces.** Consumes the log lines of Tasks 1 and 4. Produces, for Tasks 8, 9 and 17, three commands of `menu-ax.applescript`, all read-only:
- `bars`: `bars <n1> <n2> …`, each menu bar's item count in System Events' order.
- `appbar <title>`: `appbar <x> <y>`, the centre of that top-level item in MacMosh's own menu bar (the bar that is not the M's), or `notfound`.
- `appitem <title> <prefix>`: `found <x> <y> <name>`, the centre of the first item whose name starts with `<prefix>` in that open menu, or `notfound`.

The M's bar, in both scripts: the last menu bar holding exactly one item, else the last bar; every bar's count is logged (`ci-open-menu.applescript`) or printed (`barpos` gains `chosen=<index>` after what it prints today). `barpos`, `barinfo` and every `<place>` read the M through one handler, `mBar()`. **`MenuBarPicturesTests` pins three strings of `menu-ax.applescript`**: `value of attribute "AXDescription"`, `barinfo pos=` and `value of attribute "AXTitle"`; each stays, spelled exactly so. The comment "the only one for an app with no Dock icon" becomes what the scripts do now, citing risk 20; `menu-ax.applescript`'s header line "It never presses anything" stays true.

`ci.yml`, in order:
1. Start as today; after 5 seconds the process must be alive.
2. Within the check's 30 seconds (the existing six reads, 5 seconds apart) the log must hold all three of `menu refreshed: symbol=plus.circle workhorses=0 lines=2`, `window opened` (the window opens at launch, on Add a Mac) and `activation policy: regular`. A missing one fails the step, naming it, with the log (Gate A1).
3. `menu opened` must still be absent (the window's opening does not log it, and a main-menu tracking notice no longer counts).
4. The click on the M and the wait for `menu opened`, as today (Gate A2 when it never comes; the bar counts the script logs go with it).
5. The step's comments: "The MacMosh window never opens at launch" becomes "The window opens at launch (regular-app design rule 1)".

- [ ] **Step 1: The check is CI itself** (this task changes no Swift and no shell script; the required check runs only on GitHub). The strings it greps for are pinned by Task 1's tests.
- [ ] **Step 2: Implement.** Then read the edited step back and check that every `grep -qF` string above is spelled exactly as `MenuLog` writes it.
- [ ] **Step 3: Run** `swift test --filter "MenuLogTests|MenuBarPicturesTests"` · Expected: PASS. `shellcheck` does not apply (YAML and AppleScript).
- [ ] **Step 4: Commit.** `git add .github/workflows/ci.yml scripts/ci-open-menu.applescript scripts/ci/menu-ax.applescript && git commit -m "CI: the window opens at launch and the app is regular; the M among two menu bars (issue #241)"`

### Task 7: The window run's start: `windowtool app`, `start_app` and the header

**Files:** Modify `scripts/ci/windowtool.swift`, `scripts/ci/drive-window.sh` (`start_app`, a new `app_state`, the header).

**Interfaces.** Produces, for Tasks 8, 9 and 17:
- `windowtool <pid> app` prints `app policy=<regular|accessory|prohibited|unknown> hidden=<true|false> active=<true|false>` from `NSRunningApplication(processIdentifier:)` (`activationPolicy`, `isHidden` [S12], `isActive`). Read-only, added to its usage line and header.
- `drive-window.sh`:
  - `support_dir`, a global: the support folder `start_app` passes as `MACMOSH_SUPPORT_DIR`.
  - `app_state` prints `wax app`'s line.
  - `start_app <sample> [keep]` now checks **"the window opens at launch"**: FAIL unless the log holds `window opened` and `windows` is 1 within 15 seconds. Then, without `keep`, it posts a click on the window's close button (`wax close` gives its centre; `tool click`) and waits until `windows` is 0, so every later step opens the window from the M's menu as today. The check "the window does not open at launch" goes.
  - The header gains a paragraph for issue #241 naming this check, and the paragraph "The job fails only when … the window shows at launch" becomes "… the window does not open at launch".

- [ ] **Step 1: Implement** both files.
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings. Then `swiftc -typecheck scripts/ci/windowtool.swift` · Expected: no errors. (The drive runs only on GitHub's runners.)
- [ ] **Step 3: Commit.** `git add scripts/ci/windowtool.swift scripts/ci/drive-window.sh && git commit -m "Pictures: the window opens at launch; windowtool reads hidden and active (issue #241)"`

### Task 8: The window run's `regular_app`: the app's menus, hiding, a second open, quitting (design 7.2)

**Files:** Modify `scripts/ci/drive-window.sh` (a new function `regular_app`, first in the run list).

**Interfaces.** Consumes Task 6's `bars`, `appbar`, `appitem`; Task 7's `start_app`, `app_state`, `support_dir`. Reads `bundle_id` with `/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist"`, and `one_process`: FAIL "a second MacMosh started" unless `pgrep -x MacMosh` lists exactly one id, `$app_pid`; for any other id it first confirms with `ps -o pid=,command= -p <id>` that the command is this run's app, then ends that process by its id and writes the line it read into the detail. If `ps` does not show this run's `$APP/Contents/MacOS/MacMosh` for that id, it ends nothing and puts the line it read into the detail.

`regular_app` on the `no-workhorses` sample. Each check FAILs on a miss unless it says otherwise; every picture is `snap_screen`. The numbered items below are `regular_app`'s own steps; "Task 8 step N" anywhere in this plan means item N of this list, never one of the task's checkbox Steps. **No check of the nine that count `menu tracking` lines runs in this function**, so its clicks in MacMosh's menu bar are outside every measured stretch.
1. `start_app no-workhorses keep`. **"MacMosh is a regular app at launch"**: `app_state` says `policy=regular` and the log holds `activation policy: regular`. Then a click on the window's title bar (as `open_window` does) and a wait of up to 5 seconds for `app_state` to say `active=true`; once it does, the same check also needs `max bars` to list two bars, one of them with one item (the bars are read only with MacMosh in front, because nobody has confirmed that System Events lists them for an app that is not). If it never comes to the front, NOT-SHOWN "MacMosh came to the front" with the line, the `max bars` part is not read, and steps 3 and 4 are NOT-SHOWN; step 2 only reads the log and still runs. Picture `launch`.
2. **"the main menu is the design's"** (Gate A3, ruling 1): the newest `main menu:` line's titles are exactly `MacMosh File Edit Window`; File's keys are exactly one, `cmd-w>` followed by any action; the line includes, each followed by `>` and any action, Edit's `cmd-z`, `shift-cmd-z`, `cmd-x`, `cmd-c`, `cmd-v`, `cmd-a`, Window's `cmd-m`, and MacMosh's `cmd-,`, `cmd-h`, `opt-cmd-h`; and no key is `cmd-q`. The whole line is the detail. Gate A3 was answered on 7 December 2026: both menus go; the app hides them (`MainMenuTrim`), see the design's note.
3. For each of `MacMosh`, `File`, `Edit`, `Window`: `max appbar <title>`, a posted click, one second, picture `<macmosh|file|edit|window>-menu`, Escape. Then **"a click in MacMosh's menu bar logs no menu opened"** (Review Focus 5): no `menu opened` since the first click; whether `menu tracking: object=mainMenu` came is a DIFFERS finding only.
4. **"About MacMosh opens Settings at About"**: the MacMosh menu, `max appitem MacMosh "About MacMosh"`, a click; `settings.about.heading` is found within 5 seconds.
5. **"closing the window hides MacMosh"**: the close button; `windows` 0, `app_state` `hidden=true`, the process alive. Picture `after-close`.
6. **"a second open shows the window (closed)"** (Gate A4): `open --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR="$support_dir" "$APP"` (no `-n`, [S40]); `windows` 1 within 10 seconds, `app reopened` in the log, and `one_process`. Picture `reopened-closed`.
7. **"Command-Q hides MacMosh and leaves it running"**: a click on the title bar, Command-Q; after 3 seconds the process is alive, `hidden=true`, and the log holds `app hidden`. Picture `after-command-q`.
8. **"a second open shows the window (hidden)"**: as 6, from the hidden state; also `hidden=false`. Picture `reopened-hidden`.
9. **"Command-Q with no window hides MacMosh"** (Review Focus 2): a click on the title bar, Command-W, `windows` 0; then `osascript -e "tell application id \"$bundle_id\" to activate"` and `one_process`; once `active=true` with `windows` 0 (NOT-SHOWN, with what happened, when a window shows or MacMosh never comes to the front), Command-Q; `hidden=true`, `app hidden` in the log, the process alive.
10. **"the M's Quit MacMosh has no key"**: open the M's menu, `max attrs top <n>` on the `Quit MacMosh` row; `AXMenuItemCmdChar` is empty. **"the M's Quit MacMosh quits"**: click it; the process ends within 5 seconds and the log holds `app quitting`.
11. `start_app no-workhorses`; **"a quit Apple event quits"**: `osascript -e "tell application id \"$bundle_id\" to quit"`; the process ends within 10 seconds, `app quitting` in the log, and afterwards `pgrep -x MacMosh` lists nothing (a copy the event started is ended as in `one_process`, and the check FAILs).

The header's #241 paragraph (Task 7) gains these checks and pictures.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh && git commit -m "Pictures: the app's menus, hiding, a second open and Quit (issue #241)"`

### Task 9: The window run's keys and forms under the new rules

**Files:** Modify `scripts/ci/drive-window.sh` (`window_keys`, `forms_sample`, `six_desks`).

**Interfaces.** Consumes Task 6's `bars`, `appbar`, `appitem`; Task 7's `app_state`, `start_app`.

- `window_keys`: "after Command-W the app keeps running" stays and gains **"Command-W hides MacMosh"** (`hidden=true`). "the menu still opens after Command-W" stays unchanged; it now opens the M's menu with MacMosh hidden, and is the check Gate A6 reads. The last check, today a DIFFERS, becomes **"Command-Q with the window in front hides MacMosh"**: FAIL unless the process is alive, `hidden=true` and `app hidden` is logged. The function's header comment changes to match ("Command-Q comes last: it must hide MacMosh").
- `forms_sample`: at the `keys-screen` picture, **"the full-screen picture shows MacMosh's Dock icon and menu bar"**: `app_state` `policy=regular active=true` and `max bars` with two bars (reads only, no click); the comment "no Dock icon and no menu bar of the app's" goes. **"File > Close with the form open closes nothing"** (Review Focus 3) goes **after** "the editing keys set off no menu-open signal", never inside the stretch that check measures from `keys_since`, because its click in the menu bar writes a `menu tracking: object=mainMenu` line [S31]: take `since=$(moment)`; a click on the window's title bar and a wait for `active=true` (NOT-SHOWN otherwise); `appbar File`, click, `appitem File "Close"`, click; the window and `form.newDesk` are still there; and since `since`, no `menu opened` line. Escape closes the menu if the item was not found.
- `six_desks`: "closing the window keeps the app running" stays and gains `hidden=true` in its detail.
- **The nine measured stretches** (:546, :754, :1526, :1963, :2719, :2761, :2844, :2940, :3022) stay as they are. No task of this plan puts a click in MacMosh's menu bar inside any of them: the only such clicks are in `regular_app` (Task 8) and the File > Close check above; Task 17's functions click only in the window.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh && git commit -m "Pictures: Command-W and Command-Q hide, File > Close under a form (issue #241)"`

### Task 10: The menu runs, the workflow's words and its time limits

**Files:** Modify `scripts/ci/drive-menu.sh`, `scripts/ci/drive-menu-bar.sh`, `.github/workflows/menu-pictures.yml`. Test (run only): `Tests/MacMoshKitTests/MenuBarPicturesTests.swift`.

- Both scripts gain `WTOOL=${WINDOW_TOOL:-$root/dist/debug/windowtool}` beside `TOOL` (the workflow builds `windowtool` before either runs).
- `drive-menu.sh`: `start_app` waits up to 15 seconds for `window opened`, then reads the close button's centre (`"$WTOOL" <pid> close`), posts a click there with `"$TOOL" click`, and waits until `"$WTOOL" <pid> windows` says 0: **"the window opens at start and closes"** (FAIL otherwise; ruling 6). The two "a click on the … line opens the window" checks are unchanged.
- `drive-menu-bar.sh`: the same close right after the start, before any picture; its header says the bar's pictures may now show MacMosh's menus when it is in front. **The `--verdict` branch (:55-58) stays first**, before anything that names a tool or starts the app, because `MenuBarPicturesTests` runs `drive-menu-bar.sh --verdict` with bash on whatever Mac runs the tests. Its `samples="six-desks …"` line and `[ "$title" = "$want" ]` stay as they are (the same test pins them).
- `menu-pictures.yml`: the header's "fails when the window shows at launch" becomes "fails when the window does not open at launch", and a paragraph: `Regular app (issue #241): the window opens at launch; drive-window.sh checks the app's own menus, that closing the window and Command-Q hide MacMosh, that a second open shows the window with one process, that the M's Quit and a quit Apple event quit, and pictures each; drive-menu.sh and drive-menu-bar.sh close the window first.` **Time limits:** `timeout-minutes` of the steps "Drive the window" and "Drive the window in dark" go from 32 to 40, the `pictures` job's from 44 to 52 and the `window-dark` job's from 38 to 46. Nothing else in the file changes: not `on:`, not the jobs' steps, not any other limit. (No test pins these numbers; `ci.yml` has no step limits and does not change here.)

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-menu.sh scripts/ci/drive-menu-bar.sh` · Expected: no findings. Then `swift test --filter MenuBarPicturesTests` · Expected: PASS.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-menu.sh scripts/ci/drive-menu-bar.sh .github/workflows/menu-pictures.yml && git commit -m "Pictures: the menu runs close the window that opens at start; longer window steps (issue #241)"`

### Task 11: The earlier designs' notes, and the end of stage A

**Files:** Modify `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`, `2026-11-23-main-window-design.md`, `2026-11-25-look-design.md` (one dated note each, design section 6), and `2026-12-06-regular-app-design.md` (one line).

**Words.** Each note in the three earlier designs starts `Note (2026-12-06, issue #241):` and says, in the design's own words, what section 6 lists for that file: the v1 design is no longer "no Dock icon"; the main window design's non-goal "A Dock icon or app-switcher entry", "Quit when the icon is removed" and "The window never opens at launch" are replaced (it opens at launch and is still never restored), and its 5.3's Settings scene remark is answered by Settings… opening the window's page; the look design's "a Dock icon" under Out is gone. Each note names `docs/superpowers/specs/2026-12-06-regular-app-design.md`. If a test pins a sentence a note sits beside, the note goes after it. **The v1 design's note goes at the end of that file**, naming the table row of its section 7.1 that it amends, and no line is added above that file's line 575: `ReleaseRunbookTests.theV1DesignSaysReleasesComeFromATag` (`Tests/MacMoshHostTests/ReleaseRunbookTests.swift:84-86`) finds the Releases sentence by its line number, and that test file is not this stage's to change. In the regular-app design, a new line directly under its first paragraph ("Approved by the owner on 6 December 2026 …"): `Being built on the branch feat/241-regular-app, as one pull request in two stages (the plan's Tasks 1 to 17).`

- [ ] **Step 1:** Make the edits.
- [ ] **Step 2: Run** `swift test --filter "AppBundleTests|WindowKeysTests|MenuLogTests|MenuOnScreenTests|AppMenuWordsTests|MenuBarPicturesTests|ReleaseRunbookTests"` and `swift build` · Expected: PASS; success.
- [ ] **Step 3: Commit.** `git add docs/superpowers/specs && git commit -m "Docs: the earlier designs say the app is regular now (issue #241)"`
- [ ] **Step 4 (the coordinator):** push the branch, open the pull request as a draft ("Part of #241"; body: what a person sees, the CI checks, the rulings that touch it), and wait on `gh pr checks --watch`. Gates A1 to A4 and A6 read the required check's log and `results.tsv`. **Gate A5:** the owner sees, from both macOS versions in light and dark, `window-no-workhorses-*-launch`, `-macmosh-menu`, `-file-menu`, `-edit-menu`, `-window-menu`, `-after-close`, `-after-command-q`, `-reopened-closed`, `-reopened-hidden`, one menu picture of `drive-menu.sh` showing Quit MacMosh without ⌘Q, and the `drive-menu-bar.sh` pictures; he says yes. Nothing merges; stage B starts on the same branch.

### Task 20: The drives start without saved state, and a person's start with it is checked

**Added on 6 December 2026, after Task 11 and before stage A's push, by the coordinator's ruling.** The first picture run (commit 79a244c) showed no window at any start after a job's first. The cause is in the design's note of 6 December in section 3.2: macOS presents no window at a direct start of the program when it holds saved state for the app, and a kill after a minute's running leaves such state. A start through `open`, which is a person's start, presents the window. The product does not change in this task.

**Files:** Modify `scripts/ci/drive-window.sh`, `scripts/ci/drive-menu.sh`, `scripts/ci/drive-menu-bar.sh`, `.github/workflows/menu-pictures.yml`, `Tests/MacMoshKitTests/MenuBarPicturesTests.swift` (one new test). Test (run only): `Tests/MacMoshKitTests/AppBundleTests.swift`.

**Corrected on 6 December 2026, after the first build of this task.** As first written, this task had `drive-window.sh` write the runner's `NSQuitAlwaysKeepsWindows` itself and put it back. That breaks the project's rule, pinned by `AppBundleTests.theDarkIconStyleIsTriedOnlyOnTheRunner`: no script in the repository changes a setting, so none can change one on a person's own Mac. The text below is the corrected arrangement (the coordinator's ruling in the ledger): the workflow turns the setting on and off in steps of its own, and the script only reads it.

- **The three direct starts** (`drive-window.sh`'s `start_app`, `drive-menu.sh`'s `start_app`, `drive-menu-bar.sh`'s `one_sample`: the three lines that run `"$APP/Contents/MacOS/MacMosh"`) pass two arguments after the program: `-ApplePersistenceIgnoreState YES`. One comment, in `drive-window.sh`, says why: with saved state macOS presents no window at a direct start; the drives end the app with a kill, which leaves saved state once the app has run a while; the two arguments make macOS ignore it; Apple documents no such argument, so the proof is the check "the window opens at launch", which fails at a job's second start if the arguments stop working (regular-app design 3.2, note of 6 December 2026). The other two scripts point to that comment.
- **`drive-window.sh`: one new check, `a start through open shows the window when macOS holds saved state`**, in a sample of its own, `saved-state`, which the script runs alone when it is called with the one argument `saved-state` (with no argument it runs its list of samples as before; any other argument is refused with exit 2 before anything starts). It is the only check of a person's start in that state.
  1. Read the runner's global `NSQuitAlwaysKeepsWindows` (`defaults read -g NSQuitAlwaysKeepsWindows`). If it does not read `1`, the result is NOT-SHOWN, naming the setting, what it reads and that the workflow's step turns it on, and nothing is started. The script never writes the setting.
  2. Start the app as `start_app` does (with the two arguments), so its window opens, and end it with a normal quit, the way the sample's own quit check sends one. Now macOS holds saved state: the window was open at a quit with windows kept.
  3. Take the moment, then start the app through `open -n` with the sample's environment, passed the way the sample's second open passes it (`--env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR=<a new temporary folder>`), and find the process the way the sample's second-open steps find a process that `open` started (by its command, this run's `$APP/Contents/MacOS/MacMosh`, never by name alone).
  4. PASS when, within 15 seconds, the app log since that moment holds `window opened` and windowtool counts 1 window. FAIL otherwise, with what was missing in the detail (`no 'window opened' line`, `windows=<n>`, `no process`). If `open` itself refuses (its exit is not 0), the result is NOT-SHOWN with `open`'s own words, as the second open's steps do.
  5. End that process with a normal quit; if it still runs after 5 seconds, with the sample's own stop by process ID. Then look once more for a process of this run's app that was not there before the `open`, and end what is found by its process ID.
  The check's comment says what it guards: a person who keeps windows at quit must still get the window when opening MacMosh (design rule 1), and both machines showed it in the probe runs.
- **`menu-pictures.yml`**, job `pictures` only: three steps between "Drive the window" and "Picture the menu bar". `Keep windows at quit` writes `defaults write -g NSQuitAlwaysKeepsWindows -bool true` and prints what it then reads; `A start through open with saved state` runs `scripts/ci/drive-window.sh saved-state` with its own output folder, `menu-pictures/window-saved-state`; `Close windows at quit again` deletes the setting and runs whenever the first step ran, a failure or a cancel after it included. The header's `Regular app (issue #241)` paragraph says that the drives start the app with `-ApplePersistenceIgnoreState YES`, because macOS presents no window at a direct start while it holds saved state for the app, and that the check of a start through `open` runs in its own step with the setting turned on by the workflow. Nothing the older tests in `MenuBarPicturesTests` pin moves.
- **`MenuBarPicturesTests`**: one new test, `theSavedStateSettingIsTurnedOnAndOffByTheWorkflow`: the three steps exist under those names, in that order, between "Drive the window" and "Picture the menu bar"; only the first writes the setting; the third deletes it under `always()`; `drive-window.sh` reads the setting and contains no `defaults write` and no `defaults delete`.
- **Time:** the job's limit goes from 52 to 56 minutes for the three steps.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `bash -n` on each of the three scripts; `shellcheck` on each (expected: `drive-window.sh` shows its 20 older SC2337 places and no other finding; the two menu scripts their 3); `swift test --filter "AppBundleTests|MenuBarPicturesTests"` · Expected: PASS.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh scripts/ci/drive-menu.sh scripts/ci/drive-menu-bar.sh .github/workflows/menu-pictures.yml Tests/MacMoshKitTests/MenuBarPicturesTests.swift && git commit -m "Pictures: the drives start without saved state; a start through open is checked with it (issue #241)"`
- [ ] **Step 4 (the coordinator):** Task 11's Step 4 follows this task, not Task 11: push, the draft pull request's checks, Gates A1 to A6.

## Stage B: Show in menu bar and Open at login (same branch)

### Task 12: The `showsInMenuBar` setting and its one function (design 3.5, rules 9, 15, 16)

**Files:** Modify `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Board/SettingsRunner.swift`. Test: `ModelTests.swift`, `SettingsRunnerTests.swift`.

**Interfaces.** Produces, for Tasks 14 to 16:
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

### Task 13: The login rule, its words and lines, and the login start (rule 12; design 1.6, 3.2)

**Files:** Create `Sources/MacMoshKit/Board/LoginItem.swift`. Modify `Sources/MacMoshKit/Board/SettingsPage.swift` (`SettingsWords`), `Sources/MacMoshKit/Menu/MenuLog.swift`. Test: `Tests/MacMoshKitTests/LoginRuleTests.swift` (new, suite `LoginRuleTests`), `MenuLogTests.swift`.

**Interfaces.** Produces, for Tasks 14 to 16:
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
    /// Whether the open-application event being handled says it was a start at login [S13][S15][S16]: true when the
    /// event has a parameter with the keyword 'lgit', or when its keyAEPropData ('prdt') parameter's enum code is 'lgit'.
    /// It does not check the event's class or ID: the caller passes the open-application event it is handling.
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
/// "login item status: enabled": the runner's one real registration only (ruling 4).
public static func loginItemStatus(_ status: LoginItemStatus) -> String
```
`line`: `.allow` when the status is `.requiresApproval` or the change is `.launchDeniedByUser`; else `.failed` when the change is `.failed`; else nil.

`LoginStart`'s comment quotes the header [S16] ("If present in a kAEOpenApplication event, application was launched as a login item …") and says, in these terms: Apple documents the keyword but not where in the event it sits; no Apple page says whether it is a parameter of its own or the value of the `keyAEPropData` parameter, so both are accepted, and which one macOS sends is settled by step 9 of the owner's sitting (the `started at login` line). It cites no other source.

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
    @Test func aStartAtLoginIsKnownByEitherForm() {
        // an open-application NSAppleEventDescriptor ('aevt'/'oapp') with any parameter set at keyword 0x6C676974 → true;
        // the same event with its keyAEPropData ('prdt', 0x70726474) parameter set to NSAppleEventDescriptor(enumCode: 0x6C676974)
        // → true; with keyAEPropData set to another enum code → false; with neither → false; nil → false;
        // LoginStart.launchedAsLogInItem == 0x6C676974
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
- [ ] **Step 3: Implement**, with a header comment on `LoginItemStatus` quoting each status's sentence from [S19], and `LoginStart`'s comment as above.
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/LoginItem.swift Sources/MacMoshKit/Board/SettingsPage.swift Sources/MacMoshKit/Menu/MenuLog.swift Tests/MacMoshKitTests/LoginRuleTests.swift Tests/MacMoshKitTests/MenuLogTests.swift && git commit -m "Open at login: the rule, its words and lines, and the login start (issue #241)"`

### Task 14: The samples' stand-ins (rule 14; design 7.2)

**Files:** Create `Sources/MacMoshKit/Board/SampleLoginItem.swift` (inside `#if DEBUG`). Modify `Sources/MacMoshKit/Board/SampleWindow.swift` (`SampleWindow` and `SampleRun`). Test: `SampleWindowTests.swift`.

**Interfaces.** Consumes Tasks 12 and 13. Produces, for Tasks 15 to 17:
```swift
/// Answers in turn; when a list runs out, register gives (.done, .enabled) and unregister (.done, .notRegistered).
/// openSystemSettingsLoginItems writes the log line "sample login item: opened Login Items". Never SMAppService.
public final class SampleLoginItem: LoginItemService, @unchecked Sendable {
    public init(status: LoginItemStatus = .notRegistered,
                registers: [(LoginItemChange, LoginItemStatus)] = [], unregisters: [(LoginItemChange, LoginItemStatus)] = [])
}
// SampleWindow gains
case login = "window-login"              // SampleSettings.attic, Ready; Open at login's stand-in answers through every row of rule 12
case noMenuBarIcon = "window-no-m"       // SampleSettings.attic, alternating Ready and Locked; settings.json has showsInMenuBar false
// SampleRun gains
public let loginItem: LoginItemService   // window-login's script below; every other sample SampleLoginItem()
```
- Both new cases: `workhorses` is `[SampleSettings.attic]`; their `settingsPaths` is the default branch, `SampleSettings.paths(forSample:list:)`.
- `window-login`'s `gathered(check:)`: `[.checked(SampleForms.result(SampleSettings.attic))]`, as the settings sample's.
- `window-no-m`'s `gathered(check:)`: at an even check `[.checked(SampleForms.result(SampleSettings.attic))]`, at an odd one `[.checked(SampleMenu.result(SampleSettings.attic, .locked, report: nil, home: nil))]` (ruling 11). In `SampleRun.named`, for `.noMenuBarIcon` only, after its `settingsPaths`: `try? WorkhorseStore(paths: settingsPaths).saveSettings(AppSettings(showsInMenuBar: false))`.
- `window-login`'s stand-in, so Task 17's clicks reach every row of rule 12: status `.notRegistered`; registers `[(.done, .enabled), (.alreadyRegistered, .enabled), (.launchDeniedByUser, .requiresApproval), (.failed, .notRegistered), (.failed, .notFound)]`; unregisters `[(.done, .notRegistered), (.jobNotFound, .notRegistered), (.done, .notRegistered)]`. Each call sets the status to the pair's second value.

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func theLoginSampleAnswersAsTheDriveExpects() {
    // SampleRun.named("window-login")!.loginItem, in Task 17's order: status .notRegistered;
    // register .done → status .enabled; unregister .done → .notRegistered; register .alreadyRegistered → .enabled;
    // unregister .jobNotFound → .notRegistered; register .launchDeniedByUser → .requiresApproval; unregister .done → .notRegistered;
    // register .failed → .notRegistered; register .failed → .notFound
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
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/SampleLoginItem.swift Sources/MacMoshKit/Board/SampleWindow.swift Tests/MacMoshKitTests/SampleWindowTests.swift && git commit -m "Samples: a stand-in for Open at login, and a start with the M off (issue #241)"`

### Task 15: The runner's Open at login, the page's two rows, and the real login item

**Files:** Create `Sources/MacMoshApp/SystemLoginItem.swift`, `Tests/MacMoshKitTests/Support/FakeLoginItem.swift`. Modify `Sources/MacMoshKit/Board/SettingsRunner.swift`, `Sources/MacMoshKit/Board/SettingsPage.swift`, `Sources/MacMoshApp/MacMoshApp.swift` (`settingsRunner(…)` and its two callers only). Test: `SettingsRunnerTests.swift`, `SettingsPageTests.swift`.

**Interfaces.** Consumes Tasks 12 to 14. Produces, for Task 16:
```swift
// SettingsRunner
public init(store:home:keyFileExists:pickForMe:log:saved:check:loginItem: LoginItemService, showsInMenuBar:setInMenuBar:)
@Published public private(set) var openAtLogin: Bool      // LoginRule.isOn(status)
@Published public private(set) var loginLine: LoginLine?   // LoginRule.line(status:, change: the last change)
/// register() or unregister(), then status(), off the main thread; sets openAtLogin and loginLine from them, and logs
/// MenuLog.loginItem(on:ok:), where ok is .done, .alreadyRegistered or .jobNotFound. It does not call reload(): nothing
/// in settings.json changed. Writes nothing to settings.json.
public func setOpenAtLogin(_ on: Bool) async
public func allowInLoginItems()                            // loginItem.openSystemSettingsLoginItems()
// reload(clearingLines:) also reads status() in its detached read; clearingLines forgets the last change (ruling 5).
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
`SystemLoginItem`: `status()` maps `SMAppService.mainApp.status` (`@unknown default` → `.notFound`); `register()` and `unregister()` call the throwing methods and map the error's code: `kSMErrorAlreadyRegistered` → `.alreadyRegistered`, `kSMErrorLaunchDeniedByUser` → `.launchDeniedByUser`, `kSMErrorJobNotFound` → `.jobNotFound`, any other → `.failed`; `openSystemSettingsLoginItems()` calls `SMAppService.openSystemSettingsLoginItems()`. `MacMoshApp.settingsRunner(_:board:loginItem:showsInMenuBar:setInMenuBar:)`: the real path passes `SystemLoginItem()`, the sample path `sample.loginItem`; `showsInMenuBar` and `setInMenuBar` take their defaults until Task 16.

`FakeLoginItem` (test support): `final class FakeLoginItem: LoginItemService, @unchecked Sendable`, `init(status: LoginItemStatus, register: LoginItemChange = .done, registered: LoginItemStatus = .enabled, unregister: LoginItemChange = .done, unregistered: LoginItemStatus = .notRegistered)`, recording `calls: [String]` (`"status"`, `"register"`, `"unregister"`, `"open"`); a register sets the status to `registered` and an unregister to `unregistered`, whatever change they give.

- [ ] **Step 1: Write the failing tests.** The suite's `rig` and the test at `:207` pass `loginItem: FakeLoginItem(status: .notRegistered)`.
```swift
@Test func theBoxReadsMacOSsRecordWhenThePageOpens() async throws
    // status .enabled → after reload(clearingLines: true) openAtLogin true, loginLine nil; .requiresApproval → true, .allow;
    // .notFound → false, nil; calls hold no "register" or "unregister"
@Test func tickingRegistersAndClearingUnregisters() async throws
    // .notRegistered, after reload: setOpenAtLogin(true) → the calls since then are exactly ["register", "status"]
    // (no reload), openAtLogin true, loginLine nil, log == ["login item: on ok"]; then setOpenAtLogin(false) → the calls
    // since then are ["unregister", "status"], false, log adds "login item: off ok"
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

### Task 16: The app's wiring: the boxes, the M's setting, the login start, the runner's trial

**Files:** Modify `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshApp/Window/SettingsPageView.swift` (the This Mac panel and `SettingsMarks`).

**Interfaces.** Consumes Tasks 3, 12 to 15.
- `init`, both paths: `let inMenuBar = AppSettings.inMenuBar(in: WorkhorseStore(paths: <the paths the runner's store uses>))` (the sample's `settingsPaths` on the sample path); `MenuOnScreen(refresher:, inMenuBar: inMenuBar)` made **before** the runner; the runner gets `showsInMenuBar: inMenuBar` and `setInMenuBar: { [menuScreen] on in menuScreen.setInMenuBar(on) }`.
- The M's binding setter becomes `if screen.bindingSet(value) { Task { await settings.setShowsInMenuBar(value) } }`. So a person's drag hides the M at once (Task 3's `bindingSet` publishes before it returns) and saves after (rule 9); SwiftUI's echo of a change the box made is ignored and saves nothing twice. Task 3's test `theBindingSavesOnlyAPersonsChange` pins the second half. The getter stays `screen.inMenuBar`.
- `AppDelegate.applicationShouldOpenUntitledFile(_:)`: when `LoginStart.wasLoginStart(NSAppleEventManager.shared().currentAppleEvent)`, writes `MenuLog.startedAtLogin` and calls `NSApp.hide(nil)` [S12]. It **returns `true`**, and the builder writes nothing else for Gate B2: the coordinator reads the required check, and any change of the return value, or removing the method, is a later dispatch on the coordinator's or the owner's word (Gate B2). No handler of its own for the open-application event ([S13]). Its comment says that Apple does not document whether SwiftUI passes this call to the delegate or what each return value does to a `.presented` window (risk 3), and that the required check settles the first and Gate B2 the rest.
- Debug builds only, real path only (never with a sample, rule 14): when the environment variable `MACMOSH_LOGIN_TRIAL` is `1`, the `AppStart.whenLaunched` work also runs `SystemLoginItem()`'s `register()`, `status()`, `unregister()`, `status()`, writing `MenuLog.loginItem(on: true, ok:)`, `MenuLog.loginItemStatus(_:)`, `MenuLog.loginItem(on: false, ok:)`, `MenuLog.loginItemStatus(_:)`, then calls `NSApp.terminate(nil)`. Its comment: CI's runner only, design 7.2 and risk 8.
- `SettingsPageView.thisMac`: **one source, the page model** (`section`, a `ThisMacSettings`); the views read only `section.openAtLogin`, `section.loginLine` and `section.showInMenuBar`, and their actions call the runner. Under the pick-for-me line, `Toggle(isOn: Binding(get: { section.openAtLogin }, set: { on in Task { await settings.setOpenAtLogin(on) } })) { Text(verbatim: section.openAtLoginLabel) }.toggleStyle(.checkbox)`; under it only when `section.loginLine` is `.allow`, a secondary button (`LookButtonStyle(kind: .secondary)`) with `LoginLine.allow.words` calling `settings.allowInLoginItems()`, and only when `.failed`, `LoginLine.failed.words` in `LookColor.text(.cannot, on: .surface)` at `LookSize.tagFont`; then a `Toggle` for `section.showInMenuBarLabel` reading `section.showInMenuBar` and calling `settings.setShowsInMenuBar(_:)`. `SettingsMarks` gains `openAtLogin = "settings.thisMac.openAtLogin"`, `loginAllow = "settings.thisMac.openAtLogin.allow"`, `loginLine = "settings.thisMac.openAtLogin.line"`, `showInMenuBar = "settings.thisMac.showInMenuBar"`. The file's opening comment, which lists the controls, names the two checkboxes.

- [ ] **Step 1: The check is the build** and Tasks 3, 12 to 15's tests; Task 17 pins the behaviour on the runners.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run** `swift build` · Expected: success. Then `swift test --filter "SettingsRunnerTests|SettingsPageTests|SampleWindowTests|AppBundleTests|MenuOnScreenTests"` · Expected: PASS.
- [ ] **Step 4: Commit.** `git add Sources/MacMoshApp && git commit -m "App: the two boxes, the M follows its setting, a start at login hides (issue #241)"`

### Task 17: The window run for both boxes, and the end of stage B

**Files:** Modify `scripts/ci/drive-window.sh`, `.github/workflows/menu-pictures.yml` (comments only).

**Interfaces.** Consumes Task 7's `start_app`, `app_state`; Task 6's `bars`; Task 14's samples; Task 16's marks. Three functions, after `settings_sample` in the run list; each check FAILs on a miss unless it says otherwise; their clicks are in the window only, and no `menu opened` line may come from them. "Reopen the page" means a click on `sidebar.addMac`, then on `sidebar.settings`, then `into_view settings.thisMac.openAtLogin`.
- `login_sample` (`window-login`): `start_app window-login keep`, then Settings from the sidebar (`sidebar.settings`), so no click goes to the M's menu. **Every row of rule 12 is pictured** (design 7.2), each with `snap`, checking `checked` for Open at login, whether `settings.thisMac.openAtLogin.allow` and `settings.thisMac.openAtLogin.line` are there, the line's words when it is, and the log line:

  | Click or step | Expected | Row of rule 12 | Picture |
  |---|---|---|---|
  | Settings opened | clear, no line; Show in menu bar `checked` 1 | `status` `.notRegistered` | `login-off` |
  | tick | ticked, no line, `login item: on ok` | `register()` succeeds | `login-on` |
  | reopen the page | ticked, no line | `status` `.enabled` | `login-enabled` |
  | clear | clear, no line, `login item: off ok` | `unregister()` succeeds | `login-cleared` |
  | tick | ticked, no line, `login item: on ok` | `register()` already registered | `login-already` |
  | clear | clear, no line, `login item: off ok` | `unregister()` already unregistered | `login-job-not-found` |
  | tick | ticked, the button `Allow in Login Items…`, `login item: failed` | `register()` not approved | `login-approval` |
  | click the button | the log line `sample login item: opened Login Items` | (the button's action) | none |
  | reopen the page | ticked, the button | `status` `.requiresApproval` | `login-approval-reopened` |
  | clear | clear, no line, `login item: off ok` | (back to clear) | none |
  | tick | clear, the line `Couldn't change Open at login.`, `login item: failed` | any other error | `login-failed` |
  | tick | clear, the line, `login item: failed` | (sets `status` `.notFound`) | none |
  | reopen the page | clear, no line | `status` `.notFound` | `login-not-found` |

  Every row is reachable on a runner with the stand-in; none moves to the sitting. What only a real Mac shows (the real `SMAppService` answers of a signed build, and what System Settings shows) is the runner's `login_trial` below for an ad hoc build and step 9 of the sitting for the rest. At the end, the sample's `settings.json` holds nothing about login.
- `no_m_sample` (`window-no-m`): `start_app window-no-m keep`; **"with Show in menu bar off the app runs and its window opens"**: alive, `window opened`, and `max bars` has no bar with one item; two `menu refreshed` lines within 5 seconds; picture `no-m-launch` (`snap_screen`). Settings, the box `checked` 0; click it: within 5 seconds a bar with one item, `showsInMenuBar` true in the sample's `settings.json` (`settings_file`), `window action: setting ok`; picture `no-m-ticked`. Click it again: the one-item bar goes, and the log has no `menu-bar icon removed` line (the box's change, not a person's drag); close the window (close button). **"removing the M with the window closed keeps MacMosh running"** (risk 11, **Gate B1**): after 5 seconds the process is alive and two more `menu refreshed` lines come within 5 seconds; picture `no-m-removed-closed`.
- `login_trial`: the app's executable with `MACMOSH_LOGIN_TRIAL=1` and `MACMOSH_SUPPORT_DIR` a new temporary folder, no sample; within 30 seconds the log has `login item: ` twice and `login item status: ` twice, and the process ended. PASS with the four lines as detail, whatever they say (risk 8: a refusal there is the truth for ad hoc builds); FAIL only when the lines are missing. The header names it as the runner's one real registration, never run on a person's Mac.

The workflow's header gains: `Show in menu bar and Open at login (issue #241): drive-window.sh pictures This Mac's two boxes through every row of the login rule with a stand-in (window-login), starts with the M off and brings it back and removes it with the window closed (window-no-m), and makes the runner's one real registration of the ad hoc debug app (login_trial).`

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `shellcheck scripts/ci/drive-window.sh` · Expected: no findings.
- [ ] **Step 3: Commit.** `git add scripts/ci/drive-window.sh .github/workflows/menu-pictures.yml && git commit -m "Pictures: This Mac's two boxes, a start with the M off, and one real registration on the runner (issue #241)"`
- [ ] **Step 4 (the coordinator):** push the branch, `gh pr checks --watch` on the draft pull request. Gates B1 and B2 read `results.tsv` and the required check's log; report `login_trial`'s four lines on the pull request. **Gate B3:** the owner sees, from both macOS versions in light and dark, `window-window-login-*-login-off`, `-login-on`, `-login-enabled`, `-login-cleared`, `-login-already`, `-login-job-not-found`, `-login-approval`, `-login-approval-reopened`, `-login-failed`, `-login-not-found`, and `window-window-no-m-*-no-m-launch`, `-no-m-ticked`, `-no-m-removed-closed`, and says yes. Then the sitting of steps 1 to 14 (the table above), and only then the pull request leaves draft and merges.

## The words (their own pull request)

### Task 18: The README, the landing page and the first-run runbook (design 1.9, Q4)

**Files:** Modify `README.md`, `marketing/index.html`, `docs/first-run.md`. Test: `Tests/MacMoshKitTests/MarketingPageTests.swift`.

**Words**, exactly; each place is found by its text on `main`, not by a line number:
- README, first paragraph: the sentence `You drive it from your daily Mac using a menu-bar icon instead of memorised commands.` becomes `You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands.`
- README, Build it from source, step 6: from `Open it. No window opens:` to the end of the step becomes `Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar.`
- README, First use, step 2: ``choose `Add a Mac…` in the menu. A terminal tab opens.`` becomes ``choose `Add a Mac…` in the window. A terminal tab opens.``
- README, First use's `### If something's off`, a new last line: `- **MacMosh is still running after Command-Q**: Command-Q hides it. Quit from the M's menu or the Dock.` (ruling 12).
- `marketing/index.html`, the meta description: `driven from a menu-bar icon on your daily Mac.` becomes `driven from a window on your daily Mac.`
- `marketing/index.html`, the hero paragraph: the README's new sentence in place of the old one.
- `marketing/index.html`, Download the release: `No window opens: look for the M in the menu bar.` becomes `Open it, and its window opens.`
- `docs/first-run.md`, step "Open MacMosh": ``You should see a new icon in the menu bar. Click it: the menu says `No workhorses yet`.`` becomes `The MacMosh window opens on Add a Mac, and the M appears in the menu bar.` (README step 6's words); and `Quit MacMosh from its menu,` becomes `Quit MacMosh from the M's menu or the Dock,` (the README line's words).
- The caption "The menu under the M in the menu bar shows the same states and desks." stays.

- [ ] **Step 1: Write the failing test.**
```swift
@Test func theWordsSayTheAppHasAWindow() throws {
    let html = try page(), text = readableText(html)
    let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
    let runbook = try String(contentsOf: repoRoot().appendingPathComponent("docs/first-run.md"), encoding: .utf8)
    let sentence = "You drive it from a window on your daily Mac, or from the M in its menu bar, instead of memorised commands."
    #expect(readme.contains(sentence) && text.contains(sentence))
    #expect(readme.contains("Open it. The MacMosh window opens on Add a Mac, and the M appears in the menu bar."))
    #expect(readme.contains("choose `Add a Mac…` in the window. A terminal tab opens."))
    #expect(readme.contains("Command-Q hides it. Quit from the M's menu or the Dock."))
    #expect(html.contains("driven from a window on your daily Mac."))
    #expect(text.contains("Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens."))
    #expect(runbook.contains("The MacMosh window opens on Add a Mac, and the M appears in the menu bar."))
    #expect(runbook.contains("Quit MacMosh from the M's menu or the Dock,"))
    for gone in ["No window opens", "menu-bar icon"] {
        #expect(!readme.contains(gone) && !html.contains(gone) && !runbook.contains(gone), "\(gone)") }
}
```
- [ ] **Step 2: Run** `swift test --filter MarketingPageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MarketingPageTests|UpdateRowsTests"` · Expected: PASS (the README's update sentence is unchanged).
- [ ] **Step 5: Commit.** `git add README.md marketing/index.html docs/first-run.md Tests/MacMoshKitTests/MarketingPageTests.swift && git commit -m "Docs: the README, the landing page and the runbook say MacMosh has a window (issue #241)"`
- [ ] **Step 6 (the coordinator):** Gate C1; merge with the version pull request of the release that ships the app (ruling 13), after merging `main` in if #246's words landed first.

## The cask's description (its own pull request)

### Task 19: `App for mosh and tmux sessions on another Mac` (Q11 a)

**Files:** Modify `.github/workflows/macos-release-protected.yml` (line 327, step "Write the notes and the cask"), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (line 675, `theNotesAndTheCaskAreWritten`).

- [ ] **Step 1: Change the test first:** the expected cask's line becomes `  desc "App for mosh and tmux sessions on another Mac"`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the one line `'  desc "App for mosh and tmux sessions on another Mac"' \`.
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseRunbookTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Release: the cask's description no longer says menu bar app (issue #241)"`
- [ ] **Step 6 (the coordinator):** Gate D1; order with #246 (the section above); merge before the release that ships the app. Only after the owner's explicit yes at Gate D1, open a pull request on the tap that changes its copy of the cask's `desc` to the same line; its own GitHub checks are the tap's checks. No builder touches the tap or runs `brew`.

## After the merges: the coordinator's part

1. Sync the local `main` by fast-forward after each merge.
2. After the sitting (before the app's pull request merged), the 1.1.x copy is back in Applications; ruling 14 was asked of the owner there.
3. The version pull request, with Task 18's; the release; step 15 at that release, and the outcome of every risk the sitting and the release settled recorded on issue #241.
