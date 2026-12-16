# Fewer words in the window: design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every question.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C and takes
parts from the others. It becomes the pull requests in The work; each has its own child issue of #224 and says "Part
of #N" for it.

Issues: #224 (the window says too much) and #200 (the menu's content). Read from the checkout of pull request #252
(branch `feat/241-regular-app`), first at commit 2a6c1bb and checked again at 7a25991, because that is the window that
ships next. 7a25991 changes 40 lines of `drive-window.sh`; the driver line numbers below were checked at 7a25991. Every
`path:line` below is in that checkout unless it says otherwise. The files of the forms, the Mac's page and
`DeskFormat` are the same on `main`; `SettingsPage.swift`, `SampleWindow.swift` and `drive-window.sh` are not
(`git diff --stat main 7a25991`).

## Why

The owner gave the same feedback twice in two days (#224):

- About the menu, 30 November 2026: "it's kinda too wordy and uses too many lines. we should give the user some grace
  and not have to be uber specific on everything with words. pictures and less words is what i'm getting at."
- About the Clone Repository form, 1 December 2026: "generally fine but way too wordy and treats users as dumb. follow
  more of what we see as "standard" in today's apps".

The menu was rebuilt in #200 (merged as #205 and the marks after it). Clone Repository was redrawn and now follows
the rule. The rest of the window was written the old way. #224 asks for four things: every form, every page, short
button names, and the standard control for each choice. It also asks for a word count per screen before and after,
and a sketch before anything is built.

This draft's product is a ledger: every string a person can read in the window and the menu, where it is, when it
shows, and what this draft proposes. The owner can accept or refuse it line by line.

## What the person gets

A screen shows names, labels, controls and marks while everything is fine. A sentence appears only where something
is wrong, and it says what. Explanations that a person may still want move into grey example text inside an empty
field, or into a help tag (a tooltip) on a control.

New desk, nothing typed yet, a folder not chosen:

```
Today                                         Proposed
New desk on Attic                             New desk on Attic
Folder in ~/Development   [Filter      ]      Folder in ~/Development   [Filter      ]
  website                                       website
  api  (has a desk)                             api  (has a desk)
Or a path, full or starting with ~:           Or a path   [~/Development/repo      ]  <- grey
              [                        ]
Name          [                        ]      Name          [                        ]
              Letters, digits, - and _ only.
First window  [x] Same name as the desk       First window  [x] Same name as the desk
Command to start [                     ]      Command to start [A plain shell         ]  <- grey
              Leave it empty for a plain shell.
After a restart   [x] Comes back              After a restart   [x] Comes back
When its last shell exits                     When its last shell exits
  (o) Remove the desk  ( ) Keep it, closed      (o) Remove the desk  ( ) Keep it, closed
[x] Open it in a tab now                      [x] Open in a tab
Choose a folder first.  [Cancel] [Make desk]                  [Cancel] [Make desk]   <- Make desk off
```

The same form when the name is wrong. The red line is the refusal the form already has
(`DeskFormat.nameRule`, `Sources/MacMoshKit/Format/DeskFormat.swift:5`), not today's grey help line:

```
Name          [my desk                 ]
              A desk name uses letters, digits, - and _ only, up to 64 characters.   <- red
```

Name a window:

```
Today                                              Proposed
Name a window of website                           Name a window of website
Name for window 2 (vim)                            Name for window 2 (vim)
[vim                       ]                       [vim                       ]
A window name is 1 to 32 letters, digits, spaces,
-, _ and full stops. It can't start with a space
or -, or end with a space.
[Name it after the program running in it]          [Name it after the program running in it]
                        [Cancel] [Name]                                    [Cancel] [Name]
```

Add a Mac (the step numbers stay as numbers; nothing that looks like a checkbox). The menu path "System Settings >
General > Sharing" is carried over from today's words (`Sources/MacMoshKit/Board/WindowPage.swift:592`); where macOS
keeps these two settings is unverified here, and no Apple page was read for it. The closing line is row A5's choice;
the sketch shows choice (c), none, and choice (a) adds one line above the button:

```
Today                                                     Proposed
Add a Mac                                                 Add a Mac
At the remote Mac, turn on these two in System            On the remote Mac, in System Settings >
Settings > General > Sharing:                             General > Sharing, turn on:
1  Remote Login, so MacMosh can reach it.                 1  Remote Login
2  Screen Sharing, so you can log in to it after a        2  Screen Sharing
   restart.
The button below opens a terminal tab, where the first
connection asks for the remote Mac's password. MacMosh
never sees it.
[Add a Mac…]                                              [Add a Mac…]
```

Settings, one remote Mac on Mosh. The sentences become help tags on their labels (question 1 (a); Part 6 step 3):

```
Today                                                     Proposed
Settings                                                  Settings
Each change is saved as you make it.
This Mac                                                  This Mac
Terminal  (o) Pick for me ( ) iTerm2 ( ) Terminal         Terminal  (o) Pick for me ( ) iTerm2 ( ) Terminal
          Pick for me opens tabs in iTerm2 when it is
          in the Applications folder, and in Terminal
          when it isn't. On this Mac that is iTerm2.
[x] Open at login   [x] Show in menu bar                  [x] Open at login   [x] Show in menu bar
Attic                                                     Attic
Name        [Attic        ]                               Name        [Attic        ]
Connection  (o) Mosh ( ) Tabs ( ) Plain ssh               Connection  (o) Mosh ( ) Tabs ( ) Plain ssh
            One terminal tab per desk. When the Wi-Fi
            drops or the lid closes, the tab picks up by
            itself when the network returns. Needs mosh
            on both Macs.
Typing prediction (o) Adaptive ( ) Always ...             Typing prediction (o) Adaptive ( ) Always ...
            Mosh can show what you type before the
            remote Mac answers. Adaptive shows it on slow
            links and through network glitches. Only Mosh
            uses this.
Projects folder [~/Development ]                          Projects folder [~/Development ]
> Advanced                                                > Advanced
[Run the checklist…]                                      [Run the checklist…]
Remove MacMosh from this remote Mac…                      Remove MacMosh from this remote Mac…
Opens a terminal tab that lists what goes and asks first.
```

After a change: a green tick beside the control and no words (row S14's recommended choice).

Word counts when nothing is wrong. The rule: every space-separated piece of the fixed strings a screen shows counts as
one word, including ">", "-", "_" and "~:"; the text inside a field (a typed value or example text) does not count, and
neither do Add a Mac's step numbers, which sit on a tile of their own and are hidden from VoiceOver
(`Sources/MacMoshApp/Window/AddMacPageView.swift:66-71`). The sketches' example names count (Attic, website, api). The
Clone Repository design counted its form the same way, without the example text ("12 against 76",
`docs/superpowers/specs/2026-11-30-desk-from-repository-design.md:79`). The counts below were made with `python3 -I`
from the strings in the sketches; Task 2 replaces them with counts a test keeps.

| Screen | Today | Proposed |
|---|---|---|
| New desk, folder not chosen, box ticked | 73 | 49 |
| New desk, the first-window box cleared | 12 more | 0 more |
| Name a window | 48 | 20 |
| Add a Mac | 61 (36 of them in the intro and the closing) | 34 with row A5's short line; 23 without it |
| Settings, sentences only, one remote Mac on Mosh, Advanced closed | 98 | 0 |
| Settings, sentences only, two remote Macs on Mosh | 162 | 0 |
| Mac's page after a desk action worked | 6 or more ("Created the desk website on Attic.") | 0 (question 2; Clone's line stays) |

## Goals, non-goals and anti-goals

Goals:

- A ledger of every string a person can read in the window and the menu, each with `path:line` and when it shows.
  The owner ticks each row.
- A stored list of the words on each screen, built from the samples and pinned by a test, so the counts are real and
  words cannot creep back.
- No help sentence under a field and no words for the normal case in the forms, Add a Mac and Settings.
- Every removed help line still has a refusal that appears as soon as the typed value is wrong.
- Each screen's count before and after written on #224, with CI pictures for the owner.
- An answer to #224's item 4 (the standard control for each choice, and a review of the window's control rule):
  question 4.

Non-goals (this pass):

- The words the window shares with the menu and the terminal: state names, hints, button titles and the summary
  facts. They wait for a menu step, as the look design says (`docs/superpowers/specs/2026-11-25-look-design.md:287`).
  This draft lists them in the ledger and proposes a child issue for them. #224's "Done when" reads "Each screen of the
  window has been through this", so by its own words #224 stays open until that child issue is
  done too; the owner can say otherwise (see "Defaults this draft takes").
- The guides and the release guide (#224, "Not part of this").
- Clone Repository. It already follows the rule; #218's design covers it.
- The About credit lines, which are fixed word for word (`Sources/MacMoshKit/Board/SettingsPage.swift:184-188`).

Anti-goals:

- No new behaviour. Prediction stays a choice for every connection. The Pick for me choice keeps its title, because
  the CI driver clicks it by that title (`scripts/ci/drive-window.sh:3007`).
- No control that looks like it does something it doesn't, such as checkboxes for settings made on another Mac.
- No new pop-up unless question 4 asks for one. Opening a pop-up logs `menu opened`, which some CI drives count
  (`docs/superpowers/specs/2026-11-23-main-window-design.md:435-439`), so a pop-up also changes those counts.
- No change to what `macmosh status`, the checklist or `PowerFlow` print.
- No check weakened to pass: a check for a removed line becomes a check that it is gone plus a check that the refusal
  appears.

## Constraints

Project rules (context.md):

- Rule 2: "remote Mac" in anything a person reads. Two sample Macs carry the old word and show in CI pictures and the
  README's window pictures (`README.md:10`): "Workhorse" (`SampleMenu.main`, `Sources/MacMoshKit/Menu/SampleMenu.swift:107`,
  used by every menu sample and the sidebar sample, `SampleWindow.swift:70`) and
  "Workhorse-in-the-attic-by-the-window" (`SampleWindow.swift:135`; on `main` at `:123`). The approved wording design
  left their rename to the owner as its choice 5 (`docs/superpowers/specs/2026-11-27-remote-mac-wording-design.md:49,60,287-289`),
  so this draft asks again (question 5) and renames nothing before he answers. Code names keep the old word
  (`WorkhorseBlock`, `WorkhorsePage`, `WorkhorseHeader`), and so do identifiers such as `sidebar.workhorse`.
- Rule 3: fewer words, standard macOS controls, no help sentence under a field, no words for the normal case, a
  message only when something is wrong.
- Rule 4: placeholders only. The sketches use Attic, website, api and `~/Development`, which the code already uses.
- Rule 8: one issue, one branch, one pull request, "Part of #N". So each pull request below gets a child issue of
  #224, the way #34 was split into step issues such as #200.
- Every focused test run includes `AppBundleTests` (MacMoshKitTests) and `ReleaseScriptRulesTests`
  (MacMoshHostTests).

Earlier decisions:

- Controls allowed in the window: Button, Text, TextField, Toggle, radio-group, segmented or pop-up `Picker`, `List`.
  Not `contextMenu`, SwiftUI `Menu` or `.toolbar` (`docs/superpowers/specs/2026-11-23-main-window-design.md:435-437`).
  A pop-up was allowed on 1 December 2026 where a person picks one of several things (`:439`). Opening one logs
  `menu opened`, which some drives count.
- The Clone Repository pattern: "a short label, grey example text inside the empty field, a pop-up to choose, a button
  named for the action, and a message only when something is wrong" (desk-from-repository design `:77`).
- In-app updates: "MacMosh is up to date." shows only after a click, because being up to date is the normal case
  (`docs/superpowers/specs/2026-12-03-in-app-updates-design.md:26`).
- Words the menu shares with the window do not change in the look pass; they belong with a menu step
  (look design `:287`).
- The owner approved, with the look design, "Choose a folder first.", "Opens a terminal tab that lists what goes and
  asks first.", "Each change is saved as you make it.", "Type a full path, starting with / or with ~." and "Kept: the
  desk stays, closed, when its last shell exits." (look design, section 7, around `:263-277`). Removing any of them
  needs his yes again (question 3).
- The menu's marks keep `.titleAndIcon`, because the look/7-trial run on GitHub's macOS 27 runner showed them hidden
  without it in an app built with the macOS 27 SDK (#200 comment 2;
  `Sources/MacMoshApp/MenuContent.swift:178-194`). Apple's release note alone says non-symbol images stay visible by
  default (Sources), so the run, not the note, is the evidence.

Facts in the code that bind the design:

- The views draw words from MacMoshKit and never their own (`Sources/MacMoshKit/Board/WindowPage.swift:3-4`).
- `NewDeskForm.nameLine` returns the help when the name is fine (`Sources/MacMoshKit/Board/NewDeskForm.swift:235`).
  `nameLineIsProblem` hides a refusal while the field is empty (`:236`). An empty name has a problem, "Give the desk a
  name." (`:16`), so an untouched form must not show it, or it opens red. In New desk that sentence is therefore
  never drawn today; only Rename shows it (`:353-354`).
- A name can be empty with a folder chosen: a typed path `~` (`name(fromFolder:)` returns "" for it, `:302`), a folder
  whose name has only characters other than ASCII letters, digits, `-` and `_` (they become dashes and are dropped,
  `:303-308`), or a name cleared by hand. Make desk is then off (`problems`, `:271`) and `makeReason` is nil (`:277`),
  so today only the grey help line is on the form.
- `commandLine` returns the help when nothing is wrong (`:239`). `firstWindowLine` is already optional but returns
  the help when nothing is wrong (`:255-258`), and it is nil for a script older than `0.12.0` and while the box is
  ticked (`:256`). The view also uses it to decide whether the first window's field is drawn at all
  (`if let line = form.firstWindowLine { field(...) }`, `Sources/MacMoshApp/Window/DeskForms.swift:125-129`).
- The name follows the chosen folder (`:190-191`) and the command starts as the last one used (`:146`). So example text
  in those fields is often never seen, and the refusal carries the rule.
- `DeskForms.field` always draws its line (`Sources/MacMoshApp/Window/DeskForms.swift:213-219`). `plainField` gives
  every field an empty prompt (`:409-410`).
- `WindowNameForm.help` is `problem ?? WindowName.rule` (`Sources/MacMoshKit/Board/WindowNameForm.swift:51`).
  `WindowName.rule` stays, because the terminal uses it (`Sources/MacMoshKit/Host/DeskFlow.swift:60,331,386,388,490`;
  `Sources/macmosh/DeskCommand.swift:186`).
- Rename already shows only its problem (`NewDeskForm.swift:352-355`).
- The Settings tick depends on the words: `showsTick` checks the prefix "Saved." (`SettingsPage.swift:39`). The tick
  is `.accessibilityHidden(true)` and the line's identifier sits on its `Text` (`SettingsPageView.swift:461-471`), so a
  tick with no words is seen by neither VoiceOver nor CI. `under(.projectsFolder)` returns the last change's line before
  "Not set. New desk has no folders to list until it is." (`SettingsPage.swift:429-434`). Lines of a Mac that left the
  list become red notices by their words (`:338-339`, drawn `SettingsPageView.swift:61-65`). A `SettingLine` is made
  at `SettingsRunner.swift:36,64,70,81` and `SettingsPage.swift:370,432`.
- `SettingLabel`, the first column's name, has no accessibility identifier (`SettingsPageView.swift:355-364`).
- The prediction line shows for every connection (`Sources/MacMoshApp/Window/SettingsPageView.swift:255`). The key
  file's line shows only while Advanced is open (`:279-286`).
- `SettingsWords.pickForMe` is used only by the Settings page (`SettingsPage.swift:105,365`), not by the command line.
- A desk action's line goes to the page's result slot and to the menu's notice line
  (`Sources/MacMoshKit/Menu/MenuRefresher.swift:306-310`; `Sources/MacMoshApp/MenuContent.swift:21-22`).
- The page shows `StatusFormat.hint` as it is (`Sources/MacMoshKit/Board/BoardModel.swift:66`), so a Mac that needs
  setting up shows "Run: macmosh prepare attic --fix" beside the Finish setting up… button
  (`Tests/MacMoshKitTests/BoardModelTests.swift:270`). The window's other sentences already drop a sentence that names
  a `macmosh` command (`DeskFormat.swift:21-24`), with a case-sensitive `contains("macmosh ")` (`:22`). That filter
  also drops "MacMosh can't use <path>." (`StatusFormat.swift:85`) when a saved key-file path holds "macmosh ", such
  as `~/macmosh keys/id`. Two hints are a command alone: "Run: macmosh pair attic" and "Run: <fix>"
  (`StatusFormat.swift:84,86`).
- A done desk action's line is built from what opening its tab said: `if let note = refresher.notice { said += " " +
  note }` (`Board/WindowActionRunner.swift:419-421`). `finishWindowAction(id:result:kind:)` takes a `String`, not an
  optional, and sets `results[id]`, `resultKinds[id]` and `notice` (`Menu/MenuRefresher.swift:306-310`).
- Board buttons have no help tag: `BoardButton` has `title`, `note`, `action` and `isEnabled` (`Board/Board.swift:228-240`),
  and `ButtonRow` draws no `.help` (`MacMoshApp/Window/MainWindow.swift:425-440`). The ended row places its "Kept: …"
  line with a `ViewThatFits` (`MacMoshApp/Window/WorkhorsePageView.swift:214-245`).
- `AddMacPage.closing` is a `String`, not an optional (`Board/WindowPage.swift:576,579`). The view always draws it
  (`AddMacPageView.swift:36-40`), and `lines` includes it (`WindowPage.swift:588`, pinned by
  `WindowPageTests.swift:778-797`).
- CI can read a help tag: windowtool's `help` command prints an element's `AXHelp` by identifier
  (`scripts/ci/windowtool.swift:277-281`), and the driver already uses it (`wax help "desk.notes"`,
  `drive-window.sh:983`).
- The menu shows no hint since #205 (`Sources/MacMoshKit/Menu/MenuModel.swift`, the comment on `entry(for:)`). The
  waiting-for-the-desk-server hint is used only at `WorkhorseBlock.swift:75`, so it is a window-only sentence. It ends
  "this menu says so", which is wrong on the page.
- The CI driver reads today's words in many checks; "How it is tested" lists each one and what it becomes. "Make
  desk" appears 29 times. These line numbers are #252's at 7a25991; `main`'s driver is 3,277 lines against 5,112, so
  they differ there.

Outside facts: none is needed to decide. Where the design leans on one, Sources gives the page or says "unverified".

## Approaches

**A. The smallest change.** Make the form lines optional, add example text, then cut the Settings lines. Two pull
requests, counts by hand. It is safe and copies the Clone Repository sheet. But it has no ledger and no stored count,
it leaves Add a Mac out (which #224 names), and nothing stops words coming back.

**B. The best end state.** Change every screen, including the shared button titles, hints and summary, so the menu,
the window and `macmosh status` change together. Add title case to every button and disable prediction unless Mosh is
chosen. It has the best screens, but it changes the terminal's output, adds behaviour nobody asked for, renames a
radio title CI clicks, and is the largest and riskiest.

**C. Count first, then one screen per pull request, shared words still.** Build a stored list of each screen's words
from the samples, pinned by a test. Then cut the forms, Add a Mac and Settings one pull request at a time. Leave the
shared words for a menu step. Prove the menu and the terminal did not change with their existing tests.

**Recommended: C, with these changes:**

- The forms pull request branches from `main`, because its files are the same there. Only the pull requests that
  touch #252's files (Settings, the source scan, the sample renames) wait for #252.
- The list lives in the test target, not in shipped code.
- A ledger document sits beside the generated list, because only a person-written ledger can give `path:line` and
  list messages that no sample reaches.
- The source scan covers every call site that puts words on screen, not only `Text`; Part 3 gives the exact rule.
- From B: the ledger carries B's wider ideas as rows for the owner (the home line only when "no", the summary, the
  button asides, the case of "Check now"), and the shared ones go to a child issue.
- From A: each pull request lists every line it removes, old words and new, with counts. The owner-approved lines get
  their own question.

## The design

### Part 1: the ledger

The ledger below is the inventory. When the owner has ticked it, it goes into the repository as a design document,
and each pull request quotes the rows it builds.

Kinds: title, label, button, line (a sentence on the page), help (a grey line under a field), tag (a help tag on
hover), example (grey text in an empty field), problem (only when something is wrong), state, notice (the menu's top
line). "Keep" means no change is proposed. The last column is for the owner. Where a row offers choices, (a), (b) and
(c), the first is this draft's recommendation and the owner ticks one; these row choices are listed again after the
questions.

#### The Mac's page and the sidebar

| # | Kind | `path:line` | When it shows | Today | Proposed | Owner |
|---|---|---|---|---|---|---|
| P1 | state | `Format/StatusFormat.swift:32-47`, drawn `Board/StatePill.swift:31-39` | always | "Ready", "Locked after a restart", … | keep now: the state names are shared with the menu and `macmosh status`, so a change belongs to the child issue. Candidate there: a green mark alone for Ready, the words only for the other states | |
| P2 | line | `Board/WindowPage.swift:13`; `MacMoshApp/Window/WorkhorseHeader.swift:81-85` | only while a check runs | "Checking…" | keep | |
| P3 | line | `Board/WindowPage.swift:46-49` | always once checked | "Checked 14:02" | window only, and it shows in the normal case. (a) the time as Check now's help tag, shown on the page only when the last check is old or failed; (b) keep, because the time is a fact a person uses to judge the page, not a reassurance | |
| P4 | button | `Board/ButtonRules.swift:167` | always | "Check now" | keep; its case against "Check Now" (`Board/UpdateRows.swift:7`) goes to the child issue | |
| P5 | line | `Format/StatusFormat.swift:58-91` | only when not plainly Ready | the state's hint | keep (shared, and it is a problem) | |
| P6 | line | `Format/StatusFormat.swift:83,85,87` | not paired, needs setting up, status incomplete | "Run: macmosh pair attic", "Run: macmosh prepare attic --fix", "… If this stays, run: …" | (a) the page drops sentences that start a `macmosh` command (Part 7); the button beside it is the fix; the terminal keeps them; (b) keep | |
| P7 | line | `Board/WorkhorseBlock.swift:53` | waiting for the desk server | "Someone has logged in and the desk server isn't running yet. MacMosh's login agent starts it after a login; if it still isn't running in a minute, this menu says so." | Window only, and every clause must be true when it shows (issue #88, `WorkhorseBlock.swift:52`). (a) the title "Waiting for the desk server" alone, no hint; (b) "Someone has logged in. Waiting for the desk server."; (c) keep | |
| P8 | line | `Format/StatusFormat.swift:128-139`, via `Board/WorkhorseBlock.swift:35` | always for Ready | "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%" | keep now; child issue: only the facts that differ from the usual | |
| P9 | line | `Board/WorkhorseBlock.swift:56-58`, drawn `Board/WindowPage.swift:197` | always when known | "Home address reachable from here: yes" | (a) the window shows it only when it says "no"; the menu keeps it; (b) keep | |
| P10 | button | `Board/ButtonRules.swift:29-49` | by state | "Fix…", "Log in…  (opens Screen Sharing)", "Unlock disk…  (you type the Mac's password)", "Pair…", "Finish setting up…" | keep now (shared); child issue: drop the bracketed asides | |
| P11 | button | `Board/ButtonRules.swift:69-87,157`; `Board/RepositoryDeskForm.swift:19` | Ready | "New desk…", "Clone Repository…", "Share screen", "Restart…", "Turn on lid-closed mode…", "Turn off lid-closed mode…", "Run the checklist…" | keep (shared); the mixed case goes to the child issue | |
| P12 | button | `Board/BoardModel.swift:104` | windows not in a tab | "Open the 2 not in a tab" | keep | |
| P13 | title | `Board/WindowPage.swift:14,15` | Ready | "Desks"; "No desks yet." with none | keep | |
| P14 | line | `Format/DeskFormat.swift:184-193,197`, via `Menu/MenuRefresher.swift:306-310` | after a desk action worked | "Created the desk website on Attic.", "… The clone is running in it.", "Renamed …", "Removed …", "Named a window …", "Started … again …", "Took … off the ended desks …", "It is kept when it exits." | none; the new or changed row is the proof (question 2). Not Clone's line (`.newDeskFromRepository`, `DeskFormat.swift:187`): Clone is a non-goal, and its line is the only sign that the clone runs in a row that looks like any other; it stays unless question 2 says otherwise | |
| P15 | problem | `Format/DeskFormat.swift:200-224`; `Board/WindowActionRunner.swift:166,204,216,218,333,341-342,351,378,388,460` | after a desk action failed, or no answer | "The desk website wasn't made. …", "MacMosh didn't hear back from Attic about website within N seconds. …", "It didn't work.", … | keep | |
| P16 | problem | `Board/ScriptLines.swift:11-13` | the script copy failed | "Couldn't update MacMosh's script on Attic." | keep | |
| P17 | line | `Board/WindowPage.swift:455-475` | not Ready, with desks from the last good check | "Desks before the restart (checked 14:02)", "These come back once someone logs in:", … | keep (the Mac needs you) | |
| P18 | line | `Board/WindowPage.swift:546`; `:71-73` | always | "Ready · 6 desks" under a Mac in the sidebar | window only, and "Ready" is the normal case. (a) "6 desks" alone, with Ready shown by the state's mark; the other states keep their words; (b) keep. Either way the spoken label is pinned (`WindowPageTests.swift:712`) | |
| P19 | title, line | `Board/ListProblemPage.swift:18-19,24,28` | the saved list can't be read | "MacMosh can't list your Macs", "Once the file can be read again, your Macs come back at the next check." | keep | |
| P20 | problem | `Format/StatusFormat.swift:287`, the page's middle part, between P19's two lines (`ListProblemPage.swift:18-19`) | the saved list can't be read | "Can't read MacMosh's saved settings: workhorses.json: not JSON" (the sample's words, `SampleWindow.swift:78`; the file name comes from `Model/WorkhorseStore.swift:118,121` and `Model/Paths.swift:30`) | the old word reaches the window inside a real file name. (a) show the file name as it is: it is an identifier, renamed only by a data migration; (b) the window shows a neutral detail such as "the saved list" and the terminal keeps the file name | |

#### Desk rows and the ended desks

| # | Kind | `path:line` | When it shows | Today | Proposed | Owner |
|---|---|---|---|---|---|---|
| D1 | state | `Board/WindowPage.swift:51-57,26`; `Board/WindowActionRunner.swift:57` | always | "No tab", "In 1 tab", "In 2 tabs", "Closed", "Updating…", "Renaming…" | keep | |
| D2 | line | `Board/WindowPage.swift:18,19,24,79` | when true | "2 windows", "Kept when it exits", "Doesn't come back after a restart", "Made by hand" | keep (they are not the usual case) | |
| D3 | tag | `Board/WindowPage.swift:20`; `Board/DeskRowParts.swift:58` | on hover | "Not made with MacMosh: folder and restart not known" | keep | |
| D4 | label | `Board/WindowPage.swift:21,29-36` | a row opened | "Starts with / A plain shell", "After a restart / Comes back", "When its last shell exits / Remove the desk", "Keeps its command running" | keep (the person opened the details to see them) | |
| D5 | button | `Board/WindowPage.swift:16,17,37-44` | a row opened | "Open", "Go to", "New window", "Rename…", "Remove…", "Name…", "Name its window…" | keep | |
| D6 | title, button | `Board/EndedRow.swift:28-33,102-108` | a desk ended | "Ended", "ended about 15:10", "Start again", "Start again and keep it", "Forget", "Starting…" | keep | |
| D7 | line | `Board/EndedRow.swift:37,45`, drawn `MacMoshApp/Window/WorkhorsePageView.swift:215-244` | every ended desk on script 0.5.0 or newer | "Kept: the desk stays, closed, when its last shell exits." | a help tag on Start again and keep it (question 3; Part 7 says how) | |

#### Add a Mac

| # | Kind | `path:line` | When it shows | Today | Proposed | Owner |
|---|---|---|---|---|---|---|
| A1 | title | `Board/WindowPage.swift:591` | always | "Add a Mac" | keep | |
| A2 | line | `:592` | always | "At the remote Mac, turn on these two in System Settings > General > Sharing:" | "On the remote Mac, in System Settings > General > Sharing, turn on:" | |
| A3 | line | `:594` | always | "1 Remote Login, so MacMosh can reach it." | "1 Remote Login" | |
| A4 | line | `:595` | always | "2 Screen Sharing, so you can log in to it after a restart." | "2 Screen Sharing" | |
| A5 | line | `:597` | always | "The button below opens a terminal tab, where the first connection asks for the remote Mac's password. MacMosh never sees it." | This line is not only the normal case: it tells a person that a terminal tab opens and asks for a password, which MacMosh does not see. (a) one short line, "Opens a terminal tab that asks for the remote Mac's password."; (b) the same words as the button's help tag (Part 7's `BoardButton.help`); (c) none | |
| A6 | button | `:598`; `Board/ButtonRules.swift:166` | always | "Add a Mac…" | keep | |

#### New desk, Rename, Remove, Name a window

| # | Kind | `path:line` | When it shows | Today | Proposed | Owner |
|---|---|---|---|---|---|---|
| N1 | title | `Board/NewDeskForm.swift:151,153` | always | "New desk on Attic", "Folder in ~/Development" | keep | |
| N2 | example, label | `:48,49` | always; after a folder that has a desk | "Filter", "(has a desk)" | keep | |
| N3 | label | `:50` | always | "Or a path, full or starting with ~:" | "Or a path", with example text built from the saved projects folder, `"\(projectsFolder)/repo"` ("~/Development/repo" in the sample), as `folderHeading` uses it (`:153`) | |
| N4 | help | `:52`, drawn `MacMoshApp/Window/DeskForms.swift:213-219` | always | "Letters, digits, - and _ only." | none; the refusal stays (N12) | |
| N5 | label | `:51,54,55` | always (first window: script 0.12.0 or newer) | "Name", "First window", "Same name as the desk" | keep | |
| N6 | help | `:56` | box cleared, script 0.12.0 or newer | "Left empty, the window is named after the program running in it." | (a) example "Named after its program"; (b) a value as the example, "logs", as Clone's examples are values (`RepositoryDeskForm.swift:30-32`). Grey text that describes can be taken for the field's value; a value cannot say what empty does | |
| N7 | label | `:57` | always | "Command to start" | keep | |
| N8 | help | `:58` | always | "Leave it empty for a plain shell." | (a) example "A plain shell" (the words the details strip already uses, `WindowPage.swift:30`); (b) a value as the example, "vim"; same trade as N6 | |
| N9 | label | `:59-63` | always (keep closed: script 0.5.0 or newer, `:143`) | "After a restart", "Comes back", "When its last shell exits", "Remove the desk", "Keep it, closed" | keep | |
| N10 | label | `:64` | always | "Open it in a tab now" | "Open in a tab" (Clone Repository's words, `RepositoryDeskForm.swift:24`) | |
| N11 | line | `:73,277`, drawn `DeskForms.swift:59-65` | until a folder is chosen | "Choose a folder first." | none; Make desk stays off, as Clone does (question 3) | |
| N12 | problem | `:16,18,215,216,243`; `Format/DeskFormat.swift:5,7`; `:75` | only when wrong | "Give the desk a name." (New desk never shows it today, `:235-236`; Rename shows it when the field is emptied, `:353-354`; Part 4 shows it in New desk once a folder is chosen), "Attic already has a desk called api.", "A desk name uses letters, digits, - and _ only, up to 64 characters.", "A desk name can't start with -.", "Type a full path, starting with / or with ~.", "A path can't contain a tab or a new line.", "A command to start can't contain a tab or a new line." | (a) New desk, Rename and Name a window take Clone's short words for the same rules ("Use letters, digits, - and _ only.", "A name can't start with -.", "Type a name.", `RepositoryDeskForm.swift:72-74`), and `DeskFormat`'s sentences stay for the terminal; (b) keep, so the two forms that make a desk say the same rule in different words | |
| N13 | line | `:69,155,68` | while loading; with no projects folder | "Reading the folders…", "Projects folder on Attic:", "Save" | keep | |
| N14 | button | `:65-67` | always | "Cancel", "Make desk", "Making…" | keep | |
| R1 | title, label | `:329-331,348-350` | Rename | "Rename website", "New name for website", "Rename", "Renaming…", "Cancel" | keep; it already shows only its problem | |
| R2 | title, line | `:366-367,402-414`; `Format/DeskFormat.swift:173-178` | Remove | "Remove website?", "This removes the desk website and closes its 2 windows (zsh, vim), with whatever is running in them.", "Remove website", "Removing…"; "website changed after you asked to remove it, so nothing was removed. Look at it again first." | keep (a destructive step says what it does) | |
| W1 | title, label | `Board/WindowNameForm.swift:44,46` | always | "Name a window of website", "Name for window 2 (vim)" | keep | |
| W2 | help | `:51`; `Model/WindowName.swift:13` | always | "A window name is 1 to 32 letters, digits, spaces, -, _ and full stops. It can't start with a space or -, or end with a space." | none; `WindowName.problem` stays as the refusal; the terminal keeps the rule | |
| W3 | button | `:11-14` | always | "Name it after the program running in it", "Cancel", "Name", "Naming…" | keep (approved with the look design, its #166 row) | |
| C1 | all | `Board/RepositoryDeskForm.swift:18-76,153` | Clone Repository | 12 words when nothing is wrong | keep (#218) | |

#### Settings and About

| # | Kind | `path:line` | When it shows | Today | Proposed | Owner |
|---|---|---|---|---|---|---|
| S1 | title | `Board/SettingsPage.swift:66,67` | always | "Settings", "This Mac" | keep | |
| S2 | line | `:82`, drawn `MacMoshApp/Window/SettingsPageView.swift:56` | always | "Each change is saved as you make it." | none (question 3) | |
| S3 | label | `:68,92-94` | always | "Terminal", "Pick for me", "iTerm2", "Terminal" | keep; titles unchanged (CI clicks "Pick for me") | |
| S4 | line | `:105-108`, drawn `SettingsPageView.swift:159` | always | "Pick for me opens tabs in iTerm2 when it is in the Applications folder, and in Terminal when it isn't. On this Mac that is iTerm2." | a help tag (question 1) | |
| S5 | label | `:74-77` (new in #252) | always; the last two only when needed | "Open at login", "Show in menu bar", "Allow in Login Items…", "Couldn't change Open at login." | keep | |
| S6 | label | `:69-73,95-101` | per remote Mac | "Name", "Connection", "Mosh", "Tabs", "Plain ssh", "Typing prediction", "Adaptive", "Always", "Never", "Experimental", "Projects folder", "Advanced" | keep | |
| S7 | line | `:113-124`, drawn `SettingsPageView.swift:238` | always | the chosen connection's sentence (23 to 33 words) | a help tag (question 1) | |
| S8 | problem | `:87`, drawn `SettingsPageView.swift:240-243` | on Tabs while this Mac opens tabs in Terminal | "This Mac opens tabs in Terminal, so Mosh is used instead." | keep | |
| S9 | line | `:130-139`, drawn `SettingsPageView.swift:255` | always, for every connection | "Mosh can show what you type before the remote Mac answers. Adaptive shows it on slow links and through network glitches. Only Mosh uses this." | a help tag (question 1) | |
| S10 | line | `:141` | no projects folder set | "Not set. New desk has no folders to list until it is." | keep (something is missing) | |
| S11 | label, help | `:78,142`, drawn `SettingsPageView.swift:279-286` | Advanced open | "ssh key file"; "Leave it empty for MacMosh's own key, ~/.ssh/macmosh_ed25519." | label keep; help becomes example "~/.ssh/macmosh_ed25519" | |
| S12 | button | `Board/ButtonRules.swift:157`; `SettingsPage.swift:79` | always | "Run the checklist…", "Remove MacMosh from this remote Mac…" | keep | |
| S13 | line | `:84`, drawn `SettingsPageView.swift:301` | always | "Opens a terminal tab that lists what goes and asks first." | none (question 3) | |
| S14 | line | `:151-163` | after each change | "Saved. Used by the next tab MacMosh opens.", and seven more (`saved(_:_:)` returns eight, `:153-161`) | (a) a green tick, no words, spoken as "Saved" (Part 6 step 5); (b) nothing; (c) as today | |
| S15 | problem | `:167,175,264,272`; `:75` via `NewDeskForm.Words.typeAFullPath` | only when wrong | "Attic is no longer on MacMosh's list, so nothing was saved.", "There is no file at … on this Mac, so it was not saved.", the setting's own refusal | keep | |
| S16 | line | `:80` | no remote Macs | "No remote Macs yet. Add a Mac… in the sidebar adds one." | "No remote Macs yet." | |
| S17 | line | `:180-192` | About | "About", "MacMosh", "Open source under the MIT licence.", the two credit lines, "Version X.Y.Z" | keep (credits fixed word for word) | |
| S18 | button, line | `Board/UpdateRows.swift:7-38` | About | "Check Now", "Check for updates automatically", "Version X.Y.Z is available.", "Download", "Release Notes", "Install and Restart", "Installing…", "MacMosh is up to date." (only after a click), the failure lines | keep | |
| S19 | line | `Board/ScriptLines.swift:17` | About, per remote Mac | "Attic: script X.Y.Z" | keep | |

`UpdateWords.readme` and `ScriptUpdateWords.readme` (`UpdateRows.swift:15`, `ScriptLines.swift:21`) are for the README
and are never drawn in the app.

#### The menu and the app menu (no change in this pass)

| # | Kind | `path:line` | When it shows | Today |
|---|---|---|---|---|
| M1 | line | `Menu/MenuRefresher.swift:110` | before the first check | "Checking…" |
| M2 | line | `Menu/MenuModel.swift:140`; `Format/StatusFormat.swift:285-292` (`MenuRefresher.swift:140`) | no Macs; the list can't be read | "No remote Macs yet"; "Can't read MacMosh's saved settings: …" (with the file name, row P20), and three more |
| M3 | line | `Menu/MenuMark.swift:64-80`; `Board/ScriptLines.swift:8` | per Mac | "Attic" alone when fine; "Attic · Locked after a restart", "Attic · Sign-ins off", "Attic · Needs an update" with the triangle |
| M4 | line | `Menu/MenuModel.swift:287-297`; `Menu/DeskWindows.swift:112-136` | a desk's submenu, first line | "2 windows: zsh, vim, kept running, permanent, open in 1 tab", "closed" |
| M5 | button | `Board/ButtonRules.swift:100-109`; `Menu/DeskWindows.swift:117-161` | a desk's submenu | "Open website", "Open website in 2 tabs", "Open the 2 windows not in a tab", "Go to website", "Open website in a new tab", "New window", "Name a window…", "Rename website…", "Remove website…" |
| M6 | line | `Menu/WindowStates.swift:15-17,53-65` | a window's line | "vim (in a tab)", "zsh (open in another tab)", "zsh (window 2)" |
| M7 | line | `Menu/MenuModel.swift:221-231`; `Board/WorkhorseBlock.swift:56-58` | a Ready Mac's submenu | the summary facts one per line, "Home address reachable from here: yes" |
| M8 | button | `Board/ButtonRules.swift:166,167` | always | "Add a Mac…", "Check now" |
| M9 | notice | `MacMoshApp/MenuContent.swift:21-22`; `Menu/MenuActionRunner.swift:29-33,82-83,179-181,219-225,258` | after an action | the window's result line, "That tab has closed, so MacMosh opened a new one.", "macOS hasn't let MacMosh control iTerm2. To allow it: System Settings > Privacy & Security > Automation.", … |
| M10 | button | `Board/UpdateRows.swift:20`; `Board/WindowPage.swift:11`; `Board/AppMenuWords.swift:9` | always; update only when offered | "Update to X.Y.Z…", "Open MacMosh", "Quit MacMosh" |
| M11 | button | `Board/AppMenuWords.swift:6-10`; `Board/WindowKeys.swift:43-50` | the app menu and the Edit keys | "About MacMosh", "Settings…", "Quit MacMosh", "Close", "Undo", "Redo", "Cut", "Copy", "Paste", "Select All", "Hide" |

Candidates for the menu step's child issue: P1's mark for Ready, P6 to P11 (the parts the window does not take in this
pass), M4's "permanent", M7's home line, and one case for "Check now" and "Check Now". If the owner answers question 2
with (a), M9 also loses the success line.

What the ledger did not read: the bodies of the `Sample*` files, `AboutPanel.swift`, `UnreadableListPageView.swift`,
`DeskDetailView.swift` and `DeskRowView.swift` in full, `DeskFormat.message` (`:34-157`), `HostCommandError`,
`ConnectRunner` and `LaunchError.stoppedReason`. Their sentences are refusals or the terminal's, as far as the call
sites show, but this is unverified. Task 1's list and task 3's scan find any that reach the window.

### Part 2: the stored word list (test only)

- `Tests/MacMoshKitTests/WordInventoryTests.swift` uses `@testable import MacMoshKit`, because the samples' members are
  internal (for example `SampleForms.attic`, `SampleForms.swift:13`), as 99 of the target's test files already do.
- It builds each screen in each state below from a sample, then changes the model where the sample has no such state
  (the form's fields are plain properties the test sets).

  | Screen | States | Built from |
  |---|---|---|
  | Mac's page | Ready with six desks, sign-ins off, locked, waiting for login, waiting for the desk server, can't reach, not set up, still checking, windows not in a tab | `SampleMenu` cases `sixDesks`, `signInsOff`, `locked`, `waitingForLogin`, `cantReach`, `notSetUp`, `stillChecking`, `windows` (`SampleMenu.swift:18-39`); the desk-server state from a `WorkhorseBlock` test's check |
  | Sidebar | seven Macs | `SampleWindow.sidebar` (`SampleWindow.swift:70`) |
  | List problem | the list can't be read | `SampleWindow.unreadableList` (`:78`) |
  | Add a Mac | always | `AddMacPage.standard` |
  | New desk | untouched; a folder chosen; the box cleared, field empty; the box cleared, bad name; name wrong; command with a tab; script 0.11.0 | `SampleForms.attic` with the test's field changes; `SampleWindow.formsOlderScript` |
  | Rename, Remove, Name a window | untouched; a refused value | `SampleForms.attic` |
  | Clone Repository | untouched | `SampleRepository` |
  | Ended desks | one with keep it, one without | `SampleWindow.ended` |
  | Settings | as opened; after each of the eight saves; Advanced open; no remote Macs | `SampleSettings.attic`, `SampleSettings.spare` |
  | About | updates offered, current, failed script update | `SampleWindow.updates`, `updatesCurrent`, `scriptUpdate` |

  This table was written from the sample case names; the bodies of the `Sample*` files were not read, so the builder
  confirms each row against them and says in the pull request which states needed a model change.
- Models carry no kind, so the test assigns it: each `Words` constant (and each function that builds words, such as
  `SettingsWords.saved`) is named once in the test with its kind, and a string the test cannot match to a constant gets
  the kind "unknown", which fails the test.
- The stored file is plain text, one string per line, tab-separated, sorted by screen and state. A sample:

  ```
  screen	state	kind	shows	text
  new-desk	untouched	title	always	New desk on Attic
  new-desk	untouched	help	always	Letters, digits, - and _ only.
  new-desk	name-wrong	problem	when-wrong	A desk name uses letters, digits, - and _ only, up to 64 characters.
  settings	after-save-terminal	line	after-change	Saved. Used by the next tab MacMosh opens.
  ```

  The file ends with one total line per screen and state: the words shown "when nothing is wrong", counted with the
  rule given with the counts table.
- It compares the result with the stored file `Tests/MacMoshKitTests/Fixtures/words/every-screen.txt`. When
  `MACMOSH_RECORD_WORD_COPIES` names a folder, the test writes the file into that folder and changes nothing in the
  repository, the way `MenuStoredCopyTests.swift:170-182` does with `MACMOSH_RECORD_MENU_COPIES`; a person copies it in.
- It reads only MacMoshKit's models. So it cannot see what the views decide: the opacity of "Checking…", help tags,
  wrapping. Those rows say "view" and point at their `path:line`, and only CI pictures prove them.
- It ships nothing: no new file in `Sources/MacMoshKit`. Prompt words live in the Kit `Words` enums like every other
  word (`WindowPage.swift:3-4`), so the list reads them.

### Part 3: a scan that keeps the list complete

A test in MacMoshKitTests reads `Sources/MacMoshApp` the way `AppBundleTests` reads repository files. It looks only at
the call sites that put words in front of a person, and fails when one of them holds a string literal:

- `Text(verbatim: "…")` and `Text("…")`;
- the title of `Button("…")`, `Toggle("…")`, `Label("…", …)`, `TextField("…", …)` and `Picker("…", …)`;
- `prompt: Text(verbatim: "…")`;
- `.help("…")` and `.help(Text(verbatim: "…"))`;
- `.accessibilityLabel("…")` and `.accessibilityLabel(Text(verbatim: "…"))`.

A literal with interpolation counts as a literal unless it is made only of interpolations, such as
`"\(step.number)"` or `"\(Text(verbatim: step.name))\(Text(verbatim: step.rest))"`, whose words come from MacMoshKit.
Identifiers, SF Symbol names (`Image(systemName: "checkmark.circle.fill")`), scene ids and arguments of other calls are
outside the rule, so `firstIndex(of: "Help")` in the main-menu trim is never reached and needs no exemption.

Exempt, each by its file and its exact literal, never by line number, so one test fits `main` and #252:

| File | Literal | Why | On `main` | In #252 |
|---|---|---|---|---|
| `MacMoshApp/Window/WorkhorseHeader.swift` | `"A\nA"` | a hidden height spacer | `:133` | `:133` |
| `MacMoshApp/Window/DeskForms.swift` | `""` as a prompt | an empty prompt | `:344,410` | `:344,410` |
| `MacMoshApp/Window/SettingsPageView.swift` | `""` as a prompt | an empty prompt | `:387` | `:425` |
| `MacMoshApp/Window/RepositoryDeskSheet.swift` | `Text(verbatim: "")` | the empty picker row | `:96` | `:96` |

Every cell is checked again on the branch the scan is built on (after #252 merges, task 3). The test fails when
an exemption no longer matches any literal, so a stale one cannot hide.

### Part 4: lines only when something is wrong (forms)

- `NewDeskForm.nameLine` becomes `String?`: `nameLineIsProblem ? nameProblem : nil`. The guard changes from
  `!name.isEmpty` to `folderPath != nil || !name.isEmpty` (`:236`): once a folder is chosen, an empty name shows "Give
  the desk a name.", so Make desk is never off with nothing on the form to say why (the cases in the facts list). The
  untouched form, with no folder and no name, stays clean.
- `commandLine` becomes `String?`: `commandProblem`.
- `firstWindowLine` returns `firstWindowProblem` only. It no longer decides whether the field is drawn: a new
  `showsFirstWindowField` (`canNameFirstWindow && !windowSameAsDesk`) does, and the view reads
  `if form.showsFirstWindowField { field(..., help: form.firstWindowLine, ...) }` instead of `if let line =
  form.firstWindowLine` (`DeskForms.swift:125-129`). Without this the field vanishes once the line is nil, and nobody
  can type a window name.
- `NewDeskForm.Words` gains the example words (N3, N6, N8); `nameHelp`, `commandHelp` and `firstWindowHelp` go.
  `orAPath` and `openInATabNow` change (N3, N10). `chooseAFolderFirst` and `makeReason` go if question 3 says so.
  N12's words change only if its row says (a).
- `WindowNameForm.help` becomes `String?`: `problem`.
- `DeskForms.field(...)` takes `help: String?` and a prompt, and draws `helpLine` only when the line is set, as Clone
  Repository does (`RepositoryDeskSheet.swift:120-127`). `plainField` takes a prompt. The Name a window sheet draws
  its line only when set (`DeskForms.swift:350-353`). The line keeps its `.help` identifier suffix
  (`DeskForms.swift:218`), so the driver's refusal checks stay as they are; Clone's `.message` suffix
  (`RepositoryDeskSheet.swift:125`) is not copied, because the rename would touch every refusal check for no change a
  person sees.
- A line that appears makes the sheet taller by one line. Clone Repository already does this.
- Unit tests added with this part: with the box cleared and an empty window name, `showsFirstWindowField` is true and
  `firstWindowLine` is nil; with a typed path `~`, and with a folder whose name has only letters outside ASCII, the
  name is empty and `nameLine` is "Give the desk a name."; the untouched form has every line nil.

### Part 5: Add a Mac

`AddMacPage.standard` (`WindowPage.swift:590-598`) gets A2's words. `AddMacStep.rest` goes, so a step's `sentence`
is its `name`, and the view draws the name alone (`AddMacPageView.swift:72`). `AddMacPage.closing` becomes `String?`:
row A5's short line under (a), nil under (b) and (c). The view draws it, with its 14-point spacing, only when it is
set (`AddMacPageView.swift:36-40`), and `lines` leaves it out when nil (`WindowPage.swift:588`), so no gap and no empty
static text are left. Under (b) the words go on the button as its help tag (Part 7's `BoardButton.help`). The step
numbers stay (`AddMacPageView.swift:66`). No checkbox look, because these are settings made on another Mac.

### Part 6: Settings (after #252 merges)

1. First, with no word changed: `SettingLine` gets a stored `showsTick: Bool`, set where the line is made, instead of
   matching "Saved." (`SettingsPage.swift:39`). Every place that makes one passes it: `SettingsRunner.swift:36,64,70,81`
   and `SettingsPage.swift:370,432`.
2. `howSaved` and `removeMacMoshHelp` go, and the views that draw them (`SettingsPageView.swift:56,301`), if question 3
   says so.
3. Under question 1 (a), `pickLine`, `connectionLine` and `predictionLine` stop drawing as lines (`:159,238,255`) and
   become a `.help` tag. Whether macOS shows a help tag on each radio button of a SwiftUI radio group, or on a plain
   `Text`, is unverified. So the tag goes on the group's label, `SettingLabel`, which gains an identifier it does not
   have today (`SettingsPageView.swift:355-364`): `settings.thisMac.terminal.label`, `settings.<id>.connection.label`
   and `settings.<id>.prediction.label`. CI reads each with `wax help` (windowtool's `help`,
   `scripts/ci/windowtool.swift:277-281`). If CI finds no `AXHelp` on the label, the tag moves to the radio group,
   whose identifiers CI already clicks (`settings.attic.connection`, `drive-window.sh:3011`), and CI reads it there.
   Under question 1 (b), each line keeps a short visible form: the requirement ("Needs mosh on both Macs.", "Needs
   iTerm2.", `SettingsPage.swift:117-122`) and the live pick, written beside the group and not in the radio title,
   which CI clicks by "Pick for me" (`drive-window.sh:3007`).
4. `keyFileHelp` becomes the key file field's example text.
5. Under row S14 (a), `saved(_:_:)` gives no words, and the tick shows alone. Then:
   - the tick gets `.accessibilityLabel` from `SettingsWords.savedWord` (a Kit word, as every word is) and the line's
     identifier, instead of being hidden (`SettingsPageView.swift:461-471`), so VoiceOver and CI find it;
   - `under(.projectsFolder)` returns the "Not set. …" line whenever the saved folder is empty, even right after a
     save (today the saved line wins, `SettingsPage.swift:429-434`), so clearing the folder still says what it means;
   - `notices` keeps only problem lines (`isProblem`), so a Mac that left the list never draws an empty red text
     (`SettingsPage.swift:338-339`).

### Part 7: the Mac's page (each bullet only if its row or question says so)

- Row P6 (a): the page's hint drops the sentences that start a `macmosh` command. The filter matches the command's
  form exactly, a sentence that starts "Run: macmosh " or contains "run: macmosh ", not any "macmosh "
  (`DeskFormat.swift:22`), so "MacMosh can't use ~/macmosh keys/id." stays. A hint that filters to nothing is nil,
  never "", so "Run: macmosh pair attic" leaves no empty line. `DeskFormat.notReady(for: .window)` uses the same
  helper, which fixes the same key-path case there. `StatusFormat.hint` itself does not change, so the terminal, the
  checklist and `PowerFlow` print what they print today (`Setup/Checklist.swift:293,324`;
  `Setup/PowerFlow.swift:33,42,48`). Tests: each `notSetUp` hint, and a key file path that holds "macmosh ".
- Row P7: `WorkhorseBlock.waitingForDeskServerHint` (`:53`) becomes nil under (a) or gets (b)'s words. Only the window
  uses it.
- Row P9 (a): the home line shows on the page only when it says "no". The menu's submenu keeps it.
- Question 2, the success line. Under (a) a done action clears its slot instead of filling it: a new
  `MenuRefresher.clearWindowAction(id:)` sets `results[id]` and `resultKinds[id]` to nil and clears `notice`, because
  skipping `finishWindowAction` would leave an earlier failure in `results[id]` and in the notice, now stale.
  `.newDeskFromRepository` keeps its line (row P14). When opening the new desk's tab leaves a notice
  (`WindowActionRunner.swift:419-421`; for example "macOS hasn't let MacMosh control iTerm2. …"), that notice alone
  becomes the line, with the kind the open reported, so a desk that was made but could not open still says why. Under
  (b) the menu's notice keeps the success words and the page's slot is cleared. Failures and "didn't hear back" keep
  their line. Tests: an earlier failure then a success clears the slot and the notice; a Make desk whose open fails
  still shows the open's message.
- Question 3, the ended row: `BoardButton` gains `help: String?`, and `ButtonRow` draws `.help` when it is set
  (`MainWindow.swift:425-440`), one place for every board button. `EndedRow` puts `keptMeans` on Start again and keep
  it as that button's help; `keepHelp`, `keepLine` and the `ViewThatFits` that places the line go
  (`WorkhorsePageView.swift:214-245`), and the row draws one button line. CI reads the tag with `wax help` on the
  button's identifier (`WindowMarks.button`).

### Part 8: the sample names (only if question 5 says so)

Two samples carry the old word (Constraints, rule 2).

- The long name, "Workhorse-in-the-attic-by-the-window" (36 characters, there to be "a name too long for its row",
  `SampleWindow.swift:36`), becomes "Annex-in-the-attic-by-the-big-window", also 36 characters (counted with
  `python3 -I`). It starts with no other sample's name (Attic, Spare, Den, Loft, Shed, `SampleWindow.swift:70`), so the
  driver's `menu_line_page "Spare"` (`drive-window.sh:840,848`) cannot match it, and "Annex" is already its id
  (`:135`). The name is on `main` too (`main:Sources/MacMoshKit/Board/SampleWindow.swift:36,123`), so this rename can
  branch from `main` and does not wait for #252. Files that pin it: `SampleWindow.swift:36,135` (`main` `:36,123`),
  `Tests/MacMoshKitTests/WindowPageTests.swift:709,712`, `Tests/MacMoshKitTests/SampleWindowTests.swift:79`,
  `scripts/ci/drive-window.sh:76,906`, and the README's window pictures (`README.md:10`), taken again from CI. It is in
  none of the stored menu copies (`Tests/MacMoshKitTests/Fixtures/menu/`), so they are not re-recorded for it. A CI
  picture of the sidebar must show the new name cut short, as the old one is.
- `SampleMenu.main`, named "Workhorse" (`SampleMenu.swift:107`), is the wording design's choice 5. Its proposed new
  name is "Studio", the one that design suggested (`2026-11-27-remote-mac-wording-design.md:287`): Attic and Den already name other Macs in the sidebar sample (`SampleWindow.swift:70`;
  `drive-window.sh:899`). The wording design counts this rename at 2 source lines, about 48 test lines, about 32 CI
  lines, the README's alt text and pictures, and a re-record of the 3 stored menu copies (`:287`). Its identifier
  `workhorse` and `sidebar.workhorse` stay, being code. It waits for #252, because #252 changes the driver around it.

The pull request lists each changed line.

### What happens on failure

Nothing new can fail. The refusals are the ones the forms have today; only the grey lines go. If a person types a
bad value, the red line appears at once, as it does now. If the help tag does not show (an unverified risk), the
person loses an explanation, never a refusal.

### Older versions on the other machine

No change reaches the host script or the protocol, so a remote Mac on any script version behaves as today. The forms
keep their version gates: the first window's field is hidden below script 0.12.0 (`NewDeskForm.swift:256`), keep it
closed needs 0.5.0 (`:143`), and the ended row's keep button needs 0.5.0 (`EndedRow.swift:39-45`); its help tag goes and
comes with the button. The command line prints the same words, which the unchanged `StatusFormat` and `DeskFlow`
tests prove.

## How it is tested

MacMoshKitTests (unit tests, no second Mac):

- The stored word list and its re-recording (Part 2). Each word pull request changes the stored file, and its diff is
  the owner's line-by-line review.
- The source scan (Part 3).
- Form models: each line is nil while the value is fine, including an untouched form with an empty name, and holds
  the refusal when it is wrong. Part 4's three new tests (the first window's field shown with its line nil; an empty
  name after a typed `~` and after a folder of letters outside ASCII).
- Part 7's tests: the hint filter with each `notSetUp` hint and a key path holding "macmosh "; a success after a
  failure clears the slot and the notice; a Make desk whose open fails keeps the open's message.
- Part 6's tests: the tick's spoken label; "Not set. …" after the folder is cleared; no empty notice. These tests pin today's help lines: `NewDeskFormTests.swift:34-35,221,226`,
  `FirstWindowTests.swift:80`, `SettingsPageTests.swift:155-156`, `WindowPageTests.swift:781,797`.
- For every removed help line, a typed bad value still gives its refusal:
  - "my desk" gives "A desk name uses letters, digits, - and _ only, up to 64 characters.";
  - "-x" gives "A desk name can't start with -.";
  - a command with a tab gives "A command to start can't contain a tab or a new line.";
  - a window name " vim" gives `WindowName.problem`'s sentence;
  - a key file "key" gives "Type a full path, starting with / or with ~.".
- `showsTick` as a Bool, tested before any "Saved." word changes.
- Unchanged on purpose, as proof: `MenuStoredCopyTests` (the menu did not change, except Part 8's re-record), the
  `StatusFormat.text` and `DeskFlow` tests (the terminal did not change), `ButtonRulesTests`.
- Every focused run adds `AppBundleTests` and `ReleaseScriptRulesTests` (MacMoshHostTests).

GitHub's runners (`scripts/ci/drive-window.sh`, `drive-menu.sh`):

Every driver check that reads words this draft changes, at 7a25991, and what it becomes. "gone" is a `gone_id` check;
"tag" reads the help tag with `wax help` (`windowtool.swift:277-281`), as `drive-window.sh:983` does. The form lines
keep their `.help` identifier suffix (Part 4).

| `drive-window.sh` | Reads today | Becomes |
|---|---|---|
| `:1286-1287` | Add a Mac's two step sentences | the two names alone, "Remote Login" and "Screen Sharing" |
| `:1563-1575` | "Choose a folder first." beside Make desk | under question 3 (a): gone for `form.make.reason`, plus Make desk off |
| `:1597-1601`, `:1623-1625` | `form.make.reason` gone after a folder, and not shown for a taken name | stay; they pass while the reason is gone |
| `:1616`, `:1632-1638`, `:1652` | a refusal under the name and the path, and the path's line gone once empty | stay: refusals |
| `:1978`, `:2002`, `:2021` | the first window's grey help, empty and with a good name | gone for `form.firstWindowName.help`, with `form.firstWindowName` still found |
| `:2011-2012` | the first window's refusal | stays |
| `:2477-2478` | the window-name rule under Name a window | gone for `form.windowName.help` |
| `:2493` | "A window name can't start with -." | stays |
| `:1878`, `:1912`, `:1945`, `:2037`, `:2099`, `:2519`, `:2546`, `:2725`, `:2745` | the success lines of Make desk, Rename, Remove, Name, Start again | under question 2 (a): `page.result` gone, plus the row check each step already makes |
| `:2223-2224` | Clone's line | stays (row P14) |
| `:2679-2680` | `ended.recipes.keepHelp` | under question 3 (a): tag on Start again and keep it's button |
| `:2935-2936` | "Each change is saved as you make it." | under question 3 (a): gone for `settings.howSaved` |
| `:2937-2938` and the box check after it | Remove MacMosh's grey line | under question 3 (a): gone for `settings.attic.remove.about`; the box check keeps only the button's place |
| `:2958-2959` | "Pick for me opens …" | under question 1 (a): tag on `settings.thisMac.terminal.label` |
| `:3012-3013` | the Tabs connection's sentence | under question 1 (a): tag on `settings.attic.connection.label` |
| `:3008`, `:3022`, `:3028`, `:3057`, `:3060-3061`, `:3095-3096` | the six "Saved. …" lines | under row S14 (a): the tick's identifier is found and reads "Saved"; `settings_step` already checks the setting's log line (`:2864-2870`). `:3060-3061`, after the folder is cleared, reads "Not set. New desk has no folders to list until it is." instead (Part 6 step 5) |
| `:2956-2957` | "Not set. New desk has no folders to list until it is." | stays |
| `:1313-1318` | `settings.none` found | stays; row S16 changes its words only |

- Pictures of every changed screen, before and after, for the owner. #224 is done only when he has seen them.

Only a person at a Mac can check:

- Whether the example text and the help tags read well, and whether a help tag shows on hover where it should.
- How VoiceOver reads a prompt and a help tag. Unverified; the old words are not kept as hidden hints unless the owner
  asks.
- The feel of a sheet that grows by one line when a refusal appears.

## The work

Each pull request has its own child issue of #224 and says "Part of #N" for it.

| # | Task | Size | Before the owner decides? | Branch |
|---|---|---|---|---|
| 1 | Put the ledger into `docs/superpowers/specs` as a design document | S | yes | `main` |
| 2 | The stored word list and its recorder, no word changed | M | yes | `main`; merged after #252, or #252 re-records |
| 3 | The source scan (exemptions by file and literal) | S | yes | after #252, so the scan sees #252's views |
| 4 | `showsTick` as a Bool | S | yes | after #252 |
| 5 | The sample renames (Part 8) | S | no: question 5 | the long name from `main`; "Workhorse" after #252 |
| 6 | CI pictures of today's screens, for the sketches: a manual run of the `Menu pictures` workflow (`.github/workflows/menu-pictures.yml`, `workflow_dispatch` at `:81`), which runs `drive-window.sh`, once on `main` and once on `feat/241-regular-app` | S | yes | none (no change; task 2's pull request touches only `Tests/`, outside the workflow's `pull_request` paths, `:71-80`) |
| 7 | Forms: New desk and Name a window (Part 4), driver checks | M | no: questions 1 and 3; rows N3, N6, N8, N12 | `main` |
| 8 | Add a Mac (Part 5) | S | no: rows A2 to A5 | `main`; under row A5 (b), after task 10 adds `BoardButton.help` |
| 9 | Settings (Part 6), driver checks | M | no: questions 1 and 3; row S14 | after #252 |
| 10 | The Mac's page and the ended row (Part 7) | M | no: questions 2 and 3; rows P3, P6, P7, P9, P18, P20 | `main` |
| 11 | Controls (question 4): pop-ups where he chooses them, with the driver's `click_radio` steps and `menu opened` counts changed to match | M | no: question 4 | after #252 |
| 12 | File the child issue for the shared words (P1, P6 to P11, M4, M7, the button case) | S | no: rows P1 and P6 to P11 | none |
| 13 | Write each screen's count before and after on #224, with the pictures | S | after 7 to 11 | none |

Tasks 7, 8 and 10 touch no file of #252 except `drive-window.sh`, in other parts of it. Whichever merges second
rebases.

## Questions for the owner

Five questions that cut across screens, most important first. Smaller choices sit in their ledger rows and are listed
after them.

1. Where does an explanation go when it leaves the screen?
   - (a) Grey example text in fields; a help tag on Settings' labels for the Terminal, Connection and Typing prediction
     sentences, the requirements ("Needs mosh on both Macs.", "Needs iTerm2.") and the live Pick for me result ("On
     this Mac that is iTerm2.") included. Recommended: no words in the normal case.
   - (b) As (a), but the requirements and the live pick stay visible in a short form beside the group, because a
     hover tag hides them from a person who does not hover.
   - (c) Example text in fields; the Settings sentences are dropped.
   - (d) One short line each.
2. What shows after a desk action works ("Created the desk website on Attic.")?
   - (a) Nothing in the window or the menu; the new row is the proof. Clone keeps "… The clone is running in it."
     (row P14), and a tab that could not open still says why. Recommended.
   - (b) Nothing in the window; the menu's notice keeps it.
   - (c) As (a), and Clone's line goes too.
   - (d) As today.
3. Four lines you approved earlier (look design, section 7) describe the normal case ("Each change is saved as you make it.", "Opens a terminal
   tab that lists what goes and asks first.", "Kept: the desk stays, closed, when its last shell exits.", "Choose a
   folder first."). Remove them?
   - (a) Remove all four; "Kept: …" becomes its button's help tag. Recommended.
   - (b) Remove all but the Remove MacMosh line.
   - (c) Keep all four.
4. Which control for a choice of several things (#224 item 4)? Today Terminal (3 choices), Connection (3), Typing
   prediction (4, `SettingsPage.swift:92-101`) and When its last shell exits (2) are radio groups. The 1 December
   amendment allows a pop-up (`docs/superpowers/specs/2026-11-23-main-window-design.md:439`). A pop-up adds
   `menu opened` lines that some drives count, and changes the driver's `click_radio` steps (task 11).
   - (a) Pop-ups for every choice of three or more; When its last shell exits stays a radio pair. Recommended, as
     Clone Repository already does (#218).
   - (b) A pop-up for Typing prediction only.
   - (c) Radio groups stay, and the window's control rule stands as written.
5. Rename the two sample Macs that show "Workhorse" in CI pictures and the README (the wording design's choice 5,
   Part 8)?
   - (a) Both, in one pull request after #252: "Studio" and "Annex-in-the-attic-by-the-big-window", with new README
     window pictures and the stored menu copies re-recorded. Recommended.
   - (b) Only the long one, from `main` now.
   - (c) Neither.

Choices in the ledger rows, each ticked in its row:

- P1: the state's words (child issue); P3: "Checked 14:02"; P18: "Ready · 6 desks" in the sidebar.
- P6, P7, P9: the page's command hints, the desk-server sentence, the home line.
- P20: the old word inside the file name "workhorses.json" on the list-problem page.
- A5: Add a Mac's closing line about the terminal tab and the password.
- N6, N8: descriptive example text or a value as the example.
- N12: Clone's short refusals for New desk, Rename and Name a window.
- S14: what shows after a Settings change.

Defaults this draft takes unless the owner says otherwise:

- #224 stays open until the child issue for the shared words is done, because its "Done when" names every screen
  (#224). He may instead close it when tasks 7 to 11 land and track the child issue alone.

## Sources

No outside fact decides anything here. The design leans on these, each marked as it stands. Each Apple page was read
on 14 December 2026.

- SwiftUI `TextField` prompt. Apple, `init(text:prompt:label:)`, the `prompt` parameter: "A `Text` representing the
  prompt of the text field which provides users with guidance on what to type into the text field."
  https://developer.apple.com/documentation/swiftui/textfield/init(text:prompt:label:). The repository quotes it at
  `Sources/MacMoshApp/Window/DeskForms.swift:405-407` and `RepositoryDeskSheet.swift:13-15`.
- SwiftUI picker styles. Apple, `PickerStyle.automatic`: "On macOS, the default is a pop-up button."
  `PickerStyle.menu`: "A picker style that presents the options as a menu when the user presses a button, or as a
  submenu when nested within a larger menu." `PickerStyle.radioGroup`: "A picker style that presents the options as a
  group of radio buttons." https://developer.apple.com/documentation/swiftui/pickerstyle/automatic,
  https://developer.apple.com/documentation/swiftui/pickerstyle/menu and
  https://developer.apple.com/documentation/swiftui/pickerstyle/radiogroup. The repository quotes them at `SettingsPageView.swift:8-15` and
  `docs/superpowers/specs/2026-11-23-main-window-design.md:439`.
- SwiftUI help tags. Apple, `help(_:)`: "Adding help to a view configures the view’s accessibility hint and its help
  tag (also called a tooltip) in macOS or visionOS." https://developer.apple.com/documentation/swiftui/view/help(_:).
- Menu marks on macOS 27. The evidence is a run, not Apple's note: the look/7-trial run on GitHub's macOS 27 runner
  showed the marks hidden with the default label style and shown with `.titleAndIcon` in an app built with the
  macOS 27 SDK (#200 comment 2). Apple's macOS 27 release notes, SwiftUI, say: "By default,
  SwiftUI now hides all menu item symbol images in most contexts, while non-symbol images remain visible." and "Use
  the labelStyle(_:) view modifier with the .titleAndIcon style to indicate that a menu item Label’s icon should
  always be shown". The marks are `NSImage`s from `MenuMarkImage`, not SF Symbols (`Sources/MacMoshApp/MenuContent.swift:185-186,193`),
  so the note alone would say they stay visible; the run says otherwise. Why they differ is unverified.
  https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes.
- Where macOS keeps Remote Login and Screen Sharing ("System Settings > General > Sharing"): unverified, carried over
  from today's words (`Sources/MacMoshKit/Board/WindowPage.swift:592`). No Apple page was read for it.
- Whether macOS shows a help tag on a plain `Text`, such as a Settings label: unverified; Part 6 step 3 gives CI's
  fallback.
- Whether macOS shows a `.help` tag on one radio button of a SwiftUI radio group: unverified.
- How VoiceOver reads a field's prompt and a help tag: unverified. Apple's `help(_:)` page says only that the
  modifier sets the view's accessibility hint as well as its help tag.
- Which button case Apple's guidelines expect ("Check now" or "Check Now"): unverified; left to the child issue.
- Whether a Mac set to Tabs, on a Mac that opens tabs in Terminal, falls back to Mosh with its saved prediction
  (`SettingsPage.swift:87-88`; `Connect/ConnectPlanner.swift:69`): plausible, not traced. It is why this draft does
  not disable prediction outside Mosh.
