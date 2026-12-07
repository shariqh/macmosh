# The remote Mac's script updates by itself: design

Approved by the owner on 6 December 2026, as sketched. Issue #253. Built in pull request #256.

## 1. Why

MacMosh has two parts: the app on the Mac you sit at, and a script that the checklist puts on the remote Mac (`~/.macmosh/macmosh-host`). The in-app updater replaces only the app. The script is replaced only when the checklist runs again for that remote Mac, and nothing in the app says so. A fix that lives in the script (issues #243 and #244 are two) does not reach a person who only updates the app.

**Decided by the owner on 6 December 2026:** the app replaces an older script by itself, without a click. When that goes wrong, the app says that the script needs updating and how to do it. It should also be clearer that MacMosh has these two parts.

## 2. What a person sees

**When it works: nothing new.** After an app update, each remote Mac's script is replaced at the app's next check of that Mac, about 30 seconds after the Mac next answers. Desks stay open.

**When it fails.** Two places change, and both go back to normal once the script is current.

The menu, on that Mac's line, with the yellow triangle the menu already uses:

```
⚠ Attic · Needs an update
```

The Mac's page in the window, under its name, with the button that is already the last one on every page:

```
Attic                                        ● Ready
Couldn't update MacMosh's script on Attic.
[ Run the checklist… ]
```

The checklist is the "how": it replaces the script as it does today, and if it cannot, its line says why. The Mac stays Ready, because an older script still runs desks.

**The two parts, made visible.** Settings > About gains one line for each remote Mac under the app's version, and the README gains one sentence.

```
Version 1.1.1                         [ Check Now ]
Attic: script 0.14.2
Spare: script 0.13.1  ⚠
```

README, under First use: "MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date."

## 3. Goals, and what this is not

- An app update is enough for a script fix to arrive.
- No new setting, no question, no notification when it works.
- Not a change to what the script does, to the checklist, or to `macmosh prepare --fix`.
- It must never close a desk, never run `sudo`, and never replace a script that is newer than the app's.

## 4. What exists today

Read on `main` at d19aff0.

- **The app reads the script's version at every check.** The regular check runs `~/.macmosh/macmosh-host status` on each saved remote Mac about every 30 seconds (`MenuRefresher.runInBackground`, `PollSchedule.delay`, `StatusChecker.check`). The report's first line carries the script's version (`host/macmosh-host`, the `printf 'macmosh-host\t%s\t%s\n'` line; `HostStatus.parse` keeps it as `scriptVersion`).
- **Nothing compares it with the app's own script** outside the checklist. The window and the menu only switch single features off below fixed versions (for example Clone Repository below 0.14.0).
- **The checklist replaces an older script** with two ssh calls (`HostInstaller.install`). The first sends the script on standard input to `macmosh-host.new`, sets its mode and renames it over the old file. The second runs `macmosh-host install-agent`, which writes the login agent's file and reloads the agent with `launchctl bootout` and `bootstrap`.
- **The version rule is written** (`HostInstaller.decide`): an older script is replaced, the same version is kept, and a newer one is never replaced.
- **A new script reaches a running desk server by itself.** Every `status` call sets the server's hooks again; the script's comment says "The menu checks every 30 seconds, so a running server gets the hook soon after the script is updated". The copy fix (#244) uses the same place to add its setting to a server that is already running.

## 5. Approaches

**A. The copy only, at the regular check (chosen).** When a check reads a version older than the app's, the app makes the checklist's first call, and only that one. It was done by hand twice with desks running (`docs/build-log.md`, 25 November 2026: 0.11.0 to 0.12.0, then 0.12.0 to 0.13.0, "seven desks kept running"). The rename leaves a complete file in place at every moment (`man 2 rename`, macOS 27.3: "The rename() system call guarantees that an instance of new will always exist, even if the system should crash in the middle of the operation."). The login agent's file names the script by its path, so it keeps working with the new script.

**B. The checklist's whole fix, by itself.** Both calls, as `Finish setting up…` makes them. Not chosen: reloading the login agent while desks are running has never been observed. The one real run on record (`docs/sittings/sitting-1-results.md`) stopped the desk server first. An automatic step must not be the first to try it.

**C. Show that the script is older and let the person click.** The owner's second option on 6 December; not chosen.

## 6. Rules

1. **When.** After a regular check has read a remote Mac's report, the app compares the report's version with its own script's (`HostInstaller.decide`). On "replace" it sends the copy to the address that just answered. Nothing is sent to a Mac that did not answer, that has no script, or whose script is the same or newer.
2. **An older report format counts too.** If a later script changes the report's format, an older script's report is still read as far as its first line. The same rule replaces it, so a format change does not leave every remote Mac at "Needs setting up". (This design's call; no such change exists today.)
3. **The old script is kept** beside the new one as `~/.macmosh/macmosh-host.previous`, replaced at each update. The hand rollouts kept the old file the same way. A person who edited the script by hand can get it back.
4. **Success is read, not assumed.** The update counts as done when a later check reads the app's version. Until then the Mac counts as "updating".
5. **Failure.** The copy's ssh call fails or runs out of time, or the next check still reads the older version. The app then shows section 2's line and mark for that Mac, and tries again at each app start and every 10 minutes while the Mac answers. The line and the mark go away when a check reads the app's version.
6. **A newer script is left alone, and nothing is shown.** A second Mac with a newer app may use the same remote Mac. The older app keeps working, as today.
7. **Two apps at once.** If two Macs with different app versions update the same remote Mac in the same half minute, the older script can land last. The newer app's next check replaces it again, and the older app then leaves it alone (rule 6). The temporary file's name becomes unique to each call, so two copies cannot write into one file.
8. **The checklist is unchanged.** `Run the checklist…` and `macmosh prepare --fix` still make both calls, with the person watching.
9. **Words.** The only new words in the app are section 2's: `Needs an update`, `Couldn't update MacMosh's script on <name>.`, and `<name>: script <version>`.

## 7. Testing

- Unit tests with a stand-in ssh runner: each rule above, including "newer is left alone", "a Mac that did not answer gets nothing", the retry times, and that the agent call is never made.
- The picture runs on GitHub gain one sample with a failed update, so the menu line, the page and the About line are pictured in light and dark. The owner sees those pictures before the pull request merges.
- **The first real run is on the owner's Macs**, when he installs the release that carries this. His remote Mac has script 0.13.1 and running desks. Before that release I tell him what will happen and what to look at; the record of that run closes issue #253.

## 8. Left to the plan

The type and function names; where the "updating" and "failed" facts are held (in memory, per remote Mac, as the check results are today); the exact retry clock; the sample's name for the pictures.

## 9. Risks

1. **A desk's own long-running helper keeps the old script until it ends** (a kept desk's shell runs `macmosh-host keep`). The hand rollouts showed no harm, and the next desk uses the new script.
2. **The login agent's file is not rewritten.** If a later script needs a different agent file, that version's own design has to say how it gets there; the checklist still rewrites it.
3. **A hand-edited script with an older version number is replaced.** Rule 3 keeps a copy.
4. **Something on the remote Mac refuses the write** (a full disk, a folder that is not writable). That is the failure of rule 5, and the checklist's line then says why.

## Notes from planning (6 December 2026)

Faults found while planning and in the plan's independent check. The text above is as approved; where a note differs from it, the note and the plan (`docs/superpowers/plans/2026-12-06-remote-script-update.md`) say what is built.

1. **Rule 5 against rule 7 (lines 74 and 76).** Rule 5 calls it a failure when the next check still reads an older version; rule 7 says the newer app's next check replaces another app's older script again. Read together, the newer app would show the failure and wait 10 minutes. What is built: after a copy, the same older version read again is a failure; a different older version is sent again at once, once per update; after that, any older read is a failure, and an update within 10 minutes of a "done" is a failure too, so something that keeps putting an older script back cannot make the app copy at every check unseen. An older script that comes back more than 10 minutes after a done is updated again like any other, at most once per return, and nothing is shown, because that copy works. Carried by the plan's Ruling 7 and Task 3.
2. **"The rename leaves a complete file in place at every moment" (line 62)** is true of the rename, not of what is renamed. When the ssh call is cut off (the time limit, a dropped connection), the remote command goes on, `cat` sees the end of its input and exits 0, and a cut-off file would be renamed into place. What is built: the command checks the file's byte count against the script the app sends before it makes it executable and renames it. Carried by the plan's Ruling 2 and Task 2 (`ScriptUpdateCommandTests`). The checklist's own copy has the same fault; it is issue #254 (rule 8 keeps the checklist as it is).
3. **"The hand rollouts kept the old file the same way" (rule 3, line 72).** They kept it under names with the version in them, not as `macmosh-host.previous`. Nothing is built differently; the sentence is only inexact.
4. **Rules 3 and 7 against removal (lines 72 and 76).** The script's uninstall (`host/macmosh-host:2149-2155` since the copy fix, #251; `:2115-2121` before it) removes neither `macmosh-host.previous` nor a `macmosh-host.new-<16 hex>`, so `macmosh remove` would leave `~/.macmosh` behind and say it holds files MacMosh didn't put there. What is built: a small change to the script's uninstall, in its own pull request that raises the script to 0.14.3, merged before the version pull request of the release that carries this feature is opened. Carried by the plan's "What is not planned here" and Gate D.
5. **Rule 7's unique name against a file left at each failed try (line 76).** A copy that fails part way would leave one `macmosh-host.new-<16 hex>` per try, every 10 minutes. What is built: when any step fails, the command removes this call's own temporary file and exits 1; it never touches another call's file, so rule 7 holds. Carried by the plan's Ruling 2 and Task 2.
6. **Two copies at once and `.previous` (rule 3, line 72).** If two copies interleave, the second one's `ln -f` can run after the first one's rename, and `macmosh-host.previous` then holds the new script, not the old one. Accepted: the new script is in place either way. Rare between two apps. Not rare for a person who has saved the same remote Mac twice (for example once for each network): each saved entry orders its own copy in the same round, so the two copies run at once at every update, and `macmosh-host.previous` can then hold the new script. From the whole-branch review, 6 December 2026.
7. **The sketch's `Attic: script 0.14.2` (line 37)** was not a version that existed when the design was approved (the script was 0.14.1). The copy fix (#251) has since made the script 0.14.2, and the removal fix of note 4 is expected to make it 0.14.3. Only an example either way.
8. **The menu's line when the Mac's line already says something (section 2, rule 5).** The sketch shows `⚠ Attic · Needs an update` on the Mac's line, and that line holds one state. What is built: `Needs an update` shows on a Ready Mac whose line would otherwise be its name alone. A Ready Mac with sign-ins off keeps `Sign-ins off`; for it the failure shows on the Mac's page and in Settings > About. A Mac in any other state keeps that state's words, and its page keeps that state's own next step; for it the failure shows only as the mark on its line in Settings > About, until it is Ready again. Carried by the plan's Ruling 9. The owner sees this case named with the pictures, before the pull request merges.
9. **Removal started just after a copy is ordered (rule 1).** If a person starts `Remove MacMosh from this remote Mac…` in the second or two after a check has ordered a copy to that Mac, the copy's `mv` can put `macmosh-host` back after the removal took it away, and the removal then leaves `~/.macmosh` in place. Most likely right after an app update, when the first check orders the copies. Rare, and not closed in code: running the removal again takes the script away, and the app sends nothing to a remote Mac that has no script (rule 1). From the whole-branch review, 6 December 2026.

## A change after the final review (7 December 2026)

1. **The button under the failure line is `Finish setting up…`, not `Run the checklist…`** (section 2's sketch and the sentence under it, and rule 8). The sentence "The checklist is the "how": it replaces the script as it does today" is wrong about the app. `Run the checklist…` runs `macmosh prepare <id> --pause`, which only reports: for an older script it ends "Fix: macmosh prepare --fix does this." `Finish setting up…` runs `macmosh prepare <id> --fix --pause`, which replaces the script and loads the login agent again. The final review found this; the owner chose on 7 December 2026: `Finish setting up…` under the line, `Run the checklist…` still the last button of the page, no new words. The page:

   ```
   Attic                                        ● Ready
   Couldn't update MacMosh's script on Attic.
   [ Finish setting up… ]
   ```

2. **What that button does beyond the automatic copy.** It also loads the remote Mac's login agent again, which the automatic update leaves out (approach B of section 5, not chosen, because that reload has never been watched with desks running). By the script's code the agent starts the desk server only when none is running, and `man launchd.plist` says under `AbandonProcessGroup`: "When a job dies, launchd kills any remaining processes with the same process group ID as the job." That is a reading of the code and the manual, not an observation. The owner was told so with the choice: the first real run of the reload with desks open is the day an update fails on someone's Mac and they click the button, with the tab in front of them.
