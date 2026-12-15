# A glance at the remote Mac, and when it runs hot (#135, #91): design

Written on 14 December 2026. Answered on 15 December 2026: 1 (d) a panel of its own in the window; 2 pictures and numbers with a short label, not sentences; 3 no "Running hot" words, the numbers change colour instead; 4 (a); 5 (b) not in `macmosh status`. This version is amended to those answers; three questions on colour remain (see the end).

Written against `main` at 03ee659. Three approaches were compared (see Approaches). This draft recommends C
and takes parts from the others. It was planned as two pull requests, one "Part of #135" and one "Part of #91";
it was built as six stacked draft pull requests (#388, #396, #399, #403, #411, #412), and the rework plan below
works on those.

## What changed on 15 December 2026

The owner answered the five questions of the 14 December draft. In his words, then what each answer changes here.

1. **Where the glance shows: "d"**, a small panel of its own in the window. The glance lines leave the submenu
   and the window's second text line goes. A Ready remote Mac's page gets one panel under its summary line (see
   The panel). Nothing of the glance stays in the menu (see The menu).
2. **Which words: "instead of words can we use pictures and numbers and just a label? just like the stats
   app?"** He means the look of menu-bar system-monitor apps: a small picture per part, its number, and a
   one-word label. The sentences "Load 2.3 on 10 cores", "Memory 11 of 16 GB", "210 GB free" and "Under 1 GB
   free" go. Each part becomes an SF Symbol, a number and one word: Load, Memory, Free, Heat. The panel is built
   from standard SwiftUI views (`Image(systemName:)`, `Text`, a stack) on the window's existing panel look; it
   copies no app's look.
3. **When "Running hot" shows: "never - the numbers can change colors".** The words "Running hot" are never
   shown, in the window, the menu or `macmosh status`. Heat is shown by the heat picture changing shape and
   colour as the pressure level rises (see Colours). `hotFact`, the `<id>:hot` menu line and "Running hot" first
   in the summary all go. The two sub-choices of the old question 3 were not answered in words; this amendment
   takes Moderate (1) as the first coloured level, Heavy (2) as the second, and any remote Mac, laptop or not.
   Question 3 below puts the colour steps back to him.
4. **Merging before a level above 0 is seen: "a".** The heat pull request may merge before a level above 0 has
   been seen. The lid-closed sitting under load, with his go-ahead, checks the numbering later.
5. **The glance in `macmosh status`: "no".** `macmosh status` text stays as it is on `main`: no glance line and
   no heat word. `--json` was already out of scope.

His standing rule (30 November and 1 December 2026) binds the panel: fewer words, standard UI, no help sentences,
nothing that states the normal case, marks and standard controls instead of words. The panel's four one-word
labels and its numbers are what answer 2 asked for; it adds no other word, no help tag and no sentence.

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
little: "The menu's summary line says so when the state is above normal, and stays quiet otherwise." Answer 3
of 15 December replaces the words with colour, and answer 1 puts it in the window, not the menu.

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

In the normal case the menu bar, the M, the Mac's line in the menu, its submenu, the window's pill, the summary
line and `macmosh status` stay exactly as they are. The page of a Ready remote Mac gains one small panel under
its summary line: four pictures, each with a number and a one-word label. When macOS reports thermal pressure on
that Mac, the heat picture fills higher and turns amber, then red. No sentence anywhere says the Mac is hot.

The page header at the window's default size (880 points wide, `MacMoshApp.swift:212`; the page is about 640
points inside its padding), with the panel. `[name]` stands for the SF Symbol of that name.

```
Attic  ● Ready                                                 Checked 14:02   [Check now]
Sign-ins working · Awake on power · Lid-closed mode on · On power, 82%
╭──────────────────────────────────────────────────────────────────────────────────────────╮
│  [cpu] 2.3          [memorychip] 11/16 GB    [internaldrive] 210 GB    [thermometer.low]   │  (new)
│  Load               Memory                   Free                      Heat                │  (new)
╰──────────────────────────────────────────────────────────────────────────────────────────╯
                                                         (the result slot, two lines, as now)
Desks                                                          [New desk…] [Clone Repository…]
────────────────────────────────────────────────────────────────────────────────────────────
```

The pictures are in the faintest grey (ink-3), the numbers in ink and the labels in the faintest grey, on the
panel's surface-2 fill with its hairline ring, as the desk details panel draws them.

The same Mac under heavy pressure. Only the heat picture changes: its shape and its colour. The summary line, the
numbers and the labels stay as they are.

```
Attic  ● Ready                                                 Checked 14:07   [Check now]
Sign-ins working · Awake on power · Lid-closed mode on · On power, 82%
╭──────────────────────────────────────────────────────────────────────────────────────────╮
│  [cpu] 9.8          [memorychip] 14/16 GB    [internaldrive] 210 GB    [thermometer.high]  │
│  Load               Memory                   Free                      Heat                │
╰──────────────────────────────────────────────────────────────────────────────────────────╯
                                                              [thermometer.high] drawn in red
```

At Moderate the heat picture is `thermometer.medium` in amber. Battery is not repeated: the summary already says
"On power, 82%" (`StatusFormat.swift:133-136`).

## Goals, non-goals and anti-goals

**Goals**

- Processor load, memory and free disk for a Ready remote Mac, in a panel of its own on its page in the window,
  from the report the app already fetches (#135, answer 1).
- Each part as an SF Symbol, a number and a one-word label (answer 2).
- Heat shown by the heat picture's shape and colour when macOS reports pressure above Nominal, and nothing
  otherwise; never in words (#91, answer 3).
- Only tools macOS ships, no root, no process left running, no extra connection.
- An older app keeps working with the new script, and a newer app with an older script.
- Every existing summary string, menu id, stored menu copy and line of `macmosh status` text stays as it is.

**Non-goals (left for later, each needs its own yes)**

- A triangle on the Mac's line or the M for heat. It lights the M (see Constraints) and needs a two-check hold.
  It is not asked now; it can be raised after the lid-closed sitting.
- The glance or heat in the menu (see The menu), or in `macmosh status` text (answer 5).
- Degrees and fan speed: no root-free source is known.
- Swap, history, graphs, saving values between checks, notifications (#33), a "disk almost full" alert, keys
  in `macmosh status --json`, Linux (#225).
- Reading `pmset -g therm`. Nothing would use its values, whether they clear is unverified, and it would cost
  one more command in every check. A later pull request can add it when it has a use.

**Anti-goals (never)**

- A daemon or anything else running on the remote Mac between checks.
- `powermetrics`, `sudo`, or any tool a person must install.
- A percentage labelled "Processor" that is really a load average.
- The words "Running hot", or any sentence about heat, anywhere (answer 3).
- Words in the panel beyond its four one-word labels; no help tag, no caption, no legend.
- Colour as the only sign of a state (S17, S18): every colour step also changes the picture's shape.

## Constraints

**Project rules (context.md).** Rule 1: Apple frameworks and tools macOS ships only. Rule 2: "remote Mac" in
anything a user reads. Rule 3: no words for the normal case, a message only when something is wrong. The panel
puts numbers and four labels on screen in the normal case; the owner chose that in answers 1 and 2. Rule 5:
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
  (`MenuModel.swift:221-231`). Under answer 1 the glance does not go in the submenu at all.
- Issue #124 split the summary into one menu line per fact because "the single line was cut in the middle on a
  small screen" (`MenuModel.swift:218-219`). Nothing of the glance is in the menu now, so this no longer applies
  to it.
- Words the menu shares with the window "do not change in this pass"
  (`docs/superpowers/specs/2026-11-25-look-design.md:285`). No existing word changes here.
- The stored menu copies: "Never re-recorded: a change here is a change to the menu."
  (`Tests/MacMoshKitTests/Fixtures/menu/every-sample-menu.txt:7-8`). The menu does not change, so the copies do
  not move.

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
  (`Sources/MacMoshKit/Look/MenuBarIcon.swift:47`). Any triangle on a Mac's line also lights the M. That is one
  reason heat gets no mark in the menu (see The menu).
- The submenu numbers summary lines by position: `"\(id):summary:\(i + 1)"` (`MenuModel.swift:223`). No line is
  added to the submenu now, so no id moves.
- The window's page is built from `BoardWorkhorse`, not from `WorkhorseBlock`: `summary = w.summary`
  (`WindowPage.swift:141`). `BoardWorkhorse` has an explicit init (`Board.swift:65-70`) and is built in
  `BoardModel.swift:68` (`summary: block.summary, …`).
- The page's header is `WorkhorseHeader` (`Sources/MacMoshApp/Window/WorkhorseHeader.swift`): the headline,
  the hint (`:42-46`), the summary (`:47-51`), then the result slot, always two lines high so a result never
  moves the list (`:52-54`). `WorkhorsePageView` (`Sources/MacMoshApp/Window/WorkhorsePageView.swift:17`) puts
  the header first, then the buttons under the hint and the desks.
- The window already has a panel look: `LookPanel`, "surface-2 with corners of `LookSize.panelRadius` and a
  one-point hairline ring, no shadow" (`Sources/MacMoshApp/Window/DeskDetailView.swift:220-235`), used by the
  desk details and the greyed list (`WorkhorsePageView.swift:263-265`), with `LookSize.panelPadding` 12
  (`LookSize.swift:44`).
- Text colours come only from tested pairs (`LookColor.text`, `LookColors.swift:22-26`; `Look.pairs`,
  `LookPairs.swift:52-86`). "a fact's value" is primary on surface-2 (`:77-79`) and "a fact's label" is
  tertiary on surface-2 (`:82-83`). Marks on a panel are `Look.tileMarks`: green, amber, red, ink-3 and ink on
  surface and surface-2 (`LookPairs.swift:121-123`), each held to 3:1 in light, dark and both Increase Contrast
  tables (`Tests/MacMoshKitTests/LookTests.swift:230-238`). The amber and red tokens have their own Increase
  Contrast values (`LookTokens.swift:124`, `:127`).
- The window is at least 700 points wide (`MainWindow.swift:83`) with a 200-point sidebar
  (`LookSize.swift:26`) and 20 points of page padding (`LookSize.swift:42`), so the page's content is about 460
  points wide at the smallest size.
- The test harness puts stand-ins first on `PATH` (`Tests/MacMoshHostTests/Support/HostHarness.swift:43-44`)
  and points `HOME` at a temporary folder (`:39`). The script appends Homebrew's folders to the end of `PATH`
  (`host/macmosh-host:14`), so a stand-in for any tool called by bare name wins. A tool called by full path
  cannot be replaced (`StatusReportTests.swift:204-211`).
- The script's version is pinned twice: `MACMOSH_HOST_VERSION`, and
  `#expect(version.stdout == "0.14.3\n")` (`Tests/MacMoshHostTests/StatusReportTests.swift:454`).
- PR #252 touches `Sources/MacMoshKit/Menu/MenuModel.swift` (a one-line doc comment) and
  `Sources/MacMoshKit/Board/SampleWindow.swift` (its list of changed files). After the rework this design no
  longer touches `MenuModel.swift`, and it leaves `SampleWindow.swift` alone until #252 lands. PR #252 can hide
  the menu; the glance is in the window, so it stays visible either way.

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
- Apple's guidance: "Convey information with more than color alone." and "Offer visual indicators, like distinct
  shapes or icons, in addition to color" (S17); "Avoid relying solely on color … you can use text labels or glyph
  shapes to identify objects or states." and "Avoid using the same color to mean different things." (S18); with
  Differentiate without Color on, "UI should not convey information using color alone and instead should use
  shapes or glyphs" (S23). Hence the heat picture changes shape at every colour step, and VoiceOver reads each
  level by name (S17, S22).
- The symbols `cpu`, `memorychip` and `internaldrive` came with macOS 11.0, and `thermometer.low`,
  `thermometer.medium`, `thermometer.high` and `thermometer.medium.slash` with macOS 13.0, and none carries a
  use restriction (S24, a run on this Mac). The app needs macOS 15, so all are there.

## Approaches

Three ways were weighed on 14 December. All three use the same documented commands and keep protocol 1. The
comparison is kept as written; the answers of 15 December keep C's script, parser and judgements and replace
its words with the panel.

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

- Heat is judged on the pressure level only, and `pmset -g therm` is not read.
- Disk is read with `df -k -I "$HOME"`, so the columns match the manual page's example (S11).
- Processor is the 1-minute load with `hw.logicalcpu`, not the deprecated `hw.ncpu`.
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

### The pull requests, one script update for users

Rule 8 means one pull request per issue; the work was built as a stack of draft pull requests, each "Part of"
its issue. The glance (#135) raises the script to 0.15.0 (#388). Heat (#91) raises it to 0.16.0 (#411); both
touch `cmd_status` and `HostStatus.parse`. New record types took a minor raise before (0.7.0 for `windowinfo` and
`view`, `docs/build-log.md:216`). If both merge before the next app release, users get them as one script
update, as `2026-11-23-main-window-design.md:608` asks. Answer 4: the heat pull requests may merge before a level
above 0 has been seen.

### Host script (`host/macmosh-host`)

Unchanged by the answers. One helper and two records, next to `mm_battery_record` (`:2278`), printed in
`cmd_status` after the `power` record and before `end` (`:2536`). Every tool is called by its bare name, so
tests can replace it.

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
- **`glance`** (#388), in the `key=value` shape the `power` record uses (`:2521-2523`):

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

- **`heat`** (#411):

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

Unchanged by the answers.

- New optional `glance: Glance?` and `heat: Heat?`, each set by a new `case` before `default:` (`:245`).
- A value is accepted only if the whole of it matches the same pattern as `mm_number`,
  `^[0-9]+(\.[0-9]+)?$`. That keeps out "nan", "inf", "1e999", hex and signs, whatever Swift's own number
  parsing would take. A whole-number field must also fit in `Int`; one that does not is nil. Every field is
  optional, and a missing or `-` value is nil.
- `Heat` holds `pressure: Int?`, the raw number, whatever its range. The judgement is in Swift (below).
- The doc comment at `:26-39`, which lists the lenient rules, gains the two records.

### Judgements, in Swift only

The words go; the numbers, the checks behind them and the heat levels stay. Everything here is in MacMoshKit and
covered by fast tests; the view decides nothing.

- **`GlanceCell`** (new, `Sources/MacMoshKit/Format/GlanceCell.swift`): one part of the panel. It holds
  `part` (load, memory, disk or heat), `symbol` (the SF Symbol's name), `number: String?` (nil for heat),
  `label` (one word), `mark: LookToken` (the picture's colour: `.ink3`, `.amber` or `.red`) and `spoken` (what
  VoiceOver reads as the value).
- **`StatusFormat.glanceCells(_:) -> [GlanceCell]`** builds the cells in the order load, memory, disk, heat. A
  part with a missing number, or numbers that cannot be right, is left out and the others stay. No readable part
  gives an empty list.
  - Load: the 1-minute load with one decimal place, "2.3" (as #396's `String(format: "%.1f")`). Left out at
    10,000 or more, so a forged report cannot make a cell hundreds of characters wide (our choice; #396 left
    the ceiling open).
  - Memory: "11/16 GB", used and total each rounded to the nearest whole GB. Used is (active + wired +
    compressed) × page size, summed with `addingReportingOverflow` and `multipliedReportingOverflow`, and the
    part is left out on overflow, when `memsize` or `pagesize` is 0, or when used is more than `memsize`, as in
    #396. That formula is our choice; whether it matches Activity Monitor is unverified.
  - Disk: free space rounded down, "210 GB", or "<1 GB" under 1 GB. Left out when `disksize` is 0 or free is
    more than size.
  - Memory and disk both count 1 GB as 1,073,741,824 bytes, the unit df(1) calls "1 Gibibyte" for `-g` (S11),
    and both are written "GB". How Finder or About This Mac count a GB was not read: unverified.
  - Heat: see below. A report with no `heat` record, or a `pressure` of nil, has no heat cell.
- **`StatusFormat.heatLevel(_:)`** (replaces `isHot` and `hotFact`) maps the raw pressure to a picture and a
  colour. 0 to 4 are the macOS levels (S4); anything above 4 is not guessed at.

  | Pressure | Picture | Colour | VoiceOver value |
  |---|---|---|---|
  | 0, Nominal | `thermometer.low` | ink-3 | "nominal" |
  | 1, Moderate | `thermometer.medium` | amber | "moderate" |
  | 2, Heavy | `thermometer.high` | red | "heavy" |
  | 3, Trapping | `thermometer.high` | red | "trapping" |
  | 4, Sleeping | `thermometer.high` | red | "sleeping" |
  | above 4 | `thermometer.medium.slash` | ink-3 | "unknown" |

  The VoiceOver words are the SDK header's own names for the levels (S4), lower-cased. The same rule holds on
  every remote Mac, laptop or not.
- A pressure above 4 is not coloured, but it is not lost: the app writes one `MenuLog` line,
  `heat pressure outside 0-4: N` (fixed words and a number, as `MenuLog.swift:8-10` requires), at most once per
  check, the raw report shows it, and the panel shows the slashed picture. That lets the lid-closed sitting tell
  the 0 to 4 numbering from the 10 to 50 one (S4). #412 left the log line out until #252, which rewrites
  `MenuLog.swift`, lands.
- `summaryFacts`, `summaryLine` and every pinned summary string (`StatusFormatTests.swift:173-217`,
  `WindowPageTests.swift:132`) stay exactly as on `main`.

### The panel

**Where it sits.** In `WorkhorseHeader` (`Sources/MacMoshApp/Window/WorkhorseHeader.swift`), directly under the
summary `Text` (`:47-51`) and above the result slot (`:52-54`), in the place #403 gave the glance line. The view
is a new file beside it, `Sources/MacMoshApp/Window/GlancePanel.swift`, drawn as
`GlancePanel(cells: page.glance)` only when `page.glance` is not empty. The result slot stays last in the header,
next to the buttons whose results it shows, and keeps its two lines.

**What it is made of.** Standard SwiftUI views only: an `HStack` of cells in a `ViewThatFits`, each cell an
`Image(systemName:)` (S19) and two `Text`s, on the existing `.lookPanel()` (surface-2, hairline ring,
`LookSize.panelPadding`), full page width.

| Part | Picture | Number | Label |
|---|---|---|---|
| Processor load | `cpu` | "2.3" | Load |
| Memory | `memorychip` | "11/16 GB" | Memory |
| Free disk | `internaldrive` | "210 GB", or "<1 GB" | Free |
| Heat | `thermometer.low`, `.medium`, `.high`, or `thermometer.medium.slash` (table above) | none | Heat |

- Each cell: the picture and the number on one line, the label under them. The number is body size
  (`LookSize.bodyFont`), semibold, with `monospacedDigit()` so a changing value does not shift the cells (S20).
  The label is `LookSize.tagFont`.
- Cells are spaced evenly across the panel. When the page is too narrow for one row (a larger text size or the
  smallest window), `ViewThatFits` puts the cells in two rows of two. One row of four needs about 400 points,
  and the page has about 460 at the window's smallest size (see Constraints); that estimate is unverified until
  the panel is drawn.
- The panel's height does not change when heat comes or goes: only a picture and its colour change.

**Colours.**

- Numbers: ink, the existing pair "a fact's value", primary on surface-2 (`LookPairs.swift:77-79`). They keep
  that colour in this amendment (question 2).
- Labels: the faintest grey, the existing pair "a fact's label", tertiary on surface-2 (`LookPairs.swift:82-83`).
- Pictures: ink-3 for load, memory and disk, always. The heat picture by the table above: ink-3 at Nominal and
  for an unknown level, amber at Moderate, red at Heavy, Trapping and Sleeping. Amber and red are the look's own
  tokens, the same ones the state pill and the result marks use; on surface-2 they are already in
  `Look.tileMarks` and held to 3:1 in all four appearances (`LookTests.swift:230-238`). No new pair or mark is
  needed.
- Never colour alone: each colour step is also a different picture (low, medium, high: the thermometer fills
  higher), and VoiceOver reads the level by name. Apple asks for both (S17, S18, S23). The heat picture uses the
  look's amber and red only for heat, and the panel uses no colour for anything else (S18, "Avoid using the same
  color to mean different things").
- Light, dark and Increase Contrast: the look's tokens carry a value for each (`LookTokens.swift:123-127`), as
  Apple asks (S18).

**When there is no glance.**

- The remote Mac is not Ready (any other state, still checking, waiting for the desk server): no panel. The
  page shows what it shows today.
- The script is older than 0.15.0 and sends no `glance` record: no panel, and nothing says why. The script is
  replaced at the next check (`2026-12-06-remote-script-update-design.md:70`), and the panel appears then.
- The script is 0.15.x, with `glance` but no `heat`: three cells, no heat cell.
- A part cannot be read: that cell is left out and the others close up. No part can be read: no panel.

**VoiceOver.** The panel is one group, `.accessibilityElement(children: .contain)` (S21), with the identifier
`WindowMarks.glance` (`MainWindow.swift:224`) so the picture run can find it. Each cell is one element,
`.accessibilityElement(children: .ignore)`, with `.accessibilityLabel` set to its label and
`.accessibilityValue` set to `spoken` (S22); its picture is hidden from VoiceOver. VoiceOver reads, in order:

- "Load, 2.3 on 10 cores" ("on 1 core" for one; "Load, 2.3" when the core count is missing or 0)
- "Memory, 11 of 16 GB used"
- "Free, 210 GB" ("Free, under 1 GB")
- "Heat, nominal" (or "moderate", "heavy", "trapping", "sleeping", "unknown")

These spoken values are not on screen; they are the words Apple asks for in place of the pictures (S17).

### The menu

Recommendation: nothing of the glance or of heat in the menu. The menu bar, the M, the Mac's line and its submenu
stay exactly as on `main`. Why:

- Answer 1 chose (d), the panel, over (a), which was the submenu and the window. (d) names only the window.
- The submenu can only carry words: a submenu line of numbers with no picture is the sentence answer 2 turned
  down, and colour on a menu line means the `.attention` mark, which lights the M
  (`MenuBarIcon.swift:47`), a non-goal that needs its own yes.
- It keeps the stored menu copies and every menu id as they are, and leaves `MenuModel.swift`, which #252 also
  touches, alone.

If the owner later wants heat in the menu, the triangle with a two-check hold (Non-goals) is the path.

### Shared block, board and page

- `WorkhorseBlock` (`Sources/MacMoshKit/Board/WorkhorseBlock.swift`) gains `glance: [GlanceCell]`, set for a
  Ready Mac only, next to `summaryFacts` (`:87`), from `StatusFormat.glanceCells`. Its `summary` (`:36`) is
  unchanged. It has no `hotFact`.
- `BoardWorkhorse` (`Board.swift:65-70`) gains `glance: [GlanceCell]`, an init parameter with a default of `[]`.
  It is set in `BoardModel.swift:68` from `block.glance`. `WorkhorsePage.init` (`WindowPage.swift:135-141`)
  copies it beside `summary = w.summary`.
- `MenuModel`, `macLine` (`MenuMark.swift:64-75`) and `MenuBarIcon` do not change.

### `macmosh status`

Answer 5: no glance and no heat. `StatusFormat.text` (`:168-172`) and `summaryLine` stay as on `main`, so the
text of a Ready remote Mac is the same whether or not its report has a `glance` or a hot `heat` record. A test
pins that. `--json` is unchanged.

### When something fails

| What happens | Result |
|---|---|
| A tool is missing, fails or prints something else | That field is `-`, and only that cell drops |
| A new function reads an unset variable under `set -u` | The script would stop before `end`, and the whole Mac would show "Needs setting up" (`StateResolver.swift:50`). Prevented by `${1-}` and set locals; a host test with every new tool exiting 127 proves `end` still prints |
| Tool output carries tabs, newlines or words | `mm_number` turns it into `-` |
| `sysctl` fails for one key | Two separate calls, so only that field is `-`. With no core count, VoiceOver reads "Load, 2.3" |
| `uptime` prints its load with commas, or without | One trailing comma is stripped before `mm_number`; both shapes are tested |
| The file system name in `df` has a space | The disk fields are `-`, and the Free cell drops |
| A locale that writes a comma for the decimal point | Designed away: every read and pattern test runs under `LC_ALL=C`. A host test sets a comma-decimal locale and checks that the load still parses |
| A hostile but numeric report (huge numbers) | The Swift parser takes only plain digits, the memory sum checks for overflow, and a load of 10,000 or more is left out; the cell drops and the app does not crash |
| A read is slow or hangs (`df` on a stalled disk, a stuck `notifyutil`) | The whole check fails for that address after 15 seconds (`StatusChecker.swift:37`, `:143`), the checker tries the next address (`:69-81`), and the Mac shows as unreachable or unreadable, with no panel. Each read is one shot with no sampling. #388 measures the cost on the CI runner, and the shape test fails past a budget. If `df` is the slow one, `df -n` is the fallback (S11; how stale its figures are is unverified) |
| `notifyutil` reads 0 for a name nobody serves (S6) | 0 is Nominal, a grey `thermometer.low`, so it can never raise a false alarm. The cost is a possible false quiet |
| The Mac publishes the 10 to 50 numbering, not 0 to 4 | Unverified. Every reading above 0 would be above 4: the heat picture is the grey slashed thermometer, never amber or red. The raw value stays in the report, one `MenuLog` line records it once #252 lands, and the lid-closed sitting checks the numbering |
| `notifyutil` does not work over a non-interactive ssh session | Unverified (#91 comment 1, "Still to see"). Then pressure is `-` or 0 for good: no heat cell, or a grey one that cannot be told from "cool". The first sitting checks it |
| The pressure changes at every check | Only the heat picture and its colour change; the panel keeps its size, and nothing makes a sound or a notification |
| A tool missing on macOS 15 or 26 | Unverified for `notifyutil`. That field is `-` |

### Older and newer versions on the two Macs

- **Older app, newer script.** The new records are new types, and the protocol stays 1. The older parser
  skips them (`HostStatus.swift:245-246`), and the existing `unknownRecordsAreIgnored` test pins that.
- **Newer app, older script.** `glance` and `heat` are nil, so there is no panel and everything else is today's.
  The script is replaced automatically after the next check (`2026-12-06-remote-script-update-design.md:70`).
- **Newer script than the app.** It is left alone (`:75`), and the older app skips the records.

## How it is tested

**Where the stand-in text comes from.** Unchanged: the builder records `uptime`, `vm_stat`, `df -k -I ~`,
`sysctl -n hw.logicalcpu`, `sysctl -n hw.memsize` and `notifyutil -g com.apple.system.thermalpressurelevel`
once, names the macOS version in each fixture, replaces anything that could name a person or a machine with a
placeholder (rule 4), and says whether each was recorded or built from a manual page. Until a hot level is seen,
a pressure above 0 is built, and says so.

**MacMoshHostTests** (slow, real bash, stand-ins on `PATH`): unchanged, and already built in #388 and #411.

**MacMoshKitTests** (fast):

- `HostStatusTests`: unchanged from #396 and #412 (each record; malformed values; `unknownRecordsAreIgnored`;
  the new lines change no old field).
- `theBuiltInScriptIsTheFileInTheRepo` (`HostStatusTests.swift:103-108`) proves the embed was regenerated.
- `StatusFormatTests`: `glanceCells` with every part, each part missing, none, `cpus` 0 and 1, `pagesize` 0,
  `memsize` 0, used more than `memsize`, a sum that overflows, free more than size, free under 1 GB and a load of
  10,000; for each cell its symbol, number, label, mark and spoken value. `heatLevel` as a table, row by row
  (nil, 0 to 4, 5, 10, 20, 255). `summaryLine` and `text` unchanged for a Ready report with a glance and a
  pressure of 2. All existing strings stay.
- `MenuTreeTests`: a Ready Mac's submenu is the same with a glance and a hot `heat` record as without.
- `ButtonRulesTests` and `BoardModelTests`: `glance` set from the block for a Ready Mac, empty otherwise.
  `WindowPageTests`: the cells on the page.
- No case is added to `everySampleMenu()` or `moreSampleMenus()`, so the stored copies do not move.

**Picture run** (GitHub's runners): no menu sample is needed now. After PR #252 lands, a `SampleWindow` sample
with a `glance` record and a pressure of 2, and a check that finds `WindowMarks.glance` and its four cells'
labels and values through the accessibility tree.

**Only a person at a Mac can check** (a sitting; the agent runs and reads everything over ssh):

- The real `glance` and `heat` lines from the remote Mac, read over a non-interactive ssh session.
- How long `macmosh-host status` takes, against the 15-second limit.
- A pressure above 0, with the lid closed and the remote Mac under load. That heats the owner's Mac on purpose,
  so it needs his go-ahead (#91 comment 1). Answer 4 lets the heat pull requests merge before this. The sitting
  checks which numbering the Mac publishes (0 to 4, or 10 to 50), and its text replaces the built fixtures.
- The owner's eyes on the panel, in light and dark and at the smallest window, and VoiceOver reading it. Drawn
  views have no tests (main window design `:129`).

## Rework plan

The six draft pull requests stay open and are reworked with new commits on their branches; each later branch
then merges in the one under it. No history is rewritten and nothing is force-pushed.

**#388 `feat/135-1-glance`, the glance record.** Unchanged. Nothing in the answers touches the script.

**#396 `feat/135-3-glance-words`, parser and words.**

- Stays: `HostStatus.Glance`, the `glance` record's parser, `isPlainNumber`, `whole`, `decimal`, all parser
  tests; the memory overflow checks, `nearestGB`, `kibPerGB` and the 1 GB unit.
- Changes: `glanceParts` and `glanceLine` give way to `GlanceCell` (new file) and `StatusFormat.glanceCells` for
  load, memory and disk, with the numbers, symbols, labels, marks and spoken values above, and the load ceiling.
  `StatusFormatTests` pin cells instead of sentences. The description's "Words a user reads" lists the labels,
  the number formats and the spoken values.
- Removed: the on-screen words "Load 2.3 on 10 cores", "Memory 10 of 16 GB", "739 GB free", "Under 1 GB free"
  and the " · " join.

**#399 `feat/135-5-glance-in-menu-and-page`, the menu and the page model.**

- Stays: the plumbing from block to board to page (`WorkhorseBlock`, `Board.swift`, `BoardModel.swift:68`,
  `WindowPage.swift`), Ready-only, and its tests in `ButtonRulesTests`, `BoardModelTests` and
  `WindowPageTests`.
- Changes: the field is `glance: [GlanceCell]` at every level, not `glanceParts: [String]` and a joined
  `String`. `HostStatus.Glance.sample` stays. The title becomes "A Ready remote Mac's page model carries its
  glance".
- Removed: the change to `MenuModel.headlineSubmenu` and its doc comment (back to `main`), and the three
  `MenuTreeTests` glance tests, replaced by one test that the submenu is the same with a glance as without.

**#403 `feat/135-6-glance-in-window-and-status`, the window and `macmosh status`.**

- Stays: the place in `WorkhorseHeader`, under the summary and above the result slot.
- Changes: the second `Text` becomes `GlancePanel(cells: page.glance)`, in the new
  `Sources/MacMoshApp/Window/GlancePanel.swift`, with `WindowMarks.glance` added in `MainWindow.swift`. The
  header's doc comment says "the glance panel" where it said "the glance". The title becomes "The glance
  panel on a remote Mac's page".
- Removed: the glance line in `StatusFormat.text` and its doc comment (back to `main`), and the three status
  text tests, replaced by one test that a Ready Mac's text is unchanged by a glance.

**#411 `feat/91-8-heat-record`, the heat record.** Unchanged, apart from merging in the reworked #403.

**#412 `feat/91-9-running-hot`, heat in the app.**

- Stays: `HostStatus.Heat` and its parser, its tests (`theHeatRecordChangesNoOtherField` included), and the
  0 to 4 range (`hotPressures`, renamed to fit `heatLevel`).
- Changes: `isHot` and `hotFact` give way to `heatLevel` and the heat cell in `glanceCells`; the table test
  pins symbol, mark and spoken value per pressure. The title becomes "Heat on the glance panel: the thermometer
  fills and turns amber or red".
- Removed: every "Running hot": `hotFact`, the change to `summaryLine` and its doc comments, `WorkhorseBlock`'s
  `hotFact` and its `summary` change, the `<id>:hot` line in `MenuModel`, the `:hot` branch in
  `ButtonRulesTests`, and the Running hot tests in `StatusFormatTests`, `MenuTreeTests`, `ButtonRulesTests` and
  `BoardModelTests`. Added: one test that `macmosh status` text is unchanged at a pressure of 2.

## The work

In build order. Sizes as before. Each pull request's description is rewritten to match.

1. #388 as it is (no change).
2. #396: `GlanceCell`, `glanceCells` for load, memory and disk, the load ceiling, tests (S). *After question 2
   only if load gets a colour.*
3. #399: `[GlanceCell]` through block, board and page; the menu back to `main`; tests (S).
4. #403: `GlancePanel`, `WindowMarks.glance`, the header; `macmosh status` back to `main`; tests (S).
5. #411 as it is; merge in #403.
6. #412: `heatLevel`, the heat cell; every "Running hot" removed; tests (S). *Colours after question 3; the heat
   cell's shape after question 1.*
7. `docs/lid-closed.md:176` and `:230` rewritten to say what MacMosh now shows, run through unslop and compared
   with the draft; this design committed in `docs/superpowers/specs/` (S). The committed spec and docs say
   "remote Mac" and paraphrase the issues instead of quoting "workhorse"; the old word stays only inside code
   identifiers (rule 2).
8. After PR #252 lands: the `SampleWindow` sample with a glance and a pressure of 2, and the picture-run check
   of `WindowMarks.glance` (S).

Later, each only on a yes:

9. The lid-closed sitting under load, then fixtures from real text (M). *Needs the owner's go-ahead; answer 4
   lets the work above merge first.*
10. The `MenuLog` line for a pressure outside 0 to 4, once #252 lands (S).
11. A triangle for heat in the menu, with a two-check hold, and a note that it lights the M (M). *Its own
    question and its own pull request.*
12. Reading `pmset -g therm`, if a use for its values appears. It must match its text anywhere in a line,
    because a recorded level follows a date (S3), and give `-` for each "Error:" line.

## Questions left for the owner

1. **What does the heat cell show?** (a) The picture only: a thermometer that fills higher and turns amber, then
   red, with the label "Heat" and no number (recommended: the level number 0 to 4 means nothing to a person, and
   no degrees can be read without root). (b) The picture and the level number, 0 to 4. (c) No heat cell: when
   hot, the three numbers turn amber or red instead. (c) colours numbers that are not themselves the problem,
   and needs two new text pairs with their contrast tests.
2. **Do load, memory and free disk get a colour?** (a) No: one colour always; only heat changes colour
   (recommended: no Apple source gives a threshold for any of them, so any limit would be a guess). (b) Load turns
   amber when the 1-minute load is at or above the core count. (c) (b), and Free turns amber under 10 per cent of
   the disk. (b) and (c) are our thresholds, and each needs a second shape, not colour alone.
3. **Which colour steps for heat?** (a) Amber at Moderate (1), red at Heavy (2) and above, in the look's own
   amber and red (recommended: two steps follow the header's levels and both colours are already
   contrast-tested on the panel). (b) Red only, from Moderate. (c) Red only, from Heavy; Moderate stays grey.

## Sources

S1 to S16 were read on 14 December 2026 on macOS 27.3; S17 to S24 on 15 December 2026. The SDK headers come from
the installed SDK, which `xcrun --show-sdk-version` reported as 27.2 (a run on this Mac on 14 December 2026). A
manual page is the copy that ships with macOS 27.3, read with `man <section> <name>`; it has no URL. An SDK header
is named by its path inside the SDK. The Apple web pages in S17 to S23 were read through their data form under
`https://developer.apple.com/tutorials/data/…`; the URL given is the page's own.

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
- **S17. Human Interface Guidelines, Accessibility**
  (https://developer.apple.com/design/human-interface-guidelines/accessibility): "Convey information with more
  than color alone."; "Offer visual indicators, like distinct shapes or icons, in addition to color to help
  people perceive differences in function and changes in state."; "For example, people who are color blind may
  have particular difficulty with pairings such as red-green and blue-orange."; "Describe your app's interface
  and content for VoiceOver."; "To ensure a smooth experience, label interface elements appropriately."; "If your
  app supports Dark Mode, make sure to check the minimum contrast in both light and dark appearances." Its table
  gives a minimum contrast of 4.5:1 for text up to 17 points and 3:1 for bold text.
- **S18. Human Interface Guidelines, Color**
  (https://developer.apple.com/design/human-interface-guidelines/color): "Avoid relying solely on color to
  differentiate between objects, indicate interactivity, or communicate essential information."; "When you use
  color to convey information, be sure to provide the same information in alternative ways so people with color
  blindness or other visual disabilities can understand it. For example, you can use text labels or glyph shapes
  to identify objects or states."; "Avoid using the same color to mean different things."; "Use color
  consistently throughout your interface, especially when you use it to help communicate information like status
  or interactivity."; "Make sure all your app’s colors work well in light, dark, and increased contrast
  contexts." The page's first 100,000 characters were read; the rest was not.
- **S19. SwiftUI `Image.init(systemName:)`**
  (https://developer.apple.com/documentation/swiftui/image/init(systemname:)), macOS 11.0: "Creates a system
  symbol image."; "Use the SF Symbols app to look up the names of system symbol images." The SF Symbols app was
  not opened; the names were checked as in S24.
- **S20. SwiftUI `monospacedDigit()`**
  (https://developer.apple.com/documentation/swiftui/view/monospaceddigit()), macOS 12.0: "Modifies the fonts of
  all child views to use fixed-width digits, if possible, while leaving other characters proportionally
  spaced."; "Using fixed-width digits allows you to easily align numbers of the same size in a table-like
  arrangement."
- **S21. SwiftUI `accessibilityElement(children:)`**
  (https://developer.apple.com/documentation/swiftui/view/accessibilityelement(children:)), macOS 10.15:
  `ignore`, "Any child accessibility elements become hidden."; `combine`, "Any child accessibility element's
  properties are merged into the new accessibility element."; `contain`, "Any child accessibility elements become
  children of the new accessibility element."
- **S22. SwiftUI accessibility modifiers** (https://developer.apple.com/documentation/swiftui/view-accessibility):
  `accessibilityLabel(_:)`, "Adds a label to the view that describes its contents."; `accessibilityValue(_:)`,
  "Adds a textual description of the value that the view contains." Their availability pages were not read; the
  app already uses `accessibilityLabel` (`WorkhorseHeader.swift:72`).
- **S23. SwiftUI `EnvironmentValues.accessibilityDifferentiateWithoutColor`**
  (https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilitydifferentiatewithoutcolor),
  macOS 10.15: "Whether the system preference for Differentiate without Color is enabled." and "If this is
  true, UI should not convey information using color alone and instead should use shapes or glyphs to convey
  information." The panel changes shape at every step whether or not the setting is on, so it does not read it.
- **S24. The system's symbol list** (a run on this Mac on 15 December 2026, not Apple documentation):
  `/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist`, converted with
  `plutil -convert json`, gives the year each name came: `cpu`, `memorychip` and `internaldrive` 2020, which
  the same file maps to macOS 11.0; `thermometer.low`, `thermometer.medium`, `thermometer.high` and
  `thermometer.medium.slash` 2022, macOS 13.0. `symbol_restrictions.strings` in the same folder has no entry for
  any of them. Whether the SF Symbols app lists them the same way: unverified.
- **Runs on a real Mac** (project records, not vendor sources): #91 comment 1 (2026-11-22, `notifyutil -g` read
  0 as a normal user, lid open); #91 comment 2 and `docs/build-log.md:217` (2026-11-23, load averages 11.90,
  28.98 and 110.61 for 1, 5 and 15 minutes; the level read 0 at that moment (14:48); the level at the peak was
  not read).
