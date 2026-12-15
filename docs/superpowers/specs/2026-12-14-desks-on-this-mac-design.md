# Desks on the Mac you sit at (#136): design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every question.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends
C and takes parts from the others. A pull request built from it says "Part of #136".

## Why

The owner asked for this on 24 November 2026. Issue #136's body quotes him: "i think this would be a good tool
to manage terminal session on your current machine too so we can backlog that. i'm always losing tabs so this
would be great."

The issue says what is wanted. The Mac the app runs on can have desks too. They are named terminal sessions
that keep running when their tab is closed. They are listed in the menu and the main window like a remote
Mac's, and a click goes to the tab or opens one.

Today every desk lives on a remote Mac and is reached over ssh. Nothing in the app runs tmux on the Mac you
sit at: outside the embedded host script, no Swift file under `Sources` starts tmux (searched at 03ee659).

## What the person gets

One checkbox in Settings, under the "This Mac" section that already holds the terminal choice
(`Sources/MacMoshKit/Board/SettingsPage.swift:67`). It is off until the person ticks it. Its label is
question 5(c).

```
Settings
  This Mac
    Terminal              [ (the existing choice) ▾ ]
    [x] Desks on this Mac
```

Then "This Mac" appears in the menu and the window as a block like a remote Mac's. It has its desks, its
windows and New desk…. A desk with an open tab carries the dot; a closed one is grey, as today
(`Sources/MacMoshKit/Menu/MenuMark.swift:6-13`). A plainly Ready Mac shows its name alone
(`MenuMark.swift:66-68`). The sketch shows content, not exact menu structure.

```
M
  Attic
    ● Den
  This Mac
    ● Shed               ← click: brings its tab forward
      Loft               ← grey: click opens a tab attached to it
    New desk…
  ─────────────
  Add a Mac…
```

When something is wrong, and only then, the Mac line takes the existing "<name> · <words>" form with the
triangle (`MenuMark.swift:59-75`):

```
  ⚠ This Mac · Needs tmux
      Install tmux…      ← only if question 2 says so
```

The tab opens straight into the desk. It prints nothing before the desk, because the normal case needs no
words.

Unticking the box hides This Mac. Its desks keep running, and ticking the box again shows them. What else
unticking does is question 3.

What This Mac never offers: Share screen, the lid-closed switch, Restart, unlock after a restart, pairing,
the checklist, Log in…, Fix…, Finish setting up…, an address or connection-mode setting, Remove, and mosh.

## Goals, non-goals and anti-goals

**Goals**

- Desks on the Mac you sit at that survive a closed tab, listed and clicked like a remote Mac's.
- The same host script, the same login agent and the same `macmosh` tmux socket as a remote Mac. No change
  to the script.
- No ssh, no mosh and no key for This Mac, enforced by a test.
- Work that can merge before the app side is ready, with nothing visible until the checkbox ships.

**Non-goals**

- mosh for local desks. A plain attach is enough on the same Mac (issue #136, last open question).
- iTerm2 Tabs mode (`--cc`) for local desks, unless question 5(f) asks for it.
- A command-line verb a person types to turn it on. The checkbox is the only switch.
- "Show this Mac first" as a setting.
- A lighter status subcommand for the Mac you sit at: that is a script change (question 4).

**Anti-goals**

- Never touch the default tmux socket, `~/.tmux.conf` or tmux sessions MacMosh did not create
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:87`). Every call names `-L macmosh`
  (`host/macmosh-host:30`).
- Never start the desk server from the app. Only the login agent starts it (`v1-design.md:283`).
- Never close desks when the box is unticked.
- Never write This Mac into `workhorses.json`.
- Never let Remove, restart, power, pairing or unlock act on the Mac you sit at.

## Constraints

**Project rules**

- No third-party dependency without the owner's yes; tmux and mosh are the two the product is built on.
  Whether tmux becomes something the Mac you sit at needs is the owner's call (issue #136, "To settle").
- The interface uses standard controls, so a checkbox; no words for the normal case; a message only when
  something is wrong.
- Tests use `Paths.test` and temporary folders, never `~/.macmosh` or the real socket.
- One issue, one branch, one pull request. This draft splits the work in two and asks for a
  sub-issue (question 1).

**Earlier decisions**

- The v1 design says the app runs only on the Mac you sit at, and the remote Mac gets a script and a login
  agent, not an app (`v1-design.md:643`). This design keeps that: the Mac you sit at gets the script and agent
  too, still with one app.
- "A desk is a tmux session. All of MacMosh's desks live in one tmux server of their own, on a socket named
  `macmosh`" (`v1-design.md:282`).
- "Only the login agent starts that server. A tmux server started from the login session can read the
  keychain; one started from an ssh connection can't." (`v1-design.md:283`).
- The v1 design's list of what the Mac you sit at needs (section 7.12) names macOS, Homebrew with mosh, iTerm2
  or Terminal, and an optional Tailscale (`v1-design.md:425-432`). It does not list tmux.
- The script takes its folder and socket from `MACMOSH_HOME` and `MACMOSH_SOCKET`
  (`host/macmosh-host:11-12`; `v1-design.md:447`), so tests can run it on a throwaway socket.
- The script appends `/opt/homebrew/bin` and `/usr/local/bin` to its `PATH` (`host/macmosh-host:14`), so it
  finds tmux there even when the `PATH` it was started with lacks them. The app's `ToolFinder.find` searches
  the same two folders after `PATH` (`Sources/MacMoshKit/Run/ToolFinder.swift:6`, `:15-16`).
- Wording: "'This Mac' is only ever the Mac you sit at"
  (`docs/superpowers/specs/2026-11-27-remote-mac-wording-design.md:19`).
- Choice b of the main-window design's decision 4, "Show this Mac first", is about which remote Mac is the
  default, not about the Mac you sit at (`docs/superpowers/specs/2026-11-23-main-window-design.md:657-666`).
  It was not built (`:606`). The issue reads it the other way. It does not settle where This Mac goes;
  question 5(a) does.

**Overlap with PR #252.** That pull request changes `Model/AppSettings.swift`, `Board/SettingsPage.swift`,
`Board/SettingsRunner.swift`, `Menu/MenuModel.swift`, `MenuContent.swift`, `Window/MainWindow.swift`,
`Window/SettingsPageView.swift`, `MacMoshApp.swift`, `ModelTests` and `SettingsPageTests` (PR #252's file
list). Part 1 below touches none of them; the files it does touch are listed per part and in task 1 to 10.
Part 2 waits for #252.

**Outside facts.** None is relied on. Where the design touches what macOS, launchd, Homebrew or tmux does, it
says "unverified".

## Approaches

**A. One switch at the bottom of `SSHInvocation.argv`.** A saved record marked "on this Mac" turns every ssh
line into `/bin/sh -c`. It is the smallest change. But `SSHInvocation.argv` is also called by Removal
(`Setup/Removal.swift:88`), PowerFlow (`Setup/PowerFlow.swift:69`), Pairing (`Setup/Pairing.swift:109`),
Recovery's unlock and sudo restart (`Connect/Recovery.swift:145`, `:212`) and the checklist
(`Setup/Checklist.swift:276`, `:338`). All of them would quietly run on the Mac you sit at. A Remove would
uninstall this Mac's own script and agent. It also saves a record whose id `makeID` can make
(`Model/Workhorse.swift:87-107`): a remote Mac named "This Mac" already has the id `this-mac`, and `upsert`
would overwrite it. An older app would read the saved record as a remote Mac at `localhost`. And it is
turned on only from the command line.

**B. A `HostCall` seam and the fullest experience.** A Settings checkbox, an unsaved record, a separate
exit-code reader, a tmux install button, errors that name the Mac. It is the nicest to use. But the seam
covers only status and desk commands, so restart, power, remove and pairing still build ssh lines for the
record. It plans several pull requests with no sub-issue, and its "Kit-only" tasks touch #252's files. Its
fast-user-switching message rests on a misreading of the script: with another user at the screen,
`mm_console_user` returns that user's name (`host/macmosh-host:64-71`), so the "Nobody is logged in" exit 3
(`:566-570`) is not taken; it kickstarts the agent at `:572`.

**C. A separate local invocation, three branches, an unsaved record.** The app runs the script directly
from an argument list. Status, desk commands and connect each branch on This Mac. Nothing goes through
`SSHInvocation`. It is the easiest to prove, because a host test can run the app's own local lines against
real tmux.

**This draft recommends C**, with these changes:

- From B: the checkbox as the only switch; an Install tmux… button through Homebrew; an exit-code reader
  instead of ssh-text matching; no intro line; errors that name the Mac; plain attach only; the id `@this-mac`.
- From A: check tmux before writing anything; the explicit list of what does not apply; a scheduled sitting.
- Fixes to C: every command-line lookup that should find This Mac does; every path that must not run
  locally refuses it before building a command; the sweep test covers all of them; the menu sketch follows
  the existing line form; nothing in part 1 touches #252's files.

## The design

### Parts

**1. The record.** `Workhorse.thisMac` is built in code and never saved. Its id is `@this-mac`, which
`makeID` cannot make (it only makes a-z, 0-9 and "-", `Model/Workhorse.swift:87-107`), and which `TabCommand`
accepts (`Terminal/TabCommand.swift:10-37`). Its name is "This Mac". Its `user` is the app's own user name,
its `mainAddress` is empty, its `hostKey` is empty, and its `mode` is `.ssh` (`Model/Workhorse.swift:3`), so
no code that still reads the mode ever picks mosh or Tabs for it; nothing builds an ssh line from these
fields (part 8). The comment on `id` (`Workhorse.swift:7`) gains a line about the one reserved id. A static
`isThisMac` reads the id. The same file holds `ThisMac.refusal`, the one sentence every refused path uses
(part 8), and `ThisMacError.notOnThisMac` for the flows that throw. File: new `Model/ThisMac.swift`.

**2. The list.** A new `WorkhorseList` gives the saved list plus This Mac when it is on.

- `load(store, includeThisMac:)` returns the saved list, then This Mac last. It never includes This Mac when
  `paths.hostHome` is nil (part 3).
- `find(store, includeThisMac:, idOrName)` matches the id `@this-mac` first, then calls `store.find`, then
  matches the name "This Mac". A saved remote Mac already called "This Mac" is therefore still found by its
  name; whether that name stays allowed is question 5(b).
- Each call site, and what it uses:

| Call site | Uses | Part |
|---|---|---|
| `MenuRefresher.standard()` load (`Menu/MenuRefresher.swift:350`) | `WorkhorseList.load` | 1 (false), 2 (setting) |
| `ConnectCommand` (`Sources/macmosh/ConnectCommand.swift:13`), `DeskCommand` (`DeskCommand.swift:11`), `DesksCommand` (`DesksCommand.swift:21`) | `WorkhorseList.find` | 1 |
| `StatusCommand` with a name and without (`StatusCommand.swift:22`) | `find`; `load` | 1 |
| `ListCommand` (`ListCommand.swift:16`) | `load` | 1 |
| `SetCommand` (`SetCommand.swift:23`) | `store.find`, unchanged: "No remote Mac called …" for This Mac | none |
| `WindowActionRunner.saved(id)` (`Board/WindowActionRunner.swift:454-457`), so `newDeskForm` (`:127`) opens for This Mac | `load` | 1 |
| `WindowActionRunner.repositoryDeskForm` (`:193`) | `load` | 1 |
| `saveProjectsFolder` and the last-command save (`:146`, `:177`) | for This Mac, the two settings keys of question 5(e); for a remote Mac, `store.update(id:)` as today | 2 |
| The board's own list (`Sources/MacMoshApp/MacMoshApp.swift:87`), which becomes `BoardModel`'s `order` (`Board/BoardModel.swift:18`) | `load` | 2 (a #252 file) |
| `SettingsRunner`'s list (`Board/SettingsRunner.swift:175`) | unchanged: This Mac has no row there | none |

- The New desk… button runs `.tab(["desk", "new", id])` (`Board/ButtonRules.swift:67-69`), so `DeskCommand`
  must find it.
- Whether the command line follows the box is question 5(d). Until it is answered, `connect`, `desk` and
  `desks` always find `@this-mac`, so a tab opened before the box was unticked still works, and `status` and
  `list` with no name include This Mac only when the box is on. They read the box from `settings.json`
  through `WorkhorseStore.loadSettings()`, as the refresher already does for the terminal choice
  (`MenuRefresher.swift:355`).
- The recovery commands keep `findForRecovery`, which reads only the saved list
  (`Sources/macmosh/UnlockCommand.swift:13-19`). So `restart`, `power`, `remove`, `screen`, `unlock` and
  `prepare` answer "not found" for This Mac with no new code.
- `WorkhorseStore`'s private `readList` and `writeList` drop the reserved id, so `load`, `find`, `save`,
  `upsert`, `update` and `remove` all skip it (`Model/WorkhorseStore.swift:41-95`). This is defence only: the
  refresh already never writes an unsaved record, because `absorb` uses `update(id:)` and returns on
  `notFound` (`Status/StatusChecker.swift:218-233`).

In part 1, `includeThisMac` is always false at every call site, so nothing changes for anyone. Part 2 wires
it to the setting. Files: new `Model/WorkhorseList.swift`, `Model/WorkhorseStore.swift`,
`Board/WindowActionRunner.swift`, and the five command files above.

**3. The local command line.**

- `Paths` gains a stored `hostHome: URL?` (`Model/Paths.swift:4-11`). The existing
  `init(supportDir:sshDir:)` sets it to the `.macmosh` folder beside `sshDir`
  (`sshDir.deletingLastPathComponent()` plus `.macmosh`), so the 13 existing calls stay as they are, and a test
  that gives a temporary `sshDir` gets a temporary `hostHome`. A new `init(supportDir:sshDir:hostHome:)` sets
  it explicitly.
- `Paths.forHome` (`Paths.swift:21-28`) sets `hostHome` to nil when `MACMOSH_SUPPORT_DIR` is set, so trying
  the command "without touching real settings" never runs the real script or touches the real socket. With
  `hostHome` nil, `WorkhorseList` never includes This Mac.
- Tests set it explicitly: `temporaryPaths()` (`Tests/MacMoshKitTests/Support/Samples.swift:15`), and with it
  `Paths.test` (`:29`) and `temporaryPathsWithoutKey()` (`Support/PairingSamples.swift:13`), give a
  `hostHome` inside their temporary folder.
- `LocalInvocation.argv(paths, args)` returns `["/bin/bash", hostHome + "/macmosh-host"] + args`. There is no
  shell string, so nothing needs quoting, and nothing goes on standard input.
- Its environment pins `MACMOSH_HOME` to `hostHome` and `MACMOSH_SOCKET` to `macmosh`, and removes `TMUX`,
  `TMUX_PANE`, `TMUX_TMPDIR`, `XDG_CONFIG_HOME` and `MACMOSH_HOOK_DELAY`: the variables the host harness strips
  (`Tests/MacMoshHostTests/Support/HostHarness.swift:35-37`) plus the hook delay the harness sets for itself
  (`:42`). Removing needs a runner change, because `ProcessRunner` merges the given environment into the app's
  own (`Run/ProcessRunner.swift:17`, `:83`, `:209`): `CommandRunner.run` and `InteractiveRunner.runAttached`
  (`Run/CommandRunner.swift:19-27`) gain a `removing: Set<String>` parameter with an empty default, applied
  after the merge, and `FakeRunner` records it.
- A `socket:` parameter, `macmosh` by default, lets the host test give its throwaway socket (see How it is
  tested); the app never passes it.
- Before each run it checks that the script file exists. A missing file means "the script is missing"
  (part 5), and no exit code is guessed at.
- Time limits: 15 seconds for `status`, as for an ssh status call (`Status/StatusChecker.swift:37`); 15
  seconds for desk commands, as `HostCommands.timeLimit` (`Host/HostCommands.swift:47`); 30 seconds for
  `install-agent`, as `HostInstaller.timeLimit` (`Host/HostInstaller.swift:29`).

Files: `Model/Paths.swift`, `Run/CommandRunner.swift`, `Run/ProcessRunner.swift`, new
`Host/LocalInvocation.swift`, and the test support files above.

**4. Reading the result.** `LocalProbe.classify` reads only the exit code and the time-out: 0 is ok, a
`CommandResult` with `timedOut` is "timed out", and anything else is "the script failed" with the script's own
stderr kept as the message. It never uses `SSHProbe.classify`, which matches ssh's error text such as
"Connection refused" anywhere in stderr (`SSH/SSHProbe.swift:29-59`). File: new `Host/LocalProbe.swift`.

**5. Status.** `StatusChecker.check` (`Status/StatusChecker.swift:59-115`) branches on This Mac before the
key check (`:61`) and the address order. This Mac builds no `ProbeSet` and never calls
`StateResolver.resolve`, whose rules read ssh outcomes (`Status/StateResolver.swift:24-95`). Instead a new
`LocalStateResolver.resolve` applies these rules in order, the first that matches winning:

1. The script file is missing and `ToolFinder.find("tmux", path:)` finds nothing, with `path` the app's own
   `PATH` (`ToolFinder` then adds `/opt/homebrew/bin` and `/usr/local/bin`): `.notSetUp(.tmuxMissing)`.
2. The script file is missing: `.notSetUp(.hostScriptMissing)`.
3. The local run timed out: `.notSetUp(.unreadableReport)` ("Couldn't read its status"), never
   `.cantReach`, whose hints are about networks.
4. Exit 126 or 127: `.notSetUp(.hostScriptMissing)`.
5. `HostStatus.parse` gives `.unsupportedProtocol(n)` (`Host/HostStatus.swift:179`):
   `.notSetUp(.hostScriptOutdated)`.
6. `.truncated`, `.noHeader` or any other non-zero exit: `.notSetUp(.unreadableReport)`.
7. A report whose tmux tool record has no path: `.notSetUp(.tmuxMissing)`. The script prints that record
   as `tool tmux - -` when tmux is missing (`host/macmosh-host:2313-2318`), which parses to a tool with a nil
   path (`Host/HostStatus.swift:216-219`). This rule comes before rules 8 and 9: with no tmux the server is
   down, and rule 9 would say "Desk server is off".
8. A report with no console user: `.waitingForLogin`, as `StateResolver` rule 5 (`StateResolver.swift:63`).
9. A report with the server down: `.notSetUp(.deskServerDown)`, as rule 6.
10. Otherwise `.ready(signIns:)`, as rule 7.

Where the two tmux sources can disagree: before the script exists, only the app's own look (rule 1) can
decide. Once it exists, the report (rule 7) decides, because the script is what runs tmux; the app's look is
not used then.

`.tmuxMissing` is a new `SetupProblem` case (`Status/WorkhorseState.swift:4-17`), not a new `WorkhorseState`
case, so every switch over `WorkhorseState` is untouched, and `MenuModel.symbol` and `rank` already give it
the wrench and rank 4 through `.notSetUp` (`Menu/MenuModel.swift:95`, `:123`), with no change to
`MenuModel.swift`. The sites that switch over `SetupProblem` change:

| Site | For `.tmuxMissing` |
|---|---|
| `StatusFormat` headline (`Format/StatusFormat.swift:40-46`) | "Needs tmux" |
| `StatusFormat` hint (`:83-89`) | none |
| `StatusFormat` program name (`:26`) | `tmuxMissing`, from the raw value, no code change; `macmosh status --json` gains this reason |
| `RepositoryDeskForm` (`Board/RepositoryDeskForm.swift:141-148`) | "Needs tmux", the headline's words |
| `Removal.canUninstall` (`Setup/Removal.swift:122-124`) | false |

`ButtonRules.forState` (`Board/ButtonRules.swift:39-44`) gets its This Mac branch from part 10.

For This Mac only, `StatusFormat`'s hint is nil for every not-set-up problem, because each existing hint
says "Run: macmosh prepare…" or "macmosh pair" (`StatusFormat.swift:84-86`), which answer "not found" for
This Mac; the window page shows the installer's sentence instead, when there is one (part 9). And for This
Mac, `.hostScriptOutdated` with a protocol number above the app's reads "Needs a newer MacMosh", since the
installer never puts an older script over a newer one; a lower number is replaced by the installer (part 9)
and lasts one round.

`CheckResult.answeredAt` stays empty. Files: `Status/StatusChecker.swift`, new
`Status/LocalStateResolver.swift`, `Status/WorkhorseState.swift`, `Format/StatusFormat.swift`,
`Board/RepositoryDeskForm.swift`, `Setup/Removal.swift`.

Two existing states carry over with no new state code:

- The agent has not started the server yet: "Waiting for the desk server" (existing state).
- The server cannot read the keychain: the report says `signins off` (`host/macmosh-host:2472-2476`), and
  the line shows the existing "sign-ins off" form with the triangle (`MenuMark.swift:59-75`). Its Fix… button
  is left out for This Mac (part 10).

**6. Desk commands.** `HostCommands.call` (`Host/HostCommands.swift:140-149`) branches on This Mac and runs
`LocalInvocation` with the same arguments in its argument list and no standard input, as the ssh call passes
none (`:146`). The exit-code mapping (`:155-188`) stays for the script's own codes 3 to 9. The ssh-only
sentences, such as "Is Remote Login on?" and "Pair it again", are never used for This Mac: `LocalProbe`
cannot produce those outcomes. The time-out sentence `noAnswer` (`:153`) reads, for This Mac, "MacMosh's
script on This Mac didn't finish within 15 seconds."

The sentences already name the Mac through `DeskFormat.message` (`Format/DeskFormat.swift:39-100`). The ones
that are wrong for This Mac are the advice that points at commands that answer "not found":

| Sentence | For This Mac |
|---|---|
| "…didn't start. Run the checklist on its page to fix it." (`DeskFormat.swift:49`) | "The desk server on This Mac didn't start." |
| "…didn't start. Run: macmosh prepare <id> --fix" (`:95`) | the same short sentence |
| "…Run the checklist… on its page…" and "Update it with: macmosh prepare <id> --fix" (`:118-119`, `:234`, `:242`) | the first sentence only; the installer updates the script (part 9) |
| "The remote Mac's report doesn't say which windows…" (`:251`) | the Mac's name in place of "The remote Mac" |
| `scriptMessage`'s "The script on the remote Mac stopped with exit code N." (`HostCommands.swift:197`) | the Mac's name in place of "the remote Mac" |

`DeskFlow` takes its address from `answeredAt ?? mainAddress` (`Host/DeskFlow.swift:412`); for This Mac the
address is passed on and never used. Files: `Host/HostCommands.swift`, `Host/DeskFlow.swift`,
`Format/DeskFormat.swift`.

**7. Connect.** `ConnectRunner.connect` branches on This Mac at its top, after the `mayConnect` check and
before the mode is chosen (`Connect/ConnectRunner.swift:91-96`). For This Mac it skips the mode, the
"Tabs mode needs iTerm2" line (`:98-100`), the Tabs refusal of window options (`:101-103`) and the mosh look-up
and its "mosh isn't installed on this Mac" line (`:105-110`). The tab record and its label are made as for a
remote Mac (`:112-123`), so "Go to" works unchanged. It then calls `ConnectPlanner.plan` (`:125`), which for
This Mac returns `LocalInvocation` with `attach <desk>` (and the window options, unchanged),
`retryOnDrop: false` and an empty intro, whatever mode and address it is given; the address passed is
`answeredAt ?? mainAddress`, both empty, and the planner ignores it. `--mode` on the command line is ignored
for This Mac, with no message. The pinned mosh test stays as it is
(`Tests/MacMoshKitTests/ConnectTests.swift:31-41`).

`ConnectRunner.run` changes too:

- It skips `ui.say(plan.intro)` (`:36`) when the intro is empty, since `TerminalInteraction.say` writes the
  line and a new line (`Run/Interaction.swift:45-46`) and would print a blank line. Every remote plan has an
  intro, so remote tabs are unchanged.
- `reason(for:tool:desk:)` (`:60-70`) gains the workhorse. For This Mac, exit 4 reads "This Mac has no desk
  named <desk> now. If it was renamed or removed, open it again from the menu." Exit 255 gets no
  connection sentence (no connection was made), and any other code reads "<desk> ended with exit code N."

Files: `Connect/ConnectPlanner.swift`, `Connect/ConnectRunner.swift`.

**8. Paths that must never run locally.** Each of these refuses This Mac before it builds a command. None
uses an assertion or a precondition, so the sweep test can call each one and check its refusal:

| Flow | Refusal |
|---|---|
| `Removal.remove` (`Setup/Removal.swift:50`, ssh at `:88`) | throws `ThisMacError.notOnThisMac` |
| `PowerFlow.power` (`Setup/PowerFlow.swift:27`, ssh at `:69`) | `ui.finish(1, reason: ThisMac.refusal)` |
| `Pairing.add` and `Pairing.pair` (`Setup/Pairing.swift:56`, `:81`, ssh at `:109`) | throw `ThisMacError.notOnThisMac` |
| `Recovery.unlock`, `restart` and `screen` (`Connect/Recovery.swift:60`, `:155`, `:239`) | `ui.finish(1, reason: ThisMac.refusal)` |
| `Recovery.screenSharingURL` (`:221`) | nil |
| `Checklist.run(for:)`, `applyAutomaticFixes` (`Setup/Checklist.swift:163`, `:220`) | an empty list |
| `Checklist.restartDeskServer` (`:284`) | false |
| `Checklist.installHomebrew` (`:320`) | 1 |
| `HostInstaller.install` (`Host/HostInstaller.swift:134-146`) | throws `ThisMacError.notOnThisMac` |
| `HostInstaller.replaceScript` (`:150-156`) | `.failed(exitCode: 1)`; the refresher never sends This Mac here (part 9) |

`ThisMac.refusal` is "MacMosh doesn't do that on This Mac." No person should ever see it, since no button
leads there (part 10) and the commands answer "not found" first (part 2).

**9. The script and the agent on this Mac.** A new `LocalInstaller` does everything in Swift against
`paths.hostHome`, never through a shell string, so `Paths.test` keeps it in a temporary folder. It uses the
remote side's rule, `HostInstaller.decide` (`Host/HostInstaller.swift:103`), so it never puts an older script
over a newer one.

*Who calls it.* Only `MenuRefresher`. Each round, while This Mac is listed, the refresher calls
`LocalInstaller.ensure(last:)` before the checks, with This Mac's result from the round before. It runs in
the refresher's async round and does its file work in a `Task.detached`, as `WindowActionRunner.saved` reads
the store off the main thread (`Board/WindowActionRunner.swift:454-457`); `MenuRefresher` itself is
`@MainActor` (`Menu/MenuRefresher.swift:6`). Ticking the box (part 2) only saves the setting and asks the
refresher for a round now. A failure keeps one sentence, `thisMacProblem`, published by the refresher and
shown on This Mac's window page under its state; the menu line shows the state the next check finds.

*What `ensure` does.*

1. The script file is missing. If `ToolFinder.find("tmux", path:)` finds nothing, it stops and writes
   nothing (from A). Otherwise it does the first install below, then runs `install-agent`.
2. The last result said `.hostScriptOutdated` with a lower protocol number: it replaces the script with the
   update steps below. (A higher number is left alone, part 5.)
3. The last report said `agent missing` (`host/macmosh-host:2528-2532`; `HostStatus.agentInstalled`,
   `Host/HostStatus.swift:120`, read at `:206`): it runs `install-agent`.
4. Otherwise it does nothing.

After a failure, `ensure` tries that step again on the next round, then no more often than every 10 minutes
(`ScriptUpdates.retryAfter`, `Menu/ScriptUpdates.swift:29`). So a half-finished install (script written,
`install-agent` failed), a plist deleted later, and a script and agent removed by another Mac's "Remove
MacMosh" (`cmd_uninstall`, `host/macmosh-host:2143-2150`) are all put back while the box is on. Whether
that last case is wanted is part of question 3.

*First install* (no script there):

1. Create `hostHome` if it is missing (`FileManager.createDirectory`, with intermediate folders).
2. Write the built-in script (`HostScript.source`) to `macmosh-host.new-<token>`, with a token from
   `HostInstaller.newToken` (`HostInstaller.swift:42-45`), refusing to write over an existing file.
3. Read the file's size back; it must equal the byte count written.
4. Set its mode to 755.
5. Rename it to `macmosh-host` with `rename(2)` (Foundation's `rename`).

There is no `.previous` link, since there is nothing to keep. If any step fails, it removes its own temporary
file (moved aside, never another call's file), keeps `thisMacProblem` as "Couldn't set up MacMosh's script
on This Mac.", and does not run `install-agent`.

*Update* (a script is there, older than the app's):

1. Remove an old `macmosh-host.previous`, then hard-link `macmosh-host` to `macmosh-host.previous` with
   `link(2)`, as `ln -f` does in the remote command (`HostInstaller.swift:55-56`). If the script has gone
   meanwhile, the link fails and nothing more is done: the next round finds the file missing and does the
   first install.
2. to 5. As the first install's steps 2 to 5.

If a step from 2 on fails, it removes its own temporary file and returns `.failed(exitCode: 1)`. These are
the remote `updateCommand`'s steps (`HostInstaller.swift:95-98`, explained at `:47-94`), written again in Swift
rather than run through `/bin/sh`, because that string names `~/.macmosh` and would ignore
`paths.hostHome` in tests.

*Routine updates go through the existing tracker.* `ScriptUpdates.take` orders a copy only through
`order()`, which returns false when `answeredAt` is nil (`Menu/ScriptUpdates.swift:77-78`), and This Mac's
`answeredAt` is always empty. So `order()` changes: for This Mac it orders the copy with an empty address,
and for a remote Mac with no address it still orders nothing. `MenuRefresher.standard()`'s `copyScript`
closure (`MenuRefresher.swift:358`) sends This Mac to `LocalInstaller.update`, which ignores the address, and
every other Mac to `replaceScript` as today. This keeps the tracker's retry and failure rules for This Mac:
when its update fails, the menu line reads "This Mac · Needs an update" (`MenuMark.swift:64-70`), and the page
says "Couldn't update MacMosh's script on This Mac." (`Board/ScriptLines.swift:11-13`); both read correctly
for This Mac as they stand. Any button on that window row that runs `prepare` is left out for This Mac, by the
same rule as part 10 (that row's buttons were not read).

*`install-agent` runs only when the agent is missing*, never on a timer otherwise. It runs `launchctl
bootout` on an existing agent before `bootstrap` (`host/macmosh-host:2034-2035`). If this Mac is already
another Mac's remote Mac, whether that ends its running desks is unverified. Skipping it while the agent is
there avoids the question.

Files: new `Host/LocalInstaller.swift`, `Menu/ScriptUpdates.swift`, `Menu/MenuRefresher.swift`.

**10. Menu and window.** This Mac's buttons, by state:

| State | Button for This Mac |
|---|---|
| Ready | New desk… only. `forHeadline` (`Board/ButtonRules.swift:62-66`) returns none: no Share screen, lid switch or Restart. |
| Ready, sign-ins off | none (`forState`'s Fix… runs `prepare`, `ButtonRules.swift:28-30`) |
| Waiting for login | none (`forState`'s Log in… opens Screen Sharing, `:31-32`) |
| Needs tmux | Install tmux…, if question 2 says so (part 11); otherwise none |
| Any other not-set-up problem | none (`forState`'s Finish setting up… and Pair… run `prepare` and `pair`, `:39-44`) |
| Locked, Can't verify it, Can't reach it | cannot happen for This Mac; none |

The per-desk buttons stay as they are (`ButtonRules.forDesk`, `ButtonRules.swift:98-112`).

`WorkhorseBlock.checklist` (`Board/WorkhorseBlock.swift:40`) becomes optional, nil for This Mac, and `buttons`
(`:44`) adds it only when it is there; the three places that build a block (`:70-81`, `:96`) pass nil for This
Mac. The window's page for This Mac shows its desks only: no setup checks, no pairing, no address or mode
setting, no Remove. `WindowSelection.workhorse(id)` works unchanged (`Board/WindowPage.swift:482-502`).

The menu's order stays urgency, then list order (`menuOrder`, `Menu/MenuModel.swift:173-180`), so This Mac
sits last and moves up like any Mac only when it needs you (question 5(a)). With This Mac on, the list is not
empty, so "No remote Macs yet" (`MenuModel.swift:139-143`) does not show, with no change to
`MenuModel.swift`.

Files: `Board/ButtonRules.swift`, `Board/WorkhorseBlock.swift`, `Board/BoardModel.swift`,
`Board/WindowPage.swift`.

**11. Installing tmux.** If question 2 says so, This Mac's block shows Install tmux… in the Needs tmux state.
It runs `.tab(["install-tmux"])`, a new `macmosh install-tmux` command that finds `brew` with `ToolFinder`
and runs `brew install tmux` in the tab, the way the checklist's fix runs `brew install mosh`
(`Setup/Checklist.swift:229-230`). With no Homebrew it prints the same step the mosh row gives
(`Setup/DailyMacChecks.swift:40-42`) and exits 1. The next round finds tmux and the state clears. There is no
new row in the remote Macs' checklists and no new `CheckID` (`Setup/Checklist.swift:18-23`): those rows only
show under `prepare <remote id>` (`Checklist.swift:172-185`), which never runs for This Mac. Files: new
`Sources/macmosh/InstallTmuxCommand.swift`, the command list in `Sources/macmosh/Macmosh.swift`.

**12. The setting and the app (part 2).** `AppSettings.desksOnThisMac: Bool?`, absent meaning off, beside
`checksForUpdates` (`Model/AppSettings.swift:6-9`). If question 5(e) says yes, two more keys,
`thisMacProjectsFolder` and `thisMacLastDeskCommand`, in the same file. `settings.json`, not
`workhorses.json`, so `WorkhorseStore.fileVersion` stays 1 (`Model/WorkhorseStore.swift:18`). The checkbox
goes in `SettingsPage`, `SettingsPageView` and `SettingsRunner`. The call sites of part 2 (the table in
part 2) pass the setting as `includeThisMac`.

### Failure cases

| What goes wrong | What the person sees |
|---|---|
| tmux is not installed | Ticking the box writes nothing. The line reads "This Mac · Needs tmux" with the triangle, no desk actions, and Install tmux… if question 2 says so. |
| The script is missing (never installed, or removed by another Mac) | `ensure` installs it and the agent on the next round while the box is on. If that fails: "This Mac · Needs setting up", no button, and the installer's sentence on the window page. |
| The script is older | The tracker orders a copy and `LocalInstaller.update` replaces it. If that fails: "This Mac · Needs an update", retried every 10 minutes. |
| A newer script is there | Kept (`decide` returns `.tooNew`). If it speaks another protocol, `.notSetUp(.hostScriptOutdated)` reads "Needs a newer MacMosh", no button; the app's own update clears it. |
| The agent is missing (half-finished install, plist deleted) | "Desk server is off" for a round; `ensure` runs `install-agent`, then retries every 10 minutes after a failure. |
| The agent does not start the server | The existing "Waiting for the desk server" state; a desk command gets the script's own "The desk server didn't start." (`host/macmosh-host:579`), with no advice line (part 6). |
| The server cannot read the keychain | The existing sign-ins-off line, with no Fix… button. Unverified whether an agent-started server on the Mac you sit at can read it. |
| Another user is at the screen (fast user switching) | The script returns that user's name and kickstarts the agent for the app's own user (`host/macmosh-host:64-71`, `:572`). Whether launchd starts it then is unverified. No new wording. |
| The login window is showing (fast user switching, nobody at the screen) | `mm_console_user` returns nothing for `loginwindow` (`host/macmosh-host:64-71`), so rule 8 gives `.waitingForLogin`: "This Mac · Waiting for login" with the triangle and no button (no Screen Sharing). Desk commands exit 3, "Nobody is logged in at This Mac's screen". It clears when the person is back. |
| The local run takes over 15 seconds | "Couldn't read its status" for that round (part 5, rule 3). |
| A code path tries ssh or mosh for This Mac | It refuses (part 8), and the sweep test fails in CI. |
| A desk name with odd characters | Arguments go in a list, and the script checks names (`mm_valid_desk_name`, `host/macmosh-host:54`). |

### Older versions

- **An older app on this Mac after a downgrade.** `workhorses.json` never holds This Mac, so the older app
  shows nothing of it. `AppSettings` uses synthesized `Codable` with no custom `init(from:)`
  (`Model/AppSettings.swift:5-23`). Whether that decoder ignores the unknown `desksOnThisMac` key is
  unverified, so a test pins it on the current decoder. The script and agent stay installed and the desks
  keep running. Tab records with the id `@this-mac` may be swept or left; `TabRecordSweep` was not read, and
  at worst "Go to" is lost.
- **This Mac is also a remote Mac for another Mac, with an older or newer app there.** Both use the same
  `~/.macmosh`, socket and agent label, so both see the same desks. Each side's updater uses `decide`, so
  neither puts an older script over a newer one. The agent is never re-installed from this side while it is
  there (part 9). If the other Mac removes MacMosh from this one, this side puts it back while the box is on
  (part 9, question 3).

## How it is tested

**`MacMoshKitTests`**, with `FakeRunner` and `Paths.test`, never real data:

- `Paths`: `hostHome` beside `sshDir` by default; nil under `MACMOSH_SUPPORT_DIR`; set inside the temporary
  folder by `temporaryPaths()`.
- `LocalInvocation`: the argv, the pinned and removed variables, no standard input; the missing-file check.
- `ProcessRunner`/`FakeRunner`: `removing` drops a variable the app's environment has.
- `LocalProbe`: each exit code, and a timed-out result.
- `WorkhorseList`: load with and without This Mac, and never with `hostHome` nil; find by `@this-mac`, by
  "This Mac", and a saved remote Mac named "This Mac" still found by its own id and by its name.
- `WorkhorseStore`: `upsert`, `update`, `save` and `remove` with the reserved id leave the file without it;
  `load` and `find` skip a file that holds it.
- **The sweep test**: for This Mac it runs status, every desk command, install, update and connect, and
  calls every flow in part 8's table. It fails if any argv starts with `ssh` or `mosh`, and checks each
  refusal value.
- `LocalStateResolver`: each of the ten rules, including rule 7 before rules 8 and 9. The tmux case uses the
  real shape: a report whose tmux tool has a nil path.
- `StatusChecker`: one local run, no key check, the 15-second limit.
- `StatusFormat`, `RepositoryDeskForm`, `Removal.canUninstall`: the `.tmuxMissing` words and values; This
  Mac's nil hints; "Needs a newer MacMosh".
- `HostCommands` and `DeskFormat`: argv with no standard input; the This Mac sentences in part 6's table.
- `ConnectRunner` and `ConnectPlanner`: This Mac connects with `findMosh` returning nil and the mode `.mosh`
  or `.tabs` asked for, and gets the local attach line with no mosh line and no mode message; no blank line
  for the empty intro; exit 4 and another code worded for This Mac; the sitting-one mosh test unchanged.
- `ScriptUpdates`: This Mac with an older script orders one copy with an empty address; a remote Mac with no
  `answeredAt` still orders nothing; a failed local copy shows in `failed`.
- `LocalInstaller`: each `decide` path; the first install and the update steps, each with a failing step;
  nothing written when tmux is missing; `install-agent` only when the agent is missing; the 10-minute retry.
- `ButtonRules`, `BoardModel`, `WorkhorseBlock`, `WindowSelection`: each row of part 10's table; no checklist
  for This Mac; desks-only page; selection.
- `install-tmux`: with Homebrew found, the `brew install tmux` argv; without it, the step and exit 1.
- `AppSettings` (part 2): absent means off; an unknown key decodes.
- New test files only in part 1 (for example `ThisMacTests.swift`), so `ModelTests` from #252 is not touched.

**`MacMoshHostTests`**: one new test takes the argv and environment from `LocalInvocation`, with the
harness's socket passed as `socket:` and the harness's `HOME` and `PATH` on top, and runs them against real
tmux on the harness's throwaway socket and home folder (`Tests/MacMoshHostTests/Support/HostHarness.swift:30-45`).
The harness stubs `launchctl` to exit 1 (`:46-49`), so `mm_require_server` cannot start a server
(`host/macmosh-host:572-581`); the test starts it first with the script's own `start`, which the app never
does in real use. It then covers status, desk-new, the desk list and desk-remove. CI installs tmux
(`.github/workflows/ci.yml:25-26`), so this runs on a GitHub runner.

**Picture workflow (part 2)**: one menu sample with a This Mac block.

**Only a person at a Mac can check**, in a sitting on the owner's Mac with steps agreed first:

- the real login agent starting the server on the Mac you sit at;
- keychain reads from that server (sign-ins on);
- a real tab: tick the box, make a desk, close the tab, click the desk, get the same session back;
- that his own default-socket tmux sessions are untouched.

## The work

**Part 1: MacMoshKit and the command line only, nothing visible.** `includeThisMac` is false everywhere. It
touches none of #252's files. One pull request, "Part of #136".

| # | Task | Size | Before any decision? |
|---|---|---|---|
| 1 | `Paths.hostHome`, the runner's `removing`, `LocalInvocation`, `LocalProbe`, with tests | S | yes |
| 2 | `Workhorse.thisMac` (`@this-mac`), `ThisMac.refusal`, `WorkhorseList`, store filtering in `readList`/`writeList`, the command-line and `WindowActionRunner` look-ups | M | yes (the command-line defaults follow question 5(d)) |
| 3 | Refusals in part 8's table; the sweep test | M | yes |
| 4 | `StatusChecker` branch, `LocalStateResolver`, `.notSetUp(.tmuxMissing)` and its wording sites | M | yes |
| 5 | `HostCommands` and `DeskFlow` branch; `DeskFormat` and `scriptMessage` sentences for This Mac | M | yes |
| 6 | `ConnectRunner` branch at the top of `connect`, the empty intro, `reason` for a local attach; `ConnectPlanner` local plan | S | yes (Tabs mode waits on question 5(f)) |
| 7 | `LocalInstaller` (`ensure`, first install, update), `ScriptUpdates.order()` for This Mac, refresher wiring and `thisMacProblem` | M | yes (the put-back of a removed script waits on question 3) |
| 8 | `ButtonRules`, `WorkhorseBlock`, `BoardModel`, `WindowPage` for This Mac | M | yes |
| 9 | Real-tmux host test for the local argv | S | yes |
| 10 | Install tmux… and `macmosh install-tmux` | S | no (question 2) |

**Part 2: the app, after #252 merges.** A sub-issue of #136, if question 1 says so.

| # | Task | Size | Before any decision? |
|---|---|---|---|
| 11 | `AppSettings.desksOnThisMac` (and the two keys of question 5(e)), the Settings checkbox in `SettingsPage`, `SettingsPageView` and `SettingsRunner`, wiring `includeThisMac` in `MenuRefresher.standard()` and `MacMoshApp.swift`, the picture sample | M | no (questions 1, 3 and 5; waits for #252) |
| 12 | A short section in `docs/first-run.md` | S | no |
| 13 | Sitting on the owner's Mac, steps agreed with him first | S, owner | no |

All together: L. Tasks 1 to 9 can be built and reviewed now. Whether part 1 merges before part 2 exists
is question 1.

## Questions for the owner

1. **How should this land?** (a) Part 1 now as "Part of #136", part 2 as a sub-issue after #252
   (recommended); (b) one pull request after #252 merges; (c) not now.
2. **What does the Mac you sit at need for this?** (a) tmux only when the box is on, with Install tmux… on
   This Mac's block running `brew install tmux` in a tab (recommended); (b) tmux only when on, with just
   "Needs tmux"; (c) the box ticks itself when tmux is found.
3. **How does This Mac's setup go away, and is it shared?** Once ticked, the login agent starts the desk
   server at every login, even after the box is unticked or the app is deleted, and This Mac has no Remove.
   (a) Unticking leaves the script and agent, and a "Remove MacMosh from this Mac" action on This Mac's page
   runs `uninstall` locally, refused while the box is on; the refresh puts back a script another Mac removed
   only while the box is on (recommended); (b) unticking offers to unload the agent; (c) leave it as drafted,
   nothing ever removes it. With any of these, if this Mac is also another Mac's remote Mac, the two share
   the desks, script and agent; a separate folder and socket instead would need a script change.
4. **Is a full status every refresh acceptable on the Mac you sit at?** `cmd_status` runs `fdesetup` twice,
   `pmset -g` twice, `socketfilterfw` and `launchctl print-disabled system` each time
   (`host/macmosh-host:2484-2509`); until now these ran only on the remote Mac. Whether that costs noticeable
   power on a laptop on battery, or prompts the person, is unverified. (a) Yes, the same rounds as a remote
   Mac, checked in the sitting (recommended); (b) This Mac is checked less often, for example once a minute;
   (c) a lighter status subcommand, which is a script change the goals rule out for now.
5. **Smaller choices, each with the default the build uses unless you say otherwise.**
   (a) Where This Mac goes: last, moving up like any Mac when it needs you (default); or always first; or
   first only when there are no remote Macs.
   (b) The name "This Mac": Add a Mac… and the name setting refuse it for a remote Mac, and an existing remote
   Mac already called that keeps its name and is matched by name before This Mac (default); or it is renamed.
   (c) The checkbox's label: "Desks on this Mac" (default), or "Desks" under the "This Mac" heading.
   (d) The command line: `connect`, `desk` and `desks` always find `@this-mac`, and `status` and `list` with no
   name include it only when the box is on (default); or everything follows the box.
   (e) A projects folder and the last desk command for This Mac: kept in two `settings.json` keys and set from
   the New desk form, as for a remote Mac, with no new Settings row (default); or none, and the New desk form
   for This Mac has no folder list.
   (f) iTerm2 Tabs mode for local desks: plain attach only (default); or follow a per-Mac mode setting.

## Sources

No outside fact is relied on. Every statement here about what macOS, launchd, Homebrew or tmux does is either
taken from the repository's code, with `path:line`, or marked unverified:

- whether a tmux server started by the login agent on the Mac you sit at can read the keychain;
- whether `launchctl bootout` of an existing agent ends a running desk server;
- whether launchd starts the agent for the app's user while another user is at the screen;
- whether `AppSettings`' synthesized `Codable` decoder ignores an unknown key (pinned by a test instead);
- whether running the full `status` on every refresh costs noticeable power or prompts the person.

What this draft did not read: `TabRecordSweep`, `BoardModel` and `WindowPage` beyond the lines cited, the
window's script-update row and its buttons, the SwiftUI views, `cmd_attach` and `cmd_uninstall` in full, and
PR #252's diff beyond its file list.
