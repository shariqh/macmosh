# Releasing MacMosh

A release of MacMosh is made on GitHub, from a version tag the agent pushes. You set it up once. After that, nothing in a release waits for you, and you never need to be at a Mac for one.

This page has two readers. Sections 1 to 3 and 6 to 9 are for you, the owner. Section 4 is the agent's standing direction: what it does at each release, and what it checks before it approves anything on your account. The design behind it is `docs/superpowers/specs/2026-11-27-release-from-github-design.md`, which you approved on 28 November 2026.

## The words this page uses

- **GitHub Actions** runs a repository's scripts on GitHub's computers. One such script is a **workflow**, made of **jobs**, which are made of **steps**. A **runner** is one of those computers: a fresh Mac or Linux machine that is thrown away after its job.
- An **annotated tag** is a named, dated marker on one commit, such as `v0.2.0`. Pushing one starts a release.
- An **environment** is a named gate on GitHub. Ours is `macos-release`. It holds the secrets, and each job that names it waits for an approval before it starts.
- A **secret** is a value GitHub keeps encrypted and hides in logs. A **variable** is a plain setting, shown in logs.
- An **artifact** is a file one job keeps for a later job.
- `gh` is GitHub's command-line tool. `op` is 1Password's. `base64` turns a file into text, so it can be stored as a secret.
- A **prerelease** is a GitHub release marked as not ready for everyone. GitHub never makes one the latest release, so the app's updater never sees it. mosh builds are published this way (section 11).
- The **SDK version** is the version of Apple's macOS tools an app was built with, and the app records it. macOS draws the app's window frame by it, so a release checks it (issue #203).
- A **disk image** (`.dmg`) is a file that opens as a disk; `diskutil image` makes it. `codesign` signs the app and the disk image. `notarytool` sends each to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app and to the disk image. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app or disk image first opens.
- Our own scripts, all in `scripts/` and all tested:
  - `scripts/release-tag-gate.sh` checks the tag and the commit, and that the zip holds exactly the app's files.
  - `scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy; and the disk image when it is made, signed and notarized.
  - `scripts/import-signing.sh` puts the signing certificate into a throwaway keychain on the runner, and removes it.
  - `scripts/sign-app.sh` signs the command inside the app, then the app.
  - `scripts/make-disk-image.sh` makes the disk image from the signed app and the window's layout in `scripts/disk-image/`.
  - `scripts/sign-disk-image.sh` signs the disk image.
  - `scripts/notarize.sh` sends the app, and then the disk image, to Apple, checks Apple's answer and staples the ticket.
  - `scripts/release-approve.sh` is run by the agent before each approval. It only reads from GitHub, and prints either the approval comment or the reason it refuses.
  - `scripts/release.sh --rehearsal` builds and checks the app on your Mac and sends nothing (section 7).

## 1. What happens when a release is made

1. A pull request that changes the app's version, and with it the landing page's version line (section 10), is merged, and CI passes on that commit. Or you say "release", and the agent makes that pull request.
2. The agent pushes the tag `vX.Y.Z` on that commit. Nothing else starts a release, and only one runs at a time.
3. GitHub builds the app with no secrets, in the workflow "Release inputs" (`.github/workflows/macos-release.yml`). A second, protected workflow, "Notarized release" (`.github/workflows/macos-release-protected.yml`), checks where the build came from, signs it, has Apple notarize it, and checks it the way your Mac would.
4. At each of the three protected stages (Sign, Notarize, Publish) the agent runs `scripts/release-approve.sh`. Only if every check passes does it approve, on your account, writing what it checked into the approval.
5. The last stage publishes the release and marks it latest by itself, with notes it writes. A last job downloads the public zip and disk image as a user would and checks them. The agent then tests the download on your own Mac and tells you it is out.

## 2. What you do once

Four of the five setup steps are already done. The agent made them on 28 November 2026, at your word, and read each back:

- **`main` is protected.** A pull request merges only when it is up to date with `main` and both CI checks, `check (macos-15)` and `check (macos-26)`, have passed. History stays linear.
- **The environment `macos-release` exists.** You are its one required reviewer. Self-review is allowed, administrators cannot bypass it, and only protected branches may use it.
- **Release tags cannot be moved or deleted.** The tag ruleset "Immutable v* release tags" is active.
- **The four variables are in the environment:** `APPLE_DEVELOPER_IDENTITY` (the certificate's name), `APPLE_TEAM_ID`, `APPLE_NOTARY_KEY_ID` and `APPLE_NOTARY_ISSUER_ID`, the same values Agent Inbox's release uses.

What is left is yours: **the three secrets.** They are the certificate file and its password, and the notary key file, the same ones Agent Inbox's release uses. Nothing in these steps shows a value.

| Name | What it is |
|---|---|
| `APPLE_DEVELOPER_ID_P12_BASE64` | the Developer ID certificate and its private key, a `.p12` file, as base64 text |
| `APPLE_DEVELOPER_ID_P12_PASSWORD` | the `.p12` file's password |
| `APPLE_NOTARY_PRIVATE_KEY_BASE64` | the App Store Connect team key, a `.p8` file, as base64 text |

### Which one do I use?

| | From the files | From 1Password |
|---|---|---|
| Use it when | you have the `.p12` and `.p8` files on your Mac | the values are kept as 1Password items |
| Who runs it | you, in your own Terminal | the agent, after you name the items |
| What you do | the steps below | say which items, and unlock 1Password if it asks |

**From the files.** If you no longer have the certificate file, open Keychain Access, select your Developer ID Application certificate under My Certificates, choose File > Export Items, pick the `.p12` format and set a password.

1. Open Terminal and go to your copy of the MacMosh repository (`cd` to its folder). `gh` then knows which repository the secrets are for.
2. Run these two lines, with your own paths in place of the examples:

   ```
   base64 -i ~/path/to/certificate.p12 | gh secret set APPLE_DEVELOPER_ID_P12_BASE64 --env macos-release
   base64 -i ~/path/to/AuthKey.p8 | gh secret set APPLE_NOTARY_PRIVATE_KEY_BASE64 --env macos-release
   ```

   You should see no value printed. `base64` turns each file into text and hands it straight to `gh`.
3. Run this line:

   ```
   gh secret set APPLE_DEVELOPER_ID_P12_PASSWORD --env macos-release
   ```

   It asks "Paste your secret:". Paste the `.p12` password; nothing shows as you paste. Press Return.
4. Check: on GitHub, open the repository's Settings, then Environments, then `macos-release`. You should see the three names, with no values, under Environment secrets.
5. Move the two files into your password manager or to the Trash.
6. Tell the agent it is done.

**From 1Password.** Name the items and tell the agent. It pipes each value into GitHub without printing it, under `set -o pipefail`, and only when the value it read is not empty: `op read -n "op://<vault>/<item>/<field>"` into `gh secret set <NAME> --env macos-release`, with `base64` in between for a file. The `-n` matters: without it `op` adds a newline that would end up inside the certificate.

When the secrets are in, the agent checks their names (never their values) with `gh secret list --env macos-release`.

## 3. What you never do again

You never start a release, approve a stage, publish, write notes, keep a notary login on your Mac, or need to be at a Mac for a release. The notary login saved in your Mac's keychain for the old way, `macmosh-notary`, is no longer used.

You may still approve a stage by hand on the run's page on GitHub (Review deployments, then Approve and deploy), but nothing waits for you.

A release made any other way would not reach people who already have MacMosh: the app's own updater only sees the release that GitHub marks as latest, and this way always marks it.

Two things stay yours:

- When Apple's certificate or the notary key expires or is revoked, you make a new one and set that one secret again (section 6).
- A fix to the app's own code merges by the repository's usual rule.

## 4. The agent's standing direction

This section is the direction the agent follows at every release, whichever agent session does it. The approval comment points here.

**When it pushes the tag.** When a pull request that changes `MacMoshKit.version` is merged and both CI checks succeeded on its merge commit on `main`; or when you say "release" (it then first opens and merges that version pull request); and only once the previous release has finished. It runs, with #N that pull request's number:

- `git tag -a vX.Y.Z -m "MacMosh X.Y.Z (#N)" <commit>`
- `git push origin vX.Y.Z`

The version pull request also changes the release line in `marketing/index.html` to `vX.Y.Z` (section 10); `MarketingPageTests` fails otherwise.

The tag's message must be exactly that: `scripts/release-approve.sh` reads the pull request's number from it, and refuses any other message. The agent never moves, deletes or pushes a tag again.

**Every pull request on `main` is squash-merged.** One of the checks ties each commit on `main` that changes `.github/` or `scripts/` to one merged pull request whose two CI checks passed. A pull request merged any other way puts several commits on `main` for one pull request, and every later approval refuses.

### At each release, step by step

The agent runs these commands in its own copy of the repository, so `gh` knows which repository `{owner}/{repo}` means; `gh` fills both in. Every wait is one loop with a deadline, never an open-ended watch. `<scratch>` is a folder of the agent's own, outside the repository.

1. **Push the tag** with the two lines above, and note the time with `tagged=$(date +%s)`. Every wait below ends 90 minutes after it. GitHub itself lets an approval wait up to 30 days.
2. **Find the producer run**, "Release inputs", for the tag. It can take a minute to appear:

   ```
   gh run list --workflow macos-release.yml --event push --json databaseId,attempt,headBranch,status,conclusion --jq '.[] | select(.headBranch == "vX.Y.Z")'
   ```

   Wait until its `status` is `completed`. If its `conclusion` is not `success`, read why with `gh run view <producer-id> --log-failed`, and recover as section 5 says.
3. **Find the protected run**, "Notarized release". Its title is `release run <producer-id>.<attempt>`:

   ```
   gh run list --workflow macos-release-protected.yml --json databaseId,displayTitle --jq '.[] | select(.displayTitle == "release run <producer-id>.<attempt>") | .databaseId'
   ```

   That number is `<run-id>` below. If no such run appears within 10 minutes of the producer's success, the agent stops and tells you. It never finds the run by its commit (`head_sha`).
4. **Read the workflow commit** that `authorize` recorded, once that job has finished:

   ```
   gh run download <run-id> -n evidence-authorize -D <scratch>/authorize
   sed -n 's/^  "workflow_sha": "\([0-9a-f]\{40\}\)"$/\1/p' <scratch>/authorize/evidence-authorize.json
   ```

   The job's log names the same commit, in the line `release-tag-gate.sh: workflow commit <sha>`.
5. **Make a clean copy of `main` at that commit**, beside the repository, and use it for every check of this run:

   ```
   git fetch origin main
   git worktree add --detach ../macmosh-release-<run-id> <workflow commit>
   ```

6. **Wait for the stage**, checking every 30 seconds:

   ```
   until [ "$(gh api "repos/{owner}/{repo}/actions/runs/<run-id>/pending_deployments" --jq length)" -gt 0 ]; do
     [ "$(date +%s)" -lt $((tagged + 90 * 60)) ] || { echo "release: the deadline passed"; break; }
     sleep 30
   done
   ```

   If the deadline passes, it stops and tells you. If the run ends instead (`gh run view <run-id> --json status,conclusion`), a job failed: it recovers as section 5 says.
7. **Check, then approve or reject.** In the clean copy it runs `scripts/release-approve.sh <run-id> sign` at the first stage, `scripts/release-approve.sh <run-id> notarize` at the second and `scripts/release-approve.sh <run-id> publish` at the third. On exit 0 it approves, as "How it approves" says. On a refusal it does what "What each refusal means" says.
8. **After the last stage** it waits the same way until the run's `status` is `completed`, reads the table of the `check-download` job on the run's summary page, and goes on to "Afterwards". Then it removes the clean copy with `git worktree remove ../macmosh-release-<run-id>`.

**Before every approval**, the script runs from that clean copy of `main` at the run's workflow commit, and names the commit when the checkout is elsewhere. The agent approves only when the script exits 0, and only with the comment the script printed. The script makes only GET requests and confirms:

- exactly one stage waits, in `macos-release`, on a run of `macos-release-protected.yml` started by `workflow_run`, whose title names a successful run of `macos-release.yml` in this repository, with event `push`, branch the tag, and the tag's commit;
- the remote tag is annotated and still names the same tag object and commit, and its message names a merged pull request whose merge commit is that commit, which changed the version, and on which both CI checks passed;
- the commit and the run's workflow commit are on `main`'s first-parent history, and every commit between them that touches `.github/` or `scripts/` came from a merged pull request whose two CI checks passed;
- every earlier job and every step named `Check …` succeeded;
- for Sign: the zip `verify-handoff` checked is the producer's, and its version is the tag's;
- for Notarize: Sign's steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and so did the step that removed the keychain and the steps that made, signed and checked the disk image;
- for Publish: Notarize shows, for the app and for the disk image, Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the copy and a SHA-256, and that the app in the disk image is the notarized app; `verify-publication` shows the same two SHA-256 values; no other release or draft exists for the tag; no higher version is published.

**How it approves.** It reads the environment's ID from the waiting list, then approves:

```
gh api "repos/{owner}/{repo}/actions/runs/<run-id>/pending_deployments" --jq '.[0].environment.id'
gh api --method POST "repos/{owner}/{repo}/actions/runs/<run-id>/pending_deployments" -F "environment_ids[]=<environment id>" -f state=approved -f comment="<the line the script printed>"
```

To reject, it sends the same request with `-f state=rejected` and the refusal as the comment. The comment of an approval has this form:

```
v<version> <Stage>: tag <first 8 of the tag object> -> <first 8 of the commit> unchanged and on main first-parent; succeeded so far: <jobs>. Approved by Claude Code for the owner (standing direction: docs/releasing.md).
```

### What each refusal means

`scripts/release-approve.sh` prints one line, `release-approve.sh: refused: …`. Its start says what the agent does next. Here `…` stands for a value the line names.

| The refusal | What the agent does |
|---|---|
| `this checkout is at …, not the run's workflow commit …` or `this checkout has changes that are not committed` | Not a failure. It makes the clean copy of step 5 again and runs the script again. |
| `could not fetch main from origin.`, `could not read …`, or `run … waits at …, not at …` | GitHub did not answer, or the stage was not waiting yet. It waits a minute and runs the script again, at most three times, then stops and tells you. |
| `… ended …` (a job or a step failed), `Sign's step … ended …`, `Notarize shows no …`, or `verify-publication's checksum is not Notarize's.` | The run failed by itself. It recovers by itself, as below. |
| `a release or draft for … already exists.` or `… is published and higher than …` | It stops and tells you. |
| Any other refusal: about the run, the producer run, the release context, the record of `authorize`, the tag, its pull request, `main`'s history, a change to `.github/` or `scripts/`, or the zip `verify-handoff` checked | It stops and tells you. |

**When it stops and tells you.** When a check about where the build came from fails: the tag moved, the run or its producer is not the expected one, the event or the workflow's path is wrong, an unexpected stage waits, or a workflow change on `main` did not come through a checked pull request. Also when a release or draft already exists for the tag, or a higher version is published. It rejects that stage with the refusal as the comment, deletes the run's signed artifacts (`developer-id-app`, `final-notarized-release`, `verified-publish-handoff`), tells you through Agent Inbox with the run's link, and does nothing more.

**When it recovers by itself.** Any other failure. It rejects the stage, or lets it fail, deletes the run's signed artifacts, recovers as section 5 says, and sends you a report, not a task.

**How it deletes the signed artifacts.** It lists the run's artifacts, deletes each of the three by its ID, then lists them again and expects none of the three:

```
gh api "repos/{owner}/{repo}/actions/runs/<run-id>/artifacts" --jq '.artifacts[] | select(.name == "developer-id-app" or .name == "final-notarized-release" or .name == "verified-publish-handoff") | .id'
gh api --method DELETE "repos/{owner}/{repo}/actions/artifacts/<artifact id>"
```

**Afterwards.** It reads the public release (published, latest, four files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`. It downloads the disk image, checks its checksum, attaches it read-only and hidden with `diskutil image attach --readOnly --nobrowse`, checks its signature, ticket and Gatekeeper's answer, checks that its app is the zip's app, runs that app's `macmosh --version`, and ejects it with `diskutil eject`. For the first release, that is the "done when" of issue #36. Then it updates the Homebrew cask: in the tap `bundlellc/homebrew-tap`, `Casks/macmosh.rb` takes the new `version` and the zip's `sha256` (the release run writes that file as `macmosh.rb` in its `final-notarized-release` artifact), pushed as one commit. The cask keeps its auto_updates true line. Then it sends you one announcement.

**The log look.** After each release it reads both runs' logs, the producer's and the protected one's, for a secret, without printing a log. It saves them to `<scratch>` with `gh run view <run-id> --log > <scratch>/run-<run-id>.log`, then counts, with `grep -c`, the lines that hold `-----BEGIN`, `PRIVATE KEY`, or a run of 200 or more base64 characters (`grep -cE '[A-Za-z0-9+/=]{200,}'`). It also counts the lines that name one of the three secrets or four variables. A secret's name may appear only as a masked env line (`NAME: ***`), and a variable's name only as an env line of a step that uses it or inside a message that is committed in this repository and holds no value. Any other hit means: it tells you which secret to replace and asks before it deletes anything.

## 5. Recovery

### Which one do I use?

| What failed | What the agent does |
|---|---|
| A passing fault: a runner, a time-out at Apple's notary service or stapler, a GitHub error 5xx | Re-runs the producer run once, with `gh run rerun <producer-id>`. That starts a fresh protected run, which it follows from step 3. A second failure stops, and it tells you. |
| A fault in the protected workflow file, in the `authorize` check of `scripts/release-tag-gate.sh`, or in `scripts/release-approve.sh` | These are the only parts a run reads from `main`. A fix pull request, merged by the usual rule, then that one re-run of the producer run. |
| A fault in any other script, in the producer workflow, or in the app's code | Every job after `authorize` runs the scripts of the tagged commit, and a re-run of the producer runs the tag's own workflow, so a fix on `main` never reaches them. A fix and version pull request, merged by the usual rule, then a new tag. A tag is never reused. |
| The reply to Publish's final update was lost (the release may be published) | It reads the release with GET requests: published, marked latest, the four files, and this run's marker as the last line of the notes. If all of that is there, the release is out and it goes on to "Afterwards". If not, it stops and tells you. It never re-runs Publish: `scripts/release-approve.sh` refuses every stage once a release or draft exists for the tag. |

A run can be re-run only within 30 days of its start.

## 6. Renewing the certificate or the notary key

When Apple's Developer ID certificate or the App Store Connect team key expires or is revoked, make a new one, then set that one secret again as in section 2 (for the certificate, its password too). For a new team key, also set its new ID:

```
gh variable set APPLE_NOTARY_KEY_ID --env macos-release
```

It asks for the value. Nothing else changes.

## 7. A rehearsal on your Mac

`scripts/release.sh --rehearsal <version>`, for example `scripts/release.sh --rehearsal 0.2.0`, builds the app on your Mac and checks it with the release's own checks, before anything is tagged:

1. It refuses when the version is not the app's, when `MACMOSH_SIGN_IDENTITY` is empty (the name of your signing certificate, set in your own shell), or when the checkout has uncommitted changes.
2. It moves the last rehearsal of that version to the Trash, then builds and signs the app into `dist/rehearsal/<version>/` with `scripts/build-app.sh`.
3. It runs `scripts/release-checks.sh built`, which prints the SDK version each program records without checking it, then `scripts/release-checks.sh signed`.
4. It makes the zip a release would send to Apple, and ends with `release.sh: rehearsal finished. Nothing was sent to Apple's notary service, and nothing in dist/rehearsal/<version> is a release.`

It sends nothing to Apple's notary service; signing still asks Apple's timestamp server for the time, so it needs the internet. It never tags, pushes or publishes. The files that name the certificate's owner stay in `dist/rehearsal/<version>/`, which git ignores.

## 8. The trial, removed

Until 4 December 2026 the release workflow could also be started by hand on `main`. Such a run was a trial: signed and notarized, never published. Trials were run on 30 November 2026, before the first release, and once more on 4 December 2026 for the in-app updater's proof (issue #231). The hand start and all handling of a trial were then removed at the owner's word. A run that does not come from a pushed tag `vX.Y.Z` is refused before anything is signed: by the protected workflow, by `scripts/release-tag-gate.sh` and by `scripts/release-approve.sh`.

If a signed test build is needed again before a release, the hand start comes back only through a pull request the owner approves.

## 9. If something's off

**Setup:**

- `gh` says the environment does not exist: the name must be exactly `macos-release`.
- `base64` says "No such file": that secret was stored empty. Run the line again with the right path.
- Sign says the certificate or its password is wrong, or Notarize says the key is refused: set that one secret or variable again. The message names it, never its value.

**A run stops.** Each line starts with the words the failed step printed.

- `release-tag-gate.sh: FAILED: …`: the tag, the commit or the zip is not what it should be. A lightweight tag, or a tag whose version is not the app's, needs a new version and tag; the agent does that.
- `release-checks.sh: FAILED: … records sdk …, not 26.x …` in the step `Check the built app`: GitHub's macOS 26 runner now builds with another SDK (issue #203). macOS draws the app's window frame by this record, so a change is a decision: the agent asks you on #203, then a pull request names the new value.
- `release-checks.sh: FAILED: …` anywhere else: the build or its signing went wrong. The agent reads the run and fixes it by a pull request.
- `sign-app.sh: FAILED: …`: `codesign` could not sign the app. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request.
- `make-disk-image.sh: FAILED: …`: the disk image could not be made from the signed app. The agent reads the run and fixes it by a pull request.
- `sign-disk-image.sh: FAILED: …`: `codesign` could not sign the disk image. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request.
- `import-signing.sh: FAILED: … APPLE_… is empty …` or `… did not import …`: a secret or variable is missing or wrong. Set it again (section 2).
- `notarize.sh: FAILED: …` or `notarize.sh: disk image: FAILED: …`: Apple refused, or did not answer in 30 minutes, or the ticket would not staple. What notarytool said is printed above it, with the key's ID and issuer replaced by their names. A passing fault gets one re-run (section 5).
- `publish: FAILED: …`: nothing was published unless the line says the release is kept for a re-run. A release or draft that already exists for the tag, or a higher published version, is a stop the agent reports to you.
- `release-approve.sh: refused: …`: the agent did not approve. It rejects the stage and tells you, or recovers, as section 4 says.

**Other:**

- A secret appears in a log: tell the agent. It deletes the run's logs, and you replace that secret.
- `check-download` shows `absent` for the quarantine flag: this is recorded, not a stop. Gatekeeper's check is the one that stops.

## 10. The landing page

MacMosh's landing page is `marketing/index.html`, one self-contained page built the way Agent Inbox's is. Its pictures are in `marketing/images/`: copies of the four pictures in `docs/images/` and of two sizes of the app icon. Nothing is vendored, so there is no `marketing/vendor/` folder and no manifest.

**The version pull request changes the page too.** The page's release line, `<span class="version">vX.Y.Z</span>` near the top of `marketing/index.html`, holds "v" followed by `MacMoshKit.version`. `MarketingPageTests`, in `Tests/MacMoshKitTests/`, reads both and fails when they differ. So the pull request that changes the version also changes that one line, or CI fails.

**Where it is published.** bundleapps.io publishes the page with a sync that runs every hour and opens a pull request on the site's repository, `bundlellc/bundle-site`. This repository is public, so the sync reads it without a token. On 30 November 2026 that sync was written for Agent Inbox only, so MacMosh needs its own, and two things about it are not settled yet:

- **What it reads.** Agent Inbox's sync follows the newest commit on its `main` branch that touches `marketing/`. MacMosh's page tells people to download the release, so its sync must instead read `marketing/` at the tag of the latest published release: GitHub's "Get the latest release" endpoint, which returns "the most recent non-prerelease, non-draft release" (https://docs.github.com/en/rest/releases/releases#get-the-latest-release). A sync that read `main` or the newest tag could publish the page before its release exists, since the tag comes first and a failed release leaves a tag with no release (section 1). Read this way, the first published release publishes the page for the first time, and a change to the page reaches the site with the next release.
- **What it copies.** Agent Inbox's sync copies `index.html` and the `.js`, `.css` and `LICENSE` files its `vendor/manifest.json` lists. MacMosh's page also needs the `images/` folder beside `index.html`, so its sync must copy that folder too, or the icon and the four pictures are missing.

A host serves `index.html` at an address that ends in `/` or `/index.html`, so that the page's relative paths resolve.

**What the test also checks.** The page loads nothing from another site: no outside script, stylesheet, font, picture or request, and the links a person clicks go only to this repository and to `mailto:admin@bundleapps.io`. Every file it names is under `marketing/`. Its pictures are byte for byte the ones in `docs/images/` and `App/AppIcon.iconset/`, so when a picture in `docs/images/` is taken again, the same pull request copies it into `marketing/images/`. The page holds the contact address and keeps the wording rules.

**Previewing it.** Open `marketing/index.html` in a browser as a file; it needs no server and no build. Like Agent Inbox's page, it is light unless the address ends in `?scoutTheme=dark`, and the appearance button in the footer switches between the two.

## 11. mosh builds

MacMosh can set up mosh on a Mac without Homebrew (issue #261). For that it downloads a build of mosh that this repository publishes on its releases page. This section says how such a build is made and published. "What you do once" and "If something's off" are for you; the rest is the agent's standing direction for every mosh build.

### What a build is

- The workflow "mosh build" (`.github/workflows/mosh-build.yml`) runs our own script `scripts/build-mosh.sh` on GitHub's macOS 15 runner. The script downloads mosh 1.4.0 and the two libraries mosh needs, protobuf 37.0 and abseil 20260817.0. It checks each file against the SHA-256 in `scripts/mosh-sources.sha256` before it unpacks anything.
- It builds the two libraries into the programs themselves (a static build), so the programs need nothing beyond macOS. **CMake** builds the libraries, and **pkg-config** tells mosh's build where they are. Both are common open-source build tools.
- Then it checks the programs with Apple's own tools: `lipo` (which processors a program is for), `otool` (which libraries it loads), `vtool` (which macOS it needs) and `codesign` (its signature). Each program must be for Apple silicon only, load only libraries that come with macOS, need macOS 15.0 and carry an ad-hoc signature: the plain signature Apple's linker adds, with no certificate. `mosh-server --version` must name mosh 1.4.0, and `mosh-client -c` must work. Any failed check stops the run.
- mosh's own tests (`make check`) run too, but their result is only recorded: they need tmux, which GitHub's runner may not have.
- A build the agent starts with the number `<n>` publishes the prerelease `mosh-1.4.0-macmosh.<n>`, titled `mosh 1.4.0 for MacMosh, build <n>`, with these four files:

| What | File | Holds |
|---|---|---|
| The programs | `mosh-1.4.0-macmosh.<n>-macos-arm64.tar.gz` | `mosh-server`, `mosh-client` and `mosh` |
| The licences | `mosh-1.4.0-macmosh.<n>-LICENSES.tar.gz` | `COPYING.mosh` (mosh's licence, GPL version 3), `LICENSE.protobuf`, `LICENSE.abseil` and `SOURCE.txt`, which names the release page as the place of the source |
| The source | `mosh-1.4.0-macmosh.<n>-source.tar.gz` | the three downloaded files as they came, the script, the checksums, the workflow and `BUILD-NOTES.txt`, which says how to build again and records the runner image, the Xcode version and the `make check` result |
| The checksums | `mosh-1.4.0-macmosh.<n>-SHA256SUMS` | a line `file <name> <size> <sha256>` for each archive and `member <name> <size> <sha256>` for each program |

The release's notes are always these three lines, with the number in place of `<n>`:

```
mosh 1.4.0, built by MacMosh's CI for Apple silicon and macOS 15 or later. MacMosh downloads these files itself.
Source: mosh-1.4.0-macmosh.<n>-source.tar.gz, on this page.
mosh is free software under the GNU GPL version 3 or later. The licences are in mosh-1.4.0-macmosh.<n>-LICENSES.tar.gz.
```

A pull request that changes the workflow, the script or the checksums gets a build numbered 0. It runs every check and publishes nothing.

### What you do once

Make the environment `mosh-release`. The workflow's publish job waits in it until someone approves. It holds no secrets. Make it before the first build: GitHub makes a missing environment by itself, with no approval at all, and the publish job then refuses to publish.

1. On GitHub, open the repository's Settings, then Environments, then New environment. Name it `mosh-release` and choose Configure environment. You should see the environment's page, with "Deployment protection rules" near the top.
2. Tick Required reviewers and add yourself. Leave "Prevent self-review" off, because the agent approves on your account, as it does for releases. Choose Save protection rules.
3. Under Deployment branches and tags, choose Protected branches only. Then only `main` can publish.
4. Add no secrets and no variables.
5. Tell the agent it is done. It reads the setting back (step 1 below) and tells you what it saw.

Who may approve is your choice. Another reviewer is added the same way.

The publish job also makes the tag `mosh-1.4.0-macmosh.<n>`. The ruleset "Immutable v* release tags" covers only `v*` tags. Whether your settings let a workflow make a `mosh-*` tag is not known yet; the first build shows it.

### Which one do I use?

| | The agent approves | You approve by hand |
|---|---|---|
| Use it when | always; it is the usual way | you want to look at a build yourself first |
| Who does it | the agent, after the checks of step 6 | you, on the run's page: Review deployments, then Approve and deploy |
| What you do | nothing | read the build job's log, then approve |

### What is never done

- A mosh release, its tag and its files are never deleted, made again or replaced, and no file is added to a published one. The source must stay next to the programs (GPL version 3, section 6d), and MacMosh checks each file it downloads against a SHA-256 it was built with. A new build is always a new number.
- A mosh release is never marked latest. The app's updater reads the latest release and needs a `vX.Y.Z` tag, and the app's own release refuses to publish when the latest release is not one. A mosh release marked latest would stop in-app updates and every MacMosh release.
- Nothing is published from a pull request, from another branch or on a schedule.
- A SHA-256 in `scripts/mosh-sources.sha256` is never changed to fit a download. It changes only by a pull request that names the vendor's published SHA-256.

### At each mosh build, step by step

The agent starts a build when you ask for one, or when an issue's plan calls for one, and only once the pull request that changed what is built has merged. It runs these commands in its own copy of the repository, so `gh` fills in `{owner}/{repo}`. `<scratch>` is a folder of the agent's own, outside the repository.

1. **Check the gate:**

   ```
   gh api "repos/{owner}/{repo}/environments/mosh-release" --jq '[.protection_rules[]? | select((.reviewers // []) | length > 0)] | length'
   ```

   You should see `1`. Any other answer, or "Not Found", means the environment is missing or has no reviewer. The agent then starts nothing and tells you.
2. **Pick the number.** It lists the mosh tags so far:

   ```
   gh api "repos/{owner}/{repo}/git/matching-refs/tags/mosh-1.4.0-macmosh." --jq '.[].ref'
   ```

   `<n>` is one more than the highest number listed, or 1 when none is.
3. **Start the build** on `main`, and note the time:

   ```
   gh workflow run mosh-build.yml --ref main -f build=<n>
   started=$(date +%s)
   ```

   Every wait below ends 3 hours after that.
4. **Find the run.** Its title is `mosh build <n>`:

   ```
   gh run list --workflow mosh-build.yml --event workflow_dispatch --json databaseId,displayTitle,headBranch --jq '.[] | select(.displayTitle == "mosh build <n>" and .headBranch == "main") | .databaseId'
   ```

   That number is `<run-id>` below. If no run appears within 5 minutes, the agent stops and tells you.
5. **Wait for the approval or the end**, checking every 60 seconds:

   ```
   until [ "$(gh api "repos/{owner}/{repo}/actions/runs/<run-id>/pending_deployments" --jq length)" -gt 0 ]; do
     [ "$(gh run view <run-id> --json status --jq .status)" != completed ] || { echo "mosh build: the run ended"; break; }
     [ "$(date +%s)" -lt $((started + 180 * 60)) ] || { echo "mosh build: the deadline passed"; break; }
     sleep 60
   done
   ```

   If the run ended, the build failed: the agent reads why with `gh run view <run-id> --log-failed` and acts as "What each failure means" says. If the deadline passed, it stops and tells you.
6. **Check, then approve or reject.** It downloads the build's files with `gh run download <run-id> -n mosh-build -D <scratch>/mosh-build-<n>` and approves only when all of these hold:
   - `gh run view <run-id> --json event,headBranch,jobs` shows the event `workflow_dispatch`, the branch `main` and a `build` job that succeeded. That job fails at any failed check, so its success means every check passed.
   - The folder holds exactly the four files of `mosh-1.4.0-macmosh.<n>` and `notes.md`.
   - Each archive's size and SHA-256 (`shasum -a 256`) equal its `file` line in the SHA256SUMS file.
   - `tar -tzf` lists exactly `mosh-server`, `mosh-client` and `mosh` in the programs' archive.
   - `notes.md` is the three lines above, with `<n>`.
   - `gh release view mosh-1.4.0-macmosh.<n>` answers "release not found", and step 2's list still has no tag of that number.

   It reads the `make check:` line of `BUILD-NOTES.txt` in the source archive for its report; a failure there is not a stop. Then it approves as section 4's "How it approves" shows, with this comment:

   ```
   mosh-1.4.0-macmosh.<n> Publish: run <run-id> on main, build job succeeded, four files match SHA256SUMS, no release or tag yet. Approved by Claude Code for the owner (standing direction: docs/releasing.md, section 11).
   ```

   When a check fails, it rejects with `-f state=rejected` and the failed check as the comment, and tells you.
7. **Confirm the release.** It waits the same way until the run's `status` is `completed`, then reads:

   ```
   gh release view mosh-1.4.0-macmosh.<n> --json name,isPrerelease,isDraft,assets --jq '[.name, .isPrerelease, .isDraft, (.assets | length)]'
   gh api "repos/{owner}/{repo}/releases/tags/mosh-1.4.0-macmosh.<n>" --jq '.assets[] | [.name, .size, .digest] | @tsv'
   gh api "repos/{owner}/{repo}/releases/latest" --jq .tag_name
   ```

   You should see the title `mosh 1.4.0 for MacMosh, build <n>`, `true`, `false` and `4`; each file's size and `sha256:` digest equal to its line in SHA256SUMS; and a `vX.Y.Z` tag as the latest release, never the mosh tag.
8. **Report.** It sends you one report: the number, the release's address, the four files' SHA-256, the `make check` result and the runner image and Xcode version from `BUILD-NOTES.txt`. Then it moves `<scratch>/mosh-build-<n>` to the Trash.

### What each failure means

The build prints `build-mosh.sh: FAILED: …` and the publish job prints `publish: FAILED: …`. Here `…` stands for a value the line names.

| What the run printed | What it means | What the agent does |
|---|---|---|
| A download: `could not download …` | A passing fault at GitHub or on the network | Re-runs once, as in "Recovery" |
| A checksum: `a source file's SHA-256 is not the one in scripts/mosh-sources.sha256; nothing was unpacked.` | The file a vendor serves is not the one pinned: it changed, or someone tampered with it | Stops and tells you. It never changes the checksum to fit. |
| The build: `… CMake configuration failed.`, `… did not build.`, `… did not install.`, `pkg-config cannot read protobuf …` or `the private folder holds a shared library: …` | The libraries or mosh did not build as they should, often after GitHub changed the runner's tools | Reads the log and fixes it by a pull request, then builds again from step 1 |
| A check: `… is built for …`, `… loads …`, `… minimum macOS is …`, `… platform is …`, `… has no valid signature.`, `… signature is not ad-hoc.`, `mosh-server --version …` or `mosh-client -c failed.` | The programs are not what MacMosh needs, so they are never published | Reads the log and fixes it by a pull request, then builds again from step 1 |
| The packing: `… gzip flags are not 0.`, `… does not hold exactly: …` or `the out folder does not hold exactly …` | The release's files are not in the shape the app reads | Fixes it by a pull request, then builds again |
| The gate: `the mosh-release environment has no required reviewer; nothing was published.` or `could not read the mosh-release environment.` | The environment is missing or open, or the run could not read it | Stops and tells you. Nothing was published. |
| A number in use: `a release or draft for … already exists …` or `the tag … already exists …` | That number is spent | Stops and tells you. The next build takes the next number. |
| The files changed: `the build's files are not …`, `… size is not the one in SHA256SUMS.` or `… SHA-256 is not the one in SHA256SUMS.` | The files the publish job received are not the ones the build wrote | Stops and tells you. Nothing was published. |
| The release is wrong: `… was published as …` or `… is marked latest.` | GitHub made the release, but not as a prerelease with four files that is never latest | Tells you at once and changes nothing |
| GitHub refused the release or its tag | A tag rule in your settings, or a GitHub error | Stops and tells you |

A failed `make check` is not in this table: it is recorded in the build notes and the run goes on.

### Recovery

| What failed | What the agent does |
|---|---|
| A passing fault: a runner, a download or a GitHub error 5xx, before the publish job started | Re-runs the failed jobs once with `gh run rerun <run-id> --failed` and follows the run from step 5. A second failure stops, and it tells you. |
| The script, its checks or the workflow | A fix pull request, merged by the usual rule, then a new build from step 1. The number is free again, since nothing was published. |
| A source file's checksum | Nothing. It tells you, and you decide. |
| The publish job, after GitHub made the release or its tag | That number is spent. The release or tag stays as it is: never deleted, finished by hand or replaced. The next build takes the next number. |
| The agent rejected the publish job | Nothing was published, and the number is free again. |

A run can be re-run only within 30 days of its start.

### Not known before the first build

The first build, issue #261's, settles each of these. A failure there is fixed by a pull request like any other.

- How long a build takes.
- Whether protobuf 37.0 builds statically against abseil 20260817.0 with these settings. Homebrew builds the two together as shared libraries.
- Whether `make check` can run on GitHub's runner.
- Whether the workflow's own token may read the environment's settings.
- Whether your tag rules let the workflow make a `mosh-*` tag.

### If something's off

- The publish job says `the mosh-release environment has no required reviewer`: make `mosh-release` as in "What you do once", then tell the agent. Nothing was published.
- GitHub refused to make the tag `mosh-1.4.0-macmosh.<n>`: a tag rule in Settings, Rules, blocks it. Allow `mosh-*` tags there, or tell the agent you would rather not.
- A mosh release shows as Latest on the releases page: tell the agent at once. In-app updates and MacMosh releases stop until a `vX.Y.Z` release is latest again. Which release is latest is yours to set: edit the newest `vX.Y.Z` release and tick "Set as the latest release".
- The build notes say `make check: failed`: this is recorded, not a stop. The programs passed their own checks.
