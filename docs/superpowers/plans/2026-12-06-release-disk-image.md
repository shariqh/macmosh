# A styled disk image beside the zip Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every release publishes `MacMosh-X.Y.Z.dmg` and `MacMosh-X.Y.Z.dmg.sha256` beside the unchanged zip: a signed, notarized, stapled disk image whose window shows a picture, MacMosh and a shortcut to Applications, checked at every stage and approved by `scripts/release-approve.sh` like the zip (issue #246).

**Architecture:** Two new scripts do only what needs the signed app and the key (`make-disk-image.sh`, `sign-disk-image.sh`); every check of the image is a new stage of `release-checks.sh` that runs after the key is gone; `notarize.sh` gains a second form whose every own line starts `notarize.sh: disk image: `; the approval script reads the image's evidence by exact lines and keys of its own. The window's layout and picture are made once on GitHub's runners by a secret-less workflow, shown to the owner, and committed under `scripts/disk-image/`; a release copies them as bytes. The work lands as the design's seven pull requests, in its order.

**Tech Stack:** bash 3.2 scripts, Apple's `hdiutil`, `codesign`, `notarytool`, `stapler`, `spctl`, `ditto`, `tiffutil`, Finder's scripting dictionary (CI only), GitHub Actions YAML, Swift Testing with the release stand-ins of `ReleaseHarness`.

**Spec:** `docs/superpowers/specs/2026-12-06-release-disk-image-design.md`, approved by the owner on 6 December 2026 with the recommended answer to every question Q1 to Q10. Every value below is copied from it; where this plan and the design differ, the design wins unless a Ruling below says otherwise, and a builder who finds another difference stops and says so. "[Sn]" is the design's source n (its section 9); "[Pn]" is a source this plan added (the end of this file).

## Global Constraints

- **Pull requests, in this order** (design section 6). Each is one issue (#246 or a child issue the coordinator opens), one branch from `main`, one squash-merged pull request. `main` requires `check (macos-15)` and `check (macos-26)` (about 50 minutes each) and an up-to-date branch: bring a branch up to date with `git merge origin/main`, never a rebase.
  1. Stage 1, `test/246-updater-assets` (Task 1). Needs nothing.
  2. Stage 2, `feat/246-make-disk-image` (Tasks 2, 3). Needs nothing.
  3. Stage 3, `feat/246-disk-image-pictures` (Tasks 4 to 6). Needs stage 2 on `main`.
  4. Stage 4, `release/246-sign-notarize-image` (Tasks 7 to 11), **guarded**. Needs stage 2 on `main`.
  5. Stage 5, `release/246-publish-disk-image` (Tasks 12 to 17), **guarded**. Needs stages 1 to 4 on `main` and Gate G5.
  6. Stage 6, the version pull request of the first release after stage 5 (Task 18).
  7. Stage 7, `docs/246-readme-disk-image` (Task 19), after that release is published.
- **Only these paths change**, by stage: (1) `Tests/MacMoshKitTests/ReleaseFeedTests.swift`; (2) `scripts/make-disk-image.sh` (new), `scripts/release-checks.sh`, `scripts/check.sh`, `Tests/MacMoshHostTests/ReleaseDiskImageTests.swift` (new), `ReleaseChecksTests.swift`, `ReleaseScriptRulesTests.swift`, `Support/ReleaseStandIns.swift`, `Support/ReleaseHarness.swift`; (3) `scripts/disk-image/**` (new), `scripts/ci/disk-image-layout.sh`, `scripts/ci/disk-image-pictures.sh` (new), `.github/workflows/disk-image-pictures.yml` (new), `scripts/check.sh`, `scripts/release-checks.sh` (the allowlist constant only), `ReleaseWorkflowTests.swift`, `ReleaseDiskImageTests.swift`, `ReleaseChecksTests.swift`; (4) `scripts/sign-disk-image.sh` (new), `scripts/release-checks.sh`, `scripts/notarize.sh`, `scripts/release-approve.sh` (line 462 only), `scripts/check.sh`, the host tests named in Tasks 7 to 11 and their stand-ins; (5) both release workflows, `scripts/release-approve.sh`, `docs/releasing.md`, `docs/superpowers/specs/2026-11-27-release-from-github-design.md`, `Tests/MacMoshHostTests/**` named in Tasks 12 to 17 and `Fixtures/release-approve/**`; (6) `marketing/index.html`, `Tests/MacMoshKitTests/MarketingPageTests.swift`, plus the version files the release flow changes; (7) `README.md`, `MarketingPageTests.swift`. **Never:** `Sources/` (the updater is not changed), `scripts/import-signing.sh`, `scripts/sign-app.sh`, `scripts/release-tag-gate.sh`, `scripts/release.sh`, `scripts/build-app.sh`, `App/`, `Package.swift`.
- **What a builder runs.** Builders work on the owner's Mac, which is in daily use. Only `swift build`, focused `swift test --filter <names>`, `shellcheck <script>` and `bash -n <script>`, one at a time, in the foreground, each as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>`, output to `<scratch>/246-t<N>-<what>.txt` (the task number in the name, because builders share one scratch folder), reading only the failing tail. Never the whole suite and never `scripts/check.sh` (GitHub runs both).
- **What a builder never runs:** a release script against real values, any signing or notarizing, `hdiutil create` or `hdiutil attach` (or any `hdiutil`), anything that scripts Finder, `open`, `osascript`, `sudo`, `spctl`, `brew`, `gh`, `ssh`, `tmux`, `tiffutil`, `swift <script>`. The CI scripts of stage 3 run only on GitHub's runners. No `rm` (move to `~/.Trash` with `mv`), no inline `bash -c` or `sh -c`, no `kill`, no network. Tests keep state only in the harness folder (`ReleaseHarness`, `HostHarness`, `FileManager.default.temporaryDirectory`).
- **No test reaches a real tool.** `ReleaseHarness` puts its stand-ins first on `PATH`, but `/usr/bin` follows, so a script that calls a tool with no stand-in would run the real one on the owner's Mac. The `hdiutil` stand-in (Task 2) lands before any script calls `hdiutil`, and `everyDiskImageToolHasAStandIn` (Task 2) pins it.
- **Secrets.** No task, test, fixture, comment or commit message contains or prints a certificate's name, a team ID, a key ID or an issuer ID; tests use `ReleaseHarness.standInValues` and the stand-in identity `ABCDEF0123456789ABCDEF0123456789ABCDEF01`; no step lists, reads or searches for a secret's value. Anything that names the certificate's owner (`codesign --display`, Gatekeeper's answers, Apple's notary replies) goes to a file in an `--out` folder that is never printed or uploaded.
- **Sample names only** in anything committed: no real person's, host's or home path; versions in examples are `X.Y.Z` or `0.1.0` (the fixtures' made-up version). Tests use the made-up bundle identifier `io.example.macmosh` in the harness's own `App/Info.plist`. In anything a person reads, the Mac that runs the desks is "the remote Mac".
- **No new dependency, no third-party tool** (Q1's answer is our own script). Apple's tools and the three actions already pinned in `ReleaseWorkflows.pins` only.
- **The new workflow** `.github/workflows/disk-image-pictures.yml` has `permissions: contents: read` at the top, no secret, variable or environment, no schedule and no hand start, and never becomes a required check (Q8).
- **The release scripts' rules** (`ReleaseScriptRulesTests`): `#!/bin/bash`, `set -euo pipefail` as the first code line, no tracing, no `/usr/bin/` paths, no `rm` (the only two allowed lines stay those of `import-signing.sh` and `notarize.sh`), the identity never printed, only `release-approve.sh` talks to GitHub. `scripts/check.sh` lists each release script on a line of its own, `shellcheck scripts/<name>`.
- **Exact values, from the design:** image `MacMosh-X.Y.Z.dmg`, checksum `MacMosh-X.Y.Z.dmg.sha256` written by `shasum -a 256` in the image's folder; `-format UDZO`, `-fs APFS`, `-volname MacMosh`; top level exactly `MacMosh.app`, `Applications` (link to `/Applications`), `.background/background.tiff`, `.DS_Store`, plus only the allowlisted entries; identifier `CFBundleIdentifier` of the checkout's `App/Info.plist` followed by `.dmg`; every `hdiutil` step `timeout-minutes: 10`; window 640 by 400 points, icons 128 points, MacMosh's centre at 160,200 and Applications' at 480,200; ground `#EFEFF2`, dots `#9D90D1`, arrow head `#6D4FD6`, no words.

## Review Focus

Five inputs the design implies but no task's own cycle would meet, most likely first. Each has its test in the task that owns the code.

1. **A release run of a tag made before these scripts, or a re-run of such a producer, after stage 5 merges.** The protected workflow comes from `main`, the scripts from the tag, so Sign has no `scripts/make-disk-image.sh`. Expected: Sign fails at `Make the disk image` while the key's window is open, the keychain is still removed, nothing is uploaded, and the Notarize approval is refused. Task 16 mismatches "notarize: Sign's step Make the disk image is missing" and "notarize: Sign failed at the disk image"; Task 13's `signsInTheDesignsOrder` pins `Remove the signing keychain` after both new steps with `always()`.
2. **A disk image step fails after the zip is signed or notarized (Q7).** Expected: nothing is published, neither file. Task 13 adds to `theRulesCatchEachChangeTheReviewFound` a `continue-on-error: true` on `Notarize and staple the disk image` and an `if: always()` on `Make the disk image`, each caught; Task 16 mismatch "publish: Notarize failed at the disk image" is refused with `Notarize ended failure.`
3. **The draft's asset list has one file too many or one missing.** Expected: Publish deletes its own draft and publishes nothing. Task 14's `ReleasePublishStepTests` cases `draftLacksTheImage` and `draftHasAFifthAsset`.
4. **A log line that is a prefix or a longer form of the line the approval reads.** Expected: refused. Task 11 "publish: the app's staple line with more after it"; Task 16 "publish: the disk image's staple line with more after it", "publish: the disk image's Accepted line with more after it" and "publish: verify-publication's line with more after it".
5. **A second disk image left in the hand-off folder.** Expected: no stage passes it on. Task 2 `refusesAFolderThatAlreadyHoldsADiskImage`; Task 14's eighth file in `dist/final` (`everyLogLineTheApprovalReadsIsPrinted`) and `ReleasePublishStepTests` case `seventhFile`.

## What the reading settled (2026-12-06, read only, at `d19aff0`)

- The design's line references hold on `main`: `docs/releasing.md` lines 16, 19, 21, 22, 32, 167, 168, 206, 219 and section 9's lines (262, 264); `macos-release-protected.yml` lines 161 to 172, 316, 318, 327, 344 to 347, 358, 819 to 828; `release-approve.sh` lines 20 to 23, 359 to 375, 377 to 397, 431 to 440, 459, 460, 462, 463, 478; `release-checks.sh` lines 107 and 323 to 326; `notarize.sh` line 192; `ReleaseWorkflowTests.swift` lines 52 to 61, 106 to 109, 155 to 186, 303, 381, 406 to 431, 520, 581 to 608, 629 to 651 (650), 654 to 699, 703 to 715, 742 to 755, 770 to 817; `ReleaseApproveTests.swift` lines 373 and 388 to 389; `ReleaseScriptRulesTests.swift` lines 4 to 5 and 49; `ReleaseFeedTests.swift` lines 103 to 115; README lines 65 and 69; `marketing/index.html` lines 491 and 492; the 2026-11-27 design's table rows at lines 151 and 154.
- Sign has 20 steps today and Notarize 12 (`signsInTheDesignsOrder`, `notarizeRunsInTheDesignsOrder`). `Check the download` has no checkout, so its new steps are inline commands.
- `WorkflowFile` (`Tests/MacMoshHostTests/Support/WorkflowFile.swift`) refuses flow lists (`a: [b, c]`, `ReleaseWorkflowTests.swift:273`), so the new workflow writes `paths:` and the matrix as block lists, unlike `icon-pictures.yml`. Its `Step` has no `timeout-minutes` field yet.
- The stand-ins (`Support/ReleaseStandIns.swift`): `codesign` prints no `Identifier=` and no `CandidateCDHashFull` line; `spctl` exits 97 on anything but `--status` and `--assess`; `xcrun stapler staple` writes `$last/Contents/stand-in-ticket`, which a file has not; there is no `hdiutil`.
- The approval fixtures fill `{{COMMIT}}`, `{{FINAL_SHA256}}` and the rest through `ApprovalReplies.fill` (`ReleaseRepliesTests.swift:73-77`), from `ApprovalCommits` (`:17-21`).
- `docs/releasing.md`'s refusal table (lines 187 to 193) maps `Notarize shows no …` and `verify-publication's checksum is not Notarize's.`; `ReleaseRunbookTests.theRunbookMatchesTheScriptsAndTheWorkflows` requires every refusal quoted there to be printable by the script. It does not map two of the design's new sentences (Question 1).
- `menu-pictures.yml` watches `scripts/ci/**`, so stage 3 also starts Menu pictures (not required; time only).

## Rulings

Where this plan sharpens or departs from the design, each with its reason. A builder or reviewer follows them as written.

1. **The layout job's trigger** (design 7.2 item 1): it makes a layout only when `scripts/disk-image/layout.DS_Store` is not in the checkout. To make a new layout, the pull request that changes the layout script, its settings or the drawing moves the committed `layout.DS_Store` and `background.tiff` out of the tree. Reason: "a pull request changes the layout job's script or settings" needs the pull request's base commit, and the page cited for pull requests [S24][P6] does not say where a job reads it.
2. **The picture is drawn by a committed program**, `scripts/disk-image/draw-background.swift <out-folder>` (AppKit and Core Graphics only), run only by the layout job; it writes `background.png` (640 by 400) and `background@2x.png` (1280 by 800), committed with the layout's output. `scripts/check.sh` typechecks it (`swiftc -typecheck scripts/disk-image/draw-background.swift`), as it does `scripts/draw-icon/main.swift`. Reason: the design names the PNGs as committed sources but not how they are drawn, and a builder may not run a drawing program on the owner's Mac.
3. **The layout's settings** are `scripts/disk-image/layout-settings.txt`, `key=value` lines read with `sed`, never sourced: `icon_size=128`, `content_width=640`, `content_height=400`, `window_origin=<x>,<y>`, `app_position=<x>,<y>`, `applications_position=<x>,<y>`. Positions start at `160,200` and `480,200` and the builder adjusts them, and the origin, until the pictures show design section 1's window (design: Finder does not say whether `position` is the centre [S23]).
4. **The pictures workflow also watches `scripts/release-checks.sh`**, beside the design's paths: its pictures job runs `image-built`, and the allowlist lives there.
5. **The pictures job settles two output formats before any release:** it ad hoc signs a copy of its image with `-i <identifier>` and prints only the `Identifier=` line of `codesign --display --verbose=4` (an ad hoc signature names no owner), and prints the `CandidateCDHashFull sha256=` line of `codesign --display -vvv` for the ad hoc app. Reason: `image-signed` and `image-notarized` stop on these lines, and no cited source shows an `Identifier=` line [P5] (Question 3).
6. **The pictures job prints the image's top-level listing before `image-built`**, so a listing exists even when an entry `hdiutil` adds is not yet allowlisted; the first run of stage 3 is expected to stop there until Task 6 sets the allowlist.
7. **Names the design leaves open**: the allowlist constant `image_allowed_extras` (space-separated names) in `release-checks.sh`; the notary receipt's key for the image as sent, `sent_sha256` (not `disk_image_sha256`, which the evidence uses for the stapled image); the failure sentences in Tasks 2, 3, 7, 8, 9, 10, 14; the stand-in faults in Tasks 2, 3, 7, 8, 9, 10; the step ids and table variables of Task 15; the test names throughout.
8. **`notarize.sh --disk-image`'s lines:** every line the script itself writes in that form starts `notarize.sh: disk image: `, including the notary log's issue lines (`notarize.sh: disk image: issue: <severity>: <path>: <message>`) and the masked notarytool lines (`notarize.sh: disk image: notarytool said: …`). `stapler`'s own output, which the script relays as it does today (`notarize.sh:160,163`), is not the script's and keeps its words; none of it starts `notarize.sh: `. Reason: design 4.2's "every line" cannot hold for relayed tool output.
9. **`make-disk-image.sh` refuses an `--out` folder that already holds any `*.dmg`**, and never passes `-ov`; `hdiutil create` does not overwrite by default [P1]. (Review Focus 5.)
10. **Every stage that attaches an image detaches it in an `EXIT` trap**, so a failed check never leaves it attached, then moves its empty mount folder (made with `mktemp -d` under `RUNNER_TEMP`, else `TMPDIR`) to the Trash. The mount point is given with `-mountpoint` [P1].
11. **`image-notarized` reads the mounted app's version with `plutil`** from its `Info.plist`, as `check_version` does; it never runs the app.
12. **Publish also checks the image's checksum file** as it checks the zip's (`the disk image is not the one its checksum names.`), and its hand-off refusal becomes `the hand-off is not exactly the zip, the disk image, their checksums, the notes and the context.` Stricter than the design, which names only the six files.
13. **`Close the disk image`** (`if: always()`, as the design pins) detaches only when `Open the disk image` left `dist/download/volume.attached`; otherwise it prints `check-download: the disk image was not opened; nothing to close` and exits 0, so a failure earlier in the job is not reported twice.
14. **`WorkflowFile.Step` gains `timeoutMinutes: String?`**, read from `timeout-minutes`, so a test can pin design 4.4's time limits.
15. **No refusal test is dropped:** Task 11 adds `noRefusalTestIsDropped`, which pins the name of every `Mismatch` on `main` today; later tasks may change a mismatch's change text (design: "publish: the log shows no verification") but never remove a name.
16. **The `hdiutil` stand-in keeps an image as a `tar` archive** of its source folder (`/usr/bin/tar`, which keeps the symbolic link), `attach` unpacks it into the mount point, `detach` moves the mount point's contents to the harness's Trash. Its faults: `create-fails`, `verify-fails`, `attach-fails`, `detach-fails`, `image-extra-entry` (an attached image also shows `.Trashes`), `image-other-layout` (`.DS_Store` differs), `image-other-app` (one byte of `Contents/MacOS/MacMosh` differs).
17. **Stages 4 and 5 merge only on the owner's word** (Gates G5 and G7): they are the guarded changes, and his approval of the design covers their text, not the moment they reach `main`.

## Gates: where work stops, and who decides

A builder never decides a gate. The coordinator reads the runners' evidence; where the table says "the owner", it asks him through Agent Inbox with options and the evidence, and waits.

| Gate | Task | What is read | What a miss means | Who decides |
|---|---|---|---|---|
| G1 (Q1, risk 13) | 4, 6 | The layout job's first run on stage 3: did `disk-image-layout.sh` drive Finder (its log, and a non-empty `.DS_Store` in the `disk-image-layout` artifact)? | Finder cannot be driven on the runner, or never saves. **Stop.** The coordinator goes back to the owner with the log; no third-party tool (B2) and no hand-made layout (C) is planned or used without his answer | **The owner** |
| G2 (Q2, risks 1, 4) | 6 | The pictures of the real window from a run whose `layout.DS_Store` and `background.tiff` are the committed ones: `disk-image-macos-15-light.png`, `-dark.png`, and the same for macOS 26. The picture shows; both names read in dark | A missing picture, a wrong layout, or a name unreadable in dark: a new layout or picture on the same branch, pictures again | **The owner** says yes before stage 3 merges |
| G3 (rule 4.1.5, risk 6) | 6 | `disk-image-macos-15-listing.txt` and `-macos-26-listing.txt` | `image_allowed_extras` is exactly the union of the entries in either listing beyond the four; anything else is a review finding | The coordinator; the reviewer checks the constant against both listings |
| G4 (Q5 facts) | 6 | The two lines of Ruling 5 from both runners | An `Identifier=` line that is not `Identifier=<CFBundleIdentifier>.dmg`, or no `CandidateCDHashFull sha256=` line: Tasks 8 and 10 change before stage 4 merges | The coordinator |
| G5 (risk 12) | before 17 merges | One GET of the 1.1.0 release's answer (`repos/{owner}/{repo}/releases/tags/v1.1.0`) and its size in bytes; the size of its zip asset's entry | If the answer plus two more entries of that size passes 500,000 bytes (half of `ReleaseFeed.answerLimit`), stop | **The owner**, if it stops |
| G6 | 11 | The required checks, and the owner's word | Stage 4 merges only on his word (Ruling 17) | **The owner** |
| G7 | 17 | No run of "Release inputs" or "Notarized release" is queued, in progress or waiting, and no pushed tag lacks its release; then the owner's word | Wait for the run to end; never merge stage 5 under a running release | The coordinator checks; **the owner** says merge |
| G8 (Q5, risk 7) | 18 | The owner's word to release, as for every release; then before each approval, besides `release-approve.sh`'s exit 0: **Sign**, the producer's Build log holds `release-checks.sh: image-built: MacMosh-X.Y.Z.dmg passed`; **Notarize**, Sign's log holds `make-disk-image.sh: made MacMosh-X.Y.Z.dmg`, `sign-disk-image.sh: signed MacMosh-X.Y.Z.dmg (Developer ID)` and `release-checks.sh: image-signed: MacMosh-X.Y.Z.dmg passed`; **Publish**, Notarize's log holds `notarize.sh: disk image: Apple accepted submission <id>`, the image's issue lines (read them; warnings go on #246), `notarize.sh: disk image: stapled and validated dist/signed/MacMosh-X.Y.Z.dmg` and both `release-checks.sh: image-notarized:` lines, and Verify publication's last line is the four-asset line. The log look of `docs/releasing.md` section 4 runs on both runs | A missing line with an exit 0 is a contradiction: reject the stage and tell the owner. A failed job: recover as `docs/releasing.md` section 5 says | The script decides each approval; the coordinator stops on a contradiction |
| G9 (section 7.3, risk 14) | 18 | Whether Notarize's image steps pass: Apple's answer, `stapler`, Gatekeeper on an APFS image | The release stops before Publish (nothing ships). The fallback, `-fs HFS+` for the release image and the layout job together by a pull request with new pictures, changes Q3's answer | **The owner** chooses the fallback or another way |
| G10 (risk 9) | 18 | `Check the download`'s table after the first image release: the thirteen new rows, and `Quarantine flag on the app from the disk image` | A FAIL row after Publish: the release is public; the coordinator tells the owner and opens an issue. The quarantine value is recorded on #246, never a stop | The coordinator reports; **the owner** decides any follow-up |
| G11 (Q9, section 7.4) | 18 | With the owner's go-ahead only: on his Mac, download the image, check the checksum, `diskutil image attach --readOnly --nobrowse`, signature, ticket, Gatekeeper, the app is the zip's app, the app's `macmosh --version`, `diskutil eject`. Nothing is copied into Applications. Then his seven steps of design 7.4 | Any check fails: tell the owner, record it on #246 | **The owner** gives the go-ahead and does steps 1 to 7 |
| G12 | 18, 19 | Stage 6's diff (the landing page's two lines), then stage 7's (the README's two lines) | — | **The owner**: live, customer-facing words |

## Where other work meets this plan

`feat/241-regular-app` (to ship as 1.2.0) changes two of the same places:

- **`.github/workflows/macos-release-protected.yml` and `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.** 241's Task 19 changes the cask's `desc` (workflow line 327, test line 675); stage 5 here changes the notes' line 318 (test line 690) in the same step and the same test, and Sign, Notarize, Verify publication, Publish and Check the download. Whichever lands second merges `main` in, runs `swift test --filter "ReleaseWorkflowTests|ReleasePublishStepTests|ReleaseApproveTests|ReleaseRunbookTests"`, and checks both lines by eye. Both are guarded changes and wait on the owner.
- **`marketing/index.html` line 492 and the README.** 241's Task 18 changes line 492's second sentence (`No window opens: …` becomes `Open it, and its window opens.`) and its test `theWordsSayTheAppHasAWindow` pins the whole line, `Download the zip, open it and move MacMosh.app to Applications. Open it, and its window opens.`; stage 6 here changes line 491 and line 492's first sentence. 241's README lines (first paragraph, Build it from source step 6, First use) are not the Install lines stage 7 changes.
- **The order that keeps them apart.** The first release with the image is the first version tagged after stage 5 merges (Q5). If stage 5 merges before 1.2.0 is tagged, 1.2.0's version pull request carries both 241's Task 18 and stage 6: one pull request, one edit of line 492, and 241's assertion becomes `Download the disk image, open it and drag MacMosh to Applications. Open it, and its window opens.` (Question 4). If 1.2.0 is tagged first, stage 6 rides the next version pull request after 241's words are on `main`, and edits only line 492's first sentence. Stage 6's own test (Task 18) checks only its own sentences, so it holds in either order.

---

## Stage 1: the updater test (branch `test/246-updater-assets`)

Contains Task 1. Before it starts: nothing. Before it merges: both checks pass.

### Task 1: A disk image beside the zip is the same offer to a 1.1.0 copy (design section 0)

**Files:** Test: `Tests/MacMoshKitTests/ReleaseFeedTests.swift`.

**Interfaces:** Consumes `FeedSamples.zip(name:size:url:digest:)`, `sum(url:)`, `answer(assets:)` (`Tests/MacMoshKitTests/Support/UpdateFakes.swift:14-25`). Produces nothing.

- [ ] **Step 1: Write the test** (it pins behaviour that exists, so it passes at once; no product code changes):

```swift
/// Design #246 section 0: an image and its checksum beside the zip change nothing the updater reads.
@Test func aDiskImageBesideTheZipIsTheSameOffer() {
    let image: [String: Any] = ["name": "MacMosh-1.1.0.dmg", "size": 23_456_789,
                                "browser_download_url": Self.base + "MacMosh-1.1.0.dmg", "digest": Self.digest]
    let imageSum: [String: Any] = ["name": "MacMosh-1.1.0.dmg.sha256", "size": 100,
                                   "browser_download_url": Self.base + "MacMosh-1.1.0.dmg.sha256", "digest": NSNull()]
    #expect(read(answer(assets: [image, imageSum, zip(), sum()])) == read(answer(assets: [zip(), sum()])))
    #expect(read(answer(assets: [zip(digest: NSNull()), image, sum(), imageSum])) == read(answer(assets: [zip(digest: NSNull()), sum()])))
    // Neither the image nor its checksum is ever an offer by itself.
    #expect(read(answer(assets: [image, imageSum])) == .noOffer)
}
```
- [ ] **Step 2: Run** `swift test --filter ReleaseFeedTests` · Expected: PASS. (A failure means the updater reads more than section 0 says: stop and report; do not change `Sources/`.)
- [ ] **Step 3: Commit.** `git add Tests/MacMoshKitTests/ReleaseFeedTests.swift && git commit -m "Updater: a disk image beside the zip is the same offer (#246)"`

---

## Stage 2: making and checking the image (branch `feat/246-make-disk-image`)

Contains Tasks 2 and 3. Before it starts: nothing. Before it merges: both checks pass, and the coordinator's answer to Question 5. Nothing in a release calls these yet.

### Task 2: `scripts/make-disk-image.sh` and the `hdiutil` stand-in (design 4.2)

**Files:** Create `scripts/make-disk-image.sh` (mode 755). Modify `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift` (a `hdiutil` entry in `stubs`), `Tests/MacMoshHostTests/Support/ReleaseHarness.swift` (setUp writes `repo/scripts/disk-image/layout.DS_Store` and `background.tiff` as made-up bytes, `stand-in layout\n` and `stand-in picture\n`, and `repo/App/Info.plist` with `CFBundleIdentifier` `io.example.macmosh`; the doc comment's list of stand-ins gains `hdiutil`), `scripts/check.sh` (the line `shellcheck scripts/make-disk-image.sh`, after `shellcheck scripts/release-approve.sh`), `Tests/MacMoshHostTests/ReleaseScriptRulesTests.swift` (`releaseScripts` gains `"make-disk-image.sh"`; `noReleaseScriptRunsTheBuiltApp`'s list, line 49, gains it). Test: `Tests/MacMoshHostTests/ReleaseDiskImageTests.swift` (new; `extension HostScriptTests { @Suite struct ReleaseDiskImageTests }`, so the Build job's filter selects it).

**Interfaces.** Produces, for Tasks 3, 5, 12, 13:
- `scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>`; exit 0 made, 1 refused or failed, 2 usage. Stdout on success, its one line: `make-disk-image.sh: made MacMosh-X.Y.Z.dmg`. Failures, on stderr: `make-disk-image.sh: FAILED: <what>`, where `<what>` is one of `<app> does not exist.`, `scripts/disk-image/<name> is missing.` (`layout.DS_Store`, then `background.tiff`), `<out> already holds a disk image (<name>).`, `hdiutil could not make MacMosh-X.Y.Z.dmg; its output is above.`
- Its order (design 4.2): a staging folder by `mktemp -d` under `RUNNER_TEMP`, else `TMPDIR`; `ditto <app> <staging>/MacMosh.app`; `ln -s /Applications <staging>/Applications`; `mkdir <staging>/.background`, `cp scripts/disk-image/background.tiff <staging>/.background/background.tiff`, `cp scripts/disk-image/layout.DS_Store <staging>/.DS_Store`; `hdiutil create -volname MacMosh -srcfolder <staging> -fs APFS -format UDZO <out>/MacMosh-X.Y.Z.dmg`; the staging folder to `$HOME/.Trash` in an `EXIT` trap. A failed `hdiutil` leaves no `<out>/MacMosh-X.Y.Z.dmg` (if a partial file exists, it is moved to the Trash). `mkdir -p <out>` first. It verifies and attaches nothing.
- The `hdiutil` stand-in (Ruling 16): logs `hdiutil <arguments>`; `create … -srcfolder S … <file>` writes `<file>` as `tar -cf` of S; `verify <file>` exits 0; `attach <file> … -mountpoint M` unpacks into M; `detach M` moves M's contents to `$HOME/.Trash/hdiutil-detached-<n>` and exits 0; the faults of Ruling 16; any other verb exits 97.

- [ ] **Step 1: Write the failing tests** in `ReleaseDiskImageTests`, each with `ReleaseHarness(scripts: ["make-disk-image.sh"], standInBuild: false)`, a two-file stand-in app made with the harness's own helper pattern (`dist/app/MacMosh.app/Contents/MacOS/MacMosh`, `Contents/Info.plist`), version `0.1.0`, `--out dist/out`:
  - `everyDiskImageToolHasAStandIn`: `ReleaseHarness.stubs.map(\.0)` contains `hdiutil`, `codesign`, `xcrun`, `spctl`, `ditto`, `plutil`.
  - `makesTheImageFromTheSignedApp`: exit 0; `lastLine(stdout) == "make-disk-image.sh: made MacMosh-0.1.0.dmg"`; `h.calls` holds exactly one `hdiutil create -volname MacMosh -srcfolder <path> -fs APFS -format UDZO dist/out/MacMosh-0.1.0.dmg` and no `-ov`; `tar -tf dist/out/MacMosh-0.1.0.dmg` lists, at its top level, exactly `.DS_Store`, `.background`, `Applications`, `MacMosh.app`; `Applications` is a link whose target is `/Applications`; `.DS_Store` equals `stand-in layout\n`; no `macmosh-` staging folder is left under `runner-temp`, and one is in the Trash.
  - `refusesAFolderThatAlreadyHoldsADiskImage` (Review Focus 5): `dist/out/Other.dmg` exists; exit 1; stderr `make-disk-image.sh: FAILED: dist/out already holds a disk image (Other.dmg).\n`; no `hdiutil` call.
  - `leavesNoImageWhenHdiutilFails`: fault `create-fails`; exit 1; stderr ends `make-disk-image.sh: FAILED: hdiutil could not make MacMosh-0.1.0.dmg; its output is above.\n`; no `dist/out/MacMosh-0.1.0.dmg`; the staging folder is in the Trash.
  - `refusesMissingLayoutFiles` (arguments `layout.DS_Store`, `background.tiff`): that file moved away; exit 1; the sentence names it; no `hdiutil` call.
  - `refusesAWrongShape`: no arguments, a missing `--out`, an unknown `--adhoc`, an empty value: exit 2, stderr starts `usage: scripts/make-disk-image.sh`.
- [ ] **Step 2: Run** `swift test --filter ReleaseDiskImageTests` · Expected: FAIL (no script, no stand-in).
- [ ] **Step 3: Implement** the stand-in first, then the script, then the harness files, `check.sh` and the two lists in `ReleaseScriptRulesTests`.
- [ ] **Step 4: Run** `shellcheck scripts/make-disk-image.sh` · Expected: no findings. Then `swift test --filter "ReleaseDiskImageTests|ReleaseScriptRulesTests|ReleaseHarnessTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/make-disk-image.sh scripts/check.sh Tests/MacMoshHostTests && git commit -m "Release: make-disk-image.sh and a stand-in hdiutil (#246)"`

### Task 3: `release-checks.sh image-built` (design 4.1.5, 4.2)

**Files:** Modify `scripts/release-checks.sh`, `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift` (only if a fault of Ruling 16 is missing). Test: `Tests/MacMoshHostTests/ReleaseChecksTests.swift`.

**Interfaces.** Consumes Task 2's script and stand-in. Produces, for Tasks 5, 8, 12:
- `scripts/release-checks.sh image-built --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>`. Its own `allowed` list; `--app` must be a folder (the existing line 107), `--image` a file. The usage text gains this form and the header comment says what it checks.
- `image_allowed_extras=""`, a constant near the top with a comment: "Entries hdiutil itself adds at an image's top level, from the listings of the Disk image pictures workflow on macos-15 and macos-26 (design rule 4.1.5); set in #246's stage 3, changed only with new listings."
- In order: `hdiutil verify <dmg>`; attach (`hdiutil attach -readonly -nobrowse -noautoopen -mountpoint <fresh folder> <dmg>`, Ruling 10); `ls -A` of the mount: each of `.DS_Store`, `.background`, `Applications`, `MacMosh.app` present, and every other entry in `image_allowed_extras`; `Applications` a link whose target (`readlink`) is exactly `/Applications`; `cmp` of `.DS_Store` with `scripts/disk-image/layout.DS_Store` and of `.background/background.tiff` with `scripts/disk-image/background.tiff`; `diff -r <mount>/MacMosh.app <app>`; detach. Success line, stdout: `release-checks.sh: image-built: MacMosh-X.Y.Z.dmg passed`.
- Shared helpers later stages reuse: `attach_image`, `detach_image`, `check_image_contents` (everything after verify).
- Failure sentences (`release-checks.sh: FAILED: …`), with `<name>` the image's file name: `the disk image <name> did not verify (hdiutil verify).`; `could not attach <name> read-only.`; `<name> lacks <entry> at its top level.`; `<name> holds <entry> at its top level, which is not allowed.`; `Applications in <name> is not a link to /Applications.`; `.DS_Store in <name> is not scripts/disk-image/layout.DS_Store.`; `.background/background.tiff in <name> is not scripts/disk-image/background.tiff.`; `the app in <name> is not <app> file for file.`; `could not detach <name>.`

- [ ] **Step 1: Write the failing tests** (an image made in the test by running Task 2's script in the same harness):
  - `imageBuiltPassesAGoodImage`: exit 0, last line as above; calls in order `hdiutil verify`, `hdiutil attach … -readonly -nobrowse -noautoopen -mountpoint …`, `hdiutil detach …`.
  - `imageBuiltStopsOnEachCheck` (arguments: `verify-fails`, `attach-fails`, `image-extra-entry`, `image-other-layout`, `image-other-app`, a test-made image whose `Applications` points to `/tmp`, one lacking `.background`) · each its sentence above, exit 1.
  - `imageBuiltAllowsOnlyTheListedExtras`: reads `image_allowed_extras` from the script's text; for each name it lists, an image that also holds that entry passes; `.Trashes` passes only if listed.
  - `imageBuiltDetachesAfterAFailure` (Ruling 10): with `image-other-layout`, a `hdiutil detach` call follows the attach, and no mount folder is left under `runner-temp`.
  - `refusesAWrongShape` gains `image-built` without `--image`, and `--app` a file: exit 2 and `… does not exist.` respectively.
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `shellcheck scripts/release-checks.sh` · Expected: no findings. Then `swift test --filter "ReleaseChecksTests|ReleaseDiskImageTests|ReleaseScriptRulesTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh Tests/MacMoshHostTests && git commit -m "Release: release-checks.sh image-built (#246)"`

---

## Stage 3: the layout and the pictures (branch `feat/246-disk-image-pictures`)

Contains Tasks 4 to 6. Before it starts: stage 2 on `main`. Before it merges: both checks pass; G1, G2, G3, G4 settled. Not a release change in section 6's sense, though the allowlist constant of Task 6 is in a guarded script (Question 5).

### Task 4: The picture's drawing, the layout's settings, and the layout job's script (design 7.2 item 1; Rulings 1 to 3)

**Files:** Create `scripts/disk-image/draw-background.swift`, `scripts/disk-image/layout-settings.txt`, `scripts/ci/disk-image-layout.sh` (755). Modify `scripts/check.sh` (`swiftc -typecheck scripts/disk-image/draw-background.swift` beside the draw-icon line; `shellcheck scripts/ci/disk-image-layout.sh` under "shellcheck scripts/ci"). Test: `Tests/MacMoshHostTests/ReleaseDiskImageTests.swift`.

**Interfaces.** Produces, for Task 5:
- `swift scripts/disk-image/draw-background.swift <out-folder>` writes `background.png` (640 by 400 pixels) and `background@2x.png` (1280 by 800): ground `#EFEFF2`; between the two icons, at the icons' height, a short arrow of dots in `#9D90D1` with its head in `#6D4FD6`; no words, no logo. Exit 1 with a line on failure. Run only on runners.
- `scripts/ci/disk-image-layout.sh <out-folder>`, run only on runners, in order (design 7.2 item 1): the two PNGs (draw-background.swift); `tiffutil -cathidpicheck background.png background@2x.png -out background.tiff` [S11][P2], failing on any warning it prints; a staging folder with an empty stand-in `MacMosh.app` folder, `Applications` (`ln -s /Applications`) and `.background/background.tiff`; `hdiutil create -volname MacMosh -srcfolder <staging> -fs APFS -format UDRW <tmp>/layout.dmg` [S8]; `hdiutil attach` (writable, visible to Finder, at `/Volumes/MacMosh`); `osascript` telling Finder, from `layout-settings.txt`: the window's `current view` icon view, `toolbar visible` false, `statusbar visible` false, its bounds (origin plus content size), `icon size` 128, `background picture` the `.background:background.tiff` file, each item's `position` [S23]; close the window; wait until `.DS_Store` exists and its size is the same on two reads 5 seconds apart, at most 60 seconds (design: Finder saves late [S13][S15]); detach; attach again read-only; copy `.DS_Store` out as `<out>/layout.DS_Store`, refusing an empty one; detach. `<out>` then holds exactly `background.png`, `background@2x.png`, `background.tiff`, `layout.DS_Store`. Each failure prints `disk-image-layout: FAILED: <what>` and exits 1; a Finder that cannot be driven fails with what `osascript` said (Gate G1).
- Settings keys of Ruling 3; the scripts read them with `sed -n 's/^<key>=//p'`.

- [ ] **Step 1: Write the failing test** `theLayoutSettingsAreTheDesigns`: `layout-settings.txt` has exactly the six keys of Ruling 3, `icon_size=128`, `content_width=640`, `content_height=400`; both positions' second numbers are equal and the app's first number is less than Applications'. And `theLayoutAndPictureScriptsKeepTheirLimits`: the text of `disk-image-layout.sh` contains `-fs APFS -format UDRW` and `-volname MacMosh`, contains no `secrets.`, `vars.`, `curl`, `pip`, `brew`, `npm`, `dmgbuild` (Q1: our own script), and does not source `layout-settings.txt` (no line matching `(^|\s)(\.|source)\s+\S*layout-settings`).
- [ ] **Step 2: Run** `swift test --filter ReleaseDiskImageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `shellcheck scripts/ci/disk-image-layout.sh` and `bash -n scripts/ci/disk-image-layout.sh` · Expected: nothing printed. Then `swift test --filter ReleaseDiskImageTests` · Expected: PASS. (The Swift file is compiled only by GitHub: the required check's typecheck line and the layout job; Question 2.)
- [ ] **Step 5: Commit.** `git add scripts/disk-image scripts/ci/disk-image-layout.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseDiskImageTests.swift && git commit -m "Disk image: the picture's drawing, the layout's settings and the layout job's script (#246)"`

### Task 5: The pictures workflow and its script (design 7.2; Q8; Rulings 1, 4, 5, 6)

**Files:** Create `.github/workflows/disk-image-pictures.yml`, `scripts/ci/disk-image-pictures.sh` (755). Modify `scripts/check.sh` (`shellcheck scripts/ci/disk-image-pictures.sh`). Test: `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.

**Interfaces.** Consumes Tasks 2 to 4. Produces:
- `disk-image-pictures.yml`, name `Disk image pictures`. `on: pull_request: paths:` as a block list: `scripts/disk-image/**`, `scripts/make-disk-image.sh`, `scripts/release-checks.sh`, `scripts/ci/disk-image-*.sh`, `.github/workflows/disk-image-pictures.yml`, `.github/workflows/macos-release.yml`, `.github/workflows/macos-release-protected.yml`, `Sources/MacMoshKit/MacMoshKit.swift`. No other trigger. `permissions:` exactly `contents: read`. `concurrency: group: disk-image-pictures-${{ github.ref }}`, `cancel-in-progress: true`. Every action pinned as in `ReleaseWorkflows.pins`; every checkout `persist-credentials: false`.
- Job `layout` (`runs-on: macos-15`, `timeout-minutes: 30`, `outputs: made: ${{ steps.decide.outputs.made }}`): checkout; step `Decide` (`id: decide`) writes `made=false` to `$GITHUB_OUTPUT` when `scripts/disk-image/layout.DS_Store` exists, else `made=true` (Ruling 1); `Make the layout` (`if: steps.decide.outputs.made == 'true'`, `timeout-minutes: 15`) runs `scripts/ci/disk-image-layout.sh "$RUNNER_TEMP/disk-image-layout"`; upload `disk-image-layout` (same condition, `if-no-files-found: error`, `retention-days: 7`).
- Job `pictures` (`needs: layout`, matrix `os` as a block list `macos-15`, `macos-26`, `fail-fast: false`, `timeout-minutes: 40`): checkout; download `disk-image-layout` into `scripts/disk-image` (`if: needs.layout.outputs.made == 'true'`); `scripts/build-app.sh --adhoc --into dist/pictures`; `scripts/ci/disk-image-pictures.sh` with `PICTURES_OUT: ${{ runner.temp }}/disk-image-pictures` and `PICTURES_OS: ${{ matrix.os }}` in `env:` (`timeout-minutes: 15`); upload `disk-image-pictures-${{ matrix.os }}` with `if: ${{ !cancelled() }}`.
- `scripts/ci/disk-image-pictures.sh`, in order (Ruling 6): read the version from `Sources/MacMoshKit/MacMoshKit.swift`; `scripts/make-disk-image.sh --app dist/pictures/MacMosh.app --version <v> --out "$PICTURES_OUT/image"`; attach read-only, hidden, and write `ls -A` of its top level to `$PICTURES_OUT/disk-image-$PICTURES_OS-listing.txt`, detach; `scripts/release-checks.sh image-built …`; Ruling 5's two lines, from an ad hoc-signed copy of the image (`codesign --force --sign - -i <CFBundleIdentifier>.dmg`) and from the ad hoc app, printed to the log and written to `disk-image-$PICTURES_OS-signature-lines.txt`; attach the image without `-nobrowse` and have Finder open its window; a picture in light, `disk-image-$PICTURES_OS-light.png`, taken as `scripts/ci/icon-pictures.sh` takes its pictures; switch to dark through System Events and read it back as `icon-pictures.yml`'s "Turn on dark" does (a run that stayed light fails with that line); the picture in dark; detach.

- [ ] **Step 1: Write the failing tests.** `thePicturesWorkflowHasNoSecretsAndReadsOnly`, beside `theProducerHasNoSecretsAndReadsOnly` (line 381), in its form: `file.keys("permissions") == ["contents"]` and `file.scalar("permissions.contents") == "read"`; `jobsWithPermissions(file) == []` and `jobsWithAnEnvironment(file) == []`; none of `secrets.`, `vars.`, `github.token`, `environment:`, `workflow_dispatch`, `schedule` in the text; `file.keys("on") == ["pull_request"]`; `file.list("on.pull_request.paths")` is exactly the eight paths above; every `uses` is `<action>@<pins sha>` with its tag comment; every checkout has `persist-credentials: false`. `bothWorkflowsAreInTheSubset` also loads `.github/workflows/disk-image-pictures.yml`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement** both files.
- [ ] **Step 4: Run** `shellcheck scripts/ci/disk-image-pictures.sh` and `bash -n scripts/ci/disk-image-pictures.sh` · Expected: nothing printed. Then `swift test --filter "ReleaseWorkflowTests|ReleaseScriptRulesTests"` · Expected: PASS (`everyWorkflowWatchingTheBuildWatchesTheScriptsItRuns` does not apply: these paths do not name `scripts/build-app.sh`).
- [ ] **Step 5: Commit.** `git add .github/workflows/disk-image-pictures.yml scripts/ci/disk-image-pictures.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Disk image pictures: the secret-less layout and picture workflow (#246)"`
- [ ] **Step 6 (the coordinator):** push the branch, open the pull request ("Part of #246"), and wait on the run with one blocking command. **Gate G1** reads the layout job. Expected on this first run: the layout is made, and each pictures job stops at `image-built` if `hdiutil` adds an entry the empty allowlist does not hold (Ruling 6); the listings and signature lines are in the artifacts either way.

### Task 6: The committed layout, the picture and the allowlist (design 4.1.5, 4.1.6; Gates G1 to G4)

**Files:** Create, from the coordinator's download of run N's `disk-image-layout` artifact: `scripts/disk-image/layout.DS_Store`, `background.tiff`, `background.png`, `background@2x.png`. Modify `scripts/release-checks.sh` (`image_allowed_extras` only). Test: `ReleaseChecksTests.swift`, `ReleaseDiskImageTests.swift`.

**Interfaces.** Consumes the files and listings the coordinator places in `<scratch>/246-t6-artifacts/` (a builder never runs `gh`). Produces the committed layout that every release copies.

- [ ] **Step 1: Write the failing test** `theCommittedLayoutIsComplete` in `ReleaseDiskImageTests`: `scripts/disk-image/` holds exactly `background.png`, `background@2x.png`, `background.tiff`, `draw-background.swift`, `layout-settings.txt`, `layout.DS_Store`; each non-empty.
- [ ] **Step 2: Run** `swift test --filter ReleaseDiskImageTests` · Expected: FAIL.
- [ ] **Step 3: Copy the four files** byte for byte from `<scratch>/246-t6-artifacts/disk-image-layout/`, and set `image_allowed_extras` to the entries of the two listings beyond the four, sorted, each once (Gate G3). If a listing holds none, it stays `""`.
- [ ] **Step 4: Run** `swift test --filter "ReleaseDiskImageTests|ReleaseChecksTests"` · Expected: PASS. Then `shellcheck scripts/release-checks.sh` · Expected: no findings.
- [ ] **Step 5: Commit.** `git add scripts/disk-image scripts/release-checks.sh Tests/MacMoshHostTests && git commit -m "Disk image: the layout and picture from the layout job, and hdiutil's own entries (#246)"`
- [ ] **Step 6 (the coordinator):** push; the layout job now skips (Ruling 1) and both pictures jobs run on the committed files. **Gates G2, G4** read that run; **G2** is the owner's. A changed layout or picture repeats Ruling 1's switch and Tasks 5 step 6 and 6. The pull request merges after G2's yes, by the usual rule.

---

## Stage 4: signing, notarizing and the approval's exact line (branch `release/246-sign-notarize-image`, guarded)

Contains Tasks 7 to 11. Before it starts: stage 2 on `main` (stage 3 is not needed: these scripts read the committed layout only through `image-built`'s checks, which the tests run on stand-in files). Before it merges: both checks pass, and Gate G6. This pull request changes no release's outcome: the new scripts are not called yet, and line 462's whole-line match holds for today's log.

### Task 7: `scripts/sign-disk-image.sh` (design 4.2)

**Files:** Create `scripts/sign-disk-image.sh` (755). Modify `Support/ReleaseStandIns.swift` (`codesign`: with `-i <id>` while signing a path ending `.dmg`, it writes `<id>` to `$root/identifier-<basename>`; `--display --verbose=4` on a `.dmg` prints `Identifier=<that id>` first; fault `image-other-identifier` prints `Identifier=io.example.other.dmg`), `scripts/check.sh` (`shellcheck scripts/sign-disk-image.sh`), `ReleaseScriptRulesTests.swift` (`releaseScripts` and line 49's list gain it). Test: `ReleaseDiskImageTests.swift`.

**Interfaces.** Produces, for Tasks 8 and 13:
- `scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>`; exit 0, 1, 2. Runs exactly `codesign --force --timestamp --keychain <file> --sign <SHA-1> -i <identifier> <file.dmg>` [S4][P3], the identifier `plutil -extract CFBundleIdentifier raw -o - App/Info.plist` followed by `.dmg`. Stdout: `sign-disk-image.sh: signed MacMosh-X.Y.Z.dmg (Developer ID)` (the image's file name). Failures (`sign-disk-image.sh: FAILED: …`): `<image> does not exist.`; `the keychain <file> does not exist.`; `the identity is the certificate's SHA-1 (40 hexadecimal digits).`; `could not read CFBundleIdentifier from App/Info.plist.`; `codesign could not sign <name>; its output is above.` No ad hoc form; never prints the identity.

- [ ] **Step 1: Write the failing tests:** `signsTheImageWithItsIdentifier` (calls hold exactly `codesign --force --timestamp --keychain <kc> --sign ABCDEF0123456789ABCDEF0123456789ABCDEF01 -i io.example.macmosh.dmg dist/signed/MacMosh-0.1.0.dmg`; stdout the line above); `neverPrintsTheIdentity` (neither stream contains `ABCDEF01`); `refuses` (arguments: a 39-digit identity, a missing keychain, a missing image, an `App/Info.plist` without the key, each with its sentence); `aFailedCodesignEndsInOneLine` (an identity the stand-in refuses: exit 1, last stderr line the codesign sentence); `refusesAWrongShape` (`--adhoc`, a missing `--keychain`, an empty value: exit 2).
- [ ] **Step 2: Run** `swift test --filter ReleaseDiskImageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `shellcheck scripts/sign-disk-image.sh` · Expected: no findings. Then `swift test --filter "ReleaseDiskImageTests|ReleaseScriptRulesTests|ReleaseSignAppTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/sign-disk-image.sh scripts/check.sh Tests/MacMoshHostTests && git commit -m "Release: sign-disk-image.sh (#246)"`

### Task 8: `release-checks.sh image-signed` (design 4.2)

**Files:** Modify `scripts/release-checks.sh`, `Support/ReleaseStandIns.swift` (`codesign --verify --strict` on a `.dmg` honours a new fault `image-verify-fails`). Test: `ReleaseChecksTests.swift`.

**Interfaces.** Consumes Tasks 3 and 7. Produces, for Task 13: `scripts/release-checks.sh image-signed --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--identity-sha1-file <file>] [--team]`. Everything `image-built` checks (`check_image_contents` after verify), then `codesign --verify --strict --verbose=2 <dmg>`; `codesign --display --verbose=4 <dmg>` into `<out>/signature-disk-image.txt`, never printed: its `Identifier=` line is `Identifier=<CFBundleIdentifier>.dmg`; a `Timestamp=` line exists; with `--identity-sha1-file`, the certificate (as `check_identity` reads it, into `<out>/certificate-disk-image-`) is that file's; with `--team`, `TeamIdentifier=` is `$APPLE_TEAM_ID`. Stdout: `release-checks.sh: image-signed: MacMosh-X.Y.Z.dmg passed`. New failure sentences: `the signature of <name> did not verify (codesign --verify --strict).`; `<name> is not signed with the identifier <identifier>.`; `<name> has no secure timestamp.`; `the certificate that signed <name> is not the one import-signing.sh imported.`; `the signature on <name> is not from the team in APPLE_TEAM_ID.`; and `APPLE_TEAM_ID is empty, so the team cannot be checked.` as today.

- [ ] **Step 1: Write the failing tests:** `imageSignedPassesASignedImage` (with `--identity-sha1-file` and `--team`, the stand-in values); `imageSignedStopsOnEachCheck` (arguments: `image-verify-fails`, `image-other-identifier`, `no-timestamp`, `other-certificate`, `other-team`, `image-other-app`, each its sentence); `imageSignedKeepsTheOwnerOffTheTerminal` (neither stream contains `Authority=`, `TeamIdentifier=` or `Stand-in Signer`).
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `shellcheck scripts/release-checks.sh` · Expected: no findings. Then `swift test --filter "ReleaseChecksTests|ReleaseScriptRulesTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh Tests/MacMoshHostTests && git commit -m "Release: release-checks.sh image-signed (#246)"`

### Task 9: `notarize.sh --disk-image` (design 4.2; Ruling 8)

**Files:** Modify `scripts/notarize.sh`, `Support/ReleaseStandIns.swift` (`xcrun stapler staple <x.dmg>` appends the line `stand-in ticket` to the file; `stapler validate <x.dmg>` passes only when its last line is that; the faults `staple-fails`, `staple-passing-once`, `validate-fails` apply as for an app). Test: `ReleaseNotarizeTests.swift`.

**Interfaces.** Produces, for Task 13:
- `scripts/notarize.sh --disk-image <file.dmg> --out <folder>`; `--disk-image` with `--zip` or `--app` is a usage error, and the usage text names both forms. The `--zip … --app …` form, its key handling and every line it prints are unchanged. Same key decoding into `AuthKey_<id>.p8` under `RUNNER_TEMP`, same `remove_key` trap and its one `rm -f -- "$key"` line (no second `rm`). Sends the image, `--wait --timeout 30m`; requires `Accepted`; Apple's log `jobId`, `archiveFilename` (the image's name) and `sha256` (the image as sent); its issues listed; then staples and validates the image with today's five tries.
- Its own lines, all on stdout unless a failure: `notarize.sh: disk image: sending MacMosh-X.Y.Z.dmg to Apple's notary service; this waits up to 30 minutes`; `notarize.sh: disk image: Apple's notary log lists no issues.` or `notarize.sh: disk image: Apple's notary log lists <n> issue(s):` then `notarize.sh: disk image: issue: <severity>: <path>: <message>` per issue; `notarize.sh: disk image: Apple accepted submission <id>`; `notarize.sh: disk image: xcrun stapler <action> hit a passing fault; trying again in <s> seconds (try <n> of 5)`; last, `notarize.sh: disk image: stapled and validated <file>` (the path as given). Failures: `notarize.sh: disk image: FAILED: <what>`, with today's sentences (`<file> does not exist.`, `notarytool could not send <name> to Apple; what it said is above.`, …) and masked lines `notarize.sh: disk image: notarytool said: …`.
- `<out>/notary-receipt.json`, exactly:
  ```
  {
    "schema": 1,
    "submission_id": "<id>",
    "status": "<status>",
    "sent_sha256": "<64 hex of the image as sent>",
    "stapled": true
  }
  ```
  (the `submission_id` and `status` lines in today's shape, because Task 13's evidence step reads them with today's two `sed` lines).

- [ ] **Step 1: Write the failing tests:** `notarizesStaplesAndValidatesTheDiskImage` (exit 0; the lines in the order above; last line `notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg`; the receipt exactly, its `sent_sha256` the SHA-256 of the file before stapling, which now differs from the file's); `everyDiskImageLineHasItsPrefix` (for a passing run and for each of `json-upload-fails`, `json-notary-invalid`, `log-issues`, `log-other-sha`, `staple-passing-once`: every line of stdout and stderr either starts `notarize.sh: disk image: ` or is `stapler`'s relayed output, and none starts `notarize.sh: ` without `disk image: `); `stopsBeforeStaplingTheDiskImage` (arguments: `json-upload-fails`, `json-notary-invalid`, `json-notary-unfinished`, `log-fails`, `log-other-sha`, `log-other-job`, `log-other-name`, `log-not-accepted`: exit 1, no `stapler` call); `theKeyFileIsGoneAfterEveryRun` and `noValueIsPrintedOnAnyPath` run the same cases with `--disk-image` too; `refusesAWrongShape` gains `--disk-image x.dmg --zip y.zip --out o`, `--disk-image x.dmg` without `--out`, and `--disk-image ""`.
- [ ] **Step 2: Run** `swift test --filter ReleaseNotarizeTests` · Expected: FAIL.
- [ ] **Step 3: Implement.** One parse, then a `form` variable; the submit, log, issues and staple code shared, with the prefix and the stapled path as the only differences.
- [ ] **Step 4: Run** `shellcheck scripts/notarize.sh` · Expected: no findings. Then `swift test --filter "ReleaseNotarizeTests|ReleaseScriptRulesTests"` · Expected: PASS (today's tests unchanged and passing prove the zip form is unchanged).
- [ ] **Step 5: Commit.** `git add scripts/notarize.sh Tests/MacMoshHostTests && git commit -m "Release: notarize.sh's disk image form (#246)"`

### Task 10: `release-checks.sh image-notarized` (design 4.2; Ruling 11)

**Files:** Modify `scripts/release-checks.sh`, `Support/ReleaseStandIns.swift` (`spctl -a -t open -vvv --context context:primary-signature <x.dmg>` answers like `--assess`, with a fault `image-gatekeeper-rejects`; `codesign --display -vvv <app>` prints `CandidateCDHashFull sha256=<shasum -a 256 of <app>/Contents/MacOS/MacMosh>`, and with a fault `image-other-cdhash` another value for a path not under `dist/`). Test: `ReleaseChecksTests.swift`.

**Interfaces.** Produces, for Task 13: `scripts/release-checks.sh image-notarized --image <dmg> --app <the notarized MacMosh.app> --version <X.Y.Z> --out <folder>`, in design 4.2's order: the `spctl --status` guard and sentence of `run_notarized` (lines 323 to 326); `xcrun stapler validate <dmg>`; `spctl -a -t open -vvv --context context:primary-signature <dmg>` [S5] into `<out>/gatekeeper-disk-image.txt`, printing `release-checks.sh: image-notarized: Gatekeeper accepted the disk image (source=…)` with only its `source=` text; attach; on the mounted `MacMosh.app`: `codesign --verify --deep --strict --verbose=2`; the `CandidateCDHashFull sha256=` value of `codesign --display -vvv` [S22] for it and for `--app`, equal, and only then `<out>/cdhash.txt` written as exactly two lines `app <hex>` and `disk-image-app <hex>`; `spctl --assess --type execute -vv` into `<out>/gatekeeper-disk-image-app.txt`; its version by `plutil` (Ruling 11); detach; `(cd <dmg's folder> && shasum -a 256 <name>) > <out>/<name>.sha256`; last line `release-checks.sh: image-notarized: the mounted copy passed; MacMosh-X.Y.Z.dmg SHA-256 <hex>`. Failure sentences: the Gatekeeper-off sentence as today; `<name> has no valid ticket (xcrun stapler validate).`; `Gatekeeper did not accept the disk image (<source>); its whole answer is in <out>/gatekeeper-disk-image.txt.`; `the app in <name> did not verify (codesign --verify --deep --strict).`; `could not read the CandidateCDHashFull sha256 of <app>.`; `the app in <name> is not the notarized app (its CandidateCDHashFull sha256 differs).`; `Gatekeeper did not accept the app in <name> (<source>).`; `the app in <name> says version <found>, not <version>.`

- [ ] **Step 1: Write the failing tests:** `imageNotarizedPassesAndWritesTheChecksumAndTheCDHashes` (the two lines on stdout in order; `cdhash.txt` exactly two lines with equal hex; the `.sha256` file is `<hex>  MacMosh-0.1.0.dmg\n` of the file as it stands); `imageNotarizedAsksWhetherGatekeeperIsOnFirst` (`gatekeeper-off`: exit 1, the first call is `spctl --status`, no `xcrun`, no `hdiutil`); `imageNotarizedStops` (arguments: `validate-fails`, `image-gatekeeper-rejects`, `verify-fails`, `image-other-cdhash`, `copy-gatekeeper-rejects`, a stand-in app whose `Info.plist` says `0.0.9`: each its sentence, exit 1, a `hdiutil detach` after any attach); `imageNotarizedWritesNoCDHashFileWhenTheyDiffer` (`image-other-cdhash`: no `cdhash.txt`, no `.sha256`); `imageNotarizedNeverRunsTheApp` is covered by `noReleaseScriptRunsTheBuiltApp`.
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `shellcheck scripts/release-checks.sh` · Expected: no findings. Then `swift test --filter "ReleaseChecksTests|ReleaseScriptRulesTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh Tests/MacMoshHostTests && git commit -m "Release: release-checks.sh image-notarized (#246)"`

### Task 11: The approval reads the app's staple line whole (design 4.3; Ruling 15)

**Files:** Modify `scripts/release-approve.sh` (line 462 only). Test: `Tests/MacMoshHostTests/ReleaseApproveTests.swift`.

**The change, exactly** (design 4.3): line 462 becomes `grep -qx 'notarize\.sh: stapled and validated dist/app/MacMosh\.app' "$work/notarize-log.txt" || refuse "Notarize shows no validated staple."`. Nothing else in the script changes in this task. The whole-line match ties the approval to the workflow's `--app dist/app/MacMosh.app`, which `notarizeRunsInTheDesignsOrder` pins; the Accepted line (line 460) is already matched whole with `-x` on the same log path.

**Refusals that exist today on the stages this touches, and the tests that keep proving them** (all in `ReleaseApproveTests.swift`; none changes): every `Mismatch` named `publish: …` (not accepted; not stapled; no submission ID; no Gatekeeper; the copy failed; another commit; no SHA-256; the log shows no staple; the log shows no Accepted answer; the log shows no Gatekeeper acceptance; the log shows no passed copy; the log shows another checksum; the log shows no verification; latest cannot be read; another checksum; a draft; a release; a higher one), every `notarize: …` and `sign: …` mismatch, the numbered checks 1 to 14, `refusesAHandStartedRunOnMain`, `refusesAReplyThatLacksAField`, `refusesAReleaseListOrLatestThatLacksAField`, `makesOnlyGetRequests`, `refusesAWrongShape`; and `readsTheEvidenceFromTheLogWhenNoArtifactIsListed` proves today's log (fixture `logs/5004.txt`, line `notarize.sh: stapled and validated dist/app/MacMosh.app`) is still accepted.

- [ ] **Step 1: Write the failing tests.** Two `Mismatch` entries after "publish: the log shows no staple" (design 4.3):
  - `publish: the log shows only the disk image's staple`: `noArtifacts(h)`; in `logs/5004.txt` the app's line replaced by `notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg` · sentence `Notarize shows no validated staple.`
  - `publish: the app's staple line with more after it` (Review Focus 4): `noArtifacts(h)`; the app's line becomes `notarize.sh: stapled and validated dist/app/MacMosh.app.extra` · same sentence.
  - And `noRefusalTestIsDropped`: a `Set` literal of every `Mismatch` name in the file on `main` at the start of this task (copy them from `git show origin/main:Tests/MacMoshHostTests/ReleaseApproveTests.swift`), each of which must be in `mismatches.map(\.name)`.
- [ ] **Step 2: Run** `swift test --filter ReleaseApproveTests` · Expected: FAIL on both new mismatches (today's prefix match accepts them).
- [ ] **Step 3: Implement** the one line.
- [ ] **Step 4: Run** `shellcheck scripts/release-approve.sh` · Expected: no findings. Then `swift test --filter "ReleaseApproveTests|ReleaseRunbookTests|ReleaseScriptRulesTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/release-approve.sh Tests/MacMoshHostTests/ReleaseApproveTests.swift && git commit -m "Release approval: the app's staple line is matched whole (#246)"`
- [ ] **Step 6 (the coordinator):** push, open the pull request, wait on both checks; **Gate G6**. After it merges, at the next Publish approval of any release, note which path the script read (`read evidence-notarize from the artifact` or `… from the job log`).

---

## Stage 5: the release publishes the image (branch `release/246-publish-disk-image`, guarded)

Contains Tasks 12 to 17, one pull request, because the approval checks and the evidence they read arrive together. Before it starts: stages 1 to 4 on `main`, and Gate G5. Before it merges: both checks pass, Gate G7. No tag made before it is run after it.

### Task 12: Build makes and checks an ad hoc image (design 4.4, "Release inputs, Build")

**Files:** Modify `.github/workflows/macos-release.yml`, `Tests/MacMoshHostTests/Support/WorkflowFile.swift` (Ruling 14). Test: `ReleaseWorkflowTests.swift`.

**Interfaces.** Produces `Step.timeoutMinutes: String?` and the static helper `ReleaseWorkflows.hdiutilSteps: [String]`, the design's list of steps that run `hdiutil`, filled by Tasks 12, 13 and 15: `build/Make and check an ad hoc disk image`, `sign/Make the disk image`, `sign/Check the disk image`, `notarize/Check the disk image again`, `notarize/Check the stapled disk image`, `check-download/Open the disk image`, `check-download/Close the disk image`.

The step, after `Check the built app`, named `Make and check an ad hoc disk image`, `timeout-minutes: 10`, no `env:`:
```
set -euo pipefail
version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")
scripts/make-disk-image.sh --app "dist/release/$version/MacMosh.app" --version "$version" --out dist/image-check
scripts/release-checks.sh image-built --image "dist/image-check/MacMosh-$version.dmg" --app "dist/release/$version/MacMosh.app" --version "$version" --out dist/image-check/checks
```
Neither file is uploaded; the hand-off stays exactly the unsigned zip and its context.

- [ ] **Step 1: Change the tests first.** `theBuildStepsComeInOrder`: the list gains `Make and check an ad hoc disk image` after `Check the built app`; the zip step is `build.steps[7]`, the uploads `[8]` and `[9]`; the new step's run contains both script lines above. New `everyHdiutilStepHasATenMinuteLimit`: each entry of `hdiutilSteps` that exists in its workflow has `timeoutMinutes == "10"`, and no other step of either release workflow runs a line containing `hdiutil` (by text). `theReaderReadsTheSubset` gains a `timeout-minutes: 3` on the sample's `Say it` step, read back as `"3"`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseScriptRulesTests"` · Expected: PASS (the `upload-artifact` checks still find the two artifacts, `noSecretOutsideAStepsEnv` allows nothing in the producer).
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release.yml Tests/MacMoshHostTests && git commit -m "Release inputs: Build makes and checks an ad hoc disk image (#246)"`

### Task 13: Sign and Notarize make, sign, notarize and check the image; the notes and the evidence (design 4.4, 4.5, section 1)

**Files:** Modify `.github/workflows/macos-release-protected.yml` (jobs `sign` and `notarize`). Test: `ReleaseWorkflowTests.swift`.

**Interfaces.** Consumes Tasks 2, 3, 7 to 10. Produces, for Tasks 14 and 16: the uploaded `developer-id-app` (`dist/signed` now with the image), `dist/final` with the image and its `.sha256`, and `evidence-notarize.json` with the keys below.

**Sign, the 23 steps** (design 4.4, verbatim names): `uses:actions/checkout`, `uses:actions/download-artifact` (`protected-handoff`), `Check the handoff`, `Import the signing certificate`, `Sign the helper, then the app`, **`Make the disk image`** (`env: RELEASE_VERSION`, `timeout-minutes: 10`, run `scripts/make-disk-image.sh --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/signed`), **`Sign the disk image`** (`env: RELEASE_VERSION`, run `scripts/sign-disk-image.sh --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --identity "$(cat "$RUNNER_TEMP/macmosh-identity.sha1")" --keychain "$RUNNER_TEMP/macmosh-signing/signing.keychain-db"`), `Remove the signing keychain` (`if: always()`), today's ten `Check …` steps unchanged, **`Check the disk image`** (`env: RELEASE_VERSION, APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}`, `timeout-minutes: 10`, run `scripts/release-checks.sh image-signed --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --identity-sha1-file "$RUNNER_TEMP/macmosh-identity.sha1" --team`), `Zip the signed app`, `Write the evidence` (unchanged), `uses:actions/upload-artifact` (`developer-id-app`, `dist/signed`), `uses:actions/upload-artifact` (`evidence-sign`).

**Notarize, the 15 steps:** `uses:actions/checkout`, `uses:actions/download-artifact` (`developer-id-app`), `Unpack the signed app`, `Check the signed app again`, **`Check the disk image again`** (`env: RELEASE_VERSION, APPLE_TEAM_ID`, `timeout-minutes: 10`, run `scripts/release-checks.sh image-signed --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --team`), `Zip the app for Apple`, `Notarize and staple`, `Check Gatekeeper`, `Make and check the download zip`, **`Notarize and staple the disk image`** (`env:` the three notary values exactly as `Notarize and staple` has them, plus `RELEASE_VERSION`; run `scripts/notarize.sh --disk-image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --out dist/notary-disk-image`), **`Check the stapled disk image`** (`env: RELEASE_VERSION`, `timeout-minutes: 10`, run `scripts/release-checks.sh image-notarized --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/image-checks` then `cp "dist/signed/MacMosh-$RELEASE_VERSION.dmg" "dist/image-checks/MacMosh-$RELEASE_VERSION.dmg.sha256" dist/final/`), `Write the notes and the cask`, `Write the evidence`, `uses:actions/upload-artifact` (`final-notarized-release`), `uses:actions/upload-artifact` (`evidence-notarize`).

**The notes' second paragraph** (line 318; section 1), with `image="MacMosh-$RELEASE_VERSION.dmg"`: `"Download $image, open it and drag MacMosh to Applications. To check the download first, put $image.sha256 beside it and run: shasum -a 256 -c $image.sha256"`. The first line and the cask do not change.

**`Write the evidence`**, after today's keys, in this order (the old last line gains its comma): `"disk_image_submission_id"` and `"disk_image_status"` read from `dist/notary-disk-image/notary-receipt.json` with today's two `sed` lines; `"disk_image_stapled": true`; `"disk_image_gatekeeper": "accepted"`; `"disk_image_check": "passed"`; `"disk_image_sha256"`, the first field of `dist/final/MacMosh-$RELEASE_VERSION.dmg.sha256`; `"app_cdhash"` and `"disk_image_app_cdhash"`, from the `app ` and `disk-image-app ` lines of `dist/image-checks/cdhash.txt` (the last line, no comma). `"schema": 1` stays.

**Existing guards this task must keep passing, unchanged:** `noSecretOutsideAStepsEnv`, `noExpressionInsideARun`, `everyRunIsBashThatParses`, `noRunTracesOrUsesALinuxOnlyTool`, `noBuiltProgramRunsBeforeTheDownloadCheck`, `everyActionIsPinnedToAFullCommit`, `everyCheckoutKeepsNoCredentials`, `exactlyThreeJobsNameTheEnvironment`, `theDefaultsReadOnly`, `signedArtifactsLastOneDay`, `authorizeKeepsItsRecord`, and the notes step's refusal `notarize: FAILED: … holds no SHA-256, so no cask was written.`

- [ ] **Step 1: Change the tests first.**
  - `designValues`: `APPLE_TEAM_ID` at `sign/Import the signing certificate`, `sign/Check team`, `sign/Check the disk image`, `notarize/Check the signed app again`, `notarize/Check the disk image again`; `APPLE_NOTARY_PRIVATE_KEY_BASE64`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` at `notarize/Notarize and staple` and `notarize/Notarize and staple the disk image`; the rest as today.
  - `signsInTheDesignsOrder`: the 23 labels; `guard sign.steps.count == 23`; the three new runs exactly as above, each with `RELEASE_VERSION`; `Remove the signing keychain` is `steps[7]` with `always()`; the ten checks start at `steps[8]`; the uploads at `[21]` and `[22]`.
  - `notarizeRunsInTheDesignsOrder`: the 15 labels; the three new runs; the upload indexes `[13]`, `[14]`; the list of folders never uploaded (line 650) gains `dist/notary-disk-image` and `dist/image-checks`.
  - `theNotesAndTheCaskAreWritten`: the notes' second paragraph is `Download MacMosh-0.1.0.dmg, open it and drag MacMosh to Applications. To check the download first, put MacMosh-0.1.0.dmg.sha256 beside it and run: shasum -a 256 -c MacMosh-0.1.0.dmg.sha256`; the cask unchanged.
  - New `theNotarizeEvidenceNamesTheDiskImage`: runs the `Write the evidence` step in a `ReleaseHarness` with made-up `dist/notary/notary-receipt.json`, `dist/notary-disk-image/notary-receipt.json` (another UUID), `dist/final/MacMosh-0.1.0.zip.sha256`, `…dmg.sha256` and `dist/image-checks/cdhash.txt`; the file it writes is exactly today's keys followed by the eight new ones in the order above.
  - `everyHdiutilStepHasATenMinuteLimit` now finds Sign's and Notarize's four steps.
  - `everyLogLineTheApprovalReadsIsPrinted`'s `runs` gains `("notarize", "Notarize and staple the disk image", "scripts/notarize.sh --disk-image ")` and `("notarize", "Check the stapled disk image", "scripts/release-checks.sh image-notarized ")`.
  - `theRulesCatchEachChangeTheReviewFound` gains (Review Focus 1, 2): `continue-on-error: true` added under `Notarize and staple the disk image`, caught by `conditionProblems`; `if: always()` added to `Make the disk image`, caught by `conditionProblems`; `APPLE_TEAM_ID` added to `Make the disk image`'s `env:`, caught by `valueProblems`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseRunbookTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Notarized release: Sign and Notarize make, sign, notarize and check the disk image (#246)"`

### Task 14: Verify publication and Publish carry four assets (design 4.4; Ruling 12)

**Files:** Modify `.github/workflows/macos-release-protected.yml` (jobs `verify-publication`, `publish`), `Support/ReleaseStandIns.swift` (if `gh release download` and `upload` need to handle four `-p` names or files; a fault `image-download-differs` that alters a `.dmg` as `download-differs` alters a zip). Test: `ReleaseWorkflowTests.swift`, `ReleasePublishStepTests.swift`.

**Verify publication** (`Check the files for publication`): `dist/final` exactly the seven files `MacMosh-X.Y.Z.zip`, `.zip.sha256`, `MacMosh-X.Y.Z.dmg`, `.dmg.sha256`, `RELEASE_NOTES.md`, `macmosh.rb`, `release-context.json`; each `.sha256` names its own file with one SHA-256 on one line and the file matches it (the zip's sentences as today; for the image `$image.sha256 does not name $image with one SHA-256.` and `$image is not the file its checksum names.`); the context and notes checks as today; `dist/verified-publish-handoff` gets the four assets, the notes and the context, and `[ "$(ls -A … | grep -c '')" = 6 ] || fail "the publish hand-off does not hold exactly six files."`; last line `echo "verify-publication: four assets, zip SHA-256 $sha, disk image SHA-256 $image_sha"`.

**Publish** (`Publish through a draft this run owns`): `image_name="MacMosh-$RELEASE_VERSION.dmg"`; the hand-off exactly the six regular files, else `the hand-off is not exactly the zip, the disk image, their checksums, the notes and the context.`; the zip's checksum check as today and the image's (`the disk image is not the one its checksum names.`); `expected_assets` the four `name=size` pairs; `same_files` downloads and `cmp`s all four; one `gh release upload "$RELEASE_TAG" "$handoff/$zip_name" "$handoff/$zip_name.sha256" "$handoff/$image_name" "$handoff/$image_name.sha256" --repo "$GH_REPO"`; the markers keep the zip's SHA-256. Everything else in the step unchanged.

**Refusals that exist today in these two jobs, and their tests:** verify-publication's list, context and checksum refusals (`everyLogLineTheApprovalReadsIsPrinted`'s bad cases); Publish's `refusesWithoutChange` cases `draftOtherBody`, `publicOtherMarker`, `publicOtherFiles`, `publicOtherBytes`, `latestHigher`, `latestFails`, `lightweight`, `otherTagObject`, `fifthFile`, `zipDiffers`, `contextOther`; `deletesOnlyItsOwnDraftBeforeTheBoundary`; `keepsTheDraftWhenTheTagMovedBeforeCleanup`; `keepsADraftThatIsNoLongerProvablyItsOwn`; `keepsTheReleaseAfterTheBoundary`; `thePublishStepStandsAlone`; `thePublishStepUsesOnlyToolsBothShellsHave`. Each stays, with the hand-off sentence of Ruling 12 where it names the hand-off.

- [ ] **Step 1: Change the tests first.**
  - `everyLogLineTheApprovalReadsIsPrinted`: `dist/final` also holds a made-up `MacMosh-0.1.0.dmg` and its `.sha256`; stdout ends `verify-publication: four assets, zip SHA-256 \(hex), disk image SHA-256 \(imageHex)\n`; the hand-off is exactly the six; bad cases: an eighth file (Review Focus 5), the changed context, the zip not its checksum, and the image not its checksum (`verify-publication: FAILED: MacMosh-0.1.0.dmg is not the file its checksum names.`).
  - `theUpdaterFindsWhatAReleasePublishes`: the publish text holds `image_name="MacMosh-$RELEASE_VERSION.dmg"` and the four-file upload line above.
  - `ReleasePublishStepTests`: `PublishReplies.make()` writes the image and its checksum into the hand-off; `assets()` lists four; `writePublished` copies four. `fifthFile` becomes `seventhFile` (a seventh file, `MacMosh-0.1.0 copy.dmg`; Review Focus 5), sentence Ruling 12's. New cases: `imageDiffers` (the image's checksum file names another SHA-256 · `the disk image is not the one its checksum names.`); `publicOnlyTheZip` (a published release of this run listing only the zip's two assets · `exists`). New `@Test(arguments: ["draftLacksTheImage", "draftHasAFifthAsset"]) func deletesItsDraftWhenTheAssetsAreNotTheFour` (Review Focus 3): `GET_releases_42.json` lists three, or five, assets after the upload; exit 1; `publish: FAILED: the draft's files are not the hand-off's.`; `DELETE releases/42` once; no `PATCH`. `deletesOnlyItsOwnDraftBeforeTheBoundary` gains `image-download-differs`. `publishesThroughADraft` checks the upload call names the four files.
- [ ] **Step 2: Run** `swift test --filter "ReleaseWorkflowTests|ReleasePublishStepTests"` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests && git commit -m "Notarized release: verify-publication and Publish carry the disk image (#246)"`

### Task 15: Check the download checks the public image (design 4.4; Ruling 13)

**Files:** Modify `.github/workflows/macos-release-protected.yml` (job `check-download`). Test: `ReleaseWorkflowTests.swift`.

**The thirteen steps**, after `Run macmosh --version` and before `Write the table`, each with its `id`, inline (the job has no checkout), the zip's steps and rows first and unchanged:

| # | Step name | `id` | Run, in short | Table row | Variable |
|---|---|---|---|---|---|
| 1 | `Download the disk image as a user would` | `image-download` | the zip's `curl` options, for `MacMosh-$RELEASE_VERSION.dmg` and `.dmg.sha256` into `dist/download/` | `Disk image download` | `IMAGE_DOWNLOAD` |
| 2 | `Check the disk image's checksum` | `image-checksum` | `cd dist/download` then `shasum -a 256 -c "MacMosh-$RELEASE_VERSION.dmg.sha256"` | `Disk image checksum` | `IMAGE_CHECKSUM` |
| 3 | `Mark the disk image as downloaded` | `image-mark` | the zip step's `xattr -w` line on the image, `QUARANTINE_FLAGS: "0081"` with the same placeholder comment | `Disk image marked as downloaded` | `IMAGE_MARK` |
| 4 | `Check the disk image's signature` | `image-signature` | `codesign --verify --strict --verbose=2` on the image | `Disk image signature` | `IMAGE_SIGNATURE` |
| 5 | `Check the disk image's ticket` | `image-ticket` | `xcrun stapler validate` on the image | `Disk image ticket` | `IMAGE_TICKET` |
| 6 | `Check Gatekeeper on the disk image` | `image-gatekeeper` | `spctl -a -t open -vvv --context context:primary-signature` into `dist/download/gatekeeper-disk-image.txt`, only its `source=` line printed, the status kept, as the zip's step | `Gatekeeper on the disk image` | `IMAGE_GATEKEEPER` |
| 7 | `Open the disk image` (`timeout-minutes: 10`) | `image-open` | `mkdir -p dist/download/volume`; `hdiutil attach -readonly -nobrowse -noautoopen -mountpoint dist/download/volume` the image; `: > dist/download/volume.attached` | `Disk image opened` | `IMAGE_OPEN` |
| 8 | `Copy the app out` | `image-copy` | `ditto dist/download/volume/MacMosh.app dist/download/from-image/MacMosh.app` [S12] | `App copied out` | `IMAGE_COPY` |
| 9 | `Record whether the quarantine flag came along from the disk image` | `image-quarantine` | as the zip's record, into `dist/download/quarantine-disk-image.txt`, `exit 0` | `Quarantine flag on the app from the disk image` (a value, never PASS or FAIL) | — |
| 10 | `Check the copied app` | `image-app` | `codesign --verify --deep --strict --verbose=2` and `spctl --assess --type execute -vv` (only `source=` printed) on `dist/download/from-image/MacMosh.app`; no `stapler` | `Copied app's signature and Gatekeeper` | `IMAGE_APP` |
| 11 | `Check that the disk image's app is the zip's app` | `image-same-app` | the `CandidateCDHashFull sha256=` lines of `codesign --display -vvv` for the copy and for `dist/download/unpacked/MacMosh.app` are present and equal, else `check-download: FAILED: the disk image's app is not the zip's app.` | `Same app as the zip` | `IMAGE_SAME_APP` |
| 12 | `Run macmosh --version from the disk image's copy` | `image-version` | as `Run macmosh --version`, on `dist/download/from-image/MacMosh.app/Contents/Helpers/macmosh` | `macmosh --version from the disk image` | `IMAGE_VERSION` |
| 13 | `Close the disk image` (`if: always()`, `timeout-minutes: 10`) | `image-close` | Ruling 13: `hdiutil detach dist/download/volume` when `volume.attached` exists | `Disk image closed` | `IMAGE_CLOSE` |

`Write the table` gains the twelve variables `${{ steps.<id>.outcome }}` and, after today's rows (the `spctl --status` row stays last of today's), the thirteen rows in this order, the quarantine row read from its file like today's.

- [ ] **Step 1: Change the tests first.** `stepConditions` gains `"check-download/Close the disk image": "always()"`; `onlyThreeStepsHaveAConditionAndNoneContinuesOnError` is renamed `onlyFourStepsHaveAConditionAndNoneContinuesOnError` and its comment says four. `checkDownloadProblems`: the labels list ends with the thirteen names then `Write the table`; the table step is found by name, not index; its `env` keys are exactly today's, `KIND`, and the twelve `IMAGE_*`; each new run holds the command named above (the curl options line, `shasum -a 256 -c "MacMosh-$RELEASE_VERSION.dmg.sha256"`, `--context context:primary-signature`, `-readonly -nobrowse -noautoopen -mountpoint dist/download/volume`, `CandidateCDHashFull sha256=`); the quarantine record's run ends `exit 0\n`. `noBuiltProgramRunsBeforeTheDownloadCheck` also finds `dist/download/from-image/MacMosh.app/Contents/Helpers/macmosh --version` inside `check-download`. `everyHdiutilStepHasATenMinuteLimit` now finds all seven. `theRulesCatchEachChangeTheReviewFound` gains: `Close the disk image` without its `if: always()` is caught by `conditionProblems`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests|ReleaseRunbookTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Notarized release: Check the download checks the public disk image (#246)"`

### Task 16: The approval reads the image's evidence (design 4.3, 4.5)

**Files:** Modify `scripts/release-approve.sh` (the Notarize list at lines 432 to 433, the Publish block at lines 442 to 481, the header comment at lines 20 to 23), `Tests/MacMoshHostTests/Fixtures/release-approve/logs/5004.txt`, `logs/5005.txt`, `GET_actions_runs_1001_jobs.json`, `artifacts/1001/evidence-notarize/evidence-notarize.json`, `artifacts/1001/verified-publish-handoff/` (gains `MacMosh-0.1.0.dmg.sha256`), `Tests/MacMoshHostTests/ReleaseRepliesTests.swift` (`ApprovalCommits` gains `imageSHA256 = String(repeating: "d3", count: 32)` and `appCDHash = String(repeating: "c4", count: 32)`; `fill` gains `{{IMAGE_SHA256}}` and `{{APP_CDHASH}}`). Test: `ReleaseApproveTests.swift`.

**The script, exactly:**
- Notarize stage: the step list gains `"Make the disk image" "Sign the disk image" "Check the disk image"`; missing → `Sign's step "<name>" is missing.`, not success → `Sign's step "<name>" ended <conclusion>.` (today's sentences).
- Publish, artifact path, after today's checks and before `is_hex "$final_sha" 64`: `disk_image_status` is `Accepted` and `disk_image_submission_id` matches `$uuid` whole, else `Notarize shows no Accepted answer for the disk image with a submission ID.`; `disk_image_stapled` is `true`, else `Notarize shows no validated staple of the disk image.`; `disk_image_gatekeeper` is `accepted`, else `Notarize shows no Gatekeeper acceptance of the disk image.`; `disk_image_check` is `passed`, else `Notarize shows no passed check of the mounted disk image.`; `image_sha` from `disk_image_sha256`; `app_cdhash` and `disk_image_app_cdhash` each 64 hex and equal, else `Notarize shows a disk image whose app is not the notarized app.`
- Publish, log path, after today's three app lines (line 462 as Task 11 left it): `grep -Eqx "notarize\.sh: disk image: Apple accepted submission $uuid"` else the Accepted sentence above; `grep -qx "notarize\.sh: disk image: stapled and validated dist/signed/MacMosh-$escaped_version\.dmg"` else `Notarize shows no validated staple of the disk image.`; `grep -q '^release-checks\.sh: image-notarized: Gatekeeper accepted the disk image '` else `Notarize shows no Gatekeeper acceptance of the disk image.`; `image_sha` from the last match of `^release-checks\.sh: image-notarized: the mounted copy passed; MacMosh-$escaped_version\.dmg SHA-256 ([0-9a-f]{64})$`, empty → `Notarize shows no passed check of the mounted disk image.`
- Both paths: `is_hex "$image_sha" 64 || refuse "Notarize shows no SHA-256 of the disk image."`
- verify-publication, artifact path: `image_verified` from `MacMosh-$version.dmg.sha256` in the hand-off by `^([0-9a-f]{64})  MacMosh-$escaped_version\.dmg$`. Log path: line 478's pattern is replaced by `^verify-publication: four assets, zip SHA-256 ([0-9a-f]{64}), disk image SHA-256 ([0-9a-f]{64})$`, `verified` its first value and `image_verified` its second. Then `[ "$verified" = "$final_sha" ] || refuse "verify-publication's checksum is not Notarize's."` (today's) and `[ "$image_verified" = "$image_sha" ] || refuse "verify-publication's disk image checksum is not Notarize's."`
- The header comment (lines 20 to 23) says: notarize, Sign's named check steps, the keychain's removal and the steps that made, signed and checked the disk image succeeded; publish, Notarize's evidence for the app and the disk image (Accepted, stapled, Gatekeeper, the copies, the disk image's app is the notarized app) and verify-publication's two checksums agree.

**The fixtures:** `logs/5004.txt` gains, after the app's lines, `notarize.sh: disk image: Apple accepted submission 2efe2717-0000-4000-8000-000000000037`, `notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg`, `release-checks.sh: image-notarized: Gatekeeper accepted the disk image (source=Notarized Developer ID)`, `release-checks.sh: image-notarized: the mounted copy passed; MacMosh-0.1.0.dmg SHA-256 {{IMAGE_SHA256}}` (each with the fixture's time prefix); `logs/5005.txt` is `… verify-publication: four assets, zip SHA-256 {{FINAL_SHA256}}, disk image SHA-256 {{IMAGE_SHA256}}`; the jobs reply gains Sign's three and Notarize's three new steps, in the workflow's order, `success`; `evidence-notarize.json` gains the eight keys (`disk_image_submission_id` `2efe2717-0000-4000-8000-000000000037`, `disk_image_sha256` `{{IMAGE_SHA256}}`, both cdhashes `{{APP_CDHASH}}`); the hand-off gains `{{IMAGE_SHA256}}  MacMosh-0.1.0.dmg`.

**Refusals that exist today and still refuse after this task:** all of Task 11's list, with their sentences; "publish: the log shows no verification" changes its text from `two assets, SHA-256` to `four assets, zip SHA-256` (design: line 388's name, line 389's text) and still gives `verify-publication's checksum is not Notarize's.`; "publish: the log shows another checksum" replaces the zip's value in the new line and still gives that sentence; `noRefusalTestIsDropped` holds.

- [ ] **Step 1: Write the failing tests**, as `Mismatch` entries (artifact path unless they call `noArtifacts`):
  - Notarize stage (Review Focus 1): `notarize: Sign's step Make the disk image is missing` (`dropStep`) · `Sign's step "Make the disk image" is missing.`; `notarize: Sign failed at the disk image` (`setJob(h, "Sign", conclusion: "failure", step: "Make the disk image", stepConclusion: "failure")`) · `Sign ended failure.`; `notarize: the disk image was not signed` (`step: "Sign the disk image", stepConclusion: "failure"`, job success) · `Sign's step "Sign the disk image" ended failure.`; `notarize: the disk image check failed` (`Check the disk image` failure) · `Sign step "Check the disk image" ended failure.` (check 14 reads it first).
  - Publish, artifact: `publish: the disk image not accepted`; `publish: no submission ID for the disk image`; `publish: the disk image not stapled`; `publish: no Gatekeeper for the disk image`; `publish: the mounted copy failed`; `publish: no SHA-256 of the disk image`; `publish: the disk image's app is another` (`disk_image_app_cdhash` another 64 hex); `publish: the disk image's app has no cdhash` (`app_cdhash` `none`); `publish: another disk image checksum` (the hand-off's `.dmg.sha256` names `other64`); `publish: Notarize failed at the disk image` (`setJob(h, "Notarize", conclusion: "failure", step: "Notarize and staple the disk image", stepConclusion: "failure")` · `Notarize ended failure.`; Review Focus 2). Each with its sentence above.
  - Publish, log path (design 4.3, 4.5): `publish: the log shows only the app's staple` · `Notarize shows no validated staple of the disk image.`; `publish: the log shows only the app's Accepted answer` · `Notarize shows no Accepted answer for the disk image with a submission ID.`; `publish: the log shows no Gatekeeper acceptance of the disk image` · its sentence; `publish: the log shows no passed check of the mounted disk image` · its sentence; `publish: the log shows no disk image checksum` (verify-publication's line without `, disk image SHA-256 …`) · `verify-publication's disk image checksum is not Notarize's.`; `publish: the log shows another disk image checksum` · same sentence.
  - Review Focus 4, log path: `publish: the disk image's staple line with more after it` (`…MacMosh-0.1.0.dmg.part`) · `Notarize shows no validated staple of the disk image.`; `publish: the disk image's Accepted line with more after it` (the UUID followed by ` x`) · the Accepted sentence; `publish: verify-publication's line with more after it` (a trailing ` x`) · `verify-publication's checksum is not Notarize's.`
  - `printsTheCommentForEachStage` and `readsTheEvidenceFromTheLogWhenNoArtifactIsListed` pass on the new fixtures unchanged in form.
- [ ] **Step 2: Run** `swift test --filter "ReleaseApproveTests|ReleaseRepliesTests"` · Expected: FAIL.
- [ ] **Step 3: Implement** the script, then the fixtures.
- [ ] **Step 4: Run** `shellcheck scripts/release-approve.sh` · Expected: no findings. Then `swift test --filter "ReleaseApproveTests|ReleaseRepliesTests|ReleaseRunbookTests|ReleaseScriptRulesTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add scripts/release-approve.sh Tests/MacMoshHostTests && git commit -m "Release approval: the disk image's evidence at Notarize and Publish (#246)"`

### Task 17: The owner's guide and the earlier design's table (design 5.2; Q10)

**Files:** Modify `docs/releasing.md`, `docs/superpowers/specs/2026-11-27-release-from-github-design.md`. Test: `Tests/MacMoshHostTests/ReleaseRunbookTests.swift`.

**`docs/releasing.md`, every change, exactly; nothing else on the page changes** (each place found by its text):
1. Line 16. "`codesign` signs the app. `notarytool` sends it to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app first opens." becomes "A **disk image** (`.dmg`) is a file that opens as a disk; `hdiutil` makes it. `codesign` signs the app and the disk image. `notarytool` sends each to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app and to the disk image. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app or disk image first opens."
2. Line 19. "`scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy." becomes "`scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy; and the disk image when it is made, signed and notarized."
3. After line 21, two new list items at the same indent: "`scripts/make-disk-image.sh` makes the disk image from the signed app and the window's layout in `scripts/disk-image/`." and "`scripts/sign-disk-image.sh` signs the disk image."
4. Line 22. "`scripts/notarize.sh` sends the app to Apple, checks Apple's answer and staples the ticket." becomes "`scripts/notarize.sh` sends the app, and then the disk image, to Apple, checks Apple's answer and staples the ticket."
5. Line 32, second sentence. "A last job downloads the public zip as a user would and checks it." becomes "A last job downloads the public zip and disk image as a user would and checks them."
6. Line 167. "for Notarize: Sign's steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and so did the step that removed the keychain;" becomes "for Notarize: Sign's steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and so did the step that removed the keychain and the steps that made, signed and checked the disk image;"
7. Line 168. "for Publish: Notarize shows Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the unpacked copy and a SHA-256; `verify-publication` shows the same SHA-256; no other release or draft exists for the tag; no higher version is published." becomes "for Publish: Notarize shows, for the app and for the disk image, Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the copy and a SHA-256, and that the app in the disk image is the notarized app; `verify-publication` shows the same two SHA-256 values; no other release or draft exists for the tag; no higher version is published."
8. Line 206, its first two sentences. "It reads the public release (published, latest, two files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`." becomes "It reads the public release (published, latest, four files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`. It downloads the disk image, checks its checksum, attaches it read-only and hidden with `diskutil image attach --readOnly --nobrowse`, checks its signature, ticket and Gatekeeper's answer, checks that its app is the zip's app, runs that app's `macmosh --version`, and ejects it with `diskutil eject`." The rest of the paragraph, from "For the first release", is unchanged.
9. Line 219. "published, marked latest, the two files, and this run's marker" becomes "published, marked latest, the four files, and this run's marker".
10. Section 9, two new lines after the `release-checks.sh: FAILED: …` anywhere-else line: "`make-disk-image.sh: FAILED: …`: the disk image could not be made from the signed app. The agent reads the run and fixes it by a pull request." and "`sign-disk-image.sh: FAILED: …`: `codesign` could not sign the disk image. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request." The `notarize.sh: FAILED: …` line becomes: "`notarize.sh: FAILED: …` or `notarize.sh: disk image: FAILED: …`: Apple refused, or did not answer in 30 minutes, or the ticket would not staple. What notarytool said is printed above it, with the key's ID and issuer replaced by their names. A passing fault gets one re-run (section 5)."

**`docs/superpowers/specs/2026-11-27-release-from-github-design.md`, section 5's table:** in the rows for `APPLE_NOTARY_PRIVATE_KEY_BASE64` (line 151) and for `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` (line 154), "`notarize`, notarize step" becomes "`notarize`, the app's and the disk image's notarize steps". The `APPLE_TEAM_ID` row does not change. A line directly under the table: "Amended by `2026-12-06-release-disk-image-design.md`, section 5.2, when approved."

**Existing guards that must keep passing:** `theRunbookIsTheStandingDirection`, `theRunbookMatchesTheScriptsAndTheWorkflows` (every refusal quoted in the table is printable, every job and artifact named exists), `theV1DesignSaysReleasesComeFromATag`.

- [ ] **Step 1: Write the failing test** `theRunbookNamesTheDiskImage`: `docs/releasing.md` contains each of the ten new texts above (items 3 and 10 as their separate lines) and none of the replaced sentences of items 1, 2, 4, 5, 6, 7, 9 and item 8's "(published, latest, two files, the notes)"; the 2026-11-27 design contains "`notarize`, the app's and the disk image's notarize steps" twice, no "`notarize`, notarize step", and the amendment line.
- [ ] **Step 2: Run** `swift test --filter ReleaseRunbookTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "ReleaseRunbookTests|ReleaseWorkflowTests|ReleaseApproveTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add docs/releasing.md docs/superpowers/specs/2026-11-27-release-from-github-design.md Tests/MacMoshHostTests/ReleaseRunbookTests.swift && git commit -m "Docs: the release guide and the release design name the disk image (#246)"`
- [ ] **Step 6 (the coordinator):** push, open the pull request ("Part of #246", guarded), wait on both checks and the Disk image pictures run (the release workflows are among its paths); merge `main` in if #241's Task 19 landed first (the section above). **Gate G7**, then the owner's merge.

---

## Stage 6: the first release with the image (the version pull request)

Contains Task 18. Before it starts: stage 5 on `main`. Before it merges: both checks, the Disk image pictures run on the version line (G2's eyes again: the window on the runners of the day), Gate G12. Then the release runs as `docs/releasing.md` section 4 says, with Gates G8 to G11.

### Task 18: The landing page says "disk image" (section 1; Q4)

**Files:** Modify `marketing/index.html` (line 491; line 492's first sentence). Test: `Tests/MacMoshKitTests/MarketingPageTests.swift`.

**Words, exactly:** `The release is a zip of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.` becomes `The release is a disk image of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.`; `Download the zip, open it and move MacMosh.app to Applications.` becomes `Download the disk image, open it and drag MacMosh to Applications.` Line 492's second sentence is whatever `main` holds (the section on other work).

- [ ] **Step 1: Write the failing test** `theLandingPageOffersTheDiskImage`: the page's readable text contains both new sentences and neither `The release is a zip` nor `Download the zip`.
- [ ] **Step 2: Run** `swift test --filter MarketingPageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter MarketingPageTests` · Expected: PASS.
- [ ] **Step 5: Commit** on the version pull request's branch: `git add marketing/index.html Tests/MacMoshKitTests/MarketingPageTests.swift && git commit -m "Landing page: download the disk image (#246)"`
- [ ] **Step 6 (the coordinator):** Gate G12; the version pull request merges by the release flow; the owner's word to release (G8); approvals with G8's reading; G9 if Notarize stops; after the run, G10; then, with the owner's go-ahead, G11.

## Stage 7: the README (branch `docs/246-readme-disk-image`)

Contains Task 19. Before it starts: the first release with the image is published and G10 passed. Before it merges: both checks and Gate G12.

### Task 19: The README's Install lines (section 1; Q4)

**Files:** Modify `README.md` (lines 65 and 69, found by text). Test: `Tests/MacMoshKitTests/MarketingPageTests.swift`.

**Words, exactly:** ``Download the zip from the [latest release](…), open it and move `MacMosh.app` to Applications. The app is signed and notarized.`` becomes ``Download the disk image from the [latest release](…), open it and drag MacMosh to Applications. The app is signed and notarized.`` (the link's address unchanged); ``To check a download first, put the release's `.sha256` file beside the zip and run `shasum -a 256 -c` on that file.`` becomes ``To check a download first, put the release's `.sha256` file beside it and run `shasum -a 256 -c` on that file.``

- [ ] **Step 1: Write the failing test** `theReadmeOffersTheDiskImage`: the README contains `Download the disk image from the [latest release](`, `open it and drag MacMosh to Applications. The app is signed and notarized.` and `` file beside it and run `shasum -a 256 -c` on that file.``, and no `Download the zip`.
- [ ] **Step 2: Run** `swift test --filter MarketingPageTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter "MarketingPageTests|UpdateRowsTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add README.md Tests/MacMoshKitTests/MarketingPageTests.swift && git commit -m "README: download the disk image (#246)"`

## After the merges: the coordinator's part

1. Sync the local `main` by fast-forward after each merge.
2. Record on #246: G5's numbers, G9's outcome, G10's table and quarantine value, G11's findings, and (risk 2) whether the app opened offline in the owner's step 7 if he tried it.
3. Open the follow-up issue for risk 3 (`diskutil image` before the release runners move past macOS 15).

## Questions for the coordinator

1. **Two new refusals have no row in the guide's refusal table.** `docs/releasing.md` lines 187 to 193 map `Notarize shows no …` and `verify-publication's checksum is not Notarize's.` to "The run failed by itself. It recovers by itself", but the design's `Notarize shows a disk image whose app is not the notarized app.` and `verify-publication's disk image checksum is not Notarize's.` (design section 4.5, spec line 308) match no row, and design 5.2 says nothing else on the page changes. Under the table's last row the agent would "stop and tell you", which is safe, but it is not stated. The plan leaves the table as it is. Should a row cell gain these two (a change to a guarded record the owner has not seen), or is "stop and tell the owner" the intended reading?
2. **May a builder run `swiftc -typecheck scripts/disk-image/draw-background.swift`?** The brief's list does not include it (the #241 plan allowed it for one CI tool). As planned, only the required check (Ruling 2's `check.sh` line) and the layout job compile it, so a typo costs a CI round.
3. **The `Identifier=` line is not in any source read.** Design 4.2's `image-signed` reads `Identifier=` from `codesign --display --verbose=4`; neither the `codesign` manual on this Mac nor TN3126 [S22][P5] shows such a line (TN3126 shows `CandidateCDHashFull` and `CDHash=`). The plan settles it on the runners before any release (Ruling 5, Gate G4); if the line differs, Tasks 8 and 10 change before stage 4 merges. Confirm this is acceptable, or name a source.
4. **Line 492 of the landing page with #241.** If 1.2.0 carries both, the line reads `Download the disk image, open it and drag MacMosh to Applications. Open it, and its window opens.`, a combination of two approved sentences that the owner has not seen together, and #241's `theWordsSayTheAppHasAWindow` must change its pinned line. Who makes that edit, and does the owner see the joined line at Gate G12?
5. **Stages 2 and 3 change guarded scripts, but section 6 does not mark them guarded.** Design 5.1's table marks `scripts/make-disk-image.sh` (spec line 321, "guarded: they run in Sign") and `scripts/release-checks.sh` with its allowlist constant (line 323) as guarded, yet section 6 marks only pull requests 4 and 5 guarded (lines 386, 387): stage 2 brings `make-disk-image.sh` and `image-built`, and stage 3 sets the allowlist. Nothing in a release calls them until stage 5. The plan follows section 6 and merges stages 2 and 3 by the usual rule; Gate G3 makes the reviewer check the allowlist against the listings. Should stages 2 and 3 also wait on the owner, like stages 4 and 5?
6. **Exact lists replaced by larger exact lists.** Several checks keep an exact list but its contents grow: Verify publication's `dist/final` (5 to 7 files) and hand-off (4 to 6), Publish's hand-off (4 to 6) and the draft's assets (2 to 4), its hand-off sentence (Ruling 12), and the approval's log pattern for verify-publication (line 478: `two assets, SHA-256` to `four assets, zip SHA-256 …, disk image SHA-256 …`). Each refuses today's shape afterwards and still checks every file and value it checks today, in the same way; nothing is accepted that lacks something checked today. They are planned (Tasks 14 and 16) because the design requires them. If you read any of them as making an existing check accept something it refuses today, those are the steps to hold.

## Sources added by the plan

Read on 6 December 2026.

- [P1] `man hdiutil` (this Mac, macOS 27.3). `create`: "-ov overwrite an existing file. The default is not to overwrite existing files." `attach`: "-mountpoint path assuming only one volume, mount it at path instead of in /Volumes." `detach`: "dev_name is a partial /dev node path (e.g. "disk1"). As of Mac OS X 10.4, dev_name can also be a mountpoint." `verify`: "compute the checksum of a "read-only" or "compressed" image and verify it against the value stored in the image."
- [P2] `man tiffutil`: the synopsis line "-cathidpicheck infile1 [infile2 ...] [-out outfile]".
- [P3] `man codesign`: "-i, --identifier identifier During signing, explicitly specify the unique identifier string that is embedded in code signatures."
- [P4] `man diskutil`: "eject [force] device Eject a disk."
- [P5] Apple, TN3126, read as its documentation JSON (https://developer.apple.com/tutorials/data/documentation/technotes/tn3126-inside-code-signing-hashes.json): its listings of `% codesign --display -vvv "AppWithTool.app"` show "CandidateCDHashFull sha256=…" and "CDHash=…"; no listing on the page shows a line starting "Identifier=".
- [P6] GitHub, "Events that trigger workflows" (https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows): for `pull_request`, "Note that `GITHUB_SHA` for this event is the last merge commit of the pull request merge branch." The page does not say where a job reads the pull request's base commit.
