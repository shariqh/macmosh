# Setting up without Homebrew: MacMosh gets tmux, then mosh, itself (#261): design

Written on 14 December 2026. Answered on 15 December 2026: 1 (b) tmux and mosh ship together, 2 (a), 3 (a), 4 (a), 5 (b) MacMosh's CI builds mosh and publishes it with its source. The parts that rest on 1 (a) and 5 (a) are not yet amended.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C
and takes parts from the others. Each pull request built from it says "Part of #261".

## Why

Today MacMosh needs Homebrew on both Macs. Issue #261: "A person without Homebrew has to install a package
manager, with an administrator's password, to get two small programs. macOS ships neither."

Issue #261 asks that, when Homebrew is missing, `Finish setting up…` gets the two programs from their own
projects.

The issue sets the rules for that: download the official files, check each against a SHA-256 written into
MacMosh, put the programs in MacMosh's own folder with no password, let `Remove MacMosh` take them away, and
"Where Homebrew's mosh and tmux are installed, MacMosh uses them as it does today."

The two programs are not equally ready. tmux has an official Apple silicon build with a published digest
(Sources 4, 5). mosh's only ready-made Mac file is a 2022 package with no digest on GitHub, whose
signatures and unpacking are unverified (Sources 13, 14). So this draft gets both, in stages: tmux first,
mosh after a test run on GitHub's Macs answers the open questions. Every stage is a pull request that can
merge on its own.

## What the person gets

Nothing new to learn. The same `Finish setting up…` button opens the same prepare tab, which prints
`ChecklistFormat.text` (`ChecklistFormat.swift:7-24`) and the fix lines. The board shows no checklist rows
and gains nothing. Where Homebrew is installed, nothing changes but one thing: `--fix` asks Homebrew only for
the tools that are missing (step 4).

**Stage A (tmux).** On a remote Mac without Homebrew, before the fix, the tab prints (a failing row is
`✗ title: detail` and a `   Fix:` line, `ChecklistFormat.swift:18`, `:21`, `:29`):

```
On the remote Mac:
✗ mosh and tmux are installed: mosh-server and tmux aren't installed on Attic. MacMosh gets tmux from GitHub.
   Fix: macmosh prepare --fix does this.
```

and `--fix` prints, with task 7 in place (X.Y.Z is the script's next version, step 6):

```
$ macmosh prepare attic --fix
Installing macmosh-host X.Y.Z and its login agent on Attic.
Getting tmux 3.8a from github.com/tmux/tmux-builds.
Copying tmux to Attic.
Starting the desk server on Attic through its login agent.
```

The script goes first because the tmux copy waits for the new script (step 4, row 6). On a remote Mac set
up for the first time there is no status report until the script is installed, so the tools row is
"unknown" (`WorkhorseChecks.swift:139`) and gets no automatic fix (`Checklist.swift:224`). Today Homebrew's
tools arrive on the second press for the same reason. Task 7 makes one press enough, for both paths. Until
it lands, the first press installs the script and the second brings tmux.

Until stage B lands, a remote Mac without Homebrew has tmux but no `mosh-server`, so after the fix the row
still fails, with today's words and today's Homebrew tab (`WorkhorseChecks.swift:152-154`):

```
✗ mosh and tmux are installed: mosh-server isn't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.
   Fix: run macmosh prepare attic --install-homebrew
```

A Mosh connection to that Mac falls back to Plain ssh, the way Tabs already falls back to mosh outside
iTerm2 (`ConnectRunner.swift:99`), if the owner picks that (question 2):

```
mosh-server isn't installed on Attic. Opening over ssh instead.
```

When the download or the copy goes wrong, one line says what happened, and a second offers the Homebrew
tab, so a person is never stuck waiting for a MacMosh release (step 5 maps each cause):

```
Couldn't reach github.com from this Mac. Nothing changed.
Or install Homebrew instead: run macmosh prepare attic --install-homebrew
```

**Stage B (mosh), only if the test run passes.** The same fix adds:

```
Getting mosh 1.4.0 from github.com/mobile-shell/mosh.
Copying mosh-server to Attic.
Putting mosh on this Mac.
```

The row then passes and prints only `✓ mosh and tmux are installed` (`ChecklistFormat.swift:17`); the
versions appear only in `--json` output.

## Goals, non-goals and anti-goals

**Goals**

- On a remote Mac without Homebrew, `Finish setting up…` gets tmux with no password (stage A).
- Then `mosh-server` on the remote Mac and `mosh-client` with its `mosh` script on the Mac you sit at
  (stage B), behind a test run that must pass first.
- Every file is checked against a SHA-256 written into MacMosh before it reaches any Mac's disk.
- Homebrew's tools come first wherever they are installed, and the desk server's own tmux client is always
  the program that started it (step 6).
- `Remove MacMosh` removes what MacMosh fetched, by name.
- tmux's licence notices travel with it: the release's `LICENSES.tar.gz`, pinned, sits beside tmux
  (Source 10).
- Every stage merges as its own pull request.

**Non-goals**

- Carrying mosh or tmux inside MacMosh.app (the issue rules it out).
- Removing the Homebrew path. Its one change: `--fix` asks Homebrew only for the missing tools.
- Building anything from source. tmux's build needs "a C compiler, make, yacc (or bison) and pkg-config"
  (Source 3); whether a stock macOS lacks a compiler is unverified, and installing the Command Line Tools
  opens a dialog or needs `sudo` (Source 27).
- Any Mac other than Apple silicon. MacMosh is Apple silicon only.
- Updating MacMosh's tmux apart from a MacMosh release.
- A Mac App Store build (#213) with this feature; see question 1.

**Anti-goals**

- No password, no `sudo`, and nothing written outside `~/.macmosh` on the remote Mac or MacMosh's support
  folder on the Mac you sit at.
- No download on the remote Mac. It never needs to reach GitHub.
- No file MacMosh did not check by SHA-256 is ever run.
- No new words for the normal case: a passing row prints only its title.
- No scheduled job and no new runner.

## Constraints

**Project rules** (context.md): no third-party dependencies, with mosh and tmux the two exceptions (rule
1); "remote Mac", Apple silicon only (rule 2); fewer words, a message only when something is wrong (rule
3); placeholders only (rule 4); outside facts cited or marked unverified (rule 5); tests use temporary
folders (rule 7); "Part of #261" (rule 8); no Oxford commas in marketing copy (rule 9). Focused test runs
include `AppBundleTests` and `ReleaseScriptRulesTests`. Changing live public wording (README, landing page)
needs the owner's approval (issue #242; question 3).

**Earlier decisions, which this draft changes and must update**

- `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:337`: "mosh is installed | Auto: `brew install
  mosh`. If Homebrew is missing: instructions".
- `…v1-design.md:352`: "Homebrew, mosh and tmux are installed | Auto for mosh and tmux. Homebrew's own
  installer runs in a password tab".
- `…v1-design.md:412`: "Everything is in the user's home folder. Nothing needs root, and nothing listens on
  the network." This draft keeps that.
- `…v1-design.md:414-423`: design 7.11 lists six things, and Remove "deletes the first five". This draft
  adds a seventh (question 3 decides when it shows).
- `…v1-design.md:429-434`: macOS 15 is "Homebrew's supported floor, which is where mosh comes from". tmux
  3.8a's own minimum is also macOS 15 (Source 8), so the floor stays.
- `…v1-design.md:466`: a command over ssh "gets a bare `PATH` without Homebrew, so mosh must be told where
  its server is (`--server`)".
- `…v1-design.md:580`: "MacMosh runs mosh (GPL-3) and tmux (ISC) as separate programs that Homebrew
  installs. It doesn't include them." It still won't include them; the sentence changes to name both
  sources (step 9).
- `docs/superpowers/specs/2026-11-23-main-window-design.md:149`: "MacMosh never runs as root and never sees
  a password". This draft keeps that.
- `docs/build-log.md:122`: the owner refused a third-party helper app (SwiftBar). Nothing here adds one.

**Code facts that bind**

- The prepare tab is text: `ChecklistFormat.text` prints `✓ title` for a pass, `✗ title: detail` and one
  `   Fix:` line for a failure (`ChecklistFormat.swift:17-21`, `:26-35`). A row carries one `FixAction`.
  `CheckOutcome` is used only by the checklist code (`Checklist`, `WorkhorseChecks`, `DailyMacChecks`,
  `ChecklistFormat`, `PrepareCommand`); the board shows no checklist rows.
- The fix loop acts only on `.automatic` outcomes (`Checklist.swift:224`), in the order of
  `WorkhorseChecks.outcomes` (`WorkhorseChecks.swift:21-22`): tools before the script, the script before
  the desk server.
- `WorkhorseChecks.tools` treats any tool with a path as installed (`WorkhorseChecks.swift:140-144`), and
  the Homebrew fix always runs `brew install mosh tmux` (`Checklist.swift:115`, `:237-238`).
- The host script appends Homebrew's folders to `PATH` (`host/macmosh-host:14`). `mm_tmux`
  (`host/macmosh-host:30`), `mm_server_up` (`:61`) and the two attach calls (`exec tmux …`, `:1779`,
  `:1797`) find tmux through that `PATH`. Desk shells are login shells (`exec -l "$shell"`, `:1866`).
- `mm_tool_records` reports `command -v tmux` and `command -v mosh-server` (`host/macmosh-host:2306`,
  `:2313`); the app accepts a `tool` line of any name (`HostStatus.swift:216-220`).
- `protectedFolders` names the reported tmux path in its Full Disk Access step (`WorkhorseChecks.swift:276-280`).
- `cmd_uninstall` removes only names MacMosh makes, never a whole folder, and says it "kept $MACMOSH_HOME
  because it holds files MacMosh didn't put there" when anything else remains (`host/macmosh-host:2147-2157`, the line at `:2156`).
- `HostInstaller.updateCommand` (`HostInstaller.swift:95-97`) is the proven way to copy bytes over ssh
  stdin: a `.new-<token>` file, a `wc -c` check, `chmod`, `mv`, and removal of its own file on failure.
  `ScriptUpdateCommandTests` runs it through `/bin/sh`, `/bin/zsh`, `/bin/bash` and `/bin/csh`
  (`ScriptUpdateCommandTests.swift:5`), because the remote login shell runs it.
- The updater allows only https redirects to GitHub's two asset hosts (`UpdateFetch.allowedRedirect`,
  `UpdateNetwork.swift:40-48`; `UpdateFetch.follow`, `:53`) and throws `FetchProblem`: `.transport`,
  `.status(Int)`, `.badRedirect`, `.tooManyRedirects` (`:31`). Its size-capped hashing is inline in the
  private `stream(_:into:progress:)`, which writes every piece to a `.part` file (`UpdateDownloader.swift:106-142`),
  so it cannot be called from elsewhere. The updater sends `User-Agent: MacMosh/<appVersion>`
  (`UpdateDownloader.swift:111`, `ReleaseFeed.swift:61`).
- `Checklist` has no network: its inits take runner, paths, store, checker, keys, hints (and `local`)
  (`Checklist.swift:136-150`), and `PrepareCommand.swift:46-48` builds it.
- `Checklist.failed` and `HostInstaller.reason` show the last stderr line, or the exit code when there is
  none (`Checklist.swift:268-273`, `HostInstaller.swift:163-168`).
- `CommandResult.stdout` is a `String` (`CommandRunner.swift:6`), so a program's binary output cannot come
  back through the runner.
- `ConnectRunner.connect` receives the check, and with it `CheckResult.status`
  (`ConnectRunner.swift:87`, `StatusChecker.swift:9`), so the connect step can see the remote Mac's tool
  lines without another ssh call. A missing local mosh stops the connection (`ConnectRunner.swift:105-108`),
  and `--fix` cannot install it without Homebrew (`DailyMacChecks.swift:39-42`).
- The default connection mode is mosh (`Sources/MacMoshKit/Model/Workhorse.swift:33`).
- `ToolFinder.extraFolders` is a fixed `static let` (`ToolFinder.swift:6`); `ConnectCommand.swift:24` and
  `Checklist.swift:176-177` call `find` without folders.

**Outside facts that bind** (each in Sources)

- tmux-builds offers "macOS arm64 (Apple Silicon)" and needs nothing "beyond a standard macOS
  installation" (Source 4).
- v3.8a, published 10 December 2026: `tmux-3.8a-macos-arm64.tar.gz`, 727,056 bytes,
  `sha256:548ea629c0439c44d8fdae413af509aa26e1ede9fc579fd9bdd731ef7d918aa9`; `LICENSES.tar.gz`, 5,923 bytes,
  `sha256:8ca7257508bc598d9688cc1fe86fe50bf22666ebf700eff09bf9ddb293155753` (Source 5).
- The release job deletes and recreates a release, so files under one tag can change (Source 7). The pin
  in MacMosh is the real check.
- The arm64 program is ad-hoc signed and needs macOS 15 or later (Source 8, a header parse; never run).
  Apple silicon accepts an ad-hoc signature (Source 23).
- mosh 1.4.0 (October 2022) is still mosh's latest release. GitHub lists no digest for its files
  (Source 13).
- "The `mosh-client` binary must exist on the user's machine, and the `mosh-server` binary on the remote
  host." (Source 16.) `--server` names the server command, and "The server helper is unprivileged and can be
  installed in the user's home directory." (Source 17.)
- mosh is GPL-3.0-or-later. Section 6d binds whoever conveys its object code (Sources 11, 12).

## Approaches

**A. tmux only, mosh left to Homebrew.** Smallest. It hashes in memory and copies over ssh like
`HostInstaller`. It gives half of what issue #261 asks for and has no planned path to mosh. Its sketch showed a
check mark on a row whose mosh was missing, and it never test-ran the tmux it installed.

**B. Both programs at once.** The best experience on paper. It bets the first release on the 2022 mosh
package, which issue #261 reports unsigned (Source 15, the issue author's own inspection). The signatures of
its programs, how to unpack it and the licence reading are unverified. Its new `macmosh-host install-tools`
subcommand would run before the script fix in the same pass, so it fails on any remote Mac with an older
script. Its uninstall deleted a whole folder, against the script's named-files rule.

**C. Staged: tmux now, mosh after a test run (recommended).** It ships what is proven, keeps mosh as planned
pull requests behind a probe, needs no new subcommand during the fix pass, and keeps uninstall to named
files. This draft recommends C, with these changes:

- Homebrew's tmux comes first, as the issue requires. C had MacMosh's copy win.
- The script records which tmux started the desk server and uses that one while the server is up, so a tmux
  appearing on `PATH` later never talks to a server of another build (step 6). C had only a script variable.
- The bytes stay in memory on the Mac you sit at, so there is no local file for a quarantine check. C
  refused a quarantine mark on a local file that never reaches the remote Mac.
- A's connect message, B's test run before the file goes into place, B's failure lines (shorter), and
  B's plan for mosh on the Mac you sit at.
- No weekly watcher workflow.

## The design

### Stage A: tmux on the remote Mac

**1. The pins** (`Sources/MacMoshKit/Setup/ToolPins.swift`, new). One value per file, built in code the way
`ReleaseFeed.swift:13-14` builds the updater's addresses:

| Pin | Address | Bytes | SHA-256 |
|---|---|---|---|
| tmux archive | `https://github.com/tmux/tmux-builds/releases/download/v3.8a/tmux-3.8a-macos-arm64.tar.gz` | 727,056 | `548ea629…8aa9` |
| tmux program inside it (stored path exactly `tmux`) | | 1,877,800 | `95d513eecf35282abe3bb32b13d2b4f53f3848f82252c7dfe680ce23f7a74c47` |
| tmux licences | `https://github.com/tmux/tmux-builds/releases/download/v3.8a/LICENSES.tar.gz` | 5,923 | `8ca72575…5753` |

The member's stored path, size and SHA-256 come from a `python3 -I` parse of the archive (Source 8,
two runs on 14 December 2026 that agree). They are not published by tmux-builds, so task 1's probe confirms
them. The pin also holds the version line the program should print, `tmux 3.8a`. That `tmux -V` prints
exactly this is unverified; the probe confirms it too.

**2. Fetching** (`Sources/MacMoshKit/Setup/ToolFetcher.swift`, new). It runs on the Mac you sit at only.

- **Network.** `Checklist` gains a `network: UpdateNetwork` parameter on both inits (`Checklist.swift:136`,
  `:141`). `PrepareCommand.swift:46` passes `URLSessionUpdateNetwork()` (`UpdateNetwork.swift:86`); tests pass
  the `URLProtocol` stand-in that `URLSessionUpdateNetworkTests` already uses.
- **Download.** `UpdateFetch.follow` with `User-Agent: MacMosh/<MacMoshInfo.version>`
  (`MacMoshKit.swift:3`), the updater's form, so only https and GitHub's two asset hosts are allowed.
- **Hashing.** A new shared helper in `Update/`, `UpdateFetch.collect(_ body: AsyncThrowingStream<Data, Error>,
  maxBytes: Int) async throws -> (Data, String)`, keeps the pieces in memory, stops at the first piece past
  `maxBytes`, and returns the bytes and their lower-case hex SHA-256. `UpdateDownloader` is left alone, so the
  updater does not change. A wrong size or digest stops here. No file is written, so no quarantine mark can
  arise on this Mac.
- **Unpacking in memory.** The runner cannot carry binary output (`CommandRunner.swift:6`), so it is not done
  by running `tar`. A parse of the archive found: gzip flags 0 (no optional fields), one
  ustar entry named exactly `tmux` with no prefix, typeflag `0`, then two zero blocks; 1,879,552 bytes once
  inflated (Source 8). The unpacker:
  1. checks the gzip magic and method 8, then reads FLG and skips FEXTRA, FNAME, FCOMMENT and FHCRC when
     their bits are set (gzip's layout per RFC 1952, which was not read: unverified; task 2's
     hand-built archives pin it down);
  2. inflates the raw DEFLATE with Apple's Compression framework, output capped at the member's pinned size
     plus 64 KiB for headers and skipped entries (whether Compression's zlib mode reads gzip's DEFLATE
     stream is unverified; task 2's tests prove it);
  3. checks the trailer's ISIZE against the inflated length; the CRC32 is not checked, since the member's
     SHA-256 covers the bytes that matter;
  4. walks the 512-byte tar headers, joining a ustar prefix and name with `/`; skips directories (typeflag
     `5`), pax headers (typeflag `x` or `g`) and any entry whose last name part starts with `._`; refuses the
     archive if a pax header carries a `path` or `size` record; stops at the first regular file (typeflag
     `0` or NUL) whose name equals the pinned path, `tmux`, exactly (so `./tmux` is refused);
  5. checks that member's size and SHA-256 against the pin. No match, or the end reached first, is a
     mismatch.

**3. Copying** (`Checklist.swift`, new `toolCopyCommand(token:byteCount:version:)` and
`licenceCopyCommand(token:byteCount:)`). One batch ssh call each, with the file on stdin, built like
`HostInstaller.updateCommand` and, like it, using only `&&`, `||`, `|` and `<` so it means the same in all
four shells (no `2>&1`, no braces):

```
mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/tmux.new-<token>
 && wc -c < ~/.macmosh/tools/bin/tmux.new-<token> | grep -qx ' *1877800'
 && chmod 755 ~/.macmosh/tools/bin/tmux.new-<token>
 && ~/.macmosh/tools/bin/tmux.new-<token> -V | grep -qx 'tmux 3.8a'
 && mv ~/.macmosh/tools/bin/tmux.new-<token> ~/.macmosh/tools/bin/tmux
 || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-<token>; exit 1'
```

- **Order.** The licence goes first, to `~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz` (mode 644, no test
  run), and tmux second, so a tmux in place always has its licence beside it. If the licence copy fails,
  tmux is not copied.
- **The test run.** The program runs once (`-V`) before it is moved into place, so a program macOS refuses
  is never installed.
- **The error line.** As `Checklist.failed` does, the last stderr line is shown. The cleanup always exits 1,
  so an exit code says nothing and is not shown. With stderr, the line is
  `tmux didn't go into place on Attic, so MacMosh removed it: <last stderr line>`; with empty stderr (for
  example a program killed with no message, unverified), `tmux didn't go into place on Attic, so MacMosh
  removed it.` A new small helper builds it; `failed` stays as it is.
- **Time limit.** 120 seconds, not `HostInstaller`'s 30 (`HostInstaller.swift:29`). On a timeout the line is
  `Copying tmux to Attic didn't finish in 120 seconds.`; a leftover `.new-<token>` is removed by uninstall.
- The remote Mac needs only `mkdir`, `cat`, `wc`, `grep`, `chmod`, `mv` and `/bin/sh`.

**4. Checks** (`WorkhorseChecks.tools`, `WorkhorseChecks.swift:137-155`). The title becomes "mosh and tmux
are installed" (`✓ mosh and tmux are installed` when it passes). Terms used below:

- *MacMosh's tmux*: the reported tmux path ends in `/.macmosh/tools/bin/tmux`. It *works* when its reported
  version equals the pin's (`3.8a`), or, from task 9, when a `tool tmux-next` line reports the pin's
  version. Any other tmux works when it has a path, as today.
- *Fits*: the report's `arch` is `arm64` and its `osVersion` is 15 or later. An empty field does not fit.
- *New script*: the report's `scriptVersion` is at least the version step 6 ships.

Rows are tried in order; the first that matches wins. "Names" is the missing tools joined with " and ",
as today (`WorkhorseChecks.swift:146`).

| # | Homebrew | tmux | mosh-server | Fits / script | passed | FixKind | Detail (Attic) | FixAction |
|---|---|---|---|---|---|---|---|---|
| 0 | (no report) | | | | nil | as today | today's "couldn't check" | nil |
| 1 | any | works | yes | any | true | `.auto` | `mosh-server 1.4.0 and tmux 3.8a.` (today's; text shows the title only) | nil |
| 2 | any | MacMosh's, empty version | any | new script | false | `.auto` | `tmux in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.` | `.automatic` (re-fetch, replace) |
| 3 | yes | none | any | any | false | `.auto` | today's: `<names> isn't/aren't installed on Attic. MacMosh installs them with its Homebrew.` | `.automatic` (`brew install` + the missing ones) |
| 4 | yes | works | no | any | false | `.auto` | as row 3, names `mosh-server` | `.automatic` (`brew install mosh` only, so MacMosh's tmux is not replaced under a running server) |
| 5 | no | none | any | fits, new script | false | `.auto` | `tmux isn't installed on Attic. MacMosh gets it from GitHub.` or, with mosh-server missing too, `mosh-server and tmux aren't installed on Attic. MacMosh gets tmux from GitHub.` | `.automatic` (fetch and copy) |
| 6 | no | none | any | fits, older script | false | `.auto` | as row 5 | nil: the script row's fix runs in this pass, and task 7's second look then meets row 5 |
| 7 | no | none | any | does not fit | false | `.passwordTab` | today's (`WorkhorseChecks.swift:153`) | today's `.tab(["prepare", id, "--install-homebrew"])` |
| 8 | no | works | no | any | false | `.passwordTab` | today's, names `mosh-server`: `mosh-server isn't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.` | today's tab (until stage B) |

A row 2 Mac with an older script cannot exist: MacMosh's tmux is copied only after the new script is in
place (row 6). A non-MacMosh tmux with an empty version still passes, as today. The new detail words in
rows 2 and 5 are a wording change for the owner (question 3). `protectedFolders` (`WorkhorseChecks.swift:276`)
shows the reported tmux path, and step 6 makes that the path of the tmux in use.

**5. The fix** (`Checklist.applyAutomaticFixes`, `Checklist.swift:235-239`). The `.toolsInstalled` case
picks Homebrew when the report has `brew`, with `brew install` and only the missing names
(`workhorseBrewCommand` becomes a function of them), and otherwise `ToolFetcher`, the licence copy and the
tmux copy. The struct comment that lists what `--fix` may do (`Checklist.swift:105-109`) gains "fetch tmux
into MacMosh's folder on the remote Mac". Each fetch failure prints one line, then
`Or install Homebrew instead: run macmosh prepare <id> --install-homebrew`:

| Cause | Line |
|---|---|
| `FetchProblem.transport` | `Couldn't reach github.com from this Mac. Nothing changed.` |
| `FetchProblem.status(n)` (a 404 while a release is recreated, for example) | `GitHub answered <n> for the tmux file. Nothing changed.` |
| `FetchProblem.badRedirect`, `.tooManyRedirects` (an asset host `allowedRedirect` does not know) | `GitHub sent the tmux file from a place MacMosh doesn't trust. Nothing changed.` |
| The body stream breaks partway | `The tmux download stopped partway. Nothing changed.` |
| Too many bytes, a wrong archive SHA-256, a missing member, or a wrong member size or SHA-256 | `The tmux file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed.` |

A pin that no longer matches leaves the tmux row failing, with the Homebrew offer, until a MacMosh release
moves the pin (question 4 asks the owner to accept that).

**6. Host script, the next free minor version at merge time** (written X.Y.0 here; 0.15.0 only if it merges
first). Design #184 also claims 0.15.0, and design #225
changes the script and relies on line 14 as it is. Whichever merges
second rebases line 14 and takes the next version.

- `host/macmosh-host:14` becomes `PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$MACMOSH_HOME/tools/bin"`.
  Homebrew stays first and test stand-ins stay ahead of both.
- **The tmux in use.** A new variable `MM_TMUX` is set once after line 14: the path in
  `$MACMOSH_HOME/tmux-in-use` when that file names an executable file, else `command -v tmux`. `mm_tmux`
  (`:30`) and both attach calls (`:1779`, `:1797`) run `"$MM_TMUX"` instead of `tmux`, so `mm_server_up`
  (`:61`) and every client talk to the server with the program that started it. `cmd_start` (`:130`), when
  the server is down, writes `command -v tmux` to `tmux-in-use` (a temporary file and `mv`), sets `MM_TMUX`,
  and starts the server with it. So a Homebrew tmux installed later takes over at the next desk-server
  start, and never before. Whether tmux clients and servers of different versions work together is
  unverified; this design avoids the case.
- `mm_tool_records` (`:2313`) reports `MM_TMUX` and its version, so the report, and with it the Full Disk
  Access step (`WorkhorseChecks.swift:276-280`), names the tmux actually in use.
- **Desk shells.** A desk shell inherits this `PATH`, but it is a login shell (`:1866`), and the system's and
  the person's startup files may rebuild `PATH`. Whether `~/.macmosh/tools/bin` is still there is
  unverified; the probe checks a login zsh, and the sitting checks `command -v tmux` in a real desk. MacMosh's
  own calls do not depend on it.
- `cmd_uninstall` (`:2147-2157`) also removes `tools/bin/tmux`, `tools/bin/tmux.new-*`,
  `tools/licenses/tmux-LICENSES.tar.gz`, `tools/licenses/tmux-LICENSES.tar.gz.new-*` and `tmux-in-use`, then
  runs `rmdir` on `tools/licenses`, `tools/bin` and `tools`. Still named files only.
- `HostScriptSource.swift` is regenerated with `scripts/embed-host-script.sh`.

**7. Connecting** (`ConnectRunner.swift:99-110`). In Mosh mode, the connect step acts as question 2 decides,
both when `check.status` exists and its `mosh-server` tool has no path, and when `findMosh()` finds no mosh on
this Mac. The recommended answer falls back to Plain ssh with one line:
`mosh-server isn't installed on Attic. Opening over ssh instead.` or
`mosh isn't installed on this Mac. Opening over ssh instead.` In Tabs mode outside iTerm2, the chain Tabs →
mosh → ssh prints one line, not two: `Tabs mode needs iTerm2, and mosh-server isn't installed on Attic.
Opening over ssh instead.` (or `…and mosh isn't installed on this Mac…`). No report means no change on the
remote side.

**8. Removal.** `Removal.whatIsRemoved` (`Removal.swift:15-22`) gains a seventh line, `Programs MacMosh got
for Attic: ~/.macmosh/tools`. Whether it is a fixed line for everyone or shows only when the remote Mac
reports a tool under `~/.macmosh/tools/bin` is question 3. (Whether `Removal` has the report when it runs is
not checked here; the second choice may need it passed in, a guess.) Design 7.11 gets the same row.

**9. Docs.** Design 7.5 (`:337`, `:352`), 7.11 (`:412-423`), 7.12 (`:429-434`), `:466` and `:580`;
`README.md:54` and `:90`; `marketing/index.html:464` and `:478`. Drafted sentences, for question 3. They
keep "the daily Mac", which the page and the README already use around them, name Homebrew as a requirement
only where it still is one (mosh, until stage B), and have no Oxford comma. None matches a pattern in
`MarketingPageTests.thePageKeepsTheWordingRules` (`MarketingPageTests.swift:138-147`): no "Intel", "App
Store", "cask", "tap", no "install MacMosh with Homebrew", no "!".

- `README.md:54`: "**[Homebrew](https://brew.sh)**, the package manager mosh comes from. MacMosh uses it to
  install mosh on both Macs and tmux on a remote Mac that has it; on a remote Mac without it, MacMosh gets
  tmux itself. On the daily Mac you install Homebrew yourself; for the remote Mac, the checklist names a
  command that runs Homebrew's installer."
- `README.md:90` and `marketing/index.html:464`: "Its tab installs mosh and tmux with Homebrew, or gets tmux
  itself on a remote Mac without Homebrew, and puts MacMosh's small script and its login agent on the remote
  Mac."
- `marketing/index.html:478` (the Homebrew entry): "The package manager mosh comes from. MacMosh uses it to
  install mosh on both Macs and tmux on a remote Mac that has it; without it, MacMosh gets tmux itself. On
  the daily Mac you install it yourself; for the remote Mac, the checklist names a command that runs its
  installer."
- `…v1-design.md:580`: "MacMosh runs mosh (GPL-3) and tmux (ISC) as separate programs. Homebrew installs
  them, or MacMosh gets tmux from tmux's own releases. It doesn't include them."

### Later stage A: a new tmux pin

When a MacMosh release carries a newer tmux pin, the next `Finish setting up…` compares the reported version
of MacMosh's tmux, and only MacMosh's, with the pin. A Homebrew tmux of another version is never touched.

- The copy always puts the new program at `tools/bin/tmux.next`, never over `tools/bin/tmux`. `cmd_start`
  (`:130`), when the server is down, moves `tmux.next` into place before it records the tmux in use. So a
  desk server that starts between the report and the copy is harmless: the new program waits for the next
  start.
- The script reports a `tool tmux-next <path> <version>` line. While it matches the pin, the row passes
  (row 1), and the next press does not download again. When the desk server is down, the fix's existing
  kickstart (`Checklist.swift:250-254`) runs `start`, which moves it.
- Uninstall adds `tools/bin/tmux.next`. `docs/releasing.md` gets a short note on moving a pin.
- Replacing an ad-hoc-signed program may drop a Full Disk Access grant given to it. That is unverified, and
  the sitting checks it.

### Stage B: mosh (only after the probe passes and question 5 is answered)

- **Pin.** `mosh-1.4.0.pkg` from mosh's GitHub release (Source 13), which lists no digest. mosh.org points to
  a "signed release announcement" for the SHA-256 of the source tarball (Source 13). Whether that
  announcement (https://mosh.org/mosh-1.4.0-released.html, not read) also gives the `.pkg`'s
  SHA-256, and how its signature is checked, is unverified and is a research question before task 10. If it
  does, MacMosh pins that digest and cites it. Only if it does not does MacMosh's release author compute
  one on first download, which is trust on first download (question 5). The pin also holds the SHA-256 of
  each program taken out of the package.
- **Unpacking** happens in memory or in a private temporary folder on the Mac you sit at. How to take the
  programs out without installing the package is the probe's question; `pkgutil --expand-full` is one
  candidate and is unverified. What the package holds and whether it is signed come only from issue #261's
  own inspection (Source 15); the probe checks both.
- **Remote Mac.** `mosh-server` goes to `~/.macmosh/tools/bin/mosh-server` with the same copy and a
  `--version` test run. `ConnectPlanner.swift:71` appends `:$HOME/.macmosh/tools/bin` to the `--server`
  `PATH`, after Homebrew's folders. mosh puts that string into the ssh command unquoted (Source 17), as it
  does today with `$PATH`. Uninstall adds `tools/bin/mosh-server` and its `.new-*`.
- **An older MacMosh on a second Mac you sit at** sees `mosh-server` in the report and passes the row, but
  its `--server` `PATH` lacks MacMosh's folder, so its mosh connection fails with mosh's own error. MacMosh
  cannot help that without writing outside its folder. Updating that MacMosh fixes it, and the release notes
  say so.
- **Mac you sit at.** `mosh-client` and the `mosh` script go to MacMosh's support folder, under
  `Tools/bin`. `ToolFinder.find` gains a `folders:` parameter that defaults to `extraFolders`
  (`ToolFinder.swift:6-16`); `extraFolders` stays a fixed list of Homebrew's folders. The two call sites that
  look for mosh, `ConnectCommand.swift:24` and `Checklist.swift:176`, pass `ToolFinder.extraFolders` plus
  `paths.supportDir` + `Tools/bin` (`Paths.swift:5`), so tests that pass `Paths.test` never look in the real
  support folder. `pathWithFolderOf` already puts the found folder first on `PATH` so that `mosh` finds
  `mosh-client` by name (`ConnectPlanner.swift:96-103`). `DailyMacChecks.mosh` (`DailyMacChecks.swift:32-43`)
  becomes `.automatic` without Homebrew. The `mosh` script needs `/usr/bin/perl`, which is unverified on
  macOS 15 and 26. The support folder's name holds a space, and how the `mosh` script handles that is
  unverified; the probe uses a folder with a space.
- **Removal on the Mac you sit at.** The issue says `Remove MacMosh` removes them again. The local programs
  go when the last remote Mac is removed, by name.

### What happens on failure

| Failure | What MacMosh does |
|---|---|
| Any fetch failure (step 5's table) | Its line, then the Homebrew offer; the rest of `--fix` goes on (`Checklist.swift:224` loop). Nothing changed. |
| Wrong size or SHA-256 for good (a replaced release, Source 7) | As above, on every press, with the Homebrew offer each time, until a MacMosh release moves the pin (question 4). |
| Download stops partway | Nothing was written anywhere. The next press starts again. |
| ssh drops or the disk fills during the copy | `wc -c` fails, the `.new-<token>` file is removed, the old program stays. A leftover is removed by uninstall's `tmux.new-*`. |
| The program won't start on the remote Mac | The `-V` test run fails before `mv`; the file is removed; step 3's line is shown. |
| The licence copy fails | tmux is not copied. The line says so; nothing else changed. |
| The licence is in place, the tmux copy fails | The licence stays, harmless; the next press copies both again (the licence `mv` replaces itself); uninstall removes it. |
| The script fix fails | Row 6 holds: no tmux is copied, so an older script never meets a `tools/` folder it does not know, and its uninstall never leaves `tools/` behind with a misleading "kept" line (`host/macmosh-host:2156`). |
| Homebrew is installed later | `--fix` runs `brew install mosh` only (row 4). If the person installs Homebrew's tmux, it takes over at the next desk-server start (step 6), as the issue asks; MacMosh's copy stays until Remove. |
| tmux in `tools/bin` stops running (a later macOS, a damaged file) | The report's version is empty, so row 2 fetches it again. |

### An older version on the other machine

- **New app, an older script.** The tmux copy waits for the new script (row 6); the script fix runs in the
  same pass, and task 7's second look copies tmux.
- **Old app, new script.** The `tool` line format is unchanged and the app accepts a `tool` line of any name
  (`HostStatus.swift:216-220`), so a `tmux-next` line is ignored. The old app sees tmux and passes it. That
  includes a MacMosh tmux that no longer runs: the new script reports it with a path and no version, and the old
  app counts any tmux with a path (`WorkhorseChecks.swift:140-141`), so it shows as installed there until that
  app is updated. Its
  `HostInstaller` treats the newer script as too new and leaves it alone. Its own Remove runs the remote
  script's `uninstall`, which removes the new files too.
- **Old app on a second Mac you sit at, stage B on the remote Mac.** See stage B above: its mosh fails until
  it is updated.

## How it is tested

| Part | Proven by |
|---|---|
| Pins | `MacMoshKitTests`: https only, github.com only, 64 hex characters, sizes positive, version shape, member path without `/`. |
| Fetching | `MacMoshKitTests` with the `URLProtocol` stand-in (as `URLSessionUpdateNetworkTests`): the exact bytes pass; one changed byte is refused with no ssh call; too many bytes stop; a redirect to another host is refused; each `FetchProblem` maps to its line; the `User-Agent` is sent. |
| `UpdateFetch.collect` | `MacMoshKitTests`: the cap, the digest, a stream that throws. |
| In-memory unpacking | `MacMoshKitTests`: archives built by hand in Swift in a temporary folder: gzip with FNAME and FEXTRA set; a directory entry and a `._tmux` entry before `tmux`; a pax `x` header with no path record (skipped) and one with `path=` (refused); `./tmux` (refused); a wrong member hash (refused). Also one archive made by `/usr/bin/tar` in a temporary folder, with and without `COPYFILE_DISABLE=1` (its effect is unverified; the hand-built `._` case covers it either way). |
| Checks | `MacMoshKitTests`, pure functions: every row of step 4's table, with its exact detail and action. |
| The fix | `MacMoshKitTests` with the fake runner: the exact copy strings, the stdin bytes, the licence before tmux, no tmux copy after a failed licence copy, the 120-second limit, the fix order, `brew install` with only the missing names, the Homebrew offer after each failure. |
| The copy in every shell | `MacMoshHostTests`, beside `ScriptUpdateCommandTests`: `toolCopyCommand` and `licenceCopyCommand` run through `/bin/sh`, `/bin/zsh`, `/bin/bash` and `/bin/csh` in a temporary `HOME`, with a stub program on stdin: the good case; a short file; a program that prints the wrong version; a program that exits non-zero. Each checks the result and that no `.new-*` file is left. |
| Connect fallback | `MacMoshKitTests`: a report without `mosh-server` in Mosh mode; no local mosh; Tabs outside iTerm2 prints one line; no report means no change. |
| Removal | `MacMoshKitTests`: seven lines, or six and seven as question 3 decides. |
| Host script | `MacMoshHostTests` through `HostHarness`, which sets a temporary `HOME` and removes `MACMOSH_HOME` (`HostHarness.swift:36-39`): the `PATH` ends with `…:/usr/local/bin:$HOME/.macmosh/tools/bin`; a stub whose name exists nowhere else, placed in `$HOME/.macmosh/tools/bin`, is found; `start` writes `tmux-in-use`; a logging stub `tmux` added to the stubs folder after `start` is not called while the server is up; the tool record names `MM_TMUX`; uninstall removes the named files and keeps a file MacMosh did not put there (beside `AgentTests.swift:163`). The harness inherits the runner's `PATH` (`HostHarness.swift:43-44`) and CI installs Homebrew's tmux (`.github/workflows/ci.yml:25`), so a "MacMosh's tmux is found when nothing else is" test is left to the probe. |
| Real files, real Macs | New workflow `.github/workflows/tools-probe.yml` on `macos-15` and `macos-26`, run by hand and on pull requests that change `ToolPins.swift` or the workflow, never on other host-script pull requests, so ordinary CI time does not change. It runs `brew uninstall tmux` if the runner has it (unverified whether the image does; `ci.yml:25` installs it). The opt-in test, `LiveToolDownloadTests`, runs only when `MACMOSH_LIVE_TOOLS=1`; it downloads the real files, records any quarantine mark, and writes the checked program to `$RUNNER_TEMP/tools-bin/tmux`. The job then runs the exact copy command locally into a temporary `HOME`, `tmux -V`, a detached session, a check for `/usr/share/terminfo/74/tmux-256color`, and a login zsh with that `PATH` running `command -v tmux`. Last, it appends `$RUNNER_TEMP/tools-bin` to `$GITHUB_PATH` so the harness, which inherits the runner's `PATH`, runs `MacMoshHostTests` against tmux-builds' tmux (about 50 minutes per OS). For stage B it also answers: the package's digest, how to unpack it, what it holds, whether its arm64 programs are signed, whether `/usr/bin/perl` exists, and whether mosh works to localhost (UDP on runners is unverified). |

All focused runs include `AppBundleTests` and `ReleaseScriptRulesTests`.

**Only a person at two Macs can check:** colours, mouse copying and Tabs in iTerm2 with tmux-builds' tmux;
`command -v tmux` in a real desk shell; whether the firewall asks about, blocks or ignores a `mosh-server` in
MacMosh's folder started over ssh (Source 26 covers only software signed by a certificate authority); whether
Gatekeeper treats a program copied over ssh differently; whether a Full Disk Access grant survives a replaced
program. That is a sitting with Homebrew hidden on the remote Mac (task 8).

## The work

Each task is one pull request that says "Part of #261". "Before" means it can be built before the owner
answers anything. None of these files are in pull request #252's hunks: the new workflow is its own file, so
`ci.yml` is not touched, and the design-spec edits are far from #252's note after line 777.

| # | Task | Size | Before? |
|---|---|---|---|
| 1 | Probe workflow `tools-probe.yml` and the opt-in `LiveToolDownloadTests` (`MACMOSH_LIVE_TOOLS=1`), with the stage B questions | M | Yes |
| 2 | `ToolPins`, `UpdateFetch.collect` and `ToolFetcher`: download, hash, in-memory unpack, member hash, licence file; `Checklist`'s `network` parameter | M | Yes |
| 3 | Host script, next free minor version: `PATH`, `MM_TMUX` and `tmux-in-use`, the tool record, uninstall names, re-embed, host tests and the four-shell copy tests | M | Yes |
| 4 | Checks and the copy fix: row title, step 4's table, licence then tmux, failure lines, `brew install` of the missing names, time limit, tests | M | Builds before; merges after questions 1 and 3 |
| 5 | Connect when mosh is missing on either Mac | S | After question 2 |
| 6 | Removal's seventh line, design 7.5, 7.11, 7.12, `:466`, `:580`, README `:54` and `:90`, `marketing/index.html:464` and `:478` | S | Builds before; merges with task 4, after question 3 |
| 7 | One press: after the script fix on a Mac that had no report or an older script, look again once and run the remaining automatic fixes. It helps the Homebrew path too | S | Yes |
| 8 | Sitting on two Macs with Homebrew hidden on the remote Mac | S | After tasks 2-4 merge |
| 9 | A new tmux pin: `tmux.next`, the `tmux-next` record, the move at `start`, the `docs/releasing.md` note | M | After question 4 |
| 10 | Stage B, remote Mac: `mosh-server` pin, copy, `--server` `PATH`, uninstall | L | After the probe passes and question 5 |
| 11 | Stage B, Mac you sit at: support-folder tools, `ToolFinder`'s `folders:`, `DailyMacChecks.mosh`, removal with the last remote Mac | L | After task 10 |

Stage A (tasks 1-8) is about L in all. Stage B is about XL with its probe work.

## Questions for the owner

1. **Release order:** (a) tmux now, mosh after the probe passes (recommended); (b) wait and ship both
   together; (c) tmux only, mosh stays with Homebrew. If the Mac App Store build (#213) goes ahead, its
   guideline 2.5.2 forbids downloading code, so that build would switch
   this off and keep Homebrew only; does that change your answer?
2. **Until mosh arrives, a Mosh connection when mosh is missing on either Mac** (the remote Mac's
   `mosh-server`, or `mosh` on the Mac you sit at, which `--fix` cannot install without Homebrew):
   (a) falls back to Plain ssh with one line, and Tabs outside iTerm2 goes straight to ssh with one line
   (recommended); (b) stops with a message, as a missing local mosh does today; (c) a Mac added where
   either side lacks mosh gets Plain ssh as its mode.
3. **The new words** (step 4 rows 2 and 5, step 5's failure lines, step 9's README, landing-page and design
   sentences, step 8's Removal line): (a) approve them as drafted, with the Removal line
   `Programs MacMosh got for Attic: ~/.macmosh/tools` shown only when the remote Mac reports a tool under
   `~/.macmosh/tools/bin` (recommended, no words for the normal case); (b) approve them with that line fixed
   for everyone; (c) change them (say how).
4. **MacMosh's tmux pin over time:** (a) a newer pin goes in at the next `Finish setting up…`, and a pin
   GitHub's file no longer matches leaves the tmux row failing, with the Homebrew offer, until a MacMosh
   release moves the pin (recommended); (b) the script update brings the new tmux by itself; (c) only when
   the person asks.
5. **Where mosh comes from in stage B:** (a) mosh's own 2022 package, downloaded on the person's Mac, so
   MacMosh never hosts mosh, checked against the signed announcement's digest if it gives one, else trust
   on first download (recommended if its arm64 programs are signed; whether this counts as conveying under
   GPL 6d is unverified); (b) MacMosh's CI builds mosh and publishes it with its source, which brings GPL 6d
   in; (c) mosh stays with Homebrew.

## Sources

All read on 14 December 2026 between 19:13 and 19:16 PST, unless marked.
Sources 10, 15, 26 and 27 were read again on 14 December 2026 at about 20:06 PST.

1. tmux licence, ISC: "Permission to use, copy, modify, and distribute this software for any purpose with or
   without fee is hereby granted…" https://raw.githubusercontent.com/tmux/tmux/master/COPYING
2. tmux dependencies: "tmux depends on libevent 2.x … It also depends on ncurses".
   https://raw.githubusercontent.com/tmux/tmux/master/README
3. tmux wiki: "Prebuilt tmux binaries are available from the tmux-builds repository." and "In addition, tmux
   requires a C compiler, make, yacc (or bison) and pkg-config."
   https://raw.githubusercontent.com/wiki/tmux/tmux/Installing.md (also read for the issue on 7 December
   2026: https://github.com/tmux/tmux/wiki/Installing)
4. tmux-builds README: "macOS arm64 (Apple Silicon)"; "The macOS binaries are not fully static due to system
   library dependencies. No external dependencies beyond a standard macOS installation are required."
   https://raw.githubusercontent.com/tmux/tmux-builds/main/README.md
5. tmux-builds latest release v3.8a, published 2026-12-10T12:03:41Z, with the file names, sizes and digests
   above. https://api.github.com/repos/tmux/tmux-builds/releases/latest (the archive's digest was also
   matched by `shasum -a 256` on a download).
6. tmux-builds build: `macos-15` runner, no signing or notarizing step.
   https://raw.githubusercontent.com/tmux/tmux-builds/main/.github/workflows/build.yml
7. tmux-builds release job: `gh release delete "$RELEASE_TAG" --repo ${GITHUB_REPOSITORY} --yes || true`.
   https://raw.githubusercontent.com/tmux/tmux-builds/main/.github/workflows/create-release.yml
8. The arm64 program inside the v3.8a archive (never run). Headers: `member tmux 1877800 0o755`, minimum
   macOS 15.0, loads only `/usr/lib/libSystem.B.dylib` and `/usr/lib/libresolv.9.dylib`, ad-hoc and
   linker-signed. The member hash: a `python3 -I` hash of that file and a second `python3 -I` parse of it,
   both on 14 December 2026, give `tmux 1877800 95d513eecf35282abe3bb32b13d2b4f53f3848f82252c7dfe680ce23f7a74c47`;
   the second parse also found gzip flags 0, one ustar entry named `tmux` with no prefix and typeflag
   `0`, then zero blocks, and 1,879,552 inflated bytes, measured on 14 December 2026; task 1's probe
   records it. https://github.com/tmux/tmux-builds/releases/download/v3.8a/tmux-3.8a-macos-arm64.tar.gz
9. ncurses in tmux-builds: `--with-terminfo-dirs=/etc/terminfo:/lib/terminfo:/usr/share/terminfo`.
   https://raw.githubusercontent.com/tmux/tmux-builds/main/scripts/build_ncurses.sh
10. tmux-builds `LICENSES.tar.gz` for v3.8a, listed with a `python3 -I` read of the archive in memory (its
    SHA-256 matched the pin above). It holds five files: `LICENSE.libevent`, `COPYING.ncurses`,
    `LICENSE.utf8proc`, `COPYRIGHT.musl` and `COPYING.tmux`. `LICENSE.libevent` is the 3-clause BSD licence
    ("Redistributions in binary form must reproduce the above copyright notice…"). `LICENSE.utf8proc` names
    its licence as `MIT "expat"`.
    https://github.com/tmux/tmux-builds/releases/download/v3.8a/LICENSES.tar.gz
11. mosh licence, GPL version 3 or later with an OpenSSL exception.
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/src/frontend/mosh-server.cc
12. GPL section 6d: "Convey the object code by offering access from a designated place … and offer
    equivalent access to the Corresponding Source in the same way through the same place at no further
    charge." https://raw.githubusercontent.com/mobile-shell/mosh/master/COPYING
13. mosh latest release `mosh-1.4.0`, published 2022-10-27T02:00:42Z; `mosh-1.4.0.pkg`, 1,552,367 bytes,
    `"digest": null` on GitHub. https://api.github.com/repos/mobile-shell/mosh/releases/latest. mosh.org,
    about the source tarball, not the package: "Extract mosh-1.4.0.tar.gz (SHA-256 in signed release
    announcement)", linking `mosh-1.4.0-released.html`, which was not read.
    https://mosh.org/
14. mosh's Mac package build: `x86_64-apple-macosx arm64-apple-macos`, joined with `lipo -create`.
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/macosx/build.sh
15. mosh.org: the heading above its `mosh-1.4.0.pkg` link reads "macOS 10.10 or later", and the page says
    "if you are using a package manager such as Homebrew or MacPorts, we suggest using it to get Mosh".
    https://mosh.org/. The page does not say what the package holds or whether it is signed. Issue #261, the
    issue author's inspection on 7 December 2026 (no saved output), says it holds `mosh`, `mosh-client` and
    `mosh-server` and is not signed; unverified here, and the probe checks both.
16. mosh README: "The `mosh-client` binary must exist on the user's machine, and the `mosh-server` binary on
    the remote host." https://raw.githubusercontent.com/mobile-shell/mosh/master/README.md
17. mosh manual: "--server=COMMAND … The server helper is unprivileged and can be installed in the user's
    home directory." https://raw.githubusercontent.com/mobile-shell/mosh/master/man/mosh.1. The `mosh`
    script: `$ssh_connection . "$server " . shell_quote( @server )`.
    https://raw.githubusercontent.com/mobile-shell/mosh/master/scripts/mosh.pl
18. Homebrew's tmux 3.8a and mosh 1.4.0 formulas: macOS bottles for arm64 only (`arm64_sequoia`,
    `arm64_tahoe`, `arm64_golden_gate`); Linux bottles (`arm64_linux`, `x86_64_linux`) also exist.
    https://formulae.brew.sh/api/formula/tmux.json, https://formulae.brew.sh/api/formula/mosh.json
19. Homebrew's mosh formula edits `mosh.pl` "to locate mosh-client without referring PATH".
    https://raw.githubusercontent.com/Homebrew/homebrew-core/HEAD/Formula/m/mosh.rb
23. Apple, macOS Big Sur 11.0.1 universal apps release notes: "the operating system enforces that any
    executable must be signed before it's allowed to run… a simple ad-hoc signature is sufficient"; "binaries
    signed this way cannot pass through Gatekeeper."
    https://developer.apple.com/tutorials/data/documentation/macos-release-notes/macos-big-sur-11_0_1-universal-apps-release-notes.json
24. Apple, `LSFileQuarantineEnabled`: "A Boolean value indicating whether the files this app creates are
    quarantined by default."
    https://developer.apple.com/tutorials/data/documentation/bundleresources/information-property-list/lsfilequarantineenabled.json
26. Apple, firewall settings: "Automatically allow downloaded signed software to receive incoming
    connections". https://support.apple.com/guide/mac-help/change-firewall-settings-on-mac-mh11783/mac
27. Installing the Command Line Tools. The manual page `xcode-select(1)` (`/usr/share/man/man1/xcode-select.1`,
    read on macOS 27.3) says `--install` "Opens a user interface dialog to request automatic installation of
    the command line developer tools." Homebrew's installer instead runs
    `execute_sudo "/usr/sbin/softwareupdate" "-i" "${clt_label}"`. https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh

**Unverified, and where each is settled:** whether tmux-builds' tmux and mosh's arm64 programs run on macOS
15 and 26 (probe); `tmux -V` printing `tmux 3.8a` (probe); the member's path, size and hash, recorded by the
probe (two local parses agree); `tmux-256color` on macOS 15 and 26 (probe); gzip's header fields and whether
Compression's zlib mode reads gzip's DEFLATE (task 2's tests); the effect of `COPYFILE_DISABLE=1` (task 2's
tests cover the case either way); whether a desk's login shell keeps `~/.macmosh/tools/bin` on `PATH` (probe
and sitting); what a killed program prints over ssh (step 3 handles empty stderr); whether the runner image
has tmux (probe); whether mosh's signed 1.4.0 announcement (https://mosh.org/mosh-1.4.0-released.html) gives
the `.pkg`'s SHA-256, and how its signature is checked (research before task 10); what the mosh package holds,
whether its arm64 programs are signed and how to unpack them (probe); `/usr/bin/perl` on macOS 15 and 26
(probe); quarantine and Gatekeeper on programs copied over ssh (probe and sitting); the firewall and
`mosh-server` (sitting); Full Disk Access after a replaced program (sitting); whether two tmux versions work
together (avoided by `tmux-in-use`); the GPL 6d reading (question 5); whether a stock macOS lacks a compiler
(not needed, since nothing is built).
