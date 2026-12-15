# Mac App Store: the answer for #213

Draft of 14 December 2026, written against `main` at 2147a66. Part of #213. The owner has not approved it.

Issue #213 asks whether MacMosh can be distributed in the Mac App Store, and what would have to change. It is done when it holds "a written answer: yes, with the list of changes and their cost; or no, with the rule that stops it", and it names "a sandboxed trial build that connects to a remote Mac" as the proof for a yes.

This document has every line that Apple's pages and the code can settle today. Every line that needs the trial says **not measured yet**. The trial is the sitting in [`../../sittings/app-store-trial.md`](../../sittings/app-store-trial.md); it has not run, and it waits for the owner's answers to questions 1, 3 and 4 below.

## The verdict

**As MacMosh ships: no.** Two rules stop it, each already broken by the shipped app:

- **2.4.5 (i), the sandbox.** `App/MacMosh.entitlements` holds one key, `com.apple.security.automation.apple-events`, and no `com.apple.security.app-sandbox`. A test pins that: `AppBundleTests.theEntitlementsFileHasOnlyAppleEvents` (`Tests/MacMoshKitTests/AppBundleTests.swift`).
- **2.4.5 (vii), updates.** MacMosh updates itself from its GitHub releases (`Sources/MacMoshKit/Update/`; the address it asks is in `Sources/MacMoshKit/Update/ReleaseFeed.swift`).

**As a separate store edition: not measured yet.** Whether a sandboxed edition still counts as a yes depends on what it must keep, and that is question 2, which is open. The trial gives the facts; question 2 gives the bar.

## The rules, one line each

Apple's words are quoted in full under Sources. "As shipped" is what MacMosh does today. "Store edition" is what a sandboxed edition would have to do, and which trial step settles it.

| Rule | What it asks | As shipped | Store edition |
|---|---|---|---|
| 2.4.5 (i) | Sandboxed | **Fails.** No `app-sandbox` key (see the verdict) | The trial's whole purpose. T0 checks the sandbox was in force; T1, T3, T5, T5b, T6 and T7 check what still works. Not measured yet |
| 2.4.5 (ii) | Packaged with Xcode's technologies, no third-party installer; one self-contained bundle; no code or resources in shared locations | MacMosh is built with Swift Package Manager and `scripts/build-app.sh`, with no Xcode project. Whether that counts as "technologies provided in Xcode" is unverified. On the Mac you sit at, the app keeps its files in the person's own `Library/Application Support/MacMosh` and its key in `~/.ssh` (`Sources/MacMoshKit/Model/Paths.swift`) | Whether (ii) applies to the script, `tmux.conf`, desk list and login agent MacMosh puts on another Mac, at the person's request, is unverified. No trial step settles it; only review does |
| 2.4.5 (iii) | No auto-launch or login-time code without consent; no processes left running after quit without consent | On `main` the app registers no login item on the Mac you sit at (no `SMAppService` in `Sources/`). On the remote Mac the host script installs a login agent that starts the desk server (`Sources/MacMoshKit/Setup/Removal.swift` lists it) | Whether (iii) applies to a login agent on another Mac is unverified. PR #252, not merged, adds a login item for the app itself; Apple's way to register one is `SMAppService` |
| 2.4.5 (iv) | No downloading or installing code that adds features or changes the app | The in-app updater downloads a new copy of the app. The checklist's fixes run `brew install mosh` on the Mac you sit at and `brew install mosh tmux` on the remote Mac, in a terminal tab, when the person asks (`Sources/MacMoshKit/Setup/Checklist.swift`) | The updater goes (see (vii)). Whether (iv) covers the Homebrew installs, or the host script copied from inside the app to another Mac, is unverified. The table below turns the Homebrew installs into Copy Command buttons as a precaution |
| 2.4.5 (v) | No root, no setuid | MacMosh itself never runs as root. Its `sudo` commands (`pmset`, `fdesetup authrestart`, `shutdown -r now`) run on the remote Mac, in a terminal tab, and the person types the password into ssh (`Sources/MacMoshKit/Setup/PowerPlanner.swift`, `Sources/MacMoshKit/Connect/Recovery.swift`) | Whether (v) covers `sudo` the person types on another Mac is unverified |
| 2.4.5 (vi) | No license screen, license keys or own copy protection | **Met.** A search of `Sources/` for "licen" finds only the About section's licence line, `Open source under the MIT licence.` (`Sources/MacMoshKit/Board/SettingsPage.swift:179`), and the code that shows it; no licence key or copy-protection check | Met, unchanged |
| 2.4.5 (vii) | Updates only through the Mac App Store | **Fails.** The in-app updater (see the verdict) | The updater off in the store edition: no update rows, no scheduled check. Size S |
| 2.4.5 (viii) | No deprecated or optionally installed technologies | MacMosh relies on mosh, which the person installs with Homebrew, and on tmux on the remote Mac | Whether a mosh the person installs is an "optionally installed technology" is unverified. Only review settles it |
| 2.4.5 (ix) | All language support in one bundle | **Met, from the build script.** The repository has no `.lproj`, `.strings` or `.xcstrings` file; every word is in the code. `scripts/build-app.sh` puts only `Assets.car` and `AppIcon.icns` into `Contents/Resources`. No built bundle was listed for this document | Met, unchanged |
| 2.5.2 | No reading or writing outside the container; no downloading code that changes features | Fails with (i): the app is not sandboxed, so it reads and writes the person's real home | T1 shows where the store copy's files land; T3 and T7 show what its ssh can read. Not measured yet |

Two more of Apple's rules bear on the store edition:

- **Apple events.** Apple lists "Sending Apple Events to arbitrary apps" among what App Sandbox does not allow. MacMosh opens a desk by scripting iTerm2 or Terminal. A sandboxed app needs a scripting-targets entitlement or an Apple events temporary exception for that. iTerm2's scripting definition declares no scripting access groups, and Terminal's on macOS 27.3 declares none either, so the temporary exception is the only fit. Apple calls such an exception temporary and says an app "should not plan to use it indefinitely". Whether App Review accepts it for Terminal and iTerm2 is unverified; only a submission settles it.
- **The `macmosh` command.** Apple says a command-line tool inside a sandboxed app "must inherit the containing app's sandbox configuration", and such a tool carries exactly two keys. Whether the bundled helper still runs when a terminal starts it is T6. Not measured yet.

## What the trial measures

| Step | What it settles | Control | Store |
|---|---|---|---|
| T1 | Where a sandboxed MacMosh keeps its files | not measured yet | not measured yet |
| T0 | Whether the ad hoc sandbox was in force | not run | not measured yet |
| T3 | A status check over the app's own ssh | not measured yet | not measured yet |
| T6 | The helper typed into Terminal | not measured yet | not measured yet |
| T2 | Which list the helper reads when the store copy starts it | not run | not measured yet |
| T4 | The app copying its script to the remote Mac | not measured | not measured |
| T5 | Opening a desk in iTerm2, through Apple events | not measured yet | not measured yet |
| T5b | Opening a desk in Terminal, through a command file | not measured yet | not measured yet |
| T5c | mosh run straight from a file, if the helper cannot | not run | not measured yet |
| T7 | A key in `~/.ssh`, with the read-only exception | not measured yet | not measured yet |

T4 is not measured by design: at the same script version the app copies nothing, and an older script needs a second user account on the remote Mac (question 4 (b)).

## What a store edition would change

Written down, built by nobody. The sizes are the design's estimates.

| Change | Size | Note |
|---|---|---|
| An edition value read from `Info.plist` once at launch and passed down | S | Overlaps PR #252's changes to `Info.plist` and `MacMoshApp.swift` |
| A separate bundle identifier | S | The log's subsystem is also the bundle identifier constant (`Sources/MacMoshKit/Menu/MenuLog.swift`) |
| The updater off: a new store result in `UpdateFeasibility`, no update rows, no scheduled check | S | 2.4.5 (vii) |
| Homebrew: `brew install mosh` on the Mac you sit at, `brew install mosh tmux` on the remote Mac, and `prepare --install-homebrew` become Copy Command buttons | S to M | Whether (iv) or (viii) covers them is unverified; this is a precaution |
| Separate signing files for the app and the helper; a store option in `build-app.sh` and `sign-app.sh`; a store check in `release-checks.sh` | M | The helper carries exactly two keys |
| Key and known hosts inside the container | S if T1 shows the home resolves there; M otherwise | Whether a sandboxed ssh given an empty settings file with `-F` stops reading the real `~/.ssh` is unverified, and no trial step reaches it |
| Every setup flow that runs `macmosh` in a tab (pair, prepare and its fixes, remove, unlock, power, restarting the desk server) moves into the app, or the helper learns to find the container | L to XL | Today each runs outside the sandbox and reads the terminal's home. Pairing also needs the person's password typed into `ssh-copy-id`, which needs a terminal |
| If T5 or T6 fails: tabs run mosh straight from a command file, not the helper | L | A container path holds "Application Support", with a space, which the tab line's safe characters do not allow (`Sources/MacMoshKit/Terminal/TabCommand.swift`). It drops what the helper does before and after connecting: the status check and its saved result, the retry after a lost connection, the message that waits for a key at the end, and tab records and titles. Bringing a tab forward still needs Apple events |
| The `macmosh` command for Terminal | depends on T6 | |
| A key the person chose in `~/.ssh` | depends on T7 | Needs the `~/.ssh` temporary exception, which only Apple's 2017 archive describes; a review risk |
| Two editions on one Mac, sharing one remote Mac | M | A protocol change makes the older edition show the script as outdated (`Sources/MacMoshKit/Status/StateResolver.swift`). Store review delays make that likelier. The newer edition copies its script over the older one's by itself (`Sources/MacMoshKit/Menu/ScriptUpdates.swift`) |
| Store signing, the App Store Connect record, review notes that describe the host script and login agent plainly, review before each update | M, owner only | Needs the membership in question 5 |
| Landing-page wording | S, owner's call | `MarketingPageTests` refuses "App Store" on the page today |

## Two builds, one code base

The issue asks "whether two builds (sandboxed for the store, not sandboxed for the download and Homebrew) can share one code base without two sets of behaviour to test."

One code base, yes: every row above is a switch on one edition value or a separate signing file, not a second app. Whether there are two sets of behaviour to test is not measured yet, and it turns on T5 and T6:

- **If the helper runs in a tab for the store copy (T5, T5b and T6 pass),** desks open the same way in both builds. What differs is where files live and how setup flows run. That is a second set of paths to test, not a second way to connect.
- **If it does not,** the store edition opens desks by running mosh straight from a command file. That drops the status check, the retry, the closing message and the tab records, so desks behave differently in the two builds. That is the "two sets of behaviour" the issue asks about.

## Unverified

Settled only by the trial:

- Whether an ad hoc sandboxed signature is enforced like a store one (T0 answers the first half).
- Where a sandboxed MacMosh's home resolves (T1).
- Whether a sandboxed child `osascript`'s Apple events count as the app's (T5).
- Whether a sandboxed ssh reaches the ssh agent's socket or the name-lookup socket (T3, T7).
- Whether a helper signed only with `inherit` runs when a terminal starts it (T6).
- Whether a terminal or shell that is not sandboxed may read or write a file inside a sandboxed app's container, and whether macOS asks (T5c).

Settled by neither the trial nor Apple's pages:

- Whether ssh finds keys and known hosts from the password database's home. ssh builds the path of the person's settings file from it; how it finds keys was not read.
- Whether a sandboxed ssh given an empty settings file with `-F` stops reading the real `~/.ssh`.
- Whether App Review accepts the Apple events and `~/.ssh` temporary exceptions today.
- Whether a bundle built with Swift Package Manager and `build-app.sh` meets 2.4.5 (ii)'s "technologies provided in Xcode".
- Whether 2.4.5 (ii) to (iv) apply to files MacMosh puts on another Mac; whether (viii) covers a mosh the person installed; whether (v) covers `sudo` the person types on another Mac.
- The current wording of App Store Connect's form for explaining a temporary exception.

## Questions for the owner

All five are open. They are the design's questions for #213.

1. **Run the trial, or answer from Apple's pages alone?** (a) Run the trial (the design's recommendation). (b) Write "no for now" from the pages and stop. (c) Mark #213 not planned and stop.
2. **What must a store edition keep to count as "yes, as a different edition"?** (a) The full core path, including opening desks in tabs (recommended). (b) Status and Copy Command only. (c) Any sandboxed build that connects.
3. **The control copy and the real MacMosh share one support folder.** (a) Quit the real MacMosh, back up its folder, let the control use it, restore and check it, then reopen the app (recommended). (b) Run the control under a second user account on the Mac you sit at. (c) A separate folder through `MACMOSH_SUPPORT_DIR`, once its way into an app started from Finder and into a tab's helper is proven.
4. **The remote Mac during the trial.** (a) The agent adds the store key's one line to `authorized_keys` after a dated copy, removes only that line at the end, and removes the trial desk Shed; nothing else changes (recommended). (b) Run the trial against a second user account on the remote Mac, which also lets T4 be measured.
5. **If the trial passes, what next?** (a) File a store-edition issue and stop there; no Apple program membership or App Store signing now (recommended). (b) Enrol for App Store distribution if needed, which costs money and creates an App Store Connect record, and submit a test build to App Review to settle the exceptions. (c) Nothing more.

## Sources

Every Apple page below was read again on 14 December 2026, as its JSON or HTML form.

- **The store requires the sandbox.** "To distribute a macOS app through the Mac App Store, you must enable the App Sandbox capability."
  https://developer.apple.com/documentation/security/app-sandbox
- **App Review Guidelines**, page footer "Last Updated: October 16, 2026". https://developer.apple.com/app-store/review/guidelines/ . Section 2.4.5, "Apps distributed via the Mac App Store have some additional requirements to keep in mind":
  - (i) "They must be appropriately sandboxed, and follow macOS File System Documentation."
  - (ii) "must be packaged and submitted using technologies provided in Xcode; no third-party installers allowed. They must also be self-contained, single app installation bundles and cannot install code or resources in shared locations."
  - (iii) "may not auto-launch or have other code run automatically at startup or login without consent nor spawn processes that continue to run without consent after a user has quit the app."
  - (iv) "may not download or install standalone apps, kexts, additional code, or resources to add functionality or significantly change the app from what we see during the review process."
  - (v) "may not request escalation to root privileges or use setuid attributes."
  - (vi) "may not present a license screen at launch, require license keys, or implement their own copy protection."
  - (vii) "must use the Mac App Store to distribute updates; other update mechanisms are not allowed."
  - (viii) "may not use deprecated or optionally installed technologies (such as Java)."
  - (ix) "Apps must contain all language and localization support in a single app bundle."
  - 2.5.2: "Apps should be self-contained in their bundles, and may not read or write data outside the designated container area, nor may they download, install, or execute code which introduces or changes features or functionality of the app, including other apps."
  - 4.7: "Apps may offer certain software that is not embedded in the binary, specifically HTML5 and JavaScript mini apps and mini games, streaming games, chatbots, and plug-ins. Additionally, retro game console and PC emulator apps can offer to download games." The design reads this as not covering a host script. That is the design's reading, not Apple's words.
  - The issue quoted the same 2.4.5 text when it was read on 30 November 2026.
- **What the sandbox does not allow.** "Sending Apple Events to arbitrary apps" (listed as incompatible with App Sandbox); "The sandboxed app doesn't have unrestricted access to the user's home folder."; "If your macOS app embeds a command-line tool, that tool must inherit the containing app's sandbox configuration."
  https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox
- **The container.** "When your sandboxed app launches for the first time, macOS creates a sandbox container on the file system (in `~/Library/Containers`) and associates it with your app."; "Your app has full read and write access to its sandbox container, and can run programs located there as well."; "If your app tries to access the sandbox container owned by another app, the system asks the person using your app whether to grant access."; "Your app can't automatically gain full disk access through an entitlement or with code".
  https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox
- **Child processes.** "New processes inherit the sandbox of their parent." `man sandbox` (section 7), read on macOS 27.3 on 14 December 2026.
- **The helper's two keys.** "a child target must use exactly two App Sandbox entitlement keys: com.apple.security.app-sandbox and com.apple.security.inherit. If you specify any other App Sandbox entitlement, the system aborts the child process."
  https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html (archive). The current page agrees: "check that the tool is signed with just these two entitlements".
  https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app
- **Network.** `com.apple.security.network.client`: "A Boolean value indicating whether your app may open outgoing network connections." and "For UDP sockets, the network entitlements restrict both initiation and data flow. For example, an app with only the client entitlement enabled can send, but not receive, data. Apps using UDP usually require both entitlements." The store copy does not need the server key, because mosh runs under the terminal, not under the app (`Sources/macmosh/ConnectCommand.swift`).
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.client
- **Apple events exception.** "with App Sandbox you cannot send Apple events to other apps unless you configure a scripting-targets entitlement or an apple-events temporary exception entitlement."; "When an app you are scripting does not provide scripting access groups, use the apple-events temporary exception entitlement instead. This entitlement contains an array of strings, each of which should contain the bundle identifier of an app to which you want to send Apple events."; `com.apple.security.temporary-exception.apple-events`: "Enables sending of Apple events to one or more destination apps."
  https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html (archive, last updated 2017-03-27)
- **Temporary means temporary.** Technical Q&A QA1888: "this type of entitlement is intended to be temporary, and your app should not plan to use it indefinitely" and "requesting apple-events temporary exception entitlements for the Finder and System Events will likely result in rejection during the app review process".
  https://developer.apple.com/library/archive/qa/qa1888/_index.html
- **Scripting access groups.** iTerm2: a count of `access-group` in the installed iTerm2 3.7.9's `/Applications/iTerm.app/Contents/Resources/iTerm2.sdef` is 0, on macOS 27.3 on 14 December 2026. Its source at tag `v20261214-nightly` also has 0.
  https://raw.githubusercontent.com/gnachman/iTerm2/v20261214-nightly/iTerm2.sdef
  Terminal: a count of `access-group` in `/System/Applications/Utilities/Terminal.app/Contents/Resources/Terminal.sdef` is 0, on macOS 27.3 on 14 December 2026. The sitting counts both again on the Mac you sit at.
- **Bundle identifiers.** `com.apple.Terminal` (Terminal 2.15) and `com.googlecode.iterm2` (iTerm2 3.7.9), read with `plutil -p` from each app's `Info.plist` on macOS 27.3 on 14 December 2026.
- **The `~/.ssh` exception.** "your app has access only to its container, to its application group containers, to locations that are POSIX world-readable, and to locations in the file system that the user indicates direct intent to use"; "Each string must start with a slash ( / ) character"; "If a path you provide specifies a directory rather a file, you must end the path with a slash character."; "Do not use a read/write entitlement when a read-only entitlement will do."; `com.apple.security.temporary-exception.files.home-relative-path.read-only`: "Enables read-only access to the specified files or subdirectories in the user's home directory."; a temporary exception is explained in the "App Sandbox Entitlement Usage Information" section in App Store Connect. Same archive page as the Apple events exception.
  Apple's current entitlement indexes list no temporary-exception key: a search of both pages' JSON for "temporary" found none on 14 December 2026.
  https://developer.apple.com/documentation/bundleresources/security-entitlements and https://developer.apple.com/documentation/bundleresources/entitlements
- **All files.** `com.apple.security.files.all`, "A Boolean value that indicates whether the app may have access to all files.", is marked deprecated in macOS 10.11.
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.files.all
- **The Apple Events key MacMosh ships.** "A Boolean value that indicates whether the app may prompt the user for permission to send Apple events to other apps."
  https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events
- **Hardened runtime.** "To upload a macOS app to be notarized, you must enable the Hardened Runtime capability." https://developer.apple.com/documentation/security/hardened-runtime . For store apps the helper-tool page above says to add it, "which isn't necessary for App Store apps but is best practice for new code."
- **Login items.** `SMAppService` registers `LoginItems`, `LaunchAgents` and `LaunchDaemons` as helper executables for an app.
  https://developer.apple.com/documentation/servicemanagement/smappservice
- **Seeing what the sandbox refused.** "Use Console to identify violations"; the search lines `subsystem:com.apple.sandbox.reporting` and `category:violation`; and "The message names the process that violated the App Sandbox restrictions, the violating action".
  https://developer.apple.com/documentation/security/discovering-and-diagnosing-app-sandbox-violations
- **ssh and the home folder.** OpenSSH's `ssh.c` calls `pw = getpwuid(getuid());` (line 664), builds the settings path as `"%s/%s", pw->pw_dir, _PATH_SSH_USER_CONFFILE` (lines 581-582) and keeps the home as `cinfo->homedir = xstrdup(pw->pw_dir);` (line 1417). Keys and known hosts go through `tilde_expand_filename(..., getuid())` (lines 1538 and 2410), which lives in `misc.c`; that file was not read. Fetched from tag `V_10_6_P2`, whose header reads `$OpenBSD: ssh.c,v 1.642 2026/09/23`. Which OpenSSH macOS ships was not checked.
  https://raw.githubusercontent.com/openssh/openssh-portable/V_10_6_P2/ssh.c

This project:

- The trial: [`../../sittings/app-store-trial.md`](../../sittings/app-store-trial.md) and its signing files in [`../../sittings/app-store-trial/`](../../sittings/app-store-trial/)
- The v1 design ruled the store out without a test: "The Mac App Store. Its sandbox gets in the way of an app that runs `ssh`, mosh and Homebrew tools." ([`2026-11-18-macmosh-v1-design.md`](2026-11-18-macmosh-v1-design.md))
