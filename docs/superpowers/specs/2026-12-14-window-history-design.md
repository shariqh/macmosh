# History of a window, fetched once (#184): design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every question.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends
C and takes parts from the others. A pull request built from it says "Part of #184".

## Why

Issue #184 was filed after a report from an airplane on 26 November 2026. The Mac you sit at reached the
remote Mac only through a Tailscale relay, at about 800 ms per round trip (`docs/build-log.md:390`).

- mosh carries only the visible screen. Its FAQ: "Mosh synchronizes only the visible state of the
  terminal." (mosh.org, see Sources).
- So looking back in a shell window means tmux's history on the remote Mac. That each wheel tick is a round
  trip is **unverified**: issue #184 and its comment 3 state it, but name no run or source that showed it.

The owner's rule, as issue #184's comment 1 records it (`docs/build-log.md:392` summarises it in other
words): "a separate tab or window for history is not wanted. It is worth building only if looking back
happens in the same terminal tab, feels native, and is the default with nothing to turn on." Comment 2
records that he agreed to an in-tab try that "must sit beside the app in use and never replace it".

Then the census changed the question (comment 3; `docs/build-log.md:414-415`). Nine of ten real panes run
Claude Code on the alternate screen, with mouse reporting on and "0 to 3 lines of tmux history". "The
history lives in tmux" holds for a shell pane only. The in-tab prototype waits for the owner's choice about
Claude Code's classic renderer: "Whether the owner wants the classic renderer is his choice, and it comes
first." (issue #184, comment 3; also `docs/build-log.md:418`).

This draft does **not** meet the 26 November rule. It is the one step that every later design needs, the
in-tab try included: read a window's history from the remote Mac in one trip, safely. It is offered as a
building block that can be merged on its own, and question 1 asks whether to build it at all.

## What the person gets

A command on the Mac you sit at. It fetches one window's recent history in one trip and prints it. From
then on, scrolling and searching the copy cost no round trips: in the tab's own scrollback, in a file, or in
a pager. The app gets no button, no menu line and no tab.

```
$ macmosh desk history Spare Den --window 3
…the last 2,000 lines of history of window 3, then its visible screen, as plain text…

$ macmosh desk history Spare Den --window 3 --all > den.txt

$ macmosh desk history Spare Den
The windows of Den:
  0  shell
  3  (no name)
Name one with --window, such as --window 3.

$ macmosh desk history Spare Den --window 5
That window shows a full-screen program and has no earlier history.

$ macmosh desk history Attic Loft --window 2
Reading a window's history needs the MacMosh script 0.15.0 or newer, and Attic has 0.14.3. Update it with: macmosh prepare attic --fix
```

(`attic` stands for the remote Mac's id.) The window is given by its number, as `name-window` lists it, or
by its id (`@3`), as `name-window --window` takes it. No `macmosh` command shows a window's id today
(`Sources/MacMoshKit/Format/StatusFormat.swift:144-157`), so the number is the form a person can find.

Nothing is printed while it works, since the normal case needs no words. A message appears only when
something is wrong. A window with no history and a blank screen prints nothing and exits 0 (part 2,
"Trimming"). Whether `less` ships with macOS is unverified; nothing here depends on it.

Also, with no code: one short page in `docs/` on looking back over a slow link today (task 7, only after
question 5).

## Goals, non-goals and anti-goals

**Goals**

- Read the history of one window of a desk from the Mac you sit at, in one ssh call.
- Change nothing on the remote Mac: no tmux setting, no buffer, no mode, no file.
- A cut-off fetch never looks complete.
- Text from the remote Mac cannot act on the person's terminal.
- Every claim about tmux's behaviour is proven by a test on real tmux on a GitHub runner. The runner's tmux
  version is recorded in the test output (`tmux -V`); it may not be 3.8, the version on the remote Mac in
  comment 3.
- Mergeable on its own, with no overlap with PR #252.

**Non-goals (left for later, on purpose)**

- A menu line, a board button or an app-opened tab. The owner ruled out a separate tab or window (issue #184, comment 1).
- The in-tab layer from comments 1 to 3 (a process between the terminal and mosh).
- What a full-screen program shows or scrolls inside itself. tmux does not add to history while the
  alternate screen is on (tmux `screen.c`, see Sources). History from before the program started is fetched
  (part 1, step 6).
- Colour (`capture-pane -e`).
- A per-window status record (`alternate_on`, `history_size`). It would let a later menu line be greyed
  out for a full-screen window, and an older app would skip it (`Sources/MacMoshKit/Host/HostStatus.swift:33`,
  `:245`). It is not needed until a menu or board entry is approved.
- A progress display.
- Choosing Claude Code's renderer or ssh compression. This command does not depend on the renderer, which
  belongs to the later in-tab try. Compression stays off until task 8 measures a fetch (task 9).

**Anti-goals (this must never happen)**

- Touching `ConnectPlanner` or `ConnectRunner`. They are reserved for sitting-tested changes
  (`Sources/MacMoshKit/Connect/ConnectPlanner.swift:19-20`).
- Writing pane text into a log or a file. `mm_log` records the command and its result only.
- Calling a refusal or a partial copy a success.
- Running `capture-pane` on a target that was not checked to be `%` and digits.
- Passing tmux's own error text on to the person.

## Constraints

**Project rules**

- No third-party tools (rule 1). mosh and tmux only.
- "Remote Mac" and "the Mac you sit at" (rule 2).
- No words for the normal case, a message only when something is wrong (rule 3).
- Placeholders only (rule 4). Outside facts cited or marked unverified (rule 5).
- Tests use temporary folders, never real data (rule 7).
- "Part of #184", never a closing word (rule 8).

**Earlier decisions**

- The history setting: `set -g history-limit 50000` (`host/macmosh-host:121`). The person's own
  `~/.tmux.conf` is read after it, so their value wins (`host/macmosh-host:124`; pinned by
  `Tests/MacMoshHostTests/StatusReportTests.swift:241-277`). So 50,000 is not a ceiling.
- Why history lives in tmux: "mosh itself has no scrollback"
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:286`; also `:189`).
- Script version rule: "any change to `host/macmosh-host` raises `MACMOSH_HOST_VERSION` and re-runs
  `scripts/embed-host-script.sh`" (`docs/superpowers/specs/2026-11-23-menu-submenus-design.md:99`, from
  `docs/superpowers/plans/2026-11-19-macmosh-v1.md:294`). `scripts/check.sh:20` fails when the embedded
  copy differs, and `:39` runs shellcheck.
- The app replaces an older script at its next check (`docs/superpowers/specs/2026-12-06-remote-script-update-design.md:9-14`),
  through `MenuRefresher`'s `ScriptUpdates` (`Sources/MacMoshKit/Menu/MenuRefresher.swift:71`). The command
  line's check is `StatusChecker` (`Sources/macmosh/Output.swift:26-29`), and a search of
  `Sources/MacMoshKit/Status/StatusChecker.swift` for `ScriptUpdates` and `replace` finds nothing: the
  command line never replaces the script. A version gate is still needed, as for naming a window
  (`Sources/MacMoshKit/Host/DeskFlow.swift:312-327`).
- No tmux words a person reads: "no title contains "view", "session", "pane" or "tmux""
  (`docs/superpowers/specs/2026-11-23-menu-submenus-design.md:691`).
- `name-window` takes a window by its id, "never by its number" (`Sources/macmosh/DeskCommand.swift:184`),
  because it can list the windows and ask. History cannot ask (a prompt would mix with the printed text),
  so it also takes the number (part 3).
- A menu change rewrites `every-sample-menu.txt` and `windows-menu.txt` and the CI menu driver
  (`docs/superpowers/specs/2026-11-25-look-design.md:376`). This design changes no menu, partly for that.
- An old script refuses an unknown command with its usage on stderr and exit 2
  (`host/macmosh-host:2645-2648`). The usage text starts with the line `usage: macmosh-host <subcommand>`
  (`:2546`) and ends with `  uninstall --key <base64 key>` (`:2576`).
- A usage error in the script exits 2 (`mm_usage_error`, `host/macmosh-host:710-714`). Exit codes 3 to 9
  are taken (`Sources/MacMoshKit/Host/HostCommands.swift:155-168`). No exit 10 exists in the script today.

**Outside facts that bind** (full quotations under Sources)

- `capture-pane -p` prints to stdout. `-S` and `-E` take line numbers where "zero is the first line of the
  visible pane and negative numbers are lines in the history"; `-S -` starts at the beginning of history.
  (tmux 3.8 manual.)
- **Inference, not yet shown:** with `-S -N` and no `-E`, the capture ends at the bottom of the visible pane,
  so `-S -2000` gives 2,000 history lines plus the visible screen. The manual gives `-E`'s end only for
  "-" and the default only for no `-S` at all. The host test `--lines 10` (below) proves or disproves it.
- **Unverified:** whether `-S -N` counts screen rows before `-J` joins wrapped lines. If it does, "2,000
  lines" means fewer lines as printed. A host test with a line wider than the pane pins it, and the
  person-facing wording follows what that test shows.
- `-J` joins wrapped lines and keeps trailing spaces, and "implies -T". `-T` was added in tmux 3.4. The
  version that added `-J` was not found, so the oldest tmux this works on is **unverified**. The remote
  Mac in comment 3 runs 3.8.
- A program on the alternate screen adds nothing to history: "the history is not updated" (tmux
  `screen.c`). This says history stops growing, not that it is emptied. Whether `capture-pane` without `-a`
  still returns the earlier history while the alternate screen is on is **unverified**; a host test
  (part 5) settles it.
- Formats `pane_active`, `alternate_on`, `history_size` and `pane_in_mode` are documented in the tmux 3.8
  manual's format table.
- Upstream OpenSSH (OpenBSD's man pages and openssh-portable): ssh compression is off on the client unless
  asked for, and ssh_config(5) says "it is not recommended to enable compression for connections that
  share trusted and untrusted traffic." OpenSSH 10.6 switched to Huffman-only compression "as an extra
  precaution", which "results in a reduction of compression effectiveness". The ssh macOS ships on the Mac
  you sit at, its version, and whether Apple's `ssh_config` changes the Compression default are
  **unverified**.
- Size, by arithmetic only: 50,000 lines are about 4 MB at 80 columns and 10 MB at 200 columns for plain
  ASCII text. It is more with non-ASCII characters, which take 2 to 4 bytes each in UTF-8, or with a larger
  `history-limit`. No fetch has been measured.

## Approaches

| | A: print, streaming | B: History… in the same tab | C: print, buffered (recommended) |
|---|---|---|---|
| What the person gets | A command; output appears as it arrives | A menu line; the tab switches to `less`, q returns to mosh | A command; output appears once the fetch is whole |
| Meets the 26 Nov rule | No | Partly (same tab, but picked, not wheel-driven) | No |
| Slow link | No time limit, Ctrl-C stops it; a dropped link can leave a copy that looks complete | Unmeasured | A time limit; a dropped link shows only an error |
| Safety | Remote text reaches the terminal unfiltered | Unproven signals: SIGUSR1, stopping mosh-client, an unproven SIGCONT repaint | Control characters stripped on the Mac |
| Code path | Bypasses `HostCommands.call`: loses the key check and ssh error wording | Changes `ConnectRunner` and `runAttached`, reserved for sitting-tested changes; touches `MenuModel.swift` (PR #252) | Reuses `HostCommands.call`, the gate and the error mapping of naming a window |
| Proof | Runner, but its CLI test cannot be written (no test target depends on the `macmosh` program, `Package.swift:25-26`) | Needs a two-Mac sitting before merge | All on a GitHub runner |
| Size | M | XL | M |

**Recommended: C.** It reuses paths
that are already tested, every tmux question is settled by a host test, and it can merge without the
owner's Macs. Its cost against A is the time limit: a buffered `--all` over a relay can run out of time and
show nothing. This draft answers that with a much longer limit for `--all` and one measured run (task 8).
B's same-tab idea is kept as input for the later in-tab try, after the classic-renderer choice.

## The design

### 1. The host script command

`host/macmosh-host` gets a read-only command:

```
history <desk> <window id> [--lines N | --all]
```

1. Arguments, checked in the style of `cmd_window_name` (`host/macmosh-host:1164-1200`). The order is
   fixed: exactly `<desk> <window id>`, then nothing, `--all`, or `--lines N`. Any other count, order or
   word (a repeated option, `--lines` with `--all`, an unknown option, an option before the desk) is a
   usage error, exit 2. The lines, each through `mm_usage_error`:
   - wrong shape: `macmosh-host: usage: history <desk> <window id> [--lines N | --all]`;
   - the window id is `@` and digits with no leading zero, so `@03` is refused with the line
     `window-name` uses: `macmosh-host: the window must be given by its id, such as @3`;
   - `N` is digits with no leading zero, from 1 to 9,999,999 (at most seven digits), else
     `macmosh-host: --lines takes a whole number from 1 to 9999999`.

   With neither option, N is 2,000. The Mac side checks the same things first (part 4), so these lines
   are reached only by a mismatch.
2. No `mm_require_server`, as in `window-name`: with no server there is no window.
3. The desk: `mm_valid_desk_name`, then `mm_session_id`. A missing desk is exit 4 with "no such desk".
4. The window: `mm_session_has_window`. A closed window is exit 4 with "That window has closed.", the same
   line `window-name` uses.
5. The pane: `mm_tmux list-panes -t "<session id>:<window id>" -F
   '#{pane_id}|#{pane_active}|#{alternate_on}|#{history_size}'`, keeping the line whose `pane_active` is 1.
   A window with several panes gives its active pane. If `list-panes` fails, or no line is active, or the
   pane id is not `%` and digits, or `history_size` is not digits, the window counts as closed: exit 4
   with "That window has closed.". `capture-pane` is never run without a checked `%n` target.
6. If `alternate_on` is 1 and `history_size` is 0: print "That window shows a full-screen program and has
   no earlier history." on stderr and exit 10. If `alternate_on` is 1 and there is history, the capture
   ends at the last history line (`-E -1`), so the full-screen program's screen is left out.
7. The capture: `out=$(mm_tmux capture-pane -p -J -t "<pane id>" -S -N 2>/dev/null)`, or `-S -` for
   `--all`, plus `-E -1` from step 6. Never `-e`. It is not piped through anything, and its exit status is
   checked before anything is printed:
   - non-zero, and `mm_session_has_window` now fails: exit 4 with "That window has closed.";
   - non-zero otherwise: exit 1 with "The remote Mac couldn't read that window's history.", logged as
     `mm_log history "<desk>: capture failed"`. tmux's own stderr is never passed on.
8. Size: if the capture is larger than the cap (32 MB, a placeholder until task 8), exit 1 with "That
   window's history is too large to fetch at once. Fetch fewer lines with --lines." Nothing is printed to
   stdout and nothing is cut short in silence. The length is taken in bytes under `LC_ALL=C`; that bash
   counts bytes this way is **unverified** and a host test pins it. Otherwise the text is printed and the
   script exits 0.
9. `mm_log history "<desk>: <result>"`. The pane's text is never logged.
10. `usage` gets one line. `MACMOSH_HOST_VERSION` goes to the next free minor version (part 3, "The gate's
    version"). `scripts/embed-host-script.sh` regenerates `Sources/MacMoshKit/Host/HostScriptSource.swift`.

### 2. The ssh call (`Sources/MacMoshKit/Host/HostCommands.swift`)

- `historyArguments(desk:window:amount:)`: a static function like `nameWindowArguments` (`:101`). It gives
  `["history", desk, id]` plus `["--lines", "N"]` or `["--all"]`. N is written from an `Int`, so it never
  has a leading zero.
- `call` (`:139-149`) gains two parameters with today's values as defaults: `timeout` (default
  `timeLimit`, 15 s) and `extraOptions` (default none), passed on to `SSHInvocation.argv` (`Sources/MacMoshKit/SSH/SSHInvocation.swift:48-52`).
  It also hands back whether `ProcessRunner` stopped ssh at the limit (`CommandResult.timedOut`), since
  `SSHProbe.classify` gives `.timedOut` for that and also for ssh's own connect time-out
  (`Sources/MacMoshKit/SSH/SSHProbe.swift:42-44`; `ConnectTimeout=5`, `SSHInvocation.swift:41`). Every
  existing call stays as it is.
- `history(on:address:desk:window:amount:)` calls it with:
  - a limit of 120 s for a line count and 600 s for `--all`. Both are placeholders until task 8 measures a
    real fetch;
  - no compression option (task 9).
- The outcome:
  - exit 0: the text, cleaned and trimmed (below);
  - exit 10: `HistoryError.fullScreen`;
  - exit 4 with the closed line: `WindowNameError.windowClosed`, read as `nameWindow` reads it (`:110-118`);
  - exit 4 otherwise: `noSuchDesk`, as today;
  - exit 2 whose stderr holds the line `usage: macmosh-host <subcommand>`: an old script that has no
    `history` (`host/macmosh-host:2546`, `:2645-2648`). It gets the gate's sentence,
    `DeskFormat.historyNeedsNewerScript`. Without this, `scriptMessage` (`:191-198`) would show the usage
    text's last line, "Uninstall --key <base64 key>.";
  - any other exit 2, and exit 1: the script's own last line through `scriptMessage`;
  - stopped at the limit (`timedOut` true): "The remote Mac didn't answer within N seconds.", with the
    limit actually used. `noAnswer` (`:151-153`) is built from the fixed 15 s and is not reused;
  - ssh's own connect time-out, and a dropped link (`.unreachable`, exit 255, `SSHProbe.swift:59`): the
    existing wording from `error(for:)`.
- **Size.** A stdout larger than the script's cap is refused with the same sentence as step 8. This guards
  against a mismatched script; it does not bound memory, because `ProcessRunner` has already collected the
  whole output.
- **Cleaning.** It runs over the text's Unicode scalars (`unicodeScalars`), not over `Character`s, because
  Swift counts "\r\n" as one `Character` and a filter that keeps newlines would keep the CR. Dropped: U+0000
  to U+001F except U+0009 (tab) and U+000A (newline), U+007F, and U+0080 to U+009F. Kept: everything else.
  Invalid UTF-8 has already become U+FFFD when the output was decoded
  (`Sources/MacMoshKit/Run/ProcessRunner.swift:75`). This runs whatever tmux does, because whether
  `capture-pane` without `-e` or `-C` can pass a raw escape through is unverified. A host test (part 5)
  shows what tmux does.
- **Trimming.** After cleaning, trailing lines that are empty or only spaces are dropped (a fresh pane's
  blank screen, `-J`'s kept trailing spaces). When nothing is left, nothing is printed and the exit code
  is 0.
- The whole output is collected before anything is printed (`ProcessRunner.swift:75`). A dropped link ends
  in an error, never in a copy that looks whole.

### 3. The gate and the words (`DeskFlow.swift`, `Format/DeskFormat.swift`)

- `DeskFlow.historyNeeds` and `DeskFlow.history(...)`, built like `nameWindow`
  (`Sources/MacMoshKit/Host/DeskFlow.swift:312-327`): `HostInstaller.isAtLeast` on the check's
  `scriptVersion`, and nothing is sent to an older script.
- **The gate's version.** `historyNeeds` must equal the version that first ships `history`. It is 0.15.0 at
  the time of writing, but the draft design for #261 (setup without Homebrew) also claims 0.15.0.
  So `historyNeeds`, `MACMOSH_HOST_VERSION` and the version pin
  (`Tests/MacMoshHostTests/StatusReportTests.swift:454`) are set together when the pull request is rebased
  onto main, and a MacMoshKitTests test checks in this pull request that `historyNeeds` equals the embedded
  script's version (the next script bump relaxes it to "at least"). The usage-text mapping in part 2 is
  the fallback if they ever drift.
- **The window.** `--window` takes a number or an id. An id is checked with `HostStatus.isWindowId`. A
  number is mapped to an id through the check's report (`HostStatus.Window.index` to `.id`), as
  `askWindow` does (`DeskFlow.swift:357-375`): no such number gives "There is no window 7 in Den.", and a
  report without ids gives `DeskFormat.noWindowIDs`. With no `--window`, a desk with one window uses it;
  otherwise the desk's windows are listed with `DeskFormat.numberedWindows` and the result is the failure
  "Name one with --window, such as --window 3." Nothing is sent to the remote Mac until the window is known.
  The script still checks that the id is one of the desk's windows (part 1, step 4).
- **The result.** `DeskFlow.history(...) async -> (result: DeskResult, text: String?)`. It runs `onDesk`
  (`DeskFlow.swift:415-431`), whose body stores the cleaned text in a local variable; `text` is non-nil
  only when `result.code` is 0. Inside the body, `HistoryError.fullScreen` becomes
  `DeskResult.failure(DeskFormat.historyFullScreen)` and `WindowNameError.windowClosed` becomes
  `DeskResult.failure(DeskFormat.windowClosed)`, as `nameWindow` does (`:347-351`). Otherwise
  `DeskFormat.message` would print the bare case name (`DeskFormat.swift:34-36`).
- **The words.** `DeskFormat.historyNeedsNewerScript(_:version:for:)`, in the shape of
  `nameWindowNeedsNewerScript` (`DeskFormat.swift:231-235`):
  `"Reading a window's history needs the MacMosh script \(DeskFlow.historyNeeds) or newer, and \(w.name) has \(has)."`,
  plus `" Update it with: macmosh prepare \(w.id) --fix"` for terminal wording. The command line needs
  that remedy, since it never replaces the script itself. `DeskFormat.historyFullScreen` is "That window
  shows a full-screen program and has no earlier history."

### 4. The command line (`Sources/macmosh/DeskCommand.swift`)

- `History`, registered beside `NameWindow` (`:33-39`, `:179`): `macmosh desk history <mac> <desk>
  [--window <number or @id>] [--lines N | --all]`. The name and place are question 2.
- It runs `checkedForDesk` (`:7`), then `deskFlow().history(...)`. The text is written to stdout with
  `FileHandle.standardOutput`, never through `ui.say`, and nothing else goes to stdout. The reason goes to
  stderr through `finishPlainly` (`:21-27`), with a non-zero exit code on any failure.
- Its own usage errors, checked before any check or ssh: `--lines` outside 1 to 9,999,999 gives
  "--lines takes a whole number from 1 to 9999999."; `--lines` with `--all` gives "Give --lines or --all,
  not both." A `--lines` value that is not a number is refused by ArgumentParser in its own words (not
  re-read for this draft), as for every other option of the program.
- **Ctrl-C.** Read from the code: `ProcessRunner.run` starts ssh in a process group of its own
  (`ownProcessGroup: true`, `Sources/MacMoshKit/Run/ProcessRunner.swift:31`; `POSIX_SPAWN_SETPGROUP`,
  `:275-276`), and only `runAttached` ignores SIGINT in the parent (`:91`). So Ctrl-C ends `macmosh` at
  once, and ssh is left running until it next writes to the closed pipe (SIGPIPE is set back to default,
  `:268`). That the terminal sends Ctrl-C's signal to its foreground process group only is the usual
  job-control rule, not re-read here (unverified). On a stalled link the left-over ssh can last a long
  time, because a batch ssh has no ServerAlive options (`SSHInvocation.swift:41`). For a fetch that may
  run for minutes this is not acceptable, so `History` ignores SIGINT's default action while it fetches
  and, on SIGINT, cancels the fetch task. `ProcessRunner`'s cancellation handler (`:58-64`) then stops
  ssh's whole group (`kill(-pid, …)`, `:143`, `:148`). The command exits non-zero with nothing on stdout.
- The command's abstract (`:32`) is updated to include history.
- It is a thin layer: no test target depends on the `macmosh` program (`Package.swift:25-26`).

### 5. What happens on failure

| Case | What the person sees |
|---|---|
| Script older than the gate | The gate's sentence, with `macmosh prepare <id> --fix`; no ssh call |
| Old script reached anyway (stale report) | The same sentence (part 2, exit 2 with the usage line) |
| Desk gone | The existing "no such desk" wording |
| Window closed, before or during the fetch | "That window has closed." |
| No `--window`, several windows | The numbered list, then "Name one with --window, such as --window 3." |
| Full-screen program, no earlier history | "That window shows a full-screen program and has no earlier history." |
| Full-screen program with earlier history | The earlier history, without the program's screen |
| capture-pane fails otherwise | "The remote Mac couldn't read that window's history." |
| Too large | "That window's history is too large to fetch at once. Fetch fewer lines with --lines." |
| Bad argument | The command line's own sentence (part 4) |
| Key locked | The existing key message (`HostCommands.swift:141-143`) |
| ssh refused, host key changed, unreachable, link dropped | The existing `SSHProbe.classify` wording (`HostCommands.swift:171-188`); a dropped link is `.unreachable` with ssh's last line |
| Time ran out | "The remote Mac didn't answer within N seconds.", with the real N; nothing printed to stdout |
| ssh's own connect time-out | The existing time-out wording |
| Ctrl-C | The fetch stops and ssh's group is stopped (part 4) |
| Nothing to show | Nothing printed, exit 0 |

### 6. Older versions on the other machine

- **New app, older script.** The gate refuses before ssh. The app replaces the script at its next check
  (remote-script-update design `:9-14`). The command line does not: its check is `StatusChecker`
  (`Sources/macmosh/Output.swift:26-29`), and script replacement lives only in the app's `MenuRefresher`
  and `ScriptUpdates` (`Sources/MacMoshKit/Menu/MenuRefresher.swift:71`). That is why the terminal's
  sentence names `macmosh prepare <id> --fix`. If a stale report let a call through, the old script answers
  exit 2 with its usage (`host/macmosh-host:2645-2648`), which part 2 maps to the same sentence.
- **Older app, new script.** It keeps working: the status report's format is unchanged and the new
  command is only called by a new app. As after any change to the script, its checklist then shows "This
  MacMosh is older than the script on the remote Mac. Update MacMosh." (`WorkhorseChecks.swift:169-171`), and
  it leaves the newer script alone.

### 7. Files

`host/macmosh-host`, `Sources/MacMoshKit/Host/HostScriptSource.swift`, `HostCommands.swift`,
`DeskFlow.swift`, `Format/DeskFormat.swift`, `Sources/macmosh/DeskCommand.swift`, new tests, one docs
page. None is in PR #252's list of changed files (checked on 14 December 2026). No menu
copy, board file, `ConnectPlanner` or `ConnectRunner` changes.

**Other draft designs that touch the same code.** Whichever lands second rebases and adapts:

- The draft for #99 (command line and MCP) adds `DeskResult.cause`, `HostCommandError.noAnswer` in
  `error(for:)`, and command-line exit codes, with 10 for not-ready, 11 for no answer and 12 for an
  unknown Mac. The host script's exit 10 here (full-screen) is never passed through as the command's exit
  code; under #99 a full-screen refusal is cause `failed`, exit 1. History's own time-out sentence carries
  the real limit, so it stays separate from #99's `noAnswer`, or `noAnswer` learns to carry the limit.
- The draft for #136 (desks on This Mac) makes `HostCommands.call` branch for This Mac. `call`'s new
  `timeout` and `extraOptions` parameters and the `timedOut` flag must survive that branch: the time limit
  applies to the local run too, and `extraOptions` applies to ssh only.
- The draft for #261 claims script 0.15.0 too (part 3, "The gate's version").

## How it is tested

**MacMoshHostTests**, a new `HistoryTests.swift`, on real tmux on a `macmosh-test-` socket
(`Tests/MacMoshHostTests/Support/HostHarness.swift:3-40`), on a GitHub runner. It records `tmux -V` in its
output.

- `seq 1 3000` in a desk: the default fetch leaves out line 1 and includes line 3000; `--all` includes
  both; `--lines 10` gives 10 history lines plus the visible screen (this proves or disproves the `-E`
  inference).
- A line wider than the pane, then `--lines 1`: shows whether `-S` counts screen rows or joined lines under
  `-J`.
- Exit 4 for a missing desk, and exit 4 with "That window has closed." for a closed window.
- A stubbed `list-panes` that prints nothing: exit 4 with "That window has closed.", and `capture-pane` is
  not run.
- A stubbed `capture-pane` that fails: exit 1 with the fixed sentence, and no tmux text on stderr.
- Exit 2, with its line, for `@03`, `x`, `--lines 0`, `--lines 010`, `--lines x`, `--lines 12345678`,
  `--lines` with `--all`, a repeated `--all`, and an option before the desk.
- A pane that writes `\033[?1049h` and stays, with no history before it: exit 10. This proves tmux's
  alternate-screen flag in practice, not only in the manual.
- `seq 1 3000`, then `\033[?1049h` and a marker on the alternate screen: the fetch includes line 3000 and
  not the marker. This settles whether earlier history stays readable.
- A capture over the cap (with a small cap set for the test): exit 1 with the too-large sentence and
  nothing on stdout. This also pins the byte count under `LC_ALL=C`.
- A fresh pane: exit 0 (the Mac side trims what comes back).
- A window with two panes and a marker in each: only the active pane's marker comes back.
- Read-only: `list-windows`, `list-buffers`, `history_size` and `pane_in_mode` are the same before and
  after.
- A pane that prints raw escape bytes into its history: the test records what `capture-pane -p -J` gives
  back. The Swift cleaning holds either way.
- The version pin moves: `Tests/MacMoshHostTests/StatusReportTests.swift:454` expects 0.14.3 today.

**MacMoshKitTests**, with the existing fake runner:

- `HostCommandsTests`: the argument shapes, the remote string, the limits (120 s and 600 s), no
  compression option, and every other call still at 15 s with no extra option.
- The outcome map: 0, 1, 2 with the real old-script usage text (it gives the gate's sentence, not
  "Uninstall --key …"), 2 with another line, 4 with the closed line, 4 without it, 10, 255 (`.unreachable`),
  stopped at the limit (with the real seconds in the sentence), and ssh's connect time-out (the existing
  wording).
- Cleaning: ESC, BEL, DEL, a bare "\r" and U+009B removed; "a\r\nb" becomes "a\nb"; newline, tab and
  other UTF-8 kept.
- Trimming: trailing blank and space-only lines dropped; an all-blank result gives no text and exit 0.
- A stdout over the cap is refused.
- `DeskFlow`: a 0.14.3 report gets the refusal (with `macmosh prepare … --fix` in terminal wording) and
  makes no call; a bad window id or an unknown number makes no call; a number maps to its id; no
  `--window` with one window uses it, with several lists them; full-screen and closed give their sentences,
  never a case name; `historyNeeds` equals the embedded script's version.

**Local gate:** `scripts/check.sh` (embedded copy and shellcheck). Focused runs also include the
repo-rule suites (`AppBundleTests`, `ReleaseScriptRulesTests`).

**Only a person at a Mac can check** (read-only, with the owner's yes):

- The size and time of a default fetch and an `--all` fetch over the relay. This sets the two limits and
  the size cap.
- How the printed copy scrolls in iTerm2 and Terminal.

## The work

| # | Task | Size | Before the owner decides? |
|---|---|---|---|
| 1 | Host `history` command, usage line, version bump, re-embed | M | Yes, on a draft branch |
| 2 | `HistoryTests.swift` on real tmux, version pin | M | Yes |
| 3 | `HostCommands`: `call` parameters and `timedOut`, `history`, outcome map, cleaning, trimming, size, limit wording, tests | M | Yes (compression left off) |
| 4 | `DeskFlow.history`, the gate, window by number, `DeskFormat` words, tests | S | Yes |
| 5 | CLI `desk history`, Ctrl-C handling, abstract updated | S | Yes, under the name question 2 settles |
| 6 | Build-log line and an issue comment; PR says "Part of #184" | S | Yes |
| 7 | `docs/` page: looking back over a slow link today (copy mode Page Up and search; Claude Code's PgUp and scroll speed; the new command). Claude Code's pages are read again and saved, with the date read, when the page is written | S | No: question 5 |
| 8 | One timed, read-only fetch on the owner's slow link; set the limits and the cap from it | S | No: needs his yes and his Macs |
| 9 | Compression, if the owner chooses it after task 8 | S | No |

Tasks 1 to 6 can be one pull request, or two (the host part, then the Mac part). The pull request can stay
a draft until question 1 is answered.

## Questions for the owner

1. Build this print-only fetch, given it does not meet the 26 November rule? (a) Yes, as the building
   block for later work **(recommended)**; (b) only the host command; (c) not now.
2. What is the command called, and does it page? (a) `macmosh desk history`, next to `name-window`, printing
   only **(recommended)**; (b) `macmosh desk history`, opening a pager when stdout is a terminal; (c) a
   top-level `macmosh history`, as issue #184 proposed with `less -R`.
3. What should a full-screen window give? (a) Its earlier history when it has some, a one-line refusal
   when it has none **(recommended)**; (b) a refusal whenever a full-screen program runs; (c) its visible
   screen anyway.
4. How much does a fetch read by default? (a) 2,000 lines **(recommended)**; (b) 10,000 lines; (c)
   everything.
5. May the `docs/` page (task 7) describe Claude Code's own scrolling keys and settings? It is new public
   wording about another company's product. (a) Yes, from its pages read again when the page is written
   **(recommended)**; (b) only tmux's copy mode and the new command; (c) no page.

## Sources

All read on 14 December 2026 unless marked.

- tmux 3.8 manual, https://raw.githubusercontent.com/tmux/tmux/3.8/tmux.1 (lines 2798-2875):
  "Capture the contents of a pane. If -p is given, the output goes to stdout"; "-S and -E specify the
  starting and ending line numbers, zero is the first line of the visible pane and negative numbers are
  lines in the history. '-' to -S is the start of the history and to -E the end of the visible pane. The
  default is to capture only the visible contents of the pane."; "-N preserves trailing spaces at each
  line's end and -J preserves trailing spaces and joins any wrapped lines; -J implies -T."; "If -a is
  given, the alternate screen is used, and the history is not accessible."
- Same manual, format table (lines 7301, 7362, 7423, 7447):
  "alternate_on … 1 if pane is in alternate screen"; "history_size … Size of history in lines";
  "pane_active … 1 if active pane"; "pane_in_mode … Number of modes pane is in".
- Same manual (lines 5311, 8520-8522): history-limit, "Set the maximum number of lines held in pane
  history."
- tmux 3.8 source, https://raw.githubusercontent.com/tmux/tmux/3.8/screen.c (lines 688-721): "Enter
  alternative screen mode. A copy of the visible screen is saved and the history is not updated."
- tmux CHANGES, https://raw.githubusercontent.com/tmux/tmux/3.8/CHANGES: line 1014, "Add a -T flag to
  capture-pane to stop at the last used cell instead of the full width" (3.3a to 3.4); line 1753, "Add -N
  to capture-pane to preserve trailing spaces." (3.0a to 3.1); line 2689, "capture-pane learnt '-p' to
  send to stdout" (1.7 to 1.8). The entry that added `-J` was not found.
- mosh FAQ, https://mosh.org/: "Mosh synchronizes only the visible state of the terminal. … For now, the
  workaround is to use screen or tmux on the remote side."
- ssh_config(5), OpenBSD upstream, https://man.openbsd.org/ssh_config.5: "Compression: Specifies whether to
  use compression. The argument must be yes or no (the default). … it is not recommended to enable
  compression for connections that share trusted and untrusted traffic."
- ssh(1), OpenBSD upstream, https://man.openbsd.org/ssh.1, `-C`: "Compression is desirable on modem lines
  and other slow connections, but will only slow down things on fast networks."
- sshd_config(5), OpenBSD upstream, https://man.openbsd.org/sshd_config.5, Compression: "The default is
  yes."
- OpenSSH commit 1d5340fce2 (authored 2026-09-22, committed 2026-09-30), its commit message,
  https://github.com/openssh/openssh-portable/commit/1d5340fce24526719e32aebc4c721fc228182ace (read
  14 December 2026): "As an extra precaution, use only Huffman coding when compressing plaintexts, as this
  algorithm does not use a dictionary. But, this results in a reduction of compression effectiveness." The
  commit is in OpenSSH 10.6p1 and not in 10.5p1 (GitHub's comparison of tags `V_10_5_P1` and `V_10_6_P1`).
  The code itself: 10.6p1's packet.c calls `deflateInit2` with `Z_HUFFMAN_ONLY`
  (https://raw.githubusercontent.com/openssh/openssh-portable/V_10_6_P1/packet.c, lines 813-814); 10.5p1
  used level 6 (https://raw.githubusercontent.com/openssh/openssh-portable/V_10_5_P1/packet.c, lines 814
  and 1046).
- Claude Code, https://code.claude.com/docs/en/fullscreen.md and
  https://code.claude.com/docs/en/settings-reference.md. Not read again for this draft: the words
  below are as issue #184 comment 3 records them, read on 26 November 2026. "`PgUp` / `PgDn` | Scroll up or
  down by half a screen"; "Set `CLAUDE_CODE_SCROLL_SPEED` to multiply the base scroll distance."; "The
  classic renderer keeps the conversation in your terminal's native scrollback so `Cmd+f` and tmux copy
  mode work as usual." That `/scroll-speed` sets the scroll speed is only an aside in that comment and is
  **unverified**. Task 7 reads and saves both pages again before any of this is written in `docs/`.

**Unverified:** the oldest tmux with `-J`; whether `capture-pane` without `-e` can pass raw escapes;
whether `-S -N` with no `-E` ends at the bottom of the visible pane (an inference); whether `-S` counts
screen rows under `-J`; whether earlier history stays readable while the alternate screen is on; the GitHub
runner's tmux version; that bash counts bytes in `${#out}` under `LC_ALL=C`; that the terminal sends
Ctrl-C to its foreground process group only; that each wheel tick is a round trip; whether `less` ships
with macOS; the remote Mac's OpenSSH version; the OpenSSH version macOS ships on the Mac you sit at and
whether Apple's `ssh_config` changes the Compression default; the size and time of any fetch over a relay;
MacMosh's minimum tmux version; Claude Code's pages as they stand today.
