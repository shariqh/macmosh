# Clone Repository (a new desk from a repository), phase 1

Status: approved by the owner on 2026-11-30 as sketched ("Build it as sketched"); built in pull request #222. **Revised 2026-12-01:** after seeing the built form the owner wrote "generally fine but way too wordy and treats users as dumb. follow more of what we see as \"standard\" in today's apps", was shown a second sketch and answered "Build it as in sketch 2". The form's look and words (sections 0 and 5) and the two lines in the desk's tab (section 6) are now that sketch's; the rules under the form, the address checks, the clone and what is never saved or logged, are as approved. Where the rest of this document still says "New desk from a repository", "Clone", "On" or "Clone into", read "Clone Repository", "Clone", "Mac" and "Folder". Issue #218 holds the request and its split into two phases. This is phase 1: a repository's address typed or pasted. Phase 2, connecting a GitHub account and choosing from its repositories, is not part of it (section 11). The coordinator's ten calls are marked **Coordinator's choice** where they are used; four places where the code or a manual made this document go a little further than a call are listed in section 12 with their reasons. Revised the same day after a builder read this design and its plan cold: the answers to the builder's questions are now in the sections they belong to, the small points the builder raised are settled in place and marked **Planner's choice**, each with its reason, and the references the builder found wrong are corrected.

## 0. For the owner

**What you get**

A second button on each remote Mac's page in the MacMosh window, `Clone Repository…`, beside `New desk…`. It opens one form with four rows (Repository, Mac, Folder, Name), a checkbox `Open in a tab`, and the buttons `Cancel` and `Clone`. MacMosh makes the desk on that Mac, and the desk's first window clones the repository, so you can watch it, answer git if it asks for something, and are left at a prompt inside the new folder. Nothing changes in the menu. The `macmosh` command gets the same thing: `macmosh desk new attic --clone git@example.com:alex/garden.git`.

**Using it, once it is built**

1. Copy the repository's address, the one you would give to `git clone` (for example `git@example.com:alex/garden.git`).
2. In the MacMosh window, open the page of a Ready remote Mac, say Attic, and click `Clone Repository…`. A form opens with Attic in the Mac pop-up.
3. Paste the address into Repository. Folder fills itself with Attic's projects folder and the repository's name (`~/Development/garden`), and Name with `garden`. Change either if you want. The grey text in an empty field is only an example.
4. To use another Mac, open the Mac pop-up and choose it. Folder follows that Mac's projects folder unless you changed it. A Mac that cannot be chosen is in the pop-up in grey with two or three words after its name, such as `needs update` or `locked`.
5. Leave `Open in a tab` ticked and press `Clone` (or Return). The button reads `Cloning…` for a few seconds; then the form closes, the page says `Created the desk garden on Attic. The clone is running in it.`, and a tab opens on the desk.
6. In the tab you see git's own output and then a prompt in the new folder. If git asks something (a host key, a password), answer it there.

**If something's off**

- A red line shows under a field only when something is wrong with it, in one short sentence. `That folder already exists.` under Folder: pick another folder, or close the form and use `New desk…` to make a desk in the folder that exists.
- `Git isn't installed on Attic.` under Mac: at that Mac, run `xcode-select --install` in Terminal, finish Apple's installer, and try again. Nothing was made. (The page behind the form says nothing: the form's own line is the message.)
- `Remove the password from the address.` under Repository: an address with a user name and password or a token in it is always refused; the remote Mac must sign in to the repository with its own saved sign-in (its ssh key, or a password saved in its keychain).
- The clone fails in the desk (no access, wrong address): git's own words stay on screen, followed by one MacMosh line saying where the window is and the command to try again. The window stays open in the parent folder.
- A Mac is in the pop-up in grey with `needs update`: open its page, click `Run the checklist…`, and follow it to update the script.
- The remote Mac restarted before a failed clone was fixed: the desk comes back in the parent folder with the line `MacMosh: the folder ~/Development/garden is missing, so this desk opened in ~/Development.`

**What you approved** (on 2026-11-30, by approving the sketch and the short design)

1. A second button on each Ready remote Mac's page, and no new line in the menu.
2. The form of section 5: Repository, Mac, Folder, Name, Open in a tab, Cancel and Clone (revised 2026-12-01).
3. The clone runs in the desk's first window, once, and never again after a restart; MacMosh does not learn whether it worked.
4. The address is used once and never saved or logged; an address with a password or token in it is refused.
5. The folder must not exist yet; git must be on the remote Mac; the remote Mac needs MacMosh script 0.14.0.
6. The same thing in the `macmosh` command, and phase 2 later.

## 1. Intent and why

The owner's words on 2026-11-30: "anotheer feature - new desks from repository and should give the option for which machine to launch on and where to close the repo to" (close means clone), then "also connect to a repository or a Git account, let's say GitHub for now, and then pull the repositories for them as a phase two to that ticket. lets start on the initial phase now."

Today `New desk…` needs a folder that already exists on one remote Mac, so getting a repository there is the person's own work in a terminal first. This feature turns "address in hand" into "desk open in the cloned folder" with one form, on whichever saved remote Mac the person picks.

## 2. Goals, non-goals and anti-goals

**Goals.** From an address to an open desk in one form; the person chooses the remote Mac and the folder; every failure a person can cause says what happened and what to do; the address can never be read as an option or a command on the remote Mac; the clone keeps going when the Mac the person sits at sleeps; the same in the `macmosh` command.

**Non-goals (phase 1).** Listing a person's repositories (phase 2); noticing that a folder already holds the same repository; choosing a branch; a shallow clone; submodules; the app learning whether the clone worked.

**Anti-goals.** MacMosh never holds, saves or logs a password or a token, and never saves or logs the address. MacMosh never types the clone into a shell (nothing lands in the shell's history, and nothing is typed again after a restart). No new line in the menu. No ssh call that waits for the clone.

## 3. What the code does today

- `New desk…` is `ButtonRules.newDesk(id)`, a tab action `["desk","new",id]` shared by the menu and the window (`Sources/MacMoshKit/Board/ButtonRules.swift:47-65`). The window swaps it for its own form: `BoardAction.init` maps it to `.window(.newDesk(workhorse:))` (`Sources/MacMoshKit/Board/Board.swift:245-257`), `WindowRun.form(for:)` gives `.newDesk` (`Sources/MacMoshKit/Board/WindowRun.swift:36`), and `MainWindow.open` builds the form and shows `NewDeskSheet` (`Sources/MacMoshApp/Window/MainWindow.swift:85-87, 150-154`).
- Every rule and word of that form lives in `NewDeskForm`, a value type with no view (`Sources/MacMoshKit/Board/NewDeskForm.swift:45`). It belongs to one remote Mac, the page's. Its folder rule, name rule and `name(fromFolder:)` are at `:214-232` and `:298-309`; the projects folder's default is `~/Development` (`:71`).
- Make desk runs `WindowActionRunner.newDesk`, which runs `DeskFlow.newDesk` with a `QuietInteraction` (`Sources/MacMoshKit/Board/WindowActionRunner.swift:147-167`): one key-only batch ssh call, stdin closed, a 15-second limit (`Sources/MacMoshKit/Host/HostCommands.swift:43`), `macmosh-host desk-new <name> <folder> --reopen|--no-reopen [--keep] [--permanent] [--window-name N] [--command C]` (`:58-76`). One New desk per remote Mac at a time (the `making` set). The log gets `window action: newDesk ok|failed`, fixed words only (`Sources/MacMoshKit/Menu/MenuLog.swift:26-28`).
- The script's `desk-new` refuses a folder that does not exist (exit 6), writes the desk's line to `~/.macmosh/desks.tsv` (name, reopen, keep, permanent, folder, command), makes the tmux session in the folder with `new-session -d … -t <group> -c <folder>`, and types a startup command with `send-keys` (`host/macmosh-host:481-594, 320-355`). A typed command is stored and typed again every time the desk comes back after a restart (`:363-395`, `:1372`).
- When a desk's folder has gone, `mm_create_session` writes `folder is gone, using the home folder` to the remote Mac's log and opens the desk in the home folder; nothing on screen says so (`host/macmosh-host:330-333`).
- The script's exit codes are 1 (could not), 2 (usage), 3 (nobody logged in), 4 (no such desk), 5 (server did not start), 6 (bad input), 7 (name taken); `HostCommands.error` maps 3 to 7 one by one (`Sources/MacMoshKit/Host/HostCommands.swift:139-175`). Nothing in the script or the app mentions git.
- Script features are gated by version with `HostInstaller.isAtLeast` and a "needs a newer script" sentence (`Sources/MacMoshKit/Host/DeskFlow.swift:380`, `Sources/MacMoshKit/Format/DeskFormat.swift:180-184`). The script is 0.13.0 (`host/macmosh-host:7`). The app updates it only through the checklist's fix.
- A tmux server started from an ssh login can't read the keychain, so desks run in the server the login agent starts, inside the person's login (the comment at `host/macmosh-host:441-444`, above `mm_require_server` at `:445-465`).

## 4. Approaches considered

| Approach | What it gives | What it costs |
|---|---|---|
| **A. The clone runs inside the desk** (chosen) | It runs in the person's login on the remote Mac, so the keychain, a credential helper and an ssh agent work as they do in Terminal there; git can ask (a host key, a password) and be answered; progress shows; it keeps going when the near Mac sleeps or the window closes; the ssh call that makes the desk still ends within seconds. | MacMosh does not learn whether the clone worked; the person reads it in the desk. |
| B. The clone in the batch ssh call, then the desk | One clear success or failure for the app. | The call has a 15-second limit and cannot ask anything (`BatchMode`, stdin closed); a clone of any size or one that needs an answer fails; the ssh login cannot read the keychain; a dropped Wi-Fi link kills it. Raising the limit to minutes would freeze a form on `Making…` with nothing to watch. |
| C. A quick check first (`git ls-remote` in the batch call), then A | Catches a wrong address before a desk exists. | The same keychain and no-questions limits make the check fail where the real clone would work (a key with a passphrase, a first host key); a wrong verdict blocks a good address. |

A was chosen because it is the only one that works for a private repository whose sign-in lives in the remote Mac's keychain or agent, and because a person can see and answer what git asks. What A gives up, the app knowing the outcome, is said plainly in the result line (section 6, step 7).

## 5. The form, field by field

**Where it starts.** On each Ready remote Mac's page (sign-ins on or off), a second button `Clone Repository…` sits right after `New desk…` in the page's desk buttons. It is a secondary button (one primary per page stays `New desk…`), and has no glyph. While a desk is being made on that Mac, both buttons are off (`New desk…` reads `Making…` as today). **Coordinator's choice 6.** No line is added to the menu.

**The sheet** is titled `Clone Repository`, 560 points wide like `New desk…`'s. **Revised 2026-12-01 (the owner's second sketch, "far fewer words").** The pattern of today's clone forms: a short label, grey example text inside the empty field, a pop-up to choose, a button named for the action, and a message only when something is wrong. There is no help line under any field and nothing states the normal case. The sheet is built from text fields, a pop-up `Picker`, text, a checkbox and buttons; the pop-up is allowed because the owner asked for "what we see as standard in today's apps" (main window design, section 7.2, amended 2026-12-01).

**The words on the form when nothing is wrong** (12 against 76 before): `Clone Repository` (title); labels `Repository`, `Mac`, `Folder`, `Name`; `Open in a tab`; buttons `Cancel` and `Clone`; example text `https://github.com/owner/repo.git` in Repository, `~/Development/repo` in Folder and `repo` in Name. `Clone` is the primary button and is off until the form can be sent. While it runs it reads `Cloning…` and every field, Cancel and closing the sheet are off.

**The form is a snapshot.** It is built once, when it opens, from each saved Mac's last check (`refresher.latest`), like `New desk…` today. A Mac that turns Ready while the form is open stays disabled in the pop-up until the form is opened again. Clone reads the chosen Mac's last check again, and `DeskFlow` checks the gate and the 0.14.0 floor again before any ssh (section 9), so a Mac that stopped being ready, or whose script is found older, is refused and nothing is sent.

| Field | What it holds and does | Message, only while it is wrong |
|---|---|---|
| **Repository** | The address. Empty at first, with the example in grey. Every character at or below U+0020 (a space, a tab, a new line or another control character) and U+007F, at either end of what is pasted, is dropped before anything is checked; everything else is checked as typed by the address rule (section 8). **Planner's choice:** the form trims the same set of characters that the address rule refuses, so the form, the command and the script agree without Unicode tables. | Nothing while it is empty. A refusal of section 8, short: `Remove the password from the address.` (a user name, password or token in `https://`, or a password in `ssh://`), `Not a repository address.` (the shape), `Remove the spaces from the address.` (a space, tab, new line or control character inside), `An address can't start with -.`, `The user and host can't start with -.` |
| **Mac** | A pop-up button listing every saved remote Mac in the saved list's order; the Mac whose page the form was opened from is chosen. A Mac can be chosen when it is Ready (sign-ins on or off) and its script is 0.14.0 or newer. **Coordinator's choice 6.** One that can't be chosen stays in the pop-up, disabled, with its reason after its name: `Den · needs update` (its script is older than this needs, or its report is out of date), `Spare · locked`, `Loft · checking` (no check has answered yet), `waiting for login`, `can't verify`, `can't reach`, `not paired`, `key unusable`, `needs setup`, `can't read status`, `desk server off`. Choosing another Mac works out Folder again (unless edited) and checks Name against that Mac's desks. **Coordinator's choice 5.** | Nothing is shown for a Mac not chosen. After Clone, if the script says git is missing: `Git isn't installed on Attic.` |
| **Folder** | The chosen Mac's saved projects folder (or `~/Development`, the New desk form's default, when none is saved), a slash, the repository's name. Follows the address and the chosen Mac until the person edits it; cleared, it follows again at the next change of the address or the Mac, never under the person's keys. **Coordinator's choice 5.** While no Mac is chosen it follows `~/Development` plus the name. Before it is checked or sent, spaces at either end are dropped (the same `trimmingCharacters(in: .whitespaces)` call `New desk…` uses, `NewDeskForm.swift:207`), and so are trailing slashes, unless the folder is only `/`. **Planner's choice:** the folder is written to `desks.tsv` and its last part is the retry line's folder, so `~/Development/garden/` and `~/Development/garden ` must both mean `~/Development/garden`. | `That folder already exists.` (after Clone, from the script's exit 8; it goes when the folder or the address changes). Typed: `Type a folder.` (empty, once the address is accepted), `Remove the tab or new line.`, `Start the path with / or ~.`, `Use a new folder, not ~ or /.` (exactly `~`, `~/` or `/`), `Remove . or .. from the path.` **Planner's choice** for the last one: with `..` in it, git would clone somewhere other than the folder `desks.tsv` records. |
| **Name** | The repository's name (section 8), through the existing desk-name rule. Follows the address until edited; cleared, it follows again. While no Mac is chosen it is checked against no desks. | `Attic already has a desk called garden.` (today's sentence), `Use letters, digits, - and _ only.`, `A name can't start with -.`, and `Type a name.` while the name is empty, the address is accepted and gives no name (**Planner's choice:** the one case where Clone would be off with no message saying why). |
| **Open in a tab** | A checkbox, ticked. | — |
| **Cancel / Clone** | Escape and Return. Clone is off while any field has a problem or no Mac is chosen; no line says why beside it. | — |

Every message is one short red sentence in sentence case with a full stop, under the field it is about. Nothing is shown for a field the person has not typed in yet: an empty form shows no message, and while the address is refused the Folder and Name follow it to empty and say nothing. The terminal prints the long sentences of section 5's command list and section 8, unchanged.

**What is sent.** The desk's name, the folder, `--reopen`, `--window-name <the desk's name>` and `--clone <address>`. The other choices of `New desk…` take their defaults: the first window is named after the desk, no command to start, the desk comes back after a restart and is removed when its last shell exits. Nothing is remembered for the next form; `lastDeskCommand` and the projects folder are not touched.

**After Clone.**

- It worked: the sheet closes; the chosen Mac's page and the menu's notice say `Created the desk garden on Attic. The clone is running in it.` **Coordinator's choice 7.** With `Open in a tab` ticked a tab opens on the desk. The new desk's row reads `Updating…` until the next check. The window shows the chosen Mac's page (section 13, point 3).
- It didn't: the sheet stays open. The folder that is there and no git show as one short red line under Folder and Mac (section 5), and the page and the notice say nothing for those two, so the same thing is not said twice. For every other reason the page and notice say `The desk garden wasn't made. <reason>`; every other reason shows in red under the buttons. The reasons, in the window's words (the page's result line and the notice keep these long sentences):
  - folder there (exit 8): `~/Development/garden is already there on Attic, so nothing was made. Choose another folder, or use New desk… to make a desk in that folder.`
  - no git (exit 9): `git isn't installed on Attic, so nothing was made. At Attic, run xcode-select --install in Terminal to install Apple's command line developer tools, then try again.`
  - bad input (exit 6): `Attic didn't accept the address, the name or the folder, so nothing was made.`
  - name taken (exit 7), nobody logged in (3), server (5), a timeout and every ssh failure: today's sentences, unchanged. A timeout uses `DeskFormat.windowUnsure` with the word `made` (`DeskFormat.swift:154-167`).
  - the parent folder could not be made (exit 1): the script's own line through `HostCommands.scriptMessage` (`HostCommands.swift:182-189`), so the page says `The desk garden wasn't made. Could not make the folder /Users/alex/Development.` **Planner's choice:** no new sentence for a rare failure whose own words already say what happened.
  - an older script found at Clone time (a check changed it): `Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Den has 0.13.0. Run the checklist… on its page to see how to update it.`
  - a script older than the app's last check said (it answers exit 2 with `macmosh-host: unknown option --clone`, as `desk-new` does today for any unknown option, `host/macmosh-host:501`): the same sentence with `an older one` for the version: `… and Den has an older one. Run the checklist… on its page to see how to update it.` **Planner's choice:** otherwise the person would read `Unknown option --clone.`, which no design wrote.

**The command line.** **Coordinator's choice 9.** `macmosh desk new <mac> [name] --clone <address> [--folder <path>]`. The name and the folder default as in the form (the saved projects folder or `~/Development`, plus the repository's name). It never asks a question. `--no-reopen`, `--permanent` and `--window-name` work as for any desk; `--command` and `--keep` are refused. Without `--window-name` the first window gets the desk's name. `--window-name -` names the first window after the program running in it, as for any desk: the first window's program (bash) while the clone runs, then the shell (**Planner's choice:** the line above says it works as for any desk). The address gets the form's trimming, and `--folder` the same trimming and rules as Folder. It ends after the desk is made and does not connect. Its words:

- success: `Created the desk garden on Attic. The clone is running in it.` then `Open it from the menu, or run: macmosh connect attic garden`
- `--clone` with `--command` or `--keep`: `--clone can't be used with --command or --keep: the clone runs in the desk's first window, and then it is a plain shell.` (a usage error)
- `--clone ""`, or an address that is empty once trimmed: `--clone needs an address.` (a usage error). **Planner's choice:** the form's `Paste the repository's address first.` speaks of a field the command does not have.
- a refused address: the sentence of section 8, the same as the form's
- no name can be made from the address: `MacMosh can't make a desk name from that address. Give one: macmosh desk new attic <name> --clone <address>`
- folder there: `~/Development/garden is already there on Attic, so nothing was made. Give another folder with --folder, or make a desk in that folder with: macmosh desk new attic garden --folder '~/Development/garden'`. The command's folder is quoted with `ShellQuote.posix`, which puts a `~` in quotes. **Planner's choice:** unquoted, the person's own shell would turn `~` into the near Mac's home folder, and a space in the folder would split it into two words.
- no git: the window's sentence above (it names no `macmosh` command)
- bad input: `Attic didn't accept that, so nothing was made. A desk name uses letters, digits, - and _ only; the folder must be a full path or start with ~; the address must be one MacMosh takes.`
- older script: `Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Den has 0.13.0. Update it with: macmosh prepare den --fix` (`an older one` for the version when the script answered `unknown option --clone`)
- the parent folder could not be made: `Could not make the folder /Users/alex/Development.`, as in the window

## 6. What the script does

**Coordinator's choice 1:** one new option, `desk-new <name> <folder> --clone <address>`, where `<folder>` is the folder to clone into. The usage text gains, under `desk-new`: `desk-new <name> <folder> --clone <address> [--no-reopen] [--permanent] [--window-name <name>]` and `clones the repository into <folder>, which must not exist yet, in the desk's first window`. The usage-error line gains ` [--clone <address>]` at its end: `usage: desk-new <name> <folder> [--no-reopen] [--permanent] [--keep] [--command <text>] [--window-name <name>] [--clone <address>]`. **Planner's choice:** that line lists every option `desk-new` takes.

**Checks, in this order** (the script never trusts its caller; nothing is made before the last one passes):

| # | Check | Exit | stderr line |
|---|---|---|---|
| 1 | `--clone` has a value | 2 | `macmosh-host: --clone needs a value` |
| 2 | not with `--command` or `--keep` | 2 | `macmosh-host: --clone can't be used with --command or --keep` |
| 3 | two positional arguments | 2 | today's usage line |
| 4 | desk name, window name, tab or new line in the folder | 6 | today's lines |
| 5 | the address rule (section 8) | 6 | `macmosh-host: a repository address <reason>`; the address itself is never printed |
| 6 | tilde expanded; the folder is a full path; trailing slashes dropped (not from a lone `/`); no `.` or `..` part | 6 | today's line; `macmosh-host: the folder can't have . or .. as one of its parts` |
| 7 | nothing at the folder's path (file, folder or link) | 8 | `macmosh-host: the folder <folder> is already there; a clone needs a new folder` |
| 8 | a real git is on this Mac (section 7) | 9 | `macmosh-host: git isn't installed` |
| 9 | the desk server is up | 3, 5 | today's lines |
| 10 | the lock | 1 | today's line |
| 11 | the name is free | 7 | today's line |

**Coordinator's choice 4:** exit 8 (the folder is already there) and exit 9 (git is not there) are new; a refused address is bad input (6), like today's.

Checks 10 and 11 run under the `desks.tsv` lock, as `cmd_desk_new` does today (`host/macmosh-host:556-571`), so of two Clones with one name at once, the second gets exit 7 and today's sentence. Check 7 runs before the lock (section 13, point 6).

`mm_valid_clone_address` prints the bare reason (section 8) and returns 1; each caller adds its own start: `desk-new` writes `macmosh-host: a repository address <reason>`, and `first-window` prints `MacMosh: that address can't be cloned: <reason>.` **Planner's choice:** one function, two wordings.

**Then, under the lock:**

1. Make the parent folder with `mkdir -p` if it is missing. Failure: exit 1, `macmosh-host: could not make the folder <parent>`, nothing written and no session. A parent made here stays if a later step fails; it is empty. A host test makes this fail on purpose by putting a plain file where a folder above the parent should be.
2. Write the desk's line with the clone folder as its folder and an empty command (`garden\t1\t0\t0\t/Users/alex/Development/garden\t`). The address is not in it.
3. Make the session as today, but in the parent folder, and name its first window.
4. Give the first window its own program: `respawn-pane -k -t <the first pane's id> -c <parent> -- <this script> first-window clone <folder> <address>`. tmux's `new-session` cannot take the program, because the script makes every session with `-t` (its group) and tmux's manual says "-n and shell-command are invalid if -t is used." `respawn-pane` takes the program as separate arguments and runs it directly, without a shell, so no quoting is involved and nothing is typed (section 12, point 2). If the program then cannot start (say the script file was moved between the call and the start), the pane ends, and the desk ends with it under the last-shell rule. The call cannot see this, and the program is the same file that is running the call, so it is accepted without a test and noted in a comment. **Planner's choice.**
5. On any failure in 3 or 4: end the session made here, drop the line, exit 1 `macmosh-host: could not create the desk` (today's).
6. Log `desk-new` `created garden with a clone`. Exit 0. The call does not wait for the clone.

**The first window's program**, `first-window clone <folder> <address>`, a subcommand left out of the usage text because only the script itself runs it:

1. Ignores Ctrl-C for itself (`trap ':' INT`), as `keep` does (`host/macmosh-host:1496`), so that Ctrl-C stops git but not the program, and the window stays. It must be a handler (`':'`), not `trap '' INT`: `man execve` says "Signals set to be ignored in the calling process are set to be ignored in the new process. Signals which are set to be caught in the calling process image are set to default action in the new process image." So with a handler, the login shell started in step 7 gets normal Ctrl-C.
2. Checks the address rule, that nothing is at `<folder>` and that git is there (section 7), again. If one fails it prints `MacMosh: that address can't be cloned: <reason>.`, `MacMosh: <folder> is already there, so nothing was cloned.` or `MacMosh: git isn't installed on this Mac, so nothing was cloned.`, logs nothing more, and goes to step 7 in the parent folder.
3. Prints nothing of its own before the clone (revised 2026-12-01: git's own output is enough).
4. Runs `GIT_ALLOW_PROTOCOL=https:ssh:file <git> clone -- <address> <folder>`, where `<git>` is the one section 7 found. **Coordinator's choice 3** (the allow-list). git's own output and questions go to the window.
5. git ended with 0: prints nothing (revised 2026-12-01), logs `first-window` `clone finished`, changes into the folder and replaces itself with the login shell (step 7).
6. Otherwise: prints one line (revised 2026-12-01; the line about the exit code is gone, git's own words say what failed), `MacMosh: this window is in ~/Development. To try again, run: git clone <address> garden` (each part quoted for the shell when it holds a character other than letters, digits and `@%+=:,./_-`), logs `first-window` `clone failed: exit 128`, stays in the parent folder.
7. Replaces itself with the person's login shell: the desk server's `default-shell` option (read with `show-options -gv default-shell`), else `$SHELL`, else `/bin/zsh`, started with bash's `exec -l`, which "places a dash at the beginning of the zeroth arg passed to command. This is what login(1) does."

**Planner's choice** for the retry line's quoting: `~` is not in the bare set, so a part that starts with `~` (say `~garden`) is quoted and the person's shell does not expand it. The set is the script's own and differs on purpose from `ShellQuote.posix` (`Sources/MacMoshKit/Run/ShellQuote.swift:5-23`), which also leaves `_` out.

**Planner's choice** for the login shell's surroundings: it inherits what the script exports, `MACMOSH_HOME`, `MACMOSH_SOCKET` and a `PATH` with Homebrew's folders at its end (`host/macmosh-host:11-15`), and this one pane skips a `default-command` set in the person's `~/.tmux.conf`. Both are harmless; the builder notes them in a comment.

The address is passed to tmux and to git as one argument each and is never written to a file or the log. It is visible to the remote Mac's own process list while the program runs, as any command line is; it holds no password (section 8).

**A desk whose folder is missing when it comes back.** **Coordinator's choice 2.** Today such a desk opens in the home folder, with a log line only. From 0.14.0, for every desk: it opens in the nearest folder above its own that exists, when that is inside the home folder, else in the home folder; the log line becomes `folder is gone, using the nearest folder that is there` (no path). A desk with no startup command (every desk made from a repository) also gets a first window program, `first-window missing <folder>`, that prints `MacMosh: the folder ~/Development/garden is missing, so this desk opened in ~/Development.`, logs `first-window` `folder missing` and replaces itself with the login shell. A desk with a startup command keeps today's behaviour apart from the folder: its command is typed into a shell as today, and no program is put in front of the shell, because keys typed while another program owns the window could be lost (not checked). This is the smallest change that opens the desk somewhere sensible and says why, and it is the same place a failed clone left the person.

The clone is never run again: the desk's line holds no command, so a restart, `attach` or `start` makes a plain desk in its folder (`host/macmosh-host:363-395, 1372`). The remote Mac restarting in the middle of a clone falls under approved point 3: MacMosh does not learn the outcome and does not try again (section 13, point 7).

## 7. Is git there?

**Coordinator's choice 8.** macOS has a `/usr/bin/git` even without Apple's developer tools: `man xcode-select` lists `/usr/bin/git` among the files that run "the matching BSD tool from with the active developer directory". The script never runs `/usr/bin/git` to find out, because what that placeholder does on a Mac without the tools (it is commonly said to open an installer dialog) is not in any manual read here. Instead `mm_find_git` looks at these places in order and takes the first that is executable and real:

1. `/usr/bin/git`, real only when `xcode-select -p` ("Prints the path to the currently selected developer directory.") exits 0 and prints a folder that exists;
2. `/opt/homebrew/bin/git`;
3. `/usr/local/bin/git`.

None real: exit 9 before anything is made. For the tests only, `MACMOSH_GIT_PLACES` replaces the list (folders separated by spaces, such as `<home>/fake-usr-bin`) and `MACMOSH_GIT_PLACEHOLDER` names the file that counts as Apple's placeholder (default `/usr/bin/git`; in a test, `<home>/fake-usr-bin/git`), as `MACMOSH_HOOK_DELAY` and `MACMOSH_KEEP_PAUSE` already exist for tests.

`xcode-select` is called by its bare name, as the script already calls `stat` at `host/macmosh-host:56`, not as `/usr/bin/xcode-select`. **Planner's choice:** the tests' stand-in `xcode-select` sits earlier on `PATH` and is found only that way; the script's `PATH` adds Homebrew's folders at its end (`:13-14`), so a real Mac still finds Apple's.

**Not checked:** what `xcode-select -p` prints and its exit code on a Mac with no developer tools (the manual does not say; the rule above treats any failure or a missing folder as "no tools"); whether Apple's tools always put git where the placeholder finds it; MacPorts' `/opt/local/bin/git` is not looked at.

## 8. The address rule

**Coordinator's choice 3.** The rule lives twice, in MacMoshKit (`RepositoryAddress`, for the form and the command, with sentences) and in the script (which never trusts its caller, with short lines that never repeat the address). The form and the command first drop every character at or below U+0020, and U+007F, at both ends of what was pasted; the script and `first-window` check the text exactly as they get it. Scheme letters must be lower case.

Characters outside ASCII are refused by neither rule. **Planner's choice:** both rules stay the same code-point test, which bash 3.2 can do under `LC_ALL=C`. One that cannot be seen (a no-break space, say) reaches git, which fails in the desk with its own words; it cannot make the address read as an option, because the leading-dash test looks at the first character and git gets `--` first. The sentence therefore says "control character", not "invisible character".

| Address | Result | Sentence (form and command) | Desk name |
|---|---|---|---|
| `https://example.com/alex/garden.git` | accepted | | `garden` |
| `https://example.com:8443/alex/garden` | accepted | | `garden` |
| `ssh://git@example.com/alex/garden.git` | accepted | | `garden` |
| `ssh://example.com:2222/srv/garden.git/` | accepted | | `garden` |
| `git@example.com:alex/garden.git` | accepted | | `garden` |
| `alex@den.local:projects/My.Garden.git` | accepted | | `My-Garden` |
| `file:///Users/alex/src/garden.git` | accepted (a repository on the remote Mac itself; the tests use it) | | `garden` |
| (empty) | refused | `Paste the repository's address first.` (the terminal only; the form shows no message for an empty field) | |
| `https://example.com/alex/my garden.git`, or a tab inside | refused | `An address can't contain a space, a tab, a new line or another control character.` | |
| `--upload-pack=touch x` | refused | `An address can't start with -.` | |
| `ssh://-oProxyCommand=x/garden`, `alex@-x:garden` | refused | `An address's user and host can't start with -.` | |
| `ext::sh`, `fd::3`, `alex@example.com::garden`, anything with `::` | refused (git's `ext::` and `fd::` run programs) | `MacMosh takes an address that starts with https://, ssh:// or file://, or one like git@example.com:alex/garden.git.` | |
| `http://…`, `git://…`, `ftp://…`, `HTTPS://…` | refused | the same | |
| `/Users/alex/src/garden.git`, `example.com:alex/garden.git` (no user), `https://example.com` (no path), `file://example.com/srv/garden.git` (a host) | refused | the same | |
| `https://alex@example.com/alex/garden.git`, `https://alex:token@example.com/alex/garden.git` | refused | `Take the user name and any password or token out of the address. The remote Mac signs in with its own saved sign-in, and MacMosh never holds one.` | |
| `ssh://alex:secret@example.com/garden.git` | refused | `Take the password out of the address. The remote Mac signs in with its own saved sign-in, and MacMosh never holds one.` | |

The shapes accepted: `https://<host>[:<port>]/<path>`; `ssh://[<user>@]<host>[:<port>]/<path>`; `<user>@<host>:<path>`, where the user and the host are both non-empty and neither holds a `/`, an `@` or a `:`, and the path is non-empty; `file:///<path>`. A port is digits only. The characters refused are the space, those below U+0020 and U+007F. The script's reasons, which `mm_valid_clone_address` prints bare and its callers start with `macmosh-host: a repository address ` or `MacMosh: that address can't be cloned: ` (section 6): `can't be empty`, `can't contain a space or a control character`, `can't start with -`, `can't have a user or host that starts with -`, `must start with https://, ssh:// or file://, or be user@host:path`, `can't hold a user name or a password`.

**Escapes and brackets (review of pull request 222).** git decodes `%XX` in an `ssh://` address and drops the `[ ]` around a host, so both rules read what git would: `%40` or `%3A` (either case) in an `https://` host gets the user-name sentence; `%3A` before the path of an `ssh://` address, or in the `<user>@<host>` part of the scp form, gets the password sentence; a user or host that starts with `%2D` (either case), or with `[` and then `-` or `%2D`, gets the user-and-host dash sentence, as does such a part after a `%40` in an `ssh://` address. The script runs its whole rule under `LC_ALL=C`, because in some locales bash's `[0-9]` takes other digits and a two-byte locale can hide an `@` or `:` inside a character. One table, `Tests/MacMoshKitTests/Fixtures/address/repository-addresses.txt`, is run through both rules, the script's in nine locales.

**The desk's name.** **Coordinator's choice 5.** In this order: trailing slashes are dropped from the whole address first; then the last part is taken (after the last `/`, or after the colon of the `user@host:path` form when its path, with its slashes dropped, has no `/`, so `alex@den.local:garden/` gives `garden`); then one `.git` is taken off the end; then the result goes through `NewDeskForm.name(fromFolder:)` (every character other than a letter, digit, `-` or `_` becomes `-`, leading dashes go, cut at 64).

**git's own allow-list.** `GIT_ALLOW_PROTOCOL` "If set to a colon-separated list of protocols, behave as if protocol.allow is set to never, and each of the listed protocols has protocol.<name>.allow set to always". The names are git's: `ssh` covers "host:path syntax, ssh://, etc", `https` is its own name ("http … does not include https"), and `file` covers file:// URLs. So `first-window` runs git with `GIT_ALLOW_PROTOCOL=https:ssh:file`, which also stops any `<transport>::` helper whatever the address rule missed.

## 9. The version gate

**Coordinator's choice 6.** The script becomes 0.14.0 (`MACMOSH_HOST_VERSION`); the protocol number stays 1, because the status report does not change. The app's floor is `DeskFlow.cloneNeeds = "0.14.0"`. A Mac with an older script is listed in the form in grey with the sentence of section 5 and cannot be chosen; `DeskFlow` checks again before sending (for the command line, and for a check that changed while the form was open). The button shows on every Ready Mac's page whatever its script, so the form can say why. If the app's last check is stale and the remote Mac's script is older after all, a 0.13.0 script sent `--clone` answers exit 2 `macmosh-host: unknown option --clone` (`host/macmosh-host:501`); in a clone call the app reads that answer as the older-script sentence with `an older one` (section 5).

## 10. Never saved, never logged

- The address is in memory in the form and in one ssh call's arguments, then in the first window's program's arguments on the remote Mac until git ends. It is not in `workhorses.json`, `settings.json`, `desks.tsv`, the app's log, the script's `host.log`, the status report or any result line.
- The app's log gets `window action: newDeskFromRepository ok` or `failed`; the script's log gets `created <name> with a clone`, `refused: bad address`, `refused: dot in folder`, `refused: folder is already there`, `refused: no git`, `clone finished`, `clone failed: exit <n>` and `folder missing`.
- One exception, in debug builds only: the `window-repository` sample's stand-in ssh writes its whole made-up remote command to the log, as every forms sample does, so CI can compare it; the release app has no samples (`scripts/build-app.sh` checks).
- An address with a user name and password or a token is refused before anything is sent (section 8), so MacMosh never holds one.

## 11. How it is tested and pictured

- **MacMoshKit:** the address table of section 8 row by row; every field rule, default, follow rule and sentence of the form with no view; the arguments sent (`--clone` last, quoted once); exit 8 and 9 to sentences in both wordings; the version gate; the runner's log line holds no address; the window's button order; `NewDeskRequest.fromFlags` with `--clone`.
- **The script, against a real git and no network:** each host test makes a small repository with one commit inside its temporary home and clones it with a `file://` address: the desk's line, the cloned file, `MacMosh: done.` on screen, the prompt's folder, nothing of the address in `desks.tsv` or `host.log`, no second clone after the server restarts; a failed clone leaves a live window in the parent folder; the missing-folder line after a restart; each refusal makes nothing; exit 8 and 9; Ctrl-C during the clone; a missing parent folder, and one that can't be made.
- **Pictures:** a new sample, `window-repository`, with Attic (Ready, script 0.14.0), Den (Ready, script 0.13.0) and Spare (Locked after a restart), and a stand-in ssh that answers `--clone`. CI's picture job takes seven pictures (the button on a Mac's page, the form empty, filled, with an address that has a token refused, with the folder that already exists, the desk made, and the page at its smallest size), checks the pop-up's chosen Mac, the example text, the messages and that nothing shows when nothing is wrong, and compares the exact remote command in the log. It does not open the pop-up: the old pictures job fails a click that sets off a menu signal, and the pop-up's disabled lines are not driven (section 12, point 1).

## 12. Where this document goes beyond a call, and why

1. **Macs that cannot be chosen are disabled lines in the Mac pop-up** (revised 2026-12-01; it was grey lines under a radio group, because Apple's page for the radio-group style said nothing about turning one option off). Apple's page for the pop-up style, `PickerStyle.menu`, says only (as read on 2026-12-01) "A picker style that presents the options as a menu when the user presses a button, or as a submenu when nested within a larger menu." and says nothing about a disabled line, so a line is turned off with SwiftUI's `disabled(_:)` on the item and what it looks like on a real Mac is not verified here. The window's old rule against a pop-up is changed on purpose (main window design, section 7.2, amended 2026-12-01).
2. **The program goes in with `respawn-pane`**, not as `new-session`'s command (call 1), because of tmux's "-n and shell-command are invalid if -t is used." The substance of call 1 is unchanged: a program of the script's own, not typed keys.
3. **The missing-folder rule (call 2)** changes the folder for every desk whose folder is gone, from the home folder to the nearest existing folder above it inside the home folder, and adds the line only for desks without a startup command (section 6, last part).
4. **The address rule (call 3)** also refuses `::` anywhere, a password in an `ssh://` address, a user or host that starts with `-` (ssh reads such a host as an option), and upper-case scheme letters; and the form drops spaces and new lines at the ends of a paste before checking, because a copied address often carries a new line.

## 13. Out of scope, and open points

**Out of scope** (**Coordinator's choice 10**): phase 2 (a GitHub account and its repositories); noticing that the folder already holds the same repository; choosing a branch; a shallow clone; submodules; the app learning the clone's result.

**Open points**, each with a recommendation:

1. **git runs with the desk server's environment, not the person's shell profile.** A setting kept only in `~/.zshrc` (rare for git) is not seen by the clone; `~/.gitconfig`, `~/.ssh/config` and the keychain are. Recommended: accept for phase 1; the retry line runs in the person's own shell anyway.
2. **The address is visible in the remote Mac's process list while git runs.** It holds no password by the rule. Recommended: accept.
3. **After Clone on another Mac, the window shows that Mac's page**, so the result line and the new row are in view. Recommended: yes, as built by the plan.
4. **A live "folder is already there" check while typing** would need an ssh read as the form is open. Recommended: not now; the script's exit 8 answers within seconds and the form stays open.
5. **`host:path` without a user** (an ssh config alias) is refused by call 3. Recommended: keep refusing in phase 1; revisit with phase 2.
6. **Two Clones clone into the same folder under different desk names at once.** Check 7 (nothing at the folder) runs before the lock, and git makes the folder only later, so both desks are made and the second git fails in its window, with git's words and the retry line. **Planner's choice:** accepted for phase 1. Checking again under the lock would gain nothing, because git makes the folder after the lock is let go.
7. **A clone that is cut off** (the desk removed with `--kill`, its session killed, or the remote Mac restarting in the middle) may leave a half-made folder. If the desk comes back, it opens in that folder with no line, because the folder exists. Whether git removes a folder it made when a clone fails was not checked (section 14). **Planner's choice:** accepted for phase 1. A later try from the form into that folder gets exit 8, whose sentence already says to choose another folder.

## 14. Sources

| Fact | Quote | Where | Read |
|---|---|---|---|
| tmux: no command with a group | "-n and shell-command are invalid if -t is used." | `man tmux` on this Mac (page dated September 23, 2026), new-session | 2026-11-30 |
| tmux: a command as separate arguments | "the new-window, new-session, split-window, respawn-window, respawn-pane and display-popup commands allow shell-command to be given as multiple arguments and executed directly (without ‘sh -c’). This can avoid issues with shell quoting." | `man tmux`, COMMANDS | 2026-11-30 |
| tmux: respawn-pane | "The pane must be already inactive, unless -k is given, in which case any existing command is killed."; "-c specifies a new working directory for the pane." | `man tmux`, respawn-pane | 2026-11-30 |
| tmux: the login shell | default-command: "The default is an empty string, which instructs tmux to create a login shell using the value of the default-shell option."; default-shell: "When started tmux tries to set a default value from the first suitable of the SHELL environment variable, the shell returned by getpwuid(3), or /bin/sh." | `man tmux`, options | 2026-11-30 |
| A handler does not outlive exec | "Signals set to be ignored in the calling process are set to be ignored in the new process. Signals which are set to be caught in the calling process image are set to default action in the new process image." | `man execve` on this Mac | 2026-11-30 |
| bash: a login shell by exec | "If the -l option is supplied, the shell places a dash at the beginning of the zeroth arg passed to command. This is what login(1) does." | `man bash` (GNU Bash-3.2), exec | 2026-11-30 |
| git clone's arguments | "[--] <repository> [<directory>]"; "Cloning into an existing directory is only allowed if the directory is empty." | `man git-clone` (Git 2.54.0) | 2026-11-30 |
| git's address forms | "ssh://[<user>@]<host>[:<port>]/<path-to-git-repo>"; "http[s]://<host>[:<port>]/<path-to-git-repo>"; "[<user>@]<host>:/<path-to-git-repo>"; "This syntax is only recognized if there are no slashes before the first colon."; "file:///path/to/repo.git/"; "<transport>::<address>" | `man git-clone`, GIT URLS | 2026-11-30 |
| GIT_ALLOW_PROTOCOL | "If set to a colon-separated list of protocols, behave as if protocol.allow is set to never, and each of the listed protocols has protocol.<name>.allow set to always (overriding any existing configuration)." | `man git` (Git 2.54.0); https://git-scm.com/docs/git (page for 2.56.0) | 2026-11-30 |
| git's protocol names | "known-dangerous protocols (ext) have a default policy of never, and all other protocols (including file) have a default policy of user"; "ssh: git over ssh (including host:path syntax, ssh://, etc)"; "http: … Note that this does not include https; if you want to configure both, you must do so individually." | `man git-config` (Git 2.54.0), protocol.allow | 2026-11-30 |
| git can ask on the terminal | GIT_TERMINAL_PROMPT: "If this Boolean environment variable is set to false, git will not prompt on the terminal (e.g., when asking for HTTP authentication)." (MacMosh leaves it unset, so git can ask in the desk) | `man git`; https://git-scm.com/docs/git | 2026-11-30 |
| Apple's git placeholder | "-p, --print-path Prints the path to the currently selected developer directory."; "--install Opens a user interface dialog to request automatic installation of the command line developer tools."; FILES lists "/usr/bin/git" among the tools that run "the matching BSD tool from with the active developer directory." | `man xcode-select` (page dated June 24, 2019) | 2026-11-30 |
| SwiftUI radio group | "A picker style that presents the options as a group of radio buttons." macOS 10.15; nothing about disabling one option | https://developer.apple.com/documentation/swiftui/pickerstyle/radiogroup | 2026-11-30 |
| SwiftUI pop-up | "A picker style that presents the options as a menu when the user presses a button, or as a submenu when nested within a larger menu." macOS 11.0; it also says "The button itself indicates the selected option." and "Use this style when there are more than five options. Consider using inline when there are fewer than five options." (the owner's sketch draws a pop-up for three Macs, so the pop-up is kept); nothing about disabling one option | https://developer.apple.com/documentation/swiftui/pickerstyle/menu | 2026-12-01 |
| Settled by the build: respawn-pane runs the program and its arguments with no shell | An address holding `$HOME;'x"` with backquotes and `$(id)` reached a stand-in git as one argument, character for character, and the retry line quoted it. tmux 3.8 on the build Mac, on a throwaway socket. No shell runs, but tmux's own parser still does: see the next row. | `Tests/MacMoshHostTests/CloneDeskTests.swift`, `theAddressReachesGitWithNoShellInBetween` | 2026-11-30 |
| Settled by review: tmux reads a trailing `;` as a command separator, even in an argument of its own | man tmux (3.8): "However, a trailing semicolon is also interpreted as a command separator" and "Individual semicolons or trailing semicolons that should be interpreted as arguments should be escaped twice". Before the fix, a folder ending in `;` failed the desk, an address ending in `;` lost it, and a folder ending in `\;` was cloned into one ending in `;`. The script now puts one backslash before a trailing `;` of each argument it gives new-session and respawn-pane (`mm_tmux_word`); an address ending in `;`, folders ending in `;` and `\;`, and a parent ending in `;` reached a stand-in git exactly as the desk list records them. | `aTrailingSemicolonReachesGitAsSent` | 2026-11-30 |
| Settled by the build: Ctrl-C during the clone | `send-keys C-c` stopped a stand-in git (exit 130); the window printed `git ended with exit code 130`, the desk stayed, and its pane was in the parent folder. Ctrl-\ (QUIT) is handled the same way since review: `send-keys C-\` gave exit code 131 and the desk stayed. | `ctrlCDuringTheCloneLeavesAShellInTheParent`, `ctrlBackslashDuringTheCloneLeavesAShellInTheParent` | 2026-11-30 |
| Settled by the build: git honours GIT_ALLOW_PROTOCOL | The build Mac's git (2.54.0, Apple Git-157), with no settings of its own, refused a `file://` clone with "transport 'file' not allowed" when the list was `https:ssh`, and made it with `https:ssh:file`. | `gitHonoursTheAllowList` | 2026-11-30 |
| Settled by the build: a clone that fails at the start leaves no folder | After `git clone` of a `file://` address with no repository behind it (exit 128), the folder was not there, so the desk came back after a restart in the parent with the missing-folder line. A clone cut off part-way was not tried. | `aDeskWhoseFolderIsMissingOpensInTheNearestFolderAndSaysSo` | 2026-11-30 |
| Seen on the build Mac: xcode-select -p | With Xcode installed it printed the Xcode app's `Contents/Developer` folder and exited 0. A Mac without the developer tools was not tried. | the build Mac's shell | 2026-11-30 |

**Not checked anywhere:** that `respawn-pane` with separate arguments behaves the same in a tmux older than the build Mac's 3.8, as a remote Mac may run; whether an older git on a remote Mac honours `GIT_ALLOW_PROTOCOL` (the build Mac's 2.54.0 does); whether git removes a folder when a clone is cut off part-way (section 13, point 7); what `xcode-select -p` prints and returns on a Mac with no developer tools (section 7); whether the desk server's environment carries an ssh agent's socket (the keychain is covered by the script's own comment at `host/macmosh-host:441-444`); whether one option of a radio group can be turned off, which the form no longer needs (section 12, point 1).
