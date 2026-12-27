# Desks on the Mac you sit at (#136): Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Mac you sit at can have desks too: one Settings checkbox, "Desks on this Mac", lists "This Mac" in the menu and the window like a remote Mac, with desks that survive a closed tab, run by the same host script, login agent and `macmosh` tmux socket, with no ssh, no mosh and no key.

**Architecture:** A built-in record `Workhorse.thisMac` (id `@this-mac`, never saved) joins the list through `WorkhorseList` only when asked. Status, desk commands and connect branch on it and run the script directly through `LocalInvocation` (one argument list, no shell string), read only the exit code (`LocalProbe`), and resolve the state with `LocalStateResolver`. Every flow that must never run on this Mac refuses it before building a command, and one sweep test proves no ssh or mosh line is ever built for it. `LocalInstaller` puts the script and the login agent in `Paths.hostHome` in Swift; the existing update tracker keeps it current.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI and AppKit (views only, part 2), bash (the existing host script, unchanged), `/usr/bin/env` (`man env`, macOS 27.3: "-u name If the environment variable name is in the environment, then remove it before processing the remaining options.", read 26 December 2026).

**Spec:** `docs/superpowers/specs/2026-12-14-desks-on-this-mac-design.md`, approved on 15 December 2026 with the recommended answer to every question: 1 (a), 2 (a), 3 (a), 4 (a), and each 5 sub-point's default. It was written at 03ee659; this plan follows `main` at bfd2e2f7 (script 0.17.0, PR #252 merged as dded68f4). Where the two differ, the Rulings below say what is built. One later decision overrides part of the design: MacMosh must not depend on Homebrew (issue #261). That changes question 2 (a) and design task 10, which wait for Open point 1.

## Global Constraints

- **Three pull requests, in this order.** PR A "Part of #136": Tasks 1 to 9 (the design's part 1), branch `feat/136-desks-this-mac-kit`, nothing visible. PR B "Part of #136": Tasks 10a and 10b, branch `feat/136-install-tmux`, built only after Open point 1 is answered and the #261 turn-on PR (`feat/261-11-turn-on`) has merged. PR C: Tasks 11 to 16 (the design's part 2), on a sub-issue of #136 that the coordinator opens when PR A merges (question 1 (a)), branch `feat/<sub-issue>-desks-this-mac-app`, "Part of #<sub-issue>"; Task 15 waits for Open point 2. Task 17 is the owner's sitting after PR C.
- **One builder, one reviewer per task.** Tests first, one commit per task; a change after review is a new commit. Never amend, rebase, reset, stash or force-push. `main` is protected; the coordinator brings a branch up to date with `git merge origin/main`.
- **Commits and pull requests say "Part of #N"**, never "closes", "fixes" or "resolves" followed by an issue number, anywhere in the text. Check `closingIssuesReferences` before a merge.
- **Builds and tests.** Every command as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/136-task<N>-<what>.txt`, reading only the failing tail. Only `swift build` and `swift test --filter "<suites>"`. Every task's verification is three commands: `swift build`; `swift test --filter "<the task's suites>|AppBundleTests"`; and, alone, `swift test --filter ReleaseScriptRulesTests`. A filter that matches nothing exits 0, so read the log for "Test run with" and the suite names. Never the whole suite in one command, never `scripts/check.sh`, never a script under `scripts/ci/`. After a shell-script change: `shellcheck <file>` and `bash -n <file>`, both silent.
- **The host script does not change.** No task edits `host/macmosh-host`: status, `start`, `install-agent` and `uninstall --keep-key` already do what is needed, and the script already searches `$MACMOSH_HOME/tools/bin` for tmux (`host/macmosh-host:15`). If a builder finds a script change is needed, they stop and report; a task that does change it re-embeds it with `scripts/embed-host-script.sh`, raises `MACMOSH_HOST_VERSION` (`host/macmosh-host:7`, 0.17.0 now), and commits both files.
- **No GitHub Actions workflow is added.** Task 14 changes only the header comment of `.github/workflows/menu-pictures.yml`. If any task comes to need a new workflow, before it is built the coordinator checks the maintainer's infrastructure map and updates it in the same work.
- **No third-party dependency.** No Swift package, bundled library or helper app; Apple frameworks and the tools macOS ships only. tmux is the one outside program this feature runs, and only when the box is on. Homebrew is never required (#261): where it is installed MacMosh may use it, as for mosh.
- **Never touch real data.** Tests use `temporaryPaths()` or `Paths.test`, never `Paths.standard()`, `~/.macmosh`, `~/.ssh`, `~/Library/Application Support/MacMosh` or the real `macmosh` tmux socket. The only real tmux runs in Task 9, on the harness's `macmosh-test-*` socket and home folder. No builder or agent starts the app, runs `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux`, `sudo`, `brew` or `gh`, or touches the owner's Macs or servers; Task 17 is for a person.
- No `rm` (move to `~/.Trash`), no inline `bash -c` or `sh -c`, no `kill`/`pkill`/`killall`, no network, no push: a builder commits and stops.
- **No fixture holds a number or name recorded on a real machine.** A new status fixture copies the layout of `Tests/MacMoshKitTests/Fixtures/status/full.txt` with made-up values.
- **Placeholders only:** alex, Attic, Spare, Den, Loft, Shed, 192.168.1.20, example.com, user@example.com, io.example.macmosh; paths as `/Users/alex/...`.
- **Public copy says "remote Mac", never "workhorse"**, and "This Mac" only ever means the Mac you sit at (`docs/superpowers/specs/2026-11-27-remote-mac-wording-design.md:19`). Code identifiers keep `Workhorse`. Apple silicon only; no Intel.
- **Words a person reads.** No new words without the maintainer's approval. Every string a person can read that this plan adds is below, each defined once as a constant and pinned by a test. [D] = fixed word for word by the approved design; [D*] = the design's sentence with the Mac's name put in, or cut to its first sentence, as the design's tables say, or set in the case its site uses for every entry (Ruling 26); [A] = needs approval (Open point 3), built as proposed and merged only once approved.
  - [D] `This Mac` (the record's name); `Desks on this Mac` (the checkbox, 5(c)); `Needs tmux` (state title, so `This Mac · Needs tmux`); `Needs a newer MacMosh`; `MacMosh doesn't do that on This Mac.` (`ThisMac.refusal`); `Couldn't set up MacMosh's script on This Mac.`; `MacMosh's script on This Mac didn't finish within 15 seconds.`; `The desk server on This Mac didn't start.`; `This Mac has no desk named <desk> now. If it was renamed or removed, open it again from the menu.`; `<desk> ended with exit code N.`; `Install tmux…` (2 (a), Open point 1); `Remove MacMosh from this Mac` (3 (a), Open point 2).
  - [D*] `needs tmux` (the repository form's pop-up, lower case by that site's rule, `Board/RepositoryDeskForm.swift:44`); `The script on This Mac stopped with exit code N.`; `This Mac's report doesn't say which windows <desk> has, so MacMosh can't ask which one.`; the clone and window sentences of `DeskFormat.swift:120-121`, `:236`, `:244` cut to their first sentence; `No projects folder is set for This Mac.` (`DeskFormat.swift:91` cut to its first sentence, Ruling 13); `Couldn't update MacMosh's script on This Mac.` (existing `ScriptUpdateWords.couldntUpdate`).
  - [A] the refusal of the name "This Mac" for a remote Mac (5 (b)), proposed: `"This Mac" is the name of the Mac you sit at. Choose another name.` (shown by `macmosh set`, the Settings page and `macmosh add`); the `install-tmux` tab's lines (Open point 1); the remove action's confirmation (Open point 2); the README section (Task 16).

## Review Focus

Five inputs the design implies that no row of its test list exercises, most likely first. Each line names the test added to the owning task.

1. **This Mac is also another Mac's remote Mac**, so both apps share `~/.macmosh`, the socket and the agent. The app never re-installs a present agent, and never puts its script over a newer one written between rounds. Task 7b `theAgentIsNeverReinstalledWhileItIsThere`; Task 7a `aNewerScriptWrittenSinceTheCheckIsKept`.
2. **`~/.macmosh` is a link, a file, or can't be written.** Nothing is written through a link and nothing is left behind; This Mac shows `Needs setting up` with the setup sentence. Task 7a `aLinkInPlaceOfTheFolderIsRefused`, `aFileInPlaceOfTheFolderIsRefused`.
3. **The app or `macmosh` was started from inside a tmux session** (`TMUX`, `TMUX_PANE` set). The script never sees them, so a local attach does not nest and the `macmosh` socket is used. Task 1 `theLocalLineRemovesTmuxsVariables`; Task 9 `theScriptSeesNoneOfTmuxsVariables`.
4. **`MACMOSH_SUPPORT_DIR` is set** (trying the command without real settings). This Mac is never listed and nothing local runs. Task 1 `aNamedSupportFolderHasNoHostHome`; Task 2 `withNoHostHomeThisMacIsNeverListed`; Task 3 `everyLocalPathRefusesWithNoHostHome`.
5. **A saved remote Mac already named "This Mac"** (id `this-mac`). It keeps its name and is found by name before This Mac; `@this-mac` still finds This Mac; its tab records never mix with This Mac's. Task 2 `aRemoteMacNamedThisMacIsFoundFirstByName`; Task 6 `thisMacsTabRecordIsNotARemoteThisMacs`.

## Rulings

Where the design and `main` disagree, or the design is silent; each with what it costs if wrong.

1. **#252 has merged**, so "Part 1 touches none of #252's files" and "new test files only, so `ModelTests` is not touched" no longer bind. Part 1 still shows nothing: `includeThisMac` is false at every call site. New test files are still used in part 1 so each task's filter is one suite. Cost if wrong: none.
2. **The local line removes variables with `/usr/bin/env -u`, not a new runner parameter.** `LocalInvocation.argv` is `["/usr/bin/env", "-u", "TMUX", "-u", "TMUX_PANE", "-u", "TMUX_TMPDIR", "-u", "XDG_CONFIG_HOME", "-u", "MACMOSH_HOOK_DELAY", "MACMOSH_HOME=<hostHome>", "MACMOSH_SOCKET=<socket>", "/bin/bash", "<hostHome>/macmosh-host"] + args`, environment `[:]`. The design's `removing:` parameter would change both runner protocols, their 13 conformers and `ConnectPlan`; this changes none. The design's test row "`removing` drops a variable the app's environment has" becomes Task 9's `theScriptSeesNoneOfTmuxsVariables`, which runs the line with the variables set and reads the environment the child really gets. Nobody sees the difference, so this needs no approval. Cost if wrong: Task 9 fails on a real run, and the design's runner parameter is built instead.
3. **`hostHome` is derived, not set by the test helpers.** `init(supportDir:sshDir:)` gives `sshDir/../.macmosh`, so `temporaryPaths()` and `Paths.test` already get a folder inside their own temporary root. Only `SampleMenu.records` (`Menu/SampleMenu.swift:102`, whose `sshDir` is its support folder) passes `hostHome: nil` explicitly. There are 14 calls of the init outside `Paths.swift`, not 13.
4. **Part 1 never finds This Mac from the command line.** The design says both "`connect`, `desk` and `desks` always find `@this-mac`" (:211) and "In part 1, `includeThisMac` is always false at every call site" (:224). Part 1 passes false everywhere, `folders` included (it looks up through `checkedForDesk`); Task 13 wires 5 (d)'s default. `status` with a name follows `find`, so it finds This Mac whenever `connect` does. Cost if wrong: none visible; part 1 is inert.
5. **The app's tmux look searches `<hostHome>/tools/bin` too**, after Homebrew's folders (`LocalInvocation.tmuxFolders`), as the script does since 0.17.0. Without it a tmux MacMosh put there (for example when this Mac is also a remote Mac) would read `Needs tmux` and `ensure` would never install.
6. **`ensure` drops the design's step 2** (replace an older script). The update tracker already orders a copy for an older header version, also with another protocol (`ScriptUpdates.swift:66`, `ScriptUpdatesTests.anOlderReportFormatCountsToo`); two writers in one round would race. `ensure` does only the first install and `install-agent`. The person sees the same thing either way (an older script is replaced; a failure reads `Needs an update`, the design's own failure row), so this needs no approval.
7. **`LocalInstaller.update` reads the installed version again just before replacing**, and keeps the file unless `HostInstaller.decide` says `.replace`. Another app may have written a newer one since the check.
8. **The first install's file writes are awaited in the round, on their own thread (`awaitOnOwnThread`, #459); `install-agent` runs in a task of its own**, like `startCopy`, because its 30 seconds exceed the round's 20-second budget. The round after a first install shows `Desk server is off` for one round, which the design's failure table already accepts. An `install-agent` failure sets no sentence (the design gives none); the state says enough.
9. **The local resolver has the design's ten rules plus rule 8a** from today's `StateResolver` (`:64-67`, issue 294): another account at the screen with the server down is `.waitingForLogin`. Desk commands then exit 3 with the script's another-account line, so `HostCommandError.anotherAccountAtScreen`, not "Nobody is logged in".
10. **"Needs a newer MacMosh" is a new `SetupProblem.newerScript`**, given only by `LocalStateResolver` for a protocol above `HostStatus.supportedProtocol`. `StatusFormat.title` takes only the state, and the menu line, pill and sidebar read it, so a new case is the one place the design's words can live. `macmosh status --json` gains the reason `newerScript`, as it gains `tmuxMissing`. In the repository pop-up it reads as `.hostScriptOutdated` does today; `Removal.canUninstall` is false for both new cases. The words are the design's; the JSON reason is Open point 4.
11. **The window's time-out test is a predicate.** `WindowActionRunner.swift:382` and `:436` compare `why == HostCommands.noAnswer`; both become `HostCommands.isNoAnswer(why)`, true for the remote sentence and for This Mac's, so a local time-out keeps the "unsure" path.
12. **A missing script during a desk command** (a race; the gate checks status first) is `.remoteFailed(exitCode: 127, stderr: "")`, the code bash itself gives a file it can't find, so it reads `The script on This Mac stopped with exit code 127.` No new words.
13. **Sentences the design did not list:** `.noProjectsFolder` for This Mac keeps its first sentence (its second points at `macmosh set`, which answers "not found"); `.nobodyLoggedIn`, `.anotherAccountAtScreen` and `gitMissing` stay as they are, read with the name This Mac.
14. **This Mac's page shows its desks only** (design part 10): no summary facts and no glance (they name "Lid-closed mode", a switch This Mac never offers), no home line, no checklist. The update row keeps its line `Couldn't update MacMosh's script on This Mac.` but has no `Finish setting up…` button (it runs `prepare`). `thisMacProblem` shows in that same line slot (`WorkhorsePage.updateLine`), so the app's views do not change in part 1.
15. **`WorkhorseBlock.checklist` becomes optional, which touches two more places**: `MenuModel.swift:228-229` (`headlineSubmenu`) and the Not-Ready split in `WindowPage.swift:171-175`, which assumed the checklist is last; the split goes by the checklist's key.
16. **Settings > About lists `This Mac: script X.Y.Z`** like any Mac (`ScriptLine.list`, existing words), and the sidebar gets a This Mac row with its state symbol; no change is made to either.
17. **`macmosh list` prints `This Mac (@this-mac)`** for This Mac, with no address or pairing part (`StatusFormat.listText`); `listJSON` keeps its fields (`mainAddress` empty, `paired` false). No new words.
18. **Question 5 (e)'s two keys are written with a new `WorkhorseStore.updateSettings(_:)`**, a read, change and write under the store's lock, used by the window's two This Mac saves and by the new checkbox. The window's existing `update` seam (#459) keeps running every save on its own thread.
19. **Design task 10 is its own pull request (PR B).** It waited for Open point 1 (answered (a) on 26 December 2026), needs a local tmux writer of about 100 production lines (the architecture circuit breaker), and should not hold up PR A. Design task 12's words go in `README.md`, not `docs/first-run.md`, which is a sitting hand-out (it says "No workhorses yet"). Where the words go is Open point 4.
20. **Question 3 (a)'s put-back is already true**: `ensure` runs only while This Mac is listed, so a script another Mac removed comes back only while the box is on. Nothing in part 1 waits for question 3.
21. **`Install tmux…` sits on This Mac's page, not under its menu line.** Since look step 7 (issue 200) a non-Ready Mac's menu line opens its page and has no submenu (`MenuModel.swift:196-207`); the design's sketch said it "shows content, not exact menu structure". Cost if wrong: one menu entry, in PR B.
22. **`Pairing.pair` refuses This Mac as the design says; `Pairing.add` cannot be given it.** `pair` checks `idOrTarget == Workhorse.thisMacID` first and throws `ThisMacError.notOnThisMac`, before `add` or `store.find`. `add` takes a `user@address`, never a record, so the only This Mac input it can get is the reserved name (5 (b)), which throws `.reservedName`. `Pairing.explain` gains both cases, so `macmosh add --name "This Mac"` and `macmosh pair @this-mac` print the refusal, not "Pairing stopped: reservedName".
23. **The tab title escape stays for This Mac.** `run` skips only `ui.say(plan.intro)` when the intro is empty (design part 7); `ui.say(TabTitle.escape(title))` still names the iTerm2 tab and prints no visible line.
24. **No force-unwrap in connect.** `connect`'s This Mac branch finishes with `ThisMac.refusal` when `LocalInvocation.argv` is nil (no `hostHome`), before the plan, the tab record or any run. `ConnectPlanner.plan` for This Mac uses `LocalInvocation.argv(...) ?? ["/usr/bin/false"]`, unreachable through `connect`, never a remote line, never a crash.
25. **`LocalInstaller.update` with the script gone returns `.failed(exitCode: 1)`** and writes nothing: the design's "the link fails and nothing more is done", checked before `decide` (which gives `.install` for no version). The installed version is read with a new `HostScript.version(in: String)`, which the existing `HostScript.version` then uses. `update`'s file work runs inside `awaitOnOwnThread`, as the first install's does (Ruling 8).
26. **The repository pop-up says `needs tmux`, lower case.** Every word in that pop-up is lower case after the Mac's name (`RepositoryDeskForm.swift:44-55`); the design's "the headline's words" are kept, set in that site's case. No new words, so no approval.
27. **The hint for `.tmuxMissing` and `.newerScript` is nil for every Mac**, as the design's table says for `.tmuxMissing`. No resolver gives a remote Mac either case, so nothing a person sees today changes.
28. **Design work row 7 is two tasks (7a, 7b)**: the installer and its retry rule, then the tracker and refresher wiring. Each is one reviewable commit.
29. **Task 17 follows the owner's rule for sittings**: the sitting's agent runs and reads every command itself on the Mac he sits at; he is asked only for clicks, a log-out and his eyes. That agent is not a builder of this plan and still asks his go-ahead before it starts.

## Open points for the maintainer

1. **What does This Mac need instead of `brew install tmux`?** (replaces question 2 (a).) **Answered on 26 December 2026: (a).** Tasks 10a and 10b now wait only for the #261 turn-on pull request to merge and for the tab lines marked [A] to be approved. The app's own tmux download can serve This Mac with no script change: `ToolPins.tmux` (tmux-builds 3.8a, Apple silicon) and `ToolFetcher` already run on this Mac, and the script already finds, reports and uninstalls a tmux at `~/.macmosh/tools/bin` (`host/macmosh-host:15`, `:2309`). Reused: the pin, the fetcher, `LocalTools`' write-check-rename steps and quarantine check, the `Getting tmux 3.8a from github.com/tmux/tmux-builds.` line. New: a writer into `~/.macmosh/tools` that runs `tmux -V` before the move (Task 10a), the `install-tmux` command and the button (Task 10b). Not planned: updating This Mac's own tmux when the pin moves (there is no checklist on This Mac). Choices:
   - **(a) Chosen.** `Install tmux…` on This Mac's page opens a tab running `macmosh install-tmux --pause`. Where Homebrew is installed it runs `brew install tmux`; otherwise MacMosh gets tmux 3.8a from GitHub and puts it, with its licences, in `~/.macmosh/tools`. This is the rule #261 uses for mosh on this Mac and the remote Mac's tools, and it keeps the turn-on PR's README sentence true: "Where it is installed, MacMosh uses it to install mosh and tmux. Without it, MacMosh gets them itself." Proposed tab lines [A]: `Installing tmux on this Mac with Homebrew: brew install tmux`, `Getting tmux 3.8a from github.com/tmux/tmux-builds.` (existing), `Putting tmux on this Mac.`, `tmux didn't go into place on this Mac, so MacMosh removed it: <reason>.`, and the command's help line `Install tmux on this Mac.`
   - (b) The same button, always MacMosh's own tmux, never Homebrew. One path, but it differs from the rule for mosh.
   - (c) No button: `This Mac · Needs tmux` only (question 2 (b)); the person installs tmux themselves.
   - (d) Ticking the box downloads tmux with no press. Fewest clicks, but it downloads unasked, from a refresh round.
2. **Where does "Remove MacMosh from this Mac" go?** (question 3 (a); Task 15 waits.) The approved answer puts it on This Mac's page, "refused while the box is on", but the page exists only while the box is on, and design part 10 says the page has no Remove. Choices:
   - **(a) Recommended.** A button `Remove MacMosh from this Mac…` in Settings > This Mac under the box, shown only while the box is off and the script is there. After a standard confirmation [A], it runs the script's `uninstall --keep-key` locally. Desks keep running until closed. If this Mac is also another Mac's remote Mac, that Mac then shows `Needs setting up`.
   - (b) On This Mac's page; choosing it unticks the box, then removes.
   - (c) No action (question 3 (c)); the README says how to remove it by hand.
3. **Approve the words marked [A]** in Global Constraints: the name refusal (Task 3), the tab lines (Open point 1), the confirmation (Open point 2) and the README section (Task 16). Each is one constant or one paragraph; PRs A and C are built with the proposals and merge only once they are approved.
4. **Confirm two departures from the approved design that a person can notice.** Both are built as ruled; either answer leaves every task buildable.
   - Ruling 10: `macmosh status --json` reports This Mac's newer-script case as the reason `newerScript`, not `hostScriptOutdated`. **(a) Recommended:** keep `newerScript` (the words a person reads are the design's either way). (b) Report `hostScriptOutdated`: `StatusFormat.reasonName` maps `.newerScript` to it, one line in Task 4.
   - Ruling 19: the desks-on-this-Mac section goes in `README.md`. **(a) Recommended:** README. (b) `docs/first-run.md` as the design said: Task 16 moves its paragraph there.

---

## Part 1 — PR A, "Part of #136": MacMoshKit and the command line only, nothing visible

### Task 1: `Paths.hostHome`, `LocalInvocation`, `LocalProbe`, `LocalLook`

**Files:** Modify `Sources/MacMoshKit/Model/Paths.swift`, `Sources/MacMoshKit/Menu/SampleMenu.swift:102`. Create `Sources/MacMoshKit/Host/LocalInvocation.swift`, `Sources/MacMoshKit/Host/LocalProbe.swift`. Test: create `Tests/MacMoshKitTests/LocalInvocationTests.swift`.

**Interfaces.** Produces:
```swift
extension Paths {
    public var hostHome: URL?                 // stored; ~/.macmosh, the script's folder on this Mac
    public init(supportDir: URL, sshDir: URL) // hostHome = sshDir.deletingLastPathComponent()/.macmosh
    public init(supportDir: URL, sshDir: URL, hostHome: URL?)
    // forHome: hostHome nil when MACMOSH_SUPPORT_DIR is set and not empty
}
public enum LocalInvocation {
    public static let removed = ["TMUX", "TMUX_PANE", "TMUX_TMPDIR", "XDG_CONFIG_HOME", "MACMOSH_HOOK_DELAY"]
    public static let statusTimeLimit: Duration = .seconds(15)
    public static let deskTimeLimit: Duration = .seconds(15)
    public static let installTimeLimit: Duration = .seconds(30)
    public static func scriptFile(_ paths: Paths) -> URL?          // hostHome/macmosh-host
    /// Ruling 2's line; nil when hostHome is nil. `socket` is for the host test only.
    public static func argv(_ paths: Paths, _ args: [String], socket: String = "macmosh") -> [String]?
    /// nil when hostHome is nil or the script file is missing (no exit code is guessed); else the run, stdin nil, env [:].
    public static func run(_ paths: Paths, _ args: [String], runner: CommandRunner, timeout: Duration) async -> CommandResult?
}
public enum LocalProbe {
    /// exit 0 → .ok(stdout:); timedOut → .timedOut; else .remoteFailed(exitCode:stderr:). Never reads stderr's words.
    public static func classify(_ r: CommandResult) -> ProbeOutcome
}
/// What the app looks at on this Mac before the script runs; tests pass stand-ins.
public struct LocalLook: Sendable {
    public var scriptExists: @Sendable (Paths) -> Bool
    public var tmuxPath: @Sendable (Paths) -> String?   // ToolFinder.find("tmux", path: PATH, folders: LocalInvocation.tmuxFolders(paths))
    public static let standard: LocalLook
}
extension LocalInvocation {
    /// Ruling 5: Homebrew's folders, then the script's own; [] when hostHome is nil.
    public static func tmuxFolders(_ paths: Paths) -> [String]
}
```

- [ ] **Step 1: Write the failing tests** (`@Suite struct LocalInvocationTests`).
```swift
let alex = Paths(supportDir: URL(fileURLWithPath: "/Users/alex/Library/Application Support/MacMosh"),
                 sshDir: URL(fileURLWithPath: "/Users/alex/.ssh"))
@Test func hostHomeIsBesideTheSshFolder() { #expect(alex.hostHome?.path == "/Users/alex/.macmosh") }
@Test func aNamedSupportFolderHasNoHostHome() {
    let home = URL(fileURLWithPath: "/Users/alex")
    #expect(Paths.forHome(home, environment: [:]).hostHome?.path == "/Users/alex/.macmosh")
    #expect(Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": "/tmp/x"]).hostHome == nil)
}
@Test func temporaryPathsKeepHostHomeInsideTheirFolder() throws {
    let p = try temporaryPaths()
    #expect(p.hostHome!.path.hasPrefix(p.sshDir.deletingLastPathComponent().path))
}
@Test func theLocalLineIsOneArgumentList() {
    #expect(LocalInvocation.argv(alex, ["desk-new", "Den"]) == [
        "/usr/bin/env", "-u", "TMUX", "-u", "TMUX_PANE", "-u", "TMUX_TMPDIR", "-u", "XDG_CONFIG_HOME",
        "-u", "MACMOSH_HOOK_DELAY", "MACMOSH_HOME=/Users/alex/.macmosh", "MACMOSH_SOCKET=macmosh",
        "/bin/bash", "/Users/alex/.macmosh/macmosh-host", "desk-new", "Den"])
}
@Test func theLocalLineRemovesTmuxsVariables()      // every name in `removed` follows a "-u"; "TMUX" is not in any NAME=value
@Test func aDeskNameIsOneArgumentAsItStands()       // args ["desk-new", "Den; rm -rf ~"] → last element "Den; rm -rf ~"
@Test func withNoHostHomeThereIsNoLocalLine()       // Paths(supportDir:sshDir:hostHome: nil) → argv == nil, run == nil, no runner call
@Test func aMissingScriptRunsNothing() async throws // temporaryPaths, no script file → run(...) == nil; FakeRunner.calls.isEmpty
@Test func aPresentScriptRunsOnceWithNoInput() async throws
    // script file written in hostHome → one call, argv as above, stdin == nil, environment == [:], timeout == .seconds(15)
@Test(arguments: [(FakeRunner.ok("x"), ProbeOutcome.ok(stdout: "x")),
                  (FakeRunner.failed(4, stderr: "Connection refused"), .remoteFailed(exitCode: 4, stderr: "Connection refused")),
                  (FakeRunner.failed(255, stderr: "ssh: connect"), .remoteFailed(exitCode: 255, stderr: "ssh: connect")),
                  (CommandResult(exitCode: 0, stdout: "", stderr: "", timedOut: true), .timedOut)])
func theLocalProbeReadsOnlyTheExitCode(_ r: CommandResult, _ o: ProbeOutcome) { #expect(LocalProbe.classify(r) == o) }
@Test func tmuxIsLookedForInHomebrewsFoldersThenTheScripts() throws
    // LocalInvocation.tmuxFolders(p) == ["/opt/homebrew/bin", "/usr/local/bin", p.hostHome!.path + "/tools/bin"]; hostHome nil → []
@Test func theTimeLimitsAreTheRemoteOnes() {
    #expect(LocalInvocation.statusTimeLimit == .seconds(15) && LocalInvocation.deskTimeLimit == .seconds(15)
            && LocalInvocation.installTimeLimit == .seconds(30))
}
```
- [ ] **Step 2: Run** `swift test --filter LocalInvocationTests` · Expected: FAIL (no `hostHome`, no `LocalInvocation`).
- [ ] **Step 3: Implement** the Interfaces. `SampleMenu.records` passes `hostHome: nil`. `run` checks the file with `FileManager.fileExists` and calls `runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil, timeout:)`.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "LocalInvocationTests|ModelTests|SampleWindowTests|SampleMenuTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: the script's folder and its local line (Part of #136)`.

### Task 2: The record, the list, the store's filter, the look-ups

**Files:** Create `Sources/MacMoshKit/Model/ThisMac.swift`, `Sources/MacMoshKit/Model/WorkhorseList.swift`. Modify `Sources/MacMoshKit/Model/Workhorse.swift:7` (comment), `Sources/MacMoshKit/Model/WorkhorseStore.swift` (`readList` `:111-125`, `writeList` `:127-137`), `Sources/MacMoshKit/Format/StatusFormat.swift:271-274` (`listText`), `Sources/MacMoshKit/Board/WindowActionRunner.swift` (`saved` `:501-504`, `repositoryDeskForm` `:203-209`), `Sources/MacMoshKit/Menu/MenuRefresher.swift:380`, `Sources/macmosh/{ConnectCommand.swift:13,DeskCommand.swift:11,DesksCommand.swift:21,StatusCommand.swift:22,ListCommand.swift:16}`. Test: create `Tests/MacMoshKitTests/ThisMacTests.swift`.

**Interfaces.** Produces:
```swift
extension Workhorse {
    public static let thisMacID = "@this-mac"            // makeID can't make it (a-z, 0-9, "-" only)
    public static let thisMacName = "This Mac"
    /// Never saved. user = `user`, mainAddress "", hostKey "", mode .ssh, paired false; projectsFolder and
    /// lastDeskCommand from `settings` (Task 11 adds the keys; until then nil).
    public static func thisMac(user: String = NSUserName(), settings: AppSettings = AppSettings()) -> Workhorse
    public var isThisMac: Bool { get }                   // id == thisMacID
}
public enum ThisMac {
    public static let refusal = "MacMosh doesn't do that on This Mac."
    public static func isReservedName(_ name: String) -> Bool   // trimmed, case-insensitive == "This Mac" (Task 3)
}
public enum ThisMacError: Error, Equatable { case notOnThisMac, reservedName }
public enum WorkhorseList {
    /// The saved list, then This Mac last when `includeThisMac` and paths.hostHome != nil.
    public static func load(_ store: WorkhorseStore, includeThisMac: Bool) throws -> [Workhorse]
    /// `@this-mac` first (when included), then store.find, then the name "This Mac" (when included).
    /// Any store error but `.notFound` is thrown as it is.
    public static func find(_ store: WorkhorseStore, includeThisMac: Bool, _ idOrName: String) throws -> Workhorse
}
```
Every call site in the Files list switches to `WorkhorseList` with `includeThisMac: false` (Ruling 4); `checkedForDesk` covers `desk` and `folders`. `SetCommand`, `SettingsRunner` and `findForRecovery` keep `store.find`/`store.load`. `WindowActionRunner` gains `var includeThisMac: @Sendable () -> Bool = { false }`, read by `saved` and `repositoryDeskForm`.

- [ ] **Step 1: Write the failing tests** (`@Suite struct ThisMacTests`, all on `temporaryPaths()`).
```swift
@Test func theRecordIsBuiltInCode() {
    let m = Workhorse.thisMac(user: "alex")
    #expect(m.id == "@this-mac" && m.name == "This Mac" && m.user == "alex" && m.mainAddress == ""
            && m.hostKey == "" && m.mode == .ssh && m.isThisMac)
    #expect(Workhorse.makeID(from: "@this-mac", existing: []) != "@this-mac")
    #expect(TabCommand.isSafe("@this-mac"))   // the tab line accepts the id (Terminal/TabCommand.swift:39-48)
}
@Test func theListAddsThisMacLastOnlyWhenAsked() throws
    // saved [Attic, Spare] → load(false).map(\.id) == ["attic", "spare"]; load(true).map(\.id) == ["attic", "spare", "@this-mac"]
@Test func withNoHostHomeThisMacIsNeverListed() throws
    // Paths(..., hostHome: nil): load(true) has no "@this-mac"; find(true, "@this-mac") throws StoreError.notFound
@Test func findMatchesTheIdThenTheSavedListThenTheName() throws
    // find(true, "@this-mac").isThisMac; find(true, "This Mac").isThisMac; find(true, "this mac").isThisMac; find(true, "attic").id == "attic"
@Test func aRemoteMacNamedThisMacIsFoundFirstByName() throws
    // saved Workhorse.sample(id: "this-mac", name: "This Mac"): find(true, "This Mac").id == "this-mac";
    // find(true, "this-mac").id == "this-mac"; find(true, "@this-mac").isThisMac
@Test func thisMacIsNeverFoundWhenNotIncluded() throws  // find(false, "@this-mac") and find(false, "This Mac") throw .notFound
@Test func theIdStillWorksWithADamagedList() throws
    // workhorses.json = "{" → find(true, "@this-mac").isThisMac; find(true, "This Mac") throws StoreError.unreadable
@Test func theStoreNeverWritesTheReservedId() throws
    // upsert(thisMac), save([attic, thisMac]), update(id: "@this-mac"){…}, remove(id: "@this-mac"):
    // workhorses.json never contains "@this-mac"; update/remove of it throw .notFound
@Test func theStoreSkipsTheReservedIdInAFile() throws
    // a hand-written workhorses.json holding attic and "@this-mac" → load().map(\.id) == ["attic"]; find("@this-mac") throws .notFound;
    // known_hosts written from the list has no line for it
@Test func theListLineForThisMacIsItsNameAndId() {
    #expect(StatusFormat.listText([.thisMac(user: "alex")]).contains("This Mac (@this-mac)"))
    #expect(!StatusFormat.listText([.thisMac(user: "alex")]).contains("alex@"))
}
```
- [ ] **Step 2: Run** `swift test --filter ThisMacTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the Interfaces. `readList` drops any record whose id is `Workhorse.thisMacID`; `writeList` drops it before writing both files. Comment on `Workhorse.id` gains: `"@this-mac" is reserved for This Mac, built in code and never saved`.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "ThisMacTests|WorkhorseStoreTests|StatusFormatTests|WindowActionRunnerTests|MenuRefresherTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: the built-in record and the list that can hold it (Part of #136)`.

### Task 3: Paths that refuse This Mac; the sweep test; the reserved name

**Files:** Modify `Sources/MacMoshKit/Setup/Removal.swift:75`, `Setup/PowerFlow.swift:27`, `Setup/Pairing.swift` (`add` `:57`, `pair` `:85`, the ComputerName rename `:127`, `explain` `:199-233`), `Connect/Recovery.swift` (`unlock` `:63`, `restart` `:158`, `screen` `:242`, `screenSharingURL` `:224`), `Setup/Checklist.swift` (`run(for:)` `:228`, `applyAutomaticFixes` `:297`, `restartDeskServer` `:500`, `installHomebrew` `:536`), `Host/HostInstaller.swift` (`install` `:142`, `replaceScript` `:159`), `Setup/WorkhorseSetting.swift:26` (`name`), `Format/StatusFormat.swift` (`storeMessage`: `ThisMacError`). Test: create `Tests/MacMoshKitTests/ThisMacSweepTests.swift`.

**Interfaces.** Consumes Task 2's `Workhorse.thisMac`, `ThisMac.refusal`, `ThisMacError`, `ThisMac.isReservedName`. Each flow tests `w.isThisMac` on its first line, before any key check or runner call:

| Flow | Refusal |
|---|---|
| `Removal.remove` (also with `forgetOnly`) | throws `ThisMacError.notOnThisMac` |
| `PowerFlow.power`; `Recovery.unlock`, `restart`, `screen` | `ui.finish(1, reason: ThisMac.refusal)` |
| `Pairing.pair("@this-mac", …)` | throws `ThisMacError.notOnThisMac` (Ruling 22) |
| `Pairing.add(target:name:)` with a reserved name | throws `ThisMacError.reservedName`; the ComputerName rename skips a reserved name silently |
| `Recovery.screenSharingURL` | nil |
| `Checklist.run(for:)`, `applyAutomaticFixes` | `[]` |
| `Checklist.restartDeskServer` | false |
| `Checklist.installHomebrew` | 1 |
| `HostInstaller.install` | throws `ThisMacError.notOnThisMac` |
| `HostInstaller.replaceScript` | `.failed(exitCode: 1)` |
| `WorkhorseSetting.apply(key: "name")` with a reserved name | throws `SettingError.badValue(key: "name", message: ThisMac.reservedNameRefusal)` |

`ThisMac.reservedNameRefusal = "\"This Mac\" is the name of the Mac you sit at. Choose another name."` [A]; `storeMessage(ThisMacError.reservedName)` and `Pairing.explain(ThisMacError.reservedName, target:)` give it; `storeMessage(.notOnThisMac)` and `explain(.notOnThisMac, …)` give `ThisMac.refusal`. `CheckResult.sample` takes the state first, unlabelled: `.sample(state, workhorse: m)` (`Tests/MacMoshKitTests/Support/StatusSamples.swift:30`); Tasks 4 and 8 use the same form. `Recovery.unlockArgv`, `restartArgv` and `Pairing.copyIDArgv` are pure builders reached only through refused flows, so the sweep calls the flows, not them.

- [ ] **Step 1: Write the failing tests** (`@Suite struct ThisMacSweepTests`). Shared helper, used by Tasks 4 to 7 too:
```swift
/// True when an argv's program is ssh, ssh-keyscan, ssh-copy-id, mosh or mosh-client.
func isRemoteLine(_ argv: [String]) -> Bool {
    let tool = (argv.first.map { ($0 as NSString).lastPathComponent }) ?? ""
    return tool.hasPrefix("ssh") || tool.hasPrefix("mosh")
}
@Test func removeRefusesBeforeAnything() async throws
    // Removal(...).remove(.thisMac(user: "alex"), forgetOnly: false, ui:) and forgetOnly: true → throw .notOnThisMac;
    // FakeRunner.calls.isEmpty; workhorses.json unchanged
@Test func powerUnlockRestartAndScreenFinishWithTheRefusal() async
    // each returns 1; the interaction's finish reason == "MacMosh doesn't do that on This Mac."; no runner call
@Test func screenSharingHasNoAddressForThisMac()   // Recovery.screenSharingURL(for: .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"))) == nil
@Test func theChecklistDoesNothingForThisMac() async
    // run(for:) == [], applyAutomaticFixes == [], restartDeskServer == false, installHomebrew == 1; no runner call
@Test func theRemoteInstallerRefusesThisMac() async
    // install(on:address: "") throws .notOnThisMac; replaceScript(on:address: "") == .failed(exitCode: 1); no runner call
@Test func pairingRefusesTheNameThisMac() async
    // add(target: "alex@192.168.1.20", name: "This Mac") and name: " this mac " throw ThisMacError.reservedName before
    // HostKeys.route runs (no runner call); pair("@this-mac", …) throws ThisMacError.notOnThisMac, no runner call;
    // Pairing.explain of each gives its sentence, never "Pairing stopped:"
@Test func aRemoteMacCantBeRenamedThisMac() throws
    // apply(key: "name", value: "This Mac", to: &w) throws .badValue(key: "name",
    //   message: "\"This Mac\" is the name of the Mac you sit at. Choose another name."); w.name unchanged
@Test func aRemoteMacAlreadyNamedThisMacKeepsItsName() throws   // store holding name "This Mac": load() still has it
@Test func everyLocalPathRefusesWithNoHostHome() async
    // with Paths(..., hostHome: nil) the same flows refuse the same way (no local fallback to ~/.macmosh)
@Test func noFlowBuildsARemoteLineForThisMac() async
    // runs every flow above with a FakeRunner and a FakeInteractive; every recorded argv: !isRemoteLine
```
- [ ] **Step 2: Run** `swift test --filter ThisMacSweepTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the table. No `assert` or `precondition`.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "ThisMacSweepTests|RemovalTests|PowerTests|PairingTests|RecoveryTests|ChecklistTests|HostInstallerTests|SetTests|StatusFormatTests|SettingsPageTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS. (`WorkhorseSetting.apply` is tested in `SetTests` and reached from `SettingsPage.swift:263`; read the log for each suite name.)
- [ ] **Step 5: Commit** `This Mac: every remote-only flow refuses it, and the sweep test (Part of #136)`.

### Task 4: Status for This Mac

**Files:** Create `Sources/MacMoshKit/Status/LocalStateResolver.swift`. Modify `Status/WorkhorseState.swift:4-17` (`SetupProblem`), `Status/StatusChecker.swift` (`init` `:44-50`, `check` `:59`), `Format/StatusFormat.swift` (`title` `:39-46`, `hint` `:90-97`), `Board/RepositoryDeskForm.swift:140-148`, `Setup/Removal.swift:176-187`. Test: create `Tests/MacMoshKitTests/LocalStateResolverTests.swift`, `Tests/MacMoshKitTests/Fixtures/status/no-tmux.txt` (layout of `full.txt`, made-up values, `tool\ttmux\t-\t-`); add to `ThisMacSweepTests`; extend `WindowNotReadyTests.swift:19-20` and `RepositoryDeskFormTests.everyStateThatCantBeChosenHasShortWords`.

**Interfaces.** Consumes Task 1's `LocalInvocation`, `LocalProbe`, `LocalLook`. Produces:
```swift
public enum SetupProblem { /* existing */ case tmuxMissing, newerScript }
public enum LocalStateResolver {
    /// Design part 5's rules in order, with rule 8a (Ruling 9); the first that matches wins.
    public static func resolve(scriptExists: Bool, tmuxFound: Bool, outcome: ProbeOutcome?,
                               report: Result<HostStatus, HostStatusError>?) -> WorkhorseState   // as StateResolver.resolve's `status:`
}
extension StatusChecker {
    public init(runner: CommandRunner, paths: Paths, hints: HintsProvider,
                now: @escaping @Sendable () -> Date = Date.init, look: LocalLook = .standard)
}
```
`check(w)` for `w.isThisMac` returns before the key check: one local `status` run (`statusTimeLimit`, 15 s) when the script exists, `ProbeSet()` empty, `answeredAt` nil, `homeReachable` nil, `reportedScriptVersion` from `HostStatus.headerVersion` of the `.ok` text, and the record not changed by the report (`copy` skipped).

Rules (exact): 1 script missing and no tmux → `.notSetUp(.tmuxMissing)`; 2 script missing → `.notSetUp(.hostScriptMissing)`; 3 timed out → `.notSetUp(.unreadableReport)`; 4 exit 126 or 127 → `.notSetUp(.hostScriptMissing)`; 5 `.unsupportedProtocol(n)`: n > `HostStatus.supportedProtocol` → `.notSetUp(.newerScript)`, else `.notSetUp(.hostScriptOutdated)`; 6 any other parse error or non-zero exit → `.notSetUp(.unreadableReport)`; 7 no tmux record with a path → `.notSetUp(.tmuxMissing)`; 8 `consoleUser == nil` → `.waitingForLogin`; 8a `consoleIsAnotherAccount && !serverUp` → `.waitingForLogin`; 9 `!serverUp` → `.notSetUp(.deskServerDown)`; 10 `.ready(signIns: signIns == .yes)`.

Wording sites: `title(.notSetUp(.tmuxMissing)) == "Needs tmux"`, `title(.notSetUp(.newerScript)) == "Needs a newer MacMosh"`; `hint` is nil for every `.notSetUp` when `r.workhorse.isThisMac`, and nil for `.tmuxMissing` and `.newerScript` on any Mac (Ruling 27); `RepositoryDeskForm`: `.tmuxMissing` → `"needs tmux"` (Ruling 26), `.newerScript` → the word `.hostScriptOutdated` has; `Removal.canUninstall`: false for both.

- [ ] **Step 1: Write the failing tests.**
```swift
// LocalStateResolverTests (pure; reports built in code or from Fixtures/status)
@Test func noScriptAndNoTmuxNeedsTmux() { #expect(resolve(scriptExists: false, tmuxFound: false, outcome: nil, report: nil) == .notSetUp(.tmuxMissing)) }
@Test func noScriptNeedsSettingUp()      // tmuxFound: true → .notSetUp(.hostScriptMissing)
@Test func aTimeOutIsAnUnreadableReportNeverCantReach()   // .timedOut → .notSetUp(.unreadableReport)
@Test(arguments: [126, 127]) func aScriptThatCantRunIsMissing(_ code: Int32)  // .remoteFailed(code, "") → .hostScriptMissing
@Test func anotherProtocolAboveIsNewerAndBelowIsOutdated()
    // .unsupportedProtocol(supportedProtocol + 1) → .newerScript; .unsupportedProtocol(0) → .hostScriptOutdated
@Test func anyOtherFailureIsUnreadable()  // .truncated, .noHeader, .remoteFailed(2, "x") → .unreadableReport
@Test func aReportWithNoTmuxPathNeedsTmuxBeforeLoginOrServer()
    // fixture no-tmux.txt (server down, console user set) → .tmuxMissing, not .deskServerDown; same with no console user
@Test func noConsoleUserIsWaitingForLogin()
@Test func anotherAccountWithTheServerDownIsWaitingForLogin()   // rule 8a
@Test func theServerDownIsDeskServerOff()
@Test func otherwiseReadyWithSignInsAsReported()   // signIns .yes → .ready(true); .no → .ready(false)
@Test func theAppsLookDecidesOnlyBeforeTheScriptExists()  // scriptExists true, tmuxFound false, report with a tmux path → .ready(...)
// StatusCheckerTests-style, in ThisMacSweepTests
@Test func thisMacIsOneLocalRunWithNoKeyCheck() async throws
    // temporaryPaths with no key file, script present: one call, isRemoteLine false, timeout == .seconds(15),
    // answeredAt == nil, probes == ProbeSet(); the report's home address is not copied into r.workhorse
@Test func thisMacsCheckKeepsTheHeaderVersion() async   // "macmosh-host\t2\t0.18.0\nend\n" → .newerScript, reportedScriptVersion "0.18.0"
@Test func theWordsForTheNewProblems() {
    #expect(StatusFormat.headline(.sample(.notSetUp(.tmuxMissing), workhorse: .thisMac(user: "alex"))) == "This Mac · Needs tmux")
    #expect(StatusFormat.title(.notSetUp(.newerScript)) == "Needs a newer MacMosh")
    #expect(StatusFormat.reasonName(.notSetUp(.tmuxMissing)) == "tmuxMissing")
}
@Test func thisMacHasNoRunHint()   // hint(...) == nil for .hostScriptMissing, .hostScriptOutdated, .deskServerDown, .unreadableReport on This Mac;
                                   // a remote Mac's hints unchanged ("Run: macmosh prepare attic --fix")
@Test func neitherNewProblemCanUninstall()  // Removal.canUninstall(.notSetUp(.tmuxMissing)) == false, (.newerScript) == false
// RepositoryDeskFormTests.everyStateThatCantBeChosenHasShortWords gains:
#expect(why(.notSetUp(.tmuxMissing)) == "needs tmux")
// WindowNotReadyTests: notReadyChecks' problem list (:19) gains .tmuxMissing and .newerScript; eachStatesSentenceInTheWindow gains
(.notSetUp(.tmuxMissing), "Attic · Needs tmux."), (.notSetUp(.newerScript), "Attic · Needs a newer MacMosh."),
```
- [ ] **Step 2: Run** `swift test --filter "LocalStateResolverTests|ThisMacSweepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** the Interfaces and the rules. The four exhaustive switches over `SetupProblem` (`StatusFormat` twice, `RepositoryDeskForm`, `Removal`) are the only build breaks.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "LocalStateResolverTests|ThisMacSweepTests|StatusCheckerTests|StateResolverTests|StatusFormatTests|RepositoryDeskFormTests|WindowNotReadyTests|RemovalTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: its status from the script run on this Mac (Part of #136)`.

### Task 5: Desk commands and their sentences

**Files:** Modify `Sources/MacMoshKit/Host/HostCommands.swift` (`call` `:154-163`, `noAnswer` `:167`, `error(for:)` `:169`, `scriptMessage` `:208-215`), `Format/DeskFormat.swift` (`:49`, `:91`, `:97`, `:116-122`, `:233-237`, `:241-245`, `:252-254`), `Host/DeskFlow.swift` (`askWindow` `:359-360` passes the workhorse), `Board/WindowActionRunner.swift:382`, `:436`. Test: create `Tests/MacMoshKitTests/ThisMacDeskTests.swift`; add to `ThisMacSweepTests`.

**Interfaces.** Produces:
```swift
extension HostCommands {
    public static func noAnswer(for w: Workhorse) -> String  // This Mac: "MacMosh's script on This Mac didn't finish within 15 seconds."; else `noAnswer`
    public static func isNoAnswer(_ why: String) -> Bool     // true for either sentence
}
extension DeskFormat {
    static func noWindowIDs(_ desk: DeskName, on w: Workhorse) -> String   // was noWindowIDs(_:); a remote Mac's words unchanged
}
```
`call` for This Mac: no key check, `LocalInvocation.run(paths, arguments, runner:, timeout: deskTimeLimit)`, `LocalProbe.classify`; a nil run (missing script) is `.remoteFailed(exitCode: 127, stderr: "")` (Ruling 12). `error(for:)` and `scriptMessage` take the workhorse; for This Mac `scriptMessage` reads `The script on This Mac stopped with exit code N.` and `.timedOut` gives `noAnswer(for:)`. `DeskFlow` is unchanged (`gate` passes `""` for This Mac, never used). `DeskFormat` sentences for This Mac, by the design's part 6 table and Ruling 13.

- [ ] **Step 1: Write the failing tests** (`@Suite struct ThisMacDeskTests`; `m = Workhorse.thisMac(user: "alex")`, script present in `temporaryPaths()`).
```swift
@Test func aDeskCommandIsTheLocalLineWithNoInput() async throws
    // newDesk(on: m, address: "", name: Den, folder: "/Users/alex/Projects/Den", reopen: false, …) → one call; argv ends with
    // ["/bin/bash", hostHome + "/macmosh-host"] + HostCommands.newDeskArguments(the same values);
    // stdin == nil; timeout == .seconds(15); no key file needed
@Test func theScriptsOwnExitCodesMapAsForARemoteMac() async
    // 4 → .noSuchDesk, 5 → .serverDidNotStart, 6 → .badInput, 7 → .alreadyExists, 3 + anotherAccountLine → .anotherAccountAtScreen
@Test func aLocalTimeOutNamesThisMac() async
    // timedOut → .failed(exitCode: 255, message: "MacMosh's script on This Mac didn't finish within 15 seconds.")
@Test func bothTimeOutSentencesCountAsNoAnswer() {
    #expect(HostCommands.isNoAnswer(HostCommands.noAnswer))
    #expect(HostCommands.isNoAnswer("MacMosh's script on This Mac didn't finish within 15 seconds."))
    #expect(!HostCommands.isNoAnswer("The desk server on This Mac didn't start."))
}
@Test func anUnknownExitNamesThisMac()  // 12 with "" → "The script on This Mac stopped with exit code 12."; remote: "...on the remote Mac..." unchanged
@Test func aMissingScriptIsExit127()    // no script file → message "The script on This Mac stopped with exit code 127."; no runner call
@Test func thisMacsSentencesHaveNoCommandAdvice() {
    #expect(DeskFormat.message(.serverDidNotStart, for: m, wording: .window) == "The desk server on This Mac didn't start.")
    #expect(DeskFormat.message(.serverDidNotStart, for: m, wording: .terminal) == "The desk server on This Mac didn't start.")
    // cloneNeedsNewerScript, nameWindowNeedsNewerScript, firstWindowNeedsNewerScript: first sentence only, no "macmosh prepare", no "checklist"
    // noWindowIDs: "This Mac's report doesn't say which windows Den has, so MacMosh can't ask which one."
    // .noProjectsFolder terminal: "No projects folder is set for This Mac."
}
@Test func aRemoteMacsSentencesAreUnchanged()  // the same calls for .sample(name: "Attic") equal today's strings
@Test func aLocalTimeOutStaysUnsureInTheWindow() async
    // WindowActionRunner with a timed-out local name-window call: the result is the "unsure" one, as WindowActionRunnerTests' remote case
// ThisMacSweepTests
@Test func noDeskCommandBuildsARemoteLine() async  // list, new, remove, rename, name-window, folders for This Mac: !isRemoteLine
```
(`DeskFormat.message`'s exact parameter labels are the ones at `DeskFormat.swift:39` and `:82`; the builder copies them.)
- [ ] **Step 2: Run** `swift test --filter "ThisMacDeskTests|ThisMacSweepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** the Interfaces; `WindowActionRunner` `:382` and `:436` use `isNoAnswer`.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "ThisMacDeskTests|ThisMacSweepTests|HostCommandsTests|DeskFormatWindowTests|NameWindowFlowTests|FirstWindowTests|WindowActionRunnerTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: desk commands run its script directly (Part of #136)`.

### Task 6: Connect

**Files:** Modify `Sources/MacMoshKit/Connect/ConnectRunner.swift` (`run` `:41-68`, `ui.say` `:45`, `reason` `:73-83`, `connect` `:107-179`), `Connect/ConnectPlanner.swift:36-51`. Test: create `Tests/MacMoshKitTests/ThisMacConnectTests.swift`; add to `ThisMacSweepTests`. Build after the #261 turn-on PR if it has merged (it edits `ConnectPlanner.swift`'s header and `ConnectTests.swift:31-48`); otherwise expect a small merge. Leave whichever version of the pinned mosh test is on `main` as it is.

**Interfaces.** `ConnectPlanner.plan` for `w.isThisMac`, whatever `mode` and `address`: `ConnectPlan(argv: LocalInvocation.argv(paths, ["attach"] + (tab?.attachArguments ?? []) + DeskArguments.script(desk.value)) ?? ["/usr/bin/false"], environment: [:], retryOnDrop: false, intro: "")` (Ruling 24). `connect` branches after the `mayConnect` guard (`:112-115`) and before the mode, the Tabs lines, `findMosh` and the "Install mosh now?" question (`:117-156`): with `paths.hostHome` nil it returns `ui.finish(1, reason: ThisMac.refusal)` at once; otherwise the tab record and label are made as for a remote Mac. `run` skips `ui.say(plan.intro)` when the intro is empty and still says `TabTitle.escape(title)` (Ruling 23). `reason(for:tool:desk:workhorse:)`: for This Mac, 4 → `This Mac has no desk named <desk> now. If it was renamed or removed, open it again from the menu.`; any other non-zero code (255 included) → `<desk> ended with exit code N.`

- [ ] **Step 1: Write the failing tests** (`@Suite struct ThisMacConnectTests`, helpers as `ConnectTests.swift:24-27`, `:300-305`).
```swift
@Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
func thisMacAttachesLocallyWhateverTheMode(_ mode: ConnectionMode) async
    // ready This Mac, findMosh returns nil, installMosh records calls: one runAttached argv == LocalInvocation.argv(p, ["attach", "Den"]);
    // no "Tabs mode…" line, no "mosh isn't installed" line, no "Install mosh now?" question, installMosh never called
@Test func theTabPrintsNothingBeforeTheDesk() async  // said lines before the attach == [TabTitle.escape("Den")]: no intro, no blank line
@Test func aWindowOptionIsPassedOnLocally() async    // tab label "Loft" → argv contains the same attachArguments as the remote plan, then "Den"
@Test func exit4NamesThisMac() async
    // runAttached returns 4 → finish reason "This Mac has no desk named Den now. If it was renamed or removed, open it again from the menu."
@Test(arguments: [Int32(1), 255]) func anotherCodeNamesTheDesk(_ code: Int32) async  // → "Den ended with exit code \(code)."
@Test func aRemoteTabStillSaysItsIntro() async   // .sample(name: "Attic") over mosh: the mosh intro line is said, unchanged
@Test func thisMacsTabRecordIsNotARemoteThisMacs() async
    // records for This Mac and for a saved Workhorse.sample(id: "this-mac", name: "This Mac") have workhorse "@this-mac" and "this-mac"
// ThisMacSweepTests
@Test func connectBuildsNoRemoteLineForThisMac() async  // every runAttached argv and runner argv: !isRemoteLine
// everyLocalPathRefusesWithNoHostHome gains: connect for This Mac with hostHome nil → finish reason ThisMac.refusal,
// no runAttached call, no tab record written
```
- [ ] **Step 2: Run** `swift test --filter "ThisMacConnectTests|ThisMacSweepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** as above.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "ThisMacConnectTests|ThisMacSweepTests|ConnectTests|ConnectTabTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: a desk opens with a plain local attach (Part of #136)`.

### Task 7a: The installer for this Mac

**Files:** Create `Sources/MacMoshKit/Host/LocalInstaller.swift`. Modify `Host/HostScript.swift:10-16` (`version(in:)`). Test: create `Tests/MacMoshKitTests/LocalInstallerTests.swift`; add to `ThisMacSweepTests`.

**Interfaces.** Produces:
```swift
public enum LocalSetupStep: Sendable, Equatable { case nothing, waitForTmux, firstInstall, installAgent }
public enum LocalInstallProblem: Error, Equatable { case noHostHome, notAFolder, couldNotWrite(String), sizeDiffers }
public struct LocalInstaller: Sendable {
    public static let couldntSetUp = "Couldn't set up MacMosh's script on This Mac."
    public let look: LocalLook   // the refresher reads scriptExists and tmuxPath through it
    public init(paths: Paths, runner: CommandRunner, look: LocalLook = .standard,
                token: @escaping @Sendable () -> String = HostInstaller.newToken)
    init(..., writeFile: @escaping @Sendable (Data, URL) throws -> Void)   // tests: a short or failing write
    /// Design part 9 steps 1, 3, 4: script missing → tmux ? .firstInstall : .waitForTmux; last report `agentInstalled == false`
    /// → .installAgent; else .nothing.
    public static func step(scriptExists: Bool, tmuxFound: Bool, last: CheckResult?) -> LocalSetupStep
    /// Creates hostHome (refusing a link or a file there), writes HostScript.source to macmosh-host.new-<token> without
    /// overwriting, checks the size read back, chmod 755, rename(2) to macmosh-host. On failure unlinks only its own file.
    public func firstInstall() throws(LocalInstallProblem)
    /// `install-agent` through LocalInvocation, installTimeLimit (30 s); true on exit 0.
    public func installAgent() async -> Bool
    /// Ruling 25: the script file missing or unreadable → .failed(exitCode: 1), nothing written. Else its version
    /// (`HostScript.version(in:)`); unless `HostInstaller.decide` says .replace, returns .ok and writes nothing.
    /// Else unlinks macmosh-host.previous, link(2)s macmosh-host to it (failure → .failed(exitCode: 1), nothing more),
    /// then the first install's steps 2–5; a failure unlinks its own file and returns .failed(exitCode: 1).
    /// All file work inside `awaitOnOwnThread`.
    public func update() async -> ScriptCopyOutcome
}
extension HostScript {
    /// The `MACMOSH_HOST_VERSION=` value of a script's text, "" when none; `version` becomes `version(in: source)`.
    public static func version(in text: String) -> String
}
/// When a failed step is tried again: the next round once, then no sooner than ScriptUpdates.retryAfter (600 s).
public struct LocalSetupRetry: Sendable, Equatable {
    public mutating func mayTry(_ step: LocalSetupStep, now: Date) -> Bool
    public mutating func ended(_ step: LocalSetupStep, ok: Bool, now: Date)
}
```

- [ ] **Step 1: Write the failing tests** (`@Suite struct LocalInstallerTests`, `temporaryPaths()`, token `"0123456789abcdef"`).
```swift
@Test func theStepFollowsTheDesign() {
    #expect(LocalInstaller.step(scriptExists: false, tmuxFound: false, last: nil) == .waitForTmux)
    #expect(LocalInstaller.step(scriptExists: false, tmuxFound: true, last: nil) == .firstInstall)
    // scriptExists, last report agentInstalled false → .installAgent; agentInstalled true → .nothing; last .hostScriptOutdated → .nothing
}
@Test func theFirstInstallWritesTheScript() throws
    // macmosh-host == HostScript.source bytes, mode 0o755; no "macmosh-host.new-*" left; no ".previous"
@Test func aShortWriteLeavesNothing() throws       // writeFile writes 10 bytes → throws .sizeDiffers; no macmosh-host, no .new-*
@Test func aFailedWriteLeavesNothing() throws      // writeFile throws → .couldNotWrite; folder holds no .new-*
@Test func aLinkInPlaceOfTheFolderIsRefused() throws  // hostHome a symlink to another temp folder → .notAFolder; that folder stays empty
@Test func aFileInPlaceOfTheFolderIsRefused() throws  // hostHome a plain file → .notAFolder; the file unchanged
@Test func anotherCallsTemporaryFileIsLeftAlone() throws // a "macmosh-host.new-ffffffffffffffff" present → still there after a failure
@Test func theAgentIsInstalledThroughTheLocalLine() async  // installAgent: one call, args end ["install-agent"], timeout .seconds(30)
@Test func theUpdateKeepsThePreviousScript() async throws
    // installed "MACMOSH_HOST_VERSION=0.1.0" script → .ok; macmosh-host == HostScript.source; .previous == the old bytes
@Test func aNewerScriptWrittenSinceTheCheckIsKept() async throws  // installed version 99.0.0 → .ok, file unchanged, no .previous
@Test func anUpdateWithTheScriptGoneDoesNothing() async   // no macmosh-host → .failed(exitCode: 1); hostHome holds no file
@Test func theVersionIsReadFromAnyScriptsText() {
    #expect(HostScript.version(in: "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n") == "0.1.0")
    #expect(HostScript.version(in: "#!/bin/bash\n") == "" && HostScript.version(in: HostScript.source) == HostScript.version)
}
@Test func aRetryIsTheNextRoundThenEveryTenMinutes() {
    // ended(.firstInstall, ok: false, t0); mayTry at t0+30 == true; ended(false, t0+30); mayTry at t0+30+599 == false, +600 == true
}
// ThisMacSweepTests
@Test func installAndUpdateBuildNoRemoteLine() async
```
- [ ] **Step 2: Run** `swift test --filter "LocalInstallerTests|ThisMacSweepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** the Interfaces. File steps follow `LocalTools.install` (`Setup/LocalTools.swift:53-145`): `.withoutOverwriting`, exact mode, `rename(2)`, the real-folder check; cite `man 2 rename` and `man 2 link` in comments as the house style does.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "LocalInstallerTests|ThisMacSweepTests|HostInstallerTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: an installer that puts the script and the login agent there (Part of #136)`.

### Task 7b: The refresher runs it, and the tracker keeps the script current

**Files:** Modify `Menu/ScriptUpdates.swift:77-85` (`order()`), `Menu/MenuRefresher.swift` (stored properties `:6-46`, init `:99`, `refreshOnce` `:137-197`, `standard()` `:373-389`). Test: add to `ScriptUpdatesTests`, `MenuRefresherTests`, `ThisMacSweepTests`.

**Interfaces.** Consumes Task 7a. In `MenuRefresher`'s class body, beside `ended`: `@Published public private(set) var thisMacProblem: String?` (nil, or `LocalInstaller.couldntSetUp`); a stored `LocalSetupRetry`; init gains `thisMacSetup: LocalInstaller? = nil`, which only `standard()` passes.

`ScriptUpdates.order()`: a This Mac result with `answeredAt == nil` orders its copy with address `""`; a remote Mac with no `answeredAt` orders nothing, as today. `standard()`'s `copyScript` sends `w.isThisMac` to `LocalInstaller.update()` and every other Mac to `replaceScript`. In `refreshOnce`, right after the list loads and `checking` is set and before the first `gather` (design part 9, "before the checks"), while the list holds This Mac and `thisMacSetup` is set: `step` from `look` and `latest["@this-mac"]` (the round before), gated by `LocalSetupRetry.mayTry`; `.firstInstall` runs inside the round through `awaitOnOwnThread`, then `installAgent` in its own task; `.installAgent` in its own task, one at a time; `thisMacProblem` set on a failed first install, cleared by a good one or when This Mac leaves the list (Ruling 8).

- [ ] **Step 1: Write the failing tests.**
```swift
// MenuRefresherTests (refresher with load including .thisMac(user: "alex") and a stand-in gather)
@Test func nothingIsWrittenWithoutTmux() async   // look.tmuxPath nil → hostHome not created, no runner call, thisMacProblem nil
@Test func aFailedSetupShowsOneSentence() async  // read-only hostHome parent → thisMacProblem == "Couldn't set up MacMosh's script on This Mac."
@Test func theAgentIsNeverReinstalledWhileItIsThere() async  // last report agentInstalled true over 3 rounds → no "install-agent" call
@Test func aRoundNeverWaitsForTheAgent() async   // installAgent's runner sleeps past the round: checksDone advances
@Test func nothingLocalRunsWhenThisMacIsNotListed() async  // load without This Mac → no file under hostHome, no runner call
// ScriptUpdatesTests
@Test func thisMacsOlderScriptIsOrderedWithNoAddress()   // This Mac, reportedScriptVersion "0.1.0", answeredAt nil → one order, address ""
@Test func aRemoteMacWithNoAddressStillOrdersNothing()
@Test func aFailedLocalCopyShows()   // copyEnded(.failed(exitCode: 1)) for "@this-mac" → it is in `failed`
// ThisMacSweepTests
@Test func aRoundWithThisMacBuildsNoRemoteLine() async   // three rounds (first install, agent, update): every runner argv !isRemoteLine
```
- [ ] **Step 2: Run** `swift test --filter "ScriptUpdatesTests|MenuRefresherTests|ThisMacSweepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** the Interfaces.
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "LocalInstallerTests|ScriptUpdatesTests|MenuRefresherTests|ThisMacSweepTests|BoardOnScreenTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 5: Commit** `This Mac: each round sets it up, and the tracker keeps its script current (Part of #136)`.

### Task 8: Menu and window for This Mac

**Files:** Modify `Sources/MacMoshKit/Board/ButtonRules.swift` (`forState` `:25-45`, `forHeadline` `:62-66`, doc `:159-162`), `Board/WorkhorseBlock.swift` (`checklist` `:43`, `buttons` `:46-48`, `of` `:71-95`, `stillChecking` `:97-101`), `Menu/MenuModel.swift:228-229`, `Board/WindowPage.swift` (`:171-175`, `:179-185`), `Board/Board.swift` (`BoardWorkhorse.thisMacProblem`), `Board/BoardModel.swift:24` (`build` gains `thisMacProblem: String? = nil`), `Board/BoardOnScreen.swift:40-50` (`Inputs.thisMacProblem`, from `refresher.$thisMacProblem`). Test: create `Tests/MacMoshKitTests/ThisMacBoardTests.swift`; add This Mac inputs to `ButtonRulesTests.theMenuAndTheBoardShareTheirButtonsForEverySampleState`; in `Tests/MacMoshKitTests/MenuMarkTests.swift:220`, `block.stateButtons + [block.checklist]` becomes `block.stateButtons + (block.checklist.map { [$0] } ?? [])`.

**Interfaces.** `WorkhorseBlock.checklist: ActionButton?`, nil for This Mac in all three builders; `buttons` appends it only when present. For This Mac: `ButtonRules.forState` returns `[]` in every state (Task 10b adds Install tmux… for `.tmuxMissing`); `forHeadline` returns `[]`; `newDesk` and `forDesk` unchanged; `summaryFacts == []`, `glance == []`, `homeReachable == nil`. `headlineSubmenu` adds the checklist only when present. The page's Not-Ready split puts the checklist (by its key) in `foot` and everything else under the hint. On This Mac's page `updateLine` is `thisMacProblem` when set (any state), else `Couldn't update MacMosh's script on This Mac.` when its update failed and it is Ready; `updateButton` is always nil for This Mac.

- [ ] **Step 1: Write the failing tests** (`@Suite struct ThisMacBoardTests`; `m = .thisMac(user: "alex")`).
```swift
@Test func aReadyThisMacHasNewDeskOnly() {
    let b = WorkhorseBlock.of(.sample(.ready(signIns: true), workhorse: m), waitingForDeskServer: [], now: .now, timeZone: .current)
    #expect(b.buttons.map(\.title) == ["New desk…"] && b.checklist == nil && b.rareButtons.isEmpty)
    #expect(b.summaryFacts.isEmpty && b.glance.isEmpty && b.homeReachable == nil)
}
@Test(arguments: [WorkhorseState.ready(signIns: false), .waitingForLogin, .notSetUp(.tmuxMissing),
                  .notSetUp(.hostScriptMissing), .notSetUp(.hostScriptOutdated), .notSetUp(.newerScript),
                  .notSetUp(.unreadableReport), .notSetUp(.deskServerDown)])
func noOtherStateGivesThisMacAButton(_ s: WorkhorseState)   // stateButtons == [] and checklist == nil
@Test func aRemoteMacKeepsItsChecklistLast()   // .sample(name: "Attic") in each state: buttons.last?.title == "Run the checklist…"
@Test func perDeskButtonsAreUnchanged()        // forDesk for This Mac's "Den" == forDesk for Attic's "Den" apart from the id
@Test func thisMacsLineReadsLikeAnyMacs()
    // menu line for .notSetUp(.tmuxMissing): "This Mac · Needs tmux" with the attention mark; Ready: "This Mac" alone
@Test func thisMacSitsLastUntilItNeedsYou()    // [Attic ready, This Mac ready] → order Attic, This Mac; This Mac .tmuxMissing → first
@Test func withThisMacTheMenuIsNotEmpty()      // only This Mac listed → no "No remote Macs yet" entry
@Test func aReadyThisMacsSubmenuHasNoChecklist()  // headlineSubmenu entries contain no "checklist" key
@Test func theNotReadyPageSplitsByTheChecklistNotByPlace()
    // a remote Not-Ready page: foot == [checklist], underHint == the rest (as today); This Mac Not-Ready: foot == [], underHint == stateButtons
@Test func thisMacsSetupProblemShowsUnderItsName()
    // BoardModel.build(…, thisMacProblem: "Couldn't set up MacMosh's script on This Mac.") → This Mac's page updateLine is that, updateButton nil
@Test func thisMacsFailedUpdateHasNoButton()   // updateFailed, Ready → updateLine "Couldn't update MacMosh's script on This Mac.", updateButton nil
@Test func theSelectionFindsThisMacsPage()     // WindowSelection.workhorse("@this-mac") resolves to its page
```
- [ ] **Step 2: Run** `swift test --filter ThisMacBoardTests` · Expected: FAIL.
- [ ] **Step 3: Implement** as above. The doc lines that say every Mac has the checklist gain "except This Mac".
- [ ] **Step 4: Verify** `swift build`; `swift test --filter "ThisMacBoardTests|ButtonRulesTests|BoardModelTests|WindowPageTests|MenuModelTests|MenuTreeTests|MenuRowsTests|MenuMarkTests|BoardOnScreenTests|MenuStoredCopyTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS, no stored menu copy changed.
- [ ] **Step 5: Commit** `This Mac: its block and page show its desks and nothing for a remote Mac (Part of #136)`.

### Task 9: The local line against real tmux

**Files:** Create `Tests/MacMoshHostTests/LocalInvocationHostTests.swift` (`extension HostScriptTests { @Suite struct LocalInvocationHostTests }`). Modify `Tests/MacMoshHostTests/Support/HostHarness.swift` only to add `execute(_ argv: [String], environment: [String: String], limit: TimeInterval = 60) -> Output` beside `execute(_:_:stdin:limit:)` (`:217`): `argv[0]` is the program, stdin nil, and `environment` is merged over `baseEnvironment`, its values winning (the harness has already removed `TMUX` and `TMUX_PANE` from `baseEnvironment`, `:39-41`, so a test that wants them must give them here).

**Interfaces.** Consumes `LocalInvocation.argv(paths, args, socket:)`, `HostStatus.parse`. `paths` = `Paths(supportDir: h.home/support, sshDir: h.home/.ssh, hostHome: h.home/.macmosh)`; the script goes there with `HostHarness.installScriptInHome()` (`:116-124`). The test inserts `"MACMOSH_HOOK_DELAY=1"` into the argument list right before `/bin/bash` (after the `-u` list, so it is set again), and runs with the harness's environment (its `HOME`, its `PATH` with the `launchctl` stub). The harness's `launchctl` exits 1, so the test starts the server with the script's own `start` first, which the app never does.

- [ ] **Step 1: Write the test.**
```swift
@Test func theAppsLocalLineDrivesRealTmux() throws {
    // folder = h.home/"Den folder", created first (desk-new needs <name> <folder>, host/macmosh-host:862)
    // start → exit 0
    // status → exit 0; HostStatus.parse(stdout).serverUp == true; tool tmux has a path
    // HostCommands.newDeskArguments(name: Den, folder: folder.path, reopen: false, keep: false, permanent: false, command: nil) → 0;
    //   status parsed again: desks.map(\.name.value) == ["Den"] (the script has no list call; desks come from status)
    // the same desk-new again → exit 7; desk-remove Den --kill → 0; status parsed: desks has no "Den"
}
@Test func theScriptSeesNoneOfTmuxsVariables() throws {
    // argv = LocalInvocation.argv(paths, [], socket: h.socket) with everything from "/bin/bash" on replaced by ["/usr/bin/env"],
    // so the child prints the environment it gets. Run with environment TMUX="/tmp/tmux-501/default,1,0", TMUX_PANE="%1",
    // TMUX_TMPDIR=h.home/"tmp", XDG_CONFIG_HOME=h.home/"config", MACMOSH_HOOK_DELAY="60" → exit 0; no output line starts with
    // any LocalInvocation.removed name + "="; "MACMOSH_SOCKET=" + h.socket and "MACMOSH_HOME=" + h.home/.macmosh are lines.
    // Then h.run(["start"]), and the real line for status with the same variables set → exit 0, HostStatus.parse(stdout).serverUp.
}
```
- [ ] **Step 2: Run** `swift test --filter LocalInvocationHostTests` · Expected: PASS once Task 1 is in (this task adds a test, not code). If it fails, Ruling 2 is wrong: stop and report.
- [ ] **Step 3: Verify** `swift build`; `swift test --filter "LocalInvocationHostTests|RoundTripTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` · Expected: PASS.
- [ ] **Step 4: Commit** `This Mac: the app's local line runs the script against real tmux in a test (Part of #136)`.

---

## Part 1b — PR B, "Part of #136": Install tmux… (Open point 1 is answered (a); waits for the #261 turn-on PR)

Written for answer (a). For (b), drop the Homebrew branch of Task 10b. For (c), drop PR B. For (d), re-plan: it is a different design.

### Task 10a: A tmux writer into `~/.macmosh/tools`

**Files:** Modify `Sources/MacMoshKit/Setup/LocalTools.swift` (widen the private file helpers `:102-145` to internal). Create `Sources/MacMoshKit/Setup/LocalTmux.swift`. Test: create `Tests/MacMoshKitTests/LocalTmuxTests.swift` (fetched stand-ins as `LocalToolsTests.swift:31-40`).

**Interfaces.**
```swift
public struct LocalTmux: Sendable {
    public init(paths: Paths, runner: CommandRunner, token: @escaping @Sendable () -> String = HostInstaller.newToken,
                quarantined: @escaping @Sendable (URL) -> Bool = LocalTools.carriesQuarantine)
    /// <hostHome>/tools/licenses/tmux-LICENSES.tar.gz first, then tools/bin/tmux.new-<token> (0o755), the quarantine check,
    /// `<file> -V` once (LocalTools.runTimeLimit) whose stdout must equal pin.versionLine, then rename(2) to tools/bin/tmux.
    public func install(_ fetched: FetchedTool, pin: ToolPin = ToolPins.tmux) async throws(LocalToolsProblem)
}
```
- [ ] **Step 1: Tests:** `theProgramAndItsLicenceGoInTheScriptsToolsFolder` (paths `hostHome/tools/bin/tmux`, `hostHome/tools/licenses/tmux-LICENSES.tar.gz`, mode 0o755); `aWrongVersionLineIsRemoved` (stdout `"tmux 3.7"` → `.didNotRun`, no `tools/bin/tmux`, no `.new-*`); `aQuarantinedFileIsRemoved`; `aLinkInPlaceOfToolsIsRefused`; `noHostHomeWritesNothing`; `nothingGoesUnderTheSupportFolder` (`paths.toolsDir` not created).
- [ ] **Step 2–4:** run `swift test --filter LocalTmuxTests` (FAIL), implement, verify `swift build`; `swift test --filter "LocalTmuxTests|LocalToolsTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `This Mac: MacMosh can put its own tmux in the script's folder (Part of #136)`.

### Task 10b: `macmosh install-tmux` and the button

**Files:** Create `Sources/MacMoshKit/Setup/InstallTmux.swift`, `Sources/macmosh/InstallTmuxCommand.swift` (thin, like `ScreenCommand.swift`). Modify `Sources/macmosh/Macmosh.swift:10-28`, `Board/ButtonRules.swift`. Test: create `Tests/MacMoshKitTests/InstallTmuxTests.swift`; add to `ThisMacBoardTests`.

**Interfaces.**
```swift
public struct InstallTmux: Sendable {
    public init(runner: CommandRunner, paths: Paths, network: UpdateNetwork, look: LocalLook = .standard)
    /// brew found (ToolFinder.find("brew", path:)) → says the Homebrew line, runs `brew install tmux` (Checklist.brewTimeLimit);
    /// else says the Getting line, ToolFetcher(network:).fetch(ToolPins.tmux), says "Putting tmux on this Mac.", LocalTmux.install.
    /// Returns the exit code: 0, or 1 after its one failure line.
    public func run(say: @Sendable (String) -> Void) async -> Int32
}
extension ButtonRules { static func installTmux() -> ActionButton }  // key "installTmux", "Install tmux…", .tab(["install-tmux", "--pause"])
```
`forState` for This Mac in `.notSetUp(.tmuxMissing)` returns `[installTmux()]`. The command's options: `--pause` as `PrepareCommand`.

- [ ] **Step 1: Tests:** `withHomebrewItRunsBrewInstallTmux` (argv `["/opt/homebrew/bin/brew", "install", "tmux"]`, first line `"Installing tmux on this Mac with Homebrew: brew install tmux"`); `withoutHomebrewItGetsMacMoshsTmux` (lines `"Getting tmux 3.8a from github.com/tmux/tmux-builds."`, `"Putting tmux on this Mac."`; file at `hostHome/tools/bin/tmux`; exit 0); `aFailedDownloadSaysOneLineAndExits1`; `aFailedPutSaysWhyAndExits1` (`"tmux didn't go into place on this Mac, so MacMosh removed it: …"`); in `ThisMacBoardTests`, `needsTmuxOffersInstallTmux` (title `"Install tmux…"`, action `.tab(["install-tmux", "--pause"])`, no other state gets it, a remote Mac never gets it).
- [ ] **Step 2–4:** run (FAIL), implement, verify `swift build`; `swift test --filter "InstallTmuxTests|ThisMacBoardTests|ButtonRulesTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `This Mac: Install tmux… gets tmux, with Homebrew where it is installed (Part of #136)`.

---

## Part 2 — PR C, "Part of #<sub-issue>": the checkbox and the app

### Task 11: The setting

**Files:** Modify `Sources/MacMoshKit/Model/AppSettings.swift` (beside `showsInMenuBar` `:12`, init `:14-18` gains `desksOnThisMac:`, `thisMacProjectsFolder:`, `thisMacLastDeskCommand:`, each defaulting to nil), `Model/WorkhorseStore.swift` (`updateSettings`), `Model/ThisMac.swift` (`thisMac(user:settings:)` reads the two keys), `Model/WorkhorseList.swift` (`load` and `find` build This Mac with `settings: (try? store.loadSettings()) ?? AppSettings()`). Test: `Tests/MacMoshKitTests/ModelTests.swift` beside `anAbsentMenuBarKeyMeansOn` (`:73-83`).

**Interfaces.**
```swift
public var desksOnThisMac: Bool?           // absent means off
public var thisMacProjectsFolder: String?  // question 5 (e)
public var thisMacLastDeskCommand: String?
public static func desksOnThisMac(in store: WorkhorseStore) -> Bool   // missing or unreadable settings.json → false
public func updateSettings(_ change: (inout AppSettings) -> Void) throws  // WorkhorseStore; read, change, write under `locked`
```
- [ ] **Step 1: Tests:** `anAbsentDesksKeyMeansOff`; `anUnreadableSettingsFileMeansOff`; `theDesksKeyIsSavedAndReadBack`; `anOlderCopyDropsTheDesksKey` (as `unknownKeysAreNotKept` `:85-93`: decoding without the field and re-encoding loses it, the documented downgrade cost); `updateSettingsChangesOnlyItsKey` (terminal and `showsInMenuBar` unchanged); `thisMacCarriesItsTwoKeys` (`Workhorse.thisMac(user: "alex", settings: AppSettings(thisMacProjectsFolder: "/Users/alex/Projects")).projectsFolder == "/Users/alex/Projects"`, and the same for `lastDeskCommand`; `WorkhorseList.load` builds This Mac from `loadSettings()`); `workhorsesFileVersionStaysOne` (`WorkhorseStore.fileVersion == 1`).
- [ ] **Step 2–4:** run `swift test --filter ModelTests` (FAIL), implement, verify `swift build`; `swift test --filter "ModelTests|ThisMacTests|SettingsRunnerTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `This Mac: the desks setting and its two keys (Part of #<sub-issue>)`.

### Task 12: The checkbox

**Files:** Modify `Sources/MacMoshKit/Board/SettingsPage.swift` (`SettingsWords`, `ThisMacSettings` `:344-385`, `SettingsPage` init `:323`), `Board/SettingsRunner.swift` (beside `setShowsInMenuBar` `:346-353`, through `inOrder`), `Sources/MacMoshApp/Window/SettingsPageView.swift` (the second `GridRow` `:164-175`, `SettingsMarks` `:476-526`), `scripts/ci/drive-window.sh` (one step beside the menu-bar box's, `:4650-4676`). Test: `SettingsPageTests`, `SettingsRunnerTests`.

**Interfaces.** `SettingsWords.desksOnThisMac = "Desks on this Mac"`; `ThisMacSettings.desksOnThisMac: Bool` (defaulted init parameter); `SettingsRunner.setDesksOnThisMac(_ on: Bool)` saves with `updateSettings`, then `reload()`, `saved()`, `check()` (a round now, design part 9); `SettingsMarks.desksOnThisMac = "settings.thisMac.desksOnThisMac"`; a `Toggle` with `.toggleStyle(.checkbox)`, no help line.

- [ ] **Step 1: Tests:** `theBoxIsInThisMacsSectionAndOffByDefault` (label `"Desks on this Mac"`, value false); `tickingSavesOnlyItsKeyAndAsksForARound` (as `theMenuBarBoxSavesOnlyItsKeyAndMovesTheM` `:214`); `theBoxSaveWaitsItsTurn` (as `:787`); `untickingWritesNothingElse` (no file under `hostHome` changes).
- [ ] **Step 2–4:** run `swift test --filter "SettingsPageTests|SettingsRunnerTests"` (FAIL), implement, `shellcheck scripts/ci/drive-window.sh` and `bash -n` silent, verify `swift build`; `swift test --filter "SettingsPageTests|SettingsRunnerTests|SampleWindowTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `This Mac: the Desks on this Mac box in Settings (Part of #<sub-issue>)`.

### Task 13: Wiring the box

**Files:** Modify `Sources/MacMoshKit/Menu/MenuRefresher.swift:380` (`standard()`: `WorkhorseList.load(store, includeThisMac: AppSettings.desksOnThisMac(in: store))`, read each round), `Sources/MacMoshApp/MacMoshApp.swift:97` (the board's load, the same), `Board/WindowActionRunner.swift` (`includeThisMac` from the setting; the projects-folder and New desk saves for `@this-mac` go to `updateSettings` with the two keys, still on their own thread), `Sources/macmosh/{ConnectCommand,DeskCommand,DesksCommand,StatusCommand,ListCommand}.swift` (question 5 (d): `connect`, `desk`, `desks`, `folders` and `status <name>` pass true; `status` and `list` with no name pass the setting). Test: `MenuRefresherTests`, `WindowActionRunnerTests`, `ThisMacTests`.

**Interfaces.** Add `WorkhorseList.forCommand(_ store:, named: Bool) -> Bool` (true when `named`, else `AppSettings.desksOnThisMac(in: store)`), so the command files stay one-line swaps and the rule is tested in MacMoshKit.

- [ ] **Step 1: Tests:** `theMenuListsThisMacOnlyWhileTheBoxIsOn` (refresher from `standard()`-shaped closures on `temporaryPaths()`: box off → no `@this-mac` result; box on → last); `untickingHidesThisMacAndClosesNothing` (no runner call contains `desk-remove` or `uninstall`); `theCommandLineFollowsQuestion5d` (`forCommand(named: true) == true` with the box off; `named: false` follows the box); `thisMacsFolderAndCommandSaveToSettings` (window save for `@this-mac` → `settings.json` keys set, `workhorses.json` unchanged; a remote Mac's save unchanged); `theNewDeskFormOpensForThisMac`.
- [ ] **Step 2–4:** run (FAIL), implement, verify `swift build`; `swift test --filter "MenuRefresherTests|WindowActionRunnerTests|ThisMacTests|BoardOnScreenTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `This Mac: the box shows and hides This Mac everywhere (Part of #<sub-issue>)`.

### Task 14: The picture sample

**Files:** Modify `Sources/MacMoshKit/Board/SampleWindow.swift` (new case `window-this-mac`: This Mac Ready with desks Den and Loft beside a remote Attic; This Mac only in the sample's `load` and `gather`, never in `workhorses`, as `SampleWindowTests.everyOtherSampleHasAStandInForTheSettingsPage` `:120-133` needs), `scripts/ci/drive-window.sh` (its run list), the header comment of `.github/workflows/menu-pictures.yml:1-68`. Test: `SampleWindowTests.everySampleNameStartsARun` (`:83-98`). No new workflow.

- [ ] **Step 1–4:** add the expectation, run `swift test --filter SampleWindowTests` (FAIL), implement, `shellcheck`/`bash -n` silent, verify `swift build`; `swift test --filter "SampleWindowTests|MenuStoredCopyTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests` (it checks the workflows that watch the build's scripts).
- [ ] **Step 5: Commit** `This Mac: a picture sample with This Mac's block (Part of #<sub-issue>)`.

### Task 15: Remove MacMosh from this Mac (waits for Open point 2)

Written for answer (a). **Files:** `Board/SettingsPage.swift` (`ThisMacSettings.canRemove`), `Board/SettingsRunner.swift` (`removeFromThisMac()`), `Sources/MacMoshApp/Window/SettingsPageView.swift` (button and standard confirmation), `Host/LocalInstaller.swift` (`uninstall() async -> Bool`: `uninstall --keep-key` through `LocalInvocation`, `installTimeLimit`). Test: `SettingsRunnerTests`, `LocalInstallerTests`.

- [ ] **Step 1: Tests:** `theRemoveButtonShowsOnlyWithTheBoxOffAndAScript` (box on → hidden; box off, no script → hidden; box off, script → shown, title `"Remove MacMosh from this Mac…"`); `removeRunsTheScriptsUninstallWithKeepKey` (args end `["uninstall", "--keep-key"]`, no `desk-remove`); `removeIsRefusedWhileTheBoxIsOn`.
- [ ] **Step 2–5:** run (FAIL), implement, verify `swift build`; `swift test --filter "SettingsRunnerTests|LocalInstallerTests|SettingsPageTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`; commit `This Mac: Remove MacMosh from this Mac in Settings (Part of #<sub-issue>)`.

### Task 16: The README

**Files:** `README.md`: a short `### Desks on this Mac` section after `## First use` (`:83`), and one line under "Remove MacMosh" (`:128`) if Task 15 is built; the text is drafted in the pull request and approved by the maintainer before merge (Open point 3). It says what the box does, that it needs tmux (and how MacMosh gets it, per Open point 1), and that desks keep running when the box is unticked. Run the `unslop` skill on the draft and compare it with the draft before use. Test: `MarketingPageTests` (`theReadmeSaysHowToRemoveMacMosh` `:169-180` stays green).

- [ ] **Steps:** draft; verify `swift test --filter "MarketingPageTests|AppBundleTests"`; `swift test --filter ReleaseScriptRulesTests`; commit `Docs: desks on this Mac in the README (Part of #<sub-issue>)`.

---

## Task 17: The sitting (the owner, after PR C merges)

On the Mac the owner sits at, with these steps agreed with him first (Ruling 29). A sitting agent, started for the sitting and not a builder of this plan, runs and reads every command itself in that Mac's Terminal and asks his go-ahead before it starts; he is asked only for clicks, the log-out and what he sees. No builder runs any of it.

1. Agent: install the build that carries PR C the way a user gets it (the release, or the in-app update), with his go-ahead. Expect: the app updates and starts as usual.
2. Agent: run `tmux ls` and keep the list of his own sessions (the default socket). Expect: his usual list, or "no server running".
3. Owner: open Settings > This Mac and tick **Desks on this Mac**. Expect: within about 30 seconds the menu shows **This Mac** last. With tmux installed it reads `This Mac` alone (Ready); without tmux it reads `This Mac · Needs tmux`. Agent: check that `~/.macmosh/macmosh-host` exists and that `launchctl list` has the MacMosh agent.
4. Owner: choose **New desk…** under This Mac and make a desk called `Den`. Expect: a tab opens straight into the desk with no line printed before it.
5. Owner: type something in it, then close the tab. Expect: `Den` turns grey in the menu.
6. Owner: click `Den`. Expect: a tab opens on the same session, with what he typed still there.
7. Owner: log out and back in. Expect: within a minute This Mac is Ready again and `Den` is still listed (the login agent started the desk server).
8. Agent: run `macmosh status @this-mac` and check its line does not read `Ready, sign-ins off`. If it is, note it: that answers the design's open question about the keychain.
9. Agent: run `time ~/.macmosh/macmosh-host status > /dev/null` once. Expect: it finishes in a few seconds. Owner: say whether a password or permission prompt appeared (question 4).
10. Agent: run `tmux ls` again. Expect: the same sessions as in step 2.
11. Owner: untick the box. Expect: This Mac leaves the menu and the window. Agent: `tmux -L macmosh ls` still lists `Den`.

If something's off (the agent reads these itself and reports):
- This Mac never appears: whether `~/.macmosh/macmosh-host` exists, and the app's log lines from the minute after ticking.
- It stays at `Needs setting up`: the line its page shows under its name.
- It stays at `Desk server is off` after a round: the line `launchctl list | grep macmosh` prints (none means the login agent is not loaded).
- His own tmux sessions changed in step 10: stop at once and tell him; MacMosh must never touch them.
- Step 9 takes more than 15 seconds, or a prompt appeared: report it; it decides question 4 again.

---

## Not planned here

- Updating This Mac's own tmux when `ToolPins.tmux` moves (only Install tmux… puts it there, and only when there is none).
- A lighter status subcommand (question 4 (c)), iTerm2 Tabs mode for local desks (5 (f)), a command-line verb to turn the box on.
- What `TabRecordSweep` does with `@this-mac` records after a downgrade (at worst "Go to" is lost, design "Older versions").

## Coverage (self-review)

| Design | Plan |
|---|---|
| What the person gets; the sketches | Tasks 8, 12, 13; `Install tmux…` on the page (Ruling 21) |
| Goals, anti-goals (no socket but `macmosh`, no server start, nothing closed on untick, never in `workhorses.json`, no remote flows) | Tasks 1, 2, 3, 9, 13; Global Constraints |
| Part 1 the record | Task 2 |
| Part 2 the list, and each row of its call-site table | Task 2 (part 1 rows), Task 13 (setting rows, 5 (d), 5 (e)); `SetCommand`, `SettingsRunner`, `findForRecovery` unchanged (Task 2 Interfaces) |
| Part 3 the local line | Task 1 (Ruling 2); the `removing` test row is Task 9 `theScriptSeesNoneOfTmuxsVariables` |
| Part 4 reading the result | Task 1 |
| Part 5 status, its rules and wording table | Task 4 (Rulings 9, 10) |
| Part 6 desk commands and its sentence table | Task 5 (Rulings 11 to 13) |
| Part 7 connect | Task 6 (Rulings 23, 24) |
| Part 8 refusals | Task 3, every row including `Pairing.pair` (Ruling 22) |
| Part 9 the script and the agent | Tasks 7a, 7b (Rulings 6 to 8, 20, 25) |
| Part 10 menu and window | Task 8 (Rulings 14 to 16) |
| Part 11 installing tmux | Tasks 10a, 10b (Open point 1) |
| Part 12 the setting and the app | Tasks 11 to 13 |
| Failure cases | Tasks 4, 5, 7a, 7b, 8; fast user switching per Ruling 9 |
| Older versions | Task 11 `anOlderCopyDropsTheDesksKey`; Task 7a `aNewerScriptWrittenSinceTheCheckIsKept` |
| How it is tested (Kit, host, picture, person) | Tasks 1 to 9, 14, 17 |
| Work table rows 1 to 9 | Tasks 1 to 9 (row 7 is Tasks 7a and 7b, Ruling 28) |
| Row 10 | Tasks 10a, 10b |
| Row 11 | Tasks 11 to 14 |
| Row 12 | Task 16 (Ruling 19, Open point 4) |
| Row 13 | Task 17 (Ruling 29) |
| Question 3 (a) | Ruling 20; Task 15 (Open point 2) |
| Question 5 (b) | Task 3 (words: Open point 3) |
