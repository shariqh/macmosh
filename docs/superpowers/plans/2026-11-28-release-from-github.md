# Releases made on GitHub: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pushed annotated tag `vX.Y.Z` runs on GitHub to a published, notarized release marked latest, with no step that needs the owner: a producer workflow with no secrets builds the app, a protected workflow checks where the build came from, signs it, has Apple notarize it, checks it as a Mac would and publishes it; before each of its three protected stages the agent runs a committed checking script that prints the approval comment or the reason it refuses. `scripts/release.sh` keeps only `--rehearsal`. `docs/releasing.md` becomes the owner's page and the agent's standing direction.

**Architecture:** Seven bash scripts, each tested in the throwaway repository of `ReleaseHarness` with stand-in tools first on `PATH`: `sign-app.sh` (the signing block of `build-app.sh`, which now calls it), `release-tag-gate.sh` (`context` and `authorize`), `release-checks.sh` (`built`, `signed`, `notarized`, `download`), `import-signing.sh`, `notarize.sh`, `release-approve.sh` (GET requests only), and `release.sh --rehearsal`. Two workflows, `.github/workflows/macos-release.yml` ("Release inputs") and `.github/workflows/macos-release-protected.yml` ("Notarized release"), are thin: every check lives in a script, except the `publish` job's one step, which must stand alone (no checkout) and is therefore tested by running its `run:` text, cut out of the YAML, against a stand-in `gh`, as Agent Inbox's own test does (`test/macos-release-workflow.test.ts:46-55, 422-490`). A Swift workflow test reads both YAML files with a small line reader of its own.

**Tech Stack:** bash 3.2 (`/bin/bash`; the publish step and the Linux jobs also run under bash 5 on `ubuntu-latest`), git, `gh` 2.105.0 (`gh api` with `--jq`, `gh run download`, `gh release upload|download`), Apple's `codesign`, `security`, `lipo`, `otool`, `ditto`, `plutil`, `spctl`, `shasum`, `xcrun notarytool` and `xcrun stapler`, `openssl` (x509 only), `unzip`, `sha256sum` or `shasum`. GitHub Actions with `actions/checkout`, `actions/upload-artifact`, `actions/download-artifact`. Swift Testing for the tests.

**Spec:** `docs/superpowers/specs/2026-11-27-release-from-github-design.md`, approved by the owner on 2026-11-28, including its status line (the settings of its section 0 steps 1, 2, 3 and 5 are made; the three secrets are not in yet; the addition from issue #203). Issues #36 (the release; done when a download is tested on the owner's daily Mac), #37 (the cask), #203 (the recorded SDK version). The plan this one is shaped after: `docs/superpowers/plans/2026-11-26-release-script.md`.

## Global Constraints

- **Branches.** Pull request 1 is built on `release/github-release-scripts`, pull request 2 on `release/github-release-workflows`, each made from `main` after this plan's branch has merged (open point 1). Never `main`. Tests first, one commit per task; a change after review is a new commit (no amend, no rebase, no force-push). `main` is protected: before a pull request merges it must be up to date with `main` and pass `check (macos-15)` and `check (macos-26)`; bring it up to date with `git merge origin/main`, never a rebase. **Coordinator's choice** (open point 1): every pull request on `main`, these two included, is squash-merged, as `main`'s history shows (#201, #191, #192); the repository also allows rebase and merge commits, and `release-approve.sh` check 13 assumes squash merges (each commit on `main` is one pull request's `merge_commit_sha`) and refuses otherwise, failing closed. The builder builds that default.
- **Only these paths change.** Pull request 1: `scripts/sign-app.sh`, `scripts/release-tag-gate.sh`, `scripts/release-checks.sh`, `scripts/import-signing.sh`, `scripts/notarize.sh`, `scripts/release-approve.sh` (all new, mode 100755), `scripts/build-app.sh`, `scripts/check.sh`, `Package.swift` (one `exclude:`), `Tests/MacMoshHostTests/Support/ReleaseHarness.swift`, `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift` (new), `Tests/MacMoshHostTests/Fixtures/release-approve/*` (new), `Tests/MacMoshHostTests/Release*Tests.swift` (new files, named in the tasks), `Tests/MacMoshKitTests/AppBundleTests.swift`, `Tests/MacMoshKitTests/BuildPathsTests.swift`. Pull request 2: `.github/workflows/macos-release.yml`, `.github/workflows/macos-release-protected.yml` (new), `scripts/release.sh`, `scripts/check.sh`, `Tests/MacMoshHostTests/Support/WorkflowFile.swift` (new), `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`, `Tests/MacMoshHostTests/ReleasePublishStepTests.swift`, `Tests/MacMoshHostTests/ReleaseRunbookTests.swift` (new), `Tests/MacMoshHostTests/ReleaseScriptTests.swift`, `Tests/MacMoshHostTests/Support/ReleaseHarness.swift`, `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift`, `docs/releasing.md`, and line 575 of `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`. Not `docs/build-log.md`, the README, `ci.yml` or the picture workflows, or anything under `Sources/` or `App/`.
- **What the builder never does** (each binding, whatever a test or a message seems to need):
  - never runs `scripts/release.sh` or any of the new scripts outside the tests' throwaway harness, and never runs `scripts/build-app.sh` at all (Task 2 reads it and runs only its refusals through the existing `AppBundleTests` helper);
  - never runs a command with any `APPLE_*`, `MACMOSH_SIGN_IDENTITY` or `MACMOSH_NOTARY_PROFILE` variable set. The owner's shell file may set `MACMOSH_SIGN_IDENTITY` to the real certificate name (`docs/releasing.md:82, 125`), and every shell inherits it, so: check presence only, never the value, with `[ -n "${MACMOSH_SIGN_IDENTITY+x}" ] && echo set || echo unset` (likewise `MACMOSH_NOTARY_PROFILE`, and `env | cut -d= -f1 | grep '^APPLE_'` for names only), and run every `swift build`, `swift test`, `shellcheck` and `scripts/check.sh` command as `env -u MACMOSH_SIGN_IDENTITY -u MACMOSH_NOTARY_PROFILE <command>` (and `-u` each `APPLE_*` name found). The harness also removes every `APPLE_*`, `MACMOSH_*`, `GH_*`, `GITHUB_*` and `RUNNER_*` variable it inherits and sets only made-up values;
  - never signs with a real identity, sends anything to Apple, pushes a tag, starts a release workflow (`gh workflow run`, Run workflow), re-runs one, approves or rejects a deployment, or deletes an artifact or a run;
  - never reads, lists or sets a secret or a variable (`gh secret …`, `gh variable …`, the environments' `secrets` and `variables` endpoints, `op`), and never runs `security find-identity`, `security find-certificate` or anything that prints the signing certificate's name;
  - never prints or writes the certificate's name, the team ID, the key ID or the issuer ID, in a file, a commit, a message or a pull request;
  - no `rm` in its own commands (`mv` to `~/.Trash`); no inline `bash -c` or `sh -c`; no `sudo`;
  - one build or test command at a time; `scripts/check.sh` once at the end of each pull request (Tasks 11 and 18).
- **GitHub reads the builder may make:** only these, to record the shapes of replies (Task 9), each a `gh api` GET (no `--method`, `-X`, `-f`, `-F`, `--input`) or `gh run view`, of Agent Inbox's public repository (`<AI>` below; the builder reads its slug from `git -C <its checkout> config --get remote.origin.url` and writes it in no file): `repos/<AI>/actions/runs/45894709341`, `…/actions/runs/45894709341/jobs`, `…/actions/runs/45894709341/artifacts`, `…/actions/runs/45892714598`, `…/git/ref/tags/v2.25.2`, `…/git/tags/<the tag object it names>`, `…/pulls/671`, `…/commits/<pull 671's merge_commit_sha>/check-runs`, `…/commits/<that sha>/pulls`, `…/releases/tags/v2.25.2`, `…/releases?per_page=2`, `…/releases/latest`, and `gh run view --job <the job id of "Authorize trusted release source" in run 45894709341> --log --repo <AI>` (that job's env holds no `APPLE_*` value: Agent Inbox's `macos-release-protected.yml:24-81` and its workflow-level `env:` at line 18 name none, while its Sign and Notarize jobs set the identity, team ID, key ID and issuer as job env at lines 211-213 and 284-288, so their logs show those values in clear and are never read). Every raw reply and the log go only into the session's scratch folder under names that start `w36p-`, are never printed (read them with `grep` for fixed patterns and with `jq` for key names and types only, never `cat`), and are never committed. Nothing else on GitHub but `git push` of its own branch, `gh pr create` and `gh pr checks --watch`.
- **Shell rules for every new script:** `#!/bin/bash`, then `set -euo pipefail`; bash 3.2 (no empty arrays under `set -u`, no `mapfile`, no `${var,,}`, no `[[ =~ ]]` capture groups relied on across versions; `case` and `grep -E` instead); no `set -x`; tools by bare name, never `/usr/bin/…` or `/bin/…` (the one allowed exception is the argument `-T /usr/bin/codesign` in `import-signing.sh`, an application path for `security import`, not a call); the script `cd`s nowhere except `release.sh` and `release-approve.sh`, which `cd "$(dirname "$0")/.."`. Scripts that run on `ubuntu-latest` (`release-tag-gate.sh`) use only bash, `git`, `sed`, `grep`, `sort`, `unzip` and `sha256sum`-or-`shasum` (`command -v sha256sum` first), so they behave the same on macOS and Linux.
- **Exit codes, every script:** 0 when it passed; 1 for every refusal and every failed check; 2 for a usage error. **Messages:** a usage error prints the script's usage lines on stderr; every failure is exactly one line on stderr, `<script name>: FAILED: <sentence>`, and is the last line of stderr; progress and pass lines go to stdout and start `<script name>: `. `release.sh` keeps its own prefixes (`release.sh: refused: `, `release.sh: stopped: `); `release-approve.sh` uses `release-approve.sh: refused: `.
- **The version** is read with build-app.sh's own line: `sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift` (0.1.0 today). A version is `X.Y.Z`, each part `0` or a number not starting with `0`. The tag is `v<version>`.
- **Secrets in scripts.** A secret's value is read only from its environment variable and only by `printf '%s' "$NAME" | base64 -d > <private file>` (a builtin, so the value never stands on a command line), except the `.p12` password, which reaches `security import -P` on its command line as in Agent Inbox (`scripts/import-apple-signing.sh:118-121`; design section 6 accepts it). Private files are made under `umask 077` in a folder under `RUNNER_TEMP` and deleted by the script (open point 4). No message, file name or uploaded file contains a secret, the identity, the team ID, the key ID or the issuer; messages name the variable instead (`APPLE_TEAM_ID`). One exception: the notary key's private file is named `AuthKey_<APPLE_NOTARY_KEY_ID>.p8`, as in Agent Inbox's working releases (`scripts/notarize-macos.sh:21`), because whether `notarytool` accepts any other file name is not found (Task 8); that path is never printed, and the key ID is public in the step's log header anyway (design section 5).
- **Made-up values only, in tests, fixtures and the plan:** identity `Stand-in Signer (TEAM000000)`, team `TEAM000000`, notary key ID `STANDINKEY`, issuer `00000000-0000-4000-8000-0000000000aa`, `.p12` content `stand-in p12`, `.p12` password `stand-in-password`, `.p8` content `stand-in p8`, certificate SHA-1 `ABCDEF0123456789ABCDEF0123456789ABCDEF01`, submission `2efe2717-0000-4000-8000-000000000036`, repository `sample/macmosh`, people alex and Sam, run IDs 1001 (protected) and 2001 (producer), environment ID 3001, pull request 7, release ID 42. Never the owner's login, name, folders, hosts or Apple values. `theSigningIdentityIsNeverInTheRepo` (`Tests/MacMoshKitTests/AppBundleTests.swift:103-128`) keeps every tracked file free of the phrase it guards, fixtures included.
- **Tests never reach out.** Everything `ReleaseHarness` runs has `PATH=<root>/stubs:/usr/bin:/bin:/usr/sbin:/sbin`, `HOME`, `TMPDIR` and `RUNNER_TEMP` inside the harness folder, `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, and a bare `origin` inside the harness. Every tool that could sign, reach Apple, read a keychain or reach GitHub is a stand-in (`codesign`, `security`, `xcrun`, `spctl`, `gh`, `curl`); `git`, `ditto`, `lipo`, `otool`, `openssl` and `sleep` are stand-ins too, so their calls are logged.
- **Pinned actions** (read 2026-11-28 with `gh api repos/<action>/commits/<tag> --jq .sha`, and each the latest release by `gh api repos/<action>/releases/latest`): `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1` (as `.github/workflows/ci.yml:20`), `actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2` (as `.github/workflows/icon-pictures.yml:95`), `actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8.0.2` (as Agent Inbox's `macos-release-protected.yml:60`; this repository uses it nowhere yet). No other action, and no `actions/cache`.
- **Gate:** `scripts/check.sh` gains one `shellcheck` line per new script (each task says which) and nothing else. No CI workflow changes.

## Review Focus

Five inputs or failure modes the design implies, that no test it lists exercises, most likely first. Each is pinned to a test below.

1. **The zip's "exact contents" against what `ditto` really writes.** The gate refuses a zip whose file list is not the app's. A probe on this Mac (macOS 27.3, `/usr/bin/ditto`, in the scratch folder) settled what plain `ditto -c -k --keepParent` writes: an AppleDouble entry `._<name>` beside every file and folder (`MacMosh.app/Contents/MacOS/._MacMosh`, `Contents/._MacOS`, `MacMosh.app/._Contents`, …), even for files the probe gave no extended attribute, because macOS tags every new file with `com.apple.provenance`; with `--norsrc --noextattr --noacl` it lists only the folders and the files. `man ditto`: "--norsrc … Unless explicitly specified, --norsrc also implies --noextattr and --noacl", and "--noextattr Do not preserve extended attributes (requires --norsrc)." So the two internal hand-off zips (`MacMosh-unsigned.zip` in the producer, `MacMosh-signed.zip` in `sign`) are made with `ditto -c -k --norsrc --noextattr --noacl --keepParent`, the six-file allowlist stays exact, and no `._` pattern is ever allowed (allowing one would let `ditto -x` turn any such entry back into extended attributes on the app that gets signed). Task 3 `theGateAcceptsAZipMadeByTheRealDitto` zips a stand-in app that way with the real `/usr/bin/ditto`, after giving one file an extended attribute, and the gate must accept it; `theGateRefusesAPlainDittoZip` (no `--norsrc`) and `theGateRefusesAZipWithAnExtraFile` and `…AMissingFile` pin the refusal; Task 13 `theBuildStepsComeInOrder` and Task 14 `signsInTheDesignsOrder` pin the flags in the workflows.
2. **openssl's fingerprint and subject shapes.** `import-signing.sh` and `release-checks.sh signed --check identity` read the certificate's SHA-1 from `openssl x509 -noout -fingerprint -sha1` and the team from `-subject`, calling `openssl` by bare name, so on the macos-15 runner the image's "OpenSSL 1.1.1w 11 Sep 2023" on `PATH` answers. Shapes seen on made-up certificates on this Mac: OpenSSL 4.1.0 prints `sha1 Fingerprint=43:82:73:B6:…` (upper-case hex) and `subject=CN=Stand-in Signer (TEAM000000), OU=TEAM000000, O=Sample`; LibreSSL 3.3.6 (`/usr/bin/openssl`) prints `SHA1 Fingerprint=43:82:…` and `subject= /CN=…/OU=…/O=Sample`. OpenSSL 1.1.1w's shape is not found (not in the image readme, and no 1.1.1 is on this Mac); its subject may put spaces around `=`. A parser written for one shape refuses every real import on another. The parsers therefore take the text after the first `=` of the fingerprint line (colons removed, upper case) and match the subject with `OU[[:space:]]*=[[:space:]]*<team>([,/]|$)`; Task 7 `theHashAndTheTeamAreReadFromEveryOpensslShape` and Task 5 `signedReadsEveryFingerprintShape` run with the stand-in in all three shapes (the default, OpenSSL 4.1.0's; `old-openssl`, LibreSSL's; `spaced-openssl`, `subject=CN = Stand-in Signer (TEAM000000), OU = TEAM000000, O = Sample` with `SHA1 Fingerprint=AB:CD:…`), and `import-signing.sh` prints the first line of `openssl version` so the trial records the runner's real shape (coordinator step 5).
3. **The publish step runs under bash 5 and GNU tools, and is tested under bash 3.2 and BSD tools.** Something that works in one and not the other (`sed -i`, `date -d`, `readlink -f`, `${x,,}`, `mapfile`, `jq` called directly) would pass the tests and fail at the first real publish, after the third approval. Task 15 `thePublishStepUsesOnlyToolsBothShellsHave` bans those texts in every `run:` of the protected workflow, and the publish tests run the step under `/bin/bash`.
4. **A secret on a failure path.** The tests the design lists check that the key ID, issuer and identity are never printed; the likeliest leak is an error message that quotes a tool's own stderr (`security import`, `notarytool`), or `set -x`. Tasks 7 and 8 run every refusal and every fault with distinctive made-up values and assert that none of the seven values appears in stdout or stderr (`noValueIsPrintedOnAnyPath` in each), and Task 11 `noReleaseScriptTracesItsCommands` bans `set -x`, `bash -x` and `xtrace` in every release script and every workflow `run:`.
5. **Recorded replies that differ from what GitHub returns for a waiting run.** `release-approve.sh` is tested only on recorded replies, and one of them, `pending_deployments`, cannot be recorded before a run waits: it is written from the documentation's field list. A reply with a field missing or of another type must refuse, never pass and never crash with an unexplained `jq` error. Task 10 `refusesAReplyThatLacksAField` removes each field the script reads, one at a time, and expects one `refused:` line; the trial (coordinator step 5) is the first live reply.

## What the reading settled (this Mac and GitHub, 2026-11-28, read only)

- `release.sh` (305 lines) has these checks: version readable and equal; `MACMOSH_SIGN_IDENTITY` set; `MACMOSH_NOTARY_PROFILE` set; clean checkout; on `main`; fetch works; equal to `origin/main`; tag not here; tag not on origin (and origin answers); `dist/release/<version>` not there; build; signature; entitlements; hardened runtime; timestamp (app and command); arm64 only; no `/Users/`; no sample menu; version in `Info.plist`; zip for Apple; submit, id, finished, log kept, issues listed, Accepted; staple; validate; Gatekeeper; download zip from the stapled app; unpacked copy verified, ticket, Gatekeeper; NOT-FOR-RELEASE rename; checksum; the printed tag, release and cask text. Task 16's carry table places each one.
- `build-app.sh:194-206` is the signing block (two arrays, helper then app); `build-app.sh:208` the one `codesign --verify --deep --strict`. Three tests anchor on the text `"${sign[@]}" "$app/Contents/Helpers/macmosh"`: `AppBundleTests.swift:171`, `BuildPathsTests.swift:18` and `:34`; `AppBundleTests.swift:176` requires exactly one `codesign --verify --deep --strict` in `build-app.sh`.
- `ReleaseHarness.swift` copies only `scripts/release.sh`, its stand-in `codesign` exits 97 on any `--sign`, and its stand-in `codesign --display --verbose=2` prints `Executable=`, `Authority=`, `CodeDirectory … flags=0x10000(runtime)` and `Timestamp=` on stderr. `Package.swift:26` declares `MacMoshHostTests` with no `exclude`.
- `otool -l /bin/ls` prints, for the arm64 slice, `cmd LC_BUILD_VERSION`, `cmdsize 32`, `platform 1`, `minos 11.0`, `sdk 27.3`, each indented, `sdk` as the first word.
- `gh api` for a missing release prints `{"message":"Not Found",…,"status":"404"}` on stdout and `gh: Not Found (HTTP 404)` on stderr, and exits 1; with `--include` its first line is `HTTP/2.0 404 Not Found` (and `HTTP/2.0 200 OK` for a found one).
- Agent Inbox's producer run 45892714598 (a tag push) has `event` `push`, `head_branch` `v2.25.2` (the tag's name, not `refs/tags/…`), `path` `.github/workflows/macos-release.yml`; its protected run 45894709341 has `event` `workflow_run`, `head_branch` `main`, `display_title` "Notarized macOS release" (it sets no `run-name`).
- This repository, read through GET: environment `macos-release` with one required reviewer, prevent self-review off, `can_admins_bypass: false`, protected branches only; `main` requires `check (macos-15)` and `check (macos-26)`, up to date, linear history; ruleset "Immutable v* release tags", tag target, active; default workflow permissions read; the environment's secret count is 0.

## Sources (read 2026-11-28; the pull requests quote again on the day)

| Fact | Quote | Where |
|---|---|---|
| Pending deployments, read | "GET /repos/{owner}/{repo}/actions/runs/{run_id}/pending_deployments"; "Get all deployment environments for a workflow run that are waiting for protection rules to pass."; fields `environment.id`, `environment.name`, "current_user_can_approve": required, boolean; "reviewers": required | https://docs.github.com/en/rest/actions/workflow-runs |
| Approve | "POST /repos/{owner}/{repo}/actions/runs/{run_id}/pending_deployments"; `environment_ids` "The list of environment ids to approve or reject"; `state` approved or rejected; `comment` "A comment to accompany the deployment review" | same page |
| Run fields | `event`, `head_branch` ("string or null"), `head_sha`, `path`, `workflow_id`, `run_attempt`, `display_title`, `conclusion`, `status`, `head_repository.full_name` | same page |
| Releases | "Get a published release with the specified tag."; "Only users with push access will receive listings for draft releases."; `make_latest` "Specifies whether this release should be set as the latest release for the repository." values `true`, `false`, `legacy`; "Drafts and prereleases cannot be set as latest."; `previous_tag_name` "The name of the previous tag to use as the starting point for the release notes."; latest: "View the latest published full release for the repository."; `target_commitish` "Specifies the commitish value that determines where the Git tag is created from." | https://docs.github.com/en/rest/releases/releases |
| Queued runs | `concurrency: group: production-deploy queue: max`; "`single` (default): At most one job or workflow run can be `pending` in the concurrency group."; "`max`: Up to 100 jobs or workflow runs can be `pending` in the concurrency group." | https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency |
| Runner images | "macOS 15 Arm64 … `macos-15`"; "`ubuntu-latest` or `ubuntu-26.04`"; "These labels point towards the newest stable OS version available." | https://github.com/actions/runner-images/blob/main/README.md |
| ubuntu-latest tools | Image Version 20261122.9.1: "jq 1.8.1", "unzip \| 6.0-29ubuntu1", "GitHub CLI 2.105.0", "Git 2.56.1", "Bash 5.3.9(1)-release" | https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2604-Readme.md |
| macos-15 tools | Image Version 20261123.0558.1: Xcode "16.4 (default)", "jq 1.8.2", "GitHub CLI 2.105.0", "Bash 3.2.57(1)-release", "OpenSSL 1.1.1w 11 Sep 2023"; unzip, Gatekeeper and spctl not mentioned | https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md |
| macos-26 tools (the `build` job only) | Image Version 20261123.0526.1: "OS Version: macOS 26.7.2 (25G332)", Xcode "26.6 (default)", "Bash 3.2.57(1)-release", "jq 1.8.2", "GitHub CLI 2.105.0", "OpenSSL 4.1.0 23 Oct 2026" (the `build` job calls no openssl); labels "`macos-latest`, `macos-26` or `macos-26-xlarge`" | https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md and https://github.com/actions/runner-images/blob/main/README.md (read 2026-11-29) |
| gh | "-q, --jq string Query to select values from the response using jq syntax"; "-i, --include … Include HTTP response status line and headers in the output"; "literal values `true`, `false`, `null`, and integer numbers get converted to appropriate JSON types"; "if the value starts with `@`, the rest of the value is interpreted as a filename to read the value from"; `gh run download [<run-id>]`, "-n, --name stringArray Download artifacts that match any of the given names", "If only a single artifact is specified, it will be extracted into the current directory." | `gh api --help`, `gh run download --help` (gh 2.105.0) |
| notarytool | "-k, --key <key> App Store Connect API key. File system path to the private key."; "-d, --key-id <key-id>"; "-i, --issuer <issuer> … Required for Team API Keys."; "-f, --output-format … Choices: ["normal", "json", "plist"]"; "--timeout <duration> Optional time limit for 'wait'."; log: "USAGE: notarytool log [<options>] <submission-id> <output-path>", "Notarization log will be pretty printed JSON." | `xcrun notarytool submit --help`, `log --help` (1.1.4) |
| notarytool's JSON keys | Agent Inbox's successful releases read `submit.id`, `submit.status`, and in the log `jobId`, `status`, `statusCode`, `archiveFilename`, `sha256`, `issues` | Agent Inbox `scripts/macos-release-gates.mjs:231-265` |
| Stapler retry | markers `NSURLErrorDomain`, `network connection`, `CloudKit's response is inconsistent`, `Record not found`; waits 15, 30, 60, 120 seconds; five attempts; any other failure final | Agent Inbox `scripts/macos-release-gates.mjs:287-348`; `docs/macos-release.md:1137-1147` |
| codesign | "If identity consists of exactly forty hexadecimal digits, it is instead interpreted as the SHA-1 hash of the certificate part of the desired identity."; "--keychain filename During signing, only search for the signing identity in the keychain file specified."; "--extract-certificates prefix … Certificate 0 is the leaf (signing) certificate … The files are in ASN.1 (DER) form."; "-f, --force When signing, causes codesign to replace any existing signature" | `man codesign` (macOS 27.3) |
| Team and identity lines | Agent Inbox reads `Authority=` and `TeamIdentifier=` from `codesign --display --verbose=4` | Agent Inbox `scripts/macos-release-gates.mjs:350-369` |
| security | `find-certificate … -c name Match on name … -p Output certificate in pem format`; `import inputfile [-k keychain] … [-P passphrase]`, "-T appPath Specify an application which may access the imported key"; `set-keychain-settings [-hlu] [-t timeout]`; the sequence create, settings, unlock, import, `set-key-partition-list -S apple-tool:,apple:,codesign: -s -k`, `list-keychains -d user -s` | `man security`; Agent Inbox `scripts/import-apple-signing.sh:114-138` |
| find-identity's output | not found in `man security` (it shows options and examples only). Agent Inbox counts lines that contain the quoted identity (`import-apple-signing.sh:127-132`) | the trial settles the rest |
| spctl | "--status Query whether the assessment subsystem is enabled or disabled."; "If an assessment operation results in denial but no other problem has occurred, the exit code is three." | `man spctl` |
| stapler | "stapler returns 0 on successful stapling or validation." | `man stapler` |
| base64 | "-d, -D, --decode Decode incoming Base64 stream into binary data."; "-b count … The default is 0, which generates an unbroken stream."; "-i input_file" | `man base64` (macOS 27.3) |
| otool | "-l Display the load commands." | `man otool` |
| SwiftPM | "--force-resolved-versions … Only use versions from the Package.resolved file and fail resolution if it is out-of-date." | `swift package --help` |
| Public download address | `https://github.com/<owner>/agent-inbox/releases/download/$tag/$asset`, fetched with `curl --fail --silent --show-error --location --retry 3 --proto '=https' --proto-redir '=https'` | Agent Inbox `.github/workflows/rehearsal-runners.yml:112-118` |
| Job status | job `status`: "enum: `queued`, `in_progress`, `completed`, `waiting`, `requested`, `pending`"; step `status`: "enum: `queued`, `in_progress`, `completed`" | https://docs.github.com/en/rest/actions/workflow-jobs |
| The workflow's commit | `github.workflow_sha`: "The commit SHA for the workflow file."; for `workflow_run`, `GITHUB_SHA` is "Last commit on default branch" and `GITHUB_REF` "Default branch" | https://docs.github.com/en/actions/reference/workflows-and-actions/contexts ; https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows |
| run-name | "The name for workflow runs generated from the workflow."; "GitHub displays the workflow run name in the list of workflow runs on your repository's "Actions" tab." | https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax |
| ditto | "--norsrc … Unless explicitly specified, --norsrc also implies --noextattr and --noacl"; "--noextattr Do not preserve extended attributes (requires --norsrc)."; "--qtn Preserve quarantine information. As of Mac OS X 10.5, --qtn is the default." | `man ditto` (macOS 27.3) |
| What ditto does here | plain `-c -k --keepParent` writes `._` entries for every file and folder; with `--norsrc --noextattr --noacl` none; a quarantine flag written on a zip with `xattr -w` was on the folder and the files `ditto -x -k` unpacked from it | probe in the session's scratch folder, this Mac, 2026-11-28 |
| Not found | the value format of `com.apple.quarantine` (open point 6); the format of `security find-identity` output; what a `workflow_run` run's `head_sha` in the REST run object is (the run object documents it only as "`head_sha`: required, string", and Agent Inbox's eight protected runs cannot tell the producer's tagged commit from `main`'s head, which were the same commit each time), so `release-approve.sh` takes the workflow commit from `authorize`'s record of `github.workflow_sha` instead (Task 10 check 9); that `display_title` is the `run-name` (the run object says only "`display_title`: required, string"; Agent Inbox's run, with no `run-name`, shows the workflow's name); that `gh run view --job <id> --log` works while the run is still in progress (`gh run view --help` says only "-j, --job string View a specific job ID from a run" and "--log View full log for either a run or specific job"); that `notarytool` accepts a key file not named `AuthKey_<key ID>.p8` (`--help` says only "File system path to the private key"); OpenSSL 1.1.1w's output shape | the trial records each (coordinator step 5) |

## Open points, each with a recommendation

1. **How many pull requests, and their order.** Recommended: three. Pull request 0 is this branch (the design and this plan; doc-only, it merges once its checks pass). Pull request 1 (Tasks 1 to 11) adds the six new scripts, the `sign-app.sh` split and their tests; it changes no release behaviour (`release.sh` and its tests stay as they are), so it merges whenever it is green and up to date. Pull request 2 (Tasks 12 to 18) adds the workflows, their tests, `release.sh --rehearsal`, the new `docs/releasing.md` and the v1 design sentence, made from `main` after pull request 1 merged. It may merge once green: the environment already exists with its protection, so a run can no longer create it unprotected, and nothing runs until a tag is pushed or the trial is started, which the coordinator does only after the owner put the secrets in. Holding it until the secrets are in would only make it go stale against a protected `main`. Every pull request is squash-merged (as `main`'s history shows), because `release-approve.sh` check 13 ties each commit on `main` that touches `.github/` or `scripts/` to one merged pull request by its `merge_commit_sha`; a rebase-merged pull request of several commits would make every later approval refuse (fail closed). Recommended also: the owner turns off rebase merging and merge commits in the repository's settings (his yes; until then the coordinator simply squash-merges).
2. **Testing workflows nobody may run.** On this Mac and in CI, without starting anything: the workflow test (Tasks 12 to 14) reads both files and pins every rule of design section 7 and the job tables of section 3; every `run:` block is cut out and checked with `/bin/bash -n`; the publish step is executed against a stand-in `gh` (Task 15); every script is run in the harness against stand-ins and passes `shellcheck` through `scripts/check.sh`; the build job's `swift test --filter Release` is the same command the builder runs. Only the trial can show: that `workflow_run` follows a hand-started producer, the environment's approvals by API, Apple's real answers, the runner images' tools (`base64 -d`, `sha256sum`, the openssl shape, `find-identity`'s lines), whether Gatekeeper is on, the artifacts' listing while a run waits, the quarantine flag; and only the first real release can show the tag path of `authorize`, `publish` and the public download.
3. **The design's unproven items (section 9).** Each has a step that settles it in the trial and fails closed until then:
   - *`workflow_run` after a hand-started producer:* `authorize` admits `workflow_dispatch` on `main` as a trial. If no "Notarized release" run starts within 10 minutes of the producer's success, the coordinator stops and asks the owner before changing the trial (the design's fallback: ask first).
   - *Gatekeeper on in the macos-15 image:* `release-checks.sh notarized` runs `spctl --status` first and stops unless it prints `assessments enabled` (Task 6); `check-download` records it. Fallback: none in the design; the run stops and the coordinator reports.
   - *What notarytool, stapler and Apple's log print:* `notarize.sh` reads the JSON keys Agent Inbox's releases read and keeps every answer in files; the trial's files are read by the coordinator (step 6). Fallback: a fix pull request, and the trial again.
   - *Re-signing an ad hoc signed app with `--force`:* the ten check steps of `sign` show it. Fallback: a fix pull request (for example `codesign --remove-signature` first), and the trial again.
   - *An evidence file listable while the run waits:* `release-approve.sh` reads the evidence artifact when the listing has it and otherwise the fixed lines of the job's log, the design's fallback; it prints which it used (Task 10), so the trial shows which path works.
   - *`op read` of a file attachment through a pipe:* the coordinator's part, only if the owner names 1Password items; fallback `op read --out-file` into a private file under `umask 077`, moved to the Trash after `gh secret set` reads it (the design's own pointer to `--out-file`).
   - *Found unproven while planning (not in design section 9), each failing closed:* what the protected run's `head_sha` is (the approval no longer relies on it: `authorize` records `github.workflow_sha` and the approval reads that, Task 10 check 9; the trial records both values); that `display_title` is the `run-name` (check 3 refuses if not; the fallback is a fix pull request that reads the producer run ID from `authorize`'s evidence instead); that a finished job's log can be read while the run waits (the evidence's second path; if neither the artifact nor the log can be read, `release-approve.sh` refuses and the coordinator reports); the runner's `openssl` shape (Review Focus 2); that `notarytool` accepts the key file (Agent Inbox's file name is kept).
4. **Deleting secret files in scripts.** The design wants the `.p12` "deleted at once" and the notary key "removed by an exit trap", and the tests must see the key file gone after a failure; the global rule says no `rm`. Recommended: `import-signing.sh` and `notarize.sh` may use exactly `rm -f -- "$p12"` and `rm -f -- "$key"` (and `rmdir` of their own folder), nothing else; moving a key into a Trash folder on the runner would keep it readable for the rest of the job. The builder's own commands still never use `rm`. Task 11 pins the allowed lines. The builder builds this default (**Coordinator's choice**).
5. **Words a stranger reads** (owner's yes, built as proposals and listed under "Words for the owner" in pull request 2): the release title `MacMosh <version>` (the 26 November plan's decision 10 had "MacMosh <version>, first public preview" for the printed draft; recommended: the plain title for every release, as Agent Inbox's); the notes' fixed opening of Task 14 (`Write the notes and the cask`); the cask `desc` as `release.sh` prints it today. The builder builds these proposals as written (**Coordinator's choice**, the owner's yes before the first real release; a change is one edit of the step and its test `theNotesAndTheCaskAreWritten`).
6. **The quarantine flag in `check-download`.** Its value format is not found in Apple's pages or man pages. Whether `ditto -x` carries it: on this Mac it does (the probe of the Sources table), but the runner is not proven. Recommended, and the default the builder builds without waiting (**Coordinator's choice**): the step `Mark the zip as downloaded` writes `"$QUARANTINE_FLAGS;<hex seconds now>;MacMosh check-download;"` with `QUARANTINE_FLAGS` a constant in that step's `env:`, set to the placeholder `0081` and a comment saying it is a placeholder until the coordinator gives the flags field of a browser download on the owner's daily Mac (read with `xattr -p com.apple.quarantine <file> | cut -d';' -f1`, which prints only the flags); and `Record whether the quarantine flag came along` records `present` or `absent` in the table and never stops the job, so a runner on which `ditto -x` does not carry it does not turn every published release's run red. If the trial shows `absent`, the coordinator decides between writing the flag on the unpacked app and leaving it recorded. Gatekeeper's `spctl --assess` is the check that stops.
7. **The first release's version.** Release tags go only on a merged pull request that changes `MacMoshKit.version` (design section 4), and 0.1.0 is today's development version. Recommended: the owner names it; the plan's suggestion is 0.2.0, so that no rehearsal copy of 0.1.0 is mistaken for the release.

## Contradictions between the design, the code and Agent Inbox's files

Each says what the plan builds. Tasks cite them by number.

1. Design section 3 says `sign` has "Steps, in this order and nothing else", but also "Each check is its own step with a fixed name", and the job needs a checkout and the hand-off download first. The plan builds checkout, download and `Check the handoff` (a re-run of the tag gate on the downloaded zip, an addition the pull request names as one), then the design's order with the signed checks as ten named steps (Task 14).
2. Design section 3 has `build` add the zip's SHA-256 to the context while `verify-handoff` "re-runs the tag gate and compares the context byte for byte". The plan gives the gate a `--zip` option that adds `zip_sha256` and checks the zip's contents, so `verify-handoff` re-runs it on the zip it downloaded and one `cmp` checks both.
3. Design section 6 forbids event, vars, inputs and job or step outputs inside `run:`, but Agent Inbox's own workflow puts `${{ github.repository }}`, `${{ github.event.workflow_run.workflow_id }}` and `${{ needs.authorize.outputs.* }}` in `run:` (`macos-release-protected.yml:56-59, 78-81, 157-161`). The plan follows the design and goes further: no `${{` in any `run:`, every value through `env:`.
4. Design section 5 names each variable only in the `env:` of the steps that need it; Agent Inbox sets them at job level (`macos-release-protected.yml:211-213, 284-288`). The plan follows the design, and the workflow test pins the step-by-step map.
5. Design section 4's Notarize approval needs `sign`'s "identity" step, but section 5 gives `APPLE_DEVELOPER_IDENTITY` to the import step only. The plan checks the identity by the certificate SHA-1 that `import-signing.sh` records, not by name.
6. Design section 7 has `release.sh --rehearsal` run `release-checks.sh built`, whose #203 SDK check would stop on the owner's Mac (its Xcode records sdk 15.0, issue #203's table, against 15.5 on macos-15). The plan adds `--sdk record` for the rehearsal and pins `--sdk 15.5` beside `runs-on: macos-15` in the producer.
7. Design section 3 has the `notarize` job make `MacMosh-<version>.zip` and `release-checks.sh download` check it, while section 7's table puts "zip from the stapled app" in `download`. The plan has the `download` stage make the zip.
8. Three tests anchor on `build-app.sh`'s signing text `"${sign[@]}" "$app/Contents/Helpers/macmosh"` (`AppBundleTests.swift:171`, `BuildPathsTests.swift:18, 34`), which the split removes. The plan moves the anchor to `scripts/sign-app.sh --app "$app"` and keeps the order assertions; `build-app.sh` keeps its one `codesign --verify` (`AppBundleTests.swift:176`).
9. Rows of `release.sh` that design section 7's table leaves out: `dist/release/<version>` not there (`release.sh:109-111`) is dropped, because a runner starts empty; "tag not here" and "origin answers" (`release.sh:99-108`) fold into `publish`'s checks and `release-approve.sh`; the printed commands go to the agent's part, `publish` and the `notarize` job (Task 16's carry table).
10. Agent Inbox fails notarization when Apple's log lists any issue (`scripts/macos-release-gates.mjs:251-253`); `release.sh` lists the issues and goes on (`release.sh:209-232`), and the design says `notarize.sh` "lists its issues". The plan lists them and goes on, failing only when the answer is not Accepted (in the submission and in the log, with `statusCode` 0, as `macos-release-gates.mjs:239-241` checks).
11. Design section 3 says the kind comes from a "push of refs/tags/vX.Y.Z", but a `workflow_run`'s `head_branch` for a tag push is the bare tag name (Agent Inbox run 45892714598: `head_branch` `v2.25.2`). `authorize` and `release-approve.sh` match `head_branch` against `vX.Y.Z`.
12. The 26 November plan's decision 10 titled the draft "MacMosh <version>, first public preview" (`release.sh:291`); the design leaves the title open. The plan proposes `MacMosh <version>` as a wording point for the owner (open point 5).
13. Design section 4 has the approval check that "no other release exists for the tag", but `GET releases/tags/<tag>` is documented as "Get a published release with the specified tag", so a draft would pass it. The plan lists every release with `--paginate` (drafts are listed to an account with push access: "Only users with push access will receive listings for draft releases.") and refuses on any with the tag (Task 10).
14. Design section 4 says the approval runs "from `main` checked out at the run's workflow SHA", and the run object's `head_sha` is not documented as that commit (Sources, "Not found"). The plan has `authorize` record `github.workflow_sha` in its evidence and log, and the approval reads it from there (Task 10 check 9).
15. Design section 3's `check-download` "marks the zip as downloaded (quarantine)", but no source gives the flag's value, and Agent Inbox's own rehearsal writes no quarantine flag (no `quarantine` in `rehearsal-runners.yml`). The plan writes a placeholder value and records whether it came along instead of stopping (open point 6).

## Decisions on the plan's open points

The coordinator's, 2026-11-28. The owner approved the design the same day ("Approve; agent does the setup").

1. **Three pull requests, merged 0, 1, 2, each squash-merged** (open point 1, as recommended). Pull request 0 is the design and this plan. Pull request 2 may merge once it is green, before the secrets are in: the environment exists with its protection, and nothing runs until a tag is pushed or the coordinator starts the trial. Turning off rebase merging and merge commits in the repository's settings is the owner's yes; the coordinator asks him and squash-merges meanwhile.
2. **Testing workflows nobody may run** (open point 2): as recommended.
3. **The unproven items** (open point 3): as recommended; each fails closed and the trial records it.
4. **The two `rm -f` lines** (open point 4): allowed, exactly as written there. The rule against `rm` protects the owner's Macs and the builder's own commands; a key file on a runner must be gone, not moved.
5. **Words a stranger reads** (open point 5): the builder builds the proposals; the coordinator shows them to the owner before the first real release.
6. **The quarantine flag** (open point 6): the placeholder and the recorded "present or absent", as recommended. The coordinator reads the real flags field from a browser download on the owner's daily Mac (flags only, no file name) and gives it in a follow-up commit; that Mac did not answer when this was written.
7. **The first release's version** (open point 7): the owner names it; the coordinator asks him with the words of point 5.
8. **The contradictions** (1 to 15): each as the plan builds it.
9. **The pinned SDK** (`--sdk 15.5` beside `runs-on: macos-15`): replaced by decision 11 on 2026-11-29. As first decided: kept. When GitHub's image changes its Xcode, a release stops at this check and the fix is a pull request that names the new value, so the change is seen. `docs/releasing.md`'s "If something's off" says so.
10. **Order of building:** at most two builds run tests on the owner's Mac at once, and two are running today (the wording change and look step 7a). Pull request 1 starts when one of them is back.

The coordinator's, 2026-11-29, after pull request 1 merged (#206) and before pull request 2 is built:

11. **The release is built with the macOS 26 tools** (issue #203; the owner's choice of 2026-11-28, "The newer macOS frame"). macOS draws a window's frame by the SDK version a program records: the trial runs on #203 showed the older frame with `sdk 15.x` and the newer one with `sdk 26.5`, on macOS 26 and on macOS 27. So the producer's `build` job runs on `macos-26` and its check is `--sdk 26`, the major version alone: a point update of the runner's Xcode (26.5 to 26.6) does not stop an automatic release, while a toolchain that records 15.x or 27.x does, and the fix is then a decision on #203 followed by a pull request. Pull request 1 built `--sdk <X|X.Y|record>` for this. Task 13's workflow text and test, and the table in Task 16, are changed above to say so; contradiction 6's "pins `--sdk 15.5` beside `runs-on: macos-15`" now reads `--sdk 26` beside `runs-on: macos-26`, and the rehearsal's `--sdk record` stays. `docs/releasing.md`'s "If something's off" (Task 17) says what a stop at `Check the built app` means in these words. The design's section 3 names the new runner; the coordinator changed that line and the status line in the commit that added this decision. The builder edits neither the plan nor the design.
12. **What pull request 1 built that differs from this plan**, which pull request 2 builds on as it is: `release-approve.sh` refuses unless the workflow commit is the commit or after it on `main`, checks a trial's own commit in check 13's range, and has three more refusals (a context tag that differs from the producer's `head_branch`, a checkout with uncommitted changes, a GitHub reply that is not a list); `import-signing.sh` and `notarize.sh` turn off an inherited trace and keep the identity and the team off command lines except `security find-certificate -c`; values are read with `plutil` only when it exits 0, because on the `macos-15` runner it writes its error on stdout (found by CI on #206); the stand-ins gained a `plutil` and more faults. `release.sh`'s own reading of notarytool's answer has that same `plutil` fault, and Task 16 removes it with the rest of the release path. Left for later pull requests, not this one: the picture workflows' path filters do not name `scripts/sign-app.sh`; lists are read as one page of 100; check runs are not tied to the GitHub Actions app; the Sign stage's log path does not read the version from verify-handoff's line.
13. **Only `build` moves to `macos-26`.** `sign`, `notarize` and `check-download` stay on `macos-15`: they build nothing, so they record no SDK; the facts this plan quotes for `openssl`, `security` and Gatekeeper are that image's (its OpenSSL is 1.1.1w, the `macos-26` image's is 4.1.0, and `import-signing.sh` reads `openssl`'s output shapes); and `check-download` then proves the download on the oldest macOS MacMosh supports. The trial still records the runner's own `openssl version` line.

Added 2026-11-30, after pull request 2 merged (#208):

14. **Where pull request 2's recovery differs from design section 4, kept as built.** The design says a lost reply to Publish's final update ends, on a re-run, as an exact-match no-op. The publish step has that no-op, but `release-approve.sh` refuses every stage once a release or draft exists for the tag, so a re-run of Publish can never be approved. `docs/releasing.md` therefore has the agent read the release back with GET requests (published, latest, the two files, this run's marker as the notes' last line) and never re-run Publish. And a fault in a script the tagged commit runs needs a fix, a new version and a new tag: every job after `authorize` checks out the tagged commit, so a fix on `main` reaches only the protected workflow file, the gate's `authorize` check and `release-approve.sh`. Issue #209 holds the choice between an exact-match case in the approval script and a changed sentence in the design, with five other small follow-ups from the review (no job has `timeout-minutes` until the trial has timed each job; the publish step finds its draft by tag; two points on the release guide; the carry table's test name; the repository's merge methods). Checked by the coordinator against the installed `gh` 2.105.0 on 2026-11-30, read-only, so no longer left to the trial: `gh`'s own jq runs the publish step's `--jq` programs; `gh api --include` prints `HTTP/2.0 404 Not Found` as its first line when no release exists; and each of the three action pins is its version tag's commit.

Until a later decision says otherwise, the builder builds the default written beside each line marked **Coordinator's choice** (branches, order and squash merges, open point 1; the two `rm -f` lines, open point 4; the wording proposals, open point 5; the quarantine placeholder, open point 6), so no task waits on this section; a later decision that differs is a small follow-up commit.

---

## Pull request 1: the scripts and their tests

### Task 1: The harness runs any release script, with the new stand-ins

**Files:**
- Modify: `Tests/MacMoshHostTests/Support/ReleaseHarness.swift`
- Create: `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift` (the stand-in bodies move here unchanged, as `extension ReleaseHarness { static let stubs: [(String, String)]; static let buildStandIn: String }`, and grow)
- Test: `Tests/MacMoshHostTests/ReleaseHarnessTests.swift` (new)

**Interfaces.** Consumes today's harness (`ReleaseHarness.swift:15-380`). Produces, for Tasks 2 to 17:
```swift
final class ReleaseHarness {
    let root: URL
    var repo: URL { get }; var home: URL { get }; var calls: [String] { get }
    var runnerTemp: URL { get }      // root/runner-temp = RUNNER_TEMP
    var replies: URL { get }         // root/replies: what the stand-in gh answers (Tasks 9, 10, 15)
    init(scripts: [String] = ["release.sh"], standInBuild: Bool = true) throws
    func run(_ arguments: [String], script: String = "release.sh", fault: String? = nil,
             environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String)
    func runFile(_ path: URL, environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String)  // /bin/bash <path>, for Task 15
    func git(_ arguments: [String], in folder: URL? = nil) -> (exitCode: Int32, stdout: String)
    func cleanUp()
    static let standInValues: [String: String]   // the seven made-up APPLE_* values of Global Constraints
}
```
`scripts` names files under the real `scripts/` copied into `repo/scripts/` (mode kept); `standInBuild` writes today's stand-in `build-app.sh`. `run` executes only `repo/scripts/<script>`, under the same guard as today. The inherited environment loses every `APPLE_*`, `MACMOSH_*`, `GH_*`, `GITHUB_*`, `RUNNER_*`, `STANDIN_*` and `GIT_*` name; `RUNNER_TEMP` is `root/runner-temp` (created by `init`), and `MACMOSH_SIGN_IDENTITY` and `MACMOSH_NOTARY_PROFILE` are set as today. No `APPLE_*` is set unless a test passes it. `init` also finds a real `jq` at `/usr/bin/jq`, `/opt/homebrew/bin/jq` or `/usr/local/bin/jq`, in that order, and writes its path into the stand-in `gh`; when none exists it throws `ReleaseHarnessError.setUp("jq not found; the stand-in gh needs it for --jq")`.

New stand-ins (each first appends `<name> $*` to `$STANDIN_LOG`; faults through `STANDIN_FAULT`, which may hold several words separated by spaces). Every stand-in, old and new, tests a fault with `case " ${STANDIN_FAULT:-} " in *" <fault> "*) … ;; esac` in place of today's `[ "$fault" = <fault> ]` (`ReleaseHarness.swift:185-188` and the like); that is the only change to the old stand-ins' behaviour, and with one fault word it behaves byte for byte as today:

| Stand-in | Does | Faults |
|---|---|---|
| `codesign` (grown) | as today, plus: `--sign X` is accepted (exit 0) only when X is `-`, `Stand-in Signer (TEAM000000)` or `ABCDEF0123456789ABCDEF0123456789ABCDEF01`, else exit 97; `--display --verbose=4 P` prints today's four lines plus `TeamIdentifier=TEAM000000`; `--display --extract-certificates PREFIX P` writes `PREFIX0` holding `stand-in leaf` | today's, plus `other-team` (`TeamIdentifier=TEAM999999`) |
| `security` | `list-keychains -d user` prints `    "/Users/sample/Library/Keychains/login.keychain-db"`; with `-s` exit 0; `create-keychain -p P K` creates file K; `set-keychain-settings`, `unlock-keychain`, `set-key-partition-list` exit 0; `import F -k K -P W -T A` exits 0 when F exists with mode 600 and W is `stand-in-password`, and logs `p12-mode <mode>`; `find-identity -v -p codesigning K` prints `  1) ABCDEF0123456789ABCDEF0123456789ABCDEF01 "<APPLE_DEVELOPER_IDENTITY>"` and `     1 valid identities found`; `find-certificate -c N -p K` prints a three-line PEM block with `STANDIN` inside; `delete-keychain K` moves K into `root/trash`; anything else exit 97 | `p12-wrong-password` (import prints `security: SecKeychainItemImport: MAC verification failed during PKCS12 import (wrong password?)`, exit 1); `two-identities`; `no-identity` (`     0 valid identities found`) |
| `openssl` | `version`: `OpenSSL 4.1.0 (stand-in)`; `rand -hex 32`: 64 hex digits; `x509 -noout -subject` (PEM on stdin): `subject=CN=Stand-in Signer (TEAM000000), OU=TEAM000000, O=Sample`; `x509 … -fingerprint -sha1` (stdin, or `-inform DER -in F`): `sha1 Fingerprint=AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89:AB:CD:EF:01` (upper-case hex, as OpenSSL 4.1.0 prints) | `old-openssl` (LibreSSL's shape: `subject= /CN=Stand-in Signer (TEAM000000)/OU=TEAM000000/O=Sample`, `SHA1 Fingerprint=AB:CD:…:01`); `spaced-openssl` (`subject=CN = Stand-in Signer (TEAM000000), OU = TEAM000000, O = Sample`, `SHA1 Fingerprint=AB:CD:…:01`; a guess at OpenSSL 1.1.1w's shape, which is not found: Review Focus 2); `other-team-certificate` (OU `TEAM999999`); `other-certificate` (DER input only: a different hash) |
| `otool` | `-l P`: the `LC_BUILD_VERSION` block of "What the reading settled", with `minos 15.0` and `sdk 15.5` | `sdk-26` (`sdk 26.5`, Contents/MacOS/MacMosh only); `no-build-version` (no block) |
| `xcrun` (grown) | as today, plus: `notarytool submit Z --key K --key-id I --issuer S --wait --timeout 30m --output-format json`: logs `key-file <mode or missing>` for K, prints `{"id":"2efe2717-0000-4000-8000-000000000036","status":"Accepted"}`; `notarytool log ID OUT --key K --key-id I --issuer S` (Agent Inbox's order, `scripts/notarize-macos.sh:46-49`): writes to OUT `{"jobId":"<ID>","status":"Accepted","statusCode":0,"archiveFilename":"<basename of the last submitted zip>","sha256":"<its shasum -a 256>","issues":[{"severity":"warning","path":"MacMosh.app/Contents/Helpers/macmosh","message":"stand-in warning"}]}` (the stand-in keeps the last submitted path in `root/last-submitted`). The stand-in tells the two `notarytool log` shapes apart by its words: with `--keychain-profile` it writes to the last argument as today; with `--key` it writes to the argument right after the submission ID (`$4`) | today's, plus `json-notary-invalid`, `json-notary-unfinished` (`"status":"In Progress"`), `json-upload-fails` (on stderr `Error: stand-in upload failure for key <the --key-id value>, issuer <the --issuer value>`, so a script that copies notarytool's words unmasked shows the values; nothing on stdout; exit 1), `log-other-sha`, `log-not-accepted` (the log's `"status":"Invalid","statusCode":2` while the submission says Accepted), `log-fails` (exit 1), `staple-passing-once` (first `stapler staple` prints `Error: NSURLErrorDomain stand-in` and exits 65), `staple-passing-always`, `validate-fails` (65, no marker) |
| `spctl` (grown) | as today, plus `--status`: `assessments enabled` | today's, plus `gatekeeper-off` (`assessments disabled`) |
| `sleep` | logs, exits 0 at once | |
| `gh` (new body) | Task 9 defines it; until then, exit 97 as today | |
| `curl` | exit 97 | |

- [ ] **Step 1: Write the failing tests** in `ReleaseHarnessTests.swift` (`extension HostScriptTests { @Suite struct ReleaseHarnessTests { … } }`):
  - `theHarnessStandsInForEveryToolThatReachesOut`: for `codesign security xcrun spctl gh curl lipo otool openssl ditto git sleep`, `stubs/<tool>` is executable.
  - `theHarnessCopiesOnlyTheScriptsItIsGiven`: `ReleaseHarness(scripts: ["release-checks.sh"], standInBuild: false)` (the file need not exist yet: the init throws `ReleaseHarnessError.setUp` naming it; the test expects that throw today and, from Task 4 on, passes once the file exists; write it as `#expect(throws:)` now and flip it in Task 4 Step 3, where it asserts that `repo/scripts/` holds exactly `release-checks.sh` and no other file, and that `ReleaseHarness()` with the defaults holds exactly `release.sh` and the stand-in `build-app.sh`).
  - `theHarnessDropsTheInheritedAppleValues`: run a two-line script copied in as `scripts/print-env.sh` (`#!/bin/bash` and `env`), written by the test into `repo/scripts/` and run with `script: "print-env.sh"`, with `setenv("APPLE_TEAM_ID", "INHERITED", 1)` and `setenv("GH_TOKEN", "INHERITED", 1)` in the test process (unset again in `defer`); its stdout contains no `INHERITED`, and contains `RUNNER_TEMP=<root>/runner-temp`.
  - `theStandInSignsOnlyMadeUpIdentities`: `stubs/codesign --force --sign "Other (X)" x` exits 97; with `--sign -` exits 0.
- [ ] **Step 2: Run** `swift test --filter ReleaseHarnessTests` · Expected: FAIL (no `scripts:` parameter, no new stand-ins).
- [ ] **Step 3: Implement** the harness changes and the stand-ins. Keep every existing stand-in's behaviour byte for byte, so `ReleaseScriptTests` stays green.
- [ ] **Step 4: Run** `swift test --filter Release` · Expected: PASS, `ReleaseScriptTests` included, unchanged.
- [ ] **Step 5: Commit.** `git add Tests/MacMoshHostTests/Support/ReleaseHarness.swift Tests/MacMoshHostTests/Support/ReleaseStandIns.swift Tests/MacMoshHostTests/ReleaseHarnessTests.swift && git commit -m "Release harness: runs any release script, with stand-ins for the keychain, openssl, otool and the notary key"`

### Task 2: scripts/sign-app.sh, split out of build-app.sh

**Files:**
- Create: `scripts/sign-app.sh` (mode 100755)
- Modify: `scripts/build-app.sh` (lines 194-206 only, and one header line), `scripts/check.sh` (after `shellcheck scripts/build-app.sh`, line 40: `echo "check.sh: shellcheck scripts/sign-app.sh"` and `shellcheck scripts/sign-app.sh`)
- Modify tests: `Tests/MacMoshKitTests/AppBundleTests.swift:171`, `Tests/MacMoshKitTests/BuildPathsTests.swift:18,34` (the anchor only)
- Test: `Tests/MacMoshHostTests/ReleaseSignAppTests.swift` (new)

**Interfaces.** Consumes the harness (Task 1). Produces, for Task 14's `sign` job and for `build-app.sh`:
- `scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> --adhoc`
- `scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> --identity <name or SHA-1> [--keychain <file>]`
- Usage (exit 2), one line: `usage: scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> (--adhoc | --identity <name or SHA-1> [--keychain <file>])`, for: a missing `--app` or `--entitlements`, neither or both of `--adhoc` and `--identity`, `--keychain` with `--adhoc`, an option without its value, an unknown word.
- Failures (exit 1, `sign-app.sh: FAILED: `): `<app> has no Contents/Helpers/macmosh.`; `<file> does not exist.` (entitlements); `the keychain <file> does not exist.`; `with --keychain the identity is the certificate's SHA-1 (40 hexadecimal digits).`
- It runs, helper first, then the app, exactly build-app.sh's two commands: ad hoc `codesign --force --options runtime --entitlements <file> --sign - <path>`; with an identity `codesign --force --options runtime --timestamp --entitlements <file> [--keychain <file>] --sign <identity> <path>`. It does not verify (build-app.sh's one `codesign --verify --deep --strict` stays where it is; the release checks verify). It prints `sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app (ad hoc)` or `(Developer ID)`, never the identity.
- `build-app.sh` keeps its two `echo` lines and `how=`, and replaces the arrays and the two calls by one call each way: `scripts/sign-app.sh --app "$app" --entitlements "$entitlements" --adhoc` and `scripts/sign-app.sh --app "$app" --entitlements "$entitlements" --identity "$MACMOSH_SIGN_IDENTITY"`. The new anchor of the three order tests is the text `scripts/sign-app.sh --app "$app"` (its first occurrence).

- [ ] **Step 1: Write the failing tests.** In `ReleaseSignAppTests.swift`, with `ReleaseHarness(scripts: ["sign-app.sh"], standInBuild: false)` and a stand-in app tree made by the test (`repo/dist/x/MacMosh.app/Contents/Helpers/macmosh` and `Contents/MacOS/MacMosh`, plus `repo/App/MacMosh.entitlements` copied by the harness):
```swift
@Test func signsAdHocHelperFirst() throws { … // run(["--app","dist/x/MacMosh.app","--entitlements","App/MacMosh.entitlements","--adhoc"], script: "sign-app.sh")
    #expect(steps(h) == ["codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - dist/x/MacMosh.app/Contents/Helpers/macmosh",
                         "codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - dist/x/MacMosh.app"]) }
@Test func signsWithAHashFromOneKeychain() throws { … // --identity ABCDEF…01 --keychain <runner-temp>/k.keychain-db (file made by the test)
    // both calls contain "--timestamp --entitlements App/MacMosh.entitlements --keychain <k> --sign ABCDEF0123456789ABCDEF0123456789ABCDEF01" }
@Test func neverPrintsTheIdentity() throws { … // --identity "Stand-in Signer (TEAM000000)"; exit 0; stdout+stderr lack "Stand-in Signer" }
@Test(arguments: [/* each usage shape above */]) func refusesAWrongShape(_ arguments: [String]) throws { … exit 2, stderr == usage + "\n", no codesign call }
@Test(arguments: [/* each FAILED sentence above, with the arguments that cause it */]) func refuses(_ arguments: [String], _ sentence: String) throws { … }
@Test func theBuildScriptSignsThroughSignApp() throws {   // reads scripts/build-app.sh
    // contains both calls above; contains no "codesign --force"; "signing ad hoc." and "signing with the Developer ID certificate" stay;
    // the ad hoc call comes after `if [ "$adhoc" -eq 1 ]; then` and the identity call after the `else` }
```
  And change the three anchors in `AppBundleTests.swift` and `BuildPathsTests.swift` to `scripts/sign-app.sh --app "$app"`; their order assertions stay as they are.
- [ ] **Step 2: Run** `swift test --filter "ReleaseSignAppTests|AppBundleTests|BuildPathsTests"` · Expected: FAIL (no `sign-app.sh`; the three anchors not found).
- [ ] **Step 3: Implement** `sign-app.sh` (header comment: what it signs, in which order, both forms, that it never verifies and never prints the identity) and the `build-app.sh` change, with one header line: `scripts/sign-app.sh signs the command, then the app; scripts/build-app.sh and the release's Sign stage both call it.` Add the `check.sh` lines.
- [ ] **Step 4: Run** the same filter, then `shellcheck scripts/sign-app.sh scripts/build-app.sh` · Expected: PASS; no findings.
- [ ] **Step 5: Commit.** `git add scripts/sign-app.sh scripts/build-app.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseSignAppTests.swift Tests/MacMoshKitTests/AppBundleTests.swift Tests/MacMoshKitTests/BuildPathsTests.swift && git commit -m "sign-app.sh: build-app.sh's signing, on its own, so the release can sign with a hash from one keychain"`

### Task 3: scripts/release-tag-gate.sh

**Files:** Create `scripts/release-tag-gate.sh` (mode 100755); modify `scripts/check.sh` (`echo "check.sh: shellcheck scripts/release-tag-gate.sh"`, `shellcheck scripts/release-tag-gate.sh`); test `Tests/MacMoshHostTests/ReleaseTagGateTests.swift`.

**Interfaces.** Produces, for the producer (`validate-tag`, `build`) and the protected workflow (`authorize`, `verify-handoff`, `sign`), and for Task 10 (which parses the context):
```
usage: scripts/release-tag-gate.sh context --ref <ref> --sha <commit> --output <file> [--zip <MacMosh-unsigned.zip>]
       scripts/release-tag-gate.sh authorize --context <file> --event <event> --head-branch <branch> --head-sha <commit> --main <ref> --workflow-sha <commit> --evidence <file>
```
**The context file** (`release-context.json`), written byte for byte in this shape, keys in this order, two-space indent, one key per line, ending in a newline; `zip_sha256` only with `--zip`; for a trial `tag` and `tag_object` are empty strings:
```json
{
  "schema": 1,
  "kind": "release",
  "tag": "v0.1.0",
  "version": "0.1.0",
  "commit": "<40 lowercase hex>",
  "tag_object": "<40 lowercase hex>",
  "zip_sha256": "<64 lowercase hex>"
}
```
Every reader (this script's `authorize`, the workflows' steps, `release-approve.sh`) reads a key with `sed -n 's/^  "<key>": "\{0,1\}\([^"]*\)"\{0,1\},\{0,1\}$/\1/p'`, never `jq`, so the file must keep this shape.

**`context`**, checks in this order, each a `release-tag-gate.sh: FAILED: ` sentence and exit 1:

| # | Check | Sentence |
|---|---|---|
| 1 | ref is `refs/tags/vX.Y.Z` (kind release) or exactly `refs/heads/main` (kind trial) | `the ref <ref> is neither refs/tags/vX.Y.Z nor refs/heads/main.` |
| 2 | sha is 40 lowercase hex | `<sha> is not a full commit SHA.` |
| 3 | `git rev-parse HEAD` = sha | `the checkout is at <head>, not <sha>.` |
| 4 | release: `git cat-file -t refs/tags/<tag>` is `tag` | `<tag> is a lightweight tag; a release tag is annotated (git tag -a).` (no such ref: `the tag <tag> is not in this checkout.`) |
| 5 | release: `git rev-parse refs/tags/<tag>^{commit}` = sha | `the tag <tag> names <peeled>, not <sha>.` |
| 6 | the version line reads | `could not read the app's version from Sources/MacMoshKit/MacMoshKit.swift.` |
| 7 | release: version = tag without `v` | `the tag says <X.Y.Z>, but Sources/MacMoshKit/MacMoshKit.swift says <version>.` |
| 8 | `git status --porcelain` prints nothing | `the checkout has changes that are not committed.` |
| 9 | with `--zip`: the file exists | `<zip> does not exist.` |
| 10 | with `--zip`: `unzip -Z1` lists, of the entries that do not end in `/`, exactly the allowlist below, none with a `..` part or a leading `/` | `the zip does not hold exactly the app's files (first difference: <entry>).` |

The allowlist (Review Focus 1): `MacMosh.app/Contents/Info.plist`, `MacMosh.app/Contents/MacOS/MacMosh`, `MacMosh.app/Contents/Helpers/macmosh`, `MacMosh.app/Contents/Resources/Assets.car`, `MacMosh.app/Contents/Resources/AppIcon.icns`, `MacMosh.app/Contents/_CodeSignature/CodeResources` (`build-app.sh:126-131, 188-190`; the last is written by signing a bundle). The allowlist is exact and never grows a pattern: the zip is made with `ditto -c -k --norsrc --noextattr --noacl --keepParent`, which writes no `._` entries (Review Focus 1, settled by a probe); a zip made with plain `ditto -c -k --keepParent` holds `._` entries and is refused by row 10, which is right. If Step 4 shows anything else, the builder stops and reports to the coordinator instead of widening the list.

On success it writes the file (overwriting) and prints `release-tag-gate.sh: <kind> <tag or main> at <sha> (version <version>)`, and with `--zip` also `release-tag-gate.sh: zip sha256 <hex>`. The SHA-256 is the first word of `sha256sum <zip>` when `command -v sha256sum` succeeds, else of `shasum -a 256 <zip>`.

**`authorize`**, run from the checkout of `main`'s workflow commit (full history, tags fetched). It prints on stdout only six lines, `kind=…`, `tag=…`, `version=…`, `commit=…`, `ref=…`, `workflow_sha=…` (`ref` is `refs/tags/<tag>` or `refs/heads/main`), for `>> "$GITHUB_OUTPUT"`; its other messages go to stderr, and on success the last of them is the fixed log line `release-tag-gate.sh: workflow commit <40 hex>` (Task 10 reads it). On success it also writes `--evidence` (`evidence-authorize.json`) in the context's one-key-per-line shape, keys in this order: `schema` 1, `stage` `authorize`, `kind`, `commit`, `workflow_sha`. Checks in order (`release-tag-gate.sh: FAILED: `):

| # | Check | Sentence |
|---|---|---|
| 1 | event `push` with head branch `vX.Y.Z` → release; event `workflow_dispatch` with head branch `main` → trial | `the producer run's event <event> on <branch> is neither a pushed release tag nor a hand-started run on main.` |
| 2 | the context file has the exact shape (each key present, `schema` 1, hex lengths) | `<file> is not a release context this gate wrote.` |
| 3 | the context's kind = the event's | `the context says <kind>, but the event makes this a <kind>.` |
| 4 | the context's commit = head sha | `the context names <commit>, but the producer ran on <sha>.` |
| 5 | release: context tag = head branch, version = tag without `v` | `the context names <tag> <version>, but the producer ran for <branch>.` |
| 6 | release: `refs/tags/<tag>` is an annotated tag whose object is the context's `tag_object` and peels to head sha | `the tag <tag> here is not the annotated tag the producer read (tag object or commit differs).` |
| 7 | `git rev-list --first-parent <main>` lists head sha | `the commit <sha> is not on main's first-parent history.` |
| 8 | `--workflow-sha` is 40 lowercase hex and `git rev-parse HEAD` equals it | `the checkout is at <head>, not the workflow commit <sha>.` |

- [ ] **Step 1: Write the failing tests** (`ReleaseTagGateTests`, `ReleaseHarness(scripts: ["release-tag-gate.sh"], standInBuild: false)`; the harness repo's `main` holds the version line 0.1.0; the tests make the tags with the real git through `h.git`):
  - `writesTheContextOfAReleaseTag`: `git tag -a v0.1.0 -m "MacMosh 0.1.0 (#7)"`; `context --ref refs/tags/v0.1.0 --sha <HEAD> --output <runner-temp>/c.json` exits 0; the file equals, byte for byte, the shape above without `zip_sha256`, with HEAD and the tag object from `git rev-parse refs/tags/v0.1.0`.
  - `writesTheContextOfATrial`: `--ref refs/heads/main`: kind `trial`, empty tag and tag object.
  - `refusesEachContextCheck`, one argument per row and per sentence: row 1 `refs/heads/try`; row 2 `HEAD~0` as sha; row 3 the parent commit's full SHA as `--sha` while the checkout is at HEAD; row 4 a lightweight tag `v0.1.0`, and `--ref refs/tags/v0.1.0` with no such tag (the "not in this checkout" sentence); row 5 an annotated tag `v0.1.0` on the parent commit with `--sha` HEAD; row 6 a committed change that removes the version line; row 7 an annotated tag `v0.2.0` on HEAD; row 8 an untracked file; row 9 `--zip` naming a missing file. Each with its exact sentence and exit 1, and no output file written. (Row 10 has its own tests below.)
  - `theGateAcceptsAZipMadeByTheRealDitto`: the test makes `repo/dist/z/MacMosh.app` with the six allowlisted files (any bytes), runs `/usr/bin/xattr -w com.example.standin yes` on `Contents/MacOS/MacMosh`, zips with `/usr/bin/ditto -c -k --norsrc --noextattr --noacl --keepParent` (the producer's exact command) into `repo/dist/MacMosh-unsigned.zip`, and `context … --zip dist/MacMosh-unsigned.zip` exits 0, writes `zip_sha256` equal to `CryptoKit.SHA256` of the file, and prints the `zip sha256` line.
  - `theGateRefusesAPlainDittoZip`: the same app zipped with `/usr/bin/ditto -c -k --keepParent` (no `--norsrc`): row 10's sentence, its first difference a `._` entry.
  - `theGateRefusesAZipWithAnExtraFile` (a seventh file, `Contents/Resources/extra.txt`) and `…AMissingFile` (no `AppIcon.icns`) and `…AnEntryOutsideTheApp` (a zip made with `/usr/bin/zip` holding `../x`, if `/usr/bin/zip` exists; else the test records `Issue.record` only when missing on macOS, where it always ships): row 10's sentence names the first difference.
  - `authorizesARelease` and `authorizesATrial` (`--workflow-sha` HEAD): exit 0, stdout exactly the six lines, the last stderr line `release-tag-gate.sh: workflow commit <HEAD>`, and the evidence file byte for byte the shape above.
  - `refusesEachAuthorizeCheck`, one argument per row 1 to 8 (event `pull_request`; `workflow_dispatch` on `try`; a context with a missing key; kind `trial` for a push; another commit; another tag name; the tag deleted and made again on the same commit, so its object differs; a commit on a side branch merged with `--no-ff`, which is not first-parent; `--workflow-sha` the parent commit), each sentence exact, stdout empty, no evidence file written.
  - `theGateRunsOnLinuxTools`: the script text has none of `plutil`, `shasum -a 256 "` without the `command -v sha256sum` branch, `sed -i`, `date -d`, `readlink -f`, `mapfile`.
- [ ] **Step 2: Run** `swift test --filter ReleaseTagGateTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, with the `check.sh` lines. Header comment: both modes, the context's exact shape and that readers parse it with `sed`, that it runs on macOS and Linux.
- [ ] **Step 4: Run** the filter and `shellcheck scripts/release-tag-gate.sh` · Expected: PASS, no findings. If `theGateAcceptsAZipMadeByTheRealDitto` fails because `ditto --norsrc` still wrote other entries, stop and report (the allowlist rule above).
- [ ] **Step 5: Commit.** `git add scripts/release-tag-gate.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseTagGateTests.swift && git commit -m "release-tag-gate.sh: the release context of a tag or a trial, the zip's exact files, and the check from main"`

### Task 4: scripts/release-checks.sh built, with the recorded SDK (issue #203)

**Files:** Create `scripts/release-checks.sh` (mode 100755); modify `scripts/check.sh` (`echo "check.sh: shellcheck scripts/release-checks.sh"`, `shellcheck scripts/release-checks.sh`); test `Tests/MacMoshHostTests/ReleaseChecksTests.swift`.

**Interfaces.** Produces, for Tasks 5, 6, 13, 14 and 16. Usage (exit 2), all four lines every time:
```
usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X.Y|record> [--check <name>]
       scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team] [--identity-sha1-file <file>] [--check <name>]
       scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>
       scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>
```
Check names: `built` has `arm64`, `build-paths`, `sample-menu`, `version`, `sdk`; `signed` has `signature`, `entitlements`, `runtime`, `timestamp`, `arm64`, `build-paths`, `sample-menu`, `version`, `identity`, `team`. Without `--check` a stage runs all its checks in that order, one check at a time, each check over `Contents/MacOS/MacMosh` (for `signed` checks that take the bundle, `MacMosh.app`) and then `Contents/Helpers/macmosh` before the next check starts (`signature` runs once, on the app); this one order holds for both stages and every test of Tasks 4 and 5 (`identity` only with `--identity-sha1-file`, `team` only with `--team`); `--check identity` without the file, `--check team` without `--team`, or a name the stage does not have, is a usage error. A missing `--app` folder: `release-checks.sh: FAILED: <app> does not exist.`

**`built`**, failures `release-checks.sh: FAILED: ` with release.sh's own sentences (`release.sh:165-181`), for `Contents/MacOS/MacMosh` then `Contents/Helpers/macmosh`:
- arm64: `lipo -archs` prints exactly `arm64`, else `<name> is built for <archs>; the first release is for Apple silicon (arm64) only.`
- build-paths: `LC_ALL=C grep -qaF /Users/` (never printed) finds nothing, else `<name> contains a folder path from the Mac that built it (the text /Users/).`
- sample-menu: `LC_ALL=C grep -qaF MACMOSH_SAMPLE_MENU`, else `<name> contains MACMOSH_SAMPLE_MENU, so it is not a release build.`
- version: `plutil -extract CFBundleShortVersionString raw -o - <app>/Contents/Info.plist` = `--version`, else `MacMosh.app says version <found>, not <version>.`
- sdk: from `otool -l <program>`, the second word of the first line whose first word is `sdk` after a line containing `cmd LC_BUILD_VERSION` (`awk`). Prints `release-checks.sh: <name> records sdk <found>` for each program. Unreadable: `could not read the SDK version <name> records (otool -l, LC_BUILD_VERSION).` With `--sdk X.Y` a different value: `<name> records sdk <found>, not <X.Y>; a change of the release's SDK is a decision (issue #203).` With `--sdk record` nothing stops.
- Pass line: `release-checks.sh: built: arm64 only, no build paths, no sample menu, version <version>, sdk <X.Y>` (with `record`: `…, sdk recorded, not checked`); with `--check`, `release-checks.sh: built: <name> passed`.

- [ ] **Step 1: Write the failing tests** (`ReleaseChecksTests`, `ReleaseHarness(scripts: ["release-checks.sh"])`; the app is made by running the stand-in `scripts/build-app.sh --into dist/c` through `h.run([...], script: "build-app.sh")` with the fault the test needs):
  - `builtPassesAReleaseBuild`: `built --app dist/c/MacMosh.app --version 0.1.0 --sdk 15.5`: exit 0; stdout has both `records sdk 15.5` lines and ends with the pass line; the logged calls are exactly `lipo -archs …/Contents/MacOS/MacMosh`, `lipo -archs …/Contents/Helpers/macmosh`, `otool -l …/Contents/MacOS/MacMosh`, `otool -l …/Contents/Helpers/macmosh` (check by check: arm64, build-paths, sample-menu and version, which call no stand-in, then sdk).
  - `builtStopsOnEachCheck` (arguments: `intel`, `home-path`, `sample-menu`, `wrong-version`, `sdk-26`, `no-build-version`), each the exact last stderr line.
  - `builtRecordsTheSdkWithoutStoppingWhenAsked`: `--sdk record` with `sdk-26`: exit 0, prints `Contents/MacOS/MacMosh records sdk 26.5`.
  - `builtRunsOneCheckWhenAsked`: `--check sdk` calls only `otool`.
  - `refusesAWrongShape`: no stage; `built` without `--sdk`; `--check team` on `built`; `--check identity` on `signed` without the file: exit 2 and the four usage lines.
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the argument parsing for all four stages (stages not written yet stop with `release-checks.sh: FAILED: the <stage> stage is not written yet.`, replaced in Tasks 5 and 6), and `built`. Flip `theHarnessCopiesOnlyTheScriptsItIsGiven` (Task 1) to expect success. Add the `check.sh` lines.
- [ ] **Step 4: Run** `swift test --filter "ReleaseChecksTests|ReleaseHarnessTests"` and `shellcheck scripts/release-checks.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseChecksTests.swift Tests/MacMoshHostTests/ReleaseHarnessTests.swift && git commit -m "release-checks.sh built: arm64 only, no build paths, no sample menu, the version, and the SDK the programs record (issue 203)"`

### Task 5: release-checks.sh signed

**Files:** Modify `scripts/release-checks.sh`; test `Tests/MacMoshHostTests/ReleaseChecksTests.swift`.

**Interfaces.** `signed` makes `--out` (`mkdir -p`) and, for `MacMosh.app` (item `app`) then `Contents/Helpers/macmosh` (item `command`), runs the checks below; the files it writes stay in `--out` and are never printed or uploaded (they name the certificate's owner):
- signature (once, on the app): `codesign --verify --deep --strict --verbose=2 <app>`, else `the signature of <app> did not verify (codesign --verify --deep --strict).`
- entitlements: as `release.sh:142-155`, files `entitlements-expected.xml`, `entitlements-<item>.plist`, `entitlements-<item>.xml`; sentence `the entitlements on <name> are not exactly those of App/MacMosh.entitlements.` (the entitlements file is read relative to the current folder, which is the checkout in every caller).
- runtime and timestamp: each of the two checks runs `codesign --display --verbose=4 <path> > <out>/signature-<item>.txt 2>&1` itself, for app then command (overwriting the file, so no check reads another check's file or a stale one, and each can run alone in a fresh job step), then `release.sh:158-163`'s grep and sentence (runtime: `<name> does not have the hardened runtime switched on.`; timestamp: `<name> has no secure timestamp.`). `--verbose=4` because Agent Inbox's releases read `TeamIdentifier=` there (`macos-release-gates.mjs:355-366`).
- team: `APPLE_TEAM_ID` empty: `APPLE_TEAM_ID is empty, so the team cannot be checked.`; then, like runtime and timestamp, it runs `codesign --display --verbose=4 <path> > <out>/signature-<item>.txt 2>&1` itself for app then command, and the `TeamIdentifier=` line differs from `TeamIdentifier=$APPLE_TEAM_ID`: `the signature on <name> is not from the team in APPLE_TEAM_ID.`
- identity: the file holds one line of 40 hex digits (any case), else `<file> does not hold a certificate's SHA-1 (40 hexadecimal digits).`; `codesign --display --extract-certificates <out>/certificate-<item>- <path>` then `openssl x509 -inform DER -in <out>/certificate-<item>-0 -noout -fingerprint -sha1`, read as: the text after the first `=`, colons removed, upper case; missing: `could not read the certificate that signed <name>.`; different: `the certificate that signed <name> is not the one import-signing.sh imported.`
- arm64, build-paths, sample-menu, version: `built`'s (no `sdk`).
- Pass line: `release-checks.sh: signed: signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version <version>` plus `, identity` and `, team` when checked; with `--check`, `release-checks.sh: signed: <name> passed`.

- [ ] **Step 1: Write the failing tests:**
  - `signedRunsEveryCheckInOrder`: `signed --app dist/c/MacMosh.app --version 0.1.0 --out dist/c/checks --team --identity-sha1-file <runner-temp>/id.sha1` (file holds `ABCDEF0123456789ABCDEF0123456789ABCDEF01`) with `APPLE_TEAM_ID=TEAM000000`: exit 0; the logged codesign, openssl and lipo calls are exactly, in this order (the check order of Task 4, each check over app then command): `codesign --verify --deep --strict --verbose=2` app; `codesign --display --entitlements - --xml` app, command; `codesign --display --verbose=4` app, command (runtime); the same two again (timestamp); `lipo -archs` MacOS/MacMosh, Helpers/macmosh (arm64; build-paths, sample-menu and version call no stand-in); `codesign --display --extract-certificates` app then `openssl x509 -inform DER …`, the same for command (identity); `codesign --display --verbose=4` app, command (team).
  - `signedStopsOnEachCheck` (arguments: `verify-fails`, `extra-entitlement`, `no-runtime`, `no-timestamp`, `helper-no-timestamp`, `other-team`, `other-certificate`, `intel`, `home-path`, `sample-menu`, `wrong-version`), each its exact sentence; plus an empty `APPLE_TEAM_ID` and an identity file holding `xyz`.
  - `signedReadsEveryFingerprintShape` (Review Focus 2): with no fault, `old-openssl` and `spaced-openssl`, exit 0.
  - `signedKeepsTheOwnerOffTheTerminal`: stdout and stderr contain neither `Stand-in Signer` nor `TEAM000000`, and `dist/c/checks/signature-app.txt` contains `Authority=Stand-in Signer (TEAM000000)`.
  - `eachCheckRunsAlone`: for every `signed` name, in a fresh harness each time (an empty `--out` folder, as each job step of Task 14 starts), `--check <name>` exits 0, prints `release-checks.sh: signed: <name> passed`, and logs only that check's calls from the list above; for `team` (with `--team` and `APPLE_TEAM_ID=TEAM000000`) exactly `codesign --display --verbose=4 dist/c/MacMosh.app` and `codesign --display --verbose=4 dist/c/MacMosh.app/Contents/Helpers/macmosh`.
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL on the new tests.
- [ ] **Step 3: Implement** `signed`.
- [ ] **Step 4: Run** the filter and `shellcheck scripts/release-checks.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh Tests/MacMoshHostTests/ReleaseChecksTests.swift && git commit -m "release-checks.sh signed: the signature, entitlements, runtime, timestamp, team and certificate, each its own check"`

### Task 6: release-checks.sh notarized and download

**Files:** Modify `scripts/release-checks.sh`; test `Tests/MacMoshHostTests/ReleaseChecksTests.swift`.

**Interfaces.**
- **`notarized`:** `spctl --status` must print a line `assessments enabled`, else `Gatekeeper is off on this Mac (spctl --status: <its answer>), so its answer would prove nothing.` Then `spctl --assess --type execute -vv <app> > <out>/gatekeeper.txt 2>&1`, exit 0, else `Gatekeeper did not accept <app> (<its source= line>); its whole answer is in <out>/gatekeeper.txt.` Pass: `release-checks.sh: notarized: Gatekeeper accepted <app> (<source= line>)`.
- **`download`:** `ditto -c -k --keepParent <app> <out>/MacMosh-<version>.zip`; `base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}; check=$(mktemp -d "${base%/}/macmosh-download.XXXXXXXX")`, moved to `"$HOME/.Trash/"` by an EXIT trap (as `release.sh:256-264`); `ditto -x -k` into it; on `<check>/MacMosh.app`: `codesign --verify --deep --strict --verbose=2`, `xcrun stapler validate`, `spctl --assess --type execute -vv > <out>/gatekeeper-download.txt 2>&1`. A failure renames the zip to `NOT-FOR-RELEASE-MacMosh-<version>.zip` and stops with `release.sh:274-277`'s sentence, `release-checks.sh: FAILED: the copy unpacked from MacMosh-<version>.zip <did not verify | has no valid ticket | was not accepted by Gatekeeper (<source= line>)>, so the zip is renamed NOT-FOR-RELEASE-MacMosh-<version>.zip and has no checksum.` Then `(cd <out> && shasum -a 256 MacMosh-<version>.zip) > <out>/MacMosh-<version>.zip.sha256`. Pass: `release-checks.sh: download: the unpacked copy passed; MacMosh-<version>.zip SHA-256 <hex>`.

- [ ] **Step 1: Write the failing tests** (the stapled app is the stand-in build plus `Contents/stand-in-ticket`, made by running the stand-in `xcrun stapler staple`):
  - `notarizedAsksWhetherGatekeeperIsOnFirst`: calls `spctl --status`, then `spctl --assess --type execute -vv dist/c/MacMosh.app`; the pass line names `source=Notarized Developer ID`.
  - `notarizedStops` (arguments: `gatekeeper-off`, `gatekeeper-rejects`): exact sentences; with `gatekeeper-off` no `--assess` call.
  - `downloadMakesTheZipFromTheStappledAppAndChecksTheCopy`: the calls are `ditto -c -k --keepParent …`, `ditto -x -k … <runner-temp>/macmosh-download.`, then verify, validate and assess on that folder's `MacMosh.app` (prefix match, as `ReleaseScriptTests.swift:184`); the `.sha256` equals `<CryptoKit hex>  MacMosh-0.1.0.zip\n`; the zip unpacked by the test holds `stand-in-ticket`; `<runner-temp>` has no `macmosh-download.` folder and `home/.Trash` has one.
  - `downloadRenamesAZipWhoseCopyFails` (argument `copy-gatekeeper-rejects`): the sentence; `NOT-FOR-RELEASE-MacMosh-0.1.0.zip` present, no `MacMosh-0.1.0.zip`, no `.sha256`.
- [ ] **Step 2: Run** `swift test --filter ReleaseChecksTests` · Expected: FAIL on the new tests. (The stand-in `spctl`'s copy rule, "a path not under `dist/`", already covers `<runner-temp>` paths.)
- [ ] **Step 3: Implement** both stages.
- [ ] **Step 4: Run** the filter and `shellcheck scripts/release-checks.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/release-checks.sh Tests/MacMoshHostTests/ReleaseChecksTests.swift && git commit -m "release-checks.sh notarized and download: Gatekeeper, once it is on, and the zip people download, checked as an unpacked copy"`

### Task 7: scripts/import-signing.sh

**Files:** Create `scripts/import-signing.sh` (mode 100755); modify `scripts/check.sh` (`echo "check.sh: shellcheck scripts/import-signing.sh"`, `shellcheck scripts/import-signing.sh`); test `Tests/MacMoshHostTests/ReleaseImportSigningTests.swift`.

**Interfaces.** Produces, for the `sign` job and Task 5's `--identity-sha1-file`:
- `scripts/import-signing.sh import` and `scripts/import-signing.sh cleanup`; anything else exit 2 with `usage: scripts/import-signing.sh import|cleanup`.
- Paths: state folder `$RUNNER_TEMP/macmosh-signing` holding `signing.keychain-db`, `developer-id.p12` (deleted as soon as it is imported, and by the failure trap) and `keychains-before.txt`; the hash file `$RUNNER_TEMP/macmosh-identity.sha1` (40 upper-case hex digits and a newline), outside the state folder so `cleanup` keeps it.
- **`import`**, in this order, each failure `import-signing.sh: FAILED: ` and exit 1, and on any failure the EXIT trap runs `cleanup`'s work first:
  1. `RUNNER_TEMP` empty: `RUNNER_TEMP is empty; this runs only in a GitHub Actions job.`
  2. Each of `APPLE_DEVELOPER_ID_P12_BASE64`, `APPLE_DEVELOPER_ID_P12_PASSWORD`, `APPLE_DEVELOPER_IDENTITY`, `APPLE_TEAM_ID` empty, in that order: `<NAME> is empty; set it in the macos-release environment.`
  3. Print `import-signing.sh: openssl answers as <the first line of openssl version>` (so the trial records the runner's openssl, Review Focus 2). `umask 077`; `mkdir -p` the state folder; `security list-keychains -d user > keychains-before.txt`.
  4. `printf '%s' "$APPLE_DEVELOPER_ID_P12_BASE64" | base64 -d > developer-id.p12`; then `base64 -i developer-id.p12` must equal the variable: else `APPLE_DEVELOPER_ID_P12_BASE64 is not one unbroken base64 text, so it was not decoded.`
  5. `password=$(openssl rand -hex 32)`; `security create-keychain -p "$password" K`; `security set-keychain-settings -lut 21600 K`; `security unlock-keychain -p "$password" K`; `security import developer-id.p12 -k K -P "$APPLE_DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign > <state>/import.txt 2>&1`, failing: `the certificate file did not import; APPLE_DEVELOPER_ID_P12_PASSWORD may be wrong, or APPLE_DEVELOPER_ID_P12_BASE64 is not the .p12 file.` (`import.txt` is never printed). Then `rm -f -- "$p12"` (open point 4).
  6. `security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" K > /dev/null`; `security list-keychains -d user -s K <each saved keychain>` (the saved lines, quotes stripped, as `import-apple-signing.sh:22-64`).
  7. `security find-identity -v -p codesigning K` lines containing `"$APPLE_DEVELOPER_IDENTITY"` (with its quotes): not exactly one: `the keychain holds <n> identities named in APPLE_DEVELOPER_IDENTITY, not exactly one.`
  8. `security find-certificate -c "$APPLE_DEVELOPER_IDENTITY" -p K | openssl x509 -noout -subject` must match `OU[[:space:]]*=[[:space:]]*$APPLE_TEAM_ID([,/]|$)` (`grep -Eq`, as `import-apple-signing.sh:133-138`): else `the certificate is not from the team in APPLE_TEAM_ID.`
  9. The same PEM through `openssl x509 -noout -fingerprint -sha1`, read as in Task 5: not 40 hex digits: `could not read the certificate's SHA-1.`; the one identity line of step 7 must contain that hash (any case): else `the certificate's SHA-1 is not the identity the keychain lists.` Write the hash file.
  10. Print `import-signing.sh: imported one Developer ID identity into a throwaway keychain; its SHA-1 is in $RUNNER_TEMP/macmosh-identity.sha1` (the variable's name, as written) and clear the trap.
- **`cleanup`:** when `keychains-before.txt` exists, restore the list from it; `security delete-keychain K` when K exists; `rm -f -- "$p12"`; move `keychains-before.txt` and `import.txt` to `$HOME/.Trash/` (no secret in them); `rmdir` the state folder. It exits 0 when there is nothing to clean; a failed `delete-keychain`: `import-signing.sh: FAILED: could not remove the signing keychain <K>.` Print `import-signing.sh: removed the signing keychain` when it removed one.
- It never prints, writes to a file outside the state folder, or names in a message: the identity, the team, the password, the `.p12` or its base64.

- [ ] **Step 1: Write the failing tests** (`ReleaseImportSigningTests`; `environment` gives the four values from `ReleaseHarness.standInValues`):
  - `importsOneIdentityAndRecordsItsHash`: exit 0; the `security` calls in the order of steps 3 to 9; the log has `p12-mode 600`; the hash file holds `ABCDEF0123456789ABCDEF0123456789ABCDEF01\n`; `developer-id.p12` does not exist; the last stdout line is step 10's.
  - `theHashAndTheTeamAreReadFromEveryOpensslShape` (Review Focus 2): with no fault, `old-openssl` and `spaced-openssl`, exit 0 and the same hash file; stdout has `import-signing.sh: openssl answers as OpenSSL 4.1.0 (stand-in)` on the first run.
  - `refusesEachCheck` (arguments: `RUNNER_TEMP` unset; each of the four variables empty; a base64 value with a newline in the middle; `p12-wrong-password`; `two-identities`; `no-identity`; `other-team-certificate`): each exact sentence, exit 1.
  - `theKeyFileIsGoneAfterAnyFailure`: for every failing argument above from step 4 on, `developer-id.p12` does not exist after the run, and when a keychain was made, the log has `security delete-keychain <K>` and the restore `security list-keychains -d user -s "/Users/sample/Library/Keychains/login.keychain-db"`.
  - `noValueIsPrintedOnAnyPath` (Review Focus 4): across every run of this suite's tests (collect them in the test), stdout and stderr contain none of `Stand-in Signer`, `TEAM000000`, `stand-in-password`, the `.p12` base64, `STANDINKEY`, the issuer.
  - `cleanupRemovesTheKeychainAndKeepsTheHash`: after an import, `cleanup` exits 0; the keychain moved to `root/trash`; the state folder is gone; the hash file is there. `cleanup` on a fresh harness exits 0 and calls no `security delete-keychain`.
- [ ] **Step 2: Run** `swift test --filter ReleaseImportSigningTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, with the `check.sh` lines. Header comment: that it runs only in the `sign` job, what each variable is (names only), where the files are, that the password reaches `security import -P` on its command line as Agent Inbox's does, and the two `rm -f` lines' reason.
- [ ] **Step 4: Run** the filter and `shellcheck scripts/import-signing.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/import-signing.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseImportSigningTests.swift && git commit -m "import-signing.sh: the certificate in a throwaway keychain, exactly one identity of the team, recorded by its SHA-1"`

### Task 8: scripts/notarize.sh

**Files:** Create `scripts/notarize.sh` (mode 100755); modify `scripts/check.sh` (`echo "check.sh: shellcheck scripts/notarize.sh"`, `shellcheck scripts/notarize.sh`); test `Tests/MacMoshHostTests/ReleaseNotarizeTests.swift`.

**Interfaces.** Produces, for the `notarize` job: `scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>`; any other shape exit 2 with `usage: scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>`. In this order, failures `notarize.sh: FAILED: `, exit 1:
1. Each of `APPLE_NOTARY_PRIVATE_KEY_BASE64`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` empty: `<NAME> is empty; set it in the macos-release environment.`; the zip or the app missing: `<path> does not exist.`
2. `umask 077`; `work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/macmosh-notary.XXXXXXXX")`; `key=$work/AuthKey_$APPLE_NOTARY_KEY_ID.p8` (Agent Inbox's name, `scripts/notarize-macos.sh:21`: whether `notarytool` accepts another name is not found, so the proven one is kept; the path is never printed, Global Constraints); an EXIT trap does `rm -f -- "$key"` and `rmdir "$work"`. `printf '%s' "$APPLE_NOTARY_PRIVATE_KEY_BASE64" | base64 -d > "$key"`, round trip as Task 7 step 4: `APPLE_NOTARY_PRIVATE_KEY_BASE64 is not one unbroken base64 text, so it was not decoded.`
3. Print `notarize.sh: sending <zip name> to Apple's notary service; this waits up to 30 minutes`. `xcrun notarytool submit <zip> --key "$key" --key-id "$APPLE_NOTARY_KEY_ID" --issuer "$APPLE_NOTARY_ISSUER_ID" --wait --timeout 30m --output-format json > <out>/notary-submit.json 2> <out>/notary-submit.err || true`. `id=$(plutil -extract id raw -o - <out>/notary-submit.json)`, `status` likewise (both empty when that fails). No id: first print what notarytool said on stderr, because `<out>` is never uploaded and the agent must tell a passing fault from a real one (design section 4's recovery; today's `release.sh:201-203` prints it too): each line of `notary-submit.err` and then of `notary-submit.json`, prefixed `notarize.sh: notarytool said: `, with every occurrence of the key ID's and the issuer's values replaced by their names (bash's own `${line//"$APPLE_NOTARY_KEY_ID"/APPLE_NOTARY_KEY_ID}` and the same for `APPLE_NOTARY_ISSUER_ID`, so no value stands on a command line; the key's path, which holds the key ID, is masked by the same replacement); then the sentence `notarytool could not send <zip name> to Apple; what it said is above.` Empty status or `In Progress`: `Apple had not finished after 30 minutes; submission <id> goes on without this run.`
4. `xcrun notarytool log "$id" <out>/notary-log.json --key "$key" --key-id … --issuer …`, failing: `could not download Apple's notary log for submission <id>, so nothing was stapled.` Its `jobId` = id, `archiveFilename` = the zip's name and `sha256` = the zip's `shasum -a 256` (lower case), else `Apple's notary log is not for submission <id> of <zip name> (job ID, file name or SHA-256 differ), so nothing was stapled.` Then the issue lines exactly as `release.sh:213-229` with the prefix `notarize.sh: ` (Agent Inbox fails on any issue; this design lists them, Contradictions 10). The submission's status not `Accepted`: `Apple's answer is <status>, not Accepted, so nothing was stapled; the whole log is in <out>/notary-log.json.` Then the log's own `status` must be `Accepted` and its `statusCode` `0`, as Agent Inbox checks (`scripts/macos-release-gates.mjs:239-241`), else `Apple's notary log for submission <id> says <status> (status code <code>), not Accepted, so nothing was stapled; the whole log is in <out>/notary-log.json.` Print `notarize.sh: Apple accepted submission <id>`.
5. Stapling, for `staple` then `validate`, each up to 5 tries: `xcrun stapler <action> <app> > <out>/stapler-<action>.txt 2>&1`, then that file is copied to stderr; exit 0 ends the action; output containing one of the four markers of the Sources table before the fifth try prints `notarize.sh: xcrun stapler <action> hit a passing fault; trying again in <s> seconds (try <k> of 5)` and runs `sleep <s>` with s = 15, 30, 60, 120; anything else, or a fifth failure: `xcrun stapler <action> <app> failed after <k> tries; its output is above.`
6. Write `<out>/notary-receipt.json`, this shape, one key per line, as Task 3's file:
```json
{
  "schema": 1,
  "submission_id": "2efe2717-0000-4000-8000-000000000036",
  "status": "Accepted",
  "zip_sha256": "<64 hex>",
  "stapled": true
}
```
   and print `notarize.sh: stapled and validated <app>`.

- [ ] **Step 1: Write the failing tests** (`ReleaseNotarizeTests`; the three values from `ReleaseHarness.standInValues`; the zip made with the real `ditto` from the stand-in app):
  - `notarizesStaplesAndWritesTheReceipt`: exit 0; the calls in order: `xcrun notarytool submit dist/c/for-notary.zip --key <runner-temp>/macmosh-notary.` (prefix) `… --key-id STANDINKEY --issuer 00000000-0000-4000-8000-0000000000aa --wait --timeout 30m --output-format json`, `key-file 600`, the log call, `stapler staple`, `stapler validate`; the receipt is byte for byte the shape above with the zip's SHA-256; stdout has `notarize.sh: Apple's notary log lists 1 issue(s):` and `  warning: MacMosh.app/Contents/Helpers/macmosh: stand-in warning`.
  - `stopsBeforeStapling` (arguments: `json-upload-fails`, `json-notary-unfinished`, `log-fails`, `log-other-sha`, `json-notary-invalid`, `log-not-accepted`): each exact last stderr line; no `stapler` call. For `json-upload-fails` the line before the sentence is `notarize.sh: notarytool said: Error: stand-in upload failure for key APPLE_NOTARY_KEY_ID, issuer APPLE_NOTARY_ISSUER_ID`.
  - `retriesAPassingStapleFault`: `staple-passing-once`: exit 0; the log has `sleep 15` once and two `stapler staple` calls. `staple-passing-always`: exit 1, `sleep 15`, `sleep 30`, `sleep 60`, `sleep 120`, five tries, the "failed after 5 tries" sentence. `validate-fails`: one try, "failed after 1 tries".
  - `theKeyFileIsGoneAfterEveryRun`: after the success and after each failure above, `<runner-temp>` holds no `macmosh-notary.` folder; for the success, `key-file 600` proves the file existed while it was used.
  - `noValueIsPrintedOnAnyPath`: as in Task 7, for every run here, `json-upload-fails` included (whose stand-in stderr holds both values).
  - `refusesAWrongShapeAndMissingValues`: usage; each variable empty; a missing zip.
- [ ] **Step 2: Run** `swift test --filter ReleaseNotarizeTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, with the `check.sh` lines. The sentence "failed after 1 tries" is accepted as written (one sentence shape for all counts).
- [ ] **Step 4: Run** the filter and `shellcheck scripts/notarize.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/notarize.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseNotarizeTests.swift && git commit -m "notarize.sh: the team key in a private file, Apple's answer and log checked, the ticket stapled with Agent Inbox's retry"`

### Task 9: The stand-in gh and the recorded replies

**Files:** Modify `Tests/MacMoshHostTests/Support/ReleaseStandIns.swift` (the `gh` body); create `Tests/MacMoshHostTests/Fixtures/release-approve/*.json` and `*.txt`; modify `Package.swift` (`MacMoshHostTests` gains `exclude: ["Fixtures"]`); test `Tests/MacMoshHostTests/ReleaseRepliesTests.swift`.

**Interfaces.** Produces, for Tasks 10 and 15:
- **The stand-in `gh`.** It logs `gh $*`. For `api`: the method is `GET` unless `--method`/`-X` says otherwise; the path is the first word that is not an option and not an option's value. The options that take a value (the next word is skipped): `--method`, `-X`, `--jq`, `-q`, `-f`, `--raw-field`, `-F`, `--field`, `--input`, `-H`, `--header`, `--repo`, `-R`; the options without one: `--paginate`, `--include`, `-i`, `--silent`, `--verbose`; any other word starting with `-` exits 97. `--paginate` changes nothing (each reply file is one page). The path is then turned into a file name: with `repos/<owner>/<name>/` and any `?query` removed, `/` turned into `_`, and the method prefixed: `GET_actions_runs_1001.json`. It answers from `$STANDIN_REPLIES/<that name>`; when the file is missing it prints `{"message":"Not Found","status":"404"}` on stdout and `gh: Not Found (HTTP 404)` on stderr and exits 1, as the real `gh` does. A file `<name>.status` beside it, holding a number, makes the reply that HTTP status (exit 1 unless 2xx); a reply file that is empty with a `.status` of `204` prints nothing and exits 0 (the real `DELETE releases/<id>` answers 204 with no body), so `PublishReplies` writes `DELETE_releases_42.json` empty with `DELETE_releases_42.json.status` holding `204`. Every reply file read is appended to `$STANDIN_REPLIES/read.txt`, one name per line. `--include` puts `HTTP/2.0 <status> <reason>` and an empty line first. `--jq EXPR` runs the jq the harness found as `<jq> -r EXPR` on the body. `-f k=v`, `-F k=v` (with `@file` read) and `--input file` are written, one `k=v` per line, to `$STANDIN_REPLIES/requests/<n>-<METHOD>-<name>.txt`. `run download <id> -n <name> -D <dir>` copies `$STANDIN_REPLIES/artifacts/<id>/<name>/*` into `<dir>`, or prints `no artifact matches any of the names or patterns provided` and exits 1. `run view --job <id> --log` prints `$STANDIN_REPLIES/logs/<id>.txt`. `release upload <tag> <files> --repo R` copies the files into `$STANDIN_REPLIES/uploaded/`; `release download <tag> -p <p>… -D <dir> --repo R` copies the matching files from `$STANDIN_REPLIES/uploaded/` (or from `published/` when that folder exists). Faults: `upload-fails` (exit 9), `download-differs` (one byte of the copied zip changed), `patch-fails` (a `PATCH` exits 1 after logging), `tag-moves-after-upload` (after a `release upload`, `GET_git_ref_tags_<tag>.json` answers with the object of `GET_git_ref_tags_<tag>.moved.json`). Anything else exit 97. `STANDIN_REPLIES` is `root/replies`.
- **The recorded replies.** Under `Tests/MacMoshHostTests/Fixtures/release-approve/`, one file per request the approval script makes on the good path of a release at the Publish stage, named as the stand-in looks them up, with placeholders `{{COMMIT}}`, `{{WORKFLOW_SHA}}`, `{{TAG_OBJECT}}`, `{{BETWEEN}}`, `{{ZIP_SHA256}}` that `ApprovalReplies.write(to:h:stage:kind:)` (a helper in `ReleaseRepliesTests.swift`'s file scope, `internal` so Task 10 uses it) fills from the harness's real git, and with the file names' own placeholders filled the same way. The three commits are different: `{{COMMIT}}` is the tagged version commit, `{{BETWEEN}}` a later commit that touches `scripts/`, and `{{WORKFLOW_SHA}}` a later one still (HEAD) that touches only `docs/`; the protected run's `head_sha` in `GET_actions_runs_1001.json` is `{{COMMIT}}`, as Agent Inbox's runs show, and the workflow commit reaches the script only through `authorize`'s evidence (Task 10 check 9). The set: `GET_actions_runs_1001.json` (protected run), `GET_actions_runs_1001_pending_deployments.json`, `GET_actions_runs_1001_jobs.json`, `GET_actions_runs_1001_artifacts.json`, `GET_actions_runs_2001.json` (producer), `GET_git_ref_tags_v0.1.0.json`, `GET_git_tags_{{TAG_OBJECT}}.json`, `GET_pulls_7.json`, `GET_commits_{{COMMIT}}_check-runs.json`, `GET_commits_{{BETWEEN}}_pulls.json`, `GET_commits_{{BETWEEN}}_check-runs.json`, `GET_releases.json` (`[]`: no release yet, matching the 404 of latest), `GET_releases_latest.json` with `.status` 404, `artifacts/2001/release-context/release-context.json`, `artifacts/1001/evidence-authorize/evidence-authorize.json`, `artifacts/1001/protected-handoff/release-context.json`, `artifacts/1001/evidence-sign/evidence-sign.json`, `artifacts/1001/evidence-notarize/evidence-notarize.json`, `artifacts/1001/verified-publish-handoff/{MacMosh-0.1.0.zip.sha256,release-context.json}`, `logs/<job id>.txt` for authorize, verify-handoff, notarize and verify-publication (each holding the fixed lines of Task 10 in `gh run view --log`'s line shape, as recorded). For Task 15, `PublishReplies` writes release objects (`POST_releases.json`, `GET_releases_42.json`, `PATCH_releases_42.json`, `DELETE_releases_42.json` with its 204, `GET_releases.json` variants) from the recorded `releases/tags/v2.25.2` and `releases?per_page=2` shapes, cut down the same way.
- **Where they come from.** The builder records the shape of each kind of reply with exactly the GET requests listed in Global Constraints ("GitHub reads the builder may make"), each written to its own `w36p-` file in the scratch folder and never printed or committed; the job log is only that of the "Authorize trusted release source" job of run 45894709341, whose env holds no `APPLE_*` value (never Sign's or Notarize's, whose logs show the identity, team ID, key ID and issuer in clear), and it is read only with `grep` for the line shape (`<job>\t<step>\t<timestamp> <text>`), never printed whole. Agent Inbox's release objects are cut down to the fields the scripts read (`id`, `tag_name`, `name`, `draft`, `prerelease`, `body`, `assets[].name`, `assets[].size`), with every value replaced as below. `pending_deployments` cannot be recorded (no run waits); it is written from the field list in the Sources table (`environment.id`, `environment.name`, `current_user_can_approve`, `reviewers`) and says so in a `"_from"` key the script ignores. From each recorded reply the fixture keeps only the fields `release-approve.sh` reads (with their real nesting and JSON types) plus one unread field, and replaces every value: the repository by `sample/macmosh`, people by `alex`, IDs by the made-up numbers of Global Constraints, names of jobs and steps by this design's, commits by placeholders, dates by `2026-11-28T10:00:00Z`.
- **Kept free of real names and IDs:** `theRecordedRepliesNameNobody` (below).

- [ ] **Step 1: Write the failing tests** (`ReleaseRepliesTests`):
  - `theStandInAnswersLikeGh`: with a reply file written by the test, `stubs/gh api repos/sample/macmosh/actions/runs/1001 --jq .event` prints `workflow_run`; a missing path exits 1 with the two lines of the real 404; `--include` on a `.status` 404 file prints `HTTP/2.0 404 Not Found` first; `--method POST … -f state=approved` writes `requests/1-POST-…txt` holding `state=approved`.
  - `everyReplyFileParses`: each fixture file, placeholders filled with made-up hex, is valid JSON (`JSONSerialization`) except `logs/*.txt` and `*.sha256`. (That every fixture is used is asserted in Task 10, `everyRecordedReplyIsRead`, once the script exists.)
  - `theStandInSkipsOptionValues`: `stubs/gh api --paginate --jq .x -H "Accept: y" repos/sample/macmosh/releases?per_page=100` reads `GET_releases.json`; `gh api --method DELETE repos/sample/macmosh/releases/42` with the empty file and its `204` exits 0 and prints nothing; an unknown option exits 97.
  - `theRecordedRepliesNameNobody`: no fixture file contains `agent-inbox`, the owner's login (the builder reads it from `git config --get remote.origin.url` in the test, at run time, so it is written in no file), `github.com/` other than `github.com/sample/macmosh`, an `@` sign, a 40-hex value that is not a placeholder, or a decimal number of seven digits or more.
- [ ] **Step 2: Run** `swift test --filter ReleaseRepliesTests` · Expected: FAIL.
- [ ] **Step 3: Implement** the stand-in, record the shapes, write the fixtures and `ApprovalReplies`, and add the `exclude:` to `Package.swift`.
- [ ] **Step 4: Run** `swift test --filter "ReleaseRepliesTests|ReleaseHarnessTests"` · Expected: PASS, and `swift build`'s output in that run shows no "unhandled files" warning for `MacMoshHostTests`.
- [ ] **Step 5: Commit.** `git add Package.swift Tests/MacMoshHostTests/Support/ReleaseStandIns.swift Tests/MacMoshHostTests/Fixtures/release-approve Tests/MacMoshHostTests/ReleaseRepliesTests.swift && git commit -m "A stand-in gh and recorded GitHub replies, reduced to the fields the approval script reads, with made-up names"`

### Task 10: scripts/release-approve.sh

**Files:** Create `scripts/release-approve.sh` (mode 100755); modify `scripts/check.sh` (`echo "check.sh: shellcheck scripts/release-approve.sh"`, `shellcheck scripts/release-approve.sh`); test `Tests/MacMoshHostTests/ReleaseApproveTests.swift`.

**Interfaces.** Consumes Task 3's context shape, Task 8's receipt fields (through the evidence), the job and step names of Task 14, and Task 9's stand-in. Produces, for the coordinator: `scripts/release-approve.sh <run-id> sign|notarize|publish`. Usage (exit 2): `usage: scripts/release-approve.sh <run-id> sign|notarize|publish` (also for a run ID that is not digits). It `cd`s to the repository root, takes the repository from `git config --get remote.origin.url` (`https://github.com/<o>/<n>(.git)` or `git@github.com:<o>/<n>(.git)`; else refused `origin is not a GitHub repository.`), and makes only GET requests: every `gh` call is `gh api "repos/$repo/…"` (or `gh api --paginate "repos/$repo/…"` for the releases list) with no `--method`, `-X`, `-f`, `-F`, `--input`, `--field` or `--raw-field`, or `gh run download`, or `gh run view --job <id> --log`. Work files go in `mktemp -d "${TMPDIR:-/tmp}/macmosh-approve.XXXXXXXX"`, moved to the Trash on exit. On success it prints exactly one line on stdout, the comment, and exits 0; otherwise one line on stderr, `release-approve.sh: refused: <sentence>`, and exits 1. A reply lacking a field it reads, or of another type, refuses with `GitHub's reply to <path> has no <field>.` (Review Focus 5).

The checks, in this order, every stage (P = producer run ID, A = attempt, from the title):

| # | Check | Sentence after `refused: ` |
|---|---|---|
| 1 | run `path` is `.github/workflows/macos-release-protected.yml` | `run <id> is not a run of .github/workflows/macos-release-protected.yml.` |
| 2 | its `event` is `workflow_run` | `run <id> was started by <event>, not workflow_run.` |
| 3 | its `display_title` is `release run <P>.<A>`, both numbers | `run <id> is titled "<title>", which names no producer run.` |
| 4 | `pending_deployments`: exactly one, `environment.name` `macos-release`, `current_user_can_approve` true | `run <id> waits on <n> environment(s) (<names>), not exactly macos-release.` / `this account cannot approve run <id>.` |
| 5 | in `jobs`, the one job with `status` `waiting` is the stage's (Sign, Notarize, Publish) | `run <id> waits at <job name or nothing>, not at <Stage>.` |
| 6 | producer run P: `path` `.github/workflows/macos-release.yml`, `head_repository.full_name` = the repository, `conclusion` `success`, `run_attempt` = A | one sentence each: `producer run <P> is not a run of .github/workflows/macos-release.yml.`, `producer run <P> ran from <full name>, not <repo>.`, `producer run <P> ended <conclusion>, not success.`, `producer run <P> is at attempt <a>, not <A>.` |
| 7 | kind: event `push` with `head_branch` `vX.Y.Z` is a release, `workflow_dispatch` with `main` a trial; a trial at publish | `producer run <P>'s event <event> on <branch> is neither a pushed release tag nor a hand-started run on main.` / `a trial has no Publish stage.` |
| 8 | the producer's `release-context` artifact parses (Task 3's shape), its kind is that kind, its commit = the producer's `head_sha` | `producer run <P>'s release context <what differs>.` (`is missing`, `is not in the gate's shape`, `says <kind>`, `names <commit>, not <head_sha>`) |
| 9 | the workflow commit is read from `authorize`'s record: the `evidence-authorize` artifact (its `workflow_sha`, kind and commit equal to the producer context's), or else the authorize job's log line `release-tag-gate.sh: workflow commit <40 hex>` (printed on stderr which it used, as for the stage evidence below); never from the run's `head_sha`, whose meaning is not found (Contradictions 14). This checkout's `git rev-parse HEAD` must equal it | `authorize left no record of its workflow commit.` / `authorize's record <what differs>.` / `this checkout is at <head>, not the run's workflow commit <sha>; check out main at <sha> first.` |
| 10 | release: `git/ref/tags/<tag>`: `object.type` `tag`, `object.sha` = the context's `tag_object`; that tag object's `object.type` `commit` and `object.sha` = the commit; its `message` matches `MacMosh X.Y.Z (#N)` for the tag's version | `the tag <tag> is <not annotated | another tag object now | on <sha>, not <commit>>.` / `the tag's message names no pull request ("<message>").` |
| 11 | release: pull N: `merged_at` set, `merge_commit_sha` = the commit; the commit changed the version, read with git from this checkout's history (the checkout is at the workflow commit, a descendant of the commit on a good path; a `git show` that fails refuses with `the commit <commit8> is not in this checkout's history.`): the version line (Global Constraints' `sed`) of `git show <commit>:Sources/MacMoshKit/MacMoshKit.swift` equals the tag's version, and that of `git show <commit>^1:Sources/MacMoshKit/MacMoshKit.swift` differs from it (no `pulls/<N>/files` request, so no page of 30 files can hide the change); the commit's `check-runs` have `check (macos-15)` and `check (macos-26)` with `conclusion` `success` (the newest of each name) | `pull request #<N> <is not merged | was merged as <sha>, not <commit>>.` / `<commit8> does not change the version (it says <found> before and <found> after).` / `<check name> did not succeed on <commit8>.` |
| 12 | `git fetch --quiet origin main` succeeds, then `git rev-list --first-parent origin/main` lists the commit and the workflow commit | `could not fetch main from origin.` / `<commit8> is not on main's first-parent history.` (and the same for the workflow commit) |
| 13 | each commit of `git rev-list --first-parent <commit>..<workflow sha> -- .github scripts`: `commits/<sha>/pulls` has a pull request with `merged_at` set and `merge_commit_sha` = sha, and both checks succeeded on sha (this assumes squash merges, Global Constraints) | `<sha8> changed .github/ or scripts/ without a merged pull request whose two checks passed.` |
| 14 | every job before the stage's, in the order Authorize trusted release source, Verify handoff, Sign, Notarize, Verify publication, has `conclusion` `success`, and so has every step whose name starts `Check ` | `<job> <ended <conclusion> | step "<step>" ended <conclusion>>.` |

Then, by stage (the evidence comes from the run's artifact when `actions/runs/<id>/artifacts` lists it, and otherwise from the job's log lines of Task 14; the script prints on stderr `release-approve.sh: read <name> from the artifact` or `… from the job log`, so the trial shows which works):
- **sign:** the `zip_sha256` of `protected-handoff`'s context (or the verify-handoff log line `release-tag-gate.sh: zip sha256 <hex>`) = the producer context's; that context's version = the tag's (release). `the zip verify-handoff checked is not the producer's (<a8> against <b8>).`
- **notarize:** in Sign, the steps `Check signature`, `Check entitlements`, `Check hardened runtime`, `Check timestamp`, `Check arm64 only`, `Check no build paths`, `Check no sample menu`, `Check version`, `Check identity`, `Check team` and `Remove the signing keychain` exist and succeeded. `Sign's step "<name>" <is missing | ended <conclusion>>.`
- **publish:** `evidence-notarize` (or the notarize log's lines `notarize.sh: Apple accepted submission <uuid>`, `notarize.sh: stapled and validated`, `release-checks.sh: notarized: Gatekeeper accepted`, `release-checks.sh: download: the unpacked copy passed; MacMosh-<v>.zip SHA-256 <hex>`) shows Accepted, a submission ID of UUID shape, stapled, Gatekeeper accepted, the download passed and a SHA-256; `verified-publish-handoff`'s `.sha256` (or the verify-publication log line `verify-publication: two assets, SHA-256 <hex>`) names `MacMosh-<v>.zip` with that SHA-256; `gh api --paginate "repos/$repo/releases?per_page=100" --jq '.[] | [.tag_name, .draft] | @tsv'` lists no release or draft whose tag is this one (drafts are listed to an account with push access, Contradictions 13; `releases/tags/<tag>` is not used, because it returns only a published release); `GET releases/latest` is 404 or names a version not higher than this one (numeric, part by part). Sentences: `Notarize shows <what is missing or differs>.`, `verify-publication's checksum is not Notarize's.`, `a release or draft for <tag> already exists.`, `<latest tag> is published and higher than <tag>.`

The fixed log lines the script may read, seven in all, each matched at the start of the text after `gh run view --log`'s `<job>\t<step>\t<timestamp> ` prefix: (1) `release-tag-gate.sh: workflow commit <40 hex>` (authorize); (2) `release-tag-gate.sh: zip sha256 <64 hex>` (verify-handoff); (3) `notarize.sh: Apple accepted submission <uuid>`; (4) `notarize.sh: stapled and validated `; (5) `release-checks.sh: notarized: Gatekeeper accepted `; (6) `release-checks.sh: download: the unpacked copy passed; MacMosh-<v>.zip SHA-256 <64 hex>` (3 to 6 from notarize); (7) `verify-publication: two assets, SHA-256 <64 hex>`.

The comment (release, then trial), with `<obj8>` and `<c8>` the first 8 digits of the tag object and the commit, and the job names of check 14 that succeeded, joined with `, `:
```text
v<version> <Stage>: tag <obj8> -> <c8> unchanged and on main first-parent; succeeded so far: <jobs>. Approved by Claude Code for the owner (standing direction: docs/releasing.md).
trial <c8> <Stage>: on main first-parent; succeeded so far: <jobs>. Approved by Claude Code for the owner (standing direction: docs/releasing.md).
```

- [ ] **Step 1: Write the failing tests** (`ReleaseApproveTests`; `ReleaseHarness(scripts: ["release-approve.sh"], standInBuild: false)`; the harness repo gets: a first commit whose version line says `0.0.9`, then the version-0.1.0 commit (`{{COMMIT}}`, changing only that line), the tag `v0.1.0` annotated with `MacMosh 0.1.0 (#7)`, a later commit touching `scripts/x.sh` (`{{BETWEEN}}`), and a last commit touching only `docs/y.md` (`{{WORKFLOW_SHA}}`, HEAD), all pushed to the bare origin; the protected run's `head_sha` reply is `{{COMMIT}}`; its origin URL is set to `https://github.com/sample/macmosh.git` with `url.<bare path>.insteadOf=https://github.com/sample/macmosh.git` in the repo's own config, so the script reads the made-up slug and `git fetch` reaches the bare repository):
  - `printsTheCommentForEachStage` (arguments: sign, notarize, publish, each with `ApprovalReplies.write(stage:kind: .release)`): exit 0; stdout is exactly the comment, e.g. for sign `v0.1.0 Sign: tag <obj8> -> <c8> unchanged and on main first-parent; succeeded so far: Authorize trusted release source, Verify handoff. Approved by Claude Code for the owner (standing direction: docs/releasing.md).\n`.
  - `printsTheTrialComment` (sign and notarize, kind trial): `trial <c8> Sign: on main first-parent; …`.
  - `refusesEachMismatch`: one argument per row 1 to 14 and per sentence of each row and of each stage, each a mutation of the written replies (a field value changed, a file removed, a `.status` added) or of the repository (the tag moved by deleting and re-making it on another commit; a side-branch merge; HEAD one commit back), with its exact sentence, exit 1, empty stdout. These cases must be among them: row 9 with `evidence-authorize` and the authorize log both missing, and with the record's `workflow_sha` a different commit; row 11 with a repository in which `{{COMMIT}}`'s parent already says `0.1.0` (the merge commit does not change the version); row 12 with origin's URL pointing at a folder that does not exist (`could not fetch main from origin.`); row 13 with `GET_commits_{{BETWEEN}}_pulls.json` removed and with its pull request's `merge_commit_sha` another commit; the publish stage with `GET_releases.json` holding a draft (`"draft": true`) for `v0.1.0`, and with it holding a published release for `v0.1.0`.
  - `checksTheCommitsBetweenTheTagAndTheWorkflowCommit`: on the good path of every stage the `gh` log has `gh api repos/sample/macmosh/commits/{{BETWEEN}}/pulls` and `…/commits/{{BETWEEN}}/check-runs` (filled), and no such call for `{{WORKFLOW_SHA}}` (it touches only `docs/`); so a range that is wrongly empty fails this test.
  - `everyRecordedReplyIsRead`: across the good-path runs of `printsTheCommentForEachStage` and `printsTheTrialComment`, every fixture file of Task 9 appears in `replies/read.txt` or in the stand-in's `run download` or `run view` calls (logs are read only by `readsTheEvidenceFromTheLogWhenNoArtifactIsListed`, which counts too).
  - `readsTheEvidenceFromTheLogWhenNoArtifactIsListed`: `GET_actions_runs_1001_artifacts.json` with `"artifacts": []`: exit 0 and stderr has `… from the job log`.
  - `refusesAReplyThatLacksAField` (Review Focus 5): for each field the script reads, the reply without it: one `refused:` line naming the path and field, exit 1, no other stderr line.
  - `makesOnlyGetRequests`: across all runs of this suite, every logged `gh` call is `gh api repos/sample/macmosh/…` or `gh api --paginate repos/sample/macmosh/…` without `--method`, `-X`, `-f`, `-F`, `--input`, or `gh run download …`, or `gh run view --job … --log`; and `replies/requests/` stays empty.
  - `refusesAWrongShape`: no arguments; `abc sign`; `1001 approve`.
- [ ] **Step 2: Run** `swift test --filter ReleaseApproveTests` · Expected: FAIL.
- [ ] **Step 3: Implement**, with the `check.sh` lines. Header comment: that it is run by the agent before each approval from `main` at the run's workflow commit, that it never approves, the three stages, and that `docs/releasing.md` is the standing direction.
- [ ] **Step 4: Run** the filter and `shellcheck scripts/release-approve.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/release-approve.sh scripts/check.sh Tests/MacMoshHostTests/ReleaseApproveTests.swift && git commit -m "release-approve.sh: GET requests only; prints the approval comment, or the one check that failed"`

### Task 11: The release scripts' own rules, and pull request 1

**Files:** Test `Tests/MacMoshHostTests/ReleaseScriptRulesTests.swift` (new).

**Interfaces.** Consumes the six new scripts and `release.sh`.

- [ ] **Step 1: Write the tests** (they pass if Tasks 2 to 10 kept the rules; a failure means fixing the script, not the test):
  - `everyReleaseScriptKeepsTheShellRules`: for `sign-app.sh release-tag-gate.sh release-checks.sh import-signing.sh notarize.sh release-approve.sh release.sh`: executable; starts `#!/bin/bash\nset -euo pipefail\n` after its comment block (the first non-comment line is `set -euo pipefail`); none of `STANDIN`, `mapfile`, `${` followed by a name and `,,`; no `/usr/bin/` or `/bin/` at a command's start (`(^|[\s;|&(])/(usr/)?bin/`) except the line containing `-T /usr/bin/codesign` in `import-signing.sh`; `rm` (`(^|[\s;|&(])rm\s`) appears only in `import-signing.sh` and `notarize.sh`, and there only as the lines `rm -f -- "$p12"` and `rm -f -- "$key"` (open point 4).
  - `noReleaseScriptTracesItsCommands` (Review Focus 4): none has `set -x`, `set -o xtrace`, `bash -x`.
  - `noReleaseScriptRunsTheBuiltApp`: in `release-checks.sh`, `sign-app.sh`, `import-signing.sh` and `notarize.sh`, no code line (not a comment, not `echo`/`printf`) starts with `"$app/`, `"$copy/`, `"$check/` or contains `MacOS/MacMosh"` or `Helpers/macmosh"` right after `;`, `&&`, `|` or the line's start.
  - `noReleaseScriptPrintsASecret`: no line echoes or prints `$APPLE_` (`(echo|printf)[^#]*\$\{?APPLE_`).
  - `onlyReleaseApproveTalksToGitHub`: `gh ` appears in code lines of `release-approve.sh` only; there each is `gh api "repos/$repo/` or `gh api --paginate "repos/$repo/` or `gh run download` or `gh run view`, never with `--method`, `-X `, ` -f `, ` -F `, `--input`.
  - `checkLintsEveryReleaseScript`: `scripts/check.sh` contains `\nshellcheck scripts/<name>\n` for each of the seven.
- [ ] **Step 2: Run** `swift test --filter ReleaseScriptRulesTests` · Expected: PASS (fix any script it catches, in this task's commit).
- [ ] **Step 3: Commit.** `git add Tests/MacMoshHostTests/ReleaseScriptRulesTests.swift && git commit -m "The release scripts' own rules: no tracing, no secret printed, the built app never run, GitHub only read"`
- [ ] **Step 4: Gate.** `scripts/check.sh` once · Expected: the seven `shellcheck` lines and "check.sh: all checks passed". `git diff main... --stat` lists only pull request 1's paths of Global Constraints.
- [ ] **Step 5: Review and pull request.** `git diff main... | ask.sh review`; answer each finding (a new commit, or a reason in the pull request). `git push -u origin release/github-release-scripts`; `gh pr create --title "Release scripts for the GitHub release (design 2026-11-27, part 1)"`, the description through the unslop pass and compared with the draft: "Part of #36"; what each script does, as behaviour; that `release.sh`, `build-app.sh`'s behaviour and every workflow are unchanged; the tests and what they stand in for; the Sources table quoted again on the day; Review Focus items 1, 2 and 4 with what the tests showed; the attribution lines. `gh pr checks --watch` · Expected: both checks pass. Leave it unmerged for the coordinator.

---

## Pull request 2: the workflows, release.sh --rehearsal and the runbook

Made from `main` after pull request 1 merged: `git switch -c release/github-release-workflows origin/main`.

### Task 12: The workflow reader and the workflow test's first rules

**Files:** Create `Tests/MacMoshHostTests/Support/WorkflowFile.swift`, `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.

**Interfaces.** Produces, for Tasks 13 to 15:
```swift
/// The subset of YAML the two release workflows are written in, read line by line: two-space indentation, block
/// maps, block lists of maps (`- name:` / `- uses:`), plain or double-quoted scalars, `|` and `>-` block scalars.
struct WorkflowFile {
    init(_ url: URL) throws      // throws WorkflowFileError.unsupported(line:) for a tab, an anchor (&x, *x), a flow map
                                 // ({), a flow list ([), a `? ` key, or indentation not a multiple of two
    let text: String
    func scalar(_ path: String) -> String?          // "on.push.tags" is a list → nil; "permissions.contents" → "read"
    func list(_ path: String) -> [String]?          // "on.push.tags" → ["v*.*.*"]
    func keys(_ path: String) -> [String]           // "jobs" → job ids in file order
    var jobs: [Job] { get }
}
struct Job { let id: String; let name: String?; let runsOn: String?; let needs: [String]; let environment: String?
             let condition: String?; let permissions: [String: String]; let outputs: [String: String]; let steps: [Step] }
struct Step { let name: String?; let id: String?; let uses: String?; let usesComment: String?; let run: String?
              let condition: String?; let env: [String: String]; let with: [String: String]; let firstLine: Int }
```
`run` is the block scalar's text with its indentation removed, ending in a newline, as Agent Inbox's `extractPublisherScript` does (`test/macos-release-workflow.test.ts:46-55`); a `>-` scalar is folded with single spaces; `needs` accepts a scalar or a block list; `usesComment` is the text after ` # ` on the `uses:` line.

- [ ] **Step 1: Write the failing tests** (`ReleaseWorkflowTests`; the reader is tested on small texts written in the test, and the file tests fail until Tasks 13 and 14 add the files):
  - `theReaderReadsTheSubset`: a sample of each construct gives the expected values; each unsupported construct throws with its line.
  - `bothWorkflowsAreInTheSubset`: both files load.
  - `everyActionIsPinnedToAFullCommit`: every step `uses` matches `^actions/(checkout|upload-artifact|download-artifact)@[0-9a-f]{40}$` with a `usesComment` `v<major>.<minor>.<patch>`, and equals one of the three pins of Global Constraints; no job has `uses:`; neither file contains `actions/cache`.
  - `everyCheckoutKeepsNoCredentials`: every `actions/checkout` step has `with.persist-credentials` `false`.
  - `noSecretOutsideAStepsEnv`: every line containing `${{ secrets.` is a value of some step's `env`; no file has `secrets: inherit` or a job- or workflow-level `env:` naming `secrets.` or `vars.`.
  - `noExpressionInsideARun`: no step's `run` contains `${{` (stricter than design section 6; Contradictions 3).
  - `everyRunIsBashThatParses`: each step's `run`, written to `<temporary>/run-<job>-<n>.sh`, passes `/bin/bash -n`.
  - `noRunTracesOrUsesALinuxOnlyTool`: no `run` contains `set -x`, `bash -x`, `sed -i`, `date -d`, `readlink -f`, `mapfile`, or a word `jq` at a command's start (`gh api … --jq` is allowed).
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL (reader missing; no files).
- [ ] **Step 3: Implement** `WorkflowFile`. The file tests stay failing until Task 14.
- [ ] **Step 4: Run** `swift test --filter "ReleaseWorkflowTests/theReaderReadsTheSubset"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add Tests/MacMoshHostTests/Support/WorkflowFile.swift Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "A line reader for the release workflows' YAML, and the rules every step keeps"`

### Task 13: The producer, .github/workflows/macos-release.yml

**Files:** Create `.github/workflows/macos-release.yml`; test `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.

**Interfaces.** Consumes Tasks 3 and 4. Produces the artifacts `release-context` (`release-context.json` with `zip_sha256`) and `release-unsigned` (`MacMosh-unsigned.zip`), 7 days, for Task 14. The file, exactly in shape (step names fixed; comments allowed):
```yaml
name: Release inputs

on:
  push:
    tags:
      - "v*.*.*"
  # Until the first real release only: a trial on main that can never publish (design section 8).
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: release-inputs-${{ github.ref }}
  cancel-in-progress: false

jobs:
  validate-tag:
    name: Validate the tag
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
          persist-credentials: false
          ref: ${{ github.ref }}
      - name: Require a release tag or main
        run: scripts/release-tag-gate.sh context --ref "$GITHUB_REF" --sha "$GITHUB_SHA" --output "$RUNNER_TEMP/release-context.json"

  build:
    name: Build
    needs: validate-tag
    runs-on: macos-26
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
          persist-credentials: false
          ref: ${{ github.ref }}
      - name: Require a release tag or main
        run: scripts/release-tag-gate.sh context --ref "$GITHUB_REF" --sha "$GITHUB_SHA" --output "$RUNNER_TEMP/release-context.json"
      - name: Use only the versions in Package.resolved
        run: swift package --force-resolved-versions resolve
      - name: Run the release scripts' tests
        run: swift test --filter Release
      - name: Build the app ad hoc
        run: |
          set -euo pipefail
          version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")
          scripts/build-app.sh --adhoc --into "dist/release/$version"
      - name: Check the built app
        run: |
          set -euo pipefail
          version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")
          # The SDK the macos-26 runner's Xcode records, by its major version (issue 203): any 26.x passes. 15.x or
          # 27.x stops the release, because macOS draws the window's frame by this record, so a change is a decision.
          scripts/release-checks.sh built --app "dist/release/$version/MacMosh.app" --version "$version" --sdk 26
      - name: Zip the app and bind it to the context
        run: |
          set -euo pipefail
          version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")
          mkdir -p dist/release-unsigned dist/release-context
          # No AppleDouble (._) entries, so the gate's six-file list is exact (plan Review Focus 1).
          ditto -c -k --norsrc --noextattr --noacl --keepParent "dist/release/$version/MacMosh.app" dist/release-unsigned/MacMosh-unsigned.zip
          scripts/release-tag-gate.sh context --ref "$GITHUB_REF" --sha "$GITHUB_SHA" \
            --zip dist/release-unsigned/MacMosh-unsigned.zip --output dist/release-context/release-context.json
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: release-context
          path: dist/release-context/release-context.json
          if-no-files-found: error
          retention-days: 7
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: release-unsigned
          path: dist/release-unsigned/MacMosh-unsigned.zip
          if-no-files-found: error
          retention-days: 7
```
The second gate run with `--zip` also re-checks that the build left the checkout clean (`Package.resolved` unchanged): `dist/` is ignored by `.gitignore`.

- [ ] **Step 1: Write the failing tests:**
  - `theProducerStartsFromATagOrAHandStartOnly`: `on` keys are exactly `push` and `workflow_dispatch`; `on.push.tags` is `["v*.*.*"]`; no `branches`, `pull_request`, `pull_request_target`, `workflow_run`, `schedule`; `workflow_dispatch` has no `inputs`. (After the first real release this test flips: Coordinator step 14.)
  - `theProducerHasNoSecretsAndReadsOnly`: `permissions` is exactly `contents: read`; no job has `permissions` or `environment`; the file contains no `secrets.`, `vars.` or `github.token`.
  - `theProducerRunsOneRefAtATime`: `concurrency.group` `release-inputs-${{ github.ref }}`, `cancel-in-progress` `false`.
  - `theBuildIsCheckedAgainstTheRunnersSdk`: job `build` has `runs-on` `macos-26` and a step `Check the built app` whose `run` has a line that ends `--sdk 26`; no other job of either workflow runs on `macos-26` (decision 13); job `validate-tag` runs on `ubuntu-latest`.
  - `theBuildStepsComeInOrder`: `build`'s step names in order: `Require a release tag or main`, `Use only the versions in Package.resolved` (contains `--force-resolved-versions`; before anything else resolves the dependencies), `Run the release scripts' tests` (`run` exactly `swift test --filter Release`), `Build the app ad hoc` (contains `scripts/build-app.sh --adhoc --into "dist/release/$version"`), `Check the built app`, `Zip the app and bind it to the context` (contains `ditto -c -k --norsrc --noextattr --noacl --keepParent` and `--zip`), then the two uploads `release-context` and `release-unsigned`, each `retention-days` `7` and `if-no-files-found` `error`.
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL on the new tests.
- [ ] **Step 3: Write** the file.
- [ ] **Step 4: Run** the filter · Expected: the producer's tests and Task 12's rules pass for this file; the protected workflow's file tests still fail (no file).
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Release inputs: from a pushed tag (or a trial on main), the app built ad hoc and checked, with no secrets"`

### Task 14: The protected workflow, .github/workflows/macos-release-protected.yml (every job but publish's step)

**Files:** Create `.github/workflows/macos-release-protected.yml`; test `Tests/MacMoshHostTests/ReleaseWorkflowTests.swift`.

**Interfaces.** Consumes Tasks 2 to 8 and 13. Produces the job and step names Task 10 reads, and the artifacts Task 15 reads. The head and `authorize`, exactly:
```yaml
name: Notarized release
run-name: release run ${{ github.event.workflow_run.id }}.${{ github.event.workflow_run.run_attempt }}

on:
  workflow_run:
    workflows:
      - "Release inputs"
    types:
      - completed

permissions:
  actions: read
  contents: read

concurrency:
  group: macos-release-protected
  queue: max
  cancel-in-progress: false

jobs:
  authorize:
    name: Authorize trusted release source
    if: >-
      github.event.workflow_run.conclusion == 'success' &&
      github.event.workflow_run.head_repository.full_name == github.repository &&
      (github.event.workflow_run.event == 'push' || github.event.workflow_run.event == 'workflow_dispatch')
    runs-on: ubuntu-latest
    outputs:
      kind: ${{ steps.authorize.outputs.kind }}
      tag: ${{ steps.authorize.outputs.tag }}
      version: ${{ steps.authorize.outputs.version }}
      commit: ${{ steps.authorize.outputs.commit }}
      ref: ${{ steps.authorize.outputs.ref }}
      workflow_sha: ${{ steps.authorize.outputs.workflow_sha }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
          persist-credentials: false
          ref: ${{ github.workflow_sha }}
      - name: Require the producer workflow of this repository
        env:
          GH_TOKEN: ${{ github.token }}
          GH_REPO: ${{ github.repository }}
          PRODUCER_WORKFLOW_ID: ${{ github.event.workflow_run.workflow_id }}
        run: |
          set -euo pipefail
          trusted=$(gh api "repos/$GH_REPO/actions/workflows/macos-release.yml" --jq .id)
          if [ "$trusted" != "$PRODUCER_WORKFLOW_ID" ]; then
            echo "authorize: FAILED: the producer run is not of .github/workflows/macos-release.yml" >&2
            exit 1
          fi
      - uses: actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8.0.2
        with:
          name: release-context
          path: dist/untrusted-context
          run-id: ${{ github.event.workflow_run.id }}
          github-token: ${{ github.token }}
      - id: authorize
        name: Require the tag on main's first-parent history
        env:
          PRODUCER_EVENT: ${{ github.event.workflow_run.event }}
          PRODUCER_BRANCH: ${{ github.event.workflow_run.head_branch }}
          PRODUCER_SHA: ${{ github.event.workflow_run.head_sha }}
          WORKFLOW_SHA: ${{ github.workflow_sha }}
        run: >-
          scripts/release-tag-gate.sh authorize --context dist/untrusted-context/release-context.json
          --event "$PRODUCER_EVENT" --head-branch "$PRODUCER_BRANCH" --head-sha "$PRODUCER_SHA" --main HEAD
          --workflow-sha "$WORKFLOW_SHA" --evidence dist/evidence/evidence-authorize.json
          >> "$GITHUB_OUTPUT"
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: evidence-authorize
          path: dist/evidence/evidence-authorize.json
          if-no-files-found: error
          retention-days: 7
```
(`--evidence`'s folder is made by the gate, `mkdir -p`. The record of `github.workflow_sha` exists because the run object's `head_sha` is not documented as the workflow commit: Contradictions 14.)
The other jobs, each with `name:` as given (Task 10 reads these names), `needs:` every earlier job, checkout `with: fetch-depth: 0, persist-credentials: false, ref: ${{ needs.authorize.outputs.commit }}`, and these env values where a step names them: `RELEASE_REF: ${{ needs.authorize.outputs.ref }}`, `RELEASE_COMMIT: ${{ needs.authorize.outputs.commit }}`, `RELEASE_VERSION: ${{ needs.authorize.outputs.version }}`. Working files under `dist/` (ignored by git); private files only under `RUNNER_TEMP`.

**`verify-handoff`, "Verify handoff"** (ubuntu-latest): checkout; download `release-context` and `release-unsigned` from the producer run (`run-id` and `github-token` as in `authorize`) into `dist/upstream`; step **`Check the handoff`** (env ref, commit): `scripts/release-tag-gate.sh context --ref "$RELEASE_REF" --sha "$RELEASE_COMMIT" --zip dist/upstream/MacMosh-unsigned.zip --output dist/protected-handoff/release-context.json`, then `cmp dist/upstream/release-context.json dist/protected-handoff/release-context.json`, then copy the zip into `dist/protected-handoff/` and require exactly those two files there; upload `protected-handoff` (7 days).

**`sign`, "Sign"** (macos-15, `environment: macos-release`). Steps in this order, nothing between them:

| # | Step name | `run` (or `uses`) | `env` |
|---|---|---|---|
| 1 | (checkout) | `uses` checkout | |
| 2 | (download) | `uses` download-artifact `protected-handoff`, `path: dist/handoff` | |
| 3 | `Check the handoff` (an addition to the design's list, Contradictions 1; the pull request names it as one) | the gate with `--zip dist/handoff/MacMosh-unsigned.zip --output "$RUNNER_TEMP/context.json"`; `cmp dist/handoff/release-context.json "$RUNNER_TEMP/context.json"`; `mkdir -p dist/app`; `ditto -x -k dist/handoff/MacMosh-unsigned.zip dist/app` | ref, commit |
| 4 | `Import the signing certificate` | `scripts/import-signing.sh import` | `APPLE_DEVELOPER_ID_P12_BASE64: ${{ secrets.APPLE_DEVELOPER_ID_P12_BASE64 }}`, `APPLE_DEVELOPER_ID_P12_PASSWORD: ${{ secrets.APPLE_DEVELOPER_ID_P12_PASSWORD }}`, `APPLE_DEVELOPER_IDENTITY: ${{ vars.APPLE_DEVELOPER_IDENTITY }}`, `APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}` |
| 5 | `Sign the helper, then the app` | `scripts/sign-app.sh --app dist/app/MacMosh.app --entitlements App/MacMosh.entitlements --identity "$(cat "$RUNNER_TEMP/macmosh-identity.sha1")" --keychain "$RUNNER_TEMP/macmosh-signing/signing.keychain-db"` | |
| 6 | `Remove the signing keychain` | `scripts/import-signing.sh cleanup`, with `if: always()` | |
| 7-16 | `Check signature`, `Check entitlements`, `Check hardened runtime`, `Check timestamp`, `Check arm64 only`, `Check no build paths`, `Check no sample menu`, `Check version`, `Check identity`, `Check team` | `scripts/release-checks.sh signed --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --check <signature|entitlements|runtime|timestamp|arm64|build-paths|sample-menu|version|identity|team>`; identity adds `--identity-sha1-file "$RUNNER_TEMP/macmosh-identity.sha1"`, team adds `--team` | version; `Check team` also `APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}` |
| 17 | `Zip the signed app` | `mkdir -p dist/signed`; `ditto -c -k --norsrc --noextattr --noacl --keepParent dist/app/MacMosh.app dist/signed/MacMosh-signed.zip` (no `._` entries to turn into extended attributes when `notarize` unpacks it, Review Focus 1); `cp dist/handoff/release-context.json dist/signed/` | |
| 18 | `Write the evidence` | writes `dist/evidence/evidence-sign.json` (Task 3's one-key-per-line shape: `schema` 1, `stage` `sign`, `version`, `commit`, `unsigned_zip_sha256` from the context, `signed_zip_sha256` of `MacMosh-signed.zip`), then `cat`s it into the log | version, commit |
| 19, 20 | (uploads) | `developer-id-app` (`dist/signed`, both files) and `evidence-sign` (`dist/evidence/evidence-sign.json`), each `retention-days: 1`, `if-no-files-found: error` | |

**`notarize`, "Notarize"** (macos-15, `environment: macos-release`): checkout; download `developer-id-app` into `dist/signed`; `Unpack the signed app` (`ditto -x -k dist/signed/MacMosh-signed.zip dist/app`); `Check the signed app again` (`scripts/release-checks.sh signed --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/checks --team`; env version and `APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}`); `Zip the app for Apple` (`ditto -c -k --keepParent dist/app/MacMosh.app dist/for-notary.zip`); `Notarize and staple` (`scripts/notarize.sh --zip dist/for-notary.zip --app dist/app/MacMosh.app --out dist/notary`; env `APPLE_NOTARY_PRIVATE_KEY_BASE64: ${{ secrets.APPLE_NOTARY_PRIVATE_KEY_BASE64 }}`, `APPLE_NOTARY_KEY_ID: ${{ vars.APPLE_NOTARY_KEY_ID }}`, `APPLE_NOTARY_ISSUER_ID: ${{ vars.APPLE_NOTARY_ISSUER_ID }}`); `Check Gatekeeper` (`scripts/release-checks.sh notarized --app dist/app/MacMosh.app --out dist/checks`); `Make and check the download zip` (`scripts/release-checks.sh download --app dist/app/MacMosh.app --version "$RELEASE_VERSION" --out dist/final`); `Write the notes and the cask` (env version, tag and `GH_REPO: ${{ github.repository }}`: `dist/final/RELEASE_NOTES.md` with the fixed opening below, and `dist/final/macmosh.rb` with `release.sh:293-305`'s cask text line for line, its `version` the version, its `sha256` the first word of the `.sha256`, and its `url` and `homepage` built from `$GH_REPO` in place of the slug `release.sh` writes, so no owner name is in the workflow; then `cp dist/signed/release-context.json dist/final/`); `Write the evidence` (`dist/evidence/evidence-notarize.json`: `schema` 1, `stage` `notarize`, `version`, `commit`, `submission_id` and `status` from `dist/notary/notary-receipt.json`, `stapled` `true`, `gatekeeper` `accepted`, `download` `passed`, `zip_sha256`; `cat`); uploads `final-notarized-release` (`dist/final`: the zip, its `.sha256`, `RELEASE_NOTES.md`, `macmosh.rb`, `release-context.json`) and `evidence-notarize`, each 1 day. `dist/notary` and `dist/checks` (Apple's log, `codesign --display`, `spctl`) are never uploaded.

The notes' fixed opening (words for the owner, open point 5), as `printf '%s\n'` lines:
```text
MacMosh <version> for Macs with Apple silicon and macOS 15 or later.

Download MacMosh-<version>.zip, open it, and move MacMosh.app to Applications. To check the download first, put MacMosh-<version>.zip.sha256 beside it and run: shasum -a 256 -c MacMosh-<version>.zip.sha256
```

**`verify-publication`, "Verify publication"** (ubuntu-latest): checkout; download `final-notarized-release` into `dist/final` and `protected-handoff` into `dist/handoff`; step **`Check the files for publication`** (env version): exactly the five files above in `dist/final`; `(cd dist/final && sha256sum -c "MacMosh-$RELEASE_VERSION.zip.sha256")` when `command -v sha256sum` succeeds, else the same with `shasum -a 256 -c` (so the step also runs in the harness on macOS for `everyLogLineTheApprovalReadsIsPrinted`); `cmp dist/final/release-context.json dist/handoff/release-context.json`; `RELEASE_NOTES.md` not empty; then copy the zip, the `.sha256`, the notes and the context into `dist/verified-publish-handoff/`, require exactly four files, and print `verify-publication: two assets, SHA-256 <hex>`; upload `verified-publish-handoff` (1 day). On any failure the step prints `verify-publication: FAILED: <what>` and exits 1.

**`publish`, "Publish"** (ubuntu-latest, `environment: macos-release`, `if: needs.authorize.outputs.kind == 'release'`, `permissions: actions: read, contents: write`): one step, Task 15.

**`check-download`, "Check the download"** (macos-15):
```yaml
    if: >-
      always() &&
      needs.verify-publication.result == 'success' &&
      (needs.publish.result == 'success' ||
       (needs.authorize.outputs.kind == 'trial' && needs.publish.result == 'skipped'))
```
Steps: `Describe the runner` (`spctl --status`, `sw_vers -productVersion`, into `dist/download/runner.txt`, and `tee` to the log); for a trial (`if: needs.authorize.outputs.kind == 'trial'`) download-artifact `final-notarized-release` into `dist/download`; for a release, `Download as a user would` (env repo `${{ github.repository }}`, tag, version): `curl --fail --silent --show-error --location --retry 3 --proto '=https' --proto-redir '=https' --output …` of `https://github.com/$GH_REPO/releases/download/$RELEASE_TAG/MacMosh-$RELEASE_VERSION.zip` and its `.sha256` (Sources table); then each its own step: `Check the checksum` (`shasum -a 256 -c`), `Mark the zip as downloaded` (**Coordinator's choice**, open point 6; the default the builder builds: env `QUARANTINE_FLAGS: "0081"` with the comment `# Placeholder until the coordinator gives the flags of a browser download (plan open point 6).`, and `xattr -w com.apple.quarantine "$QUARANTINE_FLAGS;$(printf '%x' "$(date +%s)");MacMosh check-download;" …zip`, failing if `xattr -w` fails), `Unpack it` (`ditto -x -k`), `Record whether the quarantine flag came along` (`xattr -p com.apple.quarantine dist/download/unpacked/MacMosh.app > /dev/null 2>&1` gives `present`, else `absent`, written to `dist/download/quarantine.txt` and the log; the step always exits 0, open point 6), `Check the signature` (`codesign --verify --deep --strict --verbose=2`), `Check the ticket` (`xcrun stapler validate`), `Check Gatekeeper` (`spctl --assess --type execute -vv`, output to a file, only the `source=` line printed), `Run macmosh --version` (must print the version), and `Write the table` (`if: always()`): a PASS or FAIL line per step above (the quarantine line `present` or `absent` instead) and the `spctl --status` answer, into `$GITHUB_STEP_SUMMARY` and the log, from `steps.<id>.outcome` passed through `env:`.

- [ ] **Step 1: Write the failing tests:**
  - `theProtectedWorkflowFollowsTheProducerOnly`: `on` is exactly `workflow_run` with `workflows` `["Release inputs"]` and `types` `["completed"]`; `run-name` exactly as above; `authorize.condition` contains the three conditions; no `workflow_dispatch`, `pull_request`, `pull_request_target`.
  - `theDefaultsReadOnly`: `permissions` exactly `actions: read`, `contents: read`; the only job with `permissions` is `publish`, exactly `actions: read`, `contents: write`.
  - `theRunsWaitInTurn`: `concurrency.group` `macos-release-protected`, `queue` `max`, `cancel-in-progress` `false`.
  - `theJobsAndTheirNames`: ids in order `authorize verify-handoff sign notarize verify-publication publish check-download`; names `Authorize trusted release source`, `Verify handoff`, `Sign`, `Notarize`, `Verify publication`, `Publish`, `Check the download`; each job's `needs` is exactly every earlier id; `runs-on` ubuntu-latest for authorize, verify-handoff, verify-publication, publish, macos-15 for the rest.
  - `exactlyThreeJobsNameTheEnvironment`: `sign`, `notarize`, `publish`, each `macos-release`.
  - `eachValueOnlyWhereTheDesignSays`: the map of design section 5, exactly: `APPLE_DEVELOPER_ID_P12_BASE64` and `APPLE_DEVELOPER_ID_P12_PASSWORD` and `APPLE_DEVELOPER_IDENTITY` only in sign's `Import the signing certificate`; `APPLE_TEAM_ID` only there, in sign's `Check team` and in notarize's `Check the signed app again`; `APPLE_NOTARY_PRIVATE_KEY_BASE64`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` only in notarize's `Notarize and staple`; each value is `${{ secrets.<NAME> }}` or `${{ vars.<NAME> }}` as section 5 lists its kind.
  - `signsInTheDesignsOrder`: `sign`'s step names (the unnamed `uses` steps as `uses:<action>`) are exactly rows 1 to 20; `Remove the signing keychain` has `condition` `always()`; each `Check …` step's `run` has its `--check` name.
  - `noBuiltProgramRunsBeforeTheDownloadCheck`: in `sign` and `notarize`, no `run` line runs `MacOS/MacMosh` or `Helpers/macmosh` at a command's start (the same pattern as Task 11); in `check-download`, `Run macmosh --version` does.
  - `notarizeRunsInTheDesignsOrder`: `notarize`'s step names (unnamed `uses` steps as `uses:<action>`) are exactly, in order: `uses:actions/checkout`, `uses:actions/download-artifact`, `Unpack the signed app`, `Check the signed app again`, `Zip the app for Apple` (its `run` contains `ditto -c -k --keepParent dist/app/MacMosh.app dist/for-notary.zip`), `Notarize and staple`, `Check Gatekeeper`, `Make and check the download zip`, `Write the notes and the cask`, `Write the evidence`, `uses:actions/upload-artifact` (`final-notarized-release`), `uses:actions/upload-artifact` (`evidence-notarize`).
  - `theNotesAndTheCaskAreWritten`: cuts `Write the notes and the cask`'s `run` out (as Task 15 does), runs it under `/bin/bash` in the harness with `RELEASE_VERSION=0.1.0`, `RELEASE_TAG=v0.1.0`, `GH_REPO=sample/macmosh`, a made-up `dist/final/MacMosh-0.1.0.zip.sha256` holding `<64 hex>  MacMosh-0.1.0.zip` and `dist/signed/release-context.json`; `dist/final/macmosh.rb` equals, line for line, `release.sh:293-305`'s text with version `0.1.0`, that `sha256`, and `sample/macmosh` in the `url` and `homepage` lines (so `version`, `sha256`, `url`, `desc` and every `depends_on` line are pinned, as `ReleaseScriptTests.thePrintedCommandsAreNeverRun` pinned them for `release.sh`); `dist/final/RELEASE_NOTES.md` equals the fixed opening below with `0.1.0`; `dist/final/release-context.json` is a copy.
  - `authorizeKeepsItsRecord`: `authorize`'s steps end with the `upload-artifact` of `evidence-authorize` (`retention-days` `7`), its `Require the tag on main's first-parent history` step has `WORKFLOW_SHA: ${{ github.workflow_sha }}` in `env` and `--workflow-sha "$WORKFLOW_SHA"` in its `run`, and `outputs` has `workflow_sha`.
  - `signedArtifactsLastOneDay`: every upload in `sign`, `notarize`, `verify-publication` has `retention-days` `1`; in `authorize` and `verify-handoff` `7`; every upload `if-no-files-found` `error`; every artifact `name` uploaded or downloaded is one of these nine: `release-context`, `release-unsigned`, `evidence-authorize`, `protected-handoff`, `developer-id-app`, `evidence-sign`, `final-notarized-release`, `evidence-notarize`, `verified-publish-handoff`; and `sign`'s `Zip the signed app` contains `ditto -c -k --norsrc --noextattr --noacl --keepParent`.
  - `publishOnlyForARelease`: `publish.condition` is exactly `needs.authorize.outputs.kind == 'release'`; `check-download.condition` is exactly the text above; the notarize and verify-publication jobs have no `condition`.
  - `everyLogLineTheApprovalReadsIsPrinted`: each of the seven fixed lines of Task 10 is printed by the code that the right job runs, shown by running it, not by searching text: lines 1 and 2 from `ReleaseTagGateTests`' runs of `authorize` and `context --zip` (assert there, on stderr and stdout); lines 3 and 4 from `ReleaseNotarizeTests.notarizesStaplesAndWritesTheReceipt`'s stdout; 5 and 6 from `ReleaseChecksTests`' `notarized` and `download` pass runs; line 7 by cutting `Check the files for publication`'s `run` out of the workflow (as Task 15 does) and running it under `/bin/bash` in the harness with a made-up `dist/final` of the five files and `dist/handoff/release-context.json`, its stdout holding `verify-publication: two assets, SHA-256 <the zip's hex>`. This test itself pins, from the workflow, that the step that runs each script is in the job Task 10 reads it from (`authorize`'s `Require the tag on main's first-parent history`, `verify-handoff`'s `Check the handoff`, `notarize`'s `Notarize and staple`, `Check Gatekeeper`, `Make and check the download zip`, `verify-publication`'s `Check the files for publication`).
- [ ] **Step 2: Run** `swift test --filter ReleaseWorkflowTests` · Expected: FAIL on the new tests.
- [ ] **Step 3: Write** the file, with `publish` as a job whose one step's `run` is `echo "publish: written in Task 15" && exit 1`, so the file loads and every other test can pass. `Mark the zip as downloaded` gets open point 6's default (the placeholder `0081`), so this task does not wait on the coordinator; a value the coordinator gives later is a one-line change.
- [ ] **Step 4: Run** the filter · Expected: PASS, except tests that need publish's real step (none in this task).
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleaseWorkflowTests.swift && git commit -m "Notarized release: authorize, hand-off check, sign, notarize, verify and the download check, in the design's order"`

### Task 15: The publish step

**Files:** Modify `.github/workflows/macos-release-protected.yml` (the `publish` step); test `Tests/MacMoshHostTests/ReleasePublishStepTests.swift` (new).

**Interfaces.** Consumes `verified-publish-handoff` and the context shape. One step, name `Publish through a draft this run owns`, `shell: bash`, no `uses:`, no checkout; its `env` exactly: `GH_TOKEN: ${{ github.token }}`, `GH_REPO: ${{ github.repository }}`, `RELEASE_TAG`, `RELEASE_VERSION`, `RELEASE_COMMIT` (from `needs.authorize.outputs`), `PRODUCER_RUN_ID: ${{ github.event.workflow_run.id }}`, `PRODUCER_RUN_ATTEMPT: ${{ github.event.workflow_run.run_attempt }}`. Bash 3.2 and bash 5 alike (Review Focus 3); tools: `gh` (`api` with `--jq` and `--include`, `run download`, `release upload`, `release download`), `cmp`, `sed`, `grep`, `sort`, `mktemp`, `sha256sum` or `shasum -a 256` (`command -v`). Every failure prints `publish: FAILED: <sentence>` on stderr and exits 1. In order:
1. `work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/macmosh-publish.XXXXXXXX")`; `gh run download "$GITHUB_RUN_ID" -n verified-publish-handoff -D "$work/handoff"`; exactly the four files; the context's tag, version and commit equal the env's; the `.sha256` file names `MacMosh-$RELEASE_VERSION.zip` and its hash is the zip's. Sentences: `the hand-off is not exactly the zip, its checksum, the notes and the context.`; `the hand-off's context is not this release's.`; `the zip is not the one its checksum names.`
2. Markers: staging body `macmosh-release-staging run=<P>.<A> commit=<commit> sha256=<sha>`; public marker, the notes' last line, `<!-- macmosh-release run=<P>.<A> commit=<commit> sha256=<sha> -->`; staging title `MacMosh <version> staging <P>.<A>`; final title `MacMosh <version>` (open point 5).
3. Existing: `gh api --paginate "repos/$GH_REPO/releases?per_page=100" --jq '.[] | [.id, .tag_name, .draft] | @tsv'`, the lines whose second field is the tag picked out in bash (no `env` inside the jq text: whether `gh`'s own jq has it was not checked). None: go on. One that is published, named `MacMosh <version>`, whose body's last line is the public marker, with exactly the two assets of the right names and sizes, whose downloaded copies (`gh release download`) are byte for byte the hand-off's: print `publish: <tag> is already published from this run; nothing to do` and exit 0. Any other: `a release or draft for <tag> already exists and is not this run's; nothing was changed.`
4. `gh api --include "repos/$GH_REPO/releases/latest"`: `HTTP/… 404`: no earlier release; 200: its `tag_name` (by `--jq`) compared part by part with ours: higher: `<latest> is published and higher than <tag>; an older run never becomes latest.`; any other status: `could not ask GitHub for the latest release.`
5. `check_tag`: `git/ref/tags/<tag>` `object.type` `tag` and `object.sha` = the context's `tag_object`; `git/tags/<that>` `object.type` `commit`, `object.sha` = commit. Else `the tag <tag> is not the annotated tag on <commit8> that was authorized.`
6. Notes: with an earlier release, `gh api --method POST "repos/$GH_REPO/releases/generate-notes" -f tag_name="$RELEASE_TAG" -f previous_tag_name="<latest>" --jq .body`; without one, `See the history: https://github.com/$GH_REPO/commits/$RELEASE_TAG` (open point 5 of the design). Final notes: the hand-off's `RELEASE_NOTES.md`, an empty line, that text, an empty line, the public marker.
7. Draft: `gh api --method POST "repos/$GH_REPO/releases" -f tag_name="$RELEASE_TAG" -f name="<staging title>" -f body="<staging body>" -F draft=true -F prerelease=false` (never `target_commitish`, `docs/macos-release.md:1109-1115`); `created=true`; the reply's `id` digits only, `draft` true, `tag_name`, `name`, `body` as sent: else `GitHub's reply to the draft is not the draft this run asked for.`
8. `gh release upload "$RELEASE_TAG" <zip> <sha256 file> --repo "$GH_REPO"`; then `GET releases/<id>`: draft, staging title and body, exactly the two asset names with the hand-off's sizes; `gh release download "$RELEASE_TAG" -p "MacMosh-$RELEASE_VERSION.zip" -p "MacMosh-$RELEASE_VERSION.zip.sha256" -D "$work/remote" --repo "$GH_REPO"`, each `cmp` with the hand-off's. Sentences: `the upload to the draft failed.`; `the draft's files are not the hand-off's.`
9. `check_tag` again. Then `attempted=true` (the publication boundary) and `gh api --method PATCH "repos/$GH_REPO/releases/<id>" -f name="MacMosh <version>" -F body=@"$work/notes.md" -F draft=false -f make_latest=true`; the reply's `draft` false and `tag_name` ours, else `GitHub did not confirm the publication of <tag>; the release is kept for a re-run.` Print `publish: published <tag> as latest`.
10. The EXIT trap: when `created` and not published and not `attempted`: `GET releases/<id>`; only when it is still a draft with the staging title and body and `check_tag` still holds, `gh api --method DELETE "repos/$GH_REPO/releases/<id>"` and print `publish: deleted this run's draft`; otherwise print `publish: kept release <id> for <tag>; it is not provably this run's draft` and exit 1. After `attempted` it never deletes. Then the work folder goes to `"$HOME/.Trash/"` (`mkdir -p` first).

- [ ] **Step 1: Write the failing tests** (`ReleasePublishStepTests`; each test cuts the step's `run` out with `WorkflowFile`, writes it to `<runner-temp>/publish.sh`, and runs it with `h.runFile` under `/bin/bash` with the step's env made up: `GH_REPO=sample/macmosh`, `RELEASE_TAG=v0.1.0`, `RELEASE_VERSION=0.1.0`, commit and tag object from the harness repo, `PRODUCER_RUN_ID=2001`, `PRODUCER_RUN_ATTEMPT=1`, `GITHUB_RUN_ID=1001`; replies written by a helper `PublishReplies` in the file, from the release shapes Task 9 recorded (`releases/tags/v2.25.2`, `releases?per_page=2`) cut down the same way, including `DELETE_releases_42.json` empty with its `204`; the hand-off made by the test with a real zip):
  - `publishesThroughADraft`: exit 0; the mutating calls, in order, are exactly `POST releases/generate-notes`, `POST releases`, `release upload`, `PATCH releases/42`; the POST request holds `draft=true` and no `target_commitish`; the PATCH request holds `draft=false`, `make_latest=true`, `name=MacMosh 0.1.0` and a body whose last line is the public marker; no `DELETE`.
  - `theFirstReleaseHasTheOpeningAndTheHistoryOnly`: `GET_releases_latest` 404: no `generate-notes` call; the body has `See the history: https://github.com/sample/macmosh/commits/v0.1.0`.
  - `anExactPublicMatchChangesNothing`: a published release with this run's marker and the same files: exit 0, the "nothing to do" line, no POST, PATCH or DELETE.
  - `refusesWithoutChange` (arguments: a draft for the tag with another body; a public release for the tag with another marker; latest `v0.2.0`; latest answering status `500` (`could not ask GitHub for the latest release.`, carrying `release.sh`'s "origin cannot be asked"); the tag ref a commit (lightweight); the tag object another; a hand-off with a fifth file; a hand-off whose zip differs from its checksum): each exact sentence, exit 1, no POST, PATCH or DELETE.
  - `deletesOnlyItsOwnDraftBeforeTheBoundary` (arguments `upload-fails`, `download-differs`): `DELETE releases/42` once, no PATCH, exit 1.
  - `keepsTheDraftWhenTheTagMovedBeforeCleanup` (`tag-moves-after-upload`): no PATCH, no DELETE, the "kept release 42" line, exit 1.
  - `keepsTheReleaseAfterTheBoundary` (`patch-fails`): no DELETE, the "kept for a re-run" sentence, exit 1.
  - `thePublishStepStandsAlone`: the job has exactly one step, no `uses`, `shell` `bash`, `env` exactly the seven names above, and its `run` contains no `target_commitish`, no `actions/`, no `git ` command, no `jq ` at a command's start.
  - `thePublishStepUsesOnlyToolsBothShellsHave` (Review Focus 3): every `run` of the protected workflow passes Task 12's `noRunTracesOrUsesALinuxOnlyTool` rules, and the publish step's has no `[[`, no `declare -A`, no `${…^^}`, no `<<<`.
- [ ] **Step 2: Run** `swift test --filter ReleasePublishStepTests` · Expected: FAIL.
- [ ] **Step 3: Write** the step.
- [ ] **Step 4: Run** `swift test --filter "ReleasePublishStepTests|ReleaseWorkflowTests"` · Expected: PASS.
- [ ] **Step 5: Commit.** `git add .github/workflows/macos-release-protected.yml Tests/MacMoshHostTests/ReleasePublishStepTests.swift && git commit -m "Publish: one step, through a draft it owns, deleted only before the publication boundary"`

### Task 16: release.sh keeps only --rehearsal

**Files:** Modify `scripts/release.sh`, `Tests/MacMoshHostTests/ReleaseScriptTests.swift`, `Tests/MacMoshHostTests/Support/ReleaseHarness.swift` (the default `scripts:` becomes `["release.sh", "release-checks.sh"]`).

**Interfaces.** `scripts/release.sh --rehearsal <version>`; any other shape exit 2 with `usage: scripts/release.sh --rehearsal <version>`. In order: release.sh's refusals 1, 2, 3 and 5 with today's sentences (version unreadable; not the app's version; `MACMOSH_SIGN_IDENTITY is empty, and a release is never signed ad hoc.`; uncommitted changes); then today's rehearsal steps (`release.sh:114-135`: the old folder to the Trash, `scripts/build-app.sh --into dist/rehearsal/<version>`); then `scripts/release-checks.sh built --app "$app" --version "$version" --sdk record` and `scripts/release-checks.sh signed --app "$app" --version "$version" --out "$out"`, each failing as `release.sh: stopped: scripts/release-checks.sh <stage> failed; its own message is above.`; then `ditto -c -k --keepParent "$app" "$out/for-notary.zip"`, `REHEARSAL.txt` and today's last line (`release.sh:187-192`). Its header says releases are made by the two workflows (`docs/releasing.md`), and what a rehearsal still does on the owner's Mac. No notary profile, no `git fetch`, `ls-remote` or tag checks.

Every check of today's `release.sh`, and where it now is (the plan's carry list; every row names its test):

| `release.sh` check | Now in | Test |
|---|---|---|
| version readable; equal to the argument | `release-tag-gate.sh context` rows 6, 7; `release.sh --rehearsal` | `ReleaseTagGateTests.refusesEachContextCheck`; `ReleaseScriptTests.refusesAVersionThatIsNotTheApps`, `…WhenTheVersionCannotBeRead` |
| `MACMOSH_SIGN_IDENTITY` set | `release.sh --rehearsal`; for a release `import-signing.sh` rows 2, 7 (exactly one identity, team) | `ReleaseScriptTests.refusesWithoutASigningIdentity`; `ReleaseImportSigningTests.refusesEachCheck` |
| `MACMOSH_NOTARY_PROFILE` set | `notarize.sh` step 1 (key, key ID, issuer set) | `ReleaseNotarizeTests.refusesAWrongShapeAndMissingValues` |
| clean checkout | `release-tag-gate.sh context` row 8 (twice in the producer); `release.sh --rehearsal` | `ReleaseTagGateTests.refusesEachContextCheck`; `ReleaseScriptTests.refusesUncommittedChanges` |
| on `main`, fetch works, equal to `origin/main` | `release-tag-gate.sh authorize` rows 7, 8 (first-parent of `main`, the workflow commit); `release-approve.sh` rows 9, 12 (fetch, first-parent) | `ReleaseTagGateTests.refusesEachAuthorizeCheck`; `ReleaseApproveTests.refusesEachMismatchOfTheRepository` (its row 12 "could not fetch" case) |
| tag not here; tag not on origin; origin answers | `publish` steps 3 and 4 (no other release or draft for the tag; the latest release asked), `release-approve.sh` publish stage (the paginated list, drafts included); the tag ruleset stops a moved tag | `ReleasePublishStepTests.refusesWithoutChange` (its draft, public-release and status-500 cases); `ReleaseApproveTests.refusesEachMismatchOfTheReplies` (its publish-stage draft and release cases) |
| `dist/release/<version>` not there | dropped: a runner starts empty | — |
| build | `build` job (`build-app.sh --adhoc --into`); `release.sh --rehearsal` | `ReleaseWorkflowTests.theBuildStepsComeInOrder`; `ReleaseScriptTests.aRehearsalSendsNothing` |
| signature, entitlements, hardened runtime, timestamp | `release-checks.sh signed` (plus identity and team) | `ReleaseChecksTests.signedStopsOnEachCheck` |
| arm64 only, no `/Users/`, no sample menu, version | `release-checks.sh built`, again in `signed` | `ReleaseChecksTests.builtStopsOnEachCheck`, `signedStopsOnEachCheck` |
| the SDK the programs record (new, #203) | `release-checks.sh built --sdk 26` (decision 11) | `ReleaseChecksTests.builtStopsOnEachCheck`; `ReleaseWorkflowTests.theBuildIsCheckedAgainstTheRunnersSdk` |
| zip for Apple | `notarize` job, `Zip the app for Apple`; `release.sh --rehearsal` | `ReleaseWorkflowTests.notarizeRunsInTheDesignsOrder`; `ReleaseScriptTests.aRehearsalSendsNothing` |
| notarytool's answer printed when nothing was sent (`release.sh:201-203`) | `notarize.sh` step 3, values masked | `ReleaseNotarizeTests.stopsBeforeStapling` (`json-upload-fails`), `noValueIsPrintedOnAnyPath` |
| submission ID, finished, log kept, issues listed, Accepted | `notarize.sh` steps 3, 4 | `ReleaseNotarizeTests.notarizesStaplesAndWritesTheReceipt`, `stopsBeforeStapling` |
| staple, validate | `notarize.sh` step 5, with the retry | `ReleaseNotarizeTests.retriesAPassingStapleFault` |
| Gatekeeper | `release-checks.sh notarized` (and Gatekeeper on) | `ReleaseChecksTests.notarizedStops` |
| zip from the stapled app, unpacked copy, NOT-FOR-RELEASE rename, checksum | `release-checks.sh download` | `ReleaseChecksTests.downloadMakesTheZipFromTheStappledAppAndChecksTheCopy`, `downloadRenamesAZipWhoseCopyFails` |
| the printed tag commands | the agent's part (design section 4), `docs/releasing.md` | `ReleaseRunbookTests.theRunbookIsTheStandingDirection` (the exact `git tag -a` and `git push` lines) |
| the printed draft-release command | `publish` | `ReleasePublishStepTests.publishesThroughADraft` |
| the printed cask | `notarize` job, `Write the notes and the cask` (`macmosh.rb` in `final-notarized-release`) | `ReleaseWorkflowTests.theNotesAndTheCaskAreWritten`, `notarizeRunsInTheDesignsOrder` |
| the owner's name kept off the terminal (`theSigningNameStaysInDist`) | `release-checks.sh signed` keeps `codesign --display` in `--out`; `import-signing.sh` and `notarize.sh` print no value | `ReleaseChecksTests.signedKeepsTheOwnerOffTheTerminal`; `ReleaseImportSigningTests.noValueIsPrintedOnAnyPath`, `ReleaseNotarizeTests.noValueIsPrintedOnAnyPath` |
| the runbook keeps the secret off every command line (`theRunbookKeepsTheSecretOffEveryCommandLine`) | `docs/releasing.md` | `ReleaseRunbookTests.theRunbookIsTheStandingDirection` |

Amended 2026-12-14 (issue #209): pull request 1 (#206) split `ReleaseApproveTests.refusesEachMismatch` in two. `refusesEachMismatchOfTheRepository` holds the cases that change the repository, the row 12 "could not fetch" case among them, and `refusesEachMismatchOfTheReplies` holds the cases that change only the replies, the publish-stage draft and release cases among them. The two rows that named the old test now name the one that holds each case.

- [ ] **Step 1: Change the tests** in `ReleaseScriptTests.swift`: `refusesAWrongShape` (the shapes `[]`, `["0.1.0"]`, `["0.1.0", "--rehearsal"]`, `["--rehearse", "0.1.0"]`, `["--rehearsal"]`, with the new usage line); keep `refusesAVersionThatIsNotTheApps`, `refusesWhenTheVersionCannotBeRead`, `refusesWithoutASigningIdentity`, `refusesUncommittedChanges` with `--rehearsal` added; keep `aRehearsalPutsTheLastOneInTheTrash` and `theHarnessStandsInForEveryToolThatReachesOut` as they are; remove `refusesWithoutANotaryProfile`, `refusesWhatOnlyAReleaseNeeds`, `aFailedCheckStopsBeforeAnythingIsSent`, `refusesWhenOriginCannotBeAsked`, `refusesAReleaseFolderThatIsThere`, `theSigningNameStaysInDist`, `aReleaseRunsEveryStepInOrder`, `aNotaryAnswerOtherThanAcceptedStopsBeforeStapling`, `aNotaryProblemBeforeAnAnswerStops`, `aFailedStapleOrGatekeeperStopsBeforeTheZip`, `theDownloadZipIsMadeFromTheStapledApp`, `theDownloadedCopyIsCheckedToo`, `thePrintedCommandsAreNeverRun` and `theRunbookKeepsTheSecretOffEveryCommandLine` (each now covered as the carry table says); `aRehearsalSendsNothing`'s expected calls become `build-app.sh --into dist/rehearsal/0.1.0`, built's four calls, signed's calls (Task 5's order, without identity), and `ditto -c -k --keepParent … for-notary.zip`, with no `xcrun`, `spctl` or `gh`; add `aRehearsalStopsWhenACheckFails` (fault `home-path`: last stderr line `release.sh: stopped: scripts/release-checks.sh built failed; its own message is above.`, the line before it release-checks.sh's sentence) and `aRehearsalRecordsTheSdkWithoutStopping` (fault `sdk-26`: exit 0, stdout has `records sdk 26.5`). `theScriptKeepsItsOwnRules` stays as it is.
- [ ] **Step 2: Run** `swift test --filter ReleaseScriptTests` · Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --filter Release` and `shellcheck scripts/release.sh` · Expected: PASS, no findings.
- [ ] **Step 5: Commit.** `git add scripts/release.sh Tests/MacMoshHostTests/ReleaseScriptTests.swift Tests/MacMoshHostTests/Support/ReleaseHarness.swift && git commit -m "release.sh keeps only --rehearsal: the build and the release checks on the owner's Mac; releases are made by the workflows"`

### Task 17: docs/releasing.md, and the v1 design's sentence

**Files:** Rewrite `docs/releasing.md`; modify `docs/superpowers/specs/2026-11-18-macmosh-v1-design.md` line 575; test `Tests/MacMoshHostTests/ReleaseRunbookTests.swift` (new).

**What it holds,** for the owner first, from design section 0, in plain connected sentences, each tool and name explained the first time (the design's "words, one line each"), through the unslop pass and compared with the draft (it refuses drafts over 12 KiB: run it section by section):
1. **What happens when a release is made** (design 0's five steps).
2. **The setup, as it now stands:** steps 1, 2, 3 and 5 are done (main protected with the two checks, up to date, linear history; the environment with one reviewer, self-review allowed, no administrator bypass, protected branches only; the tag ruleset; the four variables); step 4, the three secrets, is his, with the design's three commands, what to expect ("Paste your secret:", the names under Environment secrets), and the 1Password way with `op read -n` and why `-n` matters; then "Tell the agent it is done".
3. **What you never do again** and the two things that stay his (design 0).
4. **The agent's standing direction:** when it pushes the tag and the exact `git tag -a` and `git push` lines (design section 4); how it waits (one loop per stage, every 30 seconds, 90 minutes after the tag); that before every approval it runs `scripts/release-approve.sh <run-id> <stage>` from `main` checked out at the run's workflow commit, and approves only on its exit 0, with its printed comment, through `POST …/pending_deployments` (state approved, the environment's ID); the checks, as section 4 lists them; that every pull request on `main` is squash-merged, because the check on workflow changes ties each commit to one pull request; the comment's two forms of Task 10; when it stops and tells him, and when it recovers by itself (section 4).
5. **Recovery,** as a "Which one do I use?" table: a passing fault (one re-run of the producer run); a fault in `main`'s workflow (a fix pull request, then that re-run); a fault in the tagged code (a fix and version pull request, then a new tag); a lost reply to the final update (re-run of the failed job, the exact-match no-op); with the 30-day limit.
6. **Renewing the certificate or the notary key:** when Apple's certificate or the team key expires or is revoked, he makes a new one and sets that one secret again as in step 4 (and, for a new key, `APPLE_NOTARY_KEY_ID`); nothing else changes.
7. **A rehearsal on his Mac:** `scripts/release.sh --rehearsal <version>`, what it does and that it sends nothing to Apple.
8. **If something's off:** design 0's list, plus one line per `FAILED:` family a run can show (the tag gate, the checks, the import, the notary), saying what to do, and: a secret in a log (the agent deletes the run's logs; he replaces that secret).

- [ ] **Step 1: Write the failing test** `theRunbookIsTheStandingDirection`: the file contains `What happens when a release is made`, `What you do once`, `What you never do again`, `scripts/release-approve.sh`, `Approved by Claude Code for the owner (standing direction: docs/releasing.md)`, `macos-release`, the three secret names and the four variable names, `op read -n`, `Which one do I use?`, `Renewing the certificate or the notary key`, `scripts/release.sh --rehearsal`, `If something's off`, the two exact lines `git tag -a vX.Y.Z -m "MacMosh X.Y.Z (#N)" <commit>` and `git push origin vX.Y.Z` (each in a code span or block; check 10 of `release-approve.sh` refuses any other tag message, so a wrong line here would stop every release at Sign), and `squash` (section 4 says every pull request on `main` is squash-merged, which check 13 assumes); no line contains `--password`, `gh secret set` with `-b` or `--body`, or `store-credentials`; no line has a value after `gh variable set <NAME>` other than the options. And `theV1DesignSaysReleasesComeFromATag`: line 575 of the v1 design is exactly, with its list marker kept:
```text
- **Releases** are built, signed, notarized and published by GitHub Actions from a pushed version tag; the certificate and the notary key are secrets in a protected environment (`docs/superpowers/specs/2026-11-27-release-from-github-design.md`). CI only builds and runs tests.
```
- [ ] **Step 2: Run** `swift test --filter ReleaseRunbookTests` · Expected: FAIL.
- [ ] **Step 3: Write** the page and the sentence.
- [ ] **Step 4: Run** `swift test --filter "ReleaseRunbookTests|AppBundleTests"` · Expected: PASS (`theSigningIdentityIsNeverInTheRepo` covers the page).
- [ ] **Step 5: Commit.** `git add docs/releasing.md docs/superpowers/specs/2026-11-18-macmosh-v1-design.md Tests/MacMoshHostTests/ReleaseRunbookTests.swift && git commit -m "docs/releasing.md: the setup as it stands, what a release does, the agent's checks and comment, recovery and renewal"`

### Task 18: Pull request 2, ready and unmerged

- [ ] **Step 1:** `scripts/check.sh` once · Expected: "check.sh: all checks passed". `git diff main... --stat` lists only pull request 2's paths.
- [ ] **Step 2:** `git diff main... | ask.sh review`; answer each finding (a new commit, or a reason).
- [ ] **Step 3:** `git push -u origin release/github-release-workflows`; `gh pr create --title "Releases made on GitHub from a pushed tag (design 2026-11-27, part 2)"`. The description (unslop pass, compared with the draft, ending with the attribution lines): "Part of #36" (not "Closes"); what changed, as behaviour; that no workflow was run and nothing was signed or sent; how the workflows were tested without running (open point 2's list); "Words for the owner" (open point 5); the Sources table, quoted again on the day; Review Focus items 3 and 5; the trial and what only it can show; that the secrets are not in yet, so nothing can run.
- [ ] **Step 4:** `gh pr checks --watch` · Expected: both checks pass. Leave it unmerged for the coordinator.

---

## After the merge: the coordinator's part (not the builder's)

The builder does none of this. The coordinator does it after pull request 2 merged, at the owner's word where the design asks for it, reporting through Agent Inbox. Every wait is one blocking loop with a deadline.

1. **Sync and check the setup.** Sync the local `main` by fast-forward. Read through GET that `main` shows as protected with the two checks and the environment as section 0 has it (design 0, "If something's off": stop if `main` is not protected). Comment on #36 that releases are now made by these workflows from a tag, and that its done-when is unchanged; comment on #37 that the cask text comes from the `notarize` job (`macmosh.rb` in `final-notarized-release`).
2. **The secrets.** When the owner says they are in (or names the 1Password items, then pipe them as design 0 says, under `set -o pipefail`, only when the value read is not empty), check the three names, never the values, with `gh secret list --env macos-release`.
3. **Start the trial.** `gh workflow run macos-release.yml --ref main`. Find the producer run (`gh run list --workflow macos-release.yml --limit 1`), wait for it; then find the protected run titled `release run <id>.<attempt>`. If none starts within 10 minutes of the producer's success, stop and ask the owner before changing anything (open point 3).
4. **Each stage, Sign then Notarize.** Wait on `GET …/actions/runs/<id>/pending_deployments`, every 30 seconds, with the deadline of design section 4. In a clean worktree of `main` at the workflow commit `authorize` recorded (the `release-tag-gate.sh: workflow commit <sha>` line of its log, or `evidence-authorize.json`; `release-approve.sh`'s check 9 names it when the checkout is elsewhere), never at the run's `head_sha`, run `scripts/release-approve.sh <id> sign` (then `notarize`). On exit 0, approve with `gh api --method POST repos/<owner>/macmosh/actions/runs/<id>/pending_deployments -F "environment_ids[]=<the environment's id from the GET>" -f state=approved -f comment="<the printed line>"`. On a refusal, reject with the refusal as the comment, delete the run's signed artifacts, and tell the owner, as section 4 says.
5. **Read the result.** `verify-publication` and `check-download` must succeed; read the PASS/FAIL table and `spctl --status`. Record, for the plan's not-found items: which path `release-approve.sh` used for each piece of evidence (artifact or job log, which also shows whether a finished job's log reads while the run waits); the protected run's `head_sha` beside `authorize`'s recorded workflow commit; that `display_title` was `release run <id>.<attempt>`; the `import-signing.sh: openssl answers as …` line; that `notarytool` took the `AuthKey_…p8` file; and the quarantine line (`present` or `absent`, open point 6).
6. **Read every log for a secret.** Save both runs' logs into scratch files (`gh run view <id> --log > …`), and, without printing them, count: lines with `-----BEGIN`, `PRIVATE KEY`, any base64 run of 200 characters or more, and the names of the four variables, which may appear only in the env headers of the steps design section 5 lists; any other hit means: delete the run's logs and tell the owner which secret to replace. Record what Apple's answer, notarytool's output and stapler printed (shapes only), and the run's times.
7. **Test the trial zip on the owner's daily Mac** over ssh, as the sittings do: download `final-notarized-release`, copy the zip there, give it a quarantine flag as a browser does (open point 6), open the app as a downloaded copy, run `Contents/Helpers/macmosh --version`. Record the first-open dialog's words.
8. **Delete the run's artifacts** of both runs (`gh api --method DELETE repos/<owner>/macmosh/actions/artifacts/<id>` for each listed one), then list them again: none.
9. **If anything was wrong:** a fix pull request, merged by the usual rule, and the trial again from step 3.
10. **The version pull request** (open point 7): change `MacMoshKit.version`, squash-merge it by the usual rule, and wait for both checks on its merge commit on `main`.
11. **The tag.** `git tag -a vX.Y.Z -m "MacMosh X.Y.Z (#N)" <merge commit>` and `git push origin vX.Y.Z`.
12. **The three approvals**, Sign, Notarize, Publish, as step 4, each through `scripts/release-approve.sh`.
13. **Afterwards** (design section 4): read the public release (published, latest, two assets, the notes) and the `check-download` table; on the owner's daily Mac download the zip from the public address, check the checksum, open the app as a downloaded copy and run `macmosh --version`. That is #36's done-when; close #36 with the result. Send the owner one announcement through Agent Inbox.
14. **Remove the trial path.** One pull request: drop `workflow_dispatch` from the producer, the trial branch of `release-tag-gate.sh` (`refs/heads/main`), the trial kind in `authorize`, `release-approve.sh` and `check-download`, and flip `theProducerStartsFromATagOrAHandStartOnly` to forbid any hand start, as Agent Inbox's test does (`test/macos-release-workflow.test.ts:624-634`).
