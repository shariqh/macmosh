# Releases made on GitHub, from a pushed tag to a published release, as Agent Inbox does

Status: approved by the owner on 2026-11-28 ("Approve; agent does the setup"), with the open points of section 9 as recommended. The scripts and the two workflows are built (pull requests #206 and #208, merged 2026-11-29 and 2026-11-30); no workflow has run yet, and the plan's decision 14 records where the built recovery differs from section 4. At his word the agent made the settings of section 0 the same day, each read back against Agent Inbox's: the rule on `main` (step 1), the environment (step 2), the tag ruleset (step 3) and the four variables (step 5, copied from Agent Inbox's environment through a pipe). One difference from Agent Inbox's `main` is left on purpose: it also requires conversations to be resolved, which step 1 does not list. The three secrets (step 4) wait for his yes to use the items already kept for Agent Inbox's release, which he asked about on 2026-11-29. One addition for the plan, from issue #203: `release-checks.sh built` prints the SDK version the two programs record and stops if it is not the expected one. Written 2026-11-27, rewritten 2026-11-28 after the owner rejected the first design (section 1), then revised the same day after a security reading. Issues: #36 (the release) and #37 (the cask). It replaces how `scripts/release.sh` (merged 2026-11-26) is used, rewrites `docs/releasing.md`, and corrects one sentence of the v1 design (section 7).

## 0. For the owner

**What happens when a release is made**

1. A pull request that changes the app's version is merged and CI passes on that commit (or you say "release", and the agent makes that pull request).
2. The agent pushes the tag `vX.Y.Z` on that commit. Nothing else starts a release, and only one runs at a time.
3. GitHub builds the app with no secrets; a second, protected workflow checks where the build came from, signs it, has Apple notarize it and checks it the way your Mac would.
4. At each of the three protected stages the agent runs a checking script kept in the repository and, only if every check passes, approves on your account, writing what it checked into the approval.
5. The last stage publishes the release and marks it latest by itself, with notes it writes; the agent then tests the public download and tells you it is out.

**What you do once** (about 20 minutes, in a browser and your own Terminal; nothing here shows a value)

1. **Protect `main` as Agent Inbox's is.** On github.com/shariqh/macmosh click Settings, then Branches, then Add classic branch protection rule. Branch name pattern: `main`. Select Require status checks to pass before merging and Require branches to be up to date before merging, search for and select `check (macos-15)` and `check (macos-26)`, select Require linear history, leave Do not allow bypassing the above settings unticked, and click Create. You should see `main` listed under Branch protection rules.
2. **Make the environment, before the workflows are merged.** Settings, Environments, New environment, name it `macos-release`, Configure environment. Select Required reviewers and add yourself; leave Prevent self-review unticked; deselect Allow administrators to bypass configured protection rules; in Deployment branches choose Protected branches only; click Save protection rules. You should see one reviewer and "Protected branches only".
3. **Stop release tags being moved.** Settings, Rulesets, New ruleset, New tag ruleset. Name it `Immutable v* release tags`, set Enforcement status to Active, under Target tags choose Add a target and include the pattern `v*`, under Tag protections select Restrict updates and Restrict deletions (leave Restrict creations off), and click Create.
4. **Put in the three secrets.** Use the certificate file and notary key file you made for Agent Inbox (open point 2). If you no longer have the certificate file, open Keychain Access, select your Developer ID Application certificate under My Certificates, choose File > Export Items, pick the `.p12` format and set a password. Put your own paths in place of the examples:
   ```
   base64 -i ~/path/to/certificate.p12 | gh secret set APPLE_DEVELOPER_ID_P12_BASE64 --env macos-release --repo shariqh/macmosh
   base64 -i ~/path/to/AuthKey.p8 | gh secret set APPLE_NOTARY_PRIVATE_KEY_BASE64 --env macos-release --repo shariqh/macmosh
   gh secret set APPLE_DEVELOPER_ID_P12_PASSWORD --env macos-release --repo shariqh/macmosh
   ```
   The last one asks "Paste your secret:", shows nothing as you paste, and you press Return. You should see the three names, with no values, under Environment secrets. Then move the two files into your password manager or to the Trash.
5. **Put in the four variables.** Run each line; each asks for its value (the same values Agent Inbox has):
   ```
   gh variable set APPLE_DEVELOPER_IDENTITY --env macos-release --repo shariqh/macmosh
   gh variable set APPLE_TEAM_ID --env macos-release --repo shariqh/macmosh
   gh variable set APPLE_NOTARY_KEY_ID --env macos-release --repo shariqh/macmosh
   gh variable set APPLE_NOTARY_ISSUER_ID --env macos-release --repo shariqh/macmosh
   ```
6. **Tell the agent it is done.** It checks the names (never the values) with `gh secret list --env macos-release`, merges the workflows and runs the trial of section 8, which publishes nothing.

**Or, if the values are in your password manager**, name the items and say so; 1Password may ask you to unlock it. The agent then pipes each value into GitHub without printing it, under `set -o pipefail` and only when the value read is not empty: `op read -n "op://<vault>/<item>/<field>"` into `gh secret set <NAME> --env macos-release --repo shariqh/macmosh`, with `base64` in between for a file, and `gh variable set` for the four variables. `-n` matters: without it `op` adds a newline that would end up inside the certificate.

**If something's off**

- `check (macos-15)` is not offered in step 1: CI has not run since the rule page opened; type the name and search again.
- Step 1 was skipped: with no protected branch, Protected branches only lets every branch through. The agent checks that `main` shows as protected before the trial, and stops if not.
- `gh` says the environment does not exist: step 2 was not saved, or the name is not exactly `macos-release`.
- `base64` says "No such file": that secret was stored empty; run the line again with the right path.
- The trial's Sign stage says the certificate or its password is wrong, or Notarize says the key is refused: set that one secret or variable again; the message names it, never its value.
- A secret appears in a log: tell the agent; it deletes the run's logs and you replace that secret.

**What you never do again:** start a release, approve a stage, publish, write notes, keep a notary login on your Mac, or be at a Mac for a release. You may still approve a stage by hand on the run's page (Review deployments, Approve and deploy), but nothing waits for you. Two things stay yours: when Apple's certificate or notary key expires or is revoked, you make a new one and set that one secret again as in step 4; and a fix to the app's own code merges by the repository's usual rule.

**What you approve by approving this document**

1. Releases run from a pushed tag to a published release marked latest, with no step that needs you (section 3).
2. The agent pushes the tag when a version change is merged and CI has passed on it, or when you say "release" (section 4).
3. **An agent approves each of the three protected stages on your GitHub account**, after the checks of section 4 pass in a committed script, and writes them into the approval comment, as Agent Inbox's agent does; **the last stage publishes by itself.** GitHub checks the account, not the person, so the gate is those checks, not a second person: the same as Agent Inbox today.
4. When a release fails, the agent recovers it by itself where section 4 says it may, and otherwise stops and tells you.
5. The one-time setup above, the repository changes of section 7, the trial of section 8, and the open points of section 9 as recommended.

**The words, one line each:** *GitHub Actions* runs a repository's scripts on GitHub's computers; one script is a *workflow*, made of *jobs* made of *steps*. A *runner* is one such computer, a fresh Mac or Linux machine thrown away after its job. An *annotated tag* is a named, dated marker on one commit. An *environment* is a named gate that holds secrets and makes each job naming it wait for an approval. A *secret* is a value GitHub keeps encrypted and hides in logs; a *variable* is a plain setting, shown in logs. An *artifact* is a file one job keeps for a later one. A *ruleset* or *branch protection rule* limits what pushes GitHub accepts. `gh` is GitHub's command-line tool; `op` is 1Password's; `base64` turns a file into text. `codesign` signs, `notarytool` sends the app to Apple's notary service, `stapler` attaches Apple's ticket, and Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app first opens. `scripts/release-approve.sh` is our own helper, new in this design.

## 1. What the owner asked for

On 27 November: "lets do it just like agent inbox." On 28 November, after reading the first design: "why are you recommending the differences? i really wanted releases to be auto and not need much (if any) manual intervention".

The first design kept `scripts/release.sh` whole and, to do so, changed Agent Inbox's shape: a button to start each release, two approvals that only he could give, a rule that agents never approve, and a draft he had to publish by hand. Each of those added a step for him, which is what he did not want; the reasons given (keeping one rehearsed script, a second look before the tag) mattered less than that. This design keeps Agent Inbox's shape and reshapes the scripts instead.

## 2. How Agent Inbox does it

- A pushed `vX.Y.Z` tag starts the producer, "Multi-platform release inputs", with read-only access and no secrets (`.github/workflows/macos-release.yml:1-13`); it has no hand-start, and a test forbids one (`test/macos-release-workflow.test.ts:624-634`).
- When it completes, "Notarized macOS release" starts on `workflow_run`, read from the default branch, one run per commit at a time (`macos-release-protected.yml:1-16`; `docs/macos-release.md:469-471`).
- `authorize` runs only for a successful `push` run of the producer from this repository, checks its workflow ID, reads the context by run ID, and requires the annotated tag on `main`'s first-parent history (`macos-release-protected.yml:24-81`).
- `verify-handoff` re-runs the tag gate, compares its context byte for byte and binds the producer's files by SHA-256 (`:83-202`). `sign-developer-id` imports the certificate into a throwaway keychain and signs (`:204-274`; `scripts/import-apple-signing.sh:66-148`); `notarize-and-finalize` notarizes with the team key in a private file, staples, checks Gatekeeper and writes the notes (`:276-449`; `scripts/notarize-macos.sh:19-60`); `verify-publication` re-checks the exact file list (`:451-508`). Artifacts are kept 7 days (`:196-653`).
- `publish`, the only job that may write, has one step (`:655-1590`): an exact public match ends as a no-op (`:1513-1523`); otherwise a draft whose body is a private marker of run, attempt and source, upload, download and compare, then one update that publishes and marks it latest (`:1531-1590`). Before that update it deletes only its own draft on failure; after it, it keeps the release (`:691-719`; `docs/macos-release.md:1121-1134`).
- Recovery: a fix to the workflow is picked up by re-running the producer run; a fault in the tagged code means a new version and tag (`docs/macos-release.md:1116-1120, 1161-1168`). Its runbook has the operator check the run before approving each stage (`:1088-1090`); its latest release's four approvals are machine-written comments such as "v2.25.2 Sign: tag c8b43e63 -> 6f4c1362 unchanged and on main first-parent; succeeded so far: Authorize trusted release source, Verify handoff." (GitHub's API, 2026-11-28).
- Settings read through GitHub's API on 2026-11-28: the environment has one required reviewer, prevent self-review off, no administrator bypass, protected branches only; `main` is protected with required CI checks, up to date, linear history; a ruleset "Immutable v* release tags" restricts updates and deletions of `refs/tags/v*`. Its guide asks for prevent self-review on (`docs/macos-release.md:674`); this design copies the live setting, since the account that pushes the tag also approves.

| Part | Agent Inbox | MacMosh |
|---|---|---|
| Start | pushed annotated `vX.Y.Z` tag | the same, pushed by the agent; until the first real release, also a hand-started run on `main` that can never publish (reason: the first run must publish nothing, section 8); removed after it |
| Producer | no secrets; Node runtime, Electron thin app, Linux workflows | the same, building the Swift app ad hoc signed from `Package.resolved` only |
| Authorise | as above | the same checks, in bash instead of Node; the kind (release or trial) comes from the event alone |
| Hand-off check | tag gate re-run, context compared, archive tree report and SHA-256 | the same, by the zip's SHA-256 and its listed contents (reason: two binaries; the tree-report tool is Node) |
| Sign | throwaway keychain, `codesign --keychain`, identity and team checked | the same, re-signing the producer's app with `codesign --force` |
| Notarize | app zip, then a DMG with a second import | the app zip only |
| Verify | exact allowlist, evidence, checksums | the same for two files: the zip and its `.sha256` |
| Publish | owned draft, compare, publish and latest, exact-match no-op | the same; it also refuses when a higher version is already published (reason: one older run must never become latest) |
| One at a time | one run per commit | one protected run at a time, the rest queued (the same reason) |
| Approvals | four, by the agent on the owner's account | three, through `scripts/release-approve.sh` (reason: GitHub's API returns no job summaries, and the checks must not depend on which agent session approves); comment says "for the owner" (reason: the comment is public) |
| Environment settings | as read above | the same |
| Secret and variable names | four secrets, five variables | the same names, less the two for the update key |
| Artifacts | 7 days | 7 days unsigned; 1 day signed or notarized, deleted after a refusal (reason: an unpublished signed build should not stay downloadable) |
| Notes | fixed text written in the notarize job | the same opening, then GitHub's generated list of merged pull requests (reason: no other record of changes; open point 5) |
| Rehearsal | `rehearsal-runners.yml`, by hand, tests published DMGs on fresh runners | its idea kept as a `check-download` job, and a trial of the whole path (section 8) |

**Left out because MacMosh has no such part:** Node and npm (`setup-node`, `npm ci`, the Node gates), Electron and its thin app, the DMG and its second notarization, the update manifests, their key and the `sign-update-manifest` job, the Linux and Windows packages, and the universal/Intel release logic.

## 3. The release, stage by stage

**Producer, `.github/workflows/macos-release.yml`, "Release inputs".** On a pushed tag `v*.*.*` (and, until the first real release, on Run workflow from `main`). Default `contents: read`; no environment, no secret; every checkout `persist-credentials: false`; one run per ref, as Agent Inbox's.

1. `validate-tag` (ubuntu-latest): `scripts/release-tag-gate.sh` refuses a ref that is not exactly `refs/tags/vX.Y.Z`, a lightweight tag, a `HEAD`, `GITHUB_SHA` and peeled tag that differ, a version in `Sources/MacMoshKit/MacMoshKit.swift` that differs, and uncommitted changes; it writes `release-context.json` (kind, tag, version, commit, tag object). A trial requires `refs/heads/main`.
2. `build` (macos-26; it was macos-15 until the owner's choice of 2026-11-28 on issue #203, "The newer macOS frame", so the app records the macOS 26 SDK and `release-checks.sh built --sdk 26` checks that): runs the release scripts' tests, `scripts/build-app.sh --adhoc --into dist/release/<version>` with `--force-resolved-versions`, then `scripts/release-checks.sh built`; zips the app with `ditto` and adds its SHA-256 to the context. Artifacts `release-context` and `release-unsigned`, 7 days.

**Protected workflow, `.github/workflows/macos-release-protected.yml`, "Notarized release".** On `workflow_run` of "Release inputs", completed; read from `main`; default `actions: read`, `contents: read`; `run-name: release run <workflow_run.id>.<run_attempt>` (numbers only, so the agent can tie it to its producer run); one concurrency group for the whole workflow with `queue: max` and `cancel-in-progress: false`, so runs wait in turn and none is cancelled.

| Job | Runner | Environment, approval | What it does |
|---|---|---|---|
| `authorize` | ubuntu | none | Runs only for a successful producer run from this repository whose workflow ID is `macos-release.yml`'s. The kind comes from the event alone: `push` of `refs/tags/vX.Y.Z` is a release, `workflow_dispatch` with branch `main` is a trial, anything else stops; it must equal the context's kind. From `github.workflow_sha`: the context is read by exact run ID; for a release, the annotated tag peels to the run's `head_sha` and the version matches; the commit is on `main`'s first-parent history. Outputs the kind. |
| `verify-handoff` | ubuntu | none | Re-runs the tag gate at the commit and compares the context byte for byte; checks the zip's SHA-256 and its exact contents; uploads `protected-handoff`. |
| `sign` | macos-15 | `macos-release`, approval 1 | Steps, in this order and nothing else: import the certificate (`scripts/import-signing.sh`, which records the identity's SHA-1 hash in a private file); sign the helper then the app by that hash (`scripts/sign-app.sh`); remove the keychain (`if: always()`); `release-checks.sh signed`; upload `developer-id-app` (1 day) and `evidence-sign.json`. |
| `notarize` | macos-15 | `macos-release`, approval 2 | Re-runs `signed`; `scripts/notarize.sh` decodes the key into a private file removed on exit, sends the zip, requires Accepted, keeps Apple's log in a file and lists its issues, staples with Agent Inbox's retry and validates; `release-checks.sh notarized` asks Gatekeeper; makes `MacMosh-<version>.zip`; `release-checks.sh download` checks the unpacked copy and writes the `.sha256`; writes `RELEASE_NOTES.md` and the cask text; uploads `final-notarized-release` (1 day) and `evidence-notarize.json`. |
| `verify-publication` | ubuntu | none | Exactly two assets with the right names, the checksum recomputed, the context unchanged, notes not empty; uploads `verified-publish-handoff`. |
| `publish` | ubuntu | `macos-release`, approval 3 | Only when `authorize`'s kind is `release`. `contents: write`, no checkout, no `uses:`, one step, the token only in its `env:`. Agent Inbox's step, less the manifests: an exact public match (marker, files, checksum) ends as a no-op; any other existing release or draft stops without change; a published release with a higher version stops; the remote tag is re-read (annotated, same commit); notes are generated with `previous_tag_name` from `GET /releases/latest` (none for the first release); a draft is created by `tag_name` only, never `target_commitish` (`docs/macos-release.md:1109-1115`), its body a private marker of run ID, attempt, commit and zip SHA-256; upload, download and compare; re-read the tag; then the publication boundary and one update: title, notes with a non-rendering marker, `draft: false`, `make_latest: "true"`. A failure before the boundary deletes only its own draft, matched by marker; after it the release is kept for an exact-match re-run. |
| `check-download` | macos-15 | none | After `publish` (or after `verify-publication` in a trial): fetches the zip and checksum as a user would (the public address, or the trial's artifact), checks the checksum, marks the zip as downloaded (quarantine), unpacks it, runs `codesign --verify`, `stapler validate`, `spctl --assess` and `macmosh --version`, and writes `spctl --status` and a PASS or FAIL table. The only job that runs the built app. |

Amended 2026-12-14 (issue #209): the end of the `publish` row's last sentence ("after it the release is kept for an exact-match re-run") is not what was built. After the boundary the release is kept, but the agent cannot approve a re-run of `publish`: the Publish stage of `scripts/release-approve.sh` refuses with `a release or draft for $tag already exists.` (with the tag in place of `$tag`) when any release or draft has the tag. When the reply to the final update is lost, the agent reads the release back with GET requests instead, as `docs/releasing.md` section 5, "Recovery", says. Plan decision 14 (`docs/superpowers/plans/2026-11-28-release-from-github.md`) records this.

Every later job `needs` every earlier one, so a failed check never reaches publication. Each check is its own step with a fixed name, so its result can be read through the API. Scripts run from the tagged commit; only `authorize` runs from `main`'s copy, as in Agent Inbox.

## 4. The agent's part

**When it pushes the tag.** When a pull request that changes `MacMoshKit.version` is merged and both CI checks succeeded on that merge commit on `main`, or when the owner says "release" (then it first opens and merges that version pull request), and only once the previous release has finished. It runs `git tag -a vX.Y.Z -m "MacMosh X.Y.Z (#N)" <commit>`, where #N is that pull request, and `git push origin vX.Y.Z`. It never moves, deletes or re-pushes a tag.

**How it waits.** One blocking loop per stage on `GET .../actions/runs/{id}/pending_deployments`, checking every 30 seconds, with one deadline: 90 minutes after the tag (Agent Inbox's runs took 16 to 45). GitHub itself lets an approval wait up to 30 days.

**Before every approval** it runs `scripts/release-approve.sh <run-id> <stage>` from `main` checked out at the run's workflow SHA. The script makes only GET requests, compares named fields, and prints either the approval comment or the reason it refuses, exiting non-zero on any mismatch. It confirms, for every stage:

- exactly one waiting environment, `macos-release`, on run `<run-id>` of `macos-release-protected.yml`, event `workflow_run`, whose `display_title` names a producer run of `macos-release.yml` from this repository that succeeded, with event `push`, branch the tag and `head_sha` the tag's commit (a trial: `workflow_dispatch` on `main`);
- the remote tag is annotated, still names the same tag object and commit, and its message names a merged pull request whose merge commit is that commit, which changed the version, and on which both CI checks passed; this works whichever agent session pushed the tag;
- the commit and the run's workflow SHA are on `main`'s first-parent history, and every commit between them that touches `.github/` or `scripts/` came from a merged pull request whose two CI checks passed;
- every earlier job and every named check step succeeded.

Then, for the stage, from the named steps and the evidence files (fixed fields, no names):

- **Sign:** `verify-handoff`'s zip SHA-256 equals the producer's, and the version is the tag's.
- **Notarize:** `sign`'s steps for signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version, identity and team succeeded, and the keychain-removal step succeeded.
- **Publish:** `notarize` shows Accepted with a submission ID, a validated staple, Gatekeeper accepted, the unpacked copy passed and a SHA-256; `verify-publication` shows exactly two assets with that SHA-256; no other release exists for the tag and none with a higher version is published.

It approves with `POST /repos/shariqh/macmosh/actions/runs/{id}/pending_deployments` (`state: approved`, the environment's ID) and the printed comment, such as: `v0.1.0 Sign: tag 1a2b3c4d -> 5e6f7a8b unchanged and on main first-parent; succeeded so far: Authorize trusted release source, Verify handoff. Approved by Claude Code for the owner (standing direction: docs/releasing.md).` A trial's comment starts `trial 5e6f7a8b Sign: on main first-parent`.

**When it stops and tells the owner.** A check about where the build came from fails: the tag moved, the run or its producer is not the expected one, the event or workflow path is wrong, an unexpected stage waits, or a workflow change on `main` did not come through a checked pull request. It rejects that stage with the failed check as the comment, deletes the run's signed artifacts, tells the owner through Agent Inbox with the run's link, and does nothing more.

**When it recovers by itself**, and sends the owner a report, not a task: any other failure, after rejecting or letting the stage fail and deleting the run's signed artifacts. A passing fault (a runner, a notary or stapler time-out, a GitHub 5xx) gets one re-run of the producer run, which starts a fresh protected run (`docs/macos-release.md:1116-1120`); a second failure stops. A fault in `main`'s workflow gets a fix pull request, then that re-run. A fault in the tagged code gets a fix and version pull request, merged by the repository's usual rule, then a new tag (`:1161-1168`). A re-run is possible only within 30 days of the run, and a lost reply to the final update ends, on re-run, as Agent Inbox's exact-match no-op.

Amended 2026-12-14 (issue #209): the end of the last sentence above ("a lost reply to the final update ends, on re-run, as Agent Inbox's exact-match no-op") is not what was built. The publish step has the exact-match no-op, but the Publish stage of `scripts/release-approve.sh` refuses with `a release or draft for $tag already exists.` (with the tag in place of `$tag`) once a release or draft has the tag, so the agent cannot approve a re-run of Publish. When the reply to Publish's final update is lost, the agent reads the release with GET requests (published, marked latest, the four files, and this run's marker as the last line of the notes) and never re-runs Publish, as `docs/releasing.md` section 5, "Recovery", says. Plan decision 14 (`docs/superpowers/plans/2026-11-28-release-from-github.md`) records this.

**Afterwards** it reads the public release (published, latest, two assets, the notes) and the `check-download` table, then downloads the zip on the Air, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`; for the first release that is #36's "done when". Then it sends the owner one announcement.

## 5. Secrets, variables and the environment

All in the environment `macos-release`; none at repository level. Each is named only in the `env:` of the steps that need it.

| Name | Kind | What it is | Read by |
|---|---|---|---|
| `APPLE_DEVELOPER_ID_P12_BASE64` | secret | the Developer ID certificate and private key, base64 | `sign`, import step |
| `APPLE_DEVELOPER_ID_P12_PASSWORD` | secret | the `.p12` file's password | `sign`, import step |
| `APPLE_NOTARY_PRIVATE_KEY_BASE64` | secret | the App Store Connect team key (`.p8`), base64 | `notarize`, the app's and the disk image's notarize steps |
| `APPLE_DEVELOPER_IDENTITY` | variable | the certificate's name | `sign`, import step only (later steps use the hash) |
| `APPLE_TEAM_ID` | variable | the team ID | `sign` import and check steps; `notarize` check steps |
| `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` | variables | the team key's ID and issuer | `notarize`, the app's and the disk image's notarize steps |

Amended by `2026-12-06-release-disk-image-design.md`, section 5.2, when approved.

**What the public log shows.** A variable named in a step's `env:` is printed in clear in that step's log header; a secret shows as `***`. Agent Inbox's public Sign log shows its identity and team ID 11 times each, and its secrets masked (read 2026-11-28, values not printed). So the identity, team ID, key ID and issuer of MacMosh's steps will be public. The identity and team are what any signed copy of the app shows; the key ID and issuer are useless without the `.p8`; with the same certificate and key as Agent Inbox (open point 2) nothing new is shown.

## 6. Safety rules that stay

- Read-only defaults; `contents: write` only in `publish`, which has one step, no checkout and no action. `persist-credentials: false` on every checkout.
- No `${{ github.event.* }}`, `${{ vars.* }}`, `${{ inputs.* }}`, job or step outputs inside a `run:`; each goes through `env:`, as GitHub advises for untrusted input. The producer's files are treated as untrusted, as GitHub advises for `workflow_run`.
- Every action is GitHub's own (`checkout`, `upload-artifact`, `download-artifact`), pinned to a full commit SHA with a version comment; no `actions/cache` in either release workflow; the build uses only the versions in `Package.resolved` (swift-argument-parser, pinned by revision).
- No `pull_request`, `pull_request_target` or fork path reaches a secret: the producer has none, and the protected workflow runs only for a successful producer run from this repository, of the event its kind allows.
- The certificate goes into a throwaway keychain under `RUNNER_TEMP` with a random password, `umask 077`, exactly one identity whose team is `APPLE_TEAM_ID`, the `.p12` deleted at once, the keychain removed in an `if: always()` step straight after signing; no built binary runs in `sign` or `notarize`. The `.p12` password reaches `security import -P` on a command line, as in Agent Inbox (`scripts/import-apple-signing.sh:118-121`), although GitHub advises against it; the runner is thrown away after the job.
- The notary key is decoded into a private file under `RUNNER_TEMP` and removed by an exit trap (after `scripts/notarize-macos.sh:19-37`).
- Nothing printed or uploaded names the owner beyond section 5: `codesign --display`, `spctl` and Apple's log stay in files that are never uploaded; no `set -x`; artifacts name their files exactly; signed and notarized artifacts last 1 day.
- The tag ruleset stops a release tag being moved or deleted; the environment admits only protected branches, with no administrator bypass.

## 7. What changes in the repository

- **Workflows:** `.github/workflows/macos-release.yml` and `macos-release-protected.yml` (new), merged only after steps 1 to 5 of section 0, because a run naming a missing environment creates it unprotected. After the first real release, one agent pull request removes the producer's Run workflow and makes the test forbid it, as Agent Inbox's does.
- **Scripts.** `scripts/build-app.sh` keeps its behaviour; its signing block moves to `scripts/sign-app.sh` (which also takes a keychain and a hash) and build-app calls it. New: `scripts/release-tag-gate.sh`, `scripts/release-checks.sh` (stages `built`, `signed`, `notarized`, `download`), `scripts/import-signing.sh`, `scripts/notarize.sh`, `scripts/release-approve.sh`. `scripts/release.sh` keeps only `--rehearsal`, now build-app plus `release-checks.sh built` and `signed` on the owner's Mac; its full mode goes, as the workflows do that. Every check of `release.sh` stays:

| `release.sh` check | Now in |
|---|---|
| version readable and equal; clean checkout | `release-tag-gate.sh` |
| on `main`, equal to `origin/main` | `authorize`: first-parent of `main` |
| tag not yet on origin | `publish`: no other release for the tag |
| identity set | `import-signing.sh`: exactly one identity, team matches |
| notary login set | `notarize.sh`: key, key ID and issuer set |
| signature, entitlements, hardened runtime, timestamp | `release-checks.sh signed` (plus identity and team, from Agent Inbox) |
| arm64 only, no `/Users/`, no sample menu, version | `release-checks.sh built`, again in `signed` |
| submission ID, finished, log kept, issues listed, Accepted, staple, validate | `notarize.sh` |
| Gatekeeper | `release-checks.sh notarized` |
| zip from the stapled app, unpacked copy, NOT-FOR-RELEASE rename, checksum | `release-checks.sh download` |

- **Tests.** `ReleaseScriptTests` splits by script with the same harness and stand-in tools: one test per refusal and per check, as today; the key file gone after a failure; the key ID, issuer and identity never printed; `release.sh --rehearsal` unchanged in effect; `release-approve.sh` refusing each mismatch of section 4 on recorded API replies. A new workflow test reads both files: the triggers; read-only defaults; one write job with one step and no `uses:`; exactly three jobs name `macos-release`; every `uses:` pinned to 40 hex characters; no `actions/cache`; no `${{ secrets.` outside a step's `env:`; none of the expressions of section 6 in a `run:`; `publish` only on `authorize`'s kind; the order of `sign`'s steps; no built binary run in `sign` or `notarize`; the queued concurrency group. `scripts/check.sh` runs shellcheck on the new scripts.
- **`docs/releasing.md`** rewritten from section 0: the setup, what a release does, the agent's checks and comment (this is where the standing direction lives), recovery, renewal of the certificate and key, and "If something's off".
- **#36:** a comment that releases are made by these workflows from a tag; its "done when" is unchanged. **#37:** the cask text comes from `notarize`.
- **The v1 design, line 575**, becomes: "**Releases** are built, signed, notarized and published by GitHub Actions from a pushed version tag; the certificate and the notary key are secrets in a protected environment (`docs/superpowers/specs/2026-11-27-release-from-github-design.md`). CI only builds and runs tests."

**Later, the Homebrew tap (#37).** A job after `check-download` could render `Casks/macmosh.rb` from the version and the SHA-256 (the text `release.sh` prints today) and commit it to the tap. GitHub's own token cannot write to another repository, so it would need a token or deploy key limited to the tap, kept as a secret in its own environment; making that key is the owner's yes, once. Because `check-download` has already fetched the public URL the cask names, the tap would never point at a broken download.

## 8. The trial before the first real release

Agent Inbox's `rehearsal-runners.yml` is started by hand, reads only (`:9-22`), records the runner's state including `spctl --status` (`:64-91`), installs the published app on fresh runners as a user would (`:106-127`) and ends in one PASS or FAIL table that gates a release (`:170-263`). The idea carries over; what MacMosh must also prove, the secrets, signing and notarizing, needs the protected path itself.

1. With the setup done and the workflows merged, the agent clicks Run workflow on "Release inputs" on `main`. The protected run goes through `authorize` (trial), `verify-handoff`, `sign` and `notarize`, each stage approved through the script with a trial comment, then `verify-publication` and `check-download` from the artifact. There is no `publish` job, tag or release; sending a build to Apple publishes nothing.
2. The agent reads every log for any secret and for anything beyond section 5; records `spctl --status` and the times; tests the trial zip on the Air; then deletes the run's artifacts.
3. If anything is wrong it is fixed by a pull request and the trial runs again. When it passes, the next version pull request is the first real release; its tag gate, the release kind of `authorize` and `publish` are the parts the trial did not run.

## 9. Unproven until a run shows it, and open points

**Unproven:** that `workflow_run` starts after a hand-started producer run (GitHub's page does not say; if not, the builder asks before changing the trial); that Gatekeeper is on in the macos-15 image; what `notarytool`, `stapler` and Apple's log print; that re-signing an ad hoc signed app with `--force` passes every check; that a job's evidence file can be listed through the API while its run waits for the next approval (if not, the script reads the named steps and the job log); that `op read` of a file attachment works through a pipe (the page shows `--out-file`).

**Open points**, each with a recommendation; **(owner)** marks his.

1. **A workflow that tags a version bump by itself.** It would remove the agent from starting a release, but a tag pushed with GitHub's own token starts no workflow, so it needs a new credential that can push tags, and the three approvals still need the agent. Recommended: not now; the agent tags.
2. **(owner) The same certificate and notary key as Agent Inbox.** Recommended: yes, the fewest steps, and nothing new in public logs (section 5). If the `.p8` file is gone (Apple offers it once), make a team key for MacMosh with the Developer role and use its ID.
3. **(owner) Protecting `main` with required checks and up-to-date branches**, as Agent Inbox's. Recommended: yes; the other way, Selected branches `main` in the environment, leaves `main` unprotected.
4. **(owner) Immutable releases and "Require actions to be pinned to a full-length commit SHA"** are off in Agent Inbox. Immutable releases would cost nothing in this flow, since files go to a draft first and the lock applies at publication; without them a published release's files can still be replaced by anyone with write access. Recommended: leave both as Agent Inbox's now, and turn both on for both repositories together.
5. **Generated notes under the fixed opening.** Recommended: yes; the first release, with no earlier one, gets the opening and a link to the history only.
6. **`check-download` after publication.** Recommended: keep; it costs nothing and catches a broken download before the agent's own test.

## 10. Sources

GitHub, read 2026-11-27 or 2026-11-28:

- `workflow_run`: "This event will only trigger a workflow run if the workflow file exists on the default branch"; `GITHUB_REF` is the "Default branch"; "Running untrusted code on the `workflow_run` trigger may lead to security vulnerabilities." Push: "Events will not be created for tags when more than three tags are pushed at once." https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows
- Environments: "Protected branches only: Only branches with branch protection rules enabled can deploy to the environment. If no branch protection rules are defined for any branch in the repository, then all branches can deploy."; "Secrets stored in an environment are only available to workflow jobs that reference the environment." https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments ; setup: "Select **Required reviewers**", "Deselect **Allow administrators to bypass configured protection rules**", "Running a workflow that references an environment that does not exist will create an environment with the referenced name." https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments
- Approvals by API: `POST /repos/{owner}/{repo}/actions/runs/{run_id}/pending_deployments`, "Approve or reject pending deployments that are waiting on approval by a required reviewer"; "Required reviewers with read access to the repository contents and deployments can use this endpoint"; the run object has `display_title` and `head_branch`. https://docs.github.com/en/rest/actions/workflow-runs ; by hand: "Review deployments", "Approve and deploy". https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments . The owner's `gh` login carries the `repo` scope (GitHub's response header, read 2026-11-28 by the security reader). Jobs: each step has `name`, `status` and `conclusion`; no endpoint on the page returns a job summary or job outputs (not found). https://docs.github.com/en/rest/actions/workflow-jobs . Artifacts: "Anyone with read access to the repository can use this endpoint." https://docs.github.com/en/rest/actions/artifacts
- Limits: "A workflow may wait for up to 30 days on environment approvals"; a run's 35 days include "time spent on waiting and approval". https://docs.github.com/en/actions/reference/limits ; concurrency: "`single` (default): ... any existing `pending` job or workflow run in the same group is canceled and replaced"; "`max`: Up to 100 jobs or workflow runs can be `pending` in the concurrency group"; "`queue: max` cannot be combined with `cancel-in-progress: true`". https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency ; re-runs: possible "up to 30 days after its initial run"; "The workflow will also use the same `GITHUB_SHA` (commit SHA) and `GITHUB_REF` (git ref) of the original event". https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs ; `run-name` "can reference the `github` and `inputs` contexts". https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax
- Secure use: "set the value of the expression to an intermediate environment variable"; "Workflows triggered on `workflow_run` should treat artifacts uploaded from other workflows with caution"; "Avoid passing secrets between processes from the command line, whenever possible." https://docs.github.com/en/actions/reference/security/secure-use ; tokens: "events triggered by the `GITHUB_TOKEN` will not create a new workflow run". https://docs.github.com/en/actions/concepts/security/github_token
- Branch protection: "click **Add classic branch protection rule**", "Select **Require status checks to pass before merging**", "select **Require linear history**", "Click **Create**." https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/managing-a-branch-protection-rule ; tag rulesets: "Click **New tag ruleset**"; "Restrict updates": "only users with bypass permissions can push to branches or tags whose name matches the pattern". https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets
- Releases: `POST /repos/{owner}/{repo}/releases/generate-notes` with `previous_tag_name`; `GET /repos/{owner}/{repo}/releases/latest`, "the most recent non-prerelease, non-draft release"; `make_latest`: "Drafts and prereleases cannot be set as latest." https://docs.github.com/en/rest/releases/releases ; generate-notes and the approval endpoint need "write" (Contents and Deployments). https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps ; immutable releases: "Release assets cannot be modified or deleted", made by "1. Create the release as a draft." https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases
- `gh secret set --help` (gh 2.105.0): "-b, --body string   The value for the secret (reads from standard input if not specified)"; its source trims piped input with `bytes.TrimRight(body, "\r\n")` and prompts with `Password("Paste your secret:")`. https://raw.githubusercontent.com/cli/cli/trunk/pkg/cmd/secret/set/set.go . Runner image: "macOS 15 Arm64 | arm64 | `macos-15`" https://github.com/actions/runner-images/blob/main/README.md Read-only GitHub API, 2026-11-28: the Agent Inbox settings of section 2; Agent Inbox's run 45894709341 Sign log (counts only); for MacMosh: `main` not protected, no rulesets, immutable releases off, `sha_pinning_required: false`, default workflow permissions read.

Apple and others:

- `notarytool submit --help` (1.1.4): "-k, --key <key> App Store Connect API key. File system path to the private key", "-i, --issuer <issuer> ... Required for Team API Keys." `man codesign`: "-f, --force When signing, causes codesign to replace any existing signature on the path(s) given." `swift package --help`: "--force-resolved-versions ... Only use versions from the Package.resolved file and fail resolution if it is out-of-date." Team keys: "The private key is available for download a single time". https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api ; Keychain Access: "Choose File > Export Items", "choose a file type", "Enter a password." https://support.apple.com/guide/keychain-access/import-and-export-keychain-items-kyca35961/mac 1Password: "-n, --no-newline Do not print a new line after the secret."; "-o, --out-file string Write the secret to a file instead of stdout." https://www.1password.dev/cli/reference/commands/read/

The agent-inbox repository: the file and line cited at each point of section 2, plus `.github/workflows/rehearsal-runners.yml:9-263` (section 8), `macos-release-protected.yml:400-439` (its notes) and `docs/macos-release.md:670-699` (its one-time setup and names).
