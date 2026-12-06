# A styled disk image beside the zip: design

Draft for the owner's approval, 6 December 2026. Issue #246.

## 0. First: an extra file does not hide a release from MacMosh 1.1.0

Every installed MacMosh 1.1.0 reads GitHub's latest release and picks out its files by exact name. `ReleaseFeed.read` keeps only the assets whose `name` is exactly `MacMosh-X.Y.Z.zip` and needs exactly one of them at its exact address (`Sources/MacMoshKit/Update/ReleaseFeed.swift`, lines 81 to 85); when it needs the checksum file it picks that by its exact name `MacMosh-X.Y.Z.zip.sha256` the same way (lines 93 to 97). Every other asset is never looked at. So a release that also holds `MacMosh-X.Y.Z.dmg` and `MacMosh-X.Y.Z.dmg.sha256` is offered to a 1.1.0 copy exactly as a release with the zip alone. The updater has not changed since the `v1.1.0` tag (`git log v1.1.0..HEAD -- Sources/MacMoshKit/Update/` is empty), so this is what the copies in the field run.

Two smaller points, neither a stop:

- The check reads at most 1,000,000 bytes of GitHub's answer (`ReleaseFeed.answerLimit`, line 52; applied in `ReleaseChecker.swift`, line 34). Two more assets add two more entries to that answer. Their size was not measured for this design; section 6 has the builder measure the 1.1.0 answer before the build.
- No test today puts an unrelated asset beside the zip. The closest, `aNullDigestAsksForTheChecksumFile` (`Tests/MacMoshKitTests/ReleaseFeedTests.swift`, lines 103 to 115), shows a second asset read only by its exact name. Section 5 adds one test, and no change to the updater's code.

One more effect on the updater, already designed for: a person who opens MacMosh straight from the disk image's window runs it from a read-only volume. Its Settings then show the existing line `Move MacMosh to Applications to update from here.` (`UpdateFeasibility.swift`, lines 56 and 57; the words in `Sources/MacMoshKit/Board/UpdateRows.swift`, line 36). Nothing new is needed for that case.

## 1. What a person sees

**The download.** The release page lists four files instead of two: `MacMosh-X.Y.Z.dmg`, `MacMosh-X.Y.Z.dmg.sha256`, `MacMosh-X.Y.Z.zip` and `MacMosh-X.Y.Z.zip.sha256`. The README, the landing page and the release notes point to the disk image. The zip stays for the in-app updater and for Homebrew.

**The window.** A person opens the downloaded file. A disk named `MacMosh` appears and its window opens:

- The title is `MacMosh`, the disk's name. It carries no version: the window's layout file is made once on a disk of that name and finds the picture through an Alias record, whose format is not documented [S14], so every release's disk keeps the same name (section 4.1).
- The window's content area is 640 by 400 points. No toolbar, sidebar, path bar or status bar. Icon view, icons at 128 points, Finder's own labels under them.
- MacMosh's icon, the M of lit tiles, sits on the left: its centre 160 points from the left edge and 200 points from the top. The shortcut to Applications sits on the right at the same height, its centre 480 points from the left. Between them is a short arrow drawn in dots.
- The picture behind them is the look's ground, #EFEFF2, with the arrow's dots in the art colour, #9D90D1, and its head in the accent, #6D4FD6 (`docs/superpowers/specs/2026-11-25-look-design.md`, section 5.1). It carries no words and no logo. It is drawn at 640 by 400 pixels and again at 1280 by 800 for Retina screens, the two kept in one TIFF file as Finder expects [S17][S11].
- A disk image's window has one picture. No documentation read for this design says Finder switches it in Dark Mode, or what colour Finder gives the labels over a picture then. The pictures of section 6.2 show the window in both appearances before anything ships (risk 4).

The person drags MacMosh onto Applications, ejects the disk and opens MacMosh from Applications. macOS's first-open dialog is Apple's own: "Gatekeeper then places descriptive information in the initial launch dialog to help the user make an informed choice about whether to launch the app" [S1].

**Every new or changed word** (the exact text is the owner's to approve, question 4; recommendations below):

| Where | Today | Proposed |
|---|---|---|
| Disk name and window title | (none) | `MacMosh` |
| Item names in the window | (none) | `MacMosh.app` (under the name Finder gives an app) and `Applications` |
| Release notes, second paragraph (written by the Notarize job, `macos-release-protected.yml`, line 318) | `Download MacMosh-X.Y.Z.zip, open it, and move MacMosh.app to Applications. To check the download first, put MacMosh-X.Y.Z.zip.sha256 beside it and run: shasum -a 256 -c MacMosh-X.Y.Z.zip.sha256` | `Download MacMosh-X.Y.Z.dmg, open it and drag MacMosh to Applications. To check the download first, put MacMosh-X.Y.Z.dmg.sha256 beside it and run: shasum -a 256 -c MacMosh-X.Y.Z.dmg.sha256` |
| Release notes, first line (line 316) | `MacMosh X.Y.Z for Macs with Apple silicon and macOS 15 or later.` | unchanged |
| README, Install (line 65) | ``Download the zip from the [latest release](…), open it and move `MacMosh.app` to Applications. The app is signed and notarized.`` | ``Download the disk image from the [latest release](…), open it and drag MacMosh to Applications. The app is signed and notarized.`` |
| README, Install (line 69) | ``To check a download first, put the release's `.sha256` file beside the zip and run `shasum -a 256 -c` on that file.`` | ``To check a download first, put the release's `.sha256` file beside it and run `shasum -a 256 -c` on that file.`` |
| Landing page, `marketing/index.html` line 491 | `The release is a zip of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.` | `The release is a disk image of the signed app, notarized by Apple, with a SHA-256 checksum file beside it.` |
| Landing page, line 492 | `Download the zip, open it and move MacMosh.app to Applications. No window opens: look for the M in the menu bar.` | `Download the disk image, open it and drag MacMosh to Applications. No window opens: look for the M in the menu bar.` |
| Homebrew cask (written at lines 321 to 336) | its `url` names the zip | unchanged |
| `docs/releasing.md` | names the zip and "two files" | section 5 lists each change; it is the owner's guide, not public copy |

The notes do not mention the zip. Saying what it is for would be a help sentence for a case the person does not need (the owner's rule on few words); question 4 asks.

The app's own words do not change. The in-app updater's code does not change.

## 2. What is decided, and the questions that are yours

**Decided by the owner on 6 December 2026, not reopened here:** a release publishes a styled disk image (a window with a picture, the app and a shortcut to Applications); the zip stays, with exactly the names `MacMosh-X.Y.Z.zip` and `MacMosh-X.Y.Z.zip.sha256`; the updater's code is not changed; nothing is built before this design is approved; a change to the Sign and Notarize stages and the scripts around them is the owner's to approve.

**Questions for the owner.** Each has a recommendation; none is decided by this design.

> **Q1. How the styled image is made.** (a) A third-party tool in the release workflow; (b) macOS's own tools only, with a layout file and the picture kept in the repository, made once; (c) a script of the project's own that writes the layout file. Section 3.1 lays them out.
>
> **Recommendation: (b).** No third-party code runs in the workflow that holds the signing keys, and nothing new has to be pinned or kept up to date. Its cost is a layout file in a format Apple does not document, made once and remade when the window changes.

> **Q2. The picture.** What section 1 describes: the light ground, a dotted arrow from the app to Applications, no words, 640 by 400 points with a Retina copy.
>
> **Recommendation:** that picture, and the owner sees it in the pictures of section 6.2, in light and dark on macOS 15 and 26, before the pull request that adds it is merged.

> **Q3. The name, the format, a checksum file, and the cask.**
>
> **Recommendation:** `MacMosh-X.Y.Z.dmg`, a read-only zlib-compressed UDIF image (`UDZO`), the format Apple's engineer names [S4]; a `MacMosh-X.Y.Z.dmg.sha256` beside it, in the same form as the zip's, so the same `shasum -a 256 -c` check works and the workflow checks it the same way; the Homebrew cask keeps using the zip, so the tap's file changes in nothing but its version and checksum.

> **Q4. The words.** The proposals of section 1's table, for the release notes, the README and the landing page.
>
> **Recommendation:** as proposed, and no sentence about what the zip is for.

> **Q5. Which release first, and a signed test run first or not.** The hand-started trial was removed on 4 December 2026 (`docs/releasing.md`, section 8), so without one the new signing and notary steps first run in a real release.
>
> **Recommendation:** the next release after the build merges, with no trial. A failure in a new step stops the run before Publish, so nothing is published and installed copies see nothing; the cost is that version number, since a tag is never reused (`docs/releasing.md`, section 5). What can be proven without the keys is proven before: the image's making and look on every pull request (section 6.2) and an ad hoc image at every release's Build (section 4.4). Bringing the trial back is a pull request of its own, which the owner would approve.

> **Q6. Whether the app inside the disk image carries its own stapled ticket.** Section 3.2 lays out the ways.
>
> **Recommendation:** no. The disk image is made and signed in Sign, then notarized and stapled as a whole, as Apple's engineer describes [S4]. The certificate stays in Sign alone and no fourth approval is added. The cost: whether an app dragged out of a stapled image opens while the Mac is offline before Gatekeeper has seen it is not documented (risk 2).

> **Q7. Whether a failure in the disk image's steps also stops the zip.**
>
> **Recommendation:** yes. One release is one run with one set of approvals; a step that may fail without stopping the run would read as a success to `scripts/release-approve.sh`, which reads each step's conclusion (`ReleaseWorkflowTests.swift`, lines 518 to 522, and the rule that no step continues on error).

> **Q8. A new picture workflow.** Section 6.2 adds `.github/workflows/disk-image-pictures.yml`, which holds no secret and runs on pull requests that change the image's files.
>
> **Recommendation:** add it; it is how the owner sees the window before it ships.

## 3. Approaches

### 3.1 How the styled image is made (Q1)

How a disk image's window looks (the picture, where each icon sits, the window's size) lives in a hidden `.DS_Store` file at the top of the disk, and the picture in a hidden folder beside it. Apple documents neither. The library most tools use says so plainly: "The format of these files is, sadly, not documented by Apple", "the only supported way to set many of these things is via Finder itself", and "Apple has made changes to the information Finder uses between versions of macOS" [S13]. The picture is named inside that file by an Alias record, and "The format of this structure is not documented" either [S14]. Apple's own guidance leaves the look to others: "There are various third-party tools that configure a disk image for distribution. For example, the tool might arrange the icons nicely, set a background image, and add a symlink to the Applications folder" [S4]. Apple's manual pages for `hdiutil` and `diskutil` say nothing about a window's look [S8][S9].

What follows for a build that must run unattended on GitHub's runners: whatever writes the layout either drives Finder, which needs a logged-in screen, or writes the undocumented file directly.

| | (a) A third-party tool in the workflow | (b) macOS's own tools, layout made once (recommended) | (c) A script of our own writes the layout |
|---|---|---|---|
| What runs at a release | The tool makes the image each time | `ditto`, `ln`, `tiffutil`, `hdiutil`, `codesign`: Apple's tools only, with the committed layout file and picture | Our script writes `.DS_Store` and the Alias, then `hdiutil` |
| Third-party code beside the keys | Yes, unless split off (below) | None | None |
| Undocumented format | The tool's authors keep up with Finder | A fixed file; remade by hand if Finder changes | We keep up with Finder ourselves |
| Cost to build | Pinning and updating the tool and its language | One session to make the layout once; a picture workflow to prove it | A writer for a binary tree format and Alias records: several hundred lines, over the project's size limit for one change |
| Proven on a runner | dmgbuild says it needs no Finder [S15] | `hdiutil create -srcfolder` is a plain command [S8] | Unknown until written |

**The candidates for (a)**, each from its own page, read on 6 December 2026:

- **dmgbuild** (Python). "dmgbuild does not rely on Finder; nor does it rely on deprecated APIs (like the Alias Manager functions). Instead, it uses the ds_store and mac_alias Python modules" [S15]. Version 2.0.0 was published on PyPI on 16 November 2026; it requires Python 3.11 or later and pulls in `ds_store` and `mac_alias` [S15]. It would be installed with pip in hash-checking mode, where "Requirements must be pinned (either to a URL, filesystem path or using `==`)" and each carries its `--hash=sha256:` [S19]: three packages pinned, plus a pinned Python on the runner. It does not sign or notarize; its pages do not mention either. Its settings default to the HFS+ file system and list `UDZO` among the formats "For disk images you intend to distribute over the Internet" [S15]. It is the one candidate that works headless by design.
- **create-dmg** (shell script, "A shell script to build fancy DMGs"), installed with `brew install create-dmg` or from a release [S16]. It sets the look with AppleScript that drives Finder: its own option `--skip-jenkins` will "skip Finder-prettifying AppleScript, useful in Sandbox and non-GUI environments" [S16], so on a runner without a usable screen it makes a plain image, which is what Q1 rules out. It also offers `--codesign` and `--notarize`, which the release would not use. Pinned by downloading a release and checking its SHA-256.
- **appdmg** (Node), installed with `npm install -g appdmg` [S17]. It writes the layout from a JSON file and can sign: "`signing-identity` (string, required) - The identity with which to sign the resulting DMG" [S17]. Its page shows no release or date. It needs Node and npm on the runner, both pinned.
- **create-dmg by sindresorhus** (Node) is ruled out for the release: "It will try to code sign the DMG, but the DMG is still created and fine even if the code signing fails", with the identity "automatic by default" [S18]. Run while the signing keychain is open, it would sign with the Developer ID on its own initiative. Its page also offers no option for the picture or the layout [S18].

**What running a third-party tool inside the protected workflow means.** In Sign, between `Import the signing certificate` and `Remove the signing keychain` (`macos-release-protected.yml`, lines 161 to 172), the runner's keychain list holds an unlocked keychain whose key `codesign` may use without asking (`scripts/import-signing.sh`, lines 123 to 135: `set-keychain-settings -lut 21600`, `unlock-keychain`, `set-key-partition-list -S apple-tool:,apple:,codesign:`). Any program that runs in that window can sign anything with the owner's Developer ID by calling `codesign`. A tool that only runs before the import or after the removal still runs on the same machine as the keychain's later import; GitHub says "each GitHub-hosted runner is a new virtual machine" [S20], so only a separate job keeps a tool on a different machine. That is possible for (a): a secret-less job makes an unsigned styled image from the signed app, and Sign signs it. It adds a job between Sign and Notarize that needs the signed app first, so Sign would run twice, or the image would be signed in Notarize, which would then hold both the certificate and the notary key.

**The recommendation, (b)**, keeps every program in Sign and Notarize one of Apple's. The layout is made once, on a Mac with a screen: the builder makes a writable image named `MacMosh` with the picture and the two items, sets the window in Finder (View Options: picture, icon size, positions), ejects it and keeps its `.DS_Store`. That needs a person at Finder for about fifteen minutes, or a one-off secret-less GitHub job that drives Finder the way the project's picture workflows already drive the menu bar (`scripts/ci/drive-menu-bar.sh`); the builder tries the job first and asks the owner for his hands only if it fails. The owner's rule against third-party dependencies stands. If the owner prefers (a), dmgbuild is the candidate, run in a secret-less job as just described; this design does not recommend it.

### 3.2 Where the image is signed, and whether the app inside is stapled (Q6)

Apple's engineer gives the order for an app in a disk image: "sign the app, then create the installer package, then sign that package, then create the disk image, then sign the disk image" (the package step does not apply here), and "If you're using nested containers, only notarize the outermost container" [S4]. Apple's documentation says "The notary service generates a ticket for the top-level file that you specify, as well as for each nested file" [S2], and the `stapler` manual says "A ticket contains a list of the code signatures for executables within a supported file format" [S6].

| | What it is | Trade-off |
|---|---|---|
| A. Made and signed in Sign, notarized and stapled in Notarize (recommended) | Sign makes the image from the freshly signed app and signs it before the keychain is removed. Notarize sends it to Apple as a second submission beside today's zip, and staples the image | Apple's engineer's order, step for step [S4]. The certificate stays in Sign and the notary key in Notarize, as today; three approvals, as today. The app inside the image has no ticket of its own (the image does), because it was put in before notarization |
| B. Made from the stapled app, after Notarize | A new job makes the image from the stapled app, signs it, notarizes and staples it | The app inside carries its own ticket. But the new job needs the certificate and the notary key together, and a fourth approval with its own checks in `release-approve.sh`; or Notarize gains the certificate. More of the guarded workflow changes |
| C. Made from the stapled app in Notarize, not signed | Notarize makes the image, notarizes and staples it, with no certificate | No new secret anywhere. But Apple's engineer says the image must be "signed with your Developer ID Application code signing identity" [S4], and Apple's documentation lists disk images among the items to "sign with a Developer ID Application certificate" [S3]. Not recommended |

A single submission (send only the image, then staple the app from the nested ticket) would save one submission per release but changes how the zip's app is notarized, which works today. This design keeps the zip's path exactly as it is and adds the image beside it. Two submissions per release are far below Apple's "Limit notarizations to 75 per day" [S2].

## 4. Rules

### 4.1 The image

1. **Name:** `MacMosh-X.Y.Z.dmg`, with `X.Y.Z` the release's version. Its checksum file is `MacMosh-X.Y.Z.dmg.sha256`, written by `shasum -a 256` in the folder that holds it, so it reads `<64 lower-case hex>  MacMosh-X.Y.Z.dmg` and one newline, as the zip's does.
2. **Format:** UDIF, `UDZO`. Apple's engineer: the image "Is a UDIF-format read-only zip-compressed disk image (type `UDZO`)" [S4]; `hdiutil`: "The default when a source is specified is UDZO" [S8]; Apple: "Avoid heavily compressed disk images" [S2]. Given explicitly with `-format UDZO`.
3. **File system:** `-fs HFS+`, given explicitly so the runner's own disk does not decide ("The filesystem type of the image volume will match that of the source as closely as possible unless overridden with -fs" [S8]). HFS+ is dmgbuild's default for this use [S15]; Apple documents both.
4. **Disk name:** `-volname MacMosh`, never with the version, so every disk looks like the one the layout was made on (section 1; risk 1).
5. **Contents, exactly:** `MacMosh.app` (the signed app, file for file); `Applications`, a symbolic link to `/Applications`; `.background/background.tiff`; `.DS_Store`. Nothing else at the top. If the runner's `hdiutil` adds an entry of its own (such as a `.fseventsd` folder), the builder records the exact list from the first image made on the runner, and the check allows exactly that list.
6. **The committed inputs**, in a new folder `scripts/disk-image/`: `layout.DS_Store` (copied in as `.DS_Store`), `background.png` (640 by 400) and `background@2x.png` (1280 by 800). They sit under `scripts/` on purpose: what is read from there at a release comes from the tagged commit, which passed both CI checks and a pull request, and `scripts/release-approve.sh` holds changes under `scripts/` between the tag and the workflow commit to the same rule (lines 359 to 375).
7. **The picture file** is made at each build with Apple's `tiffutil -cathidpicheck background.png background@2x.png -out background.tiff`, which "can be used to write an output file conforming to Apple's guidelines for resolution independent bitmap images" [S11]. Both inputs are committed files, which matters because "This version of tiffutil SHOULD NOT be used with untrusted files" [S11].

### 4.2 `scripts/make-disk-image.sh` (new; Apple's tools only)

`scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>`

1. Makes a staging folder under `RUNNER_TEMP` (or `TMPDIR`), copies the app in with `ditto`, makes the `Applications` link with `ln -s /Applications`, writes `.background/background.tiff` with `tiffutil` and copies `scripts/disk-image/layout.DS_Store` in as `.DS_Store`. Every file is the runner user's own: `hdiutil create -srcfolder` "prompts for authentication if it detects an unreadable file, a file owned by someone other than the user creating the image" [S8], and nobody answers a prompt on a runner.
2. `hdiutil create -volname MacMosh -srcfolder <staging> -fs HFS+ -format UDZO <out>/MacMosh-X.Y.Z.dmg`.
3. `hdiutil verify` on it: Apple asks "Don't submit corrupted disk images" and gives this command [S2]; it "verifies that the blocks stored in a read-only disk image have not changed since it was created" [S8].
4. Attaches it read-only and hidden from Finder (`hdiutil attach -readonly -nobrowse -noautoopen -mountpoint <a fresh folder>` [S8]), checks the top level against rule 4.1.5, that `Applications` is a link to `/Applications`, and that the app inside has the same files and bytes as the app it was given (`diff -r`), then detaches. Never runs the app.
5. Prints one line: `make-disk-image.sh: made MacMosh-X.Y.Z.dmg`. On any failure: `make-disk-image.sh: FAILED: <what>`, exit 1, and no image is left under its own name.
6. Follows the release scripts' rules: `#!/bin/bash`, `set -euo pipefail`, no tracing, the staging folder moved to the Trash at the end, and no `rm` (`ReleaseScriptRulesTests.swift`, lines 25 to 40).

### 4.3 `scripts/sign-disk-image.sh` (new)

`scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>`

It runs `codesign --force --timestamp --keychain <file> --sign <SHA-1> -i <identifier> <file.dmg>`, Apple's engineer's command with the keychain the Sign job already uses [S4]: "Use the `codesign` command shown below to sign the disk image … `% codesign -s III --timestamp -i BBB DDD`". The identifier is the app's bundle identifier followed by `.dmg`, since "disk images have no bundle ID and thus you must choose a code signing identifier for your image" [S4]. Like `sign-app.sh` with `--keychain`, it requires the identity as a 40-digit SHA-1 and never prints it. It has no ad hoc form. `scripts/sign-app.sh` is not changed, because `scripts/build-app.sh` also calls it.

Signing must come before notarizing and stapling: "Code-signing a supported file format invalidates any stapled tickets", and "Stapling does not invalidate the code signature" [S6].

### 4.4 The order, job by job, and what each job's evidence records

**Release inputs, Build (no secrets).** After `Check the built app`, a new step `Make and check an ad hoc disk image` runs `scripts/make-disk-image.sh` on the ad hoc app into a folder that is not uploaded. A broken layout or a failing `hdiutil` stops the release here, before anything is signed. The hand-off to the protected workflow does not change: still exactly the unsigned zip and its context.

**Authorize, Verify handoff:** unchanged.

**Sign** (holds the certificate). Today's steps, with three new ones:

1. Checkout, download, `Check the handoff`, `Import the signing certificate`, `Sign the helper, then the app`: unchanged.
2. **New** `Make the disk image`: `scripts/make-disk-image.sh --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/signed`. Only Apple's tools and committed files, with the keychain open (section 3.1).
3. **New** `Sign the disk image`: `scripts/sign-disk-image.sh` with the same identity file and keychain as the app's step.
4. `Remove the signing keychain` (`if: always()`): unchanged, and still the last step that the keychain exists for.
5. Today's ten `Check …` steps: unchanged.
6. **New** `Check the disk image`: `scripts/release-checks.sh image-signed --image dist/signed/MacMosh-X.Y.Z.dmg --version … --out dist/checks --identity-sha1-file … --team`, which checks `codesign --verify --strict --verbose=2` on the image, its identifier, its secure timestamp, the certificate that `import-signing.sh` imported, and the team, in the same way the app's checks read `codesign --display` into files that are never printed.
7. `Zip the signed app`: unchanged. `dist/signed` now holds `MacMosh-signed.zip`, `release-context.json` and `MacMosh-X.Y.Z.dmg`, and the artifact `developer-id-app` carries all three (still kept one day, still deleted by the agent's existing rule when a run is stopped).
8. `Write the evidence`: `evidence-sign.json` becomes schema 2 and gains `"signed_disk_image_sha256"`, the SHA-256 of the signed image.

**Notarize** (holds the notary key). Today's steps run first and unchanged, so the zip is made exactly as now. Then:

1. **New** `Check the disk image again`: `release-checks.sh image-signed … --team` on the image from the artifact, as `Check the signed app again` does for the app.
2. **New** `Notarize and staple the disk image`: `scripts/notarize.sh --disk-image dist/signed/MacMosh-X.Y.Z.dmg --out dist/notary-disk-image`, with the same three notary values in its `env:` as `Notarize and staple`. It sends the image (`notarytool submit works only with UDIF disk images, signed "flat" installer packages, and zip files` [S7]), waits up to 30 minutes, requires `Accepted`, downloads Apple's log and checks its `jobId`, its `archiveFilename` (the image's name) and its `sha256` (the image as sent), lists its issues ("Always check the log file, even if notarization succeeds" [S2]), then staples the image and validates the staple with today's retries. The image file must be writable for this [S3]. It decodes and removes the key file exactly as today, and prints lines of its own so a log never confuses the two submissions: `notarize.sh: Apple accepted disk image submission <id>` and `notarize.sh: stapled and validated the disk image <file>`.
3. **New** `Check the disk image`: `scripts/release-checks.sh image --image … --version … --out dist/image-checks`, in this order, stopping at the first failure:
   - `xcrun stapler validate` on the image;
   - Gatekeeper on the image, the way Apple's engineer gives it for a disk image: `spctl -a -t open -vvv --context context:primary-signature <image>` [S5], only its `source=` line printed (Gatekeeper's answer names the certificate's owner);
   - attach it read-only and hidden, check the app inside with `codesign --verify --deep --strict --verbose=2` and `spctl --assess --type execute -vv`, check its version, detach. The app inside carries no ticket of its own (section 3.2); Gatekeeper finds its ticket online [S2], which the runner can reach;
   - then write `MacMosh-X.Y.Z.dmg.sha256` from the stapled image, and print `release-checks.sh: image: the mounted copy passed; MacMosh-X.Y.Z.dmg SHA-256 <hex>`.
   The step copies the image and its `.sha256` into `dist/final`.
4. `Write the notes and the cask`: the notes' second paragraph changes (section 1); the cask does not.
5. `Write the evidence`: `evidence-notarize.json` becomes schema 2 and gains `"disk_image_submission_id"`, `"disk_image_status"`, `"disk_image_stapled": true`, `"disk_image_gatekeeper": "accepted"`, `"disk_image_check": "passed"` and `"disk_image_sha256"` (the stapled image, the file people download). Today's keys stay as they are.

**Verify publication.** `dist/final` must hold exactly seven files: the zip and its `.sha256`, the image and its `.sha256`, `RELEASE_NOTES.md`, `macmosh.rb` and `release-context.json`. Each `.sha256` must name its own file with one SHA-256 on one line, and each file must match it. The hand-off `verified-publish-handoff` holds exactly six: the four assets, the notes and the context. Its last line becomes `verify-publication: four assets, zip SHA-256 <hex>, disk image SHA-256 <hex>`.

**Publish** (the only step that writes). The hand-off must be exactly those six regular files. One `gh release upload` sends the four assets to the draft; the draft's asset list must then be exactly the four, by name and size, and all four, downloaded again, must match the hand-off byte for byte, before the one update that publishes and marks it latest. The "already published from this run" case checks the same four. The markers keep naming the zip's SHA-256, as today. A draft is invisible to the updater, because "The latest release is the most recent non-prerelease, non-draft release" [S21], so the updater never sees a release with some files missing.

**Check the download** (after Publish; no secrets). Today's steps for the zip stay. New steps follow for the image, each a row of the table:

1. `Download the disk image as a user would`: the image and its `.sha256` from the public address, with the same `curl` options.
2. `Check the disk image's checksum`: `shasum -a 256 -c`.
3. `Mark the disk image as downloaded`: the same quarantine placeholder as the zip's step.
4. `Check the disk image's signature`, `Check the disk image's ticket`, `Check Gatekeeper on the disk image`: as in Notarize's check, on the downloaded file.
5. `Open the disk image`: attach read-only, hidden, at a folder of the job's own.
6. `Copy the app out`: `ditto` from the disk to a folder; `ditto` keeps quarantine information by default [S12]. Whether this matches a person's drag in Finder exactly is not documented; the owner's steps in section 6.4 cover the drag.
7. `Check the copied app`: `codesign --verify --deep --strict` and Gatekeeper's `--type execute`. No `stapler validate` here: the app inside is not stapled by design (section 3.2).
8. `Run macmosh --version from the disk image's copy`: must print the release's version.
9. `Close the disk image`: detach, with `if: always()`.

**When a step fails.** Any failure fails its job, and every later job needs it, so nothing is published: not the image and not the zip (Q7). `scripts/release-approve.sh` refuses the next approval on a failed job or `Check …` step, as today. Recovery is as `docs/releasing.md`, section 5 says: a passing fault (Apple's notary service timing out, `stapler`'s network faults) gets one re-run of the producer run; a fault in a script or in the layout files needs a fix and a new version tag.

### 4.5 What each approval's evidence records, and what `release-approve.sh` checks

- **Sign:** unchanged. It is approved before any of the new steps run.
- **Notarize:** the list of Sign's steps that must exist and have succeeded (`scripts/release-approve.sh`, lines 431 to 440) gains `Make the disk image`, `Sign the disk image` and `Check the disk image`. The general rule that every earlier `Check …` step succeeded (lines 377 to 397) would catch a failed `Check the disk image` already; naming the steps also catches one that was renamed or removed.
- **Publish:** from `evidence-notarize`, besides today's checks (lines 442 to 470): `disk_image_status` is `Accepted` with a submission ID in UUID form, `disk_image_stapled` is `true`, `disk_image_gatekeeper` is `accepted`, `disk_image_check` is `passed`, and `disk_image_sha256` is 64 hex digits. From `verified-publish-handoff`, the image's `.sha256` must name that same SHA-256, as the zip's does today (lines 472 to 481). When the artifacts are not listed, the job-log fallback reads the new fixed lines: `notarize.sh: Apple accepted disk image submission <uuid>`, `notarize.sh: stapled and validated the disk image <file>`, `release-checks.sh: image: the mounted copy passed; MacMosh-X.Y.Z.dmg SHA-256 <hex>`, and verify-publication's new line, whose regular expression replaces the one on line 478.
- The approval comment keeps its form.

## 5. What changes, file by file

Nothing here is written until the owner approves. The items marked **guarded** touch the release's Sign or Notarize stages or the scripts that hold or check the keys: they are the owner's to approve with this document.

| File | Change |
|---|---|
| `.github/workflows/macos-release-protected.yml` (**guarded**) | Sign: three new steps and the evidence key (section 4.4). Notarize: three new steps, the notary values in one more step's `env:`, the notes' paragraph, the evidence keys. Verify publication: seven files, six handed on, the new last line. Publish: six-file hand-off, four uploads, four assets checked. Check the download: the new steps and table rows, one more `if: always()` |
| `.github/workflows/macos-release.yml` | Build: `Make and check an ad hoc disk image` |
| `scripts/make-disk-image.sh` (new, **guarded**: it runs in Sign) | Section 4.2 |
| `scripts/sign-disk-image.sh` (new, **guarded**) | Section 4.3 |
| `scripts/notarize.sh` (**guarded**) | A second form, `--disk-image <file> --out <folder>`: send the image, check the log against it, staple and validate the image. The `--zip … --app …` form, its key handling and its lines stay exactly as they are; today it requires a folder for `--app` (lines 66 and 67), which the image is not |
| `scripts/release-checks.sh` (**guarded**) | Two new stages, `image-signed` and `image` (section 4.4). Today's stages take `--app` and require a folder (line 107), so the image needs its own |
| `scripts/release-approve.sh` (**guarded**) | Section 4.5 |
| `scripts/import-signing.sh`, `scripts/sign-app.sh`, `scripts/release-tag-gate.sh` | No change |
| `scripts/release.sh` | No change: the owner's rehearsal on his Mac makes no disk image, so it never mounts anything there |
| `scripts/disk-image/` (new) | `layout.DS_Store`, `background.png`, `background@2x.png` |
| `scripts/check.sh` | `shellcheck` on the two new scripts |
| `scripts/ci/disk-image-pictures.sh` and `.github/workflows/disk-image-pictures.yml` (new) | Section 6.2 |
| `README.md`, `marketing/index.html` | Section 1's words |
| `docs/releasing.md` | The words list gains `hdiutil` and the disk image; section 1 step 5 names the image; section 4's lists of what each approval checks gain the image (lines 166 to 168); "Afterwards" says four files and adds the image to the agent's check on the owner's Mac (line 206); section 5's row on a lost reply says four files (line 219); section 9 gains `make-disk-image.sh: FAILED: …` and the disk image's notarize line |
| `Sources/MacMoshKit/Update/` | No change |
| Tests | Below |

**Tests that pin what changes** (`Tests/MacMoshHostTests/`):

- `ReleaseWorkflowTests.swift`: `signsInTheDesignsOrder` (lines 581 to 608, today's 20 steps), `notarizeRunsInTheDesignsOrder` (lines 629 to 651, today's 12 steps), `checkDownloadProblems` (lines 155 to 186, today's 11 steps and the table's `env`), `designValues` (lines 52 to 61: the notary values in one more step), `stepConditions` (lines 106 to 109: one more `always()`), `theNotesAndTheCaskAreWritten` (lines 654 to 699, the notes' exact text), `theUpdaterFindsWhatAReleasePublishes` (lines 703 to 715, the upload line), `signedArtifactsLastOneDay` (lines 742 to 755, the artifact names; no new name is needed), `everyLogLineTheApprovalReadsIsPrinted` (lines 770 to 817: "two assets", the four-file hand-off, the fifth-file refusal) and `theRulesCatchEachChangeTheReviewFound` where it edits the steps above.
- `ReleasePublishStepTests.swift`: the hand-off, the uploads, the asset list and the no-op case.
- `ReleaseApproveTests.swift` and its fixtures under `Fixtures/release-approve/` (the jobs' step lists, `evidence-notarize`, the Notarize log in `logs/`): the new steps, keys and lines, and one refusal for each new check.
- `ReleaseNotarizeTests.swift`: the new form, its log checks, and that the key file is gone after every run of it too.
- `ReleaseChecksTests.swift`: the two new stages.
- `ReleaseScriptRulesTests.swift`: the two new scripts join `releaseScripts` (lines 4 and 5), and so the shell rules, the secret rules, `noReleaseScriptRunsTheBuiltApp` and `checkLintsEveryReleaseScript`.
- New `ReleaseDiskImageTests.swift` for `make-disk-image.sh` and `sign-disk-image.sh`.
- `Tests/MacMoshKitTests/ReleaseFeedTests.swift`: one new test, a release with the zip, its `.sha256`, `MacMosh-1.1.0.dmg` and `MacMosh-1.1.0.dmg.sha256` is the same offer as the zip alone, with a digest and without. Tests only; the updater's code does not change.
- `ReleaseRunbookTests.swift` needs no change of its own, but fails if `docs/releasing.md` and the scripts disagree.

## 6. Testing

### 6.1 What tests show

- Every script's behaviour with stand-ins for `hdiutil`, `codesign`, `notarytool`, `stapler` and `spctl`, as the release tests already do for the tools that reach out. **No test makes or mounts a disk image on a developer's Mac**: `swift test` runs on the owner's Mac, and the real `hdiutil` runs only on GitHub's runners.
- The workflows' step lists, conditions, secrets and lines, read from the files.
- `release-approve.sh` against recorded replies, including each new refusal.
- That the updater offers a release with the image beside the zip (section 5).
- Before the build: the builder measures the size of GitHub's latest-release answer for 1.1.0 with a GET request and confirms two more asset entries keep it far under 1,000,000 bytes.

### 6.2 What the picture workflow shows (Q8)

`.github/workflows/disk-image-pictures.yml` runs on pull requests that change `scripts/disk-image/**`, `scripts/make-disk-image.sh` or itself, on macOS 15 and 26, with no secret. It builds the app ad hoc, makes the image with the real `make-disk-image.sh`, opens it in Finder, and takes a picture of the window in light and in dark, as the project's other picture workflows take theirs. The owner sees the actual window, including the labels in Dark Mode and whether Finder found the picture on a freshly made disk (risks 1 and 4), before the pull request merges.

### 6.3 What only a real release shows

The image signed with the Developer ID, Apple's acceptance of it, the staple, and Gatekeeper's answer on the public download (in `Check the download`). What no runner shows: a person's browser download, and the offline case. Apple's engineer: "The process described above is by far the best way to test your Gatekeeper compatibility because it accurately tests how your users run your product", on "a fresh machine, one that's never seen your product before", downloaded "in a way that quarantines it (for example, using Safari)" [S5].

### 6.4 What the owner does after the first release with an image

On a Mac where MacMosh can be quit (if the copy on your daily Mac should instead update itself from the app, use another Mac):

1. **Quit MacMosh** from its menu, if it is running. Two copies must never run at once.
2. **In Safari, open the release page** the agent sends you and click `MacMosh-X.Y.Z.dmg`. You should see it in Downloads.
3. **Open it from Downloads.** After a moment a window titled `MacMosh` opens: the light picture, MacMosh on the left, Applications on the right, a dotted arrow between them.
4. **Switch to Dark** (System Settings, Appearance) and look at the window, then switch back. Both names should be readable in both.
5. **Drag MacMosh onto Applications.** If Finder asks about the older copy, choose to replace it.
6. **Eject the MacMosh disk** (the eject button beside it in Finder's sidebar).
7. **Open MacMosh from Applications.** You should see macOS's question about an app downloaded from the internet, naming MacMosh; choose Open. The M appears in the menu bar.
8. **Open MacMosh's Settings.** About shows `Version X.Y.Z`.

Optional, for risk 2: turn Wi-Fi off before step 7, and on after step 8. Apple's engineer tests offline because it shows the ticket was stapled [S5]; it is only meaningful on a Mac that has not opened this version before.

**If something's off**

- No window opens in step 3, or it has no picture: the image is still signed and notarized, so installing works; tell the agent, who reads the picture workflow's last pictures and the layout file.
- A name is unreadable in Dark: tell the agent; the picture changes in a pull request with new pictures for you to see.
- macOS says it cannot check the app for malicious software, or will not open it: do not override it; tell the agent, who reads the release run's `Check the download` table.
- Step 7 fails only with Wi-Fi off: that is risk 2. Turn Wi-Fi on and open it again; tell the agent, and it records the result on issue #246.

## 7. Risks and open points

1. **The layout file is undocumented** [S13][S14]. A future Finder may read it differently, and whether Finder finds the picture through an Alias made on another disk of the same name is not documented. Mitigation: the picture workflow on each change and on two macOS versions; a fault here is cosmetic, since signing, notarization and the checks do not depend on it.
2. **An app dragged out of the image is not stapled itself** (Q6, approach A). Online, "Gatekeeper finds the ticket online" [S2]. Whether the image's stapled ticket, which lists "the code signatures for executables within" it [S6], lets that app open offline after it was copied out is not documented. Apple's engineer warns that without a staple "a user might find that your product is blocked by Gatekeeper if they try to install or use it while the Mac is offline" [S4]. Approach B removes this at the cost of section 3.2.
3. **`hdiutil` is deprecated as of macOS 27.** This Mac's manual: "hdiutil is deprecated. Use diskutil image instead for all disk image operations", and "For the verbs listed below, diskutil image is the preferred interface" [S8]. The release's Sign, Notarize and Check the download jobs run on `macos-15` today, where it is not deprecated. When they move, the successor is `diskutil image`, which can create images "Starting with macOS 14.0" [S9]; but its `create from` names "disk3 / existing disk image" as the source, not a folder [S9], so the successor makes a blank writable image, attaches it, copies in, detaches and converts, which is more steps. This is a follow-up issue, not part of this build.
4. **Labels in Dark Mode** over a light picture: not documented; seen in the picture workflow before shipping.
5. **Hidden items:** a person who shows hidden files sees `.background` and `.DS_Store` in the window. appdmg's page: "By default hidden files will show for users with `com.apple.finder AppleShowAllFiles` set to `TRUE`" [S17]. Accepted.
6. **No trial** (Q5): the new signing and notary steps first run with the real keys in a real release. A failure stops it before Publish and costs a version number.
7. **Gatekeeper's check of an image** uses `--context context:primary-signature`, given by Apple's engineer [S5] and not described in the `spctl` manual on this Mac, which only says `open` assesses "the opening of documents" [S10]. If a later macOS changes it, the check fails, and the release stops (it fails closed). The fix is a pull request.
8. **Two notary submissions per release**, against "Limit notarizations to 75 per day" [S2]: no concern at one release a day.
9. **A `hdiutil` prompt would hang** the step (section 4.2, rule 1). Each new step that runs `hdiutil` gets a `timeout-minutes` of its own.
10. **The feed's size** grows by two asset entries; measured before the build (section 6.1).
11. **Observed, not changed here:** the README's note near the top still says "The first signed release is being prepared", though 1.0.0 and 1.1.0 are out.

## 8. Sources

Read on 6 December 2026. Apple's documentation pages were read from their published text; the manual pages are this Mac's (macOS 27.3).

- [S1] Apple, "Notarizing macOS software before distribution": "If there are no issues, the notary service generates a ticket for you to staple to your software; the notary service also publishes that ticket online where Gatekeeper can find it." "When the user first installs or runs your macOS software, the presence of a ticket (either online or attached to the executable) tells Gatekeeper that Apple notarized the software. Gatekeeper then places descriptive information in the initial launch dialog to help the user make an informed choice about whether to launch the app." Among the deliverables you can notarize: "Disk images (UDIF format)". https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- [S2] Apple, "Customizing the notarization workflow": "Alternatively, you can put apps, kernel extensions, and other software in a container, like a disk image, and notarize the container. The notary service accepts disk images (UDIF format), signed flat installer packages, and ZIP archives. It processes nested containers as well, like packages inside a disk image." "The notary service generates a ticket for the top-level file that you specify, as well as for each nested file." "Always check the log file, even if notarization succeeds, because it might contain warnings that you can fix prior to your next submission." "After notarization completes, the next time any user attempts to run your app on macOS 10.14 or later, Gatekeeper finds the ticket online." "To attach a ticket to your app, bundle, disk image, or flat installer package, use the `stapler` tool". "This ensures that Gatekeeper can find the ticket even when a network connection isn't available." "Don't submit corrupted disk images. You can verify the integrity of a disk image by running the `hdiutil` utility". "Avoid heavily compressed disk images." "Limit notarizations to 75 per day." https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
- [S3] Apple, "Resolving common notarization issues": "When code signing items like Mach-O files, disk images, bundles, apps, command line tools, photos, and so on, sign with a Developer ID Application certificate." "Also, in this case, check to ensure that the disk image or flat installer package you're notarizing is writable so you can attach the ticket to the package with the `stapler` utility." https://developer.apple.com/documentation/security/resolving-common-notarization-issues
- [S4] Apple Developer Forums, thread 701581, "Packaging Mac Software for Distribution", by Apple Developer Technical Support (first posted 2022-03-01, revised 2024-02-19): "IMPORTANT Sign your code and each nested container (if the container supports signing). For example, if you ship an app inside an installer package on a disk image, sign the app, then create the installer package, then sign that package, then create the disk image, then sign the disk image." "% hdiutil create -srcFolder SSS -o DDD". "Decide on a code signing identifier for this disk image. If you were signing bundled code, you'd use the bundle ID as the code signing identifier. However, disk images have no bundle ID and thus you must choose a code signing identifier for your image." "Use the `codesign` command shown below to sign the disk image … % codesign -s III --timestamp -i BBB DDD". "There are various third-party tools that configure a disk image for distribution. For example, the tool might arrange the icons nicely, set a background image, and add a symlink to the Applications folder. If you use such a tool, or create your own tool for this, make sure that the resulting disk image:", followed by two bullets, "Is signed with your Developer ID Application code signing identity" and "Is a UDIF-format read-only zip-compressed disk image (type `UDZO`)". "If you're using nested containers, only notarize the outermost container." "Stapling is recommended but not mandatory. However, if you don't staple a user might find that your product is blocked by Gatekeeper if they try to install or use it while the Mac is offline." https://developer.apple.com/forums/thread/701581
- [S5] Apple Developer Forums, thread 130560, "Testing a Notarised Product", by Apple Developer Technical Support (revised 2024-12-05): "1. Set up a fresh machine, one that's never seen your product before." "2. Download your product in a way that quarantines it (for example, using Safari)." "The process described above is by far the best way to test your Gatekeeper compatibility because it accurately tests how your users run your product." "The reason why you should disable networking in step 3 is to test that you've correctly stapled the notarised ticket on to your product." "Disk image — Run `spctl` like this: % spctl -a -t open -vvv --context context:primary-signature WaffleVarnish.dmg". https://developer.apple.com/forums/thread/130560
- [S6] `man stapler`: "The stapler utility attaches tickets for notarized executables to app bundles, disk images, and packages." "A ticket contains a list of the code signatures for executables within a supported file format." "Stapling does not invalidate the code signature and must be run after an executable or archive has been code-signed and notarized with Developer ID. Code-signing a supported file format invalidates any stapled tickets, so stapler staple must be run again if this occurs." "stapler works only with UDIF disk images, signed "flat" installer packages, and certain code-signed executable bundles such as ".app"."
- [S7] `man notarytool`: "notarytool submit works only with UDIF disk images, signed "flat" installer packages, and zip files." Its example: "To submit a disk image to the notarization service, using previously saved credentials while waiting for response: notarytool submit MyDiskImage.dmg -p MyGreatCompany --wait".
- [S8] `man hdiutil`: "For the verbs listed below, diskutil image is the preferred interface." Under macOS 27.0: "hdiutil is deprecated. Use diskutil image instead for all disk image operations." `-srcfolder`: "The filesystem type of the image volume will match that of the source as closely as possible unless overridden with -fs." "-format format Specify the final image format. The default when a source is specified is UDZO." "UDZO - UDIF zlib-compressed image"; "ULFO - UDIF lzfse-compressed image (OS X 10.11+ only)". "-volname volname The newly-created filesystem will be named volname." "By default, create -srcfolder attempts to maintain the permissions present in the source directory. It prompts for authentication if it detects an unreadable file, a file owned by someone other than the user creating the image, or a SGID file in a group that the copying user is not in." "hdiutil verify verifies that the blocks stored in a read-only disk image have not changed since it was created." "-readonly force the resulting device to be read-only"; "-nobrowse render any volumes invisible in applications such as the macOS Finder."; "hdiutil defaults to -noautoopen." The manual says nothing about a window's picture or icon positions.
- [S9] `man diskutil`: "Starting with macOS 13.0, the verb "image" can be used to allow attaching disk images"; "Starting with macOS 14.0, disk images can be created and resized." `create from`: "Creates a disk image from source (e.g. disk3 or disk image URL)", "source-path should be the source for the disk image to be created from (e.g. disk3 / existing disk image)."
- [S10] `man spctl`: "-t, --type Specify which type of assessment is desired: execute to assess code execution, install to assess installation of an installer package, and open to assess the opening of documents." The manual does not mention `--context`.
- [S11] `man tiffutil`: "-cathidpicheck can be used to write an output file conforming to Apple's guidelines for resolution independent bitmap images, and will generate warnings if the supplied images do not have the recommended size relationship. For best results, ensure that the larger file has a filename of the form <basename>@2x.png." "SECURITY NOTE: This version of tiffutil SHOULD NOT be used with untrusted files."
- [S12] `man ditto`: "--qtn Preserve quarantine information. As of Mac OS X 10.5, --qtn is the default."
- [S13] ds_store 1.3.4 documentation: "The format of these files is, sadly, not documented by Apple." "Unfortunately, the only supported way to set many of these things is via Finder itself. You might think that you could drive Finder with AppleScript for this purpose, but this turns out to be unreliable (Finder may not save the changes to the .DS_Store file immediately), and worse still Apple has made changes to the information Finder uses between versions of macOS, such that setting some of these things on newer versions of the macOS Finder will not set them for users of older versions." https://ds-store.readthedocs.io/en/latest/
- [S14] mac_alias documentation: "The format of this structure is not documented, so until recently you would have used macOS APIs to construct and process Alias records. Sadly, Apple has deprecated the APIs in question in favor of its new "Bookmark" functionality". https://mac-alias.readthedocs.io/en/latest/
- [S15] dmgbuild documentation: "dmgbuild is a command line tool to create macOS disk images (aka .dmg files). While it is possible to create disk images easily enough from the command line tools that ship with macOS, there is no easy way to configure the appearance of the resulting disk image when the user opens it. Some people have used AppleScript to automate Finder to adjust the appearance, but since Finder saves its .DS_Store files asynchronously, it is hard to guarantee that the changes will actually be saved when you want them to be. It also means that you need a GUI session, with Finder running, in order to build your disk image." "dmgbuild does not rely on Finder; nor does it rely on deprecated APIs (like the Alias Manager functions). Instead, it uses the ds_store and mac_alias Python modules, which know how to construct the relevant data in Python code." Settings: "Must be either 'HFS+' (the default) or 'APFS'." "For disk images you intend to distribute over the Internet, you should use one of the compressed formats: 'ULFO', 'ULMO' or 'UDZO'." https://dmgbuild.readthedocs.io/en/latest/ and /settings/. PyPI's record for dmgbuild: version 2.0.0, uploaded 2026-11-16, `requires_python` ">=3.11", requires `ds_store>=1.1.0` and `mac_alias>=2.0.1`. https://pypi.org/project/dmgbuild/
- [S16] create-dmg README: "A shell script to build fancy DMGs." "You can install this script using Homebrew". "--skip-jenkins: skip Finder-prettifying AppleScript, useful in Sandbox and non-GUI environments". "--codesign <signature>: codesign the disk image with the specified signature". "--notarize <credentials>: notarize the disk image (waits and staples) with the keychain stored credentials". https://github.com/create-dmg/create-dmg
- [S17] appdmg README: "Currently the only supported os is Mac OS X." "Finder can display retina backgrounds if packaged correctly into a `.tiff` file." "`signing-identity` (string, required) - The identity with which to sign the resulting DMG". "By default hidden files will show for users with `com.apple.finder AppleShowAllFiles` set to `TRUE`." Install: `npm install -g appdmg`. https://github.com/LinusU/node-appdmg
- [S18] create-dmg by sindresorhus, README: "It will try to code sign the DMG, but the DMG is still created and fine even if the code signing fails". `--identity`: "Manually set code signing identity (automatic by default)". "This tool is intentionally opinionated and simple." https://github.com/sindresorhus/create-dmg
- [S19] pip, "Secure installs": "It is possible to force the hash checking mode to be enabled, by passing `--require-hashes` command-line option." "Requirements must be pinned (either to a URL, filesystem path or using `==`)." https://pip.pypa.io/en/stable/topics/secure-installs/
- [S20] GitHub, "GitHub-hosted runners": "With the exception of single-CPU runners, each GitHub-hosted runner is a new virtual machine (VM) hosted by GitHub." https://docs.github.com/en/actions/concepts/runners/github-hosted-runners
- [S21] GitHub REST API, releases: "The latest release is the most recent non-prerelease, non-draft release, sorted by the created_at attribute." "Only users with push access will receive listings for draft releases." https://docs.github.com/en/rest/releases/releases
- The repository, read at commit 9daecb8: `Sources/MacMoshKit/Update/ReleaseFeed.swift`, `ReleaseChecker.swift`, `UpdateFeasibility.swift`; `Sources/MacMoshKit/Board/UpdateRows.swift`; `Tests/MacMoshKitTests/ReleaseFeedTests.swift`, `ReleaseCheckerTests.swift`, `Support/UpdateFakes.swift`; both release workflows; `scripts/sign-app.sh`, `release-checks.sh`, `import-signing.sh`, `notarize.sh`, `release-approve.sh`, `release-tag-gate.sh`; `Tests/MacMoshHostTests/Release*Tests.swift`; `README.md`; `marketing/index.html`; `docs/releasing.md`; the look design (`2026-11-25-look-design.md`), the in-app updates design and the release design, for form.
