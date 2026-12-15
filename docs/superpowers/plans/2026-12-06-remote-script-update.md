# The remote Mac's script updates by itself: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** After an app update, the app replaces an older `~/.macmosh/macmosh-host` on each remote Mac by itself at its regular check, keeps the old one as `macmosh-host.previous`, never touches the login agent, and says so only when it fails: `<name> · Needs an update` in the menu, `Couldn't update MacMosh's script on <name>.` with Run the checklist… on the Mac's page, and one `<name>: script <version>` line per remote Mac in Settings > About (issue #253).

**Architecture:** The check already reads the script's version from the report's first line; Task 1 keeps that version even when the rest of the report can't be read. A pure tracker (`ScriptUpdates`, in memory, per remote Mac, like `DeskServerWait`) takes each round of `MenuRefresher`'s results and says which Macs get a copy; the refresher runs each copy in a task of its own through `HostInstaller.replaceScript` (one batch ssh call, never `install-agent`) and publishes `ScriptsSeen` (versions read and failures). The menu, the board, the Mac's page and the About lines are built from it in MacMoshKit; the app only draws them. Samples and tests make no copy unless given a stand-in.

**Tech Stack:** Swift 6, Swift Testing, Combine, SwiftUI and AppKit (views only), bash for `scripts/ci/drive-window.sh`. The remote command runs through the remote user's shell with `-c` (`man sshd`: "execution of a non-interactive command, which sshd will execute via the user's shell using its -c option").

**Spec:** `docs/superpowers/specs/2026-12-06-remote-script-update-design.md`, approved by the owner on 6 December 2026 "as sketched": the words and sketches of its section 2 and approach A (the copy only) are decided. Every word below is copied from it. Where this plan and the design differ, the design wins and the builder stops and says so, with one exception: the design's last section, "Notes from planning (6 December 2026)", records each point where this plan, by the coordinator's ruling, builds something other than the approved text, and for those points the note and this plan are what is built. Where the design was silent or wrong against the code, this plan's Rulings say what was decided and why.

## Global Constraints

- **One pull request**, branch `feat/253-script-update`, made from the commit that adds this plan (so the pull request carries the design, this plan and the build). Never `main`. Each task goes alone to a fresh builder who sees only that task and this section, then to a fresh reviewer. Tests first, one commit per task; a change after review is a new commit. Never amend, rebase, reset or stash. `main` is protected (up to date, `check (macos-15)` and `check (macos-26)`); the coordinator brings the branch up to date with `git merge origin/main`.
- **Only these paths change:** `Sources/MacMoshKit/Host/{HostStatus,HostInstaller}.swift`, `Sources/MacMoshKit/Status/StatusChecker.swift`, `Sources/MacMoshKit/Menu/{ScriptUpdates (new),MenuRefresher,MenuModel,MenuMark}.swift`, `Sources/MacMoshKit/Board/{ScriptLines (new),SampleScriptUpdate (new),Board,BoardModel,BoardOnScreen,WindowPage,SampleWindow}.swift`, `Sources/MacMoshApp/Window/{WorkhorseHeader,AboutPanel,SettingsPageView,MainWindow}.swift`, `Tests/MacMoshKitTests/{HostStatusTests,StatusCheckerTests,HostInstallerTests,ScriptUpdatesTests (new),ScriptLinesTests (new),MenuMarkTests,MenuModelTests,MenuRefresherTests,WindowPageTests,BoardModelTests,BoardOnScreenTests,SampleWindowTests}.swift`, `Tests/MacMoshKitTests/Support/StatusSamples.swift`, `Tests/MacMoshHostTests/ScriptUpdateCommandTests.swift` (new), `scripts/ci/drive-window.sh`, the header comment of `.github/workflows/menu-pictures.yml`, `README.md`, and in Task 9's docs commit only: one dated line in `docs/superpowers/specs/2026-11-23-main-window-design.md` and the status line of `docs/superpowers/specs/2026-12-06-remote-script-update-design.md`. **Never** `host/macmosh-host` or `Sources/MacMoshKit/Host/HostScriptSource.swift`: this plan does not change the remote Mac's script, so it leaves its version alone (`0.14.2` on this branch since the merge of `main` at 5197f54; the removal fix of "What is not planned here" raises it to `0.14.3` in its own pull request) and `scripts/embed-host-script.sh --check` is not needed. `HostInstaller.copyCommand` and `install(on:address:)`, the checklist's copy, stay exactly as they are (design rule 8). Never `Sources/MacMoshApp/MacMoshApp.swift`, `Sources/MacMoshKit/Menu/MenuLog.swift`, `Sources/MacMoshKit/Setup/*`, `scripts/check.sh`, `scripts/ci/drive-menu.sh`, `Package.swift`.
- **Commands for builders.** Every build and test as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/253-task<N>-<what>.txt` (the coordinator names `<scratch>`), reading only the failing tail. Only `swift build` and focused `swift test --filter "<suites>"`; never the whole suite, never `scripts/check.sh`, never any script under `scripts/ci/` (GitHub runs those). After a change to a shell script: `shellcheck <file>` and `bash -n <file>`, both silent.
- **Never** start the MacMosh app; never run `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux`, `sudo`, `spctl`, `brew`, `gh`. Never touch `~/Library/Application Support`, `/Applications` or `~/.macmosh`. Tests keep state in `temporaryPaths()` or `Paths.test` only (`scripts/check.sh` fails any test that contains `Paths.standard(`), and no test opens a real connection: every ssh call in a test goes to `FakeRunner`, `sshRunner` or `SleepingRunner`, or the refresher is given a stand-in `copyScript`. The one test that runs the remote command (Task 2, `ScriptUpdateCommandTests`) runs it through local shells in a temporary folder of its own, with `HOME` set to that folder; it reaches no remote Mac, starts no tmux and is allowed.
- No `rm` (move to `~/.Trash`), no inline `bash -c` or `sh -c`, no `kill`, in anything a builder types (the `rm -f` and `/bin/sh -c` inside the remote command's string, and the shells Task 2's test starts, are part of the program, not commands a builder runs). No network, no push, no pull request: a builder commits and stops. Commits end with the attribution lines the coordinator gives in the brief and use the repository's no-reply address (repo-local git config, already set). No new dependency.
- **The design's hard rules, each pinned by a test:** the automatic update never makes the login agent's call (`install-agent`) (Task 2 `theAutomaticCopyIsOneCallThatKeepsTheOldScript`, Task 5 `theAutomaticUpdateIsOneCopyAndNeverTheAgent`); never sends anything to a remote Mac that did not answer, that has no script, or whose script is the same or newer (Task 3 `nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer`, Task 5 `nothingIsSentToACurrentOrSilentMac`); never runs `sudo` (Task 2, Task 5); keeps the replaced script as `~/.macmosh/macmosh-host.previous` (Task 2, `ScriptUpdateCommandTests`); never puts a cut-off script in place (Task 2, `ScriptUpdateCommandTests`); uses a temporary file name unique to each call and leaves none behind when a step fails (Task 2 `eachCallHasItsOwnTemporaryName`, `ScriptUpdateCommandTests`); counts as done only when a later check reads the app's version (Task 3 `doneOnlyWhenALaterRoundReadsTheAppsVersion`, Task 5 `aCopyThatEndsDuringARoundIsJudgedByTheNextOne`).
- **Exact values:**
  - the automatic copy's remote command (`HostInstaller.updateCommand(token:byteCount:)`), with `T` the call's token and `N` the byte count, one line joined by single spaces: `ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-T && wc -c < ~/.macmosh/macmosh-host.new-T | grep -qx ' *N' && chmod 755 ~/.macmosh/macmosh-host.new-T && mv ~/.macmosh/macmosh-host.new-T ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f ~/.macmosh/macmosh-host.new-T; exit 1'`;
  - `N`: `HostScript.source.utf8.count`, the bytes the app sends on standard input (117992 for script 0.14.2, `wc -c < host/macmosh-host` on this branch);
  - the checklist's copy (`HostInstaller.copyCommand`, `HostInstaller.swift:22`) and the agent's call (`~/.macmosh/macmosh-host install-agent`) are unchanged;
  - `T`: 16 lower-case hexadecimal characters, a new one for every call; the ssh call's time limit stays `HostInstaller.timeLimit`, 30 seconds;
  - retry after a failure: 600 seconds (design rule 5, "every 10 minutes while the Mac answers"); the compared version is `HostScript.version` (`0.14.2` on this branch).
- **Words.** Every word a person sees is one of design rule 9's, defined once in `ScriptUpdateWords` (Task 4) and pinned by a test: `Needs an update`, `Couldn't update MacMosh's script on <name>.`, `<name>: script <version>`; and the README sentence of section 2, `MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date.` Straight `'`. No other new words, help lines or tooltips; the About line's triangle reuses the menu's VoiceOver words `needs attention`. "Remote Mac", never "workhorse", in anything a person reads and in every new comment and new line of prose; existing identifiers (`Workhorse`, `WorkhorsePage`, `WorkhorseHeader`, the `workhorse` sample address in tests) stay as they are. Sample names only (alex, Attic, Spare, Den, Loft, Shed; 192.168.1.20; example.com); no real names, host names or home paths.
- **Logs** (`ScriptUpdateLog`, Task 3) are fixed words and versions only, never a Mac's name, id or address (`MenuLog.swift:8-10`).
- **Comments.** Every statement in a code comment about how macOS, ssh or a shell behaves cites its source (a man page with the quoted words, or the design's line), or says that no page states it. The sources this plan uses: `man 2 rename` ("The rename() system call guarantees that an instance of new will always exist, even if the system should crash in the middle of the operation."); `man 1 mv` ("As the rename(2) call does not work across file systems, mv uses cp(1) and rm(1) to accomplish the move."; no page states directly that `mv` within one file system calls rename(2)); `man 1 ln` ("-f If the target file already exists, then unlink it so that the link may occur."); `man zshmisc` ("If two pipelines are separated by `&&', the second pipeline is executed only if the first succeeds (returns a zero status)." and "Both operators have equal precedence and are left associative."); `man bash` ("command2 is executed if, and only if, command1 returns an exit status of zero." and "Of these list operators, && and || have equal precedence"); `man csh` ("Commands and pipelines can also be joined into sequences with `||' or `&&', indicating, as in the C language, that the second is to be executed only if the first fails or succeeds respectively."; in C `&&` binds tighter than `||`, and `a && b && c || d` groups as `(a && b && c) || d` under either rule); `man wc` ("-c The number of bytes in each input file is written to the standard output"; no page states that macOS `wc` pads the number with spaces, which is why the pattern allows them); `man grep` ("-q … Quiet mode" and "-x … Only input lines selected against an entire fixed string or regular expression are considered to be matching lines."); `man sshd` (above). No page on this Mac states how fish groups `&&` and `||`; today's command already needs fish 3.0 or later for `&&`.

## Review Focus

Five inputs the design implies that would bite a person, most likely first. Each has a test in the task that owns it.

1. **Desks running on the remote Mac while the copy lands**, a kept desk's `macmosh-host keep` helper or a window action's own `macmosh-host` call among them. The copy only writes a new file and renames it over the old name, so nothing running is stopped and nothing is reloaded. Task 2 `theAutomaticCopyIsOneCallThatKeepsTheOldScript` (the exact command, no `install-agent`, `launchctl`, `tmux`, `kill` or `sudo`); Task 5 `theAutomaticUpdateIsOneCopyAndNeverTheAgent`.
2. **The remote Mac stops answering between the check and the copy, or in the middle of it** (it sleeps, the Wi-Fi drops, the 30-second limit ends ssh). The remote command is not stopped with the ssh call: `cat` sees the end of its input and exits 0 (the check's report, C1; no page states it directly). The byte count then fails, the command removes its own temporary file and exits 1, and `macmosh-host` stays the old, complete script. The copy counts as failed; the menu and the window's checks never wait for it; it is tried again 10 minutes later. Task 2 `ScriptUpdateCommandTests` (short input), `aFailedOrSlowCopyIsAFailure`; Task 3 `aFailedCopyIsShownAndRetriedAfterTenMinutes`; Task 5 `theCopyNeverHoldsUpTheMenu`.
3. **Two writers at once**: the person clicks Run the checklist… while the app's copy runs, or a second Mac with another app version copies too (rule 7). The checklist writes `macmosh-host.new` and every automatic call its own `macmosh-host.new-<16 hex>`, so no two write one file; another app's older script that lands last is sent again once at once, not shown as a failure. Task 2 `eachCallHasItsOwnTemporaryName`, `installPipesTheScriptThenLoadsTheAgent` (unchanged, pins the checklist's command); Task 3 `anotherOlderVersionAfterTheCopyIsSentAgainAtOnce`.
4. **A remote Mac whose script is newer than the app's** (another Mac runs a newer app), or the same. Nothing is ever sent and nothing is shown, over any number of checks, also after an earlier failure. Task 3 `nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer`, `aNewerScriptClearsTheFailure`.
5. **A report that can't be read whole**: a later report format (rule 2), a report cut off, or a hand-edited script with a version that is not numbers. A real older version still gets the copy; a version that is not whole numbers joined by single dots gets nothing. Task 1 `noPlainVersionIsNil`, `anOtherProtocolsReportStillGivesItsVersion`; Task 3 `anOlderReportFormatCountsToo`.

## What the reading settled (2026-12-06, on `main` at d19aff0, read only)

- **The regular check.** `MenuRefresher.runInBackground` (`Sources/MacMoshKit/Menu/MenuRefresher.swift:220-226`) calls `refresh()` then sleeps `PollSchedule.delay(missesInARow:)` (`PollSchedule.swift:8-15`: 30 s, then 60, 120, 300 s while a Mac can't be reached). `refresh()` never runs two at once and runs one more after an ask that came during one (`:98-109`). `refreshOnce` (`:111-160`) loads the list, gathers, gives a first miss a second look 5 s later (`:135-138`), saves, takes `keep` (`:151`), then builds the menu with `MenuModel.build(gathered, waitingForDeskServer:tabs:now:)` (`:158`). `checksDone` counts ended rounds (`:112`). `MenuRefresher.standard()` (`:293-307`) is the only real one; samples and tests build their own with `MenuRefresher(load:gather:save:)`. The app's sample path sleeps `SampleMenu.lookEvery` (1 s) between rounds (`Sources/MacMoshApp/MacMoshApp.swift:57`).
- **The check and the report.** `StatusChecker.check` (`Sources/MacMoshKit/Status/StatusChecker.swift:54-103`) returns at once with no ssh when `KeyManager(paths:runner:).identityState(for:)` (`Sources/MacMoshKit/SSH/KeyManager.swift:27`) is not `.usable`; it stops at the first address where ssh got through (`:64-77`), parses a report only from an `.ok(text)` answer (`:79-85`) and sets `answeredAt` to that address (`:99`). `HostStatus.parse` (`Sources/MacMoshKit/Host/HostStatus.swift:137-162`) throws `.unsupportedProtocol` before it reads the version (`:154`) and `.truncated` without an `end` line (`:156`); so today an older-format report gives no version at all, and `StatusChecker` keeps no text. `scriptVersion` is the header's third field (`:109`, `:162`). The script prints that header with `printf 'macmosh-host\t%s\t%s\n' "$MACMOSH_PROTOCOL" "$MACMOSH_HOST_VERSION"` (`host/macmosh-host:2511` on this branch after the merge at 5197f54; `:2477` on `main` at d19aff0); `MACMOSH_HOST_VERSION=0.14.2`, `MACMOSH_PROTOCOL=1` (`:7-8`). `StateResolver` gives `.notSetUp(.hostScriptMissing)` for a remote exit 126 or 127 (`Sources/MacMoshKit/Status/StateResolver.swift:40-42`), `.hostScriptOutdated` for another protocol (`:45-47`), `.unreadableReport` for a cut-off report (`:50-51`).
- **The app's own script.** `HostScript.version` reads `MACMOSH_HOST_VERSION=` from the embedded text (`Sources/MacMoshKit/Host/HostScript.swift:10-16`).
- **The checklist's copy.** `HostInstaller` (`Sources/MacMoshKit/Host/HostInstaller.swift`): `decide(installed:builtIn:)` (`:39-50`: empty or nil is `.install`, older `.replace`, same `.keep`, newer `.tooNew`, a part that doesn't start with digits counts as 0); `copyCommand` (`:22`, a fixed `macmosh-host.new`), `agentCommand` (`:24`), `timeLimit` 30 s (`:26`); `install(on:address:)` (`:70-82`) checks the key, then makes the copy and the agent's call as two batch ssh calls through `SSHInvocation.argv(…, batch: true, tty: false, remote: [command])` (`:84-87`; `SSHInvocation.swift:48-52`, batch options `BatchMode=yes`, `ConnectTimeout=5` at `:41`). Its only caller is the checklist's automatic fix (`Sources/MacMoshKit/Setup/Checklist.swift:240-249`), for a missing script as well as an older one. The checklist accepts a version only when it is digits and dots (`Checklist.swift:209`). `HostInstallerTests.swift:19-26` pins today's copy string.
- **The script's uninstall** removes only `macmosh-host`, `macmosh-host.new` and its other named files, then keeps `~/.macmosh` "because it holds files MacMosh didn't put there" when anything else is left (`host/macmosh-host:2149-2155` on this branch, the `rm -f "$MACMOSH_HOME/macmosh-host" "$MACMOSH_HOME/macmosh-host.new"` list to the "kept $MACMOSH_HOME" line; `AgentTests.uninstallLeavesFilesItDidNotCreate`, `Tests/MacMoshHostTests/AgentTests.swift:163-186`, pins it). So after this feature it would leave `.previous` behind: the fix is its own pull request ("What is not planned here").
- **How the ssh call ends** (the check's report, C1): it has no terminal (`tty: false`, `HostInstaller.swift:85`); at the time limit the app sends SIGTERM to the ssh process, then SIGKILL 2 s later, and stops reading its output after 2 s more (`Sources/MacMoshKit/Run/ProcessRunner.swift:54-72`, `:138-149`), so the call returns within about 34 s. The remote command is not stopped with it: with ssh gone, `cat` reads the end of its input and exits 0. No man page states this directly; `man sshd_config` on `TCPKeepAlive` says "sessions may hang indefinitely on the server". So today's checklist copy can also rename a cut-off file into place (issue #254; "What is not planned here").
- **The menu's line.** `MenuMark.attention` is the yellow triangle (`Sources/MacMoshKit/Menu/MenuMark.swift:6-13`). `MenuModel.macLine(name:block:state:)` (`MenuMark.swift:60-67`): a plainly Ready Mac's line is its name alone with no mark; Ready with sign-ins off is `<name> · Sign-ins off` with the triangle; any other checked state is `<name> · <pill word>`; VoiceOver hears `<name>, <words>, needs attention` (`attentionWords`, `:54`, internal). `MenuModel.build` (`MenuModel.swift:133-162`) calls `entry(for:state:workhorse:)` (`:198-212`), which gives a Ready Mac its submenu and desks. The order and the menu-bar picture come from states alone (`menuOrder` `:170-177`, `symbol(forAll:)` `:184-186`).
- **The Mac's page.** `WorkhorsePage.init` (`Sources/MacMoshKit/Board/WindowPage.swift:130-188`) splits the board's buttons: on a Ready page `underHint` is empty and Run the checklist… is in `foot` with the rarer buttons (`:158-162`); on any other page the checklist alone is the foot (`:163-168`). The checklist is `ButtonRules.checklist(id)`, `Run the checklist…`, `.tab(["prepare", id, "--pause"])` (`Sources/MacMoshKit/Board/ButtonRules.swift:151-152`). A Ready page's hint is nil with sign-ins on and `Tools that keep logins in the keychain look signed out here.` with them off (`Sources/MacMoshKit/Format/StatusFormat.swift:62-63`). `WorkhorseHeader` draws the headline row, then the hint in primary ink on the ground, the summary and the result slot (`Sources/MacMoshApp/Window/WorkhorseHeader.swift:13-48`). `BoardModel.build` (`Sources/MacMoshKit/Board/BoardModel.swift:22-76`) makes each `BoardWorkhorse` (`Board.swift:17-86`; `scriptVersion` from the last report, `:53`). `BoardOnScreen` rebuilds the board from the refresher's published values (`BoardOnScreen.swift:91-122`); its `$latest` sink makes a fresh `Inputs(…)` and carries the other fields over by hand (`:97-101`).
- **Settings > About.** `AboutSection` (`Sources/MacMoshKit/Board/AboutSection.swift:5-21`) holds `SettingsWords.version(_:)`, `Version <n>` (`SettingsPage.swift:188`). It is drawn by `AboutPanel` (`Sources/MacMoshApp/Window/AboutPanel.swift:25-110`): the version row (`:74-102`), the update rows' lines (`:46-48`), the checkbox (`:49-55`), the licence; its rows come from `UpdateRows.build` (`Sources/MacMoshKit/Board/UpdateRows.swift`). `SettingsPageView` places it last (`SettingsPageView.swift:75-79`) and `MainWindow` makes the page (`MainWindow.swift:68-69`); identifiers are in `SettingsMarks` (`SettingsPageView.swift:438-471`). The menu's triangle is drawn by `MenuMarkImage.image(for:)` (`Sources/MacMoshApp/MenuMarkImage.swift:17-38`).
- **Samples.** `MACMOSH_SAMPLE_MENU` (`SampleMenu.swift:42`) names a `SampleMenu` or a `SampleWindow`, read by `SampleRun.named` (`Sources/MacMoshKit/Board/SampleWindow.swift:195-225`); a window sample's checks are `SampleWindow.gathered(check:)` (`:76-109`) or its own refresher (`:149-154`); `SampleSettings.attic` and `.spare` (user alex) are at `SampleSettings.swift:14-18`; `SampleForms.result(_:desks:)` with `SampleDesks(version:)` makes a Ready report of any script version (`SampleForms.swift:63`, `:100`). All of it is `#if DEBUG`.
- **The drives.** `scripts/ci/drive-window.sh` runs one function per sample in its run list (`:3131-3148`, `updates_elsewhere_sample` last); its helpers `start_app`, `open_window`, `click_id`, `wait_id`, `expect_value`, `val`, `into_view`, `open_menu`, `max find top`, `close_menu`, `snap`, `snap_screen`, `wait_log`, `expect_log`, `applog`, `result`, `stop_app`; `updates_sample` (`:2908`) pictures the menu with `snap_screen`. The workflow runs it in light (`.github/workflows/menu-pictures.yml:124`) and in dark (`:189`), so a menu line it pictures is pictured in both; `drive-menu.sh` and its `MENU_SAMPLES` (`scripts/ci/drive-menu.sh:7`, `:645`; the workflow sets it for the dark job at `menu-pictures.yml:197`) need no change.
- **Test doubles.** `FakeRunner` (`Tests/MacMoshKitTests/Support/FakeRunner.swift`, records `argv`, `stdin`, `timeout`); `sshRunner`, `sshTarget`, `sshRemote`, `CheckResult.sample` (`Support/StatusSamples.swift:5-41`); `SleepingRunner` (`Support/MenuSamples.swift:6-14`); `Paths.test` and `temporaryPaths()` with a stand-in key at mode 0600 (`Support/Samples.swift:15-32`); `Workhorse.sample()` (user `alex`, main address `workhorse`).
- **The words outside the app.** README's `## First use` is at `README.md:83`; `UpdateRowsTests.swift:41-45` shows how a README sentence is pinned. `docs/first-run.md` speaks of the script only where `macmosh remove` takes it off (`:54`), which stays true. `git grep` finds one living statement that only the checklist compares versions: `docs/superpowers/specs/2026-11-23-main-window-design.md:178` (and decision 6 at `:677`, which it points to). The plans that say so (`2026-11-30-desk-from-repository.md:755`) are records and stay as they are.

## Rulings

Where the design is silent or wrong against the code, the smallest decision that keeps its intent.

1. **The version read from the first line (rule 2)** is the header's third field whatever the protocol number and whether an `end` line follows, accepted only when it is whole numbers of ASCII digits joined by single dots (`0.13.1` and `1` yes; `.`, `1.`, `.1`, `1..2`, `dev`, `0.13.1-beta` no), each part a number `Int` can hold (added on 6 December 2026 from Task 1's review: `HostInstaller.decide` reads a part it cannot hold as 0, so `99999999999999999999.0` would otherwise count as older and be replaced). That is stricter than the checklist's digits-and-dots test (`Checklist.swift:209`), so a version with an empty part never orders a copy. `CheckResult` carries it as `reportedScriptVersion`, which defaults to a report's own `scriptVersion` when that passes the same test, so every result built with a report has it.
2. **The automatic copy's command** is the one in Global Constraints. `ln -f` gives the old file a second name before anything is written, so `macmosh-host` itself is never touched until the last step, a rename in the same folder (`man 2 rename`). The byte count before `chmod` makes the design's line 62 true: without it, a call cut off by the time limit or a dropped connection renames a partial file into place (Review Focus 2). When any step fails, the `||` part removes this call's own temporary file and exits 1, so nothing is left behind and the failure is known at once (the coordinator's ruling O6); it never touches another call's file, so rule 7 holds. It has no `mkdir -p`: a copy is only sent to a Mac that reported a script, and `ln` fails, sending nothing further, if the script has gone.
3. *(Dropped after the independent check: the checklist's copy stays exactly as it is today, design rule 8. Its `macmosh-host.new` and the automatic copy's `macmosh-host.new-<16 hex>` can never be one file.)*
4. **The temporary name's token** is 16 lower-case hexadecimal characters from `UInt64.random(in: .min ... .max)`, injected in tests.
5. **Copies run in their own task**, never inside a round, so a copy that runs out of time holds up neither the menu nor a window action waiting on `checksDone`. One copy at a time per record: a record that is copying orders nothing more. That is not a hard limit per Mac: when the record is forgotten or reset while its copy still runs (the Mac leaves the list and comes back, or a `.keep` or `.tooNew` read arrives mid-copy), a new update can order a second copy while the first is still running. Their temporary names stay unique (rule 7), and the earlier copy's late `copyEnded` is ignored, because each order carries its own number and `copyEnded` counts only for the record's current copy (Task 3 `aLateCopyEndIsIgnored`). A copy's end changes only the tracker's own record and the log; what a person sees (`scripts`) is published only at the end of a round, together with the menu, so the menu and the window change together and nothing flashes when two copies race.
6. **"A later check" (rule 4)** is a round that started after the copy ended, counted by round numbers, not clocks: a copy that ends gets the number of rounds started so far, read when it ends, plus one. A round already under way when the copy ended does not count.
7. **Rule 7 against rule 5, with a bound.** After a good copy, a later check that reads the *same* older version the copy replaced is a failure (rule 5). The first time one reads a *different* older version, it is taken as another app's copy that landed last (rule 7): it is sent again at once and nothing is shown. That immediate re-send happens once per update (only a new update gives it back, see Task 3); after it, any older read after a copy is a failure (the line shows, the 600-second wait applies). A new update ordered within 600 seconds of a "done" for the same Mac is also a failure, not a copy; the "done" is the read that ended an update, and later reads of the app's version do not move it. Without the bound, something on the remote Mac that keeps putting an older script back would make the app copy every round or two, forever, with nothing shown. With it, an older script that comes back more than 600 seconds after a done is an ordinary update: it is copied again, at most once per return, and nothing is shown, because that copy works (ruled on 6 December 2026 from Task 3's review; `anOlderScriptBackLongAfterADoneIsCopiedAgain` and `anOlderScriptBackWithinTenMinutesOfADoneIsAFailure` pin the two sides).
8. **A failure stays shown through its retry**, so the line does not blink every 10 minutes; it goes only when a check reads the app's version or a newer one, or the Mac leaves the list. A retry is due 600 s after the failure, or at once when the clock was set back.
9. **The menu** says `Needs an update` only on a plainly Ready Mac's line, which today is its name alone; Ready with sign-ins off keeps `Sign-ins off`, and any other state keeps its own words. The menu's order and the menu-bar picture do not change ("Two places change"). Decided by the coordinator (open point 1).
10. **The page** shows the line under the name and Run the checklist… under it only while the Mac is Ready (the design: "The Mac stays Ready"), as the sketch draws it; the button moves there from the foot, so it is on the page once with one identifier. The line is drawn as the page's other sentences for something that failed are, in red (`.cannot`; Task 7 names the style). Decided by the coordinator (open point 2). Changed on 7 December 2026 by the owner's choice: the button under the line is `Finish setting up…` and the checklist stays in the foot; see the design's section "A change after the final review".
11. **About** lists, in the saved order, each Mac whose script version a check has read since the app started, after the update rows' lines and before the checkbox; the triangle is the menu's own drawing. Decided by the coordinator (open point 3).
12. **Log lines** live in their own `ScriptUpdateLog`, in the new file, so this pull request does not edit `MenuLog.swift`, which #241 changes.
13. **Only `MenuRefresher.standard()` makes real copies.** The refresher's `copyScript` defaults to none, so every existing sample and test sends nothing; the window's own checks before an action (`DeskFlow`) and the `macmosh` command never start a copy.

## Open points for the coordinator

All six from the first version were decided by the coordinator after the independent check (6 December 2026), and none is open:

1. **Menu:** with sign-ins off the line keeps `<name> · Sign-ins off`; the menu's order and the M's picture are unchanged (Ruling 9).
2. **Page:** the button moves under the line while the failure shows; the line is red, as the page's other failure sentences; only while the Mac is Ready (Ruling 10, Task 7).
3. **About:** as Ruling 11.
4. **README:** the sentence as its own paragraph directly under `## First use` (Task 9). The landing page is not changed.
5. **`.previous` and `.new-<16 hex>` on removal:** its own small pull request, merged before the release that carries this feature ("What is not planned here", Gate D).
6. **A partial `.new-<16 hex>` at each failed try:** the command removes its own file when a step fails (Ruling 2). One name per run is not used.

---

### Task 1: The script's version from the report's first line (rule 2)

**Files:** Modify `Sources/MacMoshKit/Host/HostStatus.swift` (beside `parse`, `:137`), `Sources/MacMoshKit/Status/StatusChecker.swift` (`CheckResult` `:4-27`, `check` `:79-103`). Test: `HostStatusTests.swift`, `StatusCheckerTests.swift`; `Support/StatusSamples.swift` (`CheckResult.sample` gains `reportedScriptVersion: String? = nil`, passed on).

**Interfaces.** Produces:
```swift
extension HostStatus {
    /// The version on the report's header line, found as `parse` finds the header (the first line whose first field is
    /// `macmosh-host` and whose second is a whole number), whatever the protocol and whether or not an `end` line
    /// follows (design rule 2). nil without a header, or when the third field is not whole numbers joined by single
    /// dots (`isPlainVersion`).
    public static func headerVersion(_ text: String) -> String?
    /// One or more parts, each one or more ASCII digits, joined by single dots (Ruling 1).
    static func isPlainVersion(_ v: String) -> Bool
}
public struct CheckResult {
    /// The script's version as the report's first line gave it, also when the rest could not be read; nil without a
    /// header. Given nil, it is `status?.scriptVersion` when that passes `isPlainVersion`.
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
                  "macmosh-host\t1\tdev\n", "macmosh-host\t1\t0.13.1-beta\n", "macmosh-host\t1\t 0.13.1\n",
                  "macmosh-host\t1\t.\n", "macmosh-host\t1\t1.\n", "macmosh-host\t1\t.1\n", "macmosh-host\t1\t1..2\n"])
func noPlainVersionIsNil(_ text: String) { #expect(HostStatus.headerVersion(text) == nil) }
@Test(arguments: [("0.13.1", true), ("1", true), ("10.0.12", true), (".", false), ("1.", false), (".1", false),
                  ("1..2", false), ("", false), ("dev", false), ("0.13.1-beta", false), ("٣.1", false)])
func aPlainVersionIsWholeNumbersJoinedByDots(_ v: String, _ plain: Bool) { #expect(HostStatus.isPlainVersion(v) == plain) }
// StatusCheckerTests
@Test func anOtherProtocolsReportStillGivesItsVersion() async {
    let r = await checker(sshRunner(["alex@workhorse": FakeRunner.ok("macmosh-host\t2\t0.13.1\nend\n")])).check(.sample())
    #expect(r.status == nil && r.state == .notSetUp(.hostScriptOutdated))
    #expect(r.reportedScriptVersion == "0.13.1" && r.answeredAt == "workhorse")
}
@Test func aCutOffReportStillGivesItsVersion()     // "macmosh-host\t1\t0.13.1\nos\t26.1\tarm64\n" → .unreadableReport, "0.13.1"
@Test func aFullReportGivesItsStatusVersion()      // fixture status/full.txt → reportedScriptVersion == status?.scriptVersion, not nil
@Test func noAnswerOrNoScriptGivesNoVersion()      // sshTimedOut → nil; failed(127) → .hostScriptMissing, nil
@Test func aResultBuiltWithAReportCarriesItsVersion() // status.scriptVersion "0.12.0" → "0.12.0"; "dev" → nil; "1." → nil; no status → nil
```
- [ ] **Step 2: Run** `swift test --filter "HostStatusTests|StatusCheckerTests"` · Expected: FAIL (no `headerVersion`, no `reportedScriptVersion`).
- [ ] **Step 3: Implement.** `headerVersion` splits as `parse` does (`\r\n` to `\n`, then tabs).
- [ ] **Step 4: Run** `swift test --filter "HostStatusTests|StatusCheckerTests|StateResolverTests|ChecklistTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Host/HostStatus.swift Sources/MacMoshKit/Status/StatusChecker.swift Tests/MacMoshKitTests/HostStatusTests.swift Tests/MacMoshKitTests/StatusCheckerTests.swift Tests/MacMoshKitTests/Support/StatusSamples.swift && git commit -m "Script update: the check keeps the version on the report's first line (issue #253)"`

### Task 2: The automatic copy's command and call

**Files:** Modify `Sources/MacMoshKit/Host/HostInstaller.swift`. Test: `Tests/MacMoshKitTests/HostInstallerTests.swift` (new tests; its existing tests, `installPipesTheScriptThenLoadsTheAgent` with today's string at `:24` among them, stay unchanged); create `Tests/MacMoshHostTests/ScriptUpdateCommandTests.swift` (suite `ScriptUpdateCommandTests` inside `extension HostScriptTests`, which `Tests/MacMoshHostTests/Support/HostScriptTests.swift` asks of every suite that blocks a thread on a process).

**Interfaces.** Produces:
```swift
/// How one automatic copy ended (design rule 5).
public enum ScriptCopyOutcome: Sendable, Equatable { case ok, failed(exitCode: Int32), timedOut, noKey }
public struct HostInstaller {
    public init(runner: CommandRunner, paths: Paths, token: @escaping @Sendable () -> String = HostInstaller.newToken)
    /// 16 lower-case hexadecimal characters from `UInt64.random(in: .min ... .max)`, zero-padded.
    public static func newToken() -> String
    /// The automatic update's only call (design rules 3 and 7): the exact string of Global Constraints, with `byteCount`
    /// as `N`. Public so that `ScriptUpdateCommandTests` runs exactly this string.
    public static func updateCommand(token: String, byteCount: Int) -> String
    /// Key first (`.noKey`, no ssh), then one batch ssh call to `address` with
    /// `updateCommand(token: token(), byteCount: HostScript.source.utf8.count)` and `HostScript.source` on standard
    /// input, `timeLimit`: `.timedOut`, `.failed(exitCode:)` on a non-zero exit, else `.ok`. Never the agent's call.
    public func replaceScript(on w: Workhorse, address: String) async -> ScriptCopyOutcome
}
```
`copyCommand`, `agentCommand` and `install(on:address:)` do not change. The comment on `updateCommand` says why each step is safe, citing `man 1 ln`, `man 1 mv`, `man 2 rename`, `man wc`, `man grep`, and the `&&`/`||` lines of `man zshmisc`, `man bash` and `man csh` (Global Constraints); that `~` at the start of a word, also after `<` and `>`, is expanded by the remote shell as today's command relies on: `man bash` ("The word following the redirection operator in the following descriptions, unless otherwise noted, is subjected to brace expansion, tilde expansion, parameter expansion, …") and `man csh` ("< name Open file name (which is first variable, command and filename expanded) as the standard input." and "The character `~' at the beginning of a filename refers to home directories."); no page read here states it for fish; and that the `/bin/sh -c '…'` part exists so the cleanup and the exit 1 work alike in every login shell (inside single quotes the remote shell passes `~` to `/bin/sh` unexpanded, and `/bin/sh` expands it).

- [ ] **Step 1: Write the failing tests.** `let t = "0123456789abcdef"`, `HostInstaller(runner: runner, paths: .test, token: { t })`.
```swift
// HostInstallerTests
@Test func theAutomaticCommandIsPinned() {
    // 117992 is an example the test passes, not read from the script (it is 0.14.2's size on this branch today);
    // the test pins the string's form, and theAutomaticCopyIsOneCallThatKeepsTheOldScript pins the real count
    #expect(HostInstaller.updateCommand(token: t, byteCount: 117992) == "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-0123456789abcdef && wc -c < ~/.macmosh/macmosh-host.new-0123456789abcdef | grep -qx ' *117992' && chmod 755 ~/.macmosh/macmosh-host.new-0123456789abcdef && mv ~/.macmosh/macmosh-host.new-0123456789abcdef ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f ~/.macmosh/macmosh-host.new-0123456789abcdef; exit 1'")
}
@Test func theAutomaticCopyIsOneCallThatKeepsTheOldScript() async {
    let runner = FakeRunner { _ in FakeRunner.ok() }
    #expect(await HostInstaller(runner: runner, paths: .test, token: { t }).replaceScript(on: .sample(), address: "192.168.1.20") == .ok)
    #expect(runner.calls.count == 1)
    #expect(runner.calls[0].argv.last == HostInstaller.updateCommand(token: t, byteCount: HostScript.source.utf8.count))
    #expect(runner.calls[0].stdin == Data(HostScript.source.utf8))
    #expect(sshTarget(runner.calls[0].argv) == "alex@192.168.1.20" && runner.calls[0].argv.contains("BatchMode=yes"))
    #expect(runner.calls[0].timeout == .seconds(30))
    let forbidden = ["install-agent", "launchctl", "sudo", "tmux", "kill"]
    for argument in runner.calls[0].argv {
        for word in forbidden { #expect(!argument.contains(word), "\(word) in \(argument)") }
    }
}
@Test func eachCallHasItsOwnTemporaryName() async {
    // default token, two replaceScript calls: the two argv.last differ, and in each the only temporary name is
    // "macmosh-host.new-" followed by 16 characters of 0-9a-f, the same name each of the five times it appears
}
@Test func aFailedOrSlowCopyIsAFailure() async   // failed(1, stderr: "ln: …") → .failed(exitCode: 1); timedOut → .timedOut
@Test func noSSHWithoutAUsableKeyForTheCopy() async throws // key at 0644 in temporaryPaths() → .noKey, runner.calls.isEmpty
```
`installPipesTheScriptThenLoadsTheAgent` stays as it is: it pins the checklist's unchanged command.

**`ScriptUpdateCommandTests`** (`import MacMoshKit`, no `@testable`), in the style of `RemoteStringTests.remoteStringSurvivesTheRemoteShell` (`Tests/MacMoshHostTests/RemoteStringTests.swift:10`), but without `HostHarness`, because it needs no tmux and other shells than `/bin/sh`. A small helper in the file:
1. makes a folder under `FileManager.default.temporaryDirectory` named `macmosh-update-test-<8 hex>` with `.macmosh/macmosh-host` holding a stand-in old script (`#!/bin/sh\necho old 0.13.1\n`, mode 755), and removes it with `FileManager.default.removeItem` at the end (`defer`);
2. runs every shell through the project's own `ProcessRunner().run(shell, ["-c", …], environment:, stdin:, timeout: .seconds(60))` (`Sources/MacMoshKit/Run/ProcessRunner.swift:15`, public, the runner `HostInstaller` uses in the app). It feeds standard input on its own thread with `F_SETNOSIGPIPE` set on the write end (`ProcessRunner.feed`, `:232-243`), so a shell that quits before reading the whole script cannot end the test process with SIGPIPE, and it stops the shell at the time limit (SIGTERM, then SIGKILL 2 s later, `:54-72`). `ProcessRunner` merges the environment it is given into the test process's own (`Spawn.mergedEnvironment`, `:208-210`) rather than replacing it, so the helper overrides every variable that points a shell at startup files: `HOME` = the folder, `ZDOTDIR` = the folder, `BASH_ENV` = `""`, `ENV` = `""`, and `PATH` = `/usr/bin:/bin:/usr/sbin:/sbin`;
3. before each shell, `try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")`: a missing shell fails the test with that message and is never skipped;
4. before the command, with the same environment, runs `<shell> -c 'echo ~'` and `try #require`s that its output, trimmed of the newline, is the temporary folder's path, with the shell's path and its output in the message. A shell whose `~` is anywhere else stops that shell's run there, and the command is never run in it (`man bash` and `man zshexpn` say `~` is `$HOME`; `man csh` says only that `~` "refers to" the `home` variable, which is "Initialized to the home directory of the invoker", so this check is what keeps csh off the real `~/.macmosh`);
5. then runs `command` with the given bytes on standard input. `command` is `HostInstaller.updateCommand(token: "0123456789abcdef", byteCount: HostScript.source.utf8.count)`, exactly as the app builds it.

Arguments: `/bin/sh`, `/bin/zsh`, `/bin/bash`, `/bin/csh`. Each `#expect` on a run says the shell and the run's `stdout`, `stderr` and `timedOut`; a run that timed out is a failure.
```swift
@Test(arguments: ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"])
func theWholeScriptReplacesTheOldOne(shell: String) async throws {
    // stdin Data(HostScript.source.utf8) → exit 0; .macmosh/macmosh-host's bytes == HostScript.source's, mode 0o755;
    // .macmosh/macmosh-host.previous's bytes == the stand-in's; no name in .macmosh starts with "macmosh-host.new-"
}
@Test(arguments: ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"])
func aCutOffScriptIsNeverPutInPlace(shell: String) async throws {
    // stdin the first 50_000 bytes of the script → exit code != 0; .macmosh/macmosh-host's bytes == the stand-in's
    // (old, complete, mode 755); no name in .macmosh starts with "macmosh-host.new-"
}
@Test(arguments: ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"])
func aRetryAfterAFailedTryWorks(shell: String) async throws {
    // the cut-off run, then the whole one in the same folder (.previous is then already a link to the same file as
    // macmosh-host; no page states what macOS `ln -f` does then, and this test keeps it true) → second exit 0;
    // macmosh-host == the script, .previous == the stand-in, no "macmosh-host.new-" left
}
```
- [ ] **Step 2: Run** `swift test --filter HostInstallerTests` · Expected: FAIL (no `replaceScript`, no `updateCommand`).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "HostInstallerTests|ChecklistTests"`, then `swift test --filter ScriptUpdateCommandTests` · Expected: PASS, both. A failure under one shell only is a finding: stop and report it with that shell's output; do not change the command's form without the coordinator.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Host/HostInstaller.swift Tests/MacMoshKitTests/HostInstallerTests.swift Tests/MacMoshHostTests/ScriptUpdateCommandTests.swift && git commit -m "Script update: one copy call that checks the bytes and keeps the old script (issue #253)"`

### Task 3: Which Macs get a copy, and when it counts (rules 1 and 4 to 7)

**Files:** Create `Sources/MacMoshKit/Menu/ScriptUpdates.swift`. Test: `ScriptUpdatesTests.swift` (suite `ScriptUpdatesTests`).

**Interfaces.** Consumes `CheckResult.reportedScriptVersion` (Task 1), `ScriptCopyOutcome` (Task 2), `HostInstaller.decide`. Produces:
```swift
public struct ScriptsSeen: Sendable, Equatable {
    /// By the remote Mac's id, the script version the last check that read one found, in this run of the app.
    public var versions: [String: String]
    /// The remote Macs' ids whose update failed (rule 5), shown until a check reads the app's version or a newer one.
    public var failed: Set<String>
    public init(versions: [String: String] = [:], failed: Set<String> = [])
}
/// One copy to send. `serial` numbers every order this tracker gives, so a copy's end is matched to its own order.
struct ScriptCopyOrder: Sendable, Equatable { var workhorse: Workhorse; var address: String; var from: String; var serial: Int }
/// In memory, per remote Mac, like `DeskServerWait`. Pure: rounds and times are passed in.
struct ScriptUpdates: Sendable, Equatable {
    static let retryAfter: TimeInterval = 600
    private(set) var seen: ScriptsSeen
    init()
    /// One round's results. `round` numbers the refresher's rounds from 1; `copies` false keeps versions only.
    /// The only call that changes `seen` (Ruling 5).
    mutating func take(_ results: [CheckResult], round: Int, onList: Set<String>, appVersion: String,
                       copies: Bool, now: Date) -> (orders: [ScriptCopyOrder], lines: [String])
    /// A copy ended; `serial` is its order's; `nextRound` is the number the first round to start after it will have
    /// (Ruling 6). Changes the tracker's own record only, not `seen`.
    mutating func copyEnded(id: String, serial: Int, outcome: ScriptCopyOutcome, nextRound: Int, now: Date) -> [String]
}
enum ScriptUpdateLog {
    static func copying(from: String, to: String) -> String  // "script update: copy 0.13.1 to 0.14.1"
    static func ended(_ o: ScriptCopyOutcome) -> String      // "script update: copy ok" / "… copy failed (exit 1)" / "… copy failed (timed out)" / "… copy failed (no key)"
    static func done(_ read: String) -> String               // "script update: 0.14.1 read, done"
    static func stillOld(_ read: String) -> String           // "script update: 0.13.1 read after the copy, failed"
}
```
**The record per id** (private): a phase (none; copying from `f` under order `s`; sent from `f`, judged from round `k`; waiting since `at`), whether this update's one immediate re-send is used, when its last update was done, and whether its failure is to be shown. **"A failure"** below means: phase waiting since `now`, failure to be shown, line `stillOld(v)`. **"An order"** means: when the result has `answeredAt`, an order to it from `v` with the tracker's next serial `s`, phase copying from `v` under `s`, line `copying(from: v, to: appVersion)`; without `answeredAt`, nothing. **Only three things give the one immediate re-send back (mark it unused): an order from phase none, and a `.keep` or `.tooNew` read. An order from phase waiting (a retry) leaves it as it was**, which is why `twoOlderScriptsInTurnAreBounded` counts 4 orders, not 6.

**Rules of `take`**, per result whose id is in `onList` (ids not on it are forgotten), with `v` its `reportedScriptVersion`: no `v`, nothing changes. Else `versions[id] = v`; with `copies` false, nothing more. `decide(installed: v, builtIn: appVersion)`: `.keep`/`.tooNew` ends any update: phase none, re-send unused, nothing to show; when an update was under way or failed, line `done(v)` and done is `now`. `.replace` by the phase:
- none → a failure when the last done is at most `retryAfter` before `now` (and not after it) (Ruling 7's bound); else an order (re-send unused);
- copying → nothing;
- sent from `f`, judged from `k` → nothing while `round < k`; else `v == f` → a failure; else re-send unused → an order and the re-send is used (Ruling 7); else → a failure;
- waiting since `at` → an order when `now - at >= retryAfter` or `now < at` (Ruling 8); the failure stays to be shown.

**`copyEnded`** counts only when the id's record is copying under the same `serial`; any other call (the record was forgotten, reset by a `.keep`/`.tooNew` read, or is copying under a newer order) changes nothing and logs nothing (Ruling 5). On an id that is copying from `f` under that serial: `.ok` → sent from `f`, judged from `nextRound`; any other → waiting since `now`, failure to be shown; line `ended(outcome)` either way; `seen` does not change. **At the end of every `take`**, `seen.failed` is the ids whose failure is to be shown (Ruling 5).

- [ ] **Step 1: Write the failing tests.** `app = "0.14.1"`, an example app version the tests pass in (not the script's version, which is 0.14.2 on this branch); `copyEnded` in the sketches below takes the serial of the order it ends; `r(_ id:, _ v: String?, at: String? = "192.168.1.20", state: = .ready(signIns: true))` builds `CheckResult.sample` with `reportedScriptVersion: v`, `answeredAt: at`; `t0 = Date(timeIntervalSince1970: 1_800_000_000)`.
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
    // copyEnded(.timedOut) at t0 → ["script update: copy failed (timed out)"] and seen.failed still empty;
    // round at t0+30 reading "0.13.1" → failed ["a"], no order; at t0+599 → no order; at t0+600 → one order and failed
    // still ["a"]; that copy .ok, the next round reads "0.14.1" → failed empty;
    // a fresh failure at t0, then a round at t0-60 (clock set back) → one order
}
@Test func aFailureIsSeenOnlyAtTheNextRound()      // copyEnded(.failed(exitCode: 1)) → seen unchanged; the next take → failed ["a"]
@Test func aNewerScriptClearsTheFailure()          // failed, then a round reads "0.15.0" → failed empty, no order, ever after
@Test func anotherOlderVersionAfterTheCopyIsSentAgainAtOnce() {
    // replaced "0.13.1", ok; round 2 reads "0.14.0" → one order from "0.14.0", failed empty; that copy ok;
    // round 3 reads "0.13.1" → no order, failed ["a"] (the one re-send is used)
}
@Test func somethingThatKeepsPuttingAnOlderScriptBackIsBounded() {
    // rounds 1…61, round n at t0 + 30·(n−1); every order's copy ends .ok at once (nextRound n+1) and the remote then
    // holds "0.14.1"; whenever a round has read "0.14.1", the remote goes back to "0.13.1" before the next round →
    // exactly 3 orders (rounds 1, 23 and 45); seen.failed == ["a"] after round 61 and after at least 55 of the 61 rounds
}
@Test func twoOlderScriptsInTurnAreBounded() {
    // the same rounds; whatever is copied, odd rounds read "0.13.1" and even rounds "0.14.0", every copy .ok at once →
    // exactly 4 orders (rounds 1, 2, 23 and 44); seen.failed == ["a"] after every round from 3 to 61
}
@Test func aMacOffTheListIsForgotten()             // failed ["a"]; round with onList [] → seen == ScriptsSeen()
@Test func aLateCopyEndIsIgnored() {
    // round 1 orders serial s1; round 2 with onList [] forgets "a"; round 3 reading "0.13.1" orders serial s2 ≠ s1;
    // copyEnded(serial: s1, .failed(exitCode: 1)) → no lines, and the next take shows no failure and orders nothing;
    // copyEnded(serial: s2, .ok) → ["script update: copy ok"]. Also: an order, then a round reading "0.14.1" (.keep)
    // while it runs, then its copyEnded(.timedOut) → no lines and no failure at the next take
}
@Test func withoutCopiesOnlyVersionsAreKept()      // copies false: r("a", "0.13.1") → no orders, versions ["a": "0.13.1"]
@Test func theLogLinesHoldVersionsOnly()           // the four functions' exact strings above, ended for each outcome
```
- [ ] **Step 2: Run** `swift test --filter ScriptUpdatesTests` · Expected: FAIL.
- [ ] **Step 3: Implement.** The record is private; the failure to be shown is kept apart from the phase (Ruling 8) and copied into `seen.failed` only by `take` (Ruling 5).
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
In `refreshOnce`: after the list loads, a private `roundsStarted` counter goes up by one and this round's number is its new value; after `keep` (`:151`), `take(…, round:, onList:, appVersion: appScriptVersion, copies: copyScript != nil, now:)`, its lines to `log`; then `scripts` (when it changed) and `menu` (built with `updateFailed: scripts.failed`) are set one after the other with no `await` between, so the menu and the board's sinks see them in the same run of the main actor (Ruling 5); then each order is started in a `Task` of its own (kept by the order's `serial`, so that two copies for one remote Mac, Ruling 5, are both waited for by `copiesEnded`). When a copy ends, its task, on the main actor, calls `copyEnded(id:, serial: order.serial, …, nextRound: roundsStarted + 1, now: now())` with `roundsStarted` **read at that moment, not captured when the copy was ordered** (a round already under way when the copy ended does not judge it, Ruling 6), and logs its lines. It does **not** set `scripts`: a copy's outcome is seen from the next round's end (Ruling 5). `standard()` passes `copyScript: { w, address in await installer.replaceScript(on: w, address: address) }` with `installer = HostInstaller(runner: runner, paths: paths)`.

- [ ] **Step 1: Write the failing tests.** `older(id:)` gathers `CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "attic", name: "Attic"), status: .sampleWithDesk, answeredAt: "192.168.1.20", reportedScriptVersion: "0.13.1")`; `appScriptVersion: "0.14.1"` (an example passed in, as in Task 3); a `Copies` box behind a lock records `(id, address)` and answers queued outcomes.
```swift
@Test func anOlderScriptGetsOneCopyToTheAddressThatAnswered() async {
    // refresh, copiesEnded, refresh: copies == [("attic", "192.168.1.20")]; log contains "script update: copy 0.13.1 to 0.14.1"
}
@Test func nothingIsSentToACurrentOrSilentMac() async   // reported "0.14.1", "0.15.0", and .cantReach with nil: three refreshes → no copy
@Test func aFailedCopyShowsInTheMenuAtTheNextCheck() async {
    // copy answers .failed(exitCode: 1): refresh, copiesEnded → log contains "script update: copy failed (exit 1)",
    // but scripts.failed is still empty and macLines(menu) == ["Attic"]; then refresh → scripts.failed == ["attic"]
    // and macLines(menu) == ["Attic · Needs an update"], both set by that one round
}
@Test func aCopyThatEndsDuringARoundIsJudgedByTheNextOne() async {
    // copy answers .ok; refresh (round 1 orders it, the copy is held); start round 2 with its gather held by a Gate;
    // let the copy end; release round 2's gather reading "0.13.1" → scripts.failed empty, no "read after the copy"
    // line; round 3 reading "0.13.1" → scripts.failed == ["attic"]
}
@Test func theCopyNeverHoldsUpTheMenu() async {
    // a copy gated shut: refresh() returns and checksDone == 1 while the copy waits; a second refresh starts no second copy;
    // open the gate, copiesEnded → one copy in all
}
@Test func theAutomaticUpdateIsOneCopyAndNeverTheAgent() async {
    // the real HostInstaller(runner: FakeRunner ok, paths: .test) as copyScript; refresh, copiesEnded, then three refreshes
    // reading "0.14.1": runner.calls.count == 1; sshTarget == "alex@192.168.1.20"; argv.last hasPrefix
    // "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-";
    // no argument of any call contains "install-agent", "sudo" or "launchctl"; scripts.failed empty; and the menu
    // after every round equals the menu a refresher with no copier builds from the same results (nothing shown
    // when it works)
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
    /// One per remote Mac on the board, in its order, that has a lastScriptVersion (Ruling 11).
    public static func list(_ board: Board) -> [ScriptLine]
}
```
`BoardOnScreen` follows `refresher.$scripts` with a sink of its own, as it follows `$ended` (`BoardOnScreen.swift:116-122`), keeps it in `Inputs` (`:40-49`), and passes it to both `build` calls. **The `$latest` sink at `BoardOnScreen.swift:97-101` makes a fresh `Inputs(…)` and carries every other field over by hand; it must carry `scripts: self.inputs.scripts` too**, or every round resets it to empty.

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
    // copiesEnded → the board's remote Mac has updateFailed false and lastScriptVersion "0.13.1"; refresh → updateFailed
    // true, and the refresher's menu shows "Attic · Needs an update" at the same time (Ruling 5); one more refresh
    // with no change → updateFailed still true (the `$latest` sink carried `scripts` over)
```
- [ ] **Step 2: Run** `swift test --filter "WindowPageTests|ScriptLinesTests|BoardOnScreenTests|BoardModelTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "WindowPageTests|ScriptLinesTests|BoardOnScreenTests|BoardModelTests|EndedDeskPageTests|SampleWindowTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/Board.swift Sources/MacMoshKit/Board/BoardModel.swift Sources/MacMoshKit/Board/BoardOnScreen.swift Sources/MacMoshKit/Board/WindowPage.swift Sources/MacMoshKit/Board/ScriptLines.swift Tests/MacMoshKitTests/WindowPageTests.swift Tests/MacMoshKitTests/ScriptLinesTests.swift Tests/MacMoshKitTests/BoardOnScreenTests.swift Tests/MacMoshKitTests/BoardModelTests.swift && git commit -m "Script update: the page's line and button, and the About lines, from the checks (issue #253)"`

### Task 7: The views

**Files:** Modify `Sources/MacMoshApp/Window/WorkhorseHeader.swift`, `AboutPanel.swift`, `SettingsPageView.swift` (`SettingsMarks` too), `MainWindow.swift` (`WindowMarks` too).

**Interfaces.** Consumes Task 6 and `MenuModel.attentionWords`. `WorkhorseHeader`, right after the headline's `ViewThatFits` and before the hint: `page.updateLine` as `Text(verbatim:)` drawn exactly as the forms' `failureLine` draws a failure (`Sources/MacMoshApp/Window/DeskForms.swift:433-439`): `.font(.system(size: LookSize.bodyFont))`, `.foregroundStyle(LookColor.text(.cannot, on: .ground))`, `.fixedSize(horizontal: false, vertical: true)` (the red that `ResultKind.failed.textRole` gives a failed result, `Sources/MacMoshKit/Board/ResultSlot.swift:11-16`, and Settings gives its notices, `SettingsPageView.swift:59`), with its own identifier `WindowMarks.updateLine = "page.updateLine"` (do not call `failureLine`, which sets the forms' identifier); then `ButtonRow(buttons: [updateButton], run: run)`. `AboutPanel` gains `let scripts: [ScriptLine]`, drawn after the update rows' lines and before the checkbox, each an `HStack(alignment: .firstTextBaseline, spacing: 4)`: the words at `LookSize.secondFont` in `LookColor.text(.secondary, on: .surface)`, identifier `SettingsMarks.aboutScript(id) = "settings.about.script.<id>"`; when `needsUpdate`, `Image(nsImage: MenuMarkImage.image(for: .attention)).resizable().frame(width: 12, height: 12)` with `.accessibilityLabel(Text(verbatim: MenuModel.attentionWords))` and identifier `SettingsMarks.aboutScriptMark(id) = "settings.about.script.<id>.mark"`. `SettingsPageView` gains `let scripts: [ScriptLine]` and passes it on; `MainWindow` passes `scripts: ScriptLine.list(screen.board)`. No other word, help tag or control.

- [ ] **Step 1: The check is the build** (no view tests in this repository; Tasks 4 to 6 pin the behaviour, Task 8 the drawing).
- [ ] **Step 2: Run** `swift build` · Expected: FAIL until every call passes `scripts`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift build` · Expected: success. Then `swift test --filter "SettingsPageTests|AboutSectionTests|WindowPageTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshApp/Window/WorkhorseHeader.swift Sources/MacMoshApp/Window/AboutPanel.swift Sources/MacMoshApp/Window/SettingsPageView.swift Sources/MacMoshApp/Window/MainWindow.swift && git commit -m "Script update: the page's line and the About lines drawn (issue #253)"`

### Task 8: The sample and the pictures

**Files:** Create `Sources/MacMoshKit/Board/SampleScriptUpdate.swift` (inside `#if DEBUG`). Modify `Sources/MacMoshKit/Board/SampleWindow.swift`, `scripts/ci/drive-window.sh`, the header comment of `.github/workflows/menu-pictures.yml`. Test: `SampleWindowTests.swift`.

**Interfaces.** `SampleWindow` gains `scriptUpdate = "window-script-update"`: remote Macs `[SampleSettings.attic, SampleSettings.spare]`, both Ready at every check, Attic's report from `SampleDesks(version: HostScript.version)` and Spare's from `SampleDesks(version: "0.13.1")` through `SampleForms.result(_:desks:)`, which sets `answeredAt` to `SampleForms.answeredAt`, `192.168.1.20`, for both (`SampleForms.swift:16`, `:65`). `refresher()` returns `SampleScriptUpdate.refresher()`: the real `MenuRefresher` with those checks and `copyScript: { w, _ in MenuLog.write("sample script copy: \(w.id)"); return .failed(exitCode: 1) }`, so Spare's copy fails and nothing is sent anywhere; `appScriptVersion` is the default.

`drive-window.sh` gains two functions of its own, placed after `updates_elsewhere_sample`, and `script_update_sample` as the last line of the run list (fails on behaviour, never on looks):
- `script_version_in_repo`: prints `MACMOSH_HOST_VERSION` from `$root/host/macmosh-host` (`sed -n 's/^MACMOSH_HOST_VERSION=\([0-9][0-9.]*\)$/\1/p'`), or fails the check "the script's version is read".
- `script_update_sample`: `since=$(moment)` **before** `start_app` (the copy is ordered in the app's first round, which `start_app` already waits for, so a moment taken after it would miss the line); `start_app window-script-update || return`; `open_window || { stop_app; return; }`; then `clicks_since=$(moment)` (after `open_window`, which opens the menu itself and closes it); `wait_log "$since" "sample script copy: spare" 10`; `click_id sidebar.spare`; `expect_value` `page.headline` `Spare · Ready`, `page.updateLine` `Couldn't update MacMosh's script on Spare.` (10 s: the failure shows from the round after the copy, a second or two later in a sample), and `button.menu.prepare.spare.--pause` `Run the checklist…`; `snap script-update-page`. Before opening the menu: `applog "$clicks_since" | grep -cE "menu opened|menu tracking"` is 0 (the window's clicks opened no menu), as `updates_sample` counts it (`drive-window.sh:2940`). `open_menu`; `max find top "Spare"` reads `Spare · Needs an update` and `max find top "Attic"` reads `Attic`; `snap_screen script-update-menu`; `close_menu`. `click_id sidebar.settings`; `into_view settings.about.script.spare`; `expect_value` `settings.about.script.attic` `Attic: script <V>` and `settings.about.script.spare` `Spare: script 0.13.1`; `wait_id settings.about.script.spare.mark 3`, and `settings.about.script.attic.mark` absent; `snap script-update-about`. From `applog "$since"`: `sample script copy: spare` present and `sample script copy: attic` absent (the stand-in retries only after 600 s, so the run sees one copy); `script update: copy 0.13.1 to <V>` and `script update: copy failed (exit 1)` present. `stop_app`. The function relies only on `start_app`, `open_window` and the other named helpers, and on no window being open or closed at the start beyond what they do, so it also works when every sample starts by waiting for the window that opens at launch (#241).

The pictures, in light (`pictures`) and dark (`window-dark`), on macOS 15 and 26: `<os>-window-window-script-update-NN-script-update-page.png`, `…-script-update-menu.png`, `…-script-update-about.png`. The workflow's header gains one paragraph: `Script update (issue #253): drive-window.sh starts window-script-update (Attic with the app's script, Spare with 0.13.1, whose copy fails in the stand-in) and checks Spare's menu line "Spare · Needs an update", its page's line with Run the checklist… under it, the About lines with the triangle on Spare's only, and that the stand-in copied to Spare once and to Attic never.`

**Existing pictures change.** Every window sample's refresher now keeps the script versions it reads (with no copier, nothing is sent), so every existing picture of Settings > About gains one line per sample Mac, such as `Attic: script 0.12.0` (the version `SampleForms` reports). No check breaks; Gate C tells the owner.

**Where #241 meets this.** The unmerged `feat/241-regular-app` and this plan change these files (from the check's table; "stage B" is #241's planned second part, not built yet):

| File | How the two meet |
|---|---|
| `scripts/ci/drive-window.sh` | #241 rewrites its start and window helpers; this plan only adds two functions and one run-list line, using helpers #241 keeps. A hand merge keeps both. |
| `.github/workflows/menu-pictures.yml` header | Both add a paragraph after the in-app updates one: a trivial conflict. Check #241's 40-minute step limits. |
| `Sources/MacMoshApp/Window/MainWindow.swift` | #241 near `:129-134`, this plan at the page's call (`:68-69`): merges by itself. |
| `Sources/MacMoshKit/Menu/MenuModel.swift` | #241 changes one comment near `:86`, this plan `build` and `entry`: merges by itself. |
| `docs/superpowers/specs/2026-11-23-main-window-design.md` | #241 adds 2 lines near `:131`, this plan one line after the bullet named in Task 9: merges by itself. |
| `Sources/MacMoshKit/Board/SampleWindow.swift` (stage B) | Both add enum cases: an easy hand merge. |
| `Sources/MacMoshApp/Window/SettingsPageView.swift` (stage B) | #241 adds two rows under This Mac; this plan only the About panel's call and one property: easy by hand. |
| `README.md` First use (stage B) | #241 changes step 2; this plan adds a paragraph above step 1: adjacent hunks, easy by hand. |
| `Tests/MacMoshKitTests/SampleWindowTests.swift` (stage B) | Easy by hand. |

This plan never touches `SettingsPage.swift`, `MacMoshApp.swift` or `MenuLog.swift`. **Order:** this plan's pull request is expected to merge first (#241 still has its stage B and a sitting ahead of it). #241 then merges `origin/main`, carries the `script_update_sample` run-list line into its rewritten drive and checks the new sample under its own start; `script_update_sample` is written so that it needs no change for that (above). If #241 should merge first after all, this branch merges `origin/main`, follows any renamed helper, and runs the pictures again before Gate C.

- [ ] **Step 1: Write the failing test** `theScriptUpdateSampleShowsAFailedUpdateBesideACurrentOne`: `SampleRun.named("window-script-update")`'s refresher: `refresh()`, `copiesEnded()`, `refresh()` → `scripts.versions == ["attic": HostScript.version, "spare": "0.13.1"]`, `scripts.failed == ["spare"]`, `macLines(menu)` contains `Spare · Needs an update` and `Attic`. The existing `everySampleNameStartsARun` and `everyOtherSampleHasAStandInForTheSettingsPage` cover the new case.
- [ ] **Step 2: Run** `swift test --filter SampleWindowTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, then `shellcheck scripts/ci/drive-window.sh` and `bash -n scripts/ci/drive-window.sh`.
- [ ] **Step 4: Run** `swift test --filter "SampleWindowTests|SampleMenuTests"` · Expected: PASS; `shellcheck` and `bash -n` print nothing. The drive runs only on GitHub; its table must show every `window-script-update` check as PASS on both macOS versions in both jobs before Gate C.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/SampleScriptUpdate.swift Sources/MacMoshKit/Board/SampleWindow.swift scripts/ci/drive-window.sh .github/workflows/menu-pictures.yml Tests/MacMoshKitTests/SampleWindowTests.swift && git commit -m "Pictures: a remote Mac whose script update failed, beside a current one (issue #253)"`
- [ ] **Step 6 (the coordinator):** after Task 8's commit, push the branch and open it as a draft pull request ("Part of #253"), so the picture runs start before Task 9; Task 9's commit then goes onto the same pull request.

### Task 9: The words outside the app, and the pull request

**Files:** Modify `README.md`, `docs/superpowers/specs/2026-11-23-main-window-design.md` (the line after the bullet that begins "**A newer script with the same protocol leaves a workhorse Ready.**", `:178` on `main` at d19aff0; found by its words, because #241 moves it), `docs/superpowers/specs/2026-12-06-remote-script-update-design.md` (its status line only; its "Notes from planning" section is already there). Test: `ScriptLinesTests.swift`.

**Words.** README: `ScriptUpdateWords.readme`, exactly, as its own paragraph directly under `## First use`, before step 1. Main-window design, a line after that bullet: `Note (2026-12-06, issue #253): the app now also compares the script's version at every check and replaces an older one by itself; see docs/superpowers/specs/2026-12-06-remote-script-update-design.md.` The design's status line gains `Built in pull request <N>.` `docs/first-run.md` is unchanged (it speaks of the script only where `macmosh remove` takes it off, which stays true); the plans that say only the checklist updates the script are records and stay.

- [ ] **Step 1: Write the failing test** `theReadmeHasTheTwoPartsSentenceOnce`, as `UpdateRowsTests.theReadmeHasTheSentenceOnce` (`UpdateRowsTests.swift:41-45`) does, and that it comes after `## First use` and before its `1.`.
- [ ] **Step 2: Run** `swift test --filter ScriptLinesTests` · Expected: FAIL.
- [ ] **Step 3:** Make the three edits.
- [ ] **Step 4: Run** `swift test --filter "ScriptLinesTests|UpdateRowsTests|MarketingPageTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add README.md docs/superpowers/specs/2026-11-23-main-window-design.md docs/superpowers/specs/2026-12-06-remote-script-update-design.md Tests/MacMoshKitTests/ScriptLinesTests.swift && git commit -m "Docs: MacMosh has two parts, in the README (issue #253)"`
- [ ] **Step 6 (the coordinator):** push to the draft pull request of Task 8, and mark it ready for review (body: what a person sees, the hard rules and their tests, the remote command, the picture table, every word, "Closes #253" only after Gate D, until then "Part of #253"); wait on `gh pr checks --watch`. It changes what a person sees, so it waits for the owner (Gate C).

## Gates where work stops and the coordinator asks the owner

Gates A (the owner approves the plan) and B (open points 1 to 4) of the first version are gone: the coordinator approves plans in this project after the check, and decided open points 1 to 4. The letters C and D are kept so that earlier messages still match.

- **Gate C, before the merge: the owner's look** (design section 7). The coordinator posts the six pictures of Task 8 (page, menu and About; light and dark) from both jobs of the pull request's "Menu pictures" run, macOS 26 first, with the run's table showing every `window-script-update` check PASS, and tells him that every existing picture of Settings > About now has script lines too (Task 8). The owner says yes before the merge; a word or placement he changes goes back to the task that owns it.
- **Gate D, the first real run on the owner's own Macs**, in two parts. A release starts only when a version pull request is merged or the owner says "release" (`docs/releasing.md`, section 4, "When it pushes the tag"), so part 1 sits before that pull request.
  - **Part 1, before the version pull request of the release that carries this feature is opened** (also when the owner says "release": part 1 comes first). The coordinator:
    1. confirms that the removal-fix pull request ("What is not planned here", follow-up 1) has merged into `main`, so the release carries script 0.14.3 or later;
    2. shows the owner, on the board, the exact command the app will send to his remote Mac: the pinned string of Global Constraints with a token of the real form (16 lower-case hexadecimal characters, new for each call) and `N` the real byte count of `host/macmosh-host` on `main` at that moment (`wc -c < host/macmosh-host`), and what he will see: nothing to click, the script replaced within about a minute of the new app's start, desks staying open, and the menu, page and About unchanged except the new About lines.
    The version pull request is not opened until both are done.
  - **Part 2, when he installs that release.** His remote Mac has script 0.13.1 and running desks. The coordinator reads; he never runs the checklist, copies a script or reloads anything by hand. Two reads write: each `version` call writes one line whose second field is `version` to `~/.macmosh/host.log` (`host/macmosh-host:2584` on this branch), the one through `macmosh-host.previous` too, and the script trims a `host.log` over 1 MB to its last 2000 lines when it writes (`mm_log`, `host/macmosh-host:36-46`). Every other read changes nothing. Every `tmux` read uses the folders the script itself adds to `PATH` (`host/macmosh-host:13-14`), because a plain ssh command line has no Homebrew folder on it: `env PATH=/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin tmux -u -L macmosh …`, written `T …` below.
    1. **Before he installs it**, on the remote Mac: `~/.macmosh/macmosh-host version` (`0.13.1`); `ls -li ~/.macmosh/` (names, sizes and inode numbers); `ls -l ~/Library/LaunchAgents/io.github.shariqh.macmosh.host.plist` (its time); `T ls` (the desks and their created times); `T display-message -p '#{pid}'` (the desk server's process ID); `T list-windows -a -F '#{session_name} #{window_index} #{window_name}'` (each desk's windows); `tail -n 5 ~/.macmosh/host.log`.
    2. **After he installs it**, on the Mac he sits at: `/usr/bin/log show --last 15m --style compact --predicate 'subsystem == "io.github.shariqh.macmosh"' | grep -E "started|script update:"`. Expected, in order, within about two minutes: `MacMosh <version> started`, `script update: copy 0.13.1 to <S>`, `script update: copy ok`, `script update: <S> read, done`. The `copy ok` line can be missing: when the check that follows reads the new version before the copy's call has returned, that read ends the update and the late end is not logged, so `copy 0.13.1 to <S>` followed by `<S> read, done` is then the whole record and is not a stop (from Task 3's review). With sign-ins on, the menu shows his Mac's name alone; with them off, `<name> · Sign-ins off`, as before this feature.
    3. **On the remote Mac**, the same reads again: `~/.macmosh/macmosh-host version` prints `<S>`; `~/.macmosh/macmosh-host.previous version` prints `0.13.1`; `ls -li ~/.macmosh/` shows `macmosh-host` with a new inode, `macmosh-host.previous` with the old script's inode, and no `macmosh-host.new-*`; the release tag's `host/macmosh-host` compares equal to `~/.macmosh/macmosh-host` (`cmp`); the agent's file has the same time as before; the same desks with the same created times, the same desk server process ID, and the same windows in each desk; `host.log` shows `status` lines after the copy.
    4. **Stop** (change nothing, tell the owner, keep the reads) when: a desk is gone or was made again; a desk's window count changed; the desk server's process ID changed; a `host.log` line after the copy has a second tab-separated field of exactly `install-agent`, `start` or `restart-server` (`awk -F'\t' '$2=="install-agent" || $2=="start" || $2=="restart-server"' ~/.macmosh/host.log`, then compare the times; a plain text match on `start` would also hit `restart-server`); the agent's file changed; the script is missing or `version` fails at any read; the app's log has `copy failed`, `read after the copy, failed`, or, with one saved remote Mac, more than one `script update: copy <from> to` line in the first ten minutes (the `copy ok` line does not count; the lines carry no name, so with a second saved remote Mac on an older script expect one more such line, one per remote Mac with an older script, and no more); a `macmosh-host.new-*` is left; the menu shows `Needs an update`; a MacMosh crash report is in `~/Library/Logs/DiagnosticReports`.
    5. **Record** the run in `docs/build-log.md` (placeholders for every name and address) and on issue #253, which it closes.

## What is not planned here

The regular app (#241) and the disk image (#246); any change to what the remote Mac's script does, to the checklist's steps, words or copy command, or to `macmosh prepare --fix`; the `macmosh` command (it never updates the script by itself); the landing page. Two follow-ups for the coordinator to file:

1. **Removal leaves `.previous` and `.new-<16 hex>` behind** (open point 5), its own small pull request. **It must be merged before the version pull request of the release that carries this feature is opened (Gate D, part 1).** The fix, from the check's report: in the uninstall's `rm -f` list (`host/macmosh-host:2149-2151` on this branch, the list that starts `rm -f "$MACMOSH_HOME/macmosh-host" "$MACMOSH_HOME/macmosh-host.new"`), add `"$MACMOSH_HOME/macmosh-host.previous"` and `"$MACMOSH_HOME"/macmosh-host.new-*` (under bash a pattern that matches nothing stays as written, and `rm -f` ignores it, as the list's existing `.*.tmp` patterns already rely on); raise `MACMOSH_HOST_VERSION` at `:7` from `0.14.2` to `0.14.3` and regenerate `Sources/MacMoshKit/Host/HostScriptSource.swift` with `scripts/embed-host-script.sh`; extend `AgentTests.uninstallLeavesFilesItDidNotCreate` (`Tests/MacMoshHostTests/AgentTests.swift:163-186`) with the two kinds of file, and change the version pin `#expect(version.stdout == "0.14.2\n")` at `Tests/MacMoshHostTests/StatusReportTests.swift:454`. About 3 script lines and 4 test lines.
2. **The checklist's copy can put a cut-off script in place** (the same fault as Review Focus 2, older than this plan; filed as issue #254): its `cat` also sees the end of its input when the ssh call is cut off, and `chmod` and `mv` follow. A byte count like this plan's would fix it, but changes the checklist (design rule 8), so it is its own issue.
