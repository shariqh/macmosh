# Linux servers next to remote Macs (#225): design

Written on 14 December 2026. Approved on 15 December 2026: questions 2 to 5 are answered (a). Question 1 stands at (a), any Ubuntu release on any chip, tested on the runners' 24.04.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C
and takes parts from the others. Each pull request built from it says "Part of #N", where N is its own child
issue under #225.

## Why

The owner asked on 1 December 2026, "sooner than later" (issue #225): "being able to mosh into linux devices
as well? i have a few ubuntu servers hanging out here that i'd like to manage via macmosh".

The issue itself says "mosh, ssh and tmux all run on Linux" and that what is Mac-only is "the script and the
app's idea of a remote machine". It lists the macOS tools the script calls: `launchctl`, `pmset`, `fdesetup`,
`sw_vers`, `scutil`, `defaults`, the BSD form of `stat`, and `brew`. That mosh and tmux are in Ubuntu's archive
is in sources 2 and 3. The app's states, checklist, buttons and words all assume a Mac.

The issue's own suggestions, which this draft follows:

- Start with "the Ubuntu release the owner's servers run, and nothing else until that works".
- "Manage" means "desks only (open, new, rename, the list and their state), not power, updates or restarts".
- First, at little cost and with the owner's go-ahead, run the script by hand on one of his servers "to list
  exactly what breaks".

The issue's done-when: "a person can add an Ubuntu server, see whether it is ready, and open, make and rename
desks on it from the menu and the window, with the script's tests passing on Linux." This draft meets all of
it except the last clause as written; question 5 asks the owner to accept a substitute.

## What the person gets

They add an Ubuntu server the way they add a remote Mac: an address, a user name, the password typed once
into ssh. MacMosh finds out from the server itself that it runs Linux. Nobody is asked "Mac or Linux?".

Once it is ready, the server sits in the menu and the window next to the remote Macs. Its desks open, are
made, renamed and closed exactly as on a Mac. The Mac-only controls (Share screen, the lid switch, Restart…,
Unlock disk…, Log in…) are not there for it.

The menu, approximately (the real layout is the menu's own):

```
Attic                     Ready
  api                     2 windows
Shed                      Ready
  logs                    1 window
  New desk…
```

The window's facts line for the server reads its system and version instead of the Mac's power facts:

```
Shed   Ready   Ubuntu 24.04
```

After the server restarts, its desk server is down, so it reads Needs setting up with Finish setting up…,
as a remote Mac does when its desk server is down. That starts the desk server and brings back every desk
marked to reopen.

Setting it up, approximately:

```
$ macmosh prepare shed --fix
Shed
  ✓ Remote login
  ✓ MacMosh's key is accepted
  ✗ tmux and mosh            opens a tab: sudo apt-get install tmux mosh
  ✓ MacMosh's script         X.Y.Z
  ✗ Desk server              starts it
  ✗ Desks stay after you sign out   opens a tab: loginctl enable-linger, after you type yes
```

The tools tab asks for the person's password through `sudo`, typed into ssh as today. MacMosh never sees or
stores it. If `sudo` refuses, the tab ends with one line, approximately: "sudo on Shed refused. If this account
can't use sudo, ask whoever runs Shed to install tmux and mosh."

The commands that only make sense on a Mac refuse a server with one line, for example:

```
$ macmosh screen shed
Shed runs Linux. This works only with a remote Mac.
```

What a Linux machine is called, and what the add control says, is the owner's choice (question 3). The
sketches above leave the words as they are today.

## Goals, non-goals and anti-goals

**Goals**

- Pair an Ubuntu server, with its kind learned at pairing and confirmed by every status report.
- A state that fits a server: Ready, Can't reach it, Can't verify it, Not paired, Needs setting up.
- The desk commands (new, open, rename, windows, remove, the list) work on the server from the menu, the
  window and `macmosh`.
- `prepare` shows only the checks a server has, and installs tmux and mosh with apt in a password tab.
- Desks survive the person signing out of the server.
- Every macOS command in the script stays byte for byte, so the existing macOS host suites prove nothing
  changed for a remote Mac.
- The script's Linux side runs on GitHub's Ubuntu runners against the real tools.

**Non-goals (later, each its own issue if wanted)**

- Power, staying awake, battery, restarts, updates, screen sharing, disk unlock and the home-address fallback
  for servers.
- A firewall check or fix. MacMosh never runs `ufw`; the docs say what mosh needs.
- Starting the desk server at boot with a systemd unit. After a restart, Finish setting up… starts it (or
  opening a permanent desk does).
- Linux peers in the Tailscale picker: the `os` value Tailscale reports for Linux is unverified. The person
  types the address.
- Other Linux systems. On one, desks may work, but nothing is promised and nothing is tested.
- The app itself on Linux, and the full MacMoshHostTests suite on Linux.

**Anti-goals (this must not happen)**

- A remote Mac behaving differently in any way. The only change in a Mac's report is one new record that
  older apps ignore. The one deliberate difference at pairing is a fix: a Mac whose `scutil` prints nothing
  is no longer named "Darwin" or after a start-up file's line (section 1).
- Anything with `sudo`, or any change to a security setting, running on its own. Linger is not automatic
  unless the owner says so (question 4).
- Calling an Ubuntu server a "remote Mac" in any new sentence.
- Help sentences or new words for the normal case in the app.

## Constraints

**The project's rules**

- No third-party dependencies. This draft reads rule 1 as allowing a Linux server's own system tools (apt,
  systemd, `loginctl`) the way it allows the tools macOS ships; the owner confirms that reading in question
  4. tmux and mosh are the product's two exceptions. Nothing new is installed on the Mac you sit at.
- Words: "remote Mac" stays for Macs. Proposal, for the owner to settle in question 1: "Apple silicon only"
  covers the Mac app and remote Macs, and a server may be x86_64.
- Interface: fewer words, standard controls, a message only when something is wrong.
- Placeholders only: Shed, Den, alex, 192.168.1.20 and `X.Y.Z` in everything committed.
- Outside facts cited: see Sources. What could not be confirmed is marked unverified.
- Tests never touch real data: temporary `MACMOSH_HOME`, socket and `os-release` file.
- One issue, one branch, one pull request: every task below gets its own child issue under #225.

**Working rules that bind this design**

- Install the way a user would: the script reaches a server through the app's own install path
  (`HostInstaller`), never a hand copy. The sitting in task 0 is the one exception, by the issue's own
  wording, and it uses a folder and a desk server socket of its own.
- Focused runs include the repository-rule suites `AppBundleTests` and `ReleaseScriptRulesTests`.
- A wait loop in CI or a worker has a time limit.

**Earlier decisions**

- Linux was a v1 non-goal: "Linux or Windows, on either side."
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:75`). Task 8 amends that line after #252 merges.
- "Only the login agent starts that server. A tmux server started from the login session can read the
  keychain; one started from an ssh connection can't." (same file, `:283`). The reason is the macOS login
  keychain; it does not exist on a server, so on Linux the script starts the server itself.
- `attach` "never starts the server itself. If the server is down it asks macOS to run the login agent again"
  (same file, `:284`). Unchanged on a Mac.
- The script's shell: "`#!/bin/bash`, bash 3.2 features only, clean under shellcheck"
  (`docs/superpowers/plans/2026-11-19-macmosh-v1.md:75`). Kept: the same file must also run under bash 5.x.
- The report: "A reader skips lines before the header, ignores record types it doesn't know, and rejects a
  report with no `end` line." (`docs/superpowers/plans/2026-11-19-macmosh-v1.md:168`). New records fit inside
  protocol 1. The reader's `default: break   // a record type from a later version` is at
  `Sources/MacMoshKit/Host/HostStatus.swift:245-246`.
- "The login agent's file is not rewritten. If a later script needs a different agent file, that version's
  own design has to say how it gets there" (`docs/superpowers/specs/2026-12-06-remote-script-update-design.md:93`).
  This design says: on Linux there is no agent file at all, and on a Mac nothing changes.
- "File names, saved-data keys, log lines and code names keep the word" `workhorse`
  (`docs/superpowers/specs/2026-11-27-remote-mac-wording-design.md:14`). The new saved fields are `system`
  and `lingerByMacMosh`.
- The checklist's safety rule: "a fix that changes power, sharing or security settings, or closes desks, is
  never `.automatic`" (`Sources/MacMoshKit/Setup/WorkhorseChecks.swift:15-17`). Linger runs a person's
  processes from boot without a login, so this draft treats it as such a setting.
- The host tests' harness "always puts a stand-in `launchctl` first" (`docs/build-log.md:90`); the Linux
  stand-ins follow the same pattern.

**Code facts that shape the design**

- `scripts/check.sh:19-20` fails when `host/macmosh-host` and `Sources/MacMoshKit/Host/HostScriptSource.swift`
  differ; `:38-39` runs shellcheck.
- `mm_lock` and `mm_remove_authorized_key` call `/usr/bin/stat` by absolute path
  (`host/macmosh-host:534`, `:2095`), so a PATH stand-in cannot reach them. The Darwin branch keeps the
  absolute path; the Linux branch calls plain `stat`, which a stand-in can replace.
- `mm_find_git` treats `/usr/bin/git` as Apple's placeholder and requires `xcode-select -p`
  (`host/macmosh-host:699-701`). On Linux that would reject the real git, so `desk-new --clone` needs a branch.
- `cmd_start` (`host/macmosh-host:130-157`) reopens every definition marked reopen, not only permanent ones
  (`mm_reopen_pass`, `:495`), and the script already has a `start` subcommand that runs it (`main`).
- `ButtonRules.desks` lists a closed definition only when it is permanent (`ButtonRules.swift:137-141`), so
  while the desk server is down a reopen desk that is not permanent is not in the menu.
- `cmd_uninstall` removes MacMosh's key from `authorized_keys` before anything else (`host/macmosh-host:2138-2141`),
  and Remove runs it in one batch ssh that signs in with that key (`Removal.swift:88-91`). No later ssh call
  of Remove can sign in.
- Pairing's key check runs `scutil --get ComputerName` (`Sources/MacMoshKit/Setup/Pairing.swift:29`) and
  throws `keyNotAccepted` when it fails (`:113-115`). Today an Ubuntu server cannot be paired at all.
- `Pairing.computerName(from:)` takes the last non-empty line (`Pairing.swift:254-261`).
- `OSSupport.canUnlockOverSSH` takes only a version and a chip (`Sources/MacMoshKit/Host/HostStatus.swift:18-23`)
  and has two callers: `HostStatus.canUnlockOverSSH` (`HostStatus.swift:131-134`) and
  `Workhorse.canUnlockOverSSH` (`StatusChecker.swift:209-211`). It refuses any chip but `arm64`. A 64-bit ARM
  Linux server probably reports `aarch64` (unverified), which it already refuses, but nothing guarantees that.
- `StatusChecker.copy` (`StatusChecker.swift:195`) changes only the in-memory result. What is saved is decided
  by `WorkhorseStore.absorb`, which copies exactly seven named fields (`StatusChecker.swift:218-229`).
  `StateResolver.resolve` is called with the original workhorse, not the updated one (`:108`).
- `Workhorse` decodes every optional field with `decodeIfPresent` (`Sources/MacMoshKit/Model/Workhorse.swift:62-83`);
  there is no custom `encode`, so an older app drops a field it doesn't know when it saves.
- Changing the script's bytes without raising `MACMOSH_HOST_VERSION` (`host/macmosh-host:7`) makes
  `HostInstaller.decide` answer `.keep` (`HostInstaller.swift:103-114`), so a remote Mac would keep the old file.
- Pull request #252 changes 46 files. The ones this work could touch are
  `MenuModel.swift`, `SettingsPage.swift`, `SampleWindow.swift`, `MainWindow.swift`, `AppSettings.swift`,
  `.github/workflows/ci.yml`, `Tests/MacMoshKitTests/ModelTests.swift` and
  `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`. The file list under "The work" keeps every task
  but 7 and task 8's spec line out of them.

**Outside facts that bind** (each quoted in Sources)

- mosh is installed on Ubuntu with `sudo apt-get install mosh`. It is in main on 24.04 and 26.04 and in
  universe on 22.04. tmux ranges from 3.2a (22.04) to 3.6a (26.04).
- mosh uses "a UDP port between 60000 and 61000", and "both sides of the connection will need to show a UTF-8
  locale".
- Ubuntu's firewall tool is ufw, and "ufw by default is initially disabled".
- A new Ubuntu user's login shell "Defaults to /bin/bash". Ubuntu's bash is 5.1 to 5.3.
- GNU `stat -f` means file-system status; GNU formats go with `-c`. `%U`, `%Y` and `%a` replace the BSD
  `%Su`, `%m` and `%Lp`.
- procps `ps`: `-A` means "Select all processes"; on macOS, `-A` also covers all users' processes. What procps
  does with `-axo` is unverified, and so is what it prints as the terminal of a process that has none.
- The version comes from `VERSION_ID` in `/etc/os-release`, and the system from `ID`, "A lower-case string (no
  spaces or other characters outside of 0–9, a–z, ".", "_" and "-")". Values may be quoted, and "/etc/os-release
  takes precedence over /usr/lib/os-release", which is read only "if it is missing".
- Whether a tmux server survives logout depends on logind. Ubuntu's `logind.conf` page says
  `KillUserProcesses=` "Defaults to "no"", but Ubuntu's `systemd-run` page calls `yes` "the default". With
  lingering, "a user manager is spawned for the user at boot and kept around after logouts", and "users can
  enable lingering for themselves: $ loginctl enable-linger".
- `uname -s` printing exactly `Darwin` on a Mac and `Linux` on Ubuntu, and `id -un` printing the user name, are
  unverified; the runner job and the task 0 sitting pin both before the parser relies on them.
- GitHub's `ubuntu-22.04`, `ubuntu-24.04` and `ubuntu-26.04` runners run with passwordless sudo and do not
  list tmux or mosh; `ubuntu-slim` is an unprivileged container.

## Approaches

Three were considered.

| | A: smallest | B: best experience | C: least risk (recommended) |
|---|---|---|---|
| What lands | Desks on Ubuntu in one pull request | Desks plus battery, home address, firewall fix, locale check, symbols per kind, Tailscale Linux peers | Desks on Ubuntu, in eight pull requests that each merge on their own |
| Mac side | Changes `ps -axo` to `ps -A -o` on Macs too | Shared edits | Every macOS command byte for byte, behind helpers that land first with no behaviour change |
| Tools | Named only, never installed | apt and ufw in a password tab | apt in a password tab |
| Linger | Turned on silently inside `install-agent`, never undone | An automatic fix, undone by Remove | A checklist line; this draft adds the undo and keeps it out of `.automatic` |
| Words | Keeps "remote Mac" for a server | "Add a Mac or server…" | Mac wording untouched; the server's words are the owner's choice |
| Proof on Linux | A bash smoke job on one runner | A bash smoke job | A contract check on the runners, against the fixture the app's tests parse, plus the real install and update commands |
| #252 overlap | None | Touches its files without saying so | Wording task waits for #252 |

A is smaller but works against the issue: the tools are not installed, the
server is called a Mac, and linger runs as a silent automatic change. B is the nicest to use, but it adds
work the issue did not ask for, each piece needing its own source, and it makes a security-type change
automatic. C keeps the Mac safe, splits the work into pieces that can merge before the whole is ready, and proves the most on real Ubuntu.

Taken from A: branching `mm_console_user` itself; `OSSupport` false for Linux; no headline buttons and no
Mac facts for a server; the CLI commands that only fit a Mac; the hand sitting first; `window-new` in the
runner check.

Taken from B: child issues per pull request; the kind learned at pairing as well as from the report; the
apt password tab and its "can't use sudo" ending; linger recorded so Remove undoes it; a plain tmux start when
`systemd-run` is missing or fails; pointing to the existing ssh connection mode when UDP is blocked.

## The design

### 1. The kind of machine

- **At pairing.** The key check (`Pairing.computerNameCommand`, `Pairing.swift:29`) becomes
  `uname -s; if [ "$(uname -s)" = Linux ]; then hostname; else scutil --get ComputerName; fi`. `hostname` runs
  only on Linux. On a Mac the probe still ends with `scutil --get ComputerName`, so a failing `scutil` still
  fails the probe and pairing still ends in `keyNotAccepted`, as today (that an `if` returns the status of the
  command it ran last is unverified; the macOS host suites check it).
  After the existing control-character filter, `computerName(from:)` and a new `system(from:)` read the output
  only when at least two non-empty lines remain and the second-to-last is exactly `Darwin` or `Linux` (a shell
  start-up file may print first). The name is then the last line and the system is that word. Anything else
  gives no name and no kind, and no kind means a Mac, as today. So a `scutil` that prints nothing no longer
  names a Mac "Darwin". The failure message (`:114`) names a short constant equal to today's
  `scutil --get ComputerName`, so a Mac's message does not change. Pairing's `store.update`
  (`Pairing.swift:120-124`) saves the kind into `system`.
- **Saved.** `Workhorse` gains `system: String?`, decoded with `decodeIfPresent`. `nil` and `darwin` mean a
  Mac; `linux` means a server. Old saved files decode unchanged. The `os-release` ID is not saved:
  `StatusFormat.summaryFacts` reads only a report (`StatusFormat.swift:128`), so with no report there is no
  facts line for a Mac either.
- **Reported.** Both systems' reports gain one record, `system<TAB>darwin` or `system<TAB>linux<TAB><ID>`.
  `HostStatus` gains `system: String?` and `systemID: String?`, both `nil` when the record is missing. The app
  accepts an ID or a version only when it is made of the characters the os-release page allows (0–9, a–z,
  ".", "_" and "-"); anything else counts as missing.
- **Which wins.** The kind is `report.system ?? workhorse.system`, and `nil` there means a Mac.
  `StatusChecker.copy` sets `w.system` only when the report has the record, so a report from an older script
  never overwrites the `linux` learned at pairing. `WorkhorseStore.absorb` gains `saved.system = learned.system`
  (its comment's "seven fields" becomes eight). Because `StateResolver.resolve` gets the original workhorse
  (`StatusChecker.swift:108`), rules 5 to 7, which have a report, read `report.system ?? workhorse.system`,
  and rules 8 to 11, which don't, read `workhorse.system`. StatusCheckerTests cover both: a report with
  `system linux` is saved through `absorb`, and a report without the record leaves a saved `linux` alone.

### 2. The host script (`host/macmosh-host`, re-embedded into `HostScriptSource.swift`)

**Structure.** One switch, set once near the top: `MM_OS=$(uname -s)`. A new section right after `mm_tmux`
(`:30`) holds the helpers below and the Linux-only functions (`mm_linger`, `mm_os_release_value`,
`mm_linux_start_server`). Every other Linux behaviour is an inline `if [ "$MM_OS" = Linux ]; then … else
<the old lines> fi` inside the function that has it, with the Darwin side textually unchanged. No function is
defined twice. The functions that get a branch:

| Function | Linux branch |
|---|---|
| `mm_console_user` (`:64-71`) | prints `id -un` |
| `mm_lock` (`:530`) | `mm_stat_mtime` |
| `mm_require_server` (`:562`) | skips the console test and the kickstart; runs `cmd_start`; exits 5 with today's text if the server is still down |
| `mm_find_git` (`:692`) | skips the `xcode-select` gate |
| `mm_server_children` (`:1285`) | `mm_ps_all` |
| `mm_end_spare_shells` (`:1294`) | reads the terminal through `mm_ps_tty` |
| `mm_first_window_shell` (`:1859`), `cmd_keep` (`:1875`) | `mm_default_shell` |
| `cmd_start` (`:130`) | its `start-server` line goes through `mm_start_server_process` |
| `cmd_desk_closed` (`:1036`) | skips the console test at `:1095` |
| `cmd_install_agent` (`:1987`) | writes nothing and exits 0 |
| `cmd_restart_server` (`:2041`) | skips the console test at `:2052`; its `mm_require_server` starts the server again |
| `mm_remove_authorized_key` (`:2077`) | `mm_stat_mode` |
| `cmd_uninstall` (`:2106`) | accepts `--disable-linger`; skips `launchctl` and the plist (see Remove) |
| `cmd_status` (`:2461`) | the Linux records below |

**Helpers, Darwin byte for byte (task 1, no behaviour change).** Each Mac call site goes through a helper
whose Darwin branch is the exact old line:

| Helper | Darwin (unchanged) | Linux |
|---|---|---|
| `mm_stat_mtime` | `/usr/bin/stat -f %m` (`:534`) | `stat -c %Y` |
| `mm_stat_mode` | `/usr/bin/stat -f %Lp` (`:2095`) | `stat -c %a` |
| `mm_ps_all` | `ps -axo pid=,ppid=` (`:1291`) | `ps -A -o pid=,ppid=` |
| `mm_ps_tty` | `ps -o tty= -p "$pid"` (`:1307`) | the same, with a lone `?` printed as `??` |
| `mm_default_shell` | `/bin/zsh` (`:1864`, `:1930`) | `/bin/bash` |
| `mm_start_server_process` | `mm_tmux -f "$MACMOSH_HOME/tmux.conf" start-server >/dev/null 2>&1` (`:141`) | `mm_linux_start_server` |
| git placeholder check | `xcode-select -p` gate (`:699-701`) | skipped |

`mm_console_user`'s `stat -f %Su` (`:66`) needs no helper, because its Linux branch doesn't call `stat`.

`mm_ps_tty` matters because `mm_end_spare_shells` treats only `??` as "no terminal" and sends `kill -HUP` to
anything else (`:1307-1313`). procps probably prints `?` for a process with no terminal (unverified: the ps
page, source 11, does not say). Without the helper, the Linux script would hang up the server's hook jobs, which this
code leaves alone. LinuxBranchTests cover it with a stand-in `ps`, and the runner job pins the real output
before task 2 is written.

**The console user.** On Linux, `mm_console_user` prints `id -un`, for the report's `console` record
(`:2515`) only. The three places that test it for emptiness (`mm_require_server` `:566`, `desk-closed`
`:1095`, `restart-server` `:2052`) skip that test on Linux, so an empty `id -un` (a user with no name entry,
unverified how common) can't make a server say "Nobody is logged in at this Mac's screen". On Linux,
`desk-closed` still checks that the server is the same one (`:1100`), which catches a server that has just gone.

**Starting the desk server.** On Linux, `mm_require_server` (and through it `restart-server`) start the server
with `cmd_start`, and the app's desk-server fix runs `macmosh-host start`. Only the `start-server` line of
`cmd_start` changes; `mm_set_hook` and `mm_reopen_desks` follow unchanged, so every desk marked to reopen comes
back. `mm_linux_start_server` is:

1. If `mm_linger` prints `yes` and `command -v systemd-run` finds it, run
   `systemd-run --user --scope --quiet -- "$(command -v tmux)" -u -L "$MACMOSH_SOCKET" -f "$MACMOSH_HOME/tmux.conf" start-server`
   (`mm_tmux` is a shell function, so `systemd-run` is given the tmux file itself). Lingering is read again
   each time the server starts.
2. If that step is skipped, fails, or leaves `mm_server_up` false, run the Darwin line: a plain start.

Whether `systemd-run --scope` returns once the tmux client exits, and whether a user bus is there over a
plain ssh login, are unverified; the runner job and the sitting check both. The scope is used only with
lingering on, because without lingering "user@.service and all services underneath it are terminated" at the
last logout, which would kill desks a plain start keeps under `KillUserProcesses=no`. How tmux 3.4's own
systemd cgroup support for panes interacts with this is unverified; the sitting checks it.

**The login agent.** On Linux, `install-agent` writes nothing and exits 0, so `HostInstaller.install`
(`HostInstaller.swift:25-27`) works unchanged.

**The status report on Linux** (still protocol 1):

- `os`: `VERSION_ID` and `uname -m`.
- `system`: `linux` and the `ID`.
- Both come from `mm_os_release_value`, which reads `${MACMOSH_OS_RELEASE:-/etc/os-release}` (the variable is
  for tests), or `/usr/lib/os-release` only when that file is missing. It never runs the file: awk takes the
  first `KEY=` line, strips one pair of matching outer quotes, drops one level of backslashes, and the value
  goes through `mm_clean`. A missing key prints an empty field. The app checks the characters (section 1).
- `console`: the ssh user. `server`: as today.
- `linger`: `yes`, `no` or `unknown`, from `mm_linger`. Its starting point is
  `loginctl show-user "$(id -un)" --property=Linger --value` (with no user, `show-user` shows "properties of the
  manager"); any other output or a failure prints `unknown`. The runner job pins the real output before the
  parser is written.
- Tool records for tmux and mosh-server, without `brew`.
- Desks, windows and definitions as today.
- Left out: `signins`, `filevault`, `authrestart`, `power`, `battery`, `home`, `firewall`, `screensharing`,
  `agent`.

The `PATH` line (`:14`) keeps appending `/opt/homebrew/bin` and `/usr/local/bin` after the server's own
`PATH`, so the system's tools still come first.

**The version.** Task 1 raises `MACMOSH_HOST_VERSION` to the next patch version, so every remote Mac takes the
refactored script through the normal update path and two different scripts never carry one number. Task 2
raises it again.

### 3. The app

- **`OSSupport.canUnlockOverSSH`** gains a `system` parameter and is false for `linux`. `HostStatus` passes
  its report's `system`; `Workhorse.canUnlockOverSSH` passes the saved one.
- **`StateResolver`** on Linux (the kind as in section 1):
  - Rule 5 is skipped, not left to a non-empty `console`.
  - Rule 6 (desk server down) gives `.notSetUp(.deskServerDown)`, as on a Mac (`StateResolver.swift:65`). So a
    server whose script is installed but whose tmux is missing, or that has just restarted, reads Needs
    setting up, and Finish setting up… appears. Opening a desk in that state would fail with "The desk server
    didn't start." (`host/macmosh-host:584-586`), so Ready would be wrong.
  - Rule 7 gives `.ready(signIns: true)`: sign-ins do not apply to a server, so it never reads "Ready,
    sign-ins off". The resolver decides this, and the script never claims a keychain check it didn't run.
  - Rules 8 and 10 (a refused key) give Not paired, never Locked.
- **`StatusFormat.summaryFacts`** on Linux returns only the system and version, such as "Ubuntu 24.04". The
  system name comes from a table: `ubuntu` gives "Ubuntu"; any other accepted ID is shown as it is; no ID gives
  "Linux" (the os-release page: "If not set, a default of "ID=linux" may be used"). No version leaves only the
  name. No sign-ins, power, lid or battery facts.
- **`ButtonRules.forHeadline`** gives a server none of Share screen, the lid switch or Restart…; `forState`
  never meets Locked or Waiting for login for one.
- **`WorkhorseChecks.outcomes`** on Linux has six lines, with existing check IDs where the meaning is the same:
  1. Remote login (`remoteLoginOn`). The same test. Today's detail and step name a Mac setting
     (`WorkhorseChecks.swift:68`, `:77-81`); for a server the detail names the machine and no step is offered,
     because what restarts ssh depends on the server. The title's words come with question 3.
  2. MacMosh's key is accepted (`keyAccepted`), as today.
  3. tmux and mosh (`toolsInstalled`). Passes when the report's `tmux` and `mosh-server` tool records have a
     path. Fix: a password tab, `macmosh prepare shed --install-tools`. The new flag joins the flags that run
     on their own (`PrepareCommand.swift:23-36`). The remote command, run with `-t`:
     `if [ "$(id -u)" = 0 ]; then apt-get update && apt-get install tmux mosh; else sudo -v || exit 90; sudo apt-get update && sudo apt-get install tmux mosh; fi`.
     A root login needs no `sudo`. There is no `-y`: apt's own question shows what it will install
     (unverified; the sitting checks it). `runAttached` returns only an exit code (`Checklist.swift:338-343`),
     so the rule is: exit 90, which only `sudo -v` failing produces, ends the tab with the "sudo refused" line,
     which covers both a wrong password and an account that can't use `sudo`. Any other code ends it as the
     Homebrew tab does, with apt's own output above. That apt-get never exits 90 is unverified; the sitting
     checks it. Never Homebrew.
  4. MacMosh's script (`hostScriptCurrent`). `.keep` passes without `agentInstalled`, and the messages leave
     out "login agent". `.install` and `.replace` stay automatic, as for a Mac.
  5. Desk server (`deskServerAndSignIns`, without sign-ins on a server). Passes when the report says `server up`.
     Its automatic fix runs `macmosh-host start` (below). While tmux is missing it fails with exit 5, and the
     line stays ✗ next to line 3.
  6. Desks stay after you sign out (a new `CheckID.lingerOn`, added last so the existing JSON names keep their
     meaning). Passes on `yes`, fails on `no`. `unknown` gives a result of `nil` with `.info`, as the existing
     `unknown(…)` helper does (`WorkhorseChecks.swift:61`). Fix: a tab, `macmosh prepare shed --enable-linger`,
     that asks the person to type yes, then runs `loginctl enable-linger` (no `sudo` needed, per
     `systemd-run`'s page). On exit 0 the app saves `lingerByMacMosh = true` on the workhorse, a new
     `Bool?` field decoded with `decodeIfPresent`. Never `.automatic`.
- **`Checklist.applyAutomaticFixes`** never sends `launchctl kickstart` (`Checklist.swift:117`, `:250-253`)
  to a server. For `deskServerAndSignIns` on a server it sends `SSHInvocation.hostCommand(["start"])` instead,
  with a progress line that leaves out "through its login agent".
- **Remove.**
  - When `lingerByMacMosh` is true, Remove sends `uninstall --key <blob> --disable-linger`. On Linux,
    `cmd_uninstall` removes the key first, as today, then the files, then runs `loginctl disable-linger`, all
    inside the same ssh call; a later call could not sign in, because the key is gone. The key stays first, so
    a failed key removal still touches nothing. If `disable-linger` fails, the script still exits 0 and prints
    `linger on`; Remove then shows one line with the command to run on the server. On success it says
    nothing. A script older than task 2's version rejects the unknown option (`mm_usage_error`, `:2116`), so
    Remove sends it only to a script whose report version knows it, and otherwise shows the same line.
  - With lingering turned off, the server's user manager and the desks under it end at the last sign-out
    (source 15). So for a server with `lingerByMacMosh`, Remove's list replaces "Desks that are open keep
    running until you close them." (`Removal.swift:26`, said at `:72`) with a line saying the open desks close
    when the last sign-in to Shed ends (words with question 3). A server where lingering was on before MacMosh
    keeps today's sentence and lingering. The sitting confirms which desks actually end.
  - On a server, the list leaves out the login agent line (`Removal.swift:15-22`).
  - `--forget-only` changes nothing on the server, so lingering stays. For a server with `lingerByMacMosh`, the
    undo command `loginctl disable-linger` is printed under a sentence, as the power changes are
    (`Removal.swift:102-105`).
  - RemovalTests check that the option is sent only with the record and a script that knows it.
    LinuxBranchTests check that `cmd_uninstall` removes the key before a stand-in `loginctl` runs, and that a
    failing stand-in still exits 0 and prints `linger on`.
- **CLI.** `screen`, `restart`, `power`, `unlock`, `prepare --install-homebrew` and `prepare
  --restart-desk-server` refuse a Linux machine with one line and exit 2, before any ssh call. `prepare
  --install-tools` and `prepare --enable-linger` refuse a Mac the same way. `list --json` and `status --json`
  gain `"system"` (`"darwin"` or `"linux"`, with no kind giving `"darwin"`), and `status --json` also gains
  `"systemID"` when the report has one, so a program reading `osVersion: "24.04"` can tell it is not macOS.
- **Connecting.** `ConnectPlanner`'s `--server` PATH (`ConnectPlanner.swift:71`) already starts with the
  remote `$PATH`. Whether an ssh login's PATH holds the folder where apt puts `mosh-server` is unverified; the
  sitting checks it. The app sets the deciding locale variable to `en_US.UTF-8` on the Mac you sit at
  (`ConnectPlanner.swift:79`, `:105-112`) when it has no UTF-8 locale, and mosh passes it on. mosh's FAQ says
  "If en_US.UTF-8 does not exist on the remote server, you can replace this with a UTF-8 locale that does
  exist", and "the local and remote machines will need different locale names". Whether stock Ubuntu Server
  has `en_US.UTF-8` is unverified. This round leaves the `--server` string as it is; the runner job and the
  sitting run `locale -a`, and if a stock server lacks it, a follow-up child issue sets a locale the server
  lists. If UDP is blocked, the person can switch the server's connection to ssh, a setting that already
  exists (`Workhorse.swift:3`).

### 4. What happens on failure

| Failure | What the person sees |
|---|---|
| `sudo -v` refused, wrong password or no sudo right | The tab's last line, "sudo on Shed refused…", says who can install tmux and mosh. The check passes once they exist. |
| The account is root | No `sudo`; apt runs as the user (unverified; the sitting checks it if the owner signs in as root). |
| Another apt or dpkg run holds the lock (unverified) | apt's own error in the tab. The line stays ✗; running the tab again later installs. |
| The install is cut off halfway (unverified) | The line stays ✗ until tmux and mosh exist. Running the tab again shows apt's own message about the half-done install; the sitting checks what it says. |
| mosh missing on 22.04 because universe is off (unverified) | apt's own error in the tab. The docs page names universe. |
| tmux missing, or the server just restarted | Needs setting up. Finish setting up… starts the desk server once tmux is there. |
| `enable-linger` refused | The tab shows `loginctl`'s error. The line stays ✗ and desks may close at sign-out. |
| `disable-linger` fails at Remove | One line with the command to run on the server. MacMosh is still off it. |
| `systemd-run --user` missing or failing | A plain start. Desks still work while someone is signed in, or if `KillUserProcesses` is `no`. |
| mosh's UDP ports blocked (ufw on, or a router) | mosh's own error; its FAQ quotes "Nothing received from the server on UDP port 60003". The docs say to allow UDP 60000-61000 or use the ssh connection setting. |
| No UTF-8 locale on the server, or no `en_US.UTF-8` (unverified for stock Ubuntu Server) | mosh's "mosh requires a UTF-8 locale" message. The docs page covers it. |
| A different host key | As today: no fix runs and no tab opens. |

### 5. Older versions on either side

- **Older app, new script, remote Mac.** The only change is the `system darwin` record, which the older reader
  skips (`HostStatus.swift:245-246`). Nothing else differs.
- **Older app, Ubuntu server.** It cannot pair one: its probe is `scutil --get ComputerName`, a macOS tool by
  the issue's own list, so on Ubuntu it is expected to fail (unverified; the runner job runs
  `command -v scutil pmset`) and pairing throws `keyNotAccepted`.
- **A server paired by the new app, then the app downgraded.** The older app drops `system` and
  `lingerByMacMosh` when it saves, and treats the server as a Mac.
  - With the desk server down, it shows Needs setting up; its fix is the `launchctl` kickstart, which does
    nothing on a server. Opening a permanent desk works, because the new script starts the server itself.
  - With the desk server up, the Linux report has no `signins` record, so the older app reads `.unknown` and
    resolves `.ready(signIns: false)` (`StateResolver.swift:67`): "Ready, sign-ins off" with Fix…. Fix… runs
    `prepare --restart-desk-server`, which runs `restart-server --yes` and closes every desk
    (`ButtonRules.swift:28-30`, `Checklist.swift:284-305`), after the person types restart.
  - It also shows Share screen and Restart… (`ButtonRules.swift:62-66`). Restart… runs `sudo shutdown -r now`
    (`Recovery.swift:35`), which would restart the server, after a typed word and the person's own password.
  - On `prepare --fix` it reinstalls the script each time because `agent` is missing, which is harmless
    because `install-agent` does nothing on Linux. Its power fixes are password tabs, which fail because
    `pmset` is a macOS tool (unverified on Ubuntu; the runner job checks it).
  - Back on the new app, the kind comes back from the next report, but `lingerByMacMosh` does not: Remove then
    treats lingering as on before MacMosh and leaves it on.
  - This draft proposes accepting these, because each one that closes desks or restarts needs a typed word,
    and a downgrade is rare. The other way, the Linux report printing `signins ok`, would have the script claim
    a keychain check it never ran. The owner confirms at review.
- **New app, older script on a server** (only possible after a hand copy). No `system` record, so
  `HostStatus.system` is `nil` and the saved kind from pairing decides; `copy` doesn't overwrite it. The script
  check sees an older version and replaces it automatically.
- **New script, older tmux (3.2a on 22.04).** The script already handles tmux before 3.3 for session ids
  (`host/macmosh-host:350-352`). Whether everything else works on 3.2a is unverified; the 22.04 runner shows it.

## How it is tested

| Part | Proved by |
|---|---|
| Task 1 helpers change nothing on a Mac | The existing MacMoshHostTests suites, unchanged, on `macos-15` and `macos-26` |
| The Linux branch, its records, no `launchctl`, no plist, `restart-server` with no console, the GNU `stat` and `ps` forms, `?` as no terminal, the `os-release` parsing, the uninstall order | New `LinuxBranchTests` in MacMoshHostTests, with stand-in `uname`, `stat`, `ps`, `systemd-run`, `loginctl` and `hostname` first on PATH, and `MACMOSH_OS_RELEASE` pointing at a temporary file. It runs real tmux on macOS, so it does not prove GNU behaviour |
| The script on real Ubuntu, GNU tools and bash 5.x | A new `host-linux` job in its own workflow file, running `scripts/ci/linux-host-check.sh` (plain bash, temporary `MACMOSH_HOME` and socket, a 20-minute job limit) after `sudo apt-get install tmux mosh` |
| The outside facts the parser relies on | The same job prints and checks `uname -s`, `uname -m`, `id -un`, `ps -o tty=` of a process with no terminal, `loginctl show-user "$(id -un)" --property=Linger --value`, `locale -a`, the `ID` and `VERSION_ID` of `/etc/os-release`, and `command -v scutil pmset`, before task 2's parser is written |
| The report the app parses is what Linux prints | The same job compares the record types with `Tests/MacMoshKitTests/Fixtures/status/linux.txt`, the fixture the Kit tests parse (a contract check) |
| The install and update commands | The job runs, under `/bin/sh`, the strings in `Tests/MacMoshKitTests/Fixtures/host-install/commands.txt`. A new HostInstallerTests case checks that file against `HostInstaller.copyCommand` and `updateCommand(token:byteCount:)` with a fixed token and size, so the two can't drift |
| Parsing, resolver rules, the saved kind, checks, buttons, facts, pairing, Remove, the CLI refusals and JSON, `OSSupport`, old saved files | MacMoshKitTests: HostStatusTests, StatusCheckerTests, StateResolverTests, ChecklistTests, ButtonRulesTests, StatusFormatTests, PairingTests (empty output, a start-up file that prints a line, a failing `scutil`), RemovalTests, a new WorkhorseSystemTests file for the `Workhorse` decode, plus the repository-rule suites `AppBundleTests` and `ReleaseScriptRulesTests` |

The runner job runs desk-new, desk-rename, window-new, window-name, `attach --dry-run`, desk-remove, start and
status. It tries `loginctl enable-linger` and a sign-out test only if the runner allows them (unverified);
otherwise the sitting covers them. Whether it becomes a required check, and who changes that setting, is
question 5. It never runs on `ubuntu-slim`.

**Only a person (or the agent over ssh, with the owner's go-ahead) can check, on one of the owner's servers:**

- desks surviving sign-out, with and without lingering, and which desks end after Remove turns lingering off;
- the desk server coming back with Finish setting up… after a restart;
- the apt tab with a real password, apt's own question, and (if he signs in as root) a root login;
- that `mosh-server` is found through the `--server` PATH of a real ssh login (the runner can't show it
  without an `ssh localhost`, which is unverified there);
- a mosh connection from the Mac you sit at, `locale -a` and the UTF-8 locale, and the UDP ports;
- how the server row looks in the menu and the window (the owner's eyes).

## The work

Each task is its own child issue and pull request, "Part of #N" for its child issue. Each can merge on its
own, with two limits on what is released. Task 5 makes a server pairable, and until task 6 the checklist reads a
server's report as a Mac's (the keychain sentence with the restart tab, Homebrew's installer, "macOS" in the
first line), so task 5 is released together with task 6. The app tasks (4 and 5) are released after task 2: an
app without it installs a script with no Linux branch on a paired server. Nothing else a user sees changes
until task 6.

| # | Task | Size | Before the owner decides? |
|---|---|---|---|
| 0 | The sitting: the script with its own `MACMOSH_HOME` and `MACMOSH_SOCKET` on one Ubuntu server, desk commands by hand, a list of what breaks, then the clean-up | S | No: needs his go-ahead (question 2) |
| 1 | Script helpers with Darwin byte for byte; no Linux behaviour; the version raised; re-embed | S | Yes |
| 2 | The Linux branch, the new records, `uninstall --disable-linger`, `LinuxBranchTests`; re-embed; the version raised | M | Yes |
| 3 | The `host-linux` runner job, the contract fixtures and the pinned outside facts, starting on `ubuntu-24.04` | M | Yes; more releases after question 1 |
| 4 | `system` in `HostStatus` and `Workhorse`, `copy`, `absorb`, resolver rules, `OSSupport`, `summaryFacts`, `ButtonRules` | M | Yes |
| 5 | Pairing probe, `system(from:)` and the name rule | S | Yes |
| 6 | Checklist lines for a server: the apt tab, the desk-server start, the linger line, Remove and linger, the CLI refusals and JSON | M | No: waits for question 4, and on question 3 for its interim wording |
| 7 | Words and the add control, after #252 merges | M | No: waits for question 3 and #252 |
| 8 | Docs: a Linux page (install, UDP 60000-61000, ufw, UTF-8 locale, universe on 22.04), a build-log entry; an unslop pass, compared with the draft. The v1 non-goal at `:75` is amended after #252 merges | S | No: waits for question 3 |

Files each task touches (none of #252's, except task 7 and task 8's spec line, which wait for it):

- 0: a new sitting record under `docs/sittings/`. On the server: `MACMOSH_HOME` and `MACMOSH_SOCKET` set to
  names of its own (for example `~/.macmosh-sitting` and `macmosh-sitting`), so a later real install never
  shares its desk server. Clean-up: kill that socket's tmux server by name, and move the folder aside (no `rm`).
- 1: `host/macmosh-host`, `Sources/MacMoshKit/Host/HostScriptSource.swift`.
- 2: the same two, a new `Tests/MacMoshHostTests/LinuxBranchTests.swift`, and stand-ins beside the existing ones
  in `Tests/MacMoshHostTests/Support/`.
- 3: a new `.github/workflows/host-linux.yml` (not `ci.yml`), a new `scripts/ci/linux-host-check.sh`, new
  `Tests/MacMoshKitTests/Fixtures/status/linux.txt` and `Tests/MacMoshKitTests/Fixtures/host-install/commands.txt`,
  `HostInstallerTests.swift`, `HostStatusTests.swift`.
- 4: `HostStatus.swift`, `Workhorse.swift`, `StatusChecker.swift`, `StateResolver.swift`, `StatusFormat.swift`,
  `ButtonRules.swift`, and their tests; the `Workhorse` decode tests go in a new `WorkhorseSystemTests.swift`,
  not `ModelTests.swift`.
- 5: `Pairing.swift`, `PairingTests.swift`.
- 6: `WorkhorseChecks.swift`, `Checklist.swift`, `Removal.swift`, `Workhorse.swift` (`lingerByMacMosh`),
  `Sources/macmosh/` (`PrepareCommand.swift`, `ScreenCommand.swift`, `RestartCommand.swift`, `PowerCommand.swift`,
  `UnlockCommand.swift`, `ListCommand.swift`, `StatusCommand.swift`), `ChecklistTests.swift`, `RemovalTests.swift`.
- 7: the words, including `Pairing.swift:97` and `:105`, `WorkhorseChecks.swift:77` and `HostCommands.swift:153-196`,
  and the add control in #252's files.
- 8: a new Linux page under `docs/`, `docs/build-log.md`; after #252, the v1 spec's `:75`.

Order: 0 and 1 first, then 2 and 3, then 4 and 5, then 6, then 7 and 8. Together: L.

## Questions for the owner

1. Which servers first? (a) the Ubuntu release your servers run, on any chip Ubuntu supports (so x86_64 too,
   reading "Apple silicon only" as covering the app and remote Macs), plus 24.04 on the runners (recommended);
   (b) 22.04, 24.04 and 26.04 on the runners, any chip; (c) only the release your servers run, and arm64
   servers only.
2. May the agent run the script by hand over ssh on one of your servers first (task 0), and with which
   account? (a) yes, desk commands only, with its own folder and socket, as the account you name (say if it is
   root) (recommended); (b) yes, after the runner job is green; (c) no, runners only.
3. What is an Ubuntu machine called, and how is it added? (a) "Linux server", with "Add a Mac…" kept and "Add a
   Linux Server…" beside it (recommended); (b) "remote machine" for both, with one "Add a Machine…"; (c) "Add
   a Mac or Server…" with one flow. And until task 7 lands: may task 6 ship with the machine's own name in its
   new sentences, while older sentences (`Pairing.swift:97`, `:105`, `WorkhorseChecks.swift:77`,
   `HostCommands.swift:153-196`) still say "remote Mac" to a server (recommended), or does task 6 wait?
4. How does lingering get turned on? (a) a tab where the person types yes, recorded so Remove undoes it
   (recommended); (b) an automatic fix, also undone by Remove; (c) the docs only. This also confirms the reading
   of rule 1 that the apt tab and the linger line rest on: a Linux server's own system tools (apt, systemd,
   `loginctl`) are allowed, the way the tools macOS ships are.
5. The issue's "script's tests passing on Linux": (a) accept the runner contract check as that (recommended);
   (b) also plan a split of MacMoshHostTests so it builds on Linux Swift; (c) hold the issue open until (b) is
   done. And may `host-linux` become a required check after ten green runs in a row? (a) yes, you change the
   branch setting yourself when an Agent Inbox row says it is ready (recommended); (b) yes, you approve on that
   row and the agent changes it; (c) it stays optional.

Proposed in this draft, for the owner to confirm or overrule at review (not asked separately):

- The Linux report does not print `signins`, and the older-app outcomes in section 5 are accepted.
- A server whose desk server is down reads Needs setting up, as a Mac does, with Finish setting up… starting it.
- A root login is supported: the apt tab skips `sudo` when `id -u` is 0.

## Sources

All pages were read on 14 December 2026, and the quotations and data below were checked again against the
live pages that evening. The two local runs (sources 8 and 11) were made on macOS 27.3 on 14 December 2026.

1. Ubuntu release cycle: for "Ubuntu 26.04 LTS", "Released: Apr 2026" and "Standard security maintenance May
   2031"; for "Ubuntu 24.04 LTS", "Released: Apr 2024" and "Standard security maintenance May 2029"; for
   "Ubuntu 22.04 LTS", "Released: Apr 2022" and "Standard security maintenance May 2027".
   https://ubuntu.com/about/release-cycle
2. tmux in the Ubuntu archive (data from Launchpad's API, not a quotation). In the answer's `entries`, the
   published `tmux` sources with the fields `distro_series_link`, `pocket`, `component_name` and
   `source_package_version` include jammy, Updates, main, 3.2a-4ubuntu0.4; noble, Updates, main, 3.4-1ubuntu0.3;
   and resolute, Updates, main, 3.6a-2ubuntu0.3.
   https://api.launchpad.net/1.0/ubuntu/+archive/primary?ws.op=getPublishedSources&source_name=tmux&exact_match=true&status=Published
3. mosh in the Ubuntu archive (data from the same API, not a quotation). The published `mosh` sources, with
   the same fields, include jammy, Release, universe, 1.3.2-2.1ubuntu1; noble, Release, main, 1.4.0-1ubuntu3;
   and resolute, Release, main, 1.4.0-1ubuntu5.
   https://api.launchpad.net/1.0/ubuntu/+archive/primary?ws.op=getPublishedSources&source_name=mosh&exact_match=true&status=Published
   That the binary packages are named `tmux` and `mosh` is unverified beyond mosh's own install line (source 4).
4. mosh's install line: "Ubuntu 12.04 and later $ sudo apt-get install mosh". https://mosh.org/
5. mosh's needs: "start a connection on a UDP port between 60000 and 61000"; "both sides of the connection
   will need to show a UTF-8 locale"; its FAQ names the error "mosh requires a UTF-8 locale."; on locales,
   "If en_US.UTF-8 does not exist on the remote server, you can replace this with a UTF-8 locale that does
   exist" and "It is possible that the local and remote machines will need different locale names"; on UDP,
   "What does the message "Nothing received from the server on UDP port 60003" mean?". https://mosh.org/
6. Ubuntu's firewall: "The default firewall configuration tool for Ubuntu is ufw"; "ufw by default is
   initially disabled". https://documentation.ubuntu.com/server/how-to/security/firewalls/
7. Ubuntu's bash (rows of a search result, not a quotation). The package search lists bash 5.1-6ubuntu1.1
   for jammy (22.04LTS) and jammy-updates, 5.2.21-2ubuntu4 for noble (24.04LTS) and 5.3-2ubuntu1 for resolute
   (26.04LTS). (5.3-3ubuntu1 is the row for stonking, 26.10.)
   https://packages.ubuntu.com/search?keywords=bash&searchon=names&exact=1&suite=all&section=all
8. macOS bash: `/bin/bash --version` on macOS 27.3 printed "GNU bash, version 3.2.57(1)-release
   (arm64-apple-darwin26)" (a local run on 14 December 2026, not a vendor page).
9. New users' shell: "DSHELL The login shell to be used for all new users. Defaults to /bin/bash".
   https://manpages.ubuntu.com/manpages/noble/en/man5/adduser.conf.5.html
10. GNU stat: `-f` is "--file-system display file system status instead of file status"; formats go with
    "-c --format=FORMAT"; "%U user name of owner", "%Y time of last data modification, seconds since Epoch",
    "%a permission bits in octal". https://manpages.ubuntu.com/manpages/noble/en/man1/stat.1.html
11. procps ps: `-A` "Select all processes. Identical to -e"; "Commands options such as ps -aux are not
    recommended as it is a confusion of two different standards".
    https://manpages.ubuntu.com/manpages/noble/en/man1/ps.1.html. macOS ps: "-A Display information about
    other users' processes, including those without controlling terminals" (`man 1 ps` on macOS 27.3,
    read 14 December 2026).
12. os-release: "ID= A lower-case string (no spaces or other characters outside of 0–9, a–z, ".", "_" and "-")
    identifying the operating system"; "If not set, a default of "ID=linux" may be used"; "VERSION_ID= A
    lower-case string (mostly numeric, no spaces or other characters outside of 0–9, a–z, ".", "_" and "-")
    identifying the operating system version"; "Variable assignment values must be enclosed in double or single
    quotes if they include spaces"; "Shell special characters ("$", quotes, backslash, backtick) must be escaped
    with backslashes"; "The file /etc/os-release takes precedence over /usr/lib/os-release. Applications should
    check for the former, and exclusively use its data if it exists, and only fall back to /usr/lib/os-release
    if it is missing." https://manpages.ubuntu.com/manpages/noble/en/man5/os-release.5.html
13. hostname: "-I … Display all network addresses of the host" (cited for `hostname` existing on Ubuntu).
    https://manpages.ubuntu.com/manpages/noble/en/man1/hostname.1.html
14. logind.conf: `KillUserProcesses=` "Defaults to "no""; "Note that setting KillUserProcesses=yes will break
    tools like screen(1) and tmux(1), unless they are moved out of the session scope".
    https://manpages.ubuntu.com/manpages/noble/en/man5/logind.conf.5.html
15. systemd-run: "If KillUserProcesses=yes is configured in logind.conf(5), the default, the session scope will
    be terminated when the user logs out of that session"; "After the user logs out of the last session,
    user@.service and all services underneath it are terminated. This behavior is the default, when
    "lingering" is not enabled for that user"; "In the default configuration, users can enable lingering for
    themselves: $ loginctl enable-linger"; "--quiet , -q Suppresses additional informational output while
    running". https://manpages.ubuntu.com/manpages/noble/en/man1/systemd-run.1.html.
    Sources 14 and 15 disagree on the default; Ubuntu's build rules returned HTTP 403. Unverified.
16. loginctl: "enable-linger [USER…], disable-linger [USER…] Enable/disable user lingering for one or more
    users. If enabled for a specific user, a user manager is spawned for the user at boot and kept around
    after logouts."; "show-user [ USER … ] Show properties of one or more users or the manager itself. If no
    argument is specified, properties of the manager will be shown."; "--value When showing session/user/seat
    properties, only print the value, and skip the property name and " = "."
    https://www.freedesktop.org/software/systemd/man/latest/loginctl.html (Ubuntu's own copy returned 503
    twice). The exact output for the `Linger` property is unverified.
17. tmux changes: 3.4 "Add support for spawning panes in separate cgroups with systemd and a configure flag
    (--disable-cgroups) to turn off". https://raw.githubusercontent.com/tmux/tmux/master/CHANGES. Debian's
    3.4-1 builds "--enable-utempter --enable-systemd --enable-sixel"
    (https://salsa.debian.org/debian/tmux/-/raw/debian/3.4-1/debian/rules); Ubuntu's flags are unverified.
18. Runner labels: "`ubuntu-latest` or `ubuntu-26.04`", "`ubuntu-24.04`", "`ubuntu-22.04`", "`ubuntu-slim`".
    https://raw.githubusercontent.com/actions/runner-images/main/README.md. Images, one page each: "26.04.1
    LTS … Bash 5.3.9(1)-release"
    (https://raw.githubusercontent.com/actions/runner-images/main/images/ubuntu/Ubuntu2604-Readme.md),
    "24.04.5 LTS … Bash 5.2.21(1)-release"
    (https://raw.githubusercontent.com/actions/runner-images/main/images/ubuntu/Ubuntu2404-Readme.md) and
    "22.04.5 LTS … Bash 5.1.16(1)-release"
    (https://raw.githubusercontent.com/actions/runner-images/main/images/ubuntu/Ubuntu2204-Readme.md). None of
    the three lists tmux or mosh.
19. Runner privileges: "The Linux and macOS virtual machines both run using passwordless sudo"; `ubuntu-slim`
    "runs in unprivileged mode".
    https://docs.github.com/en/actions/reference/runners/github-hosted-runners

**Unverified, and where each gets settled:** the logind default (the sitting); `uname -s`, `uname -m`, `id -un`,
the `Linger` value of `loginctl show-user`, the `os-release` `ID` value, procps's terminal column for a process
with none, `locale -a`, and `scutil` and `pmset` being absent on Ubuntu (the runner job, before the parser);
procps with `-axo` (avoided: Linux uses `-A -o`); whether `systemd-run --user --scope` works and returns over a
plain ssh or mosh login (the runner job and the sitting); tmux 3.4 cgroups with a scope (the sitting); where
apt puts `mosh-server` and whether an ssh login's PATH holds it (the sitting); apt's own question, its exit
codes, a held lock and a cut-off install, and a root login (the sitting); whether universe is on by default on
22.04 (the sitting, if 22.04 is chosen); the Tailscale `os` value for Linux (left out); the `ufw allow` syntax
for a port range (MacMosh never runs it; the docs page cites ufw's own page before naming it); whether mawk is
Ubuntu's `awk` and how GNU `mktemp` treats a path template (the runner job runs the real script).
