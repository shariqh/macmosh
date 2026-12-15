# Clone Repository into a folder that is already there: design

Written on 14 December 2026. Not planned, 15 December 2026: when the folder already exists, the person chooses another name, as today. Use Folder is not built.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C and takes
parts from the others. Tasks 1 to 6 are one PR, "Part of #218".

Issue: #218. This adds to phase 1, which shipped in #222 and is designed in
`docs/superpowers/specs/2026-11-30-desk-from-repository-design.md` (called "the phase 1 design" below).

## Why

The issue body ends its sketch with one step that was never built: "Then MacMosh clones the repository on that Mac,
makes the desk in the new folder and opens it. If the folder already holds that repository, it makes the desk there
and clones nothing."

Today the remote Mac's script refuses a folder that is already there with exit 8 (`host/macmosh-host:814-818`). The
form shows `That folder already exists.` under Folder (`Sources/MacMoshKit/Board/RepositoryDeskForm.swift:66`, `:281`).
The person then has to close the form, open `New desk…`, and type the folder and the name again. The phase 1 design
tells them to do exactly that (phase 1 design, section 0, "If something's off", first bullet).

Two more things in the issue are still open. Issue point 2 asks what the person sees when the remote Mac has no
access, and point 3 asks what happens when the clone stops halfway or the disk is full. Comment 2 (3 December 2026)
adds that nobody has used the form against a real remote Mac, or with a repository that needs the remote Mac's saved
sign-in. This PR answers only part of that; see "Still open after this PR" below.

Phase 2, in the owner's words of 30 November 2026: "connect to a repository or a Git account, let's say GitHub for
now, and then pull the repositories for them as a phase two to that ticket." (issue #218, comment 1). It has no design yet, and this draft does
not give it one.

## What the person gets

When Clone stops because the folder is already there, the form offers one way on: make the desk in that folder and
clone nothing. The person decides whether the folder is the right one. MacMosh does not look inside it.

After Clone, when the folder is there (recommended layout, questions 2 and 3):

```
 Clone Repository
 Repository  [git@example.com:alex/garden.git          ]
 Mac         [Attic ▾]
 Folder      [~/Development/garden                     ]
             That folder already exists.
 Name        [garden                                   ]
             [x] Open in a tab
                                      (Cancel) (Use Folder)
```

- `Use Folder` is the default button, at the right, in Clone's place. Return presses it (question 2). A button marked
  `.keyboardShortcut(.defaultAction)` is pressed by its shortcut, per Apple's `keyboardShortcut(_:)` and
  `KeyboardShortcut.defaultAction` pages as quoted, with their addresses, in
  `docs/superpowers/plans/2026-11-26-look-step-4.md:49` (read 26 November 2026). That Return presses the default button
  of a `LookButtonStyle` sheet is shown by the picture runs' checks that press it (same plan, `:58`), and for this sheet
  by the check "Clone sends the exact arguments" after a Return (`scripts/ci/drive-window.sh:1902-1907`).
- Changing the address, picking a Mac in the pop-up (even the same one) or changing the folder takes the red line away,
  and the button reads `Clone` again.
- Changing only the name keeps the line and `Use Folder`. A name that breaks the name rule, or is taken, turns
  `Use Folder` off until the name is fixed, as it turns Clone off today.
- While the desk is made, the button reads `Making…`, not `Cloning…`, because nothing is cloned.
- Then the sheet closes, the page says `Created the desk garden on Attic.` (the same line `New desk…` gives,
  `Sources/MacMoshKit/Format/DeskFormat.swift:186`), and a tab opens in that folder if `Open in a tab` is ticked.

If something goes wrong after `Use Folder`, one line shows under the buttons, as for any other failure of this form
(`RepositoryDeskSheet.swift:80-82`). It is the bare reason:

```
 Attic didn't accept the name or the folder. The folder must exist on Attic.
```

The red line under Folder goes at the same time and `Clone` is back (see "What happens on failure"). Unlike a Clone
refusal, a failed `Use Folder` is also said on the Mac's page and in the menu's notice, with the desk named:
`The desk garden wasn't made. Attic didn't accept the name or the folder. The folder must exist on Attic.` That is what
`New desk…` does with a failure today (`WindowActionRunner.swift:400`).

Nothing changes in the menu or the `macmosh` command. The command's exit-8 sentence already prints the
`macmosh desk new … --folder` command that does the same thing (`DeskFormat.swift:140-143`). The window's exit-8
sentence, which still says "use New desk…" (`DeskFormat.swift:142`), is also left as it is: the sheet drops that reason
(`case .refused(let refusal, _)`, `RepositoryDeskSheet.swift:155`) and the page says nothing for exit 8, so no one sees
it. Its two tests (`RepositoryDeskFlowTests.swift:71`, `RepositoryDeskRunnerTests.swift:202`) do not change.

### Still open after this PR

- No access on the remote Mac (issue point 2) and a full disk (issue point 3) get only git's own words in the first
  window and the retry line `MacMosh: this window is in … To try again, run: git clone …`
  (`host/macmosh-host:1846-1847`). Nothing here changes that, and no test covers it. The sitting looks at both.
- Whether real git asks for a password in the first window, and what it leaves behind when cut off, stay unverified
  until the sitting. The two host tests below use a stand-in git.
- The PR description says these three are not answered, and issue #218 stays open for them and for phase 2.

## Goals, non-goals and anti-goals

**Goals**

- After exit 8, one standard button makes the desk in that folder and clones nothing.
- Neither Clone nor `Use Folder` can be pressed again into the same refusal or failure without a change in the form.
- No change to the host script, so no remote Mac needs an update.
- Two hermetic host tests that answer what the phase 1 design left open: a program in the first window can ask and be
  answered, and a desk whose clone was cut off part-way comes back in the half-made folder.

**Non-goals** (unchanged from the phase 1 design, section 2 and section 13)

- Noticing that a folder already holds the same repository. This stays a non-goal: the person decides, and MacMosh
  detects nothing.
- Phase 2: a GitHub account and a list of its repositories.
- Choosing a branch, a shallow clone, submodules.
- The app learning whether the clone worked.
- A live "folder is already there" check while typing (phase 1 design, section 13, point 4).

**Anti-goals** (unchanged)

- MacMosh never holds, saves or logs a password, a token or the address. This path does not send the address at all.
- No new words in the normal case. The new button shows only while something is wrong.
- No new line in the menu, no new log kind, and no file that PR #252 changes.

## Constraints

- **No third-party dependencies.** Nothing here needs one.
- **Fewer words, standard controls.** The owner's rule of 1 December 2026: "generally fine but way too wordy and treats
  users as dumb. follow more of what we see as \"standard\" in today's apps" (phase 1 design, line 3).
- **The approved non-goal** "noticing that a folder already holds the same repository" (phase 1 design, `:48` and
  `:249`). This draft keeps it.
- **The phase 1 design's own advice** for exit 8: "pick another folder, or close the form and use `New desk…`"
  (phase 1 design, section 0). This draft replaces that advice in the form, so section 0 needs an amendment.
- **A pop-up only where a person picks one of several things** (main window design,
  `docs/superpowers/specs/2026-11-23-main-window-design.md:437`). Nothing here adds a pop-up.
- **The version floor.** The form lists only Macs whose script is at least `cloneNeeds = "0.14.0"`
  (`Sources/MacMoshKit/Host/DeskFlow.swift:467`). A plain desk with a named first window needs
  `firstWindowNameNeeds = "0.12.0"` (`DeskFlow.swift:464`). Every Mac the form lists already passes it.
- **PR #252 overlap.** `MainWindow.swift`, `MenuLog.swift`, `SampleWindow.swift`, `SampleWindowTests.swift` and
  `scripts/ci/drive-window.sh` are among the files PR #252 changes. This draft changes none of them. The picture of the
  new button waits for #252 to merge. `RepositoryDeskSheet.swift`, `DeskForms.swift`, `RepositoryDeskForm.swift`,
  `WindowActionRunner.swift` and `SampleForms.swift` are not in #252's list.
- **Tests never touch real data.** Every host test uses `HostHarness`'s temporary home and a stand-in git.
- **Outside facts.** No outside fact is needed for the core change. Return pressing the default button is sourced
  above. The points marked unverified are listed under "Sources".

## Approaches

Three approaches were weighed.

| | What the person gets | What it costs |
|---|---|---|
| **A. A button next to the red line** | `Use This Folder` beside `That folder already exists.`; no script change. | Clone stays on, so the person has two live buttons and one of them can only fail again. Inline buttons on a form row are less standard (unverified). No new tests for the issue's open points. |
| **B. The script checks the folder's origin, plus more** | MacMosh opens the folder by itself when its `.git/config` names the same address; a spinner and failure mark on the desk row; the form fills from the clipboard; phase 2 through `gh`. | Script 0.15.0, a new status record, a clipboard read that may raise a privacy prompt (unverified), a third-party tool for phase 2, six tasks over several PRs. The row mark goes against the approved non-goal "the app learning whether the clone worked". |
| **C. `Use Folder` in the button row, Clone off, plus two host tests** (recommended) | One way on after exit 8; no script change; two new hermetic proofs. | One small PR. The sheet itself is still checked only by a person or, after #252, by a picture. |

This draft takes C, with these changes and borrowings:

- **Changed:** the new request is not "`request` with clone nil" while `canMake` is off during the refusal. Since
  `request` is `guard canMake else { return nil }` (`RepositoryDeskForm.swift:319-320`), that request would always be
  nil. Here `canMake` and `request` keep their meaning, and a new `canClone` turns Clone off.
- **Changed:** the new action must not clear the refusal before it copies the form. Today's `make()` calls
  `form.clearRefusal()` at `RepositoryDeskSheet.swift:148`, before `let sent = form` at `:150`. A copy made after that
  would have no refusal, so no use-folder request.
- **Kept:** the non-goal stays (see above).
- **Changed:** the primary button is at the right, in Clone's place, not at the left.
- **Changed:** not a second runner method that copies `newDeskFromRepository`, but one parameter on the existing
  method, as in A.
- **From A:** `Making…` while this desk is made, the `.newDesk` success line, a `FormMarks` entry, and a sitting at a
  real remote Mac.
- **From B, as later issues only:** the origin check and the row mark (see "The work", task 8).

## The design

### Parts and files

1. **`RepositoryDeskForm`** (`Sources/MacMoshKit/Board/RepositoryDeskForm.swift`)
   - `Words.useFolder = "Use Folder"` (the word is question 4). It is not added to `Words.shown`, because it shows only
     while something is wrong. So `theWordsWhenNothingIsWrongAreExactlyThese` does not change.
   - `Words.noFolderToUse = "That folder isn't there to use."`, the runner's answer when it is asked to use a folder
     with no folder refusal standing. The sheet never asks that, so no one should see it.
   - `canClone: Bool { canMake && refusal != .folderExists }`. `canMake`, `problems` and `request` are unchanged, so
     the existing assertion `f.canMake` right after `f.refuse(.folderExists)`
     (`Tests/MacMoshKitTests/RepositoryDeskFormTests.swift:252`) still holds. A new assertion there adds `!f.canClone`.
   - `useFolderRequest: NewDeskRequest?`, built from the fields directly, not from `request`:
     - nil unless `refusal == .folderExists` and `canMake`;
     - otherwise `NewDeskRequest(name: name, folder: sentFolder, reopen: true, keep: false, permanent: false,
       command: nil, firstWindow: .deskName, firstWindowAfterDesk: false, clone: nil)`. It is the same as `request` at
       `:321-322` except that `clone` is nil.
   - So a bad or taken name makes `useFolderRequest` nil while `refusal` stays `.folderExists`: the red line stays and
     `Use Folder` shows, off.
   - The refusal already clears where it should: `setAddress` (`:189`), `choose` (`:197`), `setFolder` (`:202`).
     `choose` clears any refusal for any Mac that can be chosen, the one already chosen included (`:194-197`). This
     draft keeps that, with no code change: picking the same Mac again takes `Use Folder` away, and Clone into the same
     folder gives exit 8 again. `setName` does not clear it (`:207-210`), which is right, because the folder did not
     change.
2. **`WindowActionRunner.newDeskFromRepository`** (`Sources/MacMoshKit/Board/WindowActionRunner.swift:201-225`) gets
   one parameter, `useFolder: Bool = false`. When it is true:
   - it sends `form.useFolderRequest` instead of `form.request`. When that is nil (no folder refusal, or a form that
     can't be sent), it returns `.failed(form.problems.first ?? RepositoryDeskForm.Words.noFolderToUse)` and sends
     nothing;
   - it logs `MenuLog.windowAction(.newDesk, ok:)`, so the log reads `window action: newDesk ok|failed`;
   - it reports failure through the runner's private `failed(.newDesk, …)`, as `newDesk` does (`:174-176`). That hands
     `DeskFormat.windowFailed(.newDesk, …)` (`The desk garden wasn't made. <reason>`) to
     `refresher.finishWindowAction` for the page's result line and the menu's notice (`:400`), and returns
     `.failed(why)` with the bare reason (`:402`), which `newDeskFromRepository` passes on as it does today
     (`:217-219`). A timeout gives the unsure line instead (`:390-397`);
   - it reports success with `DeskFormat.windowDone(.newDesk, …)`, so the line is `Created the desk garden on Attic.`
     and never claims a clone is running;
   - it never returns `.refused`: only the clone branch of `DeskFlow.newDesk` sets a refusal (`DeskFlow.swift:245-246`);
   - the `making` guard (`:204`), the re-read of the chosen Mac's check (`:208`) and the follow-up and tab (`:222-223`)
     are unchanged.
   - It uses the existing `.newDesk` kind because of the anti-goal "no new log kind" and to reuse
     `windowDone(.newDesk)`. A new kind would add a case to `WindowActionKind` (`WindowActionRunner.swift:6-7`) and arms
     in its `progress` (`:10-20`) and in `DeskFormat.windowDone`, `windowFailed` and `windowUnsure` (`:184`, `:200`,
     `:213`). `MenuLog.swift` is not touched either way: it formats `kind.rawValue` (`MenuLog.swift:26-27`).
3. **`RepositoryDeskSheet`** (`Sources/MacMoshApp/Window/RepositoryDeskSheet.swift`)
   - `make()` guards on `form.canClone` instead of `form.canMake` (`:146`).
   - The right-hand button is an if/else on `form.refusal == .folderExists`, so only one of the two is shown and only
     the shown one carries `.keyboardShortcut(.defaultAction)` (subject to question 2):
     - true: `Use Folder`, label `making ? NewDeskForm.Words.making : RepositoryDeskForm.Words.useFolder`
       ("Making…", `NewDeskForm.swift:67`), `.disabled(form.useFolderRequest == nil || making)`, identifier
       `FormMarks.useFolder`;
     - false: Clone as today (`:76-80`), with `.disabled(!form.canClone || making)`.
     - Both use `LookButtonStyle(kind: FormButton.makeDesk.kind)`.
   - `useFolder()`, in this order: `guard form.useFolderRequest != nil, !making, let to = form.chosen else { return }`;
     `failure = nil`; `sentTo = to`; `let sent = form` (no `clearRefusal()` first); then a `Task` that switches on
     `await forms.newDeskFromRepository(sent, useFolder: true)`: `.done` → `close(to)`; `.failed(let why)` →
     `failure = why` and `form.clearRefusal()`; `.refused(let refusal, _)` → `form.refuse(refusal)` as `make()` does,
     though the runner never returns it on this path.
   - Setting `sentTo` is what makes `making` true (`:26`), so the form and Cancel are disabled and the label reads
     `Making…` while the desk is made.
   - No extra `@State` flag: while `Use Folder` runs the refusal stands, so the Use Folder button is the one shown
     (`Making…`); while Clone runs `make()` has cleared it, so Clone is shown (`Cloning…`).
   - After any failure of `Use Folder` the refusal is cleared, so the red line goes and Clone is back. The sheet gets
     only the bare sentence and cannot tell exit 6 from exit 7 without matching words. For a taken name this costs one
     press: after the name is changed, Clone gives exit 8 again and `Use Folder` comes back.
4. **`FormMarks`** (`Sources/MacMoshApp/Window/DeskForms.swift:480-487`): `useFolder = "form.repository.useFolder"`.
5. **The phase 1 design**, amended (not rewritten):
   - section 0, "If something's off": the exit-8 bullet says to press `Use Folder`, or pick another folder;
   - section 5, the Folder row: the button that shows with the line. The exit-8 sentence quoted there (line 100) stays,
     with a note that the sheet never shows it;
   - section 11: the new form, runner and host tests;
   - section 13, point 7: a later try into a half-made folder still gets exit 8, and `Use Folder` now opens the desk
     there; the new host test pins that the desk comes back in that folder after a restart.
   - The non-goal stays as written.

### Data

No new saved data. Nothing is written back as the Mac's projects folder. The desk's line in `desks.tsv` is the one a
plain `New desk…` writes: the folder, no command.

### What the script does

Nothing new. The plain `desk-new` path accepts a folder that exists and refuses one that does not with exit 6
(`host/macmosh-host:825-829`). The request takes DeskFlow's path without `--clone` (`DeskFlow.swift:134`). The argv is
built by `HostCommands.newDeskArguments` (`HostCommands.swift:66-73`): `desk-new <name> <folder> --reopen
--window-name <name>`, with the folder quoted once for the remote shell, and no address.

### What happens on failure

"Sheet" is the line under the buttons; "page" is the Mac's page result line, and the menu's notice says the same.

| Case | What the person sees |
|---|---|
| The folder was removed between exit 8 and `Use Folder` | Exit 6. Sheet: `Attic didn't accept the name or the folder. The folder must exist on Attic.` (`DeskFormat.swift:53`). Page: `The desk garden wasn't made.` followed by that sentence (`windowFailed`, `:202`). The red line goes and Clone is back. |
| The path is a file, not a folder | Exit 8 from Clone (`[ -e ]`, `host/macmosh-host:814`), then exit 6 from `Use Folder`, as above. Clone again gives exit 8 again; the person has to change the folder. Each press shows a true line. |
| The folder holds a different repository, or a half-made clone | The desk opens there; nothing is cloned or deleted. This is what `New desk…` does with any folder today. |
| Someone takes the name in between | Exit 7. Sheet: `Attic already has a desk with that name. Pick another name.` (`DeskFormat.swift:43`). Page: `The desk garden wasn't made.` followed by that sentence. The red line goes and Clone is back. |
| No answer within the limit | The unsure line on the page and in the sheet (`WindowActionRunner.swift:390-397`). |
| The Mac stopped being Ready | `DeskFlow.gate` refuses before any ssh (`DeskFlow.swift:136`, `:410-411`). |
| A second press, or `Use Folder` while a Clone runs | The `making` guard refuses it (`WindowActionRunner.swift:204`), and the sheet is disabled while a desk is made (`RepositoryDeskSheet.swift:66`, `:72`). |
| The person changes the address, picks a Mac, or changes the folder | The refusal clears, `Use Folder` goes, and `Clone` is back. |
| The person types a bad or taken name | The red line stays; `Use Folder` shows, off, until the name is fixed. |

### Older and newer versions on the other machine

- **The remote Mac's script.** No change, no version bump, no new `HostScriptSource.swift`. A plain `desk-new` with
  `--window-name` needs 0.12.0, and the form lists only Macs at 0.14.0 or newer. So every script this app can reach
  takes the request.
- **An older app with a newer script.** Nothing in the script changed, so nothing differs.
- **The command line.** Unchanged.

## How it is tested

**MacMoshKitTests** (stand-in ssh, temporary paths; runs on every GitHub runner)

- `RepositoryDeskFormTests`
  - `useFolderRequest` is nil until `refuse(.folderExists)`, and then equals `request` with `clone == nil`.
  - `canClone` is false while that refusal stands, and `canMake` stays true (the line at `:252` passes as it is).
  - `useFolderRequest` goes back to nil after `setAddress`, `setFolder`, `choose` of another Mac, `choose` of the same
    Mac, and `clearRefusal()`, one test each; after `clearRefusal()` `canClone` is true again. (The existing `:256`
    checks only that `choose("shed")` clears a `.gitMissing` refusal; it does not cover `.folderExists`.)
  - `refuse(.folderExists)` then `setName("bad name")`: `useFolderRequest == nil`, `refusal == .folderExists` and
    `folderMessage == "That folder already exists."`, `canClone` false. A valid name again brings the request back.
  - It stays after a valid `setName`, and is nil after `refuse(.gitMissing)`.
  - `theWordsWhenNothingIsWrongAreExactlyThese` passes untouched.
- `RepositoryDeskRunnerTests` (the rig's form is `orchard`, as at `:111-116`; each test refuses it with
  `.folderExists` before the call, except where said)
  - With `useFolder: true`, one ssh call, and `ssh.calls.first?.argv.last ==
    "~/.macmosh/macmosh-host desk-new orchard '~/Development/orchard' --reopen --window-name orchard"`; the line
    contains neither `--clone` nor the address.
  - The log reads `window action: newDesk ok`, then `window action: newDesk failed` on a failure, never
    `newDeskFromRepository`, and never holds the address.
  - The result is `.done("Created the desk orchard on Attic.")`.
  - Exit 6: the result is `.failed("Attic didn't accept the name or the folder. The folder must exist on Attic.")`;
    after `idle()`, `rig.refresher.results["attic"] == "The desk orchard wasn't made. Attic didn't accept the name or
    the folder. The folder must exist on Attic."`, `resultKinds["attic"] == .failed`, and `notice` equals that result
    (as `WindowActionRunnerTests.swift:200-203` does for `newDesk`).
  - Exit 7: the same three checks with `Attic already has a desk with that name. Pick another name.`
  - `useFolder: true` on a form with no refusal: `.failed("That folder isn't there to use.")` and no ssh call.
  - The `making` guard refuses a second call.
  - Nothing is saved: the next form is the same as before (as `nothingIsSavedForTheNextForm` does for Clone).

**MacMoshHostTests** (real tmux, `HostHarness`'s temporary home, the existing `fakeGit` at `CloneDeskTests.swift:366`
and `waitShowing` at `:387`). The script runs the stand-in as `git clone -- <address> <folder>`
(`host/macmosh-host:1838`), so the folder is `$4`, as the existing stand-in at `CloneDeskTests.swift:512` shows. Every
wait has a deadline: `waitShowing` (90 seconds) or `waitFor(seconds:)` (`Support/HostHarness.swift:231`).

- `aProgramInTheFirstWindowCanAskAndBeAnswered`
  - Stand-in: `printf 'Password: '; read -r answer; printf '%s\n' "$answer" > "$HOME/answered"; mkdir -p "$4"; exit 0`.
    It reads the pane's terminal, which is its input: the script starts git with no redirection (`:1838`).
  - The test: `start`, then `desk-new garden ~/Development/garden --clone <address>` with exit 0; `waitShowing` until
    the screen of `garden` shows `Password:`; `send-keys -t <target> -l -- secret`, then `send-keys -t <target> Enter`
    (the form used at `ViewWindowTests.swift:31-32`).
  - Then: `waitShowing` until `answered` reads `secret\n`, and until the host log holds `first-window\tclone finished`
    (exit 0 is what writes it, `:1839-1842`); the pane is in `~/Development/garden`; `secret` is in neither the host
    log nor `desks.tsv`.
  - This proves only that the first window's terminal reaches the program. Whether real git asks there, and how it uses
    the keychain, stays unverified until the sitting.
- `aCloneCutOffPartWayComesBackInTheHalfMadeFolder`
  - Stand-in: `echo run >> "$HOME/git-runs"; echo $$ > "$HOME/git-pid"; mkdir -p "$4"; echo x > "$4/half"; exec sleep 60`.
    `exec` keeps the stand-in's process number and leaves no child shell behind; 60 seconds is the longest it can run.
  - The test: `start`, `desk-new garden ~/Development/garden --reopen --window-name garden --clone <address>` with exit
    0; `waitFor(seconds: 30)` until `half` is there; read `git-pid`; `kill-server`, then `start` (as
    `theCloneIsNotRunAgainAfterARestart` does at `:415-416`); `waitFor(seconds: 30)` until the session `garden` is back.
  - Then: the pane is in `~/Development/garden`; `half` is still there; `git-runs` holds exactly one line (no clone run
    again); and, within `waitFor(seconds: 10)`, the stand-in's process is gone, checked with `kill(pid, 0)` as
    `isRunning` does (`DeskLifeTests.swift:45`). Whether tmux's `kill-server` ends the pane's program is unverified; if
    that last check fails, it is a finding for the owner about comment 2's "nothing was left running", not a check to
    drop.
  - This pins phase 1 design section 13, point 7. A second `--clone` into that folder giving exit 8 is already covered
    by `aFolderThatIsThereIsExitEight` (`:210`). What real git leaves behind when cut off stays unverified.

**The local gate:** `scripts/check.sh`, and any focused run includes `AppBundleTests` and `ReleaseScriptRulesTests`.

**Pictures (after PR #252 merges).** `scripts/ci/drive-window.sh` already drives the form to `That folder already
exists.` and takes `repository-exists` (`:1885-1886`), with the address `git@example.com:alex/garden.git` and the folder
`~/Development/recipes`; the steps after it clear the folder and Clone `garden` (`:1890-1915`). The sample's stand-in
ssh answers a plain `desk-new` (no `--clone`) with exit 0 for any folder unless the window name is bad (6) or the name
is taken (7) (`SampleForms.swift:164-200`). So a `Use Folder` press at `:1886` would make the desk `garden` and close the
sheet, and the later Clone of `garden` would get exit 7. Task 7 therefore adds its steps after the existing Clone steps,
in a new pass of its own: open the form again, give `git@example.com:alex/recipes.git` (folder `~/Development/recipes`,
one of `SampleForms.folders`, `:18`; no sample desk is named `recipes`, `:107-113`), Clone, check that
`form.repository.useFolder` shows, take a picture, press it, and check the line `Created the desk recipes on Attic.`.

**Only a person at a Mac can check**

- The sheet itself: the button in Clone's place, Return, and `Making…`.
- A real remote Mac, with one repository that needs the remote Mac's saved sign-in (keychain) and one that uses an ssh
  key. Press Clone, then Clone again into the same folder, then `Use Folder`. This also closes comment 2's two "still
  not tried" items, and looks at what no access and a full disk show (see "Still open after this PR"). As in the
  owner's sittings rule (`docs/superpowers/plans/2026-11-19-macmosh-v1.md:670`), the agent runs and reads everything
  over ssh, and the owner gives only his eyes, his hands or a password.

## The work

| # | Task | Size | Before the owner decides? |
|---|---|---|---|
| 1 | Host test: a program in the first window can ask and be answered. | S | Yes: it changes no behaviour. |
| 2 | Host test: a clone cut off part-way comes back in the half-made folder after a restart. | M | Yes: it changes no behaviour. |
| 3 | Form: `canClone`, `useFolderRequest`, `Words.useFolder`, `Words.noFolderToUse`, with form tests. | S | After questions 1 and 4. |
| 4 | Runner: the `useFolder` parameter, with runner tests. | S | After question 1. |
| 5 | Sheet: the button in Clone's place, `useFolder()`, the `Making…` label, the `FormMarks` entry. | S | After questions 2 and 3. |
| 6 | Amend the phase 1 design (sections 0, 5, 11, 13). | S | After questions 1 to 4. |
| 7 | Follow-up PR after #252 merges: a new pass in `drive-window.sh` (see "Pictures") and the picture of the form after exit 8 with `Use Folder`. | M | After #252 merges. |
| 8 | Later issues, each with its own design, only if the owner wants them: the script checks the folder's origin by reading `<folder>/.git/config` without running git (script 0.15.0; the file's layout is an outside fact, unverified here); a clone-state mark on the desk row through a new status record, which older apps skip (`HostStatus.swift:245-246`). The second goes against the approved non-goal. | — | Question 5. |
| 9 | A sitting at a real remote Mac (see above), planned after this PR is built and before it merges; the owner picks the day. | M | Needs the owner. |

Tasks 1 to 6 are one PR, "Part of #218". Issue #218 stays open for phase 2 and for what is listed under "Still open
after this PR".

## Questions for the owner

1. **What may `Use Folder` open?** (a) Any folder that is there, no script change (recommended) · (b) Only a folder
   with `.git` in it (script 0.15.0, a new exit code) · (c) Only a folder whose origin matches the address (b's cost
   plus address matching).
2. **Does Return press `Use Folder`?** (a) Yes: it is the default button, and Return presses it (recommended: one key,
   like Clone; a desk made by mistake clones and deletes nothing, and Remove takes it away) · (b) No: it is a plain
   button, and Return does nothing while the red line shows (a second Return, or a mistyped folder, can't make a desk
   the person didn't choose, at the cost of a click).
3. **Where does the choice show?** (a) In Clone's place at the right while the line shows (recommended) · (b) A button
   beside the red line, Clone still on · (c) A third button in the row, Clone off.
4. **What does the button say?** (a) `Use Folder` (recommended) · (b) `Use This Folder` · (c) `Make Desk Here`.
5. **What happens to phase 2 and B's ideas?** (a) Phase 2 gets its own design issue; B's two ideas stay notes in this
   design (recommended) · (b) Also open issues for the origin check and the row mark now · (c) Design phase 2 next,
   under #218.

The recommended button place in question 3 rests on the default button sitting at the right of a macOS sheet, as
today's Clone does. That is a convention not checked against Apple's guidelines here: unverified.

## Sources

Every claim about MacMosh carries a `path:line` in the repository at commit 03ee659. One outside fact is relied on, with
its source:

- A button marked `.keyboardShortcut(.defaultAction)` is pressed by its shortcut: Apple, `keyboardShortcut(_:)` and
  `KeyboardShortcut.defaultAction` (macOS 11.0), quoted with their addresses in
  `docs/superpowers/plans/2026-11-26-look-step-4.md:49` (read 26 November 2026). That Return presses it in a
  `LookButtonStyle` sheet is shown by the picture runs' checks that press Return (same plan, `:58`;
  `scripts/ci/drive-window.sh:1902-1907` for this sheet).

These points are marked unverified instead of sourced:

- where macOS places a sheet's default button (question 3);
- whether inline buttons on a form row are less standard (approach A; the recommendation rests on A's other cost, two
  live buttons, one of which can only fail again);
- two points about approaches this draft does not take: whether a clipboard read raises a privacy prompt (approach
  B), and the layout of `.git/config` (task 8);
- whether tmux's `kill-server` ends the first window's program (the cut-off host test checks it);
- what real git leaves in a folder when a clone is cut off part-way, and whether real git asks for a password in the
  first window (both remain for the sitting).
