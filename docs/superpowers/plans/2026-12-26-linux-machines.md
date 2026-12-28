# Linux servers next to remote Macs (#225): Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A person adds an Ubuntu server the way they add a remote Mac, sees whether it is ready, and opens, makes, renames and closes its desks from the menu, the window and `macmosh`; the script's Linux side is proved on GitHub's `ubuntu-24.04` runner; nothing changes for a remote Mac but one new report record.

**Architecture:** The host script gets one switch, `MM_OS=$(uname -s)`. Every macOS call goes through a helper whose Darwin side is the old line (PR 1), then each helper and a few functions gain a Linux side, the report gains `system` and `linger`, and `uninstall` gains `--disable-linger` (PR 2). A Linux runner job runs that script against real Ubuntu tools and compares its report with the fixture the app's tests parse (PR 3). The app learns the kind from the report and from pairing (`system`, saved on `Workhorse`), and every Mac-only state, fact, button, checklist line and command is turned off for a server by that kind (PRs 4, 6, 5). Words and the add control come last (PR 7), then the docs (PR 8).

**Tech Stack:** Swift 6 and Swift Testing (MacMoshKit, `macmosh`), bash 3.2 to 5.3 for `host/macmosh-host`, GitHub Actions on `ubuntu-24.04` for the runner job, apt, systemd's `loginctl` and `systemd-run` on the server. No new package.

**Spec:** `docs/superpowers/specs/2026-12-14-linux-machines-design.md`, approved on 15 December 2026: every question is answered with its option (a). Question 1: any Ubuntu release on any chip, tested on the runners' 24.04. Question 2: the by-hand run (task 0), done on 15 December 2026. Question 3: "Linux server", with "Add a Mac…" kept and "Add a Linux Server…" beside it; until PR 7, new sentences use the machine's own name and older sentences still say "remote Mac". Question 4: linger through a tab where the person types yes, recorded so Remove undoes it; a server's own system tools (apt, systemd, `loginctl`) count like the tools macOS ships. Question 5: the runner job's contract check stands for "the script's tests passing on Linux", and `host-linux` may become a required check after ten green runs in a row, a setting the owner changes himself. The design was written against `main` at 03ee659; this plan was read against `main` at bfd2e2f7 (26 December 2026). Where the two differ, the Rulings below say what is built. The by-hand run's record is `docs/sittings/ubuntu-sitting-results.md` and the comment of 15 December 2026 on #225.

## Global Constraints

- **Pull requests.** One per design task, each with its own child issue under #225 (the coordinator opens it, or reuses one the old drafts named). Every commit message and description says `Part of #<child issue>`; never "closes", "fixes" or "resolves" followed by a number, anywhere in the text. Squash-merged. New branches from `main`, named `feat/225-<n>b-<slug>` (the old drafts' names stay with the old drafts). Never amend; never force-push.
- **Builds and tests.** Only `swift build` and `swift test --filter <Suite>`, one command at a time, in the foreground, output to `<scratch>/225-task<N.M>-<what>.txt` (the coordinator names `<scratch>`; the names are unique to this issue), reading only the failing tail. The whole suite is never run in one command. A filter that matches nothing exits 0: read the log for `Test run with` and the count.
- **The gate**, written `Gate(<suites>)` in each task, is these four commands, in order:
  ```bash
  swift build
  swift test --filter '<suites>'
  swift test --filter AppBundleTests
  swift test --filter ReleaseScriptRulesTests
  ```
- **The host script.** A task that changes `host/macmosh-host` also runs `scripts/embed-host-script.sh` and commits the script and `Sources/MacMoshKit/Host/HostScriptSource.swift` together. The first task of a pull request that changes the script raises `MACMOSH_HOST_VERSION` (`host/macmosh-host:7`, `0.17.0` today) and its pin `StatusReportTests.versionAndUsage` (`Tests/MacMoshHostTests/StatusReportTests.swift:463`); later tasks of the same pull request keep that number, which is still above `main`'s. bash 3.2 features only, the same file runs under bash 5.x, `shellcheck host/macmosh-host` clean, no `"""#` or `\#` (`scripts/embed-host-script.sh:31-38`). The Darwin side of every branch is the old line, byte for byte. Each helper is written over several lines (`name() {` alone on its line) so `HostHarness.scriptFunctions` (`Tests/MacMoshHostTests/Support/HostHarness.swift:300-311`) can cut it.
- **Version numbers are taken at merge time.** Two branches that set the same number merge with no conflict, and a remote Mac that has the first never gets the second (`HostInstaller.decide` keeps an equal version, `Sources/MacMoshKit/Host/HostInstaller.swift:121`). Expected: PR 1 `0.17.1`, PR 2 `0.18.0`. If another script change (such as #184's) merges first, the later pull request takes the next free number and edits its pin before merging.
- **No third-party dependency.** No Swift package, bundled library or helper app. tmux and mosh are the product's two exceptions; on a server, apt, systemd, `loginctl` and `systemd-run` are the server's own tools (question 4). Nothing new is installed on the Mac you sit at.
- **Words a person reads.** No new words a person reads without the maintainer's approval. Every new string is in the table "New words, by task" below, marked whether the approved design fixes it word for word; the others are built as drafted, each defined once (`LinuxWords`, Task 6.1, for the app; the script's own lines in the script), and the pull request that carries them does not merge until they are approved. Public copy says "remote Mac", never "workhorse" (code identifiers, saved keys and log lines keep `workhorse`); an Ubuntu server is never called a "remote Mac" in a new sentence. Interface: fewer words, standard controls, no help sentence, no words for the normal case, a message only when something is wrong. Plain connected sentences; no Oxford comma in marketing copy.
- **Placeholders only:** alex, Attic, Spare, Den, Loft, Shed, 192.168.1.20, example.com, user@example.com, `io.example.macmosh`, versions `X.Y.Z` or `0.1.0`. No number or name recorded on a real machine goes into a fixture: recorded fixtures keep the layout and take made-up values. The by-hand run's generic values (`ID=ubuntu`, `VERSION_ID="24.04"`, `x86_64`) may be used.
- **Outside facts** in comments and docs carry a source (URL and date read) or the name of the run that showed them, otherwise the word "unverified". The design's sources were re-read on 26 December 2026; they still hold.
- **Tests never touch real data:** `Paths.test` or `temporaryPaths()` in Kit tests; `HostHarness` (temporary `HOME`, `MACMOSH_HOME`, a `macmosh-test-` socket) in host tests; `MACMOSH_OS_RELEASE` pointing at a temporary file; on the runner, a temporary `HOME`, `MACMOSH_HOME` and a `macmosh-test-` socket.
- **Builders** never start the app, never run `open`, `osascript`, `launchctl`, `ssh`, `mosh`, `tmux` (outside the tests), `sudo`, `brew` or `gh`, never touch `~/Library/Application Support/MacMosh`, `/Applications` or `~/.macmosh`, use no `rm` (move to `~/.Trash`), no inline `bash -c` or `sh -c`, and never `kill`, `pkill` or `killall`. No agent touches the owner's Macs or servers; the two sections for the owner are his.
- **Never write** the full name of the signing certificate type (the test `AppBundleTests.theSigningIdentityIsNeverInTheRepo` refuses it).

### New words, by task

"Fixed" means the approved design gives these exact words. Everything else is a draft for the maintainer to approve (open point 1); `Shed`, `alex` and `X.Y.Z` stand for the machine's name, user and version.

| # | Task | Where | Draft text | Fixed? |
|---|---|---|---|---|
| W1 | 2.4 | script usage error and usage list | `usage: uninstall --key <base64 key> \| --keep-key [--disable-linger]` || approved 27 December 2026 |
| W2 | 2.1 | script, `desk-new --clone` on Linux | `MacMosh: git isn't installed on this server, so nothing was cloned.` || approved 27 December 2026 |
| W3 | 4.3 | facts line | `Ubuntu 24.04`; `Ubuntu` for ID `ubuntu`, any other accepted ID as it is, `Linux` with no ID | yes |
| W4 | 6.1 | remote login line | title `ssh is on`; passes `Shed answers ssh.`; fails `Nothing answered ssh. <today's hint>`, no step | no |
| W5 | 6.1 | tools line | title `mosh and tmux are installed` (#470's Mac title); fails `tmux and mosh aren't installed on Shed.` (or `tmux isn't` / `mosh-server isn't`) | title from #470; detail no |
| W6 | 6.1 | script line | title `macmosh-host is installed and current`; `The script isn't on Shed yet. MacMosh installs version X.Y.Z.`; `Shed has version X.Y.Z. MacMosh replaces it with X.Y.Z.`; `Version X.Y.Z.`; `This MacMosh is older than the script on Shed. Update MacMosh.` | no (the design fixes only "leave out login agent") |
| W7 | 6.1 | desk server line | title `The desk server is running`; `The desk server isn't running. MacMosh starts it.` | no |
| W8 | 6.1 | linger line | title `Desks stay after you sign out`; fails `Desks on Shed may close when you sign out.`; passes `Lingering is on.` | title from the design's sketch ("approximately"); rest no |
| W9 | 6.1 | checklist heading | `On Shed:` | no |
| W10 | 6.2 | desk server progress | `Starting the desk server on Shed.` | no |
| W11 | 6.2 | apt tab | `This runs on Shed:`, the remote command (W-cmd below), `sudo on Shed asks for your password. You are typing into ssh; MacMosh can't see it.`, then today's `Type yes to run it: `; already there: `tmux and mosh are already installed on Shed.`; on exit 0: `tmux and mosh are installed. Next: macmosh prepare shed --fix` | command yes |
| W12 | 6.2 | apt tab, exit 90 | `sudo on Shed refused. If this account can't use sudo, ask whoever runs Shed to install tmux and mosh.` | design says "approximately" |
| W13 | 6.2 | apt tab, other exit | `ssh ended with exit code N. tmux and mosh may not be installed; run this again to try once more.` | no |
| W14 | 6.2 | linger tab | `This runs on Shed:`, `loginctl enable-linger`, then `Type yes to keep desks on Shed running after you sign out: `; not yes: `Nothing was changed.` | command yes |
| W15 | 6.3 | Remove list, `lingerByMacMosh` | `Desks that are open close when the last sign-in to Shed ends.` | no |
| W16 | 6.3 | Remove, undo failed or script too old | `Lingering is still on for Shed. To turn it off, run on Shed: loginctl disable-linger` | no |
| W17 | 6.3 | Remove `--forget-only` | `MacMosh turned on lingering on Shed, in case you want to turn it off:` then `  loginctl disable-linger` | no |
| W18 | 6.4 | Mac-only command on a server | `Shed runs Linux. This works only with a remote Mac.` | design's example ("for example") |
| W19 | 6.4 | server-only flag on a Mac | `Shed is a Mac. This works only with a Linux server.` | no |
| W20 | 6.2 | `prepare` help | `--install-tools`: `Install tmux and mosh on a Linux server with apt. It shows the command and asks first; you type the password into ssh.` `--enable-linger`: `Keep a Linux server's desks running after you sign out. It shows the command and asks first.` | flag names yes; help no |
| W21 | 6.2 | `prepare` usage errors | `Use only one of --restart-desk-server, --install-homebrew, --install-tools and --enable-linger.`; `--restart-desk-server, --install-homebrew, --install-tools and --enable-linger run on their own, without --fix or --json.` | no |
| W22 | 7.2, 7.3 | add control | `Add a Linux Server…` beside `Add a Mac…`; the kind's name `Linux server` | yes |
| W23 | 7.1 | `pair --linux` prompts | `This installs MacMosh's own ssh key on alex@192.168.1.20, so MacMosh can check on that server without a password.`; `At the server, run this and compare: …`; `Next, ssh asks for the server's password. You are typing into ssh; MacMosh can't see it.`; with no target: `Server address: `, `User name on the server [alex]: `, and when nothing is typed `No server was chosen. Run: macmosh pair --linux alex@192.168.1.20, with the server's user name and address.`; the probe's failures (`Pairing.describe`): `The server turned the key down.`, `The server answered with a different host key.`, `The command on the server exited with code N.`; the flag's help `The machine is a Linux server.` | no |
| W24 | 7.4 | older sentences a server reaches | each "remote Mac" or "this Mac" sentence listed in Task 7.4, with `Shed` or `the server` in its place for a server; a Mac's words unchanged | no |
| W26 | 7.3 | the window's Add a Linux Server page (open point 3) | heading `Add a Linux Server`; `The button below opens a terminal tab, where the first connection asks for the server's password. MacMosh never sees it.` | no |
| W25 | 8.1 | `docs/linux-servers.md` | the page as a whole | no |

W-cmd, the apt tab's remote command, exactly (design section 3, wrapped per Ruling R5):
`/bin/sh -c 'if [ "$(id -u)" = 0 ]; then apt-get update && apt-get install tmux mosh; else sudo -v || exit 90; sudo apt-get update && sudo apt-get install tmux mosh; fi'`

## Review Focus

Five inputs the design implies that no design test pins, most likely first. Each has its test in the task named.

1. **A server whose report has a Homebrew path, or whose chip reads `arm64`** (Linuxbrew; a 64-bit ARM board). It must never reach Homebrew's installer, `brew install` or MacMosh's macOS programs: #470's `fits(_:)` reads `24.04` as a macOS 24. Task 6.1 `aServerNeverGetsHomebrewOrMacPrograms`.
2. **What real Ubuntu does that the by-hand run saw once:** a window named `[tmux]` after `desk-new --command` or `attach --cc --dry-run`, and `status` run with no `LANG` or `LC_*`, as the app's ssh runs it (issue #243). Task 3.2's runner steps check both.
3. **Remove on a server signed in with a key that isn't MacMosh's**, with lingering turned on by MacMosh: the script gets `--keep-key --disable-linger`, and the list drops the right lines by value, not by index (`Removal.swift:104` drops by index today). Task 6.3 `aServerWithAnotherKeyStillTurnsLingerOff`, `theListDropsLinesByValue`.
4. **An os-release that is odd but legal:** quoted values, a backslash, `ID="Ubuntu Linux"`, a version with a space, `/etc/os-release` missing. The script never runs the file; the app takes only allowed characters. Task 2.3 `anOddOSReleaseIsReadNotRun`, Task 4.1 `anIDOrVersionWithOtherCharactersIsDropped`.
5. **A server account whose login shell is not bash** (zsh, csh): the pairing probe and the apt and linger tabs' commands run through it. Task 5.1 `PairingProbeCommandTests` (sh, zsh, bash, csh, tcsh), Task 6.2 `theTabCommandsSurviveEveryLoginShell`.

## Rulings

Each: what was decided, why, what it costs if wrong.

- **R1. Rebuild PRs 1, 2, 4 and 5 on today's `main`, using the old drafts as starting text.** Drafts #390 (task 1), #409 (task 2), #384 (task 4) and #395 (task 5) were opened on 15 December from `eb9729fd`, before 48 commits that touch the same functions (the tmux in use, the three-field `console`, `uninstall --keep-key`, `glance` and `heat`, rule 5a). Builders read them with `git show 6bcb2dda..c85bf2ed`, `git show 7543adf7:<path>` (#409; its last commit is a `[skip ci]` hold and is not carried) and `.superpowers/run-2026-12-14/review/chain/chain-225-v-app.diff` (#384 and #395). When each new pull request is up, the coordinator closes its old draft with a pointer. Cost if wrong: some reviewed text is typed again.
- **R2. Task 0 is done.** Its record is `docs/sittings/ubuntu-sitting-results.md` (#419). It pins `uname -s` = `Linux`, `id -un` = the user, `ID` and `VERSION_ID` = `ubuntu` and `24.04`, `Linger=yes` in property form; #409's branch ran every desk command with exit 0. Still unpinned: `ps -o tty=` of a process with no terminal, `loginctl … --value`, `locale -a`, the lock's age under GNU `stat`, the `[tmux]` name. Task 3.2 pins them on the runner. Cost if wrong: none; the runner is cheaper than a second sitting.
- **R3. "Facts before parser" becomes "facts before merge".** The parser was already written in #409. Task 3 is built on PR 2's branch and its first run is the evidence; PR 2 merges only after that run is green, and if a fact differs (`?` for no terminal, `Linger` output), PR 2 is fixed first. Cost if wrong: PR 2 waits about a day.
- **R4. `mm_start_server_process` moves from PR 1 to PR 2** (the coordinator's ruling of 15 December, `progress.md:395`), because it changes `everyTmuxCallNamesTheSocket`, which PR 2 changes anyway. PR 1 has six helpers. Cost if wrong: one helper lands one PR later.
- **R5. Remote commands a login shell runs are wrapped in `/bin/sh -c '…'`**: the pairing probe (#395's reviewed ruling: csh and tcsh fail the bare form) and the apt tab's command. Inside single quotes every login shell passes them on unchanged; the design's text is what runs inside. Cost if wrong: none for bash; csh users would otherwise fail.
- **R6. `systemd-run` starts `"$MM_TMUX"`, not `"$(command -v tmux)"`.** Since #261, `cmd_start` records the tmux in use just before the start line (`host/macmosh-host:204`), and `StatusReportTests` allows `MM_TMUX` only in listed forms. Cost if wrong: none; after `mm_record_tmux` both name one file.
- **R7. A server's report leaves out `glance`, `heat`, `home`, `signins`, `filevault`, `authrestart`, `power`, `battery`, `firewall`, `screensharing`, `agent` and `tool brew`.** The design's list predates `glance` and `heat`; on Ubuntu they would run `sysctl`, `vm_stat` and `notifyutil`, which give nothing true. A server shows no load cells. Cost if wrong: a later issue adds Linux sources.
- **R8. `console` on Linux has three fields** (`console<TAB>alex<TAB>self`), through the shared lines, because `mm_console_user` itself branches and `mm_console_whose` compares with `id -un`. Cost if wrong: none; the app skips rules 5 and 5a for a server.
- **R9. Version numbers:** PR 1 the next patch (`0.17.1` expected), PR 2 the next minor (`0.18.0` expected; new records and a new option, as `glance` and `heat` raised the minor). Remove's floor for `--disable-linger` is PR 2's merged number, a constant set in Task 6.3. Cost if wrong: one more raise.
- **R10. The runner job runs on every pull request and every push to `main`, with no `paths:` filter**, so it can become a required check (question 5): GitHub says a required workflow skipped by a path filter stays "Pending" and blocks merging (https://docs.github.com/en/pull-requests/how-tos/merge-and-close-pull-requests/troubleshooting-required-status-checks, read 14 December 2026). One job, `ubuntu-24.04` only (question 1; `ubuntu-latest` is 26.04 today), 20-minute limit. Cost if wrong: a few runner minutes per pull request.
- **R11. `commands.txt` holds templates.** `copyCommand` now takes a byte count (issue #254), so a fixed count cannot install the real script. Each line is `<name><TAB><command>` with `{N}` for the byte count and `{T}` for the token; the Kit test fills them with 117992 and `0123456789abcdef`, the runner with `wc -c < host/macmosh-host` and a fixed token, and runs each under `/bin/sh` and `/bin/bash` (Ubuntu's default login shell). Cost if wrong: none; the strings still come from one file.
- **R12. Merge order 1, 2, 3, 4, 6, 5, 7, 8; PR 6 after #470.** PR 6 does not use PR 5's code, so PR 5 (pairing) merges last of the app pieces and no release can make a server pairable while its checklist is a Mac's (the design's release limit). PR 4 then never ships before PR 2. PR 6 is written on #470's `ToolsRow`, `fix(_:_:fetched:progress:)` and `ChecklistFixture`; if #470 is still open when PR 6 starts, PR 6 is cut from `feat/261-11-turn-on` and retargeted to `main` when #470 merges. Cost if wrong: PR 6 waits for #470.
- **R13. Words where main differs from the design's sketch:** a server whose desk server is down reads today's `Desk server is off` with Finish setting up… (`StatusFormat.swift:45`; the design's "Needs setting up" was the state, not its words). The tools title is #470's `mosh and tmux are installed` for both kinds, one title per check. Cost if wrong: one string.
- **R14. JSON:** `system` in both `list --json` and `status --json`, and `systemID` in `status --json`, always present, `null` when the report has none, because `StatusRow` promises "Every key is always there" (`StatusFormat.swift:291`). The design's "`systemID` when the report has one" is read as: a value only then. This is a program's view, not a person's, so it is settled here and not asked. Cost if wrong: a program sees a `null` key; dropping it is one `encodeIfPresent`.
- **R15. The add control opens `pair --linux`**, which changes only the pairing tab's words (W23) and, with no target, skips the Tailscale list (the design's non-goal: "The person types the address"); the kind is still learned from the probe, so nobody is asked "Mac or Linux?". Cost if wrong: one flag.
- **R16. The v1 non-goal (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:75`) is amended in place, one line for one line**, because `ReleaseRunbookTests` pins line 575 of that file on `main` (`Tests/MacMoshHostTests/ReleaseRunbookTests.swift:129-130`). #252, which the design waited for, has merged. Cost if wrong: none.
- **R17. `WorkhorseSystemTests.swift`** is kept as the design names it, though #252's merge lifted the reason. Cost: none.
- **R18. The owner's checks are his** (the two sections at the end). The design allowed "the agent over ssh, with the owner's go-ahead"; this plan asks no agent to touch his machines, and no step of it runs a command on his Macs or servers. Doing so needs his fresh go-ahead at the time, given for that sitting; only then may the coordinator run and read results over ssh as his note "Sittings: the agent does the work" describes. Cost if wrong: none.
- **R19. The runner workflow needs no new ask.** The approved design names it (task 3, question 5); the coordinator still checks the maintainer's infrastructure map first (`infra-map` skill) and updates it in the same work, as `tools-probe.yml` did (homelab #115). Cost if wrong: one board question.
- **R20. `noCallSiteKeepsTheOldLine` looks outside the helpers and skips comments.** On `main`, `xcode-select -p` is also in a comment quoting its man page (`host/macmosh-host:784`), and Task 2.1's `mm_ps_tty` repeats its `ps` line on the Linux side; counting occurrences would fail both. The test cuts each helper with `scriptFunctions`, drops `#` lines, and expects no old line left. Cost if wrong: none; the test is stricter about call sites.
- **R21. Helpers read `${MM_OS:-}`.** `scriptFunctions` starts with `set -u`, so a bare `$MM_OS` breaks every cut function that does not set it. An unset `MM_OS` takes the Darwin side, so Task 1.1's tests stay unchanged in Task 2.1's gate. Cost if wrong: none; the script itself always sets it.
- **R22. The contract compares first appearances.** `mm_desk_records` prints `desk`, `window`, `windowinfo` for each desk in turn, and the runner leaves two desks, so run-collapsing would see six runs where the fixture has three. `linux.txt` gains its two `windowinfo` lines so it is a true report. Cost if wrong: an order change inside one desk passes; the Kit tests still parse the fixture.
- **R23. The apt and linger tabs say who runs what, and the password sentence only where sudo asks.** They follow `installHomebrew`'s `This runs on X:` and its password line (W11, W14 drafts); Homebrew's sentence about its installer has no counterpart. Cost if wrong: a draft line, settled with open point 1.
- **R24. The connect choice lives in `ConnectRunner` and covers only a server's missing `mosh-server`.** The `macmosh` target has no tests, `ConnectRunner` already said the ssh sentence when `installMosh` is nil, and passing nil for every server would stop MacMosh offering this Mac's mosh. Cost if wrong: none.
- **R25. `pair`'s abstract and argument help are unchanged; `--linux` gets one help line.** They describe the Mac case truly, and a Mac's words stay as they are. Cost if wrong: a help line.
- **R26. `HostCommands.noAnswer` stays a constant**, with `noAnswer(for:)` beside it, because `WindowActionRunner` compares failures with it (`:382`, `:436`). Cost if wrong: none.
- **R27. PR 7 is four tasks** (pairing words, the menu control and its sample, the window, the older sentences), each one commit, so the window's open point holds only Task 7.3. The server sample is the menu's only: the window's row is a Mac's row with another facts line, which Task 4.3 tests. Cost if wrong: none.

## Open points for the maintainer

Everything below is built as drafted; only merging waits.

1. **The new words** (table above, every row not marked "yes"). PR 2 waits for W1 and W2, PR 6 for W4 to W21, PR 7 for W23, W24 and W26 (and open point 3), PR 8 for W25.
2. **`connect` to a server whose `mosh-server` is missing.** Today it asks "Install mosh now? [y/N]" and runs the automatic fixes (`ConnectRunner.swift:135`), which on a server never install the server's tools (they are a password tab), so a yes always ends "mosh still isn't installed. Opening over ssh instead." Built: for a server missing `mosh-server` the question is not asked and today's sentence `<reason> Opening over ssh instead.` is said; when this Mac's mosh is missing, the question stays (Task 6.4). The alternative is opening the apt tab from there.
3. **The window's add control for a server** (Task 7.3). The design's question 3 (a) puts "Add a Linux Server…" beside "Add a Mac…" but names no page, and the Add a Mac page speaks only of a Mac's Sharing settings. Built: a sidebar row `Add a Linux Server…` right after `Add a Mac…`, opening a page with the heading `Add a Linux Server`, one sentence (W26) and the button; Settings' `No remote Macs yet. Add a Mac… in the sidebar adds one.` is left as it is. The alternatives are the button on the Add a Mac page (no new row or page), or the menu only (no change to the window). Only Task 7.3 changes with the answer.

## The order, and where #470 meets this plan

| PR | Design task | Waits for | Merges |
|---|---|---|---|
| 1 | 1 helpers | nothing | first |
| 2 | 2 Linux branch | PR 1; W1, W2 | after Task 3.2's first green run on its branch |
| 3 | 3 runner job | PR 2 (stacked); infra map | right after PR 2 |
| 4 | 4 the kind in the app | PR 1 (no shared file with 2) | after PR 3 |
| 6 | 6 checklist, Remove, CLI | PR 4, #470, PR 2's number; W4 to W21 | after PR 4 |
| 5 | 5 pairing probe | PR 4, PR 6 | after PR 6 |
| 7 | 7 words and add control | PR 5; W22 to W24, W26; open point 3 | after PR 5 |
| 8 | 8 docs | #470, PR 7; W25 | last |

**#470 (setup without Homebrew, branch `feat/261-11-turn-on`, 21 files, not merged).** It touches no host-script file and keeps the version at `0.17.0`; it adds `toolsScriptFloor = "0.17.0"`, which every Linux version is above. Overlaps:

- *Script and version:* none. PRs 1 and 2 merge on either side of it.
- *Checklist lines:* #470 rewrites the tools line around `ToolsRow` (`passes`, `broken`, `homebrew`, `fetch`, `waitsForScript`, `homebrewTab`), retitles it `mosh and tmux are installed`, gives `Checklist.fix` a `fetched:` parameter and rewrites its doc comment. PR 6 edits the same two files.
- *Tools a machine needs:* #470: Homebrew where present, else MacMosh's own macOS arm64 builds in `~/.macmosh/tools/bin`, else Homebrew's installer tab. This design: apt in a password tab, never Homebrew. Until PR 6, a server lands on `homebrewTab` (x86_64) or `fetch` (`arm64`).
- *Sentences naming Homebrew:* README `:54`, `:90`; `marketing/index.html` (needs and step 3); v1 design `:422`, `:581`; `homebrewTab`'s detail; `fetchTools`' "Or install Homebrew instead"; `prepare --install-homebrew`'s help. All speak of Macs; none may be said to a server (PR 6), and PR 8's page must not contradict #470's pinned README sentences.
- *mosh-server's PATH:* #470 moves it into `ConnectPlanner.serverPath`, ending in `$HOME/.macmosh/tools/bin`. Harmless on a server; the design leaves it as it is.

Order: **#470 first, then PR 6** (R12). If PR 6 had to merge first, #470 would redo its `toolsRow` around the Linux branch, its title change, its `fix` signature around PR 6's desk-server case, its `Checklist` doc comment and `ChecklistTests.missingHomebrewOpensThePasswordTab`; PR 6 would then redo nothing. PRs 1 to 5 and 7 share no file with #470. PR 8 merges after #470.

**How the two raises reach machines.** At every regular check (about 30 seconds) the app compares the report's version with its own and, when older, sends `HostInstaller.updateCommand(token:byteCount:)` in one batch ssh: no `install-agent`, nothing reloaded (`docs/superpowers/specs/2026-12-06-remote-script-update-design.md`, rules 1 and 3; retry every 10 minutes). PR 1's raise reaches every remote Mac with no behaviour change; PR 2's adds `system<TAB>darwin` (older apps skip it, `HostStatus.swift:305-306`) and accepts `--disable-linger`. Finish setting up… uses `copyCommand(byteCount:)` then `install-agent`, which exits 0 on Linux. Task 3.2 runs both copy commands on Ubuntu.

---

## PR 1: script helpers (design task 1)

### Task 1.1: six helpers, Darwin byte for byte

**Files:** Modify `host/macmosh-host` (new "system tools" section after `mm_tmux`, `:50`; call sites `:621`, `:795-798`, `:1400`, `:1416`, `:1992`, `:2058`, `:2237`), `Sources/MacMoshKit/Host/HostScriptSource.swift` (generated). Test: `Tests/MacMoshHostTests/StatusReportTests.swift:463`; new `Tests/MacMoshHostTests/ScriptHelperTests.swift` (suite inside `extension HostScriptTests`). Starting text: #390 (`git show c85bf2ed:host/macmosh-host`, lines 36-62).

**Interfaces.** Produces, each printing what its old line printed: `mm_stat_mtime FILE` (`/usr/bin/stat -f %m "$1"`), `mm_stat_mode FILE` (`/usr/bin/stat -f %Lp "$1"`), `mm_ps_all` (`ps -axo pid=,ppid=`), `mm_ps_tty PID` (`ps -o tty= -p "$1"`), `mm_default_shell` (prints `/bin/zsh`), `mm_git_placeholder_ok` (status 0 when `xcode-select -p` succeeds and prints a folder that exists). Callers keep their own redirections and pipes; `cmd_keep` uses `"${SHELL:-$(mm_default_shell)}"`.

- [ ] **Step 1: Write the failing tests**

```swift
// run(_ names:, _ line:) = /bin/bash with HostHarness.scriptFunctions(names) + line; f = a temporary file, mode 0o640
@Test func eachHelperPrintsWhatItsOldLinePrinted() throws {
    #expect(try run(["mm_stat_mode"], "mm_stat_mode \(f)").stdout == "640\n")
    #expect(try run(["mm_stat_mtime"], "mm_stat_mtime \(f)").stdout == expectedMtime)   // what `/usr/bin/stat -f %m f` prints
    #expect(try run(["mm_default_shell"], "mm_default_shell").stdout == "/bin/zsh\n")
    #expect(try run(["mm_ps_tty"], "mm_ps_tty 1").stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "??")
}
@Test func noCallSiteKeepsTheOldLine() throws {   // R20: comments are not call sites; a helper may hold its line twice (Task 2.1)
    var text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"), encoding: .utf8)
    let helpers = ["mm_stat_mtime": "/usr/bin/stat -f %m", "mm_stat_mode": "/usr/bin/stat -f %Lp", "mm_ps_all": "ps -axo pid=,ppid=",
                   "mm_ps_tty": "ps -o tty= -p", "mm_git_placeholder_ok": "xcode-select -p"]
    for (name, old) in helpers {
        let cut = try String(HostHarness.scriptFunctions([name]).dropFirst("set -u\n".count))   // "name() {\n…\n}\n"
        #expect(cut.contains(old), "\(name) holds \(old)")
        text = text.replacingOccurrences(of: cut, with: "")
    }
    let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }.joined(separator: "\n")
    for old in helpers.values { #expect(!code.contains(old), "\(old) is left outside its helper") }
}
// StatusReportTests.versionAndUsage: #expect(version.stdout == "0.17.1\n")
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'ScriptHelperTests|StatusReportTests'`: fails on the missing functions and the version.
- [ ] **Step 3: Add the helpers, route the seven call sites, raise the version to the next free patch (0.17.1), run `scripts/embed-host-script.sh`.**
- [ ] **Step 4: Gate(`ScriptHelperTests|StatusReportTests|DeskTests|DeskLifeTests|AgentTests|CloneDeskTests|KeepTests|HostStatusTests`)**, then `shellcheck host/macmosh-host`. Expected: all pass; the existing host suites unchanged except the version pin.
- [ ] **Step 5: Commit** `host/macmosh-host`, `HostScriptSource.swift`, both test files: `Host script 0.17.1: each macOS-only command goes through one helper` / `Part of #<child 1>`.

## PR 2: the Linux branch (design task 2)

Starting text for every task: #409 (`git show 7543adf7:<path>` for `host/macmosh-host`, `Tests/MacMoshHostTests/LinuxBranchTests.swift`, `Tests/MacMoshHostTests/Support/LinuxStandIns.swift`), joined with main's `mm_console_whose`, the "other account" exit, `--keep-key`, `key-lines-removed`, `glance`, `heat` and `MM_TMUX` (the merge notes are `.superpowers/run-2026-12-14/prs/note-409.md`).

### Task 2.1: the switch, the stand-ins and the desk commands on Linux

**Files:** Modify `host/macmosh-host` (`MM_OS=$(uname -s 2>/dev/null)` after `TAB`, `:37`; Linux sides of the six helpers; `mm_console_user` `:84-91`; `cmd_desk_closed` console test `:1196`; `cmd_install_agent` `:2122`; the git sentence `:1959`), `HostScriptSource.swift`, `StatusReportTests.swift:463`. Create `Tests/MacMoshHostTests/Support/LinuxStandIns.swift`, `Tests/MacMoshHostTests/LinuxBranchTests.swift`.

**Interfaces.** Produces `HostHarness.actAsLinux(osRelease: String = HostHarness.ubuntuOSRelease) throws` (stand-ins first on PATH, set before `start`: `uname -s` → `Linux`, `uname -m` → `x86_64`; `id -un` → `alex` or the contents of `<home>/id-un`; `stat -c %Y|%a` run as `/usr/bin/stat -f %m|%Lp`; `ps -o tty= -p` prints `?`; `ps -A -o` run as `ps -axo`; `loginctl` per `<home>/linger` and `<home>/loginctl-fails`; `sw_vers`, `pmset`, `fdesetup`, `scutil`, `security`, `ipconfig`, `route`, `launchctl`, `xcode-select`, `notifyutil`, `sysctl`, `vm_stat` only log and fail), `HostHarness.stubSystemdRun() throws`, `HostHarness.standInCalls(_ tool: String) -> [String]`, `HostHarness.setStandIn(_ name: String, _ text: String) throws`, `HostHarness.macOnlyTools: [String]`, `HostHarness.ubuntuOSRelease: String` (`NAME="Ubuntu"`, `VERSION_ID="24.04"`, `ID=ubuntu`, `ID_LIKE=debian`, made-up `PRETTY_NAME`). Linux sides: `mm_stat_mtime` `stat -c %Y`, `mm_stat_mode` `stat -c %a`, `mm_ps_all` `ps -A -o pid=,ppid=`, `mm_ps_tty` the same `ps` line with a lone `?` printed as `??`, `mm_default_shell` `/bin/bash`, `mm_git_placeholder_ok` always 0; `mm_console_user` prints `id -un`; `desk-closed` skips its console test; `install-agent` writes nothing and exits 0.

- [ ] **Step 1: Write the failing tests** in `LinuxBranchTests` (`extension HostScriptTests { @Suite struct LinuxBranchTests }`):

```swift
@Test func theSystemToolHelpersTakeTheirLinuxForms()   // standInCalls("stat") contains "-c %Y <lock>" and "-c %a <file>"; ps called with "-A -o pid=,ppid="
@Test func aMacsHelpersAreUnchanged()                  // without actAsLinux: no stand-in stat/ps call; mm_default_shell == "/bin/zsh\n"
@Test func aStaleLockIsAgedWithGNUStat()               // a lock file 10 minutes old is cleared; desk-new exits 0
@Test func openingATabLeavesAHooksJobAloneOnLinux()    // a process whose tty stand-in prints "?" gets no HUP
@Test func aCloneMayUseTheGitAtUsrBinOnLinux()         // MACMOSH_GIT_PLACEHOLDER=<stub git>; desk-new --clone exits 0; no xcode-select call
@Test func nobodyAtTheScreenDoesNotStopADeskOnLinux()  // setStandIn("id-un", ""); desk-closed of the last shell removes the desk
@Test func installAgentWritesNothingOnLinux()          // exit 0; no file under <home>/Library/LaunchAgents; standInCalls("launchctl").isEmpty
@Test func theDeskCommandsRunNoMacTool()               // desk-new, desk-rename, window-new, window-name, keep, attach --dry-run, desk-remove --kill: each exit 0; every macOnlyTools log empty
@Test func aCloneWithoutGitSaysServer()                // stderr contains "MacMosh: git isn't installed on this server, so nothing was cloned."
// StatusReportTests.versionAndUsage: #expect(version.stdout == "0.18.0\n")
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter LinuxBranchTests`.
- [ ] **Step 3: Add `MM_OS` and the Linux sides listed under Interfaces; raise the version to the next free minor (0.18.0); re-embed.** Every Linux side is `if [ "${MM_OS:-}" = Linux ]; then …; else <old lines>; fi` inside the function; no function is defined twice. `scriptFunctions` starts its script with `set -u` (`HostHarness.swift:302-311`), so a bare `$MM_OS` would stop a cut function with "unbound variable": with `${MM_OS:-}` a cut function takes the Darwin side, which Task 1.1's `ScriptHelperTests` expect unchanged, and a `LinuxBranchTests` line that cuts a function starts with `MM_OS=Linux` (R21). `mm_ps_tty`'s Linux side repeats the `ps -o tty= -p "$1"` line and maps a lone `?` to `??`; `noCallSiteKeepsTheOldLine` allows that, because it looks only outside the helpers (R20).
- [ ] **Step 4: Gate(`LinuxBranchTests|ScriptHelperTests|StatusReportTests|DeskTests|DeskLifeTests|CloneDeskTests|KeepTests|AgentTests|HostStatusTests`)**, then `shellcheck host/macmosh-host`.
- [ ] **Step 5: Commit** `Host script 0.18.0: the desk commands take a Linux branch` / `Part of #<child 2>`.

### Task 2.2: starting the desk server on Linux

**Files:** Modify `host/macmosh-host` (`cmd_start` `:205`; `mm_require_server` `:650-678`, Linux block before `who=$(mm_console_whose)` at `:654`; `cmd_restart_server` console test `:2190`; new `mm_linger`, `mm_linux_start_server`, `mm_start_server_process`), `HostScriptSource.swift`, `LinuxBranchTests.swift`, `StatusReportTests.swift` (`everyTmuxCallNamesTheSocket` `:508-556`).

**Interfaces.** Produces `mm_linger` (prints `yes`, `no` or `unknown` from `loginctl show-user "$(id -un)" --property=Linger --value`; any other output or a failure is `unknown`), `mm_start_server_process` (Darwin: `mm_tmux -f "$MACMOSH_HOME/tmux.conf" start-server >/dev/null 2>&1`; Linux: `mm_linux_start_server`), `mm_linux_start_server` (algorithm fixed by the design: if `mm_linger` prints `yes` and `command -v systemd-run` finds it, run `systemd-run --user --scope --quiet -- "$MM_TMUX" -u -L "$MACMOSH_SOCKET" -f "$MACMOSH_HOME/tmux.conf" start-server`; if that is skipped, fails, or leaves `mm_server_up` false, run the plain start). `cmd_start` calls `mm_start_server_process` in place of its start line; `mm_set_hook` and `mm_reopen_desks` follow unchanged. On Linux `mm_require_server` skips the console tests and the kickstart, runs `cmd_start`, and exits 5 with today's "The desk server didn't start." if the server is still down; `restart-server` skips its console test.

- [ ] **Step 1: Write the failing tests**

```swift
@Test(arguments: [("yes\n", "yes"), ("no\n", "no"), ("maybe\n", "unknown"), ("", "unknown")])
func lingerIsYesNoOrUnknown(answer: String, record expected: String)   // mm_linger prints expected
@Test func aFailingLoginctlGivesUnknown()
@Test func aDeskCommandStartsTheServerItselfAndReopensDesks()          // server down; desk-new exits 0; a reopen desk (not permanent) is open again; standInCalls("launchctl").isEmpty
@Test func aServerThatWillNotStartGivesTodaysMessage()                 // tmux stand-in fails: exit 5, stderr contains "The desk server didn't start."
@Test func restartServerNeedsNobodyAtTheScreenOnLinux()                // id-un empty; restart-server --yes exits 0
@Test func withLingerOnTheServerStartsThroughSystemdRun()              // standInCalls("systemd-run") == ["--user --scope --quiet -- <MM_TMUX> -u -L <socket> -f <home>/tmux.conf start-server"]
@Test func aFailingSystemdRunFallsBackToAPlainStart()
@Test func aSystemdRunThatSucceedsWithNoServerFallsBackToAPlainStart()
@Test func withoutLingerOrSystemdRunTheStartIsPlain()
// StatusReportTests.everyTmuxCallNamesTheSocket: two start-server lines, each naming "$MACMOSH_SOCKET";
// mm_start_server_process has exactly one caller, inside cmd_start; the systemd-run line is in allowedTmuxForms
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'LinuxBranchTests|StatusReportTests'`.
- [ ] **Step 3: Implement the three functions and the four branches; re-embed.**
- [ ] **Step 4: Gate(`LinuxBranchTests|StatusReportTests|DeskLifeTests|DeskTests|TmuxInUseTests|AgentTests|HostStatusTests`)** (`restart-server`'s tests are in `DeskLifeTests` and `DeskTests`), then `shellcheck host/macmosh-host`.
- [ ] **Step 5: Commit** `Host script: a server starts its own desk server, through systemd-run when lingering is on` / `Part of #<child 2>`.

### Task 2.3: the status report on Linux

**Files:** Modify `host/macmosh-host` (`cmd_status` `:2716-2804`; `mm_tool_records` `:2547-2574`; new `mm_os_release_value`), `HostScriptSource.swift`, `LinuxBranchTests.swift`.

**Interfaces.** Produces `mm_os_release_value KEY` (reads `${MACMOSH_OS_RELEASE:-/etc/os-release}`, or `/usr/lib/os-release` only when that file is missing; never runs it; awk takes the first `KEY=` line, strips one pair of matching outer quotes, drops one level of backslashes, the value goes through `mm_clean`; a missing key prints nothing). The Linux report, in this order: header; `os<TAB><VERSION_ID><TAB><uname -m>`; `system<TAB>linux<TAB><ID>`; `console` (three fields, R8); `server<TAB>up|down` (with `mm_set_hook` and `mm_sweep_views` when up, no keychain run); `linger<TAB>yes|no|unknown`; `tool` records for `mosh-server`, `tmux` and, when present, `tmux-next` (no `brew`); `desk`, `window`, `windowinfo`, `def`; `end`. A Mac's report gains only `system<TAB>darwin` right after `os`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServersReportHasOnlyTheRecordsAServerHas() {
    #expect(recordTypes(report) == ["macmosh-host", "os", "system", "console", "server", "linger", "tool", "tool", "end"])
    #expect(record(report, "os") == "os\t24.04\tx86_64")
    #expect(record(report, "system") == "system\tlinux\tubuntu")
    #expect(record(report, "console") == "console\talex\tself")
    // no signins, filevault, authrestart, power, battery, glance, heat, home, firewall, screensharing, agent, "tool\tbrew"
}
@Test func aServersReportRunsNoMacTool()                 // every macOnlyTools log empty after status
@Test func aMacsReportSaysDarwinRightAfterItsOSLine()   // without actAsLinux: line after "os" == "system\tdarwin"; all old records still there
@Test func anOddOSReleaseIsReadNotRun()                 // ID="ubu\"ntu" → field "ubu\"ntu" after one backslash level; VERSION_ID='24.04' → "24.04";
                                                        // a line `ID=$(touch <home>/ran)` → <home>/ran does not exist
@Test func aMissingKeyOrFileGivesAnEmptyField()         // no VERSION_ID → "os\t\tx86_64"; no file at MACMOSH_OS_RELEASE and none at /usr/lib… → "system\tlinux\t"
@Test func theRecordsStayOneLineEach()                  // a value with a tab or newline is cleaned by mm_clean
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter LinuxBranchTests`.
- [ ] **Step 3: Implement; re-embed.**
- [ ] **Step 4: Gate(`LinuxBranchTests|StatusReportTests|NoUTF8LocaleTests|HostStatusTests`)** (the `glance` and `heat` tests live inside `StatusReportTests`), then `shellcheck host/macmosh-host`.
- [ ] **Step 5: Commit** `Host script: a server's report says Linux, its os-release and its lingering, and nothing a Mac has` / `Part of #<child 2>`.

### Task 2.4: `uninstall --disable-linger`

**Files:** Modify `host/macmosh-host` (`cmd_uninstall` `:2253-2321`, usage error `:2264`, usage list `:2841`), `HostScriptSource.swift`, `LinuxBranchTests.swift`.

**Interfaces.** Produces `uninstall (--key <blob> | --keep-key) [--disable-linger]`. On Linux: the key (unless `--keep-key`) first, as today, then the files (no `launchctl`, no plist), then with `--disable-linger` `loginctl disable-linger`; output `key-lines-removed<TAB>N` first, then `linger on` only when `disable-linger` failed; exit 0 either way. On a Mac `--disable-linger` is accepted and runs nothing. Usage text W1.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func uninstallOnLinuxRemovesTheKeyAndFilesWithoutLaunchctl()
@Test func disableLingerRunsAfterTheKeyAndTheFilesAreGone()     // when the loginctl stand-in runs, authorized_keys has no MacMosh line and <home>/.macmosh has no macmosh-host
@Test func aFailingDisableLingerStillExitsZeroAndSaysLingerOn() // exit 0; stdout lines == ["key-lines-removed\t1", "linger on"]
@Test func aRefusedUninstallLeavesLingerAlone()                 // a bad key blob: non-zero exit, no loginctl call
@Test func keepKeyAndDisableLingerGoTogether()                  // --keep-key --disable-linger: authorized_keys unchanged; loginctl called with "disable-linger"
@Test func aMacTakesDisableLingerAndRunsNoLoginctl()
@Test func anUnknownOptionNamesAllThree()                       // stderr contains "usage: uninstall --key <base64 key> | --keep-key [--disable-linger]"
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'LinuxBranchTests|AgentTests'`.
- [ ] **Step 3: Implement; re-embed.** The comment must not say the key is always gone before `disable-linger` (with `--keep-key` it stays).
- [ ] **Step 4: Gate(`LinuxBranchTests|AgentTests|StatusReportTests|HostStatusTests`)**, then `shellcheck host/macmosh-host`.
- [ ] **Step 5: Commit** `Host script: uninstall turns lingering off when asked, after the key and the files` / `Part of #<child 2>`.

## PR 3: the runner job (design task 3)

Built on PR 2's branch (R3). **Before Task 3.2 is built, the coordinator checks the maintainer's infrastructure map (`infra-map` skill) and updates it in the same work** (a row for `host-linux.yml`: GitHub-hosted `ubuntu-24.04`, no secret, no service).

### Task 3.1: the two contract fixtures and their Kit tests

**Files:** Create `Tests/MacMoshKitTests/Fixtures/status/linux.txt`, `Tests/MacMoshKitTests/Fixtures/host-install/commands.txt`. Modify `Tests/MacMoshKitTests/HostStatusTests.swift`, `Tests/MacMoshKitTests/HostInstallerTests.swift`.

**Interfaces.** Produces `linux.txt`: the record order of Task 2.3 with header `macmosh-host<TAB>1<TAB>0.1.0`, `os<TAB>24.04<TAB>x86_64`, `system<TAB>linux<TAB>ubuntu`, `console<TAB>alex<TAB>self`, `server<TAB>up`, `linger<TAB>yes`, `tool<TAB>mosh-server<TAB>/usr/bin/mosh-server<TAB>1.4.0`, `tool<TAB>tmux<TAB>/usr/bin/tmux<TAB>3.4`, one `desk` `Den` with two `window` lines and their two `windowinfo` lines (`windowinfo<TAB>Den<TAB>0<TAB>@1<TAB>1<TAB>0`, `windowinfo<TAB>Den<TAB>1<TAB>@2<TAB>0<TAB>0`; `mm_desk_records` prints them after each desk's windows, `host/macmosh-host:2654-2656`), one `def` for `Den` in `/home/alex/Development/den`, `end`. `commands.txt`: `#` comment lines saying the format and both readers (as `Fixtures/address/repository-addresses.txt` does), then `install<TAB>` + `copyCommand` with `{N}`, `update<TAB>` + `updateCommand` with `{N}` and `{T}` (R11).

- [ ] **Step 1: Write the failing tests**

```swift
@Test func parsesTheLinuxExample() throws {            // HostStatusTests; only fields that exist before PR 4
    let s = try HostStatus.parse(fixture("status/linux.txt"))
    #expect(s.osVersion == "24.04"); #expect(s.arch == "x86_64")
    #expect(s.consoleUser == "alex"); #expect(s.serverUp)
    #expect(s.tools.map(\.name) == ["mosh-server", "tmux"])
    #expect(s.desks.map(\.name.value) == ["Den"])
}
@Test func theContractFileHoldsTheCommandsTheAppSends() throws {   // HostInstallerTests
    let rows = try commandRows(fixture("host-install/commands.txt"))   // [name: template], comments skipped
    #expect(rows["install"]!.replacingOccurrences(of: "{N}", with: "117992") == HostInstaller.copyCommand(byteCount: 117992))
    #expect(rows["update"]!.replacingOccurrences(of: "{N}", with: "117992").replacingOccurrences(of: "{T}", with: "0123456789abcdef")
            == HostInstaller.updateCommand(token: "0123456789abcdef", byteCount: 117992))
}
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'HostStatusTests|HostInstallerTests'`.
- [ ] **Step 3: Write the two fixture files.**
- [ ] **Step 4: Gate(`HostStatusTests|HostInstallerTests`).**
- [ ] **Step 5: Commit** `Tests: a Linux report and the install commands as files the runner job also reads` / `Part of #<child 3>`.

### Task 3.2: `linux-host-check.sh` and `host-linux.yml`

**Files:** Create `scripts/ci/linux-host-check.sh` (mode 755), `.github/workflows/host-linux.yml`, `Tests/MacMoshHostTests/LinuxHostCheckTests.swift`. Modify `scripts/check.sh` (one line `shellcheck scripts/ci/linux-host-check.sh` after `:80`).

**Interfaces.** The script (plain bash, `#!/bin/bash`, `set -uo pipefail` because it carries on and reports, no `rm`, no `set -x`, precedent `scripts/ci/try-title.sh`) uses a temporary `HOME`, `MACMOSH_HOME` and `MACMOSH_SOCKET=macmosh-test-linux-$$`, writes `PASS`, `FAIL` or `NOTE` rows to a TSV and a `| Fact | Found |` table to `$GITHUB_STEP_SUMMARY`, and exits 1 on any `FAIL`. In order:

1. Facts, printed and checked: `uname -s` is `Linux`; `uname -m`; `id -un` equals `$USER`; `ps -o tty= -p <pid of a setsid sleep with no terminal>` (NOTE its value; FAIL only if it is neither `?` nor `??`); `loginctl show-user "$(id -un)" --property=Linger --value` is `yes` or `no`; `locale -a` (NOTE; NOTE whether `en_US.utf8` is listed); `ID` and `VERSION_ID` of `/etc/os-release`; `command -v scutil pmset` finds nothing; `command -v systemd-run`.
2. Install: the `install` and `update` lines of `commands.txt` (only those two names; the `probe` line Task 5.1 adds is run on its own), each under `/bin/sh` and `/bin/bash`, `{N}` from `wc -c < host/macmosh-host`, `{T}` `0123456789abcdef`, stdin the script; exit 0 and `cmp` equal; a wrong `{N}` exits 1 and leaves no `.new*` file.
3. Desk commands on the installed script: `start`, `desk-new Den <dir>`, `desk-new Loft <dir> --no-reopen`, `desk-new Shed <dir> --command 'sleep 600'`, `desk-rename Den Attic`, `window-new Attic`, `window-name Attic <window> Spare`, `keep Attic`, `attach --dry-run Attic`, `attach --cc --dry-run Loft`, `status` (also with `env -u LANG -u LC_ALL -u LC_CTYPE`), `desk-remove Shed --kill`; each exit 0; no window named `[tmux]` (Review Focus 2).
4. Contract: the record types of `status`, each taken once in the order it first appears, equal those of `Tests/MacMoshKitTests/Fixtures/status/linux.txt` taken the same way (`macmosh-host os system console server linger tool desk window windowinfo def end`). Two desks are left (Attic and Loft), so `desk`, `window` and `windowinfo` alternate; first appearance compares them as one desk's (R22). A `view` record, or any type the fixture lacks, is a FAIL. The `console` record has three fields ending `self`.
5. Lingering: if `loginctl enable-linger` succeeds, `start` again goes through `systemd-run` (the host log names it) and the server is up; then `loginctl disable-linger`. If not allowed, NOTE.
6. Clean-up: `tmux -L "$MACMOSH_SOCKET" kill-server`; the temporary folders are left for the runner to discard.

The workflow: `on: pull_request` (branches `main`), `push` (branches `main`), `workflow_dispatch`, no `paths:`; `permissions: contents: read`; `concurrency` per ref with cancel; one job `host-linux` on `ubuntu-24.04`, `timeout-minutes: 20`, checkout `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1` with `persist-credentials: false`, a step `sudo apt-get update && sudo apt-get install -y tmux mosh` (`timeout-minutes: 5`; `-y` because no one answers apt's question on a runner: apt-get(8), unverified here, the first run shows it), then `scripts/ci/linux-host-check.sh` (`timeout-minutes: 10`). No secret, no `ubuntu-slim`, no Swift step.

- [ ] **Step 1: Write the failing tests** (`LinuxHostCheckTests`):

```swift
@Test func theCheckScriptKeepsItsLimits() throws {
    #expect(FileManager.default.isExecutableFile(atPath: script.path))
    #expect(text.hasPrefix("#!/bin/bash\n")); #expect(!text.contains("rm ")); #expect(!text.contains("set -x"))
    #expect(text.contains("macmosh-test-")); #expect(text.contains("Fixtures/status/linux.txt")); #expect(text.contains("Fixtures/host-install/commands.txt"))
    #expect(check.contains("\nshellcheck scripts/ci/linux-host-check.sh\n"))
}
@Test func theWorkflowRunsOnTheNamedRunnerWithALimit() throws {
    #expect(yml.contains("runs-on: ubuntu-24.04\n")); #expect(yml.contains("timeout-minutes: 20"))
    #expect(!yml.contains("paths:")); #expect(!yml.contains("secrets.")); #expect(!yml.contains("ubuntu-slim"))
    #expect(yml.contains("actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1"))
    #expect(!yml.contains("scripts/build-app.sh"))
}
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter LinuxHostCheckTests`.
- [ ] **Step 3: Write the script, the workflow and the `check.sh` line.** Then `shellcheck scripts/ci/linux-host-check.sh`.
- [ ] **Step 4: Gate(`LinuxHostCheckTests|ReleaseDiskImageTests|MenuBarPicturesTests`).**
- [ ] **Step 5: Commit** `CI: host-linux runs the script on Ubuntu 24.04 and compares its report with the app's fixture` / `Part of #<child 3>`. The coordinator pushes, reads the first run, and records each NOTE in PR 2's description before PR 2 merges (R3).

## PR 4: the kind in the app (design task 4)

Starting text: `chain-225-v-app.diff` (R1), joined with rule 5a and the third `OSSupport` caller.

### Task 4.1: `system` in the report and on the saved machine

**Files:** Modify `Sources/MacMoshKit/Host/HostStatus.swift` (fields `:155-179`, record switch `:250-307`, doc list `:29-46`), `Sources/MacMoshKit/Model/Workhorse.swift` (beside `ConnectionMode` `:3`; fields, init `:30-57`, decode `:62-83`), `Tests/MacMoshKitTests/Support/Samples.swift` (`Workhorse.sample` gains `system:`). Test: `HostStatusTests.swift`, new `Tests/MacMoshKitTests/WorkhorseSystemTests.swift`.

**Interfaces.** Produces `public enum MachineSystem { public static let darwin = "darwin"; public static let linux = "linux"; public static func isLinux(_ system: String?) -> Bool }`; `HostStatus.system: String?`, `HostStatus.systemID: String?`, `HostStatus.linger: HostStatus.Tri` (`.unknown` without the record), `static func isOSReleaseValue(_ value: String) -> Bool` (non-empty, only `0-9`, `a-z`, `.`, `_`, `-`); a server's `osVersion` that fails it becomes `""` once all lines are read; `Workhorse.system: String?` (init parameter `system: String? = nil` appended), `Workhorse.isLinux: Bool`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func theLinuxExampleSaysItsKind() throws {           // HostStatusTests
    let s = try HostStatus.parse(fixture("status/linux.txt"))
    #expect(s.system == "linux"); #expect(s.systemID == "ubuntu"); #expect(s.linger == .yes); #expect(s.osVersion == "24.04")
}
@Test func aMacReportWithoutTheRecordHasNoKind() throws { #expect(try HostStatus.parse(fixture("status/full.txt")).system == nil) }
@Test func anIDOrVersionWithOtherCharactersIsDropped()     // "system\tlinux\tUbuntu Linux" → systemID nil; "os\t24.04 LTS\tx86_64" + linux → osVersion ""; a Mac's "os\t27.3" unchanged
@Test func anUnknownKindIsSkipped()                         // "system\tbsd" → system nil
@Test func theOSLineMayComeBeforeOrAfterTheSystemLine()
@Test func aFileSavedBeforeTheFieldLoadsAsAMac()            // WorkhorseSystemTests: JSON without "system" → system nil, isLinux false
@Test func theKindIsSavedAndReadBack()                      // system "linux" round-trips; isLinux true
@Test func noKindIsNotWrittenAtAll()                        // encoded JSON has no "system" key when nil
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'HostStatusTests|WorkhorseSystemTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`HostStatusTests|WorkhorseSystemTests|ModelTests|WorkhorseStoreTests|LastDeskCommandTests`).**
- [ ] **Step 5: Commit** `The app reads a machine's kind from its report and saves it` / `Part of #<child 4>`.

### Task 4.2: the kind decides the state

**Files:** Modify `Sources/MacMoshKit/Status/StatusChecker.swift` (`CheckResult` `:4-31`, `copy` `:195-203`, `canUnlockOverSSH` `:209-211`, `absorb` `:214-237`), `Sources/MacMoshKit/Host/HostStatus.swift` (`OSSupport` `:18-24`, `canUnlockOverSSH` `:185-188`), `Sources/MacMoshKit/Status/StateResolver.swift` (`:59-95`). Test: `StatusCheckerTests.swift`, `StateResolverTests.swift`, `HostStatusTests.swift`.

**Interfaces.** Consumes Task 4.1. Produces `CheckResult.isLinux: Bool` (`MachineSystem.isLinux(status?.system ?? workhorse.system)`); `OSSupport.canUnlockOverSSH(osVersion: String?, arch: String?, system: String? = nil) -> Bool`, false for `linux`, all three callers passing their kind (`WorkhorseChecks.swift:181` passes `c.r.isLinux ? MachineSystem.linux : nil`); `copy` sets `w.system` only when the report has the record; `absorb` copies it (comment: "the eight fields"). Resolver, with `linux = MachineSystem.isLinux(report.system ?? workhorse.system)` where there is a report and `workhorse.isLinux` where there is none: rules 5 and 5a skipped; rule 6 `.notSetUp(.deskServerDown)` as on a Mac; rule 7 `.ready(signIns: true)`; rules 8 and 10 `.notSetUp(.notPaired)` instead of `.locked`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServerWithNobodyAtTheScreenIsReady()              // linux report, consoleUser nil, serverUp → .ready(signIns: true)
@Test func aServerWithAnotherAccountAtTheScreenIsNotWaiting() // consoleIsAnotherAccount, !serverUp → .notSetUp(.deskServerDown)
@Test func aServerIsNeverSignInsOff()                         // linux, signIns .unknown, serverUp → .ready(signIns: true)
@Test func aServerWhoseKeyIsRefusedIsNotPairedNotLocked()     // saved linux, rule 8 and rule 10 probes → .notSetUp(.notPaired)
@Test func aMacIsUnchanged()                                  // the same inputs without a kind give today's states
@Test func aServersKindIsSavedThroughAbsorb()                 // StatusCheckerTests: report system linux → store's workhorse.system == "linux"
@Test func aReportWithoutTheRecordLeavesASavedKindAlone()     // saved linux, report from full.txt → still "linux"
@Test func aServerCanNeverUnlockOverSSH() { #expect(!OSSupport.canUnlockOverSSH(osVersion: "26.04", arch: "arm64", system: "linux")) }
```
`StatusCheckerTests.savesOnlyTheReportsFields` (`:71-96`) gains `expected.system = nil` only if `full.txt` gains a `system` line (it does not in this plan).

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'StateResolverTests|StatusCheckerTests|HostStatusTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`StateResolverTests|StatusCheckerTests|HostStatusTests|ChecklistTests|RemovalTests`).**
- [ ] **Step 5: Commit** `A Linux server is Ready without a login window or sign-ins, and never Locked` / `Part of #<child 4>`.

### Task 4.3: facts and buttons for a server

**Files:** Modify `Sources/MacMoshKit/Format/StatusFormat.swift` (`summaryFacts` `:136-147`, `glanceCells` `:184-189`), `Sources/MacMoshKit/Board/ButtonRules.swift` (`forHeadline` `:62-66`). Test: `StatusFormatTests.swift`, `ButtonRulesTests.swift`.

**Interfaces.** Produces `StatusFormat.systemName(_ id: String?) -> String` (exact copy, design section 3: `nil` → `"Linux"`, `"ubuntu"` → `"Ubuntu"`, any other → itself). `summaryFacts` for a Linux report returns one fact, `"<systemName> <osVersion>"`, or the name alone with no version. `glanceCells` returns `[]` for a Linux report. `forHeadline` returns `[]` for `r.isLinux`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServersFactsAreItsSystemAndVersion() {
    #expect(StatusFormat.summaryFacts(linux(id: "ubuntu", version: "24.04")) == ["Ubuntu 24.04"])
    #expect(StatusFormat.summaryFacts(linux(id: "ubuntu", version: "")) == ["Ubuntu"])
    #expect(StatusFormat.summaryFacts(linux(id: nil, version: "24.04")) == ["Linux 24.04"])
    #expect(StatusFormat.summaryFacts(linux(id: "debian", version: "13")) == ["debian 13"])
}
@Test func aServerHasNoGlanceCells()
@Test func aReadyServerHasNoShareScreenLidOrRestart() { #expect(ButtonRules.forHeadline(readyLinux).isEmpty) }
@Test func aReadyMacKeepsItsButtons()   // a laptop report (`battery present`): Share screen, the lid switch, Restart…; a desktop: Share screen, Restart… (`ButtonRules.swift:62-66`, `lid` `:81`)
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'StatusFormatTests|ButtonRulesTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`StatusFormatTests|ButtonRulesTests|MenuModelTests|WindowPageTests|MenuStoredCopyTests`).**
- [ ] **Step 5: Commit** `A server's facts line reads its system and version, and it has none of a Mac's buttons` / `Part of #<child 4>`.

## PR 6: the checklist, Remove and the commands (design task 6)

Built on #470's shape (R12). Every new string is a `static let`, or a `static func <name>(name: String) -> String` when it names the machine, in a new `Sources/MacMoshKit/Format/LinuxWords.swift` (`public enum LinuxWords`), pinned by `LinuxWordsTests` with the draft texts of W4 to W21, so approval edits one file and one test.

### Task 6.1: six lines for a server

**Files:** Modify `Sources/MacMoshKit/Setup/Checklist.swift` (`CheckID` `:18-23`: append `lingerOn`), `Sources/MacMoshKit/Setup/WorkhorseChecks.swift` (`outcomes` `:69-74`; `tools` before `toolsRow`; `toolsFix` returns nil for a report whose `system` is `linux`), `Sources/MacMoshKit/Format/ChecklistFormat.swift` (`text` `:7-24`). Create `LinuxWords.swift`, `Tests/MacMoshKitTests/LinuxWordsTests.swift`, `Tests/MacMoshKitTests/LinuxChecklistTests.swift`. Modify `ChecklistTests.outcomesComeInTheDesignsOrder` (`:256-262`).

**Interfaces.** Consumes `CheckResult.isLinux`, `HostStatus.linger`. Produces `CheckID.lingerOn` (last case); `WorkhorseChecks.outcomes` returning, for `r.isLinux`, exactly `[remoteLoginOn, keyAccepted, toolsInstalled, hostScriptCurrent, deskServerAndSignIns, lingerOn]`: remote login (W4, `.atWorkhorse`, no step); key accepted as today; tools passes when `mosh-server` and `tmux` have paths, else `.passwordTab` with `.tab(["prepare", id, "--install-tools"])` (W5), never `toolsRow`; script `.keep` passes without `agentInstalled`, `.install`/`.replace` automatic (W6); desk server passes on `serverUp`, else `.automatic` (W7); linger `yes` passes, `no` fails with `.tab(["prepare", id, "--enable-linger"])`, `unknown` is `nil`/`.info` through the existing `unknown(…)` helper (W8), never `.automatic`. `ChecklistFormat.text(_ outcomes: [CheckOutcome], remoteHeading: String = "On the remote Mac:") -> String`; `prepare` passes `"On \(name):"` (W9) for a server.

- [ ] **Step 1: Write the failing tests** (`LinuxChecklistTests`)

```swift
@Test func aServerHasSixLinesInOrder() {
    #expect(outcomes(linuxReport).map(\.id) == [.remoteLoginOn, .keyAccepted, .toolsInstalled, .hostScriptCurrent, .deskServerAndSignIns, .lingerOn])
}
@Test func aServerNeverGetsHomebrewOrMacPrograms() {          // Review Focus 1; fixtures are Workhorse.sample(id: "shed", name: "Shed", system: "linux")
    for r in [linuxMissingTools(brewPath: "/home/linuxbrew/.linuxbrew/bin/brew", arch: "x86_64"),
              linuxMissingTools(brewPath: nil, arch: "arm64"), linuxMissingTools(brewPath: nil, arch: "aarch64")] {
        let o = outcome(.toolsInstalled, in: r)
        #expect(o.action == .tab(["prepare", "shed", "--install-tools"])); #expect(o.fix == .passwordTab)
        #expect(WorkhorseChecks.toolsFix(r.status!) == nil)
    }
}
@Test func aCurrentScriptPassesWithoutALoginAgent()          // .keep, agentInstalled false → passed true; no detail contains "login agent"
@Test func aServersDeskServerIsStartedAutomatically()       // serverUp false, consoleUser nil → fix .automatic
@Test(arguments: [(HostStatus.Tri.yes, true as Bool?), (.no, false), (.unknown, nil)])
func lingerPassesFailsOrIsUnknown(linger: HostStatus.Tri, passed: Bool?)   // and its fix is never .automatic
@Test func theHeadingNamesTheServer() { #expect(ChecklistFormat.text(o, remoteHeading: "On Shed:").contains("\nOn Shed:\n")) }
// ChecklistTests.outcomesComeInTheDesignsOrder: a Mac's ids == CheckID.allCases.filter { $0 != .lingerOn }
// LinuxWordsTests: each W4–W9 string equals its draft text in this plan's table
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'LinuxChecklistTests|ChecklistTests|LinuxWordsTests'`.
- [ ] **Step 3: Implement.** The Linux branch returns before `toolsRow`, `fits` and `toolsFix`'s Homebrew case.
- [ ] **Step 4: Gate(`LinuxChecklistTests|ChecklistTests|LinuxWordsTests|ToolsRowTests|ToolsFixTests|ChecklistOnePressTests`).**
- [ ] **Step 5: Commit** `The checklist has six lines for a Linux server and never offers it Homebrew` / `Part of #<child 6>`.

### Task 6.2: the fixes: desk server start, apt tab, linger tab

**Files:** Modify `Sources/MacMoshKit/Setup/Checklist.swift` (`fix` `.deskServerAndSignIns` case `:378-382`; beside `installHomebrew` `:536-562`), `Sources/MacMoshKit/Model/Workhorse.swift` (`lingerByMacMosh`), `Sources/macmosh/PrepareCommand.swift` (`:23-60`), `Tests/MacMoshKitTests/Support/Samples.swift` (`Workhorse.sample` gains `lingerByMacMosh:`). Test: `LinuxChecklistTests.swift`, `WorkhorseSystemTests.swift`, new `Tests/MacMoshHostTests/LinuxTabCommandTests.swift`.

**Interfaces.** Produces `Workhorse.lingerByMacMosh: Bool?` (`decodeIfPresent`; init parameter `lingerByMacMosh: Bool? = nil` after `system`); `Checklist.aptCommand: String` (W-cmd, exactly); `Checklist.sudoRefusedCode: Int32 = 90`; `Checklist.enableLingerCommand = "loginctl enable-linger"`; `public func installTools(for w: Workhorse, interactive: InteractiveRunner, ui: Interaction) async -> Int32` and `public func enableLinger(for w: Workhorse, interactive: InteractiveRunner, ui: Interaction) async -> Int32`, both shaped like `installHomebrew` (`Checklist.swift:536-562`: check, `cantVerify` guard, say the words, ask, `runAttached` with a tty). `installTools` says W11 in order (already installed: its own line, exit 0; not yes: today's `Nothing was installed.`), ends with W12 on 90, W13 on another non-zero code, and W11's success line on 0. `enableLinger` says W14 in order (not yes: `Nothing was changed.`), on 0 saves `lingerByMacMosh = true` through `store.update` and says W8's `Lingering is on.`, on non-zero leaves loginctl's own output and returns its code. Neither has a sentence about what an installer does; that line of `installHomebrew` is Homebrew's (R23). For a server the desk-server fix says W10 and sends `SSHInvocation.hostCommand(["start"])`; never `kickstartCommand`. `PrepareCommand` gains `--install-tools` and `--enable-linger` (help W20), joining the flags that run on their own (W21).

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServersDeskServerIsStartedWithTheScript()     // remote argv last == SSHInvocation.hostCommand(["start"]).joined; no call contains "launchctl kickstart"
@Test func aMacsDeskServerStillUsesTheLoginAgent()        // kickstartCommand as today
@Test func installToolsShowsTheCommandAndNeedsYes()       // ui said Checklist.aptCommand; "no" → no runAttached call
@Test func aRefusedSudoEndsWithTheSudoLine()              // runAttached returns 90 → last line == LinuxWords.sudoRefused(name: "Shed")
@Test func anotherAptFailureEndsWithTheExitCode()         // 100 → "ssh ended with exit code 100. tmux and mosh may not be installed; run this again to try once more."
@Test func lingerIsRecordedOnlyWhenItWorked()             // 0 → store's lingerByMacMosh == true; 1 → nil
@Test func aFileSavedBeforeLingerByMacMoshLoadsWithNone() // WorkhorseSystemTests
@Test func theTabCommandsSurviveEveryLoginShell()         // LinuxTabCommandTests (host target): aptCommand run by /bin/sh, /bin/zsh, /bin/bash, /bin/csh
                                                          // with stand-in id (-u → 1000), sudo (-v → exit 1) and apt-get on PATH: exit 90, apt-get never called
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'LinuxChecklistTests|WorkhorseSystemTests|LinuxTabCommandTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`LinuxChecklistTests|WorkhorseSystemTests|LinuxTabCommandTests|ChecklistTests|ChecklistOnePressTests|LinuxWordsTests`).**
- [ ] **Step 5: Commit** `A server's checklist starts its desk server with the script and installs tmux and mosh with apt in a tab` / `Part of #<child 6>`.

### Task 6.3: Remove and lingering

**Files:** Modify `Sources/MacMoshKit/Setup/Removal.swift` (`whatIsRemoved(from:report:)` `:29-34`, `remove` `:75-160`). Test: `RemovalTests.swift` (`RemovalFixture` in `Tests/MacMoshKitTests/Support/PowerSamples.swift:76-104`).

**Interfaces.** Produces `Removal.disableLingerFloor: String` (PR 2's merged script number, `"0.18.0"` expected), `static func lingerLeftOn(_ stdout: String) -> Bool` (a line exactly `linger on`). `whatIsRemoved(from:report:)` leaves out the login agent line for `w.isLinux`; the key line is dropped by value when the key isn't MacMosh's (`Removal.swift:104` today drops by index). For `w.isLinux && w.lingerByMacMosh == true`: the list's last sentence is W15 in place of `openDesksKeepRunning`; the uninstall arguments gain `--disable-linger` when `HostInstaller.isAtLeast(checked.reportedScriptVersion ?? "", disableLingerFloor)`; W16 is said when `lingerLeftOn` or when the script is older; with `--forget-only`, W17 and `  loginctl disable-linger` follow the power-change lines.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServersListHasNoLoginAgentLine()
@Test func theListDropsLinesByValue()                     // server + another key: no agent line, no key line, tools line kept when present
@Test func disableLingerGoesOnlyWithTheRecordAndANewScript() {
    // lingerByMacMosh true, script "0.18.0" → remote ends "uninstall --key <blob> --disable-linger"
    // lingerByMacMosh true, script "0.17.0" → no "--disable-linger"; ui said LinuxWords.lingerStillOn(name: "Shed")
    // lingerByMacMosh nil → no "--disable-linger"; ui said Removal.openDesksKeepRunning
}
@Test func aServerWithAnotherKeyStillTurnsLingerOff()    // remote ends "uninstall --keep-key --disable-linger"
@Test func aFailedUndoSaysTheCommand()                    // stdout "key-lines-removed\t1\nlinger on\n" → W16 said; removal still succeeds
@Test func forgetOnlyPrintsTheUndoCommand()               // no ssh call; W17 then "  loginctl disable-linger"
@Test func aMacsRemovalIsUnchanged()
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter RemovalTests`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`RemovalTests|LinuxWordsTests|RecoveryTests`).**
- [ ] **Step 5: Commit** `Remove turns off the lingering MacMosh turned on, and says so when it can't` / `Part of #<child 6>`.

### Task 6.4: the commands: refusals, JSON and `connect`

**Files:** Create `Sources/MacMoshKit/Setup/MachineKindRule.swift`, `Tests/MacMoshKitTests/MachineKindRuleTests.swift`. Modify `Sources/macmosh/ScreenCommand.swift`, `RestartCommand.swift`, `PowerCommand.swift`, `UnlockCommand.swift`, `PrepareCommand.swift`, `Sources/MacMoshKit/Format/StatusFormat.swift` (`StatusRow` `:292-315`, `ListRow` `:317-344`), `Sources/MacMoshKit/Connect/ConnectRunner.swift` (the install question, `:121-149`). Test: `StatusFormatTests.swift` (`jsonHasAStableShape` `:585`, `listJSONHasAStableShape` `:635`), `ConnectTests.swift`.

**Interfaces.** Produces `public enum MachineNeed: Sendable { case mac, linux }` and `public enum MachineKindRule { public static func refusal(_ w: Workhorse, needs: MachineNeed) -> String? }` (W18 for a server asked for a Mac's command, W19 for a Mac asked for a server's, nil otherwise). `screen`, `restart`, `power`, `unlock`, `prepare --install-homebrew` and `prepare --restart-desk-server` call it with `.mac`, `--install-tools` and `--enable-linger` with `.linux`, after `findForRecovery` and before any ssh call, ending with `ui.finish(2, reason: refusal)` and exit 2. JSON: `ListRow.system` and `StatusRow.system` (`"linux"`, else `"darwin"`), `StatusRow.systemID` (`String?`, encoded as `null` when nil) (R14). In `ConnectRunner.connect`, the "Install mosh now?" question is skipped when `check.isLinux` and the missing tool is the server's (`lacksMoshServer(check.status)`), so it says today's `<reason> Opening over ssh instead.` (open point 2). When it is this Mac's mosh that is missing, a server still gets the question: `applyAutomaticFixes` installs this Mac's mosh (`moshInstalled` is this Mac's check) and the server's `toolsInstalled` passes when its tools are there. `ConnectCommand.swift` is unchanged (R24).

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServerIsRefusedAMacsCommand() {
    #expect(MachineKindRule.refusal(.sample(name: "Shed", system: "linux"), needs: .mac) == "Shed runs Linux. This works only with a remote Mac.")
    #expect(MachineKindRule.refusal(.sample(name: "Shed"), needs: .linux) == "Shed is a Mac. This works only with a Linux server.")
    #expect(MachineKindRule.refusal(.sample(name: "Shed"), needs: .mac) == nil)
}
// StatusFormatTests.jsonHasAStableShape: keys == ["checkedAt", "desks", "hint", "homeReachable", "id", "name", "reason", "state", "system", "systemID"]
// StatusFormatTests.listJSONHasAStableShape: keys == ["homeAddress", "id", "lastSeen", "localName", "mainAddress", "mode", "name", "paired", "system", "user"]
@Test func aMacsJSONSaysDarwinAndNoSystemID()            // "system":"darwin", "systemID":null
@Test func aServerMissingMoshServerIsNotAskedToInstall() // ConnectTests: linux report without mosh-server, standardInputIsTerminal, installMosh given:
                                                         // ui never asked, installMosh never called; said "mosh-server isn't installed on Shed. Opening over ssh instead."
@Test func aServerStillOffersToInstallThisMacsMosh()     // linux report with mosh-server, findMosh nil: asked "… Install mosh now? [y/N] "
@Test func aMacMissingMoshServerIsStillAsked()           // today's behaviour
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'MachineKindRuleTests|StatusFormatTests|ConnectTests'`.
- [ ] **Step 3: Implement.** The `macmosh` target has no tests (`Package.swift:25-26`), so the rule lives in Kit and each command makes one call.
- [ ] **Step 4: Gate(`MachineKindRuleTests|StatusFormatTests|ConnectTests|ConnectTabTests|LinuxWordsTests`).**
- [ ] **Step 5: Commit** `macmosh refuses a Mac's commands for a server, and its JSON says each machine's kind` / `Part of #<child 6>`.

## PR 5: the pairing probe (design task 5)

### Task 5.1: the probe learns the kind; a Mac with no name stays unnamed

**Files:** Modify `Sources/MacMoshKit/Setup/Pairing.swift` (`:30`, `:114-128`, `computerName(from:)` `:272-279`), `Tests/MacMoshKitTests/Support/PairingSamples.swift:64`, `Tests/MacMoshKitTests/PairingTests.swift` (`:188`, `:215`), `Tests/MacMoshKitTests/Fixtures/host-install/commands.txt` (a `probe` line), `scripts/ci/linux-host-check.sh` (runs the `probe` line). Create `Tests/MacMoshHostTests/PairingProbeCommandTests.swift`. Starting text: #395 in `chain-225-v-app.diff`.

**Interfaces.** Consumes `MachineSystem`. Produces `Pairing.probeCommand` (exactly `/bin/sh -c 'uname -s; if [ "$(uname -s)" = Linux ]; then hostname; else scutil --get ComputerName; fi'`, R5); `computerNameCommand` stays `"scutil --get ComputerName"` for the failure message; `static func system(from stdout: String) -> String?`; `computerName(from:)` and `system(from:)` read the answer only when, after the control-character filter, at least two non-empty lines remain and the second-to-last is exactly `Darwin` or `Linux`; the name is the last line (first 64 characters). `pair` saves `system` when it is read, and leaves a saved kind alone when it is not.

- [ ] **Step 1: Write the failing tests**

```swift
@Test(arguments: [
    ("Darwin\nSpare MacBook Pro\n", "Spare MacBook Pro" as String?, "darwin" as String?),
    ("Linux\nshed\n", "shed", "linux"),
    ("Welcome to Den\nLinux\nshed\n", "shed", "linux"),
    ("Darwin\n", nil, nil),                       // scutil printed nothing: no longer named "Darwin"
    ("Spare MacBook Pro\n", nil, nil), ("", nil, nil), ("BSD\nshed\n", nil, nil)])
func theProbeAnswerGivesTheNameAndTheKind(answer: String, name: String?, system: String?) {
    #expect(Pairing.computerName(from: answer) == name); #expect(Pairing.system(from: answer) == system)
}
@Test func pairingSavesTheKind()                          // probeAnswer "Linux\nshed\n" → saved.system == "linux"
@Test func aFailingProbeStillSaysScutil()                 // failure message contains "running scutil --get ComputerName"
// PairingTests.pairMarksPairedOnlyAfterTheKeyWorks: #expect(probe.last == Pairing.probeCommand)
// PairingSamples default probe: FakeRunner.ok("Darwin\n" + PairingSamples.computerName + "\n")
// PairingProbeCommandTests (host): under /bin/sh, /bin/zsh, /bin/bash, /bin/csh, /bin/tcsh with stand-in uname/hostname/scutil:
//   Linux stand-in → stdout "Linux\nshed\n", exit 0; Darwin + scutil failing → exit non-zero
// HostInstallerTests.theContractFileHoldsTheCommandsTheAppSends: rows["probe"] == Pairing.probeCommand
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'PairingTests|PairingProbeCommandTests|HostInstallerTests'`.
- [ ] **Step 3: Implement**, and in `linux-host-check.sh` run the `probe` line under `/bin/sh` and `/bin/bash`: its output is `Linux` then `hostname`'s.
- [ ] **Step 4: Gate(`PairingTests|PairingProbeCommandTests|HostInstallerTests|LinuxHostCheckTests`).**
- [ ] **Step 5: Commit** `Pairing learns whether a machine is a Mac or a Linux server` / `Part of #<child 5>`.

## PR 7: words and the add control (design task 7)

Four tasks, one commit each, so open point 3's answer changes only Task 7.3.

### Task 7.1: `pair --linux`

**Files:** Modify `Sources/macmosh/PairCommand.swift` (flag; `chooseTarget` call `:24-27`; `:39`), `Sources/MacMoshKit/Setup/Pairing.swift` (`pair` `:85-110`, `chooseTarget` `:161-185`, `describe` `:282-292`), `LinuxWords.swift`. Test: `PairingTests.swift`, `LinuxWordsTests.swift`.

**Interfaces.** Produces `public enum PairingWording: Sendable { case mac, linuxServer }`; `pair(_:confirmedFingerprint:ui:wording: PairingWording = .mac)` (the three W23 sentences are said in `pair`, not `add`); `chooseTarget(ui:tailscale:currentUser:wording: PairingWording = .mac)`, which for `.linuxServer` lists no Tailscale device (the design's non-goal: "The person types the address") and asks W23's two questions; `describe(_:wording:)`. `PairCommand` gains `@Flag var linux = false` (help W23) and passes `.linuxServer` when it is set, or when the saved workhorse named is `isLinux`; with no target chosen it says W23's sentence in place of `:39`'s. The abstract and the argument's help stay as they are (R25). A Mac's words are unchanged.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aServersPairingTabNeverSaysRemoteMac()   // wording .linuxServer, the probe failing with authDenied: no ui line contains "remote Mac" or "that Mac"
@Test func aServersPickerListsNoTailscaleDevice()    // tailscale with two macOS peers, .linuxServer: asked "Server address: " then "User name on the server [alex]: "; nothing listed
@Test func aMacsPairingTabIsUnchanged()              // .mac: today's lines, the Tailscale list included
// LinuxWordsTests: each W23 string equals its draft text
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'PairingTests|LinuxWordsTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`PairingTests|LinuxWordsTests`).**
- [ ] **Step 5: Commit** `macmosh pair --linux pairs a server in a server's words` / `Part of #<child 7>`.

### Task 7.2: Add a Linux Server… in the menu, and a server sample

**Files:** Modify `Sources/MacMoshKit/Board/ButtonRules.swift` (`addAMac` `:170`), `Sources/MacMoshKit/Menu/MenuModel.swift` (`:139-142`, `:162`), `Sources/MacMoshKit/Menu/MenuLog.swift:87` (doc comment), `Sources/MacMoshKit/Menu/SampleMenu.swift`, `Tests/MacMoshKitTests/Support/MenuSamples.swift` (`everySampleInput`), `Tests/MacMoshKitTests/Fixtures/menu/every-sample-menu.txt` (regenerated), `.github/workflows/ci.yml:78`, `scripts/ci/drive-menu-bar.sh:401`. Test: `ButtonRulesTests.swift`, `MenuModelTests.swift`, `MenuLogTests.swift` (`:41`, `:286`, `:325`), `MenuStoredCopyTests.swift` (`:14-15`), `MenuBarPicturesTests.swift:20`.

**Interfaces.** Produces `ButtonRules.addALinuxServer = ActionButton(key: "addLinux", title: "Add a Linux Server…", action: .tab(["pair", "--linux"]))`, right after `addAMac` in both menu lists, so the empty menu has three lines: `menu refreshed: symbol=plus.circle workhorses=0 lines=3` in `MenuLog`'s comment, `MenuLogTests` and `ci.yml:78`. `SampleMenu.linuxServer = "linux-server"` (menu only; the window's row is the same row): `Attic` a Ready remote Mac and `Shed` a Ready server with desk `logs`, `192.168.1.20`, report `system linux ubuntu`, `os 24.04`; added to `everySampleInput()` (count 12) and to `drive-menu-bar.sh`'s `samples=` list and its pin, so the menu picture workflow draws the server's row for the owner (map-b D11).

- [ ] **Step 1: Write the failing tests**

```swift
@Test func addALinuxServerOpensThePairTabForAServer() { #expect(ButtonRules.addALinuxServer.action == .tab(["pair", "--linux"])) }
@Test func theAddControlsComeInOrder()   // MenuModelTests: empty menu and full menu: "Add a Linux Server…" right after "Add a Mac…"
// MenuLogTests :41, :286, :325: "… workhorses=0 lines=3"
// MenuStoredCopyTests: everySampleMenu().count == 12; stored.count == 12 + moreSampleMenus().count
// MenuBarPicturesTests: samples="… no-workhorses linux-server"
```

- [ ] **Step 2: Run and see them fail.** `swift test --filter 'ButtonRulesTests|MenuModelTests|MenuLogTests|MenuStoredCopyTests|MenuBarPicturesTests'`.
- [ ] **Step 3: Implement**; regenerate the stored menu copy the way `MenuStoredCopyTests` says.
- [ ] **Step 4: Gate(`ButtonRulesTests|MenuModelTests|MenuLogTests|MenuStoredCopyTests|MenuBarPicturesTests|MenuTreeTests|MenuMarkTests|MenuActionRunnerTests|MenuRefresherTests|SampleWindowTests`).**
- [ ] **Step 5: Commit** `Add a Linux Server… sits beside Add a Mac… in the menu` / `Part of #<child 7>`.

### Task 7.3: the window's Add a Linux Server (open point 3)

**Files:** Modify `Sources/MacMoshKit/Board/WindowPage.swift` (`WindowSelection` `:491`, `resolve` `:503-511`, `SidebarItem.list` `:540-545`, `AddMacPage` `:576-605`), `Sources/MacMoshApp/Window/MainWindow.swift` (`:57-58`, `:233`, `WindowMarks`), `Sources/MacMoshApp/Window/AddMacPageView.swift` (a page with no steps draws no step list), `scripts/ci/drive-window.sh` (`sidebar_sample` `:907-913`: the row `addLinux|Add a Linux Server…`; the Tab check `:707-739` is unchanged, it looks only for rows it names). Test: `WindowPageTests.swift`, `SampleWindowTests.swift` (`:75-78`). No `DriveWindow*Tests` pins the sidebar's rows today.

**Interfaces.** Produces `WindowSelection.addLinux`, `SidebarItem` `Add a Linux Server…` (symbol `plus`) right after `Add a Mac…`, and `AddMacPage.linuxServer` (heading, no intro, no steps, W26's sentence, `BoardButton(ButtonRules.addALinuxServer)`); `MainWindow` shows `AddMacPageView(page: .linuxServer, …)` for it, mark `sidebar.addLinux`. `SettingsWords.noWorkhorses` is unchanged.

- [ ] **Step 1: Write the failing tests**: the sidebar's spoken labels end `"Add a Mac…", "Add a Linux Server…", "Settings"`; `WindowSelection.resolve(.addLinux, …) == .addLinux`; `AddMacPage.linuxServer.lines == [W26]`; `AddMacPage.standard` unchanged.
- [ ] **Step 2: Run and see them fail.** `swift test --filter 'WindowPageTests|SampleWindowTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`WindowPageTests|SampleWindowTests|SettingsPageTests|BoardModelTests|DriveWindowBarsTests|DriveWindowEmptyTests|DriveWindowGoneTests|LinuxWordsTests`)**, then `shellcheck scripts/ci/drive-window.sh`.
- [ ] **Step 5: Commit** `The window adds a Linux server from its own sidebar row` / `Part of #<child 7>`.

### Task 7.4: the older sentences a server reaches

**Files:** Modify the sites below, each choosing its words by `w.isLinux` (a Mac's words unchanged): `Pairing.explain` `:199-237` (gains `wording: PairingWording = .mac`; `PairCommand` passes Task 7.1's); `Sources/MacMoshKit/Host/HostCommands.swift` (the "remote Mac" failures `:189-201`, `:213`; `noAnswer` `:167`, below); `Sources/MacMoshKit/Format/DeskFormat.swift:93-95`, `noWindowIDs` `:252-254` (gains `on w: Workhorse`; its caller `DeskFlow.swift:360`); `Sources/MacMoshKit/Board/WindowActionRunner.swift:382`, `:436`; `Sources/MacMoshKit/Setup/Removal.swift:152`; `Sources/MacMoshKit/Setup/WorkhorseChecks.swift:127`, `:156` (any left after Task 6.1); `Sources/macmosh/PrepareCommand.swift:8`, `:11`. Test: one test per file in its existing suite.

**Interfaces.** Consumes `Workhorse.isLinux`. Each sentence that names "the remote Mac" takes the machine's name for a server (W24). `HostCommands.noAnswer` stays a `static let` (a Mac's sentence, unchanged), because `WindowActionRunner` compares a failure with it to spot a timeout; a new `static func noAnswer(for w: Workhorse) -> String` gives a server's, `error(for:)` gains the workhorse, and the two comparisons use `noAnswer(for: w)` (R26).

- [ ] **Step 1: Write the failing tests**: for each site, `#expect(!text.contains("remote Mac"))` with a server workhorse named `Shed`, and `#expect(text == <today's text>)` with a Mac; `WindowActionRunnerTests`: a server's timeout still marks the line unsure.
- [ ] **Step 2: Run and see them fail.** `swift test --filter 'PairingTests|HostCommandsTests|DeskFormatWindowTests|RemovalTests|ChecklistTests|WindowActionRunnerTests'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Gate(`PairingTests|HostCommandsTests|DeskFormatWindowTests|RemovalTests|ChecklistTests|WindowActionRunnerTests|LinuxWordsTests`).**
- [ ] **Step 5: Commit** `A Linux server is never called a remote Mac` / `Part of #<child 7>`.

## PR 8: docs (design task 8)

### Task 8.1: the Linux page, the build log and the v1 line

**Files:** Create `docs/linux-servers.md`. Modify `docs/build-log.md` (one entry under `## Log`, `:41`, its time from `date`), `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:75` (one line for one line, R16). Test: none reads `docs/*.md` except `ReleaseRunbookTests`.

**Interfaces.** The page, in the style of `docs/lid-closed.md`: what a server needs (Ubuntu, tested on 24.04, any chip); adding one (Add a Linux Server…); tmux and mosh from apt through the checklist's tab, never Homebrew; universe for mosh on 22.04; lingering and what Remove does with it; mosh's UDP ports 60000 to 61000 and ufw ("ufw by default is initially disabled"), with `ufw`'s own page cited before any `ufw allow` line; a UTF-8 locale and `--server` (mosh's FAQ); the ssh connection setting when UDP is blocked; what does not work on a server (power, staying awake, restarts, updates, screen sharing, disk unlock). Every fact cites the design's source with today's date or says "unverified". The v1 line keeps "Linux or Windows" for the Mac you sit at and points to this page for servers. Then an `unslop` pass, compared with the draft sentence by sentence; any changed meaning is put back.

- [ ] **Step 1: Write the page and the two edits.**
- [ ] **Step 2: Gate(`ReleaseRunbookTests|MarketingPageTests|ScriptLinesTests`).** Expected: unchanged counts pass.
- [ ] **Step 3: Commit** `Docs: Linux servers, what they need and what MacMosh does on them` / `Part of #<child 8>`.

---

## For the owner: trying it on a real server

When: after a release that carries PRs 1 to 6. What it checks: what only a real server and a person can show (design, "Only a person … can check"). Install the way a user would: the in-app update, then the app's own pairing and checklist; no hand copy.

1. **Update MacMosh** on the Mac you sit at through its in-app update. Expect the release's version in Settings > About.
2. **Choose Add a Mac…** (or Add a Linux Server…, once PR 7 is out) and pair one Ubuntu server: address, user name, compare the fingerprint, type the password into ssh. Expect `Paired.`, then the server in the menu reading `Desk server is off` or Needs setting up.
3. **Choose Finish setting up…** Expect the tools line ✗ with `macmosh prepare <id> --install-tools`.
4. **Run that tab.** Expect the apt command, `Type yes to run it:`, then sudo's password prompt and apt's own question. Answer them. Expect apt to finish and the tab to end. If you sign in as root, expect no sudo prompt.
5. **Run Finish setting up… again.** Expect the script installed, the desk server started, and the lingering line: run its tab, type yes. Expect the server `Ready` with `Ubuntu 24.04` (or its release) on the facts line.
6. **Make a desk** with New desk…, open it, type something, close the tab. Expect it to open over mosh.
7. **Sign out of every ssh session to the server** and wait a minute; open the desk again. Expect what you typed to still be there.
8. **Restart the server.** Expect `Desk server is off` with Finish setting up…; choose it. Expect the desk back.
9. **Remove the server** (its page, Remove…). Expect the line that desks close at the last sign-out, then `MacMosh is off Shed.` Then on the server, `loginctl show-user $USER --property=Linger` prints `Linger=no`.
10. **Look at the menu and the window** with the server in them. Say what reads wrong.

If something's off:

- The apt tab ends `sudo on … refused`: the account can't use sudo, or the password was wrong; run the tab again, or install tmux and mosh another way, then Finish setting up….
- mosh says `Nothing received from the server on UDP port 60003`: UDP 60000 to 61000 is blocked (ufw or a router); allow it, or set the server's connection to ssh.
- mosh says it needs a UTF-8 locale: run `locale -a` on the server and say what it lists.
- The desk is gone after step 7: say whether step 5's lingering line was ✓.
- Anything else: say the step and what the window or the tab said.

## For the owner: making `host-linux` required

When an Agent Inbox row says `host-linux` has passed ten runs in a row on `main` (question 5 (a)):

1. Open the repository's branch rule for `main` on GitHub.
2. Add `host-linux` to the required checks, beside `check (macos-15)` and `check (macos-26)`.
3. Save. Expect the next pull request to show `host-linux` as required.

If something's off: if `host-linux` is not in the list, it has not run on a pull request since the rule page was opened; open a new pull request first.

## Self-review

**Spec coverage.** Why, What the person gets, Goals: Tasks 2.1 to 7.4. Non-goals and anti-goals: Rulings R7, R13; Task 4.2 (`aMacIsUnchanged`), 6.1 (linger never automatic), 2.1 to 2.4 (Darwin byte for byte). Constraints: Global Constraints. Section 1: Tasks 4.1, 4.2, 5.1. Section 2: Tasks 1.1, 2.1 to 2.4 (every row of its function table: `mm_console_user`, `mm_lock`, `mm_find_git`, `mm_server_children`, `mm_end_spare_shells`, `mm_first_window_shell`, `cmd_keep`, `cmd_desk_closed`, `cmd_install_agent` in 1.1 and 2.1; `mm_require_server`, `cmd_start`, `cmd_restart_server` in 2.2; `cmd_status` in 2.3; `mm_remove_authorized_key` in 1.1 and 2.1; `cmd_uninstall` in 2.4). Section 3: `OSSupport`, `StateResolver` 4.2; `summaryFacts`, `ButtonRules` 4.3; `WorkhorseChecks`, `applyAutomaticFixes` 6.1, 6.2; Remove 6.3; CLI 6.4; Connecting: the owner's section steps 6 and the "if something's off" list, plus Task 3.2's `locale -a`. Section 4: Tasks 6.2 (sudo, other exit), 2.2 (systemd-run), 6.3 (disable-linger), owner's section (UDP, locale, lock, half install). Section 5: Task 4.1 (old saved files), 4.2 (old report keeps saved kind), 2.3 (`system darwin` only). How it is tested: Tasks 2.1 to 2.4 (LinuxBranchTests), 3.1, 3.2, 4.1 to 6.4, the owner's section. Work table: row 0 R2; rows 1 to 8 PRs 1 to 8. Questions: Spec line and R10, R18, R19.

**Step scan.** No step says "handle" or "as needed"; each code step names its signature and the values the design fixes; the bodies given are the design's algorithms (`mm_linux_start_server`, `mm_os_release_value`, the probe rule) and exact copy.

**Type consistency.** `MachineSystem.isLinux(_:)`, `Workhorse.system`, `Workhorse.isLinux`, `CheckResult.isLinux`, `HostStatus.system`, `systemID`, `linger`, `Workhorse.lingerByMacMosh`, `CheckID.lingerOn`, `Checklist.aptCommand`, `installTools`, `enableLinger`, `Removal.disableLingerFloor`, `lingerLeftOn`, `MachineKindRule.refusal(_:needs:)`, `LinuxWords`, `Pairing.probeCommand`, `system(from:)`, `PairingWording`, `ButtonRules.addALinuxServer`, `WindowSelection.addLinux`, `AddMacPage.linuxServer`, `HostCommands.noAnswer(for:)` are each defined once and used with the same names after.

**Proportion.** About 720 lines for a change of several thousand lines of code and tests; the code blocks are test names and assertions.
