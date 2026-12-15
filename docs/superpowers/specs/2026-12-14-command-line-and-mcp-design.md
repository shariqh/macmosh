# A command line and an MCP server for agents (#99): design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every question.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft
recommends C and takes parts from the others.

## Why

The owner runs AI agents in most of his desks. On 22 November 2026 he asked for "a cli/mcp to let
AI manage/create desks and states for you" (issue #99, `docs/build-log.md:201`).

Today an agent can only type the `macmosh` command the way a person would. Several of its forms ask
questions in a terminal. And every desk failure ends the same way: exit code 1 and a sentence on
standard error (`Sources/MacMoshKit/Host/DeskFlow.swift:113`, `Sources/macmosh/DeskCommand.swift:21-27`).
So a program can't tell "already exists" from "the remote Mac is locked".

Issue #99 asks for two things:

- "Every desk command has a form that asks nothing, prints a machine-readable result, and has exit
  codes that say what happened."
- "An MCP server ... that offers the same things as tools: list the [remote Macs] and their state,
  list desks, make, rename and remove a desk, add a window."

Its "Done when": the owner has answered the issue's four questions, and an agent can make a desk for
a project, see it in the list, rename it and remove it without a terminal prompt, through the
command line and through MCP. Tests cover each tool, and the README says how to connect an agent.

The issue is backlog ("Not v1").

## What the person gets

Setup is one line in the README. Nothing new is installed: the server is the `macmosh` that already
ships inside the app at `Contents/Helpers/macmosh` (`scripts/build-app.sh:130`). The app shows no new
screen.

The README section, "Let an AI agent manage your desks":

```
claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp
```

If someone runs the command by hand in a terminal, it prints the setup line with its own path on
standard error and exits 1, instead of waiting forever. The words are pinned in a unit test (design 4):

```
$ /Applications/MacMosh.app/Contents/Helpers/macmosh mcp
An AI agent starts this command. To connect Claude Code, run:
  claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp
```

In Claude Code, on the Mac you sit at. This block is illustrative: how Claude Code lays out a call and
its prompt is unverified. The result lines are the code's own words (`DeskFlow.swift:194`, `:258`,
`:298`), with any sentence that names a `macmosh` command left out (design 2):

```
> make a desk called Loft on Attic in ~/code/Loft
  new_desk  mac: Attic  desk: Loft  folder: ~/code/Loft
  Created the desk Loft on Attic.
> rename it to Den
  rename_desk  mac: Attic  desk: Loft  newName: Den
  Renamed Loft to Den. Tabs that are open on it keep working; their titles may still say Loft.
> remove Den
  remove_desk  mac: Attic  desk: Den        (Claude Code's own permission prompt, every time)
  Removed the desk Den and closed its windows.
```

`new_desk`, `rename_desk` and `add_window` follow Claude Code's normal permission behaviour
(S7), so Claude Code may ask for them too,
by its own rules. Only `remove_desk` is marked to ask on every call (S7).

A failure the agent reads (an `isError` result; its text is the same JSON line as `--json`, design 3):

```
{"cause":"not-ready","message":"Attic · Locked after a restart. The disk is locked until someone types the Mac's password. Unlock it at the Mac.","ok":false,"reason":null,"state":"locked"}
```

The message is `DeskFormat.notReady` in the window's words (`Sources/MacMoshKit/Format/DeskFormat.swift:15-25`,
`Sources/MacMoshKit/Format/StatusFormat.swift:51-53`, `:66-68`).

The command-line half, for scripts and agents that prefer a shell:

```
$ macmosh desk new Attic Loft --folder ~/code/Loft --json
{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}
$ macmosh desk new Attic Loft --folder ~/code/Loft --json        (exit 7)
{"cause":"already-exists","message":"Attic already has a desk with that name. Pick another name.","ok":false}
```

The plain forms, without `--json`, print and exit exactly as they do today.

## Goals, non-goals and anti-goals

Goals:

- An agent on the Mac you sit at can list remote Macs with their state, list desks, make, rename and
  remove a desk, and add a window, with no terminal prompt.
- The same actions on the command line, with a `--json` form that never asks, prints one JSON line
  and exits with a code that says what happened.
- Removing a desk always comes back to the person for a yes in Claude Code, and closes the desk's
  windows, as the window's Remove does (`Sources/MacMoshKit/Board/WindowActionRunner.swift:306`).
- Everything except real ssh and a real client is proved on a GitHub runner.

Non-goals (later issues, if wanted):

- A server on the remote Mac for the agents that run inside desks. This design serves an agent on
  the Mac you sit at only, and the README says so.
- Typing into a desk or reading its screen.
- Desk settings (reopen, permanent, folder) in the JSON, until the owner answers question 3.
- Leaving out `mac` when only one remote Mac is saved, clone and window naming.
- A `list_folders` tool. The folder must already exist on the remote Mac, or the host script refuses
  it with exit 6 (`DeskFormat.swift:50-53`). `new_desk`'s description says so, and the README points
  the agent to `macmosh folders <mac> --json` (`Sources/macmosh/FoldersCommand.swift:15-29`), which
  reuses `DeskFlow.folders` (`DeskFlow.swift:392-404`). A tool can follow later if wanted.
- A `macmosh` link on the PATH made by MacMosh itself. The README gives the full path. The Homebrew
  cask already declares `binary "#{appdir}/MacMosh.app/Contents/Helpers/macmosh"`
  (`.github/workflows/macos-release-protected.yml:371`); what Homebrew does with that line is
  unverified here.
- Elicitation, cancellation of a running call, resources, prompts and an HTTP transport.

Anti-goals (never, in this design):

- Restart, unlock, power settings, pair, add or prepare. They need a password, and passwords go only
  into ssh or `sudo` (`Sources/MacMoshKit/Run/Interaction.swift:5-6`).
- A listening network socket. The server speaks only over its own standard input and output.
- A new Swift package or bundled library. The protocol is written by hand.
- Changing an existing exit code, an existing JSON shape, or an argv the app already passes
  (`Sources/MacMoshKit/Board/ButtonRules.swift:69-109`).

## Constraints

Project rules:

- Rule 1: no third-party dependency. The one package is swift-argument-parser (`Package.swift:13`),
  chosen earlier as "Apple's own package" (`docs/superpowers/plans/2026-11-19-macmosh-v1.md:72`). The
  MCP layer uses Foundation only (`JSONEncoder`, `JSONSerialization`).
- Rule 2: tool names, tool descriptions and every message say "remote Mac", never "workhorse". Tool
  descriptions are words a person reads, because Claude Code shows them. Code identifiers keep
  `workhorse`. The `<mac>` value names follow
  `docs/superpowers/specs/2026-11-27-remote-mac-wording-design.md:204`.
- Rule 4: placeholders only in tests, fixtures, the README and the pull requests.
- Rule 5: every MCP and Claude Code fact below has a source. Anything else is marked unverified.
- Rule 7: tests use `Paths.test` or `temporaryPaths()`, never `Paths.standard()`.
- Rule 8: one issue, one branch, one pull request. If #99 is split, it is split into child issues.

Earlier decisions:

- "One engine, two faces ... A Swift library holds all the logic. A `macmosh` command sits on top of
  it." (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:216`). The same line says that no app
  runs on the remote Mac.
- "Other subcommands are not interactive ... each with `--json` where a program reads the output."
  (same file, `:278`).
- The window's pieces "ask no questions, so a later agent command line can reuse them. Which actions
  an agent may take alone stays an issue #99 question."
  (`docs/superpowers/specs/2026-11-23-main-window-design.md:591`).
- Each window action is "one key-only, BatchMode ssh with stdin closed and a 15-second limit"
  (same file, `:482`; `Sources/MacMoshKit/Host/HostCommands.swift:47`).

What the code already gives:

- `QuietInteraction` answers every question with nothing and ignores "press a key"
  (`Sources/MacMoshKit/Run/QuietInteraction.swift:19-24`), and keeps what was said in `said` (`:12-13`).
  The window runs `DeskFlow` with it (`WindowActionRunner.swift:96`, `:306`).
- `DeskFlow.gate` refuses any state that is not Ready, before any ssh (`DeskFlow.swift:410-413`).
- `HostCommands` maps host exit codes 3 to 9 to `HostCommandError` (`HostCommands.swift:160-170`). A
  timeout becomes `.failed(exitCode: 255, message: noAnswer)` (`:177-178`), with no case of its own.
  `.timedOut` also covers ssh's own connect timeout (`Sources/MacMoshKit/SSH/SSHProbe.swift:42`), when
  nothing reached the remote Mac.
- With `.window` wording, `DeskFormat.message` passes every `.failed` message through `withoutCommand`,
  which drops each sentence that contains "macmosh " (`DeskFormat.swift:58-59`, `:65-68`;
  pinned by `Tests/MacMoshKitTests/DeskFormatWindowTests.swift:10-22`, `:46-51`).
- `DeskResult` is `Equatable` (`DeskFlow.swift:103`). About 14 assertions in `NameWindowFlowTests`
  compare against `.failure("...")` (for example `:114`, `:124`).
- Every child process gets `/dev/null` as standard input and its own process group
  (`Sources/MacMoshKit/Run/ProcessRunner.swift:29-31`). So ssh can't read the server's input.
- `ProcessRunner` already turns SIGPIPE off on a pipe it writes to, with `fcntl(fd, F_SETNOSIGPIPE, 1)`
  (`ProcessRunner.swift:233`), and resets SIGPIPE and SIGINT to their defaults in every child it spawns
  (`:262-269`).
- `OpenCommand` already finds its own path (`Sources/macmosh/OpenCommand.swift:42-47`).
- Nothing in `Sources/MacMoshKit` calls `print(`. The one write to standard output is
  `TerminalInteraction` (`Sources/MacMoshKit/Run/Interaction.swift:83-84`).
- The JSON output sorts keys (`Sources/MacMoshKit/Format/StatusFormat.swift:277`). Keys are camelCase
  (`homeReachable`, `checkedAt`, `:210`). The JSON mixes two styles of value: `state` is lower case
  with hyphens (`ready`, `waiting-for-login`, `:11-20`), but `reason` carries camelCase raw values
  such as `hostScriptOutdated` and `tailscaleOff` (`:23-28`; `Sources/MacMoshKit/Status/WorkhorseState.swift:4-21`).
  The new `cause` names follow `state`, not `reason`.
- Saves to the list of remote Macs take an exclusive lock (`Sources/MacMoshKit/Model/WorkhorseStore.swift:14-16`).
  The lock guards only that file; it plays no part in making a desk.
- `MACMOSH_SUPPORT_DIR` moves the support folder (`Sources/MacMoshKit/Model/Paths.swift:13-26`).
- `scripts/check.sh` runs `swift build` (`:30`), then both test targets (`:34-35`), and CI runs
  `scripts/check.sh` (`.github/workflows/ci.yml:27`). CI already runs the built bundle's
  `macmosh --version` and compares it with the Info.plist (`ci.yml:35`). Nothing runs a desk command
  of the built binary, or any of its JSON or protocol output.
- Without `--kill`, the host script drops only the desk's definition and leaves its tmux session
  running (`host/macmosh-host:926-946`).

Outside facts that bind (sources in the last section):

- S1. The current protocol version is 2026-07-28. It has no `initialize` handshake. Every request
  carries its version and the client's capabilities in `_meta`, and a request without them gets -32602.
- S2. A server must implement `server/discover`. An unsupported version gets -32022 with the list of
  supported versions.
- S3. A server may serve both the old (`initialize`) era and the new one. A legacy-only server fails
  with a modern-only client. A dual-era client probes with `server/discover` and falls back; on a
  recognized modern error it uses a listed version instead of falling back.
- S4. stdio is one JSON-RPC message per line, with no embedded newline. Standard output carries only
  protocol messages. Logs may go to standard error. The server should exit when its input closes.
- S5. Tool errors, including invalid tool arguments, come back as results with `isError: true`. Only
  an unknown tool or a request that fails the `CallToolRequest` schema is a JSON-RPC -32602 error.
- S6. Annotations are hints only, and clients should not trust them from an untrusted server.
  `destructiveHint` defaults to true.
- S7. In Claude Code, `_meta["anthropic/requiresUserInteraction"]: true` on the tool's `tools/list`
  entry shows the permission prompt on every call, even in the modes that usually skip it. In
  `dontAsk` mode, or a `-p` run with nothing to answer the prompt, the call is denied instead. Other
  tools from the same server keep their normal permission behaviour.
- S8. Claude Code stops a stdio server with SIGINT, then SIGTERM after 100 ms, then SIGKILL 400 ms later.
  Whether it signals only the server's process or its process group is unverified.
- S9. `claude mcp add` writes to local scope unless `--scope user` is given. Everything after `--`
  goes to the server untouched.
- S10. Claude Code's v2 runtime adds protocol revision 2026-07-28 and asks stdio servers for it by
  default. How an ordinary (non-channel) stdio server falls back is read from the versioning matrix
  and the stdio page (S3), not from Claude Code's page.
- S11. With `MCP_PROTOCOL_NEGOTIATION` unset, Claude Code can skip asking a stdio server about the
  newer revision for 7 days.
- S12. Claude Code's limits on a tool call: about 28 hours overall unless set, and 30 minutes with no
  response or progress on stdio. A server's own `timeout` entry overrides the overall limit.
- S13. The 2026-07-28 message rules: request ids are strings or integers and never null; a notification
  gets no response; every result carries `resultType`; each stdio line is a single message; a result
  should carry `io.modelcontextprotocol/serverInfo` in its `_meta`; structured content should also be
  sent as serialized JSON in a text block.
- S14. The 2025-11-25 `initialize` rules: the server answers with the requested version if it supports
  it, or else with another version it supports; the answer carries `capabilities` and `serverInfo`;
  pings are allowed before initialization ends.

## Approaches

Three were considered.

**A. The smallest.** One `macmosh mcp` subcommand with five tools, the old handshake only, and no
command-line change. It is small and safe. But it leaves out the issue's command-line half, speaks
only the old era (a modern-only client can't connect, S3), and removes a desk without closing it, so
the "removed" desk keeps running and stays in the list (`host/macmosh-host:926-946`).

**B. The best experience.** Both eras, failure kinds, `--json` with exit codes on every desk command,
an optional `mac`, `list_folders`, desk settings in the JSON and a terminal hint. It gives the most,
but it changes the most pinned behaviour: JSON shapes that `StatusFormatTests` pins, new snake_case
keys that clash with the camelCase ones, and "not Ready" on exit 3, which the host script already uses
for "nobody logged in" (`HostCommands.swift:162`). Nothing in it runs a desk command or the JSON of the
built binary.

**C. The least risk and the easiest to prove.** A small failure cause on `DeskResult`, agent actions
in the library, `--json` on the desk commands, a hand-written server for both eras, golden
transcripts, and a smoke step in `check.sh` that runs the built binary. Nothing changes in
`Package.swift`, `build-app.sh`, the host script, the app or the files of pull request #252.

**This draft recommends C**, with four things taken from the others: exit codes per cause on the
`--json` form (from B), the terminal hint (from B), `list_macs` checking every remote Mac in one call
(from B), and pointing the standard output descriptor at standard error at startup (from A). It proves the most without a second Mac. CI already runs the built binary's
`--version` (`ci.yml:35`); C closes the gap that nothing runs a desk command, a JSON line or a
protocol line of the built binary.

## The design

### 1. Why a desk command failed (`DeskFlow.swift`, `HostCommands.swift`)

`DeskResult` gains `cause: DeskFailure?`, nil on success. `DeskFailure` is a small enum. Its JSON
names are lower case with hyphens, like the state names.

| Cause | Set where | `--json` exit |
|---|---|---|
| `unknown-mac` | `StoreError.notFound` from `store.find` (`checkedForDesk`, `DeskCommand.swift:11`; `WorkhorseStore.swift:45`) | 12 |
| `ambiguous-mac` | `StoreError.ambiguous` (`WorkhorseStore.swift:47`); the message says to use the remote Mac's id | 14 |
| `settings-unreadable` | `StoreError.unreadable` and `.newerVersion` (`WorkhorseStore.swift:3-8`) | 15 |
| `not-ready` | `gate` (`DeskFlow.swift:410-413`); the line also carries `state` and `reason` | 10 |
| `bad-name` | a local desk-name check: `DeskNameRule` and `DeskName` | 13 |
| `bad-input` | `HostCommandError.badInput` (what the remote Mac refused, mostly a folder that isn't there, `DeskFormat.swift:50-53`); a missing, empty, wrong-type or unknown argument; a control character in an argument | 6 |
| `needs-newer-script` | a script-version guard (`DeskFlow.swift:159`, `:210`, `:325`, and the new rename guard in design 7) | 16 |
| `nobody-logged-in` | `.nobodyLoggedIn` | 3 |
| `no-such-desk` | `.noSuchDesk` | 4 |
| `server-did-not-start` | `.serverDidNotStart` | 5 |
| `already-exists` | `.alreadyExists` | 7 |
| `folder-exists` | `.folderExists` (clone only) | 8 |
| `git-missing` | `.gitMissing` (clone only) | 9 |
| `no-answer` | new `HostCommandError.noAnswer`: no answer within the limit, which includes an ssh connect timeout where nothing reached the remote Mac (`SSHProbe.swift:42`) | 11 |
| `failed` | anything else | 1 |

The numbers 3 to 9 are the host script's own, used only where the meaning is the same. "Not Ready"
gets a new number, 10, because it covers Locked, unreachable, an outdated script and more, not just
"nobody logged in". 2 stays unused, because the host script means a usage error by it
(`host/macmosh-host:708-714`, `:2645-2648`). 64 is never a JSON exit: it is the argument parser's own
(design 5).

Every `DeskResult.failure(...)` site gets its cause by one rule:

- A failure from `DeskNameRule` or `DeskName` gets `bad-name`: `DeskFlow.swift:145` (the new desk's
  name), `:220` (clone), `:291` (rename's new name, thrown inside `onDesk`) and `:422` (`onDesk`'s own
  check). A `throw DeskResult.failure` inside an `onDesk` body comes back unchanged (`:426-427`), so the
  cause is set where the failure is built, not in the catch.
- A script-version guard gets `needs-newer-script`: `:159`, `:210`, `:325`.
- The catches that turn a thrown error into words, `:192`, `:243`, `:402` and `:429`, map it through
  one function, `DeskFailure(error)`: each `HostCommandError` case to its row above,
  `.noProjectsFolder` (reached only by `folders`) and any other error to `failed`.
- Everything else gets `failed`: `:162` (the first window's name), `:178` (no folder chosen), `:212`
  and `:214` (clone's checks), `:218`, `:230`, `:235`, `:327`, `:331`, `:350`, and the "nothing changed"
  stops after a question.

`DeskResultCauseTests` walks these sites, one test per line listed, so a new site without a cause is
noticed in review.

Two details:

- A timeout gets a real case, `HostCommandError.noAnswer`, instead of matching the message text.
  `HostCommands.error(for:)` returns it for `.timedOut` (`:177-178`). `DeskFormat.message` gives it the
  same words as today, so the reason text, `WindowActionRunner.swift:390` and
  `NameWindowFlowTests.swift:124` are unchanged.
- `DeskResult`'s `==` is written by hand and leaves `cause` out, so the existing `.failure("...")`
  assertions keep passing. New tests check `cause` directly. `refusal` stays as it is: the Clone
  Repository form reads it to place a message under a field, and its type names only the two clone cases.

Adding the case touches this code and these tests (task 1):

- Both `switch`es on `HostCommandError` in `DeskFormat.message` have no `default`: the window's
  (`DeskFormat.swift:41-60`) and the terminal's (`:83-102`). Each gains `case .noAnswer: return
  HostCommands.noAnswer`. `cloneMessage` has a `default` (`:151-152`) and needs nothing.
- `HostCommandsTests.otherOutcomesBecomePlainFailures` feeds a `timedOut: true` result and catches only
  `.failed` (`Tests/MacMoshKitTests/HostCommandsTests.swift:174-191`). Its timeout row moves to a test
  of its own that expects `.noAnswer`.
- `.noAnswer` joins the list in `DeskFormatWindowTests.noWindowSentenceNamesTheMacmoshCommand`
  (`DeskFormatWindowTests.swift:11-15`). It does not join the `named` list in
  `HostCommandsTests.everyErrorHasWordsForAPerson` (`HostCommandsTests.swift:227-232`), because that
  test expects the remote Mac's name in the words and `HostCommands.noAnswer` has none
  (`HostCommands.swift:153`). A new assertion there checks that both wordings give `HostCommands.noAnswer`.

The words a person sees in the window and the terminal do not change. The agent's own success and
failure lines are in design 2.

### 2. Agent actions (`Sources/MacMoshKit/Agent/AgentActions.swift`, new)

Six actions. Each takes a `StatusChecker`, a `DeskFlow` built with `.window` wording, and a
`WorkhorseStore`, all passed in. Each first checks its arguments (below), then finds the remote Mac
(`store.find`, mapped as in design 1), checks it, saves what it learned with `store.absorb`
(`Sources/MacMoshKit/Status/StatusChecker.swift:218`; warnings go to a passed-in standard-error
writer, because `save` in `Sources/macmosh/Output.swift:17-23` is in the command target, which the
library can't call), then runs `DeskFlow` with a fresh `QuietInteraction`.

Arguments are checked before any ssh and never become a question. A missing, empty, wrong-type or
unknown argument, or any string argument with a NUL or another control character (below U+0020, or
U+007F), is an `isError` result with cause `bad-input` and a sentence that names the argument. NUL
matters because the arguments end up in one remote-command string (`Sources/MacMoshKit/SSH/SSHInvocation.swift:56-58`),
and the folder is not checked locally on the plain `newDesk` path (`DeskFlow.swift:173-175`). A bad
desk name gets `bad-name` from `DeskFlow`'s own check.

| Tool | Arguments | Does | Hints |
|---|---|---|---|
| `list_macs` | none | checks every saved remote Mac, returns each one's state, reason and desks (the rows of `StatusFormat.json`) | `readOnlyHint: true` |
| `list_desks` | `mac` | checks one remote Mac; see `data` below | `readOnlyHint: true` |
| `new_desk` | `mac`, `desk`, `folder` | `newDesk` with `NewDeskRequest.fromFlags(name: desk, folder: folder, reopen: false, noReopen: false, keep: false, permanent: false, command: nil)` (`DeskFlow.swift:44-56`): the same desk as `macmosh desk new <mac> <desk> --folder <folder>`. `firstWindowAfterDesk` is true, so with script 0.12.0 or newer the first window gets the desk's name (`:165-171`); the desk comes back after a restart and is not permanent. The description says the folder must already exist on the remote Mac. | `destructiveHint: false` |
| `rename_desk` | `mac`, `desk`, `newName` | the script-version guard (design 7), then `renameDesk` with `new` given | |
| `add_window` | `mac`, `desk` | `newWindow` | `destructiveHint: false` |
| `remove_desk` | `mac`, `desk` | `removeDesk(kill: true)` (`DeskFlow.swift:255`) | `destructiveHint: true`, and `_meta` `{"anthropic/requiresUserInteraction": true}` on the tool's `tools/list` entry (S7) |

`destructiveHint` is given as `false` on the two tools that only add, because its default is true (S6).

Each action returns one JSON object, the same object `--json` prints (design 5):

- `ok`: true or false.
- `cause`: on failure only, a name from design 1.
- `state` and `reason`: on `not-ready` only, from `StatusFormat.stateName` and `reasonName`
  (`StatusFormat.swift:11-28`), so an agent can tell `locked` from `cant-reach`.
- `message`: on every desk action and every failure. It is
  `DeskFormat.withoutCommand(said.joined(separator: " "))` over `QuietInteraction.said` on success, or
  the result's reason on failure.
- `desk`, `mac` (the remote Mac's id), and `renamedFrom` for a rename: on success of a desk action.
- `data`: on success of the two list tools, with no `message`.
  `list_macs`: the rows `macmosh status --json` prints. `list_desks`:
  `{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"}`, the desk rows of
  `StatusFormat.desksJSON` (`StatusFormat.swift:155-157`, `:188-196`) with the state beside them.

A remote Mac that is not Ready makes `list_desks` an `isError` result with cause `not-ready`, its
`state` and `reason`, and no `data`, as `macmosh desks` exits 1 for it today
(`Sources/macmosh/DesksCommand.swift:25-29`). `list_macs` is never an error for a remote Mac's state:
each row carries it.

The `.window` wording keeps `macmosh` commands out of the failure words: `DeskFormat.message` drops
them from every `.failed` message, including "Run: macmosh status" (`HostCommands.swift:142`) and
"Pair it again with: macmosh pair" (`:176`), and tests pin that (`DeskFormatWindowTests.swift:10-22`,
`:46-51`). What does leak is a success line: `newDesk` says `DeskFormat.created`
through `ui.say` (`DeskFlow.swift:194`), and its second sentence is "Open it from the menu, or run:
macmosh connect <id> <desk>" (`DeskFormat.swift:273-276`). The agent's `message` drops it: running
`withoutCommand` over the joined lines leaves "Created the desk Loft on Attic." `withoutCommand` keeps
a message that is nothing but a command sentence (`:63-67`), so it must run over the joined text, not
line by line. `AgentActionsTests` pins the `new_desk` message to exactly that one sentence.

A `no-answer` failure on `new_desk`, `rename_desk` or `remove_desk` uses
`DeskFormat.windowUnsure(.newDesk / .rename / .remove, desk:, on:)` (`DeskFormat.swift:211-225`):
"MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was
made." It claims neither outcome. `add_window` has no `WindowActionKind`, so it keeps
`HostCommands.noAnswer`.

### 3. The protocol (`Sources/MacMoshKit/Agent/`, new)

- **`JSONLine.swift`.** A small JSON value type, and decoding and encoding of one line. The encoder
  sorts keys and never pretty-prints, so no line holds a newline (S4).
- **`LineReader.swift`.** Reads standard input in chunks with `read(2)`, not `readLine()`, which would
  buffer a whole line before its length could be checked. It splits on `\n`, strips one trailing `\r`,
  and skips a line that is empty or only spaces. Past 1 MiB with no newline it discards bytes up to the
  next newline and hands the loop a "too long" marker, which gets -32600 with no `id`; the next line is
  read as usual. A line that is not valid UTF-8 gets -32700 with no `id`.
- **`ToolCatalog.swift`.** The six tools in a fixed order (S5), each with an `inputSchema` of
  `type: object`, its `properties`, its `required` list and `additionalProperties: false`, and the hints
  above. Descriptions are one short sentence each, in "remote Mac" words.
- **`MCPServer.swift`.** A pure `handle(line) async -> String?` with the actions passed in.

Rules, for both eras:

- A line is one JSON-RPC message; a JSON array (a batch) is not one, so it gets -32600 with no `id`
  (S13).
- A message with no `id` is a notification and never gets a reply, whatever its method, including an
  unknown one. -32601 is only for requests (S13).
  `notifications/cancelled` is read and ignored; cancellation is a non-goal.
- A request's `id` must be a string or an integer (S13). The response echoes
  it as sent: `7` stays a number and `"7"` stays a string. An `id` of `null`, a fraction, an object or
  an array gets -32600 with no `id`, because an error may leave the id out when it can't be read
  (S13).
- Requests are answered one at a time, in the order they arrived. The reader keeps reading while a call
  runs; what it reads waits in a queue and is answered in order afterwards.
- `tools/call` gets -32602 only for an unknown tool or `arguments` that isn't an object (S5). Every other problem with a known tool's arguments is an `isError` result (design 2).
- A tool result has one text block holding the action's JSON object as one line, so `cause` is visible
  to the model in both eras. In the new era the same object also goes in `structuredContent`, which
  the text block mirrors as the spec asks (S13). No `outputSchema` is declared.

The old era (2025-11-25 only; no other legacy version was read for this draft):

- `initialize` answers with `protocolVersion` "2025-11-25", whatever version was asked for: that one
  if it was asked, or else the one version this server has (S14). An old client that can't use it may
  disconnect (S14).
- The result's shape is taken from the 2026-07-28 tools page without `resultType` and
  `structuredContent`, because the 2025-11-25 tools page was not read for this draft. That shape is
  unverified for 2025-11-25.

The new era (2026-07-28):

- Until an `initialize` was seen, every request must carry `_meta` with
  `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities`
  (S1). A missing one gets -32602. A version other than "2026-07-28" gets
  -32022 with `data.supported` and `data.requested` (S2).
- Every result carries `"resultType":"complete"` and
  `_meta["io.modelcontextprotocol/serverInfo"]` (S13).
- `server/discover` answers with `supportedVersions`, `capabilities` and `serverInfo` (S2).
  The optional `instructions` and the caching fields are left out.
- `ping` is answered with an empty result in both eras. Pings exist in 2025-11-25 (S14); whether `ping`
  still exists in 2026-07-28 is unverified, and answering it costs nothing.

The messages, as the golden transcripts pin them (`X.Y.Z` stands for `MacMoshInfo.version`,
substituted in the fixture):

```
# old era
→ {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"example","version":"0.1.0"}}}
← {"id":1,"jsonrpc":"2.0","result":{"capabilities":{"tools":{}},"protocolVersion":"2025-11-25","serverInfo":{"name":"macmosh","version":"X.Y.Z"}}}
→ {"jsonrpc":"2.0","method":"notifications/initialized"}
  (no reply)
→ {"jsonrpc":"2.0","id":"p","method":"ping"}
← {"id":"p","jsonrpc":"2.0","result":{}}
→ {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"new_desk","arguments":{"mac":"Attic","desk":"Loft","folder":"~/code/Loft"}}}
← {"id":2,"jsonrpc":"2.0","result":{"content":[{"text":"{\"desk\":\"Loft\",\"mac\":\"attic\",\"message\":\"Created the desk Loft on Attic.\",\"ok\":true}","type":"text"}],"isError":false}}

# new era
→ {"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}
← {"id":1,"jsonrpc":"2.0","result":{"_meta":{"io.modelcontextprotocol/serverInfo":{"name":"macmosh","version":"X.Y.Z"}},"capabilities":{"tools":{}},"resultType":"complete","supportedVersions":["2026-07-28"]}}
→ {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"_meta":{…both keys…},"name":"new_desk","arguments":{"mac":"Attic","desk":"Loft","folder":"~/code/Loft"}}}
← {"id":2,"jsonrpc":"2.0","result":{"_meta":{…serverInfo…},"content":[{"text":"{\"desk\":\"Loft\",\"mac\":\"attic\",\"message\":\"Created the desk Loft on Attic.\",\"ok\":true}","type":"text"}],"isError":false,"resultType":"complete","structuredContent":{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}}}
→ the same call, id 3, while Attic is Locked
← {"id":3,"jsonrpc":"2.0","result":{"_meta":{…},"content":[{"text":"{\"cause\":\"not-ready\",\"message\":\"Attic · Locked after a restart. …\",\"ok\":false,\"reason\":null,\"state\":\"locked\"}","type":"text"}],"isError":true,"resultType":"complete","structuredContent":{"cause":"not-ready","message":"Attic · Locked after a restart. …","ok":false,"reason":null,"state":"locked"}}}
→ {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"_meta":{…},"name":"list_desks","arguments":{"mac":"Attic"}}}
← {"id":4,"jsonrpc":"2.0","result":{"_meta":{…},"content":[{"text":"{\"data\":{\"desks\":[{\"attached\":0,\"name\":\"Loft\",\"windows\":1}],\"reason\":null,\"state\":\"ready\"},\"mac\":\"attic\",\"ok\":true}","type":"text"}],"isError":false,"resultType":"complete","structuredContent":{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}}}
→ {"jsonrpc":"2.0","id":5,"method":"tools/list","params":{}}
← {"error":{"code":-32602,"message":"Missing _meta io.modelcontextprotocol/protocolVersion."},"id":5,"jsonrpc":"2.0"}
→ the same, id 6, with protocolVersion "2099-01-01"
← {"error":{"code":-32022,"data":{"requested":"2099-01-01","supported":["2026-07-28"]},"message":"Unsupported protocol version"},"id":6,"jsonrpc":"2.0"}

# both eras
→ {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{…,"name":"make_coffee","arguments":{}}}
← {"error":{"code":-32602,"message":"Unknown tool: make_coffee"},"id":7,"jsonrpc":"2.0"}
→ {"jsonrpc":"2.0","id":8,"method":"tools/call","params":{…,"name":"new_desk","arguments":"Loft"}}
← {"error":{"code":-32602,"message":"Invalid params for tools/call: 'arguments' must be an object"},"id":8,"jsonrpc":"2.0"}
→ {"jsonrpc":"2.0","id":9,"method":"tools/call","params":{…,"name":"new_desk","arguments":{"mac":"Attic","desk":"Loft"}}}
← an isError result with {"cause":"bad-input","message":"new_desk needs a folder.","ok":false}, and no ssh
→ {"jsonrpc":"2.0","id":10,"method":"no/such"}
← {"error":{"code":-32601,"message":"Method not found"},"id":10,"jsonrpc":"2.0"}
→ {"jsonrpc":"2.0","method":"notifications/no-such"}
  (no reply)
→ [{"jsonrpc":"2.0","id":11,"method":"ping"}]
← {"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}
→ {"jsonrpc":"2.0","id":null,"method":"ping"}
← {"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}
→ {not json
← {"error":{"code":-32700,"message":"Parse error"},"jsonrpc":"2.0"}
```

The error codes and the example messages for -32602 and -32022 are the spec's (S5, S2). The other `message` texts are this design's own.

### 4. The subcommand (`Sources/macmosh/McpCommand.swift`, new, about 60 lines)

- One line in the subcommand list (`Sources/macmosh/Macmosh.swift:10-28`).
- If standard input is a terminal, it prints the hint on standard error and exits 1. The hint is
  "An AI agent starts this command. To connect Claude Code, run:" and the setup line, built by a library
  function so a unit test pins the words.
- The path in the hint is the path the command was started by: `CommandLine.arguments[0]` as given when
  it starts with `/`; a bare name through `ToolFinder.find` on the PATH (`OpenCommand.swift:44-46`);
  anything else through `Bundle.main.executablePath`, as `OpenCommand.ownPath` does (`:43`). It is not
  resolved through links, so when a person starts it through the Homebrew cask's link, the hint prints
  the link. Whether the link outlives the cask moving the app, and whether `Bundle.main.executablePath`
  resolves links, are unverified. The path is quoted with `ShellQuote.posix`
  (`Sources/MacMoshKit/Run/ShellQuote.swift:7-11`). A unit test checks the hint for
  `/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh`, which comes out in single quotes.
- Otherwise it keeps a private copy of the standard output descriptor for protocol lines, then points
  descriptor 1 at standard error, so a stray write can't break the stream. It sets
  `F_SETNOSIGPIPE` on the protocol descriptor, as `ProcessRunner` does for its pipes (`:233`), and
  ignores SIGPIPE in the process; children get the default back (`:262-269`). A write that fails with
  EPIPE means the client has gone, and the server exits 0. What macOS does on such a write is taken
  from the existing code, not from a man page read for this draft.
- At the end of input (S4), a call that is running finishes and its answer is written, the queued
  requests are answered in order, and then the server exits 0. A single call can take a while: the check
  tries up to three addresses in turn (`Sources/MacMoshKit/Status/StatusChecker.swift:55-58`), then the
  host call has a 15-second limit (`HostCommands.swift:47`) plus a 2-second kill grace and a 2-second
  drain grace (`ProcessRunner.swift:10-13`). The check's own per-address limit was not read for this draft.
- SIGINT and SIGTERM are caught, so their default action doesn't matter here. The handler cancels the
  running call's `Task`. `ProcessRunner`'s cancellation handler then stops the ssh at once
  (`ProcessRunner.swift:62-64`): SIGTERM to its whole process group, SIGKILL after the grace (`:137-143`).
  The server writes nothing more and exits. How the signals are caught (a Dispatch signal source, for
  example) is the builder's choice, and that API's behaviour is unverified here.
- Claude Code's SIGKILL comes 500 ms after its SIGINT (S8), so it can land first. Then the timer that
  enforces the 15-second limit (`ProcessRunner.swift:54-57`) dies with the server. The ssh runs in its
  own process group (`:31`), and has only `ConnectTimeout=5` and no keep-alive option
  (`SSHInvocation.swift:41`), so an orphaned ssh runs until the remote command ends, with no limit
  of MacMosh's. A desk action cut off that way may or may not have happened, and the agent can call
  `list_desks` to see.

### 5. `--json` on the desk commands (`Sources/macmosh/DeskCommand.swift`)

`desk new`, `desk rename`, `desk remove` and `desk window` gain `--json`. With it, the command uses
`QuietInteraction` and `.window` wording, never asks or waits for a key, and calls the same
`AgentActions` function as the matching tool, with a request built from its own flags. So the two
faces give the same cause, message and data, and the rename guard (design 7) covers both. It prints
the action's JSON object as one line on standard output and exits with the code from design 1.

| Case | What comes out | Exit |
|---|---|---|
| An argument-parser error (an unknown flag, a missing `mac`) | usage on standard error from the parser; no JSON | 64, the parser's `validationFailure`, `EX_USAGE` (`.build/checkouts/swift-argument-parser/Sources/ArgumentParser/Utilities/Platform.swift:155-161`, 1.8.2; 64 in the SDK's `usr/include/sysexits.h:100`) |
| `--reopen` with `--no-reopen` (`DeskUsageError`, `DeskCommand.swift:90-91`) | as today, a `ValidationError`; no JSON | 64 |
| `--json` with `--clone`, or `--json` with `--ask` | refused as a `ValidationError`; no JSON | 64 |
| `desk new <mac> --json` with no desk name or no `--folder`; `desk rename <mac> <desk> --json` with no new name | `{"cause":"bad-input","message":"…","ok":false}`; nothing is checked, no ssh | 6 |
| `desk new` success | `{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}` | 0 |
| `desk rename` success | `{"desk":"Den","mac":"attic","message":"Renamed Loft to Den. Tabs that are open on it keep working; their titles may still say Loft.","ok":true,"renamedFrom":"Loft"}` | 0 |
| `desk remove --kill` success | `{"desk":"Den","mac":"attic","message":"Removed the desk Den and closed its windows.","ok":true}` | 0 |
| `desk remove` without `--kill` | as above, with "Removed the desk Den. Anything running in it keeps running." (`DeskFlow.swift:258-259`) | 0 |
| `desk window` success | `{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}` (`DeskFlow.swift:305`) | 0 |
| any failure | `{"cause":"…","message":"…","ok":false}`, plus `state` and `reason` for `not-ready` | design 1 |

`desk new --json` keeps its other flags (`--no-reopen`, `--permanent`, `--command`, `--window-name`):
they go into the request through `fromFlags`, as without `--json`. `desk remove --json` keeps today's
`--kill`: without it the desk's programs keep running, as the plain form does.

Without `--json`, nothing changes: the same words, exit code 1, and the argv the app passes.

### 6. What happens on failure

- **The remote Mac is not Ready.** `gate` stops before any ssh. The agent gets `isError` with
  `not-ready`, the state's sentence, `state` and `reason`; the command line exits 10.
- **An agent and the window act at once.** Only the host script's exit 7 stops a second desk with the
  same name; the list lock plays no part. The board shows an agent's desk at its next background
  check: every 30 seconds while every remote Mac answers, and up to 300 seconds after misses in a row
  (`Sources/MacMoshKit/Menu/PollSchedule.swift:3-14`).
- **An agent removes a desk the window had seen open.** The window lists it under Ended, with Start
  again. `EndedDeskTracker` lists any non-permanent desk that was open in the last Ready check and is
  gone now (`Sources/MacMoshKit/Board/EndedDeskTracker.swift:3-12`); only a removal the window made
  itself is left out, through `expectGone` (`:19-20`; `WindowActionRunner.swift:305`), and a rename
  made elsewhere is matched by its folder and command (`:21-22`), but a removal is not. The same
  happens today after `macmosh desk remove` in a terminal. Question 2 asks whether that is acceptable
  or wants a follow-up issue.
- **A slow remote Mac.** Design 4 gives the parts of a call's time; the whole call's length is
  unverified. Claude Code fails a call after about 28 hours overall, or after 30 minutes with no
  response or progress on stdio, unless a server's `timeout` says otherwise (S12). Other clients'
  limits are unverified.
- **A timeout after the remote Mac acted.** The cause is `no-answer`, and for a new desk, a rename or a
  removal the words claim neither outcome (`DeskFormat.windowUnsure`, design 2). `no-answer` also covers
  an ssh connect timeout, where nothing reached the remote Mac and nothing happened. Nothing retries,
  because making a desk twice is not harmless.
- **A client that ignores `requiresUserInteraction`.** Only Claude Code's documentation covers it (S7).
  Annotations alone are hints (S6). The README says that other clients may remove a desk without asking.
- **The app is moved.** The registered path breaks. Running the hint again gives the new line. How the
  client reports a missing server is unverified.
- **The app lives somewhere other than `/Applications`.** That holds for a drag install. The cask
  declares a `binary` link to `Contents/Helpers/macmosh` (`macos-release-protected.yml:371`); where
  Homebrew puts the app and the link is unverified. The README tells cask users to run `macmosh mcp`
  in a terminal and copy the line it prints, which names the link (design 4).

### 7. An older version on the other side

- **An older host script on the remote Mac.** An outdated status protocol makes the state
  `notSetUp(hostScriptOutdated)` (`Sources/MacMoshKit/Status/WorkhorseState.swift:12`), and `gate` stops
  it. But `desk-rename` arrived in script 0.6.0 (commit f71fe3a), while the status protocol is still 1
  (`host/macmosh-host:8`), so an older script passes `gate`. On it, an unknown subcommand falls to
  `main`'s default branch, which prints the whole usage text on standard error and returns 2
  (`host/macmosh-host:2544-2547`, `:2645-2648`; not through `mm_usage_error`), and
  `HostCommands.scriptMessage` would keep only its last line (`HostCommands.swift:191-198`), which means
  nothing to an agent. So `AgentActions.renameDesk` checks the script's version first, as `nameWindow`
  does (`DeskFlow.swift:311-326`): below 0.6.0 it stops before any ssh with `needs-newer-script` and
  "Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has 0.5.0." The guard lives in
  `AgentActions`, not in `DeskFlow`, so the window's and the terminal's words don't change.
  `add_window` and `remove_desk` are older than rename; whether a script that old can still pass `gate`
  was not checked for this draft.
- **An older MCP client.** It sends `initialize` and is served the old era (S3).
- **A newer protocol version than this server knows.** It gets -32022 with the supported list (S2).
  That is a recognized modern error, so the client uses a version from the list instead of falling
  back (S3).
- **An older Claude Code.** Claude Code's v1 runtime is built on the 1.x SDK; v2 adds 2026-07-28 and asks
  stdio servers for it by default (S10). Both eras are served. If a build that speaks only the old era
  shipped first, Claude Code could skip asking the upgraded server about 2026-07-28 for up to 7 days
  unless `MCP_PROTOCOL_NEGOTIATION=auto` is set (S11). The page's example of when that happens is a
  server that exits when asked; whether an old-era-only answer also starts the wait is unverified. This
  is why both eras land in one pull request (The work).
- **An in-app update while the server runs.** An update swaps the app bundle with
  `renamex_np(RENAME_SWAP)` (`Sources/MacMoshKit/Update/UpdateSwap.swift:3-8`) while `macmosh mcp` may be
  running from `Contents/Helpers`. The running server keeps its old code until the client starts it
  again. What happens to a running binary after its bundle is swapped and the old copy is cleared away
  is unverified. The README says to restart the agent client after an update.

## How it is tested

All in `MacMoshKitTests` unless marked. Tests use `FakeRunner`
(`Tests/MacMoshKitTests/Support/FakeRunner.swift`), `FixedHints`
(`Tests/MacMoshKitTests/Support/FixedHints.swift:5`) and `temporaryPaths()`, never `Paths.standard()`.

- **`DeskResultCauseTests`.** Each `HostCommandError` maps to its cause; each `StoreError` maps to
  `unknown-mac`, `ambiguous-mac` or `settings-unreadable`; `gate` gives `not-ready`; a timeout gives
  `no-answer`; one test per failure site listed in design 1; the reason words are unchanged; the
  hand-written `==` still matches the old assertions.
- **The changed existing tests.** `HostCommandsTests`' timeout row expects `.noAnswer`;
  `DeskFormatWindowTests`' list gains `.noAnswer`; both wordings of `.noAnswer` give
  `HostCommands.noAnswer` (design 1).
- **`AgentActionsTests`.** For every tool: Ready; Locked, with no host ssh recorded and `state`
  `locked` in the object; host exits 4, 6 and 7 (6 gives `bad-input`); a timeout, with the
  `windowUnsure` words; a missing, empty, wrong-type and unknown argument, and a NUL and a control
  character in each string argument, each giving `bad-input` with no ssh and no question.
  `new_desk`'s argv carries `--window-name Loft` and `--reopen`, and its message is exactly "Created the
  desk Loft on Attic." `remove_desk` sends `--kill`. `rename_desk` on script 0.5.0 gives
  `needs-newer-script` with no ssh. `list_desks` on a Ready Mac returns `data` with `state` and the desk
  rows, and on a Locked Mac an `isError` with `not-ready`. `list_macs` returns the rows.
- **`JSONLineTests`.** -32700 for bad JSON and for invalid UTF-8; -32600 for a batch, a null id and
  a fraction id; -32601; no encoded line holds a newline; Unicode survives a round trip; a line with
  no newline past 1 MiB gets -32600 and the next line is still answered; a blank line is skipped; a
  CRLF line is read as its LF form.
- **`MCPServerTests`.** Golden `.jsonl` transcripts in `Tests/MacMoshKitTests/Fixtures/mcp/` (the
  folder is already excluded from the target, `Package.swift:25`), with every message of design 3: the
  old handshake and ping; the new era with a missing `_meta` (-32602) and an unknown version (-32022);
  an unknown tool; `arguments` that isn't an object; a missing argument as an `isError` result; an
  unknown notification with no reply; ids of both types echoed as sent; a byte-for-byte `tools/list`
  that also pins the hints, `requiresUserInteraction` in `remove_desk`'s entry and the description
  words; two lines give two answers in order; a request read while a call runs is answered after it.
  The fixtures carry `@VERSION@` where `serverInfo` has the version, and the test puts in
  `MacMoshInfo.version` (`Sources/MacMoshKit/MacMoshKit.swift:3`), so a version bump breaks nothing.
  A test checks that no description says "workhorse".
- **`McpHintTests`.** The hint's words, and the path with a space in single quotes (design 4).
- **`DeskJSONTests`.** Every row of the `--json` table in design 5, and the exit-code table in
  design 1, built by library functions.
- **Smoke step in `scripts/check.sh`**, between `swift build` (`:30`) and the test targets (`:34`), so it
  fails fast. It runs on both required CI checks. With `MACMOSH_SUPPORT_DIR` set to a fresh `mktemp -d`
  folder and no remote Macs saved, it pipes a transcript into `.build/debug/macmosh mcp` and compares
  standard output byte for byte with the expected file, after putting the version in the way
  `scripts/build-app.sh:84-85` reads it. That proves standard output carries only protocol lines and the
  server exits at the end of input. It then runs `desk new Attic Loft --folder ~/x --json` and expects the
  `unknown-mac` line and exit 12. Both stop before any ssh or key file, because the saved list is empty
  (`DeskCommand.swift:7-11`). The deadline loop follows the pattern `scripts/ci/drive-window.sh` already
  uses (`:178-179`, `:278-279`, `:298`): a background job, its recorded PID, a polled deadline, and a
  kill of that PID only. `check.sh` runs under `set -euo pipefail` (`:3`), so each exit status is caught
  with `|| status=$?`:

  ```bash
  echo "check.sh: macmosh mcp and desk --json on the built binary"
  smoke=$(mktemp -d)
  version=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift)
  sed "s/@VERSION@/$version/g" Tests/MacMoshKitTests/Fixtures/mcp/smoke-out.jsonl > "$smoke/expected"

  # Runs "$@" with standard input from $1 and a deadline of 30 seconds; its exit status goes in $status,
  # its standard output in $smoke/out.
  run_with_deadline() {
      local input=$1; shift
      MACMOSH_SUPPORT_DIR="$smoke/support" "$@" < "$input" > "$smoke/out" 2> "$smoke/err" &
      local pid=$! deadline=$((SECONDS + 30))
      while kill -0 "$pid" 2>/dev/null; do
          if [ "$SECONDS" -ge "$deadline" ]; then
              kill "$pid"
              echo "check.sh: FAILED: $* did not finish within 30 seconds" >&2
              exit 1
          fi
          sleep 1
      done
      status=0
      wait "$pid" || status=$?
  }

  run_with_deadline Tests/MacMoshKitTests/Fixtures/mcp/smoke-in.jsonl .build/debug/macmosh mcp
  [ "$status" -eq 0 ] || { echo "check.sh: FAILED: macmosh mcp exited $status" >&2; exit 1; }
  cmp "$smoke/expected" "$smoke/out"

  run_with_deadline /dev/null .build/debug/macmosh desk new Attic Loft --folder '~/x' --json
  [ "$status" -eq 12 ] || { echo "check.sh: FAILED: desk new --json exited $status, expected 12" >&2; exit 1; }
  grep -qx '{"cause":"unknown-mac",.*"ok":false}' "$smoke/out"
  ```

- **Not reached:** the argument-parser wiring beyond the smoke step, the signal handler, real ssh, and a
  real client. Any focused local run also includes `AppBundleTests` and `ReleaseScriptRulesTests`.
- **Only a person at a Mac:** one sitting after merge. Register the server in Claude Code, then make
  Loft on Spare, see it in `list_desks`, rename it to Den, add a window, and remove it, answering the
  prompt. The agent reads both Macs over ssh; the owner gives only eyes and the "Yes".

## The work

Sizes: S is under half a day, M about a day.

| # | Task | Size | Before the owner decides? |
|---|---|---|---|
| 1 | `DeskFailure`, `DeskResult.cause` at every site, the hand-written `==`, `HostCommandError.noAnswer` with the two `DeskFormat` switches and the three changed tests (design 1), tests | M | Yes |
| 2 | The action's JSON object, the `--json` table and the exit-code table in the library, tests | S | Yes, but question 4 may change the wording and the promise |
| 3 | `--json` on `desk new`, `rename`, `remove`, `window`, through `AgentActions` | M | Yes |
| 4 | `JSONLine` codec and `LineReader`, tests | S | Yes |
| 5 | `MCPServer`, both eras, golden transcripts | M | Yes |
| 6 | `AgentActions` for list, new, rename (with its guard) and window, argument checks, tests | M | Yes, with question 3's default |
| 7 | `remove_desk` action and its catalog entry | S | No: waits for question 2 |
| 8 | `ToolCatalog` and its golden `tools/list` | S | After 6 and 7 |
| 9 | `macmosh mcp` subcommand, descriptor swap, SIGPIPE, signals, terminal hint, `McpHintTests` | S | Yes |
| 10 | `check.sh` smoke step and fixtures | S | Yes |
| 11 | README section in remote-Mac words (the cask case, `macmosh folders --json`, restart after an update), run through unslop and checked against the draft | S | After 1 to 10 |
| 12 | Owner sitting with Claude Code | S | After merge |

The plan is two child issues of #99, each one pull request: the command-line half first (tasks 1 to 3,
which stand alone; `AgentActions` for task 3 comes with it), then MCP (tasks 4 to 11), with both eras
in that one pull request so no old-era-only build ships (design 7, S11). The owner can still ask for
one pull request instead.

## Questions for the owner

1. Where does the server run? **(a) On the Mac you sit at, over stdio (recommended)**; (b) also on the remote Mac, as a later issue.
2. Which actions may an agent take without asking? **(a) Make a desk, rename it and add a window without asking; remove always asks in Claude Code and closes the desk's windows, and the window then lists the desk under Ended, as it does today after `macmosh desk remove` in a terminal (recommended)**; (b) as (a), plus a follow-up issue so the window doesn't list an agent's removal under Ended; (c) rename asks every time too, through `requiresUserInteraction`; (d) no remove in the first version.
3. What does "states" cover? **(a) The remote Mac's state and the desk list: name, windows, attached (recommended)**; (b) also reopen, permanent and folder, in camelCase keys; (c) also what runs inside a desk.
4. Are the `--json` exit codes, causes and line shapes a stable interface from the first release that has them, and in whose words? **(a) Stable from that release, in the window's words with no `macmosh` commands, the same as the agent gets (recommended)**; (b) stable, in the terminal's words; (c) marked as subject to change for one release.
5. May an agent type into a desk or read its screen? **(a) Not in #99; a new issue if wanted (recommended)**; (b) plan it into #99.

## Sources

All read on 14 December 2026.

- S1. "The **current** protocol version is [**2026-07-28**]" —
  https://modelcontextprotocol.io/docs/2026-07-28/learn/versioning.md.
  "There is no negotiation handshake. Every request carries its protocol version, and the server
  accepts or rejects each request independently" and "Every request declares the protocol version it
  is using via the `io.modelcontextprotocol/protocolVersion` key in its `_meta` field" —
  https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning.md.
  The table "Per-request protocol fields" marks two `_meta` keys as required:
  `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities`. "A request
  missing any required field is malformed; the server **MUST** reject it with JSON-RPC error code
  `-32602` (Invalid params)." — https://modelcontextprotocol.io/specification/2026-07-28/basic.md.
- S2. "`server/discover` lets a client query a server's supported protocol versions, capabilities, and
  identity before sending any other requests. Servers **MUST** implement it." —
  https://modelcontextprotocol.io/specification/2026-07-28/server/discover.md.
  "it **MUST** respond with an `UnsupportedProtocolVersionError` listing the versions it does support"
  (example code -32022) — https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning.md.
  The error's `data` is `{ supported: string[]; requested: string }` —
  https://modelcontextprotocol.io/specification/2026-07-28/schema.md.
- S3. "A server that wishes to support both legacy clients ... and modern clients ... **MAY** implement
  both behaviors." Compatibility matrix: "Modern | Legacy | Fails." and "Dual-era | Legacy | Works.
  stdio: the probe returns a non-modern error or times out, and the client falls back to
  `initialize`." — https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning.md.
  "The server returns a recognized modern JSON-RPC error such as `UnsupportedProtocolVersionError`:
  the server is modern but does not support the requested version. Use one of the versions in its
  advertised `supported` list. Do **not** fall back to `initialize`." —
  https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio.md.
  "The client **MUST** initiate this phase by sending an `initialize` request" —
  https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle.md.
- S4. "Messages are delimited by newlines, and **MUST NOT** contain embedded newlines"; "The server
  **MUST NOT** write anything to its `stdout` that is not a valid MCP message"; "The server **MAY**
  write UTF-8 strings to `stderr` for any logging purposes"; "Servers **SHOULD** exit promptly when
  their standard input is closed or reads return end-of-file." —
  https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio.md.
- S5. Tool execution errors, among them "Input validation errors (e.g., date in wrong format, value out
  of range)", "are reported in tool results with `isError: true`"; protocol errors are "Unknown tool"
  and "Malformed requests (requests that fail to satisfy CallToolRequest schema)"; "Servers **SHOULD**
  return tools in a deterministic order"; for no parameters, "`{ "type": "object",
  "additionalProperties": false }` - **Recommended**" —
  https://modelcontextprotocol.io/specification/2026-07-28/server/tools.md.
  "**Tools**: Unknown tool name, or a request that does not satisfy the `CallToolRequest` schema.
  Invalid tool arguments are instead reported as tool execution errors, with `isError` set to true";
  "Any errors that originate from the tool SHOULD be reported inside the result object, with `isError`
  set to true, *not* as an MCP protocol-level error response." —
  https://modelcontextprotocol.io/specification/2026-07-28/schema.md.
- S6. "Clients should never make tool use decisions based on `ToolAnnotations` received from untrusted
  servers." `destructiveHint`: "If true, the tool may perform destructive updates to its environment.
  If false, the tool performs only additive updates. ... Default: true" —
  https://modelcontextprotocol.io/specification/2026-07-28/schema.md.
- S7. "you can mark a tool as requiring explicit approval by setting
  `_meta["anthropic/requiresUserInteraction"]` to `true` in the tool's `tools/list` response entry",
  with the example entry `{"name": "grant_access", "description": "...", "_meta":
  {"anthropic/requiresUserInteraction": true}}`. Claude Code "shows that tool's permission prompt on
  every call Claude makes, even in `acceptEdits`, `auto`, and `bypassPermissions` permission modes ...
  In `dontAsk` mode, or a `-p` run with nothing to answer the prompt, Claude Code denies the call
  instead." "Other tools from the same server keep their normal permission behavior." —
  https://code.claude.com/docs/en/mcp.md.
- S8. "On macOS and Linux: Claude Code sends `SIGINT`, then `SIGTERM` if the process is still running
  100 milliseconds later, then `SIGKILL` after a further 400 milliseconds." —
  https://code.claude.com/docs/en/mcp.md.
- S9. "Each command writes to local scope unless you add `--scope project` or `--scope user`." and
  "the `--` (double dash) separates Claude's own options, such as `--transport`, `--env`, and
  `--scope`, from the command and arguments that run the server. Everything after `--` is passed to
  the server untouched." — https://code.claude.com/docs/en/mcp.md.
- S10. "The v1 runtime is built on MCP TypeScript SDK 1.x. The v2 runtime is the same code on MCP
  TypeScript SDK 2.0, which adds MCP protocol revision 2026-07-28." On v2, Claude Code "Asks HTTP,
  stdio, and claude.ai connector servers whether they support the newer revision and uses it with
  those that do." "Claude Code asks stdio servers for that revision by default." —
  https://code.claude.com/docs/en/mcp.md.
- S11. "With that variable unset, Claude Code can skip asking a stdio server for 7 days, for example
  after the server exits when asked. To have an upgraded server asked sooner, set `auto`." —
  https://code.claude.com/docs/en/mcp.md.
- S12. "If the variable is unset, the limit is about 28 hours"; "By default, a call with no response or
  progress fails after 30 minutes on stdio servers"; a server's `timeout` "caps the whole call ... and
  overrides `MCP_TOOL_TIMEOUT`" — https://code.claude.com/docs/en/mcp.md.
- S13. "Requests **MUST** include a string or integer ID." "Unlike base JSON-RPC, the ID **MUST NOT** be
  `null`." "The `result` **MUST** include a `resultType` field". Error responses "**MUST** include the
  same ID as the request they correspond to (except in error cases where the ID could not be read due
  to a malformed request)". Notifications: "The receiver **MUST NOT** send a response." Servers
  "**SHOULD** include the following `io.modelcontextprotocol/*` field in every result's `_meta`", and
  the table under that sentence has one row, `io.modelcontextprotocol/serverInfo` —
  https://modelcontextprotocol.io/specification/2026-07-28/basic.md. "Each message is a single JSON-RPC request, notification, or response." —
  stdio.md as in S4. "For backwards compatibility, a tool that returns structured
  content SHOULD also return the serialized JSON in a TextContent block." — tools.md as in S5.
- S14. "If the server supports the requested protocol version, it **MUST** respond with the same
  version. Otherwise, the server **MUST** respond with another protocol version it supports." "If the
  client does not support the version in the server's response, it **SHOULD** disconnect." The
  example answer carries `protocolVersion`, `capabilities` and `serverInfo`; pings may be sent before
  the server has answered `initialize` —
  https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle.md.

Unverified: whether `ping` still exists in 2026-07-28; how long Claude Code waits for a stdio
`server/discover` probe; whether an old-era-only answer starts Claude Code's 7-day wait; the 2025-11-25
tool result shape; how Claude Code lays out a call and its prompt; whether Claude Code signals the
server's process group; the setup and time limits of clients other than Claude Code; whether Claude
Code reads `destructiveHint`; what Homebrew does with the cask's `binary` line and where it installs
the app; whether `Bundle.main.executablePath` resolves links; what happens to a running binary when
its bundle is swapped by an update; the signal-catching API's behaviour.

Not read for this draft: the bodies of `WindowActionRunner` beyond `:300-310` and `:383-395`, `Board`,
`NewDeskForm`, the other command-line commands, most test bodies, the check's per-address time limit,
and issue #95.
