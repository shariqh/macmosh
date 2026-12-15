# Mac App Store: a written answer, proven by one sandboxed trial (#213): design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every question. A store edition counts only with the same features as the download (question 2 (a)).

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends A
and takes parts from the others. A pull request built from it says "Part of #213".

## Why

The owner wants MacMosh "available through as many channels as possible: a direct download (#36), Homebrew
(#37) and the Mac App Store" (issue #213). The issue asks a research question, not for a build: "find out
whether MacMosh can be distributed in the Mac App Store, and what would have to change. Nothing here is
decided, and nothing is built."

It names its own finish line: "**Done when** this issue holds a written answer: yes, with the list of
changes and their cost; or no, with the rule that stops it. A sandboxed trial build that connects to a
remote Mac is the proof for a yes."

It also asks two things to write down: what a store build needs that the download does not, and "whether
two builds (sandboxed for the store, not sandboxed for the download and Homebrew) can share one code base
without two sets of behaviour to test."

The v1 design already ruled the store out for v1: "The Mac App Store. Its sandbox gets in the way of an app
that runs `ssh`, mosh and Homebrew tools." (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:79`).
That was a reason, not a test. This draft turns it into a tested answer.

## What the person gets

Nothing changes in the app, its release or the landing page. The owner gets three things.

1. **A written answer on #213**, in one comment, shaped like this (the values are blank until the sitting runs):

```
Mac App Store: not as MacMosh ships.
  Stopped by 2.4.5 (i) (no sandbox) and 2.4.5 (vii) (its own updater).

Store edition, ad hoc sandboxed trial, 2026-12-XX, macOS X.Y, both Macs:
                                          control       | store
  T1 app starts, files land in ...          real home    | real home / container
  T0 sandbox in force (canary refused)       -           | yes/no
  T3 status check over ssh                   ok          | yes/no
  T6 helper typed in Terminal                ok          | runs / does not run
  T2 pairing (helper in a tab)               not run     | container / real list / no run
  T4 script copy by the app                  not measured| not measured
  T5 open a desk, iTerm2 (Apple events)      ok          | yes / not found / no
  T5b open a desk, Terminal (command file)   ok          | yes / not found / no
  T5c fallback: mosh run straight from a file  -         | yes/no
  T7 a key in ~/.ssh (with the exception)    ok          | yes/no
Answer: yes, as a separate edition / no, stopped by T<n> and the rule <r>.
Open: whether App Review accepts the two exceptions. Only a submission answers that.
```

2. **An answer document**, `docs/superpowers/specs/2026-12-XX-mac-app-store-answer.md`. It has one line for
   each store rule (2.4.5 (i) to (ix), 2.5.2), each naming the trial step that settles it or saying
   "unverified". It ends with the sized list of what a store edition would change.

3. **A record of the sitting**, `docs/sittings/app-store-trial-results.md`, with the macOS version on each
   line, as the earlier sittings do (`docs/sittings/sitting-2-results.md`).

The owner's part in the sitting is eyes and hands only: clicking the system prompts, typing what a tab asks
for in T2 and T6, and saying what he sees. The sitting as written runs no pairing to its end, so he types no
password (see "What only a person at the Mac can do"). The agent runs and reads everything over ssh, as in
the earlier sittings.

## Goals, non-goals and anti-goals

**Goals**

- Answer #213 with yes, no, or "yes, as a different edition", each line backed by Apple's pages or a named run.
- Run a sandboxed build of the real MacMosh against a real remote Mac, because the issue names that as the proof.
- Make every trial result explain itself: a control run says whether a failure is the sandbox, and a canary
  says whether the sandbox was in force at all.
- Size what a store edition would cost, so the owner can decide whether to file it.

**Non-goals**

- A store edition, an edition switch, an Xcode project or any change to the shipped code.
- Any change to `App/MacMosh.entitlements`, `App/Info.plist`, `build-app.sh`, `sign-app.sh`,
  `release-checks.sh` or the workflows.
- An App Store Connect record, an upload, store signing, pricing or store wording.
- A claim about what App Review would approve. Only a submission settles that.
- New automated tests. Nothing that ships changes.

**Anti-goals (failures even if the answer comes out)**

- **Losing the owner's setup on the remote Mac.** The trial never runs the app's full Remove. That runs the
  host script's `uninstall`, which deletes the script, `tmux.conf`, the desk definitions (`desks.tsv`), the
  log and the login agent (`Sources/MacMoshKit/Setup/Removal.swift:15-22`). Those are the same files the
  real MacMosh uses on that remote Mac. Nobody clicks "Remove MacMosh from …" in a trial copy: that button
  is `.tab(["remove", id])` (`Sources/MacMoshKit/Board/ButtonRules.swift:163`), the full uninstall.
- **Losing the real MacMosh's data.** A separate bundle identifier does not give a copy its own support
  folder. `Paths.standard()` builds that folder from `FileManager.default.homeDirectoryForCurrentUser` and
  `Library/Application Support/MacMosh` (`Sources/MacMoshKit/Model/Paths.swift:15-27`), and the app uses it
  for its list, settings, tab records, updater and refresher (`Sources/MacMoshApp/MacMoshApp.swift:72, 87,
  93-101`; `Sources/MacMoshKit/Menu/MenuRefresher.swift:344`). The control copy is not sandboxed, so it reads
  and writes the owner's real `workhorses.json`, `settings.json`, `known_hosts`, `updates.json` and `tabs/`.
  The sitting therefore backs up the real support folder first and restores it at the end, with a checksum
  check (Part 2). `MACMOSH_SUPPORT_DIR` (`Paths.swift:22`) is not used: how it would reach an app started
  from Finder or `open` is unverified, and a tab's helper gets the terminal's environment, not the app's (the
  tab's line carries only the helper's path and its arguments, `Sources/MacMoshKit/Terminal/TabCommand.swift:15-24`).
- **Editing the owner's ssh files.** The v1 rule stands: "It never edits `~/.ssh/config`,
  `~/.ssh/known_hosts`…" (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:87`). The `~/.ssh`
  exception in T7 is read-only for that reason.
- **A false pass.** A result counts only if the canary shows the sandbox was in force and the control run passed
  the same step.
- **A wait with no end.** Every step has a time limit. A step that runs out of time is "not measured", never "ok".

## Constraints

**Project rules that bind this work**

- No third-party dependency. mosh and tmux are the named exceptions. Homebrew is where mosh comes from
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:429-430`).
- Placeholders only. The trial's identifiers are `io.example.macmosh.storetrial` and
  `io.example.macmosh.storetrial-control`. The store copy's remote Mac entry is named Spare, its desk Shed,
  the user alex. The record names no Mac, user or desk.
- Outside facts carry a source or a named run. Every sandbox claim below is either from Apple's pages
  (see Sources) or marked "unverified", and the trial is the named run.
- The signing certificate phrase never appears. The trial signs ad hoc (`--sign -`) only.
- Tests never touch real data. The trial is not a test. It runs on the owner's Macs only after he says yes,
  under its own identifiers. The control copy does use the real support folder, so that folder is backed up
  before the sitting and restored after it (question 3).
- One issue, one PR, "Part of #213". The PR stays a draft until the results are in (The work).
- Always run `AppBundleTests` and `ReleaseScriptRulesTests` before a PR, even a docs-only one, because the
  certificate-phrase test scans every tracked file (`Tests/MacMoshKitTests/AppBundleTests.swift:103-125`).

**Earlier decisions**

- "An install people can trust: signed and notarized by Apple, with a Homebrew command."
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:67`)
- Sending Apple events "needs a usage message and, under the hardened runtime, the Apple Events entitlement"
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:508`). For the Local Network permission, "a helper it
  starts (such as `ssh`) counts as the app" (`:509`).
- In-app updates: the owner chose "Apple's signature, no new key" (`docs/superpowers/specs/2026-12-03-in-app-updates-design.md:9`).
  The cask has `auto_updates true` (`:216`).
- "The app is not sandboxed and is signed with the hardened runtime" (`docs/superpowers/plans/2026-12-03-in-app-updates.md:52`).
- The shipped entitlements are "`com.apple.security.automation.apple-events` true, and nothing else"
  (`docs/superpowers/plans/2026-11-19-macmosh-v1.md:1833`), pinned by
  `AppBundleTests.theEntitlementsFileHasOnlyAppleEvents` (`Tests/MacMoshKitTests/AppBundleTests.swift:88-92`).
- `release-checks.sh` requires both binaries' entitlements to equal `App/MacMosh.entitlements`
  (`scripts/release-checks.sh:249-262`). The trial files live under `docs/`, so no release can pick them up.
- The landing page may not say "App Store" (`Tests/MacMoshKitTests/MarketingPageTests.swift:142`). This
  draft does not touch the page.
- PR #252 (not merged) changes `App/Info.plist`, `AppBundleTests.swift`, `MacMoshApp.swift` and adds a login
  item built on `SMAppService.mainApp`. This draft touches none of them.

**What the code does today that the sandbox meets** (code map, checked where cited)

- `Paths.standard()` builds the support folder and the ssh folder from
  `FileManager.default.homeDirectoryForCurrentUser` (`Sources/MacMoshKit/Model/Paths.swift:15-28`). It
  honours `MACMOSH_SUPPORT_DIR` for the support folder; "`~/.ssh` never moves" (`:13-14`).
- Every ssh call pins MacMosh's own known-hosts file and `GlobalKnownHostsFile=/dev/null`
  (`Sources/MacMoshKit/SSH/SSHInvocation.swift:17-25`), then adds `IdentitiesOnly=yes` and `-i <key>` (`:38`).
  `IdentityAgent=none` is added only for MacMosh's own key (`:40`); a key the person chose keeps the agent
  (`:30-31`). So T7 also depends on a sandboxed ssh reaching the ssh agent's socket, which is unverified. The
  app has no setting that adds `-F` (`:36-52`).
- The app itself runs `ssh`, `osascript` and `open`. It never makes a key: `ensureIdentity`, the only caller
  of `ssh-keygen` (`Sources/MacMoshKit/SSH/KeyManager.swift:55-72`), is reached only from pairing
  (`Sources/MacMoshKit/Setup/Pairing.swift:88`) and the checklist's fixes
  (`Sources/MacMoshKit/Setup/Checklist.swift:234`), and both run in the helper.
- Every setup flow runs the bundled helper `Contents/Helpers/macmosh` in a terminal tab
  (`Sources/MacMoshApp/MacMoshApp.swift:90`; `Sources/MacMoshKit/Terminal/TabCommand.swift:15-24`): Pair… and
  Add a Mac… (`.tab(["pair", id])`, `.tab(["pair"])`, `ButtonRules.swift:41, 166`), Finish setting up… and the
  checklist (`prepare`, `:49, 157`), Fix… (`:30`), Remove (`:163`), unlock (`:36`), and the checklist's
  pair, Homebrew, desk-server and power fixes (`Sources/MacMoshKit/Setup/WorkhorseChecks.swift:107, 154, 199,
  218, 233`). The helper's commands use `Paths.standard()` (`Sources/macmosh/PairCommand.swift:19`,
  `Sources/macmosh/ConnectCommand.swift:9`, `Sources/macmosh/RemoveCommand.swift:22`). The helper's parent is
  the terminal, not the app, so it runs outside the app's sandbox and reads whatever home the terminal has.
- Mosh is started by the helper in the tab (`Sources/macmosh/ConnectCommand.swift:20-24`;
  `Sources/MacMoshKit/Connect/ConnectRunner.swift:35-45`), never by the app.
- `Pairing.add` returns the saved entry when the address is already in the list, and writes a new, unpaired
  entry otherwise, before any question is asked (`Sources/MacMoshKit/Setup/Pairing.swift:56-72`). Pairing then
  asks for "yes" after the fingerprint and hands the terminal to `ssh-copy-id` for the remote Mac's password
  (`:97-107`).
- A tab line accepts only `[A-Za-z0-9@%+=:,./_-]` (`TabCommand.swift:10, 28-37`). The trial copy must sit at
  a path with none of the other characters.
- Opening a tab tries Apple events first and falls back to a `.command` file when Automation is refused
  (`Sources/MacMoshKit/Terminal/TabOpener.swift:41-53`). "a command file can open a tab but can't bring one
  forward" (`TabOpener.swift:61-62`, the doc comment of `select`).
- The app copies its own host script to a remote Mac without being asked. `MenuRefresher.standard()` wires
  `copyScript` to `HostInstaller.replaceScript` (`Sources/MacMoshKit/Menu/MenuRefresher.swift:348-358`), and
  `ScriptUpdates` orders a copy whenever `HostInstaller.decide` returns `.replace`, that is, whenever the
  remote Mac's version is older than the build's (`ScriptUpdates.swift:87-100`;
  `Sources/MacMoshKit/Host/HostInstaller.swift:103-114`). At the same version it returns `.keep` and copies nothing.
- The status check stats the key before it runs ssh; an unusable key gives `identityUnusable` and no ssh call
  (`Sources/MacMoshKit/Status/StatusChecker.swift:61-62`).
- The log subsystem is the constant `MacMoshInfo.bundleID`, not the running bundle identifier
  (`Sources/MacMoshKit/Menu/MenuLog.swift:13`), so both trial copies log under the real app's subsystem.
- The updater refuses for many reasons before the signature check: a translocated copy, a read-only volume
  or an unwritable folder returns `.moveToApplications` or `.cannotReplace`, and only then a build that is
  not Apple-signed returns `.fromSource` (`Sources/MacMoshKit/Update/UpdateFeasibility.swift:55-65`). Either
  way an ad hoc trial never updates itself. Whether its scheduled check still asks GitHub's API is unread, so
  the sitting turns automatic checks off in each copy's settings (for the control, that is the real
  `settings.json`, restored at the end).

**Outside facts that bind** (each quoted with its source in Sources)

- S1. The store requires the App Sandbox.
- S2. Guideline 2.4.5 (i) sandboxed; (ii) self-contained, nothing in shared locations; (iii) no login-time code
  or lingering processes without consent; (iv) no downloaded code that changes the app; (v) no root; (vi) no
  license screen, license keys or own copy protection; (vii) updates only through the store; (viii) no
  deprecated or optionally installed technologies; (ix) all language support in one bundle.
- S3. Guideline 2.5.2: no reading or writing outside the container, no downloading code that changes features.
- S4. A sandboxed app cannot send Apple events to arbitrary apps.
- S5. A sandboxed app "doesn't have unrestricted access to the user's home folder"; an embedded tool "must
  inherit the containing app's sandbox configuration".
- S6. "New processes inherit the sandbox of their parent." So `ssh` and `osascript` started by a sandboxed
  MacMosh run inside its sandbox. The helper in a tab does not: its parent is the terminal.
- S7. A helper carries exactly two entitlements: `app-sandbox` and `inherit`.
- S8. ssh builds the path of the person's ssh settings file from the password database's home (`pw->pw_dir`),
  not from `$HOME`, and keeps that home for the connection. Whether keys and known hosts are found the same
  way is unverified (the function that expands them was not read). The version of OpenSSH that macOS ships
  was not checked.
- S9. For UDP, which mosh uses, an app usually needs both network entitlements. The trial does not need the
  server one, because mosh runs under the terminal, not under the app.
- S10. Scripting another app needs a scripting-targets entitlement or an Apple events temporary exception,
  which holds an array of the target apps' bundle identifiers. iTerm2 declares no scripting access groups;
  whether Terminal declares any is unverified until the agent counts it on the day. If neither
  does, only the exception fits. Apple calls that exception temporary.
- S11. File-access temporary exceptions (such as one for `~/.ssh`) appear only in Apple's 2017 archive, which
  says to use a read-only one when it will do. Whether review still accepts them is unverified.
- S12. The hardened runtime is needed for notarization and is "best practice" for store apps.
- S13. Apple names Console as the place to see sandbox violations: "The message names the process that
  violated the App Sandbox restrictions, the violating action".

## Approaches

Three ways were considered.

**A. One sandboxed trial of the real app, on the owner's two Macs (recommended).** A docs-only PR adds the
trial's entitlements files, a sitting script, the results and the answer. The trial re-signs an ad hoc copy
of today's build.
- Gains: it is the only way that meets the issue's proof for a yes. It runs MacMosh's real code (its ssh
  options, its `Paths`, its bundled helper). The PR can merge whatever the verdict. No overlap with #252.
- Costs: it needs the owner at his Macs for the prompts. No runner can repeat it. An ad hoc signature may not
  behave like a store signature (unverified).

**B. Build the store edition now, then trial it.** An `Edition` value, store paths, tabs through command
files, the updater and brew switched off, store signing.
- Gains: the best picture of a store edition a person could use.
- Costs: an L to XL change to shipping code before anything shows the sandbox allows the core path. It stacks on
  unmerged #252. It quietly drops features (see "What a store edition would change"). If the answer is no, the
  PR is dead code.

**C. A stand-in probe on GitHub's runners.** A small separate program, signed three ways, checks what the
sandbox allows.
- Gains: repeatable by anyone, never touches the owner's Macs, self-checking through a canary and a control.
- Costs: it never runs MacMosh and never reaches a remote Mac, so it cannot give the issue's proof for a yes. Its
  results carry over to MacMosh only by argument. It adds lasting CI machinery for a one-time question.

**Why A.** The issue asks for a proof only A gives, at a docs-only cost. A takes C's discipline (control run,
canary, time limits, the macOS version on every line) and B's change list (as the sized cost of a yes, built
by nobody yet). C stays available as a later issue if the sitting leaves a plain-sandbox fact open; it is not
asked now.

## The design

### Part 1: the trial's signing files (under `docs/sittings/app-store-trial/`)

They sit under `docs/`, not `App/`, so no release check can pick them up and the icon pictures workflow, which
runs on `App/**` changes, is not started. Each key below is written out in full; the sources are under S7,
S10 and S11 (Apple's archive page, read 14 December 2026).

- `store.entitlements`:
  - `com.apple.security.app-sandbox` true (S1)
  - `com.apple.security.network.client` true, for the app's own ssh
  - `com.apple.security.automation.apple-events` true (the shipped key)
  - `com.apple.security.temporary-exception.apple-events`, an array of two strings: Terminal's and iTerm2's
    bundle identifiers (S10). The agent reads both from the apps' own `Info.plist` on the day and writes
    them in, rather than writing them from memory.
  - No `com.apple.security.network.server`: the app never starts mosh (S9 and the code map above).
- `store-ssh.entitlements`: the same, plus
  `com.apple.security.temporary-exception.files.home-relative-path.read-only`, an array holding the one
  string `/.ssh/` (S11: each string starts with a slash and a folder ends with one). Read-only, because T7
  only reads a key and the v1 rule forbids editing `~/.ssh`. Used only for T7.
- `helper.entitlements`: exactly `com.apple.security.app-sandbox` and `com.apple.security.inherit` (S7).
- The control run uses today's `App/MacMosh.entitlements` unchanged, so the control matches the shipped app
  (it includes the Apple Events key; a control without it would fail T5 for the wrong reason).

### Part 2: the sitting script, `docs/sittings/app-store-trial.md`

**Before the sitting (the agent, over ssh)**

1. **The build.** It runs on the Mac you sit at, in a clean MacMosh checkout at a named commit, with the
   existing `scripts/build-app.sh --adhoc --into dist/storetrial` (`--into` takes only a folder under `dist/`,
   `scripts/build-app.sh:28`). It waits for the single-builder slot: one build at a time on that Mac. The
   result is copied twice into `/Users/Shared/macmosh-storetrial/`, as `MacMosh-control.app` and
   `MacMosh-store.app`. Before signing, the agent checks each helper's full path
   (`…/Contents/Helpers/macmosh`) against `TabCommand.isSafe`'s set (`TabCommand.swift:28-37`).
2. **Identifiers and signing.** In each copy (never the tracked `App/Info.plist`), set `CFBundleIdentifier` to
   `io.example.macmosh.storetrial-control` or `io.example.macmosh.storetrial`. A separate identifier keeps the
   real app's Automation grant and any container apart from the trial; it does not separate the support
   folder (anti-goals). Then sign each copy with two plain
   `codesign --force --options runtime --entitlements <file> --sign -` lines: the helper first, then the app.
   `sign-app.sh` is not used, because it gives both binaries one file (`scripts/sign-app.sh:93-94`).
3. Read back `codesign -d --entitlements -` on both binaries of both copies and save it to the record.
4. **The version check, a hard stop.** Compare `MACMOSH_HOST_VERSION` and `MACMOSH_PROTOCOL` at the build's
   commit (`host/macmosh-host:7-8`) with what the remote Mac reports. If they are not exactly equal, the
   agent does not start either copy: it rebuilds at a commit that matches, or stops the sitting. At a newer
   build version the app's first status check would replace the owner's script on its own (code map). At
   main 03ee659 the script is unchanged since the 1.1.2 release commit 02346cc.
5. **Backups.** With the real MacMosh quit, the agent copies the real support folder
   (`~/Library/Application Support/MacMosh`) to a dated folder next to it, and saves a checksum list of every
   file in both (`shasum -a 256`); the two lists must match before the sitting goes on. On the remote Mac it
   saves dated copies of `~/.ssh/authorized_keys` and `~/.macmosh/desks.tsv`, and checks that `desks.tsv`
   has no desk named Shed.
6. **The canary.** A new key pair in a fresh folder in the real home, outside `~/.ssh`, mode 0600, for
   example `/Users/alex/macmosh-storetrial-canary/canary_ed25519`. Its public half is never put on any Mac,
   so it can never sign in.
7. Note the macOS version of both Macs.

**Which key each copy uses**

| Copy | Key | `authorized_keys` on the remote Mac |
|---|---|---|
| Control | The real `~/.ssh/macmosh_ed25519`, through the real list's already paired entry | Nothing added, nothing removed |
| Store, if T1 shows a container home | A key the agent makes in the container's ssh folder (the path T1 shows) before T0 | Its one public line, added by the agent over ssh after the dated copy; removed at cleanup |
| Store, if T1 shows the real home | The real key, as the control | Nothing added, nothing removed |
| T0 canary | The canary key | Never installed |
| T7 | The real `macmosh_ed25519`, named by absolute path in the entry's `identityFile` | Nothing added, nothing removed |

**On the day**

- The real MacMosh stays quit for the whole sitting and is reopened only after the restore (question 3).
- **The control shares the real list.** It is not sandboxed, so it sees the real entry for the remote Mac,
  already paired with the real key. It is not paired again.
- **The store copy gets its entry from the agent, not from pairing.** Pairing runs in the helper, which reads
  the terminal's home, so it cannot put an entry into a container (code map). After T1, while the store copy
  is quit, the agent writes one entry into the container's `workhorses.json`: a copy of the real entry with
  the id `spare` and the name Spare (checked absent from the real list first), and one line
  `macmosh-spare <host key>` into the container's `known_hosts` (the alias is `"macmosh-" + id`,
  `Sources/MacMoshKit/Model/Workhorse.swift:110`; the line's form is `WorkhorseStore.swift:134`). It checks
  the file still parses (`python3 -m json.tool`). The record says the store copy was not paired through its
  interface. If T1 shows the store copy uses the real home, this step is skipped and the store copy uses the
  real entry, as the control does. Whether macOS asks when a process that is not sandboxed writes into a
  container is unverified; if it asks, the owner answers and the record notes it.
- Automatic update checks are turned off in each copy's settings.
- Every step runs first on the control copy, then on the store copy. A step that fails on the control is
  recorded "trial setup, not sandbox". Every step has a time limit of five minutes; running out is "not
  measured". The agent writes the start and end time of each step from `date` into the record.

**The steps, in the order they run**

| Step | What happens | What the agent reads |
|---|---|---|
| T1 start | The app starts | Where its support folder appears: in the real home or inside its container. This answers what `homeDirectoryForCurrentUser` returns in the sandbox (unverified today) |
| T0 canary | Store copy only, after its entry exists. With the copy quit, the agent sets the entry's `identityFile` in the container's `workhorses.json` to the canary key's absolute path (not `~`: tilde expansion inside the sandbox is unverified), starts the copy and waits for one status check. Then, with the copy quit again, it sets `identityFile` back | Sandbox in force if either (a) Console shows a refusal of the app's stat or read of the canary and the row says the key is unusable (`StatusChecker.swift:61-62`), or (b) ssh runs and Console shows a refusal of ssh's read (S13). Only "ssh loads the key and the remote Mac refuses it" means the sandbox was not in force, and every store result is then void. Control: not run (it is not sandboxed, and the edit would land in the real list) |
| T3 status check | The board shows the remote Mac's state | The app's log lines in the step's time window and the board row. Console for any refused read of the real `~/.ssh` by ssh (S8) |
| T6 command | The owner types the full path of the copy's bundled `macmosh` into Terminal, with `status` | Whether a helper signed only with `inherit`, started by a parent that is not sandboxed, runs at all (unverified). This runs before T2 and T5, which depend on it |
| T2 pairing | Store copy only: Add a Mac… opens the helper in a tab (`ButtonRules.swift:166`). The owner types the remote Mac's usual `alex@192.168.1.20`-style target, then `no` at the fingerprint question, so nothing reaches `ssh-copy-id` | Whether the helper ran (T6), and which list it read: a new unpaired entry in the container's `workhorses.json` means the container (`Pairing.swift:70`); no change there means the real list, where the address is already saved (`Pairing.swift:60-64`). Either way the store copy cannot pair through its interface into the container. Control: not run, because the real entry is already paired and reuses the real MacMosh key |
| T4 script copy | Not run. At the same version `decide` returns `.keep` and nothing is copied; a different version would replace the owner's script | Recorded "not measured": measuring the app's own copy needs an older script, which only a second user account on the remote Mac allows (question 4 (b)). The install also runs in the helper when started from Finish setting up… (`ButtonRules.swift:49`) |
| T5 iTerm2 | The control makes one new desk named Shed with the board's New desk… form, run by the app over its own ssh (`Sources/MacMoshKit/Board/WindowActionRunner.swift:164`). Both copies then open only Shed in iTerm2 through Apple events; the owner allows the Automation prompt | The tab's processes (`ps -o command=`), which show the helper, the `-i` key path and the known-hosts path ssh was given; the mosh session on the remote Mac. Store copy with a container home: the helper reads the real list, which has no `spare`, so it must end with "not found" (`ConnectCommand.swift:9-15`). That is a finding about the store edition (the helper and the app see different folders), not trial setup; go straight to T5c |
| T5b Terminal | Open Shed in Terminal; the owner clicks Don't Allow on the Automation prompt, so the app falls back to a `.command` file | The same, plus whether a sandboxed app can hand a file in its own temporary folder to Terminal (unverified). The same "not found" rule as T5 |
| T5c fallback | Only if the helper fails or says "not found" in T5 or T5b: the agent writes a `.command` file that runs mosh straight to Shed, with the key inside the store copy's container | Whether a terminal that is not sandboxed can read a key inside a sandboxed app's container, and whether macOS asks (unverified) |
| T7 own key | Re-signed with `store-ssh.entitlements`; with the copy quit, the agent sets the entry's `identityFile` to the real key's absolute path | Whether the read-only exception opens `~/.ssh` to the trial's ssh, and whether it reaches the ssh agent's socket |

One question (whether a sandboxed ssh given `-F` with an empty settings file still tries the real `~/.ssh`)
is left out of the sitting. A command the agent starts over ssh runs outside
the app's sandbox, and the app has no setting that adds `-F`, so nothing in reach can measure it. It moves to
the change list as unverified.

**Cleanup (on the day, before the real MacMosh is reopened)**

1. Quit both trial copies.
2. On the remote Mac, the agent runs `~/.macmosh/macmosh-host desk-remove Shed --kill` over its own ssh
   (`host/macmosh-host:895-948`, usage at `:909`, dispatch at `:2602`), then checks that `desks.tsv` equals
   the copy saved before the sitting. Only Shed is removed; no other desk is closed.
3. Only if a store key's line was added: the agent removes that one line. It first saves another dated copy
   of `authorized_keys`, then runs the same whole-field `awk` match as the host script
   (`host/macmosh-host:2081-2085`) with the store key's public field into a temporary file in `~/.ssh`, shows
   the `diff` against the file, checks that exactly one line went and that the result equals the copy saved
   before the sitting, keeps the file's mode, and only then moves the temporary file over the original. If
   any check fails, it leaves the original and both copies in place and records it. The control's and T7's
   real key line is never touched.
4. The store copy's container folder (the one T1 found) is moved to the Trash.
5. The control's data: the agent moves the sitting's support folder to the Trash, copies the backup back in
   its place, and checks that the checksum list of the restored folder equals the one saved before the
   sitting. Only then is the real MacMosh reopened.
6. The agent lists what is left on the Mac you sit at: the two trial copies, the canary key, the backup and
   the trial identifiers' Automation entries. Moving files to the Trash is the agent's; clearing the
   Automation entries is a system setting, so it is the owner's to do or approve.
7. The host log on the remote Mac gains lines from the trial's checks; it is not restored. The host script
   and the login agent are untouched.

If the sitting stops halfway, these steps still run, in this order.

### Part 3: the answer document

`docs/superpowers/specs/2026-12-XX-mac-app-store-answer.md` holds:

1. The verdict, one line, judged against the owner's answer to question 2 (what a store edition must keep).
2. One line per rule: 2.4.5 (i) to (ix) and 2.5.2. Each names the trial step that settles it or says
   "unverified". These lines can be written today: (i) fails as shipped (no `app-sandbox` key in
   `App/MacMosh.entitlements`) and (vii) fails as shipped (`Sources/MacMoshKit/Update/`). (vi) and (ix) are
   expected to be met as shipped; the answer document cites the search of `Sources/` that shows no license
   check and the listing of the bundle's resources, made when it is written. The questions with no written
   answer from Apple stay "unverified": whether (ii), (iii) and (iv) apply to the script and login agent
   MacMosh places on another Mac at the person's request; whether a mosh the person installs is an "optionally
   installed technology" under (viii); whether (v) applies to `sudo pmset`, which the person types on the remote
   Mac.
3. The sized list of what a store edition would change (below).
4. The issue's question on two builds and one code base, answered from that list.

### What a store edition would change (written down, built by nobody)

| Change | Size | Note |
|---|---|---|
| An `Edition` value read from `Info.plist` once at launch and passed down | S | Overlaps #252's `Info.plist` and `MacMoshApp.swift` |
| A separate bundle identifier | S | `MacMoshInfo.bundleID` is also a constant for the log subsystem (`Sources/MacMoshKit/Menu/MenuLog.swift:13`) |
| The updater off: a new `.appStore` result in `UpdateFeasibility`, no update rows, no scheduled check | S | 2.4.5 (vii) |
| Homebrew: `brew install mosh` on this Mac (`Sources/MacMoshKit/Setup/Checklist.swift:229-230`), `brew install mosh tmux` run on the remote Mac (`Checklist.swift:115, 237-238`) and `prepare --install-homebrew` (`WorkhorseChecks.swift:154`) become Copy Command buttons | S to M | Whether (iv) or (viii) covers them is unverified; this is a precaution |
| Separate entitlements for the app and for the helper; `--store` in `build-app.sh` and `sign-app.sh`; a store check in `release-checks.sh` | M | S7 |
| Key and known hosts inside the container | S if T1 shows the home resolves there; M otherwise | Whether a sandboxed ssh given `-F` with an empty settings file stops reading the real `~/.ssh` is unverified |
| Every setup flow that runs `macmosh` in a tab (pair, prepare and its fixes, remove, unlock, power, restarting the desk server) moves into the app, or the helper learns to find the container | L to XL | Today each runs outside the sandbox and reads the terminal's home (code map). Pairing also needs the person's password typed into `ssh-copy-id`, which needs a terminal |
| If T5 or T6 fails: tabs run mosh straight from a `.command` file, not the helper | L | Needs a quoting path beyond `TabCommand`'s safe set: a container path holds "Application Support", with a space. It drops what the helper does: the status check and its saved result before connecting (`Sources/macmosh/ConnectCommand.swift:17-19`), the retry after a lost connection (`Sources/MacMoshKit/Connect/ConnectRunner.swift:39-45`), the end-of-connection message that waits for a key, and tab records and titles. Bringing a tab forward also needs Apple events. This is the "two sets of behaviour" the issue asks about |
| The `macmosh` command for Terminal | depends on T6 | |
| A key the person chose in `~/.ssh` | depends on T7 | Needs the archive-only exception (S11), a review risk |
| Two editions on one Mac, sharing one remote Mac | M | A protocol change (`host/macmosh-host:8`) makes the older edition show the script as outdated (`Sources/MacMoshKit/Status/StateResolver.swift:44-47`). Store review delays make that likelier. The newer edition copies its script over the older one's on its own (`ScriptUpdates.swift:87-100`) |
| Store signing, the App Store Connect record, review notes that describe the host script and login agent plainly, review before each update | M, owner only | Needs the membership in question 5 |
| Landing-page wording | S, owner's call | `MarketingPageTests.swift:142` refuses "App Store" today |

### What happens on failure

- A step fails on the control: "trial setup, not sandbox". The agent fixes the setup and runs it again, or
  records it and moves on.
- The canary result shows the sandbox was not in force on an ad hoc signature (T0's only voiding outcome).
  Every store result is void, and the answer says the trial could not prove anything; question 5's option
  (b) is then the only way forward.
- A store step fails and the control passes: recorded as "ad hoc trial: refused", with the Console line. It is
  never written as a firm no, because a store signature might behave differently (unverified).
- T5 or T5b ends in "not found" for the store copy: a finding that the helper and the app see different
  folders, then T5c.
- The helper fails in a tab: T5c says whether a store edition could still open a desk, at the L cost above.
- Any step runs out of time: "not measured".
- A backup or restore check fails: the agent stops, leaves every copy in place, and the real MacMosh is not
  reopened until the owner has seen the record.
- The sitting stops halfway: the cleanup steps still run, in order.

### What happens with an older version on the other machine

- The app copies its own script to a remote Mac whose version is older than the build's (code map). So the
  version check before the sitting is a hard stop: neither copy starts unless the build's script version and
  protocol equal the remote Mac's exactly.
- At equal versions `decide` returns `.keep`, so no copy is made, and T4 is "not measured".
- The trial copy never replaces the real MacMosh, and the real app is reopened after the restore.
- For a future store edition, the older-script case is the row about two editions in the table above.

## How it is tested

- **No product code changes.** The existing suites pass unchanged. `theEntitlementsFileHasOnlyAppleEvents`
  keeps proving the shipped entitlements did not change.
- **Before the PR:** run `AppBundleTests` and `ReleaseScriptRulesTests` (the certificate-phrase scan covers
  the new tracked files), and `scripts/check.sh` if the builder's turn allows.
- **Read checks on the trial files:** `plutil -lint` on the three entitlements files, and the helper file
  holding exactly two keys.
- **The sitting is the proof.** For each step the agent reads, over ssh: the signatures (`codesign -d`), the
  container folders, the board rows, Console's sandbox lines, the tab's processes and the mosh session on the
  remote Mac.
- **The log.** Both trial copies and the real app log under one subsystem (`MenuLog.swift:13`), so the agent
  filters by each copy's executable path instead:
  `log show --start '<step start>' --end '<step end>' --predicate 'processImagePath == "/Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/MacOS/MacMosh"'`,
  and the same with `MacMosh-control.app`. The predicate field name `processImagePath` is unverified; the
  agent checks it against `man log` on the Mac you sit at before the sitting. The step times come from the
  record.
- **What only a person at the Mac can do:** answer the Automation and Local Network prompts, click Don't Allow
  in T5b, type the command in T6, type the target and `no` in T2, answer any prompt about a container, and
  say what each tab shows. The sitting runs no pairing to its end. If one is ever run to its end (only under
  question 4 (b)), it needs his `yes` after comparing the fingerprint and the remote Mac's password typed into
  `ssh-copy-id`, which the agent never sees (`Pairing.swift:96-106`): at most one for each copy.
- **What nothing here reaches:** App Review, a store signature, and updates through the store.

## The work

One PR, held as a draft until task 4, then merged. It says "Part of #213".

1. Write the three entitlements files and the sitting script. Size S. **Can be built before the owner decides.**
2. Write the answer document with the lines that need no trial filled in, the rest "not measured yet", and the
   store-edition table. Size S. **Can be built before the owner decides.** Tasks 1 and 2 open the PR as a
   draft; it is not merged yet.
3. The sitting: build, re-sign, backups, control and store runs, cleanup and restore. Size M. Needs
   questions 1, 3 and 4.
4. Write the results, finish the answer, add them to the same PR, post the comment on #213, and mark the PR
   ready. Size S.
5. Only on the owner's word (question 5): a new issue for a store edition. The runner probe (approach C) is a
   separate later issue only if the sitting leaves a plain-sandbox fact open.

## Questions for the owner

1. Run the trial, or answer from Apple's pages alone? (a) Run the trial (recommended). (b) Write "no for now" from the pages and stop. (c) Mark this issue not planned and stop.
2. What must a store edition keep to count as "yes, as a different edition"? (a) The full core path, including opening desks in tabs (recommended). (b) Status and Copy Command only would count. (c) Any sandboxed build that connects counts.
3. The control copy and the real MacMosh share one support folder. (a) Quit the real MacMosh, back up its folder, let the control use it, restore it and check it, then reopen the app (recommended). (b) Run the control under a second user account on the Mac you sit at. (c) A separate folder through `MACMOSH_SUPPORT_DIR`, once its way into an app started from Finder and into a tab's helper is proven.
4. The remote Mac during the trial. (a) The agent adds the store key's one line to `authorized_keys` after a dated copy and removes only that line at the end; the trial's desk Shed is removed; nothing else changes (recommended). (b) Run the trial against a second user account you make on the remote Mac, which also lets T4 be measured.
5. If the trial passes, what next? (a) File a store-edition issue and stop there; no Apple program membership or App Store signing now (recommended). (b) Enrol for App Store distribution if needed, which costs money and creates an App Store Connect record, and submit a test build to App Review to settle the exceptions. (c) Nothing more.

## Sources

All Apple pages below were read on 14 December 2026, as their JSON or HTML form. The pages under S11, S12
and S13 were read a second time that evening to check the quotations.

- **S1.** "To distribute a macOS app through the Mac App Store, you must enable the App Sandbox capability."
  https://developer.apple.com/documentation/security/app-sandbox
- **S2, S3, guideline 4.7.** App Review Guidelines, page footer "Last Updated: October 16, 2026".
  https://developer.apple.com/app-store/review/guidelines/
  - 2.4.5 (i) "must be appropriately sandboxed, and follow macOS File System Documentation."
  - 2.4.5 (ii) "must be packaged and submitted using technologies provided in Xcode; no third-party installers
    allowed. They must also be self-contained, single app installation bundles and cannot install code or
    resources in shared locations."
  - 2.4.5 (iii) "may not auto-launch or have other code run automatically at startup or login without consent
    nor spawn processes that continue to run without consent after a user has quit the app."
  - 2.4.5 (iv) "may not download or install standalone apps, kexts, additional code, or resources to add
    functionality or significantly change the app from what we see during the review process."
  - 2.4.5 (v) "may not request escalation to root privileges or use setuid attributes."
  - 2.4.5 (vi) "They may not present a license screen at launch, require license keys, or implement their own
    copy protection."
  - 2.4.5 (vii) "must use the Mac App Store to distribute updates; other update mechanisms are not allowed."
  - 2.4.5 (viii) "may not use deprecated or optionally installed technologies (such as Java)."
  - 2.4.5 (ix) "Apps must contain all language and localization support in a single app bundle."
  - 2.5.2 "Apps should be self-contained in their bundles, and may not read or write data outside the
    designated container area, nor may they download, install, or execute code which introduces or changes
    features or functionality of the app, including other apps."
  - 4.7 "Apps may offer certain software that is not embedded in the binary, specifically HTML5 and JavaScript
    mini apps and mini games, streaming games, chatbots, and plug-ins. Additionally, retro game console and PC
    emulator apps can offer to download games." The draft reads this as not covering a host script, which is
    the draft's reading, not Apple's words.
  - The issue quoted the same 2.4.5 text when it was read on 30 November 2026.
- **S4, S5.** "Sending Apple Events to arbitrary apps." (listed as incompatible with App Sandbox); "The
  sandboxed app doesn't have unrestricted access to the user's home folder."; "If your macOS app embeds a
  command-line tool, that tool must inherit the containing app's sandbox configuration."
  https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox
- **Container access.** "Your app has full read and write access to its sandbox container, and can run
  programs located there as well." and "If your app tries to access the sandbox container owned by another
  app, the system asks the person using your app whether to grant access." Also: "Your app can't automatically
  gain full disk access through an entitlement or with code".
  https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox
- **S6.** "New processes inherit the sandbox of their parent." Manual page sandbox(7), read locally on macOS
  27.3 on 14 December 2026.
- **S7.** "a child target must use exactly two App Sandbox entitlement keys: com.apple.security.app-sandbox and
  com.apple.security.inherit. If you specify any other App Sandbox entitlement, the system aborts the child
  process." https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html
  (archive, 2017). The current page agrees: "check that the tool is signed with just these two entitlements".
  https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app
- **S8.** OpenSSH `ssh.c` calls `pw = getpwuid(getuid());` (line 664), builds the settings path as
  `"%s/%s", pw->pw_dir, _PATH_SSH_USER_CONFFILE` (lines 581-582) and keeps the home as
  `cinfo->homedir = xstrdup(pw->pw_dir);` (line 1417). Keys and known hosts go through
  `tilde_expand_filename(..., getuid())` (lines 1538, 2410), which lives in `misc.c`; that file was not read,
  so how they find the home is unverified. The file was fetched from the tag `V_10_6_P2`; its own header reads
  `$OpenBSD: ssh.c,v 1.642 2026/09/23`.
  https://raw.githubusercontent.com/openssh/openssh-portable/V_10_6_P2/ssh.c
- **S9.** "For UDP sockets, the network entitlements restrict both initiation and data flow. For example, an
  app with only the client entitlement enabled can send, but not receive, data. Apps using UDP usually require
  both entitlements."
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.client
- **S10.** "with App Sandbox you cannot send Apple events to other apps unless you configure a scripting-targets
  entitlement or an apple-events temporary exception entitlement." and "When an app you are scripting does not
  provide scripting access groups, use the apple-events temporary exception entitlement instead. This
  entitlement contains an array of strings, each of which should contain the bundle identifier of an app to
  which you want to send Apple events." The key is `com.apple.security.temporary-exception.apple-events`,
  "Enables sending of Apple events to one or more destination apps."
  https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html
  (archive, last updated 2017-03-27). Technical Q&A QA1888: "this type of entitlement is intended to be
  temporary, and your app should not plan to use it indefinitely" and "requesting apple-events temporary
  exception entitlements for the Finder and System Events will likely result in rejection during the app
  review process". https://developer.apple.com/library/archive/qa/qa1888/_index.html
  No access groups in iTerm2: a count of `access-group` in iTerm2's scripting definition at tag
  `v20261214-nightly` returned 0.
  https://raw.githubusercontent.com/gnachman/iTerm2/v20261214-nightly/iTerm2.sdef
  Terminal's count is unverified until the agent counts
  `access-group` in `/System/Applications/Utilities/Terminal.app/Contents/Resources/Terminal.sdef` on the
  day and saves the file to the record.
- **S11.** "your app has access only to its container, to its application group containers, to locations that
  are POSIX world-readable, and to locations in the file system that the user indicates direct intent to use";
  "Each string must start with a slash ( / ) character—whether it represents an absolute path or a path
  relative to the user's home directory. If a path you provide specifies a directory rather a file, you must
  end the path with a slash character."; "Do not use a read/write entitlement when a read-only entitlement
  will do."; the key the trial uses, `com.apple.security.temporary-exception.files.home-relative-path.read-only`,
  "Enables read-only access to the specified files or subdirectories in the user’s home directory."; a
  temporary exception must be explained by naming it "in the App Sandbox Entitlement Usage Information section
  in App Store Connect". Same archive page as S10 (last updated 2017-03-27), read again on 14 December 2026:
  https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html
  Apple's current entitlement indexes list no temporary-exception key (a search of both pages' JSON for
  "temporary" found none, 14 December 2026):
  https://developer.apple.com/documentation/bundleresources/security-entitlements and
  https://developer.apple.com/documentation/bundleresources/entitlements
- **All files entitlement.** `com.apple.security.files.all` is marked deprecated in 10.11.
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.files.all
- **Apple Events key.** "A Boolean value that indicates whether the app may prompt the user for permission to
  send Apple events to other apps."
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events
- **S12.** "To upload a macOS app to be notarized, you must enable the Hardened Runtime capability."
  https://developer.apple.com/documentation/security/hardened-runtime . For store apps, the helper-tool page
  under S7 says to add the Hardened Runtime capability, "which isn’t necessary for App Store apps but is best
  practice for new code."
  https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app
- **Login items.** "use `SMAppService` to register and control `LoginItems`, `LaunchAgents`, and `LaunchDaemons`
  as helper executables for your app." https://developer.apple.com/documentation/servicemanagement/smappservice
- **S13.** "Use Console to identify violations" and "The message names the process that violated the App
  Sandbox restrictions, the violating action". Apple's page "Discovering and diagnosing App Sandbox
  violations", read again on 14 December 2026:
  https://developer.apple.com/documentation/security/discovering-and-diagnosing-app-sandbox-violations

**Unverified, and settled only by the trial or by review**

- Whether an ad hoc sandboxed signature is enforced like a store one (T0 answers the first half).
- What `homeDirectoryForCurrentUser` returns inside the sandbox (T1).
- Whether a sandboxed child `osascript`'s Apple events count as the app's (T5).
- Whether a sandboxed ssh reaches the ssh agent's socket or the name-lookup socket (T3, T7).
- Whether an `inherit`-only helper runs when a terminal starts it (T6).
- Whether a terminal or shell that is not sandboxed may read or write a file inside a sandboxed app's
  container, and whether macOS asks (T5c, and the agent's seeding of the store copy's entry).
- Whether Terminal declares scripting access groups (counted on the day).
- How `MACMOSH_SUPPORT_DIR` would reach an app started from Finder or `open`.
- Whether ssh finds keys and known hosts from the password database's home (S8, `misc.c` not read).
- Whether a sandboxed ssh given `-F` with an empty settings file stops reading the real `~/.ssh` (no trial step).
- The `log` predicate field `processImagePath` (checked against `man log` before the sitting).
- Whether App Review accepts the Apple events and `~/.ssh` temporary exceptions today.
- Whether 2.4.5 (ii) to (iv) apply to files MacMosh places on another Mac, whether (viii) covers a mosh the
  person installed, and whether (v) covers `sudo` the person types on another Mac.
- The current wording of App Store Connect's entitlement-justification form.
