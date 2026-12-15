# Setting up without Homebrew: MacMosh gets tmux and mosh itself (#261): design

Written on 14 December 2026. Answered on 15 December 2026: 1 (b) tmux and mosh ship together, 2 (a), 3 (a), 4 (a), 5 (b) MacMosh's CI builds mosh and publishes it with its source. This version is amended to those answers; two new questions remain (see the end).

## What changed on 15 December 2026

The owner answered the five questions. This amendment rewrites the parts each answer touches and keeps the
rest. Its new code facts come from `main` at f2d92b1; the rest was written against `main` at 03ee659.

- **1 (b): tmux and mosh reach users in one release.** There is no release of tmux alone. The pull requests
  still merge one at a time, but until the last one no check row asks for MacMosh's programs, so nothing
  they add can run for a user (see "Shipping in one release"). "What the person gets", the release order,
  "The work" and the tests are rewritten for this. The old row 8 (tmux from MacMosh, mosh-server still
  missing) is gone.
- **2 (a): a missing mosh falls back to Plain ssh with one line.** With both programs in one release there is
  no window where MacMosh gives tmux but not mosh. Real cases remain, so task 5 stays: a pin that GitHub's
  file no longer matches (question 4 accepted that the row then fails until a release), GitHub unreachable
  while setting up, mosh removed by hand (Homebrew's or MacMosh's), and a Mac added but not yet set up.
  Task 5 no longer waits on anything.
- **3 (a): the words are approved as drafted**, and the Removal line shows only when the remote Mac reports a
  tool under `~/.macmosh/tools/bin`. Some approved sentences said that Homebrew is still needed for mosh.
  Those are redrafted for this answer set and go back to the owner as question 7. The approved failure lines
  stay, with the program's name in place of "tmux" where the line is about mosh.
- **4 (a): a pin moves only with a MacMosh release**, and a newer pin goes in at the next
  `Finish setting up…`. The same now holds for mosh's pin (see "Later: new pins").
- **5 (b): MacMosh's CI builds mosh and publishes it with its source.** mosh's 2022 package is no longer used.
  A new workflow builds mosh 1.4.0 for arm64 on a GitHub-hosted Mac and publishes the programs, their
  licences and the Corresponding Source together, as a prerelease on the MacMosh repository. MacMosh pins
  the files by SHA-256 as it pins tmux. The workflow is new infrastructure: this design proposes it (step 10),
  and it is not built until the owner has looked at it.
- **The Mac App Store build (#213)** still keeps Homebrew only: its guideline 2.5.2 forbids downloading code,
  so that build switches this off.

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
signatures and unpacking are unverified (Sources 13, 14). The owner chose (answer 5 (b)) that MacMosh builds
mosh from mosh's own source release, whose SHA-256 mosh's signed announcement gives (Source 33), and
publishes the build with its source. Both programs reach users in the same release (answer 1 (b)).

## What the person gets

Nothing new to learn. The same `Finish setting up…` button opens the same prepare tab, which prints
`ChecklistFormat.text` (`ChecklistFormat.swift:7-24`) and the fix lines. The board shows no checklist rows
and gains nothing. Where Homebrew is installed, nothing changes but one thing: `--fix` asks Homebrew only for
the tools that are missing (step 4).

On a remote Mac without Homebrew, before the fix, the tab prints (a failing row is `✗ title: detail` and a
`   Fix:` line, `ChecklistFormat.swift:18`, `:21`, `:29`):

```
On the remote Mac:
✗ mosh and tmux are installed: mosh-server and tmux aren't installed on Attic. MacMosh gets them from GitHub.
   Fix: macmosh prepare --fix does this.
```

and `--fix` prints, with task 7 in place (X.Y.Z is the script's next version, step 6):

```
$ macmosh prepare attic --fix
Installing macmosh-host X.Y.Z and its login agent on Attic.
Getting tmux 3.8a from github.com/tmux/tmux-builds.
Copying tmux to Attic.
Getting mosh 1.4.0 from MacMosh's releases on GitHub.
Copying mosh-server to Attic.
Starting the desk server on Attic through its login agent.
```

When this Mac has no mosh and no Homebrew, its own row's fix adds one line where that row's fix runs:

```
Putting mosh on this Mac.
```

The mosh file is downloaded once per press and serves both Macs.

The row then passes and prints only `✓ mosh and tmux are installed` (`ChecklistFormat.swift:17`); the
versions appear only in `--json` output.

The script goes first because the program copies wait for the new script (step 4, row 6). On a remote Mac
set up for the first time there is no status report until the script is installed, so the tools row is
"unknown" (`WorkhorseChecks.swift:139`) and gets no automatic fix (`Checklist.swift:224`). Today Homebrew's
tools arrive on the second press for the same reason. Task 7 makes one press enough, for both paths. Without
it, the first press installs the script and the second brings tmux and mosh.

When the download or the copy goes wrong, one line says what happened, and a second offers the Homebrew
tab, so a person is never stuck waiting for a MacMosh release (step 5 maps each cause):

```
Couldn't reach github.com from this Mac. Nothing changed.
Or install Homebrew instead: run macmosh prepare attic --install-homebrew
```

A Mosh connection to a Mac that still has no `mosh-server`, or from a Mac with no `mosh`, falls back to
Plain ssh, the way Tabs already falls back to mosh outside iTerm2 (`ConnectRunner.swift:99`) (answer 2 (a),
step 7):

```
mosh-server isn't installed on Attic. Opening over ssh instead.
```

## Goals, non-goals and anti-goals

**Goals**

- On a remote Mac without Homebrew, `Finish setting up…` gets tmux and `mosh-server` with no password.
- On the Mac you sit at without Homebrew, it gets `mosh-client` and its `mosh` script.
- Both reach users in one MacMosh release; no earlier release changes what a user sees (answer 1 (b)).
- Every file is checked against a SHA-256 written into MacMosh before it reaches any Mac's disk.
- Homebrew's tools come first wherever they are installed, and the desk server's own tmux client is always
  the program that started it (step 6).
- `Remove MacMosh` removes what MacMosh fetched, by name.
- Licence notices travel with each program: tmux's release `LICENSES.tar.gz`, pinned, sits beside tmux
  (Source 10), and MacMosh's mosh licence file, pinned, sits beside mosh.
- MacMosh's mosh build is published with its Corresponding Source, in the same place, as GPL version 3
  section 6d asks (step 10).
- Every task merges as its own pull request.

**Non-goals**

- Carrying mosh or tmux inside MacMosh.app (the issue rules it out).
- Removing the Homebrew path. Its one change: `--fix` asks Homebrew only for the missing tools.
- Building anything on a person's Mac. MacMosh's CI builds mosh; tmux comes ready-made. tmux's build needs "a
  C compiler, make, yacc (or bison) and pkg-config" (Source 3); whether a stock macOS lacks a compiler is
  unverified, and installing the Command Line Tools opens a dialog or needs `sudo` (Source 27).
- Changing any of mosh's source files. MacMosh builds mosh's release as it is (step 10).
- Any Mac other than Apple silicon. MacMosh is Apple silicon only.
- Updating MacMosh's tmux or mosh apart from a MacMosh release.
- A Mac App Store build (#213) with this feature: that build keeps Homebrew only.

**Anti-goals**

- No password, no `sudo`, and nothing written outside `~/.macmosh` on the remote Mac or MacMosh's support
  folder on the Mac you sit at.
- No download on the remote Mac. It never needs to reach GitHub.
- No file MacMosh did not check by SHA-256 is ever run.
- No new words for the normal case: a passing row prints only its title.
- No scheduled job and no new runner. The mosh build runs by hand on a GitHub-hosted runner.
- No stored secret in the mosh build workflow.
- No MacMosh release that a mosh build can block or stall (step 10, "Not the latest release").

## Constraints

**Project rules** (context.md): no third-party dependencies, with mosh and tmux the two exceptions (rule
1); "remote Mac", Apple silicon only (rule 2); fewer words, a message only when something is wrong (rule
3); placeholders only (rule 4); outside facts cited or marked unverified (rule 5); tests use temporary
folders (rule 7); "Part of #261" (rule 8); no Oxford commas in marketing copy (rule 9). Focused test runs
include `AppBundleTests` and `ReleaseScriptRulesTests`. Changing live public wording (README, landing page)
needs the owner's approval (issue #242; questions 3 and 7). Publishing anything, a release included, is
asked first (question 6).

**Earlier decisions, which this draft changes and must update**

- `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:337`: "mosh is installed | Auto: `brew install
  mosh`. If Homebrew is missing: instructions".
- `…v1-design.md:352`: "Homebrew, mosh and tmux are installed | Auto for mosh and tmux. Homebrew's own
  installer runs in a password tab".
- `…v1-design.md:412`: "Everything is in the user's home folder. Nothing needs root, and nothing listens on
  the network." This draft keeps that.
- `…v1-design.md:414-423`: design 7.11 lists six things, and Remove "deletes the first five". This draft
  adds a seventh (shown only when MacMosh's programs are there, answer 3 (a)).
- `…v1-design.md:429-434`: macOS 15 is "Homebrew's supported floor, which is where mosh comes from". tmux
  3.8a's own minimum is also macOS 15 (Source 8), and MacMosh's mosh build targets macOS 15 (step 10), so
  the floor stays.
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
  the desk server. So code that no row's outcome names never runs for a user; "Shipping in one release"
  rests on this.
- `WorkhorseChecks.tools` treats any tool with a path as installed (`WorkhorseChecks.swift:140-144`), and
  the Homebrew fix always runs `brew install mosh tmux` (`Checklist.swift:115`, `:237-238`).
- The host script appends Homebrew's folders to `PATH` (`host/macmosh-host:14`). `mm_tmux`
  (`host/macmosh-host:30`), `mm_server_up` (`:61`) and the two attach calls (`exec tmux …`, `:1779`,
  `:1797`) find tmux through that `PATH`. Desk shells are login shells (`exec -l "$shell"`, `:1866`).
- `mm_tool_records` reports `command -v tmux` and `command -v mosh-server` (`host/macmosh-host:2306`,
  `:2313`); the app accepts a `tool` line of any name (`HostStatus.swift:216-220`). The mosh-server version is
  the text inside `(mosh …)` in `mosh-server --version` (`host/macmosh-host:2309`, at f2d92b1).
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
- **Quarantine in MacMosh's own download** (at f2d92b1). The updater writes the zip itself: it creates the
  `.part` file and writes each piece with `FileHandle` (`UpdateDownloader.swift:117-124`). `App/Info.plist`
  has no `LSFileQuarantineEnabled` key, the key that makes "the files this app creates … quarantined by
  default" (Source 24). The stager then refuses a staged app that carries a quarantine mark, because "Nothing
  in this flow should set a quarantine mark" (`UpdateStager.swift:100-104`), read through the URL's
  quarantine properties. So MacMosh's own download sets no quarantine mark today, and treats one as a
  refusal.
- **The release feed reads "latest".** The updater asks GitHub for `releases/latest`
  (`ReleaseFeed.swift:49`) and offers nothing unless its tag starts with `v` (`ReleaseFeed.swift:76`). The
  release workflow's publish step reads `releases/latest` too, and fails when the latest tag is not a `vX.Y.Z`
  version: "$latest is published and higher than $RELEASE_TAG" (`macos-release-protected.yml:677-704`). The
  release producer starts only on tags `v*.*.*` (`macos-release.yml:7-10`). The publish job is the only job
  with `contents: write` and runs in the `macos-release` environment (`macos-release-protected.yml:502-509`);
  actions are pinned by commit (`ci.yml:23`).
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
- mosh's `--server` command puts only Homebrew's folders after `$PATH` (`ConnectPlanner.swift:71`).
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
- mosh 1.4.0 (27 October 2022) is still mosh's latest release; mosh's default branch has commits from March
  2026 but no release since (Source 32). Its source file `mosh-1.4.0.tar.gz` is 393,465 bytes with SHA-256
  `872e4b134e5df29c8933dff12350785054d2fd2839b5ae6b5587b14db1465ddd`, the digest mosh's signed announcement
  gives (Source 33) and Homebrew's formula pins (Source 19).
- mosh is "either version 3 of the License, or (at your option) any later version", with an exception for
  linking OpenSSL (Source 11). On macOS, mosh's configure uses Apple's CommonCrypto by default (Source 34).
- mosh needs protobuf; Homebrew builds mosh 1.4.0 against today's protobuf with `-std=gnu++17` (Source 19).
  Today's protobuf needs abseil (Source 36).
- "The `mosh-client` binary must exist on the user's machine, and the `mosh-server` binary on the remote
  host." (Source 16.) `--server` names the server command, and "The server helper is unprivileged and can be
  installed in the user's home directory." (Source 17.) "Mosh has a Perl dependency that is only required
  for client use." (Source 16.)
- GitHub's standard macOS arm64 runners for public repositories are `macos-latest`, `macos-15`, `macos-26`
  and `xcode-27` (Source 39).
- GitHub's latest release is never a prerelease or a draft (Source 41).

## Approaches

**A. tmux only, mosh left to Homebrew.** Smallest. It hashes in memory and copies over ssh like
`HostInstaller`. It gives half of what issue #261 asks for and has no planned path to mosh. Its sketch showed a
check mark on a row whose mosh was missing, and it never test-ran the tmux it installed.

**B. Both programs at once.** The best experience on paper. It bets the first release on the 2022 mosh
package, which issue #261 reports unsigned (Source 15, the issue author's own inspection). The signatures of
its programs, how to unpack it and the licence reading are unverified. Its new `macmosh-host install-tools`
subcommand would run before the script fix in the same pass, so it fails on any remote Mac with an older
script. Its uninstall deleted a whole folder, against the script's named-files rule.

**C. Staged: tmux now, mosh after a test run.** It ships what is proven, keeps mosh as planned
pull requests behind a probe, needs no new subcommand during the fix pass, and keeps uninstall to named
files.

**What this draft does after the owner's answers.** It ships both programs in one release, as B wanted,
built with C's parts and merged in C's small steps behind the check table (answer 1 (b)). B's 2022 package
is replaced by MacMosh's own build of mosh's source release (answer 5 (b)). It keeps these changes to C:

- Homebrew's tmux comes first, as the issue requires. C had MacMosh's copy win.
- The script records which tmux started the desk server and uses that one while the server is up, so a tmux
  appearing on `PATH` later never talks to a server of another build (step 6). C had only a script variable.
- The bytes stay in memory on the Mac you sit at, so there is no local file for a quarantine check, for the
  programs that go to the remote Mac. C refused a quarantine mark on a local file that never reaches the
  remote Mac.
- A's connect message, B's test run before the file goes into place, B's failure lines (shorter), and
  B's plan for mosh on the Mac you sit at.
- No weekly watcher workflow.

## The design

### Shipping in one release

Every task below merges on its own, and `main` stays releasable after each, because releases are cut from
`main`. Nothing reaches a user before task 11, and no feature flag is needed, because the design already
has one door:

- The fix runs only what a row's `.automatic` outcome names (`Checklist.swift:224`). Until task 11 changes
  `WorkhorseChecks.tools` (step 4's table) and `DailyMacChecks.mosh`, no outcome names the fetch, so
  `ToolFetcher`, the copy commands and the local install are code no user path calls. A test pins today's
  outcomes for every report until task 11 replaces it.
- The host script's changes (step 6) ship earlier and change nothing a user sees: `~/.macmosh/tools/bin`
  stays empty, so `PATH` finds what it found before, and `tmux-in-use` records the tmux the desk server
  already runs.
- `--server`'s extra folder (step 10) and `ToolFinder`'s extra folder (step 11) point at folders that stay
  empty until task 11.
- The Removal line shows only when the remote Mac reports a tool under `~/.macmosh/tools/bin` (answer 3 (a)),
  which cannot happen before task 11.
- The mosh build is published as a prerelease that is never "latest" (step 10), so the updater and the app
  release are unchanged by it.
- The README, the landing page and the design-spec sentences change in task 11 only.

The one earlier change a user can notice is task 5's connect fallback, and only where mosh is missing,
which today ends in mosh's own error.

### tmux and mosh on the remote Mac

**1. The pins** (`Sources/MacMoshKit/Setup/ToolPins.swift`, new). One value per file, built in code the way
`ReleaseFeed.swift:13-14` builds the updater's addresses:

| Pin | Address | Bytes | SHA-256 |
|---|---|---|---|
| tmux archive | `https://github.com/tmux/tmux-builds/releases/download/v3.8a/tmux-3.8a-macos-arm64.tar.gz` | 727,056 | `548ea629…8aa9` |
| tmux program inside it (stored path exactly `tmux`) | | 1,877,800 | `95d513eecf35282abe3bb32b13d2b4f53f3848f82252c7dfe680ce23f7a74c47` |
| tmux licences | `https://github.com/tmux/tmux-builds/releases/download/v3.8a/LICENSES.tar.gz` | 5,923 | `8ca72575…5753` |
| mosh archive | the MacMosh repository's release `mosh-1.4.0-macmosh.1`, file `mosh-1.4.0-macmosh.1-macos-arm64.tar.gz` | from the build | from the build |
| `mosh-server`, `mosh-client` and `mosh` inside it (stored paths exactly those names) | | from the build | from the build |
| mosh licences | the same release, file `mosh-1.4.0-macmosh.1-LICENSES.tar.gz` | from the build | from the build |

The tmux member's stored path, size and SHA-256 come from a `python3 -I` parse of the archive (Source 8,
two runs on 14 December 2026 that agree). They are not published by tmux-builds, so task 1's probe confirms
them. The pin also holds the version line the program should print, `tmux 3.8a`. That `tmux -V` prints
exactly this is unverified; the probe confirms it too.

The mosh values are known only after the first build (task 9). They come from the build's `SHA256SUMS` file,
and the pin pull request checks that each file's digest equals the `digest` GitHub records for the asset
(Source 41). The mosh pin also holds the version, `1.4.0`, which `mosh-server --version` prints inside
`(mosh 1.4.0)` on its first line: mosh prints "mosh-server (" PACKAGE_STRING ") [build " BUILD_VERSION "]"
to standard output (Source 11), and `AC_INIT([mosh], [1.4.0], …)` sets the package name and version
(Source 34). The build workflow records the exact line.

**2. Fetching** (`Sources/MacMoshKit/Setup/ToolFetcher.swift`, new). It runs on the Mac you sit at only.

- **Network.** `Checklist` gains a `network: UpdateNetwork` parameter on both inits (`Checklist.swift:136`,
  `:141`). `PrepareCommand.swift:46` passes `URLSessionUpdateNetwork()` (`UpdateNetwork.swift:86`); tests pass
  the `URLProtocol` stand-in that `URLSessionUpdateNetworkTests` already uses.
- **Download.** `UpdateFetch.follow` with `User-Agent: MacMosh/<MacMoshInfo.version>`
  (`MacMoshKit.swift:3`), the updater's form, so only https and GitHub's two asset hosts are allowed. The mosh
  files live on the MacMosh repository's releases, so they come through the same two hosts.
- **Hashing.** A new shared helper in `Update/`, `UpdateFetch.collect(_ body: AsyncThrowingStream<Data, Error>,
  maxBytes: Int) async throws -> (Data, String)`, keeps the pieces in memory, stops at the first piece past
  `maxBytes`, and returns the bytes and their lower-case hex SHA-256. `UpdateDownloader` is left alone, so the
  updater does not change. A wrong size or digest stops here. No file is written, so no quarantine mark can
  arise on this Mac.
- **Unpacking in memory.** The runner cannot carry binary output (`CommandRunner.swift:6`), so it is not done
  by running `tar`. A parse of the tmux archive found: gzip flags 0 (no optional fields), one
  ustar entry named exactly `tmux` with no prefix, typeflag `0`, then two zero blocks; 1,879,552 bytes once
  inflated (Source 8). MacMosh's own mosh archive is made the same way (step 10). The unpacker:
  1. checks the gzip magic and method 8, then reads FLG and skips FEXTRA, FNAME, FCOMMENT and FHCRC when
     their bits are set (gzip's layout per RFC 1952, which was not read: unverified; task 2's
     hand-built archives pin it down);
  2. inflates the raw DEFLATE with Apple's Compression framework, output capped at the pinned members' sizes
     plus 64 KiB for headers and skipped entries (whether Compression's zlib mode reads gzip's DEFLATE
     stream is unverified; task 2's tests prove it);
  3. checks the trailer's ISIZE against the inflated length; the CRC32 is not checked, since each member's
     SHA-256 covers the bytes that matter;
  4. walks the 512-byte tar headers, joining a ustar prefix and name with `/`; skips directories (typeflag
     `5`), pax headers (typeflag `x` or `g`) and any entry whose last name part starts with `._`; refuses the
     archive if a pax header carries a `path` or `size` record; takes each regular file (typeflag `0` or NUL)
     whose name equals a pinned path exactly (so `./tmux` is refused), and refuses a second entry with the
     same pinned name;
  5. checks each pinned member's size and SHA-256 against the pin. A missing member, a mismatch, or the end
     reached first is a mismatch.

**3. Copying** (`Checklist.swift`, new `toolCopyCommand(name:token:byteCount:versionTest:)` and
`licenceCopyCommand(name:token:byteCount:)`). One batch ssh call each, with the file on stdin, built like
`HostInstaller.updateCommand` and, like it, using only `&&`, `||`, `|` and `<` so it means the same in all
four shells (no `2>&1`, no braces). For tmux:

```
mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/tmux.new-<token>
 && wc -c < ~/.macmosh/tools/bin/tmux.new-<token> | grep -qx ' *1877800'
 && chmod 755 ~/.macmosh/tools/bin/tmux.new-<token>
 && ~/.macmosh/tools/bin/tmux.new-<token> -V | grep -qx 'tmux 3.8a'
 && mv ~/.macmosh/tools/bin/tmux.new-<token> ~/.macmosh/tools/bin/tmux
 || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-<token>; exit 1'
```

For `mosh-server` the name and size change, and the test run is
`~/.macmosh/tools/bin/mosh-server.new-<token> --version | grep -q '(mosh 1.4.0)'`. mosh prints its version
to standard output (Source 11), so no `2>&1` is needed.

- **Order.** For each program its licence goes first, to `~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz` or
  `~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz` (mode 644, no test run), and the program second, so a
  program in place always has its licence beside it. If a licence copy fails, its program is not copied.
  tmux goes before mosh; a failure with one does not stop the other.
- **The test run.** The program runs once (`-V` or `--version`) before it is moved into place, so a program
  macOS refuses is never installed.
- **The error line.** As `Checklist.failed` does, the last stderr line is shown. The cleanup always exits 1,
  so an exit code says nothing and is not shown. With stderr, the line is
  `<program> didn't go into place on Attic, so MacMosh removed it: <last stderr line>`; with empty stderr (for
  example a program killed with no message, unverified), `<program> didn't go into place on Attic, so MacMosh
  removed it.` (`<program>` is `tmux` or `mosh-server`.) A new small helper builds it; `failed` stays as it is.
- **Time limit.** 120 seconds, not `HostInstaller`'s 30 (`HostInstaller.swift:29`). On a timeout the line is
  `Copying <program> to Attic didn't finish in 120 seconds.`; a leftover `.new-<token>` is removed by uninstall.
- The remote Mac needs only `mkdir`, `cat`, `wc`, `grep`, `chmod`, `mv` and `/bin/sh`.

**4. Checks** (`WorkhorseChecks.tools`, `WorkhorseChecks.swift:137-155`). The title becomes "mosh and tmux
are installed" (`✓ mosh and tmux are installed` when it passes). Terms used below:

- *MacMosh's tmux* or *MacMosh's mosh-server*: the reported path ends in `/.macmosh/tools/bin/tmux` or
  `/.macmosh/tools/bin/mosh-server`. It *works* when its reported version equals the pin's (`3.8a`,
  `1.4.0`), or, from task 12, when a `tool tmux-next` line reports the pin's version. Any other tmux or
  mosh-server works when it has a path, as today.
- *Missing*: a tool with no path.
- *Fits*: the report's `arch` is `arm64` and its `osVersion` is 15 or later. An empty field does not fit.
- *New script*: the report's `scriptVersion` is at least the version step 6 ships.

Rows are tried in order; the first that matches wins. "Names" is the missing tools joined with " and ",
as today (`WorkhorseChecks.swift:146`).

| # | Homebrew | tmux | mosh-server | Fits / script | passed | FixKind | Detail (Attic) | FixAction |
|---|---|---|---|---|---|---|---|---|
| 0 | (no report) | | | | nil | as today | today's "couldn't check" | nil |
| 1 | any | works | works | any | true | `.auto` | `mosh-server 1.4.0 and tmux 3.8a.` (today's; text shows the title only) | nil |
| 2 | any | MacMosh's, not working | any | new script | false | `.auto` | `tmux in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.` | `.automatic` (re-fetch, replace) |
| 2m | any | works | MacMosh's, not working | new script | false | `.auto` | `mosh-server in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.` | `.automatic` (re-fetch, replace) |
| 3 | yes | missing | any | any | false | `.auto` | today's: `<names> isn't/aren't installed on Attic. MacMosh installs them with its Homebrew.` | `.automatic` (`brew install` + the missing ones) |
| 4 | yes | works | missing | any | false | `.auto` | as row 3, names `mosh-server` | `.automatic` (`brew install mosh` only, so MacMosh's tmux is not replaced under a running server) |
| 5 | no | missing or works | missing or works (at least one missing) | fits, new script | false | `.auto` | `<names> isn't/aren't installed on Attic. MacMosh gets it/them from GitHub.` | `.automatic` (fetch and copy the missing ones) |
| 6 | no | either missing | either missing | fits, older script | false | `.auto` | as row 5 | nil: the script row's fix runs in this pass, and task 7's second look then meets row 5 |
| 7 | no | either missing | either missing | does not fit | false | `.passwordTab` | today's (`WorkhorseChecks.swift:153`) | today's `.tab(["prepare", id, "--install-homebrew"])` |

Row 5's details are `tmux isn't installed on Attic. MacMosh gets it from GitHub.`,
`mosh-server isn't installed on Attic. MacMosh gets it from GitHub.` and
`mosh-server and tmux aren't installed on Attic. MacMosh gets them from GitHub.` The first is approved
(answer 3 (a)); the other two are new (question 7).

A row 2 or 2m Mac with an older script cannot exist: MacMosh's programs are copied only after the new script
is in place (row 6). When both of MacMosh's programs stop running, row 2 fetches tmux and the next press
meets row 2m. A non-MacMosh tmux or mosh-server with an empty version still passes, as today. Row 2's detail
is approved (answer 3 (a)); row 2m's, the same words for `mosh-server`, is new (question 7). `protectedFolders` (`WorkhorseChecks.swift:276`) shows the reported tmux path, and step 6
makes that the path of the tmux in use.

**5. The fix** (`Checklist.applyAutomaticFixes`, `Checklist.swift:235-239`). The `.toolsInstalled` case
picks Homebrew when the report has `brew`, with `brew install` and only the missing names
(`workhorseBrewCommand` becomes a function of them), and otherwise `ToolFetcher` and the copies of step 3 for
the missing or broken programs. The struct comment that lists what `--fix` may do (`Checklist.swift:105-109`)
gains "fetch tmux and mosh-server into MacMosh's folder on the remote Mac". Each fetch failure prints one
line, then `Or install Homebrew instead: run macmosh prepare <id> --install-homebrew`. `<program>` is `tmux`
or `mosh`:

| Cause | Line |
|---|---|
| `FetchProblem.transport` | `Couldn't reach github.com from this Mac. Nothing changed.` |
| `FetchProblem.status(n)` (a 404 while a release is recreated, for example) | `GitHub answered <n> for the <program> file. Nothing changed.` |
| `FetchProblem.badRedirect`, `.tooManyRedirects` (an asset host `allowedRedirect` does not know) | `GitHub sent the <program> file from a place MacMosh doesn't trust. Nothing changed.` |
| The body stream breaks partway | `The <program> download stopped partway. Nothing changed.` |
| Too many bytes, a wrong archive SHA-256, a missing member, or a wrong member size or SHA-256 | `The <program> file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed.` |

A pin that no longer matches leaves the row failing, with the Homebrew offer, until a MacMosh release
moves the pin (answer 4 (a)). The mosh files are MacMosh's own and are never recreated (step 10), so for
mosh this needs a fault on GitHub's side.

**6. Host script, the next free minor version at merge time** (written X.Y.0 here; 0.15.0 only if it merges
first). Design #184 also claims 0.15.0, and design #225
changes the script and relies on line 14 as it is. Whichever merges
second rebases line 14 and takes the next version.

- `host/macmosh-host:14` becomes `PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$MACMOSH_HOME/tools/bin"`.
  Homebrew stays first and test stand-ins stay ahead of both. `mm_tool_records` (`:2300`) then finds
  MacMosh's `mosh-server` too, with no other change.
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
  `tools/bin/mosh-server`, `tools/bin/mosh-server.new-*`, `tools/licenses/tmux-LICENSES.tar.gz`,
  `tools/licenses/tmux-LICENSES.tar.gz.new-*`, `tools/licenses/mosh-LICENSES.tar.gz`,
  `tools/licenses/mosh-LICENSES.tar.gz.new-*` and `tmux-in-use`, then runs `rmdir` on `tools/licenses`,
  `tools/bin` and `tools`. Still named files only.
- `HostScriptSource.swift` is regenerated with `scripts/embed-host-script.sh`.

**7. Connecting** (`ConnectRunner.swift:99-110`). In Mosh mode, the connect step falls back to Plain ssh
(answer 2 (a)), both when `check.status` exists and its `mosh-server` tool has no path, and when
`findMosh()` finds no mosh on this Mac. It prints one line:
`mosh-server isn't installed on Attic. Opening over ssh instead.` or
`mosh isn't installed on this Mac. Opening over ssh instead.` In Tabs mode outside iTerm2, the chain Tabs →
mosh → ssh prints one line, not two: `Tabs mode needs iTerm2, and mosh-server isn't installed on Attic.
Opening over ssh instead.` (or `…and mosh isn't installed on this Mac…`). No report means no change on the
remote side.

With both programs in one release, this is still needed for: a pin GitHub's file no longer matches (answer 4
(a)), GitHub unreachable while setting up, mosh removed by hand, and a Mac added but not yet set up. Without
it, each of these ends in mosh's own error or, on this Mac, a stopped connection (`ConnectRunner.swift:105-108`).

**8. Removal.** `Removal.whatIsRemoved` (`Removal.swift:15-22`) gains a seventh line, `Programs MacMosh got
for Attic: ~/.macmosh/tools`, shown only when the remote Mac reports a tool under `~/.macmosh/tools/bin`
(answer 3 (a)). Whether `Removal` has the report when it runs is not checked here; it may need it passed
in, a guess. Design 7.11 gets the same row.

**9. Docs.** Design 7.5 (`:337`, `:352`), 7.11 (`:412-423`), 7.12 (`:429-434`), `:466` and `:580`;
`README.md:54` and `:90`; `marketing/index.html:464` and `:478`. With mosh from MacMosh too, Homebrew is no
longer needed on either Mac, so the sentences approved under answer 3 (a), which kept Homebrew as the source
of mosh, are redrafted. They keep "the daily Mac", which the page and the README already use around them, and
have no Oxford comma. None matches a pattern in `MarketingPageTests.thePageKeepsTheWordingRules`
(`MarketingPageTests.swift:138-147`): no "Intel", "App Store", "cask", "tap", no "install MacMosh with
Homebrew", no "!". They go to the owner as question 7.

- `README.md:54`: "**[Homebrew](https://brew.sh)** is optional. Where it is installed, MacMosh uses it to
  install mosh and tmux. Without it, MacMosh gets them itself."
- `README.md:90` and `marketing/index.html:464`: "Its tab installs mosh and tmux, with Homebrew where the Mac
  has it, and puts MacMosh's small script and its login agent on the remote Mac."
- `marketing/index.html:478` (the Homebrew entry, marked optional the way the Tailscale entry is):
  "Where it is installed, MacMosh uses it to install mosh and tmux. Without it, MacMosh gets them itself."
- `…v1-design.md:580`: "MacMosh runs mosh (GPL-3) and tmux (ISC) as separate programs. Homebrew installs
  them, or MacMosh gets them: tmux from tmux's own releases, and mosh from MacMosh's own build of mosh's
  source, published with that source. It doesn't include them."

### 10. Building and publishing mosh (answer 5 (b))

**What is built.**

- **mosh 1.4.0**, mosh's latest release (Source 32), from `mosh-1.4.0.tar.gz` checked against the SHA-256 in
  mosh's signed announcement, `872e4b13…5ddd` (Source 33). The release asset on GitHub has that digest
  (checked on 15 December 2026). The announcement's PGP signature was not checked: unverified. mosh's default
  branch has later commits but no release; building an unreleased commit is not proposed.
- **arm64 only**, for macOS 15 and later (`MACOSX_DEPLOYMENT_TARGET=15.0`), the floor tmux and MacMosh
  already have.
- **Crypto from macOS.** The build passes `--with-crypto-library=apple-common-crypto`, mosh's default when
  CommonCrypto's header exists (Source 34). So no OpenSSL is linked, and mosh's OpenSSL exception (Source 11)
  is not used.
- **protobuf 37.0** (published 9 December 2026, Source 36) and **abseil 20260817.0** (Source 37), which
  today's protobuf needs, are built from their release source, each checked by its GitHub-listed SHA-256, and
  linked statically: they are built with `BUILD_SHARED_LIBS=OFF` into a private folder that holds only
  static libraries, so mosh's link cannot pick a shared copy. mosh's own Mac build also links protobuf
  statically (`protobuf_LIBS=…libprotobuf.a`, Source 14). Whether protobuf 37.0 accepts this abseil and the
  exact CMake flags are unverified; the first run settles them.
- **mosh's flags** are Homebrew's for 1.4.0: `CXXFLAGS=-std=gnu++17` and `-DNDEBUG` (Source 19). No mosh
  source file is changed: the `mosh` script keeps its `#!/usr/bin/env perl` line, which mosh's own Mac build
  rewrites (Source 14), and MacMosh runs it with `/usr/bin` on `PATH`. So GPL section 5's notices for modified versions do not arise.
- **From macOS itself**: ncurses, zlib, the C++ library and CommonCrypto (mosh's configure asks for curses,
  zlib and protobuf, Source 34). These are linked from `/usr/lib` as shared libraries.
- **Checks in the build**, each one failing the run: `lipo -archs` prints `arm64` for each program;
  `otool -L` names only libraries under `/usr/lib` or `/System/Library` (so no libcrypto, libprotobuf or
  abseil); `vtool -show-build` shows a minimum of macOS 15.0; `codesign -dv` shows a signature (ad-hoc, made
  by the linker, Source 23); `mosh-server --version`'s first line contains `(mosh 1.4.0)`; `mosh-client -c`
  exits 0 (Homebrew's own test, Source 19). `make check` runs and its result is recorded; mosh's tests use
  tmux (Source 19), and whether the runner has tmux is unverified.

**The runner.** `macos-15`, a standard GitHub-hosted arm64 runner (3 cores, 7 GB of memory, 14 GB of disk,
Source 39). Its image on 7 December 2026 was macOS 15.8.3 with Xcode 16.4 by default, CMake 4.5.1, pkgconf
3.0.11 and Perl 5.44.0 (Source 40). The run records the image version and Xcode version in its log and in
the source archive's build notes. How long the build takes is unverified.

**What is published.** One release on the MacMosh repository per build, tagged `mosh-1.4.0-macmosh.<n>`,
where `<n>` counts MacMosh's builds of that mosh version. The tag does not match `v*.*.*`, so the app
release workflow never starts (`macos-release.yml:7-10`). Its files:

| File | Holds |
|---|---|
| `mosh-1.4.0-macmosh.<n>-macos-arm64.tar.gz` | `mosh-server`, `mosh-client` and `mosh`, at the archive's top level, plain ustar with no `._` entries and gzip flags 0, so step 2's unpacker reads it |
| `mosh-1.4.0-macmosh.<n>-LICENSES.tar.gz` | `COPYING.mosh` (GPL version 3), `LICENSE.protobuf`, `LICENSE.abseil`, and `SOURCE.txt`, which names this release page as the place of the Corresponding Source |
| `mosh-1.4.0-macmosh.<n>-source.tar.gz` | the Corresponding Source: `mosh-1.4.0.tar.gz`, `protobuf-37.0.tar.gz` and `abseil-cpp-20260817.0.tar.gz` exactly as downloaded, `scripts/build-mosh.sh`, the workflow file, and build notes saying how to run them |
| `mosh-1.4.0-macmosh.<n>-SHA256SUMS` | the size and SHA-256 of each file above, and of each program inside the first |

**The release's words** (for question 7). Title: `mosh 1.4.0 for MacMosh, build <n>`. Notes:

```
mosh 1.4.0, built by MacMosh's CI for Apple silicon and macOS 15 or later. MacMosh downloads these files itself.
Source: mosh-1.4.0-macmosh.<n>-source.tar.gz, on this page.
mosh is free software under the GNU GPL version 3 or later. The licences are in mosh-1.4.0-macmosh.<n>-LICENSES.tar.gz.
```

**Not the latest release.** The release is a prerelease, created with `--prerelease --latest=false`
(Source 43). GitHub says "Drafts and prereleases cannot be set as latest" (Source 41). This matters: the
updater reads `releases/latest` and needs a `v` tag (`ReleaseFeed.swift:49`, `:76`), and the app's publish
step fails when the latest tag is not a `vX.Y.Z` version (`macos-release-protected.yml:677-704`). A mosh
release that became latest would stall in-app updates and block every MacMosh release.

**Kept for good.** A mosh release is never deleted or recreated, and its files are never replaced. A new
build is a new `<n>`. `docs/releasing.md` gains this rule. GPL section 6d asks that the source stay available
"for as long as needed"; keeping both files on one release page meets that as long as the binary is
offered. How long "needed" lasts in law is unverified; this design keeps them for good.

**The licence: what GPL version 3 asks.** mosh's source files say: "This program is free software: you can
redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free
Software Foundation, either version 3 of the License, or (at your option) any later version." (Source 11.)
mosh's `COPYING` is the GPL version 3 text (Source 29). The licence text itself (Source 28):

- Conveying. Section 0: "To "convey" a work means any kind of propagation that enables other parties to make
  or receive copies." Publishing the build is conveying object code.
- Section 6 opens: "You may convey a covered work in object code form under the terms of sections 4 and 5,
  provided that you also convey the machine-readable Corresponding Source under the terms of this License,
  in one of these ways:"
- **6a does not fit.** It covers object code "in, or embodied in, a physical product (including a physical
  distribution medium), accompanied by the Corresponding Source fixed on a durable physical medium
  customarily used for software interchange." MacMosh publishes over the network.
- **6d fits, and this design follows it:** "Convey the object code by offering access from a designated place
  (gratis or for a charge), and offer equivalent access to the Corresponding Source in the same way through
  the same place at no further charge. You need not require recipients to copy the Corresponding Source along
  with the object code. If the place to copy the object code is a network server, the Corresponding Source
  may be on a different server (operated by you or a third party) that supports equivalent copying
  facilities, provided you maintain clear directions next to the object code saying where to find the
  Corresponding Source. Regardless of what server hosts the Corresponding Source, you remain obligated to
  ensure that it is available for as long as needed to satisfy these requirements."
- **What the source must hold.** Section 1: "The "Corresponding Source" for a work in object code form means
  all the source code needed to generate, install, and (for an executable work) run the object code and to
  modify the work, including scripts to control those activities. However, it does not include the work's
  System Libraries, or general-purpose tools or generally available free programs which are used unmodified
  in performing those activities but which are not part of the work." And: "The Corresponding Source need not
  include anything that users can regenerate automatically from other parts of the Corresponding Source."
- **Notices.** Section 4, which section 6 names, asks to "keep intact all notices stating that this License
  and any non-permissive terms added in accord with section 7 apply to the code; keep intact all notices of
  the absence of any warranty; and give all recipients a copy of this License along with the Program."

How this design meets those words:

- **The designated place** is the release page. The programs and the Corresponding Source are files of the
  same release, so the source is offered "in the same way through the same place at no further charge".
- **The Corresponding Source** holds mosh's source, protobuf's and abseil's source (they are linked into the
  programs, so they are not System Libraries), and the scripts that control the build: `build-mosh.sh` and
  the workflow file. Xcode, CMake and pkgconf are general-purpose tools used unmodified. ncurses, zlib, the C++
  library and CommonCrypto come with macOS; this design reads them as System Libraries (that reading is the
  design's, unverified by a lawyer). Files that protobuf's compiler generates during the build are left out,
  since users "can regenerate" them.
- **Directions next to the object code**: the release notes, which name the source file on the same page. Every
  Mac that gets mosh also gets `SOURCE.txt` in its licence file, so a person who never sees the release page
  can find the source.
- **A copy of the licence**: `COPYING.mosh` sits beside mosh on both Macs, in the licence file.
- **mosh's OpenSSL exception**, from mosh's source file: "In addition, as a special exception, the copyright
  holders give permission to link the code of portions of this program with the OpenSSL library under
  certain conditions as described in each individual source file, and distribute linked combinations
  including the two." and "You must obey the GNU General Public License in all respects for all of the code
  used other than OpenSSL." (Source 11.) MacMosh's build links no OpenSSL, so the exception is not used and
  stays in the source as it came.
- **protobuf and abseil.** protobuf's licence asks that "Redistributions in binary form must reproduce the
  above copyright notice, this list of conditions and the following disclaimer in the documentation and/or
  other materials provided with the distribution" (Source 36); abseil's (Apache 2.0) asks "You must give any
  other recipients of the Work or Derivative Works a copy of this License" (Source 37). Both licences are in
  the licence file. The FSF lists Apache 2.0 as "compatible with version 3 of the GNU GPL" and the modified
  BSD licence as "compatible with the GNU GPL" (Source 38).
- mosh's README does not state its licence; GitHub reads the repository's licence as GPL-3.0 (Source 29).

**Signing.** No signing identity and no notarization, so the workflow needs no secret. Signing with MacMosh's
own identity and notarizing would put the release secrets into this workflow, and nothing below needs them.

- Apple silicon runs only signed programs, and "a simple ad-hoc signature is sufficient"; Xcode's linker
  applies one "automatically … at link time" (Source 23). tmux-builds' tmux runs the same way (Source 8).
- Gatekeeper's check is for downloaded software: "When a user downloads and opens an app, a plug-in, or an
  installer package from outside the App Store, Gatekeeper verifies" it (Source 44). An ad-hoc signed
  program "cannot pass through Gatekeeper" (Source 23), so it must never carry a quarantine mark.
- **On the remote Mac**, `mosh-server` arrives through `cat` over ssh (step 3). "Most Unix-y tools don't
  quarantine their downloads, including curl and scp." (Source 46.) That `cat` sets no mark is unverified;
  the probe records `xattr -l`, and step 3's test run refuses a program macOS will not start.
- **On the Mac you sit at**, MacMosh writes `mosh-client` and `mosh` itself (step 11). MacMosh's own download
  sets no quarantine mark itself (`UpdateDownloader.swift:117-124`, no `LSFileQuarantineEnabled` in
  `App/Info.plist`) and refuses one that appears (`UpdateStager.swift:100-104`). The local install writes the
  same way, and runs `mosh-client -c` once before it moves the files into place.
- **So neither program needs notarization to run**, as long as it carries no quarantine mark. A notarization
  ticket is what "tells Gatekeeper that Apple notarized the software" when it is first run (Source 45), and
  Gatekeeper's check is the one for downloaded software above. The ad-hoc signature is what both Macs require.
- Apple also says that "all software in macOS is checked for known malicious content the first time it's
  opened", "regardless of how it arrived on the Mac" (Source 44), and that "Gatekeeper also tracks the
  provenance of files written by downloaded software" (Source 44). MacMosh.app is itself downloaded. Whether
  that provenance changes how macOS treats a program MacMosh writes is unverified; the sitting checks it.
- A person who downloads the archive from the release page in a browser gets a quarantined file, which
  Gatekeeper refuses. That is not MacMosh's path; the release notes say the files are for MacMosh.

**The workflow: a proposal.** New infrastructure, so it is written here for the owner to look at, and it is
not added until he has (task 8). `.github/workflows/mosh-build.yml`:

```yaml
# Builds mosh for MacMosh and publishes it with its Corresponding Source (#261).
name: mosh build

on:
  workflow_dispatch:
    inputs:
      build:
        description: "MacMosh's build number for mosh 1.4.0, such as 1"
        required: true
  pull_request:
    paths:
      - .github/workflows/mosh-build.yml
      - scripts/build-mosh.sh
      - scripts/mosh-sources.sha256

permissions:
  contents: read

concurrency:
  group: mosh-build
  cancel-in-progress: false

jobs:
  build:
    runs-on: macos-15
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@<the commit ci.yml pins> # v7.0.1
      # Downloads the three source files, checks each against scripts/mosh-sources.sha256,
      # builds abseil and protobuf static, then mosh, runs the checks of step 10, and packs the
      # four files into $RUNNER_TEMP/mosh-out.
      - run: scripts/build-mosh.sh "$RUNNER_TEMP/mosh-build" "$RUNNER_TEMP/mosh-out" "${{ inputs.build || '0' }}"
      - uses: actions/upload-artifact@<the commit the release workflow pins> # v7.0.2
        with:
          name: mosh-build
          path: ${{ runner.temp }}/mosh-out

  publish:
    needs: build
    if: github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: mosh-release
    permissions:
      contents: write
    steps:
      - uses: actions/download-artifact@<the commit the release workflow pins> # v8.0.2
        with:
          name: mosh-build
          path: out
      # No checkout: only this text runs with contents: write.
      - env:
          GH_TOKEN: ${{ github.token }}
          GH_REPO: ${{ github.repository }}
          TAG: mosh-1.4.0-macmosh.${{ inputs.build }}
        run: |
          gh release create "$TAG" --target "$GITHUB_SHA" --prerelease --latest=false \
            --title "mosh 1.4.0 for MacMosh, build ${{ inputs.build }}" --notes-file out/notes.md out/mosh-*
```

- **Trigger.** By hand on `main`, and on pull requests that change the workflow or the build script, which
  build and check but never publish. No schedule.
- **Permissions.** `contents: read` for the workflow and the build job. The publish job alone has
  `contents: write`: GitHub says "contents: write allows the action to create a release" (Source 42), and
  creating a release needs "Contents" write (Source 41). It has no checkout, as the app's publish job has none
  (`macos-release-protected.yml:508-509`). Whether `download-artifact` within the same run also needs
  `actions: read` is unverified; the release workflow sets it at the top (`macos-release-protected.yml:17-19`),
  and the first pull request run shows whether it is needed.
- **Runner.** `macos-15` for the build, `ubuntu-latest` for the publish, both GitHub-hosted.
- **Secrets.** None. The job uses only the token GitHub gives every run.
- **Approval.** The publish job waits in a `mosh-release` environment. Who approves is question 6; the
  environment and its reviewers are repository settings that the owner sets.
- **Tag rules.** Whether the repository's rules allow a workflow to create a `mosh-*` tag is unverified; the
  owner's settings decide, and the first run shows it.
- `scripts/build-mosh.sh` is written to run the same on a Mac at a desk, so anyone can rebuild from the
  source file. Whether two builds give the same bytes is unverified and not required.

### 11. mosh on the Mac you sit at

- `mosh-client` and the `mosh` script go to MacMosh's support folder, under `Tools/bin`, with
  `Tools/licenses/mosh-LICENSES.tar.gz` beside them. They are written to `.new-<token>` names, `mosh-client -c`
  runs once, and then they are moved into place. `ToolFinder.find` gains a `folders:` parameter that defaults
  to `extraFolders` (`ToolFinder.swift:6-16`); `extraFolders` stays a fixed list of Homebrew's folders. The two
  call sites that look for mosh, `ConnectCommand.swift:24` and `Checklist.swift:176`, pass
  `ToolFinder.extraFolders` plus `paths.supportDir` + `Tools/bin` (`Paths.swift:5`), so tests that pass
  `Paths.test` never look in the real support folder. Homebrew's folders come first.
- `pathWithFolderOf` already puts the found folder first on `PATH` so that `mosh` finds `mosh-client` by name
  (`ConnectPlanner.swift:96-103`). The `mosh` script needs Perl (Source 16); whether `/usr/bin/perl` exists
  on macOS 15 and 26 is unverified, and the probe checks it. The support folder's name holds a space, and how
  the `mosh` script handles that is unverified; the probe uses a folder with a space.
- `DailyMacChecks.mosh` (`DailyMacChecks.swift:32-43`) becomes `.automatic` without Homebrew (task 11).
- **Remote Mac.** `ConnectPlanner.swift:71` appends `:$HOME/.macmosh/tools/bin` to the `--server` `PATH`,
  after Homebrew's folders. mosh puts that string into the ssh command unquoted (Source 17), as it does today
  with `$PATH`.
- **An older MacMosh on a second Mac you sit at** sees `mosh-server` in the report and passes the row, but
  its `--server` `PATH` lacks MacMosh's folder, so its mosh connection fails with mosh's own error. MacMosh
  cannot help that without writing outside its folder. Updating that MacMosh fixes it, and the release notes
  say so.
- **Removal on the Mac you sit at.** The issue says `Remove MacMosh` removes them again. The local programs
  and their licence file go when the last remote Mac is removed, by name.

### Later: new pins

When a MacMosh release carries a newer pin, the next `Finish setting up…` compares the reported version
of MacMosh's program, and only MacMosh's, with the pin (answer 4 (a)). A Homebrew tmux or mosh of another
version is never touched.

- **tmux.** The copy always puts the new program at `tools/bin/tmux.next`, never over `tools/bin/tmux`.
  `cmd_start` (`:130`), when the server is down, moves `tmux.next` into place before it records the tmux in
  use. So a desk server that starts between the report and the copy is harmless: the new program waits for
  the next start.
- The script reports a `tool tmux-next <path> <version>` line. While it matches the pin, the row passes
  (row 1), and the next press does not download again. When the desk server is down, the fix's existing
  kickstart (`Checklist.swift:250-254`) runs `start`, which moves it.
- **mosh-server** is replaced in place by step 3's `mv`. A running `mosh-server` keeps the file it started
  from, so open connections go on; new ones use the new program. That this holds for a replaced program on
  macOS is unverified; the probe checks it.
- **mosh on the Mac you sit at** is replaced the same way, when no connection is starting.
- **A rebuild of the same mosh version** (a new `<n>`, say for a protobuf fix) has the same version line, so
  a remote Mac whose `mosh-server` works does not get it. It reaches new setups and repairs only. If that
  matters later, the script could report a hash; this design does not.
- Uninstall adds `tools/bin/tmux.next`. `docs/releasing.md` gets a short note on moving a pin.
- Replacing an ad-hoc-signed program may drop a Full Disk Access grant given to it. That is unverified, and
  the sitting checks it.

### What happens on failure

| Failure | What MacMosh does |
|---|---|
| Any fetch failure (step 5's table) | Its line, then the Homebrew offer; the rest of `--fix` goes on (`Checklist.swift:224` loop). Nothing changed. |
| Wrong size or SHA-256 for good (a replaced tmux release, Source 7) | As above, on every press, with the Homebrew offer each time, until a MacMosh release moves the pin (answer 4 (a)). A Mosh connection meanwhile opens over ssh (step 7). |
| Download stops partway | Nothing was written anywhere. The next press starts again. |
| ssh drops or the disk fills during the copy | `wc -c` fails, the `.new-<token>` file is removed, the old program stays. A leftover is removed by uninstall's `.new-*` names. |
| The program won't start on the remote Mac | The test run fails before `mv`; the file is removed; step 3's line is shown. |
| A licence copy fails | Its program is not copied. The line says so; nothing else changed. |
| The licence is in place, the program copy fails | The licence stays, harmless; the next press copies both again (the licence `mv` replaces itself); uninstall removes it. |
| tmux goes in, mosh-server fails | tmux stays. The row fails with row 5's detail for `mosh-server`; the next press fetches mosh only. |
| The script fix fails | Row 6 holds: nothing is copied, so an older script never meets a `tools/` folder it does not know, and its uninstall never leaves `tools/` behind with a misleading "kept" line (`host/macmosh-host:2156`). |
| Homebrew is installed later | MacMosh's programs work, so the row passes and nothing is installed. If the person installs Homebrew's tmux, it takes over at the next desk-server start (step 6); Homebrew's `mosh-server` comes first on the `--server` `PATH`. MacMosh's copies stay until Remove. |
| A program in `tools/bin` stops running (a later macOS, a damaged file) | The report's version is empty, so row 2 fetches it again. |
| The mosh build workflow fails | Nothing is published; no MacMosh release changes. Task 11 cannot merge without a published build. |

### An older version on the other machine

- **New app, an older script.** The copies wait for the new script (row 6); the script fix runs in the
  same pass, and task 7's second look copies the programs.
- **Old app, new script.** The `tool` line format is unchanged and the app accepts a `tool` line of any name
  (`HostStatus.swift:216-220`), so a `tmux-next` line is ignored. The old app sees tmux and mosh-server and
  passes them. That includes a MacMosh program that no longer runs: the new script reports it with a path and
  no version, and the old app counts any tool with a path (`WorkhorseChecks.swift:140-141`), so it shows as
  installed there until that app is updated. Its `HostInstaller` treats the newer script as too new and
  leaves it alone. Its own Remove runs the remote script's `uninstall`, which removes the new files too.
- **Old app on a second Mac you sit at.** See step 11: its mosh fails until it is updated.

## How it is tested

| Part | Proven by |
|---|---|
| Pins | `MacMoshKitTests`: https only, github.com only, 64 hex characters, sizes positive, version shape, member paths without `/`. The mosh pins name the MacMosh repository and a `mosh-*-macmosh.*` tag. |
| Fetching | `MacMoshKitTests` with the `URLProtocol` stand-in (as `URLSessionUpdateNetworkTests`): the exact bytes pass; one changed byte is refused with no ssh call; too many bytes stop; a redirect to another host is refused; each `FetchProblem` maps to its line, for tmux and for mosh; the `User-Agent` is sent; one mosh download serves both Macs. |
| `UpdateFetch.collect` | `MacMoshKitTests`: the cap, the digest, a stream that throws. |
| In-memory unpacking | `MacMoshKitTests`: archives built by hand in Swift in a temporary folder: gzip with FNAME and FEXTRA set; a directory entry and a `._tmux` entry before `tmux`; a pax `x` header with no path record (skipped) and one with `path=` (refused); `./tmux` (refused); a wrong member hash (refused); three members, `mosh-server`, `mosh-client` and `mosh`, all found; one of them missing (refused); a pinned name twice (refused). Also one archive made by `/usr/bin/tar` in a temporary folder, with and without `COPYFILE_DISABLE=1` (its effect is unverified; the hand-built `._` case covers it either way). |
| Checks | `MacMoshKitTests`, pure functions: every row of step 4's table, with its exact detail and action. |
| Nothing reaches users early | `MacMoshKitTests`: until task 11, `WorkhorseChecks.tools` and `DailyMacChecks.mosh` give today's outcomes for every report, and no outcome names the fetch. Task 11 replaces this test with the table's. |
| The fix | `MacMoshKitTests` with the fake runner: the exact copy strings, the stdin bytes, each licence before its program, no program copy after its failed licence copy, tmux before mosh-server, a tmux failure that still copies mosh-server, the 120-second limit, the fix order, `brew install` with only the missing names, the Homebrew offer after each failure. |
| The copy in every shell | `MacMoshHostTests`, beside `ScriptUpdateCommandTests`: `toolCopyCommand` and `licenceCopyCommand` run through `/bin/sh`, `/bin/zsh`, `/bin/bash` and `/bin/csh` in a temporary `HOME`, with a stub program on stdin, for tmux and mosh-server: the good case; a short file; a program that prints the wrong version; a program that exits non-zero. Each checks the result and that no `.new-*` file is left. |
| Connect fallback | `MacMoshKitTests`: a report without `mosh-server` in Mosh mode; no local mosh; Tabs outside iTerm2 prints one line; no report means no change. |
| Removal | `MacMoshKitTests`: six lines with no MacMosh tool reported, seven with one. |
| The Mac you sit at | `MacMoshKitTests` with `Paths.test`: `ToolFinder` looks in Homebrew's folders, then `Tools/bin`; the local install's `.new-<token>` files, its test run and its removal with the last remote Mac. |
| Host script | `MacMoshHostTests` through `HostHarness`, which sets a temporary `HOME` and removes `MACMOSH_HOME` (`HostHarness.swift:36-39`): the `PATH` ends with `…:/usr/local/bin:$HOME/.macmosh/tools/bin`; a stub whose name exists nowhere else, placed in `$HOME/.macmosh/tools/bin`, is found; `start` writes `tmux-in-use`; a logging stub `tmux` added to the stubs folder after `start` is not called while the server is up; the tool record names `MM_TMUX`; uninstall removes the named files, mosh's included, and keeps a file MacMosh did not put there (beside `AgentTests.swift:163`). The harness inherits the runner's `PATH` (`HostHarness.swift:43-44`) and CI installs Homebrew's tmux (`.github/workflows/ci.yml:25`), so a "MacMosh's tmux is found when nothing else is" test is left to the probe. |
| The mosh build | The workflow itself, on its pull request and on every run: the source digests, `lipo`, `otool -L`, `vtool`, `codesign -dv`, the version line, `mosh-client -c`, `make check` recorded, and the contents of the four files (the source archive holds the three upstream files byte for byte, the build script and the workflow file). |
| Real files, real Macs | New workflow `.github/workflows/tools-probe.yml` on `macos-15` and `macos-26`, run by hand and on pull requests that change `ToolPins.swift` or the workflow, never on other host-script pull requests, so ordinary CI time does not change. It runs `brew uninstall tmux mosh` if the runner has them (unverified whether the image does; `ci.yml:25` installs tmux). The opt-in test, `LiveToolDownloadTests`, runs only when `MACMOSH_LIVE_TOOLS=1`; it downloads the real files, tmux-builds' and MacMosh's mosh prerelease, records any quarantine mark, and writes the checked programs to `$RUNNER_TEMP/tools-bin`. The job then runs the exact copy commands locally into a temporary `HOME`, `tmux -V`, `mosh-server --version`, a detached tmux session, a check for `/usr/share/terminfo/74/tmux-256color`, and a login zsh with that `PATH` running `command -v tmux`. For mosh it also checks `/usr/bin/perl`, runs `mosh` from a folder whose name holds a space, records `xattr -l` on each copied program, replaces `mosh-server` while one runs, and tries mosh to localhost (UDP on runners is unverified). Last, it appends `$RUNNER_TEMP/tools-bin` to `$GITHUB_PATH` so the harness, which inherits the runner's `PATH`, runs `MacMoshHostTests` against tmux-builds' tmux (about 50 minutes per OS). |

All focused runs include `AppBundleTests` and `ReleaseScriptRulesTests`.

**Only a person at two Macs can check:** colours, mouse copying and Tabs in iTerm2 with tmux-builds' tmux;
`command -v tmux` in a real desk shell; a real Mosh connection with MacMosh's mosh on both Macs; whether the
firewall asks about, blocks or ignores a `mosh-server` in MacMosh's folder started over ssh (Source 26 covers
only software signed by a certificate authority); whether Gatekeeper treats a program copied over ssh, or
written by a downloaded MacMosh, differently; whether a Full Disk Access grant survives a replaced program.
That is a sitting with Homebrew hidden on both Macs (task 13), on a build of task 11's branch.

## The work

Each task is one pull request that says "Part of #261". "Before?" says when it can be built and merged.
Tasks 1 to 10 and 12 merge behind the door in "Shipping in one release": nothing in them reaches a user
except task 5, and that only where mosh is missing today. Task 11 is the one pull request that turns
MacMosh's programs on, so tmux and mosh reach users in the same release. None of these files are in pull
request #252's hunks: the new workflows are their own files, so `ci.yml` is not touched, and the
design-spec edits are far from #252's note after line 777.

| # | Task | Size | Before? |
|---|---|---|---|
| 1 | Probe workflow `tools-probe.yml` and the opt-in `LiveToolDownloadTests` (`MACMOSH_LIVE_TOOLS=1`), tmux first, mosh once task 9 has published | M | Yes; its mosh part after task 9 |
| 2 | `ToolPins`, `UpdateFetch.collect` and `ToolFetcher`: download, hash, in-memory unpack of several members, member hashes, licence files; `Checklist`'s `network` parameter. tmux's pins only | M | Yes |
| 3 | Host script, next free minor version: `PATH`, `MM_TMUX` and `tmux-in-use`, the tool record, uninstall names for tmux and mosh-server, re-embed, host tests | M | Yes |
| 4 | Copy and fix plumbing: the copy and licence commands for both programs with the four-shell tests, the fix steps and failure lines, the 120-second limit, `brew install` of the missing names, and the test that pins today's outcomes. No check row calls the fetch | M | Yes |
| 5 | Connect when mosh is missing on either Mac (step 7) | S | Yes (answer 2 (a)) |
| 6 | Removal's seventh line, shown only with a reported MacMosh tool | S | Yes |
| 7 | One press: after the script fix on a Mac that had no report or an older script, look again once and run the remaining automatic fixes. It helps the Homebrew path too | S | Yes |
| 8 | mosh build workflow `mosh-build.yml`, `scripts/build-mosh.sh` and `scripts/mosh-sources.sha256` (step 10), and the "kept for good" rule in `docs/releasing.md`. New infrastructure: built only after the owner has looked at step 10's proposal | M | After the owner's look and question 6 |
| 9 | First run of task 8 on `main` and publication of `mosh-1.4.0-macmosh.1` as a prerelease. Publishing waits for the approval question 6 settles | S | After task 8 merges |
| 10 | mosh pins from task 9's `SHA256SUMS`, checked against GitHub's digests; `--server` `PATH` (`ConnectPlanner.swift:71`); the Mac you sit at: `ToolFinder`'s `folders:`, the support-folder install and its removal with the last remote Mac (step 11). Not wired | L | After task 9 |
| 11 | Turning it on: step 4's table and title, `DailyMacChecks.mosh` `.automatic`, design 7.5, 7.11, 7.12, `:466`, `:580`, README `:54` and `:90`, `marketing/index.html:464` and `:478`. Replaces task 4's pinning test | M | After tasks 1 to 10, the probe passing on both OS images, and question 7; merges after the sitting (task 13) |
| 12 | New pins: `tmux.next`, the `tmux-next` record, the move at `start`, mosh-server's replacement, the `docs/releasing.md` note | M | Yes (answer 4 (a)) |
| 13 | Sitting on two Macs with Homebrew hidden on both, on a build of task 11's branch | S | Before task 11 merges |

In all it is about XL, the mosh build and its first run included.

## Questions for the owner

Questions 1 to 5 were answered on 15 December 2026 (line 3). These are left:

6. **Who approves publishing a mosh build**, in the `mosh-release` environment the publish job waits in:
   (a) the owner: he sets himself as the environment's required reviewer and approves each build, because it
   is a new kind of published program under the GPL (recommended; a build is rare, once per mosh or
   protobuf change); (b) the agent, under a new section of `docs/releasing.md`, as for app releases, once the
   build's own checks pass; (c) the owner runs the workflow and publishes the release by hand, and the
   workflow only builds. With any answer the programs are signed ad-hoc only and the workflow holds no
   secret; signing with MacMosh's own identity and notarizing would need the release secrets in this
   workflow, and nothing in step 10 needs them.
7. **The words that now name mosh** (step 4's row 5 details for `mosh-server` and for both, row 2m's detail, step 7's lines as before, the `Getting mosh 1.4.0 from MacMosh's releases on GitHub.`,
   `Copying mosh-server to Attic.` and `Putting mosh on this Mac.` lines, step 9's README, landing-page and
   design sentences, which now call Homebrew optional, and the mosh release's title and notes): (a) approve
   them as drafted (recommended: they follow the approved tmux words); (b) approve them, but keep Homebrew
   listed as a need on the page and in the README and add "optional" later; (c) change them (say how).

## Sources

All read on 14 December 2026 between 19:13 and 19:16 PST, unless marked.
Sources 10, 15, 26 and 27 were read again on 14 December 2026 at about 20:06 PST.
Sources 11, 14, 16, 19 and 23, and Sources 28 to 46, were read on 15 December 2026 between 10:07 and 10:25 PST.
Sources 44 and 46 refused automated reads with HTTP 429 and were read through a page-fetching tool, which
returned short verbatim pieces.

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
11. mosh licence and OpenSSL exception, the header of `src/frontend/mosh-server.cc` at tag `mosh-1.4.0`
    (read again 15 December 2026): "This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU General Public License as published by the Free Software Foundation, either
    version 3 of the License, or (at your option) any later version." "In addition, as a special exception,
    the copyright holders give permission to link the code of portions of this program with the OpenSSL
    library under certain conditions as described in each individual source file, and distribute linked
    combinations including the two." "You must obey the GNU General Public License in all respects for all
    of the code used other than OpenSSL." The same file prints its version with `print_version( stdout )`
    for `--version`, as `"mosh-server (" PACKAGE_STRING ") [build " BUILD_VERSION "]\n"`.
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/src/frontend/mosh-server.cc
12. GPL section 6d, as in mosh's copy of the licence: "Convey the object code by offering access from a
    designated place … and offer equivalent access to the Corresponding Source in the same way through the
    same place at no further charge." https://raw.githubusercontent.com/mobile-shell/mosh/master/COPYING
13. mosh latest release `mosh-1.4.0`, published 2022-10-27T02:00:42Z; `mosh-1.4.0.pkg`, 1,552,367 bytes,
    `"digest": null` on GitHub. https://api.github.com/repos/mobile-shell/mosh/releases/latest. mosh.org,
    about the source tarball, not the package: "Extract mosh-1.4.0.tar.gz (SHA-256 in signed release
    announcement)". https://mosh.org/ (The announcement is Source 33.)
14. mosh's Mac package build at `mosh-1.4.0` (read again 15 December 2026): `x86_64-apple-macosx
    arm64-apple-macos`, joined with `lipo -create`; it links protobuf statically
    (`protobuf_LIBS=$(l=libprotobuf.a; …)`) and passes `TINFO_LIBS=-lncurses`.
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/macosx/build.sh
15. mosh.org: the heading above its `mosh-1.4.0.pkg` link reads "macOS 10.10 or later", and the page says
    "if you are using a package manager such as Homebrew or MacPorts, we suggest using it to get Mosh".
    https://mosh.org/. The page does not say what the package holds or whether it is signed. Issue #261, the
    issue author's inspection on 7 December 2026 (no saved output), says it holds `mosh`, `mosh-client` and
    `mosh-server` and is not signed; unverified here. This design no longer uses the package.
16. mosh README (read again 15 December 2026): "The `mosh-client` binary must exist on the user's machine,
    and the `mosh-server` binary on the remote host." "Mosh has a Perl dependency that is only required for
    client use." For macOS developers: `brew install protobuf automake`. The README does not state the
    licence. https://raw.githubusercontent.com/mobile-shell/mosh/master/README.md
17. mosh manual: "--server=COMMAND … The server helper is unprivileged and can be installed in the user's
    home directory." https://raw.githubusercontent.com/mobile-shell/mosh/master/man/mosh.1. The `mosh`
    script: `$ssh_connection . "$server " . shell_quote( @server )`.
    https://raw.githubusercontent.com/mobile-shell/mosh/master/scripts/mosh.pl
18. Homebrew's tmux 3.8a and mosh 1.4.0 formulas: macOS bottles for arm64 only (`arm64_sequoia`,
    `arm64_tahoe`, `arm64_golden_gate`); Linux bottles (`arm64_linux`, `x86_64_linux`) also exist.
    https://formulae.brew.sh/api/formula/tmux.json, https://formulae.brew.sh/api/formula/mosh.json
19. Homebrew's mosh formula (read again 15 December 2026): `mosh-1.4.0.tar.gz` with `sha256
    "872e4b134e5df29c8933dff12350785054d2fd2839b5ae6b5587b14db1465ddd"`, `revision 44`, `depends_on
    "protobuf"`, `ENV.append_to_cflags "-DNDEBUG"`, `ENV.append "CXXFLAGS", "-std=gnu++17"` for version
    1.4.0, `depends_on "openssl@4" # Uses CommonCrypto on macOS` under Linux only, `depends_on "tmux" =>
    :build # for make check` on macOS, the test `system bin/"mosh-client", "-c"`, and an edit to `mosh.pl` "to
    locate mosh-client without referring PATH".
    https://raw.githubusercontent.com/Homebrew/homebrew-core/HEAD/Formula/m/mosh.rb
23. Apple, macOS Big Sur 11.0.1 universal apps release notes (read again 15 December 2026): "the operating
    system enforces that any executable must be signed before it's allowed to run… a simple ad-hoc signature
    is sufficient"; "binaries signed this way cannot pass through Gatekeeper"; "Xcode toolchains have been
    updated in the latest Xcode beta to automatically apply ad-hoc signatures at link time".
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
28. GNU General Public License version 3, sections 0, 1, 4 and 6, quoted in step 10 word for word from the
    plain-text copy of the same licence (https://www.gnu.org/licenses/gpl-3.0.txt), read 15 December 2026.
    https://www.gnu.org/licenses/gpl-3.0.html
29. mosh's `COPYING`, at `master` and at `mosh-1.4.0` (the two files are identical): the GPL version 3 text,
    which differs from gnu.org's copy only in `http://` for `https://` in three addresses. GitHub's licence
    field for the repository: `gpl-3.0`. Read 15 December 2026.
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/COPYING,
    https://api.github.com/repos/mobile-shell/mosh
32. mosh releases and tags, read 15 December 2026: the latest release is `mosh-1.4.0`, published
    2022-10-27T02:00:42Z, with `mosh-1.4.0-osx-build-report.tbz`, `mosh-1.4.0.pkg` and `mosh-1.4.0.tar.gz`
    (393,465 bytes), all `"digest": null`; no release or tag after it. The newest commits on `master` are
    dated 2026-03-22. https://api.github.com/repos/mobile-shell/mosh/releases,
    https://api.github.com/repos/mobile-shell/mosh/tags,
    https://api.github.com/repos/mobile-shell/mosh/commits
33. mosh 1.4.0 announcement, a PGP-signed message, read 15 December 2026: "The source code is at:
    https://mosh.org/mosh-1.4.0.tar.gz (SHA-256: 872e4b134e5df29c8933dff12350785054d2fd2839b5ae6b5587b14db1465ddd)".
    The signature was not checked. `shasum -a 256` of the GitHub release's `mosh-1.4.0.tar.gz`, downloaded
    the same day, gives the same digest. https://mosh.org/mosh-1.4.0-released.html
34. mosh's `configure.ac` at `mosh-1.4.0`, read 15 December 2026: `AC_INIT([mosh], [1.4.0],
    [mosh-devel@mit.edu])`; "Default to OpenSSL, or OS X crypto library if found", with
    `AC_CHECK_HEADERS([CommonCrypto/CommonCrypto.h], [default_crypto_library="apple-common-crypto"], …)` and
    `--with-crypto-library=… TYPE=openssl|nettle|apple-common-crypto`; `PKG_CHECK_MODULES([protobuf],
    [protobuf])`; zlib ("Unable to find zlib."); curses ("requires either tinfo, NcursesW or Ncurses library").
    https://raw.githubusercontent.com/mobile-shell/mosh/mosh-1.4.0/configure.ac
36. protobuf: the latest release `v37.0`, published 2026-12-09T15:29:24Z, file `protobuf-37.0.tar.gz`,
    7,686,705 bytes, `sha256:d754516f16e6b7ebe8a7bb7584e58660732cfff9e26a06d559153d72ed52467d`
    (https://api.github.com/repos/protocolbuffers/protobuf/releases/latest). Its licence at `v37.0`:
    "Redistributions in binary form must reproduce the above copyright notice, this list of conditions and
    the following disclaimer in the documentation and/or other materials provided with the distribution."
    (https://raw.githubusercontent.com/protocolbuffers/protobuf/v37.0/LICENSE). Homebrew's protobuf 37.0
    depends on `abseil` (https://formulae.brew.sh/api/formula/protobuf.json). Read 15 December 2026.
37. abseil: the latest release `20260817.0`, published 2026-08-18T13:23:14Z, file
    `abseil-cpp-20260817.0.tar.gz`, 2,430,876 bytes,
    `sha256:f7e05179df39c45434cad433f5783840bb3788ef322976f9138bc6b72b3a107d`
    (https://api.github.com/repos/abseil/abseil-cpp/releases/latest). Its licence, Apache 2.0, section 4 (a):
    "You must give any other recipients of the Work or Derivative Works a copy of this License"
    (https://raw.githubusercontent.com/abseil/abseil-cpp/20260817.0/LICENSE). Read 15 December 2026.
38. FSF, "Various Licenses and Comments about Them": Apache 2.0 "is a free software license, compatible with
    version 3 of the GNU GPL"; the modified BSD licence is "compatible with the GNU GPL". Read 15 December
    2026. https://www.gnu.org/licenses/license-list.html
39. GitHub, GitHub-hosted runners, standard runners for public repositories: macOS, "3 (M1)" processors, 7 GB
    memory, 14 GB storage, arm64, labels `macos-latest`, `macos-15`, `macos-26`, `xcode-27`. Read 15 December
    2026. https://docs.github.com/en/actions/reference/runners/github-hosted-runners
40. GitHub's `macos-15` arm64 image README: "OS Version: macOS 15.8.3 (24H241)", "Image Version:
    20261207.0585.1", Xcode 16.4 (default), "Cmake 4.5.1", "pkgconf 3.0.11", "Perl 5.44.0". Read 15 December
    2026. https://raw.githubusercontent.com/actions/runner-images/main/images/macos/macos-15-arm64-Readme.md
41. GitHub REST API, releases: "The latest release is the most recent non-prerelease, non-draft release,
    sorted by the created_at attribute."; `make_latest`: "Drafts and prereleases cannot be set as latest.
    Defaults to true for newly published releases."; "Create a release" needs ""Contents" repository
    permissions (write)"; assets carry a `digest` such as `"sha256:…"`. Read 15 December 2026.
    https://docs.github.com/en/rest/releases/releases, https://docs.github.com/en/rest/releases/assets
42. GitHub, workflow syntax, `permissions`: "contents: write allows the action to create a release". Read 15
    December 2026. https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax
43. GitHub CLI manual, `gh release create`: `--latest` "Mark this release as "Latest" (default [automatic
    based on date and version]). --latest=false to explicitly NOT set as latest"; `--prerelease` "Mark the
    release as a prerelease"; `--target` "Target branch or full commit SHA". Read 15 December 2026.
    https://cli.github.com/manual/gh_release_create
44. Apple Platform Security, "Gatekeeper and runtime protection": "When a user downloads and opens an app, a
    plug-in, or an installer package from outside the App Store, Gatekeeper verifies"; "Gatekeeper also tracks
    the provenance of files written by downloaded software."; "all software in macOS is checked for known
    malicious content the first time it's opened"; "regardless of how it arrived on the Mac". The page says
    nothing of command-line programs. Read 15 December 2026.
    https://support.apple.com/guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web
45. Apple, "Notarizing macOS software before distribution": "When the user first installs or runs your macOS
    software, the presence of a ticket (either online or attached to the executable) tells Gatekeeper that
    Apple notarized the software." Read 15 December 2026.
    https://developer.apple.com/tutorials/data/documentation/security/notarizing-macos-software-before-distribution.json
46. Apple Developer Forums, thread 666452: "Most Unix-y tools don't quarantine their downloads, including curl
    and scp." and "The com.apple.quarantine extended attribute is not considered API." Read 15 December 2026.
    https://developer.apple.com/forums/thread/666452

**Unverified, and where each is settled:** whether tmux-builds' tmux runs on macOS 15 and 26 (probe);
`tmux -V` printing `tmux 3.8a` (probe); the member's path, size and hash, recorded by the probe (two local
parses agree); `tmux-256color` on macOS 15 and 26 (probe); gzip's header fields and whether Compression's
zlib mode reads gzip's DEFLATE (task 2's tests); the effect of `COPYFILE_DISABLE=1` (task 2's tests cover the
case either way); whether a desk's login shell keeps `~/.macmosh/tools/bin` on `PATH` (probe and sitting);
what a killed program prints over ssh (step 3 handles empty stderr); whether the runner image has tmux or
mosh (probe); the PGP signature on mosh's 1.4.0 announcement (not checked; the digest matches Homebrew's pin
and the GitHub asset); whether protobuf 37.0 builds with abseil 20260817.0, the exact CMake flags, a static
link with Apple's linker, and how long the build takes (task 8's first run); whether `make check` can run on
the runner (task 8); whether `download-artifact` in the same run needs `actions: read`, and whether the
repository's rules let a workflow create a `mosh-*` tag (task 8's first runs); whether two builds give the
same bytes (not required); `/usr/bin/perl` on macOS 15 and 26, the `mosh` script in a folder with a space,
and whether a running `mosh-server` survives its replacement (probe); whether `cat` over ssh sets a
quarantine mark (probe), and whether a program written by a downloaded MacMosh is treated differently through
provenance (sitting); the firewall and `mosh-server` (sitting); Full Disk Access after a replaced program
(sitting); whether two tmux versions work together (avoided by `tmux-in-use`); reading ncurses, zlib, the C++
library and CommonCrypto as System Libraries, and how long "as long as needed" lasts (the design's reading,
not a lawyer's; the files are kept for good); whether a stock macOS lacks a compiler (not needed, since
nothing is built on a person's Mac).
