# A glance at the remote Mac, and when it runs hot (#135, #91): design

Written on 14 December 2026. Answered on 15 December 2026: 1 (d) a panel of its own in the window; 2 pictures and numbers with a short label, not sentences; 3 no "Running hot" words, the numbers change colour instead; 4 (a); 5 (b) not in `macmosh status`. The design is not yet amended to these answers.

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C
and takes parts from the others. It would become two pull requests: one says "Part of #135", the other "Part
of #91".

## Why

Issue #135, in the owner's words (24 November 2026): "backlog an item for us to who the remote machine stats
(should be ultra lightweight but show CPU/RAM/SSD/Battery, etc.)". The issue adds that it must be very light:
nothing new installed on the remote Mac, no process left running there and no extra connection. The numbers
ride on the status report the app already fetches about every 30 seconds. It names the place, a line or two in
the remote Mac's submenu and a small panel in the main window, and says the thermal level of #91 "belongs in
the same place".

Issue #91: the owner means to run the remote Mac with the lid closed by default. After sitting 2 he said: "we
can keep a check on the temps as i think that will be my default mode for now". A closed laptop sheds heat less
well, and nothing in MacMosh says how hot the remote Mac is (`docs/lid-closed.md:176`). The issue asks for
little: "The menu's summary line says so when the state is above normal, and stays quiet otherwise."

#91 also set three questions. The answers, with sources, are:

1. **What `pmset -g therm` prints once a warning is recorded, and whether it clears.** From Apple's pmset
   source: a date and a space, then "Thermal Warning Level = %d" or "Performance Warning Level = %d" on the same
   line; or a date, then "CPU Power notify" followed by one line per key. Each part can print an "Error:" line
   instead (S3). Whether a recorded warning ever clears: unverified. No Apple text says. This design does not
   read `pmset -g therm` (see Non-goals).
2. **Whether a script can read the thermal state without root.** Yes, as a pressure level, read with
   `notifyutil -g com.apple.system.thermalpressurelevel` (#91 comment 1, and the SDK header). The header gives
   two numberings: 0 to 4 for macOS, and 0 to 50 in steps of 10 otherwise (S4). Which one a Mac publishes under
   that name has not been seen, because the level has never read above 0. The four ProcessInfo states (nominal,
   fair, serious, critical) are an API with no documented command; reading them through JavaScript for
   Automation over ssh is unverified.
3. **Degrees without root.** No documented way was found. `powermetrics` shows temperature sensors, and
   Apple's own example runs it with `sudo`.

## What the person gets

In the normal case the menu bar, the Mac's line in the menu and the window's pill stay exactly as they are.
The remote Mac's submenu gains up to three grey lines, one per part, and the window gains one line under its
summary. These are words in the normal case, which rule 3 otherwise forbids; question 1 puts that to the owner.

```
Attic ▸   Share Screen
          Turn off lid-closed mode…
          Restart…
          ─────────
          Sign-ins working
          Awake on power
          Lid-closed mode on
          On power, 82%
          Load 2.3 on 10 cores                                       (new)
          Memory 11 of 16 GB                                         (new)
          210 GB free                                                (new)
          Home address reachable from here: yes
          ─────────
          Run the checklist…
```

When macOS reports thermal pressure on that Mac, one line comes first:

```
          Running hot                                                (only when hot)
          Sign-ins working
          …
```

The window header, under the hint:

```
Running hot · Sign-ins working · Awake on power · Lid-closed mode on · On power, 82%
Load 2.3 on 10 cores · Memory 11 of 16 GB · 210 GB free
```

Whether `macmosh status` prints the glance line is question 5. The draft's default is the joined line under the
summary line, indented the same way. A part that can't be read is left out. If no part can be read, there is
no line.

Every new word above is the draft's choice and waits on question 2.

Battery is not repeated: the summary already says "On power, 82%" (`StatusFormat.swift:133-136`).

## Goals, non-goals and anti-goals

**Goals**

- Processor load, memory and free disk for a Ready remote Mac, in the submenu and the window, from the report
  the app already fetches (#135).
- "Running hot" first in the summary when macOS reports pressure above Nominal, and nothing otherwise (#91).
- Only tools macOS ships, no root, no process left running, no extra connection.
- An older app keeps working with the new script, and a newer app with an older script.
- Every existing summary string, menu id and stored menu copy stays as it is.

**Non-goals (left for later, each needs its own yes)**

- A triangle on the Mac's line or the M for heat. It lights the M (see Constraints) and needs a two-check hold.
  It is not asked now; it can be raised after the lid-closed sitting.
- Degrees and fan speed: no root-free source is known.
- Swap, history, graphs, saving values between checks, notifications (#33), a "disk almost full" alert, keys
  in `macmosh status --json`, Linux (#225).
- Reading `pmset -g therm`. Nothing would use its values, whether they clear is unverified, and it would cost
  one more command in every check. A later pull request can add it when it has a use.

**Anti-goals (never)**

- A daemon or anything else running on the remote Mac between checks.
- `powermetrics`, `sudo`, or any tool a person must install.
- A percentage labelled "Processor" that is really a load average.
- Words in the normal case beyond the glance lines the issue asks for.

## Constraints

**Project rules (context.md).** Rule 1: Apple frameworks and tools macOS ships only. Rule 2: "remote Mac" in
anything a user reads. Rule 3: no words for the normal case, a message only when something is wrong. Rule 5:
every outside fact cited. Rule 7: tests use temporary folders. Rule 8: one issue, one branch, one pull request,
"Part of #N". Rule 9: plain wording.

**Earlier decisions**

- Nothing runs on the remote Mac between checks, and there is no MacMosh daemon
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:327`).
- New records keep protocol 1: "the new `windowinfo` and `view` records are new record types, which every app
  version skips." (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:706`). That change raised the script
  to 0.7.0 (`docs/build-log.md:216`).
- Two report changes wanted together "ship together as one script version"
  (`docs/superpowers/specs/2026-11-23-main-window-design.md:608`).
- An older script is replaced automatically, an older report format included, and a newer script is left alone
  (`docs/superpowers/specs/2026-12-06-remote-script-update-design.md:70-75`).
- "The summary line always says `Lid-closed mode on` or `off` for a laptop"
  (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md:673`). This design keeps that.
- The window design left out "a heat reading (issue #91)" and drawn-view tests
  (`docs/superpowers/specs/2026-11-23-main-window-design.md:128-129`).
- The summary lines were meant to leave the submenu for the window
  (`docs/superpowers/specs/2026-11-23-menu-submenus-design.md:457`), but the code still draws them there
  (`MenuModel.swift:221-231`). The glance lines follow the code. If the summary ever moves, they move with it.
- Issue #124 split the summary into one menu line per fact because "the single line was cut in the middle on a
  small screen" (`MenuModel.swift:218-219`). The glance follows that in the menu: one line per part.
- Words the menu shares with the window "do not change in this pass"
  (`docs/superpowers/specs/2026-11-25-look-design.md:285`). No existing word changes here; only new lines are
  added.
- The stored menu copies: "Never re-recorded: a change here is a change to the menu."
  (`Tests/MacMoshKitTests/Fixtures/menu/every-sample-menu.txt:7-8`). The existing samples carry no new
  record, so they draw no new line and the copies do not move.

**The code that binds**

- The parser skips a record type it does not know: `default: break   // a record type from a later version`
  (`Sources/MacMoshKit/Host/HostStatus.swift:245-246`). A protocol other than 1 makes the Mac "Needs setting
  up" (`StateResolver.swift:45-46`), so the protocol must stay 1.
- The script runs under `set -u` (`host/macmosh-host:5`) and prints the report in one `{ … }` block
  (`:2512-2537`) that ends with `printf 'end\n'` (`:2536`). If a new function stops the script, no `end` is
  printed, the report reads as cut off, and the whole Mac becomes "Needs setting up"
  (`.notSetUp(.unreadableReport)`, `StateResolver.swift:50`), not one field `-`.
- The script already forces the C locale where bytes matter (`LC_ALL=C`, `host/macmosh-host:465`, `:599`).
- Each check has 15 seconds: `static let sshTimeLimit: Duration = .seconds(15)` (`StatusChecker.swift:37`,
  used at `:143`). When an address runs out of time, the check moves on to the next address (`:69-81`). A slow
  read therefore costs the whole check, not one field.
- The M in the menu bar counts every top-level line marked `.attention`:
  `MenuBarIcon(symbol: symbol, attention: entries.filter { $0.mark == .attention }.count)`
  (`Sources/MacMoshKit/Look/MenuBarIcon.swift:47`). Any triangle on a Mac's line also lights the M.
- The submenu numbers summary lines by position: `"\(id):summary:\(i + 1)"` (`MenuModel.swift:223`). A line
  put first in `summaryFacts` would renumber every one of them.
- The window's page is built from `BoardWorkhorse`, not from `WorkhorseBlock`: `summary = w.summary`
  (`WindowPage.swift:141`). `BoardWorkhorse` has an explicit init (`Board.swift:65-70`) and is built in
  `BoardModel.swift:68` (`summary: block.summary, …`).
- The test harness puts stand-ins first on `PATH` (`Tests/MacMoshHostTests/Support/HostHarness.swift:43-44`)
  and points `HOME` at a temporary folder (`:39`). The script appends Homebrew's folders to the end of `PATH`
  (`host/macmosh-host:14`), so a stand-in for any tool called by bare name wins. A tool called by full path
  cannot be replaced (`StatusReportTests.swift:204-211`).
- The script's version is pinned twice: `MACMOSH_HOST_VERSION`, and
  `#expect(version.stdout == "0.14.3\n")` (`Tests/MacMoshHostTests/StatusReportTests.swift:454`).
- The picture run checks summary lines in the submenu through the accessibility tree
  (`scripts/ci/drive-menu.sh:412-414`), and each sample is a case of `SampleMenu`
  (`Sources/MacMoshKit/Menu/SampleMenu.swift:18-39`).
- PR #252 touches `Sources/MacMoshKit/Menu/MenuModel.swift` (a one-line doc comment) and
  `Sources/MacMoshKit/Board/SampleWindow.swift` (its list of changed files). This
  design touches `MenuModel.swift` in `headlineSubmenu`, a small merge risk, and leaves `SampleWindow.swift`
  alone until #252 lands. PR #252 can hide the menu, which is why the window must carry the glance too.

**Outside facts that bind (full quotations under Sources)**

- pmset needs root to change settings (S1). That `-g therm` needs none is inferred from the source and was
  seen in #91's runs. This design no longer reads pmset.
- The macOS thermal pressure levels are Nominal 0, Moderate 1, Heavy 2, Trapping 3, Sleeping 4 (S4), under
  the name `com.apple.system.thermalpressurelevel` (S5). The same header gives 0, 10, 20, 30, 40 and 50 for
  other platforms (S4). Which numbering Apple silicon Macs publish under that name: unverified.
- `notifyutil -g` prints "key value", and prints 0 for a name nobody serves (S6).
- `sysctl` ties privilege only to setting a value (S7). `hw.ncpu` is deprecated in favour of `hw.logicalcpu`
  (S8).
- `uptime` prints "load averages:" with three numbers, a comma after each but the last, in the manual page's
  example (S9). It is a load average, not a percentage. Whether macOS 15, 26 and 27 print that exact shape:
  unverified until a fixture is recorded.
- `vm_stat` prints totals "along with the page size", including "Pages active", "Pages wired down" and "Pages
  occupied by compressor" (S10).
- `df -k` gives 1024-byte blocks and overrides `-P`. Inode columns are now the default, and `-I` suppresses
  them (S11). df(1)'s example says that on its machine the APFS volumes share one partition, so size and
  available space are the same for all of them (S11). That `$HOME`'s volume reports the whole container's free
  space on every remote Mac is inferred: unverified. `-n` gives possibly stale figures for a file system that
  could not answer "without a long delay" (S11).
- That `vm_stat`, `df`, `uptime` and `notifyutil -g` need no root: their manual pages name no privilege, and
  #91 comment 1 ran `notifyutil -g` as a normal user. For the other three it is unverified.
- Whether macOS ships a command that limits how long one read may run: unverified. None is used.

## Approaches

Three ways were weighed. All three use the same documented commands and keep protocol 1.

| | A: smallest | B: best experience | C: least risk (recommended) |
|---|---|---|---|
| What shows | Load and free disk added to the summary facts; "Running hot" with a triangle on the Mac's line | Processor, memory and disk on their own line; "Running hot" and "Disk almost full" with triangles; JSON | Processor, memory and disk on their own lines; "Running hot" first in the summary, no triangle |
| Memory | Left out | Yes | Yes |
| Existing strings and stored copies | Unchanged | Copies re-recorded | Unchanged |
| Unseen hot path | Lights a triangle and the M | Lights a triangle and the M, with a two-check hold | Words only |
| Size | M | L | M |

- **A** is the smallest, but it drops memory, which #135 names. It also lights the M without saying so, and it
  overstates the evidence: the 110.61 reading in #91 was the 15-minute load, and "the level at the peak was not
  read" (#91 comment 2).
- **B** gives the most, but goes beyond both issues: a disk alert with thresholds nobody sourced, a hold kept
  in a file it did not read, and re-recorded stored copies. Its "Processor 14%" is a load average shown as a
  percentage. It also says recorded pmset warnings are not judged, yet judges on `CPU_Speed_Limit`, which comes
  from the same recorded status.
- **C** follows #91's own words ("says so when the state is above normal, and stays quiet otherwise") and adds
  no new mark. The script makes no judgement and lets only numbers through. Every judgement sits in fast Swift
  tests.

This draft recommends C, with these changes:

- "Running hot" is judged on the pressure level only, and `pmset -g therm` is not read.
- Disk is read with `df -k -I "$HOME"`, so the columns match the manual page's example (S11).
- Processor is worded "Load 2.3 on 10 cores" (from A), with `hw.logicalcpu`, not the deprecated `hw.ncpu`.
- Memory and disk use one unit (see the design).
- The script takes the last field of `notifyutil`'s "key value" output. Without that, the helper would reject
  every reading and heat would always be `-`.
- The claim that `sysctl` reads need no root rests on sysctl(8)'s "privilege to set" (S7), not on its
  "Changeable: no" column, which is about setting.
- C's test "old report equals old report plus new lines" proves only that the new parser is undisturbed. That an
  older app skips the new lines rests on `HostStatus.swift:245-246` and the existing `unknownRecordsAreIgnored`
  test (`HostStatusTests.swift:140`).
- A triangle is left for later (Non-goals). If it comes, it needs B's two-check hold, placed where the menu,
  the window and the command line share it, and it lights the M.

## The design

### Two pull requests, one script update for users

Rule 8 means one pull request per issue. The glance (#135) goes first and raises the script to 0.15.0. Heat
(#91) comes second and raises it to 0.16.0; both touch `cmd_status` and `HostStatus.parse`. New record types
took a minor raise before (0.7.0 for `windowinfo` and `view`, `docs/build-log.md:216`). PR 2 is rebased on main
after PR 1's squash-merge, then regenerates the embed and updates `StatusReportTests.swift:454` again. If both
merge before the next app release, users get them as one script update, as
`2026-11-23-main-window-design.md:608` asks.

### Host script (`host/macmosh-host`)

One helper and two records, next to `mm_battery_record` (`:2278`), printed in `cmd_status` after the `power`
record and before `end` (`:2536`). Every tool is called by its bare name, so tests can replace it.

Rules for every new function, because the script runs under `set -u` (`:5`):

- Arguments are read as `${1-}`, never `$1`, and every `local` is given a value where it is declared.
- Every tool's stderr goes to `/dev/null`, like the existing reads, and a failing tool gives `-`, never a stop.
- Every tool and every pattern test runs under `LC_ALL=C`, as the script does at `:465`. The app's ssh carries
  no locale (`:22-24`), but `macmosh status` run from a Terminal may pass one on (unverified), so the locale is
  set, not assumed.

The helper and the records:

- **`mm_number`** prints its argument if the whole of it matches `^[0-9]+(\.[0-9]+)?$` in the C locale, and `-`
  otherwise. So "2." and ".5" give `-`. Tabs, newlines and words never reach the report, so no tool output can
  forge a record.
- **`glance`** (PR 1), in the `key=value` shape the `power` record uses (`:2521-2523`):

  ```
  glance	load=2.31	cpus=10	memsize=17179869184	pagesize=16384	active=…	wired=…	compressed=…	diskfree=…	disksize=…
  ```

  | Field | Read from | Note |
  |---|---|---|
  | `load` | `uptime`: the word after "load averages:" (or "load average:"), with one trailing comma stripped, then `mm_number` | 1-minute load (S9) |
  | `cpus` | `sysctl -n hw.logicalcpu`, its own call, through `mm_number` | (S7, S8) |
  | `memsize` | `sysctl -n hw.memsize`, its own call, through `mm_number` | Two calls, so a failing first key cannot move the second value into its place |
  | `pagesize`, `active`, `wired`, `compressed` | `vm_stat` with no interval | the page size from its first line; trailing dots stripped (exact shape unverified until a fixture is recorded) |
  | `diskfree`, `disksize` | `df -k -I "$HOME"`: the second line only (`NR==2`), fields 4 and 2, each through `mm_number` | KiB (S11). A file system name with a space shifts the fields, so they are not numbers and the disk part drops to `-` instead of reading a wrong column |

- **`heat`** (PR 2):

  ```
  heat	pressure=0
  ```

  | Field | Read from |
  |---|---|
  | `pressure` | the last field of `notifyutil -g com.apple.system.thermalpressurelevel`, through `mm_number` (S5, S6) |

  `notifyutil -g` reads once and exits: only `-w` and `-#` wait (S6). The script passes any whole number
  through, 20 included, so the raw value can be read in the report.
- Regenerate `Sources/MacMoshKit/Host/HostScriptSource.swift` with `scripts/embed-host-script.sh`.

### Parser (`Sources/MacMoshKit/Host/HostStatus.swift`)

- New optional `glance: Glance?` and `heat: Heat?`, each set by a new `case` before `default:` (`:245`).
- A value is accepted only if the whole of it matches the same pattern as `mm_number`,
  `^[0-9]+(\.[0-9]+)?$`. That keeps out "nan", "inf", "1e999", hex and signs, whatever Swift's own number
  parsing would take. A whole-number field must also fit in `Int`; one that does not is nil. Every field is
  optional, and a missing or `-` value is nil.
- `Heat` holds `pressure: Int?`, the raw number, whatever its range. The judgement is in Swift (below).
- The doc comment at `:26-39`, which lists the lenient rules, gains the two records.

### Judgements, in Swift only (`Sources/MacMoshKit/Format/StatusFormat.swift`)

- **`isHot(_:)`** is true when `pressure` is at or above the threshold (Moderate 1, question 3) and at most 4.
  Nil, 0 and anything above 4 are "not hot".
- A pressure above 4 is not shown, but it is not lost: the app writes one `MenuLog` line,
  `heat pressure outside 0-4: N` (fixed words and a number, as `MenuLog.swift:8-10` requires), at most once per
  check, and the raw report shows it too. That lets the lid-closed sitting tell the 0 to 4 numbering from the
  10 to 50 one (S4).
- **`hotFact(_:) -> String?`** gives "Running hot" when `isHot`, and nil otherwise. It is not one of
  `summaryFacts`, so `summaryFacts`, every pinned string (`StatusFormatTests.swift:173-217`,
  `WindowPageTests.swift:132`) and every `<id>:summary:N` id stay as they are. `summaryLine` (`:124`) puts it
  first when there is one.
- **`glanceParts(_:) -> [String]`** builds the parts, and **`glanceLine`** joins them with " · ". Neither is
  one of `summaryFacts`, so nothing pinned moves.
  - Load: "Load 2.3 on 10 cores", one decimal place. With no `cpus`, or `cpus` 0, "Load 2.3".
  - Memory: "Memory 11 of 16 GB". Used is (active + wired + compressed) × page size, summed with
    `addingReportingOverflow` and `multipliedReportingOverflow`. The memory part is dropped on overflow, when
    `memsize` or `pagesize` is 0, or when used is more than `memsize`. That formula is our choice; whether it
    matches Activity Monitor is unverified.
  - Disk: "210 GB free", or "Under 1 GB free". Dropped when `disksize` is 0 or free is more than size.
  - Memory and disk both count 1 GB as 1,073,741,824 bytes, the unit df(1) calls "1 Gibibyte" for `-g` (S11),
    and both are written "GB". One unit on one line is our choice. How Finder or About This Mac count a GB was
    not read: unverified.
  - A part with a missing number is left out. All parts missing gives an empty list and a nil line.

### Shared block, menu, window and command line

- `WorkhorseBlock` (`Sources/MacMoshKit/Board/WorkhorseBlock.swift`) gains `hotFact: String?` and
  `glanceParts: [String]`, set for a Ready Mac only, next to `summaryFacts` (`:87`). Its `summary` (`:36`) puts
  `hotFact` first when there is one. It gains `glance: String?`, the parts joined with " · ".
- `MenuModel.headlineSubmenu` (`MenuModel.swift:221-231`) puts `MenuEntry(id: "<id>:hot", …)` first when there
  is a hot fact, and one `MenuEntry` per part, `<id>:glance:1` to `<id>:glance:3`, after the summary lines and
  before the home line. `<id>:hot` is a fixed id, so the summary ids never shift when heat comes and goes.
- `BoardWorkhorse` (`Board.swift:65-70`) gains `glance: String?`, an init parameter with a default of nil. It is
  set in `BoardModel.swift:68` from `block.glance`, next to `summary: block.summary`. `WorkhorsePage.init`
  (`WindowPage.swift:135-141`) copies it beside `summary = w.summary`. `WorkhorseHeader`
  (`WorkhorseHeader.swift:47-51`) draws it as a second secondary `Text`, the same style as the summary.
- `StatusFormat.text` (`:168-172`) prints "Running hot" first in the summary line when hot. Whether it also
  prints the glance line under the summary line is question 5.
- `macLine` (`MenuMark.swift:64-75`) and `MenuBarIcon` do not change.

### When something fails

| What happens | Result |
|---|---|
| A tool is missing, fails or prints something else | That field is `-`, and only that part drops |
| A new function reads an unset variable under `set -u` | The script would stop before `end`, and the whole Mac would show "Needs setting up" (`StateResolver.swift:50`). Prevented by `${1-}` and set locals; a host test with every new tool exiting 127 proves `end` still prints |
| Tool output carries tabs, newlines or words | `mm_number` turns it into `-` |
| `sysctl` fails for one key | Two separate calls, so only that field is `-` |
| `uptime` prints its load with commas, or without | One trailing comma is stripped before `mm_number`; both shapes are tested |
| The file system name in `df` has a space | Fields 2 and 4 are not numbers, `mm_number` gives `-`, and the disk part drops |
| A locale that writes a comma for the decimal point | Designed away: every read and pattern test runs under `LC_ALL=C`. A host test sets a comma-decimal locale and checks that the load still parses |
| A hostile but numeric report (huge numbers) | The Swift parser takes only plain digits, and the memory sum checks for overflow; the part drops and the app does not crash |
| A read is slow or hangs (`df` on a stalled disk, a stuck `notifyutil`) | The whole check fails for that address after 15 seconds (`StatusChecker.swift:37`, `:143`), the checker tries the next address (`:69-81`), and the Mac shows as unreachable or unreadable, not as a shorter glance. Each read is one shot with no sampling. PR 1 measures the cost on the CI runner, and the shape test fails past a budget (see the tests). If `df` is the slow one, `df -n` is the fallback (S11; how stale its figures are is unverified) |
| `notifyutil` reads 0 for a name nobody serves (S6) | 0 counts as "not hot", so it can never raise a false alarm. The cost is a possible false quiet |
| The Mac publishes the 10 to 50 numbering, not 0 to 4 | Unverified. Every hot reading would be above 4 and judged "not hot": "Running hot" could never show, a permanent false quiet. The raw value stays in the report, one `MenuLog` line records it, and the lid-closed sitting checks the numbering (question 4) |
| `notifyutil` does not work over a non-interactive ssh session | Unverified (#91 comment 1, "Still to see"). Then the heat part stays silent for good and cannot be told from "cool". The first sitting checks it |
| The pressure changes at every check | Words only, so a change makes no noise |
| A tool missing on macOS 15 or 26 | Unverified for `notifyutil`. That field is `-` |

### Older and newer versions on the two Macs

- **Older app, newer script.** The new records are new types, and the protocol stays 1. The older parser
  skips them (`HostStatus.swift:245-246`), and the existing `unknownRecordsAreIgnored` test pins that.
- **Newer app, older script.** `glance` and `heat` are nil, so nothing new is drawn and every word is today's.
  The script is replaced automatically after the next check (`2026-12-06-remote-script-update-design.md:70`).
- **Newer script than the app.** It is left alone (`:75`), and the older app skips the records.

## How it is tested

**Where the stand-in text comes from.** The builder records `uptime`, `vm_stat`, `df -k -I ~`,
`sysctl -n hw.logicalcpu`, `sysctl -n hw.memsize` and `notifyutil -g com.apple.system.thermalpressurelevel`
once, on a Mac or on the CI runner, and names the macOS version in each fixture. Anything that could name a
person or a machine is replaced with a placeholder (rule 4). Each fixture says whether it was recorded or built
from a manual page. Until a hot level is seen, a pressure above 0 is built, and says so.

**MacMoshHostTests** (slow, real bash, stand-ins on `PATH`):

- `StatusReportTests` gets stand-ins for `uptime`, `sysctl`, `vm_stat`, `df` and `notifyutil`. The tests check:
  - the exact `glance` and `heat` lines for the recorded output;
  - `uptime` with "load averages:" and commas, and with "load average:" and no commas, both giving the load;
  - `sysctl` with the `hw.logicalcpu` call failing: `cpus=-`, and `memsize` still right;
  - `df` with a file system name that has a space: `diskfree=-` and `disksize=-`;
  - every new tool's stand-in exiting 127 with no output: every `glance` and `heat` field `-`, and the last line
    still `end`;
  - empty output, and junk with tabs and newlines, each giving `-`;
  - `LANG` and `LC_ALL` set to a comma-decimal locale: the load still parses (if that locale is missing on the
    runner, the test proves less: unverified);
  - the version check at `:454` raised to the new number.
- A shape test runs the script with the real tools, on the CI runner and in the local gate. Each new record
  appears once, and every value is a number or `-`. It proves the shape only: on a runner VM, `notifyutil` may
  read 0. It also runs the new reads alone, with the same command lines, and fails if together they take more
  than 2 seconds. PR 1 logs the time of `status` before and after the change on the runner, so the budget can be
  checked against real numbers.

**MacMoshKitTests** (fast):

- `HostStatusTests`: each record; short, garbled, negative, "nan", "inf", "1e999", hex and too-large values,
  in the style of `:372-427`; `unknownRecordsAreIgnored` (`:140`) unchanged; a report with the new lines gives
  the same old fields as one without.
- `theBuiltInScriptIsTheFileInTheRepo` (`HostStatusTests.swift:103-108`) proves the embed was regenerated.
- `StatusFormatTests`: `isHot` as a table, row by row (nil, 0 to 4, 5, 10, 20, 255); `hotFact`;
  `glanceParts` and `glanceLine` with every part, each part missing, none, `cpus` 0, `pagesize` 0, `memsize` 0,
  used more than `memsize`, a sum that overflows, and free more than size; `summaryLine` with and without heat.
  All existing strings stay.
- `MenuTreeTests`: the `<id>:glance:1` to `:3` ids and the fixed `<id>:hot` id, with heat and without, and the
  `<id>:summary:N` ids the same in both.
- `BoardModelTests`: `BoardWorkhorse.glance` set from the block. `WindowPageTests`: the glance on the page.
  The `status` text test: "Running hot" first, and the glance line if question 5 keeps it.
- No case is added to `everySampleMenu()` or `moreSampleMenus()`, so the stored copies do not move.

**Picture run** (GitHub's runners):

- One new `SampleMenu` case, for example `runningHot = "running-hot"`, whose report carries a `glance` record
  and a hot `heat` record. It stays out of `everySampleMenu()` and `moreSampleMenus()`. Whoever builds it checks what
  `SampleWindowTests.swift:84` and `:123`, which loop over `SampleMenu.allCases`, expect of a new case.
- `scripts/ci/drive-menu.sh` gains a check, beside `:412-414`, that the glance lines and "Running hot" appear in
  that sample's submenu. A `SampleWindow` sample follows after PR #252 lands.

**Only a person at a Mac can check** (a sitting; the agent runs and reads everything over ssh):

- The real `glance` and `heat` lines from the remote Mac, read over a non-interactive ssh session.
- How long `macmosh-host status` takes, against the 15-second limit.
- A pressure above 0, with the lid closed and the remote Mac under load. That heats the owner's Mac on purpose,
  so it needs his go-ahead (#91 comment 1). The sitting checks which numbering the Mac publishes (0 to 4, or 10
  to 50), and its text replaces the built fixtures.
- The owner's eyes on the submenu and the window line. Drawn views have no tests (main window design `:129`).

## The work

PR 1, "Part of #135":

1. `mm_number` and the `glance` record, script 0.15.0, `StatusReportTests.swift:454` updated, embed
   regenerated (M). *Before any decision.*
2. Recorded fixtures, host tests with stand-ins, and the shape test with its time budget (M). *Before any
   decision.*
3. `Glance` in the parser, with tests (S). *Before any decision.*
4. `glanceParts`, `glanceLine` and their tests (S). *Built with the draft wording; question 2 changes words
   only.*
5. `WorkhorseBlock.glanceParts` and `glance`, the submenu lines, `BoardWorkhorse.glance` (`Board.swift`,
   `BoardModel.swift:68`), `WorkhorsePage`, and their tests (M). *After question 1.*
6. The second `Text` in `WorkhorseHeader`, and the picture-run sample with its check (S). *After question 1.*
7. The glance in `status` text (S). *After question 5.*

PR 2, "Part of #91", after PR 1 is merged, rebased on main:

8. The `heat` record, its stand-in tests and shape test, script 0.16.0, `StatusReportTests.swift:454` updated,
   embed regenerated (M). *Before any decision.*
9. `Heat` in the parser, `isHot`, `hotFact`, the `MenuLog` line, `<id>:hot`, "Running hot" in the summary
   line, and tests (S). *Threshold and which Macs from question 3.*
10. `docs/lid-closed.md:176` and `:230` rewritten to say what MacMosh now shows, run through unslop and compared
    with the draft; a short design spec in `docs/superpowers/specs/` (S). The committed spec and docs say
    "remote Mac" and paraphrase the issues instead of quoting "workhorse"; the old word stays only inside code
    identifiers (rule 2). *After questions 3 and 4.*

Later, each only on a yes:

11. A triangle for heat, with a two-check hold that the menu, window and command line share, and a note that it
    lights the M (M). *Its own question and its own pull request.*
12. The lid-closed sitting under load, then fixtures from real text (M). *Question 4.*
13. Reading `pmset -g therm`, if a use for its values appears. It must match its text anywhere in a line,
    because a recorded level follows a date (S3), and give `-` for each "Error:" line.

## Questions for the owner

1. Where do the glance lines show? (a) Submenu (one line per part) and window, always (recommended, as #135
   asks); (b) window only; (c) only when a number looks wrong; (d) a small panel of its own in the window.
   Options (a), (b) and (d) put words on screen in the normal case, which rule 3 otherwise forbids; (c) is the
   only one that fully meets rule 3, but it shows nothing #135 asked to see in the normal case.
2. Which words? Processor: (a) "Load 2.3 on 10 cores" (recommended), (b) "Load 2.3", (c) left out. Heat:
   (a) "Running hot" (recommended), (b) "Hot", (c) "Thermal pressure: moderate". Memory: (a) "Memory 11 of
   16 GB" (recommended), (b) "11 GB of 16 GB used". Disk: (a) "210 GB free" (recommended), (b) "Disk 210 GB
   free".
3. When does "Running hot" show? Level: (a) Moderate (1) or more (recommended); (b) Heavy (2) or more. Which
   Macs: (a) any remote Mac, the same rule everywhere (recommended); (b) only a laptop, as #91 is about a closed
   lid.
4. May the heat pull request merge before a level above 0 has been seen? (a) Yes, and a lid-closed sitting under
   load with your go-ahead records real text and checks the numbering later (recommended); (b) no, hold it until
   that sitting. Until then, a Mac that uses the 10 to 50 numbering would never show "Running hot".
5. Should the glance appear in `macmosh status` text? Neither issue asks for it, and scripts and agents may read
   that text (#99). (a) Yes, under the summary line (recommended); (b) no, app only; (c) only with a flag.

## Sources

All read on 14 December 2026 on macOS 27.3. The SDK headers come from the installed SDK, which
`xcrun --show-sdk-version` reported as 27.2 (a run on this Mac on 14 December 2026). A manual
page is the copy that ships with macOS 27.3, read with `man <section> <name>`; it has no URL. An SDK header is
named by its path inside the SDK.

- **S1. pmset(1)**, SETTING: "pmset must be run as root in order to modify any settings." Apple's pmset
  source
  (https://raw.githubusercontent.com/apple-oss-distributions/PowerManagement/PowerManagement-1846.120.8.0.1/pmset/pmset.m)
  has its root checks on the set paths: "pmset: Must be run as root to modify settings" at lines 884, 902 and
  916, and "pmset: Must be run as root." at lines 5211 and 5595-5632. The `-g therm` entry at line 617 has no
  root check. Which macOS release that source matches is unverified. `strings /usr/bin/pmset` on macOS 27.3
  found "Must be run as root to modify settings", "Thermal Warning Level = %d" and "CPU Power notify" (a run on
  this Mac on 14 December 2026). Whether the shipped binary matches the source in every other
  way: unverified.
- **S2. pmset(1)**, GETTING: "-g therm shows thermal conditions that affect CPU speed. Not available on
  all platforms."
- **S3. pmset source**, same URL, lines 617, 2438-2443 and 4147-4237: `-g therm` calls
  "show_thermal_warning_level(); show_performance_warning_level(); show_thermal_cpu_power_level();". It prints
  "Note: No thermal warning level has been recorded" or "Thermal Warning Level = %d", "Note: No performance
  warning level has been recorded" or "Performance Warning Level = %d", and "Note: No CPU power status has been
  recorded" or "CPU Power notify" with lines `\t%s \t= %d`. A level and "CPU Power notify" come after
  `print_pretty_date(…, false)` (lines 4166, 4190 and 4219), which prints the date and a space with no newline
  (lines 2438-2443). The error forms are "Error:Failed to get thermal warning level …" (line 4161), "Error:
  Failed to get performance warning level …" (line 4185) and "Error: No CPU power status with error code
  0x%08x" (line 4215).
- **S4. SDK header `usr/include/libkern/OSThermalNotification.h`**, lines 38 and 47-60: for macOS and Mac
  Catalyst, "kOSThermalPressureLevelNominal = 0, kOSThermalPressureLevelModerate, kOSThermalPressureLevelHeavy,
  kOSThermalPressureLevelTrapping, kOSThermalPressureLevelSleeping"; otherwise Nominal 0, Light 10, Moderate
  20, Heavy 30, Trapping 40, Sleeping 50; "Notifications are triggered in both directions". No Apple text sets
  a "hot" threshold (#91 comment 1).
- **S5. Libc source**,
  https://raw.githubusercontent.com/apple-oss-distributions/Libc/Libc-1752.120.2/sys/OSThermalNotification.c,
  line 28: `#define OSThermalPressureLevelName "com.apple.system.thermalpressurelevel"`.
- **S6. notifyutil(1)**: "-g key Get state value for key." "a notification key and its associated state
  variable only exist when there are one or more current registrations for that key", with the example
  `notifyutil -s foo.bar 123 -g foo.bar`, which "will print foo.bar 0". Only `-w` and `-#` register and wait.
- **S7. sysctl(8)**, DESCRIPTION: it "retrieves kernel state and allows processes with appropriate privilege to
  set kernel state"; "The changeable column indicates whether a process with appropriate privilege can change
  the value." That reading needs no privilege is inferred from this wording.
- **S8. sysctl(8)**: "Note that the hw.ncpu attribute is deprecated, and one of the more specific MIBs,
  hw.logicalcpu, hw.logicalcpu_max, hw.physicalcpu, or hw.physicalcpu_max, should be used instead."
  `hw.memsize` is listed in its table of variables.
- **S9. uptime(1)**: it shows "the load average of the system over the last 1, 5, and 15 minutes", with the
  example, under EXAMPLES, "11:23AM up 3:01, 8 users, load averages: 21.09, 15.43, 12.79".
- **S10. vm_stat(1)**: "If interval is not specified, then vm_stat displays all accumulated statistics along
  with the page size." It lists "Pages active", "Pages wired down" and "Pages occupied by compressor". It also
  says "meminfo(1) is the modern, preferred tool"; meminfo is not used because which macOS first shipped it is
  unverified.
- **S11. df(1)**: "-g Use 1073741824 byte (1 Gibibyte) blocks"; "-I Suppress inode counts"; of `-i`, "This
  option is now the default … Use -I to suppress this output"; "-k Use 1024 byte (1 Kibibyte) blocks … This
  overrides the -P option"; "-n Print out the previously obtained statistics … if it is possible that one or
  more file systems are in a state such that they will not be able to provide statistics without a long delay
  … possibly stale statistics"; "-P Explicitly use 512 byte blocks … The -g and -k options override this
  option". Under EXAMPLES, of its example machine: "The filesystems on this machine are virtual volumes on a
  single partition. Therefore, the size and space available is the same for all filesystems". The header
  "Filesystem 1K-blocks Used Available Capacity Mounted on" is from the example `df -l -I -n -t nodevfs`, which
  uses `-I`. The header of plain `df -k` is unverified.
- **S12. SDK header `System/Library/Frameworks/IOKit.framework/Headers/pwr_mgt/IOPM.h`**, lines 706-753:
  "These keys reflect restrictions placed on the CPU by the system"; `CPU_Speed_Limit` is "Represented as a
  percentage (0-100) of maximum CPU speed." Thermal warning values at lines 763-780: Normal 0, Danger 5,
  Critical 10, Warning 100, Trap 110, Unknown 255.
- **S13. SDK header `System/Library/Frameworks/IOKit.framework/Headers/pwr_mgt/IOPMLib.h`**, lines 1166-1181:
  `IOPMGetThermalWarningLevel` "Returns kIOReturnNotFound if thermal warning level has not been published".
  Nothing says whether a published level is ever withdrawn: unverified.
- **S14. powermetrics(1)**, SMC: "The smc sampler displays … fan speed and information from various
  temperature sensors." Apple's example runs "$ sudo powermetrics --show-process-qos --samplers tasks"
  (https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/PrioritizeWorkAtTheTaskLevel.html).
  No Apple text says outright that it needs root.
- **S15. ProcessInfo.ThermalState**, one page per case under
  https://developer.apple.com/tutorials/data/documentation/foundation/processinfo/thermalstate-swift.enum/
  (`nominal.json`, `fair.json`, `serious.json`, `critical.json`): nominal "The thermal state is within normal
  limits."; fair "The thermal state is slightly elevated."; serious "The thermal state is high." and "The
  system takes moderate steps to reduce thermal state, which reduces performance."; critical "The thermal
  state is significantly impacting the performance of the system and the device needs to cool down." It is an
  API, not a command; how its states map to the 0 to 4 pressure levels is unverified.
- **S16. memory_pressure(1)**: titled "Tool to apply real or simulate memory pressure on the system". Left out
  for that reason.
- **Runs on a real Mac** (project records, not vendor sources): #91 comment 1 (2026-11-22, `notifyutil -g` read
  0 as a normal user, lid open); #91 comment 2 and `docs/build-log.md:217` (2026-11-23, load averages 11.90,
  28.98 and 110.61 for 1, 5 and 15 minutes; the level read 0 at that moment (14:48); the level at the peak was
  not read).
