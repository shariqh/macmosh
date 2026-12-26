# In-app updates: design

Issue #231. Written on 3 December 2026 for MacMosh 1.1.0. Status: approved by the owner on 3 December 2026 ("Build it as designed"); the plan is `docs/superpowers/plans/2026-12-03-in-app-updates.md`. Built in three pull requests, listed on the issue: the logic (#234), what a person sees, and the cask's line.

## 0. What was asked, and what is decided

The owner wrote on 3 December 2026: "we should also implement updates the same way agent inbox does so we can update from within the app with the 1.1.0 release and then we can try it".

He was shown two ways for the app to know an update is genuine and chose "Apple's signature, no new key": an update is accepted only if it is signed by the same Developer ID as the app that is running and notarized by Apple. No signed list of files, no new key, no new release secret.

Standing rules that shape this design: no third-party library (so no Sparkle); fewer words and standard controls in the app; every outside fact from current vendor documentation, cited in section 12.

One fact the owner was told and accepted: MacMosh 1.0.0 has no updater, so it cannot fetch 1.1.0. Every 1.0.0 needs one last install by hand. Section 9 says how the owner's own Mac still gets to update into 1.1.0 from inside the app.

## 1. What a person sees

All of it is in the window's Settings page, in the About section, which already shows "Version 1.0.0". Nothing is added to the menu bar icon, and MacMosh sends no notification.

**Nothing is new.** The section shows the version, a checkbox and a button:

```
Version 1.0.0                                  [Check Now]
[x] Check for updates automatically
```

After a click on Check Now with nothing newer, the words `MacMosh is up to date.` stand beside the button until the page is left. They never show by themselves: being up to date is the normal case.

**A newer release exists.**

```
Version 1.0.0                                  [Download]
Version 1.1.0 is available. Release Notes
[x] Check for updates automatically
```

`Release Notes` is a link to that release's page on GitHub. The menu also gets one line, above `Open MacMosh`: `Update to 1.1.0…`, which opens the window on Settings with the About section scrolled into view (with several remote Macs the section is otherwise below the fold). It is the only sign outside Settings.

**Downloading.** The button becomes a progress bar with `Cancel`.

**Ready.**

```
Version 1.0.0                                  [Install and Restart]
Version 1.1.0 is ready.
```

**Install and Restart.** The button reads `Installing…`; a few seconds later MacMosh closes and reopens as the new version. Desks and terminal tabs are not touched: they run on the remote Mac and in the terminal app. While MacMosh itself is in the middle of something it started (making, renaming or removing a desk, naming a window), the button is off until that ends.

**Something is wrong.** One short red line under the version, and the old app keeps working. The full list:

| When | The line |
|---|---|
| The check could not reach GitHub or read its answer | `Couldn't check for updates.` |
| The download stopped | `The download didn't finish.` |
| The file is not the one the release lists | `The download didn't match the release.` |
| The app inside is not signed by the same developer | `This update isn't signed by MacMosh's developer.` |
| Gatekeeper refused it | `macOS didn't accept this update.` |
| The swap failed | `Couldn't replace MacMosh. The old version is still here.` |
| MacMosh reopened as the old version after an install | `Version 1.1.0 wasn't installed.` |

**This copy cannot update itself.** The button is `Download` as before, but it opens the release's page in the browser, and one grey line says why:

| When | The line |
|---|---|
| The app runs from a disk image, or from the randomized path macOS gives a download that was never moved by hand | `Move MacMosh to Applications to update from here.` |
| The folder the app is in cannot be written by this user, or the app belongs to another user | `This copy can't replace itself.` |
| The running app is not a Developer ID build (a build from source) | `A build from source doesn't update itself.` |

The command-line `macmosh` gets nothing: no update subcommand.

## 2. Goals, non-goals, anti-goals

**Goals**

1. A MacMosh that has the updater finds a newer release by itself, says so, and installs it on the person's click.
2. It installs only an app that is signed by the same developer as the running app and notarized.
3. A failed or refused update leaves the installed app working and says what happened in one line.
4. The check and the download cost nothing when there is nothing new: one small request a day.

**Non-goals**

- Updating without a click. MacMosh never downloads or installs by itself.
- Updating the script on the remote Mac. The app already offers that through its checklist.
- Beta channels, staged rollouts, delta updates, an update subcommand in `macmosh`.
- A standard (non-admin) account whose user cannot write to `/Applications`: it is told to use the release page. No privilege escalation, no password prompt.

**Anti-goals** (it would be a failure even if it worked)

- Installing anything that was not checked, or leaving a half-replaced app.
- A third-party library, a new signing key or a new release secret.
- Writing the certificate's name or the team's identifier into the source. The app reads what it needs from its own signature.
- More words in the app than section 1 lists.

## 3. Approaches

**How the app knows an update is genuine** (decided by the owner)

| | What it is | Trade-off |
|---|---|---|
| A. Apple's signature (chosen) | The new app must satisfy the running app's own designated requirement and pass Gatekeeper | No new key or secret. Trust rests on the Developer ID certificate and on notarization, which the release already has |
| B. A signed list, as Agent Inbox has | Each release also publishes a list of its files, signed with an Ed25519 key the app pins | Needed there because Agent Inbox ships Linux and Windows packages Apple's signature cannot vouch for. Here it adds a key pair, a secret, a backup key and a signing step, and both keys would sit in the same protected environment |

**Who swaps the app** (the designer's recommendation; the owner approves it with this document)

| | What it is | Trade-off |
|---|---|---|
| 1. The app swaps itself, then restarts (recommended) | The running app renames the new app into its own place in one atomic step, starts a tiny waiter that reopens the app, and quits | The process that changes the bundle is the app itself, signed by the same team, which is the case Apple documents as allowed [S1][S2]. The result of the swap is known at once, so no helper has to report back. For a moment the old process runs while the new app sits at its path; it quits immediately |
| 2. A helper script swaps after the app quit, as Agent Inbox does | A `/bin/sh` script waits for the app to exit, moves the old app aside, moves the new one in, reopens it | Proven in Agent Inbox on the owner's Macs. But Apple documents the allowance for code "signed by the same development team" and says nothing about a shell script an app starts [S1][S2]; it works there because macOS holds the app responsible for its child. It also needs a result file and a report on the next start |
| 3. The bundled `macmosh` binary, copied out and run as the helper | A team-signed helper with no dependency on the bundle, as Apple's engineer sketches [S3] | Clearly allowed, but a second program path to build and test for no gain over 1 |

**Where the app learns of a release**

| | What it is | Trade-off |
|---|---|---|
| GitHub's "latest release" call (recommended) | One unauthenticated request to `api.github.com` | No file of our own to publish or keep in step. 60 requests an hour for each address are allowed [S9], far above one a day |
| A feed file of our own on the landing page | The app reads a small file from bundleapps.io | Another thing every release must update, on a site this repository does not control |

## 4. The flow

Each step names the type that owns it (section 7).

### 4.1 Check

1. When: an automatic check is due once 24 hours have passed since the last check that got an answer (`lastCheck` in the state file), so restarting the app does not add requests. Whether one is due is looked at 30 seconds after the app starts and then every hour, if `Check for updates automatically` is on (the default). `Check Now` always checks, but never twice within 10 seconds. A click that lands while the automatic check is running is not lost: `Check Now` takes that check over, so its answer is shown as if the person had asked, and `Download` waits for it to end and then goes ahead.
2. Request: `GET https://api.github.com/repos/shariqh/macmosh/releases/latest`, headers `Accept: application/vnd.github+json` and `User-Agent: MacMosh/<version>`, a 15-second limit on silence, no credentials, no cookies. GitHub documents it as usable without authentication for public resources, and "latest" as the most recent release that is neither a draft nor a prerelease [S8]. A check that has not ended after 60 seconds, the checksum file of step 4 included, stops and counts as no answer, so an answer that trickles in cannot keep `Download` and `Check Now` waiting.
3. Read from the answer: `tag_name`, `draft`, `prerelease`, `html_url` and, for each asset, `name`, `size`, `browser_download_url`, `digest` [S8].
4. An offer exists only when all of this holds:
   - `draft` and `prerelease` are false; `tag_name` is `v` followed by three numbers (`vX.Y.Z`);
   - the version is higher than the running app's and not lower than the highest version this installation has ever verified (section 5, rule 6);
   - exactly one asset is named `MacMosh-X.Y.Z.zip`; its `browser_download_url` is exactly `https://github.com/shariqh/macmosh/releases/download/vX.Y.Z/MacMosh-X.Y.Z.zip`; its `size` is between 1 and 200,000,000 bytes;
   - a SHA-256 is known: the asset's `digest`, in the form `sha256:<64 hex>` [S8]; when `digest` is null (the documentation allows it), the first 64 hex characters of the asset `MacMosh-X.Y.Z.zip.sha256`, fetched from its own exact address.
5. Anything else is "no offer"; a failed request shows `Couldn't check for updates.` only after `Check Now`, never after an automatic check.
6. `html_url` is used for `Release Notes` only when it is exactly `https://github.com/shariqh/macmosh/releases/tag/vX.Y.Z`.

### 4.2 Download (on the person's click)

1. Feasibility first (section 6). When this copy cannot update itself, the button opens the release page and nothing below happens.
2. Fetch the zip from its exact address with redirects followed by hand: at most five, HTTPS only, no credentials, and only to `release-assets.githubusercontent.com` or `objects.githubusercontent.com`. Checked with real requests on 3 December 2026 against the 1.0.0 release: the zip's and the checksum file's addresses each answer with one redirect to `release-assets.githubusercontent.com`; the latest-release answer, asked without credentials, carries both assets with their exact addresses, sizes and a `sha256:` digest, and counts against a limit of 60 an hour.
3. Stream into a new folder made for this download, mode 0700, under `Application Support/MacMosh/Updates/`. The size from the release is a hard cap while streaming.
4. When the stream ends: the byte count must equal `size` and the SHA-256 must equal the release's. Only then is the file renamed to `MacMosh-X.Y.Z.zip` in that folder. Any failure removes the folder.
5. `Cancel` stops the stream and removes the folder.

### 4.3 Stage and verify

1. Make a folder beside the running app, on the same volume: `<folder of the app>/.MacMosh-update-<16 random hex>`, mode 0700.
2. Unpack with `/usr/bin/ditto -x -k --norsrc --noextattr --noacl --noqtn <zip> <folder>` [S10]. Without these flags `ditto` puts back the extended attributes, access lists and quarantine marks a zip carries (seen restoring an access list on macOS 27.3, issue #233); a release zip is made with `--norsrc --noextattr --noacl`, so a genuine one loses nothing. Then check the folder itself again, as when it was made: a real directory, this user's, mode 0700, with no access list. A zip can carry an entry for `./` whose mode `ditto` applies to the target (seen on macOS 27.3: 0700 became 0777), so a folder that changed is set back and the update refused before anything in it is read. The folder must then hold exactly one item, a real directory named `MacMosh.app`, not a link. Nothing in it may be another user's, carry an access list, be writable by the group or others, or have the setuid, setgid or sticky bit; each item is read with `lstat`, and a link's own mode is skipped because the system ignores it [S18], and a link is never entered. An access list that cannot be read counts as one. The swap moves the app into place as it is, so such an app is refused, not repaired (issue #233).
3. Read its `Info.plist`: `CFBundleIdentifier` must equal the running app's, and `CFBundleShortVersionString` must equal the offered version.
4. The signature (section 5, rules 2 and 3).
5. Gatekeeper (section 5, rule 4).
6. If the staged app carries a quarantine mark, refuse it: nothing in this flow should have set one. It is read through the URL's quarantine properties, which Apple's engineer names as the interface to use, not the extended attribute [S15].
7. Any failure removes the staged folder and the download, and shows its line from section 1.

### 4.4 Install and restart (on the person's click)

1. Feasibility again; the offered version must still be higher than the running one; and no action of the window is running (section 1). The staged copy is checked again too, because the click may come days after the download: the folder as it was made (a real directory, this user's, mode 0700, no access list), exactly one item that only this user can change (4.3 step 2), the identifier and the offered version, and rule 3 of section 5. Not Gatekeeper, which answered when the copy was staged.
2. Write the attempt to the state file (section 7): from, to, the time, the installed app's path and the staged folder's path. Create the marker file `Application Support/MacMosh/Updates/installing`.
3. Swap: `renamex_np(staged app, installed app, RENAME_SWAP)`, which swaps the two atomically [S11]. Afterwards the new app is at the installed path and the old one is in the staged folder, still named `MacMosh.app`. There is no second way of replacing the app. A call that fails has moved nothing, so both apps are where they were; and a volume that cannot swap two items in one step is one of section 6's cases, found before any download. (An earlier draft renamed three times on such a volume. The review of that code on 3 December 2026 showed that a failure half-way, followed by a failed undo, could leave no app at the installed path, so it was removed.)
4. If the swap failed: clear the attempt and the marker, show `Couldn't replace MacMosh. The old version is still here.`, keep running.
5. If it worked: start the waiter and quit.
6. The waiter is constant `/bin/sh` text started with fixed arguments (the app's process id, the installed app's path, the marker's path, the old app's path in the staged folder), with no terminal and a minimal `PATH`. It changes no file. It:
   1. waits up to 60 seconds for the process to end, and gives up without doing anything if it has not;
   2. runs `/usr/bin/open <installed app>` [S12];
   3. waits up to 30 seconds for the marker to be gone, which the new version removes as it starts (4.5);
   4. if the marker is still there, the new version did not come up: it runs `/usr/bin/open <old app in the staged folder>`.

### 4.5 After a start

In this order, before the window or the menu shows anything about updates:

1. **The new version started.** The state file holds an attempt and the running version equals its `to`: remove the marker and clear the attempt. Nothing is shown; it is the normal case.
2. **The old version was started as the way back.** The state file holds an attempt, the running version equals its `from`, and this app is the old app in the staged folder: the same file by device and inode, not by the spelling of its path. The staged folder must have the stager's exact name and sit beside the installed path, and the installed path must hold a real directory whose `Info.plist` names this app's identifier; a record that fails any of this matches nothing and is cleared (step 3 below in the code's order), with a line in the log. If a MacMosh from the installed path is running after all, quit and do nothing. Otherwise swap back the same way as 4.4 step 3 (this running app is again the one that changes the bundle), remove the marker, record in the state file that `to` was not installed, start the waiter without the marker step, and quit.
3. **An update was not installed.** The state file says `to` was not installed: show `Version X.Y.Z wasn't installed.` in Settings until the next check, and clear the record.
4. **Clean up**, by exact name and only when owned by this user and not a link: download folders older than one hour, and staged folders older than one hour, found beside the running app and at the path the last attempt recorded. A staged folder holding the previous app goes the same way, so the way back lasts at least an hour after an update.

## 5. The rules of trust, in order

1. **The exact file.** Size and SHA-256 equal what the release lists (4.2). This is integrity, not proof of origin: both come from GitHub.
2. **The running app is itself a valid Developer ID build.** `SecCodeCopySelf`, then `SecCodeCheckValidity` against the requirement "issued by Apple, with a Developer ID Application certificate": `anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists`, the two certificate fields Apple's note shows for Developer ID [S5]. It names no team. If this fails (an ad hoc or unsigned build from source), the app does not offer to update itself (section 6).
3. **The new app satisfies the running app's designated requirement.** `SecCodeCopyDesignatedRequirement` on the running app gives it; for a Developer ID app it holds the identifier, "anchor apple generic" and the team's identifier [S5]. `SecStaticCodeCreateWithPath` on the staged app, then `SecStaticCodeCheckValidityWithErrors` with that requirement and the flags `kSecCSCheckAllArchitectures`, `kSecCSCheckNestedCode`, `kSecCSStrictValidate` and `kSecCSSingleThreaded` [S4][S6]. The last, added for issue #458, has Security "Perform all resource validation serially on a single thread instead of dispatching work in parallel" [S6]: in Security's published source the same resources are validated either way, and without it the check may hand that work to a Dispatch queue and wait for it [S20]. The flag gives the check no time limit; other steps, such as the certificates' trust evaluation, still wait for an answer with none [S20]. Apple: with the default requirement, "Other teams can't sign an app that impersonates your app" [S5]. Nothing about the certificate is written in the source.
4. **Gatekeeper accepts it.** `/usr/sbin/spctl --assess --type execute <staged app>` must exit 0; the manual gives 3 for a denial [S7]. The app carries no quarantine mark, so this is the Gatekeeper evaluation; since macOS 13 Gatekeeper also checks the integrity of notarized apps on first launch [S2]. What `spctl` prints is logged and not parsed: the manual does not describe it.
5. **The staged copy is checked, never the zip or a mount**, inside a folder only this user can read, because Apple notes the signature check is only sound while the code is not being changed [S4]. The folder is checked when it is made, again after the unpack, and again at the click; rule 3 is asked again at the click.
6. **Never backwards.** The app keeps the highest version it has ever verified by rules 1 to 4 in its state file. An offer below it is no offer. With rule 4.1.4 the floor is the higher of that mark and the running version.

What these rules do not cover, stated plainly: someone who controls the owner's Developer ID certificate, or the protected GitHub environment that holds it, can publish an update every MacMosh accepts. That is equally true of the release itself.

## 6. When a copy cannot update itself

Checked without side effects on every check and again before download and before install.

| Check | Result |
|---|---|
| The app's path contains `/AppTranslocation/`, or its volume is read-only | Move to Applications. Apple gives no supported way to detect a randomized path [S13], so this is a hint by path, and the write test below is what protects |
| The app's folder is not a real directory this user can write and search, or the app is not owned by this user, or its volume does not say it supports swapping two items in one step (the URL's `volumeSupportsSwapRenaming` value [S16]; unknown counts as no), or the app is itself running from a staged folder (the old copy after a way back that could not finish) | This copy can't replace itself |
| Rule 2 of section 5 fails | A build from source doesn't update itself |

Applications is writable by administrators, so an administrator's own copy there passes. Apple's engineer notes that a non-admin user "will need to escalate privileges" to update there [S3]; this design does not escalate (section 2).

## 7. Parts and files

In `MacMoshKit`, each testable without a network, a signature or a second app:

- `UpdateOffer`, `ReleaseFeed`: parses GitHub's answer into an offer or none (4.1). Pure.
- `UpdateState`: the state file, `Application Support/MacMosh/updates.json`: `{ "schema": 1, "highestVerified": "1.1.0", "lastCheck": "<time>", "attempt": { "from", "to", "at", "installed", "staged" }, "notInstalled": "1.1.0" }`. Written with a temporary file and a rename. A file that cannot be read counts as empty. A higher `schema` is read for `highestVerified` and never overwritten.
- `UpdateDownloader`: 4.2, with the network behind a protocol.
- `UpdateStager`: 4.3, with `ditto`, the signature check and `spctl` behind protocols (`SignatureChecker`, `GatekeeperChecker`); the real ones are thin wrappers.
- `UpdateInstaller`: section 6 and 4.4, with the rename and the waiter behind protocols.
- `UpdateController`: one state machine for the window and the menu: nothing, checking, up to date, available, downloading (with progress), ready, installing, failed (with its line), and "cannot update here" (with its line). Checks and downloads never overlap.

In `MacMoshApp`: the About section's new rows and the menu's one line, drawn from the controller.

`AppSettings` (`settings.json`) gains one optional key, `checksForUpdates`, absent meaning on.

## 8. The release's side

- No new job, key or secret. The updater relies on what a release already publishes: the tag `vX.Y.Z`, `MacMosh-X.Y.Z.zip` and `MacMosh-X.Y.Z.zip.sha256`. A test pins those names in the release workflow so they cannot change unnoticed.
- The Homebrew cask gains `auto_updates true`, which "asserts that the cask artifacts auto-update" [S14]. The cask's text is written by one step of the protected release workflow and pinned by a test, so this line is a pull request of its own, after the updater has merged and before 1.1.0: that step, its test, and the same line added once by hand to the cask in the tap `bundlellc/homebrew-tap`.
- `docs/releasing.md` gains: a release that is not marked latest is invisible to the updater; never publish one by hand.
- The README's Install section gains one sentence: `MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings.`

## 9. Testing, and what cannot be tested before a real update

**Automated**

- Unit tests for every rule of 4.1 with recorded answers: a draft, a prerelease, a lower version, a version below the mark, a wrong file name, a wrong address, a missing or malformed digest, sizes out of range.
- The downloader against a local stand-in: a redirect to a host not on the list, more than five redirects, a stream longer than `size`, a wrong digest, a cancel. Each leaves no file behind.
- The stager with the real `ditto` and stand-ins for the two checkers: zero or two items in the zip, a link named `MacMosh.app`, a wrong identifier, a wrong version, a refusal from each checker.
- The real signature checker on what a runner can make: an unsigned app and an ad hoc signed app are refused; an app changed after signing is refused.
- The stager against crafted zips, with the real `ditto`: entries that climb with `../`, an absolute name, a file written through a symbolic-link entry, and a `./` entry that opens the target folder. Each is refused with nothing written outside the staged folder, and no checker is ever asked while that folder is not 0700. These run on each macOS that CI runs.
- The stager and the installer on what other users could change (issue #233): access lists, extended attributes and a quarantine mark in the zip are not unpacked, each shown first to come back with a plain `ditto -x -k`; an item writable by the group or others, or with the setuid, setgid or sticky bit, or carrying an access list, is refused; a link inside the app passes whatever its own mode and is not entered; a staged folder that inherits an access list from the app's folder is refused before anything is unpacked; and an access list that cannot be read counts as one.
- The installer in a temporary folder with two test apps: the atomic swap, a swap that fails with both apps left where they were, each row of section 6, and the way back of 4.5 (the old app started from the staged folder swaps itself back; it does nothing when the installed one is running).
- The waiter's text with stand-ins for `open`: the process that never ends, the marker that goes, the marker that stays.
- The controller's state machine, and the exact words of section 1.
- The picture runs gain the About section in each state, with sample data.

**Not testable on a runner**: the accepting path of rule 3 needs two apps signed by the same Developer ID, which only the protected release run has; Gatekeeper's answer for a notarized app; and what App Management does on a real Mac. Agent Inbox's own release guide records the same limit for its runners.

**The order of work.** The updater merges with the version still 1.0.0. Then the cask's line (section 8). Then the proof below, whose step 2 is the version pull request for 1.1.0 and its release. 1.1.0 holds the updater, Clone Repository and the script 0.14.0. The proof is part of this issue's "done when".

**The end-to-end proof, on the owner's Macs**

1. When the updater is merged, a trial run makes a signed and notarized build of `main` (no release). The agent downloads the run's zip the same hour (the artifact is kept for a day) and puts it on the owner's Air the way 1.0.0 went there. It says 1.0.0 and has the updater.
2. 1.1.0 is released.
3. The owner opens Settings: `Version 1.1.0 is available.` He clicks Download, then Install and Restart.
4. Expected: MacMosh reopens as 1.1.0 within seconds, with his saved Macs, and no prompt from macOS.
5. If macOS shows a prompt about managing other apps, or the swap fails, or the old version comes back with `Version 1.1.0 wasn't installed.`: the agent reads the app's log, and the fallback is approach 2 or 3 of section 3, decided then with what was seen.

## 10. Risks and open points

1. **App Management on a real Mac.** Apple documents that apps of the same team may modify each other's bundles [S1][S2] and does not state the self-update case in so many words. Step 5 above is where it is settled.
2. **Renaming the app while it runs.** Apple documents nothing about it [S3 is the closest]. The swap is one atomic rename and the app quits at once; the builder checks that nothing is loaded from the bundle between the swap and the exit.
3. **A new version that cannot start.** The waiter then opens the old app from the staged folder, and the old app puts itself back (4.5). This path cannot be exercised with real releases; it is tested with two test apps in a temporary folder, and the 30 seconds are a guess the builder may tune.
4. **Homebrew copies.** After an in-app update Homebrew still records the old version; `auto_updates true` is how a cask says so [S14]. Homebrew's manual is not clear on whether `brew upgrade` then skips it by default, so its code was read on 4 December 2026 [S17]: for a cask with this line, a version and one app, a plain `brew upgrade` compares the version inside the installed app with the cask's and installs only when the app is older. A copy that updated itself is left alone, and a 1.0.0 copy, which has no updater, still gets the next version from `brew upgrade`.
5. **GitHub's limit.** 60 unauthenticated requests an hour for each address [S9]. One check a day is far below it; a shared office address could still be refused, which shows nothing after an automatic check.
6. **The first check after an install** has no mark to hold it, so rule 6 starts at the running version.
7. **Modes and access lists (issue #233).** The updater refuses an app in which anything is writable by the group or others, has the setuid, setgid or sticky bit, or carries an access list (4.3 step 2). The release does not yet check its own zip for these: the build copies files with `cp`, so their modes follow the build machine's umask [S19]. A release built under a umask such as 002 would be refused by every copy that updates to it, and the person could not fix that from the app. A check on the release's side has to land before a release that copies of this updater will update to, unless the published zip is read and shown to carry none of them.
8. **An access list on the app's folder.** A folder made beside the app gets any entry the app's folder passes on to new folders, so the staged folder then carries a list and the update ends as `swapFailed`, after the download (4.3 step 1). Any entry counts, a deny entry included. Section 6 does not look for this before the download. Whether such folders are common, on managed Macs for instance, is unverified. A volume that cannot report access lists is refused in the same way, because a list that cannot be read counts as one (4.3 step 2). Section 6's swap-renaming check is expected to stop such volumes before the download, but that is unverified.

## 11. Left to the builder

- The names of types and files beyond section 7, and how the About section lays out its rows within the look's sizes.
- How progress is drawn, with the look's existing controls.
- The log lines, without addresses, digests or paths.

## 12. Sources

Read on 3 December 2026.

- [S1] Apple, `NSUpdateSecurityPolicy`: "For signed apps, macOS allows apps from the same developer — those sharing the same Team ID — to modify the app's bundle." https://developer.apple.com/documentation/bundleresources/information-property-list/nsupdatesecuritypolicy
- [S2] Apple, WWDC22 session 10096, "What's new in privacy": "Apps validly signed by the same developer account or team will continue to be able to update each other. This will just work."; "If an app is modified by something that isn't signed by the same development team and isn't allowed by an NSUpdateSecurityPolicy, macOS will block the modification and notify the user"; "In macOS Ventura, Gatekeeper will now check the integrity of all notarized apps, not just quarantined apps". https://developer.apple.com/videos/play/wwdc2022/10096/
- [S3] Apple Developer Forums, thread 758329, an Apple engineer on update flows: "have the app spawn a small executable and then terminate. The key thing about this small executable is that it has no dependency on the app's bundle"; "if a non-admin user tries to update then you'll need to escalate privileges". https://developer.apple.com/forums/thread/758329
- [S4] Apple, Security framework: `SecCodeCopySelf`, `SecCodeCopyDesignatedRequirement` ("This function does not validate the signature"), `SecStaticCodeCreateWithPath`, `SecStaticCodeCheckValidityWithErrors` ("It validates the code against a code requirement if one is specified"; "This call is only secure if the code is not subject to concurrent modification"). https://developer.apple.com/documentation/security
- [S5] Apple, TN3127 "Inside Code Signing: Requirements": the default Developer ID requirement holds `anchor apple generic`, the identifier and `certificate leaf[subject.OU]`, the team's identifier; "Other teams can't sign an app that impersonates your app, that is, an app that satisfies your app's DR." https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements
- [S6] Apple, macOS SDK, `Security.framework/Headers/SecStaticCode.h`: `kSecCSCheckAllArchitectures` "validate all architectures included"; `kSecCSCheckNestedCode` "locate and recursively check embedded code"; `kSecCSStrictValidate` "perform additional checks to verify that the bundle is not structured in a way that would allow tampering"; read on 25 December 2026 for issue #458: `kSecCSSingleThreaded` "Perform all resource validation serially on a single thread instead of dispatching work in parallel."
- [S7] `man spctl`, macOS 27.3: "`-a, --assess` Requests that spctl perform an assessment on the files given."; "If an assessment operation results in denial but no other problem has occurred, the exit code is three."
- [S8] GitHub, REST API, "Get the latest release": "The latest release is the most recent non-prerelease, non-draft release"; usable "without authentication … if only public resources are requested"; an asset carries `name`, `size`, `browser_download_url` and `digest` (`sha256:…`, which may be null). https://docs.github.com/en/rest/releases/releases
- [S9] GitHub, rate limits: "The primary rate limit for unauthenticated requests is 60 requests per hour." https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api
- [S10] `man ditto`, macOS 27.3: `-x -k` extracts a PKZip archive; "`--qtn` Preserve quarantine information. As of Mac OS X 10.5, `--qtn` is the default." Read on 14 December 2026: "`--acl` Preserve Access Control Lists (ACLs). As of Mac OS X 10.5, `--acl` is the default."; "`--noextattr` Do not preserve extended attributes (requires `--norsrc`)."
- [S11] `man rename`, macOS 27.3: `RENAME_SWAP` "will cause the source and target to be atomically swapped", "on file systems that support it"; `[ENOTSUP] flags has a value that is not supported by the file system`.
- [S12] `man open`, macOS 27.3.
- [S13] Apple Developer Forums, thread 724969, "App Translocation Notes": "There is no supported way to detect if your app is being run translocated." https://developer.apple.com/forums/thread/724969
- [S14] Homebrew, Cask Cookbook: "auto_updates: true. Asserts that the cask artifacts auto-update. Use if Check for Updates… or similar is present in an app menu". https://docs.brew.sh/Cask-Cookbook
- [S15] Apple Developer Forums, thread 666452: "The com.apple.quarantine extended attribute is not considered API. If you're writing code to quarantine or unquarantine a file, use the quarantine API"; "Most Unix-y tools don't quarantine their downloads, including curl and scp." https://developer.apple.com/forums/thread/666452
- [S16] Foundation's `NSURL.h` in the macOS 27.2 SDK: `NSURLVolumeSupportsSwapRenamingKey`, "`true` if the volume supports `renamex_np(2)`'s `RENAME_SWAP` option", macOS 10.12 and later.
- [S17] Homebrew 7.0.18, its own code: `Library/Homebrew/cask/cask.rb` (`auto_updates_app?`, `outdated_version`) and the text of `HOMEBREW_UPGRADE_AUTO_UPDATES_CASKS` in `env_config.rb`: "`brew upgrade` will automatically upgrade casks with `auto_updates true` when Homebrew detects that the version in the app bundle is older than the version in the tap"; "This is the default unless `$HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS` is set."
- [S18] `man 7 symlink`, macOS 27.3, read on 14 December 2026: of a symbolic link's own mode, "the access permissions are ignored".
- [S19] `man cp`, macOS 27.3, read on 14 December 2026: "If the destination file does not exist, the mode of the source file is used as modified by the file mode creation mask (umask, see csh(1))."
- [S20] Apple's published Security source, https://github.com/apple-oss-distributions/Security at commit db15acbe6a7f257a859ad9a3bb86097bfe0679d9, folder `OSX/libsecurity_codesigning/lib/`, read on 25 December 2026: in `SecStaticCode::validateResources` (StaticCode.cpp), `kSecCSSingleThreaded` turns off the parallel path; `LimitedAsync` (csutilities.cpp) then runs every resource's validation on the calling thread, and otherwise may enqueue it on Dispatch's default global queue, after which the check waits for that work (`group.wait()` in StaticCode.cpp; the wait's own definition is not in that folder). The flag does not reach the other waits of the check: `SecTrustEvaluate` in `verifySignature` (StaticCode.cpp) and, for a bundle with a stapled ticket, the synchronous `ticket-register` message to the system's policy service (`registerStapledTicket`, by way of notarization.cpp and xpcengine.cpp). The published source may be older than the Security framework in the macOS a user runs.
- Agent Inbox's own design page for updates, `docs/architecture/updates.md` in that repository, for the shape of the flow.
