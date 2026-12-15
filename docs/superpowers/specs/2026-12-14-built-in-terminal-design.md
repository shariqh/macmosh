# Desk windows in a MacMosh window (#217): design

Written on 14 December 2026. Set aside on 15 December 2026: not a priority now. Nothing here is approved.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends
approach 2 and takes parts from the others. A pull request built from it says "Part of #217".

## Why

Issue #217 was filed on 30 November 2026 from the owner's own ask: "MacMosh could have its own terminal,
so that it manages everything itself (the windows and tabs of every desk) instead of opening tabs in
Terminal or iTerm." He also asked whether an open-source tool for this already exists.

Today MacMosh never draws a terminal. It drives iTerm2 or Terminal with AppleScript
(`Sources/MacMoshKit/Terminal/TabOpener.swift:40-54`), finds a tab again by its terminal device with a
three-step script (`TabOpener.swift:63-84`), and falls back to a command file when Automation is refused
(`TabOpener.swift:48-52`). Every part of that path depends on another app's scripting.

The issue suggests the built-in terminal is "one more choice beside Terminal and iTerm, not a replacement"
(#217, question 3). It is done when "this issue holds a written answer to 1 to 5, from a trial build that
shows a desk in a built-in terminal over `mosh`, and the owner has said yes or no to building it."

So this draft puts the trial first. The full build comes only after the owner's yes.

## What the person gets

In Settings, the Terminal menu gains one choice, MacMosh. Nothing else changes for anyone who does not pick
it.

```
Terminal   [ Pick for me ▾ ]
             Pick for me
             iTerm2
             Terminal
             MacMosh
```

With MacMosh chosen, a desk window opened from the M or the board appears in a MacMosh window. Clicking a
window line that is already open brings that window forward, with no Automation prompt.

```
┌ Den: @2 ──────────────────────────────────────────────┐
│ (the desk's tmux screen, over mosh, from Spare)       │
│                                                       │
│                                                       │
└───────────────────────────────────────────────────────┘
```

Pair, unlock, restart, the lid-closed switch, Homebrew, prepare, rename and remove still open in iTerm2 or
Terminal, as they do today. The person sees no new words in the normal case.

When something is wrong, the window shows the line `macmosh connect` already prints, such as a refused key,
then "Press any key to close." (`Sources/MacMoshKit/Run/Interaction.swift:25-29`). A key closes the window.
A window whose connection ends cleanly, such as a tmux detach, closes at once.

## Goals, non-goals and anti-goals

**Goals**

- A desk window can open in a window MacMosh owns, as one more Terminal choice.
- Going back to an open desk window needs no AppleScript.
- The `connect` line, the mosh line and the retry loop pinned to sitting 1 do not change.
- A trial build answers #217's five questions before anything larger is built.
- Work that needs no decision can land as mergeable pull requests now.

**Non-goals**

- A tab bar, splits, profiles, find, a font chooser, colour or key settings.
- Tabs mode or tmux control mode (`-CC`) in the built-in window.
- Scrollback in the view. mosh carries only the screen, and tmux holds the history.
- Password tabs in the built-in window.
- The Mac App Store (#213). The outside terminal is still driven, so the Apple Events entitlement stays.
- `macmosh open` from a terminal. It has no app window to put a tab in, so it keeps opening iTerm2 or
  Terminal.
- Reopening desk windows after the app restarts, unless the owner says yes (question 5).
- New words for "tab" in the menu and the board during the trial (see task 14).

**Anti-goals**

- Writing a terminal emulator in-house without the owner choosing it.
- Making the built-in window the default before a sitting has passed.
- Changing README or landing-page words without the owner's yes.
- Any setting a person must turn on to keep today's behaviour.

## Constraints

**Project rules (context file)**

- Rule 1: no third-party dependency without the owner's yes first. SwiftTerm would be the first package that
  is not Apple's, and its manifest names swift-png, which is not Apple's either (S13). Today the only outside
  package is swift-argument-parser, used by the `macmosh` target only (`Package.swift:12-25`).
- Rule 3: fewer words, standard controls, a message only when something is wrong.
- Rule 5: outside facts carry a source or the word "unverified".
- Rule 7: tests use temporary folders, never real data.
- Rule 8: one issue, one branch, one pull request. Groundwork that merges first needs its own sub-issue.

**Earlier decisions**

- The v1 non-goal: "A terminal of its own. MacMosh opens tabs in iTerm2 or Apple's Terminal."
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:76`). The main window design repeats it
  (`docs/superpowers/specs/2026-11-23-main-window-design.md:122`). Both need an amendment.
- The password rule: "Nothing in MacMosh ever types, stores or sees a password." (v1 design `:21`) and
  "Unlock, pair, restart, the lid-closed switch and Homebrew stay terminal tabs." (main window design
  `:149`). See "Passwords" below.
- The dependency table: "No third-party app or library a user must install … SwiftUI and AppKit only; the
  terminals are driven by AppleScript, as today." (`docs/superpowers/specs/2026-11-23-menu-submenus-design.md:81`).
- "a script that drives a terminal app is not merged until it has run against that app" (menu design
  `:541`). The `terminal-scripts.yml` job runs on changes to `Sources/MacMoshKit/Terminal/**` and
  `Connect/**` (`.github/workflows/terminal-scripts.yml:12-20`), on both runners with a 40-minute limit
  (`:31-37`). It is not a required check.
- "The mosh line and the retry loop are the ones run on real Macs in sitting 1 … change them only with the
  same test." (`Sources/MacMoshKit/Connect/ConnectPlanner.swift:19-20`).
- "The terminal device alone is never trusted" (menu design `:507`).
- Local Network: "a helper it starts (such as `ssh`) counts as the app … A command in a terminal tab is
  covered by the terminal, not by MacMosh" (v1 design `:509`). In the built-in window, mosh and ssh become
  MacMosh's own children.
- The owner's rule for looking back on a slow link: no separate tab or window; "worth building only if it
  happens in the same terminal tab, feels native and is the default" (`docs/build-log.md:392`). The census:
  "Every agent pane … is on the alternate screen with mouse reporting on" (`docs/build-log.md:414`). So the
  wheel in a full-screen program must work in the built-in window.
- PR #252 (a regular app with a Dock icon) is not merged. It changes `MacMoshApp.swift`, `App/Info.plist`,
  `Model/AppSettings.swift`, `Board/SettingsPage.swift`, `SettingsRunner.swift`, `SettingsPageView.swift`,
  `scripts/ci/drive-window.sh` and their tests. Its spec gives the Dock icon and
  Command-Tab (`2026-12-06-regular-app-design.md:71-73`, in the #252 branch). Today MacMosh is
  `LSUIElement` (`App/Info.plist:27-28`).
- Keys in an accessory app's window: two CI runs showed that a posted Command-V did not reach a field
  through the main menu while the app was an accessory app (runs 45541029198 and 45543907012, recorded at
  `Sources/MacMoshApp/Window/WindowKeysMonitor.swift:8-18`). So the app takes Command-C, V, W and the editing
  keys itself, in `WindowKeysMonitor`, and only for the window titled `WindowWords.title`, "MacMosh"
  (`WindowKeysMonitor.swift:80-88`, `Sources/MacMoshKit/Board/WindowPage.swift:7`). A terminal window
  gets none of them today. Part H says how it would.

**Passwords: what really changes**

Desk lines never ask for a login password. Every ssh carries `-o PasswordAuthentication=no` and
`-o KbdInteractiveAuthentication=no` (`Sources/MacMoshKit/SSH/SSHInvocation.swift:28`,
`ConnectPlanner.swift:22-23`). MacMosh's own key has no passphrase (`SSHInvocation.swift:30-31`).

But everything typed into a desk passes through the window that shows it. In the built-in window that is
MacMosh's process. A `sudo` password typed on the remote Mac, a passphrase prompt for a key the person
named, or any secret pasted into a pane would pass through MacMosh. MacMosh would not store or log it, but
it would see it. That breaks the v1 sentence as written. Question 2 asks the owner how to word the rule.

**Outside facts that bind** (each with its source below)

- macOS gives a program a terminal device with `openpty`, which can set the window size (S1; the BSD
  page in Apple's archived man page set, not macOS's own copy). `Process` gives plain handles and no
  terminal (S2).
- AppKit lists no terminal view in its two index pages (S3). That shows absence from two pages, not proof.
- xterm defines the alternate screen (S5), SGR mouse with the wheel as buttons 4 and 5 plus 64 (S5),
  bracketed paste (S5) and OSC 52 for selection data (S5). tmux uses OSC 52 for the clipboard when the
  terminal allows it (S6), and can use the terminal's alternate screen feature (S21). Width rules for
  ambiguous characters come from S7, and input methods need an `NSTextInputClient` (S8).
- "Mosh synchronizes only the visible state of the terminal" (S9).
- SwiftTerm's LICENSE at v1.99.6 is the MIT permission text with five copyright lines (S10); GitHub's API
  labels the repository MIT (S11). It is active with daily commits (S11), and mid-way to a 2.0 API (S12).
  Its manifest is tools 6.2; MacMosh's is 6.0 (S13). Whether a tools 6.0 package can depend on it is
  unverified.
- SwiftTerm's Mac view is `open class TerminalView: NSView` and implements `NSTextInputClient` (S14). Its
  `LocalProcessTerminalView` comment advises disabling the sandbox (S15).
- tmux control mode needs a full client of its own (S16), and a hang over mosh has been reported (S18).

## Approaches

**1. Build a terminal in-house.** No dependency, so rule 1 holds. In the Apple pages read for this draft (S1,
S3, S8), Apple supplies the pty calls and the text-input protocol and no terminal view; that Apple has
nothing else is unverified. The parser, the screen model, the alternate screen, the mouse, paste, OSC 52,
width rules, selection and drawing would all be MacMosh's. SwiftTerm's sources for this are 132 files and
about 3.5 MB, and its Mac view alone is 5,598 lines (S17). Making that feel native, as the scrolling rule
asks, is many times larger than everything else here. How long it would take is unverified.

**2. SwiftTerm's view, a desk-only choice (recommended).** One pinned MIT package, in its own target that
only the app links. MacMosh starts `macmosh connect` itself in a pty it opens with `openpty`, and feeds the
bytes to SwiftTerm's ready Mac view. The cost is the first non-Apple dependency and its 2.0 churn. The gain
is a real built-in window at the smallest size.

**3. Keep driving iTerm2 and Terminal, and close #217.** No new code and no dependency. The Automation
prompt, the select scripts and their CI job stay, and the owner's ask is not met.

**The other projects in #217's table** (S20). Ghostty's libghostty is MIT but C and Zig, so MacMosh would
build that code and still draw in-house; its current state is unverified. xterm.js (MIT) runs in a web
view, so it is not native, and it is a third-party library too. Alacritty (Apache-2.0) would need a bridge
from Rust. iTerm2 and kitty are GPL, so their code cannot go into an MIT app. Every one of them faces rule 1
just as SwiftTerm does, and each is more work than a Swift package with a ready AppKit view.

Two shapes of approach 2 were weighed:

- One added a Reconnect bar, a [Use Terminal] button, zoom keys and reopening on relaunch. Those add
  words and moving parts before the trial. This draft leaves them out, and asks about reopening only
  (question 5).
- The other drew its own grid in its own view behind a "screen engine" protocol. That is in-house drawing
  and input-method work even with SwiftTerm chosen. This draft uses SwiftTerm's own view.

This draft recommends approach 2, as a trial first.

## The design

### Parts

**A. `TabRecord.Terminal.macmosh`** (`Sources/MacMoshKit/Tabs/TabRecord.swift:8-24`). A fourth case, read
when `TERM_PROGRAM` is `MacMosh`. The decoder already reads an unknown value as `unknown` (`:20-23`).
Adding the case breaks the exhaustive switch in `TabOpener.select` (`TabOpener.swift:66-70`): for
`.macmosh` it returns `.gone` at once and runs no script, since an outside terminal never holds such a tab.

What 1.1.2 does with a `macmosh` record: it reads it as `unknown`, and for `unknown` its select runs the
script against the terminal it would pick (`TabOpener.swift:69`, `:71-72`), which could start iTerm2 or
Terminal or raise an Automation prompt. It gets that far only when the record's process is still live,
because `.focus` checks the pid and start time first and drops a dead record (`MenuActionRunner.swift:192-197`).
A built-in child never outlives the app that started it (part C, "Ending"), so once a newer app has quit,
1.1.2 finds every `macmosh` record dead and opens a new tab. A test in task 3 runs 1.1.2's focus path
against a `macmosh` record whose process has ended.

**B. `TabRoute`** (new, `Sources/MacMoshKit/Terminal/TabRoute.swift`). A pure rule. With the built-in
choice on, a tab goes to the built-in window when its arguments start with `connect` or with `desk new`.
The second one matters: "New desk…" is `.tab(["desk", "new", id])` (`Board/ButtonRules.swift:69`), and it
attaches inside the same tab (`Sources/macmosh/DeskCommand.swift:105`). Every other `.tab` goes to
`TabOpener`, which keeps today's pick: the saved iTerm2 or Terminal, else iTerm2 when installed, else
Terminal (`TabOpener.swift:35-38`).

A select is routed by the record, not by the setting: a `.macmosh` record goes to the built-in table even
after the person has switched back to iTerm2, and an `.iterm2` or `.terminal` record goes to `TabOpener`
even with MacMosh chosen.

**C. `PtyProcess`** (new, `Sources/MacMoshKit/Terminal/PtyProcess.swift`). It calls `openpty` with the
starting size and starts the bundled `Contents/Helpers/macmosh` with the `TabCommand` arguments as an
array, with no shell, the slave as its descriptors 0, 1 and 2. It reads the pty off the main thread, passes
resizes on, and reports the exit status. Because the child gets a real terminal device, `connect` writes its
own record from `ttyname` as today (`Sources/MacMoshKit/Tabs/TabTarget.swift:103-108`). Whether an `openpty`
device on macOS is always named `/dev/ttys` and digits, as `isTerminalDevice` needs (`TabRecord.swift:63-68`),
is unverified. A test proves it on the runners.

*The controlling terminal.* The child must be a session leader with the pty as its controlling terminal.
That is what delivers SIGWINCH on a resize, Ctrl-C from the line discipline before raw mode, and a hangup
when the master closes. The one spawn helper in the code, `Spawn.spawn`
(`Sources/MacMoshKit/Run/ProcessRunner.swift:246-289`), can set a process group (`:274-277`) but has no
new-session step and no controlling-terminal step. The design does not use `fork` or `forkpty` from Swift;
whether that is safe here is unverified. Two mechanisms, each unverified until the test below runs on both
runners:

1. `Spawn.spawn` gains a `newSession` choice that sets a new-session flag on `posix_spawn` and opens the
   slave by its name as descriptor 0 in a file action, so the session leader's first terminal open makes it
   the controlling terminal. Whether macOS's `posix_spawn` has such a flag, whether it runs before the file
   actions, and whether that open assigns a controlling terminal are all unverified.
2. A first step inside the bundled `macmosh`: when it is a session leader with no controlling terminal and
   its stdin is a terminal device, it makes stdin its controlling terminal (`setsid`, then the `TIOCSCTTY`
   request) before `connect` runs. In iTerm2 and Terminal it already has one, so the step does nothing
   there. Unverified on macOS until the test runs.

The groundwork tries 1 first, because it works for any child and keeps `macmosh` unchanged; 2 is the
fallback.

*The child's environment.* The child starts from the app's own environment, which an app opened by macOS
may lack a locale in (`host/macmosh-host:22-24` records that "an app opened by macOS had none of LANG,
LC_ALL and LC_CTYPE"). The mosh plan adds `LANG` when needed (`ConnectPlanner.swift:79`), but the plain ssh
plan adds nothing (`environment: [:]`, `ConnectPlanner.swift:91`), and the two tmux attach lines run without
`-u` on purpose (`host/macmosh-host:1777-1779`, `:1794-1796`). So `PtyProcess` sets, on top of the app's
environment:

| Variable | Value | Why |
|---|---|---|
| `TERM` | `xterm-256color` | Replaces the app's own, if any. |
| `TERM_PROGRAM` | `MacMosh` | Part A reads it. |
| The one `ConnectPlanner.localeVariableToSet` names | `en_US.UTF-8` | Only when `LC_ALL`, `LC_CTYPE` and `LANG` decide on no UTF-8 locale, by the same rule (`ConnectPlanner.swift:113-117`). |
| `COLORTERM` | not set in the trial | Set to `truecolor` in the full build only if the harness's truecolour check passes. What programs do with it is unverified. |
| `TMUX`, `TERM_SESSION_ID`, `ITERM_*` | removed | The app may have been started from a terminal. |

`PATH` and `SSH_AUTH_SOCK` are passed on as the app has them; `connect` already adds mosh's folder to `PATH`
(`ConnectPlanner.swift:78`). Whether a key agent's socket reaches an app opened by macOS is unverified, and
the sitting checks the passphrase case. Without the locale row, a remote Mac set to Plain ssh is expected to
show a non-ASCII window name as "_" in the built-in window (unverified for an attached client; the host
script's note at `:22-24` measured it for printed output).

*Ending.* When a window closes, and from `applicationWillTerminate` (`Sources/MacMoshApp/MacMoshApp.swift:238-240`)
for every open window, `PtyProcess` sends SIGHUP to the child's process group, then closes the master. `connect`
runs mosh or ssh in its own group (`ProcessRunner.swift:94-95`, `ownProcessGroup: false`), so the signal
reaches both. On a crash no signal is sent; the master closes when the app's process ends, and the hangup
that follows is unverified. What mosh-client does on SIGHUP, and whether it then tells mosh-server to end,
is unverified. If it does not, its mosh-server stays for a week (`MOSH_SERVER_NETWORK_TMOUT=604800`,
`ConnectPlanner.swift:25-26`, `:71`), with its attached tmux client and its view, since a view goes only
when its client detaches (`host/macmosh-host:1782-1789`). The menu would then count it as another tab.
Closing an iTerm2 tab today may leave the same gap (unverified). A host test (below) measures it; if the
server stays, the fix is a finding for the owner before the full build.

**D. `BuiltInTabTable`** (new, Kit). It maps a terminal device to a window, through a small `TabSurface`
protocol so tests can pass fakes. It adds a row on open, removes it and closes the window when the child
exits, and answers a select with `.selected` or `.gone`. The `.focus` checks stay as today: live pid and
start time, then the device shape (`Menu/MenuActionRunner.swift:192-213`). On `.gone`, `.focus` opens the
window again, as it does today.

A window closes when its child exits: at once on code 0 (a tmux detach), and on any other code after
`connect`'s "Press any key to close." and a key (`Interaction.swift:25-29`). `desk new` and the tab
commands that end with `finishTab` wait for a key on success too (`Interaction.swift:34-38`), so those close
after the key. The window never keeps a dead screen, so the app's own words stay true.

**E. The desk-terminal value** (Kit). Where a desk opens is now one of three: built-in, iTerm2 or Terminal.
Every place that asks that question takes this value instead of `TerminalApp`:

- `TabsOnThisMac.terminal` (`Menu/DeskWindows.swift:6-16`), filled by `MenuRefresher` (`:354-356`).
- `WindowLinesGate.passes` (`DeskWindows.swift:45-49`). Today it asks `used(inITerm2: terminal == .iterm2)`
  (`:47`); it would ask `used(inITerm2: deskTerminal == .iterm2)`. So a remote Mac set to Tabs, with the
  built-in choice on, shows its window lines, because the built-in window really uses mosh
  (`Connect/ConnectRunner.swift:97-100`, `:170-172`).
- `DailyMacFacts.terminal` and `DailyMacChecks.terminal` (`Setup/DailyMacChecks.swift:7-9`, `:45-49`),
  which say "Desks open in iTerm2" or "Terminal". `Checklist.look` fills the facts from `chosenTerminal` and
  the stored setting (`Setup/Checklist.swift:172-182`). It also reads `desksInMacMosh` and passes a new
  `deskTerminal` field into `DailyMacFacts`; `terminal` stays, describing the outside terminal.
- `SettingsRules.terminalValue` (`Board/SettingsPage.swift:206-212`), which drives the menu's ticked value
  through `ThisMacSettings.chosen` (`:338`): it returns `macmosh` when the key is on.
- `SettingsRules.planTerminal` (`SettingsPage.swift:266-270`), which compares `trial == stored`: with both
  keys in `AppSettings`, choosing iTerm2 while MacMosh is on is a change.
- `tabsOpenIn` (`SettingsPage.swift:312`) and `connectionNote` (`:385`), where the Tabs sentence is chosen.
  The `tabsInTerminal` sentence (`:83`: "This Mac opens tabs in Terminal, so Mosh is used instead.") needs a
  variant for the built-in choice. The `pickForMe` sentence (`:101-103`) still describes the outside
  terminal and stays as it is. Both sentences come from approved designs
  (`docs/superpowers/specs/2026-11-25-look-design.md:271`, `docs/superpowers/specs/2026-11-23-main-window-design.md:40`).
- `SettingsRunner.saveTerminal` (`Board/SettingsRunner.swift:69-85`) needs no change of its own: it goes
  through `planTerminal` and `applyTerminal`.
- `WorkhorseSetting.terminalChoices`, `applyTerminal` and `describeTerminal`
  (`Setup/WorkhorseSetting.swift:81-100`), as in part F.

`Checklist.chosenTerminal` (`Setup/Checklist.swift:168`) and `LocalMac.iTermPath` (`Checklist.swift:93`)
still describe the outside terminal, which password tabs still use, so they do not change. With MacMosh
chosen, the menu does not show which outside terminal password tabs use; question 4 asks whether it must.

**F. The setting** (`Model/AppSettings.swift`). A third `TerminalApp` case would break 1.1.2. `TerminalApp`
uses the synthesized decoder (`AppSettings.swift:3`), so an older build is expected to fail to read the file
(unverified; the frozen-shape test in "How it is tested" confirms it), fall back to defaults in the app
(`Sources/MacMoshApp/MacMoshApp.swift:257`), and refuse every later save: `saveSettings` first loads the file
"to refuse to overwrite a damaged file" (`Model/WorkhorseStore.swift:100`).

So the design adds one optional key, `desksInMacMosh: Bool?`, and leaves `terminal` meaning "the outside
terminal", which the password tabs still need. An older version is expected to skip the unknown key and
read `terminal` as before (unverified; the same test confirms it). The four choices map onto the two keys:

| Choice | `terminal` stored | `desksInMacMosh` stored | Ticked item | `macmosh settings terminal` prints |
|---|---|---|---|---|
| Pick for me | nil | removed | Pick for me | `terminal: auto` |
| iTerm2 | `iterm2` | removed | iTerm2 | `terminal: iterm2` |
| Terminal | `appleTerminal` | removed | Terminal | `terminal: terminal` |
| MacMosh | unchanged | `true` | MacMosh | `terminal: macmosh` |

"Removed" means the key is left out, so the file reads as 1.1.2 wrote it. `macmosh settings terminal`
(`Sources/macmosh/SettingsCommand.swift:14-25`, through `WorkhorseSetting.applyTerminal`,
`Setup/WorkhorseSetting.swift:84-93`) gains `macmosh` as a value, and `auto` clears both keys.

So that a later case cannot cause this again, `AppSettings` gets a hand-written `init(from:)` that decodes
the `terminal` key with `try?`, so an unknown value reads as nil, and decodes the other keys as the
synthesized one does. `TerminalApp` itself stays as it is: it has no `unknown` case to fall back to, unlike
`TabRecord.Terminal` (`TabRecord.swift:9`, `:22`). The cost: an unknown future value is replaced by nil on
the next save, without a word, where today the save is refused. A test shows it.

A downgrade has a cost too: 1.1.2 re-saving its settings is expected to drop `desksInMacMosh` (unverified;
a test with the frozen 1.1.2 shape shows it), so a downgrade and upgrade turns the choice off.

**G. `MacMoshTerminal`** (new target, linked only by `MacMoshApp`). It holds the pinned SwiftTerm and the
one file that calls it. It hosts SwiftTerm's plain `TerminalView`, not `LocalProcessTerminalView`, and feeds
it the bytes `PtyProcess` reads. Typed bytes come back through the view's delegate `send`
(SwiftTerm `MacTerminalView.swift:1644-1648`). The call that feeds bytes into the view is in a SwiftTerm
file not read for this draft (unverified). Using MacMosh's own pty means the device and pid the record
needs are known, and SwiftTerm's sandbox advice (S15) does not apply. `MacMoshKit` and the `macmosh`
command stay free of the dependency.

*What the pin brings in.* SwiftTerm's manifest declares swift-argument-parser `from: "1.0.0"`,
swift-docc-plugin (Apple's) and swift-png (github.com/tayloraswift/swift-png, not Apple's) (S13). MacMosh
asks for swift-argument-parser `from: "1.8.2"` (`Package.swift:13`), so both must resolve to one version.
`Package.resolved` gains pins for SwiftTerm and whatever SwiftPM fetches. Whether swift-png is fetched for a
macOS app is unverified; if it appears in `Package.resolved`, the work stops and asks the owner (question 1
names it).

*The licence notice.* SwiftTerm's LICENSE lists five copyright holders and says "The above copyright notice
and this permission notice shall be included in all copies or substantial portions of the Software." (S10).
`build-app.sh` copies only the two executables, `Info.plist`, `Assets.car` and the icon
(`scripts/build-app.sh:119-131`, `:189-192`). So it gains a step that copies SwiftTerm's LICENSE into
`Contents/Resources/`, where the zip and the disk image carry it inside the app, and `AppBundleTests` checks
it is there. Where else the notice shows is question 1. If SwiftTerm builds a SwiftPM resource bundle
(unverified), the script copies that too and the same test checks it.

*Escape sequences from a remote Mac.* The remote Mac is not trusted with the Mac you sit at. The view:

| Sequence | Built-in window | Why |
|---|---|---|
| OSC 52 write (set the clipboard) | allowed | The host script's copy needs it (`host/macmosh-host:84-91`). |
| OSC 52 read (query the clipboard) | refused | It would send the Mac's clipboard to the remote Mac. |
| Hyperlinks (OSC 8) | off | Not needed for the trial. |
| Image and file sequences | off | Not needed for the trial. |
| Reports that answer with text, such as a title report | refused | The answer lands in the input. |
| A paste that contains the bracketed-paste end sequence `ESC [ 2 0 1 ~` | that sequence is removed before the paste is sent | Otherwise the pasted text could end the paste early (S5 defines the markers). |

Whether SwiftTerm has an option for each row is unverified; a row without one is a reason to stop the trial
and report. The harness has a case for each row.

**H. The app** (`Sources/MacMoshApp/`). `TerminalWindow` is one NSWindow per desk window, using the system
monospaced font. `BuiltInTabs: TabOpening` uses `PtyProcess`, the table and the window. `AppTabs`
(`MacMoshApp.swift:247-261`) asks `TabRoute` first, then calls `BuiltInTabs` or `TabOpener`. Whether macOS
groups such windows as tabs by a shared tabbing identifier is unverified; the trial looks.

*Defaults* (the trial's choices, for the owner to see in the sitting):

| What | Default |
|---|---|
| Starting size | 80 columns by 24 rows, the size `openpty` is given |
| Font | the system monospaced font at the system's standard size |
| Colours | follow the system's light or dark appearance (SwiftTerm's support for this is unverified) |
| Cursor | SwiftTerm's own default (unverified which) |
| Where a new window appears | cascaded from the last terminal window |
| A select while the app is in the background | the app comes forward and the window is raised |

*Input and output.* Bytes typed or pasted are written to the master on a serial queue off the main thread.
Output is read off the main thread into a bounded buffer (1 MiB in the trial); when it is full, reading
pauses until the view has drawn, so a flood slows the child instead of growing memory.

*The title.* The window opens with the tab title `MenuActionRunner.tabTitle` gives. It follows a title the
remote sends (the host script sets one, `host/macmosh-host:1512-1543`, issue #162) through the view's title
callback (unverified in SwiftTerm), with control characters dropped as `TabTitle.escape` drops them
(`Sources/MacMoshKit/Connect/TabTitle.swift:6-9`). Because a desk or a window can be named "MacMosh",
`WindowKeysMonitor` finds the board by an identifier set on the board window, not by its title. The CI
window tools find the board by the title "MacMosh" (`scripts/ci/windowtool.swift:104`, `:138`); they run on
fake remote Macs with no desk of that name, so they keep working, and the picture job (task 13) uses a
desk named something else.

*Keys.* A terminal window gets Command-C, V and W from `WindowKeysMonitor`, extended with a second rule for
windows carrying the terminal identifier: C copies the view's selection, V pastes through the view (with the
paste rule in part G), W closes the window (part C, "Ending"). The main menu is not relied on, for the
reason the two CI runs show. Whether SwiftTerm's view also handles these keys itself is unverified. The
trial runs on top of #252's branch while #252 is not merged, so the sitting measures keys in the mode the
full build ships in. If #252 changes before it merges, the key results are checked again after it merges.

**I. Design amendments.** The v1 non-goal (`:76`), the main window non-goal (`:122`), the v1 password
sentence (`:21`) as the owner words it, and the menu design's dependency row (`:81`).

### Data

- `settings.json`: one new optional key, `desksInMacMosh`. Absent means off.
- `tabs/<label>.json`: `terminal` may now be `macmosh`. Nothing else changes.
- No new file, no new folder, nothing on the remote Mac.

### What happens on failure

- The child exits: the window closes as part D says, the table drops the row, and `connect` has already
  removed its record (`ConnectRunner.swift:129-130`).
- The pty cannot open, or the child cannot start: `BuiltInTabs` throws `LaunchError.failed(reason)`, with the
  reason the error text of the call that failed (`openpty` or the spawn). `MenuActionRunner` then shows
  "The tab didn't open. <reason>" (`MenuActionRunner.swift:137-145`; any other error shows a bare "The tab
  didn't open."). No silent fallback to another terminal. That sentence goes to the owner with the other
  words in task 14.
- A remote Mac set to Tabs: `connect` prints "Tabs mode needs iTerm2, and this isn't iTerm2. Opening over
  mosh instead." (`ConnectRunner.swift:99`) in every built-in window. `connect` is not changed, so this line
  stays. The Settings variant in part E says it once in advance.
- The app quits or runs "Install and Restart" (`Sources/MacMoshKit/Update/UpdateInstaller.swift:4`): every
  built-in window closes and every child gets the hangup in part C. On a crash the hangup is unverified. The
  desks keep running in tmux on the remote Mac. `TabRecordSweep` clears the records
  (`Sources/MacMoshKit/Tabs/TabRecordSweep.swift:36-53`). The person reopens desks from the M, unless the
  owner says yes to question 5. This is a real cost of an in-app update that iTerm2 and Terminal do not have.
- A flood of output: the bounded buffer in part H.

### Older versions on the other machine

- An older host script on the remote Mac: no change. `connect` and the attach line are the same.
- 1.1.2 on the Mac you sit at, reading files a newer version wrote: it is expected to skip
  `desksInMacMosh` and read `terminal` (unverified until the frozen-shape test runs). It reads a `macmosh`
  record as `unknown`; since the record's process has ended with the newer app (part A), it drops the
  record and opens a new tab without running a select script.
- A newer version reading 1.1.2's files: the key is absent, so the choice is off.

## How it is tested

**MacMoshKitTests (any runner, no screen)**

- `TabRoute`: a table that names every `.tab` and `.tabs` producer, each checked for where it routes:
  `ButtonRules.swift:30-166`, `WorkhorseChecks.swift:107-233`, `DeskWindows.of` (including "Open … in N
  tabs" and "Open … not in a tab", `Menu/DeskWindows.swift:140-145`), `newDesk` (`ButtonRules.swift:69`),
  the window's `connect` actions after its forms (`Board/WindowActionRunner.swift:181`, `:222`, `:363`), and
  the board's `.tabs` (`Board/WindowRun.swift:28`). Only `connect` and `desk new` go built-in.
- `TabSelectTests`: `TabOpener.select` returns `.gone` for `.macmosh` and runs no script; `AppTabs`'s route
  sends a `.macmosh` select to the built-in table with iTerm2 chosen, and an `.iterm2` select to
  `TabOpener` with MacMosh chosen.
- `TabRecord.Terminal`: `TERM_PROGRAM=MacMosh` reads as `.macmosh`; an unknown stored value reads as
  `unknown`.
- Settings: a frozen copy of the 1.1.2 `AppSettings` shape decodes a file with `desksInMacMosh`, and its
  re-save drops the key; the new shape decodes a 1.1.2 file; `AppSettings` reads an unknown `terminal`
  value as nil and the next save writes nil; and a test shows what the synthesized decoder does today with
  an unknown value. Every row of the mapping table in part F, through the Settings menu and through
  `macmosh settings terminal`.
- The desk-terminal value: `WindowLinesGate` with a Tabs-mode remote Mac and the built-in choice shows the
  window lines; the daily check's third case in `ChecklistTests`; the Settings words in `SettingsPageTests`.
- `BuiltInTabTable` with a fake surface: open, select, gone, and on exit: code 0 closes the window at once,
  a non-zero code closes it after the key, and the row goes either way.
- `PtyProcess` with real processes in a temporary folder: the child traps WINCH and prints its size, and
  prints the new size after a resize (so the signal, not only the size, is proven); `ps -o tty=` on the
  child's pid shows the pty as its controlling terminal; the device passes `TabRecord.isTerminalDevice`;
  the exit status is passed on; closing the window sends the hangup and the child's group ends; the
  environment has the locale, `TERM` and `TERM_PROGRAM` rows of part C when started from an environment
  without a locale.
- `MenuActionRunnerTests`: `BuiltInTabs` throwing `LaunchError.failed(reason)` shows "The tab didn't open.
  <reason>".
- Existing suites get the new cases: `SettingsPageTests`, `SettingsRunnerTests`, `DeskWindowsTests`,
  `MenuActionRunnerTests`, `TerminalTests`, `TabSelectTests`, `ChecklistTests`. Focused runs always include
  `AppBundleTests` and, from the slow target, `ReleaseScriptRulesTests`
  (`Tests/MacMoshHostTests/ReleaseScriptRulesTests.swift:41`). `AppBundleTests` keeps requiring the Apple
  Events entries (`:84`, `:91`), because the outside terminal is still driven, and gains the licence-notice
  check of part G.

**MacMoshHostTests (real tmux, no SwiftTerm)**

- Plain ssh with no locale: a Plain ssh desk with a non-ASCII window name, opened through `PtyProcess` from
  an environment without a locale, shows the name intact, modelled on
  `Tests/MacMoshHostTests/NoUTF8LocaleTests.swift`.
- Ending: after a built-in window closes, its mosh-server exits and its view session is gone from the desk
  server within 30 seconds. If this fails, it is the finding part C names.

**MacMoshTerminalTests (a third test target, after the owner's yes on SwiftTerm)**

A conformance harness. `MacMoshHostTests` depends only on `MacMoshKit` (`Package.swift:26`), so the harness
lives in its own target that links `MacMoshTerminal` and SwiftTerm. `scripts/check.sh` runs only the two
existing targets (`check.sh:32-35`), so the required checks do not run it; `terminal-scripts.yml` runs it
with `scripts/test-target.sh MacMoshTerminalTests`. Once the full build links SwiftTerm into the app, the
required checks build it anyway through `swift build` (`check.sh:30`).

On a throwaway socket, as `scripts/ci/try-title.sh` does, it attaches through `PtyProcess`, feeds the bytes
to SwiftTerm's headless terminal (its API not read, unverified), and compares its screen with
`tmux capture-pane -p`, whose output "goes to stdout" (S21). It covers text, the alternate screen in and
out, a resize checked with the `client_width` format, "Width of client" (S21), wide characters, truecolour
cells, bracketed paste seen by `cat -v`, and one case for each row of the escape table in part G. For the
wheel, it checks that the bytes the view sends for a wheel event match the SGR encoding in the xterm
document (S5). tmux's mouse option "captures the mouse and allows mouse events to be bound as key bindings"
(S21); whether a wheel event then enters copy mode depends on the key bindings (unverified), so that is not
used as a check.

**terminal-scripts.yml (GitHub's runners)**

Its path filter (`terminal-scripts.yml:12-20`) gains `Sources/MacMoshTerminal/**`,
`Tests/MacMoshTerminalTests/**` and `Package.resolved`. A new step runs the harness over mosh: mosh-server
on 127.0.0.1 and mosh-client inside `PtyProcess`, modelled on try-title.sh (b)
(`scripts/ci/try-title.sh:411-429`). Whether that job passes today is unverified. The groundwork files sit
under `Sources/MacMoshKit/Terminal/`, so every groundwork pull request runs this job on both runners, up to
40 minutes each.

**Picture job**

`scripts/ci/drive-window.sh` takes a picture of a built-in window attached to a fake remote Mac on
127.0.0.1, as try-title.sh does, so the app runs its real bundled `macmosh` (`MacMoshApp.swift:89-90`) and
needs no new seam. `drive-window.sh` is one of #252's files, so task 13 waits for #252.

**Only a person at a Mac** (the sitting, run by an agent over ssh; the owner looks and types)

- Typing over a slow link, and whether it feels like iTerm2 today.
- The scroll wheel in Claude Code panes on the alternate screen.
- Copy and paste, input methods, Cmd keys, resizing.
- The Local Network prompt, if any, for mosh-client as MacMosh's child (v1 design `:509`; for mosh's UDP,
  unverified).
- Whether a passphrase prompt for a key the person named appears in the built-in window.
- Whether macOS groups the windows as tabs.

`MacMoshApp` has no test target (`Package.swift:24-26`), so the window code is proven only by the picture
job and the sitting.

## The work

Tasks in build order. Sizes are S, M and L.

**Groundwork: can be built and merged before the owner decides anything.** It adds no dependency and
nothing a person sees. Under rule 8 the groundwork gets its own sub-issue of #217 and one pull
request, and it runs `terminal-scripts.yml`.

1. `TabRecord.Terminal.macmosh`, the `.gone` case in `TabOpener.select`, and their tests. S
2. `TabRoute`, the select routing and the producer table. S
3. `PtyProcess` with the controlling-terminal step, the environment table and the hangup, its real-process
   tests, the two host tests, and the 1.1.2 focus test with a dead `macmosh` record. M
4. `BuiltInTabTable`, `TabSurface` and the fake, with the close-on-exit rule. M

**Trial: needs the owner's yes on SwiftTerm for a trial (question 1).**

5. A trial branch on top of #252's branch, never merged: `MacMoshTerminal` with SwiftTerm pinned to one
   exact version, a bare window, the key rule, `AppTabs` routing. Check the tools 6.2 manifest against both
   CI runners. Check that `Package.resolved` lists only SwiftTerm and Apple packages; if swift-png appears,
   stop and ask. Check SwiftTerm's options against the escape table. M
6. Install the trial the way a user would get it, not by a hand copy. No test channel exists: the feed
   offers only a release that is not a draft or a prerelease, with a `vX.Y.Z` tag, higher than the running
   version (`Sources/MacMoshKit/Update/ReleaseFeed.swift:6-7`, `:73-78`). So the trial is a pre-release
   download, which needs the owner's yes (question 3). The trial carries version 0.1.0, below every
   release, so the in-app update then offers the current release (1.1.2 or later) as the way back. S
7. The sitting on two Macs. The answers to #217's questions 1 to 5 go on the issue. M

**Full build: after the owner's yes to build it, and after #252 merges. One branch, one PR, "Part of #217".**

8. Design note: the amendments in part I, with the owner's password wording. S
9. The setting key, the `AppSettings` decoder, the desk-terminal value and every consumer in part E, the
   command line, with the frozen-shape test and the mapping-table tests. M
10. `MacMoshTerminal` with the exact pin, linked into the app only; the `Package.resolved` change; the
    licence-notice step in `build-app.sh` and its `AppBundleTests` check, and the same for any resource
    bundle. S, or M if a tools bump is needed
11. `TerminalWindow` and `BuiltInTabs`, routed through `AppTabs`, with the defaults, the title rule, the
    board identifier in `WindowKeysMonitor` and the escape table. M
12. The `MacMoshTerminalTests` harness, and the path filter and mosh step in `terminal-scripts.yml`. M
13. The picture job, after #252. M
14. The words, with the owner: the Settings choice, the Settings and daily-check sentences, "The tab didn't
    open. <reason>" for a built-in window, and whether "tab" stays in "That tab has closed, so MacMosh
    opened a new one." (`MenuActionRunner.swift:33`) and in "Open … not in a tab" and "in N tabs"
    (`DeskWindows.swift:140-145`). The trial keeps "tab". Closing a connected window does not ask first
    (rule 3); the owner can change that here. S
15. Reopening desk windows after a restart, only if question 5 says yes. M
16. README (lines 19, 43-47, 55, 94, 101) and `marketing/index.html:415`, only after the owner's yes. S

## Questions for the owner

1. May MacMosh use SwiftTerm (MIT, pinned)? A yes covers what its pin brings in: swift-argument-parser and
   swift-docc-plugin (Apple's) and swift-png (not Apple's, from github.com/tayloraswift/swift-png, if
   SwiftPM fetches it for a Mac app), and SwiftTerm's licence notice in the app. (a) Yes for a trial branch
   only, with the notice in `Contents/Resources`, and decide on merging after the sitting (recommended);
   (b) yes, pinned, to merge, with the notice in `Contents/Resources` and the About panel; (c) no, build a
   terminal in-house; (d) no, close #217.
2. Desk keystrokes, a remote `sudo` included, would pass through MacMosh: how should the rule read?
   (a) Reword it: MacMosh never types or stores a password, and password tabs stay outside (recommended);
   (b) keep the rule as it is and drop the built-in window; (c) move every tab, password tabs too, inside.
3. May a pre-release of the trial branch be published so it installs the way a user's would? The feed
   never offers a pre-release, and `macos-release.yml` runs on tags matching `v*.*.*`
   (`.github/workflows/macos-release.yml:7-10`). (a) Yes, as a GitHub pre-release from a manual run of the
   release workflow, version 0.1.0 (recommended); (b) yes, from a tag push; (c) no, the sitting uses a build
   the agent makes on each Mac.
4. Where does the choice show, and what of password tabs? (a) A fourth Terminal choice, never the default;
   with MacMosh chosen the menu does not show which outside terminal password tabs use (recommended);
   (b) the same, plus a second menu for password tabs; (c) the default for new installs once the sitting
   passes.
5. After a quit or "Install and Restart", built-in windows end. Its feasibility step already refuses while a
   window action runs (`UpdateInstaller.swift:7-8`). (a) No warning, and reopen desks from the M
   (recommended); (b) a warning only when built-in windows are open; (c) reopen them automatically after
   the restart.

## Sources

Every source below was read on 14 December 2026 unless it says otherwise.

- **S1** openpty(3), the BSD page in Apple's archived iOS man page set (its meta tag names iOS; its footer
  reads "Mac OS X manual page"). macOS's own copy was not read. "The openpty() function finds an available
  pseudo-tty and returns file descriptors for the master and slave … If winp is non-null, the window size
  of the slave will be set to the values in winp."
  https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/openpty.3.html
- **S2** Apple, Process: "An object that represents a subprocess of the current process." The page does not
  mention a terminal device. https://developer.apple.com/documentation/foundation/process
- **S3** Apple, AppKit and Views and Controls: the word "terminal" appears 0 times in either index page.
  https://developer.apple.com/documentation/appkit and
  https://developer.apple.com/documentation/appkit/views-and-controls
- **S4** tmux FAQ: "most display problems are due to incorrect TERM! … Inside tmux TERM must be "screen",
  "tmux" or similar … Outside, it should match your terminal." https://github.com/tmux/tmux/wiki/FAQ
- **S5** xterm control sequences (patch #413): "Ps = 1 0 4 9 ⇒ Save cursor as in DECSC, xterm. After saving
  the cursor, switch to the Alternate Screen Buffer, clearing it first."; "Ps = 1 0 0 6 ⇒ Enable SGR Mouse
  Mode"; "Wheel mice may return buttons 4 and 5 … 64 is added to the event code."; "When bracketed paste
  mode is set, the program will receive: ESC [ 2 0 0 ~ , followed by the pasted text, followed by
  ESC [ 2 0 1 ~ ."; "Ps = 5 2 ⇒ Manipulate Selection Data."
  https://invisible-island.net/xterm/ctlseqs/ctlseqs.html
- **S6** tmux Clipboard wiki: `set-clipboard` must be `on` or `external`, the `Ms` capability must be
  present, and "The feature must be enabled in the terminal itself." https://github.com/tmux/tmux/wiki/Clipboard
- **S7** Unicode UAX #11 (Unicode 18.0.0, revision 46): "Ambiguous characters require additional
  information not contained in the character code to further resolve their width."
  https://www.unicode.org/reports/tr11/
- **S8** Apple, NSTextInputClient: "A set of methods that text views need to implement to interact properly
  with the text input management system." https://developer.apple.com/documentation/appkit/nstextinputclient
- **S9** mosh.org: "Mosh synchronizes only the visible state of the terminal … the workaround is to use
  screen or tmux on the remote side." Mosh 1.2.5 added "support for mouse modes"; 1.4.0 "adds true-color
  support". https://mosh.org/
- **S10** SwiftTerm LICENSE at v1.99.6: the MIT permission text, with five copyright lines (Miguel de Icaza,
  the xterm.js authors, SourceLair, Christopher Jeffrey, Ryan L McIntyre), and "The above copyright notice
  and this permission notice shall be included in all copies or substantial portions of the Software."
  GitHub's API labels the repository MIT (S11).
  https://github.com/migueldeicaza/SwiftTerm/blob/v1.99.6/LICENSE
- **S11** GitHub API for SwiftTerm: not archived, last push 2026-12-14, release v1.99.6 on 2026-12-08,
  commits daily from 12-10 to 12-14, `license.spdx_id` "MIT" (this record describes the default branch,
  not the v1.99.6 tag). https://api.github.com/repos/migueldeicaza/SwiftTerm
- **S12** SwiftTerm README at v1.99.6: "This README and the API documentation describe the new SwiftTerm 2.0
  API. To use the SwiftTerm 1.x API, use the v1.x branch".
  https://github.com/migueldeicaza/SwiftTerm/blob/v1.99.6/README.md
- **S13** SwiftTerm `Package.swift` at v1.99.6: `swift-tools-version:6.2`; it declares
  swift-argument-parser `from: "1.0.0"`, swift-docc-plugin `from: "1.4.3"` and swift-png
  (`https://github.com/tayloraswift/swift-png`, `from: "4.5.0"`), the last linked only on Linux, Windows,
  WASI and Android. Whether SwiftPM fetches swift-png for a macOS app is unverified.
  https://github.com/migueldeicaza/SwiftTerm/blob/v1.99.6/Package.swift
- **S14** SwiftTerm `MacTerminalView.swift` at v1.99.6: `open class TerminalView: NSView` (line 105),
  `extension TerminalView: @MainActor NSTextInputClient {}` (line 5282), the delegate `send` (lines
  1644-1648).
  https://raw.githubusercontent.com/migueldeicaza/SwiftTerm/v1.99.6/Sources/SwiftTerm/Mac/MacTerminalView.swift
- **S15** SwiftTerm `MacLocalTerminalView.swift` at v1.99.6: "`LocalProcessTerminalView` is an AppKit NSView that can be
  used to host a local process the process is launched inside a pseudo-terminal … you will want to disable
  the sandbox for your application" (lines 296-302).
  https://raw.githubusercontent.com/migueldeicaza/SwiftTerm/v1.99.6/Sources/SwiftTerm/Mac/MacLocalTerminalView.swift
- **S16** tmux Control Mode wiki: "A control mode client is just like a normal tmux client except that
  instead of drawing the terminal, tmux communicates using text"; "output generated by tmux itself (for
  example in copy or choose mode) is not sent to control mode clients". https://github.com/tmux/tmux/wiki/Control-Mode
- **S17** SwiftTerm source tree at v1.99.6: 132 Swift files, 3,528,412 bytes under `Sources/SwiftTerm`;
  `MacTerminalView.swift` is 5,598 lines. https://github.com/migueldeicaza/SwiftTerm/tree/v1.99.6
- **S18** iTerm2 issue 5924, "tmux integration hangs when logged in with mosh (ok w/ ssh)", closed. A user
  report, not vendor documentation. https://gitlab.com/gnachman/iterm2/issues/5924
- **S19** iTerm2 tmux integration: "tmux wants every tmux window to be the same size, but our split pane
  dividers are not exactly one cell by one cell in size." https://iterm2.com/documentation-tmux-integration.html
- **S20** Issue #217's table of existing projects (SwiftTerm, Ghostty's libghostty, xterm.js, Alacritty,
  iTerm2, kitty) and their licences, read from each project's GitHub page on 30 November 2026. Ghostty's
  current state was not read again for this draft (unverified).
- **S21** tmux manual, `tmux.1` at the 3.8a tag (release https://github.com/tmux/tmux/releases/tag/3.8a,
  published 9 December 2026), read on 14 December 2026. capture-pane: "If -p is given, the
  output goes to stdout" (lines 2808-2809); formats: "client_width … Width of client" (line 7333); the mouse
  option: "If on, tmux captures the mouse and allows mouse events to be bound as key bindings" (lines
  5425-5431); the alternate-screen option: "whether programs running inside the pane may use the terminal
  alternate screen feature" (lines 6314-6315).

Not read for this draft: PR #252's diff beyond its spec section 1.3, SwiftTerm's headless API, its options
for the escape table and the call that feeds bytes into its view, the page of Apple's Terminal User Guide
titled "Automate tasks using AppleScript and Terminal" (its title is in the guide's contents at
https://support.apple.com/guide/terminal/welcome/mac; the page itself,
https://support.apple.com/guide/terminal/automate-tasks-using-applescript-and-terminal-trml1003/mac, returned 429
again on 14 December 2026), whether the try-title.sh (b) job passes today, and macOS's own documentation of
`posix_spawn`, `setsid` and `TIOCSCTTY`.
