# A CI round in under 20 minutes, with every test kept (#274, #279, #270): design

Written on 14 December 2026. Approved on 15 December 2026 with the recommended answer to every open question:
1 (a), 2 (a), 3 (a), 5 (a) and 6 (a). Question 4 needed no answer. One change to 5 (a), decided the same day: the push
round to `main` keeps every lane, because the release approval reads both checks on `main`'s merge commit.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C and
takes parts from the others. Each pull request built from it gets an issue of its own and says "Part of #N" for that
issue.

## Why

A CI round takes 45 to 60 minutes on each of the two runners. Issue #274: "In the 45 successful runs from 4 to 7
December 2026 the job took 45 to 60 minutes on both runners." Almost all of it is one test target,
`MacMoshHostTests`: 512 tests that ran for 2,939 to 3,266 seconds in the five logged jobs (the "Test run with 512
tests ... passed after" line of each log).

`main` takes a pull request only when the branch is up to date and both checks have passed
(`docs/releasing.md:40`). So every merge to `main` costs every other open pull request one more round. With rounds
near an hour, a day holds only a few merges.

The host tests run strictly one at a time. In every log the sum of the per-test times equals the run's own total
(3,226 against 3,226.4 seconds, for example). That is by design: `Tests/MacMoshHostTests/Support/HostScriptTests.swift:10`
puts `.serialized` on the parent of every host suite but `ReleaseRunbookTests`, which is a top-level suite of its own
(`Tests/MacMoshHostTests/ReleaseRunbookTests.swift:10`) and takes 0.05 to 0.08 s, because "three blocked suites at
once starve every other test in the run" (`:5-7`). Issue #278 (closed; its record is the comment at `scripts/test-target.sh:6-9`) then moved the
host tests into a process apart from the kit tests. Issues #279 and #270 are the kit-side follow-ups of the same
problem: calls and waits that need a free thread or a punctual clock.

The goal is a round under 20 minutes without losing a single test, keeping the two required check names.

## What the person gets

The pull request still shows the two required checks, `check (macos-15)` and `check (macos-26)`, so no repository
setting has to change. Above them it shows four lanes that do the work:

```
CI / tests and app (macos-15)        28m
CI / release tests (macos-15)        29m
CI / tests and app (macos-26)        30m
CI / release tests (macos-26)        30m
CI / check (macos-15)   Required     12s
CI / check (macos-26)   Required     11s
```

(Times are estimates for stage 1 with no queue. Stage 2 aims at 17 to 21 minutes per lane. Both are unverified
until a run measures them. After a merge, when several rounds start at once, the queue for macOS runners adds to
them: see "Rounds that start together" below.)

A passing gate says, in its log, that no test was left out of both lanes:

```
ci-gate.sh: tests and app (macos-15): success, 316 host tests
ci-gate.sh: release tests (macos-15): success, 196 host tests
ci-gate.sh: every host test was given to one lane: 512 of 512
```

(The counts are examples.) That each lane's tests then ran is proven inside the lane, by its count check.

A failing gate names the lane, says where the failing tests are listed, and gives the one command that runs that
part on a Mac:

```
ci-gate.sh: tests and app (macos-15): failure
ci-gate.sh: release tests (macos-15): success, 196 host tests
ci-gate.sh: FAILED. The failing tests are at the end of the log of "tests and app (macos-15)".
ci-gate.sh: to run that part on a Mac: scripts/check.sh host-other
```

The lane's own log ends with the run's own failure lines, copied as the run printed them, and the same command:

```
test-target.sh: MacMoshHostTests, other suites: FAILED
  ✘ Test renameKeepsEveryWindow() failed after 4.210 seconds.
  ✘ Suite DeskRenameTests failed after 61.003 seconds.
test-target.sh: to run this part on a Mac: scripts/check.sh host-other
```

(Names and times invented for the example.) Swift Testing's own result lines name only the test function, not its
suite: a passing test reads `✔ Test renameAndRemoveSendTheirArguments() passed after 2.633 seconds.`
(job 151966932860). So the summary keeps the run's `Test … failed` and `Suite … failed` lines and adds nothing to
them; the suite lines say which suite a bare function name belongs to. It matches the words, not the mark in front:
a skipped test is marked `✘` in jobs 148868356284, 148871008528 and 151966932860
(`✘ Test writeTheSelectScriptsForCI() skipped.`) but `➜` in jobs 148868355823 and 151966932243. No log here has a
failing test, so the exact wording of a failure line is unverified; task 3's stand-in test pins the match, and the
forced-failure trial shows the real lines.

On a Mac, `scripts/check.sh` with no argument still runs everything, in one go, as today. The one visible change
there is that lint now runs before the build, so a lint error shows in seconds instead of after 50 minutes.

## Goals, non-goals and anti-goals

**Goals**

- A round under 20 minutes on both macOS versions, reached in two stages that can each merge on their own.
- Every one of the 512 host tests and every kit test still runs on both macOS versions, on every round.
- Proof on every round that each host test was given to exactly one lane, checked by the gate, not by a person.
- The two required check names keep reporting, so the owner changes no setting.
- `scripts/check.sh` with no argument does what it does today on a Mac.

**Non-goals**

- Making slow tests faster.
- The kit fixes themselves: #279 (held calls on Dispatch queues) and #270 (waits that count checks) stay their own
  pull requests. This design keeps the kit tests in a process of their own and runs them before any host test, so
  it neither helps nor hurts them.
- Time limits in the two release workflows. #274 says those are the owner's decision.
- Caching `.build` with `actions/cache`. It is a new third-party action, which project rule 1 rules out without the
  owner's yes: `ReleaseWorkflows.pins` (`ReleaseWorkflowTests.swift:16-20`) pins only checkout, upload-artifact and
  download-artifact. Which branches' caches a pull request's round can restore, and how much a restore saves on a
  fresh macOS runner, are unverified.
- Larger runners. They need a credit card on file (Sources 6).
- A merge queue. It is for repositories owned by an organization (Sources 10). This repository is owned by a
  personal account (unverified; the owner can confirm).

**Anti-goals**

- No layout in which a skipped, cancelled or missing lane lets a required check pass.
- No change to how tests run inside a process in stage 1. Stage 1 only changes where they run.
- No new third-party action and no new tool on the runner.
- No `paths:` filter on the CI workflow, because a skipped workflow leaves its required checks pending (Sources 9).

## Constraints

**Project rules**

- Rule 1: no new dependency. The design uses only `actions/checkout`, `actions/upload-artifact` and
  `actions/download-artifact`, at the commits they are already pinned to, and `ubuntu-latest`, which
  `.github/workflows/macos-release.yml:22` already uses.
- Rule 5: every outside fact below has a source or is marked unverified.
- Rule 7: tests use temporary folders. The new script tests use the stand-in pattern of `TestTargetScriptTests`.
- Rule 8: one issue, one branch, one pull request, "Part of #N".

**Earlier decisions in the repository**

- Branch protection: "A pull request merges only when it is up to date with `main` and both CI checks,
  `check (macos-15)` and `check (macos-26)`, have passed" (`docs/releasing.md:40`). The setup is a classic branch
  protection rule with "Require branches to be up to date"
  (`docs/superpowers/specs/2026-11-27-release-from-github-design.md:17`, `docs/build-log.md:491`).
- The two names come from one line today: `name: check (${{ matrix.os }})` (`.github/workflows/ci.yml:13`).
- One process per test target, kit apart from host: `scripts/check.sh:32-35`, explained at
  `scripts/test-target.sh:6-9`, pinned by `TestTargetScriptTests.checkRunsEachTestTargetInAProcessOfItsOwn`
  (`Tests/MacMoshHostTests/TestTargetScriptTests.swift:71-85`). That test requires exactly one
  `scripts/test-target.sh <target>` line per test target in `check.sh` and no `swift test` of its own, so this
  design must rewrite it (task 2).
- One at a time inside the host process: `HostScriptTests.swift:10` (`.serialized`), added in #48.
- The release suites are selected by one pinned filter: `swift test --filter '[./]Release[A-Za-z]*Tests/'`
  (`macos-release.yml:48`), kept as `ReleaseWorkflows.testFilter` (`ReleaseWorkflowTests.swift:102`) and proven by
  `ReleaseWorkflowTests.theTestFilterSelectsOnlyTheReleaseSuites` (`ReleaseWorkflowTests.swift:846-875`), which lists
  both name shapes, `MacMoshHostTests.HostScriptTests/<Suite>/` and `MacMoshHostTests.<Suite>/` (`:851-853`). Those
  suites need no tmux, because the release Build job installs none (`ReleaseWorkflowTests.swift:843-845`).
- That filter has no target in it, so the release Build job also runs the two kit suites whose names match it,
  `ReleaseCheckerTests` and `ReleaseFeedTests` (`Tests/MacMoshKitTests/ReleaseCheckerTests.swift:5`,
  `ReleaseFeedTests.swift:5`), in the same process as the host release suites: the mix `test-target.sh:6-9` warns
  against. That is an existing case. This design leaves it as it is; it belongs in an issue of its own.
- The release workflows are guarded or the owner's call (#274;
  `docs/superpowers/specs/2026-12-06-release-disk-image-design.md:312-330`). `scripts/sign-app.sh`, where lint now
  fails, runs in the Sign job of the guarded workflow.
- The workflow reader `Tests/MacMoshHostTests/Support/WorkflowFile.swift:5-7` refuses flow lists (`[`). `ci.yml`
  has two (`:6`, `:21`), so they become block lists before any test reads the file.
- #280's commit (5b4b37f): "One passing run is not proof for a fault that comes and goes".

**What the logs measured** (parsed with `python3 -I` from the five job logs of 10 and 14 December 2026)

| Phase | Time |
|---|---|
| checkout and `brew install` | 13 s |
| rules, embed and type checks | 6 s |
| `swift build` | 46 s |
| kit step (mostly compiling both test bundles; the kit tests take 4 to 6 s) | 104 s |
| host tests, release suites | 1,527 to 1,662 s |
| host tests, all other suites | 1,412 to 1,604 s |
| lint | 2 s |
| app step | 102 to 108 s |

The first four rows and lint come from job 151966932860 (macos-15). The release figure is the sum of the 14
`Release…Tests` suites in each log; it already holds `SigningTheImage`, which is nested inside a release suite
(`ReleaseDiskImageTests.swift:497`), so it is not added twice. The largest suite is `ReleaseApproveTests` (425 to
499 s).

Lint failed after the tests in three of the five jobs: shellcheck 0.12.0 reports SC2337 at `scripts/sign-app.sh:77`.
`brew install shellcheck` (`ci.yml:25`) names no version, and the logs show what that gives: jobs 148868355823 and
148871008528 installed shellcheck 0.11.0, the other three installed 0.12.0 (the "Bottle shellcheck (X)" line of each
log), and only those three failed lint.

The logs also show how a run counts a parameterised test. In every host log there are 512 `✔ Test … passed` lines
for the 512 tests of the summary line, while jobs 148868356284, 148871008528 and 151966932860 also print 253
`Passing N arguments` lines. So the summary counts a parameterised function once. The summary line itself comes in
two forms: `Test run with 512 tests in 38 suites passed after 3226.393 seconds.` (jobs 148868355823 and
151966932243) and `Test run with 512 tests passed after 3042.563 seconds.` (the other three), so the suite count
cannot be relied on. The `◇ Test … started` lines cannot either: 513 in three logs, 762 in jobs 148868355823 and
151966932243.

**Outside facts that bind** (full quotations in Sources)

- A required check is matched by the job's name alone, and a job's name may use matrix values (Sources 1, 2).
- A skipped job reports success, even as a required check (Sources 3). A job that needs a failed or skipped job is
  skipped unless it has a condition, and GitHub's advice for required checks that depend on other jobs is
  `always()` with `needs` (Sources 4).
- `needs.<job_id>.result` is one of `success`, `failure`, `cancelled` or `skipped` (Sources 5).
- Job names should be unique across all workflows (Sources 7). No other workflow uses `check (…)`,
  `tests and app (…)` or `release tests (…)` (checked by grep of `.github/workflows/`).
- At most 5 macOS jobs run at once on the Free, Pro and Team plans, 50 on Enterprise (Sources 8). Which plan applies
  here, and whether the owner's other repositories draw on the same 5, is unverified (question 5).
- `macos-15` and `macos-26` are the same size of runner for public repositories: 3 M1 CPUs and 7 GB (Sources 12),
  free and unlimited (Sources 13).
- How `needs` treats the legs of a matrix job is unverified. This design writes plain jobs, so it does not depend on
  it.
- Whether two uploads under one artifact name in one run collide with `actions/upload-artifact` v7.0.2, which folder
  layout `actions/download-artifact` v8.0.2 makes, and whether a re-run attempt sees the artifacts of an earlier
  attempt, are unverified. The design gives every artifact a name of its own and does not depend on them.

## Approaches

Three ways were considered.

**A. Take `.serialized` off, split by the release filter.** Drop `.serialized`, so about three host tests run at
once in one process, and split the host tests into a release leg and a rest leg with a matrix and one gate.

- For: the smallest change, and one regex plus its complement covers every test with no list to keep.
- Against: the whole gain rests on concurrency inside one process, the exact thing `HostScriptTests.swift:5-7` was
  written to prevent. How Swift Testing schedules tests and what `.serialized` does are documented here only by the
  repository's own comment (unverified). The fixed number of terminal devices (`HostHarness.swift:137-142`) and the
  60-second deadline in `HostHarness.execute` would meet three tests at once on 3 CPUs.
- As written it also had a bug: the rest leg set `MACMOSH_HOST_PART=rest` for all of `check.sh`, so the kit call
  inherited it and would exit 64 by its own rule. And dropping `.serialized` silently changes the release Build job
  (`macos-release.yml:48`), which would then run the release suites side by side.

**B. Parts in parallel processes on one runner per OS.** A new `test-parts.sh` builds once and runs the host target
as two processes at once in one host job per OS, with a committed table of suite times, a summary artifact and a
rerun line.

- For: the best failure output, and the parts are computed from `swift test list`, so a new suite needs no step.
- Against: its own numbers miss the goal. Two parts at once on one runner give at best 1,470 to 1,630 s of tests
  plus about 170 s of setup and build, about 27 to 30 minutes, not the 17 it claimed. At no speed-up it is about 50
  minutes, not 27. It depends on two `swift test` processes sharing one `.build` (unverified), and adds a script, a
  table and artifacts to keep.

**C. Two lanes per OS, then two processes per lane (recommended).** Stage 1 moves the release suites to a second
macOS job per OS. Inside each process tests run exactly as today. Stage 2, a separate pull request, runs two
processes per lane after one build.

- For: stage 1 cannot make CI less reliable, because nothing about how a test runs changes. A round that runs alone
  drops from about 55 to about 30 minutes (estimate). The gates prove on every round that no test was lost. Stage 2
  is decided by measured rounds, not assumed.
- Against: stage 1 alone misses 20 minutes. It doubles a round's macOS jobs from 2 to 4, so rounds that start
  together queue sooner (below). Stage 2 rests on an unverified question (two `swift test` runs sharing one `.build`
  on 3 CPUs). It brings more parts to learn than A: stages in `check.sh`, a gate script, small name files.

Why C: it is the only one whose first pull request is safe to merge before the speed-up question is answered, and
the only one whose gate checks both every lane's result by name and the coverage of every test. More jobs alone
cannot reach 20 minutes: a round is about 6,400 to 7,100 s of macOS work, and at most 5 macOS jobs run at once, so
even perfect packing gives about 21 minutes. In practice it is worse, because every extra job pays its own setup and
build, and an app pull request also starts four macOS picture jobs (`menu-pictures.yml:77` and `:148`, each on both
versions). So stage 2 has to make the tests themselves finish sooner.

**Rounds that start together.** Issue #274 says the repository gets "one of the five macOS jobs that GitHub runs at a
time". A merge to `main` starts a push round (`ci.yml:5-6`) while each open pull request needs a new round. These
are estimates from the lane times above, assuming the 5 are not shared with other repositories (unverified; see the
measurement below):

| Rounds at once | Today (2 jobs of 55 min each) | Stage 1 (4 of 30) | Stage 2 (4 of 20) |
|---|---|---|---|
| One pull request round alone | 55 min | 30 min | 20 min |
| A push round and one pull request round | 4 jobs: 55 min | 8 jobs: the last 3 wait, about 60 min | about 40 min |
| A push round and two pull request rounds | 6 jobs: the last waits, about 110 min | 12 jobs: about 90 min | about 60 min |

So stage 1 alone is no faster in the usual case after a merge unless fewer jobs start. Two measures cut them, both
the owner's call (question 5): the push round to `main` could run fewer lanes, since with "up to date" required the
pull request's round already tested the tree the merge makes; and a `concurrency:` group with cancel-in-progress on
pull request rounds would free the runners of a superseded commit (how `concurrency:` behaves is unverified here). If
that group is adopted, a cancelled lane is an expected result, and the gate's red check for `cancelled` is then the
normal end of a superseded round, not a fault.

**Measured on 15 December 2026.** At 06:54 UTC the jobs of this repository's 45 newest workflow runs were read from
GitHub's API: 121 jobs, 116 of them on macOS. Every number below is recomputed from that list; times are UTC.

- The most macOS jobs of this repository that ran at one moment was 5, reached on 9, 10, 14 and 15 December. Left
  out: 28 cancelled jobs whose start time equals their creation time to the second. Every queued job in the list
  shows that too, so those times do not show that the job ran.
- One push to one pull request that touched paths the picture workflows watch: the runs of branch
  `fix/238-shellcheck-pipefail` created at 03:24:09 started 13 macOS jobs, CI 2, Menu pictures 4, Disk image
  pictures 3, Terminal scripts 2 and Icon pictures 2. They ran 266 job minutes in all (each rounded: CI 119, Menu
  pictures 118, Terminal scripts 15, Disk image pictures 7, Icon pictures 6). The two CI jobs waited 9 and 11
  minutes and ran 59 and 61. The last job, Menu pictures' `pictures (macos-15)`, waited 58 minutes and ended 88
  minutes after the runs were created. The push itself is not in the list.
- The push round on `main`, run 49466530208, whose jobs were created at 04:53:00: `check (macos-15)` waited
  9 min 35 s before it started, `check (macos-26)` 66 min 37 s.
- The newest pull request round that had not started, run 49468713517 (branch `test/250-socket-rule-full-path`),
  created at 05:09:36: both its jobs had been queued for 104 minutes when the list was read.
- At 06:54, 3 jobs were running and 7 were queued, all on macOS. From 04:53:59, when the oldest of the 7 was
  created, until 06:54, no more than 4 of this repository's jobs ran at one moment (the same 28 left out).

What the list does not show: why fewer than 5 ran while jobs waited. It holds this repository's jobs only. Other
repositories of the same account may hold the rest of the 5 (unverified).

Taken from A: the release filter and its complement instead of C's hand-kept list of suites, and A's
`ReleaseHarness(inherited:)` fix, landed first as a safety fix. A's in-process route stays as the alternative for
stage 2 (question 3). A's forced-failure trial proves the gate goes red.

Taken from B: lint first, the failing tests and the rerun command at the end of the log, one build followed by
`swift test --skip-build` in stage 2 (both SwiftPM flags unverified; task 7 confirms them first), and longest-first
balancing of the stage 2 halves with a 60-second default for
any suite the table does not name.

## The design

### Stage 1: two lanes per OS

**`scripts/test-target.sh <target> [part]`**

- With one argument it behaves exactly as today (`test-target.sh:17-35`).
- A second argument is accepted only for `MacMoshHostTests`, and only `release` or `other`. Anything else exits 64
  with the usage line. The part is an argument on the host line only, never an environment variable, so the kit call
  can never inherit it (the bug in approach A).
- The name files come first. In part mode the script runs `swift test list` with no filter, keeps the lines that
  start with `MacMoshHostTests.`, and writes them to `.build/host-tests-all.txt`. It splits that file with
  `grep -E` and the release pattern `[./]Release[A-Za-z]*Tests/`, which is `ReleaseWorkflows.testFilter`
  (`ReleaseWorkflowTests.swift:102`): matching lines go to `.build/host-tests-release.txt`, the rest to
  `.build/host-tests-other.txt`. Both lanes write all three files. Every pattern stays inside what POSIX extended
  expressions (`grep -E`) and Foundation's regular expressions (`swift test --filter`, as `ReleaseWorkflows.matches`
  uses them, `ReleaseWorkflowTests.swift:97-99`) read the same way: literals, `.`, `*`, `?`, bracket lists, groups and
  `^`, nothing else. That the two engines agree on this subset is unverified; the count check below catches it if
  they do not. An empty part file fails the run.
- `release` runs `swift test --filter '^MacMoshHostTests(\..*)?[./]Release[A-Za-z]*Tests/'`. The pattern ends with
  `ReleaseWorkflows.testFilter`, and the optional group lets it select both name shapes: suites under
  `MacMoshHostTests.HostScriptTests/` and the top-level `MacMoshHostTests.ReleaseRunbookTests/`. (A pattern
  `^MacMoshHostTests\..*[./]Release…` needs a second `.` or `/` after the target, so it misses `ReleaseRunbookTests`.)
- `other` runs the complement. First choice: `swift test --filter '^MacMoshHostTests\.' --skip '[./]Release[A-Za-z]*Tests/'`.
  Whether `--skip` applies to Swift Testing tests in Swift 6.4.2 is unverified, so task 3 tries it first.
  Fallback: a filter built from the suite names in `.build/host-tests-other.txt`, each bounded on both sides as a
  whole segment, `[./]<Suite>/`, so one suite's name can never select another whose name contains it. Either way no
  list of suites lives in the repository, so a new suite needs no edit.
- Each part writes its own log, `.build/test-target-MacMoshHostTests-release.log` or `-other.log`.
- The run fails unless the run's "Test run with N tests" count equals the number of lines in the part's name file.
  This check is always on in part mode and cannot be turned off. It is the one check that proves the tests of a
  part ran: the gate's partition check later only proves that the two name files split the list. The logs show the
  summary counts a parameterised function once, as one line of `swift test list` is expected to (What the logs
  measured); that `swift test list` prints such a test once is unverified, and task 3's trial compares the two. If
  they differ, the check counts the run's `Test … passed` and `Test … failed` lines instead, never the `started`
  lines. The summary is read with a pattern that accepts both of its forms, as `test-target.sh:32` already does.
- On failure the script prints the run's `Test … failed` and `Suite … failed` lines as the run gave them, and the
  line `to run this part on a Mac: scripts/check.sh host-<part>`.

**`scripts/check.sh [stage …]`**

- Named stages: `rules` (the `Paths.standard(` grep, the embed checks, the two type checks), `lint` (every
  shellcheck line, plus `shellcheck scripts/ci-gate.sh` and `shellcheck scripts/ci/app-starts.sh`), `build`, `kit`,
  `host`, `host-release`, `host-other`.
- The chosen stages always run in that fixed order, whatever order they are given in. A stage given twice runs once.
  `host` given together with `host-release` or `host-other` exits 64 and runs nothing, since it would run the release
  suites twice. An unknown stage exits 64 and runs nothing.
- With no argument it runs `rules lint build kit host`, that is, everything, with the host tests in one process as
  today. The one change on a Mac is that lint comes before the build.
- `host` is `scripts/test-target.sh MacMoshHostTests`. `host-release` and `host-other` are the two parts.
- The shape of the code: the arguments are read into a set first, then each stage is a top-level
  `if want <stage>; then` block whose body lines are not indented. Five tests read `check.sh` as text and need each
  shellcheck line to start a line, with a newline on both sides: `ReleaseScriptRulesTests.swift:108`,
  `ReleaseScriptTests.swift:91`, `ReleaseDiskImageTests.swift:405` and `:493`, and `TestTargetScriptTests.swift:85`.
  Unindented bodies keep all five passing unchanged. (`AppBundleTests.swift:221` and `MenuBarPicturesTests.swift:12`
  match without the newlines, so they are safe either way.)
- `scripts/ci-gate.sh` and `scripts/ci/app-starts.sh` are committed as executable files.

**`.github/workflows/ci.yml`**

Four lane jobs, written out, with no matrix, and two gates:

| Job id | Name | Runs on | Steps |
|---|---|---|---|
| `tests-15` | `tests and app (macos-15)` | `macos-15` | checkout, `brew install tmux shellcheck`, `scripts/check.sh rules lint build kit host-other`, `scripts/ci/app-starts.sh`, upload artifact `host-tests-other-macos-15-<attempt>` |
| `release-15` | `release tests (macos-15)` | `macos-15` | checkout, `scripts/check.sh host-release`, upload artifact `host-tests-release-macos-15-<attempt>` |
| `tests-26`, `release-26` | the same for `macos-26` | `macos-26` | the same, with `macos-26` in the artifact names |
| `check-15` | `check (macos-15)` | `ubuntu-latest` | `needs` its two lanes; `if: always()`; checkout; download its two artifacts; `scripts/ci-gate.sh` |
| `check-26` | `check (macos-26)` | `ubuntu-latest` | the same for `macos-26` |

- `<attempt>` is `${{ github.run_attempt }}`. Each artifact holds two files from its lane: the part's name file and
  that lane's own `host-tests-all.txt`. No two artifacts in a run share a name, so whether same-name uploads collide
  does not matter.
- Each upload step has `if: ${{ !cancelled() }}`, so the files go up after a failed or timed-out test step too, if
  they were written. Each gate downloads its two artifacts by name, each into a folder of its own
  (`gate/<artifact name>/`), in steps with `continue-on-error: true`, so a missing artifact never stops the gate
  before `ci-gate.sh` runs. That a download by name unpacks straight into the given `path` is unverified; the first
  trial round shows it, and if it does not, `ci-gate.sh` reports the file as missing and the gate is red, never green.
- Each gate needs only its own OS's lanes and reads only its own OS's files.
- The app step moves, word for word, into `scripts/ci/app-starts.sh`, which both `tests-*` lanes call. Two copies of
  a 90-line step in `ci.yml` would drift apart, and pull request #252 changes that step (`ci.yml`, 30 lines added and
  17 removed inside it): its rebase would apply to one copy only. #252 must be rebased by hand onto the new layout
  either way, moving its change into the script; question 2 asks which lands first.
- The release lanes install nothing with brew: the release suites need no tmux (`ReleaseWorkflowTests.swift:843-845`)
  and those lanes run no lint. `ReleaseHarness` also needs `jq` at `/usr/bin/jq`, `/opt/homebrew/bin/jq` or
  `/usr/local/bin/jq` (`ReleaseHarness.swift:93-95`). The release suites have run without `brew install` only in the
  release Build job, on `macos-26` (`macos-release.yml:35`); on `macos-15` they have always run after
  `brew install tmux shellcheck`, which in job 151966932860 poured tmux, shellcheck, libevent, ncurses, utf8proc and
  jemalloc, no jq, and the release suites still passed there, so the harness found a `jq` the image already had.
  That run is the evidence; the first stage 1 trial round is the proof for `release-15` without brew. If the harness
  cannot find it there, the fallback is to keep
  `brew install tmux shellcheck` on the release lanes and add `jq` to it, which breaks the "no new tool on the
  runner" anti-goal for that one lane and needs the owner's yes.
- Every lane has `timeout-minutes: 45`. Each gate has `timeout-minutes: 5`.
- The flow lists at `ci.yml:6` and `:21` become block lists, so `WorkflowFile` can read the file.
- Permissions stay `contents: read`. The triggers stay `pull_request` and `push` to `main` unless question 5 changes
  the push round. No secret is used.
- `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` (#279) is never set on a workflow step. A step that runs
  `scripts/check.sh rules lint build kit host-other` would pass it to the host part too, and host tests hold a pool
  thread while they wait (`test-target.sh:6-9`), so a strict pool would stall them until the lane's limit.

**Why `always()` and not `!cancelled()`.** GitHub's expressions page recommends `!cancelled()` for a job that should
run "regardless of its success or failure" (Sources 5). But a gate that does not run is skipped, and a skipped job
reports success (Sources 3). Whether a job held back by a cancel reports as skipped or as cancelled is unverified.
GitHub's own advice for required checks that depend on other jobs is `always()` with `needs` (Sources 4). So the gate
always runs, and a cancelled lane gives a red check, which is the honest result. The page's warning that `always()`
can hang on a step like getting sources is met by the gate's 5-minute limit.

**`scripts/ci-gate.sh`**

- Arguments: the OS, then pairs of lane name and result (`${{ needs.<id>.result }}`), then the folder the gate
  downloaded into.
- It checks the lane results first, before it looks for any file, so a failed lane is reported as a failed lane and
  not as a missing file. It fails unless every result is `success`. `failure`, `cancelled`, `skipped`, an empty value
  or a missing lane all fail.
- Then the files. It expects exactly this layout, made by the download steps above:
  `<folder>/host-tests-other-<os>-<attempt>/host-tests-other.txt`, `<folder>/host-tests-other-<os>-<attempt>/host-tests-all.txt`,
  `<folder>/host-tests-release-<os>-<attempt>/host-tests-release.txt` and
  `<folder>/host-tests-release-<os>-<attempt>/host-tests-all.txt`. It fails unless all four exist and none is empty,
  no file holds a line twice, the two lanes' `host-tests-all.txt` are equal, the two part files share no line, and
  together they equal `host-tests-all.txt` line for line, all compared after `LC_ALL=C sort`. It prints counts, never
  the files' text.
- What this proves, and what it does not: that the two lanes saw the same list and that the release pattern and its
  complement split it with nothing left over. It does not prove the tests ran; the count check inside each lane does
  that (Stage 1, `test-target.sh`). Both checks stay.
- It runs nothing from the files.
- It is written for `/bin/bash` 3.2 on macOS, where its tests run, as well as the bash of `ubuntu-latest`, where the
  gate runs: no GNU-only flags. It follows the release-script rules of `ReleaseScriptRulesTests.swift:47-50`: first
  line `#!/bin/bash`, first code line `set -euo pipefail`, no `mapfile`.
- On failure it names the lane and prints the `scripts/check.sh host-<part>` line, as sketched above. A missing file
  for a lane that passed (for example after "Re-run failed jobs", whose new attempt number the other lane's artifact
  does not carry) gets the line `re-run all jobs of this round`.

### Stage 2: two processes per lane (a separate pull request, after question 3)

- Each lane builds once (`swift build --build-tests`), then runs its part as two halves at once, each
  `swift test --skip-build` with its own filter and its own log. Both SwiftPM flags, and that a build made with the
  first is reused by the second, are unverified: no source was found for them and nothing in the repository uses them.
  Task 7's trial confirms them before anything else. Every live line carries a `[1/2]` or `[2/2]` prefix.
- The halves are made from `swift test list`: suites go longest first to the emptier half, using a short committed
  table of the suites over about 100 s, read from the logs. A suite the table does not name counts as 60 s. A stale
  table makes the halves less even, never loses a test: each half's run count is checked against its own name file,
  and the two halves' files must split the part's file exactly. Suite names are taken from both name shapes,
  `MacMoshHostTests.HostScriptTests/<Suite>/` and `MacMoshHostTests.<Suite>/`, and each half's filter is built from
  bounded `[./]<Suite>/` segments.
- The kit tests still run first and alone in lane `tests-*`. No kit test shares a process, or a moment, with a host
  test.
- Each half is still `.serialized` inside its process. Two host tests run at once on a lane, one per process.
- Estimated lane time: about 17 to 21 minutes if two processes give 1.6 to 2 times the speed of one (unverified).
- Undoing it is one line: run the halves one after the other.
- What it puts at risk, all unverified: whether two `swift test` runs can share one `.build` (if SwiftPM locks it,
  the halves' times add up and the trial shows it at once), the fixed number of terminal devices
  (`HostHarness.swift:137-142`, issue 223), and the clock deadlines under busy CPUs (`HostHarness.execute`, 60 s;
  `waitFor`, 30 to 90 s).

The alternative for stage 2 (question 3, option b) is approach A's: take `.serialized` off in one process. Before
either, task 1 removes the one process-wide change a test makes: `ReleaseHarnessTests.swift:21-23` calls `setenv`
for `APPLE_TEAM_ID` and `GH_TOKEN`. `ReleaseHarness` already drops those prefixes (`ReleaseHarness.swift:62-65`), but
`HostHarness` copies the environment and removes only five tmux and MacMosh names, not those two
(`HostHarness.swift:35-36`), and `setenv` changes it for every test in the
process.

### What happens on failure

| What fails | What the person sees |
|---|---|
| A host test | Its lane is red and lists the test; the gate for that OS is red and names the lane and the rerun command. |
| A lane times out, is cancelled or skipped | The gate's result check fails and names the lane. Its upload may be missing; the gate does not get that far. |
| A part's run leaves out tests its name file lists (for example `--skip` dropping more than the release suites) | The lane's count check fails: the run's count is not the file's. This, not the gate, is what catches it. |
| The two name files do not split the list (overlap, gap, duplicate, empty file) | The gate's partition check fails and gives the counts. A source scan catches a suite that fits neither pattern before merge too (task 3). |
| A part's filter matches no test | `test-target.sh` fails as today: "no test of … ran". |
| Lint | The `tests and app` lane fails within about a minute of starting, not after 50. |
| The gate's own checkout or download hangs | The gate stops after 5 minutes and is red. |
| One OS fails | Only that OS's required check is red, because each gate needs only its own lanes. |

### Older versions

- **A branch opened before the change.** Its round may run the old single job. That still reports
  `check (macos-15)` and `check (macos-26)`, so the required checks are met either way. Which copy of `ci.yml` a
  pull request's round uses is unverified; the design does not depend on it.
- **A Mac with an older checkout.** `scripts/check.sh` with no argument works the same in both versions.
- **The release Build job** (`macos-release.yml:48`) is unchanged by stage 1 and by stage 2 option (a). Only option
  (b) changes it.
- **Rollback.** Reverting the stage 1 pull request restores the single job with the same two names.

## How it is tested

All of this runs in `MacMoshHostTests` on any Mac, with stand-ins. No part needs a second Mac.

- **`test-target.sh` parts** (extend `TestTargetScriptTests`): the stand-in `swift` (`TestTargetScriptTests.swift:13-25`)
  gets a `list` answer, printing build lines and then test names of both shapes, top-level `ReleaseRunbookTests`
  included, and every part test sets it. Cases: the exact calls for `release` and `other`; a part given with
  `MacMoshKitTests`, an unknown part, or three arguments exits 64 and calls nothing; each part writes its own log and
  the three name files, with build lines left out; an empty part file fails; a count that does not match the name file
  fails; the failure summary keeps the `Test … failed` and `Suite … failed` lines, skips a skipped test's line whatever
  its mark, and ends with the rerun line; the existing one-argument tests keep passing unchanged.
- **Part coverage** (a source scan in the style of `theTestFilterSelectsOnlyTheReleaseSuites`): every host suite,
  inside `HostScriptTests` or top-level like `ReleaseRunbookTests`, matches exactly one part in both name shapes, and
  the release pattern in `test-target.sh` ends with `ReleaseWorkflows.testFilter` (`ReleaseWorkflowTests.swift:102`).
- **`check.sh` stages** (stand-in `swift`, `swiftc` and `shellcheck`): the calls with no argument equal the calls of
  `rules lint build kit host` in order; lint comes before `swift build`; stages given out of order run in the fixed
  order; a stage given twice runs once; `host` with `host-release` or `host-other` exits 64 and runs nothing; an
  unknown stage exits 64 and runs nothing. The pinned `checkRunsEachTestTargetInAProcessOfItsOwn` is rewritten to
  check that every test target is run by exactly one stage of the no-argument run, that the only host lines are the
  three named ones, that no line runs `swift test` directly, and that `shellcheck scripts/test-target.sh` stays. It
  reads a line as a call of `scripts/test-target.sh <target>` after any leading `NAME=value ` words, so #279's
  `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 scripts/test-target.sh MacMoshKitTests` in the `kit` stage still counts as the
  kit target's one line.
- **`ci-gate.sh`** (stand-in files): all `success` and a full partition passes; each of `failure`, `cancelled`,
  `skipped`, an empty result, a failed lane with no file (reported as the lane, not the file), a missing file, an
  empty file, a duplicate line, two `host-tests-all.txt` that differ, an overlap, and a missing test fails; the output
  holds no line from the files.
- **`ci.yml`**, read with `WorkflowFile` in a new `CIWorkflowTests`: the six job names; each gate's `runs-on`,
  `needs` (exactly its own two lanes), `if` and limit; each lane's limit; each artifact name holds its part, its OS
  and `github.run_attempt`; each upload has `!cancelled()` and each gate download has `continue-on-error`; both
  `tests-*` lanes call `scripts/ci/app-starts.sh`; no step sets `LIBDISPATCH_COOPERATIVE_POOL_STRICT`; the action pins
  equal `ReleaseWorkflows.pins`; no `paths:` filter; no other workflow has a job named `check (…)`.
- **Every round on the runner:** the gate's result and coverage checks.
- **Trial runs (on GitHub's runners, by an agent, not a person):**
  - A throwaway commit on the stage 1 branch makes one lane fail, to show that only its OS's gate goes red, what the
    real failure lines look like, and where the downloaded files land. "Re-run failed jobs" on that round shows the
    gate stays red. It is reverted before merge.
  - The first round shows that `release-15` finds `jq` with no `brew install`.
  - Three green rounds of stage 1, with each lane's time recorded in `docs/build-log.md`.
  - For stage 2, the green rounds question 3 asks for, on both OS versions, with each half's time.

What only the owner can check: which check names the repository's rule requires, and the "up to date" setting. Both
are repository settings no test can read. Nothing here needs a person at a Mac.

## The work

Tasks in build order. "Before" means it can be built and merged before the owner answers anything.

| # | Task | Size | When |
|---|---|---|---|
| 0 | Make lint pass again: SC2337 at `scripts/sign-app.sh:77`, in its own issue (question 4). Without it every trial round goes red for an unrelated reason. Settled on 14 December 2026 by pull request #283 (commit 2147a66), which rewrote that line in the form SC2337 asks for; it needs no answer. | S | After question 4 |
| 1 | `ReleaseHarness(inherited:)`; `ReleaseHarnessTests` stops calling `setenv`. | S | Before |
| 2 | Stages in `check.sh`, lint first, unindented stage bodies; the stand-in test; rewrite of `checkRunsEachTestTargetInAProcessOfItsOwn`. | M | Before |
| 3 | Parts in `test-target.sh`; the `list` stand-in; name files; try `--skip` once, else the computed filter; compare the run count with `swift test list`; failure summary; the coverage scan. | M | Before |
| 4 | `scripts/ci-gate.sh` and its tests, and its shellcheck line (unused until task 5). | M | Before |
| 5 | `scripts/ci/app-starts.sh` (the app step, moved word for word, with its shellcheck line); `ci.yml`: block lists, four lanes, two gates; `CIWorkflowTests`; the forced-failure trial and its revert; three green rounds. | M | After questions 1 and 2 |
| 6 | Record the stage 1 lane times in `docs/build-log.md`, and set the lanes' limit from them. | S | After task 5 |
| 7 | Stage 2 trial branch: two processes per lane, longest-first halves, prefixed lines; measure on both OS versions. | M | After question 3 |
| 8 | Stage 2 pull request, merged after the agreed green rounds. | M | After task 7 |
| 9 | The documents-only path ("A pull request that changes only documents"), built on the stages of task 2: the step that lists the changed files in both required jobs, the rule with a test for each way it falls back to the full round, a stage that runs the suites that read documents; one trial round on a documents-only pull request and one on a mixed one. | M | After question 6 |

`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` on the kit stage is #279's own "done when", so it lands in #279's pull
request, set only on the kit line inside `check.sh`'s `kit` stage
(`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 scripts/test-target.sh MacMoshKitTests`), never on a workflow step, so the
host part never inherits it. The rewritten pinned test accepts that line (How it is tested). #270 needs nothing from
this design.

## A pull request that changes only documents (question 6)

Today such a pull request runs the full round: CI starts both jobs, about an hour each. None of the four picture
workflows starts, because no `paths:` list of theirs names `docs/` or a `.md` file (`disk-image-pictures.yml:23-32`,
`icon-pictures.yml:8-10`, `menu-pictures.yml:59-65`, `terminal-scripts.yml:13-20`).

**What reads documents.** These read `README.md`, a file under `docs/`, or every tracked file, so a short path must
still run them:

| What | Where | Reads |
|---|---|---|
| `AppBundleTests` | `Tests/MacMoshKitTests/AppBundleTests.swift:103` | every tracked file (`git ls-files`, `:107`) |
| `MarketingPageTests` | `Tests/MacMoshKitTests/MarketingPageTests.swift:112` and `:159` | `docs/images/*.png` (`:113-114`), `README.md` (`:160`) |
| `ScriptLinesTests` | `Tests/MacMoshKitTests/ScriptLinesTests.swift:19` | `README.md` (`:20`) |
| `UpdateRowsTests` | `Tests/MacMoshKitTests/UpdateRowsTests.swift:42` | `README.md` (`:43`) |
| `ReleaseRunbookTests` | `Tests/MacMoshHostTests/ReleaseRunbookTests.swift:10` | `docs/releasing.md` (`:12`, `:36`, `:85`) and two designs (`:116`, `:122`) |
| `scripts/embed-dot-art.sh --check` | `scripts/check.sh:21`, the `rules` stage | `docs/superpowers/specs/look-2026-11-25/dotted-mountain.svg`, the source of `MountainArtTable.swift` |

`ReleaseRunbookTests` is in the slow `MacMoshHostTests` target, but it is a top-level suite of 0.05 to 0.08 s. So
the short path still builds both test bundles, then runs only these five suites. With the `rules` and `lint` stages
of task 2 that is about 3 minutes on a runner, from the phases in "What the logs measured" (13 + 6 + 46 + 104 + 2 s,
plus the suites): an estimate, unverified until a trial round. The queue comes on top.

**What GitHub documents.** A workflow skipped by a path filter leaves its checks "Pending" and blocks merging, and
a job skipped by a condition reports "Success" (Sources 3, 9 and 15). So neither a `paths:` filter nor a job-level
`if:` can carry the rule: the first blocks every documents-only pull request, the second lets one merge with no test
run. Both required jobs start, and a step inside each decides, so a failing suite still turns the check red. A second
workflow that reports the same two names for such pull requests is ruled out too: job names should be unique across
all workflows (Sources 7).

**How a job learns the changed files.** For a pull request, `GITHUB_SHA` is the merge commit and `actions/checkout`
checks it out (Source 16). By default checkout fetches a single commit; its README reaches `HEAD^` with
`fetch-depth: 2` (Source 17). `github.event` is the event's webhook payload (Source 18); a pull request's `base.sha`
appears in GitHub's REST example of a pull request (Source 19), but that the `pull_request` event's payload holds
it is unverified. GitHub's own path filters compare a pull request by a three-dot diff (Source 20). The design uses
checkout with `fetch-depth: 2`, then `git diff --name-only --no-renames HEAD^1 HEAD`. `--no-renames` turns rename
detection off (Source 21). A run of git 2.54.0 on a Mac on 14 December 2026 showed why it matters: a file moved from
`Sources/` to `docs/` is listed only as its `docs/` path without the option, and as both paths with it. Unverified
until task 9's trial round: that the merge commit's first parent is the tip of the base branch, and that the list
equals the pull request's own list of changed files. The trial prints the list in the log, on a documents-only
pull request and on a mixed one.

**The rule falls back to the full round.** The step chooses the short path only when all three hold; anything else
runs the full round:

- the event is `pull_request`. The push round to `main` is not changed by this question; question 5 covers it.
- `git diff` exited 0 and the list is not empty. A git error, a missing parent or an empty list gives the full round.
- every path in the list is under `docs/` or ends in `.md`. One path elsewhere, `.github/`, `scripts/`, `Sources/`,
  `Tests/` or `marketing/` included, gives the full round.

Each of these is a separate exit in the step's script, with a test of its own (task 9). In the stage 1 layout the
step runs in each lane; a documents-only `release-*` lane runs no test, so its gate needs one more rule: it accepts
that only when both lanes of its OS report the short path. That rule and its tests are part of task 9.

## Questions for the owner

1. **Which checks are required, and how is a red lane retried?** (a) Keep the two names, now on the gate jobs: no
   setting changes. A red lane is retried with "Re-run all jobs"; "Re-run failed jobs" leaves the gate red, never
   green. Recommended. (b) As (a), but "Re-run failed jobs" must work too: the gate then reads the newest attempt of
   each lane's artifact, which rests on an earlier attempt's artifacts being visible to a re-run (unverified; the
   trial shows it). (c) Require the four lane names instead and drop the gates, so one lane re-runs alone but nothing
   checks that every test ran.
2. **Which lands first, stage 1 or pull request #252?** Both change the app step in `ci.yml`. (a) Stage 1 first;
   #252 is then rebased by hand, its change to the app step moved into `scripts/ci/app-starts.sh`. Recommended, since
   stage 1 needs no test by the owner. (b) #252 first; stage 1 then moves #252's version of the step into the script.
   (c) Hold stage 1's `ci.yml` task until #252 is decided either way.
3. **May one target's tests run in several processes, and how should stage 2 work?** The rule keeps host tests apart
   from kit tests; stage 2 (a) needs it to allow two host processes. (a) Two processes per lane, merged after 5 green
   rounds on both versions. Recommended. (b) Take `.serialized` off in one process, which also changes the release
   Build job. (c) Stop at stage 1, about 30 minutes for a round that runs alone.
4. **How should lint pass again?** (a) Fix the one line in `sign-app.sh`, which runs in the guarded Sign job, in its
   own pull request. Recommended. (b) Hold shellcheck at 0.11.0 (how, with brew, is unverified). (c) Leave it: the
   lane now fails in a minute. Settled on 14 December 2026 by pull request #283 (commit 2147a66), which fixed that
   line in its own pull request, as (a) proposes; this question needs no answer.
5. **How should the rounds a merge starts be kept from queueing?** First, which GitHub plan applies, and do your other
   repositories share its 5 macOS jobs (Sources 8)? Then: (a) keep "Require branches to be up to date"; the push
   round to `main` runs only the rules and lint, since the pull request's round tested the same tree (expected, but
   unverified); pull request rounds cancel a superseded commit's round. Recommended. (b) As (a), but the push round to `main` keeps all four
   lanes. (c) Turn "up to date" off: fewer rounds, but a merge is not retested on the latest `main` (Sources 14).
6. **What must a pull request that changes only documents run?** (a) Both required jobs still start and read the
   pull request's changed files. When every one is under `docs/` or is a `.md` file, each runs the `rules` and
   `lint` stages and the five suites that read documents, about 3 minutes (estimate); anything else runs the full
   round. Recommended. (b) As today: every pull request runs the full round, about an hour on each OS. (c) As (a),
   but only `check (macos-15)` runs the short path, and `check (macos-26)` passes once it has read the list. That
   saves one short job of about 3 minutes per such round, but a green `check (macos-26)` then means no test ran on
   that version.

## Sources

All read on 14 December 2026 between 19:20 and 19:23 PST. Sources 4, 6, 8, 12 and 14 were read again on
14 December 2026 at 20:07 PST.

1. "**Workflow**: The name format is `<job name>`." and "Required status checks do not take workflow, matrix, or
   event trigger types into account."
   https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/troubleshooting-rules
2. The contexts allowed in `jobs.<job_id>.name`: "github, needs, strategy, matrix, vars, inputs".
   https://docs.github.com/en/actions/reference/workflows-and-actions/contexts
3. "A job that is skipped will report its status as "Success". It will not prevent a pull request from merging,
   even if it is a required check."
   https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions
4. "If a job fails or is skipped, all jobs that need it are skipped unless the jobs use a conditional expression
   that causes the job to continue."
   https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idneeds
   And the row "A job depends on a failed job" of the page's table "Handling skipped but required checks": its result
   is "The dependent job is skipped and may not block merging", and its fix is "Use `always()` with `needs` for
   required checks that depend on other jobs."
   https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks
5. "`needs.<job_id>.result` … Possible values are `success`, `failure`, `cancelled`, or `skipped`."
   https://docs.github.com/en/actions/reference/workflows-and-actions/contexts
   And, on `always()`: "Avoid using `always` for any task that could suffer from a critical failure, for example:
   getting sources, otherwise the workflow may hang until it times out. If you want to run a job or step regardless
   of its success or failure, use the recommended alternative: `if: ${{ !cancelled() }}`"
   https://docs.github.com/en/actions/reference/workflows-and-actions/expressions
6. Larger runners: the page's table of macOS larger runners has an "XLarge" row: arm64 (M2), 5 CPUs (+ 8 GPU
   hardware acceleration), 14 GB of memory, 14 GB of storage, and the labels "macos-latest-xlarge, macos-15-xlarge
   (latest), macos-26-xlarge, xcode-27-xlarge". And: "You must have a valid credit card on file in order to use larger runners."
   and "Your GitHub Actions spending limit must be set to a value greater than zero."
   https://docs.github.com/en/actions/reference/runners/larger-runners (read again on 14 December 2026 at 20:07 PST)
7. "make sure that job names are unique across all workflows. Using the same job name in multiple workflows can
   cause ambiguous status check results and block pull requests from being merged."
   https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
8. The page's table of job concurrency limits, rows "Standard GitHub-hosted runner": Free 20 concurrent jobs and 5
   macOS jobs, Pro 40 and 5, Team 60 and 5, Enterprise 500 and 50 (columns: total concurrent jobs, maximum
   concurrent macOS jobs). And: "The maximum concurrent macOS jobs is shared across
   standard GitHub-hosted runners and GitHub-hosted larger runners."
   https://docs.github.com/en/actions/reference/limits#job-concurrency-limits-for-github-hosted-runners
9. A workflow "skipped by path filtering, branch filtering, or a commit message": "Associated checks stay in a
   "Pending" state and block merging".
   https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks
10. "Pull request merge queues are available in any public repository owned by an organization, or in private
    repositories owned by organizations using GitHub Enterprise Cloud."
    https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue
11. "When a cache is created by a workflow run triggered on a pull request, the cache is created for the merge ref
    … It cannot be restored by the base branch or other pull requests targeting that base branch."
    https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching
    (No longer cited: it covers only caches made on a pull request, so caching is now ruled out by project rule 1
    alone.)
12. The table of standard runners for public repositories, the macOS arm64 row: 3 CPUs (M1), 7 GB of memory, 14 GB
    of storage, labels `macos-latest`, `macos-15`, `macos-26` and `xcode-27`.
    https://docs.github.com/en/actions/reference/runners/github-hosted-runners
13. "Use of the standard GitHub-hosted runners is free and unlimited on public repositories."
    https://docs.github.com/en/actions/reference/runners/github-hosted-runners
14. The page's table of required status check types. Row "Strict": "The Require branches to be up to date before
    merging checkbox is checked." and "More builds may be required". Row "Loose": "You'll have fewer required
    builds" and "Status checks may fail after you merge your branch if there are incompatible changes with the base
    branch."
    https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets

Sources 15 to 21 were read on 14 December 2026 between 22:58 and 23:01 PST. Sources 3 and 9 were read again then and
say the same.

15. The page's table "Handling skipped but required checks". Row "A workflow is skipped by path filtering, branch
    filtering, or a commit message": "Associated checks stay in a "Pending" state and block merging" and "Avoid
    requiring workflows that can be skipped." Row "A job is skipped by a conditional": "The job reports "Success"".
    And: "Successful check statuses are `success`, `skipped`, and `neutral`."
    https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks
16. For the `pull_request` event: "`GITHUB_SHA` is the SHA of the merge commit on the merge branch" and "Because
    `actions/checkout` uses `GITHUB_REF` by default, it checks out the merge branch."
    https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows
17. `actions/checkout` at commit 3d3c42e5aac5ba805825da76410c181273ba90b1, the v7.0.1 that `ci.yml` pins: "Only a
    single commit is fetched by default, for the ref/SHA that triggered the workflow." Its example "Checkout HEAD^"
    sets `fetch-depth: 2` and runs `git checkout HEAD^`.
    https://raw.githubusercontent.com/actions/checkout/3d3c42e5aac5ba805825da76410c181273ba90b1/README.md
18. `github.event`: "The full event webhook payload."
    https://docs.github.com/en/actions/reference/workflows-and-actions/contexts
19. The example response of "Get a pull request" holds `"base": { "label": "octocat:master", "ref": "master", "sha":
    "6dcb09b5b57875f334f61aebed695e2e4193db5e", …`.
    https://docs.github.com/en/rest/pulls/pulls
20. "Pull requests: Three-dot diffs are a comparison between the most recent version of the topic branch and the
    commit where the topic branch was last synced with the base branch."
    https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax
21. `--no-renames`: "Turn off rename detection, even when the configuration file gives the default to do so."
    https://git-scm.com/docs/git-diff

Not found in any source, so marked unverified above: whether `swift test --skip` applies to Swift Testing; whether
`swift test list` prints a parameterised test once; the SwiftPM flags `swift build --build-tests` and
`swift test --skip-build`, and whether the second reuses the first's build; whether two `swift test` runs can share
one `.build`; whether POSIX extended expressions and Foundation's regular expressions agree on the subset the
patterns use; the exact wording of a Swift Testing failure line; how Swift Testing schedules tests and what
`.serialized` does; how `needs` treats matrix legs; whether a job held back by a cancel reports as skipped or
cancelled; how `concurrency:` with cancel-in-progress behaves; which copy of the workflow a pull request's round runs;
whether same-name artifact uploads collide in `actions/upload-artifact` v7.0.2, the folder layout of
`actions/download-artifact` v8.0.2, and what a re-run attempt sees of an earlier attempt's artifacts; which branches'
caches a pull request can restore; how to hold a brew formula at an older version; the owner's GitHub plan and
whether its macOS job limit is shared with other repositories; that this repository is owned by a personal account;
that a squash merge after an up-to-date round gives the tree that round tested.

Added for the measurement and question 6, also unverified: whether other repositories held macOS jobs while this
repository's jobs waited on 15 December; whether the `pull_request` event's payload holds `base.sha`; that the merge
commit's first parent is the tip of the base branch; that `git diff` against that parent lists exactly the pull
request's changed files; how long the short path takes on a hosted runner.

Not read for this draft: issue #278's text (its record is `scripts/test-target.sh:6-9`), the
bodies of most host tests, `build-app.sh`, and the release Build job's logs (so the release lane's build time of
about 150 s is an estimate from the kit step of job 151966932860).
