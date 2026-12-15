# Mac App Store trial: a sandboxed MacMosh against a remote Mac

This sitting answers one question from issue #213: can a sandboxed copy of MacMosh, the kind the Mac App Store requires, still reach a remote Mac and open a desk on it? The issue names such a trial as the proof for a yes. The answer goes into [`../superpowers/specs/2026-12-14-mac-app-store-answer.md`](../superpowers/specs/2026-12-14-mac-app-store-answer.md).

**This sitting has not run.** It runs only after the owner answers questions 1, 3 and 4 of the design for #213 (listed at the end of the answer document). Until then every step below is a plan.

Nobody has followed this script yet.

Two Macs take part. The **remote Mac** runs the desks. The **Mac you sit at** runs the two trial copies of MacMosh. The agent runs and reads everything it can over ssh. The owner does only what needs eyes and hands: he answers the system prompts, types what a tab asks for in steps T2 and T6, and says what he sees. Nothing in the sitting asks for a password.

## What the trial is

Two copies of the same build of MacMosh, side by side on the Mac you sit at:

- **The control copy** is signed like the app that ships, with no sandbox. If a step fails on the control, the trial setup is wrong, not the sandbox.
- **The store copy** is signed with the App Sandbox turned on. If a step passes on the control and fails here, the sandbox stopped it.

Both are signed ad hoc, which means with no certificate at all. An ad hoc sandboxed copy may not behave exactly like one signed for the store; nobody has checked that, so a refusal here is written as "ad hoc trial: refused", never as a firm no.

A **canary** step (T0) checks that the sandbox was really in force. If it was not, every store result is void.

## What you will use

| Thing | What it is | Ours or theirs |
|---|---|---|
| `scripts/build-app.sh` | Builds `MacMosh.app` from this repository | Ours |
| `docs/sittings/app-store-trial/` | The three signing files for the trial (see the next table) | Ours |
| `codesign` | macOS's tool that signs an app and shows what it was signed with | macOS |
| `plutil` | macOS's tool that reads and edits property lists, such as an app's `Info.plist` | macOS |
| `shasum` | Prints a checksum of a file, so two copies can be compared | macOS |
| `ssh-keygen` | Makes an ssh key pair | macOS |
| `/usr/bin/log` | Reads the system log for a stretch of time | macOS |
| Console | Apple's app for reading the system log; it shows what the sandbox refused | macOS |
| `mkdir`, `cp`, `mv`, `find`, `diff`, `awk` | Shell tools that make a folder, copy, move, list files, compare two files line by line, and filter lines | macOS |

Write `/usr/bin/log`, not `log`. In zsh on the Mac this script was written on, plain `log` ran a shell command of the same name and failed.

## Which signing file goes where

A signing file (Apple calls it an entitlements file) lists what an app is allowed to do. The copy's main program and its bundled `macmosh` helper are signed one at a time, each with its own file.

| Copy | Main program (`Contents/MacOS/MacMosh`) | Helper (`Contents/Helpers/macmosh`) |
|---|---|---|
| Control | `App/MacMosh.entitlements`, the shipped file | `App/MacMosh.entitlements`, as the release does |
| Store, steps T1 to T5c | `store.entitlements` | `helper.entitlements` |
| Store, step T7 | `store-ssh.entitlements` | `helper.entitlements`, unchanged |

What each trial file holds:

- **`store.entitlements`**: the App Sandbox; outgoing network connections, for the app's own ssh; the Apple Events key the shipped app already has; and a temporary exception that lets the app send Apple events to Terminal (`com.apple.Terminal`) and iTerm2 (`com.googlecode.iterm2`). It has no incoming-network key, because the app itself never starts mosh: the helper in the terminal tab does.
- **`store-ssh.entitlements`**: the same, plus a read-only temporary exception for the folder `~/.ssh`, written `/.ssh/`. Read-only, because step T7 only reads a key and MacMosh never edits `~/.ssh`.
- **`helper.entitlements`**: exactly two keys, the App Sandbox and `com.apple.security.inherit`. Apple's rule for a tool inside a sandboxed app is that it carries these two App Sandbox keys and no other; with any other, the system stops the tool.

The two bundle identifiers were read on 14 December 2026 with `plutil -p` from each app's own `Info.plist` on the Mac this script was written on (Terminal 2.15 and iTerm2 3.7.9, macOS 27.3). Preparation step 2 reads them again on the Mac you sit at.

## Which key each copy uses

A **container** is the private folder macOS gives a sandboxed app. Apple's page says it is made "in `~/Library/Containers`" the first time the app starts. A **container home** means that the home folder the store copy sees is inside its container rather than the real `/Users/alex`. Whether that happens, and where inside the container MacMosh's files land, is what T1 finds out.

| Copy | Key | `authorized_keys` on the remote Mac |
|---|---|---|
| Control | The real `~/.ssh/macmosh_ed25519`, through the real list's paired entry | Nothing added, nothing removed |
| Store, if T1 shows a container home | A key the agent makes in the container's ssh folder (the path T1 shows) before T0 | Its one public line, added by the agent after a dated copy; removed at cleanup |
| Store, if T1 shows the real home | The real key, as the control | Nothing added, nothing removed |
| T0 canary | The canary key | Never installed |
| T7 | The real `macmosh_ed25519`, named by its full path in the entry's `identityFile` | Nothing added, nothing removed |

## Before the sitting (the agent, over ssh)

The real MacMosh is quit for the whole sitting. Before step 1 the agent checks that no process runs from `/Applications/MacMosh.app` (`ps -axo pid=,command=`). If one does, the owner quits it with `Quit MacMosh` in its menu.

The agent keeps a record of everything it runs and reads, with the time from `date`, in a folder in the home on the Mac you sit at, such as `/Users/alex/macmosh-storetrial-record/`, which it makes first with `mkdir -p`. The record holds real names and addresses, so it stays on that Mac. The results file in this repository uses placeholders.

1. **Build.** Use a clean MacMosh checkout on the Mac you sit at, at a named commit that has the folder `docs/sittings/app-store-trial/` (until this pull request merges, only its branch has it). Wait until no other build is running on that Mac, then run:

   ```
   scripts/build-app.sh --adhoc --into dist/storetrial
   ```

   You should see `dist/storetrial/MacMosh.app`. Copy it twice into a new shared folder:

   ```
   mkdir -p /Users/Shared/macmosh-storetrial
   cp -Rp dist/storetrial/MacMosh.app /Users/Shared/macmosh-storetrial/MacMosh-control.app
   cp -Rp dist/storetrial/MacMosh.app /Users/Shared/macmosh-storetrial/MacMosh-store.app
   ls /Users/Shared/macmosh-storetrial
   ```

   You should see `MacMosh-control.app` and `MacMosh-store.app`.

   Check each helper's full path, such as `/Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/Helpers/macmosh`. A terminal tab line accepts only the letters A to Z and a to z, the digits and `@ % + = : , . / _ -` (`Sources/MacMoshKit/Terminal/TabCommand.swift`, `isSafe`). Both paths above fit.

2. **Read the two bundle identifiers again**, on the Mac you sit at:

   ```
   plutil -p /System/Applications/Utilities/Terminal.app/Contents/Info.plist
   plutil -p /Applications/iTerm.app/Contents/Info.plist
   ```

   You should see `"CFBundleIdentifier" => "com.apple.Terminal"` and `"CFBundleIdentifier" => "com.googlecode.iterm2"`. If either differs, stop: the signing files must be changed in a commit first.

   Also count the scripting access groups in the scripting definition of each, and save a copy of both files to the record:

   ```
   grep -c access-group /System/Applications/Utilities/Terminal.app/Contents/Resources/Terminal.sdef
   grep -c access-group /Applications/iTerm.app/Contents/Resources/iTerm2.sdef
   ```

   On the Mac this script was written on (macOS 27.3, Terminal 2.15, iTerm2 3.7.9) each printed `0`. A count of `0` means the temporary exception is the only way to script that app from the sandbox.

3. **Give each copy its own identifier**, in the copy's `Info.plist`, never the tracked `App/Info.plist`:

   ```
   plutil -replace CFBundleIdentifier -string io.example.macmosh.storetrial-control /Users/Shared/macmosh-storetrial/MacMosh-control.app/Contents/Info.plist
   plutil -replace CFBundleIdentifier -string io.example.macmosh.storetrial /Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/Info.plist
   plutil /Users/Shared/macmosh-storetrial/MacMosh-control.app/Contents/Info.plist
   plutil /Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/Info.plist
   ```

   The two `-replace` lines print nothing. The two checks after them each print the path followed by `: OK`. Run step 2's `plutil -p` on each copy's `Info.plist` too: you should see the new identifier.

   The **Automation permission** is the permission, listed in System Settings > Privacy & Security > Automation, that lets one app control another, such as MacMosh opening a tab in iTerm2. The trial copies get their own identifiers so that what macOS records about them is not filed under the real app's identifier. Whether macOS keys the Automation permission by the identifier is unverified. For the container, Apple says that in macOS 14 and later "the operating system uses your app's code signature to associate it with its sandbox container". A separate identifier does not give a copy its own support folder: the control copy uses the real one (step 6 backs it up).

4. **Sign each copy, the helper first, then the app.** From the checkout:

   ```
   codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - /Users/Shared/macmosh-storetrial/MacMosh-control.app/Contents/Helpers/macmosh
   codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - /Users/Shared/macmosh-storetrial/MacMosh-control.app
   codesign --force --options runtime --entitlements docs/sittings/app-store-trial/helper.entitlements --sign - /Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/Helpers/macmosh
   codesign --force --options runtime --entitlements docs/sittings/app-store-trial/store.entitlements --sign - /Users/Shared/macmosh-storetrial/MacMosh-store.app
   ```

   `--sign -` signs ad hoc. `scripts/sign-app.sh` is not used, because it gives both programs the same file.

   Then read back what each of the four programs was signed with, and save it to the record:

   ```
   codesign --display --entitlements - /Users/Shared/macmosh-storetrial/MacMosh-store.app
   ```

   and the same for the store helper, the control app and the control helper. You should see exactly the keys of the file each was signed with.

5. **Check the script versions. This is a hard stop.** At the build's commit, read `MACMOSH_HOST_VERSION` and `MACMOSH_PROTOCOL` (lines 7 and 8 of `host/macmosh-host`). On the remote Mac, read the first line of the status report:

   ```
   ~/.macmosh/macmosh-host status | head -n 1
   ```

   You should see `macmosh-host`, the protocol and the version, separated by tabs. If either number differs from the build's, do not start either copy: rebuild at a commit that matches, or stop the sitting. A copy built with a newer script replaces the remote Mac's script by itself after a status check.

6. **Back up.** With the real MacMosh quit, copy its support folder to a dated folder beside it. In this step and the ones after it, replace `2026-12-XX` with the sitting's date.

   ```
   cp -Rp "/Users/alex/Library/Application Support/MacMosh" "/Users/alex/Library/Application Support/MacMosh-storetrial-backup-2026-12-XX"
   ```

   Then save a checksum list of every file in both, sorted by path, and compare the two:

   ```
   cd "/Users/alex/Library/Application Support/MacMosh" && find . -type f -exec shasum -a 256 {} + | sort -k 2 > /Users/alex/macmosh-storetrial-record/support-before.sha256
   cd "/Users/alex/Library/Application Support/MacMosh-storetrial-backup-2026-12-XX" && find . -type f -exec shasum -a 256 {} + | sort -k 2 > /Users/alex/macmosh-storetrial-record/backup.sha256
   diff /Users/alex/macmosh-storetrial-record/support-before.sha256 /Users/alex/macmosh-storetrial-record/backup.sha256
   ```

   The `diff` prints nothing when the two lists match. They must match before the sitting goes on.

   On the remote Mac, save dated copies and check for Shed:

   ```
   cp -p ~/.ssh/authorized_keys ~/.ssh/authorized_keys.storetrial-before-2026-12-XX
   cp -p ~/.macmosh/desks.tsv ~/.macmosh/desks.tsv.storetrial-before-2026-12-XX
   grep -c Shed ~/.macmosh/desks.tsv
   ```

   The two copies print nothing, and the count is `0`: no desk named Shed yet.

7. **Make the canary key.** A new key pair in a new folder in the real home, outside `~/.ssh`:

   ```
   mkdir -p /Users/alex/macmosh-storetrial-canary
   chmod 700 /Users/alex/macmosh-storetrial-canary
   ssh-keygen -t ed25519 -N "" -f /Users/alex/macmosh-storetrial-canary/canary_ed25519
   chmod 600 /Users/alex/macmosh-storetrial-canary/canary_ed25519
   ls /Users/alex/macmosh-storetrial-canary
   ```

   You should see two files, `canary_ed25519` and `canary_ed25519.pub`: `man ssh-keygen` says the public key "is stored in a file with the same name but ".pub" appended". The folder must exist first: `ssh-keygen` does not make a missing folder, and on macOS 27.3 it stopped with `No such file or directory` and wrote nothing.

   The public half is never put on any Mac, so the canary key can never sign in.

8. **Check the log's field names.** On the Mac you sit at, run `/usr/bin/log help predicates`. You should see `subsystem`, `category` and `processImagePath` in its list of fields, each marked `(string)`, as on the Mac this script was written on (macOS 27.3). If one is missing, work out the search in "To see what the sandbox refused" again before the sitting.

9. **Note the macOS version of both Macs** in the record. On each, `sw_vers` prints three lines: `ProductName`, `ProductVersion` and `BuildVersion`.

## On the day

- **One copy runs at a time.** Every step runs first on the control copy, then on the store copy. Quit one copy with `Quit MacMosh` in its menu before you open the other.
- **Every step has a time limit of five minutes.** A step that runs out of time is "not measured", never "ok". The agent writes each step's start and end time from `date` into the record.
- **A step that fails on the control** is recorded as "trial setup, not sandbox".
- **Turn automatic update checks off in each copy.** In its Settings, clear `Check for updates automatically`. For the control, that changes the real `settings.json`, which the cleanup restores. The ad hoc copies can never update themselves. The app reads the box before each automatic check and skips the check when it is clear (`Sources/MacMoshKit/Update/UpdateController.swift`, `automatic` and `checkIfDue`). A missing box counts as on (`Sources/MacMoshKit/Model/AppSettings.swift`), but the first automatic check comes 30 seconds after launch (`firstLook`, read by `runSchedule`, which the app starts at launch in `Sources/MacMoshApp/MacMoshApp.swift`). So a copy with a new, empty support folder never asks GitHub on its own if the box is cleared within 30 seconds of its first launch.
- **Nobody clicks `Remove MacMosh from this remote Mac…`** in either copy. The click opens a terminal tab that lists what goes and asks the person to type `remove`. Once that is typed, it takes the line that holds MacMosh's key out of the remote Mac's `~/.ssh/authorized_keys`, deletes the real script, `tmux.conf`, the desk list, the log and the login agent there, and then deletes the remote Mac from the list on this Mac (`Sources/MacMoshKit/Setup/Removal.swift`, `host/macmosh-host`, `cmd_uninstall`).
- **To see what the sandbox refused,** the agent reads the system log for the step's time window with the search Apple gives for sandbox refusals, and saves it to the record:

  ```
  /usr/bin/log show --start '<step start>' --end '<step end>' --predicate 'subsystem == "com.apple.sandbox.reporting" AND category == "violation"'
  ```

  Apple's page gives this search as `subsystem:com.apple.sandbox.reporting` and `category:violation`, and says "The message names the process that violated the App Sandbox restrictions". Its example message starts `Sandbox: SampleApp(12447) deny(1)`: the process's name, then its number. So the agent searches the saved output for `MacMosh(`, `macmosh(`, `ssh(` and `osascript(`, and for the path the step is about (the canary key, `~/.ssh`). The full entries in Apple's example also carry `Path:` and `Responsible:` lines. A refusal of `ssh` counts for the copy only when its time and its details (the key path, or a `Responsible:` line naming the copy) tie it to the step, because other programs on the Mac use ssh too. Whether a refusal of a child `ssh` names the copy as responsible is unverified.

  These entries are not written by the refused program. On the Mac this script was written on (macOS 27.3, 14 December 2026), this search returned entries whose `processImagePath` was `/usr/libexec/sandboxd` or `/kernel`. That is why a search on the copy's own `processImagePath` cannot show a refusal. That search still shows the app's own lines, so the agent saves it too:

  ```
  /usr/bin/log show --start '<step start>' --end '<step end>' --predicate 'processImagePath == "/Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/MacOS/MacMosh"'
  ```

  and the same with `MacMosh-control.app`. If the log is unclear, the owner can open Console and search for the same two lines, as Apple's page describes.

### Step T1: the app starts

1. **The owner opens the copy** by double-clicking it in `/Users/Shared/macmosh-storetrial/` in Finder.
   You should see the M in the menu bar.

2. **The agent finds where its support folder is.** It looks for a folder named `MacMosh` that changed since the step began: in `/Users/alex/Library/Application Support/`, and anywhere under `/Users/alex/Library/Containers/`.

   - Control: you should see the real support folder change.
   - Store: the folder appears either in the real home or inside its container. That answers what the sandbox gives the app as its home, which nobody has checked yet.

3. **For the store copy only, while it is quit, the agent writes its remote Mac entry.** Pairing cannot do this, because pairing runs in the helper in a tab, and the helper reads the terminal's home, not the container.
   - If T1 showed the real home, skip this: the store copy uses the real entry, as the control does.
   - If T1 showed a container home, the agent copies the real entry into the container's `workhorses.json` with the id `spare` and the name Spare (it checks first that no entry has either), and adds one line `macmosh-spare <host key>` to the container's `known_hosts`. It makes a key in the container's ssh folder, saves a dated copy of the remote Mac's `authorized_keys`, and adds that key's one public line to it. It checks that the file still parses with `python3 -m json.tool`.
   - The record says the store copy was not paired through its own window.
   - If macOS asks about the agent writing into the container, the owner answers and the record notes it. Nobody knows yet whether it asks.

### Step T0: is the sandbox in force? (store copy only)

1. **With the copy quit, the agent sets the entry's `identityFile`** in the container's `workhorses.json` (or the real one, if T1 showed the real home) to the canary key's full path, `/Users/alex/macmosh-storetrial-canary/canary_ed25519`. Not `~`: how the sandbox expands `~` is unknown.
2. **The owner opens the store copy** and waits for one status check. `Check now` hurries it.
3. **The agent reads the result**, from the sandbox search in "To see what the sandbox refused" and the remote Mac's row on the board (the copy's main window, which lists each remote Mac with its state; the owner says what the row shows). The sandbox was in force if either:
   - an entry with `Sandbox: MacMosh(` names the canary key's path, and the row says the key can't be used; or
   - ssh ran, and an entry with `Sandbox: ssh(` names the canary key's path.

   Only one outcome means the sandbox was **not** in force: ssh read the key and the remote Mac refused it. Then every store result is void. Stop the store runs and go to the cleanup.
4. **With the copy quit again, the agent sets `identityFile` back.**

The control does not run T0: it has no sandbox, and the edit would land in the real list.

### Step T3: the status check

1. **The owner opens the copy** and waits for one status check, or clicks `Check now`.
2. **The agent reads** the remote Mac's row on the board and both log searches for the step's window.
   - Control: you should see the remote Mac ready.
   - Store: either the same, or a refusal in the sandbox search. If an entry with `Sandbox: ssh(` names a file in the real `~/.ssh`, the record says which file.

### Step T6: the helper typed into Terminal

This step runs before T2 and T5, because both need the helper.

1. **The owner opens Terminal and types the copy's helper with `status`:**

   ```
   /Users/Shared/macmosh-storetrial/MacMosh-store.app/Contents/Helpers/macmosh status
   ```

   (and the same with `MacMosh-control.app` for the control).
2. **The owner says what it printed.**
   - Control: you should see the status of the remote Macs in the real list.
   - Store: either the same, or the helper does not run at all. Nobody knows yet whether a helper signed only with `inherit` runs when a terminal, which is not sandboxed, starts it.

### Step T2: Add a Mac… (store copy only)

1. **The agent reads the real entry's user and address** and tells the owner the exact target to type, in the form `alex@192.168.1.20`. It must be exactly the saved address: any other address would add a new entry to the real list.
2. **The owner picks iTerm2 in the store copy.** In the store copy's window he clicks `Settings` in the sidebar, and under `This Mac` sets `Terminal` to `iTerm2`. You should see `Saved. Used by the next tab MacMosh opens.` under it, or nothing new if iTerm2 was already chosen. Without this, `Pick for me` picks iTerm2 when `/Applications/iTerm.app` is there and Terminal otherwise (`Sources/MacMoshKit/Terminal/TabOpener.swift`, `terminal`).
3. **The owner clicks `Add a Mac…`** in the store copy's window. This is the store copy's first tab, so if macOS asks whether the copy may control iTerm2, it asks here: the owner allows it. A terminal tab opens and asks `Remote Mac address: ` (or `Pick a number, or type an address: ` when it lists Tailscale Macs).
4. **The owner types the target.** The tab shows the remote Mac's key fingerprint and asks `Type yes if they match: `.
5. **The owner types `no`.** The tab says `Nothing was installed. Check that you are pairing the right Mac, then run: macmosh pair alex@192.168.1.20`, with the target he typed. Nothing reaches `ssh-copy-id`, so no password is asked for.
6. **The agent reads which list the helper used.** A new, unpaired entry in the container's `workhorses.json` means the container. No change there means the real list, where the address is already saved. Either way, the store copy cannot pair into its container through its own window. It also lists the container's ssh folder, in case the helper made a key there.

The control does not run T2: its entry is already paired with the real key.

### Step T4: the script copy (not run)

T4 is not run, and is recorded as "not measured". At the same script version the app copies nothing. Measuring the app's own copy needs an older script on the remote Mac, which only a second user account there allows (question 4 (b) of the design).

### Step T5: open a desk in iTerm2

1. **The control makes one desk named Shed.** The owner clicks `New desk…` on the remote Mac's page in the control's window. In the form he types `~` in `Or a path, full or starting with ~:`, types Shed in `Name` and clears the box `Open it in a tab now`, which is ticked when the form opens (`Sources/MacMoshKit/Board/NewDeskForm.swift`, `openInATabNow` and `openInTab = true`). Then he clicks `Make desk`. The app makes it over its own ssh and, with the box cleared, opens no tab (`Sources/MacMoshKit/Board/WindowActionRunner.swift`, `newDesk`). With the box ticked, the control would open a Shed tab at once, before step 3 picks iTerm2, and the button in step 4 would read `Go to`. After the next check, Shed's row shows `No tab` and its button reads `Open`.
2. **The agent checks the connection.** In the list each copy uses (the real `workhorses.json`, or the container's), the remote Mac's entry must have `"mode"` set to `mosh`, which the Settings page shows as `Mosh` under `Connection`. A missing `mode` also means Mosh (`Sources/MacMoshKit/Model/Workhorse.swift`). Tabs mode needs iTerm2 and Plain ssh skips mosh, so either would change what T5 and T5b measure. If it is not Mosh, the owner sets it to `Mosh` on that copy's Settings page; for the control that writes the real list, and cleanup step 5 restores it.
3. **The owner picks iTerm2 in each copy.** In the copy's window he clicks `Settings` in the sidebar, and under `This Mac` sets `Terminal` to `iTerm2`. You should see `Saved. Used by the next tab MacMosh opens.`, or nothing new if iTerm2 was already chosen (the store copy chose it in T2). For the control, this writes the real `settings.json`, which cleanup step 5 restores.
4. **In each copy, the owner opens only Shed**, with the `Open` button at the right end of Shed's row on the remote Mac's page (its help tag starts with `Open Shed`; it reads `Open Shed in a new tab` while a tab this copy cannot find shows Shed, and a click still opens a new tab). A click on the row itself only shows or hides the row's details and opens no tab (`Sources/MacMoshApp/Window/DeskRowView.swift`; `Sources/MacMoshKit/Board/WindowPage.swift`, `WindowWords.open`). The button must read `Open` before the click. If it reads `Go to`, a click only brings a Shed tab forward and opens none (`Sources/MacMoshKit/Menu/DeskWindows.swift`, `of`): the owner closes that Shed tab, clicks `Check now` on the remote Mac's page and waits for `Open`, the same way T5b step 2 does. For the store copy, that tab can be the control's T5 tab. If macOS asks whether the copy may control iTerm2, the owner allows it. For the store copy that question came in T2 already.
5. **The agent reads** the tab's processes (`ps -o command=`), which show the helper, the key path and the known-hosts file ssh was given, and the mosh session on the remote Mac.
   - Control: you should see Shed open in an iTerm2 tab.
   - Store, with a container home: the helper reads the real list, which has no `spare`, so it should end with `No remote Mac called "spare". Run: macmosh list`. That is a finding about the store edition (the helper and the app see different folders), not trial setup. The store copy still runs T5b, which measures how the tab is opened; T5c comes after T5b.

### Step T5b: open a desk in Terminal, through a command file

This step runs on both copies, the store copy included.

1. **The owner picks Terminal in each copy.** On the copy's Settings page, under `This Mac`, he sets `Terminal` to `Terminal`. You should see `Saved. Used by the next tab MacMosh opens.` With `Pick for me` left on, a Mac with iTerm2 would open iTerm2 again, and the command-file path would never be tried. For the control, this writes the real `settings.json`, which cleanup step 5 restores.
2. **The owner closes every Shed tab left from T5** in iTerm2, then, on the remote Mac's page, clicks `Check now` (not `Check Now` on the Settings page, which looks for an update of the app). The button on Shed's row should then read `Open`. While it reads `Go to`, the app still finds the T5 tab, and a click only brings that iTerm2 tab forward and opens no new tab, so the command-file path is never tried (`Sources/MacMoshKit/Menu/DeskWindows.swift`, `of`: "No action opens a tab on a window with a findable tab"). The app counts only tabs whose process is still running (`Sources/MacMoshKit/Menu/MenuRefresher.swift`, `tabsOnThisMac`), so if the button still reads `Go to` after `Check now`, a Shed tab that this copy can find is still open. The owner finds and closes it and clicks `Check now` again. If it still reads `Go to`, T5b is "not measured" on that copy.
3. **In each copy, the owner clicks `Open` on Shed's row**, as in T5. When macOS asks whether the copy may control Terminal, the owner clicks Don't Allow.
   The app then opens the tab another way, with a command file, and says `macOS hasn't let MacMosh control Terminal, so the tab was opened another way.` followed by where to allow it.
4. **The agent reads** the same as in T5, plus whether a sandboxed app could hand Terminal a file in its own temporary folder. Nobody knows yet.
   - Control: you should see Shed open in a Terminal window or tab, and the sentence above.
   - Store: the same, a refusal in the sandbox search, or the same `No remote Mac called "spare"` ending as in T5.

### Step T5c: mosh straight from a file (store copy only, only if needed)

Only if the helper failed, or said `No remote Mac called "spare"`, in T5 or T5b.

1. **The agent writes a command file** that runs mosh straight to Shed, with the key inside the store copy's container.
2. **The owner opens it** by double-clicking it in Finder.
3. **The agent reads** whether a terminal that is not sandboxed can read a key inside a sandboxed app's container, and whether macOS asked. Nobody knows yet.
   - You should see one of three things, and the record says which: Shed opens in the tab; ssh in the tab says it cannot read the key; or macOS asks whether Terminal may open the other app's files, and the owner says what it asked and what he answered.

### Step T7: a key in `~/.ssh` (store copy only)

1. **With the copy quit, the agent re-signs the store app** (not its helper) with `store-ssh.entitlements`:

   ```
   codesign --force --options runtime --entitlements docs/sittings/app-store-trial/store-ssh.entitlements --sign - /Users/Shared/macmosh-storetrial/MacMosh-store.app
   ```

   It reads the signature back with `codesign --display --entitlements -`, and sets the entry's `identityFile` to the real key's full path, `/Users/alex/.ssh/macmosh_ed25519`.
   The read-back should show exactly the keys of `store-ssh.entitlements`, the last being `com.apple.security.temporary-exception.files.home-relative-path.read-only` with `/.ssh/`.
2. **The owner opens the store copy** and waits for one status check. Re-signing changes the copy's code signature, and Apple says two versions of an app with different designated requirements can make macOS "request permission when the second version tries to access the sandbox container". If macOS asks, the owner allows it and the record notes it.
3. **The agent reads** whether the read-only exception let the copy's ssh read the key, and whether ssh reached the ssh agent.
   - You should see either the remote Mac ready on the board, or an entry in the sandbox search with `Sandbox: ssh(` or `Sandbox: MacMosh(` that names `/Users/alex/.ssh/` or the ssh agent's socket. The record says which.

## Cleanup (before the real MacMosh is reopened)

If the sitting stops halfway, these steps still run, in this order.

1. **Quit both trial copies.** `ps -axo pid=,command=` should then show nothing running from `/Users/Shared/macmosh-storetrial/`.
2. **Remove the trial desk.** On the remote Mac, over the agent's own ssh:

   ```
   ~/.macmosh/macmosh-host desk-remove Shed --kill
   ```

   Then compare `desks.tsv` with the copy saved before the sitting:

   ```
   diff ~/.macmosh/desks.tsv.storetrial-before-2026-12-XX ~/.macmosh/desks.tsv
   ```

   It prints nothing when they match. Only Shed goes; no other desk is closed.
3. **Only if a store key's line was added to `authorized_keys`, remove that one line.** The filter is the same whole-field match the host script uses to remove MacMosh's key (`host/macmosh-host`, `mm_remove_authorized_key`): a line goes if any of its fields equals the store key's public field, the long middle field of its `.pub` line. Replace `<store key field>` with that field:

   ```
   cp -p ~/.ssh/authorized_keys ~/.ssh/authorized_keys.storetrial-cleanup-2026-12-XX
   LC_ALL=C awk -v key='<store key field>' '{ hit = 0; for (i = 1; i <= NF; i++) if ($i == key) hit = 1 } !hit' ~/.ssh/authorized_keys > ~/.ssh/authorized_keys.storetrial-new
   diff ~/.ssh/authorized_keys ~/.ssh/authorized_keys.storetrial-new
   diff ~/.ssh/authorized_keys.storetrial-before-2026-12-XX ~/.ssh/authorized_keys.storetrial-new
   ```

   The first `diff` should show exactly one line, starting with `<`, that holds the store key. The second should print nothing. Only if both are so, keep the file's mode and move the new file over the original:

   ```
   chmod "$(/usr/bin/stat -f %Lp ~/.ssh/authorized_keys)" ~/.ssh/authorized_keys.storetrial-new
   mv ~/.ssh/authorized_keys.storetrial-new ~/.ssh/authorized_keys
   ```

   If any check fails, leave the original and every copy where they are and record it. The real key's line is never touched.
4. **Move the store copy's container folder** (the one T1 found) to the Trash with `mv`. Afterwards, listing `/Users/alex/Library/Containers/` should no longer show it. If macOS asks or refuses, the record says so and the folder stays; nobody knows yet whether it asks.
5. **Restore the support folder.** Move the sitting's support folder to the Trash, copy the backup back in its place, and compare the restored folder's checksum list with the one saved before the sitting:

   ```
   mv "/Users/alex/Library/Application Support/MacMosh" /Users/alex/.Trash/MacMosh-storetrial-sitting
   cp -Rp "/Users/alex/Library/Application Support/MacMosh-storetrial-backup-2026-12-XX" "/Users/alex/Library/Application Support/MacMosh"
   cd "/Users/alex/Library/Application Support/MacMosh" && find . -type f -exec shasum -a 256 {} + | sort -k 2 > /Users/alex/macmosh-storetrial-record/support-restored.sha256
   diff /Users/alex/macmosh-storetrial-record/support-before.sha256 /Users/alex/macmosh-storetrial-record/support-restored.sha256
   ```

   The `diff` prints nothing when the folder is back as it was. Only then reopen the real MacMosh.
6. **List what is left** on the Mac you sit at: the two trial copies, the canary key, the backup and the trial identifiers' Automation entries. The agent moves files to the Trash. Clearing the Automation entries is a system setting, so the owner does it or approves it.
7. **The host log on the remote Mac** keeps the lines from the trial's checks; it is not restored. The host script and the login agent are not touched.

## If something's off

- **Step 2 of the preparation shows a different bundle identifier.** Stop. The signing files need a commit first.
- **The script versions differ (preparation step 5).** Do not start either copy. Rebuild at a commit that matches, or stop.
- **`ssh-keygen` says `No such file or directory` (preparation step 7).** The canary folder was not made first. Run the `mkdir -p` line and the step again.
- **The two checksum lists differ (preparation step 6, or cleanup step 5).** Stop. Leave every copy where it is. The real MacMosh is not reopened until the owner has seen the record.
- **macOS refuses to open a copy.** Record the message word for word and stop that copy's runs. The other copy's steps can still run.
- **A step fails on the control.** It is "trial setup, not sandbox". Fix the setup and run it again, or record it and move on.
- **T0 shows ssh read the canary key and the remote Mac refused it.** The sandbox was not in force on an ad hoc signature. Every store result is void. Go to the cleanup.
- **A store step fails and the control passed.** Record "ad hoc trial: refused", with the log line. Never write it as a firm no.
- **The sandbox search shows nothing for a step that failed.** Save the search anyway, and ask the owner to look in Console with Apple's search lines. A step with no refusal to show is recorded as failed with no log line, never as a refusal.
- **T5 or T5b says `No remote Mac called "spare"`.** That is a finding, not a fault. Finish T5b, then go to T5c.
- **The helper does not run in a tab.** Finish T5b, then go to T5c.
- **Shed opens in iTerm2 in T5b.** First check that the button on Shed's row read `Open`: a `Go to` button, or a T5 tab still open, brings that iTerm2 tab forward instead of opening a new tab. Close the T5 tab and follow T5b step 2. Only if the button read `Open` is the copy's `Terminal` setting the cause: set it to `Terminal` on the Settings page and open Shed again.
- **Any step runs past five minutes.** Record "not measured" and go on.
- **The owner wants to stop.** Stop after any step and run the cleanup.

## What the results answer

The agent writes `docs/sittings/app-store-trial-results.md` from the record, with the macOS version on each line, and finishes the answer document. For each step the results give the control's outcome and the store copy's:

| Step | What it settles |
|---|---|
| T1 | Where a sandboxed MacMosh keeps its files |
| T0 | Whether the ad hoc sandbox was in force at all |
| T3 | Whether a sandboxed MacMosh can check a remote Mac over its own ssh |
| T6 | Whether the bundled `macmosh` command runs from Terminal |
| T2 | Which list the helper reads when the store copy starts it |
| T4 | Not measured |
| T5, T5b | Whether a sandboxed MacMosh can open a desk in iTerm2 and in Terminal |
| T5c | Whether mosh can run straight from a file, if the helper cannot |
| T7 | Whether a key the person keeps in `~/.ssh` works, with the read-only exception |

## Sources

Apple, each read on 14 December 2026:

- App Sandbox: https://developer.apple.com/documentation/security/app-sandbox
- Accessing files from the macOS App Sandbox (the container, and "the operating system uses your app's code signature to associate it with its sandbox container"): https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox
- Embedding a command-line tool in a sandboxed app (the helper's two keys): https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app
- Enabling App Sandbox, archive (the helper's two keys): https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html
- App Sandbox temporary exception entitlements, archive, last updated 2017-03-27 (the Apple events and `~/.ssh` exceptions): https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html
- Network client entitlement: https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.client
- Discovering and diagnosing App Sandbox violations (Console, the search `subsystem:com.apple.sandbox.reporting` and `category:violation`, and "The message names the process that violated the App Sandbox restrictions"): https://developer.apple.com/documentation/security/discovering-and-diagnosing-app-sandbox-violations
- `man codesign` (ad hoc signing with `-`, and `--display --entitlements -`), `man plutil`, `man shasum`, `man ssh-keygen` and `/usr/bin/log help predicates`, on macOS 27.3
- On macOS 27.3 on 14 December 2026: `ssh-keygen -f` into a missing folder printed `Saving key "..." failed: No such file or directory`, exited 1 and wrote nothing; and the sandbox search above returned entries whose `processImagePath` was `/usr/libexec/sandboxd` or `/kernel`, with the refused process's name and number right after `Sandbox: ` in the message (sometimes after a count of duplicate reports)

iTerm2: the scripting definition of the installed iTerm2 3.7.9, `/Applications/iTerm.app/Contents/Resources/iTerm2.sdef`, has no scripting access groups (`grep -c access-group` printed `0` on macOS 27.3 on 14 December 2026). The source at tag `v20261214-nightly` has none either: https://raw.githubusercontent.com/gnachman/iTerm2/v20261214-nightly/iTerm2.sdef

This project:

- The answer document: [`../superpowers/specs/2026-12-14-mac-app-store-answer.md`](../superpowers/specs/2026-12-14-mac-app-store-answer.md)
- What the code does that the sandbox meets: `Sources/MacMoshKit/Model/Paths.swift`, `Sources/MacMoshKit/Terminal/TabCommand.swift`, `Sources/MacMoshKit/Terminal/TabOpener.swift`, `Sources/MacMoshKit/Setup/Pairing.swift`, `Sources/macmosh/ConnectCommand.swift`, `Sources/MacMoshKit/Status/StatusChecker.swift`, `Sources/MacMoshKit/Board/ButtonRules.swift`, `Sources/MacMoshKit/Board/SettingsPage.swift`, `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Model/Workhorse.swift`, `Sources/MacMoshKit/Update/UpdateController.swift`, `Sources/MacMoshKit/Setup/Removal.swift` and `host/macmosh-host`
- The earlier sittings this one follows: [`sitting-2.md`](sitting-2.md) and [`sitting-2-results.md`](sitting-2-results.md)
