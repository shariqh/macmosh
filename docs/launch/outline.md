# Launch outline: a blog post and a video about building MacMosh

This is an outline, not a draft. It turns `docs/build-log.md` into the order of a blog post and of a video. Nothing here is published, and nothing is published without asking the owner first (plan, Task 36).

How to read the citations:

- A log row is cited by its day and its time. The log writes the day only on each day's first row, so "11-19 13:57" is the outline's own form: the day heading plus the row's time. It is the row at 13:57 under 19 November. "The row under 11-19 13:57" is a continuation row with no time of its own. Where two rows share a time, the citation says "both rows" or names the one meant.
- The log's opening section, "How we got here", is cited by the date its bullet gives, such as "17 Nov, 11:36".
- The log ends with its row at 11-30 03:14. Anything later is cited by merged pull request numbers and release tags from `git log` on main, because the log does not cover that period.
- Words the outline uses without explaining them:
  - **Desk:** one named terminal session on the remote Mac that keeps running when you disconnect (`README.md`, line 19).
  - **Sitting:** a test session on the owner's real Macs, run from a written runbook and a helper script (11-19 11:39; 11-20 10:59).
  - **CI:** the checks that run on GitHub, on macOS 15 and macOS 26 (11-19 09:58).
  - **Picture run:** a CI job that takes pictures of the real app, called "the pictures job" and "picture jobs" in the log (11-25 ≈11:28; 11-28 14:51).
  - **Keep race:** the bug where a desk's kept command started before its own entry was saved (11-19 13:10, 13:57).
- Two names for the two Macs: the **remote Mac** runs the work, and the **daily Mac** is the one the owner sits at. The agents ran on the remote Mac (11-18 17:45 and the log's setup section). People are "the owner" and "the agent" (or "the coordinator", the session that ran the other agents).

## Choices for the owner

Only the owner can settle these. Where the outline has to assume an answer, it says so.

1. **Who the post is for:** developers who run long jobs or agents on a spare Mac, or anyone with a spare Mac. The agent proposed the first as a default and it was never confirmed (11-26 10:52). *This outline assumes developers who run long jobs or agents.*
2. **Whether the post says openly that an AI agent built the app:** say it openly, mention it in passing, or leave it out. Proposed as "say openly that an agent built it with him" and never confirmed (11-26 10:52). *This outline assumes it is said openly, because most of the log's story is how the agents worked.*
3. **Whether the launch material stays in this public repository:** keep this outline here, move it out once read, or keep only the shot list here. The post drafts themselves are in Notion, not here (11-26 10:38, 11-28 12:09, the Notion row).
4. **Whether to fill in the build log for December from records:** fill it in from merged pull requests and issue comments, write only a short summary row, or leave the log ending on 30 November. *This outline assumes it is not filled in, and cites pull request numbers for December.*
5. **Whether the video shows the name pun the owner joked about** (18 Nov, 08:45): show it, or say only that one name was taken and one was set aside. The project's design bars puns on the Mac's name (`docs/superpowers/specs/2026-11-18-macmosh-v1-design.md`, lines 90 and 581). *This outline assumes it is not shown.*
6. **Which open issues, if any, the post names as what comes next:** for example #99 (a form of the `macmosh` command that an agent can drive without questions, and an MCP server; the command itself is already on main), #136 (desks on the daily Mac), #225 (Linux machines) or #241 (a regular app with a Dock icon). None of these is on main as described, so each would be said plainly as not built. *This outline assumes none is named.*
7. **Whether to use the animation** drawn from the icon's own cells (11-26 10:36, 10:44, 11-29 17:12) as the video's opening or closing shot.
8. **Facts to look up before they go into any public text.** This outline adds no outside facts; where a shot repeats one, it is what the cited log row or pull request recorded. If the post or the video explains any of these, look them up in the vendor's current documentation first:
   - Apple's trademark rules for names that use "Mac" (the log read them on 18 Nov; 18 Nov, 08:45);
   - why mosh keeps a session through a sleep or a network change, and what tmux does when a terminal closes;
   - anything about iTerm2's or Terminal's scripting, Gatekeeper or notarization that a sentence explains rather than shows.

## Blog post outline

**Title:** "Introducing remote Mac management with MacMosh" (11-28 15:08). The owner typed "Macmosh"; the log records the title set with the app's usual capital M.

### 1. Two days of commands

- A spare Mac was made into an always-on remote Mac by hand over two days, driven from the daily Mac.
- The gotchas the log lists: a VPN client that fought Tailscale's routes, sign-ins that vanished over ssh, and a restart that left the Mac off the network until someone logged in.
- The owner's question: "Is there a way to package all this as a desktop app to help manage? We had to do A LOT and now I have a lot of steps I have to remember."
- Then what he wanted from it: "Honestly even just a way to use 'buttons' to manage everything so we never have to use these commands, and also we can distribute to others (probably as open source)."

Draws on: 15–17 Nov; 17 Nov, 11:36; 17 Nov, 11:40.

### 2. The first decisions and the name

- A prior-art check found tools that did parts of the job, not the whole of it.
- Decisions: one person with one or two spare Macs, a native Mac app with a menu-bar icon, a prototype first.
- The name: the first short name was taken, a pun was set aside, and MacMosh was chosen (see choices 5 and 8).
- mosh became the default connection: "Yeah, mosh should be the default so we can provide the most reliability."

Draws on: 17 Nov; 17 Nov, decisions; 18 Nov, 08:45; 18 Nov, 08:56.

### 3. A design checked before any code

- One evening: an empty folder, a new agent, a private repository and three research agents.
- The project's rule from the first hour: every outside fact in the design is checked against current vendor documentation and cited.
- A read-only probe, tried inside tmux and again over plain ssh, became the app's light for whether sign-ins work.
- A fresh reader caught that the first draft would have shown "locked" for an ssh key that simply was not loaded, and offered an unlock for a disk that was not locked.
- The owner approved the design the next morning, and the repository went public.

Draws on: 11-18 17:45, 17:55, 17:58 (the `git init` row), 18:02 (the keychain row), ≈18:09, 18:11; 11-19 08:48, 08:50.

### 4. A plan of 36 tasks, and "you should own it"

- A plan of 36 tasks, one pull request each, read by a fresh reviewer who found 25 things.
- The best catch: a plain tmux command would quietly have started the wrong kind of desk server, the biggest gotcha of the hand-built setup.
- 37 issues filed, each with what it delivers and what it waits on.
- The owner's answer to a hand-off: "why do i need to start a new session? you should own it". From then on one session coordinated a worker per task.

Draws on: 11-19 09:05 to 09:23, 09:24 to 09:33, 09:42 to 09:45, 09:52.

### 5. One pull request at a time

- From Task 1 to restart recovery in three hours on 19 November: 2 tests at 09:54, 467 at 12:55.
- CI caught what the remote Mac did not: a desk's command started before its own entry was saved. One screen capture from a failing run found the cause, where a redesign would have hidden it.
- The app and its command had the same name on a case-insensitive disk, and only a look inside the folder showed it.
- "what swiftbar? i don't want third party dependency can we not make a native menu bar item instead": the prototype's dependency was removed within the hour.

Draws on: 11-19 09:54, 12:55, 13:10, 13:57 and the row under it, 14:20, 13:28, 13:30, 13:42.

### 6. Sittings on the real Macs

- Sitting 1 passed four tests in twelve minutes, and the owner wrote "this is pretty cumbersome". The agent could have run nearly every step itself over ssh and asked him for three things.
- The first run: the app opened and then nothing could be seen, because the app wrote no log. It got one, and CI got a test that starts it.
- Paired from the menu, a first desk over mosh, the daily Mac's lid closed for 61 seconds, and the tab picked up by itself.
- Sitting 2: the remote Mac stayed awake for 43 minutes with its lid closed, and came back to Ready 4 minutes 21 seconds after a restart. The restart also ended every session the owner had, which led to "Every new desk comes back".

Draws on: 11-20 10:59, 11:06, 11:08 and the row under it, 13:06, 14:30, 14:43, 18:47, 19:22, 19:24, 19:28; 11-22 10:48, 17:48, 18:01, 18:17.

### 7. Daily use writes the backlog

- Within half an hour of being told he could, the owner had four desks for his other projects.
- Requests from use: renaming a desk, a new window opening as its own tab, and a menu that had grown to 35 lines, which became submenus.
- "3 did not work": one AppleScript word means something else inside iTerm2, in lines nobody had run. A CI job now runs those scripts against real terminals on GitHub's Macs.
- CI photographs the real menu, because the agents may not start the app on the owner's Macs.

Draws on: 11-22 19:02, 19:33; 11-23 ≈09:40, ≈13:12, 16:38, 18:11, 20:53, ≈21:00, 23:11.

### 8. How the agents worked, and where they were wrong

- The work ran as workflows: several agents side by side, and every serious review finding sent to a second agent told to refute it.
- The log keeps its corrections: the dark icon the plan had wrong, "the built app holds no home path", the scrolling explanation, and a time limit that never limited anything.
- The owner's corrections: wait loops left running for up to two days, and a release design that was "the opposite of what he wanted".
- The cost of running many agents on the remote Mac: a load average of 110, and a weekly limit that cut two builds off mid-run.
- Privacy: scans before the repository went public, and the owner's personal email address found in commit lists.

Draws on: 11-22 19:18, 20:05; 11-26 04:14, 15:48 and the row under it, 15:52 and the row under it; 11-28 14:24 (the first of the two rows at that time); 11-21 19:39; 11-28 08:12; 11-23 14:48, 18:12; 11-28 15:35 to 16:10; 11-19 08:36, 08:50.

### 9. The look, the icon and the words

- Sixteen mockup boards, and two answers that settled the look and the icon.
- The dark M was drawn by the system for the first time on a CI runner, and its colours were then sampled from the chosen picture.
- The word change: the owner asked to drop the old term in the README, answered "Everywhere, the app too", and approved a list of every sentence a person reads that changes.
- One build choice changed the window's frame: the owner chose "The newer macOS frame".

Draws on: 11-25 14:47, 15:26, 15:27, 16:10 (both rows); 11-26 07:27, 07:30, 08:35; 11-27 07:58, 08:57, 09:00 (the wording workflow row); 11-28 11:00:59, 14:51, 14:24 (the second of the two rows at that time), 15:08:30.

### 10. Releases that make themselves

- The release script's first rehearsal took 35 seconds and sent nothing to Apple's notary service.
- The owner's rule: "i really wanted releases to be auto and not need much (if any) manual intervention". The first design was withdrawn and a second one approved.
- The agent did the repository side of the one-time setup (protection, environment, tag rule, plain values), each write read back (11-28 11:05 to 11:08). The secrets waited for the owner's yes (11-29 17:19).
- Two pull requests built the scripts and the workflows; one bug only CI could find. At 11-30 03:12 (the read-back row) no release workflow had run yet.

Draws on: 11-26 21:10; 11-28 08:12, 08:16, 08:46, 11:04:04, 11:05 to 11:08; 11-29 22:53 and the rows under it; 11-30 03:06, 03:12 (both rows).

### 11. December: from the first release to 1.1.2

The build log does not cover this period: its last row is 11-30 03:14. This section comes from merged pull requests and tags on main.

- Two trial runs of the release pipeline failed before anything shipped, and each failure became a fix (#216, #220).
- 1.0.0 was held back because the owner wanted new colours first, then shipped with the new look and a landing page (#226, #228, #229, #221; tag v1.0.0).
- Added after it: Clone Repository (#222) and updates from inside the app (#234, #235, #236), released in 1.1.0 (#237); then the app learned to replace the remote Mac's older script by itself (#256), and 1.1.1 followed (#262).
- Fixes found in use: New desk from the window failing where the same command in a tab worked (#249), and copying with the mouse through mosh (#251).
- A disk image beside the zip, from design to the first release that carries it (#248, #258, #259, #266, #271, 1.1.2 in #277, the README in #281). CI kept its own house: a stuck test run (#275), test targets run apart (#280), and a newer shellcheck that turned CI red on every branch (#283).

Draws on: #216, #220, #221, #222, #226, #228, #229, #234, #235, #236, #237, #248, #249, #251, #256, #258, #259, #262, #266, #271, #275, #277, #280, #281, #283; tags v1.0.0 to v1.1.2.

### 12. Where it stands

- 1.1.2 is the first release with a disk image beside the zip (#271, #277). The repository's own files say a release holds four files, the zip and the disk image among them (`docs/releasing.md`, section on afterwards). The README's install starts with the disk image and also offers Homebrew (#281).
- Close with the download first and the repository second. Name what comes next only as choice 6 settles.

Draws on: #271, #277, #281; `docs/releasing.md`; tag v1.1.2.

## Video shot list

Every bullet of the log's "## Shot list (video)" is here, reordered, with names and Macs replaced as the project's rules ask. "Footage exists" means the log names a recording, a picture or a CI artifact for the shot. The December shots at the end are new and come from merged pull requests.

### Why it exists

- The two-day cheat sheet of commands on one side, one menu-bar icon on the other. *Needs new footage.*
- The name: a taken name, a pun set aside, and MacMosh (18 Nov, 08:45; see choices 5 and 8). *Needs new footage.*
- "what swiftbar?": an approved plan, an hour of work on a prototype, and one line from the owner that removed a dependency (11-19 13:28). *Needs new footage.*
- "The plan nearly rebuilt the bug": `tmux new-session` starting the wrong kind of server, caught by a reviewer before any code existed (11-19 09:24 to 09:33). *Needs new footage.*

### On the real Macs

- "this is pretty cumbersome": a 25-question helper for a test the agent could have run itself, and the first real desk opened on the remote Mac anyway, in twelve minutes (11-20 10:59, 11:06). *Needs new footage.*
- The lid-closed test on the remote Mac: planned for 15 minutes, it ran 43 because the owner walked away, and the Mac never slept (11-22 10:05, 10:48). *Needs new footage.*
- The restart that ended every session: the restart test passed, and what it really showed was which desks come back afterwards and which don't (11-22 17:48, 18:01). *Needs new footage.*
- "ugh sorry i got my agents confused": a flag built from a message meant for another agent, and kept anyway (11-22 18:34). *Needs new footage.*
- "Roll out now": a signed app packed in advance, copied to the daily Mac in two seconds, and "MacMosh 0.1.0 started" at 07:44:01 (11-27 07:43, both rows). *Needs new footage.*
- "Every agent pane is a full-screen view": a read-only census of nine Claude Code panes showed tmux holds no history to copy, so the in-tab scrolling prototype was not built (11-26 15:52). *Needs new footage.*

### Building with agents

- Two bugs that only showed somewhere else: the keep race (CI's shell was faster than the remote Mac's) and `MacMosh` versus `macmosh` (one name on a case-insensitive disk) (11-19 13:57, 14:20). *Needs new footage for both. The keep race's screen was printed as text in a failing CI run (11-19 13:57), and text in a CI log is not footage.*
- "The reviewers caught the coordinator": the brief said to clear leftover desks at startup, and five reviewers showed it would have deleted every desk the owner had just made (11-22 20:05). *Needs new footage.*
- tmux's exact-name target isn't exact: a desk named like a terminal device would have renamed somebody else's desk (11-22 22:08). *Needs new footage.*
- "desktop app in flight?": thirteen agents on one script change, a menu redesigned in 14 minutes, and a load average of 110 on the remote Mac, which was also doing the owner's real work (11-23 10:38, ≈13:12, 13:17, 14:48). *Needs new footage.*
- "The fact checker caught the coordinator": one line of Terminal's dictionary, read on the wrong Mac (11-23 15:11). *Needs new footage.*
- "3 did not work": one word, `contents`, that means one thing in AppleScript and another inside iTerm2, in a script nobody could run until it reached the daily Mac (11-23 20:53, ≈21:00). *Needs new footage.*
- The fix for the fix: a CI job that installs iTerm2 on GitHub's Macs and runs the script for real, and what it took to make macOS allow that (11-23 23:11). *Needs new footage.*
- "it creates a duplicate session": a window and a menu built side by side, and the window never learned the menu's rules (11-24 08:30, 10:18). *Needs new footage.*
- The agent makes a desk for itself: tmux inside tmux, and zsh reading `=macmosh` as the name of a command (11-24 08:33). *Needs new footage.*
- "i'm always losing tabs": a list of desks that just ended, and the reviewer who saw that "ended about 07:13" could be eight hours wrong (11-24 08:30, 11-25 00:46). *Footage exists: CI pictures of the Ended group (11-25 22:58).*
- The time limit that never limited anything: `perl -e 'alarm N; exec @ARGV' gh …` around every wait, and Go ignores the alarm signal, so one wait was still alive 90 minutes later and a six-second test was alive after twelve (11-28 14:24). *Needs new footage.*
- "You've hit your weekly limit · resets 1am": both builds cut off mid-run, one with all eleven tasks pushed and never reported, the other with a fix merged locally and unpushed, and no session run overnight or through the next day (11-28 15:35 to 16:10). *Needs new footage.*

### Eyes for the agents, and the look

- Eyes for the agents: a throwaway menu-bar app on GitHub's Macs, clicked by a tool and photographed, because nobody may start the app on the owner's Macs (11-23 ≈13:40). *Footage exists: a screenshot at each step.*
- The first time the agent saw its own menu: a photograph from a rented Mac (11-23 18:11). *Footage exists: CI's pictures of the real menu.*
- "Paste did nothing": an app with no menu bar of its own, and a CI job that pressed Command-V to find out before the owner did (11-24 19:22). *Needs new footage.*
- The guess that was wrong: "the app has no Edit menu". It had one, and its keys never fired (11-24 23:14). *Needs new footage.*
- "Closing the window saves it": written in three places, and wrong. The logs of five runs showed the save happening when the window was opened again (11-25 04:13). *Needs new footage.*
- "the rename didn't change the iterm2 tab name": the footer changed, the tab showed the desk's name and the running program, and iTerm2's own documentation said why (11-25 11:46 and the row under it). *Needs new footage.*
- "Look B: soft tiles": sixteen mockup boards on one canvas, and two answers on the board that settled the look and the M icon (11-25 14:47, 15:26, 15:27). *Footage exists: the mockup boards on the canvas.*
- "The dark M that never showed": it follows the Icon and widget style setting, not dark mode, and the plan had it wrong until the coordinator read Apple's page and the CI runner drew the dark M for the first time (11-26 04:14, 07:27). *Footage exists: the Icon pictures job's sheets, the Dark-style sheet among them (11-26 08:39).*
- "The check that could not fail": "the system recolours the mark" read NOT-SHOWN on a mark left black on the dark menu bar, and three reviewers found the same hole (11-26 15:28 and the row under it). *Footage exists: the runners' zooms of the menu-bar mark (11-26 15:29).*
- "The M that macOS recolours": a template image in the menu-bar label, tried on GitHub's Macs on a light bar, a dark bar and the open item, because Apple's pages do not say (11-26 15:28). *Footage exists: the same zooms (11-26 15:29).*
- The animation drawn from the icon's own table: 8 seconds of lights in the M's tiles, made by a small Swift program from the same cells and colours as the icon (11-26 10:44). *Footage exists: the 8-second cut, wide and vertical (11-29 17:12).*
- The word change: the owner asked to drop the old animal name for the remote Mac, then a count of where the word lived: 861 lines of MacMoshKit, 117 of the command and 39 of the app's views (11-27 07:58, 09:00 "Started a wording workflow"). *Needs new footage.*
- "The newer macOS frame": the same code built with the macOS 15 tools and with the macOS 26 tools drew two different window frames on macOS 26, all 84 window pictures differing by 2% to 13% of their pixels, and the one answer on the board that chose which frame a release would have (11-28 14:24, 14:58, 15:08:30). *Footage exists: the two side-by-side pictures (11-28 14:58).*

### Releases

- `strings` found nothing where a byte search found 209 and 313: the coordinator had twice told the owner the built app holds no home path, and it was wrong (the row under 11-26 15:48). *Needs new footage.*
- The release script's first rehearsal: 35 seconds, "Nothing was sent to Apple's notary service", and Gatekeeper saying "rejected, source=Unnotarized Developer ID", as it should (11-26 21:10). *Needs new footage.*
- "why are you recommending the differences?": a release design that added a start button, two approvals and a manual publish, against "i really wanted releases to be auto and not need much (if any) manual intervention", and the coordinator's own line, "the opposite of what he wanted" (11-28 08:12). *Needs new footage.*
- "for the secret references, am i creating new stuff?": the answer was "No", read from names only (11-29 17:19). *Needs new footage.*
- The bug only CI could find: on the macos-15 runner `plutil` writes its parse error on stdout, so the error text was taken for the notary's submission ID and the script carried on (the row under 11-29 22:53). *Needs new footage.*
- Three test gaps where a rule could be removed with every test green, and the one new test that changes a copy of the real workflow in each of those ways: 33 failures before the fix, none after (11-30 03:06). *Needs new footage.*
- A release pipeline fully built and merged, the scripts in PR #206 and the two workflows in PR #208, and the read-back that follows: "no run of either new workflow" (11-30 03:12, both rows). *Needs new footage.*

### December (not in the build log)

- Trial 1 of the release pipeline failed because a test filter for "Release" also picked two desk tests whose names hold the same letters (#216). *Needs new footage.*
- Trial 2 signed the app for real and failed at its identity check, where the tool's manual and the tool itself disagree about how one option is written (#220). *Needs new footage.*
- 1.0.0 set, then set back, because the owner wanted new colours before the first release, and shipped with the new look (#226, #228, #229). *Needs new footage; #229 names a picture run whose screenshots could serve.*
- New desk from the window failed while the same command typed in a tab worked: the app's environment had no locale setting (#249). *Needs new footage.*
- CI red on every branch, because GitHub's runners installed a newer shellcheck (#283). *Needs new footage.*
