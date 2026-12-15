# A styled disk image beside the zip: design

Approved by the owner on 6 December 2026, with the recommended answer to each of the ten questions in section 2. Issue #246.

Revised the same day after a builder's check (round 1): the log lines the approval script reads can no longer be confused, less runs while the signing key is open, every piece of evidence is compared by a named stage, the file system follows `hdiutil`'s documented successor, question 1 is laid out again, and section 6 gives the order in which the work lands. A re-check then corrected the image's allowlist rule, the picture workflow's permissions and test, the layout image's file system, the evidence's sources, and two counts, added risk 14 (APFS and Apple's notary service), and rewrote the questions so each reads on its own.

## 0. First: an extra file does not hide a release from MacMosh 1.1.0

Every installed MacMosh 1.1.0 reads GitHub's latest release and picks out its files by exact name. `ReleaseFeed.read` keeps only the assets whose `name` is exactly `MacMosh-X.Y.Z.zip` and needs exactly one of them at its exact address (`Sources/MacMoshKit/Update/ReleaseFeed.swift`, lines 81 to 85); when it needs the checksum file it picks that by its exact name `MacMosh-X.Y.Z.zip.sha256` the same way (lines 93 to 97). Every other asset is never looked at. So a release that also holds `MacMosh-X.Y.Z.dmg` and `MacMosh-X.Y.Z.dmg.sha256` is offered to a 1.1.0 copy exactly as a release with the zip alone. The updater has not changed since the `v1.1.0` tag (`git log v1.1.0..HEAD -- Sources/MacMoshKit/Update/` is empty), so this is what the copies in the field run.

Two smaller points, neither a stop:

- The check reads at most 1,000,000 bytes of GitHub's answer (`ReleaseFeed.answerLimit`, line 52; applied in `ReleaseChecker.swift`, line 34). Two more assets add two more entries to that answer. Their size was not measured for this design (risk 12).
- No test today puts an unrelated asset beside the zip. The closest, `aNullDigestAsksForTheChecksumFile` (`Tests/MacMoshKitTests/ReleaseFeedTests.swift`, lines 103 to 115), shows a second asset read only by its exact name. The first pull request (section 6) adds one test, and no change to the updater's code.

A person who opens MacMosh straight from the disk image's window runs it from a read-only volume. Its Settings then show the existing line `Move MacMosh to Applications to update from here.` (`UpdateFeasibility.swift`, lines 56 and 57; the words in `Sources/MacMoshKit/Board/UpdateRows.swift`, line 36). Nothing new is needed for that case.

## 1. What a person sees

**The download.** The release page lists four files instead of two: `MacMosh-X.Y.Z.dmg`, `MacMosh-X.Y.Z.dmg.sha256`, `MacMosh-X.Y.Z.zip` and `MacMosh-X.Y.Z.zip.sha256`. The README, the landing page and the release notes point to the disk image. The zip stays for the in-app updater and for Homebrew.

**The window.** A person opens the downloaded file. A disk named `MacMosh` appears and its window opens:

- The title is `MacMosh`, the disk's name. It carries no version: the window's layout file is made on a disk of that name and finds the picture through an Alias record, whose format is not documented [S14], so every release's disk keeps the same name (rule 4.1.4).
- The window's content area is 640 by 400 points. No toolbar and no status bar. Icon view, icons at 128 points, Finder's own labels under them.
- MacMosh's icon, the M of lit tiles, sits on the left: its centre 160 points from the left edge and 200 points from the top. The shortcut to Applications sits on the right at the same height, its centre 480 points from the left. Between them is a short arrow drawn in dots. (Finder's scripting dictionary gives an item's `position` as "the position of the item within its parent window" [S23] and does not say whether that is its centre; the builder sets the numbers so the pictures of section 7.2 show this.)
- The picture behind them is the look's ground, #EFEFF2, with the arrow's dots in the art colour, #9D90D1, and its head in the accent, #6D4FD6 (`docs/superpowers/specs/2026-11-25-look-design.md`, section 5.1). It carries no words and no logo. It is drawn at 640 by 400 pixels and again at 1280 by 800 for Retina screens, the two kept in one TIFF file [S17][S11].
- A disk image's window has one picture. No documentation read for this design says Finder switches it in Dark Mode, or what colour Finder gives the labels over a picture then. The pictures of section 7.2 show the window in both appearances before anything ships (risk 4).

The person drags MacMosh onto Applications, ejects the disk and opens MacMosh from Applications. The first-open dialog is Apple's own: "Gatekeeper then places descriptive information in the initial launch dialog to help the user make an informed choice about whether to launch the app" [S1].

**Every new or changed word a person reads** (the exact text is the owner's, question 4; recommendations below). The changes to `docs/releasing.md`, the owner's own guide, are listed sentence by sentence in section 5.2.

| Where | Today | Proposed |
|---|---|---|
| Disk name and window title | (none) | `MacMosh` |
| Item names in the window | (none) | `MacMosh.app` (under the name Finder gives an app) and `Applications` |
| Release notes, first line (`macos-release-protected.yml`, line 316) | `MacMosh X.Y.Z for Macs with Apple silicon and macOS 15 or later.` | unchanged |
| Release notes, second paragraph (line 318) | `Download MacMosh-X.Y.Z.zip, open it, and move MacMosh.app to Applications. To check the download first, put MacMosh-X.Y.Z.zip.sha256 beside it and run: shasum -a 256 -c MacMosh-X.Y.Z.zip.sha256` | `Download MacMosh-X.Y.Z.dmg, open it and drag MacMosh to Applications. To check the download first, put MacMosh-X.Y.Z.dmg.sha256 beside it and run: shasum -a 256 -c MacMosh-X.Y.Z.dmg.sha256` |
| README, Install (line 65) | ``Download the zip from the [latest release](…), open it and move `MacMosh.app` to Applications. The app is signed and notarized.`` | ``Download the disk image from the [latest release](…), open it and drag MacMosh to Applications. The app is signed and notarized.`` |
| README, Install (line 69) | ``To check a download first, put the release's `.sha256` file beside the zip and run `shasum -a 256 -c` on that file.`` | ``To check a download first, put the release's `.sha256` file beside it and run `shasum -a 256 -c` on that file.`` |
| Landing page, `marketing/index.html` line 491 | `The release is a zip of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.` | `The release is a disk image of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.` |
| Landing page, line 492 | `Download the zip, open it and move MacMosh.app to Applications. No window opens: look for the M in the menu bar.` | `Download the disk image, open it and drag MacMosh to Applications. No window opens: look for the M in the menu bar.` |
| Homebrew cask (written at lines 321 to 336) | its `url` names the zip | unchanged |
| The `check-download` table on the run's summary page | ten rows (`macos-release-protected.yml`, lines 819 to 828) | thirteen more rows, named in section 4.4 |

The notes do not mention the zip: saying what it is for would be a help sentence for a case the person does not need. The app's own words do not change.

## 2. What is decided, and the questions that are yours

**Decided by the owner on 6 December 2026, not reopened here:** a release publishes a styled disk image (a window with a picture, the app and a shortcut to Applications); the zip stays, with exactly the names `MacMosh-X.Y.Z.zip` and `MacMosh-X.Y.Z.zip.sha256`; the updater's code is not changed; nothing is built before this design is approved; a change to the Sign and Notarize stages and the scripts around them is the owner's to approve.

**Answered by the owner on 6 December 2026: every question below, Q1 to Q10, with its recommendation.** The recommendation written under each question is the decision. Where a later section says a point is the owner's to decide and names one of these questions, the recommended answer applies.

**The questions as they were put to the owner.** Each can be read on its own: the question, the options, and one recommendation. The section named after each holds the detail.

> **Q1. How is the disk image's window layout made?** The layout (where the icons sit, the picture behind them) lives in a hidden file whose format Apple does not document, so something has to produce it.
>
> - **A.** A third-party tool makes the whole image at each release, on the machine that holds the signing key.
> - **B1.** Our own script drives Finder in a separate workflow that holds no secret; the file it makes is committed.
> - **B2.** As B1, but the third-party tool dmgbuild makes the file instead of Finder.
> - **C.** A person makes the file once by hand in Finder, and it is committed.
> - **D.** Our own script writes the file's bytes directly.
>
> **Recommendation:** B1, which keeps third-party code away from the signing key; B2 only if Finder cannot be driven on GitHub's machines and you allow dmgbuild there (section 3.1).

> **Q2. What does the picture behind the icons look like?** It is the window's only artwork; a disk image's window has one picture, and no documentation says Finder changes it in Dark Mode.
>
> - **As proposed:** the light grey ground of MacMosh's look, a dotted arrow from the app to Applications, no words, 640 by 400 points plus a sharper copy for Retina screens.
> - **Something else** you describe.
>
> **Recommendation:** as proposed, after you have seen pictures of the real window in light and dark on macOS 15 and 26, before it merges (sections 1 and 7.2).

> **Q3. What are the file's name and format, and does the Homebrew cask change?** The download needs a name, a disk image format and a file system, and the cask today installs from the zip.
>
> - **Name:** `MacMosh-X.Y.Z.dmg`, with a `MacMosh-X.Y.Z.dmg.sha256` checksum file beside it, like the zip's.
> - **Format:** `UDZO`, the zlib-compressed read-only format Apple's engineer names; or `ULFO`, compressed with lzfse.
> - **File system:** APFS, which Apple's replacement for `hdiutil` offers when it makes a blank image; or HFS+, which it does not offer there.
> - **Cask:** keeps the zip; or moves to the disk image.
>
> **Recommendation:** `MacMosh-X.Y.Z.dmg` with its `.sha256`, `UDZO`, APFS, and the cask keeps the zip; no source says whether Apple's notary service treats APFS and HFS+ images alike, so the first real release settles that (rules 4.1.1 to 4.1.3, risk 14).

> **Q4. What words do people read about the download?** The release notes, the README and the landing page now say to download the zip.
>
> - **As proposed:** each says "disk image" and "drag MacMosh to Applications" where it said "zip" and "move", with no sentence about what the zip is for.
> - **Other wording** you give.
>
> **Recommendation:** as proposed, word for word in section 1's table.

> **Q5. Which release is the first with a disk image, and is there a signed test run first?** The hand-started test run was removed on 4 December 2026, so without one the new signing and notary steps first run with the real keys in a real release.
>
> - **No test run:** the first version tagged after the release change merges (pull request 5 of section 6).
> - **Bring the test run back first,** in its own pull request for you to approve.
>
> **Recommendation:** no test run, because a failure stops the release before anything is published, and costs only that version number.

> **Q6. Does the app inside the disk image carry its own stapled ticket from Apple?** A stapled ticket lets the app open offline; Apple issues a ticket for an app inside a notarized image, but nothing says whether an app copied out of the image finds it offline.
>
> - **No:** the image is signed with the app inside, then notarized and stapled as a whole, in the order Apple's engineer gives.
> - **Yes:** the image is made from the already-stapled app, which needs a new stage holding both the signing certificate and the notary key, and a fourth approval.
> - **Yes, unsigned image:** made after notarizing with no certificate, against Apple's engineer's instruction that the image be signed.
>
> **Recommendation:** no, keeping each key in its own stage and three approvals as today; you can test the offline case after the first release (section 3.2, risk 2).

> **Q7. If a disk image step fails, does the zip still ship?** The image and the zip are made in the same release run.
>
> - **Stop both:** one run, one set of approvals, nothing published on any failure.
> - **Ship the zip alone:** the image's steps would have to continue on error, which "would read as a success to release-approve.sh", so the release's tests forbid it today (`ReleaseWorkflowTests.swift`, lines 518 to 522).
>
> **Recommendation:** stop both, because one release is one run with one set of approvals, and the approval script reads every step's result.

> **Q8. May a new workflow with no secrets make the layout and take pictures of the window?** It would run on pull requests that touch the disk image's files, the release workflows or the version number, never on a schedule, with read-only access.
>
> - **Add it:** it makes the layout file (Q1, B1) and shows you the real window on macOS 15 and 26 before anything ships.
> - **Don't add it:** the layout is made by hand (Q1, C) and you see the window only in a real release.
>
> **Recommendation:** add it, as `.github/workflows/disk-image-pictures.yml` (section 7.2).

> **Q9. After a release, may the agent open the disk image on your Mac to check it?** Today it downloads the zip on your Mac and runs the app's version check; the image would add one step.
>
> - **Yes:** it attaches the image read-only and hidden from Finder with `diskutil image attach --readOnly --nobrowse`, checks it, runs the app's version check, and ejects it; it copies nothing into Applications.
> - **No:** you check the image yourself.
>
> **Recommendation:** yes, using `diskutil` because `hdiutil` is deprecated on macOS 27 (section 7.4).

> **Q10. Do you approve the changes to the release guide and to the earlier release design?** `docs/releasing.md` is your guide and the agent's standing direction for approvals, and the 2026-11-27 release design says which step may use which secret; both are records only you change.
>
> - **Approve them with this design:** they land in the release change (pull request 5 of section 6).
> - **Review them separately.**
>
> **Recommendation:** approve them with this design; every changed sentence is listed in section 5.2.

## 3. Approaches

### 3.1 How the window's layout is made (Q1)

How a disk image's window looks (the picture, where each icon sits, the window's size) lives in a hidden `.DS_Store` file at the top of the disk, and the picture in a hidden folder beside it. Apple documents neither. The library most tools use says so plainly: "The format of these files is, sadly, not documented by Apple", "the only supported way to set many of these things is via Finder itself", and "Apple has made changes to the information Finder uses between versions of macOS" [S13]. The picture is named inside that file by an Alias record, and "The format of this structure is not documented" either [S14]. Apple's own guidance leaves the look to others: "There are various third-party tools that configure a disk image for distribution. For example, the tool might arrange the icons nicely, set a background image, and add a symlink to the Applications folder" [S4]. The manual pages for `hdiutil` and `diskutil` say nothing about a window's look [S8][S9]. Finder's scripting dictionary does document what can be set: `icon size` and `background picture` of the icon view options, `toolbar visible` and `statusbar visible` of a window, and an item's `position` [S23].

**What a runner can do.** GitHub's macOS runners have a desktop session that the project's own workflows already drive: the menu pictures workflow turns on Dark Mode through System Events (`.github/workflows/menu-pictures.yml`, line 179) and `scripts/ci/drive-menu-bar.sh` drives the menu bar and takes screenshots. Whether Finder itself can be driven there has not been tried. The difficulty Apple's tools leave is a different one: Finder writes `.DS_Store` on its own schedule. dmgbuild's authors: "since Finder saves its .DS_Store files asynchronously, it is hard to guarantee that the changes will actually be saved when you want them to be" [S15]; the ds_store library: "Finder may not save the changes to the .DS_Store file immediately" [S13]. So a job that drives Finder must check what it produced, and the pictures of section 7.2 do.

**The four ways.**

| | A. A tool makes the whole image in Sign | B. The layout file is made in a secret-less workflow and committed (B1 our Finder script, B2 dmgbuild) | C. The layout file is made once by hand and committed | D. Our own script writes the file |
|---|---|---|---|---|
| What runs in Sign while the key is open | The tool, its language and its packages | Apple's `ditto`, `ln`, `cp`, `hdiutil create`, `codesign` (section 4.4) | As B | As B, plus our writer if it runs at release time |
| Third-party code | Yes, beside the key | B1: none. B2: dmgbuild, in a job with no secret | None | None |
| Remade when Finder or the file system changes | Each release, by the tool's current version | By running the workflow again on a pull request | By a person at a Mac again | By changing our writer |
| Cost to build | Pinning the tool, its language and packages; keeping them current | One workflow job (B1: about 100 lines of script; B2: a pinned Python and three packages) | About fifteen minutes of a person at Finder, each time | A writer for a binary tree format and Alias records: several hundred lines |
| Main risk | Third-party code can call `codesign` with the owner's key (below) | B1: Finder may not be drivable on a runner, or may save late; B2: as A, but no key in reach | Not reproducible; the layout was made on another disk | Undocumented formats, all ours to keep up with |

**The candidates for a tool**, each from its own page, read on 6 December 2026:

- **dmgbuild** (Python). "dmgbuild does not rely on Finder; nor does it rely on deprecated APIs (like the Alias Manager functions). Instead, it uses the ds_store and mac_alias Python modules" [S15]. PyPI's record: version 2.0.0, uploaded 16 November 2026, Python 3.11 or later, requiring `ds_store` and `mac_alias` [S15]. Its default format is ULFO ("Compressed (lzfse); the default"), and it lists `UDZO` among the formats "For disk images you intend to distribute over the Internet"; its file system is "either 'HFS+' (the default) or 'APFS'" [S15]. Its pages do not mention signing or notarizing. Pinned with pip's hash-checking mode, where "Requirements must be pinned (either to a URL, filesystem path or using `==`)" [S19].
- **create-dmg** (shell script, "A shell script to build fancy DMGs"), installed with `brew install create-dmg` or from a release [S16]. It sets the look with AppleScript that drives Finder; `--skip-jenkins` will "skip Finder-prettifying AppleScript, useful in Sandbox and non-GUI environments" [S16]. Its page says nothing about GitHub's runners. It also offers `--codesign` and `--notarize`.
- **appdmg** (Node), installed with `npm install -g appdmg` [S17]. It writes the layout from a JSON file and can sign with a `signing-identity` [S17]. Its page shows no release or date.
- **create-dmg by sindresorhus** (Node) is not a candidate for the release: "It will try to code sign the DMG, but the DMG is still created and fine even if the code signing fails", with the identity "automatic by default" [S18]. Its page offers no option for the picture or the layout.

**Why the key's window matters for A.** In Sign, between `Import the signing certificate` and `Remove the signing keychain` (`macos-release-protected.yml`, lines 161 to 172), the runner's keychain list holds an unlocked keychain whose key `codesign` may use without asking (`scripts/import-signing.sh`, lines 123 to 135: `set-keychain-settings -lut 21600`, `unlock-keychain`, `set-key-partition-list -S apple-tool:,apple:,codesign:`). Any program that runs in that window can sign anything with the owner's Developer ID by calling `codesign`. The image must hold the signed app and must be signed before the key goes, so under A the tool runs in that window or the job is split. A tool that runs before the import or after the removal still runs on the same machine; GitHub says "each GitHub-hosted runner is a new virtual machine" [S20], so only a separate job keeps it on another machine. That is what B does: the tool or the Finder script runs in a job with no secret, and only its output, a file reviewed through pictures, reaches Sign.

**For the move to macOS 27** (risk 3): a committed layout file (B, C) was made on a disk of a given file system; if the file system changed, it would be made again. This design chooses APFS now so that the move to `diskutil image` does not change it (rule 4.1.3). dmgbuild offers APFS too [S15].

**Recommendation: B1.** It keeps third-party code out of the release and out of the secret-less workflow too, and the layout can be remade on any pull request. If B1 cannot drive Finder on a runner, B2 is the fallback, if the owner allows dmgbuild in that one secret-less job; C remains possible with the owner's hands. A and D are not recommended. The choice is the owner's.

### 3.2 Where the image is signed, and whether the app inside is stapled (Q6)

Apple's engineer gives the order for an app in a disk image: "sign the app, then create the installer package, then sign that package, then create the disk image, then sign the disk image" (the package step does not apply here), and "If you're using nested containers, only notarize the outermost container" [S4]. Apple's documentation: "The notary service generates a ticket for the top-level file that you specify, as well as for each nested file. For example, if you submit a disk image that contains a signed installer package with an app bundle inside, the notarization service generates tickets for the disk image, installer package, and app bundle" [S2]. A ticket "contains a list of the code signatures for executables within a supported file format" [S6], and "A notarized ticket is a set of cdhash values" [S22].

| | What it is | Trade-off |
|---|---|---|
| A. Made and signed in Sign, notarized and stapled in Notarize (recommended) | Sign makes the image from the freshly signed app and signs it before the keychain is removed. Notarize sends it to Apple as a second submission beside today's zip, and staples the image | Apple's engineer's order, step for step [S4]. The certificate stays in Sign and the notary key in Notarize; three approvals, as today. The app inside has no ticket attached to it; the image has one, and Apple issues one for the nested app too [S2] |
| B. Made from the stapled app, after Notarize | A new job makes the image from the stapled app, signs it, notarizes and staples it | The app inside carries its own ticket. But the new job needs the certificate and the notary key together, and a fourth approval with its own checks; or Notarize gains the certificate |
| C. Made from the stapled app in Notarize, not signed | Notarize makes the image, notarizes and staples it, with no certificate | No new secret anywhere. But Apple's engineer says the image must be "signed with your Developer ID Application code signing identity" [S4], and Apple lists disk images among the items to "sign with a Developer ID Application certificate" [S3]. Not recommended |

A single submission (send only the image, then staple the app from the nested ticket) would save one submission per release but changes how the zip's app is notarized, which works today. This design keeps the zip's path as it is and adds the image beside it. Two submissions per release are far below "Limit notarizations to 75 per day" [S2].

## 4. Rules

### 4.1 The image

1. **Name:** `MacMosh-X.Y.Z.dmg`. Its checksum file is `MacMosh-X.Y.Z.dmg.sha256`, written by `shasum -a 256` in the folder that holds it, so it reads `<64 lower-case hex>  MacMosh-X.Y.Z.dmg` and one newline, as the zip's does.
2. **Format:** UDIF `UDZO`, given with `-format UDZO`. Apple's engineer: the image "Is a UDIF-format read-only zip-compressed disk image (type `UDZO`)" [S4]; `hdiutil`: "The default when a source is specified is UDZO" [S8]; Apple: "Avoid heavily compressed disk images" [S2].
3. **File system:** `-fs APFS`, given explicitly so the runner's own disk does not decide ("The filesystem type of the image volume will match that of the source as closely as possible unless overridden with -fs" [S8]). APFS, not HFS+, because `diskutil image create blank`, the documented successor's way to start an image, offers no HFS+ among its file systems: "one of APFS / ExFAT / MS-DOS / None (default: APFS)" [S9]. Choosing APFS now keeps the file system the same when the release moves to `diskutil image`. Whether Finder shows a layout on a read-only APFS image as it does on HFS+ is not documented; the pictures of section 7.2 show it (risk 1).
4. **Disk name:** `-volname MacMosh`, never with the version, so every disk looks like the one the layout was made on.
5. **Contents:** `MacMosh.app` (the signed app, file for file); `Applications`, a symbolic link to `/Applications`; `.background/background.tiff`; `.DS_Store`. The top level must be exactly these four, plus only the entries that `hdiutil create` itself is seen to add on the runners. That allowlist is a named constant in `scripts/release-checks.sh`, set by the builder from the listings the picture workflow prints for images made on macOS 15 and on macOS 26 (section 7.2): every entry seen in either listing is allowed. Build makes an image on macOS 26 and Sign on macOS 15, and both run the same check, so an entry that is in neither listing, such as one a later macOS adds, stops a release before anything is published (risk 6).
6. **The committed files**, in a new folder `scripts/disk-image/`: `background.png` (640 by 400) and `background@2x.png` (1280 by 800), the picture's sources; `background.tiff`, made from them; and `layout.DS_Store`, copied into the image as `.DS_Store`. `background.tiff` and `layout.DS_Store` are made by the layout job of section 7.2 and committed from its output. They sit under `scripts/` on purpose: what a release reads from there comes from the tagged commit, which passed both CI checks and a pull request, and `scripts/release-approve.sh` holds changes under `scripts/` between the tag and the workflow commit to the same rule (lines 359 to 375).
7. **No program reads the picture or the layout at release time.** `tiffutil` runs only in the layout job (section 7.2), whose own manual warns "This version of tiffutil SHOULD NOT be used with untrusted files" [S11]. In the release both files are copied as bytes and compared with `cmp`.

### 4.2 The new and changed scripts

**`scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>`** (new). Only what must happen with the signed app in hand:

1. Makes a staging folder under `RUNNER_TEMP` (or `TMPDIR`); copies the app in with `ditto`; makes `Applications` with `ln -s /Applications`; copies `scripts/disk-image/background.tiff` to `.background/background.tiff` and `scripts/disk-image/layout.DS_Store` to `.DS_Store`. Every file is the runner user's own: `hdiutil create -srcfolder` "prompts for authentication if it detects an unreadable file, a file owned by someone other than the user creating the image, or a SGID file in a group that the copying user is not in" [S8], and nobody answers a prompt on a runner.
2. `hdiutil create -volname MacMosh -srcfolder <staging> -fs APFS -format UDZO <out>/MacMosh-X.Y.Z.dmg`.
3. Moves the staging folder to the Trash and prints `make-disk-image.sh: made MacMosh-X.Y.Z.dmg`. On a failure it prints `make-disk-image.sh: FAILED: <what>`, exits 1 and leaves no image under that name.

It verifies nothing and attaches nothing: those are checks, and they run after the key is gone (below). It follows the release scripts' rules: `#!/bin/bash`, `set -euo pipefail`, no tracing, no `rm` (`ReleaseScriptRulesTests.swift`, lines 25 to 40).

**`scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>`** (new). Runs `codesign --force --timestamp --keychain <file> --sign <SHA-1> -i <identifier> <file.dmg>`, Apple's engineer's command [S4] ("% codesign -s III --timestamp -i BBB DDD") with the keychain the Sign job already uses. The identifier is the value of `CFBundleIdentifier` in the checkout's `App/Info.plist`, read with `plutil`, followed by `.dmg`, because "disk images have no bundle ID and thus you must choose a code signing identifier for your image" [S4]. Like `sign-app.sh` with `--keychain`, it requires the identity as a 40-digit SHA-1 and never prints it. It prints `sign-disk-image.sh: signed MacMosh-X.Y.Z.dmg (Developer ID)`, or `sign-disk-image.sh: FAILED: <what>`. It has no ad hoc form. `scripts/sign-app.sh` is not changed, because `scripts/build-app.sh` also calls it. Signing comes before notarizing and stapling: "Code-signing a supported file format invalidates any stapled tickets", and "Stapling does not invalidate the code signature" [S6].

**`scripts/release-checks.sh`: three new stages** on the image. Today's stages require `--app` to be a folder (line 107), so the image gets its own:

- `image-built --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>`: `hdiutil verify` (Apple: "Don't submit corrupted disk images. You can verify the integrity of a disk image by running the `hdiutil` utility" [S2]); attach read-only, hidden, not opened, at a fresh folder (`hdiutil attach -readonly -nobrowse -noautoopen -mountpoint …` [S8]); the top level against rule 4.1.5; `Applications` is a link to `/Applications`; `.DS_Store` and `.background/background.tiff` are byte for byte the committed files (`cmp`); the app inside has the same files and bytes as `--app` (`diff -r`), the same links, and the same regular files that are owner-executable (`find . -type f -perm -u+x` [S26], compared as sorted lists, with at least one in `--app`), because the comparison of files, bytes and links does not cover file modes; extended attributes are never compared, since `ditto` keeps quarantine information by default [S12]; detach. It prints `release-checks.sh: image-built: MacMosh-X.Y.Z.dmg passed`.
- `image-signed`, the same arguments plus `[--identity-sha1-file <file>] [--team]`: everything `image-built` checks, then `codesign --verify --strict --verbose=2` on the image, and from `codesign --display --verbose=4` written to a file in `--out` that is never printed: `Identifier=` is the identifier rule above, `Timestamp=` is present, the certificate is the one `import-signing.sh` imported (with `--identity-sha1-file`), and `TeamIdentifier=` is `APPLE_TEAM_ID` (with `--team`). It prints `release-checks.sh: image-signed: MacMosh-X.Y.Z.dmg passed`.
- `image-notarized --image <dmg> --app <the notarized MacMosh.app> --version <X.Y.Z> --out <folder>`: first the same guard as `notarized` (lines 323 to 326): `spctl --status` must say `assessments enabled`, or it stops, because otherwise Gatekeeper's answer proves nothing. Then `xcrun stapler validate` on the image; Gatekeeper on the image, as Apple's engineer gives it for a disk image, `spctl -a -t open -vvv --context context:primary-signature <dmg>` [S5], into a file, printing `release-checks.sh: image-notarized: Gatekeeper accepted the disk image (source=…)` with only the `source=` part of its answer; then it attaches the image and checks the app inside: `codesign --verify --deep --strict --verbose=2`; its `CandidateCDHashFull sha256=` value from `codesign --display -vvv` [S22] equals that of `--app`, the app that was notarized and stapled for the zip, and only once they are equal it writes both to `<out>/cdhash.txt` as two lines, `app <hex>` and `disk-image-app <hex>`; `spctl --assess --type execute -vv`; its version; then detaches. The app inside carries no ticket of its own (section 3.2), so Gatekeeper's answer for it comes from Apple online [S2], which the runner can reach. Last it writes `MacMosh-X.Y.Z.dmg.sha256` from the stapled image into `--out` and prints `release-checks.sh: image-notarized: the mounted copy passed; MacMosh-X.Y.Z.dmg SHA-256 <hex>`.

**`scripts/notarize.sh`: a second form**, `--disk-image <file.dmg> --out <folder>`. The `--zip … --app …` form, its key handling and its lines stay as they are. The new form decodes and removes the key file exactly as the first does, sends the image (`notarytool submit works only with UDIF disk images, signed "flat" installer packages, and zip files` [S7]), waits up to 30 minutes, requires `Accepted`, downloads Apple's log and checks its `jobId`, its `archiveFilename` (the image's name) and its `sha256` (the image as sent), lists its issues ("Always check the log file, even if notarization succeeds" [S2]), then staples and validates the image with today's retries. The image is a file the job downloaded, in a folder it owns: `stapler` requires that "The folder containing path must be writable" [S6]. Every line the new form prints starts `notarize.sh: disk image: `, so none can start like a line of the app's form:

- `notarize.sh: disk image: sending MacMosh-X.Y.Z.dmg to Apple's notary service; this waits up to 30 minutes`
- `notarize.sh: disk image: Apple accepted submission <id>`
- `notarize.sh: disk image: stapled and validated <file>`
- `notarize.sh: disk image: FAILED: <what>`

It writes `<out>/notary-receipt.json` with the image's submission ID, status and the SHA-256 of the image as sent.

### 4.3 The approval script's log path: unambiguous lines (finding of round 1)

When no artifact is listed, `scripts/release-approve.sh` reads the Notarize job's log, keeping only lines that start `notarize.sh: ` or `release-checks.sh: ` (line 459). Today line 462 accepts any line that starts `notarize.sh: stapled and validated `; the app's line is `notarize.sh: stapled and validated $app` (`scripts/notarize.sh`, line 192), and in the workflow `$app` is `dist/app/MacMosh.app`. A line for the image that started the same way would satisfy the check meant for the app. So, in `scripts/release-approve.sh`:

- line 462 becomes an exact match of the whole line: `grep -qx 'notarize\.sh: stapled and validated dist/app/MacMosh\.app'`. Line 460 (`grep -Eqx "notarize\.sh: Apple accepted submission $uuid"`) and line 463 (`'^release-checks\.sh: notarized: Gatekeeper accepted '`) already cannot match an image line, since every image line has `disk image: ` or `image-notarized: ` where they have their own words;
- the image's lines are read by their own exact matches: `grep -Eqx "notarize\.sh: disk image: Apple accepted submission $uuid"`, `grep -qx "notarize\.sh: disk image: stapled and validated dist/signed/MacMosh-$escaped_version\.dmg"`, `grep -q '^release-checks\.sh: image-notarized: Gatekeeper accepted the disk image '`, and the SHA-256 from `^release-checks\.sh: image-notarized: the mounted copy passed; MacMosh-$escaped_version\.dmg SHA-256 ([0-9a-f]{64})$`.

This is a change to `scripts/release-approve.sh`, a guarded script. The exact match on line 462 also holds for today's log, so it lands before the rest, in pull request 4 of section 6. The refusal tests, added to the mismatch list of `ReleaseApproveTests.swift` (beside "publish: the log shows no staple", line 373), each with no artifact listed:

- "publish: the log shows only the disk image's staple": the app's line removed from `logs/5004.txt`, the image's line present. Refused with `Notarize shows no validated staple.`
- "publish: the app's staple line with more after it": `notarize.sh: stapled and validated dist/app/MacMosh.app.extra`. Refused with the same sentence (it proves the match is whole-line).
- "publish: the log shows only the app's staple": the image's line removed. Refused with `Notarize shows no validated staple of the disk image.`
- "publish: the log shows only the app's Accepted answer": the image's line removed. Refused with `Notarize shows no Accepted answer for the disk image with a submission ID.`
- "publish: the log shows no Gatekeeper acceptance of the disk image", and "publish: the log shows no passed check of the mounted disk image": refused with `Notarize shows no Gatekeeper acceptance of the disk image.` and `Notarize shows no passed check of the mounted disk image.`

### 4.4 The order, job by job

**Release inputs, Build** (macOS 26, no secrets). After `Check the built app`, a new step `Make and check an ad hoc disk image` runs `scripts/make-disk-image.sh` on the ad hoc app into `dist/image-check`, then `scripts/release-checks.sh image-built` on it. Neither is uploaded. A broken layout or a failing `hdiutil` stops the release before anything is signed. The hand-off to the protected workflow does not change: still exactly the unsigned zip and its context.

**Authorize, Verify handoff:** unchanged.

**Sign** (macOS 15; holds the certificate). The final order, 23 steps, as `signsInTheDesignsOrder` will pin it:

1. `uses:actions/checkout`
2. `uses:actions/download-artifact` (`protected-handoff`)
3. `Check the handoff`
4. `Import the signing certificate`: the key's window opens
5. `Sign the helper, then the app`
6. **new** `Make the disk image`: `scripts/make-disk-image.sh --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/signed`
7. **new** `Sign the disk image`: `scripts/sign-disk-image.sh --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --identity "$(cat "$RUNNER_TEMP/macmosh-identity.sha1")" --keychain "$RUNNER_TEMP/macmosh-signing/signing.keychain-db"`
8. `Remove the signing keychain` (`if: always()`): the key's window closes
9. to 18. Today's ten `Check …` steps, unchanged
19. **new** `Check the disk image`: `scripts/release-checks.sh image-signed --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --identity-sha1-file "$RUNNER_TEMP/macmosh-identity.sha1" --team`, with `APPLE_TEAM_ID` in its `env:`
20. `Zip the signed app`: unchanged
21. `Write the evidence`: unchanged
22. `uses:actions/upload-artifact` (`developer-id-app`, `dist/signed`, which now also holds the image)
23. `uses:actions/upload-artifact` (`evidence-sign`)

What runs while the key is open, and why it must: step 5 as today; in step 6 `ditto` copies the signed app, `ln` and `cp` place two committed files, and `hdiutil create` makes the image, because the image must hold the signed app; in step 7 `codesign` signs the image, because only the key can. All are Apple's tools; nothing in the window reads the picture or the layout. Every check of the image (verify, attach, compare, detach) is step 19, after the key is gone. A second import of the certificate after the image is made would take `hdiutil create` out of the window too, but it decodes the `.p12` twice through `scripts/import-signing.sh`; this design keeps one import.

**Notarize** (macOS 15; holds the notary key). The final order, 15 steps, as `notarizeRunsInTheDesignsOrder` will pin it:

1. `uses:actions/checkout`
2. `uses:actions/download-artifact` (`developer-id-app`)
3. `Unpack the signed app`
4. `Check the signed app again`
5. **new** `Check the disk image again`: `release-checks.sh image-signed --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --team`, with `APPLE_TEAM_ID` in its `env:`
6. `Zip the app for Apple`
7. `Notarize and staple`
8. `Check Gatekeeper`
9. `Make and check the download zip`
10. **new** `Notarize and staple the disk image`: `scripts/notarize.sh --disk-image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --out dist/notary-disk-image`, with the three notary values in its `env:`
11. **new** `Check the stapled disk image`: `release-checks.sh image-notarized --image "dist/signed/MacMosh-$RELEASE_VERSION.dmg" --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/image-checks`, then it copies the image and `dist/image-checks/MacMosh-$RELEASE_VERSION.dmg.sha256` into `dist/final`
12. `Write the notes and the cask`: the notes' second paragraph changes (section 1); the cask does not
13. `Write the evidence`: section 4.5
14. `uses:actions/upload-artifact` (`final-notarized-release`)
15. `uses:actions/upload-artifact` (`evidence-notarize`)

`dist/notary-disk-image` and `dist/image-checks` hold Apple's answers and Gatekeeper's, which name the certificate's owner, and are never uploaded; the test's list of folders that must not be uploaded (line 650) gains both. Steps 7 and 10 are the only ones that hold the notary key; the key file exists only while `notarize.sh` runs.

**Verify publication.** `dist/final` must hold exactly seven files: the zip and its `.sha256`, the image and its `.sha256`, `RELEASE_NOTES.md`, `macmosh.rb` and `release-context.json`. Each `.sha256` must name its own file with one SHA-256 on one line, and each file must match it. The hand-off `verified-publish-handoff` holds exactly six: the four assets, the notes and the context. Its last line becomes `verify-publication: four assets, zip SHA-256 <hex>, disk image SHA-256 <hex>`.

**Publish** (the only step that writes). The hand-off must be exactly those six regular files. One `gh release upload` sends the four assets to the draft; the draft's asset list must then be exactly the four, by name and size, and all four, downloaded again, must match the hand-off byte for byte, before the one update that publishes and marks it latest. The "already published from this run" case checks the same four. The markers keep naming the zip's SHA-256, as today. A draft is invisible to the updater, because "The latest release is the most recent non-prerelease, non-draft release" [S21].

**Check the download** (macOS 15, after Publish, no secrets). Today's steps and table rows for the zip stay first and unchanged. Then, in this order, each with a row in the table after today's rows (the row's words in brackets):

1. `Download the disk image as a user would` [Disk image download]: the image and its `.sha256` from the public address, with the same `curl` options.
2. `Check the disk image's checksum` [Disk image checksum]: `shasum -a 256 -c`.
3. `Mark the disk image as downloaded` [Disk image marked as downloaded]: the same quarantine placeholder as the zip's step.
4. `Check the disk image's signature` [Disk image signature]: `codesign --verify --strict --verbose=2`.
5. `Check the disk image's ticket` [Disk image ticket]: `xcrun stapler validate`.
6. `Check Gatekeeper on the disk image` [Gatekeeper on the disk image]: `spctl -a -t open -vvv --context context:primary-signature` [S5], only its `source=` line printed.
7. `Open the disk image` [Disk image opened]: attach read-only, hidden, not opened, at `dist/download/volume`.
8. `Copy the app out` [App copied out]: `ditto` to `dist/download/from-image`; `ditto` keeps quarantine information by default [S12]. Whether this matches a person's drag in Finder is not documented; section 7.4 covers the drag.
9. `Record whether the quarantine flag came along from the disk image` [Quarantine flag on the app from the disk image]: `present` or `absent`, recorded and never a stop, as for the zip's copy (risk 9).
10. `Check the copied app` [Copied app's signature and Gatekeeper]: `codesign --verify --deep --strict` and `spctl --assess --type execute -vv`. No `stapler validate`: the app inside is not stapled by design.
11. `Check that the disk image's app is the zip's app` [Same app as the zip]: the `CandidateCDHashFull sha256=` values [S22] of this copy and of today's `dist/download/unpacked/MacMosh.app` are equal.
12. `Run macmosh --version from the disk image's copy` [macmosh --version from the disk image]: must print the release's version.
13. `Close the disk image` [Disk image closed]: detach, with `if: always()`.

**Time limits.** Every step that runs `hdiutil` (Build's new step; Sign's steps 6 and 19; Notarize's steps 5 and 11; Check the download's steps 7 and 13) has `timeout-minutes: 10`, so a prompt or a busy device ends the step instead of the job's six hours.

**When a step fails.** Any failure fails its job, and every later job needs it, so nothing is published: not the image and not the zip (Q7). `scripts/release-approve.sh` refuses the next approval on a failed job or `Check …` step, as today. Recovery is as `docs/releasing.md`, section 5 says: a passing fault (Apple's notary service timing out, `stapler`'s network faults, a busy device) gets one re-run of the producer run, which starts a fresh protected run; a fault in a script or in the layout files needs a fix and a new version tag. The agent never re-runs a single job of the protected run, as today. If a person re-runs Notarize alone from the run's page within a day (the signed artifacts last one day), it sends both files to Apple again and runs every check again on the image as Sign left it; nothing is skipped.

### 4.5 What each stage records, and what the approval script compares

| Stage | Runs with a secret | Evidence it records (artifact, else a log line) | What `scripts/release-approve.sh` compares |
|---|---|---|---|
| Sign | Steps 4 to 8: import, sign the app, make the image, sign the image, remove the keychain | `evidence-sign.json` as today (unsigned and signed zip SHA-256), unchanged. No image key is added: no stage would read it | At the Sign approval, as today: the zip `verify-handoff` checked is the producer's. The image does not exist yet |
| Notarize | Steps 7 and 10: the two notary submissions | `evidence-notarize.json`, `"schema": 1` as today. No reader checks `schema`; the record is read key by key (`read_key`), so new keys need no new number. Today's keys stay; new: `"disk_image_submission_id"`, `"disk_image_status"`, `"disk_image_stapled": true`, `"disk_image_gatekeeper": "accepted"`, `"disk_image_check": "passed"`, `"disk_image_sha256"` (the stapled image), `"app_cdhash"` and `"disk_image_app_cdhash"` (the two `CandidateCDHashFull sha256` values step 11 compared). The evidence step reads them as today's step reads its values (lines 344 to 347): the image's submission ID and status from `dist/notary-disk-image/notary-receipt.json`, `disk_image_sha256` from the first field of `dist/final/MacMosh-$RELEASE_VERSION.dmg.sha256`, and `app_cdhash` and `disk_image_app_cdhash` from the `app ` and `disk-image-app ` lines of `dist/image-checks/cdhash.txt`, the file step 11 writes only after the two were equal. Like today's `"gatekeeper": "accepted"` (line 358), the fixed values are written only because the evidence step runs after every earlier step succeeded | At the Notarize approval: Sign's named steps exist and succeeded (lines 431 to 440), now with `Make the disk image`, `Sign the disk image` and `Check the disk image` added to that list; and every earlier `Check …` step succeeded (lines 377 to 397), which covers `Check the disk image` again by its prefix |
| Verify publication | none | `verified-publish-handoff` with both `.sha256` files; its last log line names both SHA-256 values | — |
| Publish | `contents: write` | the release itself | At the Publish approval, from the artifact: today's checks, and `disk_image_status` is `Accepted` with a UUID submission ID, `disk_image_stapled` is `true`, `disk_image_gatekeeper` is `accepted`, `disk_image_check` is `passed`, `disk_image_sha256` is 64 hex digits, `app_cdhash` and `disk_image_app_cdhash` are each 64 hex digits and equal (a record, not an independent check: both values were written by Notarize after it had compared them itself; the independent comparison is `Check the download`'s step 11, on the public files, after Publish); the image's `.sha256` in `verified-publish-handoff` names that same `disk_image_sha256`. From the logs when no artifact is listed: the exact lines of section 4.3, and verify-publication's last line read with `^verify-publication: four assets, zip SHA-256 ([0-9a-f]{64}), disk image SHA-256 ([0-9a-f]{64})$`, which replaces the pattern on line 478; the first value must equal the zip's SHA-256 from Notarize's log, the second the image's. In the log path the cdhash comparison is step 11's own, whose passing line is required |

New refusal sentences, each with its test in `ReleaseApproveTests.swift` (artifact path unless marked): `Notarize shows no Accepted answer for the disk image with a submission ID.`, `Notarize shows no validated staple of the disk image.`, `Notarize shows no Gatekeeper acceptance of the disk image.`, `Notarize shows no passed check of the mounted disk image.`, `Notarize shows no SHA-256 of the disk image.`, `Notarize shows a disk image whose app is not the notarized app.`, `verify-publication's disk image checksum is not Notarize's.` For the log path, besides section 4.3: "publish: the log shows no disk image checksum" (verify-publication's line without its second value, so the pattern does not match) and "publish: the log shows another disk image checksum", both refused with `verify-publication's disk image checksum is not Notarize's.`; and "publish: the log shows no verification" (named on line 388; the text it replaces is on line 389) changes its text from "two assets" to "four assets". The approval comment keeps its form.

## 5. What changes, file by file

The items marked **guarded** touch the release's Sign or Notarize stages, the scripts that hold or check the keys, or the guarded records; they are the owner's to approve with this document.

### 5.1 Files

| File | Change |
|---|---|
| `.github/workflows/macos-release-protected.yml` (**guarded**) | Section 4.4: Sign, Notarize, Verify publication, Publish and Check the download; the notes' paragraph; `timeout-minutes` on the `hdiutil` steps. The header comment's note that `release-approve.sh` reads job and step names stays |
| `.github/workflows/macos-release.yml` | Build: `Make and check an ad hoc disk image` |
| `.github/workflows/disk-image-pictures.yml` (new) | Section 7.2; `permissions: contents: read` at the top, and no secret, variable or environment |
| `scripts/make-disk-image.sh`, `scripts/sign-disk-image.sh` (new, **guarded**: they run in Sign) | Section 4.2 |
| `scripts/notarize.sh` (**guarded**) | The `--disk-image` form, section 4.2 |
| `scripts/release-checks.sh` (**guarded**) | The stages `image-built`, `image-signed`, `image-notarized`; the allowlist constant of rule 4.1.5 |
| `scripts/release-approve.sh` (**guarded**) | Section 4.3 and 4.5; its header comment (lines 20 to 23), which says what each stage checks, names the image's checks |
| `scripts/import-signing.sh`, `scripts/sign-app.sh`, `scripts/release-tag-gate.sh`, `scripts/release.sh` | No change. The owner's rehearsal makes no disk image, so it never mounts anything on his Mac |
| `scripts/disk-image/` (new) | `background.png`, `background@2x.png`, `background.tiff`, `layout.DS_Store`, and the layout job's own settings |
| `scripts/ci/disk-image-layout.sh`, `scripts/ci/disk-image-pictures.sh` (new) | The two jobs of section 7.2 |
| `scripts/check.sh` | `shellcheck` on `scripts/make-disk-image.sh`, `scripts/sign-disk-image.sh`, `scripts/ci/disk-image-layout.sh` and `scripts/ci/disk-image-pictures.sh` |
| `README.md`, `marketing/index.html` | Section 1's words, at the times section 6 gives |
| `docs/releasing.md` (**guarded**) | Section 5.2 |
| `docs/superpowers/specs/2026-11-27-release-from-github-design.md` (**guarded record**) | Section 5.2 |
| `Sources/MacMoshKit/Update/` | No change |

**Tests that pin what changes.** In `Tests/MacMoshHostTests/`:

- `ReleaseWorkflowTests.swift`:
  - `signsInTheDesignsOrder` (lines 581 to 608): today's 20 steps become the 23 of section 4.4, with the new runs pinned.
  - `notarizeRunsInTheDesignsOrder` (lines 629 to 651): today's 12 become the 15 of section 4.4, and its list of folders never uploaded (line 650) gains `dist/notary-disk-image` and `dist/image-checks`.
  - `theBuildStepsComeInOrder` (lines 406 to 431): the producer's Build steps gain `Make and check an ad hoc disk image` after `Check the built app`, and the upload indexes move by one.
  - `checkDownloadProblems` (lines 155 to 186): the thirteen new steps and the table's `env` keys.
  - `designValues` (lines 52 to 61), which `eachValueOnlyWhereTheDesignSays` reads. The new map: `APPLE_DEVELOPER_ID_P12_BASE64`, `APPLE_DEVELOPER_ID_P12_PASSWORD` and `APPLE_DEVELOPER_IDENTITY` stay at `sign/Import the signing certificate`; `APPLE_TEAM_ID` at `sign/Import the signing certificate`, `sign/Check team`, `sign/Check the disk image`, `notarize/Check the signed app again` and `notarize/Check the disk image again`; `APPLE_NOTARY_PRIVATE_KEY_BASE64`, `APPLE_NOTARY_KEY_ID` and `APPLE_NOTARY_ISSUER_ID` at `notarize/Notarize and staple` and `notarize/Notarize and staple the disk image`.
  - `stepConditions` (lines 106 to 109): `check-download/Close the disk image` with `always()`, so `onlyThreeStepsHaveAConditionAndNoneContinuesOnError` (line 520) checks four and is renamed `onlyFourStepsHaveAConditionAndNoneContinuesOnError`.
  - `theNotesAndTheCaskAreWritten` (lines 654 to 699): the notes' exact text.
  - `theUpdaterFindsWhatAReleasePublishes` (lines 703 to 715): the upload line.
  - `signedArtifactsLastOneDay` (lines 742 to 755): no new artifact name is needed.
  - `everyLogLineTheApprovalReadsIsPrinted` (lines 770 to 817): "two assets" becomes the new line, the hand-off holds six, and an eighth file in `dist/final` stops the step; the runs list gains the image's `notarize.sh` and `release-checks.sh image-notarized` steps.
  - `theRulesCatchEachChangeTheReviewFound` where it edits the steps above.
  - new `thePicturesWorkflowHasNoSecretsAndReadsOnly` (section 7.2), beside `theProducerHasNoSecretsAndReadsOnly` (line 381); and `bothWorkflowsAreInTheSubset` (line 303) also loads `disk-image-pictures.yml`, so the reader the test uses is known to parse it.
- `ReleasePublishStepTests.swift`: the six-file hand-off, the four uploads, the asset list and the no-op case.
- `ReleaseApproveTests.swift`: the mismatches of sections 4.3 and 4.5; line 389's "two assets" text; the fixtures under `Fixtures/release-approve/`: `logs/5004.txt` (Notarize's log) gains the image's lines, `logs/5005.txt` (verify-publication) becomes the new line, `GET_actions_runs_1001_jobs.json` gains the new steps of Sign and Notarize, and the `evidence-notarize` artifact gains its new keys.
- `ReleaseNotarizeTests.swift`: the `--disk-image` form, its log checks, its lines' prefix, and that the key file is gone after every run of it too.
- `ReleaseChecksTests.swift`: the three new stages, including the refusal when `spctl --status` is not `assessments enabled`.
- `ReleaseScriptRulesTests.swift`: the two new scripts join `releaseScripts` (lines 4 and 5), which covers the shell rules, the secret rules and `checkLintsEveryReleaseScript`; `noReleaseScriptRunsTheBuiltApp` keeps its own list (line 49), which gains `make-disk-image.sh` and `sign-disk-image.sh`.
- New `ReleaseDiskImageTests.swift` for the two new scripts, with stand-ins for `hdiutil` and `codesign` in `ReleaseHarness`.
- `Tests/MacMoshKitTests/ReleaseFeedTests.swift`: one new test: a release with the zip, its `.sha256`, `MacMosh-1.1.0.dmg` and `MacMosh-1.1.0.dmg.sha256` is the same offer as the zip alone, with a digest and without.

### 5.2 Guarded records: every changed sentence

**`docs/releasing.md`.** Each change below is exact; nothing else on the page changes.

1. Line 16. Today: "`codesign` signs the app. `notarytool` sends it to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app first opens." New: "A **disk image** (`.dmg`) is a file that opens as a disk; `hdiutil` makes it. `codesign` signs the app and the disk image. `notarytool` sends each to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app and to the disk image. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app or disk image first opens."
2. Line 19. Today: "`scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy." New: "`scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy; and the disk image when it is made, signed and notarized."
3. After line 21, two new lines: "`scripts/make-disk-image.sh` makes the disk image from the signed app and the window's layout in `scripts/disk-image/`." and "`scripts/sign-disk-image.sh` signs the disk image."
4. Line 22. Today: "`scripts/notarize.sh` sends the app to Apple, checks Apple's answer and staples the ticket." New: "`scripts/notarize.sh` sends the app, and then the disk image, to Apple, checks Apple's answer and staples the ticket."
5. Line 32, second sentence. Today: "A last job downloads the public zip as a user would and checks it." New: "A last job downloads the public zip and disk image as a user would and checks them."
6. Line 167. Today: "for Notarize: Sign's steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and so did the step that removed the keychain;" New: "for Notarize: Sign's steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and so did the step that removed the keychain and the steps that made, signed and checked the disk image;"
7. Line 168. Today: "for Publish: Notarize shows Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the unpacked copy and a SHA-256; `verify-publication` shows the same SHA-256; no other release or draft exists for the tag; no higher version is published." New: "for Publish: Notarize shows, for the app and for the disk image, Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the copy and a SHA-256, and that the app in the disk image is the notarized app; `verify-publication` shows the same two SHA-256 values; no other release or draft exists for the tag; no higher version is published."
8. Line 206, its first two sentences. Today: "It reads the public release (published, latest, two files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`." New: "It reads the public release (published, latest, four files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`. It downloads the disk image, checks its checksum, attaches it read-only and hidden with `diskutil image attach --readOnly --nobrowse`, checks its signature, ticket and Gatekeeper's answer, checks that its app is the zip's app, runs that app's `macmosh --version`, and ejects it with `diskutil eject`." (Q9.) The rest of the paragraph, from "For the first release", is unchanged.
9. Line 219, in the row for a lost reply. Today: "published, marked latest, the two files, and this run's marker" New: "published, marked latest, the four files, and this run's marker".
10. Section 9, two new lines after the `release-checks.sh: FAILED: … anywhere else` line: "`make-disk-image.sh: FAILED: …`: the disk image could not be made from the signed app. The agent reads the run and fixes it by a pull request." and "`sign-disk-image.sh: FAILED: …`: `codesign` could not sign the disk image. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request." The line for `notarize.sh: FAILED: …` becomes: "`notarize.sh: FAILED: …` or `notarize.sh: disk image: FAILED: …`: Apple refused, or did not answer in 30 minutes, or the ticket would not staple. What notarytool said is printed above it, with the key's ID and issuer replaced by their names. A passing fault gets one re-run (section 5)."

**`docs/superpowers/specs/2026-11-27-release-from-github-design.md`, section 5's table.** The rows for `APPLE_NOTARY_PRIVATE_KEY_BASE64` and for `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` read "`notarize`, notarize step"; they become "`notarize`, the app's and the disk image's notarize steps". The row for `APPLE_TEAM_ID` ("`sign` import and check steps; `notarize` check steps") already covers the new check steps and does not change. A line under the table says: "Amended by `2026-12-06-release-disk-image-design.md`, section 5.2, when approved."

## 6. The order in which the work lands

**Why order matters.** The protected workflow is read from `main`; every job after `authorize` checks out the tagged commit and runs its scripts (`docs/releasing.md`, section 5, "Every job after `authorize` runs the scripts of the tagged commit"). `scripts/release-approve.sh` runs from `main` at the workflow commit. So:

- if the workflow change reaches `main` and a release is then run from a tag made before the scripts existed, Sign fails at `Make the disk image` because the script is missing. That fails safely, before Publish, but costs that version number;
- if `release-approve.sh` required the image's evidence before the workflow produced it, every Publish approval would be refused. The two must change together.

**The pull requests,** each with its tests, in this order. The work is well over 100 lines of production code, so it is split; sizes are estimates.

1. **The updater test** (tests only, a few lines): the extra-asset test of section 5.1. It proves section 0 on `main` before anything else changes.
2. **Making and checking the image** (about 150 lines): `scripts/make-disk-image.sh`, the `image-built` stage of `release-checks.sh`, the stand-ins, `ReleaseDiskImageTests.swift`, `check.sh`. Nothing in a release calls them yet.
3. **The layout and the pictures** (about 150 lines of CI script, plus files): `disk-image-pictures.yml` (Q8) with `permissions: contents: read`, the test `thePicturesWorkflowHasNoSecretsAndReadsOnly`, `scripts/ci/disk-image-layout.sh`, `scripts/ci/disk-image-pictures.sh`, the picture's sources; then `background.tiff` and `layout.DS_Store` from the layout job's output, committed in the same pull request after the owner has seen the pictures (Q2). The allowlist of rule 4.1.5 is set here from the listings. Not a release change.
4. **Signing, notarizing and the approval's exact line** (about 200 lines, **guarded**): `scripts/sign-disk-image.sh`; the `image-signed` and `image-notarized` stages; the `--disk-image` form of `notarize.sh`; and in `release-approve.sh` only the whole-line match of section 4.3 for the app's staple, with its two refusal tests. The whole-line match holds for today's log, so this pull request changes no release's outcome; the new scripts are not called yet.
5. **The release publishes the image** (**guarded**): both workflows, the rest of `release-approve.sh` (sections 4.3 and 4.5), the fixtures and workflow tests, `docs/releasing.md` and the 2026-11-27 design's table (section 5.2), and the notes' paragraph. One pull request, because the approval checks and the evidence they read must arrive together. It merges only when no release run is in progress, after 1 to 4 are on `main`. No tag made before it is run after it; the first tag after it is the first release with an image (Q5). The approval script's check 13 already requires every commit between that tag and the workflow commit that touches `.github/` or `scripts/` to be a merged pull request whose two checks passed.
6. **The version pull request of that release** also carries the landing page's two lines: the page is published from the latest release's tag (`docs/releasing.md`, section 10), so it shows the new words only once that release is out, and not at all if the release fails.
7. **The README's two lines**, after that release is published, so `main`'s README never points to a disk image that does not exist yet.

## 7. Testing

### 7.1 What tests show

- Every script's behaviour with stand-ins for `hdiutil`, `codesign`, `notarytool`, `stapler` and `spctl`, as the release tests already do for the tools that reach out. No test makes or mounts a disk image on a developer's Mac: `swift test` runs on the owner's Mac, and the real `hdiutil` runs only on GitHub's runners.
- The workflows' step lists, conditions, secrets and lines, read from the files.
- `release-approve.sh` against recorded replies, including every refusal of sections 4.3 and 4.5.
- That the updater offers a release with the image beside the zip.

### 7.2 The secret-less workflow: layout and pictures (Q8)

`.github/workflows/disk-image-pictures.yml` holds no secret, no variable of the release and no environment, and its only permission is `permissions: contents: read` at the top, as its sibling picture workflows have (`.github/workflows/menu-pictures.yml`, line 64; `.github/workflows/icon-pictures.yml`, line 12). A new test, `thePicturesWorkflowHasNoSecretsAndReadsOnly` in `ReleaseWorkflowTests.swift`, pins that, in the form of `theProducerHasNoSecretsAndReadsOnly` (line 381): the workflow's permissions are exactly `contents: read`, no job has permissions or an environment, and the file contains none of `secrets.`, `vars.`, `github.token` and `environment:`. It runs on pull requests that change `scripts/disk-image/**`, `scripts/make-disk-image.sh`, `scripts/ci/disk-image-*.sh`, itself, either release workflow (where the runners' labels live) or `Sources/MacMoshKit/MacMoshKit.swift` (the version line, so every version pull request shows the window on the runners of the day). It never runs on a schedule and has no hand start: for a hand start, "This event will only trigger a workflow run if the workflow file exists on the default branch" [S24], while a `pull_request` run uses the pull request's merge commit ("Last merge commit on the `GITHUB_REF` branch", with `GITHUB_REF` the "PR merge branch `refs/pull/PULL_REQUEST_NUMBER/merge`" [S24]), so the workflow works in the pull request that adds it.

1. **Layout job** (macOS 15), only when `scripts/disk-image/` lacks `layout.DS_Store` or a pull request changes the layout job's script or settings: `scripts/ci/disk-image-layout.sh` makes `background.tiff` with `tiffutil -cathidpicheck` [S11], makes a writable image named `MacMosh` holding a stand-in `MacMosh.app` folder, the `Applications` link and `.background/background.tiff` (`hdiutil create -volname MacMosh -srcfolder <staging> -fs APFS -format UDRW`, "UDRW - UDIF read/write image" [S8]; APFS, the release image's file system, rule 4.1.3, so the layout is made on the same kind of disk it is shown on), attaches it, and has Finder set the window through its scripting dictionary [S23]: `icon size` 128, `background picture` the TIFF, `toolbar visible` and `statusbar visible` false, the window's bounds, each item's `position`. It closes the window, waits, ejects, attaches again read-only, and uploads `.DS_Store` and `background.tiff` as an artifact. The agent downloads them and commits them to the pull request as `scripts/disk-image/layout.DS_Store` and `scripts/disk-image/background.tiff`. Because Finder saves `.DS_Store` on its own schedule [S13][S15], the job is not trusted by itself: the next job's pictures are the proof.
2. **Pictures job** (macOS 15 and 26): builds the app ad hoc, makes the image with the real `make-disk-image.sh`, runs `release-checks.sh image-built` on it, prints the image's top-level listing (for rule 4.1.5), opens it in Finder and takes a picture of its window in light and then in dark, as the project's other picture workflows do, and uploads the pictures. The owner sees the actual window, whether Finder found the picture on a freshly made APFS disk, and the labels in Dark Mode (risks 1 and 4), before the pull request merges.

If the layout job cannot drive Finder on a runner, the fallback is the owner's choice under Q1: B2 (dmgbuild in this same secret-less job) or C (by hand).

### 7.3 What only a real release shows

The image signed with the Developer ID, Apple's acceptance of it, the staple, and Gatekeeper's answer on the public download (in `Check the download`). Among them, whether Apple's notary service, `stapler` and Gatekeeper treat an image with an APFS file system as they treat one with HFS+: no source cited here says either way (risk 14). What no runner shows: a person's browser download, and the offline case. Apple's engineer: "The process described above is by far the best way to test your Gatekeeper compatibility because it accurately tests how your users run your product", on "a fresh machine, one that's never seen your product before", downloaded "in a way that quarantines it (for example, using Safari)" [S5].

### 7.4 After the first release with an image

**The agent, on your Mac** (Q9; `docs/releasing.md` "Afterwards" as amended in section 5.2): it downloads the image, checks its checksum, attaches it read-only and hidden, checks its signature, ticket and Gatekeeper's answer, checks that its app is the zip's app, runs that app's `macmosh --version`, ejects it, and tells you what it found. Then it asks you for your eyes and hands:

1. **Quit MacMosh** from its menu.
2. **In Safari, click `MacMosh-X.Y.Z.dmg`** on the release page the agent sends. You should see it in Downloads.
3. **Open it from Downloads.** A window titled `MacMosh` opens: the light picture, MacMosh on the left, Applications on the right, a dotted arrow between them.
4. **Switch to Dark** (System Settings, Appearance), look at the window, switch back. Both names should be readable both times.
5. **Drag MacMosh onto Applications.** If Finder asks about the older copy, replace it.
6. **Eject the MacMosh disk** (the eject button beside it in Finder's sidebar).
7. **Open MacMosh from Applications.** macOS asks about an app downloaded from the internet, naming MacMosh; choose Open. The M appears in the menu bar. Tell the agent; it reads the version itself.

For risk 2, you may turn Wi-Fi off before step 7 and on again after it. Apple's engineer tests offline because it shows whether the ticket was stapled [S5].

**If something's off**

- No window in step 3, or no picture: installing still works, since the image is signed and notarized; tell the agent, who reads the picture workflow's last pictures.
- A name is unreadable in Dark: tell the agent; the picture changes in a pull request with new pictures for you.
- macOS will not open the app, or says it cannot check it: do not override it; tell the agent, who reads the release run's `Check the download` table.
- Step 7 fails only with Wi-Fi off: that is risk 2. Turn Wi-Fi on and open it again, and tell the agent, who records it on issue #246.

## 8. Risks and open points

Each with what settles it.

1. **The layout file is undocumented** [S13][S14], and so is whether Finder finds the picture through an Alias made on another disk of the same name, and whether it shows a layout on a read-only APFS image. Settled for each runner's macOS by the pictures of section 7.2, which run on every pull request that touches the image, the release workflows or the version line. A fault here is cosmetic: signing, notarization and every check do not depend on it.
2. **An app dragged out of the image has no ticket attached** (Q6). Online, "Gatekeeper finds the ticket online" [S2]. Apple issues tickets for nested items [S2], but whether the image's stapled ticket lets that app open offline after it was copied out is not documented. Apple's engineer warns that without a staple "a user might find that your product is blocked by Gatekeeper if they try to install or use it while the Mac is offline" [S4]. Settled only by the offline step of section 7.4; Q6's option B removes it.
3. **`hdiutil` is deprecated as of macOS 27, and its successor works differently.** This Mac's manual: "For the verbs listed below, diskutil image is the preferred interface", with the table row "create -srcfolder diskutil image create from", and under macOS 27.0 "hdiutil is deprecated. Use diskutil image instead for all disk image operations" [S8]. But `diskutil image create from` names its source as "e.g. disk3 / existing disk image", not a folder, and `create blank` offers only "APFS / ExFAT / MS-DOS / None (default: APFS)" [S9]. So with the successor, the release would make a blank APFS image, attach it writable, copy in, eject, and convert it with `create from --format UDZO`. The manual offers no HFS+ in `create blank`; whether another `diskutil` verb could put HFS+ on such an image was not looked into, because this design takes APFS now (rule 4.1.3): the move changes the commands, not the file system the layout was made on. The release's runners are `macos-15` today, where `hdiutil` is not deprecated; the move is a follow-up issue, settled by the pictures of section 7.2 on the new runner before its first release.
4. **Labels in Dark Mode** over a light picture: not documented. Settled by the pictures before shipping.
5. **Hidden items:** a person who shows hidden files sees `.background` and `.DS_Store` in the window. appdmg's page: "By default hidden files will show for users with `com.apple.finder AppleShowAllFiles` set to `TRUE`" [S17]. Accepted.
6. **The image's top-level list may differ between runners** (rule 4.1.5). Settled by the listings of section 7.2 before pull request 5; an entry in neither listing, seen later, stops Build (macOS 26) or Sign (macOS 15) before anything is published, and the allowlist changes only by a pull request with new listings.
7. **No trial** (Q5): the new signing and notary steps first run with the real keys in a real release. A failure stops it before Publish and costs a version number.
8. **Gatekeeper's check of an image** uses `--context context:primary-signature`, given by Apple's engineer [S5] and not described in the `spctl` manual on this Mac, which says `open` assesses "the opening of documents" [S10]. If a later macOS changes it, the check fails closed and the release stops; the fix is a pull request.
9. **Whether quarantine passes from an attached, quarantined image to the app copied out** is not documented for this path. Recorded in `Check the download`'s table, never a stop, as the zip's is; settled by the first real release's table and by section 7.4.
10. **`hdiutil` on GitHub's macOS 15 runner** (`create`, `attach`, `detach`) and `stapler` on an image have not been run for this design; the round-1 checker reports that "Resource busy" failures have been seen on runners, which this design did not verify. Settled by the pictures job (which runs `create` and `attach` on macOS 15 and 26) and Build's ad hoc image before any release; at release time a busy device fails its step within `timeout-minutes` and gets the one re-run of a passing fault.
11. **Two notary submissions per release**, against "Limit notarizations to 75 per day" [S2]: no concern at one release a day.
12. **The feed's size** grows by two asset entries, against the 1,000,000-byte limit. Settled before pull request 5 by one GET request for the 1.1.0 release's answer and its size in bytes.
13. **The layout job may not be able to drive Finder on a runner** (Q1, B1). Settled by its first run in pull request 3; the fallbacks are B2 and C, the owner's choice.
14. **APFS and Apple's notary service.** No source cited here says whether the notary service, `stapler` and Gatekeeper treat an APFS disk image the same as an HFS+ one. The sources that speak of submitting an image name only its container ("UDIF disk images" [S7], "Is a UDIF-format read-only zip-compressed disk image (type `UDZO`)" [S4]); none of [S1], [S2], [S3], [S4], [S6], [S7], [S10] or [S22] names APFS, HFS or a file system for the image. Settled only by the first real release, which stops before Publish if any of the three refuses the image; the fallback is `-fs HFS+` for the release image and the layout job together, by a pull request, at the cost of a different file system when the release moves to `diskutil image` (risk 3).

## Notes from planning (6 December 2026)

Planning (`docs/superpowers/plans/2026-12-06-release-disk-image.md`) found six places where this design cannot be built as written. The decisions above stand and no other line of this design changed; the plan carries the right version of each.

1. **Line 203.** `image-signed` reads an `Identifier=` line from `codesign --display --verbose=4`, but no source cited here shows such a line. The coordinator saw it on this Mac (macOS 27.3) on 6 December 2026; the runners' own lines decide before pull request 4 merges. Carried by the plan's Ruling 5, Gate G4 and Tasks 5, 8 and 10.
2. **Line 206.** "Every line the new form prints starts `notarize.sh: disk image: `" cannot hold for the `stapler` output the script relays. Every line the script writes itself carries the prefix; relayed `stapler` output keeps its words and never starts `notarize.sh: `. Carried by Ruling 8 and Task 9.
3. **Line 308 against line 359.** Two new refusals, `Notarize shows a disk image whose app is not the notarized app.` and `verify-publication's disk image checksum is not Notarize's.`, have no row in `docs/releasing.md`'s refusal table, and section 5.2 changes nothing else on that page. The guide's catch-all row ("It stops and tells you.", line 193) applies until the owner decides whether to add the rows; he is asked before pull request 5 merges. Carried by the plan's settled point 1, Gate G7 and Task 18.
4. **Line 308.** "publish: the log shows no disk image checksum" cannot be refused with `verify-publication's disk image checksum is not Notarize's.`: with the one pattern that replaces line 478, a line without the second value matches nothing, so the zip's check, which runs first, refuses with `verify-publication's checksum is not Notarize's.` That test expects the zip's sentence; "publish: the log shows another disk image checksum" keeps the disk image's sentence. Carried by Task 17.
5. **Lines 321 and 323 against lines 385 to 387.** Section 6 marks only pull requests 4 and 5 as guarded, though `make-disk-image.sh` and `release-checks.sh` with its allowlist, which pull requests 2 and 3 change, are guarded files. A pull request that touches a guarded file merges only on the owner's word, so pull requests 2 and 3 do too. Carried by Ruling 17 and Gates G0 and G2.
6. **Line 404.** The layout job runs "or [when] a pull request changes the layout job's script or settings", which needs the pull request's base commit, and no source cited here says where a job reads it. The job runs only when `layout.DS_Store` is absent, and a pull request that remakes the layout moves the committed layout and picture out of the tree. Carried by Ruling 1 and Tasks 4 and 5.

## Notes from building pull request 2 (6 December 2026)

Building `make-disk-image.sh` and `image-built` added the points below to sections 4.1 and 4.2. Each makes a script stricter or its failure clearer; none changes a decision above.

1. **`image-built` refuses an image that is not named for its version.** Section 4.2 has the stage print `image-built: MacMosh-X.Y.Z.dmg passed`, and that line is read later as evidence for a version. An image whose file name is not `MacMosh-<version>.dmg` is refused before any tool runs.
2. **`image-built` also checks below the top level.** Rule 4.1.5 lists `.background/background.tiff` and `.DS_Store`. The stage refuses a `.background` that is a link, is not a folder or holds anything but `background.tiff`, and a `.DS_Store` or picture that is a link. `make-disk-image.sh` makes none of these.
3. **A failed comparison names files and prints none of their contents.** The app is compared with `diff -rq --no-dereference`, and the lists of the two trees' links are compared as well, because the manual does not say how `diff` compares two links.
4. **`make-disk-image.sh` refuses an existing image whatever the case of its ending** (`Other.DMG` too), so it never moves an image it did not write.
5. **Sentences beyond those listed in the plan**, each printed after `make-disk-image.sh: FAILED: ` or `release-checks.sh: FAILED: `:
   - `could not make the folder <out>.`
   - `could not prepare the contents of MacMosh-X.Y.Z.dmg; the failing command's output is above.`
   - `<app> is not a folder.`
   - `the disk image <name> is not named MacMosh-<version>.dmg.`
   - `<image> is not a file.`
   - `.background in <name> is not a folder that holds only background.tiff.`
   - `could not make a folder to attach <name> at.`

## Notes from building pull request 3 (6 December 2026)

Building the layout job's script added the points below to section 7.2, item 1. None changes the look of section 4.1.

1. **The Finder steps follow a published script.** Finder's dictionary [S23] names the properties, not the order that makes Finder keep them. The layout job uses the order of create-dmg's Finder script [S25], in a script of our own: nothing of create-dmg is installed or run. From it: an icon's place is set as `position of item "<name>"` of the disk; the picture as `file ".background:background.tiff"`; `arrangement` is set to `not arranged` before the positions (the dictionary: "the property by which to keep icons arranged" [S23]); and after the positions the window is closed, opened, made 10 points smaller and set back, which create-dmg does under the comment "Force saving of the size" [S25]. The window is then closed, as section 7.2 says.
2. **The job waits for Finder to know the disk.** create-dmg pauses before its Finder script "to workaround occasional "Can’t get disk" (-1728) issues" [S25]. The layout job asks Finder `exists disk "MacMosh"` once a second, for at most 30 seconds.
3. **The window's size.** Section 4.1 gives the content area as 640 by 400 points. Finder's dictionary gives a window's `bounds` as "the boundary rectangle for the window" [S23], and create-dmg's help calls the same numbers the "size of the folder window" [S25]. No source gives the height of the title bar. The job sets the bounds to 640 by 400 and prints what Finder reports back; the pictures of section 7.2 show whether the content area is shorter than the picture, and Gate G2 decides.
4. **The job prints what Finder reports** after the layout: the window's bounds, both positions, the icon size, the arrangement, the view, and whether the toolbar and the status bar show.
5. **Every call that can wait on Finder, on a mount or on the screen has a time limit**, so a call that hangs ends as a failure line of the job. `hdiutil detach` has four tries instead of a limit, and `sw_vers`, `stat`, `cp` and `ls` have none.
6. **`tiffutil` prints one line when it succeeds.** The layout job's first run (macOS 15.8.2, 7 December 2026) printed "2 images written to <folder>/background.tiff." with exit status 0. The manual [S11] says `-cathidpicheck` "will generate warnings" about the size relationship and gives no wording for one, so the job passes exactly that line and stops on anything else.
7. **The committed layout file names GitHub's runner, not a person.** `layout.DS_Store`, which goes into every image, holds a bookmark with the layout job's scratch path under `/Users/runner/work/_temp/`, the name "Macintosh HD" and the scratch disk's volume identifier. They are the runner's, read from the committed file on 7 December 2026 by the stage's review.

## Notes from building pull request 5 (7 December 2026)

Pull request 4 added no notes. Building the last stage added the point below to section 4.2. It makes `image-built` stricter and changes no decision above.

1. **`image-built` compares which of the app's files are executable.** The comparison of names, bytes and links was not written to cover file modes. On GitHub's macOS 15 and macOS 26 runners (run 47925950414, 7 December 2026) the Disk image pictures workflow listed `find . -type f -perm -u+x | LC_ALL=C sort` inside the app on the mounted read-only image and inside the app the image was made from. Both printed the same two lines on both runners, `./Contents/Helpers/macmosh` and `./Contents/MacOS/MacMosh`: modes can be read on the mount, and `ditto` and `hdiutil create` kept them. The comparison was added because of that run, after the file-for-file check, and `image-signed` gains it with the rest of that check. It writes `image-app-executables.txt` and `app-executables.txt` to `--out` and adds two refusals, each after `release-checks.sh: FAILED: `:
   - `<app> holds no executable file.` (an app without one is never right, and two empty lists would be equal without having compared anything)
   - `the app in <image name> does not have the executable files of <app>.`

## 9. Sources

Read on 6 December 2026. Apple's documentation pages were read from their published text; the manual pages and Finder's scripting dictionary are this Mac's (macOS 27.3).

- [S1] Apple, "Notarizing macOS software before distribution": "If there are no issues, the notary service generates a ticket for you to staple to your software; the notary service also publishes that ticket online where Gatekeeper can find it." "When the user first installs or runs your macOS software, the presence of a ticket (either online or attached to the executable) tells Gatekeeper that Apple notarized the software. Gatekeeper then places descriptive information in the initial launch dialog to help the user make an informed choice about whether to launch the app." Among the deliverables you can notarize: "Disk images (UDIF format)". https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- [S2] Apple, "Customizing the notarization workflow": "Alternatively, you can put apps, kernel extensions, and other software in a container, like a disk image, and notarize the container. The notary service accepts disk images (UDIF format), signed flat installer packages, and ZIP archives. It processes nested containers as well, like packages inside a disk image." "The notary service generates a ticket for the top-level file that you specify, as well as for each nested file. For example, if you submit a disk image that contains a signed installer package with an app bundle inside, the notarization service generates tickets for the disk image, installer package, and app bundle." "Always check the log file, even if notarization succeeds, because it might contain warnings that you can fix prior to your next submission." "After notarization completes, the next time any user attempts to run your app on macOS 10.14 or later, Gatekeeper finds the ticket online." "This ensures that Gatekeeper can find the ticket even when a network connection isn't available." "Don't submit corrupted disk images. You can verify the integrity of a disk image by running the `hdiutil` utility". "Avoid heavily compressed disk images." "Limit notarizations to 75 per day." https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
- [S3] Apple, "Resolving common notarization issues", under "Use a valid Developer ID certificate": "When code signing items like Mach-O files, disk images, bundles, apps, command line tools, photos, and so on, sign with a Developer ID Application certificate." https://developer.apple.com/documentation/security/resolving-common-notarization-issues
- [S4] Apple Developer Forums, thread 701581, "Packaging Mac Software for Distribution", by Apple Developer Technical Support (first posted 2022-03-01, revised 2024-02-19): "IMPORTANT Sign your code and each nested container (if the container supports signing). For example, if you ship an app inside an installer package on a disk image, sign the app, then create the installer package, then sign that package, then create the disk image, then sign the disk image." "% hdiutil create -srcFolder SSS -o DDD". "Decide on a code signing identifier for this disk image. If you were signing bundled code, you'd use the bundle ID as the code signing identifier. However, disk images have no bundle ID and thus you must choose a code signing identifier for your image." "% codesign -s III --timestamp -i BBB DDD". "There are various third-party tools that configure a disk image for distribution. For example, the tool might arrange the icons nicely, set a background image, and add a symlink to the Applications folder. If you use such a tool, or create your own tool for this, make sure that the resulting disk image:", followed by two bullets, "Is signed with your Developer ID Application code signing identity" and "Is a UDIF-format read-only zip-compressed disk image (type `UDZO`)". "If you're using nested containers, only notarize the outermost container." "Stapling is recommended but not mandatory. However, if you don't staple a user might find that your product is blocked by Gatekeeper if they try to install or use it while the Mac is offline." https://developer.apple.com/forums/thread/701581
- [S5] Apple Developer Forums, thread 130560, "Testing a Notarised Product", by Apple Developer Technical Support (revised 2024-12-05): "1. Set up a fresh machine, one that's never seen your product before." "2. Download your product in a way that quarantines it (for example, using Safari)." "The process described above is by far the best way to test your Gatekeeper compatibility because it accurately tests how your users run your product." "The reason why you should disable networking in step 3 is to test that you've correctly stapled the notarised ticket on to your product." "Disk image — Run `spctl` like this: % spctl -a -t open -vvv --context context:primary-signature WaffleVarnish.dmg". https://developer.apple.com/forums/thread/130560
- [S6] `man stapler`: "The stapler utility attaches tickets for notarized executables to app bundles, disk images, and packages." "A ticket contains a list of the code signatures for executables within a supported file format." "Stapling does not invalidate the code signature and must be run after an executable or archive has been code-signed and notarized with Developer ID. Code-signing a supported file format invalidates any stapled tickets, so stapler staple must be run again if this occurs." "stapler works only with UDIF disk images, signed "flat" installer packages, and certain code-signed executable bundles such as ".app"." Under BUGS: "The folder containing path must be writable."
- [S7] `man notarytool`: "notarytool submit works only with UDIF disk images, signed "flat" installer packages, and zip files." Its example: "notarytool submit MyDiskImage.dmg -p MyGreatCompany --wait".
- [S8] `man hdiutil`: "For the verbs listed below, diskutil image is the preferred interface." The table's row "create -srcfolder diskutil image create from". Under macOS 27.0: "hdiutil is deprecated. Use diskutil image instead for all disk image operations." `-srcfolder`: "The filesystem type of the image volume will match that of the source as closely as possible unless overridden with -fs." "-fs filesystem where filesystem is one of several options such as HFS+, HFS+J (JHFS+), HFSX, JHFS+X, APFS, FAT32, ExFAT, or UDF." "-format format Specify the final image format. The default when a source is specified is UDZO." "UDZO - UDIF zlib-compressed image". "-volname volname The newly-created filesystem will be named volname." "By default, create -srcfolder attempts to maintain the permissions present in the source directory. It prompts for authentication if it detects an unreadable file, a file owned by someone other than the user creating the image, or a SGID file in a group that the copying user is not in." "hdiutil verify verifies that the blocks stored in a read-only disk image have not changed since it was created." "-readonly force the resulting device to be read-only"; "-nobrowse render any volumes invisible in applications such as the macOS Finder."; "hdiutil defaults to -noautoopen." The manual says nothing about a window's picture or icon positions.
- [S9] `man diskutil`: "Starting with macOS 13.0, the verb "image" can be used to allow attaching disk images"; "Starting with macOS 14.0, disk images can be created and resized." `attach`: "[--readOnly] [--nobrowse]". `create blank`: "filesystemFormat creates a filesystem in the specified format, one of APFS / ExFAT / MS-DOS / None (default: APFS)." `create from`: "source-path should be the source for the disk image to be created from (e.g. disk3 / existing disk image)." Its formats include "UDZO - UDIF read-only zlib-compressed".
- [S10] `man spctl`: "-t, --type Specify which type of assessment is desired: execute to assess code execution, install to assess installation of an installer package, and open to assess the opening of documents." The manual does not mention `--context`.
- [S11] `man tiffutil`: "-cathidpicheck can be used to write an output file conforming to Apple's guidelines for resolution independent bitmap images, and will generate warnings if the supplied images do not have the recommended size relationship. For best results, ensure that the larger file has a filename of the form <basename>@2x.png." "SECURITY NOTE: This version of tiffutil SHOULD NOT be used with untrusted files."
- [S12] `man ditto`: "--qtn Preserve quarantine information. As of Mac OS X 10.5, --qtn is the default."
- [S13] ds_store 1.3.4 documentation: "The format of these files is, sadly, not documented by Apple." "Unfortunately, the only supported way to set many of these things is via Finder itself. You might think that you could drive Finder with AppleScript for this purpose, but this turns out to be unreliable (Finder may not save the changes to the .DS_Store file immediately), and worse still Apple has made changes to the information Finder uses between versions of macOS, such that setting some of these things on newer versions of the macOS Finder will not set them for users of older versions." https://ds-store.readthedocs.io/en/latest/
- [S14] mac_alias documentation: "The format of this structure is not documented, so until recently you would have used macOS APIs to construct and process Alias records." https://mac-alias.readthedocs.io/en/latest/
- [S15] dmgbuild documentation: "Some people have used AppleScript to automate Finder to adjust the appearance, but since Finder saves its .DS_Store files asynchronously, it is hard to guarantee that the changes will actually be saved when you want them to be. It also means that you need a GUI session, with Finder running, in order to build your disk image." "dmgbuild does not rely on Finder; nor does it rely on deprecated APIs (like the Alias Manager functions). Instead, it uses the ds_store and mac_alias Python modules, which know how to construct the relevant data in Python code." https://dmgbuild.readthedocs.io/en/latest/ . Settings: format "ULFO Compressed (lzfse); the default"; "For disk images you intend to distribute over the Internet, you should use one of the compressed formats: 'ULFO', 'ULMO' or 'UDZO'."; file system "Must be either 'HFS+' (the default) or 'APFS'." https://dmgbuild.readthedocs.io/en/latest/settings/ . PyPI's JSON record for dmgbuild: `version` "2.0.0", files uploaded "2026-11-16", `requires_python` ">=3.11", `requires_dist` "ds_store>=1.1.0" and "mac_alias>=2.0.1". https://pypi.org/pypi/dmgbuild/json
- [S16] create-dmg README: "A shell script to build fancy DMGs." "You can install this script using Homebrew". "--skip-jenkins: skip Finder-prettifying AppleScript, useful in Sandbox and non-GUI environments". "--codesign <signature>: codesign the disk image with the specified signature". "--notarize <credentials>: notarize the disk image (waits and staples) with the keychain stored credentials". The page does not mention GitHub Actions or CI. https://github.com/create-dmg/create-dmg
- [S17] appdmg README: "Currently the only supported os is Mac OS X." "Finder can display retina backgrounds if packaged correctly into a `.tiff` file." "`signing-identity` (string, required) - The identity with which to sign the resulting DMG". "By default hidden files will show for users with `com.apple.finder AppleShowAllFiles` set to `TRUE`." Install: `npm install -g appdmg`. https://github.com/LinusU/node-appdmg
- [S18] create-dmg by sindresorhus, README: "It will try to code sign the DMG, but the DMG is still created and fine even if the code signing fails". `--identity`: "Manually set code signing identity (automatic by default)". "This tool is intentionally opinionated and simple." https://github.com/sindresorhus/create-dmg
- [S19] pip, "Secure installs": "It is possible to force the hash checking mode to be enabled, by passing `--require-hashes` command-line option." "Requirements must be pinned (either to a URL, filesystem path or using `==`)." https://pip.pypa.io/en/stable/topics/secure-installs/
- [S20] GitHub, "GitHub-hosted runners": "With the exception of single-CPU runners, each GitHub-hosted runner is a new virtual machine (VM) hosted by GitHub." https://docs.github.com/en/actions/concepts/runners/github-hosted-runners
- [S21] GitHub REST API, releases: "The latest release is the most recent non-prerelease, non-draft release, sorted by the created_at attribute." "Only users with push access will receive listings for draft releases." https://docs.github.com/en/rest/releases/releases
- [S22] Apple, TN3126 "Inside Code Signing: Hashes": "Hashing a code directory results in a code directory hash, or cdhash. This value uniquely identifies the code being signed." "A notarized ticket is a set of cdhash values, signed by the notary service to confirm that it has checked that code for malicious components." Its example of `codesign --display -vvv` output shows the lines "CandidateCDHashFull sha256=…" and "CDHash=…". https://developer.apple.com/documentation/technotes/tn3126-inside-code-signing-hashes
- [S23] Finder's scripting dictionary (`sdef /System/Library/CoreServices/Finder.app`): the class "icon view options" with "icon size" ("the size of icons displayed in the icon view") and "background picture" ("the background picture of the icon view"); a window's "toolbar visible" and "statusbar visible"; an item's "position" ("the position of the item within its parent window (can only be set for an item in a window viewed as icons or buttons)").
- [S24] GitHub, "Events that trigger workflows": for `pull_request`, `GITHUB_SHA` is the "Last merge commit on the `GITHUB_REF` branch" and `GITHUB_REF` the "PR merge branch `refs/pull/PULL_REQUEST_NUMBER/merge`"; for `workflow_dispatch`, "This event will only trigger a workflow run if the workflow file exists on the default branch." https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows
- [S25] create-dmg 1.3.0 (`CDMG_VERSION='1.3.0'`), MIT licence: its Finder script `support/template.applescript` (latest change 1 July 2026) and its shell script `create-dmg`, read from the `master` branch. The Finder script: `tell disk (diskName as string)`, `open`, `tell container window`, `set current view to icon view`, `set toolbar visible to false`, `set statusbar visible to false`, `set the bounds to {theXOrigin, theYOrigin, theBottomRightX, theBottomRightY}`; `set opts to the icon view options of container window`, `set icon size to ICON_SIZE`, `set arrangement to not arranged`; `close`, `open`, "-- Force saving of the size", `delay 1`, the bounds set 10 smaller, `delay 1`, the bounds set back; "--give the finder some time to write the .DS_Store file". The shell script: `set background picture of opts to file ".background:$BACKGROUND_FILE_NAME"`; `set position of item "$2" to {$3, $4}`; "# pause to workaround occasional "Can’t get disk" (-1728) issues" (5 seconds by default); help text "--window-size <width> <height>", "set size of the folder window". https://github.com/create-dmg/create-dmg
- [S26] `man find` (macOS 27.3), `-perm [-|+]mode`: "If the mode is preceded by a dash (“-”), this primary evaluates to true if at least all of the bits in the mode are set in the file's mode bits."
- The repository, read at commit 9daecb8: `Sources/MacMoshKit/Update/ReleaseFeed.swift`, `ReleaseChecker.swift`, `UpdateFeasibility.swift`; `Sources/MacMoshKit/Board/UpdateRows.swift`; `Tests/MacMoshKitTests/ReleaseFeedTests.swift`, `ReleaseCheckerTests.swift`, `Support/UpdateFakes.swift`; both release workflows and `.github/workflows/menu-pictures.yml`; `scripts/sign-app.sh`, `release-checks.sh`, `import-signing.sh`, `notarize.sh`, `release-approve.sh`, `release-tag-gate.sh`, `check.sh`, `ci/drive-menu-bar.sh`; `Tests/MacMoshHostTests/Release*Tests.swift` and `Fixtures/release-approve/`; `README.md`; `marketing/index.html`; `docs/releasing.md`; the look design, the in-app updates design and the release design (`2026-11-27-release-from-github-design.md`).
