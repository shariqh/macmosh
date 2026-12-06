# The remote Mac's script updates by itself: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** After an app update, the app replaces an older `~/.macmosh/macmosh-host` on each remote Mac by itself at its regular check, keeps the old one as `macmosh-host.previous`, never touches the login agent, and says so only when it fails: `<name> · Needs an update` in the menu, `Couldn't update MacMosh's script on <name>.` with Run the checklist… on the Mac's page, and one `<name>: script <version>` line per remote Mac in Settings > About (issue #253).

**Architecture:** The check already reads the script's version from the report's first line; Task 1 keeps that version even when the rest of the report can't be read. A pure tracker (`ScriptUpdates`, in memory, per remote Mac, like `DeskServerWait`) takes each round of `MenuRefresher`'s results and says which Macs get a copy; the refresher runs each copy in a task of its own through `HostInstaller.replaceScript` (one batch ssh call, never `install-agent`) and publishes `ScriptsSeen` (versions read and failures). The menu, the board, the Mac's page and the About lines are built from it in MacMoshKit; the app only draws them. Samples and tests make no copy unless given a stand-in.

**Tech Stack:** Swift 6, Swift Testing, Combine, SwiftUI and AppKit (views only), bash for `scripts/ci/drive-window.sh`. The remote command runs through the remote user's shell with `-c` (`man sshd`: "execution of a non-interactive command, which sshd will execute via the user's shell using its -c option").

**Spec:** `docs/superpowers/specs/2026-12-06-remote-script-update-design.md`, approved by the owner on 6 December 2026 "as sketched": the words and sketches of its section 2 and approach A (the copy only) are decided. Every word below is copied from it. Where this plan and the design differ, the design wins and the builder stops and says so. Where the design was silent or wrong against the code, this plan's Rulings say what was decided and why.

## Global Constraints

- **One pull request**, branch `feat/253-script-update`, made from the commit that adds this plan (so the pull request carries the design, this plan and the build). Never `main`. Each task goes alone to a fresh builder who sees only that task and this section, then to a fresh reviewer. Tests first, one commit per task; a change after review is a new commit. Never amend, rebase, reset or stash. `main` is protected (up to date, `check (macos-15)` and `check (macos-26)`); the coordinator brings the branch up to date with `git merge origin/main`.
- **Only these paths change:** `Sources/MacMoshKit/Host/{HostStatus,HostInstaller}.swift`, `Sources/MacMoshKit/Status/StatusChecker.swift`, `Sources/MacMoshKit/Menu/{ScriptUpdates (new),MenuRefresher,MenuModel,MenuMark}.swift`, `Sources/MacMoshKit/Board/{ScriptLines (new),SampleScriptUpdate (new),Board,BoardModel,BoardOnScreen,WindowPage,SampleWindow}.swift`, `Sources/MacMoshApp/Window/{WorkhorseHeader,AboutPanel,SettingsPageView,MainWindow}.swift`, `Tests/MacMoshKitTests/{HostStatusTests,StatusCheckerTests,HostInstallerTests,ScriptUpdatesTests (new),ScriptLinesTests (new),MenuMarkTests,MenuModelTests,MenuRefresherTests,WindowPageTests,BoardModelTests,BoardOnScreenTests,SampleWindowTests}.swift`, `Tests/MacMoshKitTests/Support/StatusSamples.swift`, `scripts/ci/drive-window.sh`, the header comment of `.github/workflows/menu-pictures.yml`, `README.md`, and two dated lines in `docs/superpowers/specs/` (Task 9). **Never** `host/macmosh-host` or `Sources/MacMoshKit/Host/HostScriptSource.swift`: this plan does not change the remote Mac's script, so its version stays `0.14.1` and `scripts/embed-host-script.sh --check` is not needed. Never `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`, `Sources/MacMoshKit/Setup/*`, `scripts/check.sh`, `scripts/ci/drive-menu.sh`, `Package.swift`.
- **Commands for builders.** Every build and test as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/253-task<N>-<what>.txt` (the coordinator names `<scratch>`), reading only the failing tail. Only `swift build` and focused `swift test --filter "<suites>"`; never the whole suite, never `scripts/check.sh`, never any script under `scripts/ci/` (GitHub runs those). After a change to a shell script: `shellcheck <file>` and `bash -n <file>`, both silent.
- **Never** start the MacMosh app; never run `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux`, `sudo`, `spctl`, `brew`, `gh`. Never touch `~/Library/Application Support`, `/Applications` or `~/.macmosh`. Tests keep state in `temporaryPaths()` or `Paths.test` only (`scripts/check.sh` fails any test that contains `Paths.standard(`), and no test opens a real connection: every ssh call in a test goes to `FakeRunner`, `sshRunner` or `SleepingRunner`, or the refresher is given a stand-in `copyScript`.
- No `rm` (move to `~/.Trash`), no inline `bash -c` or `sh -c`, no `kill`. No network, no push, no pull request: a builder commits and stops. Commits end with the attribution lines the coordinator gives in the brief and use the repository's no-reply address (repo-local git config, already set). No new dependency.
- **The design's hard rules, each pinned by a test:** the automatic update never makes the login agent's call (`install-agent`) (Task 2 `theAutomaticCopyIsOneCallThatKeepsTheOldScript`, Task 5 `theAutomaticUpdateIsOneCopyAndNeverTheAgent`); never sends anything to a remote Mac that did not answer, that has no script, or whose script is the same or newer (Task 3 `nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer`, Task 5 `nothingIsSentToACurrentOrSilentMac`); never runs `sudo` (Task 2, Task 5); keeps the replaced script as `~/.macmosh/macmosh-host.previous` (Task 2); uses a temporary file name unique to each call (Task 2 `eachCallHasItsOwnTemporaryName`); counts as done only when a later check reads the app's version (Task 3 `doneOnlyWhenALaterRoundReadsTheAppsVersion`).
- **Exact values:**
  - the automatic copy's remote command (`HostInstaller.updateCommand(token:)`), with `T` the call's token: `ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-T && chmod 755 ~/.macmosh/macmosh-host.new-T && mv ~/.macmosh/macmosh-host.new-T ~/.macmosh/macmosh-host`;
  - the checklist's copy (`HostInstaller.copyCommand(token:)`): `mkdir -p ~/.macmosh && cat > ~/.macmosh/macmosh-host.new-T && chmod 755 ~/.macmosh/macmosh-host.new-T && mv ~/.macmosh/macmosh-host.new-T ~/.macmosh/macmosh-host`; the agent's call stays `~/.macmosh/macmosh-host install-agent`;
  - `T`: 16 lower-case hexadecimal characters, a new one for every call; the ssh call's time limit stays `HostInstaller.timeLimit`, 30 seconds;
  - retry after a failure: 600 seconds (design rule 5, "every 10 minutes while the Mac answers"); the compared version is `HostScript.version` (`0.14.1` today).
- **Words.** Every word a person sees is one of design rule 9's, defined once in `ScriptUpdateWords` (Task 4) and pinned by a test: `Needs an update`, `Couldn't update MacMosh's script on <name>.`, `<name>: script <version>`; and the README sentence of section 2, `MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date.` Straight `'`. No other new words, help lines or tooltips; the About line's triangle reuses the menu's VoiceOver words `needs attention`. "Remote Mac", never "workhorse", in anything a person reads. Sample names only (alex, Attic, Spare, Den, Loft, Shed; 192.168.1.20; example.com); no real names, host names or home paths.
- **Logs** (`ScriptUpdateLog`, Task 3) are fixed words and versions only, never a Mac's name, id or address (`MenuLog.swift:8-10`).
- **Comments.** Every statement in a code comment about how macOS, ssh or a shell behaves cites its source (a man page with the quoted words, or the design's line), or says that no page states it. The sources this plan uses: `man 2 rename` ("The rename() system call guarantees that an instance of new will always exist, even if the system should crash in the middle of the operation."); `man 1 mv` ("As the rename(2) call does not work across file systems, mv uses cp(1) and rm(1) to accomplish the move."; no page states directly that `mv` within one file system calls rename(2)); `man 1 ln` ("-f If the target file already exists, then unlink it so that the link may occur."); `man zshmisc` ("If two pipelines are separated by `&&', the second pipeline is executed only if the first succeeds (returns a zero status)."); `man bash` ("command2 is executed if, and only if, command1 returns an exit status of zero."); `man sshd` (above).

## Review Focus

Five inputs the design implies that would bite a person, most likely first. Each has a test in the task that owns it.

1. **Desks running on the remote Mac while the copy lands**, a kept desk's `macmosh-host keep` helper or a window action's own `macmosh-host` call among them. The copy only writes a new file and renames it over the old name, so nothing running is stopped and nothing is reloaded. Task 2 `theAutomaticCopyIsOneCallThatKeepsTheOldScript` (the exact command, no `install-agent`, `launchctl`, `tmux`, `kill` or `sudo`); Task 5 `theAutomaticUpdateIsOneCopyAndNeverTheAgent`.
2. **The remote Mac stops answering between the check and the copy** (it sleeps, the Wi-Fi drops). The copy runs out of time after 30 seconds and counts as failed; the menu and the window's checks never wait for it; it is tried again only at a check 10 minutes later that reads the older version. Task 2 `aFailedOrSlowCopyIsAFailure`; Task 3 `aFailedCopyIsShownAndRetriedAfterTenMinutes`; Task 5 `theCopyNeverHoldsUpTheMenu`.
3. **Two writers at once**: the person clicks Run the checklist… while the app's copy runs, or a second Mac with another app version copies too (rule 7). Each call writes its own temporary file; another app's older script that lands last is sent again at the next check, not shown as a failure. Task 2 `eachCallHasItsOwnTemporaryName`, `theChecklistsCopyUsesAUniqueNameToo`; Task 3 `anotherOlderVersionAfterTheCopyIsSentAgainAtOnce`.
4. **A remote Mac whose script is newer than the app's** (another Mac runs a newer app), or the same. Nothing is ever sent and nothing is shown, over any number of checks, also after an earlier failure. Task 3 `nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer`, `aNewerScriptClearsTheFailure`.
5. **A report that can't be read whole**: a later report format (rule 2), a report cut off, or a hand-edited script with a version that is not numbers. A real older version still gets the copy; a version that is not digits and dots gets nothing. Task 1 `noPlainVersionIsNil`, `anOtherProtocolsReportStillGivesItsVersion`; Task 3 `anOlderReportFormatCountsToo`.

## What the reading settled (2026-12-06, on `main` at d19aff0, read only)

- **The regular check.** `MenuRefresher.runInBackground` (`Sources/MacMoshKit/Menu/MenuRefresher.swift:220-226`) calls `refresh()` then sleeps `PollSchedule.delay(missesInARow:)` (`PollSchedule.swift:8-15`: 30 s, then 60, 120, 300 s while a Mac can't be reached). `refresh()` never runs two at once and runs one more after an ask that came during one (`:98-109`). `refreshOnce` (`:111-160`) loads the list, gathers, gives a first miss a second look 5 s later (`:135-138`), saves, takes `keep` (`:151`), then builds the menu with `MenuModel.build(gathered, waitingForDeskServer:tabs:now:)` (`:158`). `checksDone` counts ended rounds (`:112`). `MenuRefresher.standard()` (`:293-307`) is the only real one; samples and tests build their own with `MenuRefresher(load:gather:save:)`. The app's sample path sleeps `SampleMenu.lookEvery` (1 s) between rounds (`Sources/MacMoshApp/MacMoshApp.swift:57`).
- **The check and the report.** `StatusChecker.check` (`Sources/MacMoshKit/Status/StatusChecker.swift:54-103`) returns at once with no ssh when `KeyManager(paths:runner:).identityState(for:)` (`Sources/MacMoshKit/SSH/KeyManager.swift:27`) is not `.usable`; it stops at the first address where ssh got through (`:64-77`), parses a report only from an `.ok(text)` answer (`:79-85`) and sets `answeredAt` to that address (`:99`). `HostStatus.parse` (`Sources/MacMoshKit/Host/HostStatus.swift:137-162`) throws `.unsupportedProtocol` before it reads the version (`:154`) and `.truncated` without an `end` line (`:156`); so today an older-format report gives no version at all, and `StatusChecker` keeps no text. `scriptVersion` is the header's third field (`:109`, `:162`). The script prints that header with `printf 'macmosh-host\t%s\t%s\n' "$MACMOSH_PROTOCOL" "$MACMOSH_HOST_VERSION"` (`host/macmosh-host:2477`); `MACMOSH_HOST_VERSION=0.14.1`, `MACMOSH_PROTOCOL=1` (`:7-8`). `StateResolver` gives `.notSetUp(.hostScriptMissing)` for a remote exit 126 or 127 (`Sources/MacMoshKit/Status/StateResolver.swift:40-42`), `.hostScriptOutdated` for another protocol (`:45-47`), `.unreadableReport` for a cut-off report (`:50-51`).
- **The app's own script.** `HostScript.version` reads `MACMOSH_HOST_VERSION=` from the embedded text (`Sources/MacMoshKit/Host/HostScript.swift:10-16`).
- **The checklist's copy.** `HostInstaller` (`Sources/MacMoshKit/Host/HostInstaller.swift`): `decide(installed:builtIn:)` (`:39-50`: empty or nil is `.install`, older `.replace`, same `.keep`, newer `.tooNew`, a part that doesn't start with digits counts as 0); `copyCommand` (`:22`, a fixed `macmosh-host.new`), `agentCommand` (`:24`), `timeLimit` 30 s (`:26`); `install(on:address:)` (`:70-82`) checks the key, then makes the copy and the agent's call as two batch ssh calls through `SSHInvocation.argv(…, batch: true, tty: false, remote: [command])` (`:84-87`; `SSHInvocation.swift:48-52`, batch options `BatchMode=yes`, `ConnectTimeout=5` at `:41`). Its only caller is the checklist's automatic fix (`Sources/MacMoshKit/Setup/Checklist.swift:240-249`), for a missing script as well as an older one. The checklist accepts a version only when it is digits and dots (`Checklist.swift:209`). `HostInstallerTests.swift:19-26` pins today's copy string.
- **The script's uninstall** removes only `macmosh-host`, `macmosh-host.new` and its other named files, then keeps `~/.macmosh` "because it holds files MacMosh didn't put there" when anything else is left (`host/macmosh-host:2115-2121`). See open point 6.
- **The menu's line.** `MenuMark.attention` is the yellow triangle (`Sources/MacMoshKit/Menu/MenuMark.swift:6-13`). `MenuModel.macLine(name:block:state:)` (`MenuMark.swift:60-67`): a plainly Ready Mac's line is its name alone with no mark; Ready with sign-ins off is `<name> · Sign-ins off` with the triangle; any other checked state is `<name> · <pill word>`; VoiceOver hears `<name>, <words>, needs attention` (`attentionWords`, `:54`, internal). `MenuModel.build` (`MenuModel.swift:133-162`) calls `entry(for:state:workhorse:)` (`:198-212`), which gives a Ready Mac its submenu and desks. The order and the menu-bar picture come from states alone (`menuOrder` `:170-177`, `symbol(forAll:)` `:184-186`).
- **The Mac's page.** `WorkhorsePage.init` (`Sources/MacMoshKit/Board/WindowPage.swift:130-188`) splits the board's buttons: on a Ready page `underHint` is empty and Run the checklist… is in `foot` with the rarer buttons (`:158-162`); on any other page the checklist alone is the foot (`:163-168`). The checklist is `ButtonRules.checklist(id)`, `Run the checklist…`, `.tab(["prepare", id, "--pause"])` (`Sources/MacMoshKit/Board/ButtonRules.swift:151-152`). A Ready page's hint is nil with sign-ins on and `Tools that keep logins in the keychain look signed out here.` with them off (`Sources/MacMoshKit/Format/StatusFormat.swift:62-63`). `WorkhorseHeader` draws the headline row, then the hint in primary ink on the ground, the summary and the result slot (`Sources/MacMoshApp/Window/WorkhorseHeader.swift:13-48`). `BoardModel.build` (`Sources/MacMoshKit/Board/BoardModel.swift:22-76`) makes each `BoardWorkhorse` (`Board.swift:17-86`; `scriptVersion` from the last report, `:53`). `BoardOnScreen` rebuilds the board from the refresher's published values (`BoardOnScreen.swift:91-122`).
- **Settings > About.** `AboutSection` (`Sources/MacMoshKit/Board/AboutSection.swift:5-21`) holds `SettingsWords.version(_:)`, `Version <n>` (`SettingsPage.swift:188`). It is drawn by `AboutPanel` (`Sources/MacMoshApp/Window/AboutPanel.swift:25-110`): the version row (`:74-102`), the update rows' lines (`:46-48`), the checkbox (`:49-55`), the licence; its rows come from `UpdateRows.build` (`Sources/MacMoshKit/Board/UpdateRows.swift`). `SettingsPageView` places it last (`SettingsPageView.swift:75-79`) and `MainWindow` makes the page (`MainWindow.swift:68-69`); identifiers are in `SettingsMarks` (`SettingsPageView.swift:438-471`). The menu's triangle is drawn by `MenuMarkImage.image(for:)` (`Sources/MacMoshApp/MenuMarkImage.swift:17-38`).
- **Samples.** `MACMOSH_SAMPLE_MENU` (`SampleMenu.swift:42`) names a `SampleMenu` or a `SampleWindow`, read by `SampleRun.named` (`Sources/MacMoshKit/Board/SampleWindow.swift:195-225`); a window sample's checks are `SampleWindow.gathered(check:)` (`:76-109`) or its own refresher (`:149-154`); `SampleSettings.attic` and `.spare` (user alex) are at `SampleSettings.swift:14-18`; `SampleForms.result(_:desks:)` with `SampleDesks(version:)` makes a Ready report of any script version (`SampleForms.swift:63`, `:100`). All of it is `#if DEBUG`.
- **The drives.** `scripts/ci/drive-window.sh` runs one function per sample in its run list (`:3131-3148`, `updates_elsewhere_sample` last); its helpers `start_app`, `open_window`, `click_id`, `wait_id`, `expect_value`, `val`, `into_view`, `open_menu`, `max find top`, `close_menu`, `snap`, `snap_screen`, `wait_log`, `expect_log`, `applog`, `result`, `stop_app`; `updates_sample` (`:2908`) pictures the menu with `snap_screen`. The workflow runs it in light (`.github/workflows/menu-pictures.yml:124`) and in dark (`:189`), so a menu line it pictures is pictured in both; `drive-menu.sh` and its `MENU_SAMPLES` (`:197`) need no change.
- **Test doubles.** `FakeRunner` (`Tests/MacMoshKitTests/Support/FakeRunner.swift`, records `argv`, `stdin`, `timeout`); `sshRunner`, `sshTarget`, `sshRemote`, `CheckResult.sample` (`Support/StatusSamples.swift:5-41`); `SleepingRunner` (`Support/MenuSamples.swift:6-14`); `Paths.test` and `temporaryPaths()` with a stand-in key at mode 0600 (`Support/Samples.swift:15-32`); `Workhorse.sample()` (user `alex`, main address `workhorse`).
- **The words outside the app.** README's `## First use` is at `README.md:83`; `UpdateRowsTests.swift:41-45` shows how a README sentence is pinned. `docs/first-run.md` speaks of the script only where `macmosh remove` takes it off (`:54`), which stays true. `git grep` finds one living statement that only the checklist compares versions: `docs/superpowers/specs/2026-11-23-main-window-design.md:178` (and decision 6 at `:677`, which it points to). The plans that say so (`2026-11-30-desk-from-repository.md:755`) are records and stay as they are.

## Rulings

Where the design is silent or wrong against the code, the smallest decision that keeps its intent.

1. **The version read from the first line (rule 2)** is the header's third field whatever the protocol number and whether an `end` line follows, accepted only when it is one or more ASCII digits and dots (as the checklist accepts, `Checklist.swift:209`). A hand-edited `dev` gets nothing sent. `CheckResult` carries it as `reportedScriptVersion`, which defaults to a report's own `scriptVersion`, so every result built with a report has it.
2. **The automatic copy's command** is the one in Global Constraints: `ln -f` gives the old file a second name before anything is written, so `macmosh-host` itself is never touched until the last step, a rename in the same folder (`man 2 rename`). It has no `mkdir -p`: a copy is only sent to a Mac that reported a script, and `ln` fails, sending nothing further, if the script has gone.
3. **The checklist's copy keeps today's command with only the unique temporary name**, not the `.previous` step: the checklist also installs on a Mac with no script, where `ln` would fail (keeping to today's constructs, `&&`, `>` and `~`, leaves no way to skip it), and rule 8 keeps the checklist as it is. The unique name is needed there too, because the checklist and the automatic copy are the two writers most likely to meet (Review Focus 3).
4. **The temporary name's token** is 16 lower-case hexadecimal characters from `UInt64.random(in: .min ... .max)`, injected in tests.
5. **Copies run in their own task**, never inside a round, so a copy that runs out of time holds up neither the menu nor a window action waiting on `checksDone`. One copy at a time per Mac. Its outcome is shown from the next round, when the menu and the window change together.
6. **"A later check" (rule 4)** is a round that started after the copy ended, counted by round numbers, not clocks.
7. **Rule 7 against rule 5.** After a good copy, a later check that reads the *same* older version the copy replaced is a failure (rule 5). One that reads a *different* older version is another app's copy that landed last (rule 7): it is sent again at once and nothing is shown. Without this, the newer app would show the failure line and wait 10 minutes, which contradicts rule 7's "The newer app's next check replaces it again".
8. **A failure stays shown through its retry**, so the line does not blink every 10 minutes; it goes only when a check reads the app's version or a newer one, or the Mac leaves the list. A retry is due 600 s after the failure, or at once when the clock was set back.
9. **The menu** says `Needs an update` only on a plainly Ready Mac's line, which today is its name alone; Ready with sign-ins off keeps `Sign-ins off`, and any other state keeps its own words. The menu's order and the menu-bar picture do not change ("Two places change"). Open point 1.
10. **The page** shows the line under the name and Run the checklist… under it only while the Mac is Ready (the design: "The Mac stays Ready"); the button moves there from the foot, so it is on the page once with one identifier. The line is in the hint's ink. Open point 2.
11. **About** lists, in the saved order, each Mac whose script version a check has read since the app started, after the update rows' lines and before the checkbox; the triangle is the menu's own drawing. Open point 3.
12. **Log lines** live in their own `ScriptUpdateLog`, in the new file, so this pull request does not edit `MenuLog.swift`, which #241 changes.
13. **Only `MenuRefresher.standard()` makes real copies.** The refresher's `copyScript` defaults to none, so every existing sample and test sends nothing; the window's own checks before an action (`DeskFlow`) and the `macmosh` command never start a copy.

## Open points for the coordinator

Each is something a person sees that the sketches do not settle, or a fault outside this plan. The plan builds the first choice unless the owner says otherwise at Gate B.

1. **Menu, Ready with sign-ins off and a failed update:** keep `<name> · Sign-ins off` (planned) or show `<name> · Needs an update`; and keep the menu's order and the M's picture unchanged (planned).
2. **Page:** Run the checklist… moves from the foot to right under the line (planned), rather than showing twice; the line in the hint's ink, not red; shown only while the Mac is Ready.
3. **About:** a Mac with no version read since the app started has no line (planned); the script lines come after the update rows' lines and before the checkbox (planned); the ⚠ is the menu's yellow triangle, which VoiceOver reads as `needs attention`.
4. **README:** the sentence as its own paragraph directly under `## First use` (planned). The landing page's matching steps (`marketing/index.html:464`) are not changed; the design names only the README.
5. **`.previous` and the copy's leftovers on removal:** `macmosh remove` runs the script's uninstall, which does not remove `macmosh-host.previous` or a `macmosh-host.new-<16 hex>`, so after this change it leaves `~/.macmosh` behind and says it "holds files MacMosh didn't put there" (`host/macmosh-host:2115-2121`). The fix is in the script, which the design keeps out of scope; recommended as its own issue, whose new script version this feature then delivers by itself.
6. **A remote Mac that keeps failing** (a full disk) gains one partly written `macmosh-host.new-<16 hex>` at each try, every 10 minutes while the app runs. Reusing one name per app run and Mac would stop that but departs from rule 7's "unique to each call"; planned as the design says.

---

### Task 1: The script's version from the report's first line (rule 2)

**Files:** Modify `Sources/MacMoshKit/Host/HostStatus.swift` (beside `parse`, `:137`), `Sources/MacMoshKit/Status/StatusChecker.swift` (`CheckResult` `:4-27`, `check` `:79-103`). Test: `HostStatusTests.swift`, `StatusCheckerTests.swift`; `Support/StatusSamples.swift` (`CheckResult.sample` gains `reportedScriptVersion: String? = nil`, passed on).

**Interfaces.** Produces:
```swift
extension HostStatus {
    /// The version on the report's header line, found as `parse` finds the header (the first line whose first field is
    /// `macmosh-host` and whose second is a whole number), whatever the protocol and whether or not an `end` line
    /// follows (design rule 2). nil without a header, or when the third field is not one or more ASCII digits and dots.
    public static func headerVersion(_ text: String) -> String?
}
public struct CheckResult {
    /// The script's version as the report's first line gave it, also when the rest could not be read; nil without a
    /// header. Given nil, it is `status?.scriptVersion` when that is digits and dots.
    public var reportedScriptVersion: String?
    public init(workhorse:state:status:probes:answeredAt:homeReachable:checkedAt:, reportedScriptVersion: String? = nil)
}
```
`check` sets it with `HostStatus.headerVersion(text)` from the `.ok(text)` of the address it stopped at, whether or not `parse` worked.

- [ ] **Step 1: Write the failing tests.**
```swift
// HostStatusTests
@Test func theHeaderGivesTheVersionWhateverFollows() {
    #expect(HostStatus.headerVersion("macmosh-host\t1\t0.13.1\nos\t26.1\tarm64\nend\n") == "0.13.1")
    #expect(HostStatus.headerVersion("Welcome\nmacmosh-host\t2\t0.13.1\nnew-record\tx\n") == "0.13.1")
    #expect(HostStatus.headerVersion("macmosh-host\t1\t0.13.1\r\nos\t26.1\r\n") == "0.13.1")
}
@Test(arguments: ["", "not a report\n", "macmosh-host\tx\t0.13.1\n", "macmosh-host\t1\n", "macmosh-host\t1\t\n",
                  "macmosh-host\t1\tdev\n", "macmosh-host\t1\t0.13.1-beta\n", "macmosh-host\t1\t 0.13.1\n"])
func noPlainVersionIsNil(_ text: String) { #expect(HostStatus.headerVersion(text) == nil) }
// StatusCheckerTests
@Test func anOtherProtocolsReportStillGivesItsVersion() async {
    let r = await checker(sshRunner(["alex@workhorse": FakeRunner.ok("macmosh-host\t2\t0.13.1\nend\n")])).check(.sample())
    #expect(r.status == nil && r.state == .notSetUp(.hostScriptOutdated))
    #expect(r.reportedScriptVersion == "0.13.1" && r.answeredAt == "workhorse")
}
@Test func aCutOffReportStillGivesItsVersion()     // "macmosh-host\t1\t0.13.1\nos\t26.1\tarm64\n" → .unreadableReport, "0.13.1"
@Test func aFullReportGivesItsStatusVersion()      // fixture status/full.txt → reportedScriptVersion == status?.scriptVersion, not nil
@Test func noAnswerOrNoScriptGivesNoVersion()      // sshTimedOut → nil; failed(127) → .hostScriptMissing, nil
@Test func aResultBuiltWithAReportCarriesItsVersion() // status.scriptVersion "0.12.0" → "0.12.0"; "dev" → nil; no status → nil
```
- [ ] **Step 2: Run** `swift test --filter "HostStatusTests|StatusCheckerTests"` · Expected: FAIL (no `headerVersion`, no `reportedScriptVersion`).
- [ ] **Step 3: Implement.** `headerVersion` splits as `parse` does (`\r\n` to `\n`, then tabs).
- [ ] **Step 4: Run** `swift test --filter "HostStatusTests|StatusCheckerTests|StateResolverTests|ChecklistTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Host/HostStatus.swift Sources/MacMoshKit/Status/StatusChecker.swift Tests/MacMoshKitTests/HostStatusTests.swift Tests/MacMoshKitTests/StatusCheckerTests.swift Tests/MacMoshKitTests/Support/StatusSamples.swift && git commit -m "Script update: the check keeps the version on the report's first line (issue #253)"`

### Task 2: The two copy commands and the automatic copy

**Files:** Modify `Sources/MacMoshKit/Host/HostInstaller.swift`. Test: `HostInstallerTests.swift` (the exact string at `:24` changes).

**Interfaces.** Produces:
```swift
/// How one automatic copy ended (design rule 5).
public enum ScriptCopyOutcome: Sendable, Equatable { case ok, failed(exitCode: Int32), timedOut, noKey }
public struct HostInstaller {
    public init(runner: CommandRunner, paths: Paths, token: @escaping @Sendable () -> String = HostInstaller.newToken)
    /// 16 lower-case hexadecimal characters from `UInt64.random(in: .min ... .max)`, zero-padded.
    public static func newToken() -> String
    /// The checklist's first call: today's command, with the temporary name unique to the call (design rule 7).
    static func copyCommand(token: String) -> String
    /// The automatic update's only call (design rules 3 and 7): the exact string of Global Constraints.
    static func updateCommand(token: String) -> String
    /// Key first (`.noKey`, no ssh), then one batch ssh call to `address` with `updateCommand(token: token())` and
    /// `HostScript.source` on standard input, `timeLimit`: `.timedOut`, `.failed(exitCode:)` on a non-zero exit, else `.ok`.
    /// Never the agent's call.
    public func replaceScript(on w: Workhorse, address: String) async -> ScriptCopyOutcome
}
```
`install(on:address:)` keeps its signature and its two calls; its first uses `copyCommand(token: token())`. The comment on `updateCommand` says why each step is safe, citing `man 1 ln`, `man 1 mv`, `man 2 rename` and the `&&` lines of `man zshmisc` and `man bash` (Global Constraints), and that `~` after `>` is expanded by the remote shell as today's command relies on (no page read here states it for every shell).

- [ ] **Step 1: Write the failing tests.** `let t = "0123456789abcdef"`, `HostInstaller(runner: runner, paths: .test, token: { t })`.
```swift
@Test func theAutomaticCopyIsOneCallThatKeepsTheOldScript() async {
    let runner = FakeRunner { _ in FakeRunner.ok() }
    #expect(await HostInstaller(runner: runner, paths: .test, token: { t }).replaceScript(on: .sample(), address: "192.168.1.20") == .ok)
    #expect(runner.calls.count == 1)
    #expect(runner.calls[0].argv.last == "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-0123456789abcdef && chmod 755 ~/.macmosh/macmosh-host.new-0123456789abcdef && mv ~/.macmosh/macmosh-host.new-0123456789abcdef ~/.macmosh/macmosh-host")
    #expect(runner.calls[0].stdin == Data(HostScript.source.utf8))
    #expect(sshTarget(runner.calls[0].argv) == "alex@192.168.1.20" && runner.calls[0].argv.contains("BatchMode=yes"))
    #expect(runner.calls[0].timeout == .seconds(30))
    #expect(!runner.calls[0].argv.contains { ["install-agent", "launchctl", "sudo", "tmux", "kill"].contains(where: $0.contains) })
}
@Test func theChecklistsCopyUsesAUniqueNameToo() async throws {
    // install(on:address:) with the token: calls[0].argv.last == "mkdir -p ~/.macmosh && cat > ~/.macmosh/macmosh-host.new-0123456789abcdef
    //   && chmod 755 ~/.macmosh/macmosh-host.new-0123456789abcdef && mv ~/.macmosh/macmosh-host.new-0123456789abcdef ~/.macmosh/macmosh-host"
    //   (one line, joined by single spaces); calls[1].argv.last == "~/.macmosh/macmosh-host install-agent"
}
@Test func eachCallHasItsOwnTemporaryName() async {
    // default token, two replaceScript calls: the two argv.last differ, and each holds exactly one name matching
    // "macmosh-host.new-" followed by 16 characters of 0-9a-f (three times in the command, the same name each time)
}
@Test func aFailedOrSlowCopyIsAFailure() async   // failed(1, stderr: "ln: …") → .failed(exitCode: 1); timedOut → .timedOut
@Test func noSSHWithoutAUsableKeyForTheCopy() async throws // key at 0644 in temporaryPaths() → .noKey, runner.calls.isEmpty
```
Change `installPipesTheScriptThenLoadsTheAgent` to build with `token: { t }` and expect the new checklist string.
- [ ] **Step 2: Run** `swift test --filter HostInstallerTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "HostInstallerTests|ChecklistTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Host/HostInstaller.swift Tests/MacMoshKitTests/HostInstallerTests.swift && git commit -m "Script update: one copy call that keeps the old script, and a temporary name per call (issue #253)"`

### Task 3: Which Macs get a copy, and when it counts (rules 1 and 4 to 7)

**Files:** Create `Sources/MacMoshKit/Menu/ScriptUpdates.swift`. Test: `ScriptUpdatesTests.swift` (suite `ScriptUpdatesTests`).

**Interfaces.** Consumes `CheckResult.reportedScriptVersion` (Task 1), `ScriptCopyOutcome` (Task 2), `HostInstaller.decide`. Produces:
```swift
public struct ScriptsSeen: Sendable, Equatable {
    /// By workhorse id, the script version the last check that read one found, in this run of the app.
    public var versions: [String: String]
    /// The ids whose update failed (rule 5), shown until a check reads the app's version or a newer one.
    public var failed: Set<String>
    public init(versions: [String: String] = [:], failed: Set<String> = [])
}
struct ScriptCopyOrder: Sendable, Equatable { var workhorse: Workhorse; var address: String; var from: String }
/// In memory, per remote Mac, like `DeskServerWait`. Pure: rounds and times are passed in.
struct ScriptUpdates: Sendable, Equatable {
    static let retryAfter: TimeInterval = 600
    private(set) var seen: ScriptsSeen
    init()
    /// One round's results. `round` numbers the refresher's rounds from 1; `copies` false keeps versions only.
    mutating func take(_ results: [CheckResult], round: Int, onList: Set<String>, appVersion: String,
                       copies: Bool, now: Date) -> (orders: [ScriptCopyOrder], lines: [String])
    /// A copy ended; `nextRound` is the number the next round to start will have.
    mutating func copyEnded(id: String, outcome: ScriptCopyOutcome, nextRound: Int, now: Date) -> [String]
}
enum ScriptUpdateLog {
    static func copying(from: String, to: String) -> String  // "script update: copy 0.13.1 to 0.14.1"
    static func ended(_ o: ScriptCopyOutcome) -> String      // "script update: copy ok" / "… copy failed (exit 1)" / "… copy failed (timed out)" / "… copy failed (no key)"
    static func done(_ read: String) -> String               // "script update: 0.14.1 read, done"
    static func stillOld(_ read: String) -> String           // "script update: 0.13.1 read after the copy, failed"
}
```
**Rules of `take`**, per result whose id is in `onList` (ids not on it are forgotten), with `v` its `reportedScriptVersion`: no `v`, nothing changes. Else `versions[id] = v`; with `copies` false, nothing more. `decide(installed: v, builtIn: appVersion)`: `.keep`/`.tooNew` removes the id from `failed` and ends any update (line `done(v)` when one was under way or failed). `.replace` by the id's phase: none → an order to `answeredAt` (none without `answeredAt`), phase copying, line `copying`; copying → nothing; sent in round `k` → nothing while `round < k`, else `v` equal to the version it replaced → `failed` gains the id, waiting since `now`, line `stillOld(v)`, else (another app's older copy, Ruling 7) a new order at once; waiting since `at` → a new order when `now - at >= retryAfter` or `now < at` (Ruling 8). **`copyEnded`** on a copying id: `.ok` → sent in `nextRound`; any other → `failed` gains the id, waiting since `now`; line `ended(outcome)` either way.

- [ ] **Step 1: Write the failing tests.** `app = "0.14.1"`; `r(_ id:, _ v: String?, at: String? = "192.168.1.20", state: = .ready(signIns: true))` builds `CheckResult.sample` with `reportedScriptVersion: v`, `answeredAt: at`; `t0 = Date(timeIntervalSince1970: 1_800_000_000)`.
```swift
@Test func anOlderScriptIsOrderedOnceToTheAddressThatAnswered() {
    var u = ScriptUpdates()
    let first = u.take([r("attic", "0.13.1")], round: 1, onList: ["attic"], appVersion: app, copies: true, now: t0)
    #expect(first.orders.map(\.address) == ["192.168.1.20"] && first.orders[0].from == "0.13.1")
    #expect(first.lines == ["script update: copy 0.13.1 to 0.14.1"])
    #expect(u.take([r("attic", "0.13.1")], round: 2, onList: ["attic"], appVersion: app, copies: true, now: t0).orders.isEmpty)
}
@Test func nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer() {
    // over rounds 1…5: r("a", nil, state: .cantReach(.nothingAnswers)); r("b", nil, state: .notSetUp(.hostScriptMissing));
    // r("c", "0.14.1"); r("d", "0.15.0"); r("e", "0.13.1", at: nil) → no orders, no lines, failed empty;
    // versions == ["c": "0.14.1", "d": "0.15.0", "e": "0.13.1"]
}
@Test func anOlderReportFormatCountsToo()          // r("a", "0.13.1", state: .notSetUp(.hostScriptOutdated)) → one order
@Test func doneOnlyWhenALaterRoundReadsTheAppsVersion() {
    // round 1 order; copyEnded(.ok, nextRound: 2) → ["script update: copy ok"]; take round 1 again reading "0.13.1"
    // → nothing, failed empty; round 2 reading "0.14.1" → lines ["script update: 0.14.1 read, done"], failed empty;
    // round 3 reading "0.14.1" → no lines
}
@Test func aCopyThatTookButStillReadsTheOldVersionFails() // ok, then round 2 reads "0.13.1" → failed ["a"], ["script update: 0.13.1 read after the copy, failed"]
@Test func aFailedCopyIsShownAndRetriedAfterTenMinutes() {
    // copyEnded(.timedOut) at t0 → failed ["a"], ["script update: copy failed (timed out)"]; round at t0+599 → no order;
    // at t0+600 → one order and failed still ["a"]; that copy .ok, next round reads "0.14.1" → failed empty;
    // a fresh failure at t0, then a round at t0-60 (clock set back) → one order
}
@Test func aNewerScriptClearsTheFailure()          // failed, then a round reads "0.15.0" → failed empty, no order, ever after
@Test func anotherOlderVersionAfterTheCopyIsSentAgainAtOnce() // replaced "0.13.1", ok; round 2 reads "0.14.0" → one order from "0.14.0", failed empty
@Test func aMacOffTheListIsForgotten()             // failed ["a"]; round with onList [] → seen == ScriptsSeen()
@Test func withoutCopiesOnlyVersionsAreKept()      // copies false: r("a", "0.13.1") → no orders, versions ["a": "0.13.1"]
@Test func theLogLinesHoldVersionsOnly()           // the four functions' exact strings above, ended for each outcome
```
- [ ] **Step 2: Run** `swift test --filter ScriptUpdatesTests` · Expected: FAIL.
- [ ] **Step 3: Implement.** The phases (copying from, sent from in round, waiting since) are private; `seen.failed` is kept apart from them (Ruling 8).
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Menu/ScriptUpdates.swift Tests/MacMoshKitTests/ScriptUpdatesTests.swift && git commit -m "Script update: which Macs get a copy, when it counts, and the retry (issue #253)"`

### Task 4: The words, and the menu's line

**Files:** Create `Sources/MacMoshKit/Board/ScriptLines.swift` (the words; Task 6 adds `ScriptLine`). Modify `Sources/MacMoshKit/Menu/MenuMark.swift` (`macLine`, `attentionWords`), `Sources/MacMoshKit/Menu/MenuModel.swift` (`build`, `entry`). Test: `ScriptLinesTests.swift` (new suite), `MenuMarkTests.swift`, `MenuModelTests.swift`.

**Interfaces.** Produces:
```swift
public enum ScriptUpdateWords {
    public static let needsUpdate = "Needs an update"
    public static func couldntUpdate(_ name: String) -> String              // "Couldn't update MacMosh's script on Attic."
    public static func aboutLine(_ name: String, version: String) -> String  // "Attic: script 0.14.1"
    public static let readme = "MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date."
}
// MenuModel
public static func build(_ gathered: [Gathered], waitingForDeskServer: Set<String> = [], tabs: TabsOnThisMac = TabsOnThisMac(),
                         updateFailed: Set<String> = [], now: Date = Date(), timeZone: TimeZone = .current) -> MenuLines
static func macLine(name: String, block: WorkhorseBlock, state: WorkhorseState?, needsUpdate: Bool = false)
    -> (title: String, mark: MenuMark?, spoken: String)
public static let attentionWords = "needs attention"   // split out of the shared declaration and made public, for Task 7
```
`macLine`: when `needsUpdate` and the Mac is plainly Ready (`block.kind == .ready && state == .ready(signIns: true)`), `("<name> · Needs an update", .attention, "<name>, Needs an update, needs attention")`; every other case as today (Ruling 9). `entry` passes `updateFailed.contains(workhorse.id)`; the Ready line keeps its submenu and desks; `menuOrder` and `symbol(forAll:)` do not read it.

- [ ] **Step 1: Write the failing tests.**
```swift
// ScriptLinesTests
@Test func everyWordIsTheDesigns() {
    #expect(ScriptUpdateWords.needsUpdate == "Needs an update")
    #expect(ScriptUpdateWords.couldntUpdate("Attic") == "Couldn't update MacMosh's script on Attic.")
    #expect(ScriptUpdateWords.aboutLine("Spare", version: "0.13.1") == "Spare: script 0.13.1")
    #expect(ScriptUpdateWords.readme == "MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date.")
    #expect(![ScriptUpdateWords.couldntUpdate("Attic"), ScriptUpdateWords.readme].contains { $0.contains("\u{2019}") || $0.lowercased().contains("workhorse") })
}
// MenuModelTests
@Test func aReadyMacWhoseUpdateFailedSaysNeedsAnUpdate() throws {
    let gathered: [Gathered] = [.checked(.sampleReady(id: "attic", name: "Attic"))]
    let m = MenuModel.build(gathered, updateFailed: ["attic"])
    let line = try #require(m.entries.first { $0.id.hasPrefix("wh:") })
    #expect(macLines(m) == ["Attic · Needs an update"] && line.mark == .attention)
    #expect(line.spoken == "Attic, Needs an update, needs attention")
    let before = MenuModel.build(gathered)   // still Ready: the same menu-bar picture, the same submenu and desks
    #expect(m.symbol == before.symbol && line.submenu == before.entries.first { $0.id.hasPrefix("wh:") }?.submenu)
    #expect(line.children == before.entries.first { $0.id.hasPrefix("wh:") }?.children)
}
@Test func otherLinesKeepTheirWords()   // sign-ins off + failed → "Attic · Sign-ins off"; .locked + failed → its
                                        // own words; a failed id not in gathered changes nothing
@Test func theOrderDoesNotChange()      // Ready "attic" (failed) and Ready "den": menuOrder and macLines order as without it
```
`MenuStoredCopyTests` and `MenuMarkTests` stay unchanged (the default is empty).
- [ ] **Step 2: Run** `swift test --filter "ScriptLinesTests|MenuModelTests|MenuMarkTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ScriptLinesTests|MenuModelTests|MenuMarkTests|MenuStoredCopyTests|SampleMenuTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/ScriptLines.swift Sources/MacMoshKit/Menu/MenuMark.swift Sources/MacMoshKit/Menu/MenuModel.swift Tests/MacMoshKitTests/ScriptLinesTests.swift Tests/MacMoshKitTests/MenuModelTests.swift && git commit -m "Script update: the design's words and the menu's Needs an update line (issue #253)"`

### Task 5: The refresher sends the copies

**Files:** Modify `Sources/MacMoshKit/Menu/MenuRefresher.swift`. Test: `MenuRefresherTests.swift`.

**Interfaces.** Consumes Tasks 2 to 4. Produces:
```swift
// MenuRefresher
@Published public private(set) var scripts: ScriptsSeen
public init(load:gather:save:log:pause:tabRecords:now:tabTerminal:,
            copyScript: (@Sendable (Workhorse, String) async -> ScriptCopyOutcome)? = nil,
            appScriptVersion: String = HostScript.version)
/// Waits for every copy started so far (tests).
func copiesEnded() async
```
In `refreshOnce`: after the list loads, the round number goes up by one; after `keep` (`:151`), `take(…, round:, onList:, appVersion: appScriptVersion, copies: copyScript != nil, now:)`, its lines to `log`, `scripts` set when it changed, the menu built with `updateFailed: scripts.failed`, then each order started in a `Task` of its own (kept by id), whose end calls `copyEnded(…, nextRound: round + 1, now: now())` on the main actor, logs its lines and sets `scripts` (Rulings 5 and 6). `standard()` passes `copyScript: { w, address in await installer.replaceScript(on: w, address: address) }` with `installer = HostInstaller(runner: runner, paths: paths)`.

- [ ] **Step 1: Write the failing tests.** `older(id:)` gathers `CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "attic", name: "Attic"), status: .sampleWithDesk, answeredAt: "192.168.1.20", reportedScriptVersion: "0.13.1")`; `appScriptVersion: "0.14.1"`; a `Copies` box behind a lock records `(id, address)` and answers queued outcomes.
```swift
@Test func anOlderScriptGetsOneCopyToTheAddressThatAnswered() async {
    // refresh, copiesEnded, refresh: copies == [("attic", "192.168.1.20")]; log contains "script update: copy 0.13.1 to 0.14.1"
}
@Test func nothingIsSentToACurrentOrSilentMac() async   // reported "0.14.1", "0.15.0", and .cantReach with nil: three refreshes → no copy
@Test func aFailedCopyShowsInTheMenuAtTheNextCheck() async {
    // copy answers .failed(exitCode: 1): after refresh, copiesEnded, refresh → scripts.failed == ["attic"],
    // macLines(menu) == ["Attic · Needs an update"]; log contains "script update: copy failed (exit 1)"
}
@Test func theCopyNeverHoldsUpTheMenu() async {
    // a copy gated shut: refresh() returns and checksDone == 1 while the copy waits; a second refresh starts no second copy;
    // open the gate, copiesEnded → one copy in all
}
@Test func theAutomaticUpdateIsOneCopyAndNeverTheAgent() async {
    // the real HostInstaller(runner: FakeRunner ok, paths: .test) as copyScript; refresh, copiesEnded, then three refreshes
    // reading "0.14.1": runner.calls.count == 1; sshTarget == "alex@192.168.1.20"; argv.last hasPrefix
    // "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-";
    // no argument of any call contains "install-agent", "sudo" or "launchctl"; scripts.failed empty
}
@Test func withNoCopierNothingIsSentOrShown() async     // default init: versions ["attic": "0.13.1"], failed empty, menu as before
```
- [ ] **Step 2: Run** `swift test --filter MenuRefresherTests` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MenuRefresherTests|ScriptUpdatesTests|MenuOnScreenTests|BoardOnScreenTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Menu/MenuRefresher.swift Tests/MacMoshKitTests/MenuRefresherTests.swift && git commit -m "Script update: the regular check sends the copy by itself (issue #253)"`

### Task 6: The board, the Mac's page and the About lines

**Files:** Modify `Sources/MacMoshKit/Board/Board.swift`, `BoardModel.swift`, `BoardOnScreen.swift`, `WindowPage.swift`, `ScriptLines.swift`. Test: `WindowPageTests.swift`, `BoardModelTests.swift`, `BoardOnScreenTests.swift`, `ScriptLinesTests.swift`.

**Interfaces.** Consumes `ScriptsSeen`, `ScriptUpdateWords`. Produces:
```swift
// BoardWorkhorse: two init parameters, defaulted
public var updateFailed: Bool            // = false
public var lastScriptVersion: String?    // = nil; ScriptsSeen.versions[id]
// BoardModel
public static func build(latest:lastReady:checking:order:waitingForDeskServer:tabs:ended:results:resultKinds:,
                         scripts: ScriptsSeen = ScriptsSeen(), now: Date, timeZone: TimeZone) -> Board
// WorkhorsePage
public var updateLine: String?           // ScriptUpdateWords.couldntUpdate(name), when updateFailed and the state is .ready
public var updateButton: BoardButton?    // the checklist button, taken out of `foot` while updateLine is set (Ruling 10)
// ScriptLines.swift
public struct ScriptLine: Sendable, Equatable, Identifiable {
    public var id: String
    public var words: String             // ScriptUpdateWords.aboutLine(name, version:)
    public var needsUpdate: Bool         // updateFailed
    /// One per workhorse on the board, in its order, that has a lastScriptVersion (Ruling 11).
    public static func list(_ board: Board) -> [ScriptLine]
}
```
`BoardOnScreen` follows `refresher.$scripts` with a sink of its own, as it follows `$ended` (`BoardOnScreen.swift:116-122`), keeps it in `Inputs`, and passes it to both `build` calls.

- [ ] **Step 1: Write the failing tests.**
```swift
// WindowPageTests
@Test func aReadyMacWhoseUpdateFailedSaysSoUnderItsName() {
    // board from Ready "attic" ("Attic") with scripts.failed ["attic"]: page.updateLine == "Couldn't update MacMosh's script on Attic.";
    // page.updateButton?.title == "Run the checklist…" and its action .menu(.tab(["prepare", "attic", "--pause"]));
    // no button titled "Run the checklist…" in page.foot; page.headline == "Attic · Ready"; page.pill.word == "Ready"
}
@Test func aMacThatIsNotReadyKeepsItsPage()      // .locked + failed: updateLine nil, updateButton nil, foot ends with the checklist
@Test func withoutAFailureThePageIsAsBefore()    // Ready, no failure: updateLine nil; foot as today
// ScriptLinesTests
@Test func aboutHasOneLinePerMacWithAKnownVersion() {
    // order [Attic, Spare, Den]; versions ["attic": "0.14.1", "spare": "0.13.1"]; failed ["spare"] →
    // [ScriptLine(id: "attic", words: "Attic: script 0.14.1", needsUpdate: false),
    //  ScriptLine(id: "spare", words: "Spare: script 0.13.1", needsUpdate: true)]
}
// BoardOnScreenTests
@Test func theBoardFollowsTheScriptsTheChecksRead() async // refresher with a copy answering .failed(exitCode: 1): refresh,
    // copiesEnded, refresh → screen.board's workhorse updateFailed true, lastScriptVersion "0.13.1"
```
- [ ] **Step 2: Run** `swift test --filter "WindowPageTests|ScriptLinesTests|BoardOnScreenTests|BoardModelTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "WindowPageTests|ScriptLinesTests|BoardOnScreenTests|BoardModelTests|EndedDeskPageTests|SampleWindowTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board Tests/MacMoshKitTests/WindowPageTests.swift Tests/MacMoshKitTests/ScriptLinesTests.swift Tests/MacMoshKitTests/BoardOnScreenTests.swift Tests/MacMoshKitTests/BoardModelTests.swift && git commit -m "Script update: the page's line and button, and the About lines, from the checks (issue #253)"`

### Task 7: The views

**Files:** Modify `Sources/MacMoshApp/Window/WorkhorseHeader.swift`, `AboutPanel.swift`, `SettingsPageView.swift` (`SettingsMarks` too), `MainWindow.swift` (`WindowMarks` too).

**Interfaces.** Consumes Task 6 and `MenuModel.attentionWords`. `WorkhorseHeader`, right after the headline's `ViewThatFits` and before the hint: `page.updateLine` as `Text(verbatim:)` in `LookColor.text(.primary, on: .ground)`, `.fixedSize(horizontal: false, vertical: true)`, identifier `WindowMarks.updateLine = "page.updateLine"`; then `ButtonRow(buttons: [updateButton], run: run)`. `AboutPanel` gains `let scripts: [ScriptLine]`, drawn after the update rows' lines and before the checkbox, each an `HStack(alignment: .firstTextBaseline, spacing: 4)`: the words at `LookSize.secondFont` in `LookColor.text(.secondary, on: .surface)`, identifier `SettingsMarks.aboutScript(id) = "settings.about.script.<id>"`; when `needsUpdate`, `Image(nsImage: MenuMarkImage.image(for: .attention)).resizable().frame(width: 12, height: 12)` with `.accessibilityLabel(Text(verbatim: MenuModel.attentionWords))` and identifier `SettingsMarks.aboutScriptMark(id) = "settings.about.script.<id>.mark"`. `SettingsPageView` gains `let scripts: [ScriptLine]` and passes it on; `MainWindow` passes `scripts: ScriptLine.list(screen.board)`. No other word, help tag or control.

- [ ] **Step 1: The check is the build** (no view tests in this repository; Tasks 4 to 6 pin the behaviour, Task 8 the drawing).
- [ ] **Step 2: Run** `swift build` · Expected: FAIL until every call passes `scripts`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift build` · Expected: success. Then `swift test --filter "SettingsPageTests|AboutSectionTests|WindowPageTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshApp/Window && git commit -m "Script update: the page's line and the About lines drawn (issue #253)"`

### Task 8: The sample and the pictures

**Files:** Create `Sources/MacMoshKit/Board/SampleScriptUpdate.swift` (inside `#if DEBUG`). Modify `Sources/MacMoshKit/Board/SampleWindow.swift`, `scripts/ci/drive-window.sh`, the header comment of `.github/workflows/menu-pictures.yml`. Test: `SampleWindowTests.swift`.

**Interfaces.** `SampleWindow` gains `scriptUpdate = "window-script-update"`: workhorses `[SampleSettings.attic, SampleSettings.spare]`, both Ready at every check, Attic's report from `SampleDesks(version: HostScript.version)` and Spare's from `SampleDesks(version: "0.13.1")` (`SampleForms.result`), `answeredAt` their main addresses. `refresher()` returns `SampleScriptUpdate.refresher()`: the real `MenuRefresher` with those checks and `copyScript: { w, _ in MenuLog.write("sample script copy: \(w.id)"); return .failed(exitCode: 1) }`, so Spare's copy fails and nothing is sent anywhere; `appScriptVersion` is the default.

`drive-window.sh` gains two functions of its own, placed after `updates_elsewhere_sample`, and `script_update_sample` as the last line of the run list (fails on behaviour, never on looks):
- `script_version_in_repo`: prints `MACMOSH_HOST_VERSION` from `$root/host/macmosh-host` (`sed -n 's/^MACMOSH_HOST_VERSION=\([0-9][0-9.]*\)$/\1/p'`), or fails the check "the script's version is read".
- `script_update_sample`: `start_app window-script-update`; `open_window`; `wait_log` for `sample script copy: spare` (10 s), then `sleep 3` (two rounds); `click_id sidebar.spare`; `expect_value` `page.headline` `Spare · Ready`, `page.updateLine` `Couldn't update MacMosh's script on Spare.` (10 s), and `button.menu.prepare.spare.--pause` `Run the checklist…`; `snap script-update-page`. `open_menu`; `max find top "Spare"` reads `Spare · Needs an update` and `max find top "Attic"` reads `Attic`; `snap_screen script-update-menu`; `close_menu`. `click_id sidebar.settings`; `into_view settings.about.script.spare`; `expect_value` `settings.about.script.attic` `Attic: script <V>` and `settings.about.script.spare` `Spare: script 0.13.1`; `wait_id settings.about.script.spare.mark 3`, and `settings.about.script.attic.mark` absent; `snap script-update-about`. From the app log: exactly one `sample script copy:` line, and it is `spare`; `script update: copy 0.13.1 to <V>` and `script update: copy failed (exit 1)` present; no `menu opened` line from the window's clicks. `stop_app`.

The pictures, in light (`pictures`) and dark (`window-dark`), on macOS 15 and 26: `<os>-window-window-script-update-NN-script-update-page.png`, `…-script-update-menu.png`, `…-script-update-about.png`. The workflow's header gains one paragraph: `Script update (issue #253): drive-window.sh starts window-script-update (Attic with the app's script, Spare with 0.13.1, whose copy fails in the stand-in) and checks Spare's menu line "Spare · Needs an update", its page's line with Run the checklist… under it, the About lines with the triangle on Spare's only, and that the stand-in copied to Spare once and to Attic never.`

**Where #241 meets this.** The unmerged `feat/241-regular-app` rewrites large parts of `drive-window.sh` (its start and window helpers), edits `MainWindow.swift` near `:129` and adds two rows under This Mac in `SettingsPageView.swift`/`SettingsPage.swift`. This plan touches `MainWindow.swift` only at the page's call (`:68-69`), `SettingsPageView.swift` only at the About panel's call and one property, never `SettingsPage.swift`, `MacMoshApp.swift` or `MenuLog.swift`, and in `drive-window.sh` only adds the two functions above and one run-list line, using only the helpers named. Whichever merges second takes `origin/main` with `git merge` and keeps both; if #241 renamed a helper, the two functions follow the new name.

- [ ] **Step 1: Write the failing test** `theScriptUpdateSampleShowsAFailedUpdateBesideACurrentOne`: `SampleRun.named("window-script-update")`'s refresher: `refresh()`, `copiesEnded()`, `refresh()` → `scripts.versions == ["attic": HostScript.version, "spare": "0.13.1"]`, `scripts.failed == ["spare"]`, `macLines(menu)` contains `Spare · Needs an update` and `Attic`. The existing `everySampleNameStartsARun` and `everyOtherSampleHasAStandInForTheSettingsPage` cover the new case.
- [ ] **Step 2: Run** `swift test --filter SampleWindowTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, then `shellcheck scripts/ci/drive-window.sh` and `bash -n scripts/ci/drive-window.sh`.
- [ ] **Step 4: Run** `swift test --filter "SampleWindowTests|SampleMenuTests"` · Expected: PASS; `shellcheck` and `bash -n` print nothing. The drive runs only on GitHub; its table must show every `window-script-update` check as PASS on both macOS versions in both jobs before Gate C.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/SampleScriptUpdate.swift Sources/MacMoshKit/Board/SampleWindow.swift scripts/ci/drive-window.sh .github/workflows/menu-pictures.yml Tests/MacMoshKitTests/SampleWindowTests.swift && git commit -m "Pictures: a remote Mac whose script update failed, beside a current one (issue #253)"`

### Task 9: The words outside the app, and the pull request

**Files:** Modify `README.md`, `docs/superpowers/specs/2026-11-23-main-window-design.md` (after the bullet at `:178`), `docs/superpowers/specs/2026-12-06-remote-script-update-design.md` (its status line). Test: `ScriptLinesTests.swift`.

**Words.** README: `ScriptUpdateWords.readme`, exactly, as its own paragraph directly under `## First use` (`:83`), before step 1. Main-window design, a line after `:178`: `Note (2026-12-06, issue #253): the app now also compares the script's version at every check and replaces an older one by itself; see docs/superpowers/specs/2026-12-06-remote-script-update-design.md.` The design's status line gains `Built in pull request <N>.` `docs/first-run.md` is unchanged (it speaks of the script only where `macmosh remove` takes it off, which stays true); the plans that say only the checklist updates the script are records and stay.

- [ ] **Step 1: Write the failing test** `theReadmeHasTheTwoPartsSentenceOnce`, as `UpdateRowsTests.theReadmeHasTheSentenceOnce` (`UpdateRowsTests.swift:41-45`) does, and that it comes after `## First use` and before its `1.`.
- [ ] **Step 2: Run** `swift test --filter ScriptLinesTests` · Expected: FAIL.
- [ ] **Step 3:** Make the three edits.
- [ ] **Step 4: Run** `swift test --filter "ScriptLinesTests|UpdateRowsTests|MarketingPageTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add README.md docs/superpowers/specs/2026-11-23-main-window-design.md docs/superpowers/specs/2026-12-06-remote-script-update-design.md Tests/MacMoshKitTests/ScriptLinesTests.swift && git commit -m "Docs: MacMosh has two parts, in the README (issue #253)"`
- [ ] **Step 6 (the coordinator):** push; open the pull request (body: what a person sees, the hard rules and their tests, the remote command, the picture table, every word, "Closes #253" only after Gate D, until then "Part of #253"); wait on `gh pr checks --watch`. It changes what a person sees, so it waits for the owner (Gate C).

## Gates where work stops and the coordinator asks the owner

- **Gate A, before Task 1:** the owner has approved this plan.
- **Gate B, before Task 6:** open points 1 to 4 (placement the sketches do not settle), each with the planned choice as the recommendation. Tasks 1 to 5 do not depend on them. Open points 5 and 6 go to the owner as a recommended follow-up issue and an accepted risk; neither blocks.
- **Gate C, before the merge:** the pictures. The coordinator posts the six pictures of Task 8 (page, menu and About; light and dark) from both jobs of the pull request's "Menu pictures" run, macOS 26 first, with the run's table showing every `window-script-update` check PASS. The owner says yes before the merge; any word or placement he changes goes back through Gate B's task.
- **Gate D, the first real run: the owner's own Macs**, when he installs the release that carries this. His remote Mac has script 0.13.1 and running desks. The coordinator reads; he never runs the checklist, copies a script or reloads anything by hand.
  1. **Before the release**, on the remote Mac (read only): `~/.macmosh/macmosh-host version` (`0.13.1`); `ls -l ~/.macmosh/`; `ls -l ~/Library/LaunchAgents/io.github.shariqh.macmosh.host.plist` (its time); `tmux -L macmosh ls` (the desks and their created times); `tail -n 5 ~/.macmosh/host.log`. He is told what will happen: nothing to click; the script is replaced within about a minute of the new app's start; desks stay open.
  2. **After he installs it**, on the Mac he sits at: `/usr/bin/log show --last 15m --style compact --predicate 'subsystem == "io.github.shariqh.macmosh"' | grep -E "started|script update:"`. Expected, in order, within about two minutes: `MacMosh <version> started`, `script update: copy 0.13.1 to <S>`, `script update: copy ok`, `script update: <S> read, done`. The menu shows his Mac's name alone.
  3. **On the remote Mac:** `~/.macmosh/macmosh-host version` prints `<S>`; `~/.macmosh/macmosh-host.previous version` prints `0.13.1`; `ls -l ~/.macmosh/` shows no `macmosh-host.new-*`; the release tag's `host/macmosh-host` compares equal to `~/.macmosh/macmosh-host` (`cmp`); the agent's file has the same time as before; `tmux -L macmosh ls` lists the same desks with the same created times; `host.log` shows status lines after the copy.
  4. **Stop** (change nothing, tell the owner, keep the reads) when: a desk is gone or was made again; the agent's file changed; the script is missing or `version` fails at any read; the log has `copy failed`, `read after the copy, failed`, or more than one `script update: copy` line in the first ten minutes; a `macmosh-host.new-*` is left after `copy ok`; the menu shows `Needs an update`; a MacMosh crash report is in `~/Library/Logs/DiagnosticReports`.
  5. **Record** the run in `docs/build-log.md` (placeholders for every name and address) and on issue #253, which it closes.

## What is not planned here

The regular app (#241) and the disk image (#246); any change to what the remote Mac's script does, to the checklist's steps or words, or to `macmosh prepare --fix`; the uninstall of open point 5; the `macmosh` command (it never updates the script by itself); the landing page.
