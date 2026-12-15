# In-app updates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A MacMosh that has the updater finds a newer GitHub release once a day, says so in Settings' About section and in one menu line, and on two clicks downloads it, checks it with Apple's signature and Gatekeeper, swaps itself for it and reopens as the new version, with a way back when the new version does not start (issue #231, for 1.1.0).

**Architecture:** Every rule lives in `MacMoshKit/Update/`: a pure reader of GitHub's answer (`ReleaseFeed`), a state file (`UpdateStateStore`), a downloader, a stager with the signature and Gatekeeper checks behind protocols, a feasibility check, an installer (one atomic swap, then the waiter), the start-up steps, and one `@MainActor` state machine (`UpdateController`) that the window and the menu draw. Network, checkers, renames, the waiter's launch and the window's busy flag are injected, so every test runs in temporary folders. The app only draws `UpdateRows` (words and buttons worked out in MacMoshKit) and wires the real parts.

**Tech Stack:** Swift 6 (MacMoshKit, the SwiftUI app), Swift Testing, Foundation (`URLSession`, `Process`, `JSONSerialization`), CryptoKit (`SHA256`), Security (`SecCode`, `SecStaticCode`, `SecRequirement`), Darwin (`renamex_np`, `lstat`, `access`), `/usr/bin/ditto`, `/usr/sbin/spctl`, `/usr/bin/open`, `/bin/sh`, `/usr/bin/codesign` (tests only), bash for `scripts/ci/drive-window.sh`, GitHub Actions YAML.

**Spec:** docs/superpowers/specs/2026-12-03-in-app-updates-design.md (approved by the owner on 3 December 2026). Every word a person sees and every number below is copied from it; where this plan and the design differ, the design wins and the builder stops and says so.

## Global Constraints

- **Pull requests, in this order.** PR A: `feat/231-updates-logic`, which already holds the design and this plan, Tasks 1 to 13. PR B: `feat/231-updates-window`, Tasks 14 to 22, made from `main` after PR A merged. PR C: `feat/231-updates-cask`, Tasks 23 to 25, made from `main` after PR B merged and before the 1.1.0 version pull request. Never `main`. Tests first, one commit per task; a change after review is a new commit (no amend, no rebase, no force-push). `main` is protected (up to date with `main`, `check (macos-15)` and `check (macos-26)` passing); bring a branch up to date with `git merge origin/main`.
- **Only these paths change.** PR A: the design and this plan (already committed), `Sources/MacMoshKit/Update/*` (new), `Sources/MacMoshKit/Model/Paths.swift` (three properties), `Tests/MacMoshKitTests/Update*Tests.swift`, `Tests/MacMoshKitTests/ReleaseFeedTests.swift`, `Tests/MacMoshKitTests/ReleaseCheckerTests.swift`, `Tests/MacMoshKitTests/Support/{FakeNetwork,TestApps,UpdateFakes}.swift`. No view, menu, setting or workflow. PR B: the files its tasks name. PR C: `.github/workflows/macos-release-protected.yml` (one line), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`, `docs/releasing.md`. Never `host/macmosh-host` (so `scripts/embed-host-script.sh` is not needed), never `scripts/check.sh`, never `.github/workflows/macos-release.yml` (its hand start stays until the proof of design section 9 has run).
- **No new dependency.** Foundation, CryptoKit, Security, Darwin, AppKit and SwiftUI, and tools that ship with macOS (`/usr/bin/ditto`, `/usr/sbin/spctl`, `/usr/bin/open`, `/bin/sh`; `/usr/bin/codesign` in tests). `Package.swift` does not change (swift-argument-parser stays the only package, for the command).
- **Nothing about the signing certificate**, its name or the team's identifier is written anywhere in the repository, in code, tests, comments, fixtures or pull request text. The app reads what it needs from its own signature.
- **Tests never touch the network, the real `~/Library/Application Support`, `/Applications` or the real app.** Everything runs in folders from `temporaryPaths()` or `FileManager.default.temporaryDirectory`; the network (`UpdateNetwork`), the checkers (`SignatureChecker`, `GatekeeperChecker`), the renames (`BundleRenamer`), the waiter's launch (`WaiterLauncher`) and the process runner (`CommandRunner`) are protocols with stand-ins. `scripts/check.sh` fails any test that contains `Paths.standard(`. Real `/usr/bin/ditto`, `/bin/sh` and `/usr/bin/codesign` may run in tests, on temporary folders only. The real `URLSessionUpdateNetwork` and the real `SpctlChecker` on a real app are not run by any test.
- **Nothing else changes for a person:** no change to the menu-bar icon, no notification, no `macmosh` subcommand, no download or install without a click.
- **Words.** Every word a person sees is one of design section 1's lines, defined once in `UpdateWords` (Task 15) and pinned by a test; no other words, labels or help lines (no "Saved." line for the checkbox, no VoiceOver label beyond those words; a progress value is a number). Straight `'` as the design writes it; `…` is U+2026. Public text says "remote Mac", never "workhorse"; sample names only (alex, Attic, Spare, Den, Loft, Shed).
- **Exact values, from the design:**
  - feed `GET https://api.github.com/repos/shariqh/macmosh/releases/latest`, headers exactly `Accept: application/vnd.github+json` and `User-Agent: MacMosh/<version>`, 15-second limit, no credentials, no cookies;
  - tag `vX.Y.Z`; asset `MacMosh-X.Y.Z.zip` at exactly `https://github.com/shariqh/macmosh/releases/download/vX.Y.Z/MacMosh-X.Y.Z.zip`; size 1 to 200,000,000 bytes; digest `sha256:<64 hex>`, else (digest null) the first 64 hex characters of the asset `MacMosh-X.Y.Z.zip.sha256` at its own exact address; Release Notes only when `html_url` is exactly `https://github.com/shariqh/macmosh/releases/tag/vX.Y.Z`;
  - redirects: at most 5, HTTPS only, no credentials, only to `release-assets.githubusercontent.com` or `objects.githubusercontent.com`;
  - `Application Support/MacMosh/Updates/` mode 0700, one `download-<16 hex>` folder per download mode 0700; marker `Updates/installing`; state `Application Support/MacMosh/updates.json`, `"schema": 1`;
  - staged folder `<folder of the app>/.MacMosh-update-<16 random hex>`, mode 0700; `/usr/bin/ditto -x -k <zip> <folder>`; exactly one item, a real directory `MacMosh.app`;
  - Developer ID requirement `anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists`; flags `kSecCSCheckAllArchitectures`, `kSecCSCheckNestedCode`, `kSecCSStrictValidate`;
  - `/usr/sbin/spctl --assess --type execute <staged app>`, accepted only on exit 0;
  - `renamex_np(staged app, installed app, RENAME_SWAP)`; waiter `/bin/sh`, waits up to 60 seconds for the process, then `/usr/bin/open <installed app>`, then up to 30 seconds for the marker, then `/usr/bin/open <old app>`;
  - automatic check due 24 hours after the last answered check; looked at 30 seconds after start, then every hour; Check Now never twice within 10 seconds; clean-up of folders older than one hour;
  - `settings.json` key `checksForUpdates`, absent meaning on.
- **Commands for workers.** Every build and test as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, output to `<scratch>/231-<task>.txt`, reading only the failing tail; one build or test command at a time; never `scripts/check.sh` locally (GitHub runs it); `shellcheck` every changed shell script as `scripts/check.sh` does (`shellcheck scripts/ci/drive-window.sh`). No `rm` in the worker's own commands (`mv` to `~/.Trash`), no inline `bash -c` or `sh -c` typed by the worker (the waiter's `/bin/sh -c` inside the app and its tests is the design's), no `sudo`, no `kill` by pattern.
- **Pushing and pull requests are the coordinator's.** A builder commits and stops; it never pushes, opens a pull request or runs `ask.sh`. Where a task's last step says to review with `ask.sh`, push or open a pull request, the coordinator does that after the task's review.
- **Commits** end with the two lines `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and `Claude-Session: https://claude.ai/code/session_01PZpW6zGnQsd6MPmxEPkj8F`, and use the repository's no-reply address (repo-local git config, already set).
- **Logs** (`MenuLog.write`) take only the fixed lines of `UpdateLog` (Task 1): versions and fixed words, never an address, a digest or a path.

## Review Focus

Five inputs that would bite a person, most likely first. Each has a test in the task that owns it.

1. **A copy run from Downloads or from the zip's folder** (macOS gives it a randomized `/AppTranslocation/` path), or from a disk image. It must not try to swap; the button stays `Download`, opens the release page, and the grey line says `Move MacMosh to Applications to update from here.` Task 8 `aTranslocatedCopyIsToldToMove`; Task 13 `anOfferThisCopyCantInstallOpensThePage`; Task 15 `aCopyThatCantUpdateShowsDownloadAndTheGreyLine`.
2. **No network or GitHub's limit at the automatic check** (a laptop on a train, an office behind one address). Nothing shows, the last-check time does not move, and the check is tried again at the next hourly look; only Check Now says `Couldn't check for updates.` Task 13 `aFailedAutomaticCheckShowsNothingAndIsTriedNextHour`.
3. **The download stops half-way** (Wi-Fi drops, the lid closes). No partial file is left, the old app keeps working, the line is `The download didn't finish.`, and Download works again. Task 5 `aStreamThatStopsLeavesNothing`; Task 13 `eachFailureShowsItsLineAndKeepsTheOffer`.
4. **Install and Restart while the window is making, renaming or removing a desk, or naming a window.** The button is off and the controller refuses, so nothing quits under a running desk action. Task 16 `anyActionRunningIsTrueWhileADeskIsMade`; Task 15 `installIsOffWhileAWindowActionRuns`; Task 13 `installIsRefusedWhileAWindowActionRuns`.
5. **A new version that does not start.** The waiter opens the old app from the staged folder, the old app swaps itself back and quits, the waiter reopens it, and Settings says `Version 1.1.0 wasn't installed.` Task 10 `theMarkerThatStaysOpensTheOldAppToo`; Task 12 `theOldAppFromTheStagedFolderSwapsItselfBack`; Task 13 `aVersionThatWasntInstalledIsShownUntilTheNextCheck`.

## What the reading settled (2026-12-03, read only)

- `MacMoshInfo.version` (`Sources/MacMoshKit/MacMoshKit.swift:3`) is the running version; `scripts/build-app.sh:132` writes the same text into `CFBundleShortVersionString`. `MacMoshInfo.bundleID` is `io.github.shariqh.macmosh`.
- The release zip is made with `ditto -c -k --norsrc --noextattr --noacl --keepParent` (`scripts/release-checks.sh:350`), so it holds exactly `MacMosh.app` and no `._` entries; its checksum file is `shasum -a 256` output, `<64 hex>  MacMosh-X.Y.Z.zip` (`:368`). Publish refuses a tag other than `v$RELEASE_VERSION` (`.github/workflows/macos-release-protected.yml:486`), names the zip `MacMosh-$RELEASE_VERSION.zip` (`:482`), uploads it and its `.sha256` (`:670`), and marks the release latest (`make_latest=true`, `:682`).
- The app is not sandboxed and is signed with the hardened runtime (`App/MacMosh.entitlements`, `scripts/sign-app.sh:83-90`).
- `ProcessRunner.run` waits for its child, so the waiter needs its own launcher. `CommandRunner` and `FakeRunner` (`Tests/MacMoshKitTests/Support/FakeRunner.swift`) fit ditto and spctl.
- `WorkhorseStore.loadSettings`/`saveSettings` (`Sources/MacMoshKit/Model/WorkhorseStore.swift:89-105`) decode with `JSONDecoder` (unknown keys ignored, an absent optional is nil) and re-encode the whole `AppSettings`; `SettingsWriter.saveTerminal` loads, changes one field and saves, so a new optional field survives a terminal save.
- The look's allowed controls (look design section 5, "The allowed controls", and main window design 7.2): Button, Text, TextField, Toggle, radio-group, segmented or pop-up `Picker`, `List`; "`ProgressView`, `Form` and `DisclosureGroup` are not on the list and are not used". `Link` is not on the list. `LookColor.text` asserts in debug builds that a pair is in `Look.pairs` (`Sources/MacMoshApp/Window/LookColors.swift:22-26`); `warm` (accent-text) is only in `Look.reservedPairs`, whose contrast is already tested (`LookTests.swift:22`).
- The menu draws only `MenuOnScreen.shown` (`Sources/MacMoshApp/MenuContent.swift`), which changes only through `HoldStill` (issue #107: a change to an open menu closes its submenu). Open MacMosh is a plain button outside `MenuLines`, so the log's `lines=` count is not changed by it.
- "An action of the window is running" is `WindowActionRunner.making` non-empty or any `busy` entry (`Sources/MacMoshKit/Board/WindowActionRunner.swift:74-76`), which covers New desk, Clone, Rename, Remove, naming a window, Start again and Forget.
- `BoardOnScreen.ask(.settings)` delivers a page to the window (`BoardOnScreen.swift:138`); `WindowSelection.settings` exists.
- Window samples are `SampleWindow` cases (`Sources/MacMoshKit/Board/SampleWindow.swift:10-41`) built by `SampleRun.named`; `SampleWindowTests` loops over `SampleWindow.allCases` (`:84`, `:123`); the drive runs one function per sample in its run list (`scripts/ci/drive-window.sh:2878-2892`); `into_view`, `expect_value`, `click_id`, `wait_id`, `gone_id`, `val`, `checked`, `settings_file`, `applog`, `max find top` are its helpers.

## Open points, each with a recommendation

1. **Progress bar and link under the look's rules.** `ProgressView` and `Link` are not on the look's list of allowed controls. **Decided by the coordinator on 2026-12-03:** the bar is the system's own, a determinate linear `ProgressView(value:)`, which joins the allowed controls. The list's reason for leaving controls out is the menu-tracking signal, which a progress bar cannot touch, and the owner's rule is "what we see as standard in today's apps"; a hand-drawn bar would also need its own VoiceOver value. Release Notes is a plain `Button` in accent-text on the surface (not `Link`, so the samples' stand-in for `open` is the one thing that opens an address), which moves that pair from `reservedPairs` to `pairs` (Task 17). Task 22 writes both into look design section 5 and 6.9.
2. **spctl's output in the log.** Design 5 rule 4 logs what `spctl` prints; design 11 forbids paths in log lines, and `spctl` prints the path. Planned: the staged app's path is replaced by `MacMosh.app`, line breaks by ` | `, cut at 200 characters (Task 1).
3. **The `.sha256` fallback redirects.** Its exact address answers with a redirect like the zip's, so the same redirect rules (4.2 step 2) apply to it (Task 3).
4. **A waiter that cannot start after the swap.** Planned: swap back at once (the old process still runs and is the one that changes the bundle), clear the attempt and the marker, and show the swap's line, rather than quit with nothing to reopen (Task 11). **Planner's choice.**
5. **A swap back (4.5 step 2) that fails.** Planned: keep running from the staged folder, record and show `Version X.Y.Z wasn't installed.`, and never clean up the folder that holds the running app (Task 12). **Planner's choice; a double failure the coordinator may want handled differently.**

## Pull request A: the logic in MacMoshKit

Nothing calls this code yet. All new files go in `Sources/MacMoshKit/Update/`; tests in `Tests/MacMoshKitTests/`.

### Task 1: Versions, outcomes and log lines

**Files:** Create `Update/UpdateVersion.swift`, `Update/UpdateFailure.swift`, `Update/UpdateLog.swift`. Test: `UpdateVersionTests.swift` (suite `UpdateVersionTests`).

**Interfaces.** Produces, for every later task:
```swift
public struct UpdateVersion: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int
    /// "X.Y.Z": three parts of ASCII digits, 1 to 9 digits each, no leading zero except "0" itself; nothing else.
    public init?(_ text: String)
    public init(_ major: Int, _ minor: Int, _ patch: Int)
    public var description: String          // "1.1.0"; also its Codable form (a single string)
}
public enum UpdateFailure: Error, Sendable, Equatable {
    case couldntCheck, downloadStopped, mismatch, notSigned, gatekeeper, swapFailed
    case notInstalled(UpdateVersion)
}
public enum Infeasible: String, Sendable, Equatable { case moveToApplications, cannotReplace, fromSource }
public enum UpdateLog {   // every line starts "update: "; versions and fixed words only
    public static func checkStarted(manual: Bool) -> String        // "update: check (manual)" / "(automatic)"
    public static func answered(_ offer: UpdateVersion?) -> String  // "update: answered, offer 1.1.0" / "update: answered, no offer"
    public static let checkFailed = "update: check failed"
    public static func cannotUpdateHere(_ why: Infeasible) -> String // "update: this copy can't update itself (moveToApplications)"
    public static let downloadStarted = "update: download started"
    public static func downloadEnded(_ failure: UpdateFailure?) -> String  // "update: download ok" / "update: download failed (mismatch)"
    public static let downloadCancelled = "update: download cancelled"
    public static func staged(_ failure: UpdateFailure?) -> String  // "update: staged ok" / "update: staged failed (notSigned)"
    /// "update: gatekeeper exit 3: MacMosh.app: rejected | source=…": `output` with every `app` path replaced by
    /// "MacMosh.app", line breaks by " | ", trailing space dropped, cut at 200 characters (open point 2).
    public static func gatekeeper(exit: Int32, output: String, app: String) -> String
    public static func installing(from: UpdateVersion, to: UpdateVersion) -> String // "update: installing 1.0.0 to 1.1.0"
    public static let swapped = "update: swapped"
    public static let swapFailed = "update: swap failed"
    public static let waiterFailed = "update: the waiter did not start; swapped back"
    public static func startedAsNew(_ v: UpdateVersion) -> String  // "update: 1.1.0 started"
    public static let wayBack = "update: the new version did not start; swapping back"
    public static let installedRunning = "update: the installed app is running; quitting"
    public static func notInstalled(_ v: UpdateVersion) -> String  // "update: 1.1.0 was not installed"
    public static func cleaned(_ count: Int) -> String              // "update: cleaned 2 folders"
}
```
The failure's log word is its case name (`notInstalled` without the version).

- [ ] **Step 1: Write the failing tests.**
```swift
@Suite struct UpdateVersionTests {
    @Test(arguments: ["1.1.0", "0.0.1", "10.20.300", "999999999.0.0"]) func theseAreVersions(_ t: String) {
        #expect(UpdateVersion(t)?.description == t) }
    @Test(arguments: ["", "1.1", "1.1.0.1", "v1.1.0", "01.1.0", "1.01.0", "1.1.0-beta", "1.1.0 ", " 1.1.0", "1..0",
                      "+1.1.0", "1.1.x", "1000000000.0.0", "１.1.0"]) func theseAreNot(_ t: String) { #expect(UpdateVersion(t) == nil) }
    @Test func theyCompareByNumber() {
        #expect(UpdateVersion(1, 10, 0) > UpdateVersion(1, 9, 9) && UpdateVersion(2, 0, 0) > UpdateVersion(1, 99, 99))
        #expect(UpdateVersion("1.1.0")! == UpdateVersion(1, 1, 0)) }
    @Test func itIsAStringInJSON() throws {
        #expect(String(decoding: try JSONEncoder().encode([UpdateVersion(1, 1, 0)]), as: UTF8.self) == "[\"1.1.0\"]") }
    @Test func theLogLinesHoldNoPath() {
        let line = UpdateLog.gatekeeper(exit: 3, output: "/tmp/x/.MacMosh-update-0123456789abcdef/MacMosh.app: rejected\nsource=Unnotarized Developer ID\n",
                                        app: "/tmp/x/.MacMosh-update-0123456789abcdef/MacMosh.app")
        #expect(line == "update: gatekeeper exit 3: MacMosh.app: rejected | source=Unnotarized Developer ID")
        #expect(UpdateLog.gatekeeper(exit: 0, output: String(repeating: "a", count: 500), app: "/x").count == "update: gatekeeper exit 0: ".count + 200)
        #expect(UpdateLog.downloadEnded(.mismatch) == "update: download failed (mismatch)")
        #expect(UpdateLog.staged(.notInstalled(UpdateVersion(1, 1, 0))) == "update: staged failed (notInstalled)")
        #expect(UpdateLog.answered(UpdateVersion(1, 1, 0)) == "update: answered, offer 1.1.0")
    }
}
```
- [ ] **Step 2: Run** `swift test --filter UpdateVersionTests` · Expected: FAIL (no `UpdateVersion`).
- [ ] **Step 3: Implement** the three files. `UpdateVersion` parses by splitting on `.` and checking each part's scalars are in `0`...`9`; its `Codable` is a single-value string that throws on a bad one.
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update Tests/MacMoshKitTests/UpdateVersionTests.swift && git commit -m "Updates: versions, outcomes and the fixed log lines (issue #231)"`

### Task 2: Reading GitHub's answer (design 4.1)

**Files:** Create `Update/ReleaseFeed.swift`. Test: `ReleaseFeedTests.swift` (suite `ReleaseFeedTests`).

**Interfaces.** Consumes `UpdateVersion`. Produces:
```swift
public struct UpdateOffer: Sendable, Equatable {
    public var version: UpdateVersion
    public var zipAddress: URL                // ReleaseFeed.assetAddress(zipName, version)
    public var size: Int64
    public var sha256: String?                // 64 lower-case hex; nil until the checksum file is read
    public var checksumAddress: URL?          // set only when the digest was null
    public var showsReleaseNotes: Bool        // html_url == releasePage(version)
    public var releasePage: URL { get }       // ReleaseFeed.releasePage(version), always
}
public enum FeedReading: Sendable, Equatable {
    case unreadable                           // the body is not a JSON object
    case noOffer                              // anything design 4.1.4 does not allow
    case offer(UpdateOffer)                   // sha256 set
    case needsChecksum(UpdateOffer)           // digest null: sha256 nil, checksumAddress set
}
public enum ReleaseFeed {
    public static let latestAddress: URL      // https://api.github.com/repos/shariqh/macmosh/releases/latest
    public static func headers(appVersion: String) -> [String: String]   // ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/<v>"]
    public static let checkTimeout: Duration = .seconds(15)
    public static let answerLimit = 1_000_000      // bytes of the feed's body (planner's choice)
    public static let checksumLimit = 4_096        // bytes of the .sha256 file (planner's choice)
    public static let sizeLimit: Int64 = 200_000_000
    public static func zipName(_ v: UpdateVersion) -> String             // "MacMosh-1.1.0.zip"
    public static func checksumName(_ v: UpdateVersion) -> String        // "MacMosh-1.1.0.zip.sha256"
    public static func assetAddress(_ name: String, _ v: UpdateVersion) -> URL  // https://github.com/shariqh/macmosh/releases/download/v1.1.0/<name>
    public static func releasePage(_ v: UpdateVersion) -> URL           // https://github.com/shariqh/macmosh/releases/tag/v1.1.0
    public static func read(_ body: Data, running: UpdateVersion, highestVerified: UpdateVersion?) -> FeedReading
    /// The first 64 characters of a `.sha256` file, lower-cased, when all 64 are hex; else nil.
    public static func checksum(fromFile body: Data) -> String?
}
```
**Rules.** Read with `JSONSerialization`. An offer needs: `draft == false` and `prerelease == false` (Bool; anything else is no offer); `tag_name` = `"v"` + a valid `UpdateVersion`; that version `> running` and `>= highestVerified` when there is one (design 5 rule 6; equal to the mark is allowed); in `assets`, exactly one element whose `name` is `zipName`, whose `browser_download_url` equals `assetAddress(zipName)` as a string, and whose `size` is an integer in 1...200,000,000; its `digest`: a string `sha256:` + exactly 64 characters of `[0-9a-fA-F]` (lower-cased) gives `.offer`; null or absent gives `.needsChecksum` only when exactly one asset is named `checksumName` with `browser_download_url` equal to `assetAddress(checksumName)`, else `.noOffer`; any other digest is `.noOffer`. `showsReleaseNotes` is `html_url == releasePage(version).absoluteString`; a different one keeps the offer.

- [ ] **Step 1: Write the failing tests.** A helper `answer(tag: "v1.1.0", draft: false, prerelease: false, html: <exact page>, assets: [zip()])` builds the JSON; `zip(name:size:url:digest:)` defaults to the exact name, `12_345_678`, the exact address and `"sha256:" + String(repeating: "ab", count: 32)`; `sum()` is the `.sha256` asset at its exact address. `let v100 = UpdateVersion(1, 0, 0)`.
```swift
@Test func aGoodAnswerIsAnOffer() {
    #expect(ReleaseFeed.read(answer(), running: v100, highestVerified: nil) == .offer(UpdateOffer(
        version: UpdateVersion(1, 1, 0),
        zipAddress: URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")!,
        size: 12_345_678, sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)))
}
@Test func theAddressesAreTheDesigns() {
    #expect(ReleaseFeed.latestAddress.absoluteString == "https://api.github.com/repos/shariqh/macmosh/releases/latest")
    #expect(ReleaseFeed.headers(appVersion: "1.0.0") == ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/1.0.0"])
    #expect(ReleaseFeed.releasePage(UpdateVersion(1, 1, 0)).absoluteString == "https://github.com/shariqh/macmosh/releases/tag/v1.1.0")
    #expect(ReleaseFeed.checkTimeout == .seconds(15) && ReleaseFeed.sizeLimit == 200_000_000)
}
@Test func draftsAndPrereleasesAreNoOffer()            // draft true; prerelease true; draft "false" (a string) → .noOffer
@Test(arguments: ["1.1.0", "v1.1", "v1.1.0-beta", "v1.1.0.1", "v01.1.0", "V1.1.0", "v1.1.0 "])
func theTagMustBeVAndThreeNumbers(_ tag: String)       // → .noOffer
@Test func onlyAHigherVersionIsOffered()                // running 1.1.0 with v1.1.0; running 1.0.0 with v0.9.9 → .noOffer
@Test func theMarkIsAFloor()                           // highestVerified 1.2.0: v1.1.0 → .noOffer; v1.2.0 → .offer
@Test func theZipMustBeNamedAndPlacedExactly()          // name "MacMosh-1.1.0-arm64.zip"; two assets with the zip's name;
    // url + "?x=1"; "http://github.com/…"; "https://github.com/alex/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip";
    // no assets key → each .noOffer
@Test(arguments: [(0, false), (1, true), (200_000_000, true), (200_000_001, false), (-1, false)])
func theSizeMustBeBetweenOneAnd200MB(_ size: Int, _ offered: Bool)
@Test func aMalformedDigestIsNoOffer()                 // "sha1:<40 hex>", "sha256:" + 63 hex, "sha256:" + 64 "z", "SHA256:<64 hex>", 7 → .noOffer
@Test func anUpperCaseDigestIsLowerCased()             // "sha256:" + 64 "AB" → sha256 == 64 "ab"
@Test func aNullDigestAsksForTheChecksumFile() {
    // digest NSNull, and digest key absent, with sum() → .needsChecksum(offer: sha256 nil,
    // checksumAddress "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip.sha256");
    // without sum(), or with sum() at another address → .noOffer
}
@Test func theChecksumFileGivesItsFirst64HexCharacters() {
    let hex = String(repeating: "0f", count: 32)
    #expect(ReleaseFeed.checksum(fromFile: Data("\(hex)  MacMosh-1.1.0.zip\n".utf8)) == hex)
    #expect(ReleaseFeed.checksum(fromFile: Data(hex.uppercased().utf8)) == hex)
    #expect(ReleaseFeed.checksum(fromFile: Data(String(hex.dropLast()).utf8)) == nil)
    #expect(ReleaseFeed.checksum(fromFile: Data(("g" + hex.dropFirst()).utf8)) == nil)
}
@Test func releaseNotesOnlyAtTheExactPage()             // html ".../tag/v1.1.0/" or missing → offer with showsReleaseNotes false
@Test func onlyAnObjectIsReadable()                     // "not json", "[]", "\"x\"" → .unreadable; "{}" → .noOffer
```
- [ ] **Step 2: Run** `swift test --filter ReleaseFeedTests` · Expected: FAIL.
- [ ] **Step 3: Implement** `ReleaseFeed`, with a header comment quoting design 4.1 and source [S8].
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/ReleaseFeed.swift Tests/MacMoshKitTests/ReleaseFeedTests.swift && git commit -m "Updates: GitHub's answer read into an offer or none, design 4.1 (issue #231)"`

### Task 3: The network protocol, the redirect rules and the check

**Files:** Create `Update/UpdateNetwork.swift`, `Update/ReleaseChecker.swift`, `Tests/MacMoshKitTests/Support/FakeNetwork.swift`. Test: `ReleaseCheckerTests.swift` (suite `ReleaseCheckerTests`).

**Interfaces.** Consumes Task 2. Produces:
```swift
public struct UpdateHTTPResponse: Sendable {
    public var status: Int
    public var location: String?                       // the Location header, as sent
    public var body: AsyncThrowingStream<Data, Error>   // empty for a redirect
}
public protocol UpdateNetwork: Sendable {
    /// One GET, never following a redirect, with no cookies, no credentials and no cache. `timeout` is the longest
    /// silence allowed. Throws on a transport error; the body stream throws if the transfer breaks.
    func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse
}
public enum FetchProblem: Error, Sendable, Equatable { case transport, status(Int), badRedirect, tooManyRedirects }
public enum UpdateFetch {
    public static let redirectHosts: Set<String> = ["release-assets.githubusercontent.com", "objects.githubusercontent.com"]
    public static let maxRedirects = 5
    /// The URL to go to next, or nil when design 4.2 step 2 refuses it: https only, host in `redirectHosts`, no user or
    /// password, no port other than none or 443. A relative Location resolves against `from` (so it stays on github.com
    /// and is refused).
    public static func allowedRedirect(_ location: String, from: URL) -> URL?
    /// GETs `start` (the exact asset address) and follows at most 5 redirects by these rules; the 200 response's body.
    public static func follow(_ start: URL, network: UpdateNetwork, headers: [String: String],
                              timeout: Duration) async throws -> AsyncThrowingStream<Data, Error>   // throws FetchProblem
}
/// The real one: an ephemeral URLSession (`httpCookieAcceptPolicy = .never`, `httpShouldSetCookies = false`,
/// `urlCredentialStorage = nil`, `urlCache = nil`, `requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData`), a
/// delegate that answers `willPerformHTTPRedirection` with nil (so the 3xx is the response) and refuses every
/// authentication challenge but server trust (`.performDefaultHandling`), and a data task whose `didReceive data`
/// feeds the stream. Not run by any test.
public final class URLSessionUpdateNetwork: UpdateNetwork, @unchecked Sendable { public init() }

public enum UpdateCheckOutcome: Sendable, Equatable {
    case answered(UpdateOffer?)   // GitHub answered with a JSON object; the offer has its sha256
    case failed                   // no answer: transport, a status other than 200, a body over the limit, not an object,
                                  // or a checksum file that could not be fetched or read
}
public protocol UpdateChecking: Sendable {
    func check(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome
}
public struct ReleaseChecker: UpdateChecking {
    public init(network: UpdateNetwork, appVersion: String)
}
```
`ReleaseChecker.check`: one `get(ReleaseFeed.latestAddress, headers: ReleaseFeed.headers(appVersion:), timeout: .seconds(15))`; only status 200 is read, at most `answerLimit` bytes; `.unreadable` → `.failed`; `.noOffer` → `.answered(nil)`; `.offer` → `.answered(offer)`; `.needsChecksum` → `UpdateFetch.follow(checksumAddress, headers: ["User-Agent": "MacMosh/<v>"], timeout: .seconds(15))`, at most `checksumLimit` bytes, `ReleaseFeed.checksum(fromFile:)`; nil or any `FetchProblem` → `.failed` (planner's choice: no "answer" until the digest is known, so the next hourly look tries again).

`FakeNetwork` (test support): `final class FakeNetwork: UpdateNetwork, @unchecked Sendable`, built from `[String: Reply]` keyed by absolute URL string, with `enum Reply { case ok([Data]); case status(Int); case redirect(String); case breaksAfter([Data]); case transportError; case gate([Data], Gate) }` (`Gate` is an actor the test opens), recording `requests: [(url: String, headers: [String: String], timeout: Duration)]`; an unknown URL is `.transportError`.

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func theCheckIsOneRequestWithTheDesignsHeaders() async {
    let net = FakeNetwork([latest: .ok([answer()])])
    #expect(await ReleaseChecker(network: net, appVersion: "1.0.0").check(running: v100, highestVerified: nil) == .answered(offer110))
    #expect(net.requests.map(\.url) == ["https://api.github.com/repos/shariqh/macmosh/releases/latest"])
    #expect(net.requests[0].headers == ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/1.0.0"] && net.requests[0].timeout == .seconds(15))
}
@Test func noOfferIsStillAnAnswer()                     // draft answer → .answered(nil)
@Test(arguments: [403, 404, 500, 304]) func onlyTwoHundredIsAnAnswer(_ status: Int)   // → .failed
@Test func noNetworkOrABadBodyIsNoAnswer()              // .transportError; "not json"; a body of answerLimit + 1 bytes → .failed
@Test func aNullDigestFetchesTheChecksumFileThroughItsRedirect() async {
    // latest → answer with digest null and sum(); sum's address → .redirect("https://release-assets.githubusercontent.com/x");
    // that → .ok(["\(hex)  MacMosh-1.1.0.zip\n"]) → .answered(offer with sha256 == hex); three requests in that order
}
@Test func aChecksumFileThatCantBeReadIsNoAnswer()      // its address → .status(404); → .ok(["nothing"]) → .failed
@Test(arguments: ["http://release-assets.githubusercontent.com/x", "https://example.com/x",
                  "https://alex:pw@release-assets.githubusercontent.com/x", "https://release-assets.githubusercontent.com:8443/x",
                  "/shariqh/macmosh/x", "https://release-assets.githubusercontent.com.example.com/x"])
func theseRedirectsAreRefused(_ location: String) {
    #expect(UpdateFetch.allowedRedirect(location, from: URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")!) == nil)
}
@Test func theTwoHostsAreAllowed()                      // both hosts, with and without ":443" → their URL
@Test func fiveRedirectsAreFollowedAndSixAreNot() async // a chain of 5 redirects then 200 → body; 6 → throws FetchProblem.tooManyRedirects
```
- [ ] **Step 2: Run** `swift test --filter ReleaseCheckerTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the two files and `FakeNetwork`. `URLSessionUpdateNetwork` compiles but no test runs it.
- [ ] **Step 4: Run** the same filter · Expected: PASS. The real request of design 4.2 step 2 is done (the coordinator, 2026-12-03, against the 1.0.0 release): the zip's and the checksum file's addresses each answer 302 to `release-assets.githubusercontent.com`, which answers 200; no builder makes a request to GitHub.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update Tests/MacMoshKitTests/ReleaseCheckerTests.swift Tests/MacMoshKitTests/Support/FakeNetwork.swift && git commit -m "Updates: the check, redirects by hand and the checksum file's fallback (issue #231)"`

### Task 4: The state file (design 7)

**Files:** Create `Update/UpdateState.swift`. Modify `Sources/MacMoshKit/Model/Paths.swift`. Test: `UpdateStateTests.swift` (suite `UpdateStateTests`).

**Interfaces.** Consumes `UpdateVersion`, `Paths`. Produces:
```swift
extension Paths {   // added in Paths.swift beside settingsFile
    public var updatesDir: URL         // supportDir/Updates
    public var updatesStateFile: URL   // supportDir/updates.json
    public var updatesMarker: URL      // supportDir/Updates/installing
}
public struct UpdateAttempt: Codable, Sendable, Equatable {
    public var from: UpdateVersion, to: UpdateVersion
    public var at: Date
    public var installed: String       // the installed app's path
    public var staged: String          // the staged folder's path; the old app is <staged>/MacMosh.app after the swap
}
public struct UpdateState: Codable, Sendable, Equatable {
    public var schema = 1
    public var highestVerified: UpdateVersion?
    public var lastCheck: Date?
    public var attempt: UpdateAttempt?
    public var notInstalled: UpdateVersion?
    public init()
}
public struct UpdateStateStore: Sendable {
    public init(paths: Paths)
    /// The file as read. Absent or unreadable: `UpdateState()`. A higher schema: only `highestVerified` (when readable).
    public func load() -> UpdateState
    /// Writes a temporary file beside it at 0600 and renames it into place, making supportDir at 0700 as
    /// `WorkhorseStore` does. Does nothing, and returns, when the file on disk has a higher schema.
    public func save(_ state: UpdateState) throws
    /// load, change, save.
    public func update(_ change: (inout UpdateState) -> Void) throws
}
```
Dates are ISO 8601 (`JSONEncoder.dateEncodingStrategy = .iso8601`), keys sorted, pretty-printed, as `WorkhorseStore.makeEncoder`.

- [ ] **Step 1: Write the failing tests** (each on `temporaryPaths()`).
```swift
@Test func thePathsAreTheDesigns() throws {
    let p = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"))
    #expect(p.updatesDir.path == "/x/Support/Updates" && p.updatesStateFile.path == "/x/Support/updates.json"
            && p.updatesMarker.path == "/x/Support/Updates/installing")
}
@Test func anAbsentFileIsEmpty()                        // load() == UpdateState()
@Test func itRoundTripsWithTheDesignsKeys() throws {
    // save a state with every field → load() equals it; the file's top keys == ["attempt","highestVerified","lastCheck",
    // "notInstalled","schema"], attempt's == ["at","from","installed","staged","to"], "schema" is 1, versions are strings;
    // mode 0600; no file starting "." left in supportDir
}
@Test func anUnreadableFileCountsAsEmptyAndIsReplaced()  // "not JSON" → load() == UpdateState(); save works
@Test func aHigherSchemaIsReadForTheMarkOnlyAndNeverOverwritten() throws {
    // file {"schema": 2, "highestVerified": "1.3.0", "lastCheck": "2026-12-03T10:00:00Z", "later": true}
    // load() == UpdateState with highestVerified 1.3.0 and nothing else; save(any) leaves the file's bytes unchanged
}
```
- [ ] **Step 2: Run** `swift test --filter UpdateStateTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "UpdateStateTests|ModelTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateState.swift Sources/MacMoshKit/Model/Paths.swift Tests/MacMoshKitTests/UpdateStateTests.swift && git commit -m "Updates: the state file updates.json, design 7 (issue #231)"`

### Task 5: The downloader (design 4.2)

**Files:** Create `Update/UpdateDownloader.swift`. Test: `UpdateDownloaderTests.swift` (suite `UpdateDownloaderTests`).

**Interfaces.** Consumes `UpdateFetch.follow`, `UpdateOffer`, `Paths.updatesDir`, `UpdateLog`. Produces:
```swift
public protocol UpdateDownloading: Sendable {
    /// The verified zip, `<updatesDir>/download-<16 hex>/MacMosh-X.Y.Z.zip`. `progress` gets bytes / size, rising.
    /// Throws `UpdateFailure.downloadStopped` or `.mismatch`, or `CancellationError`; every throw leaves no folder.
    func download(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
}
public struct UpdateDownloader: UpdateDownloading {
    public static let idleTimeout: Duration = .seconds(60)   // planner's choice: the longest silence, no overall limit
    public init(network: UpdateNetwork, paths: Paths, appVersion: String, log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) })
}
```
Steps: `updatesDir` made (0700, set again if it existed); `download-<16 hex>` made at 0700 (hex from `UInt8.random`, 8 bytes); `follow(offer.zipAddress, headers: ["User-Agent": "MacMosh/<v>"], timeout: idleTimeout)`; the chunks are written to `MacMosh-X.Y.Z.zip.part` through a `FileHandle` and into `SHA256` (CryptoKit) as they come; a running count above `offer.size` stops at once. At the stream's end: count == size and hex digest == `offer.sha256` → rename `.part` to `zipName`; else `.mismatch`. A nil `offer.sha256` is `.mismatch` before any request. `FetchProblem`, a thrown stream or a write error → `.downloadStopped`. `Task.isCancelled` checked per chunk → `CancellationError`. Every throw removes the folder (`defer`-style cleanup), and logs `downloadEnded`/`downloadCancelled`.

- [ ] **Step 1: Write the failing tests** (FakeNetwork; the zip address redirects once to `https://release-assets.githubusercontent.com/z`; body `Data(repeating: 7, count: 300_000)` in 3 chunks; `offer.size` and `sha256` from that body).
```swift
@Test func aGoodDownloadIsRenamedIntoItsFolder() async throws {
    // returns <updatesDir>/download-<16 hex>/MacMosh-1.1.0.zip (regex ^download-[0-9a-f]{16}$ on the folder);
    // updatesDir and the folder are 0700; the folder holds only the zip; its bytes are the body;
    // progress values rise and the last is 1.0; every request's headers == ["User-Agent": "MacMosh/1.0.0"]
}
@Test func aRedirectToAnotherHostLeavesNothing()        // redirect to https://example.com/z → .downloadStopped; updatesDir has no download-*
@Test func sixRedirectsLeaveNothing()                   // → .downloadStopped
@Test func aStreamLongerThanTheSizeStops()             // a body one byte longer than offer.size → .mismatch; nothing left
@Test func aShortStreamIsAMismatch()                    // size − 1 bytes, clean end → .mismatch; nothing left
@Test func aWrongDigestLeavesNothing()                  // → .mismatch
@Test func aStreamThatStopsLeavesNothing()              // Review Focus 3: .breaksAfter(first chunk) → .downloadStopped; nothing left
@Test func aStatusOtherThan200LeavesNothing()           // 404 after the redirect → .downloadStopped
@Test func cancelLeavesNothing() async {                // .gate: cancel the task while the gate is shut → CancellationError; nothing left
}
```
- [ ] **Step 2: Run** `swift test --filter UpdateDownloaderTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateDownloader.swift Tests/MacMoshKitTests/UpdateDownloaderTests.swift && git commit -m "Updates: the downloader, capped, hashed and removed on any failure, design 4.2 (issue #231)"`

### Task 6: The signature and Gatekeeper checkers (design 5 rules 2 to 4)

**Files:** Create `Update/UpdateCheckers.swift`, `Tests/MacMoshKitTests/Support/TestApps.swift`. Test: `UpdateCheckersTests.swift` (suite `UpdateCheckersTests`).

**Interfaces.** Produces:
```swift
public protocol SignatureChecker: Sendable {
    /// Rule 2: SecCodeCopySelf, then SecCodeCheckValidity against `developerIDRequirement`.
    func runningIsDeveloperID() -> Bool
    /// Rule 3: SecStaticCodeCreateWithPath(app), then SecStaticCodeCheckValidityWithErrors(flags, requirement), the
    /// requirement being the running app's designated one (SecCodeCopyDesignatedRequirement on SecCodeCopySelf).
    func satisfiesRunningApp(_ app: URL) -> Bool
}
public struct CodeSignatureChecker: SignatureChecker {
    public static let developerIDRequirement = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    public static let flags: SecCSFlags   // kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate
    public enum Requirement: Sendable { case runningApp; case text(String) }   // `.text` for tests only
    public init(requirement: Requirement = .runningApp)
}
public struct GatekeeperAnswer: Sendable, Equatable { public var accepted: Bool; public var exitCode: Int32; public var output: String }
public protocol GatekeeperChecker: Sendable { func assess(_ app: URL) async -> GatekeeperAnswer }
public struct SpctlChecker: GatekeeperChecker {
    public static let timeout: Duration = .seconds(60)   // planner's choice
    public init(runner: CommandRunner)
}
```
`SpctlChecker.assess` runs `/usr/sbin/spctl ["--assess", "--type", "execute", app.path]`, environment `[:]`, no stdin; `accepted` only for exit 0 and not timed out; `output` is stdout + stderr. Nothing parses the output.

`TestApps` (test support, used again in Tasks 7, 9, 11, 12): `enum TestApps { static func make(at app: URL, id: String = "io.github.shariqh.macmosh", version: String, sign: Signing = .none) throws }` with `enum Signing { case none, adHoc }`; it writes `Contents/Info.plist` (`CFBundleIdentifier`, `CFBundleShortVersionString`, `CFBundleExecutable` `MacMosh`, `CFBundlePackageType` `APPL`), copies `/usr/bin/true` to `Contents/MacOS/MacMosh`, writes `Contents/Resources/version.txt` holding the version, and for `.adHoc` runs `/usr/bin/codesign --force --sign - <app>` through `ProcessRunner`. `static func version(of app: URL) -> String?` reads `version.txt`. `static func zip(_ app: URL, to zip: URL, keepAttributes: Bool = false) async throws` runs `/usr/bin/ditto -c -k --norsrc --noextattr --noacl --keepParent` (or `-c -k --keepParent` with `keepAttributes`).

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func theRequirementAndFlagsAreTheDesigns() {
    #expect(CodeSignatureChecker.developerIDRequirement == "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists")
    #expect(CodeSignatureChecker.flags.rawValue == SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate).rawValue)
}
@Test func theTestProcessIsNotADeveloperIDBuild() { #expect(!CodeSignatureChecker().runningIsDeveloperID()) }
@Test func anUnsignedAppIsRefused()                     // .text("identifier \"io.github.shariqh.macmosh\"") on an unsigned app → false
@Test func anAdHocAppIsRefusedByAnAppleAnchor()         // .text("anchor apple generic and identifier \"io.github.shariqh.macmosh\"") → false
@Test func anAdHocAppPassesItsIdentifierUntilItIsChanged() throws {
    // .text("identifier \"io.github.shariqh.macmosh\"") on an ad hoc app → true (the checker can accept);
    // then append a byte to Contents/Resources/version.txt → false
}
@Test func spctlIsAskedExactlyAndOnlyZeroAccepts() async {
    // FakeRunner answering exit 0, 3, 1, and timedOut: argv == ["/usr/sbin/spctl", "--assess", "--type", "execute", <path>],
    // environment == [:], timeout == .seconds(60); accepted == [true, false, false, false]; output carries stdout and stderr
}
```
- [ ] **Step 2: Run** `swift test --filter UpdateCheckersTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the checkers (a header comment citing design sources S4, S5, S6, S7) and `TestApps`.
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateCheckers.swift Tests/MacMoshKitTests/UpdateCheckersTests.swift Tests/MacMoshKitTests/Support/TestApps.swift && git commit -m "Updates: Apple's signature and Gatekeeper as the rules of trust, design 5 (issue #231)"`

### Task 7: The stager (design 4.3)

**Files:** Create `Update/UpdateStager.swift`. Test: `UpdateStagerTests.swift` (suite `UpdateStagerTests`).

**Interfaces.** Consumes Tasks 1, 2, 6. Produces:
```swift
public struct StagedUpdate: Sendable, Equatable {
    public var folder: URL                     // <folder of the app>/.MacMosh-update-<16 hex>
    public var app: URL { get }                // folder/MacMosh.app
}
public protocol UpdateStaging: Sendable {
    /// Unpacks and checks. Success removes the zip's download folder (only when its name matches
    /// ^download-[0-9a-f]{16}$) and returns the staged app; any failure removes the staged folder and that download
    /// folder and throws `.mismatch`, `.notSigned`, `.gatekeeper` or `.swapFailed`.
    func stage(zip: URL, offer: UpdateOffer) async throws -> StagedUpdate
}
public struct UpdateStager: UpdateStaging {
    public static let folderPrefix = ".MacMosh-update-"
    public static let dittoTimeout: Duration = .seconds(120)   // planner's choice
    public init(installedApp: URL, bundleID: String, runner: CommandRunner, signature: SignatureChecker,
                gatekeeper: GatekeeperChecker, log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) })
}
```
In order, the first failure giving its outcome (planner's mapping, as design section 1 groups them): the staged folder can't be made at 0700 → `.swapFailed`; `/usr/bin/ditto ["-x", "-k", zip, folder]` not exit 0 → `.mismatch`; the folder's entries (`contentsOfDirectory`, hidden ones included) are not exactly `["MacMosh.app"]`, or `lstat` says it is not a directory (a link included) → `.mismatch`; `Contents/Info.plist`'s `CFBundleIdentifier` != `bundleID` or `CFBundleShortVersionString` != `offer.version.description` → `.mismatch`; `signature.satisfiesRunningApp` false → `.notSigned`; `gatekeeper.assess` not accepted → `.gatekeeper` (log `UpdateLog.gatekeeper`); `URLResourceValues.quarantineProperties` of the staged app non-nil → `.gatekeeper` (planner's choice: the design gives the quarantine refusal no line of its own; it is Gatekeeper's side). Logs `UpdateLog.staged`.

- [ ] **Step 1: Write the failing tests.** Real `ProcessRunner` for ditto; stand-in checkers (`StubSignature(accepts: Bool)`, `StubGatekeeper(accepts: Bool)`) recording the URL they were asked about. Layout: `<tmp>/Applications/MacMosh.app` installed (version 1.0.0); the zip in `<tmp>/support/Updates/download-0123456789abcdef/`.
```swift
@Test func aGoodZipIsStagedBesideTheApp() async throws {
    // staged.folder's parent == <tmp>/Applications; its name matches ^\.MacMosh-update-[0-9a-f]{16}$; mode 0700;
    // staged.app == folder/MacMosh.app with version 1.1.0; both checkers were asked about staged.app;
    // the download folder is gone
}
@Test func zeroOrTwoItemsAreRefused()                   // a zip of an empty folder; a zip holding MacMosh.app and notes.txt → .mismatch
@Test func aLinkNamedMacMoshAppIsRefused()              // the zip holds a symbolic link MacMosh.app → .mismatch
@Test func aWrongIdentifierOrVersionIsRefused()         // id "io.github.alex.other"; version 1.2.0 for an offer of 1.1.0 → .mismatch
@Test func aSignatureRefusalIsNotSignedAndGatekeeperIsNotAsked()
@Test func aGatekeeperRefusalIsGatekeeper()
@Test func aQuarantinedAppIsRefused() async throws {
    // set quarantineProperties ([kLSQuarantineTypeKey: kLSQuarantineTypeWebDownload]) on the test app, zip it with
    // keepAttributes: true → .gatekeeper
}
@Test func everyRefusalRemovesTheStagedFolderAndTheDownload()   // after each case above: no .MacMosh-update-* in <tmp>/Applications, no download folder
```
- [ ] **Step 2: Run** `swift test --filter UpdateStagerTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateStager.swift Tests/MacMoshKitTests/UpdateStagerTests.swift && git commit -m "Updates: the stager, unpacked beside the app and checked there, design 4.3 (issue #231)"`

### Task 8: When a copy cannot update itself (design 6)

**Files:** Create `Update/UpdateFeasibility.swift`. Test: `UpdateFeasibilityTests.swift` (suite `UpdateFeasibilityTests`).

**Interfaces.** Consumes `SignatureChecker`, `Infeasible`. Produces:
```swift
public struct FileFacts: Sendable {
    public var volumeIsReadOnly: @Sendable (URL) -> Bool   // URLResourceValues.volumeIsReadOnly, false when unknown
    public var volumeSupportsSwap: @Sendable (URL) -> Bool // URLResourceValues.volumeSupportsSwapRenaming, false when unknown
    public var ownerOf: @Sendable (URL) -> uid_t?          // lstat's st_uid; nil when it can't be read
    public var me: uid_t                                  // getuid()
    public static let system: FileFacts
}
public struct UpdateFeasibility: Sendable {
    public init(installedApp: URL, signature: SignatureChecker, facts: FileFacts = .system)
    /// nil when this copy can update itself. No side effects.
    public func check() -> Infeasible?
}
```
In the design's table order: the app's path contains `/AppTranslocation/`, or its volume is read-only → `.moveToApplications`; the app's folder is not a real directory (`lstat`: a directory, not a link), or `access(folder, W_OK | X_OK) != 0`, or `ownerOf(app) != me`, or `!volumeSupportsSwap(app)` → `.cannotReplace`; `!signature.runningIsDeveloperID()` → `.fromSource`.

- [ ] **Step 1: Write the failing tests** (temporary folders; `StubSignature(developerID: true)` unless named).
```swift
@Test func aTranslocatedCopyIsToldToMove()             // Review Focus 1: <tmp>/AppTranslocation/0A1B/d/MacMosh.app → .moveToApplications,
                                                       // also with developerID false (the table's order)
@Test func aReadOnlyVolumeIsToldToMove()               // facts.volumeIsReadOnly → true → .moveToApplications
@Test func aFolderThisUserCantWriteCantBeReplaced()    // folder 0555 → .cannotReplace (skipped when getuid() == 0); mode put back after
@Test func aFolderThatIsALinkCantBeReplaced()          // <tmp>/link → <tmp>/real; app at <tmp>/link/MacMosh.app → .cannotReplace
@Test func anAppOfAnotherUserCantBeReplaced()          // facts.ownerOf → me + 1 → .cannotReplace
@Test func aVolumeThatCantSwapCantBeReplaced()        // facts.volumeSupportsSwap → false → .cannotReplace; .system says true for a temporary folder on this Mac
@Test func aBuildFromSourceIsSaid()                    // developerID false → .fromSource
@Test func aGoodCopyCanUpdate()                        // → nil
```
- [ ] **Step 2: Run** `swift test --filter UpdateFeasibilityTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, with a header comment quoting design section 6 and sources S3, S13.
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateFeasibility.swift Tests/MacMoshKitTests/UpdateFeasibilityTests.swift && git commit -m "Updates: when a copy cannot update itself, design 6 (issue #231)"`

### Task 9: The swap (design 4.4 step 3)

**Files:** Create `Update/UpdateSwap.swift`. Test: `UpdateSwapTests.swift` (suite `UpdateSwapTests`).

**Interfaces.** Produces:
```swift
public enum RenameFailure: Error, Sendable, Equatable { case unsupported, failed(Int32) }   // errno
public protocol BundleRenamer: Sendable {
    /// renamex_np(a, b, RENAME_SWAP). ENOTSUP is `.unsupported`; any other error `.failed(errno)`. A call that
    /// throws has moved nothing.
    func swap(_ a: URL, _ b: URL) throws
}
public struct SystemRenamer: BundleRenamer { public init() }
public enum UpdateSwap {
    /// Afterwards the new app is at `installed` and the old one at `staged`. Throws `UpdateFailure.swapFailed`
    /// with both apps where they were. There is no other way of replacing the app (design 4.4 step 3).
    public static func swap(staged: URL, installed: URL, renamer: BundleRenamer) throws
}
```
One call to `renamer.swap`; `.unsupported` and `.failed` are both `.swapFailed`. No second rename of any kind: a volume that cannot swap is refused earlier, by Task 8's `volumeSupportsSwap`.

- [ ] **Step 1: Write the failing tests.** Two `TestApps` in `<tmp>`: `installed = <tmp>/Applications/MacMosh.app` (1.0.0), `staged = <tmp>/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app` (1.1.0). `FailingRenamer(wrapping: SystemRenamer(), swap: RenameFailure?)` counts the calls it was asked for.
```swift
@Test func theSwapExchangesTheTwoApps() throws {
    try UpdateSwap.swap(staged: staged, installed: installed, renamer: SystemRenamer())
    #expect(TestApps.version(of: installed) == "1.1.0" && TestApps.version(of: staged) == "1.0.0")
}
@Test func aVolumeThatCantSwapIsAFailureWithNothingMoved()  // swap: .unsupported → throws .swapFailed; installed 1.0.0, staged 1.1.0; one call
@Test func anotherSwapErrorIsAFailureWithNothingMoved()     // swap: .failed(EACCES) → the same
@Test func aMissingStagedAppIsAFailure()                    // SystemRenamer, staged path absent → .swapFailed; installed still 1.0.0
```
- [ ] **Step 2: Run** `swift test --filter UpdateSwapTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, citing `man rename` (design S11).
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateSwap.swift Tests/MacMoshKitTests/UpdateSwapTests.swift && git commit -m "Updates: the atomic swap (issue #231)"`

### Task 10: The waiter (design 4.4 step 6)

**Files:** Create `Update/UpdateWaiter.swift`. Test: `UpdateWaiterTests.swift` (suite `UpdateWaiterTests`).

**Interfaces.** Produces:
```swift
public enum UpdateWaiter {
    public static let exitPolls = 120          // × 0.5 s = 60 s for the process to end
    public static let markerPolls = 60         // × 0.5 s = 30 s for the marker to go (design 10.3: may be tuned)
    public static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    /// The constant text. The app always uses the defaults; tests pass a stand-in `open` and fewer polls.
    public static func script(open: String = "/usr/bin/open", exitPolls: Int = UpdateWaiter.exitPolls,
                              markerPolls: Int = UpdateWaiter.markerPolls) -> String
    /// [pid, installed path, marker path or "-", old app path or "-"].
    public static func arguments(pid: Int32, installed: URL, marker: URL?, old: URL?) -> [String]
}
public protocol WaiterLauncher: Sendable { func launch(_ script: String, arguments: [String]) throws }
/// Foundation `Process`: `/bin/sh` with ["-c", script, "macmosh-update-waiter"] + arguments, environment exactly
/// `UpdateWaiter.environment`, current directory "/", stdin, stdout and stderr `FileHandle.nullDevice`; started and
/// never waited on.
public struct ProcessWaiterLauncher: WaiterLauncher { public init() }
```
The script, with `OPEN` replaced by `ShellQuote.posix(open)` and the two numbers by the polls:
```sh
set -u
[ "$#" -eq 4 ] || exit 64
case $1 in ''|*[!0-9]*) exit 64 ;; esac
pid=$1 app=$2 marker=$3 old=$4
n=0
while kill -0 "$pid" 2>/dev/null; do
    n=$((n + 1))
    [ "$n" -le EXIT_POLLS ] || exit 75
    sleep 0.5
done
OPEN "$app"
[ "$marker" = - ] && exit 0
n=0
while [ -e "$marker" ]; do
    n=$((n + 1))
    if [ "$n" -gt MARKER_POLLS ]; then
        [ "$old" = - ] || OPEN "$old"
        exit 0
    fi
    sleep 0.5
done
exit 0
```
- [ ] **Step 1: Write the failing tests.** A stand-in `open` in `<tmp>/open` (mode 0755) that appends `$1` and a new line to `<tmp>/opened.txt`. The script is run with `ProcessRunner().run("/bin/sh", ["-c", script, "waiter"] + args, environment: UpdateWaiter.environment, …)`. `ended` is the pid of a `/usr/bin/true` `Process` already waited on.
```swift
@Test func theWaitsAndThePathAreTheDesigns() {
    #expect(UpdateWaiter.exitPolls == 120 && UpdateWaiter.markerPolls == 60)
    #expect(UpdateWaiter.script().contains("/usr/bin/open \"$app\"") && UpdateWaiter.script().contains("sleep 0.5"))
    #expect(UpdateWaiter.environment == ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
    #expect(UpdateWaiter.arguments(pid: 42, installed: URL(fileURLWithPath: "/A/MacMosh.app"), marker: nil, old: nil) == ["42", "/A/MacMosh.app", "-", "-"])
}
@Test func aProcessThatNeverEndsOpensNothing()          // pid of a running /bin/sleep 30 (stopped by its Process after), exitPolls 4 → exit 75; no opened.txt
@Test func aMarkerAlreadyGoneOpensOnlyTheNewApp()       // marker path that does not exist → exit 0; opened.txt == "<installed>\n"
@Test func theMarkerThatGoesDuringTheWait()             // marker exists; the test removes it once opened.txt has one line → exit 0, one line
@Test func theMarkerThatStaysOpensTheOldAppToo()        // Review Focus 5: markerPolls 4 → exit 0; opened.txt == "<installed>\n<old>\n"
@Test func noMarkerStepWithADash()                      // marker "-" → one line, exit 0
@Test(arguments: [["x", "/a", "-", "-"], ["1", "/a", "-"]]) func badArgumentsChangeNothing(_ args: [String])   // exit 64; no opened.txt
@Test func theLauncherStartsItDetached() async throws   // ProcessWaiterLauncher().launch(script(open: standIn), [ended, installed, "-", "-"]) returns at once; opened.txt has the line within 5 s
```
- [ ] **Step 2: Run** `swift test --filter UpdateWaiterTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateWaiter.swift Tests/MacMoshKitTests/UpdateWaiterTests.swift && git commit -m "Updates: the waiter, constant /bin/sh text that reopens the app (issue #231)"`

### Task 11: The installer (design 4.4)

**Files:** Create `Update/UpdateInstaller.swift`. Test: `UpdateInstallerTests.swift` (suite `UpdateInstallerTests`).

**Interfaces.** Consumes Tasks 4, 8, 9, 10. Produces:
```swift
public enum InstallResult: Sendable, Equatable { case installed, failed }   // installed: the caller quits now
public protocol UpdateInstalling: Sendable {
    func feasibility() -> Infeasible?
    func install(_ staged: StagedUpdate, from: UpdateVersion, to: UpdateVersion) -> InstallResult
}
public struct UpdateInstaller: UpdateInstalling {
    public init(installedApp: URL, paths: Paths, feasibility: UpdateFeasibility, renamer: BundleRenamer,
                launcher: WaiterLauncher, pid: Int32 = getpid(), now: @escaping @Sendable () -> Date = { Date() },
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) })
}
```
`install`: first check again that the staged folder is a real directory (`lstat`, not a link) owned by this user with mode exactly 0700 and that `staged.app` is a real directory — else `.failed` with nothing written (the stager checked this when it made the folder; the click may come hours later); then write `attempt = UpdateAttempt(from, to, at: now(), installed: installedApp.path, staged: staged.folder.path)` with `UpdateStateStore.update`, and create `paths.updatesMarker` (empty, 0600; `updatesDir` made at 0700) — a failure here is `.failed` with nothing swapped; `UpdateSwap.swap(staged: staged.app, installed: installedApp, …)` — on throw: clear the attempt, remove the marker, log `swapFailed`, `.failed`; then `launcher.launch(UpdateWaiter.script(), arguments: UpdateWaiter.arguments(pid:, installed: installedApp, marker: paths.updatesMarker, old: staged.app))` — on throw: swap back with `UpdateSwap.swap(staged: staged.app, installed: installedApp, …)`, clear the attempt, remove the marker, log `waiterFailed`, `.failed` (open point 4). Nothing between the swap and the return reads a file from the app's bundle (design 10.2).

- [ ] **Step 1: Write the failing tests** (temporary support folder and the Task 9 layout; `RecordingLauncher(fails: Bool)`; `UpdateFeasibility` with a stub signature).
```swift
@Test func aGoodInstallRecordsSwapsAndStartsTheWaiter() {
    // .installed; state.attempt == UpdateAttempt(from: 1.0.0, to: 1.1.0, at: <fixed now>, installed: installed.path,
    // staged: <staged folder>.path); the marker exists; installed is 1.1.0, staged.app is 1.0.0;
    // the launcher got (UpdateWaiter.script(), ["\(pid)", installed.path, marker.path, staged.app.path])
}
@Test func aFailedSwapClearsTheAttemptAndTheMarker()    // renamer failing → .failed; attempt nil; no marker; installed still 1.0.0
@Test func aWaiterThatCantStartSwapsBack()              // launcher throws → .failed; installed 1.0.0, staged.app 1.1.0; attempt nil; no marker
@Test func aStateThatCantBeWrittenInstallsNothing()     // supportDir is a plain file → .failed; nothing renamed; launcher not called
@Test func aStagedFolderThatChangedInstallsNothing()    // the staged folder's mode set to 0755; or replaced by a symbolic link to a folder holding a good app → .failed; attempt nil; no marker; nothing renamed
```
- [ ] **Step 2: Run** `swift test --filter UpdateInstallerTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateInstaller.swift Tests/MacMoshKitTests/UpdateInstallerTests.swift && git commit -m "Updates: install, recorded, swapped and handed to the waiter, design 4.4 (issue #231)"`

### Task 12: After a start (design 4.5)

**Files:** Create `Update/UpdateStartup.swift`. Test: `UpdateStartupTests.swift` (suite `UpdateStartupTests`).

**Interfaces.** Consumes Tasks 4, 8, 9, 10. Produces:
```swift
public enum StartupResult: Sendable, Equatable { case carryOn, showNotInstalled(UpdateVersion), quit }
public struct UpdateStartup: Sendable {
    public static let cleanAfter: TimeInterval = 3_600
    public init(paths: Paths, runningApp: URL, runningVersion: UpdateVersion, renamer: BundleRenamer,
                launcher: WaiterLauncher, installedIsRunning: @escaping @Sendable (URL) -> Bool,
                facts: FileFacts = .system, pid: Int32 = getpid(), now: @escaping @Sendable () -> Date = { Date() },
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) })
    /// Design 4.5 steps 1 to 4, in order, synchronously. `.quit` means: quit now, before drawing anything.
    public func run() -> StartupResult
}
public enum UpdateCleanup {
    /// Removes, by exact name (^download-[0-9a-f]{16}$ in `updatesDir`; ^\.MacMosh-update-[0-9a-f]{16}$ in each of
    /// `besides`), only real directories (lstat, not a link) owned by `facts.me` whose modification date is more than
    /// `cleanAfter` before `now`, never `keep` or a folder that contains it. Returns how many went.
    public static func clean(updatesDir: URL, besides: [URL], keep: URL, facts: FileFacts, now: Date) -> Int
}
```
`run()`: read the state once; note the attempt's staged folder's parent for step 4 before anything clears it. Then:
1. attempt present and `runningVersion == to` → remove the marker, clear the attempt, log `startedAsNew`.
2. attempt present, `runningVersion == from` and `runningApp.path == attempt.staged + "/MacMosh.app"` → if `installedIsRunning(URL(fileURLWithPath: attempt.installed))`: log `installedRunning`, return `.quit` with nothing changed. Else log `wayBack`; `UpdateSwap.swap(staged: runningApp, installed: <attempt.installed>, …)`; remove the marker; set `notInstalled = to`, clear the attempt; launch the waiter with `arguments(pid:, installed:, marker: nil, old: nil)`; return `.quit`. If the swap back throws (open point 5): remove the marker, set nothing in `notInstalled`, clear the attempt, log `notInstalled`, return `.showNotInstalled(to)` and keep running.
3. any other attempt (running version neither, or `from` at another path) → remove the marker, clear the attempt, nothing shown (planner's choice).
4. `notInstalled` present (and step 2 did not just set it) → clear it, log `notInstalled`, result `.showNotInstalled(v)`.
5. `UpdateCleanup.clean(updatesDir:, besides: [runningApp's folder] + [the noted parent], keep: runningApp, …)`; log `cleaned(n)` when n > 0. Result `.carryOn` unless set above.

- [ ] **Step 1: Write the failing tests** (Task 9 layout; ages set with `FileManager.setAttributes([.modificationDate: now - 7200])`).
```swift
@Test func theNewVersionClearsTheAttemptAndTheMarker()  // running 1.1.0 at installed → .carryOn; attempt nil; no marker
@Test func theOldAppFromTheStagedFolderSwapsItselfBack() {   // Review Focus 5
    // installed 1.1.0, staged.app 1.0.0, running 1.0.0 from staged.app, marker present →
    // .quit; installed 1.0.0, staged.app 1.1.0; no marker; state.notInstalled == 1.1.0, attempt nil;
    // launcher got (UpdateWaiter.script(), ["\(pid)", installed.path, "-", "-"])
}
@Test func itDoesNothingWhenTheInstalledOneIsRunning() // installedIsRunning true → .quit; no rename; state and marker unchanged
@Test func aSwapBackThatFailsKeepsRunningAndSaysSo()    // renamer failing → .showNotInstalled(1.1.0); attempt nil; no marker; launcher not called
@Test func aRecordedFailureIsShownOnceAndCleared()      // state.notInstalled 1.1.0, running 1.0.0 → .showNotInstalled(1.1.0); then state.notInstalled nil; a second run → .carryOn
@Test func anAttemptThatMatchesNeitherIsCleared()       // running 1.0.5 → .carryOn; attempt nil; no marker
@Test func oldFoldersGoByExactNameOnly() {
    // removed: Updates/download-0123456789abcdef (2 h), <Applications>/.MacMosh-update-0123456789abcdef (2 h);
    // kept: the same names at 10 minutes, Updates/download-xyz (2 h), a link named .MacMosh-update-fedcba9876543210,
    // one whose facts.ownerOf is another uid, and a 2 h staged folder that holds the running app; returns 2
}
```
- [ ] **Step 2: Run** `swift test --filter UpdateStartupTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update/UpdateStartup.swift Tests/MacMoshKitTests/UpdateStartupTests.swift && git commit -m "Updates: after a start, the way back and the clean-up, design 4.5 (issue #231)"`

### Task 13: The controller's state machine, the real parts, and pull request A

**Files:** Create `Update/UpdateController.swift`, `Update/UpdateStandard.swift`, `Tests/MacMoshKitTests/Support/UpdateFakes.swift`. Test: `UpdateControllerTests.swift` (suite `UpdateControllerTests`, `@MainActor`).

**Interfaces.** Consumes every earlier task. Produces, for PR B:
```swift
public enum UpdatePhase: Sendable, Equatable {
    case idle, checking, upToDate
    case available(UpdateOffer)
    case downloading(UpdateOffer, fraction: Double)      // also while staging (fraction 1)
    case ready(UpdateOffer, StagedUpdate)
    case installing(UpdateOffer)
    case failed(UpdateFailure, UpdateOffer?)
    case cannotUpdateHere(UpdateOffer, Infeasible)
    public var offer: UpdateOffer? { get }
}
public struct UpdateParts: Sendable {
    public var runningVersion: UpdateVersion
    public var checker: UpdateChecking
    public var downloader: UpdateDownloading
    public var stager: UpdateStaging
    public var installer: UpdateInstalling
    public var state: UpdateStateStore
    public var automatic: @Sendable () -> Bool                 // the Settings box, read before each automatic check
    public var windowBusy: @MainActor @Sendable () -> Bool
    public var open: @MainActor @Sendable (URL) -> Void
    public var quit: @MainActor @Sendable () -> Void
    public var now: @Sendable () -> Date
    public var log: @Sendable (String) -> Void
    public init(…every field…)
    /// The real ones (UpdateStandard.swift): ReleaseChecker(URLSessionUpdateNetwork()), UpdateDownloader, UpdateStager
    /// (ProcessRunner, CodeSignatureChecker(), SpctlChecker(ProcessRunner())), UpdateInstaller (UpdateFeasibility,
    /// SystemRenamer, ProcessWaiterLauncher), UpdateStateStore(paths). Makes no file and no request.
    public static func standard(installedApp: URL, runningVersion: UpdateVersion, bundleID: String, paths: Paths,
                                automatic: @escaping @Sendable () -> Bool,
                                windowBusy: @escaping @MainActor @Sendable () -> Bool,
                                open: @escaping @MainActor @Sendable (URL) -> Void,
                                quit: @escaping @MainActor @Sendable () -> Void) -> UpdateParts
}
@MainActor public final class UpdateController: ObservableObject {
    @Published public private(set) var phase: UpdatePhase
    /// The offer's version while the phase carries one; nil otherwise. Changes only when it differs (for the menu).
    @Published public private(set) var menuOffer: UpdateVersion?
    public static let firstLook: Duration = .seconds(30)
    public static let lookEvery: Duration = .seconds(3_600)
    public static let due: TimeInterval = 86_400
    public static let checkNowGap: TimeInterval = 10
    public init(parts: UpdateParts, startup: StartupResult = .carryOn)   // .showNotInstalled(v) → .failed(.notInstalled(v), nil)
    public func checkNow() async
    public func checkIfDue() async
    /// sleep(firstLook), then checkIfDue and sleep(lookEvery) until the task is cancelled.
    public func runSchedule(sleep: @escaping @Sendable (Duration) async -> Void) async
    public func download() async
    public func cancelDownload()
    public func install() async
    public func openReleaseNotes()     // parts.open(offer.releasePage) while showsReleaseNotes
    public func pageLeft()             // .upToDate → .idle; nothing else changes
}
```
**Rules.** A check (either kind) never starts while a check runs or the phase is `.downloading`, `.ready` or `.installing`. `checkIfDue` runs only when `parts.automatic()` and `lastCheck` is nil, later than now (clock moved back), or at least `due` ago; it does not change the phase while it runs. `checkNow` ignores the box and `lastCheck`, but returns at once within `checkNowGap` of the previous Check Now; it sets `.checking`. Both call `checker.check(running:, highestVerified: state.load().highestVerified)`. `.answered` records `lastCheck = now()`; `.failed` records nothing. Outcome: an offer → `.cannotUpdateHere(offer, why)` when `installer.feasibility()` says so, else `.available(offer)`; no offer → `.upToDate` after Check Now, `.idle` after an automatic check; `.failed` → `.failed(.couldntCheck, nil)` after Check Now, the phase unchanged after an automatic one. `download()` (from `.available`, `.cannotUpdateHere` or `.failed` with an offer): feasibility again; infeasible → `parts.open(offer.releasePage)` and `.cannotUpdateHere`; else `.downloading(offer, 0)`, the downloader (fraction published only when it moved by 0.01 or more, or reached 1), then the stager; success → `state.highestVerified = max(old, offer.version)` and `.ready`; a thrown `UpdateFailure` → `.failed(it, offer)`; cancellation → `.available(offer)`. `install()` (from `.ready` only): returns with nothing changed while `windowBusy()`; feasibility again (infeasible → `.cannotUpdateHere`); `offer.version > runningVersion` else `.idle`; then `.installing(offer)` is set first, the installer runs off the main actor, `.installed` → `parts.quit()`, `.failed` → `.failed(.swapFailed, offer)`. Log lines: `UpdateLog` only.

`UpdateFakes` (test support): `FakeChecker` (queued outcomes, records `(running, highestVerified)`, optional gate), `FakeDownloader` (progress values to send, then a URL or a thrown error, optional gate), `FakeStager` (a `StagedUpdate` or an error), `FakeInstaller` (feasibility answers in turn, install result, records calls), and `Clock` (a settable `now`).

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func theScheduleLooksAfter30SecondsThenHourly() async   // recorded sleeps start [.seconds(30), .seconds(3600), .seconds(3600)]
@Test func anAutomaticCheckIsDueAfter24Hours() async          // lastCheck nil → 1 call; now − 86_399 s → 0; now − 86_400 s → 1; now + 60 s → 1
@Test func theBoxOffMeansNoRequest() async                    // automatic false → checkIfDue makes no call; checkNow still makes one
@Test func aFailedAutomaticCheckShowsNothingAndIsTriedNextHour() async {   // Review Focus 2
    // phase .idle before and after; lastCheck unchanged; the next checkIfDue makes a second call
}
@Test func anAnsweredCheckRecordsItsTime() async              // state.lastCheck == clock.now after .answered(nil) and after .answered(offer)
@Test func checkNowIsNeverTwiceIn10Seconds() async            // calls at t, t+5 s, t+10 s → 2 requests
@Test func checkNowWithNothingNewIsUpToDateUntilThePageIsLeft() async   // .upToDate; pageLeft() → .idle; pageLeft() in .available keeps it
@Test func checkNowThatFailsSaysSo() async                    // .failed(.couldntCheck, nil)
@Test func anOfferIsAvailableAndOnTheMenu() async             // .available(offer); menuOffer == 1.1.0; after a later no-offer answer, nil
@Test func theMarkIsPassedToTheCheck() async                  // state highestVerified 1.2.0 → the checker saw (1.0.0, 1.2.0)
@Test func anOfferThisCopyCantInstallOpensThePage() async {   // Review Focus 1
    // feasibility .moveToApplications → .cannotUpdateHere(offer, .moveToApplications); menuOffer 1.1.0;
    // download() → open got [https://github.com/shariqh/macmosh/releases/tag/v1.1.0]; the downloader was not called
}
@Test func downloadThenReadyMarksTheVersionVerified() async   // progress 0.5 → .downloading(offer, 0.5) seen; then .ready; state.highestVerified 1.1.0
@Test(arguments: [UpdateFailure.downloadStopped, .mismatch, .notSigned, .gatekeeper])
func eachFailureShowsItsLineAndKeepsTheOffer(_ f: UpdateFailure) async     // → .failed(f, offer); a second download() starts again
@Test func cancelGoesBackToAvailable() async
@Test func checksAndDownloadsNeverOverlap() async             // gated download: checkNow and checkIfDue make no call; gated check: download() does nothing
@Test func installIsRefusedWhileAWindowActionRuns() async     // Review Focus 4: windowBusy true → installer.install not called; phase .ready
@Test func installChecksFeasibilityAndTheVersionAgain() async // feasibility now .cannotReplace → .cannotUpdateHere, no install; running == 1.1.0 → .idle, no install
@Test func aGoodInstallQuits() async                          // .installing seen; quit called once
@Test func aFailedInstallSaysSoAndKeepsRunning() async        // .failed(.swapFailed, offer); quit not called
@Test func aVersionThatWasntInstalledIsShownUntilTheNextCheck() async { // Review Focus 5
    // init(startup: .showNotInstalled(1.1.0)) → .failed(.notInstalled(1.1.0), nil); checkNow answered nil → .upToDate
}
@Test func progressIsPublishedInSteps() async                 // 1000 progress calls of 0.001 → at most 101 .downloading phases
@Test func theLogHoldsNoAddressDigestOrPath() async           // a whole flow with a recording log: no line contains "/", "sha256" or "github"
@Test func theStandardPartsMakeNothing() throws               // UpdateParts.standard(… temporaryPaths() …): supportDir not created; runningVersion kept;
                                                              // UpdateVersion(MacMoshInfo.version) != nil (Task 20 unwraps it)
```
- [ ] **Step 2: Run** `swift test --filter UpdateControllerTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the controller and the two `standard` factories.
- [ ] **Step 4: Run** `swift test --filter "Update|ReleaseFeed|ReleaseChecker"` · Expected: PASS. Then `swift build` · Expected: success.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Update Tests/MacMoshKitTests/UpdateControllerTests.swift Tests/MacMoshKitTests/Support/UpdateFakes.swift && git commit -m "Updates: the controller's state machine and the real parts, design 7 (issue #231)"`
- [ ] **Step 6: The pull request.** `git diff origin/main | ask.sh review > <scratch>/231-A-review.txt`, answer each finding. Push, open PR A (body: what each part does, the tests, "Nothing calls it yet", "Part of #231"), wait on `gh pr checks --watch`. The coordinator merges.

## Pull request B: what a person sees

### Task 14: The `checksForUpdates` setting

**Files:** Modify `Sources/MacMoshKit/Model/AppSettings.swift`, `Sources/MacMoshKit/Board/SettingsRunner.swift`. Test: `SettingsRunnerTests.swift` (new tests), `ModelTests.swift`.

**Interfaces.** Produces:
```swift
public struct AppSettings: Codable, Sendable, Equatable {
    public var terminal: TerminalApp?
    /// Absent means on (in-app updates design, section 7). A click stores true or false.
    public var checksForUpdates: Bool?
    public init(terminal: TerminalApp? = nil, checksForUpdates: Bool? = nil)
    public var checksAutomatically: Bool { get }                      // checksForUpdates ?? true
    /// The box as saved; a missing or unreadable settings.json is on.
    public static func checksAutomatically(in store: WorkhorseStore) -> Bool
}
// SettingsWriter
public func saveChecksForUpdates(_ on: Bool) -> Bool                  // loadSettings, set, saveSettings; false on any error
// SettingsRunner
public var checksAutomatically: Bool { get }                          // settings?.checksAutomatically ?? true
public func setChecksForUpdates(_ on: Bool) async                     // off the main thread; logs MenuLog.windowSetting(ok:); reload(); no line
```
- [ ] **Step 1: Write the failing tests.**
```swift
@Test func anOldSettingsFileMeansOn() throws       // decode {"terminal":"iterm2"} → checksForUpdates nil, checksAutomatically true;
                                                   // encode AppSettings(terminal: .iterm2) has no "checksForUpdates" key
@Test func theBoxSavesOnlyItsKey() async throws    // settings.json {"terminal":"iterm2"}; setChecksForUpdates(false) → file decodes
                                                   // terminal .iterm2, checksForUpdates false; log == ["window action: setting ok"]; runner.lines.isEmpty
@Test func choosingATerminalKeepsTheBox() async    // after setChecksForUpdates(false), chooseTerminal("terminal") → checksForUpdates still false
@Test func aDamagedFileSavesNothingAndCountsAsOn() // "not JSON": setChecksForUpdates(false) logs "window action: setting failed", file bytes unchanged;
                                                   // AppSettings.checksAutomatically(in: store) == true
```
- [ ] **Step 2: Run** `swift test --filter "SettingsRunnerTests|ModelTests|SettingsPageTests|SetTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Model/AppSettings.swift Sources/MacMoshKit/Board/SettingsRunner.swift Tests/MacMoshKitTests/SettingsRunnerTests.swift Tests/MacMoshKitTests/ModelTests.swift && git commit -m "Settings: checksForUpdates, absent meaning on (issue #231)"`

### Task 15: The About section's rows and every word

**Files:** Create `Sources/MacMoshKit/Board/UpdateRows.swift`. Test: `UpdateRowsTests.swift` (suite `UpdateRowsTests`).

**Interfaces.** Consumes `UpdatePhase`, `UpdateFailure`, `Infeasible`, `UpdateVersion`. Produces, for Tasks 18 to 22:
```swift
public enum UpdateWords {
    public static let checkNow = "Check Now"
    public static let upToDate = "MacMosh is up to date."
    public static let automatic = "Check for updates automatically"
    public static let download = "Download"
    public static func available(_ v: UpdateVersion) -> String     // "Version 1.1.0 is available."
    public static let releaseNotes = "Release Notes"
    public static let cancel = "Cancel"
    public static func ready(_ v: UpdateVersion) -> String         // "Version 1.1.0 is ready."
    public static let installAndRestart = "Install and Restart"
    public static let installing = "Installing…"
    public static func menuLine(_ v: UpdateVersion) -> String      // "Update to 1.1.0…"
    public static func failure(_ f: UpdateFailure) -> String
    public static func cannot(_ why: Infeasible) -> String
    public static let readme = "MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings."
}
public struct UpdateRows: Sendable, Equatable {
    public enum Action: Sendable, Equatable { case checkNow, download, cancel, install, releaseNotes }
    public enum Tone: Sendable, Equatable { case plain, problem, note }   // ink-2, red, ink-3, each on the surface
    public struct Button: Sendable, Equatable { public var title: String; public var action: Action; public var isEnabled: Bool }
    public struct Line: Sendable, Equatable { public var words: String; public var tone: Tone; public var link: String? }   // link: "Release Notes"
    public struct Box: Sendable, Equatable { public var title: String; public var isOn: Bool }
    public var button: Button?          // beside the version; nil while downloading
    public var progress: Double?        // while downloading, with `cancel`
    public var cancel: Button?
    public var beside: String?          // "MacMosh is up to date."
    public var lines: [Line]            // under the version, in order
    public var box: Box?                // nil in ready and installing (the design's sketch)
    public static func build(_ phase: UpdatePhase, automatic: Bool, windowBusy: Bool) -> UpdateRows
}
```
`build`, row by row (`o` the offer; `available(o)` is `Line(UpdateWords.available(o.version), .plain, link: o.showsReleaseNotes ? "Release Notes" : nil)`; the box is `Box(automatic, isOn: automatic)`):

| phase | button | progress, cancel | beside | lines | box |
|---|---|---|---|---|---|
| idle | Check Now | | | | yes |
| checking | Check Now, off | | | | yes |
| upToDate | Check Now | | `MacMosh is up to date.` | | yes |
| available | Download | | | available(o) | yes |
| downloading(f) | none | f, Cancel | | available(o) | yes |
| ready | Install and Restart, off while `windowBusy` | | | `Version X is ready.` plain | no |
| installing | Installing…, off | | | `Version X is ready.` plain | no |
| failed(f, o?) | Download with an offer, else Check Now | | | failure(f) problem | yes |
| cannotUpdateHere(o, why) | Download | | | available(o), cannot(why) note | yes |

- [ ] **Step 1: Write the failing tests.**
```swift
@Test func everyLineIsTheDesigns() {
    let v = UpdateVersion(1, 1, 0)
    #expect([UpdateWords.checkNow, UpdateWords.upToDate, UpdateWords.automatic, UpdateWords.download, UpdateWords.available(v),
             UpdateWords.releaseNotes, UpdateWords.cancel, UpdateWords.ready(v), UpdateWords.installAndRestart,
             UpdateWords.installing, UpdateWords.menuLine(v)] ==
            ["Check Now", "MacMosh is up to date.", "Check for updates automatically", "Download", "Version 1.1.0 is available.",
             "Release Notes", "Cancel", "Version 1.1.0 is ready.", "Install and Restart", "Installing…", "Update to 1.1.0…"])
    #expect([UpdateFailure.couldntCheck, .downloadStopped, .mismatch, .notSigned, .gatekeeper, .swapFailed, .notInstalled(v)].map(UpdateWords.failure) ==
            ["Couldn't check for updates.", "The download didn't finish.", "The download didn't match the release.",
             "This update isn't signed by MacMosh's developer.", "macOS didn't accept this update.",
             "Couldn't replace MacMosh. The old version is still here.", "Version 1.1.0 wasn't installed."])
    #expect([Infeasible.moveToApplications, .cannotReplace, .fromSource].map(UpdateWords.cannot) ==
            ["Move MacMosh to Applications to update from here.", "This copy can't replace itself.", "A build from source doesn't update itself."])
    #expect(UpdateWords.readme == "MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings.")
}
@Test func nothingNewIsTheVersionACheckboxAndAButton()    // .idle: button Check Now on; no lines; box on
@Test func upToDateStandsBesideTheButton()                // .upToDate: beside == "MacMosh is up to date."; lines empty
@Test func aNewerReleaseShowsDownloadAndReleaseNotes()    // .available: button Download; lines == [available with link "Release Notes"]; without showsReleaseNotes, link nil
@Test func downloadingIsABarWithCancel()                  // .downloading(o, 0.4): button nil; progress 0.4; cancel Cancel; lines as available
@Test func readyHasInstallAndNoCheckbox()                 // .ready: Install and Restart on; lines == [ready plain]; box nil
@Test func installIsOffWhileAWindowActionRuns()           // Review Focus 4: .ready with windowBusy true → button off
@Test func installingIsOff()                              // .installing: Installing…, off; box nil
@Test func aFailureIsOneRedLine()                         // each failure: lines == [failure, .problem]; button Download with an offer, Check Now without
@Test func aCopyThatCantUpdateShowsDownloadAndTheGreyLine()   // Review Focus 1: button Download; lines == [available, cannot(.moveToApplications) .note]
@Test func theBoxFollowsTheSetting()                      // automatic false → box.isOn false
```
- [ ] **Step 2: Run** `swift test --filter UpdateRowsTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/UpdateRows.swift Tests/MacMoshKitTests/UpdateRowsTests.swift && git commit -m "About: the update rows and every word of design section 1 (issue #231)"`

### Task 16: "An action of the window is running"

**Files:** Modify `Sources/MacMoshKit/Board/WindowActionRunner.swift`. Test: `WindowActionRunnerTests.swift`.

**Interfaces.** Produces `public var anyActionRunning: Bool { get }` — `!making.isEmpty || busy.values.contains { !$0.isEmpty }`.

- [ ] **Step 1: Write the failing test** `anyActionRunningIsTrueWhileADeskIsMade` (Review Focus 4): with a gated `FakeRunner` as the existing New desk tests gate theirs, false before, true while `newDesk` waits on the gate, false after it ends; and true while a `rename` waits.
- [ ] **Step 2: Run** `swift test --filter WindowActionRunnerTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/WindowActionRunner.swift Tests/MacMoshKitTests/WindowActionRunnerTests.swift && git commit -m "Window: anyActionRunning, for Install and Restart (issue #231)"`

### Task 17: The link's colour in the look

**Files:** Modify `Sources/MacMoshKit/Look/LookPairs.swift`, `Tests/MacMoshKitTests/LookTests.swift`.

**Interfaces.** `Look.pairs` gains `LookPair(text: .warm, background: .surface)` with the comment `// Release Notes, the About section's link (in-app updates, issue #231).`; `Look.reservedPairs` becomes `[LookPair(text: .warm, background: .ground)]` (open point 1).

- [ ] **Step 1: Change the tests first.** `everyTextRoleIsDrawnOnSomeBackground`: the loop covers every role (drop `where role != .warm`) and `#expect(Look.reservedPairs == [LookPair(text: .warm, background: .ground)])`. `everyPairReachesItsContrast` is unchanged and still covers the moved pair.
- [ ] **Step 2: Run** `swift test --filter LookTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Look/LookPairs.swift Tests/MacMoshKitTests/LookTests.swift && git commit -m "Look: accent words on a tile, for Release Notes (issue #231)"`

### Task 18: The menu's one line, held like any change

**Files:** Modify `Sources/MacMoshKit/Menu/HoldStill.swift` (`MenuShown`), `Sources/MacMoshKit/Menu/MenuOnScreen.swift`. Test: `MenuOnScreenTests.swift`.

**Interfaces.** Produces:
```swift
public struct MenuShown { public var update: String?; public init(menu: MenuLines, notice: String?, update: String? = nil) }
// MenuOnScreen
/// From now on, the menu's update line is `UpdateWords.menuLine(v)` for each version `offers` sends, none for nil.
/// It reaches `shown` through HoldStill like a new menu (issue #107), so it never changes an open menu with a submenu.
public func follow(updateOffers offers: some Publisher<UpdateVersion?, Never>)
```
The refresher's sink keeps the latest update words; a change of either is offered as one `MenuShown`.

- [ ] **Step 1: Write the failing tests:** `theUpdateLineIsShownWhileTheMenuIsClosed` (send 1.1.0 → `shown.update == "Update to 1.1.0…"`; send nil → nil); `theUpdateLineIsHeldWhileASubmenuIsOpen` (built like `anOpenMenuWithASubmenuHoldsStillUntilAMomentAfterItCloses`: sent while open, shown only after the close's moment); `aNewMenuKeepsTheUpdateLine` (a refresher change after 1.1.0 keeps the words).
- [ ] **Step 2: Run** `swift test --filter "MenuOnScreenTests|HoldStillTests"` · Expected: FAIL (new tests only).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MenuOnScreenTests|HoldStillTests|MenuModelTests|MenuStoredCopyTests"` · Expected: PASS; the stored menu copies are unchanged (the line is not a `MenuLines` line).
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Menu/HoldStill.swift Sources/MacMoshKit/Menu/MenuOnScreen.swift Tests/MacMoshKitTests/MenuOnScreenTests.swift && git commit -m "Menu: the update line, through HoldStill (issue #231)"`

### Task 19: The views

**Files:** Modify `Sources/MacMoshApp/Window/AboutPanel.swift`, `Sources/MacMoshApp/Window/SettingsPageView.swift` (`SettingsMarks` too), `Sources/MacMoshApp/Window/MainWindow.swift`, `Sources/MacMoshApp/MenuContent.swift`.

**Interfaces.** Consumes Tasks 13 to 18. `AboutPanel(about: AboutSection, rows: UpdateRows, run: (UpdateRows.Action) -> Void, setAutomatic: (Bool) -> Void)`. `SettingsPageView` gains `@ObservedObject var updates: UpdateController` and `let windowBusy: Bool`; it builds `UpdateRows.build(updates.phase, automatic: settings.checksAutomatically, windowBusy: windowBusy)`, runs `.checkNow`/`.download`/`.cancel`/`.install`/`.releaseNotes` on the controller in a `Task`, saves the box with `settings.setChecksForUpdates`, and calls `updates.pageLeft()` in `.onDisappear`. `MainWindow` gains `updates` and passes `forms.anyActionRunning`. `MenuContent` gains `showSettings: @MainActor () -> Void` and, above Open MacMosh, `if let update = screen.shown.update { Button { showSettings(); openMacMosh() } label: { Text(verbatim: update) } }`.

Layout in the panel (design 11 leaves it to the builder): the version row becomes `HStack(alignment: .firstTextBaseline)`: the version text, `Spacer`, then the button (`LookButtonStyle(kind: .secondary)`, `.disabled(!isEnabled)`), or the bar and Cancel, with `beside` before the button in `LookColor.text(.tertiary, on: .surface)` at `LookSize.secondFont`. Under it, each line at `LookSize.secondFont` (`.plain` → `.secondary`, `.problem` → `.cannot`, `.note` → `.tertiary`, on `.surface`), its link a `Button` with `.buttonStyle(.plain)`, underlined, in `LookColor.text(.warm, on: .surface)`. Then the box: `Toggle(isOn:) { Text(verbatim: box.title) }.toggleStyle(.checkbox)`. Then the licence and the credits as now. The bar: `ProgressView(value: fraction)` with `.progressViewStyle(.linear)`, `.controlSize(.small)`, `.tint(LookColor.mark(.accent))` and `.frame(width: 160)`; it has no label and no words (open point 1). No `Link`. `AboutPanel`'s comment loses "It has no control at all".

`SettingsMarks` gains `updateButton = "settings.about.update.button"`, `updateCancel = "settings.about.update.cancel"`, `updateProgress = "settings.about.update.progress"`, `updateBeside = "settings.about.update.beside"`, `updateLine(_ i: Int) = "settings.about.update.line.\(i)"`, `releaseNotes = "settings.about.update.releaseNotes"`, `updateAutomatic = "settings.about.update.automatic"`.

- [ ] **Step 1: The check is the build** (no view tests in this repository; Tasks 15 and 21 pin the behaviour).
- [ ] **Step 2: Run** `swift build` · Expected: FAIL until `MacMoshApp.swift` passes the new arguments (Task 20); write Task 20's lines next, in the same commit if the build needs them.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift build` · Expected: success.
- [ ] **Step 5: Commit** with Task 20.

### Task 20: The app's wiring and the start-up order

**Files:** Modify `Sources/MacMoshApp/MacMoshApp.swift`.

**Interfaces.** `private let updates: UpdateController`. Real path, in this order in `init` (design 4.5: before anything about updates is shown): `let startup = UpdateStartup(paths: Paths.standard(), runningApp: Bundle.main.bundleURL, runningVersion: UpdateVersion(MacMoshInfo.version)!, bundleID: Bundle.main.bundleIdentifier ?? MacMoshInfo.bundleID, renamer: SystemRenamer(), launcher: ProcessWaiterLauncher(), installedIsRunning: { url in NSRunningApplication.runningApplications(withBundleIdentifier: MacMoshInfo.bundleID).contains { $0.processIdentifier != getpid() && $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path } }).run()`; on `.quit`: `MenuLog.write(MenuLog.quitting)`, `exit(0)`. Then the refresher, `forms`, and `updates = UpdateController(parts: .standard(installedApp: Bundle.main.bundleURL, runningVersion: …, bundleID: Bundle.main.bundleIdentifier ?? MacMoshInfo.bundleID, paths: Paths.standard(), automatic: { AppSettings.checksAutomatically(in: WorkhorseStore(paths: Paths.standard())) }, windowBusy: { [forms] in forms.anyActionRunning }, open: { NSWorkspace.shared.open($0) }, quit: { NSApplication.shared.terminate(nil) }), startup: startup)`. The menu's object is made as a local, `menuScreen.follow(updateOffers: updates.$menuOffer)`, then `_screen = StateObject(wrappedValue: menuScreen)`. The label gains a second `.task { await updates.runSchedule(sleep: { try? await Task.sleep(for: $0) }) }`. `MenuContent(…, showSettings: { [board] in board.ask(.settings) })`; `MainWindow(…, updates: updates)`. The sample path takes `sample.updates` and `sample.updateStartup` (Task 21) and never runs `UpdateStartup`.

- [ ] **Step 1: Run** `swift build` after Tasks 19 and 20 · Expected: success.
- [ ] **Step 2: Run** `swift test --filter "SettingsPageTests|AboutSectionTests|UpdateRowsTests|MenuOnScreenTests|WindowActionRunnerTests"` · Expected: PASS.
- [ ] **Step 3: Commit.** `git add Sources/MacMoshApp && git commit -m "App: the About section's update rows, the menu line, the daily check and the start-up order (issue #231)"`

### Task 21: The pictures

**Files:** Create `Sources/MacMoshKit/Board/SampleUpdates.swift` (inside `#if DEBUG`). Modify `Sources/MacMoshKit/Board/SampleWindow.swift`, `scripts/ci/drive-window.sh`, the header comment of `.github/workflows/menu-pictures.yml`. Test: `SampleWindowTests.swift`.

**Interfaces.** `SampleWindow` gains `updates = "window-updates"`, `updatesCurrent = "window-updates-current"`, `updatesElsewhere = "window-updates-elsewhere"`, each with `[SampleSettings.attic]` and a settings stand-in of its own (`SampleSettings.paths(forSample:list:)`). `SampleRun` gains `public let updates: UpdateController` and `public let updateStartup: StartupResult`; every other sample gets `SampleUpdates.quiet()` (no offer, `automatic` false) and `.carryOn`. `SampleUpdates.offered` is the running version's next minor (`1.0.0` → `1.1.0`), so the pictures stay right after 1.1.0. Stand-ins, all from `UpdateFakes`-like types in this file, never a network, a file outside the sample's folder, a swap or a quit:
- `window-updates`: Check Now answers `offered` with Release Notes; the download sends 10 steps of 0.1 every 0.4 s; staging succeeds after 0.5 s; install waits 2 s, then `.failed`.
- `window-updates-current`: starts with `.showNotInstalled(offered)`; Check Now answers no offer; the box saves into the sample's `settings.json`.
- `window-updates-elsewhere`: answers `offered`; feasibility `.moveToApplications`.
- `open` writes the log line `sample update opened: <the URL's last path component>` (`v1.1.0`), never a browser.

`drive-window.sh` (fails on behaviour, never on looks; pictures named `updates-*`), three functions run after `settings_sample`, each reading the offered version `N` as `build-app.sh` reads the version (`sed` on `Sources/MacMoshKit/MacMoshKit.swift`) and adding one to its minor part:
- `updates_sample`: start `window-updates`, open the window, click `sidebar.settings`, `into_view settings.about.heading`; expect `settings.about.update.button` = `Check Now` and `settings.about.update.automatic` checked; `snap updates-nothing`; click the button; expect `settings.about.update.line.0` = `Version N is available.`, the button `Download`, `settings.about.update.releaseNotes` = `Release Notes`; `snap updates-available`; open the menu, `max find top "Update to N…"`, click it, expect `settings.heading`; click Release Notes, expect the log line `sample update opened: vN`; click Download, expect `settings.about.update.progress` and `settings.about.update.cancel` = `Cancel`, `snap updates-downloading`; wait (10 s) for `line.0` = `Version N is ready.`, expect the button `Install and Restart` and no `settings.about.update.automatic`, `snap updates-ready`; click it, expect the button `Installing…`, `snap updates-installing`; wait for `line.0` = `Couldn't replace MacMosh. The old version is still here.` and the button `Download`, `snap updates-failed`; the app is still running; no `menu opened` line from the window's clicks.
- `updates_current_sample`: start `window-updates-current`; Settings; expect `line.0` = `Version N wasn't installed.`, `snap updates-not-installed`; click Check Now; expect `settings.about.update.beside` = `MacMosh is up to date.` and no `line.0`, `snap updates-up-to-date`; click `sidebar.attic`, then `sidebar.settings`; expect no `beside`; click the box; expect the sample's `settings.json` to hold `checksForUpdates` false (`settings_file`) and the log line `window action: setting ok`.
- `updates_elsewhere_sample`: start `window-updates-elsewhere`; Settings; Check Now; expect `line.0` = `Version N is available.` and `line.1` = `Move MacMosh to Applications to update from here.`, `snap updates-elsewhere`; click Download; expect the log line `sample update opened: vN` and no `settings.about.update.progress`.

The workflow's header gains one paragraph: `In-app updates (issue #231): drive-window.sh shows the About section in each state with stand-ins (window-updates, window-updates-current, window-updates-elsewhere), checks each line's exact words, the menu's update line, that Install and Restart in the sample never quits, and that the box saves into the sample's settings.json.`

- [ ] **Step 1: Write the failing test** `theUpdateSamplesAnswerAsTheDrivesExpect` (each new `SampleRun`'s controller: `checkNow()` gives `.available` with `offered` for two and `.upToDate` for current; elsewhere's `download()` opens `…/tag/v<offered>`; current starts in `.failed(.notInstalled(offered), nil)`; `SampleUpdates.offered` is greater than `MacMoshInfo.version`). The existing `everySampleNameStartsARun` and `everyOtherSampleHasAStandInForTheSettingsPage` cover the new cases.
- [ ] **Step 2: Run** `swift test --filter SampleWindowTests` · Expected: FAIL.
- [ ] **Step 3: Implement**; `shellcheck scripts/ci/drive-window.sh`.
- [ ] **Step 4: Run** `swift test --filter "SampleWindowTests|SampleMenuTests"` and `shellcheck scripts/ci/drive-window.sh` · Expected: PASS; no findings. The drive runs only in CI; its table must show every `updates` check as PASS on both macOS versions, in light and dark, before the pull request is marked ready.
- [ ] **Step 5: Commit.** `git add Sources/MacMoshKit/Board/SampleUpdates.swift Sources/MacMoshKit/Board/SampleWindow.swift scripts/ci/drive-window.sh .github/workflows/menu-pictures.yml Tests/MacMoshKitTests/SampleWindowTests.swift && git commit -m "Pictures: the About section in each update state (issue #231)"`

### Task 22: The README, the design notes, and pull request B

**Files:** Modify `README.md` (the Install section), `docs/superpowers/specs/2026-11-25-look-design.md` (section 5's last sentence, and a dated note at the end of section 6.9), `docs/superpowers/specs/2026-12-03-in-app-updates-design.md` (its status line).

**Words.** README, after the Homebrew line of Install: `MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings.` (exactly `UpdateWords.readme`). Look design note: `Note (2026-12-03, issue #231): About gains the update rows of docs/superpowers/specs/2026-12-03-in-app-updates-design.md section 1: a secondary button beside the version, a line under it, and the system checkbox "Check for updates automatically". The download's bar is the system's determinate linear ProgressView, tinted with the accent, and Release Notes is a plain button in accent-text on the surface (no Link), which moves that pair from the reserved pairs to the pairs.` In section 5, "The allowed controls", the last sentence becomes: `` `Form` and `DisclosureGroup` are not on the list and are not used; a determinate linear `ProgressView` is allowed for a download's progress (amended 2026-12-03: it opens no menu, and the owner asked for "what we see as standard in today's apps"). `` If a test pins that paragraph's words, change the test with it. The design's status line gains `Built in pull requests <A> and <B>; the cask's line in <C>.`

- [ ] **Step 1:** Make the three edits.
- [ ] **Step 2: Run** `swift test --filter "MarketingPageTests|AboutSectionTests"` · Expected: PASS.
- [ ] **Step 3: Run** `git diff origin/main | ask.sh review > <scratch>/231-B-review.txt` and answer each finding.
- [ ] **Step 4: Commit.** `git add README.md docs/superpowers/specs/2026-11-25-look-design.md docs/superpowers/specs/2026-12-03-in-app-updates-design.md && git commit -m "Docs: in-app updates in the README and the look design (issue #231)"`
- [ ] **Step 5:** Push and open PR B (body: what a person sees, the tests, the picture table, every word, "Part of #231"); wait on `gh pr checks --watch`. It changes the app's interface, so the owner says yes before it merges.

## Pull request C: the release's side

### Task 23: `auto_updates true` in the cask

**Files:** Modify `.github/workflows/macos-release-protected.yml` (step "Write the notes and the cask", `:321-335`), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (`theNotesAndTheCaskAreWritten`, `:648-692`).

**Interfaces.** One line, `'  auto_updates true' \`, after the `homepage` line and before `depends_on arch: :arm64`, the Cask Cookbook's stanza order (design S14).

- [ ] **Step 1: Change the test first:** the expected cask gains `  auto_updates true` between `homepage "https://github.com/sample/macmosh"` and `depends_on arch: :arm64`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseRunbookTests"` · Expected: PASS. Then read the installed Homebrew manual (`brew help upgrade`, `man brew` on `--greedy` and `auto_updates`) and write in the pull request whether `brew upgrade` skips a cask with `auto_updates true` by default (design 10.4).
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Release: the cask says it updates itself (issue #231)"`

The same line is added once, by hand, to `Casks/macmosh.rb` in the tap `bundlellc/homebrew-tap`. **The coordinator does that**, not the builder.

### Task 24: The names the updater relies on, pinned

**Files:** Modify `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift` (add `import MacMoshKit` and one test).

- [ ] **Step 1: Write the test** `theUpdaterFindsWhatAReleasePublishes`: the publish step's run (job `publish`, step `Publish through a draft this run owns`) contains `[ "$RELEASE_TAG" != "v$RELEASE_VERSION" ]`, `zip_name="MacMosh-$RELEASE_VERSION.zip"`, `"$handoff/$zip_name" "$handoff/$zip_name.sha256"` and `make_latest=true`; and `ReleaseFeed.zipName(UpdateVersion(1, 2, 3)) == "MacMosh-1.2.3.zip"`, `ReleaseFeed.checksumName(UpdateVersion(1, 2, 3)) == "MacMosh-1.2.3.zip.sha256"`, `ReleaseFeed.assetAddress("MacMosh-1.2.3.zip", UpdateVersion(1, 2, 3)).absoluteString == "https://github.com/shariqh/macmosh/releases/download/v1.2.3/MacMosh-1.2.3.zip"`; and the cask's `url` line in "Write the notes and the cask" is `https://github.com/$GH_REPO/releases/download/v#{version}/MacMosh-#{version}.zip`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: PASS (the test pins what the workflow does today; it fails the day a name changes on either side).
- [ ] **Step 3: Commit.** `git add Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Release: pin the tag, zip, checksum and latest the updater reads (issue #231)"`

### Task 25: The release guide, and pull request C

**Files:** Modify `docs/releasing.md` (section 3, "What you never do again"; and the cask sentence of "Afterwards" in section 4).

**Words.** Section 3 gains: `- Publish a release by hand, or one that is not marked latest. A release that is not marked latest is invisible to the in-app updater.` "Afterwards" gains, after the cask sentence: `The cask keeps its auto_updates true line.`

- [ ] **Step 1:** Make the edits.
- [ ] **Step 2: Run** `swift test --filter ReleaseRunbookTests` · Expected: PASS.
- [ ] **Step 3: Commit.** `git add docs/releasing.md && git commit -m "Releasing: a release not marked latest is invisible to the updater (issue #231)"`
- [ ] **Step 4:** `git diff origin/main | ask.sh review > <scratch>/231-C-review.txt`; push; open PR C (body: the line, the Homebrew finding of Task 23, the tap's line for the coordinator, "Part of #231"); `gh pr checks --watch`. The workflow is a code-owned path if `CODEOWNERS` lists it; then it waits for the owner.

## After the merges: the coordinator's part

1. Sync the local `main` by fast-forward after each merge.
2. Add `  auto_updates true` to `Casks/macmosh.rb` in `bundlellc/homebrew-tap` once, after PR C merges.
3. Run design section 9's proof: a trial run of `main` (the hand start of "Release inputs" stays until then), the 1.1.0 version pull request and release, the owner's click. Record the redirect hosts the builder saw (design 4.2 step 2) and the outcome on issue #231.
