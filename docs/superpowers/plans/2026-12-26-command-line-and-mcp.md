# A command line and an MCP server for agents (#99): Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An agent on the Mac you sit at can list remote Macs and their desks, make, rename and remove a desk and add a window with no terminal prompt, through `macmosh desk … --json` (one JSON line, an exit code per cause) and through `macmosh mcp` (an MCP server over stdio that speaks both protocol eras), with `remove_desk` asking the person every time in Claude Code.

**Architecture:** `DeskResult` gains a failure `cause`; a new `Sources/MacMoshKit/Agent/` folder holds `AgentActions` (the six actions, in the window's words, with `QuietInteraction`), `AgentResult` (the one JSON object both faces print), and, in part 2, a hand-written JSON-RPC layer (`JSONLine`, `LineReader`, `ToolCatalog`, `MCPServer`). The `macmosh` target only wires flags, descriptors and signals; everything a test can reach lives in the library. A smoke step in `scripts/check.sh` runs the built binary's `desk new --json` (part 1) and `mcp` (part 2).

**Tech Stack:** Swift 6, Swift Testing, Foundation (`JSONEncoder`/`JSONDecoder`, `read(2)`, `dup`/`dup2`, `fcntl`, Dispatch signal sources), swift-argument-parser 1.8.2 (already the one package), bash for `scripts/check.sh`. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-14-command-line-and-mcp-design.md`, approved on 15 December 2026 with answer (a) to all five questions: the server runs on the Mac you sit at over stdio; make, rename and add a window go without asking, remove always asks in Claude Code and closes the desk's windows, and the window then lists the desk under Ended; "states" means the remote Mac's state and the desk list (name, windows, attached); the `--json` causes, exit codes and line shapes are stable from their first release, in the window's words with no `macmosh` command; no typing into a desk. Line references below are to `main` at bfd2e2f7, read on 26 December 2026 (`.superpowers/run-2026-12-14/research/99-plan/map-{a,b,c}.md`); the design's own line numbers are from 03ee659 and many have moved. Where this plan and the design differ, the Rulings say why; otherwise the design wins.

## Global Constraints

- **Two pull requests, each with its own child issue of #99.** Part 1 (Tasks 1 to 5, the command line) is one branch and one pull request; part 2 (Tasks 6 to 13, MCP) is a second, made after part 1 merges, with both protocol eras in it so no old-era-only build ships (design 7, S11). One commit per task, tests first. A change after review is a new commit. Never amend, rebase, reset, force-push or stash.
- **Commits and pull requests say "Part of #N"** (N the child issue; the pull request body also says "Part of #99"). Never "closes", "fixes" or "resolves" followed by a number, anywhere in a commit or a pull request body; check `closingIssuesReferences` is empty before merge.
- **No third-party dependency.** `Package.swift` does not change. The protocol is written by hand on Foundation (design, anti-goals: "A new Swift package or bundled library. The protocol is written by hand.").
- **Words a user reads.** No new words a person or an agent reads without the maintainer's approval. Every new string is in "Words a person or an agent reads" below, marked **fixed** (the approved design gives it word for word), **existing** (already in the product) or **draft** (needs approval in the pull request's review). A builder uses the table's text exactly and adds no other words, help lines or comments meant for a person.
- **"Remote Mac", never "workhorse"** in anything a person or an agent reads: tool names, tool and property descriptions, every `message`, help text, the README, comments' prose. Code identifiers keep `workhorse` (`Workhorse`, `WorkhorseStore`, `WorkhorseChecking`). The README calls the Mac you sit at "the daily Mac", its own defined term (`README.md:15-18`). Apple silicon only; no Intel. Straight `'`, never U+2019.
- **Placeholders only** in tests, fixtures, the README, commits and pull requests: alex, Attic, Spare, Den, Loft, Shed, 192.168.1.20, example.com, user@example.com, `io.example.macmosh`, versions `X.Y.Z` or `0.1.0` (script versions such as `0.12.0` are product facts and allowed). No number, name or path recorded on a real Mac goes into any fixture; fixtures are written from the code's own output over sample data.
- **Tests never touch real data:** `temporaryPaths()` or `Paths.test`, never `Paths.standard()` (the text `Paths.standard(` anywhere under `Tests/` fails `scripts/check.sh:10`). Every ssh in a test goes to `FakeRunner`; checks come from `ScriptedChecker` (`Tests/MacMoshKitTests/Support/RecoverySamples.swift:111-132`) or a stand-in. A test that blocks on a pipe does it on a thread of its own (`runOnOwnThread`, `Tests/MacMoshKitTests/Support/OwnThread.swift:12-20`): CI's `strict-pool` job (`.github/workflows/ci.yml:149-164`) hangs on a blocked shared thread.
- **No blocking work on Swift's shared threads** in the library: `store.absorb` runs through `awaitOnOwnThread` (`Sources/MacMoshKit/Run/OwnThread.swift:13-20`) and the header there (`:3-8`) names the new save; `LineReader`'s `read(2)` loop runs on a `Thread` of its own, as `ProcessRunner`'s collector does (`Sources/MacMoshKit/Run/ProcessRunner.swift:170-187`).
- **Nothing changes** in the host script, `HostScriptSource.swift`, `Package.swift`, `scripts/build-app.sh`, the app target, the argv the app passes (`Sources/MacMoshKit/Board/ButtonRules.swift:69-113`), any existing exit code, any existing JSON shape (`StatusFormatTests` stays as it is), or the plain (no `--json`) forms' words and exit codes.
- **Never** write the two-word certificate-type phrase followed by "Application" and a colon (`AppBundleTests.theSigningIdentityIsNeverInTheRepo`).
- **Commands for builders.** Every build and test as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, one at a time, in the foreground, output to `<scratch>/99-task<N>-<what>.txt` (the coordinator names `<scratch>`), reading only the failing tail. Only `swift build` and focused `swift test --filter '<suites>'`; never the whole suite and never `scripts/check.sh` (CI's `check (macos-15)` and `check (macos-26)` run it). Every task's verification runs its own suites with `AppBundleTests` in one command, then `ReleaseScriptRulesTests` alone. `swift test --filter` exits 0 when nothing matches: the log must show `Test run with N tests` with N > 0. No `rm` (move to `~/.Trash`), no inline `bash -c`/`sh -c`, no `kill`/`pkill` by pattern, no network, no push: a builder commits and stops. Never start the app or run `open`, `osascript`, `ssh`, `mosh`, `tmux`, `sudo`, `brew`, `gh`.
- **Outside facts** in code comments cite their source (the design's S-number and URL, or the man page), or say "unverified".

## Words a person or an agent reads

| Where | Text | Status |
|---|---|---|
| `McpHint.text`, line 1 | `An AI agent starts this command. To connect Claude Code, run:` | fixed |
| `McpHint.text`, line 2 | `  claude mcp add --transport stdio --scope user macmosh -- <path> mcp` (`<path>` through `ShellQuote.posix`) | fixed |
| README heading | `Let an AI agent manage your desks` | fixed |
| README setup line | `claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp` | fixed |
| README section prose (Task 13) | the points listed in Task 13 | settled 28 December 2026 |
| Cause names | `unknown-mac`, `ambiguous-mac`, `settings-unreadable`, `not-ready`, `bad-name`, `bad-input`, `needs-newer-script`, `nobody-logged-in`, `no-such-desk`, `server-did-not-start`, `already-exists`, `folder-exists`, `git-missing`, `no-answer`, `failed` | fixed |
| Cause name | `another-account-at-screen` (Ruling R1) | approved 26 December 2026 |
| JSON keys | `ok`, `cause`, `state`, `reason`, `message`, `desk`, `mac`, `renamedFrom`, `data` | fixed |
| Tool names | `list_macs`, `list_desks`, `new_desk`, `rename_desk`, `add_window`, `remove_desk`; `serverInfo.name` `macmosh` | fixed |
| `list_macs` description | `Lists every remote Mac with its state and its desks.` | draft |
| `list_desks` description | `Lists the desks on a remote Mac.` | draft |
| `new_desk` description | `Makes a desk on a remote Mac, in a folder that already exists there.` (the design requires the folder sentence) | draft |
| `rename_desk` description | `Renames a desk on a remote Mac.` | draft |
| `add_window` description | `Adds a window to an open desk on a remote Mac.` | settled 28 December 2026 |
| `remove_desk` description | `Removes a desk from a remote Mac, closing its windows and ending whatever runs in them.` | settled 28 December 2026 |
| property `mac` | `The remote Mac's id from list_macs, or its name.` | settled 28 December 2026 |
| property `desk` | `The desk's name.` (`DeskCommand.swift` argument help) | existing |
| property `folder` | `The folder on the remote Mac, a full path or one starting with ~.` (first sentence of `desk new --folder` help) | existing |
| property `newName` | `The new name: letters, digits, - and _ only.` (first sentence of `desk rename` argument help) | existing |
| `bad-input`, missing or empty, tool | `<tool> needs a <key>.`, e.g. `new_desk needs a folder.` | fixed (the example); the pattern for the other keys is draft |
| `bad-input`, missing or empty, command line | `<command> needs <label>.`: `desk new needs <desk>.`, `desk new needs --folder.`, `desk rename needs <new-name>.`, and for an empty positional `desk new needs <mac>.`, `desk remove needs <desk>.` and so on (`<command>` is `commandName`; `<label>` is `<mac>`, `<desk>`, `--folder` or `<new-name>`) (R18) | approved 26 December 2026 |
| `bad-input`, wrong type (tool) | `<key> must be a string.` | draft |
| `bad-input`, unknown argument (tool) | `<tool> has no argument <key>.` | draft |
| `bad-input`, control character | `<label> can't contain a control character.` (`<label>` is the key, or `<mac>`, `<desk>`, `--folder`, `<new-name>`, `--command`, `--window-name` on the command line) | approved 26 December 2026 |
| `ambiguous-mac` | `More than one remote Mac is called "Attic". Use its id.` (today's sentence with its command cut) | approved 26 December 2026 |
| `unknown-mac` | `No remote Mac called "Attic".` (`StatusFormat.storeMessage` through `withoutCommand`) | existing |
| Rename guard | `Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has 0.5.0.` | fixed |
| Rename guard, version unknown | `… and Attic has an older one.` (as `nameWindowNeedsNewerScript`) | approved 26 December 2026 |
| Success and failure words | `Created the desk Loft on Attic.`, `Renamed Loft to Den on Attic.`, `Removed the desk Den and closed its windows.`, `Removed the desk Den. Anything running in it keeps running.`, `Added a window to Loft.`, `DeskFormat.message(…, for: .window)`, `DeskFormat.notReady(…, for: .window)`, `DeskFormat.windowUnsure`, `HostCommands.noAnswer` | existing |
| `--json` help, four commands | `Print JSON for programs instead of words for a person.` (`DesksCommand.swift:14`) | existing |
| Usage errors (exit 64) | `--json and --clone can't be used together.`, `--json and --ask can't be used together.` | approved 26 December 2026 |
| Save warning on standard error | `macmosh: could not save what was learned about <name>: <words>` (`Output.swift:20`) | existing |
| JSON-RPC errors | `Parse error`, `Invalid Request`, `Method not found`, `Missing _meta io.modelcontextprotocol/protocolVersion.`, `Unsupported protocol version`, `Unknown tool: <name>`, `Invalid params for tools/call: 'arguments' must be an object` | fixed |
| JSON-RPC errors | `Missing _meta io.modelcontextprotocol/clientCapabilities.`, `Invalid params for tools/call: 'name' must be a string` (the fixed patterns, other key) | draft |

## Review Focus

1. **A multibyte character split across two reads** of standard input must give one valid line, not -32700: `LineSplitter` splits bytes and decodes a whole line (Task 6, `aCharacterSplitAcrossReadsIsOneLine`).
2. **Standard input closes while a call runs**: the call's answer and every queued answer are written, in order, then the loop ends (Task 10, `theEndOfInputWaitsForTheRunningCallAndTheQueue`).
3. **The remote Mac given by name in another case** (`ATTIC`) is found, and the result's `mac` is its id `attic` (Task 4, `aMacFoundByNameAnswersWithItsId`).
4. **Two saved remote Macs with the same name** give `ambiguous-mac`, exit 14, words that say to use its id, and no check (Task 4, `twoMacsWithOneNameAskForTheId`).
5. **An older desk whose name starts with `--`**, removed by `remove_desk`, sends `desk-remove --kill -- --old` (Task 4, `aDashNamedDeskIsRemovedWithDoubleDash`).

## Rulings

> **Note of 28 December 2026.** The whole-branch review of part 2 changed four things after the tasks below were written; the code and the fixtures are the record. A new-era `ping` answers with `resultType`, and a request cancelled while it waits in the queue is not started (both under R10's dated paragraph). The `remove_desk` and `add_window` descriptions and the `mac` property have the texts in the table above, not the ones in Task 8's step. The README section follows the pull request's text, not Task 13's points on a moved app and on Ended. Part 2's draft words are settled, so open point 1 has nothing left in it.

Each: what was decided, why, and what it costs if wrong.

- **R1. `HostCommandError.anotherAccountAtScreen` (added after the design, #294) gets its own cause `another-account-at-screen`, exit 3.** The host script exits 3 for it, the design's rule is "3 to 9 are the host script's own, used only where the meaning is the same", and its remedy differs from `nobody-logged-in`. If wrong: one more name in a stable list; folding it later breaks the interface, so it must be settled before part 1 is released.
- **R2. `not-ready` keeps exit 10** although script 0.14.4 now returns 10 from `folders` (`host/macmosh-host:2099`, `HostCommands.swift:133-141`). `folders` is not a `--json` desk command and maps to `failed`, so no `--json` line can carry the host's 10. The design's sentence "3 to 9 are the host script's own" is still true; only "10 is free" is not. If wrong: a reader of the host script may think 10 means the same in both.
- **R3. Rename's success words are main's, `Renamed Loft to Den on Attic.`** (`DeskFlow.swift:298`, `DeskFormat.swift:190`, pinned by `HostCommandsTests.theTerminalsRenameLineIsTheWindows`), not the design's older sentence (design lines 62, 555), which #418 replaced. It is the window's wording that answer 4 (a) asks for. The design settles it itself: `message` is `withoutCommand` over what `DeskFlow` said with `.window` wording (design 2), so `AgentActions` writes no rename sentence of its own and the line takes whatever the window says. What answer 4 (a) makes stable is the keys, the causes and the exit codes; the message follows the window.
- **R4. `AgentActions` (all desk actions, argument checks, the rename guard) lands in part 1**, because `--json` runs through it (design: "`AgentActions` for task 3 comes with it"). Part 2 adds only the list actions, the JSON-argument layer and the tool dispatch. Design tasks 6 and 7 are split that way.
- **R5. `JSONValue` and its encoder land in part 1 (Task 3)**, so the MCP text block and the `--json` line come from one encoder: `JSONEncoder` with `[.sortedKeys, .withoutEscapingSlashes]`, as `StatusFormat.encode` (`StatusFormat.swift:367-372`). Decoding uses `JSONDecoder` into the same enum, trying null, Bool, Int64, Double, String, array, object in that order; an id is valid only as `.string` or `.int`. If `JSONDecoder` turns out to blur `true` and `1`, Task 6's test fails and the builder stops and reports.
- **R6. The `desk new --json` half of the smoke step moves to part 1 (Task 5)**, with a `--json --ask` refusal check, so part 1 does not ship `--json` untried on the built binary. Part 2 adds the `mcp` half above it.
- **R7. `AgentActions` takes `any WorkhorseChecking`** (`Sources/MacMoshKit/Connect/Recovery.swift:5-9`; `StatusChecker` conforms) and `HostCommands`, and builds its own `DeskFlow(commands:wording: .window)`, so no caller can hand it the terminal's wording. `list_macs` checks in a task group that keeps the list's order. It also takes `now: @Sendable () -> Date` for `StatusFormat.json`.
- **R8. `list_macs`' `data` is exactly `macmosh status --json`'s rows**, parsed back from `StatusFormat.json(_:now:)` into `JSONValue` (the rows are private, `StatusFormat.swift:280-315`); `list_desks`' `data.desks` is parsed back from `StatusFormat.desksJSON`. The rows' `hint` stays the terminal's, as the design says ("the rows `macmosh status --json` prints"). `list_desks` carries `mac`; `list_macs` does not (design transcript line 476).
- **R9. The rename version floor moves** from `WindowPage.renameNeeds` (internal, `WindowPage.swift:226`) to `public static let renameNeeds = "0.6.0"` in `DeskFlow` beside `nameWindowNeeds`, and `WindowPage` reads it from there. The guard runs only on a Ready check, so a Locked Mac still gives `not-ready`. `desk-remove` and `window-new` exist from script 0.1.0, as does status protocol 1, so they need no guard (map-c 1).
- **R10. Today's MCP sources (re-read 26 December 2026) change two things, each a MUST the design's sources did not have.** `server/discover` and `tools/list` results in the new era now require `ttlMs` and `cacheScope` (2026-07-28 changelog item 5; `schema.md` `CacheableResult`): both carry `"cacheScope":"public","ttlMs":3600000` (the spec's own example value; the list never changes while the server runs). The stdio page now says a server "MUST NOT send any further messages" for a request the client cancelled: `notifications/cancelled` still stops no work (a non-goal), but the reply for a cancelled id that has not been written yet is dropped (Task 10). `ping` was removed from 2026-07-28 (changelog item 5), but nothing forbids answering it, so it stays as the design says (line 451): answered `{}` in both eras, at any time, `_meta` or not ("answering it costs nothing"). Claude Code's page was rewritten (S10): on 2.1.323 or later it asks for 2026-07-28 first and falls back to the old handshake; both eras stay right. Open point 2 asks the maintainer to confirm the two changes in part 2's review; until then they are built as written here.

  Revised 28 December 2026 after the whole-branch review: A `ping` that is not after an `initialize` and whose `_meta` carries the new era's fields is a 2026-07-28 request, and the 2026-07-28 basic page says its "`result` **MUST** include a `resultType` field" (changelog item 8). So it answers with the new-era wrapper and nothing else (`resultType` `"complete"` and the `_meta` naming the server), its `_meta` is checked as any other new-era request's, and a `ping` with no such `_meta`, or after an `initialize`, still answers `{}`. A request that a `notifications/cancelled` names while it still waits in the queue behind a running call is never started and gets no reply, because the 2026-07-28 cancellation page says a server receiving a cancel "**SHOULD**" "Stop processing the cancelled request". A call already running is still not stopped and only its reply is dropped, as the stdio page's MUST above requires.
- **R11. Protocol corners the design leaves open.** A line that is not a JSON object (a scalar, an array) is -32600 with no `id`. An object with no `id` key is a notification and is never answered, whatever its `method`, missing or not a string included (`RPCMessage.notification(method: nil)`). A request whose `params` is present but not an object is -32600 with its `id` (JSON-RPC 2.0 wants structured params and MCP's are objects; -32600 needs no new words). `tools/call` with no `arguments` key reads it as `{}` (2026-07-28 `schema.md`, `CallToolRequestParams`: `arguments?: { [key: string]: unknown }`, read 26 December 2026, so leaving it out passes the schema and is not a -32602), and each tool then reports its own missing arguments; `list_macs` runs. An `id` that is present but not a string or an integer that fits Int64 is -32600 with no `id`. A request with a valid `id` but `jsonrpc` not `"2.0"` or `method` not a string is -32600 with that `id`. A method this server does not serve in the request's era gets -32601 before any `_meta` check, so the design's `{"jsonrpc":"2.0","id":10,"method":"no/such"}` (no `_meta`) gets -32601 in both eras, as its transcript shows; `_meta` is checked only for `server/discover`, `tools/list` and `tools/call`. Modern `_meta` is checked in this order: `protocolVersion` present and a string (-32602), equal to `"2026-07-28"` (-32022), then `clientCapabilities` present and an object (-32602). After an `initialize`, the process is in the old era (2025-11-25 versioning page: "An `initialize` request selects legacy semantics, scoped to the stdio process"); `_meta` is then ignored and `server/discover` gets -32601. `list_macs`' schema is S5's recommended `{"type":"object","additionalProperties":false}`, with no `properties`. A last line with no newline before the end of input is still read.
- **R12. Signals.** The server ignores SIGINT and SIGTERM with `signal(_, SIG_IGN)` and catches them with Dispatch signal sources (behaviour unverified, as the design says). Because ignored signals are inherited and `ProcessRunner` resets only SIGINT and SIGPIPE in a child (`ProcessRunner.swift:278-282`), Task 11 adds SIGTERM to that set, so `Child.stop`'s `kill(-pid, SIGTERM)` (`:153`) still works on the server's ssh. The server exits 0 at the end of input, when the client has gone (EPIPE), and after a signal.
- **R13. `--json` on the command line checks every string it sends**, `--command` and `--window-name` included, for control characters (same `bad-input`, exit 6), and keeps `--keep` like its other flags. The `gaveUp` stop (`DeskFlow.swift:460`) and the fallbacks at `:149` and `:167` are `failed`, as "stops after a question".
- **R14. The `--json` line is written with `FileHandle.standardOutput.write`, not `print`,** before `throw ExitCode(n)`, so no buffered line can be lost on exit (the smoke step reads it from the built binary).
- **R15. The owner's try waits for a release that carries part 2, installed by the in-app update**, not just the merge (the owner's rule: install the way a user would).

Settled after a builder's read of the plan (26 December 2026):

- **R16. `JSONValue` conforms to `ExpressibleByStringLiteral` in the library** (Task 3), so tests and `ToolCatalog` write `"Attic"` for `.string("Attic")`. A test-only conformance would be a retroactive one on a library type. No other literal conformance.
- **R17. `RPCError` conforms to `Error`**, which `Result<RPCMessage, RPCError>` needs. Test functions that call a throwing function are marked `throws`, and `try` never sits right of a binary operator: the value is read into a `let` first.
- **R18. The command line's "needs" sentence follows one pattern for every argument**, `<command> needs <label>.`, because `mac` and `desk` are positionals a caller can give as `""` (`DeskCommand.swift:54-55`, `:117-121`, `:155-159`, `:228-232`). The new ones are draft, with the three the table already had.
- **R19. The two list actions run steps (1) to (5) of Task 4 too**, as design 2 says of all six ("finds ... checks it, saves what it learned with `store.absorb`"). `list_macs` reads the list with `store.load()`; a throw is `settings-unreadable` with `storeMessage`, exit 15. Each check's save goes through `awaitOnOwnThread`, a failure to `warn`.
- **R20. The `errors` transcript ends with its `initialize` line and then the `server/discover` line**, because an `initialize` turns the rest of the process to the old era. Every line before them is new era.
- **R21. `DeskJSONTests`' "every row" (design, How it is tested) is covered across tasks**: the JSON lines in Task 3; `desk new`'s other flags reaching the host's argv, and the `--reopen`/`--no-reopen` clash, in Task 4 (`AgentActionsTests`, the library half); exit 64 for the clash and for `--json --ask` on the built binary in Task 5's smoke step.
- **R22. Task 13's "workhorse" check reads only the new section.** `README.md:10`'s screenshot description names a sample Mac called Workhorse in `docs/images/window-light.png`; it predates #99, describes a pinned picture, and is outside this plan (open point 3).

## Open points for the maintainer

1. Approve or change the strings marked **draft** in "Words a person or an agent reads" (tool descriptions, `bad-input` sentences, two usage errors, `another-account-at-screen`, two JSON-RPC messages, the README prose). Builders use them as written; the pull request review is where they are approved. The maintainer approved part 1's seven on 26 December 2026 (the rows marked so in the table); part 2's are still draft.
2. Confirm R10's two changes to the approved design in part 2's review: new-era `server/discover` and `tools/list` results carry `"cacheScope":"public","ttlMs":3600000`, and a reply to a request the client cancelled is not written. Both follow a MUST in today's MCP sources; the transcripts pin them, so a "no" changes Task 9's fixtures and one branch of Task 10, nothing else. The whole-branch review of 28 December 2026 added two more departures to confirm (R10's revision): a new-era `ping` answers with the new-era wrapper, and a request cancelled while it waits in the queue is never started.
3. Not part of #99: the README's screenshot description (`README.md:10`) says "The one called Workhorse", the name of a sample Mac in the picture. Whether it, and the picture, should change is a separate issue if wanted.

## Coverage of the design

| Design | Plan |
|---|---|
| 1, causes and exit codes; work row 1 | Tasks 1, 2 |
| 2, agent actions; work rows 6, 7 | Task 4 (desk actions, checks, guard), Task 7 (lists, tool arguments, `remove_desk` call) |
| 2, the action's JSON object; work row 2 | Task 3 |
| 3, protocol: `JSONLine`, `LineReader`; work row 4 | Task 6 |
| 3, `ToolCatalog`; work row 8 | Task 8 |
| 3, `MCPServer`, both eras, transcripts; work row 5 | Tasks 9, 10 |
| 4, the subcommand; work row 9 | Task 11 |
| 5, `--json` on desk commands; work row 3 | Task 5 |
| 6, failure cases | Tasks 4 (`not-ready`, `no-answer`), 10 (end of input, ordering), 13 (README: other clients, the cask, a moved app) |
| 7, older versions | Task 4 (rename guard), Task 9 (both eras, -32022), Task 13 (restart after an update) |
| How it is tested: `DeskJSONTests`, every row of design 5's table | Tasks 3, 4, 5 (R21) |
| How it is tested: smoke step; work row 10 | Tasks 5, 12 |
| README; work row 11 | Task 13 |
| Owner sitting; work row 12 | "The owner's try" |

---

## Part 1: the command line (child issue "#99 part 1: --json on the desk commands", one pull request)

### Task 1: A timeout becomes `HostCommandError.noAnswer`

**Files:**
- Modify: `Sources/MacMoshKit/Host/HostCommands.swift:5-30` (new case), `:194-195` (`.timedOut`)
- Modify: `Sources/MacMoshKit/Format/DeskFormat.swift:41-60` and `:83-104` (one case in each `switch`)
- Test: `Tests/MacMoshKitTests/HostCommandsTests.swift:208-229`, `:267-277`; `Tests/MacMoshKitTests/DeskFormatWindowTests.swift:11-17`

**Interfaces:**
- Produces: `HostCommandError.noAnswer` (doc: no answer within the time limit, which includes ssh's own connect timeout, when nothing reached the remote Mac).

- [ ] **Step 1: Write the failing tests.** Remove the `timedOut: true` row (`HostCommandsTests.swift:212`) from `otherOutcomesBecomePlainFailures`, add `.noAnswer` to the list in `DeskFormatWindowTests.noWindowSentenceNamesTheMacmoshCommand`, and add:

```swift
@Test(arguments: [CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true), sshTimedOut])
func aTimeoutIsNoAnswer(result: CommandResult) async {
    // any HostCommands call, e.g. newWindow, through FakeRunner { _ in result }
    await #expect(throws: HostCommandError.noAnswer) { try await call() }
}
// in everyErrorHasWordsForAPerson, beside the `named` list (which does not get .noAnswer):
#expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: w) == HostCommands.noAnswer)
#expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: w, for: .window) == HostCommands.noAnswer)
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `type 'HostCommandError' has no member 'noAnswer'`.
- [ ] **Step 3: Implement.** Add `case noAnswer`; `error(for:)` returns `.noAnswer` for `.timedOut`; both `DeskFormat` switches get `case .noAnswer: return HostCommands.noAnswer`. `cloneMessage` has a `default` and needs nothing.
- [ ] **Step 4: Run and see it pass.**
  `swift test --filter 'HostCommandsTests|DeskFormatWindowTests|NameWindowFlowTests|WindowActionRunnerTests|AppBundleTests'` then `swift test --filter ReleaseScriptRulesTests`. Expected: both logs `Test run with N tests … passed`. `NameWindowFlowTests.aTimeoutIsTheUsualNoAnswer` (`:120-125`) passes unchanged.
- [ ] **Step 5: Commit** `Desks: a timeout is a failure of its own, with the same words (#99 part 1)` with body `Part of #N.`

### Task 2: `DeskFailure` and `DeskResult.cause` at every failure site

**Files:**
- Create: `Sources/MacMoshKit/Host/DeskFailure.swift`
- Modify: `Sources/MacMoshKit/Host/DeskFlow.swift:103-114` (field, `failure`, `==`) and the sites listed in Step 3
- Test: `Tests/MacMoshKitTests/DeskResultCauseTests.swift` (new)

**Interfaces:**
- Consumes: `HostCommandError.noAnswer` (Task 1).
- Produces:
  - `public enum DeskFailure: String, Sendable, Equatable, CaseIterable` with cases, in this order and these raw values: `unknownMac "unknown-mac"`, `ambiguousMac "ambiguous-mac"`, `settingsUnreadable "settings-unreadable"`, `notReady "not-ready"`, `badName "bad-name"`, `badInput "bad-input"`, `needsNewerScript "needs-newer-script"`, `nobodyLoggedIn "nobody-logged-in"`, `anotherAccountAtScreen "another-account-at-screen"`, `noSuchDesk "no-such-desk"`, `serverDidNotStart "server-did-not-start"`, `alreadyExists "already-exists"`, `folderExists "folder-exists"`, `gitMissing "git-missing"`, `noAnswer "no-answer"`, `failed "failed"`.
  - `public init(_ error: Error)` (every `HostCommandError` and `StoreError`; anything else `.failed`) and `public var exitCode: Int32`.
  - `DeskResult.cause: DeskFailure?` (nil on success; memberwise default nil), `public static func failure(_ reason: String, cause: DeskFailure = .failed) -> DeskResult`, and a hand-written `==` over `code`, `reason`, `output`, `desk`, `refusal` only.

- [ ] **Step 1: Write the failing tests** in `DeskResultCauseTests` (one `@Test` per group of today's sites; sample remote Mac `Workhorse.sample(id: "attic", name: "Attic")`, host calls on `FakeRunner`, checks from `CheckResult.sample`, scripted answers with `ScriptedInteraction`):

```swift
@Test func everyCauseHasItsExitCode() {
    #expect(DeskFailure.allCases.map { "\($0.rawValue)=\($0.exitCode)" } == [
        "unknown-mac=12", "ambiguous-mac=14", "settings-unreadable=15", "not-ready=10", "bad-name=13",
        "bad-input=6", "needs-newer-script=16", "nobody-logged-in=3", "another-account-at-screen=3",
        "no-such-desk=4", "server-did-not-start=5", "already-exists=7", "folder-exists=8", "git-missing=9",
        "no-answer=11", "failed=1"])
}
@Test(arguments: [(HostCommandError.badInput, DeskFailure.badInput), (.alreadyExists, .alreadyExists),
                  (.noSuchDesk, .noSuchDesk), (.noProjectsFolder, .failed), (.nobodyLoggedIn, .nobodyLoggedIn),
                  (.anotherAccountAtScreen, .anotherAccountAtScreen), (.serverDidNotStart, .serverDidNotStart),
                  (.folderExists, .folderExists), (.gitMissing, .gitMissing), (.noAnswer, .noAnswer),
                  (.failed(exitCode: 255, message: "x"), .failed)])
func eachHostErrorHasItsCause(error: HostCommandError, cause: DeskFailure) { #expect(DeskFailure(error) == cause) }
@Test func eachStoreErrorHasItsCause() {
    #expect(DeskFailure(StoreError.notFound("Shed")) == .unknownMac)
    #expect(DeskFailure(StoreError.ambiguous("Attic")) == .ambiguousMac)
    #expect(DeskFailure(StoreError.unreadable("x")) == .settingsUnreadable)
    #expect(DeskFailure(StoreError.newerVersion(9)) == .settingsUnreadable)
    #expect(DeskFailure(WindowNameError.windowClosed) == .failed)
}
@Test func aMacThatIsNotReadyIsNotReady()        // Locked check; newDesk, renameDesk, removeDesk, newWindow, folders
                                                 // (today's :137, :204, :395, :419): cause == .notReady, runner.calls.isEmpty
@Test func aBadDeskNameIsBadName()               // :145 new name "bad name", :220 clone name, :291 rename target,
                                                 // :422 removeDesk "bad name": cause == .badName, no ssh
@Test func anOlderScriptIsNeedsNewerScript()     // :159 windowName on "0.11.0", :210 clone on "0.13.0",
                                                 // :325 nameWindow on "0.10.0": cause == .needsNewerScript
@Test func theCatchesGoThroughDeskFailure()      // :192 host exit 7 -> .alreadyExists, :243 clone exit 8 -> .folderExists,
                                                 // :402 folders timeout -> .noAnswer, :429 newWindow exit 4 -> .noSuchDesk
@Test func everythingElseIsFailed()              // :162, :178, :212, :214, :218, :230, :235, :327, :331, :350 and the
                                                 // stops after an empty answer (:278, :360, :366, :374, :383, :388, :438, :480, :490)
@Test func theReasonWordsAreUnchanged()          // newDesk host exit 7: result == .failure(DeskFormat.message(HostCommandError.alreadyExists, workhorse: attic))
@Test func equalityLeavesTheCauseOut() {
    #expect(DeskResult.failure("x", cause: .noAnswer) == .failure("x"))
    #expect(DeskResult.success.cause == nil)
}
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'DeskFailure' in scope`.
- [ ] **Step 3: Implement.** `gate` (`:411`) builds its failure with `cause: .notReady`; the name-rule sites (`:145`, `:220`, `:291`, `:422`) with `.badName`; the three version guards (`:159`, `:210`, `:325`) with `.needsNewerScript`; the four catches (`:192`, `:243`, `:402`, `:429`) with `DeskFailure(error)`; every other site keeps `.failure(_:)` and so `.failed`. `refusal` stays as it is.
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'DeskResultCauseTests|NameWindowFlowTests|DashNamedDeskTests|HostCommandsTests|RepositoryDeskRunnerTests|WindowActionRunnerTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`. Expected: `Test run with N tests … passed`; the 24 whole-`DeskResult` assertions of `NameWindowFlowTests` and `DashNamedDeskTests.swift:125` pass unchanged.
- [ ] **Step 5: Commit** `Desks: each failure says why it failed, for programs (#99 part 1)`, body `Part of #N.`

### Task 3: The action's JSON object and the exit-code table

**Files:**
- Create: `Sources/MacMoshKit/Agent/JSONLine.swift` (`JSONValue`), `Sources/MacMoshKit/Agent/AgentResult.swift`
- Test: `Tests/MacMoshKitTests/DeskJSONTests.swift` (new)

**Interfaces:**
- Consumes: `DeskFailure`, `exitCode` (Task 2); `CheckResult`, `StatusFormat.stateName`, `StatusFormat.reasonName`.
- Produces:
  - `public enum JSONValue: Sendable, Equatable, Codable, ExpressibleByStringLiteral { case null, bool(Bool), int(Int64), double(Double), string(String), array([JSONValue]), object([String: JSONValue]) }` (a string literal is `.string`, R16), `public func line() -> String` (one line, Ruling R5's encoder), `public static func parse(_ data: Data) throws -> JSONValue`, `public static func parse(_ text: String) throws -> JSONValue`.
  - `public struct AgentResult: Sendable, Equatable` with `cause: DeskFailure?`, `message: String?`, `state: String?`, `reason: String?`, `desk: String?`, `mac: String?`, `renamedFrom: String?`, `data: JSONValue?`; `var ok: Bool` (cause == nil), `var exitCode: Int32` (0 or `cause.exitCode`), `var object: JSONValue`, `var line: String`; and `static func done(desk: String, mac: String, message: String, renamedFrom: String? = nil)`, `static func listed(_ data: JSONValue, mac: String?)`, `static func failed(_ cause: DeskFailure, _ message: String)`, `static func notReady(_ check: CheckResult, message: String)`.
  - Key rule: `ok` always; `state` and `reason` only with `not-ready`, and then `reason` is written even when null; every other key only when non-nil.

- [ ] **Step 1: Write the failing tests** (the `--json` table of design 5, with Ruling R3's rename words, and the exit-code table of design 1; `attic` is `Workhorse.sample(id: "attic", name: "Attic")`):

```swift
@Test func aMadeDeskIsOneLine() {
    let r = AgentResult.done(desk: "Loft", mac: "attic", message: "Created the desk Loft on Attic.")
    #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
    #expect(r.exitCode == 0)
}
@Test func aRenameSaysWhatItWas() {
    #expect(AgentResult.done(desk: "Den", mac: "attic", message: "Renamed Loft to Den on Attic.", renamedFrom: "Loft").line
        == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den on Attic.","ok":true,"renamedFrom":"Loft"}"#)
}
@Test func theOtherSuccessLines() // remove --kill "Removed the desk Den and closed its windows.", remove without --kill
                                  // "Removed the desk Den. Anything running in it keeps running.", window "Added a window to Loft."
                                  // each == {"desk":…,"mac":"attic","message":…,"ok":true}
@Test func aFailureIsCauseMessageAndOk() {
    let r = AgentResult.failed(.alreadyExists, "Attic already has a desk with that name. Pick another name.")
    #expect(r.line == #"{"cause":"already-exists","message":"Attic already has a desk with that name. Pick another name.","ok":false}"#)
    #expect(r.exitCode == 7)
}
@Test func notReadyCarriesStateAndANullReason() {
    let r = AgentResult.notReady(.sample(.locked, workhorse: attic), message: "M")
    #expect(r.line == #"{"cause":"not-ready","message":"M","ok":false,"reason":null,"state":"locked"}"#)
    #expect(r.exitCode == 10)
    #expect(AgentResult.notReady(.sample(.cantReach(.tailscaleOff), workhorse: attic), message: "M").line
        == #"{"cause":"not-ready","message":"M","ok":false,"reason":"tailscaleOff","state":"cant-reach"}"#)
}
@Test func aListCarriesDataAndNoMessage() throws {
    let data = try JSONValue.parse(#"{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"}"#)
    #expect(AgentResult.listed(data, mac: "attic").line
        == #"{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
    #expect(AgentResult.listed(.array([]), mac: nil).line == #"{"data":[],"ok":true}"#)
}
@Test func noLineHoldsANewlineAndSlashesStay() {
    #expect(!AgentResult.failed(.failed, "a\nb").line.contains("\n"))
    #expect(AgentResult.failed(.badInput, "~/code/Loft").line.contains("~/code/Loft"))
}
@Test func unicodeSurvivesARoundTrip() throws {
    let v = JSONValue.object(["name": "Loft é ✓", "n": .int(1), "t": .bool(true), "x": .double(1.5), "z": .null])
    let back = try JSONValue.parse(v.line())
    #expect(back == v)
}
@Test func statusJSONParsesBack() throws  // try JSONValue.parse(StatusFormat.json([…], now: fixed)).line() == the same string
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'AgentResult' in scope`.
- [ ] **Step 3: Implement** the two files. `JSONValue.init(from:)` tries `decodeNil`, `Bool`, `Int64`, `Double`, `String`, `[JSONValue]`, `[String: JSONValue]` in that order; `encode(to:)` uses a single-value container.
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'DeskJSONTests|StatusFormatTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `Agents: the one JSON line a desk action prints (#99 part 1)`, body `Part of #N.`

### Task 4: `AgentActions` for the four desk actions

**Files:**
- Create: `Sources/MacMoshKit/Agent/AgentActions.swift`
- Modify: `Sources/MacMoshKit/Host/DeskFlow.swift:312` (add `public static let renameNeeds = "0.6.0"`), `Sources/MacMoshKit/Board/WindowPage.swift:188`, `:226` (use `DeskFlow.renameNeeds`, drop its own), `Sources/MacMoshKit/Format/DeskFormat.swift:233-237` (add `renameNeedsNewerScript`), `Sources/MacMoshKit/Run/OwnThread.swift:3-8` (name the agent's save)
- Test: `Tests/MacMoshKitTests/AgentActionsTests.swift` (new)

**Interfaces:**
- Consumes: `AgentResult`, `JSONValue` (Task 3); `DeskFailure` (Task 2); `WorkhorseChecking`; `awaitOnOwnThread`; `DeskFormat.withoutCommand`, `windowUnsure`, `notReady`; `StatusFormat.storeMessage`.
- Produces:
  - `public enum AgentFace: Sendable { case tool, commandLine }`
  - `public enum AgentTool: String, Sendable, CaseIterable { case listMacs = "list_macs", listDesks = "list_desks", newDesk = "new_desk", renameDesk = "rename_desk", addWindow = "add_window", removeDesk = "remove_desk" }` with `var commandName: String?` (`"desk new"`, `"desk rename"`, `"desk window"`, `"desk remove"`, nil for the lists).
  - `public struct NewDeskInput: Sendable, Equatable { mac, desk, folder: String?; reopen, noReopen, keep, permanent: Bool; command, windowName: String? }` with a memberwise `public init` whose flags default to `false` and options to nil.
  - `public struct AgentActions: Sendable` with `public init(checker: any WorkhorseChecking, commands: HostCommands, store: WorkhorseStore, warn: @escaping @Sendable (String) -> Void, now: @escaping @Sendable () -> Date = { Date() })` and
    `public func newDesk(_ input: NewDeskInput, face: AgentFace) async -> AgentResult`,
    `public func renameDesk(mac: String?, desk: String?, newName: String?, face: AgentFace) async -> AgentResult`,
    `public func removeDesk(mac: String?, desk: String?, kill: Bool, face: AgentFace) async -> AgentResult`,
    `public func addWindow(mac: String?, desk: String?, face: AgentFace) async -> AgentResult`.
  - `public static func renameNeedsNewerScript(_ w: Workhorse, version: String) -> String` on `DeskFormat`.

Each action, in this order: (1) every argument in its order (`mac`, `desk`, `folder` or `newName`) missing or empty gives `bad-input` with "needs" words (Words table; on the command line `<command> needs <label>.`, R18), then the `--reopen`/`--no-reopen` clash; (2) any given string, the optional `command` and `windowName` included, holding a scalar below U+0020 or U+007F gives `bad-input` with control-character words; (3) `store.find` failures give `DeskFailure(error)` with Words-table text (`unknown-mac`: `withoutCommand(storeMessage)`; `ambiguous-mac`: the draft sentence; `settings-unreadable`: `storeMessage`); (4) one check; (5) `store.absorb` on its own thread, a thrown error goes to `warn` with the existing save-warning words; (6) for rename on a Ready check, the version guard; (7) the `.window` flow with a fresh `QuietInteraction`; (8) a result with cause `.notReady` becomes `AgentResult.notReady(check, message:)`; `.noAnswer` for new, rename and remove gets `DeskFormat.windowUnsure(.newDesk / .rename / .remove, desk: <the name given>, on: w)`; any other failure `failed(cause, reason)`; success `done(desk:mac: w.id, message: DeskFormat.withoutCommand(said.joined(separator: " ")))`, with `renamedFrom` for rename. A `--reopen`/`--no-reopen` clash from `NewDeskRequest.fromFlags` (unreachable from the tool) is `bad-input` with `DeskUsageError.description`. `new_desk` calls `fromFlags(name:folder:reopen:noReopen:keep:permanent:command:windowName:)` with the input's values; the tool's input leaves every flag false, which is the design's call.

- [ ] **Step 1: Write the failing tests.** Helper: Attic (`id: "attic"`) saved in `temporaryPaths()`; `ScriptedChecker` answers; host calls on a `FakeRunner` that records them; a Ready report is `HostStatus.recoveryReady(desks: ["Loft"])` with `scriptVersion` set as the test says. `remote` is the last argv entry of the host call. `tool(…)` and `cli(…)` run the action with face `.tool` and `.commandLine`; `newDesk(…)` and `rename(…)` build inputs for Attic, `Loft`, `~/code/Loft` and `Den` with one value changed.

```swift
@Test func newDeskOnAReadyMac() async {      // scriptVersion "0.12.0", face .tool
    #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
    #expect(remote == "~/.macmosh/macmosh-host desk-new Loft '~/code/Loft' --reopen --window-name Loft")
}
@Test func aLockedMacIsNotReadyWithNoHostCall() async { // each of the four actions
    #expect(r.cause == .notReady); #expect(r.state == "locked"); #expect(r.reason == nil); #expect(r.exitCode == 10)
    #expect(r.message == DeskFormat.notReady(check, for: .window)); #expect(host.calls.isEmpty)
}
@Test func hostExitsBecomeCauses() async     // new: exit 6 -> .badInput, 7 -> .alreadyExists; rename: 4 -> .noSuchDesk,
                                             // 7 -> .alreadyExists; remove and window: 4 -> .noSuchDesk; no message has "macmosh "
@Test func aTimeoutClaimsNeitherOutcome() async {
    // new, rename, remove: r.message == DeskFormat.windowUnsure(.newDesk / .rename / .remove, desk: "Loft", on: attic)
    // window: r.message == HostCommands.noAnswer; all: r.cause == .noAnswer, r.exitCode == 11
}
@Test func missingOrEmptyArgumentsAskNothing() async { // value nil and "" give the same words; checker.checks == 0, host.calls.isEmpty
    #expect(tool(newDesk(folder: nil)).message == "new_desk needs a folder.")
    #expect(tool(newDesk(desk: "")).message == "new_desk needs a desk.")
    #expect(tool(newDesk(mac: nil)).message == "new_desk needs a mac.")
    #expect(tool(rename(newName: nil)).message == "rename_desk needs a newName.")
    #expect(cli(newDesk(desk: nil)).message == "desk new needs <desk>.")
    #expect(cli(newDesk(folder: nil)).message == "desk new needs --folder.")
    #expect(cli(rename(newName: nil)).message == "desk rename needs <new-name>.")
    #expect(cli(newDesk(mac: "")).message == "desk new needs <mac>.")                       // R18
    // removeDesk(mac: "Attic", desk: "", kill: false, face: .commandLine).message == "desk remove needs <desk>."
    // every one: cause == .badInput, exitCode == 6
}
@Test func newDeskPassesItsOtherFlags() async {  // R21; face .commandLine, scriptVersion "0.12.0"; input noReopen,
    // keep, permanent true, command "make", windowName "Shed": remote has " --no-reopen", " --keep", " --permanent",
    // " --window-name Shed", " --command make", and no " --reopen"; r.ok
}
@Test func aReopenClashIsBadInputWithNoCheck() async { // input reopen and noReopen true
    #expect(r.cause == .badInput); #expect(r.message == DeskUsageError.reopenAndNoReopen.description)
    #expect(checker.checks == 0); #expect(host.calls.isEmpty)
}
@Test(arguments: ["\u{0}", "\t", "\n", "\u{1F}", "\u{7F}"])
func aControlCharacterIsBadInput(c: String) async { // in each string argument of each action; checks == 0, no host call
    #expect(tool(newDesk(folder: "~/x" + c)).message == "folder can't contain a control character.")
    #expect(tool(newDesk(desk: "Lo" + c + "ft")).cause == .badInput)          // before the name rule
    #expect(cli(newDesk(command: "make" + c)).message == "--command can't contain a control character.")
    #expect(cli(newDesk(windowName: c)).message == "--window-name can't contain a control character.")
}
@Test func aBadDeskNameIsBadName() async        // desk "bad name": cause == .badName, exitCode 13, no host call
@Test func renameOnAnOldScriptStopsFirst() async { // scriptVersion "0.5.0"
    #expect(r.cause == .needsNewerScript); #expect(r.exitCode == 16); #expect(host.calls.isEmpty)
    #expect(r.message == "Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has 0.5.0.")
}
@Test func renameOnAReadyMac() async {          // scriptVersion "0.6.0"
    #expect(r.line == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den on Attic.","ok":true,"renamedFrom":"Loft"}"#)
}
@Test func removeFromTheToolClosesTheWindows() async {
    #expect(remote == "~/.macmosh/macmosh-host desk-remove Den --kill")
    #expect(r.message == "Removed the desk Den and closed its windows.")
}
@Test func removeWithoutKillLeavesProgramsRunning() async {  // removeDesk(kill: false), face .commandLine
    #expect(remote == "~/.macmosh/macmosh-host desk-remove Den")
    #expect(r.message == "Removed the desk Den. Anything running in it keeps running.")
}
@Test func addWindow() async { #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}"#) }
@Test func anUnknownMacIsUnknownMac() async {  // mac "Shed"
    #expect(r.line == #"{"cause":"unknown-mac","message":"No remote Mac called \"Shed\".","ok":false}"#)
    #expect(r.exitCode == 12); #expect(checker.checks == 0)
}
@Test func twoMacsWithOneNameAskForTheId() async { // saved: attic "Attic", attic-2 "Attic"
    #expect(r.cause == .ambiguousMac); #expect(r.exitCode == 14); #expect(checker.checks == 0)
    #expect(r.message == "More than one remote Mac is called \"Attic\". Use its id.")
}
@Test func unreadableSettingsAreSettingsUnreadable() async // garbage in paths.workhorsesFile: cause .settingsUnreadable, exit 15
@Test func aMacFoundByNameAnswersWithItsId() async          // mac "ATTIC": r.ok, r.mac == "attic"
@Test func aDashNamedDeskIsRemovedWithDoubleDash() async {  // desk "--old", face .tool, scriptVersion "0.15.0"
    #expect(remote == "~/.macmosh/macmosh-host desk-remove --kill -- --old")
}
@Test func whatACheckLearnedIsSaved() async      // a stand-in checker returns Attic with osVersion "27.3":
                                                 // try store.find("attic").osVersion == "27.3"
@Test func noMessageNamesAMacmoshCommand() async // over every result above: !(r.message ?? "").contains("macmosh ")
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'AgentActions' in scope`.
- [ ] **Step 3: Implement** the files above.
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'AgentActionsTests|DeskJSONTests|WindowPageTests|DeskFormatWindowTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `Agents: make, rename, remove and add a window with no question (#99 part 1)`, body `Part of #N.`

### Task 5: `--json` on `desk new`, `rename`, `remove`, `window`, and the smoke step's first half

**Files:**
- Modify: `Sources/macmosh/DeskCommand.swift:42-109` (`New`), `:111-143` (`Remove`), `:145-176` (`Rename`), `:222-241` (`Window`); `Sources/macmosh/Output.swift` (add `agentActions()` and `printJSON(_:)`)
- Modify: `Sources/MacMoshKit/Host/DeskFlow.swift:82-99` (two `DeskUsageError` cases)
- Modify: `scripts/check.sh` between `swift build` (`:30`) and the sysctl echo (`:32`)
- Test: `Tests/MacMoshKitTests/DeskJSONTests.swift`

**Interfaces:**
- Consumes: `AgentActions`, `NewDeskInput`, `AgentFace.commandLine` (Task 4); `AgentResult.line`, `exitCode` (Task 3).
- Produces: `DeskUsageError.jsonWithClone`, `.jsonWithAsk` and `public static func forJSON(clone: String?, ask: Bool) -> DeskUsageError?`; in the command target `func agentActions() -> AgentActions` (real `makeChecker`, `HostCommands(runner: ProcessRunner(), paths:)`, `WorkhorseStore`, all on `Paths.standard()`, `warn: printError`) and `func printJSON(_ result: AgentResult) throws` (writes `result.line + "\n"` with `FileHandle.standardOutput.write`, then `throw ExitCode(result.exitCode)` when it is not 0).

Each of the four commands gains `@Flag(help: "Print JSON for programs instead of words for a person.") var json = false`. With it: `fromFlags`' own `DeskUsageError` (`--reopen` with `--no-reopen`) and `forJSON` are thrown as `ValidationError` first (exit 64, no JSON); then the command calls the Task 4 action with face `.commandLine` (`desk remove --json` passes its own `--kill`) and `printJSON`. Without `--json` nothing changes.

- [ ] **Step 1: Write the failing test.**

```swift
@Test func jsonRefusesCloneAndAsk() {
    #expect(DeskUsageError.forJSON(clone: "https://example.com/x.git", ask: false)?.description == "--json and --clone can't be used together.")
    #expect(DeskUsageError.forJSON(clone: nil, ask: true)?.description == "--json and --ask can't be used together.")
    #expect(DeskUsageError.forJSON(clone: nil, ask: false) == nil)
}
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `type 'DeskUsageError' has no member 'forJSON'`.
- [ ] **Step 3: Implement** the flags, the library cases and the two command-target helpers.
- [ ] **Step 4: Add the smoke step** to `scripts/check.sh` after `swift build`, using the design's `run_with_deadline` function as written (design, "How it is tested", lines 688-702), with `smoke=$(mktemp -d)` before it and the echo `check.sh: macmosh desk --json on the built binary`, then:

```bash
run_with_deadline /dev/null .build/debug/macmosh desk new Attic Loft --folder '~/x' --json
[ "$status" -eq 12 ] || { echo "check.sh: FAILED: desk new --json exited $status, expected 12" >&2; exit 1; }
grep -qx '{"cause":"unknown-mac",.*"ok":false}' "$smoke/out"
run_with_deadline /dev/null .build/debug/macmosh desk remove Attic Loft --json --ask
[ "$status" -eq 64 ] || { echo "check.sh: FAILED: desk remove --json --ask exited $status, expected 64" >&2; exit 1; }
[ ! -s "$smoke/out" ] || { echo "check.sh: FAILED: desk remove --json --ask printed JSON" >&2; exit 1; }
run_with_deadline /dev/null .build/debug/macmosh desk new Attic Loft --folder '~/x' --reopen --no-reopen --json
[ "$status" -eq 64 ] || { echo "check.sh: FAILED: desk new --reopen --no-reopen --json exited $status, expected 64" >&2; exit 1; }
[ ! -s "$smoke/out" ] || { echo "check.sh: FAILED: desk new --reopen --no-reopen --json printed JSON" >&2; exit 1; }
```

  No line may contain `swift test`, and the two `scripts/test-target.sh` lines stay exactly as they are (`TestTargetScriptTests.checkRunsEachTestTargetInAProcessOfItsOwn`).
- [ ] **Step 5: Run and see it pass.** `swift build`; `shellcheck scripts/check.sh` and `bash -n scripts/check.sh`, both silent; by hand with a fresh support folder: `MACMOSH_SUPPORT_DIR="$(mktemp -d)" .build/debug/macmosh desk new Attic Loft --folder '~/x' --json; echo "exit $?"` prints `{"cause":"unknown-mac","message":"No remote Mac called \"Attic\".","ok":false}` and `exit 12`. Then `swift test --filter 'DeskJSONTests|MenuBarPicturesTests|AppBundleTests'`, `swift test --filter ReleaseScriptRulesTests`, and `swift test --filter 'TestTargetScriptTests|ReleaseDiskImageTests|ReleaseScriptTests'` (all three read `check.sh`).
- [ ] **Step 6: Commit** `Command line: --json on the desk commands, one line and an exit code per cause (#99 part 1)`, body `Part of #N.` Then the coordinator opens part 1's pull request ("Part of #N" and "Part of #99", no closing word) and waits for `check (macos-15)` and `check (macos-26)`.

---

## Part 2: the MCP server (child issue "#99 part 2: an MCP server for agents", one pull request, after part 1 merges)

### Task 6: Reading lines and JSON-RPC envelopes

**Files:**
- Create: `Sources/MacMoshKit/Agent/LineReader.swift`, `Sources/MacMoshKit/Agent/RPCMessage.swift`
- Test: `Tests/MacMoshKitTests/JSONLineTests.swift` (new)

**Interfaces:**
- Consumes: `JSONValue` (Task 3).
- Produces:
  - `public enum LineItem: Sendable, Equatable { case line(Data), tooLong }`
  - `public struct LineSplitter: Sendable { public static let limit = 1_048_576; public init(); public mutating func feed(_ chunk: Data) -> [LineItem]; public mutating func finish() -> [LineItem] }`: splits on `\n`, strips one trailing `\r`, skips a line that is empty or only spaces, emits `.tooLong` once for a line longer than `limit` bytes and discards up to its newline; `finish` gives a last line with no newline.
  - `public enum LineReader { public static func lines(from fd: Int32) -> AsyncStream<LineItem> }`: `read(2)` in 64 KiB chunks on a `Thread` of its own, EINTR retried, the stream finished at end of file or a read error.
  - `public enum RPCID: Sendable, Equatable { case string(String), int(Int64) }` with `var json: JSONValue`.
  - `public struct RPCError: Error, Sendable, Equatable { code: Int; message: String; data: JSONValue?; id: RPCID? }` (R17) with `func line() -> String` (`{"error":{…},"id":…,"jsonrpc":"2.0"}`, `id` left out when nil) and `static let parse = RPCError(code: -32700, message: "Parse error", data: nil, id: nil)`, `static func invalid(_ id: RPCID?) -> RPCError` (-32600 `Invalid Request`).
  - `public enum RPCMessage: Sendable, Equatable { case request(id: RPCID, method: String, params: [String: JSONValue]?), notification(method: String?) }` (nil when the method is missing or not a string; never answered) with `public static func read(_ line: Data) -> Result<RPCMessage, RPCError>` applying Ruling R11's envelope rules.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func badJSONAndBadUTF8AreParseErrors() {
    #expect(RPCMessage.read(Data("{not json".utf8)) == .failure(.parse))
    #expect(RPCMessage.read(Data([0x7B, 0xFF, 0x7D])) == .failure(.parse))
    #expect(RPCError.parse.line() == #"{"error":{"code":-32700,"message":"Parse error"},"jsonrpc":"2.0"}"#)
}
@Test func aBatchANullIdAndAFractionIdAreInvalid() {
    for text in [#"[{"jsonrpc":"2.0","id":11,"method":"ping"}]"#, #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#,
                 #"{"jsonrpc":"2.0","id":1.5,"method":"ping"}"#, #"{"jsonrpc":"2.0","id":{},"method":"ping"}"#, "7"] {
        #expect(RPCMessage.read(Data(text.utf8)) == .failure(.invalid(nil)))
    }
    #expect(RPCError.invalid(nil).line() == #"{"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}"#)
}
@Test func idsKeepTheirType() {
    #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#.utf8)) == .success(.request(id: .int(7), method: "ping", params: nil)))
    #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","id":"7","method":"ping"}"#.utf8)) == .success(.request(id: .string("7"), method: "ping", params: nil)))
}
@Test func noIdIsANotification()     // {"jsonrpc":"2.0","method":"notifications/no-such"} == .success(.notification(method: "notifications/no-such"));
                                     // {"jsonrpc":"2.0"} and {"jsonrpc":"2.0","method":4} == .success(.notification(method: nil)) (R11)
@Test func aWrongEnvelopeKeepsItsId() // {"jsonrpc":"1.0","id":3,"method":"ping"}, {"jsonrpc":"2.0","id":3,"method":4} and
                                      // {"jsonrpc":"2.0","id":3,"method":"ping","params":[1]} == .failure(.invalid(.int(3))) (R11)
@Test func blankLinesAreSkippedAndCRLFIsLF() {
    var s = LineSplitter()
    #expect(s.feed(Data("\n   \r\n{\"a\":1}\r\n".utf8)) == [.line(Data("{\"a\":1}".utf8))])
}
@Test func aLineTooLongIsOneMarkerAndTheNextLineIsRead() {
    var s = LineSplitter()
    let items = s.feed(Data(repeating: 0x61, count: 1_048_577) + Data("\n{}\n".utf8))
    #expect(items == [.tooLong, .line(Data("{}".utf8))])
}
@Test func aCharacterSplitAcrossReadsIsOneLine() {
    var s = LineSplitter(); let bytes = Array("\"é\"\n".utf8)
    #expect(s.feed(Data(bytes[..<2])) == []); #expect(s.feed(Data(bytes[2...])) == [.line(Data("\"é\"".utf8))])
}
@Test func theLastLineWithoutANewlineIsRead() // feed "{}" then finish() == [.line(Data("{}".utf8))]
@Test func theReaderEndsAtTheEndOfInput() async // Pipe; write "{}\n{}\n" and close on runOnOwnThread;
                                                // collect LineReader.lines(from:) == [.line({}), .line({})]
@Test func noEncodedLineHoldsANewline()         // RPCError(code: -32602, message: "a\nb", …).line() has no "\n"
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'LineSplitter' in scope`.
- [ ] **Step 3: Implement** the two files.
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'JSONLineTests|DeskJSONTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `MCP: lines and JSON-RPC messages read by hand on Foundation (#99 part 2)`, body `Part of #N.`

### Task 7: The two list actions and the tools' arguments

**Files:**
- Modify: `Sources/MacMoshKit/Agent/AgentActions.swift`
- Test: `Tests/MacMoshKitTests/AgentActionsTests.swift`

**Interfaces:**
- Consumes: Task 4's actions and `AgentTool`; `StatusFormat.json(_:now:)`, `desksJSON`; `JSONValue.parse`.
- Produces:
  - `public func listMacs() async -> AgentResult` and `public func listDesks(mac: String?, face: AgentFace) async -> AgentResult` on `AgentActions` (Ruling R8 for `data`).
  - `public protocol AgentCalling: Sendable { func call(_ tool: AgentTool, arguments: [String: JSONValue]) async -> AgentResult }`, and `extension AgentActions: AgentCalling`.
  - `AgentTool.properties: [String]` (in order: `list_desks` `["mac"]`; `new_desk` `["mac","desk","folder"]`; `rename_desk` `["mac","desk","newName"]`; `add_window`, `remove_desk` `["mac","desk"]`; `list_macs` `[]`), all required.

Both lists follow Task 4's steps (1) to (5) (R19): `listDesks` checks `mac`, finds it, checks it and saves; `listMacs` reads `store.load()` (a throw is `settings-unreadable` with `storeMessage`, exit 15), checks every remote Mac and saves each check on its own thread, a failure to `warn`.

`call` checks, before anything else: an argument not in `properties` (in sorted key order) gives `<tool> has no argument <key>.`; then, in `properties` order, a value that is not `.string` gives `<key> must be a string.`; then it calls the typed action with face `.tool` (`remove_desk` with `kill: true`; `new_desk` with only `mac`, `desk`, `folder`).

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func listMacsGivesTheStatusRows() async throws {   // Attic Ready with Loft, Spare Locked; now fixed
    let rows = try JSONValue.parse(StatusFormat.json(results, now: fixed))
    #expect(r.data == rows); #expect(r.mac == nil); #expect(r.ok)
}
@Test func listMacsWithNoneSaved() async { #expect(r.line == #"{"data":[],"ok":true}"#) }
@Test func listMacsOnUnreadableSettings() async  // garbage in paths.workhorsesFile: cause .settingsUnreadable, exit 15, no check
@Test func listMacsSavesWhatEachCheckLearned() async throws // stand-in checker returns Attic with osVersion "27.3":
                                                            // try store.find("attic").osVersion == "27.3"
@Test func listDesksOnAReadyMac() async {
    #expect(r.line == #"{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
}
@Test func listDesksOnALockedMacIsNotReady() async { #expect(r.cause == .notReady); #expect(r.data == nil); #expect(r.state == "locked") }
@Test func anUnknownArgumentIsBadInput() async {
    #expect(await call(.newDesk, ["mac": "Attic", "desk": "Loft", "folder": "~/x", "colour": "red"]).message == "new_desk has no argument colour.")
    #expect(await call(.listMacs, ["x": .int(1)]).message == "list_macs has no argument x.")
}
@Test func aWrongTypeIsBadInput() async {
    #expect(await call(.newDesk, ["mac": .int(1), "desk": "Loft", "folder": "~/x"]).message == "mac must be a string.")
}
@Test func aMissingArgumentIsBadInputWithNoSsh() async {
    let r = await call(.newDesk, ["mac": "Attic", "desk": "Loft"])
    #expect(r.line == #"{"cause":"bad-input","message":"new_desk needs a folder.","ok":false}"#)
    #expect(checker.checks == 0); #expect(host.calls.isEmpty)
}
@Test func removeDeskFromTheToolKills() async   // call(.removeDesk, ["mac": "Attic", "desk": "Den"]): remote ends " --kill"
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `value of type 'AgentActions' has no member 'listMacs'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'AgentActionsTests|StatusFormatTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `Agents: list the remote Macs and their desks, and read a tool's arguments (#99 part 2)`, body `Part of #N.`

### Task 8: `ToolCatalog` and its golden `tools/list`

**Files:**
- Create: `Sources/MacMoshKit/Agent/ToolCatalog.swift`, `Tests/MacMoshKitTests/Fixtures/mcp/tools.json`
- Test: `Tests/MacMoshKitTests/ToolCatalogTests.swift` (new)

**Interfaces:**
- Consumes: `AgentTool`, `properties` (Task 7); `JSONValue`.
- Produces: `public enum ToolCatalog { public static func entry(_ tool: AgentTool) -> JSONValue; public static var tools: JSONValue }` (an array, in `AgentTool.allCases` order: `list_macs`, `list_desks`, `new_desk`, `rename_desk`, `add_window`, `remove_desk`; S5 "deterministic order").

Each entry: `name`, `description` (Words table), `inputSchema` `{"additionalProperties":false,"properties":{<key>:{"description":…,"type":"string"}},"required":[…],"type":"object"}` (for `list_macs` only `{"additionalProperties":false,"type":"object"}`), and `annotations`: `{"readOnlyHint":true}` for the two lists, `{"destructiveHint":false}` for `new_desk` and `add_window`, none for `rename_desk`, `{"destructiveHint":true}` for `remove_desk`, which alone also has `"_meta":{"anthropic/requiresUserInteraction":true}` (S7: the value must be the JSON Boolean `true`).

- [ ] **Step 1: Write the failing tests.** `tools.json` holds `ToolCatalog.tools.line()` as one line; write it from the table above, then check it by eye against the Words table.

```swift
@Test func theListIsTheGoldenFile() throws {
    let golden = try fixture("mcp/tools.json").trimmingCharacters(in: .newlines)
    #expect(ToolCatalog.tools.line() == golden)
}
@Test func removeDeskAsksEveryTime() {
    #expect(ToolCatalog.entry(.removeDesk).line() == #"{"_meta":{"anthropic/requiresUserInteraction":true},"annotations":{"destructiveHint":true},"description":"Removes a desk from a remote Mac and closes its windows.","inputSchema":{"additionalProperties":false,"properties":{"desk":{"description":"The desk's name.","type":"string"},"mac":{"description":"The remote Mac's id or name.","type":"string"}},"required":["mac","desk"],"type":"object"},"name":"remove_desk"}"#)
}
@Test func onlyRemoveDeskHasMeta()        // every other entry has no "_meta" key
@Test func noDescriptionSaysWorkhorse()   // no description or property description contains "workhorse" (any case) or "\u{2019}"
@Test func eachDescriptionIsOneSentence() // ends with "." and contains no ". "
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'ToolCatalog' in scope`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'ToolCatalogTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `MCP: the six tools, with remove_desk asking every time (#99 part 2)`, body `Part of #N.`

### Task 9: `MCPServer.handle`, both eras, golden transcripts

**Files:**
- Create: `Sources/MacMoshKit/Agent/MCPServer.swift`; `Tests/MacMoshKitTests/Fixtures/mcp/{old-era,new-era,errors}-{in,out}.jsonl`
- Test: `Tests/MacMoshKitTests/MCPServerTests.swift` (new)

**Interfaces:**
- Consumes: `RPCMessage`, `RPCError`, `LineItem` (Task 6); `AgentCalling`, `AgentTool` (Task 7); `ToolCatalog.tools` (Task 8); `MacMoshInfo.version`.
- Produces: `public actor MCPServer { public static let modernVersion = "2026-07-28"; public static let legacyVersion = "2025-11-25"; public init(agent: any AgentCalling, version: String = MacMoshInfo.version); public func handle(_ item: LineItem) async -> String? }` (nil means no reply).

Rules: design 3 ("Rules, for both eras", "The old era", "The new era") with Rulings R10 and R11. Methods: `initialize` (answers `protocolVersion` `"2025-11-25"` whatever was asked, `capabilities` `{"tools":{}}`, `serverInfo` `{"name":"macmosh","version":…}`, and switches the process to the old era), `server/discover` (new era: `supportedVersions` `["2026-07-28"]`, `capabilities`, R10's cache fields), `tools/list` (`{"tools":…}`; new era adds `_meta`, `resultType`, R10's cache fields), `tools/call` (unknown tool or non-object `arguments` -32602 with the fixed words; `name` missing or not a string -32602 with the draft words; no `arguments` key is `{}`, R11; otherwise `agent.call` and a result `{"content":[{"text":<AgentResult.line>,"type":"text"}],"isError":<!ok>}`, new era adding `_meta`, `resultType`, `structuredContent` = `AgentResult.object`), `ping` (R10), anything else -32601 `Method not found`. Every new-era result carries `"resultType":"complete"` and `"_meta":{"io.modelcontextprotocol/serverInfo":{"name":"macmosh","version":…}}`. `.tooLong` gives `RPCError.invalid(nil)`.

- [ ] **Step 1: Write the golden transcripts and the failing tests.** `-in.jsonl` holds one request per line; `-out.jsonl` the expected replies in order, with `@VERSION@` for the version. The test feeds each in-line to `handle(.line(…))`, keeps the non-nil replies, and compares them with the out-file after putting in `MacMoshInfo.version`. The agent is a real `AgentActions` over `FakeRunner` (host calls answer `.ok()`) and a `ScriptedChecker` (Attic Ready with `recoveryReady(desks: ["Loft"])`, or Locked as the transcript needs).
  - `old-era`: design 3's old-era block verbatim (lines 459-466).
  - `new-era`: design lines 469-480, with the discover reply `{"id":1,"jsonrpc":"2.0","result":{"_meta":{"io.modelcontextprotocol/serverInfo":{"name":"macmosh","version":"@VERSION@"}},"cacheScope":"public","capabilities":{"tools":{}},"resultType":"complete","supportedVersions":["2026-07-28"],"ttlMs":3600000}}`, the elided `…` filled with the code's own words for the sample, and one valid `tools/list` whose reply is `{"id":…,"jsonrpc":"2.0","result":{"_meta":{…},"cacheScope":"public","resultType":"complete","tools":<tools.json>,"ttlMs":3600000}}`.
  - `errors` (new era, every `tools/call` with both `_meta` keys; the `no/such`, notification, batch, null-id and bad-JSON lines exactly as the design gives them): design lines 483-498, plus: `"id":"7"` on `no/such` with `_meta` gives -32601 with `"id":"7"`; a `ping` with `_meta` and one with none each give `{"id":…,"jsonrpc":"2.0","result":{}}` (R10); `tools/list` with `protocolVersion` but no `clientCapabilities` gives -32602 `Missing _meta io.modelcontextprotocol/clientCapabilities.`; `tools/call` with no `name` gives -32602 `Invalid params for tools/call: 'name' must be a string`; `tools/call` `list_macs` with no `arguments` key gives an `isError: false` result with the code's own rows for the sample (R11); then, as the last two lines (R20), an `initialize` and a `server/discover`, which gets -32601.

```swift
@Test(arguments: ["old-era", "new-era", "errors"]) func theTranscriptIsAnsweredByteForByte(name: String) async throws
@Test func aMissingArgumentIsAnErrorResultWithNoSsh() async  // design line 488: isError true, text
                                                             // {"cause":"bad-input","message":"new_desk needs a folder.","ok":false}; host.calls.isEmpty
@Test func aNotificationIsNeverAnswered() async               // notifications/initialized, notifications/no-such, notifications/cancelled,
                                                              // {"jsonrpc":"2.0"} with no method: nil
@Test func aLineTooLongIsInvalidRequest() async {
    #expect(await server.handle(.tooLong) == #"{"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}"#)
}
@Test func everyNewEraResultCarriesResultTypeAndServerInfo() async // over new-era-out.jsonl's results
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'MCPServer' in scope`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'MCPServerTests|ToolCatalogTests|JSONLineTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `MCP: a server for both protocol eras, pinned by transcripts (#99 part 2)`, body `Part of #N.`

### Task 10: The serve loop: order, the end of input, cancelled ids

**Files:**
- Modify: `Sources/MacMoshKit/Agent/MCPServer.swift`
- Test: `Tests/MacMoshKitTests/MCPServerTests.swift`

**Interfaces:**
- Consumes: `MCPServer.handle` (Task 9), `LineItem` (Task 6).
- Produces: `public func serve(_ input: AsyncStream<LineItem>, write: @escaping @Sendable (String) -> Bool) async` on `MCPServer`.

`serve` keeps reading `input` while a call runs, queues what it reads and answers in arrival order, one at a time. A `notifications/cancelled` line read at any time records its `params.requestId`; a reply for a recorded id that is not yet written is dropped (R10); the work is not stopped. At the end of input it finishes the running call and the queue, then returns. When `write` returns false it returns at once. When its task is cancelled it writes nothing more and returns.

- [ ] **Step 1: Write the failing tests.** A held call uses a runner that waits on a gate, as `HeldRunner` (copy from `Tests/MacMoshKitTests/WindowActionRunnerTests.swift:34-68`); writes are collected under a lock.

```swift
@Test func twoLinesGiveTwoAnswersInOrder() async        // ping "a", ping "b" (no _meta): written ids == ["a","b"]
@Test func aRequestReadWhileACallRunsIsAnsweredAfterIt() async // new_desk id 1 held; ping id 2 read; written is [] until the
                                                               // gate opens, then ids [1, 2]
@Test func theEndOfInputWaitsForTheRunningCallAndTheQueue() async // input finishes while id 1 is held and id 2 queued;
                                                                  // serve has not returned; open the gate: ids [1, 2], then it returns
@Test func aCancelledRequestGetsNoAnswer() async  // id 1 held; {"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}};
                                                  // ping id 2; open the gate: written ids == [2]
@Test func aFailedWriteEndsTheLoop() async        // write returns false on the first reply: serve returns; handle ran once
@Test func aCancelledServeWritesNothingMore() async // id 1 held; cancel serve's task; open the gate: nothing written
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `value of type 'MCPServer' has no member 'serve'`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'MCPServerTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `MCP: answers in order, and the last ones before the server ends (#99 part 2)`, body `Part of #N.`

### Task 11: `macmosh mcp`: the hint, the descriptors, the signals

**Files:**
- Create: `Sources/MacMoshKit/Agent/McpHint.swift`, `Sources/MacMoshKit/Agent/ProtocolOutput.swift`, `Sources/macmosh/McpCommand.swift`
- Modify: `Sources/macmosh/Macmosh.swift:16-17` (`McpCommand.self` between `ListCommand.self` and `OpenCommand.self`); `Sources/MacMoshKit/Run/ProcessRunner.swift:278-282` (add `sigaddset(&defaults, SIGTERM)`)
- Test: `Tests/MacMoshKitTests/McpHintTests.swift` (new), `Tests/MacMoshKitTests/ProcessRunnerTests.swift`

**Interfaces:**
- Consumes: `MCPServer`, `serve` (Tasks 9, 10); `LineReader.lines(from:)` (Task 6); `agentActions()` (Task 5, `Output.swift`); `ShellQuote.posix`; `ToolFinder.find`.
- Produces:
  - `public enum McpHint { public static func text(path: String) -> String; public static func ownPath(argv0: String, findOnPath: (String) -> String?, executablePath: () -> String?) -> String }`. `ownPath`: an `argv0` starting with `/` as given; a bare name (no `/`) through `findOnPath`, then `executablePath`; anything else through `executablePath`; `argv0` when both give nil. Never resolved through links or standardized.
  - `public enum ProtocolOutput { public static func takeOverStandardOutput() -> Int32; public static func write(_ line: String, to fd: Int32) -> Bool }`: `takeOver` returns `dup(STDOUT_FILENO)` with `F_SETNOSIGPIPE` set and points descriptor 1 at standard error with `dup2`; `write` writes `line + "\n"` whole, retrying EINTR, false on any error (EPIPE: the client has gone).

`McpCommand` (`commandName: "mcp"`, about 60 lines): if `isatty(STDIN_FILENO) == 1`, print `McpHint.text(path: McpHint.ownPath(argv0: CommandLine.arguments[0], findOnPath: { ToolFinder.find($0) }, executablePath: { Bundle.main.executablePath }))` on standard error and `throw ExitCode(1)`. Otherwise: `takeOverStandardOutput`, `signal(SIGPIPE, SIG_IGN)`, SIGINT and SIGTERM to `SIG_IGN` with a Dispatch signal source each that cancels the serve task (R12), then `await MCPServer(agent: agentActions()).serve(LineReader.lines(from: STDIN_FILENO), write: { ProtocolOutput.write($0, to: fd) })` in that task, and exit 0.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func theHintSaysHowToConnectClaudeCode() {
    #expect(McpHint.text(path: "/Applications/MacMosh.app/Contents/Helpers/macmosh") ==
        "An AI agent starts this command. To connect Claude Code, run:\n  claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp")
}
@Test func aPathWithASpaceIsInSingleQuotes() {
    #expect(McpHint.text(path: "/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh")
        .hasSuffix("-- '/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh' mcp"))
}
@Test func theHintNamesThePathItWasStartedBy() {
    let app = "/Applications/MacMosh.app/Contents/Helpers/macmosh"
    #expect(McpHint.ownPath(argv0: "/opt/homebrew/bin/macmosh", findOnPath: { _ in nil }, executablePath: { app }) == "/opt/homebrew/bin/macmosh")
    #expect(McpHint.ownPath(argv0: "macmosh", findOnPath: { _ in "/opt/homebrew/bin/macmosh" }, executablePath: { app }) == "/opt/homebrew/bin/macmosh")
    #expect(McpHint.ownPath(argv0: "macmosh", findOnPath: { _ in nil }, executablePath: { app }) == app)
    #expect(McpHint.ownPath(argv0: "./macmosh", findOnPath: { _ in nil }, executablePath: { app }) == app)
}
@Test func aLineIsWrittenWithItsNewline()       // Pipe: write("{}", to: pipe.write fd) == true; read side gets "{}\n"
@Test func aWriteToAClosedPipeIsFalse()         // read end closed, F_SETNOSIGPIPE on the write end: write(...) == false, no crash
// ProcessRunnerTests:
@Test func aChildGetsTheDefaultTerminateBackWhenMacMoshIgnoresIt() async {
    // previous = signal(SIGTERM, SIG_IGN); defer { signal(SIGTERM, previous) }
    // ProcessRunner().run("/bin/sh", ["-c", "kill -TERM $$; echo alive"], …): !result.stdout.contains("alive")
}
```

- [ ] **Step 2: Run and see it fail.** `swift build` fails: `cannot find 'McpHint' in scope`; with that stubbed, the `ProcessRunnerTests` test prints `alive`.
- [ ] **Step 3: Implement** the library pieces, the command and the one `ProcessRunner` line.
- [ ] **Step 4: Run and see it pass.** `swift build`, then by hand `printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"ping"}' | MACMOSH_SUPPORT_DIR="$(mktemp -d)" .build/debug/macmosh mcp; echo "exit $?"` prints `{"id":1,"jsonrpc":"2.0","result":{}}` and `exit 0`. Then `swift test --filter 'McpHintTests|ProcessRunnerTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `MCP: macmosh mcp, which prints how to connect when run by hand (#99 part 2)`, body `Part of #N.`

### Task 12: The smoke step's `mcp` half

**Files:**
- Create: `Tests/MacMoshKitTests/Fixtures/mcp/smoke-in.jsonl`, `Tests/MacMoshKitTests/Fixtures/mcp/smoke-out.jsonl`
- Modify: `scripts/check.sh` (the block Task 5 added)

**Interfaces:**
- Consumes: the built `.build/debug/macmosh mcp` (Task 11); Task 5's `run_with_deadline` and `$smoke`.

`smoke-in.jsonl`, new era with both `_meta` keys on every request: `server/discover`; `tools/list`; `notifications/no-such`; `tools/call` `list_macs` `{}`; `tools/call` `new_desk` `{"mac":"Attic","desk":"Loft","folder":"~/x"}`; a line `{not json`. `smoke-out.jsonl`: the five replies, the code's own output (`list_macs` gives `{"data":[],"ok":true}`; `new_desk` an `isError` result whose text is `{"cause":"unknown-mac","message":"No remote Mac called \"Attic\".","ok":false}`; the last `{"error":{"code":-32700,"message":"Parse error"},"jsonrpc":"2.0"}`), with `@VERSION@` for the version.

- [ ] **Step 1: Write the fixtures**, then add `theSmokeTranscriptIsAnsweredByteForByte` to `MCPServerTests` (the Task 9 harness over `smoke`, with an agent whose store is empty), and see it fail until the fixture is right.
- [ ] **Step 2: Add the `mcp` half** to `scripts/check.sh`, before the `desk new` lines, as the design gives it (lines 683-684 for the version and the expected file, lines 704-706 for the run and the `cmp`); change the block's echo to `check.sh: macmosh mcp and desk --json on the built binary`.
- [ ] **Step 3: Run and see it pass.** `shellcheck scripts/check.sh` and `bash -n scripts/check.sh`, both silent; `swift build`; by hand the block's commands on `.build/debug/macmosh` give `cmp` silent and status 0. Then `swift test --filter 'MCPServerTests|MenuBarPicturesTests|AppBundleTests'`, `swift test --filter ReleaseScriptRulesTests`, and `swift test --filter 'TestTargetScriptTests|ReleaseDiskImageTests|ReleaseScriptTests'`.
- [ ] **Step 4: Commit** `CI: check.sh runs macmosh mcp on the built binary (#99 part 2)`, body `Part of #N.`

### Task 13: The README section

**Files:**
- Modify: `README.md` (a new `## Let an AI agent manage your desks` after `## First use` and its `### If something's off`, before `## Remove MacMosh`, `:104`)
- Test: `Tests/MacMoshKitTests/McpHintTests.swift`

**Interfaces:**
- Consumes: `McpHint.text` (Task 11).

The section says, in the README's words ("the daily Mac", "remote Mac"), short and plain, each point once: the setup line (fixed) and that it registers the server for every project; that the server serves an agent on the daily Mac only, not agents inside desks; that running the command in a terminal prints the line with its own path, and that Homebrew cask users do that and copy the line it prints; that after moving the app, run it again; that the folder must already exist on the remote Mac, and `macmosh folders <mac> --json` lists the projects folder; that Claude Code asks every time before `remove_desk`, and other clients may remove a desk without asking; that removing closes the desk's windows and the MacMosh window then lists the desk under Ended; to restart the agent client after MacMosh updates; and the `--json` form of `desk new`, `rename`, `remove` and `window` with design 1's cause-and-exit-code table (stable from this release). No sentence pinned elsewhere in the README is repeated (`MarketingPageTests.swift:159-190`, `ScriptLinesTests.swift:18-27`, `UpdateRowsTests.swift:41-45`). Run the draft through the `unslop` skill (under 12 KiB), compare it with the draft sentence by sentence, and keep the draft wherever unslop changed a meaning.

- [ ] **Step 1: Write the failing test.**

```swift
@Test func theReadmeHasTheSetupLineOnce() throws {
    let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
    let line = McpHint.text(path: "/Applications/MacMosh.app/Contents/Helpers/macmosh").components(separatedBy: "\n")[1]
        .trimmingCharacters(in: .whitespaces)
    #expect(readme.components(separatedBy: line).count == 2)
    #expect(readme.contains("## Let an AI agent manage your desks\n"))
    // the section: from its heading to the next "\n## " (R22; README.md:10 names a sample Mac in a picture)
    let section = readme.components(separatedBy: "## Let an AI agent manage your desks\n")[1]
        .components(separatedBy: "\n## ")[0]
    #expect(!section.lowercased().contains("workhorse"))
    #expect(!section.contains("\u{2019}"))
}
```

- [ ] **Step 2: Run and see it fail.** `swift test --filter McpHintTests`: `theReadmeHasTheSetupLineOnce` fails.
- [ ] **Step 3: Write the section.**
- [ ] **Step 4: Run and see it pass.** `swift test --filter 'McpHintTests|MarketingPageTests|ScriptLinesTests|UpdateRowsTests|AppBundleTests'`, then `swift test --filter ReleaseScriptRulesTests`.
- [ ] **Step 5: Commit** `README: how to let an AI agent manage your desks (#99 part 2)`, body `Part of #N.` Then the coordinator opens part 2's pull request ("Part of #N" and "Part of #99", no closing word), quoting the draft strings for the maintainer's approval.

---

## The owner's try (after a release that carries part 2)

The agent on the daily Mac runs and reads everything it can over ssh, both Macs' logs included; you give your eyes and one "Yes". Spare is the remote Mac in these steps, and a folder such as `~/code/Loft` must already exist on it.

1. **Update MacMosh from its menu** when it offers the release. Expect: Settings > About shows the new version.
2. **In Terminal on the daily Mac, run** `/Applications/MacMosh.app/Contents/Helpers/macmosh mcp`. Expect: two lines, `An AI agent starts this command. To connect Claude Code, run:` and the `claude mcp add …` line, then the prompt comes back.
3. **Run the `claude mcp add …` line it printed.** Expect: Claude Code says it added the `macmosh` server.
4. **Start a new Claude Code session and ask it to list your remote Macs.** Expect: a `list_macs` call, and Spare listed as ready.
5. **Ask it to make a desk called Loft on Spare in `~/code/Loft`.** Expect: `Created the desk Loft on Spare.`, and the MacMosh window shows Loft within about 30 seconds.
6. **Ask it to list the desks on Spare.** Expect: Loft, with one window.
7. **Ask it to rename Loft to Den.** Expect: `Renamed Loft to Den on Spare.`
8. **Ask it to add a window to Den.** Expect: `Added a window to Den.`
9. **Ask it to remove Den.** Expect: Claude Code's permission prompt for `remove_desk`; answer Yes. Then `Removed the desk Den and closed its windows.`, and the MacMosh window lists Den under Ended (expected, answer 2 (a)).

### If something's off

- **Step 2 waits instead of printing**: the terminal is not giving the command a terminal for input; press Ctrl-C and tell the agent.
- **Step 3 or 4: Claude Code can't start the server**: the app is not in `/Applications`. Run step 2 with the path the app is at and use the line it prints.
- **Step 4 shows Spare as not ready**: open the MacMosh window and fix Spare first; the agent cannot unlock or restart it.
- **Step 5 says the folder must exist**: make the folder on Spare, or ask the agent to run `macmosh folders Spare --json` and pick one.
- **Step 9 shows no prompt**: say so before anything else; that is a defect in `remove_desk`'s entry.
- **A call never ends**: wait two minutes, then tell the agent; it reads both Macs' logs.
