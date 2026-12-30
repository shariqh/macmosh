#!/bin/bash
# CI only (.github/workflows/menu-pictures.yml): starts the debug app with a sample (MACMOSH_SAMPLE_MENU),
# opens the MacMosh window from the menu's Open MacMosh line with posted pointer events (menutool),
# clicks in it, takes pictures, and checks the app's log (main window design, section 8, step 3). It
# moves the pointer and presses keys: never run it on your own Mac. It needs scripts/build-app.sh
# --debug and the built menutool and windowtool first. Kept apart from drive-menu.sh, which another branch changes;
# the small helpers at the top are copies of that script's.
#
#   MENU_OUT=<folder> [WINDOW_APPEARANCE=dark] scripts/ci/drive-window.sh
#
# The workflow runs it twice per macOS version: in the "pictures" job in light, after the menu, and in the
# "window-dark" job with WINDOW_APPEARANCE=dark, after the job has switched the runner to dark (look step 1). In dark
# every name carries "-dark" after the version ("macos15-dark"), so pictures and results say which they are. Both
# jobs turn on keyboard navigation first, for the Tab check.
#
# What it leaves in MENU_OUT:
#   pictures/<os>-window-<sample>-<nn>-<step>.png   a picture of the window (or the screen) at each step
#   ax/<os>-window-<sample>-<nn>-<step>.txt         the window's elements as the accessibility tree reads them
#   driver.log    every step, menutool's and System Events' answers
#   app-log.txt   the app's own log lines (MenuLog) for the whole run
#   crashes/      the app's crash reports on the Mac; one newer than the run's start fails the job (issue #303)
#   results.tsv   one line per check: PASS, FAIL, DIFFERS (a finding that does not fail the job) or
#                 NOT-SHOWN (the step could not be done, so nothing is known)
#
# The job fails only when the app does not start, the window does not open at launch or does not open from the
# menu, a click runs the wrong button or none, closing the window ends the app or stops the menu from
# opening, or, in the "windows" sample (issue #134), a desk's details do not list its windows, a window's
# button does not run the menu's action for that window, or a desk whose tab can be found opens a tab
# instead of going to it. In the "window-forms" sample (step 4) it fails when New desk…, Rename… or Remove… does
# not open its form, a form does not refuse a taken name, a form's button does not send its exact arguments to
# the stand-in ssh, or the page does not say what happened. It fails when a name that starts with a dash is not
# refused, when Command-V, Command-A and Command-C, Command-X, Command-Z or Shift-Command-Z does not do its job in a
# form's text field, when Command-W closes anything with a form or the menu open, does not close the window
# without them, ends the app or stops the menu from opening, or when one of these keys sets off the menu-open
# signal (issue #147). In every sample a check that waits for a sheet or other element to go fails when the app ended
# or no longer has its one window once it went, and the run fails when MacMosh writes a crash report during it
# (issue #303). How a picture looks never fails it.
# Naming a window (issue 144) fails when a desk's details lack their Name… buttons or Name its window…, the
# sheet does not open, refuse a name or name its window, Name or Name it after the program running in it (Use its
# program's name before look step 4) does not send its exact arguments, or the row does not show the name after the
# check.
# A form's success shows its Mac's page (issue #327): in "window-forms", Command-comma with the Rename form open asks
# for Settings (a picture, rename-settings-behind), and "after Rename the window shows its Mac's page again" fails
# when Attic's sidebar row is not selected or another row is, and is DIFFERS when a row gives no selected state;
# NOT-SHOWN when Settings never showed behind the form.
# The Settings page (issue 157, the "window-settings" sample) fails as settings_sample says.
# Look step 1 adds two checks to the "six-desks" sample: Tab moves keyboard focus across the page's buttons (it fails
# when Check now, New desk… or a desk's Open is never reached in 25 presses of Tab, or a press sets off the menu-open
# signal), and a picture of the window at its smallest, 700 by 440 (DIFFERS when the window is not 700 wide). In the
# "long-folder" sample it fails when the row of a desk with a 45-character name does not read that name whole.
# A new desk's first window (issue 163) fails when the New desk form's "Same name as the desk" box is not there and
# ticked at script 0.12.0, clearing it does not show the field and its line, a bad name is not refused with the
# rule's sentence, Make desk does not send exactly the window's name (the desk's, its own, or none), or the new
# desk's row does not show that name after the check; and, in the "window-forms-0.11" sample, when the form shows the
# line or sends anything about the window to an older script.
# Look step 2 (issue 174) reads a window's line in a desk's details as two static texts, its name
# (desk.<desk>.line.<id>) and its state (desk.<desk>.state.<id>): "a desk's details list its windows" fails when
# website's three lines do not read claude, zsh and vim with "in a tab", "open in another tab" and "not in a tab", and
# "the details show the window's new name whole" reads the line and the state of window @6. New checks: "the facts sit
# beside the window lines" at the default size, and, at the smallest window with the page scrolled to its end, "below
# 620 points of page the facts go under the window lines" and "at the smallest window Remove… stays in the window"
# (each fails); "the unreadable-list page has its heading, the sentence and the next step" (fails); and three
# findings that never fail: "VoiceOver hears that a desk's details are open" (windowtool isselected), "at the smallest
# window the opened details can be scrolled into view" (menutool scroll, whose sign is tried both ways), and "Forget
# stands apart at the right of its row". In the "window-names" sample, website's vim is then named with 32 letters,
# and "a 32-letter window name reaches the field", "a 32-letter window name leaves the facts their width" (narrower
# facts than with "vim", or facts past the panel or over the lines) and "a 32-letter window name ends before its
# state" each fail.
# Look step 3 (issue 178) makes the sidebar a column of buttons, one per row, each keeping its identifier
# (sidebar.<id>, sidebar.addMac, sidebar.settings) and read as its name and second line. The Tab check takes up to 40
# presses (25 before: the sidebar's rows join the ring) and also fails when the sidebar's three rows of the "six-desks"
# sample are never reached; it pictures the focus on the first, and "after the sidebar Tab goes to the page" (a
# finding) names the stop after Settings. "a desk row whose details are closed is not selected" reads api's row while
# website's details are open (FAIL when it reads selected). In the "windows" sample, "a window in two tabs and a
# repeated name read as the menu's facts" opens shop's details (FAIL). In the "no-workhorses" sample, "the Add a Mac
# page reads its title and today's two settings" and "at the smallest window Add a Mac… stays in the window" fail, and
# a picture shows the page at its smallest. A new "window-sidebar" sample (five Macs in five states) fails when a row is
# not a button with its words, when the chosen row is not the one selected, when a click on a row does not show its
# page, when Tab then Space on a row does not show that Mac's page, or when they set off the menu-open signal. The pointer
# rests on the title bar before the pictures of the details at the smallest window, where a help tag showed.
# Look step 4 (issue 182) draws the sheets and Settings in the look and changes some words. Two checks read new words:
# "a refused path says why under the field" and "a relative key file says what is wrong" now read "Type a full path,
# starting with / or with ~.". The "window-sidebar" sample has seven Macs (Workhorse-in-the-attic-by-the-window, a
# name too long for its row, and Shed, Ready with sign-ins off, after Loft), so "each sidebar row is a button with its
# Mac's name and second line" reads nine rows and the two selected_only checks read eight other rows. New checks, each
# failing: in "window-forms", "with no folder chosen the reason stands beside Make desk" (form.make.reason reads
# "Choose a folder first.", is a static text, ends at or left of Cancel and sits within 4 points of Make desk's
# middle), "with a folder chosen nothing stands beside Make desk" and "a taken name's reason is under its field only";
# in "window-forms-0.11", "Escape closes the New desk sheet and sends nothing"; in "window-names", "the sheet's other
# button says what it does"; in "window-ended", "Start again and keep it says what keep it means"; in
# "window-settings", "under the heading the page says changes save themselves", "Remove MacMosh from this remote Mac…
# has its grey line", "Remove MacMosh… is last in its panel, on a line of its own, and still a button", "with tabs in
# iTerm2 Spare's Tabs has no Mosh line", "with tabs in Terminal Spare's Tabs says Mosh is used instead, and Mosh's
# Attic says nothing", "the typed text reached Spare's name" and "the typed text reached Spare's projects folder".
# The Settings page is taller now, so into_view scrolls an element into the window before the first action on it,
# from Attic's Advanced down. New pictures show Spare's panel (window-settings-NN-spare-panel) and the relative key
# file's refusal (window-settings-NN-relative-key).
# Look step 5b (issue 187) ends Settings with an About panel. New checks, each failing: in "window-settings", "About
# names the app", "About's version is the one the build wrote into the app" (settings.about.version against the
# CFBundleShortVersionString of the bundle the driver starts, read with PlistBuddy), "About names the licence", "About's
# credit lines are word for word" and "About comes after the last Mac's panel" (the top of settings.about.heading at or
# below the bottom of settings.spare.remove.about), with a picture of the panel (window-settings-NN-about); in
# "no-workhorses", "with no workhorse Settings still has About"; in "unreadable-list", "with an unreadable list Settings
# still has About".
# Clone Repository (issue #218) adds the "window-repository" sample; repository_sample says what fails.
# Look step 7 (issue 200): a state line clicked in the menu shows its Mac's page. In "two-workhorses" each fails: in the
# open window, in the window after the person closed it (two-workhorses-NN-closed-state-line-page), and in the window
# it opens after a fresh start. In "window-settings", with Spare's name typed and not sent and Finder brought forward,
# Attic's state line fails when the name is not saved with its log line first; whether MacMosh was inactive is told.
# In-app updates (issue #231) adds three samples, run after window-settings, in which the About section of Settings goes
# through the update states with stand-ins (SampleUpdates): window-updates, window-updates-current and
# window-updates-elsewhere. updates_sample, updates_current_sample and updates_elsewhere_sample say what fails. Their
# pictures are named updates-<state>; the version offered is the running one's next minor (offered_version).
# MacMosh as a regular app (issue #241): the window now opens at launch. start_app checks "the window opens at launch"
# (it fails unless the log has window opened and the app has one MacMosh window within 15 s), then, unless it is given
# keep, clicks the window's close button and checks "the window closes at the start" (it fails when a MacMosh window
# is still there after 5 s, and says how app_state found the app; when MacMosh hid, the sample goes on), so every
# sample opens the window from the menu as before. Closing the window hides MacMosh (regular-app design rule 5);
# app_state reads whether it is hidden and active (windowtool app).
# open_window notes app_state just before it opens the M's menu, and the finding "Open MacMosh brings the app forward
# with its window focused" (DIFFERS, never FAIL) carries it again in its detail, so a run says what state the app was in
# when Open MacMosh was asked to bring it forward (issue #241).
# regular_app, first in the run, proves the regular app on the "no-workhorses" sample, its window kept open at the start
# (regular-app design 7.2). Each check fails on a miss: "MacMosh is a regular app at launch" (app_state's policy=regular,
# the log's activation policy: regular, and, once a click on the title bar has brought MacMosh to the front,
# menu-ax.applescript's bars lists two menu bars, one with one item; NOT-SHOWN when it never comes to the front);
# "the main menu is the design's" (the newest main menu: line, read by design_menu as ruling 1 says; Gate A3; File's
# cmd-w carries its action while File > Close is on and none while it is off, since commit 6f3a25e made the item a
# button that is disabled when it closes nothing, so design_menu takes either, and the two File > Close checks cover
# what it does); "the app
# hid the View and Help menus" (main menu hid: lines since the start that between them name View and Help; Gate A3,
# MainMenuTrim); "a click in MacMosh's menu bar logs no menu opened" (MacMosh, File, Edit and Window each clicked,
# pictured and closed with Escape; it also fails when a title is not in the bar, and is DIFFERS when no menu tracking:
# object=mainMenu came);
# "About MacMosh opens Settings at About"; "closing the window hides MacMosh"; "a second open shows the window (closed)"
# and, after Command-Q, "a second open shows the window (hidden)" (open without -n: one window, app reopened, app_state's
# hidden=false, which a close leaves as hidden as Command-Q does, and one MacMosh process, else "a second MacMosh
# started" and the copy is ended; NOT-SHOWN instead of PASS when MacMosh was not hidden before the open; Gate A4);
# "Command-Q hides MacMosh and leaves it running"; "Command-Q with no window hides MacMosh" and "the main menu is the
# design's with the window closed" (the first main menu: line after that Command-Q's app hidden, read as step 2's); "the
# M's Quit MacMosh has no key" and "the M's Quit MacMosh quits"; after a fresh start, "a quit Apple event quits"; and,
# last, "the View and Help menus stayed hidden" (the sample's newest main menu: line passes design_menu; the detail
# counts the sample's main menu hid: lines; NOT-SHOWN when the sample's own start line, sample menu: no-workhorses, never
# came, so one cause does not fail two checks). When MacMosh is found gone before a
# step, that step's first check fails. Its pictures, each of the whole screen: launch, macmosh-menu, file-menu,
# edit-menu, window-menu, after-close, reopened-closed, after-command-q and reopened-hidden. Its clicks in MacMosh's own
# menu bar come before every check that counts menu tracking lines. Every start_app passes -ApplePersistenceIgnoreState
# YES (start_app says why).
# Task 20: drive-window.sh saved-state runs, in place of the samples, one sample of its own, saved-state, with one check,
# "a start through open shows the window when macOS holds saved state" (saved_state_sample says what fails). It runs in
# a step of its own after the workflow's step turns the runner's NSQuitAlwaysKeepsWindows on; this script only reads
# that setting, because no script in the repository changes one (AppBundleTests). Any other argument: exit 2.
#
#   MENU_OUT=<folder> scripts/ci/drive-window.sh saved-state
# Under the same rules (Task 9), each failing on a miss (except that "File > Close with the form open closes nothing",
# below, is DIFFERS when no menu tracking: object=mainMenu line shows the File menu opened): window_keys adds "File >
# Close closes the window and hides MacMosh" (file_close_hides: windows=0, app_state's hidden=true and the process
# alive; NOT-SHOWN when MacMosh does not come to the front or File or its Close row is not found), before Command-W,
# after which the window opens again from the M's menu, and the Command-W checks are NOT-SHOWN when it does not;
# "Command-W hides MacMosh" (app_state says hidden=true within 3 s), and its last check is now "Command-Q with the
# window in front hides MacMosh" (the process still runs, app_state says hidden=true and the log has app hidden;
# NOT-SHOWN when MacMosh does not come to the front
# or the window does not open again), with a picture, after-command-q; "the menu still opens after Command-W" is
# unchanged and now opens the M's menu with MacMosh hidden (Gate A6). six_desks' "closing the window keeps the app
# running" carries app_state's line. In "window-forms", "the full-screen picture shows MacMosh's Dock icon and menu
# bar" (app_state says policy=regular and active=true, and bars lists two menu bars, one with one item; reads only) at
# the keys-screen picture, and, after "the editing keys set off no menu-open signal" and outside the stretch it reads,
# "File > Close with the form open closes nothing" (a click on the title bar and active=true first, NOT-SHOWN
# otherwise; File clicked in MacMosh's menu bar, then Close, now a greyed-out row; the window and form.newDesk still
# there and no menu opened line since the first click), with a picture of the open File menu, file-menu-form-open,
# before the click on Close. In "window-names", after Cancel closes the Name its window… sheet, "a form's
# Cancel leaves MacMosh showing" (app_state says hidden=false and the app has one MacMosh window; reads only).
# Script update (issue #253) adds the "window-script-update" sample, run last but one (before window-behind);
# script_update_sample says what fails.
# This Mac's two boxes (issue #241) adds three functions, run after settings_sample, each failing on a miss unless it
# says otherwise, none clicking in the M's menu: login_sample (the "window-login" sample) clicks Open at login through
# every row of the login rule with a stand-in that answers from a script, never from macOS, and pictures each row
# (login-off to login-not-found); no_m_sample (the "window-no-m" sample) starts with Show in menu bar cleared in the
# sample's own settings.json, ticks the box and clears it again, closes the window, and checks that the app runs
# on (Gate B1, risk 11), with the pictures no-m-launch, no-m-ticked and no-m-removed-closed. The box is in the window,
# so the run removes the M with the window open and closes the window afterwards; a PASS of "removing the M with the
# window closed keeps MacMosh running" does not settle risk 11 for an M dragged out while no window is open: step 8 of
# the owner's sitting does. Before it ends the app, no_m_sample puts the M back (no_m_put_back, log lines only);
# login_trial (no sample)
# starts the app's executable with MACMOSH_LOGIN_TRIAL=1 and a temporary MACMOSH_SUPPORT_DIR, which makes one real
# registration of the login item with the ad hoc debug app, reads the four log lines it writes, and notes
# whether the runner was left with a login item. login_trial is the runner's one real registration, never run on a
# person's Mac or a self-hosted runner: it starts nothing unless GITHUB_ACTIONS is set and RUNNER_ENVIRONMENT is
# github-hosted (regular-app design [S59]). Each of login_sample and no_m_sample also fails when
# its start is logged as a start at login, or when a click sets off the menu-open signal.
# Open MacMosh with the window behind another app's (issue #265) adds the "window-behind" sample, run last, on the
# "no-workhorses" sample menu with MACMOSH_SAMPLE_NO_ACTIVATE=1, so that Open MacMosh leaves out its request to become
# the active app (window_behind_sample says how): "Open MacMosh puts the window in front of another app's window" fails
# when the app's log has no show MacMosh: no activation request (sample) line within 10 s (the request was not left
# out, so the run did not show the ordering; the second check is then NOT-SHOWN), and otherwise unless windowtool's
# order (every app's on-screen windows, front to back) names MacMosh first 1 s or 3 s after the click, with a Finder
# window set over the screen before it; "without the request MacMosh is in front and not the active app" is a finding
# (DIFFERS when app_state says active=true 3 s after the click, never FAIL); both are NOT-SHOWN when the window is not
# open and showing after the start, when it is still first after the cover, or when Open MacMosh could not be clicked
# (no place read for it, or still below the menu's visible bottom after two scrolls). Its picture: after-click. In
# "window-settings", look step 7's state line, clicked with Finder
# brought forward, adds the finding "with MacMosh behind another app, the M's line brings its window in front" (PASS when
# windowtool's order names MacMosh first within 3 s of the click, DIFFERS otherwise; the detail has the order before the
# click, since Finder may have no window there, and after it).
# Desks on this Mac (#136) adds the "window-this-mac" sample, run after window-sidebar: the remote Mac Attic and This
# Mac, both Ready, This Mac with the desks Den and Loft; this_mac_sample says what fails.
set -uo pipefail

# No argument: every sample. saved-state: only saved_state_sample. Anything else is refused before anything is started
# or written.
mode=${1:-}
case "$#:$mode" in
    0: | 1:saved-state) ;;
    *)
        echo "usage: scripts/ci/drive-window.sh (every sample) or scripts/ci/drive-window.sh saved-state (only the start through open with saved state)" >&2
        exit 2 ;;
esac

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
OUT=${MENU_OUT:?set MENU_OUT to the folder for pictures and logs}
APP=${MENU_APP:-$root/dist/debug/MacMosh.app}
TOOL=${MENU_TOOL:-$root/dist/debug/menutool}
MAX="$here/menu-ax.applescript"
WTOOL=${WINDOW_TOOL:-$root/dist/debug/windowtool}
LOG="$OUT/driver.log"
RESULTS="$OUT/results.tsv"
mkdir -p "$OUT/pictures" "$OUT/ax"
: > "$RESULTS"
os="macos$(sw_vers -productVersion | cut -d. -f1)"
# light, or dark in the window-dark job, which switched the runner to dark before this started.
appearance=${WINDOW_APPEARANCE:-light}
[ "$appearance" = dark ] && os="$os-dark"
failures=0
sample=""
shotn=0
app_pid=""
# The support folder start_app passes as MACMOSH_SUPPORT_DIR to the app started last (issue #241).
support_dir=""
settings_since=""
# The moment login_sample started, from which login_count and login_lines read the log (issue #241).
login_since=""
# The moment (now) of menu_line_page's last click; the order lines state_line_order read after it, and the owner of the
# front window at its last read (issue #265).
line_clicked_at=""
behind_after=""
behind_first=none
run_since=$(date '+%Y-%m-%d %H:%M:%S')

now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
say() { printf '%s drv %s\n' "$(now)" "$*" | tee -a "$LOG"; }
# lim <seconds> <command...>: the command, stopped by SIGALRM after that many seconds.
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed"' "$@"; }
# A moment for `log show --start`: lines from the second before this one on.
moment() { date -v-1S '+%Y-%m-%d %H:%M:%S'; }

# result <PASS|FAIL|DIFFERS|NOT-SHOWN> <check> <detail>
# Every newline, carriage return and tab in the check's name and its detail becomes one space first, so a multi-line
# answer (osascript's, say) keeps the row on one line of results.tsv and of the step summary.
result() {
    local check=$2 detail=$3
    check=${check//$'\n'/ }; check=${check//$'\r'/ }; check=${check//$'\t'/ }
    detail=${detail//$'\n'/ }; detail=${detail//$'\r'/ }; detail=${detail//$'\t'/ }
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$os" "$sample" "$check" "$detail" >> "$RESULTS"
    say "RESULT $1 [$sample] $check: $detail"
    if [ "$1" = FAIL ]; then failures=$((failures + 1)); fi
}

tool() { lim 20 "$TOOL" "$@" 2>&1 | tee -a "$LOG"; }
count() { lim 10 "$TOOL" count 2>/dev/null || echo 0; }

# max <args>: one System Events call on the menu (menu-ax.applescript). wax <args>: one read of the
# window through the accessibility API (windowtool), for the app started last. Each answer goes to the
# log and to stdout; a dump goes to the log by its first line only.
max() {
    local r st
    r=$(lim 50 osascript "$MAX" "$@" 2>&1)
    st=$?
    printf '%s\n' "$r" | sed "s/^/$(now) max[$1] /" >> "$LOG"
    [ "$st" -ne 0 ] && say "max[$1] exit=$st"
    printf '%s\n' "$r"
}
wax() {
    local r st
    if [ -z "$app_pid" ]; then echo "noapp"; return; fi
    r=$(lim 20 "$WTOOL" "$app_pid" "$@" 2>&1)
    st=$?
    printf '%s\n' "$r" | head -n 1 | sed "s/^/$(now) wax[$1] /" >> "$LOG"
    [ "$st" -ne 0 ] && say "wax[$1] exit=$st"
    printf '%s\n' "$r"
}

# applog <moment>: the app's log lines since then.
applog() {
    lim 40 /usr/bin/log show --start "$1" --style compact \
        --predicate 'subsystem == "io.github.shariqh.macmosh"' 2>/dev/null | grep -E '^[0-9]{4}-'
}

# wait_log <moment> <text> <seconds>: until the app's log since then has that text.
wait_log() {
    local deadline=$((SECONDS + $3))
    while [ "$SECONDS" -lt "$deadline" ]; do
        grep -qF "$2" <<<"$(applog "$1")" && return 0
        sleep 1
    done
    say "the app's log has no [$2] within $3 s"
    return 1
}

# wait_menus <want> <seconds>: until at least <want> menu windows are on screen (0: until none).
wait_menus() {
    local want=$1 deadline n
    deadline=$(($(date +%s) + $2))
    while :; do
        n=$(count)
        if [ "$want" -eq 0 ]; then [ "$n" -eq 0 ] && break; else [ "$n" -ge "$want" ] && break; fi
        [ "$(date +%s)" -ge "$deadline" ] && break
        sleep 0.2
    done
    echo "$n"
}

# windows: how many windows called MacMosh the app has now.
windows() { wax windows | sed -n 's/^windows \([0-9]*\).*/\1/p' | tail -n 1; }

# wait_windows <want> <seconds>: until the app has that many MacMosh windows; prints how many it has.
wait_windows() {
    local deadline=$((SECONDS + $2)) n
    while :; do
        n=$(windows)
        [ "${n:-0}" -eq "$1" ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    echo "${n:-0}"
}

# snap <step>: a picture of the window (of the whole screen when it has none) and its elements.
snap() {
    shotn=$((shotn + 1))
    local name frame
    name=$(printf '%s-window-%s-%02d-%s' "$os" "$sample" "$shotn" "$1")
    frame=$(wax frame | sed -n 's/^frame \([0-9-]*\) \([0-9-]*\) \([0-9]*\) \([0-9]*\)$/\1,\2,\3,\4/p' | tail -n 1)
    if [ -n "$frame" ]; then
        lim 15 screencapture -x -R "$frame" "$OUT/pictures/$name.png" >> "$LOG" 2>&1 || say "screencapture failed for $name"
        wax dump > "$OUT/ax/$name.txt"
    else
        lim 15 screencapture -x "$OUT/pictures/$name.png" >> "$LOG" 2>&1 || say "screencapture failed for $name"
    fi
    say "picture $name.png"
}

# snap_screen <step>: a picture of the whole screen, for what is drawn past the window's edge (a help tag).
snap_screen() {
    shotn=$((shotn + 1))
    local name
    name=$(printf '%s-window-%s-%02d-%s' "$os" "$sample" "$shotn" "$1")
    lim 15 screencapture -x "$OUT/pictures/$name.png" >> "$LOG" 2>&1 || say "screencapture failed for $name"
    say "picture $name.png (the whole screen)"
}

bar_centre() {
    local b pos size
    b=$(max barpos | grep '^bar' | tail -n 1)
    pos=$(sed -n 's/.*pos=\([0-9-]*,[0-9-]*\).*/\1/p' <<< "$b")
    size=$(sed -n 's/.*size=\([0-9-]*,[0-9-]*\).*/\1/p' <<< "$b")
    [ -z "$pos" ] || [ -z "$size" ] && return 1
    echo "$((${pos%,*} + ${size%,*} / 2)) $((${pos#*,} + ${size#*,} / 2))"
}

# open_menu: a posted click on the menu-bar item; true when a menu window shows.
open_menu() {
    local c n
    c=$(bar_centre) || { say "no position for the menu-bar item"; return 1; }
    say "open the menu: click on the menu-bar item at $c"
    # shellcheck disable=SC2086
    tool click $c > /dev/null
    n=$(wait_menus 1 6)
    [ "$n" -ge 1 ]
}

close_menu() {
    local _
    for _ in 1 2 3; do
        [ "$(count)" -eq 0 ] && return 0
        tool keys 53 1 300 > /dev/null
    done
}

# start_app <sample> [keep]: true once the app has logged that it shows the sample and has checked once, and its
# window has opened at launch (issue #241). Then, without keep, it closes the window with its close button, which
# hides MacMosh (regular-app design rule 5, [S12]), so the steps that follow open the window from the menu as before;
# with keep the window stays open. When the window does not open at launch or does not close, it stops the app and
# is false, as when the app does not start; when a window is still counted but MacMosh reports itself hidden, the
# close is a FAIL and the sample goes on. A third argument, <NAME=value>, adds that one variable to the app's
# environment (window_behind_sample's MACMOSH_SAMPLE_NO_ACTIVATE=1, issue #265); pass "" as the second to close the
# window as usual.
start_app() {
    sample=$1
    shotn=0
    local since n opened missing cx cy deadline state
    since=$(moment)
    support_dir=$(mktemp -d)
    say "== $sample: start the app${3:+ with $3}"
    # -ApplePersistenceIgnoreState YES: while macOS holds saved state for the app, it presents no window at a direct
    # start of the program (Apple: the launch behaviour applies "in the absence of any previously saved state",
    # regular-app design [S5]). The drives end the app with a kill, which leaves saved state once the app has run a
    # while, and the two arguments make macOS ignore it. Apple documents no such argument, so the proof is the check "the
    # window opens at launch", which fails at a job's second start if the arguments stop working (regular-app design 3.2,
    # note of 6 December 2026). drive-menu.sh's start_app and drive-menu-bar.sh's one_sample point here.
    env ${3:+"$3"} MACMOSH_SAMPLE_MENU="$sample" MACMOSH_SUPPORT_DIR="$support_dir" "$APP/Contents/MacOS/MacMosh" \
        -ApplePersistenceIgnoreState YES >> "$OUT/app-stderr.txt" 2>&1 &
    app_pid=$!
    if ! wait_log "$since" "sample menu: $sample" 25 || ! kill -0 "$app_pid" 2>/dev/null; then
        result FAIL "the app starts" "no 'sample menu: $sample' line, or the process ended"
        stop_app
        return 1
    fi
    wait_log "$since" "menu refreshed" 15 > /dev/null || true
    sleep 2
    result PASS "the app starts" "pid $app_pid"
    # The window opens at launch: the log has window opened and the app has one MacMosh window, within 15 s.
    opened=0
    deadline=$((SECONDS + 15))
    while :; do
        if [ "$opened" -eq 0 ] && grep -qF "window opened" <<< "$(applog "$since")"; then opened=1; fi
        n=$(windows)
        [ "$opened" -eq 1 ] && [ "${n:-0}" -eq 1 ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    if [ "$opened" -eq 1 ] && [ "${n:-0}" -eq 1 ]; then
        result PASS "the window opens at launch" "windows=1; log: window opened"
    else
        missing=""
        [ "$opened" -eq 1 ] || missing="no 'window opened' line in the log"
        [ "${n:-0}" -eq 1 ] || missing="${missing:+$missing, and }windows=${n:-?}, not 1"
        result FAIL "the window opens at launch" "within 15 s: $missing"
        stop_app
        return 1
    fi
    [ "${2:-}" = keep ] && return 0
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    # windowtool says "close ? ?" for a button with no frame: only two whole numbers are a place to click.
    if ! [[ "${cx:-}" =~ ^[0-9]+$ && "${cy:-}" =~ ^[0-9]+$ ]]; then
        state=$(app_state)
        result FAIL "the window closes at the start" "no close button found; ${state:-no app line}"
        stop_app
        return 1
    fi
    say "close the window opened at launch: click on its close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    n=$(wait_windows 0 5)
    if [ "$n" -ne 0 ]; then
        # The detail tells a missed click (hidden=false) from a window the accessibility API still counts after MacMosh
        # hid (hidden=true). In the second case the close ran, so the sample goes on and its later steps still count.
        state=$(app_state)
        result FAIL "the window closes at the start" "windows=$n after the click; ${state:-no app line}"
        case "$state" in
            *" hidden=true "*) return 0 ;;
        esac
        stop_app
        return 1
    fi
}

# app_state: windowtool's line for the app started last, "app policy=regular hidden=true active=false"; nothing when
# there is none.
app_state() { wax app | grep '^app' | tail -n 1; }

stop_app() {
    close_menu
    [ -n "$app_pid" ] && kill "$app_pid" 2>/dev/null
    [ -n "$app_pid" ] && wait "$app_pid" 2>/dev/null
    app_pid=""
    sleep 1
}

# open_window: opens the menu, clicks Open MacMosh, and checks that the window opened and the log says
# so. Then clicks the window's title bar, so the clicks that follow land in a key window.
open_window() {
    local since idx x y name n frame fx fy fw state
    state=$(app_state)
    say "before Open MacMosh: ${state:-no app line}"
    if ! open_menu; then
        result FAIL "the menu opens" "no menu window within 6 s of the click"
        return 1
    fi
    read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
    if [ -z "${y:-}" ]; then
        result FAIL "the window opens from Open MacMosh" "no Open MacMosh line in the menu"
        close_menu
        return 1
    fi
    # Look step 4: with the window-sidebar sample's seven Macs the menu is taller than the runner's screen allows, and
    # Open MacMosh lies below the bottom of the screen's visible part (above the Dock), where the menu ends. The menu is
    # scrolled with one posted scroll, the pointer on the menu near that bottom; the sign is tried both ways, as for the
    # page (on pull request 185's second run, 30 scrolled it on macOS 26 and -30 did not).
    local try
    for try in 30 -30; do
        [ "$y" -le $((visible_bottom - 12)) ] && break
        say "Open MacMosh is at $x,$y, below the visible bottom ($visible_bottom): scroll the menu by $try lines"
        tool scroll "$x" $((visible_bottom - 20)) "$try" > /dev/null
        sleep 1.5
        read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
        [ -z "${y:-}" ] && y=$((visible_bottom + 1))
    done
    since=$(moment)
    say "click on line $idx [$name] at $x,$y"
    tool click "$x" "$y" > /dev/null
    n=$(wait_windows 1 10)
    if wait_log "$since" "window opened" 10 && [ "$n" -ge 1 ]; then
        result PASS "the window opens from Open MacMosh" "windows=$n; log: window opened"
    else
        result FAIL "the window opens from Open MacMosh" "windows=$n; 'window opened' in the log: $(applog "$since" | grep -cF "window opened")"
        return 1
    fi
    sleep 1.5
    # Whether Open MacMosh brought the app forward with its window focused, before any click in it:
    # Apple says activate() is only a request (design, section 11). A finding, never a failure.
    local front
    front=$(wax front | grep '^front' | tail -n 1)
    if [ "$front" = "front active=true focused=MacMosh" ]; then
        result PASS "Open MacMosh brings the app forward with its window focused" "$front"
    else
        state=$(app_state)
        result DIFFERS "Open MacMosh brings the app forward with its window focused" "${front:-no answer}; ${state:-no app line}"
    fi
    frame=$(wax frame | grep '^frame' | tail -n 1)
    read -r _ fx fy fw _ <<< "$frame"
    if [ -n "${fw:-}" ]; then
        say "click on the window's title bar at $((fx + fw / 2)),$((fy + 12))"
        tool click "$((fx + fw / 2))" "$((fy + 12))" > /dev/null
        sleep 0.5
    fi
}

# inside_window <what> <x> <y>: true when the point lies in the window's frame, read now (wax frame), edges included.
# False when a frame is read and the point is outside it: x left of the left edge or right of the right one, y above the
# top or below the bottom; it says "not clicked: <what> at x,y is outside the window (fx fy fw fh)". With no frame read,
# or a point that is not two whole numbers, it says so and is true, so the click goes ahead as it did before the check.
inside_window() {
    local fx fy fw fh
    read -r _ fx fy fw fh <<< "$(wax frame | grep '^frame' | tail -n 1)"
    if ! [[ "${fx:-}" =~ ^-?[0-9]+$ && "${fy:-}" =~ ^-?[0-9]+$ && "${fw:-}" =~ ^[0-9]+$ && "${fh:-}" =~ ^[0-9]+$ ]]; then
        say "no frame read for the window: $1 at $2,$3 is clicked without the check"
        return 0
    fi
    if ! [[ "$2" =~ ^-?[0-9]+$ && "$3" =~ ^-?[0-9]+$ ]]; then
        say "not a point: $1 at $2,$3 is clicked without the check"
        return 0
    fi
    if [ "$2" -lt "$fx" ] || [ "$2" -gt $((fx + fw)) ] || [ "$3" -lt "$fy" ] || [ "$3" -gt $((fy + fh)) ]; then
        say "not clicked: $1 at $2,$3 is outside the window ($fx $fy $fw $fh)"
        return 1
    fi
}

# click_id <identifier>: a posted click on the centre of the window's element with that identifier, only when that
# centre lies in the window's frame (inside_window): outside it the click would land on whatever is behind the window,
# so it is not posted and click_id is false. With no frame read the click is posted as before, and the log says so.
# A missed find is tried twice more, half a second apart, before click_id says there is no such element: one read of
# the window on a busy runner has missed a field that the next read found (PR #499, "no element [form.name]").
click_id() {
    local found x y try
    for try in 1 2 3; do
        found=$(wax find "$1" | grep '^found' | tail -n 1)
        read -r _ x y _ <<< "$found"
        [ -n "${y:-}" ] && break
        [ "$try" -lt 3 ] && sleep 0.5
    done
    if [ -z "${y:-}" ]; then
        say "no element [$1] in the window"
        return 1
    fi
    inside_window "[$1]" "$x" "$y" || return 1
    say "click on [$1] at $x,$y"
    tool click "$x" "$y" > /dev/null
}

# expect_ran <check> <moment> <words>: the app's log since then names exactly that window button's action.
expect_ran() {
    local ran
    wait_log "$2" "sample window ran: " 10 > /dev/null
    sleep 1
    ran=$(applog "$2" | grep -F "sample window ran: " | sed 's/.*sample window ran: //' | tr '\n' '|' | sed 's/|$//')
    if [ -z "$ran" ]; then
        result FAIL "$1" "nothing ran (expected $3)"
    elif [ "$ran" = "$3" ]; then
        result PASS "$1" "the log says: sample window ran: $ran"
    else
        result FAIL "$1" "expected [$3], the log says: $ran"
    fi
}

############################################################ the samples
six_desks() {
    local since n t
    start_app six-desks || return
    if ! open_window; then stop_app; return; fi
    snap window

    # A desk's row is a button, so the keyboard and VoiceOver can open its strip too. A finding only.
    local role
    role=$(wax find "desk.website" | grep '^found' | tail -n 1 | awk '{ print $NF }')
    if [ "$role" = "AXButton" ]; then
        result PASS "a desk's row is a button" "desk.website is $role"
    else
        result DIFFERS "a desk's row is a button" "desk.website is ${role:-not found}"
    fi

    # A click on a desk's row (its name, not its button) opens the detail strip under it.
    if click_id "desk.website"; then
        sleep 1
        t=$(wax text "Starts with" | grep '^text' | tail -n 1)
        if [ -n "$t" ] && grep -q '^found' <<<"$(wax find "desk.website.strip")"; then
            result PASS "a click on a desk's row opens its detail strip" "website's strip is there, with Starts with"
        else
            result FAIL "a click on a desk's row opens its detail strip" "no strip found for website"
        fi
        # The row's button carries the selected trait while its details are open (look step 2). Unproven (design 15):
        # what the trait reads as through the accessibility API on each macOS version is what this records.
        t=$(wax isselected "desk.website" | grep -E '^(isselected|notfound)' | tail -n 1)
        if [ "$t" = "isselected true" ]; then
            result PASS "VoiceOver hears that a desk's details are open" "desk.website: $t"
        else
            result DIFFERS "VoiceOver hears that a desk's details are open" "desk.website: ${t:-no answer}"
        fi
        # A row whose details are closed is not selected (look step 3): false, or no attribute at all as a finding.
        t=$(wax isselected "desk.api" | grep -E '^(isselected|notfound)' | tail -n 1)
        case "$t" in
            "isselected false") result PASS "a desk row whose details are closed is not selected" "desk.api: $t" ;;
            "isselected none") result DIFFERS "a desk row whose details are closed is not selected" "desk.api: $t" ;;
            *) result FAIL "a desk row whose details are closed is not selected" "desk.api: ${t:-no answer}" ;;
        esac
        snap detail-strip
    else
        result NOT-SHOWN "a click on a desk's row opens its detail strip" "no row for website"
    fi

    # A desk's Open button runs that desk's connect, as the menu's line does.
    since=$(moment)
    if click_id "desk.api.open"; then
        expect_ran "a click on a desk's Open runs that desk" "$since" "tab connect workhorse api"
    else
        result FAIL "a click on a desk's Open runs that desk" "no Open button for api"
    fi
    sleep 1

    # Open the 2 not in a tab: one connect tab for each desk with none.
    since=$(moment)
    if click_id "button.openAllWithoutTab"; then
        expect_ran "Open the 2 not in a tab runs one connect for each" "$since" \
            "tabs connect workhorse api connect workhorse blog"
    else
        result FAIL "Open the 2 not in a tab runs one connect for each" "no such button: the sample must have it"
    fi
    sleep 1

    # Check now asks for a check, through the same path as the menu's line.
    since=$(moment)
    if click_id "button.checkNow"; then
        expect_ran "Check now asks for a check" "$since" "refresh"
    else
        result FAIL "Check now asks for a check" "no Check now button: the sample must have it"
    fi
    sleep 1
    snap after-clicks

    tab_check
    smallest_window

    # Closing the window keeps the app and its menu.
    local close cx cy
    close=$(wax close | grep '^close' | tail -n 1)
    read -r _ cx cy <<< "$close"
    if [ -z "${cy:-}" ]; then
        result NOT-SHOWN "closing the window keeps the app running" "no close button found"
        stop_app
        return
    fi
    say "click on the close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    n=$(wait_windows 0 5)
    if [ "$n" -eq 0 ]; then
        result PASS "the close button closes the window" "windows=0"
    else
        # Nothing after this would test a closed window, so the checks that follow are not shown.
        result FAIL "the close button closes the window" "windows=$n after the click"
        result NOT-SHOWN "closing the window keeps the app running" "the window did not close"
        result NOT-SHOWN "the menu still opens after the window closed" "the window did not close"
        stop_app
        return
    fi
    sleep 2
    if kill -0 "$app_pid" 2>/dev/null; then
        # Closing the window hides MacMosh (regular-app design rule 5): the detail carries app_state's line.
        t=$(app_state)
        result PASS "closing the window keeps the app running" "pid $app_pid still there; ${t:-no app line}"
    else
        result FAIL "closing the window keeps the app running" "the app ended"
        app_pid=""
        return
    fi
    if open_menu; then
        result PASS "the menu still opens after the window closed" "menu windows=$(count)"
        snap menu-after-close
        close_menu
    else
        result FAIL "the menu still opens after the window closed" "no menu window within 6 s of the click"
    fi
    stop_app
}

# The Tab check (look step 1): with keyboard navigation on (the workflow turns it on), Tab moves keyboard focus across
# the page's buttons as it does across stock buttons. Up to 40 presses of Tab (look step 3; 25 before, when the sidebar
# was one stop), reading the focused element after each; it passes once Check now, New desk… and a desk's Open have
# each had focus. Look step 3: the sidebar's rows join the ring, and "Tab moves focus through the sidebar's rows" fails
# when Workhorse, Add a Mac… and Settings are not all reached; the stop after Settings is a finding. The loop stops
# early only when all six have been seen and the stop after Settings is known. Pictures show the focus on Check now, on
# New desk… and on the sidebar's first row, for the focus ring. A press that sets off the menu-open signal fails it.
tab_check() {
    local since seen="" f id i prev="" after_settings="" shot_check="" shot_new="" shot_sidebar=""
    since=$(moment)
    for i in $(seq 1 40); do
        tool keys 48 1 150 > /dev/null
        sleep 0.3
        f=$(wax focused | grep '^focused' | tail -n 1)
        id=$(awk '{ print $2 }' <<< "$f")
        say "Tab $i: ${f:-no answer}"
        seen="$seen ${id:-?}"
        if [ "$prev" = "sidebar.settings" ] && [ -z "$after_settings" ]; then after_settings=${id:-?}; fi
        prev=$id
        if [ "$id" = "button.checkNow" ] && [ -z "$shot_check" ]; then snap focus-check-now; shot_check=1; fi
        if [ "$id" = "button.newDesk" ] && [ -z "$shot_new" ]; then snap focus-new-desk; shot_new=1; fi
        if [ "$id" = "sidebar.workhorse" ] && [ -z "$shot_sidebar" ]; then snap focus-sidebar; shot_sidebar=1; fi
        if [[ " $seen " == *" button.checkNow "* && " $seen " == *" button.newDesk "* && " $seen " == *" desk.website.open "* \
              && " $seen " == *" sidebar.workhorse "* && " $seen " == *" sidebar.addMac "* && " $seen " == *" sidebar.settings "* ]] \
           && [ -n "$after_settings" ]; then
            break
        fi
    done
    if [[ " $seen " == *" button.checkNow "* && " $seen " == *" button.newDesk "* && " $seen " == *" desk.website.open "* ]]; then
        result PASS "Tab moves focus across the page's buttons" "focus went to:$seen"
    else
        result FAIL "Tab moves focus across the page's buttons" "Check now, New desk… and website's Open not all reached; focus went to:$seen"
    fi
    if [[ " $seen " == *" sidebar.workhorse "* && " $seen " == *" sidebar.addMac "* && " $seen " == *" sidebar.settings "* ]]; then
        result PASS "Tab moves focus through the sidebar's rows" "focus went to:$seen"
    else
        result FAIL "Tab moves focus through the sidebar's rows" "Workhorse, Add a Mac… and Settings not all reached; focus went to:$seen"
    fi
    if [ "$after_settings" = "button.checkNow" ]; then
        result PASS "after the sidebar Tab goes to the page" "the stop after sidebar.settings is $after_settings"
    else
        result DIFFERS "after the sidebar Tab goes to the page" "the stop after sidebar.settings is ${after_settings:-not seen}"
    fi
    f=$(applog "$since" | grep -cE "menu opened|menu tracking")
    result "$([ "$f" -eq 0 ] && echo PASS || echo FAIL)" "Tab sets off no menu-open signal" \
        "$f 'menu opened' or 'menu tracking' line(s) since the first Tab"
}

# The window at its smallest (look step 1): asked for 600 by 300, the window's minimum keeps it at 700 points wide (its
# content is 700 by 440). A picture of it, then the window back at its default size for the steps after.
smallest_window() {
    local s f
    s=$(wax size 600 300 | grep '^size' | tail -n 1)
    sleep 1
    f=$(wax frame | grep '^frame' | tail -n 1)
    if [ "$(awk '{ print $4 }' <<< "$f")" = 700 ]; then
        result PASS "the window's smallest size is 700 wide" "asked for 600 by 300: ${s:-no answer}; ${f:-no frame}"
    else
        result DIFFERS "the window's smallest size is 700 wide" "asked for 600 by 300: ${s:-no answer}; ${f:-no frame}"
    fi
    page_fits_window "$f"
    snap minimum-size
    wax size 880 680 > /dev/null
    sleep 1
}

# page_fits_window <frame line>: at this size the sidebar's first row starts inside the window and the Desks heading
# starts no further left than the page's headline (issue #218: three desk buttons once pushed the page wider than the
# window, which cut the sidebar off at the left and hid the heading under it).
page_fits_window() {
    local wx sb hl dc
    wx=$(awk '{ print $2 }' <<< "$1")
    sb=$(box "sidebar.workhorse" | awk 'NF == 4 { print $1 }')
    hl=$(box "page.headline" | awk 'NF == 4 { print $1 }')
    # The heading has no identifier: its centre from the dump, less half the word's width (about 40 points).
    dc=$(wax dump | grep -E '^ *AXStaticText \[Desks\] at ' | head -n 1 | awk '{ print $(NF - 1) - 20 }')
    if [ -n "$wx" ] && [ -n "$sb" ] && [ "$sb" -ge "$wx" ]; then
        result PASS "at the smallest window the sidebar starts inside it" "sidebar.workhorse starts at $sb, the window at $wx"
    else
        result FAIL "at the smallest window the sidebar starts inside it" "sidebar.workhorse starts at ${sb:-?}, the window at ${wx:-?}"
    fi
    if [ -n "$hl" ] && [ -n "$dc" ] && [ "$dc" -ge $((hl - 8)) ]; then
        result PASS "at the smallest window the Desks heading lines up with the headline" "Desks starts near $dc, the headline at $hl"
    else
        result FAIL "at the smallest window the Desks heading lines up with the headline" "Desks starts near ${dc:-?}, the headline at ${hl:-?}"
    fi
}

ready_then_locked() {
    local since t
    since=$(moment)
    start_app ready-then-locked || return
    if wait_log "$since" "symbol=lock.circle" 15; then
        result PASS "the sample turns Locked" "log: menu refreshed with lock.circle"
    else
        result NOT-SHOWN "the sample turns Locked" "no lock.circle refresh"
    fi
    if ! open_window; then stop_app; return; fi
    sleep 1
    t=$(wax text "Desks before the restart" | grep '^text' | tail -n 1)
    if [ -n "$t" ]; then
        result PASS "a Locked workhorse shows its last Ready desks, greyed" "${t#text }"
    else
        result DIFFERS "a Locked workhorse shows its last Ready desks, greyed" "no 'Desks before the restart' heading"
    fi
    snap locked
    stop_app
}

two_workhorses() {
    local v
    start_app two-workhorses || return
    if ! open_window; then stop_app; return; fi
    snap first-workhorse
    if click_id "sidebar.spare"; then
        sleep 1.5
        v=$(wax value "page.headline" | grep '^value' | tail -n 1)
        if [ "${v#value }" = "Spare · Locked after a restart" ]; then
            result PASS "a click on the second workhorse shows its page" "${v#value }"
        else
            result DIFFERS "a click on the second workhorse shows its page" "headline: ${v:-none}"
        fi
        snap second-workhorse
    else
        result NOT-SHOWN "a click on the second workhorse shows its page" "no sidebar row for Spare"
    fi
    # Look step 7 (issue 200): with the window open on Spare's page, a click on Workhorse's Ready line in the menu shows
    # Workhorse's page there.
    # After the owner's look the Ready Mac's line is its name alone, so it is found as "Workhorse".
    menu_line_page "Workhorse" "Workhorse · Ready" "the Ready line shows its Mac's page in the open window" ready-line-page
    # The window closed by the person, then Spare's state line: the window opens again on Spare's page, not on
    # Workhorse's, the page it showed when it closed (Review Focus 3).
    local cx cy check="after the window was closed, the state line opens it on its Mac's page"
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if [ -n "${cy:-}" ]; then
        say "click on the close button at $cx,$cy"
        tool click "$cx" "$cy" > /dev/null
    fi
    if [ -n "${cy:-}" ] && [ "$(wait_windows 0 5)" -eq 0 ]; then
        sleep 2
        menu_line_page "Spare" "Spare · Locked after a restart" "$check" closed-state-line-page opens
    else
        result NOT-SHOWN "$check" "the window did not close"
    fi
    stop_app
    # With the window closed, a click on Spare's state line opens it on Spare's page (its own first page would be
    # Workhorse's, the first saved).
    start_app two-workhorses || return
    menu_line_page "Spare" "Spare · Locked after a restart" \
        "the state line opens the window on its Mac's page" state-line-page opens
    stop_app
}

# menu_line_page <line> <headline> <check> <step> [opens]: opens the menu, clicks its top-level line whose accessibility
# name starts <line> (since look step 7 after the owner's look, a Mac's name: its line starts with it), and checks
# that the window's page.headline then reads <headline>; with "opens", also that the click opened the window. It sets
# line_clicked_at to the moment of its click (now), empty when there was none (issue #265, state_line_order).
menu_line_page() {
    local since idx x y name n v
    line_clicked_at=""
    if ! open_menu; then
        result FAIL "$3" "no menu window within 6 s of the click on the menu-bar item"
        return 1
    fi
    read -r idx x y name <<< "$(max find top "$1" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
    if [ -z "${y:-}" ]; then
        result FAIL "$3" "no line [$1] in the menu"
        close_menu
        return 1
    fi
    since=$(moment)
    say "click on line $idx [$name] at $x,$y"
    tool click "$x" "$y" > /dev/null
    line_clicked_at=$(now)
    if [ "${5:-}" = opens ]; then
        n=$(wait_windows 1 10)
        if ! wait_log "$since" "window opened" 10 || [ "${n:-0}" -lt 1 ]; then
            result FAIL "$3" "windows=${n:-0}; 'window opened' in the log: $(applog "$since" | grep -cF "window opened")"
            snap "$4"
            return 1
        fi
    fi
    sleep 1.5
    v=$(val page.headline)
    if [ "$v" = "$2" ]; then
        result PASS "$3" "headline: $v"
    else
        result FAIL "$3" "headline: ${v:-none}"
    fi
    snap "$4"
}

# The "window-sidebar" sample (look step 3): five Macs in five states. Each sidebar row is a button read as its name
# and second line; the chosen row alone is selected; a click on a row shows its page and moves the selection; Tab then
# Space on a row shows its page too, and they set off no menu-open signal. "Tab and Space choose a Mac in the sidebar"
# started as a finding; pull request 179's first full run showed it on macOS 15 and 26, in light and dark, so it fails
# now (the plan's Decision 9).
sidebar_sample() {
    local entry id want r v missing="" rows since f i seen=""
    rows="sidebar.workhorse sidebar.attic sidebar.spare sidebar.den sidebar.loft sidebar.annex sidebar.shed sidebar.addMac"
    rows="$rows sidebar.settings"
    start_app window-sidebar || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    for entry in "workhorse|Workhorse, Ready · 6 desks" "attic|Attic, Ready · 1 desk" "spare|Spare, Locked after a restart" \
                 "den|Den, Can't reach it" "loft|Loft, Checking…" \
                 "annex|Workhorse-in-the-attic-by-the-window, Ready · 1 desk" "shed|Shed, Ready, sign-ins off" \
                 "addMac|Add a Mac…" "settings|Settings"; do
        id="sidebar.${entry%%|*}"
        want=${entry#*|}
        r=$(wax find "$id" | grep '^found' | tail -n 1 | awk '{ print $NF }')
        v=$(val "$id")
        if [ "$r" != AXButton ] || [ "$v" != "$want" ]; then missing="$missing [$id: ${r:-not found}, ${v:-nothing}]"; fi
    done
    if [ -z "$missing" ]; then
        result PASS "each sidebar row is a button with its Mac's name and second line" "all nine rows read as expected"
    else
        result FAIL "each sidebar row is a button with its Mac's name and second line" "missing or wrong:$missing"
    fi
    # shellcheck disable=SC2086 # the rows, one word each
    selected_only "the chosen Mac's row is selected, and only it" sidebar.workhorse ${rows#sidebar.workhorse }
    snap sidebar-states
    if click_id "sidebar.spare"; then
        sleep 1.5
        v=$(val "page.headline")
        result "$([ "$v" = "Spare · Locked after a restart" ] && echo PASS || echo FAIL)" "a click on a Mac's row shows its page" \
            "page.headline reads: ${v:-nothing}"
        # shellcheck disable=SC2086 # the rows, one word each
        selected_only "the clicked row is now the selected one" sidebar.spare ${rows/sidebar.spare /}
    else
        result FAIL "a click on a Mac's row shows its page" "no sidebar row for Spare"
    fi
    rest_on_title
    snap spare-chosen
    # Tab to Attic's row, then Space. No Apple page says what Space does on a plain button; the runners showed it.
    since=$(moment)
    id=""
    for i in $(seq 1 40); do
        tool keys 48 1 150 > /dev/null
        sleep 0.3
        f=$(wax focused | grep '^focused' | tail -n 1)
        id=$(awk '{ print $2 }' <<< "$f")
        seen="$seen ${id:-?}"
        [ "$id" = "sidebar.attic" ] && break
    done
    if [ "$id" = "sidebar.attic" ]; then
        tool keys 49 1 150 > /dev/null
        sleep 1.5
        v=$(val "page.headline")
        result "$([ "$v" = "Attic · Ready" ] && echo PASS || echo FAIL)" "Tab and Space choose a Mac in the sidebar" \
            "after $i presses of Tab and one of Space page.headline reads: ${v:-nothing}; focus went to:$seen"
    else
        result FAIL "Tab and Space choose a Mac in the sidebar" "Tab never reached sidebar.attic in 40 presses; focus went to:$seen"
    fi
    f=$(applog "$since" | grep -cE "menu opened|menu tracking")
    result "$([ "$f" -eq 0 ] && echo PASS || echo FAIL)" "Tab and Space set off no menu-open signal" \
        "$f 'menu opened' or 'menu tracking' line(s) since the first Tab"
    stop_app
}

# The "window-this-mac" sample (#136): the remote Mac Attic and This Mac, the Mac you sit at, both Ready; This Mac has
# the desks Den and Loft. Each check fails on a miss: the menu has This Mac's line, its sidebar row reads its name and
# second line, a click on the row shows its page, and the page lists Den and Loft. Pictures: menu (the whole screen)
# and this-mac-page.
this_mac_sample() {
    local found v check
    start_app window-this-mac || return
    check="the menu has a line for This Mac"
    if open_menu; then
        found=$(max find top "This Mac" | grep '^found' | tail -n 1)
        if [ -n "$found" ]; then
            result PASS "$check" "$found"
        else
            result FAIL "$check" "no line [This Mac] in the menu"
        fi
        snap_screen menu
        close_menu
    else
        result FAIL "$check" "no menu window within 6 s of the click on the menu-bar item"
    fi
    if ! open_window; then stop_app; return; fi
    sleep 1
    v=$(val "sidebar.@this-mac")
    result "$([ "$v" = "This Mac, Ready · 2 desks" ] && echo PASS || echo FAIL)" \
        "This Mac's sidebar row reads its name and second line" "sidebar.@this-mac reads: ${v:-nothing}"
    check="a click on This Mac's row shows its page"
    if click_id "sidebar.@this-mac"; then
        sleep 1.5
        v=$(val "page.headline")
        result "$([ "$v" = "This Mac · Ready" ] && echo PASS || echo FAIL)" "$check" "page.headline reads: ${v:-nothing}"
        expect_row "This Mac's page lists Den" Den "Den, "
        expect_row "This Mac's page lists Loft" Loft "Loft, "
    else
        result FAIL "$check" "no sidebar row for This Mac"
    fi
    rest_on_title
    snap this-mac-page
    stop_app
}

# A desk with a long folder that is kept and doesn't come back, and a desk made by hand: a picture of
# their second lines, which wrap rather than cut the facts, and of the hand-made desk's strip.
long_folder() {
    local t
    start_app long-folder || return
    if ! open_window; then stop_app; return; fi
    # The row is a button, so its texts come as one label: the name, the windows, then the second line.
    t=$(wax value "desk.website-redesign" | grep '^value' | tail -n 1)
    if [[ "$t" == *"Kept when it exits"*"Doesn't come back after a restart"* ]]; then
        result PASS "a long folder's row still shows its facts" "${t#value }"
    else
        result DIFFERS "a long folder's row still shows its facts" "the row reads: ${t:-not found}"
    fi
    # A 45-character name is cut on screen, never wrapped, and read whole.
    local long="garden-planner-for-the-allotment-by-the-river"
    t=$(val "desk.$long")
    if [[ "$t" == "$long, "* ]]; then
        result PASS "a long name's row reads the name whole" "desk.$long reads: $t"
    else
        result FAIL "a long name's row reads the name whole" "desk.$long reads: ${t:-nothing}"
    fi
    snap long-folder
    # A hand-made desk's row keeps today's sentence for VoiceOver, as its hint.
    t=$(wax help "desk.notes" | grep -E '^(help|notfound)' | tail -n 1)
    if [ "${t#help }" = "Not made with MacMosh: folder and restart not known" ]; then
        result PASS "a hand-made desk's row has today's sentence as its hint" "desk.notes: ${t#help }"
    else
        result FAIL "a hand-made desk's row has today's sentence as its hint" "desk.notes: ${t:-nothing}"
    fi
    long_folder_smallest
    if click_id "desk.notes"; then
        sleep 1
        if grep -q '^found' <<<"$(wax find "desk.notes.strip")"; then
            result PASS "a click on a hand-made desk's row opens its strip" "notes' strip is there"
        else
            result FAIL "a click on a hand-made desk's row opens its strip" "no strip found for notes"
        fi
        snap hand-made-strip
    else
        result NOT-SHOWN "a click on a hand-made desk's row opens its strip" "no row for notes"
    fi
    stop_app
}

# The long folder at the window's smallest (700 by 440): website-redesign's line, with both facts, wraps inside its
# column, so the row ends before its state cell and Open stays in the window. A picture, then the default size back.
long_folder_smallest() {
    local w s r o f
    wax size 600 300 > /dev/null
    sleep 1
    f=$(wax frame | grep '^frame' | tail -n 1)
    w=$(awk '{ print $2 + $4 }' <<< "$f")
    r=$(right "desk.website-redesign")
    s=$(box "desk.website-redesign.status" | awk 'NF == 4 { print $1 }')
    o=$(right "desk.website-redesign.open")
    if [ -n "$r" ] && [ -n "$s" ] && [ -n "$o" ] && [ "$r" -le "$s" ] && [ "$o" -le "$w" ]; then
        result PASS "at the smallest window a long folder's row ends before its state" \
            "row ends at $r, state starts at $s, Open ends at $o, window ends at $w (${f:-no frame})"
    else
        result FAIL "at the smallest window a long folder's row ends before its state" \
            "row ends at ${r:-?}, state starts at ${s:-?}, Open ends at ${o:-?}, window ends at ${w:-?} (${f:-no frame})"
    fi
    same_end "at the smallest window the long folder's state stands in the column" "website-redesign" "notes"
    page_fits_window "$f"
    snap long-folder-minimum-size
    wax size 880 680 > /dev/null
    sleep 1
}

# no_tab_opened <check> <moment>: since then the app brought a tab forward and opened none (the sample's
# stand-in opener writes one line for each).
no_tab_opened() {
    local log
    log=$(applog "$2")
    if grep -qF "sample: no tab brought forward" <<< "$log" && ! grep -qF "sample: no tab opened" <<< "$log"; then
        result PASS "$1" "the log says: sample: no tab brought forward; no 'sample: no tab opened'"
    else
        result FAIL "$1" "brought forward: $(grep -cF "sample: no tab brought forward" <<< "$log"), opened: $(grep -cF "sample: no tab opened" <<< "$log")"
    fi
}

# The opened details at the default size and at the smallest (look step 2), website's open. At the default size the
# facts sit beside the window lines. At 700 by 440 website, the sample's last row, is below the window's bottom, so the
# page is scrolled to its end with one posted scroll at its middle; the sign that moves it there is not documented, so
# the other is tried when the first did not bring the details into view. Then the facts are read under the lines and
# Remove… inside the window, a picture is taken, the page is scrolled back and the window is set to its default size,
# so the clicks that follow find the page as before.
details_beside_and_under() {
    local l f lb ft rr fx fy fw fh px py try sign="" bottom strip_bottom
    l=$(right "desk.website.lines"); f=$(box "desk.website.facts" | awk 'NF == 4 { print $1 }')
    if [ -n "$l" ] && [ -n "$f" ] && [ "$f" -ge "$l" ]; then
        result PASS "the facts sit beside the window lines" "lines end at $l, facts start at $f"
    else
        result FAIL "the facts sit beside the window lines" "lines end at ${l:-?}, facts start at ${f:-?}"
    fi
    wax size 600 300 > /dev/null
    sleep 1
    read -r _ fx fy fw fh <<< "$(wax frame | grep '^frame' | tail -n 1)"
    if [ -z "${fh:-}" ]; then
        result NOT-SHOWN "at the smallest window the opened details can be scrolled into view" "no frame for the window"
        wax size 880 680 > /dev/null
        sleep 1
        return
    fi
    bottom=$((fy + fh))
    # The page's middle: right of the sidebar (200 points) and its one-point line.
    px=$((fx + 200 + 1 + (fw - 201) / 2)); py=$((fy + fh / 2))
    say "before the scroll: the strip ends at $(box "desk.website.strip" | awk 'NF == 4 { print $2 + $4 }'), the window at $bottom"
    for try in -100 100; do
        tool scroll "$px" "$py" "$try" > /dev/null
        # The pointer leaves the page before a fact's help tag can show (look step 3: one showed in a picture).
        rest_on_title
        strip_bottom=$(box "desk.website.strip" | awk 'NF == 4 { print $2 + $4 }')
        say "scrolled $try at $px,$py: the strip ends at ${strip_bottom:-?}, the window at $bottom"
        if [ -n "$strip_bottom" ] && [ "$strip_bottom" -le "$bottom" ]; then sign=$try; break; fi
    done
    if [ -n "$sign" ]; then
        result PASS "at the smallest window the opened details can be scrolled into view" \
            "a scroll of $sign lines took the page to its end: the strip ends at $strip_bottom, the window at $bottom"
    else
        result DIFFERS "at the smallest window the opened details can be scrolled into view" \
            "after scrolls of -100 and 100 lines the strip ends at ${strip_bottom:-?}, the window at $bottom"
    fi
    lb=$(box "desk.website.lines" | awk 'NF == 4 { print $2 + $4 }'); ft=$(box "desk.website.facts" | awk 'NF == 4 { print $2 }')
    if [ -n "$lb" ] && [ -n "$ft" ] && [ "$ft" -ge "$lb" ]; then
        result PASS "below 620 points of page the facts go under the window lines" "lines end at $lb, facts start at $ft"
    else
        result FAIL "below 620 points of page the facts go under the window lines" "lines end at ${lb:-?}, facts start at ${ft:-?}"
    fi
    rr=$(right "button.remove")
    if [ -n "$rr" ] && [ "$rr" -le $((fx + fw)) ]; then
        result PASS "at the smallest window Remove… stays in the window" "Remove… ends at $rr, the window at $((fx + fw))"
    else
        result FAIL "at the smallest window Remove… stays in the window" "Remove… ends at ${rr:-?}, the window at $((fx + fw))"
    fi
    if [ -n "$sign" ]; then
        # The pointer rested on the page for the scroll, where a fact's help tag would cover the picture: the title
        # bar has none.
        rest_on_title
        snap website-windows-minimum-size
        tool scroll "$px" "$py" "$((-sign))" > /dev/null
        sleep 1
    else
        result NOT-SHOWN "the details stacked at the smallest window, in a picture" \
            "the strip was not in view: lines $(box desk.website.lines), facts $(box desk.website.facts), strip $(box desk.website.strip)"
    fi
    wax size 880 680 > /dev/null
    sleep 1
}

# The "windows" sample (issue #134): the menu's sample with window details and stand-in tab records. A desk's
# Open button goes to its tab when this Mac can find it, and a desk's details list its windows with the
# menu's words and actions. website: claude in a tab this Mac can find, zsh in one it can't, vim in none;
# notes: one window in a findable tab; api: two windows, no tab; blog: one, no tab; shop: web in two
# findable tabs, a second web in none; garden: closed.
windows_sample() {
    local since v t line missing
    start_app windows || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    v=$(wax value "desk.notes.open" | grep '^value' | tail -n 1)
    if [ "${v#value }" = "Go to" ]; then
        result PASS "a desk whose tab can be found has Go to" "desk.notes.open reads ${v#value }"
    else
        result DIFFERS "a desk whose tab can be found has Go to" "desk.notes.open reads ${v:-nothing}"
    fi
    v=$(wax value "button.openAllWithoutTab" | grep '^value' | tail -n 1)
    if [ "${v#value }" = "Open the 5 not in a tab" ]; then
        result PASS "Open the N not in a tab counts the windows with no tab" "${v#value }"
    else
        result DIFFERS "Open the N not in a tab counts the windows with no tab" "the button reads ${v:-nothing}"
    fi
    snap page

    # The row's button keeps the menu's words for its click as its help tag: a picture with the pointer
    # resting on website's Open, which opens the 1 window not in a tab. A picture only, never a failure.
    local x y
    read -r _ x y _ <<< "$(wax find "desk.website.open" | grep '^found' | tail -n 1)"
    if [ -n "${y:-}" ]; then
        say "rest the pointer on website's Open at $x,$y"
        lim 10 "$TOOL" move "$x" "$y" >> "$LOG" 2>&1
        sleep 3
        snap_screen help-tag
        lim 10 "$TOOL" move 600 500 >> "$LOG" 2>&1
        sleep 0.5
    else
        result NOT-SHOWN "the row's button has the menu's words as its help tag" "no Open button for website"
    fi

    # website's details list its three windows, each as two static texts, its name and its state (look step 2), each
    # with its own button.
    if click_id "desk.website"; then
        sleep 1
        missing=""
        local entry id want_name want_state r part
        for entry in "@1:claude:in a tab" "@2:zsh:open in another tab" "@3:vim:not in a tab"; do
            id=${entry%%:*}
            want_name=${entry#*:}
            want_state=${want_name#*:}
            want_name=${want_name%%:*}
            v=$(val "desk.website.line.$id")
            [ "$v" = "$want_name" ] || missing="$missing [line $id: ${v:-none}]"
            v=$(val "desk.website.state.$id")
            [ "$v" = "$want_state" ] || missing="$missing [state $id: ${v:-none}]"
            for part in line state; do
                r=$(wax find "desk.website.$part.$id" | grep '^found' | tail -n 1 | awk '{ print $NF }')
                [ "$r" = AXStaticText ] || missing="$missing [$part $id role: ${r:-none}]"
            done
            grep -q '^found' <<<"$(wax find "desk.website.win.$id")" || missing="$missing [button $id]"
        done
        if [ -z "$missing" ]; then
            result PASS "a desk's details list its windows" "website: claude in a tab, zsh open in another tab, vim not in a tab, each with a button"
        else
            result FAIL "a desk's details list its windows" "missing or wrong:$missing"
        fi
        v=$(wax value "desk.website.win.@1" | grep '^value' | tail -n 1)
        [ "${v#value }" = "Go to" ] || result DIFFERS "a window in a findable tab has Go to" "desk.website.win.@1 reads ${v:-nothing}"
        snap website-windows
        details_beside_and_under
    else
        result FAIL "a desk's details list its windows" "no row for website"
    fi

    # A window's button runs the menu's action for that window: vim has no tab, so a tab on it.
    since=$(moment)
    if click_id "desk.website.win.@3"; then
        expect_ran "a window's button runs that window's action (no tab)" "$since" "tab connect workhorse website --window @3"
    else
        result FAIL "a window's button runs that window's action (no tab)" "no button for vim"
    fi
    sleep 1
    # claude is in a tab this Mac can find: going to it, not a new tab.
    since=$(moment)
    if click_id "desk.website.win.@1"; then
        expect_ran "a window's button runs that window's action (its tab)" "$since" \
            "focus 5a3c9e1f7b2d4c60 connect workhorse website --window @1"
        no_tab_opened "a window in a findable tab is brought forward, no tab opened" "$since"
    else
        result FAIL "a window's button runs that window's action (its tab)" "no button for claude"
    fi
    sleep 1

    # notes' tab can be found: its Open button goes to it and opens no new tab.
    since=$(moment)
    if click_id "desk.notes.open"; then
        expect_ran "a desk's button goes to its tab when it can be found" "$since" \
            "focus 8e1f2a3b4c5d6e70 connect workhorse notes --window @7"
        no_tab_opened "a desk whose tab can be found is brought forward, no tab opened" "$since"
    else
        result FAIL "a desk's button goes to its tab when it can be found" "no Open button for notes"
    fi
    sleep 1

    # Open the 5 not in a tab: a tab on each window with none, desk by desk in the board's order.
    since=$(moment)
    if click_id "button.openAllWithoutTab"; then
        expect_ran "Open the N not in a tab opens each window with no tab" "$since" \
            "tabs connect workhorse api --window @5 connect workhorse api --window @6 connect workhorse blog --window @8 connect workhorse shop --window @10 connect workhorse website --window @3"
    else
        result FAIL "Open the N not in a tab opens each window with no tab" "no such button: the sample must have it"
    fi
    sleep 1
    snap after-clicks

    # shop's details (look step 3): web in two tabs, and a second window with the same name, which reads as the menu's
    # "web (window 1)".
    if click_id "desk.shop"; then
        sleep 1
        local l9 s9 l10 s10
        l9=$(val "desk.shop.line.@9"); s9=$(val "desk.shop.state.@9")
        l10=$(val "desk.shop.line.@10"); s10=$(val "desk.shop.state.@10")
        if [ "$l9|$s9|$l10|$s10" = "web|in 2 tabs|web (window 1)|not in a tab" ]; then
            result PASS "a window in two tabs and a repeated name read as the menu's facts" "$l9, $s9 | $l10, $s10"
        else
            result FAIL "a window in two tabs and a repeated name read as the menu's facts" \
                "@9: ${l9:-nothing}, ${s9:-nothing} | @10: ${l10:-nothing}, ${s10:-nothing}"
        fi
        rest_on_title
        snap shop-windows
    else
        result FAIL "a window in two tabs and a repeated name read as the menu's facts" "no row for shop"
    fi
    stop_app
}

# The saved list can't be read: the window says what the menu says, not Add a Mac.
unreadable_list() {
    start_app unreadable-list || return
    if ! open_window; then stop_app; return; fi
    if grep -q '^found' <<<"$(wax find "page.listProblem")" && absent_id "page.addMac"; then
        result PASS "an unreadable list shows the menu's sentence, not Add a Mac" "page.listProblem found"
    else
        result DIFFERS "an unreadable list shows the menu's sentence, not Add a Mac" \
            "$(app_down "page.listProblem not found, or page.addMac found")"
    fi
    # Look step 2: a heading, the menu's sentence and the next step (ListProblemPage; the two fixed parts proposed).
    local h p x
    h=$(val "page.listProblemHeading"); p=$(val "page.listProblem"); x=$(val "page.listProblemNext")
    if [ "$h" = "MacMosh can't list your Macs" ] && [ "$p" = "Can't read MacMosh's saved settings: workhorses.json: not JSON" ] \
        && [ "$x" = "Once the file can be read again, your Macs come back at the next check." ]; then
        result PASS "the unreadable-list page has its heading, the sentence and the next step" "$h | $p | $x"
    else
        result FAIL "the unreadable-list page has its heading, the sentence and the next step" \
            "heading: ${h:-nothing} | sentence: ${p:-nothing} | next step: ${x:-nothing}"
    fi
    snap unreadable-list
    # Settings with a list that can't be read: This Mac's terminal and the store's sentence (issue 157).
    if click_id "sidebar.settings" && wait_id "settings.none" 5; then
        result PASS "Settings with an unreadable list shows the store's sentence" "settings.none reads: $(val settings.none)"
    else
        result FAIL "Settings with an unreadable list shows the store's sentence" "no settings.none"
    fi
    expect_value "with an unreadable list Settings still has About" "settings.about.name" "MacMosh" 3
    snap unreadable-settings
    stop_app
}

no_workhorses() {
    start_app no-workhorses || return
    if ! open_window; then stop_app; return; fi
    if grep -q '^found' <<<"$(wax find "page.addMac")"; then
        result PASS "with no workhorse the Add a Mac page is shown" "page.addMac found"
    else
        result DIFFERS "with no workhorse the Add a Mac page is shown" "page.addMac not found"
    fi
    # Look step 3: the title and each setting's sentence, one text each, in today's words; Add a Mac… is the chosen row.
    local h s1 s2 f r b fx fy fw fh
    h=$(val "page.addMac"); s1=$(val "page.addMac.step.1"); s2=$(val "page.addMac.step.2")
    if [ "$h" = "Add a Mac" ] && [ "$s1" = "Remote Login, so MacMosh can reach it." ] \
        && [ "$s2" = "Screen Sharing, so you can log in to it after a restart." ]; then
        result PASS "the Add a Mac page reads its title and today's two settings" "$h | $s1 | $s2"
    else
        result FAIL "the Add a Mac page reads its title and today's two settings" \
            "title: ${h:-nothing} | 1: ${s1:-nothing} | 2: ${s2:-nothing}"
    fi
    selected_only "the chosen row is Add a Mac…" sidebar.addMac sidebar.settings
    snap add-a-mac
    # At the smallest window the button stays in the window and the art is cut to its foot.
    wax size 600 300 > /dev/null
    sleep 1
    f=$(wax frame | grep '^frame' | tail -n 1)
    r=$(box "button.menu.pair" | awk 'NF == 4 { print $1 + $3 }'); b=$(box "button.menu.pair" | awk 'NF == 4 { print $2 + $4 }')
    read -r _ fx fy fw fh <<< "$f"
    if [ -n "$r" ] && [ -n "$b" ] && [ -n "${fh:-}" ] && [ "$r" -le $((fx + fw)) ] && [ "$b" -le $((fy + fh)) ]; then
        result PASS "at the smallest window Add a Mac… stays in the window" \
            "Add a Mac… ends at $r across and $b down, the window at $((fx + fw)) and $((fy + fh))"
    else
        result FAIL "at the smallest window Add a Mac… stays in the window" \
            "Add a Mac… ends at ${r:-?} across and ${b:-?} down; ${f:-no frame}"
    fi
    rest_on_title
    snap add-a-mac-minimum-size
    wax size 880 680 > /dev/null
    sleep 1
    # Settings with no workhorse: This Mac's terminal and "No remote Macs yet…" (issue 157).
    if click_id "sidebar.settings" && wait_id "settings.none" 5; then
        result PASS "Settings with no workhorse says so" "settings.none reads: $(val settings.none)"
    else
        result FAIL "Settings with no workhorse says so" "no settings.none"
    fi
    expect_value "with no workhorse Settings still has About" "settings.about.name" "MacMosh" 3
    snap no-workhorse-settings
    stop_app
}

############################################################ the forms (step 4)
# wait_id <identifier> <seconds>: until the window (or a sheet or dialog of it) has that element.
wait_id() {
    local deadline=$((SECONDS + $2))
    while [ "$SECONDS" -lt "$deadline" ]; do
        grep -q '^found' <<<"$(wax find "$1")" && return 0
        sleep 0.5
    done
    return 1
}

# app_down [<otherwise>]: why the app started last is not up with its one MacMosh window, or <otherwise> when it is:
# its process ended (kill -0, man 2 kill: "A value of 0 ... can be used to check the validity of pid"), or it has no
# window or another count of them (issue #303).
app_down() {
    local n
    if [ -z "${app_pid:-}" ] || ! kill -0 "$app_pid" 2>/dev/null; then
        echo "the app ended (pid ${app_pid:-none})"
        return
    fi
    n=$(windows)
    case "${n:-0}" in
        1) printf '%s' "${1:-}" ;;
        0) echo "the app has no window (windows=${n:-no answer})" ;;
        *) echo "the app has $n windows, not 1" ;;
    esac
}

# gone_id <identifier> <seconds>: until it has no such element. Only windowtool's exact notfound counts, which it gives
# only when the app has its MacMosh window (windowtool.swift's guard that prints nowindow comes first). A closed window
# answers nowindow, a crashed app most likely nowindow too (unverified, no run has shown it), and no app answers noapp.
# None of them means the element closed. Nor does a notfound unless app_down then finds the app up with its one window,
# and again 0.5 s later; otherwise it keeps asking until the time is up, so one failed windows read is no FAIL
# (issue #303). A caller's FAIL row gives "$(app_down "<its own detail>")", which says which. With a third argument, an
# element's id, it reads that element's value once into gone_read, at the first exact notfound and before app_down
# and the 0.5 s wait, with nothing between, for a row that holds a state only briefly (the "Updating…" checks).
gone_read=""
gone_id() {
    local deadline=$((SECONDS + $2)) row=${3:-}
    gone_read=""
    while [ "$SECONDS" -lt "$deadline" ]; do
        if [ "$(wax find "$1" | grep -E '^(found|notfound)' | tail -n 1)" = notfound ]; then
            if [ -n "$row" ]; then gone_read=$(val "$row"); row=""; fi
            # A window that closes a moment after the sheet is no pass either: the app must still be up 0.5 s on.
            if [ -z "$(app_down)" ]; then
                sleep 0.5
                [ -z "$(app_down)" ] && return 0
            fi
        fi
        sleep 0.5
    done
    return 1
}

# absent_id <identifier>: the window has no such element now. One find and no wait, by gone_id's rule: only an exact
# notfound counts, and only when app_down then finds the app up with its one window (issue #438). One failed windows
# read is no FAIL: app_down is asked again 0.5 s on and that answer counts, as in gone_id; find is not asked again. A
# caller's FAIL row gives "$(app_down "<its own detail>")".
absent_id() {
    [ "$(wax find "$1" | grep -E '^(found|notfound)' | tail -n 1)" = notfound ] || return 1
    [ -z "$(app_down)" ] && return 0
    sleep 0.5
    [ -z "$(app_down)" ]
}

# val <identifier>: that element's text, or nothing.
val() { wax value "$1" | grep '^value' | tail -n 1 | sed 's/^value //'; }

# empty_id <identifier>: the window has that element and its text is empty. One value read, by absent_id's rule: only
# windowtool's exact "value " counts (windowtool.swift prints "value " and the element's text, so an element found
# with no text answers "value " and nothing after); val reads notfound, nowindow and noapp as empty text too, and a
# closed window or an app that quit answers one of them (issue #445). It counts only when app_down then finds the app
# up with its one window, asked again 0.5 s on, as in absent_id; value is not asked again. empty_read holds what it
# read, the text, the answer that was no value line, or "no answer" when there was none, for a caller's FAIL row, which
# gives "$(app_down "<its own detail>")".
empty_read=""
empty_id() {
    local r
    r=$(wax value "$1" | grep -E '^(value |notfound$|nowindow$|noapp$)' | head -n 1)
    empty_read=${r:-no answer}
    empty_read=${empty_read#value }
    [ "$r" = "value " ] || return 1
    [ -z "$(app_down)" ] && return 0
    sleep 0.5
    [ -z "$(app_down)" ]
}

# box <identifier>: that element's "x y w h", or nothing. right <identifier>: its right edge, or nothing.
box() { wax box "$1" | grep '^box' | tail -n 1 | sed 's/^box //'; }
right() { box "$1" | awk 'NF == 4 { print $1 + $3 }'; }

# rest_on_title: the pointer on the window's title bar, which has no help tag, before a picture.
rest_on_title() {
    local x y w
    read -r _ x y w _ <<< "$(wax frame | grep '^frame' | tail -n 1)"
    [ -n "${w:-}" ] && lim 10 "$TOOL" move "$((x + w / 2))" "$((y + 12))" >> "$LOG" 2>&1
    # A tag shown before the move fades out; one second was not always enough on macOS 26.
    sleep 2
}

# view_place <identifier> <window top> <window height>: "inside" when the element's top is at least the window's top
# plus 28 (the title bar) and its bottom at most the window's bottom, else "below", "above", or "none" with no box.
view_place() {
    local top h
    read -r _ top _ h <<< "$(box "$1")"
    if [ -z "${h:-}" ]; then echo none
    elif [ "$top" -lt $(($2 + 28)) ]; then echo above
    elif [ $((top + h)) -gt $(($2 + $3)) ]; then echo below
    else echo inside; fi
}

# into_view <identifier> (look step 4): scrolls the page until the element is inside the window (view_place), with
# posted scrolls at the page's middle (right of the sidebar, as details_beside_and_under computes it). With no box, one
# scroll of -100 lines and, if it still has none, one of 100; still none, it says so and is false. With a box below or
# above the window it scrolls toward it in steps, reading the place again 0.4 s after each: the distance in points is
# the element's bottom minus the window's bottom (below) or the window's top plus 28 minus the element's top (above),
# plus 24, and a step is that divided by 12 lines, at least 1 and at most 40, negative for below and positive for
# above. Once the place flips from below to above or back, every later step is 1 line toward it. It stops when the
# element is inside, when its box did not move after two steps in a row (the page is at its end: one posted scroll on a
# busy runner has not moved the page, and the next one did, PR #501), or after 30 scrolls in all, and
# says in one line where the element is, how many scrolls it took and the last one's lines. No check and no result: it
# is false when the element is not inside, so the check that follows fails on its own. Inside already, it costs two
# reads and no scroll.
into_view() {
    local fx fy fw fh px py place was b prev top h dist lines=0 n=0 turned=0 still=0 why=""
    read -r _ fx fy fw fh <<< "$(wax frame | grep '^frame' | tail -n 1)"
    if [ -z "${fh:-}" ]; then say "into_view [$1]: no frame for the window"; return 1; fi
    place=$(view_place "$1" "$fy" "$fh")
    [ "$place" = inside ] && return 0
    px=$((fx + 201 + (fw - 201) / 2)); py=$((fy + fh / 2))
    if [ "$place" = none ]; then
        say "into_view: no box for $1"
        for lines in -100 100; do
            tool scroll "$px" "$py" "$lines" > /dev/null
            n=$((n + 1))
            sleep 0.5
            place=$(view_place "$1" "$fy" "$fh")
            [ "$place" != none ] && break
        done
        if [ "$place" = none ]; then
            say "into_view [$1]: still no box after scrolls of -100 and 100 lines at $px,$py (window $fy+$fh)"
            return 1
        fi
    fi
    b=$(box "$1")
    while [ "$place" = below ] || [ "$place" = above ]; do
        if [ "$n" -ge 30 ]; then why="; stopped after 30 scrolls"; break; fi
        read -r _ top _ h <<< "$b"
        if [ "$turned" -eq 1 ]; then
            lines=1
        else
            if [ "$place" = below ]; then dist=$((top + h - (fy + fh) + 24)); else dist=$((fy + 28 - top + 24)); fi
            lines=$((dist / 12))
            [ "$lines" -lt 1 ] && lines=1
            [ "$lines" -gt 40 ] && lines=40
        fi
        [ "$place" = below ] && lines=$((-lines))
        tool scroll "$px" "$py" "$lines" > /dev/null
        n=$((n + 1))
        sleep 0.4
        prev=$b; was=$place
        b=$(box "$1")
        place=$(view_place "$1" "$fy" "$fh")
        if [ "$b" = "$prev" ]; then
            still=$((still + 1))
            if [ "$still" -ge 2 ]; then why="; the box did not move after two scrolls: the page is at its end"; break; fi
            continue
        fi
        still=0
        if [ "$was:$place" = below:above ] || [ "$was:$place" = above:below ]; then turned=1; fi
    done
    say "into_view [$1]: $place after $n scroll(s), the last of $lines lines at $px,$py (box $b, window $fy+$fh)$why"
    [ "$place" = inside ]
}

# selected_only <check> <chosen> <other…> (look step 3): PASS when the chosen element reads "isselected true" and every
# other "isselected false"; DIFFERS when the chosen is true and some other has no selected attribute (listed); FAIL
# otherwise.
selected_only() {
    local check=$1 chosen=$2 t v id none="" bad="" detail
    shift 2
    t=$(wax isselected "$chosen" | grep -E '^(isselected|notfound)' | tail -n 1)
    detail="$chosen: ${t:-no answer}"
    for id in "$@"; do
        v=$(wax isselected "$id" | grep -E '^(isselected|notfound)' | tail -n 1)
        detail="$detail; $id: ${v:-no answer}"
        case "$v" in
            "isselected false") ;;
            "isselected none") none="$none $id" ;;
            *) bad="$bad $id" ;;
        esac
    done
    if [ "$t" = "isselected true" ] && [ -z "$bad" ] && [ -z "$none" ]; then
        result PASS "$check" "$detail"
    elif [ "$t" = "isselected true" ] && [ -z "$bad" ]; then
        result DIFFERS "$check" "with no selected attribute:$none; $detail"
    else
        result FAIL "$check" "$detail"
    fi
}

# same_end <check> <desk> <other desk>: the two rows' buttons end within 2 points of each other, so the state cells
# after them stand in one column (look step 1), whether or not the row has an Open button.
same_end() {
    local a b
    a=$(right "desk.$2"); b=$(right "desk.$3")
    if [ -n "$a" ] && [ -n "$b" ] && [ $((a - b)) -ge -2 ] && [ $((a - b)) -le 2 ]; then
        result PASS "$1" "desk.$2 ends at $a, desk.$3 at $b"
    else
        result FAIL "$1" "desk.$2 ends at ${a:-?}, desk.$3 at ${b:-?}"
    fi
}

# clear_field <identifier>: a click in the field, then the caret to its end and every character deleted, with
# keys a text field handles itself (arrows and Delete), not the edit menu's shortcuts.
clear_field() {
    click_id "$1" || return 1
    sleep 0.4
    tool keys 124 70 5 > /dev/null
    tool keys 51 70 5 > /dev/null
}

# expect_log <check> <moment> <text>: the app's log since then has that text, exactly.
expect_log() {
    if wait_log "$2" "$3" 10 > /dev/null; then
        result PASS "$1" "the log has: $3"
    else
        result FAIL "$1" "the log has no: $3; sample ssh lines: $(applog "$2" | grep -F "sample ssh:" | sed 's/.*sample ssh: //' | tr '\n' '|')"
    fi
}

# expect_value <check> <identifier> <want> <seconds>: the element reads exactly that within the time.
expect_value() {
    local deadline=$((SECONDS + $4)) v=""
    while [ "$SECONDS" -lt "$deadline" ]; do
        if [ -z "$3" ]; then
            # An empty want is met only by a found element with no text (issue #445).
            empty_id "$2" && { result PASS "$1" "$2 reads: "; return 0; }
            v=$empty_read
        else
            v=$(val "$2")
            [ "$v" = "$3" ] && { result PASS "$1" "$2 reads: $v"; return 0; }
        fi
        sleep 0.5
    done
    v="$2 reads: ${v:-nothing} (expected: $3)"
    [ -n "$3" ] || v=$(app_down "$v")
    result FAIL "$1" "$v"
    return 1
}

# expect_line <check> <moment> <line>: one of the stand-in's desk-new lines since then is exactly that line, with
# nothing after it (expect_log only looks for the text inside a line). The log is read again each second for up to
# 10 s, not once: a single read has come back before the line was in it (PRs #485 and #497).
expect_line() {
    local lines deadline=$((SECONDS + 10))
    wait_log "$2" " desk-new " 10 > /dev/null
    while :; do
        lines=$(applog "$2" | grep -F "sample ssh: " | grep -F " desk-new " | sed 's/.*sample ssh: /sample ssh: /')
        if grep -qxF -- "$3" <<<"$lines"; then
            result PASS "$1" "the log has exactly: $3"
            return 0
        fi
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 1
    done
    result FAIL "$1" "expected exactly: $3; desk-new lines: $(printf '%s' "$lines" | tr '\n' '|')"
}

# expect_row <check> <desk> <start>: within 10 s the desk's row reads its name, its windows' names and its folder,
# starting with that text ("recipes, build logs, ").
expect_row() {
    local deadline=$((SECONDS + 10)) v=""
    while [ "$SECONDS" -lt "$deadline" ]; do
        v=$(val "desk.$2")
        if [[ "$v" == "$3"* ]]; then
            result PASS "$1" "desk.$2 reads: $v"
            return 0
        fi
        sleep 0.5
    done
    result FAIL "$1" "desk.$2 reads: ${v:-nothing} (expected it to start with: $3)"
    return 1
}

# checked <identifier>: "checked 1" when the checkbox is ticked, "checked 0" when clear, else what windowtool said.
checked() { wax checked "$1" | grep -E '^(checked|notfound)' | tail -n 1; }

# present <identifier>: true when the window has an element with that identifier now (issue #241). The answer goes to
# grep -q through a here-string, not a pipe as in wait_id, which pipefail makes a race.
present() { grep -q '^found' <<< "$(wax find "$1")"; }

# The New desk form, Rename and Remove in the window (main window design, section 8, step 4): the sample
# "window-forms" is Attic, Ready, with no projects folder saved, whose desks a stand-in ssh changes. It writes
# each call's exact remote command to the log (`sample ssh: ... run=<command>`) and answers as the script would.
forms_sample() {
    local since start v x y paste want typed deadline clip keys_since n state
    start=$(moment)
    start_app window-forms || return
    if ! open_window; then stop_app; return; fi
    sleep 2
    snap page
    # What the app's main menu holds when the window opens (debug builds log it; issue #147). A finding.
    v=$(applog "$start" | grep -F "main menu: " | sed 's/.*main menu: /main menu: /' | tr '\n' '|')
    result "$([ -n "$v" ] && echo PASS || echo NOT-SHOWN)" "the app logs its main menu when the window opens" "${v:-no 'main menu:' line}"

    # New desk… opens the form, which asks for a projects folder first.
    if ! click_id "button.newDesk" || ! wait_id "form.newDesk" 6; then
        result FAIL "New desk… opens the form" "no New desk sheet"
        snap no-form
        stop_app
        return
    fi
    result PASS "New desk… opens the form" "form.newDesk found"
    sleep 0.5
    # shellcheck disable=SC2088 # the field's own text, a tilde and all
    expect_value "with no projects folder the form offers one" "form.projectsFolder" "~/Development" 3
    # Look step 4: with no folder chosen, one line stands on Make desk's line, just before Cancel.
    local rb cb mb role
    deadline=$((SECONDS + 3))
    while v=$(val "form.make.reason"); [ "$v" != "Choose a folder first." ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    role=$(wax find "form.make.reason" | grep '^found' | tail -n 1 | awk '{ print $NF }')
    rb=$(box "form.make.reason"); cb=$(box "form.cancel"); mb=$(box "form.make")
    if [ "$v" = "Choose a folder first." ] && [ "$role" = AXStaticText ] && awk -v r="$rb" -v c="$cb" -v m="$mb" 'BEGIN {
            split(r, a, " "); split(c, b, " "); split(m, d, " ")
            if (a[4] == "" || b[4] == "" || d[4] == "") exit 1
            mid = (a[2] + a[4] / 2) - (d[2] + d[4] / 2); if (mid < 0) mid = -mid
            exit !(a[1] + a[3] <= b[1] && mid <= 4) }'; then
        result PASS "with no folder chosen the reason stands beside Make desk" "reads: $v ($role); reason $rb, Cancel $cb, Make desk $mb"
    else
        result FAIL "with no folder chosen the reason stands beside Make desk" \
            "reads: ${v:-nothing} (${role:-not found}); reason ${rb:-?}, Cancel ${cb:-?}, Make desk ${mb:-?}"
    fi
    snap new-desk-projects-folder

    # Save fills the list from the workhorse.
    since=$(moment)
    click_id "form.saveProjectsFolder"
    expect_log "Save lists the folders of the saved projects folder" "$since" \
        "run=~/.macmosh/macmosh-host folders '~/Development'"
    if wait_id "form.folder.garden-planner" 8; then
        result PASS "the folder list fills after Save" "form.folder.garden-planner found"
    else
        result FAIL "the folder list fills after Save" "no row for garden-planner"
        snap no-list
        stop_app
        return
    fi
    sleep 0.5
    snap new-desk-form

    # A click on a folder names the desk after it.
    click_id "form.folder.garden-planner"
    expect_value "a chosen folder names the desk" "form.name" "garden-planner" 3
    if gone_id "form.make.reason" 3; then
        result PASS "with a folder chosen nothing stands beside Make desk" "no form.make.reason"
    else
        result FAIL "with a folder chosen nothing stands beside Make desk" "$(app_down "form.make.reason reads: $(val form.make.reason)")"
    fi

    # The first window's line (issue 163): at script 0.12.0 its box is there and ticked at first, with no field.
    v=$(checked "form.sameAsDesk")
    result "$([ "$v" = "checked 1" ] && echo PASS || echo FAIL)" "the first window's box is there and ticked at first" "${v:-no answer}"
    if absent_id "form.firstWindowName"; then
        result PASS "ticked, the form has no field for the window's own name" "no form.firstWindowName"
    else
        result FAIL "ticked, the form has no field for the window's own name" "$(app_down "form.firstWindowName is there")"
    fi

    # A taken name is refused as it is typed, and Make desk is off.
    clear_field "form.name"
    tool type "api" > /dev/null
    sleep 0.5
    expect_value "a taken name is refused as typed" "form.name.help" "Attic already has a desk called api." 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    if [ "$v" = "enabled false" ]; then
        result PASS "Make desk is off while the name is taken" "$v"
    else
        result FAIL "Make desk is off while the name is taken" "${v:-no answer}"
    fi
    if absent_id "form.make.reason"; then
        result PASS "a taken name's reason is under its field only" "no form.make.reason"
    else
        result FAIL "a taken name's reason is under its field only" "$(app_down "form.make.reason reads: $(val form.make.reason)")"
    fi
    snap taken-name

    # A typed path that is neither full nor starts with ~ says why under the field, and Make desk stays off.
    click_id "form.path" > /dev/null
    sleep 0.4
    tool type "Development/garden" > /dev/null
    expect_value "a refused path says why under the field" "form.path.help" "Type a full path, starting with / or with ~." 3
    snap bad-path
    clear_field "form.path"
    if gone_id "form.path.help" 3; then
        result PASS "the path's line goes once the field is empty" "form.path.help gone"
    else
        result FAIL "the path's line goes once the field is empty" "$(app_down "form.path.help is still there")"
    fi

    # The name and a command typed with posted keys.
    clear_field "form.name"
    tool type "garden-planner" > /dev/null
    expect_value "a typed name reaches the field" "form.name" "garden-planner" 3
    clear_field "form.command"
    tool type "claude --continue" > /dev/null
    expect_value "a typed command reaches the field" "form.command" "claude --continue" 3

    # A new name can't start with a dash (issue #147): the line under the field says so, and Make desk is off.
    clear_field "form.name"
    tool type "--old" > /dev/null
    expect_value "a name that starts with a dash is refused as typed" "form.name.help" "A desk name can't start with -." 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Make desk is off while the name starts with a dash" "${v:-no answer}"
    snap dash-name
    clear_field "form.name"
    tool type "garden-planner" > /dev/null
    expect_value "the typed name is back to garden-planner" "form.name" "garden-planner" 3

    # The window's editing keys (issue #147): Command-V, then Command-A and Command-C, Command-X, Command-Z and
    # Shift-Command-Z in the command field, and Command-W with the form open.
    # Each fails the job. None of these key presses may set off the menu-open signal.
    # shellcheck disable=SC2016 # the text as typed, $HOME and all
    paste='claude --continue "fix it" $HOME; ls'
    keys_since=$(moment)
    printf '%s' "$paste" | pbcopy
    # The clipboard is read back first, so an empty field after Command-V means the paste did not land, not that
    # there was nothing to paste.
    clip=$(pbpaste)
    if [ "$clip" != "$paste" ]; then
        result NOT-SHOWN "Command-V pastes into the command field" "the clipboard was not set (pbpaste reads: ${clip:-nothing})"
    else
        say "pbpaste reads back the text pbcopy was given"
        clear_field "form.command"
        tool chord v cmd > /dev/null
        sleep 0.8
        v=$(val "form.command")
        if [ "$v" = "$paste" ]; then
            result PASS "Command-V pastes into the command field" "the clipboard held the text, and the field reads back: $v"
        else
            result FAIL "Command-V pastes into the command field" "the clipboard held the text (pbpaste), and after Command-V the field reads: ${v:-nothing}"
        fi
    fi
    # The whole screen with the window in front shows MacMosh's Dock icon and its menu bar: full_screen_bars says how
    # it is read, and that it reads only, so nothing it does is expected to land in the stretch read from keys_since.
    full_screen_bars
    if [ "$(val "form.command")" != "$paste" ]; then
        clear_field "form.command"
        tool type "$paste" > /dev/null
        sleep 0.5
    fi

    # Command-A then Command-C puts the field's text on the clipboard.
    printf '%s' "not the field" | pbcopy
    click_id "form.command" > /dev/null
    sleep 0.4
    tool chord a cmd > /dev/null
    sleep 0.3
    tool chord c cmd > /dev/null
    sleep 0.6
    clip=$(pbpaste)
    if [ "$clip" = "$paste" ]; then
        result PASS "Command-A then Command-C copies the field's text" "pbpaste reads: $clip"
    else
        result FAIL "Command-A then Command-C copies the field's text" "pbpaste reads: ${clip:-nothing} (the field: $(val "form.command"))"
    fi

    # Command-X empties the field and fills the clipboard.
    printf '%s' "not the field" | pbcopy
    tool chord a cmd > /dev/null
    sleep 0.3
    tool chord x cmd > /dev/null
    sleep 0.6
    clip=$(pbpaste)
    if empty_id "form.command" && [ "$clip" = "$paste" ]; then
        result PASS "Command-X cuts the field's text" "the field is empty, pbpaste reads: $clip"
    else
        result FAIL "Command-X cuts the field's text" \
            "$(app_down "the field reads: ${empty_read:-nothing}; pbpaste reads: ${clip:-nothing}")"
    fi
    snap after-cut

    # Command-Z brings the text back, and Shift-Command-Z cuts it again. Each is tried only from the state the key
    # before it left, so neither passes when nothing happened: without the cut, Command-Z is not shown.
    if [ -n "$(val "form.command")" ]; then
        result NOT-SHOWN "Command-Z undoes the cut" "the cut did not happen, so there is nothing to undo"
    else
        tool chord z cmd > /dev/null
        sleep 0.6
        v=$(val "form.command")
        if [ "$v" = "$paste" ]; then
            result PASS "Command-Z undoes the cut" "the field reads: $v"
        else
            result FAIL "Command-Z undoes the cut" "the field reads: ${v:-nothing}"
        fi
    fi
    if [ "$(val "form.command")" != "$paste" ]; then
        result NOT-SHOWN "Shift-Command-Z redoes the cut" "the field does not hold the undone text, so there is nothing to redo"
    else
        tool chord z shiftcmd > /dev/null
        sleep 0.6
        if empty_id "form.command"; then
            result PASS "Shift-Command-Z redoes the cut" "the field is empty"
        else
            result FAIL "Shift-Command-Z redoes the cut" "$(app_down "the field reads: ${empty_read:-nothing}")"
        fi
    fi

    # Command-W with the form open closes nothing: neither the form nor the window (issue #147). This row means
    # something only when "Command-W closes the window" passes in the same run (window_keys), and so does the one
    # with the menu open.
    tool chord w cmd > /dev/null
    sleep 1.5
    n=$(windows)
    if [ "${n:-0}" -eq 1 ] && grep -q '^found' <<<"$(wax find "form.newDesk")"; then
        result PASS "Command-W with the form open closes nothing" "windows=1, form.newDesk still there (read with: Command-W closes the window)"
    else
        result FAIL "Command-W with the form open closes nothing" "windows=${n:-?}; form.newDesk: $(wax find "form.newDesk" | head -n 1)"
    fi

    # The key presses set off no menu-open signal: no "menu opened" and no "menu tracking" line since the first.
    v=$(applog "$keys_since" | grep -cE "menu opened|menu tracking")
    if [ "$v" -eq 0 ]; then
        result PASS "the editing keys set off no menu-open signal" "no 'menu opened' or 'menu tracking' line"
    else
        result FAIL "the editing keys set off no menu-open signal" "$v line(s): $(applog "$keys_since" | grep -E "menu opened|menu tracking" | sed 's/.*menu/menu/' | tr '\n' '|')"
    fi

    # File > Close with the form open closes nothing (regular-app design rule 5; Review Focus 3). It comes after the
    # check above and outside the stretch that check reads from keys_since, because a click in MacMosh's menu bar
    # writes a menu tracking: object=mainMenu line (regular-app design [S31]); no menu opened may come (rule 17). That
    # line is also the proof the File menu opened: without it a PASS is a DIFFERS, as in ra_menu_bar. Apple's pages read
    # for the design do not say whether System Events gives a regular app's menu-bar places when it is not in front
    # (regular-app design risk 20), so a click on the title bar and active=true come first, as in ra_launch. The
    # menu-layer windows are not counted while MacMosh's File menu may be open. When Close is not found, and after a
    # click on Close, a click on the title bar closes the menu should it still be open; Escape would cancel the form if
    # the menu had not opened or had closed. That a click outside an open menu closes it is what the drive relies on;
    # Apple's pages read for the design do not state it. The Close row is now greyed out while a form is open
    # (AppCommands' CloseButton), and the check reads the same result: a click on a greyed-out row closes nothing. A
    # picture of the open File menu (file-menu-form-open) shows the row; it does not change the verdict.
    local fc="File > Close with the form open closes nothing" front_state word fx fy item ix iy form log opened mm lines
    since=$(moment)
    if ! title_click || ! front_state=$(wait_state active=true 5); then
        result NOT-SHOWN "$fc" "MacMosh did not come to the front within 5 s of a click on its title bar: ${front_state:-no title bar found}; windows=$(windows)"
    else
        item=$(max appbar File | grep -E '^(appbar|notfound)' | tail -n 1)
        read -r word fx fy <<< "$item"
        if [ "$word" != appbar ] || [ -z "${fy:-}" ]; then
            result FAIL "$fc" "no File in MacMosh's menu bar: max appbar File read: ${item:-nothing}; $(bars_now)"
        else
            say "open MacMosh's File menu: click at $fx,$fy"
            tool click "$fx" "$fy" > /dev/null
            sleep 1
            snap_screen file-menu-form-open
            item=$(max appitem File "Close" | grep -E '^(found|notfound)' | tail -n 1)
            read -r word ix iy _ <<< "$item"
            if [ "$word" != found ] || [ -z "${iy:-}" ]; then
                title_click
                result FAIL "$fc" "no Close row in the open File menu: max appitem File Close read: ${item:-nothing}"
            else
                say "click on Close at $ix,$iy"
                tool click "$ix" "$iy" > /dev/null
                # Up to 2 s for the window or the form to go; it leaves at once if either does.
                deadline=$((SECONDS + 2))
                while :; do
                    n=$(windows)
                    form=$(wax find "form.newDesk" | grep -E '^(found|notfound)' | tail -n 1)
                    { [ "$n" != 1 ] || [ "${form%% *}" != found ]; } && break
                    [ "$SECONDS" -ge "$deadline" ] && break
                    sleep 0.5
                done
                state=$(app_state)
                title_click
                log=$(applog "$since")
                opened=$(grep -cF "menu opened" <<< "$log")
                mm=$(grep -cF "menu tracking: object=mainMenu" <<< "$log")
                v="windows=${n:-?}; form.newDesk: ${form:-no answer}; ${state:-no app line}; since the click on the title bar: $opened menu opened, $mm menu tracking: object=mainMenu"
                if [ "$n" = 1 ] && [ "${form%% *}" = found ] && [ "$opened" -eq 0 ] && [ "$mm" -eq 0 ]; then
                    result DIFFERS "$fc" "no menu tracking: object=mainMenu line was seen, so the File menu may not have opened and Close may not have been clicked; $v"
                elif [ "$n" = 1 ] && [ "${form%% *}" = found ] && [ "$opened" -eq 0 ]; then
                    result PASS "$fc" "$v"
                else
                    lines=$(grep -E "menu opened|menu tracking" <<< "$log" | sed 's/.*menu /menu /' | tr '\n' '|')
                    result FAIL "$fc" "$v${lines:+; the lines: $lines}"
                fi
            fi
        fi
    fi

    if [ "$(val "form.command")" != "$paste" ]; then
        clear_field "form.command"
        tool type "$paste" > /dev/null
        sleep 0.5
    fi
    typed=$(val "form.command")
    [ "$typed" = "$paste" ] || result DIFFERS "the command with quotes, \$ and ; is in the field" "it reads: ${typed:-nothing}"
    snap new-desk-filled

    # Return presses Make desk: one ssh call with the command as one argument, exactly as typed.
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    sleep 0.6
    v=$(val "form.make")
    if [ "$v" = "Making…" ]; then
        result PASS "the button says Making… while the desk is made" "form.make reads: $v"
    else
        result DIFFERS "the button says Making… while the desk is made" "form.make reads: ${v:-nothing}"
    fi
    snap making
    # The box is ticked, so the first window gets the desk's name (issue 163).
    want="sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new garden-planner '~/Development/garden-planner' --reopen --window-name garden-planner --command '$paste'"
    # The row is read before the log, which can take longer to read than the sample's 0.8-second check.
    if gone_id "form.newDesk" 6 desk.garden-planner.status; then
        result PASS "the form closes once the desk is made" "form.newDesk gone"
    else
        result FAIL "the form closes once the desk is made" "$(app_down "the sheet is still there")"
    fi
    v=$gone_read
    result "$([ "$v" = "Updating…" ] && echo PASS || echo DIFFERS)" "the new desk's row says Updating… until the check lands" "it reads: ${v:-nothing}"
    snap updating
    same_end "a new desk's state stands in the column while it has no Open" "garden-planner" "api"
    expect_log "Make desk sends the exact arguments" "$since" "$want"
    expect_log "Make desk writes its log line" "$since" "window action: newDesk ok"
    expect_value "the page says what happened" "page.result" "Created the desk garden-planner on Attic." 10
    v=$(val "desk.garden-planner.status")
    deadline=$((SECONDS + 8))
    while [ "$v" = "Updating…" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; v=$(val "desk.garden-planner.status"); done
    if [ "$v" = "No tab" ]; then
        result PASS "once the check lands the new desk's row is the check's" "desk.garden-planner.status reads: $v"
    else
        result FAIL "once the check lands the new desk's row is the check's" "desk.garden-planner.status reads: ${v:-nothing}"
    fi
    expect_log "Open it in a tab now runs the menu's open for the new desk" "$since" "menu action: tab connect (window)"
    expect_row "ticked, the new desk's first window has the desk's name" "garden-planner" "garden-planner, garden-planner, "
    sleep 2
    snap after-new-desk

    # Rename… on api: the field holds the old name; a new one is sent as typed.
    click_id "desk.api" > /dev/null
    sleep 1
    if click_id "button.rename" && wait_id "form.rename" 6; then
        expect_value "Rename's field holds the old name" "form.newName" "api" 3
        snap rename
        clear_field "form.newName"
        tool type "api-v2" > /dev/null
        sleep 0.5
        snap rename-filled
        # Issue #327: Command-comma with the form open shows Settings behind it; once renamed, the window shows
        # Attic's page again. NOT-SHOWN when Settings never showed. A click in the field gives it the keys back.
        local asked rc="after Rename the window shows its Mac's page again"
        tool chord , cmd > /dev/null
        deadline=$((SECONDS + 3))
        while asked=$(wax isselected sidebar.settings | grep -E '^(isselected|notfound)' | tail -n 1)
              [ "$asked" != "isselected true" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
        snap rename-settings-behind
        click_id "form.newName" > /dev/null
        sleep 0.4
        since=$(moment)
        tool keys 36 1 100 > /dev/null
        expect_log "Rename sends the exact arguments" "$since" \
            "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-rename api api-v2"
        expect_log "Rename writes its log line" "$since" "window action: rename ok"
        if gone_id "form.rename" 6; then
            result PASS "the Rename form closes once renamed" "form.rename gone"
        else
            result FAIL "the Rename form closes once renamed" "$(app_down "the sheet is still there")"
        fi
        if [ "$asked" = "isselected true" ]; then
            selected_only "$rc" sidebar.attic sidebar.settings sidebar.addMac
        else
            result NOT-SHOWN "$rc" "Command-comma with the form open did not show Settings: sidebar.settings ${asked:-no answer}"
        fi
        expect_value "the page says what Rename did" "page.result" "Renamed api to api-v2 on Attic." 10
        if gone_id "desk.api" 8 && wait_id "desk.api-v2" 2; then
            result PASS "after the check the row has the new name only" "desk.api gone, desk.api-v2 there"
        else
            result FAIL "after the check the row has the new name only" "$(app_down "desk.api still there, or no desk.api-v2")"
        fi
        sleep 2
        snap after-rename
    else
        result FAIL "Rename… opens its form" "no Rename button or form for api"
    fi

    # Remove… on website: the terminal's sentence, a destructive Remove website and Cancel.
    click_id "desk.website" > /dev/null
    sleep 1
    if click_id "button.remove"; then
        sleep 1.5
        v=$(wax text "This removes the desk website" | grep '^text' | tail -n 1 | sed 's/^text //')
        if [ "$v" = "This removes the desk website and closes its 3 windows (claude, zsh, vim), with whatever is running in them." ]; then
            result PASS "Remove asks with the terminal's sentence" "$v"
        else
            result FAIL "Remove asks with the terminal's sentence" "the dialog reads: ${v:-nothing}"
        fi
        snap remove
        snap_screen remove-screen
        read -r _ x y _ <<< "$(wax button "Remove website" | grep '^found' | tail -n 1)"
        if [ -n "${y:-}" ]; then
            since=$(moment)
            say "click on [Remove website] at $x,$y"
            tool click "$x" "$y" > /dev/null
            expect_log "Remove sends the exact arguments" "$since" \
                "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-remove website --kill"
            expect_log "Remove writes its log line" "$since" "window action: remove ok"
            expect_value "the page says what Remove did" "page.result" "Removed the desk website from Attic." 10
            if gone_id "desk.website" 8; then
                result PASS "after the check the removed desk's row is gone" "desk.website gone"
            else
                result FAIL "after the check the removed desk's row is gone" "$(app_down "desk.website still there")"
            fi
            sleep 2
            snap after-remove
        else
            result FAIL "Remove asks with the terminal's sentence" "no Remove website button"
        fi
    else
        result FAIL "Remove… opens its confirmation" "no Remove button for website"
    fi

    # After Rename and Remove, so the two desks it makes don't push website's strip under the Dock (issue 163).
    first_window_forms

    # The sheets and the dialog are no menu: the menu-open signal never came (design, section 7.2). A finding.
    v=$(applog "$start" | grep -cF "menu opened")
    if [ "$v" -eq 1 ]; then
        result PASS "the forms set off no menu-open signal" "one 'menu opened': the menu's own, for Open MacMosh"
    else
        result DIFFERS "the forms set off no menu-open signal" "'menu opened' lines: $v (one is the menu's own)"
    fi
    stop_app
}

# The first window's line of the New desk form (issue 163), in the "window-forms" sample after garden-planner was
# made with the box ticked, and after Rename and Remove: the form again on recipes, cleared and empty, with a bad name and with a name of its own,
# each pictured; Make desk with that name; then a desk with the box clear and the field empty. The stand-in names the
# window as the script would, and the row shows its name after the check.
first_window_forms() {
    local since v help="Left empty, the window is named after the program running in it."
    if ! click_id "button.newDesk" || ! wait_id "form.folder.recipes" 8; then
        result FAIL "New desk… opens the form again with its folders" "no form, or no row for recipes"
        snap no-form-again
        return
    fi
    sleep 0.5
    click_id "form.folder.recipes"
    expect_value "a chosen folder names the second desk" "form.name" "recipes" 3
    # The command field holds the last command sent; emptied, so these desks start a plain shell.
    clear_field "form.command"
    v=$(checked "form.sameAsDesk")
    result "$([ "$v" = "checked 1" ] && echo PASS || echo FAIL)" "a new form has the box ticked again" "${v:-no answer}"
    snap first-window-ticked

    # Clear: the field and its grey line show, and Make desk stays on.
    click_id "form.sameAsDesk"
    if ! wait_id "form.firstWindowName" 3; then
        result FAIL "clearing the box shows the field for the window's own name" "no form.firstWindowName; the box: $(checked "form.sameAsDesk")"
        snap no-window-field
        tool keys 53 1 100 > /dev/null
        return
    fi
    result PASS "clearing the box shows the field for the window's own name" "form.firstWindowName found; the box: $(checked "form.sameAsDesk")"
    expect_value "clear and empty, the line says tmux names the window" "form.firstWindowName.help" "$help" 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled true" ] && echo PASS || echo FAIL)" "Make desk is on with the box clear and the field empty" "${v:-no answer}"
    snap first-window-clear-empty

    # A name that breaks the rule: the rule's sentence, and Make desk is off.
    click_id "form.firstWindowName" > /dev/null
    sleep 0.4
    tool type "a#b" > /dev/null
    expect_value "a bad window name shows the rule's sentence" "form.firstWindowName.help" \
        "A window name uses letters, digits, spaces, -, _ and full stops only." 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Make desk is off while the window's name is bad" "${v:-no answer}"
    snap first-window-bad-name

    # A name of its own, with a space.
    clear_field "form.firstWindowName"
    tool type "build logs" > /dev/null
    expect_value "a window name with a space reaches the field" "form.firstWindowName" "build logs" 3
    expect_value "a good window name brings the grey line back" "form.firstWindowName.help" "$help" 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled true" ] && echo PASS || echo FAIL)" "Make desk is on with a window name of its own" "${v:-no answer}"
    snap first-window-named
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    expect_line "Make desk sends the window's own name" "$since" \
        "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new recipes '~/Development/recipes' --reopen --window-name 'build logs'"
    if gone_id "form.newDesk" 6; then
        result PASS "the form closes once recipes is made" "form.newDesk gone"
    else
        result FAIL "the form closes once recipes is made" "$(app_down "the sheet is still there")"
        snap form-stays
        tool keys 53 1 100 > /dev/null
        return
    fi
    expect_value "the result line is unchanged with a window name" "page.result" "Created the desk recipes on Attic." 10
    expect_row "after the check the new desk's row shows the window's own name" "recipes" "recipes, build logs, "
    sleep 1
    snap after-named-window

    # Clear and empty: nothing about the window is sent, and tmux names it after its program.
    if ! click_id "button.newDesk" || ! wait_id "form.newDesk" 6; then
        result FAIL "New desk… opens the form a third time" "no form"
        return
    fi
    sleep 1
    click_id "form.path" > /dev/null
    sleep 0.4
    # shellcheck disable=SC2088 # the text typed into the field, a tilde and all
    tool type "~/Development/shop" > /dev/null
    expect_value "a typed path names the third desk" "form.name" "shop" 3
    click_id "form.sameAsDesk"
    wait_id "form.firstWindowName" 3 || true
    v=$(checked "form.sameAsDesk")
    result "$([ "$v" = "checked 0" ] && echo PASS || echo FAIL)" "the box is clear for the third desk" "${v:-no answer}"
    snap first-window-clear-before-make
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    expect_line "clear and empty, Make desk sends nothing about the window" "$since" \
        "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new shop '~/Development/shop' --reopen"
    gone_id "form.newDesk" 6 || tool keys 53 1 100 > /dev/null
    expect_row "after the check the window is named after its program" "shop" "shop, zsh, "
    sleep 1
    snap after-unnamed-window
}

# The "window-forms-0.11" sample (issue 163): the forms sample with a workhorse script older than 0.12.0. Its New desk
# form has no first-window line, and Make desk sends nothing about the window; the stand-in refuses --window-name as
# a 0.11.0 script does.
forms_older_script() {
    local since v
    start_app window-forms-0.11 || return
    if ! open_window; then stop_app; return; fi
    sleep 2
    if ! click_id "button.newDesk" || ! wait_id "form.newDesk" 6; then
        result FAIL "New desk… opens the form with an older script" "no New desk sheet"
        snap no-form
        stop_app
        return
    fi
    sleep 1
    click_id "form.path" > /dev/null
    sleep 0.4
    # shellcheck disable=SC2088 # the text typed into the field, a tilde and all
    tool type "~/Development/shop" > /dev/null
    expect_value "a typed path names the desk" "form.name" "shop" 3
    if absent_id "form.sameAsDesk" && absent_id "form.firstWindowName"; then
        result PASS "with an older script the form has no first-window line" "no form.sameAsDesk, no form.firstWindowName"
    else
        result FAIL "with an older script the form has no first-window line" \
            "$(app_down "form.sameAsDesk: $(checked "form.sameAsDesk"), or form.firstWindowName is there")"
    fi
    snap older-script-form
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    expect_line "with an older script Make desk sends nothing about the window" "$since" \
        "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new shop '~/Development/shop' --reopen"
    expect_value "the older script makes the desk" "page.result" "Created the desk shop on Attic." 10
    expect_row "with an older script tmux names the window" "shop" "shop, zsh, "
    sleep 1
    snap older-script-after
    # Look step 4: Escape still closes the sheet with Cancel in the look's style, and sends nothing.
    if click_id "button.newDesk" && wait_id "form.newDesk" 6; then
        since=$(moment)
        tool keys 53 1 100 > /dev/null
        if gone_id "form.newDesk" 3; then
            sleep 1
            v=$(applog "$since" | grep -cF " desk-new ")
            result "$([ "$v" -eq 0 ] && echo PASS || echo FAIL)" "Escape closes the New desk sheet and sends nothing" \
                "the sheet closed; $v desk-new line(s) since Escape"
        else
            result FAIL "Escape closes the New desk sheet and sends nothing" "$(app_down "form.newDesk is still there 3 s after Escape")"
        fi
    else
        result FAIL "Escape closes the New desk sheet and sends nothing" "New desk… did not open the sheet again"
    fi
    stop_app
}

# no_messages <check> [<identifier>...]: none of those message lines, by default the form's four, is on the sheet (a
# message shows only while something is wrong, under the field it is about). RepositoryDeskSheet draws no line while
# there is no message, so each must be absent by absent_id or, should one be drawn empty, empty by empty_id (#445).
no_messages() {
    local check=$1 id wrong=""
    shift
    [ "$#" -gt 0 ] || set -- form.repository.address.message form.repository.mac.message \
        form.repository.folder.message form.repository.name.message
    for id in "$@"; do
        absent_id "$id" || empty_id "$id" || wrong="$wrong [$id: ${empty_read:-nothing}]"
    done
    if [ -z "$wrong" ]; then
        result PASS "$check" "the message lines read: nothing"
    else
        result FAIL "$check" "$(app_down "the message lines read:$wrong")"
    fi
}

# Clone Repository (issue #218), the "window-repository" sample: Attic (Ready, script 0.14.0, ~/Development), Den (Ready,
# script 0.13.0) and Spare (Locked after a restart). It fails when Attic's page has no Clone Repository… button or the
# button does not open the form, the form does not start with Attic in the Mac pop-up or shows a message while nothing is
# wrong, a pasted address does not fill Folder and Name, an address with a token is not refused with its short sentence
# under Repository or leaves Clone on, a folder that is there does not show its short sentence under Folder, Clone does
# not send exactly the clone's arguments to Attic, the form does not close, or the page does not say what happened. How a
# picture looks never fails it. The seven pictures: page, repository-empty, repository-filled, repository-refused,
# repository-exists, repository-made and, in smallest_window, minimum-size. The pop-up is not opened here: an opened
# pop-up logs a menu signal and nothing in this drive can tell an open menu from a closed sheet (an Escape would close
# the sheet), so which Macs are disabled in it, and their words, are pinned by the unit tests and not driven.
repository_sample() {
    local since v started
    started=$(moment)
    start_app window-repository || return
    if ! open_window; then stop_app; return; fi
    sleep 2
    click_id "sidebar.attic" > /dev/null
    sleep 1
    snap page
    if ! click_id "button.newDeskFromRepository" || ! wait_id "form.repository" 6; then
        result FAIL "Clone Repository… opens its form" "no form.repository sheet"
        snap no-form
        stop_app
        return
    fi
    result PASS "Clone Repository… opens its form" "form.repository found"
    sleep 1
    snap repository-empty
    no_messages "an empty form shows no message"
    v=$(val "form.repository.mac")
    result "$([ "$v" = Attic ] && echo PASS || echo FAIL)" "the Mac pop-up starts with the page's Mac" "form.repository.mac reads: ${v:-no answer}"
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Clone is off while the address is empty" "form.make: ${v:-no answer}"

    click_id "form.repository.address" > /dev/null
    sleep 0.4
    tool type "git@example.com:alex/garden.git" > /dev/null
    # shellcheck disable=SC2088 # the field's own text, a tilde and all
    expect_value "a pasted address fills Folder" "form.repository.folder" "~/Development/garden" 3
    expect_value "a pasted address fills Name" "form.repository.name" "garden" 3
    no_messages "a form that can be sent shows no message"
    snap repository-filled

    clear_field "form.repository.address"
    tool type "https://alex:token@example.com/alex/garden.git" > /dev/null
    expect_value "an address with a token is refused with its short sentence" "form.repository.address.message" \
        "Remove the password from the address." 3
    v=$(wax enabled "form.make" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Clone is off while the address is refused" "form.make: ${v:-no answer}"
    no_messages "a refused address leaves the folder and the name without a message" form.repository.folder.message form.repository.name.message
    snap repository-refused

    clear_field "form.repository.address"
    tool type "git@example.com:alex/garden.git" > /dev/null
    # Folder deleted one key at a time stays empty under the keys and then holds exactly what is typed (the first
    # run, when an emptied field filled again at once, sent '~/Develo~/Development/recipes').
    clear_field "form.repository.folder"
    expect_value "Folder deleted key by key stays empty" "form.repository.folder" "" 3
    # shellcheck disable=SC2088 # the text typed into the field, a tilde and all
    tool type "~/Development/recipes" > /dev/null
    # shellcheck disable=SC2088 # the field's own text, a tilde and all
    expect_value "Folder holds exactly what was typed after deleting" "form.repository.folder" "~/Development/recipes" 3
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    expect_value "a folder that is there shows its short sentence under Folder" "form.repository.folder.message" \
        "That folder already exists." 10
    snap repository-exists

    # Cleared, Folder follows the address again at the next change of the address: the address's last letter
    # deleted and typed again.
    clear_field "form.repository.folder"
    click_id "form.repository.address" > /dev/null
    sleep 0.4
    tool keys 124 70 5 > /dev/null
    tool keys 51 1 100 > /dev/null
    tool type "t" > /dev/null
    # shellcheck disable=SC2088 # the field's own text, a tilde and all
    expect_value "a cleared Folder follows the address again at its next change" "form.repository.folder" "~/Development/garden" 3
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    sleep 0.5
    v=$(val "form.make")
    result "$([ "$v" = "Cloning…" ] && echo PASS || echo DIFFERS)" "the Clone button says Cloning… while the desk is made" "form.make reads: ${v:-nothing}"
    snap repository-making
    expect_line "Clone sends the exact arguments" "$since" \
        "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new garden '~/Development/garden' --reopen --window-name garden --clone git@example.com:alex/garden.git"
    if gone_id "form.repository" 8 desk.garden.status; then
        result PASS "the form closes once the desk is made" "form.repository gone"
    else
        result FAIL "the form closes once the desk is made" "$(app_down "the sheet is still there")"
    fi
    v=$gone_read
    result "$([ "$v" = "Updating…" ] && echo PASS || echo DIFFERS)" "the new desk's row says Updating… until the check lands" "it reads: ${v:-nothing}"
    expect_value "the page says the desk was made and the clone runs in it" "page.result" \
        "Created the desk garden on Attic. The clone is running in it." 10
    expect_log "Clone writes its log line" "$since" "window action: newDeskFromRepository ok"
    # Every app line since the sample started, less the debug stand-in's "sample ssh:" lines (design section 10).
    v=$(applog "$started" | grep -vF "sample ssh:" | grep -cF "example.com")
    result "$([ "$v" -eq 0 ] && echo PASS || echo FAIL)" "the app's own log lines never hold the address" "$v line(s) with it"
    sleep 1
    snap repository-made
    stop_app
}

# file_close_hides (regular-app design rule 5 and 3.4; the fix wave's S1): with nothing open on the window, File > Close
# in MacMosh's menu bar closes the window and hides MacMosh, which keeps running. The steps are those of forms_sample's
# "File > Close with the form open closes nothing": a click on the title bar and active=true first (NOT-SHOWN otherwise),
# File clicked in MacMosh's menu bar (NOT-SHOWN when it is not there), then its Close row (NOT-SHOWN when the open menu
# has none, after a click on the title bar closes the menu). After the click on Close, PASS only with windows=0, the
# app's state saying hidden=true and the process alive: wait_windows reads an empty answer as 0, so the count alone is
# not enough. FAIL otherwise. A click that leaves the window open (a greyed-out row, or a missed one) may leave the File
# menu open, so a click on the title bar closes it before anything else is read or clicked.
file_close_hides() {
    local c="File > Close closes the window and hides MacMosh" since front_state item word fx fy n state miss="" log
    since=$(moment)
    if ! title_click || ! front_state=$(wait_state active=true 5); then
        result NOT-SHOWN "$c" "MacMosh did not come to the front within 5 s of a click on its title bar: ${front_state:-no title bar found}; windows=$(windows)"
        return 0
    fi
    item=$(max appbar File | grep -E '^(appbar|notfound)' | tail -n 1)
    read -r word fx fy <<< "$item"
    if [ "$word" != appbar ] || [ -z "${fy:-}" ]; then
        result NOT-SHOWN "$c" "no File in MacMosh's menu bar: max appbar File read: ${item:-nothing}; $(bars_now)"
        return 0
    fi
    say "open MacMosh's File menu: click at $fx,$fy"
    tool click "$fx" "$fy" > /dev/null
    sleep 1
    item=$(max appitem File "Close" | grep -E '^(found|notfound)' | tail -n 1)
    read -r word fx fy _ <<< "$item"
    if [ "$word" != found ] || [ -z "${fy:-}" ]; then
        title_click
        result NOT-SHOWN "$c" "no Close row in the open File menu: max appitem File Close read: ${item:-nothing}"
        return 0
    fi
    say "click on Close at $fx,$fy"
    tool click "$fx" "$fy" > /dev/null
    n=$(wait_windows 0 5)
    if [ "$n" != 0 ]; then
        title_click
        state=$(app_state)
    else
        state=$(wait_state hidden=true 3)
    fi
    [ "$n" = 0 ] || miss="windows=$n after the click on Close"
    has "$state" hidden=true || miss="${miss:+$miss; }not hidden=true"
    alive || miss="${miss:+$miss; }the process ended"
    log=$(applog "$since")
    state="windows=$n; ${state:-no app line}; since the click on the title bar: $(grep -cF "menu opened" <<< "$log") menu opened, $(grep -cF "menu tracking: object=mainMenu" <<< "$log") menu tracking: object=mainMenu"
    if [ -z "$miss" ]; then
        result PASS "$c" "pid $app_pid still there; $state"
    else
        result FAIL "$c" "$miss; $state"
    fi
}

# Command-W and Command-Q with the window in front, and Command-W with the menu-bar menu open (issue #147).
# Command-W closes the window and hides MacMosh (regular-app design rule 5), and the app keeps running with its menu;
# with the menu open it closes nothing. Before Command-W, File > Close in MacMosh's menu bar must do the same
# (file_close_hides); the window is then opened again from the M's menu, as before Command-Q, and when it does not
# open, the Command-W checks are NOT-SHOWN rather than run against a closed window. Command-Q comes last: it must hide
# MacMosh (rule 6), which still runs and is stopped after it.
window_keys() {
    local since n v state
    start_app six-desks || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    snap_screen window-in-front

    # Command-W with the menu-bar menu open closes nothing; Escape then closes the menu.
    if open_menu; then
        tool chord w cmd > /dev/null
        sleep 1
        close_menu
        sleep 1
        n=$(windows)
        if [ "${n:-0}" -eq 1 ]; then
            result PASS "Command-W with the menu open closes nothing" "windows=1 (read with: Command-W closes the window)"
        else
            result FAIL "Command-W with the menu open closes nothing" "windows=${n:-?}"
        fi
    else
        result NOT-SHOWN "Command-W with the menu open closes nothing" "the menu did not open"
    fi

    # File > Close closes the window and hides MacMosh, then the window opens again from the M's menu. windows reads an
    # empty answer (no app) as 0, so the window is opened again whenever it does not read 1.
    local reopen="" wn
    file_close_hides
    wn=$(windows)
    if [ "${wn:-0}" = 0 ] && ! open_window; then
        state=$(app_state)
        reopen="the window did not open again from the M's menu after File > Close: windows=$(windows); ${state:-no app line}"
    fi

    if [ -n "$reopen" ]; then
        # Not run against a closed window: "Command-W closes the window" would pass on the window File > Close closed.
        for v in "Command-W closes the window" "Command-W sets off no menu-open signal" \
            "after Command-W the app keeps running" "Command-W hides MacMosh" "the menu still opens after Command-W"; do
            result NOT-SHOWN "$v" "$reopen"
        done
    else
        # Command-W in the window closes it: the window comes to the front first, with a click on its title bar.
        local frame fx fy fw
        frame=$(wax frame | grep '^frame' | tail -n 1)
        read -r _ fx fy fw _ <<< "$frame"
        [ -n "${fw:-}" ] && tool click "$((fx + fw / 2))" "$((fy + 12))" > /dev/null
        sleep 0.5
        since=$(moment)
        tool chord w cmd > /dev/null
        n=$(wait_windows 0 5)
        if [ "$n" -eq 0 ]; then
            result PASS "Command-W closes the window" "windows=0"
        else
            result FAIL "Command-W closes the window" "windows=$n after Command-W"
        fi
        v=$(applog "$since" | grep -cE "menu opened|menu tracking")
        if [ "$v" -eq 0 ]; then
            result PASS "Command-W sets off no menu-open signal" "no 'menu opened' or 'menu tracking' line"
        else
            result FAIL "Command-W sets off no menu-open signal" "$v line(s)"
        fi
        sleep 1.5
        if kill -0 "$app_pid" 2>/dev/null; then
            result PASS "after Command-W the app keeps running" "pid $app_pid still there"
        else
            result FAIL "after Command-W the app keeps running" "the app ended"
            app_pid=""
            return
        fi
        if state=$(wait_state hidden=true 3); then
            result PASS "Command-W hides MacMosh" "$state; windows=$(windows)"
        else
            result FAIL "Command-W hides MacMosh" "not hidden=true within 3 s: $state; windows=$(windows)"
        fi
        # With MacMosh hidden, the M's menu: Gate A6 reads this check.
        if open_menu; then
            result PASS "the menu still opens after Command-W" "menu windows=$(count)"
            close_menu
        else
            result FAIL "the menu still opens after Command-W" "no menu window within 6 s of the click"
        fi
    fi

    # Command-Q with the window in front hides MacMosh (rule 6). The window is opened again from the M's menu if
    # Command-W closed it; command_q_hides brings it to the front with a click on its title bar. MacMosh is left
    # hidden and running, and stop_app ends it by its id.
    if [ "$(windows)" = 0 ] && ! open_window; then
        state=$(app_state)
        result NOT-SHOWN "Command-Q with the window in front hides MacMosh" \
            "the window did not open again from the M's menu: windows=$(windows); ${state:-no app line}"
    else
        command_q_hides "Command-Q with the window in front hides MacMosh" after-command-q
    fi
    stop_app
}

############################################################ naming a window (issue 144)
# The "window-forms" sample again, in a fresh app, so website is there with its three windows (@4 claude, @5 zsh,
# @6 vim; blog has one, @3). Its script is 0.11.0 and its report gives the windows' ids, so website's details have
# a Name… on each window and blog's strip has Name its window…. The stand-in ssh names the window as the script
# would and writes each call's exact remote command to the log.
# website's vim (@6) named with 32 letters, the longest the sheet allows (WindowName.maxLength), at the default size
# (look step 2's review): the facts beside the lines keep the width they had with "vim" and stay in the panel, and the
# name gives way before its state. A picture, with the pointer on the title bar.
long_window_name() {
    local long="Database Migration Worker Logs 2" v deadline before after fx fr sr nr sl lr
    before=$(box "desk.website.facts" | awk 'NF == 4 { print $3 }')
    if ! click_id "desk.website.name.@6" || ! wait_id "form.nameWindow" 6; then
        result FAIL "a 32-letter window name leaves the facts their width" "no sheet for website's window @6"
        return
    fi
    sleep 1
    clear_field "form.windowName"
    tool type "$long" > /dev/null
    expect_value "a 32-letter window name reaches the field" "form.windowName" "$long" 3
    tool keys 36 1 100 > /dev/null
    gone_id "form.nameWindow" 6 > /dev/null
    deadline=$((SECONDS + 10))
    v=$(val "desk.website.line.@6")
    while [ "$v" != "$long" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; v=$(val "desk.website.line.@6"); done
    sleep 1
    read -r fx _ after _ <<< "$(box "desk.website.facts")"
    fr=$(right "desk.website.facts"); sr=$(right "desk.website.strip"); lr=$(right "desk.website.lines")
    nr=$(right "desk.website.line.@6"); sl=$(box "desk.website.state.@6" | awk 'NF == 4 { print $1 }')
    if [ "$v" = "$long" ] && [ -n "$before" ] && [ -n "${after:-}" ] && [ -n "$fr" ] && [ -n "$sr" ] && [ -n "$lr" ] \
        && [ "$after" -ge $((before - 1)) ] && [ "$fr" -le "$sr" ] && [ "$lr" -le "$fx" ]; then
        result PASS "a 32-letter window name leaves the facts their width" \
            "facts $after wide (with vim: $before), from $fx to $fr, the panel ends at $sr, the lines at $lr"
    else
        result FAIL "a 32-letter window name leaves the facts their width" \
            "line @6 reads ${v:-nothing}; facts ${after:-?} wide (with vim: ${before:-?}), from ${fx:-?} to ${fr:-?}, the panel ends at ${sr:-?}, the lines at ${lr:-?}"
    fi
    if [ -n "$nr" ] && [ -n "$sl" ] && [ "$nr" -le "$sl" ]; then
        result PASS "a 32-letter window name ends before its state" "the name ends at $nr, its state starts at $sl"
    else
        result FAIL "a 32-letter window name ends before its state" "the name ends at ${nr:-?}, its state starts at ${sl:-?}"
    fi
    rest_on_title
    snap long-window-name
}

window_names_sample() {
    local since v missing want deadline id t state n
    start_app window-forms || return
    # The same sample as forms_sample: its pictures and results are named apart.
    sample=window-names
    if ! open_window; then stop_app; return; fi
    sleep 2

    # website's details: each window has its Name… beside its Open.
    if ! click_id "desk.website" || ! wait_id "desk.website.strip" 5; then
        result FAIL "a desk's details have a Name… on each window" "no strip for website"
        stop_app
        return
    fi
    sleep 0.5
    missing=""
    for id in @4 @5 @6; do
        v=$(val "desk.website.name.$id")
        [ "$v" = "Name…" ] || missing="$missing [$id: ${v:-none}]"
    done
    if [ -z "$missing" ]; then
        result PASS "a desk's details have a Name… on each window" "desk.website.name.@4, @5 and @6 read Name…"
    else
        result FAIL "a desk's details have a Name… on each window" "missing or wrong:$missing"
    fi
    snap details-name-buttons

    # Name… on vim (window 2) opens the sheet, its field holding the name, selected.
    if ! click_id "desk.website.name.@6" || ! wait_id "form.nameWindow" 6; then
        result FAIL "Name… opens the sheet" "no sheet for website's window @6"
        snap no-sheet
        stop_app
        return
    fi
    result PASS "Name… opens the sheet" "form.nameWindow found"
    sleep 1
    v=$(wax text "Name a window of" | grep '^text' | tail -n 1 | sed 's/^text //')
    result "$([ "$v" = "Name a window of website" ] && echo PASS || echo FAIL)" "the sheet's title names the desk" "it reads: ${v:-nothing}"
    v=$(wax text "Name for window" | grep '^text' | tail -n 1 | sed 's/^text //')
    result "$([ "$v" = "Name for window 2 (vim)" ] && echo PASS || echo FAIL)" "the sheet's label names the window and its name" "it reads: ${v:-nothing}"
    expect_value "the field holds the window's name" "form.windowName" "vim" 3
    v=$(wax selected "form.windowName" | grep '^selected' | tail -n 1 | sed 's/^selected //')
    result "$([ "$v" = "vim" ] && echo PASS || echo DIFFERS)" "the field's name is selected" "the selected text reads: ${v:-nothing}"
    v=$(wax enabled "form.nameButton" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Name is off while the name is unchanged" "${v:-no answer}"
    expect_value "the line under the field is the rule" "form.windowName.help" \
        "A window name is 1 to 32 letters, digits, spaces, -, _ and full stops. It can't start with a space or -, or end with a space." 3
    expect_value "the sheet's other button says what it does" "form.useProgramsName" "Name it after the program running in it" 3
    snap sheet

    # Typing with nothing clicked: the selected name is replaced. A finding; the field is cleared after either way.
    tool type "-x" > /dev/null
    sleep 0.5
    v=$(val "form.windowName")
    result "$([ "$v" = "-x" ] && echo PASS || echo DIFFERS)" "typing replaces the selected name" "the field reads: ${v:-nothing}"
    if [ "$v" != "-x" ]; then
        clear_field "form.windowName"
        tool type "-x" > /dev/null
        sleep 0.5
    fi
    # A refused name says why under the field, and Name stays off.
    expect_value "a name starting with - is refused with its reason" "form.windowName.help" "A window name can't start with -." 3
    v=$(wax enabled "form.nameButton" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled false" ] && echo PASS || echo FAIL)" "Name is off while the name is refused" "${v:-no answer}"
    snap refused

    # A name with a space, typed with posted keys; Return presses Name: one call, the name as one argument.
    clear_field "form.windowName"
    tool type "front end" > /dev/null
    expect_value "a name with a space reaches the field" "form.windowName" "front end" 3
    v=$(wax enabled "form.nameButton" | grep '^enabled' | tail -n 1)
    result "$([ "$v" = "enabled true" ] && echo PASS || echo FAIL)" "Name is on for a valid new name" "${v:-no answer}"
    snap typed
    since=$(moment)
    tool keys 36 1 100 > /dev/null
    # The row is read before the log, which takes a second or two to read: the sample's check takes 0.8 s.
    if gone_id "form.nameWindow" 6 desk.website.status; then
        result PASS "the sheet closes once the window is named" "form.nameWindow gone"
    else
        result FAIL "the sheet closes once the window is named" "$(app_down "the sheet is still there")"
    fi
    v=$gone_read
    result "$([ "$v" = "Updating…" ] && echo PASS || echo DIFFERS)" "the desk's row says Updating… until the check lands" "it reads: ${v:-nothing}"
    snap updating
    want="sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host window-name website @6 'front end'"
    expect_log "Name sends the exact arguments" "$since" "$want"
    expect_log "Name writes its log line" "$since" "window action: nameWindow ok"
    expect_value "the page says what Name did" "page.result" 'Named window 2 of website "front end" on Attic.' 10
    # After the check, the row's list of names and the details show the new name whole.
    deadline=$((SECONDS + 10))
    v=$(val "desk.website")
    while [[ "$v" != *"claude, zsh, front end"* ]] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; v=$(val "desk.website"); done
    if [[ "$v" == *"claude, zsh, front end"* ]]; then
        result PASS "after the check the row shows the new name" "desk.website reads: $v"
    else
        result FAIL "after the check the row shows the new name" "desk.website reads: ${v:-nothing}"
    fi
    v=$(val "desk.website.line.@6"); t=$(val "desk.website.state.@6")
    result "$([ "$v" = "front end" ] && [ "$t" = "not in a tab" ] && echo PASS || echo DIFFERS)" \
        "the details show the window's new name whole" "the window's line reads: ${v:-nothing}; its state: ${t:-nothing}"
    rest_on_title
    snap after-name

    # Use its program's name: --auto, and the name goes back to the program's.
    if click_id "desk.website.name.@6" && wait_id "form.nameWindow" 6; then
        sleep 1
        v=$(wax text "Name for window" | grep '^text' | tail -n 1 | sed 's/^text //')
        result "$([ "$v" = "Name for window 2 (front end)" ] && echo PASS || echo FAIL)" "the sheet names the window by its new name" "it reads: ${v:-nothing}"
        snap sheet-again
        since=$(moment)
        click_id "form.useProgramsName"
        expect_log "Use its program's name sends --auto" "$since" \
            "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host window-name website @6 --auto"
        expect_log "Use its program's name writes its log line" "$since" "window action: nameWindow ok"
        expect_value "the page says the window follows its program again" "page.result" \
            "Window 2 of website follows its program's name again on Attic." 10
        deadline=$((SECONDS + 10))
        v=$(val "desk.website")
        while [[ "$v" != *"claude, zsh, vim"* ]] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; v=$(val "desk.website"); done
        result "$([[ "$v" == *"claude, zsh, vim"* ]] && echo PASS || echo FAIL)" "after the check the row shows the program's name again" "desk.website reads: ${v:-nothing}"
        sleep 1
        snap after-auto
    else
        result FAIL "Name… opens the sheet again" "no sheet for website's window @6"
    fi
    long_window_name

    # blog has one window, so no list: its strip has Name its window….
    click_id "desk.blog" > /dev/null
    sleep 1
    if absent_id "desk.blog.name.@3"; then
        result PASS "a desk with one window lists no window" "no desk.blog.name.@3"
    else
        result FAIL "a desk with one window lists no window" "$(app_down "desk.blog.name.@3 is there")"
    fi
    v=$(val "button.nameWindow")
    result "$([ "$v" = "Name its window…" ] && echo PASS || echo FAIL)" "a desk with one window has Name its window…" "button.nameWindow reads: ${v:-nothing}"
    snap one-window
    if click_id "button.nameWindow" && wait_id "form.nameWindow" 6; then
        sleep 1
        v=$(wax text "Name for window" | grep '^text' | tail -n 1 | sed 's/^text //')
        result "$([ "$v" = "Name for window 0 (zsh)" ] && echo PASS || echo FAIL)" "Name its window… opens the sheet for its window" "it reads: ${v:-nothing}"
        snap one-window-sheet
        since=$(moment)
        click_id "form.cancel"
        if gone_id "form.nameWindow" 4 && ! grep -qF "window-name" <<<"$(applog "$since")"; then
            result PASS "Cancel closes the sheet and sends nothing" "form.nameWindow gone; no window-name in the log"
        else
            result FAIL "Cancel closes the sheet and sends nothing" "$(app_down "the sheet is there, or a window-name call was sent")"
        fi
        # A form's Cancel leaves MacMosh showing with its window (issue #241). MacMosh hides when its window closes
        # (regular-app design rule 5), and it tells its window from a form by tests not yet seen to work for a SwiftUI
        # sheet on a runner; were they wrong, this Cancel would hide the app. Reads only. NOT-SHOWN only when the sheet
        # is found still there, since then no form was cancelled; any other answer is judged by app_state and the count.
        state=$(app_state)
        n=$(windows)
        t=$(wax find "form.nameWindow" | grep -E '^(found|notfound)' | tail -n 1)
        v="${state:-no app line}; windows=${n:-?}; form.nameWindow: ${t:-no answer}"
        if [ "${t%% *}" = found ]; then
            result NOT-SHOWN "a form's Cancel leaves MacMosh showing" "the sheet did not close: $v"
        elif has "$state" hidden=false && [ "$n" = 1 ]; then
            result PASS "a form's Cancel leaves MacMosh showing" "$v"
        else
            result FAIL "a form's Cancel leaves MacMosh showing" "wanted hidden=false and windows=1: $v"
        fi
    else
        result FAIL "Name its window… opens the sheet for its window" "no sheet for blog"
    fi
    stop_app
}

############################################################ ended desks (step 5, issue 152)
# The "window-ended" sample: Attic, Ready, every desk open at launch. The first click on Check now ends the last
# shell of recipes, garden, blog and shop and closes website (permanent), and a permanent desk called shop, closed,
# takes shop's name. The stand-in ssh writes each call's exact remote command to the log and answers desk-new as the
# script would. It fails when the Ended group does not show the four with their three buttons, when Start again or
# Start again and keep it does not send its exact arguments with batch=yes stdin=closed limit=15s, write its log
# line, say what it did and bring the desk back among the desks and out of Ended, when Forget does not remove the
# line or sends anything, when the taken name's buttons are not off with the reason, or when the window closed and
# opened again no longer lists an ended desk. How a picture looks never fails it.
ended_sample() {
    local since v want deadline missing b n cx cy start_moment
    start_moment=$(moment)
    start_app window-ended || return
    if ! open_window; then stop_app; return; fi
    sleep 2

    # MacMosh started with nothing listed: every desk is open, and there is no Ended group.
    if absent_id "ended.heading"; then
        result PASS "nothing is listed as ended at first" "no ended.heading"
    else
        result FAIL "nothing is listed as ended at first" "$(app_down "the Ended group is there before any desk ended")"
    fi
    snap at-start

    # Check now: the stand-in's shells end. The check after it lists garden, which has no reopen; the others keep
    # their reopen lines, so they get one more check (they may be on their way back after a restart). A second
    # Check now lists them. A background check landing in between can list them early, so that is DIFFERS.
    since=$(moment)
    click_id "button.checkNow" > /dev/null
    if wait_id "ended.garden" 10; then
        if absent_id "ended.recipes"; then
            result PASS "a desk with reopen waits one more check" "ended.garden there, no ended.recipes yet"
        else
            result DIFFERS "a desk with reopen waits one more check" \
                "$(app_down "ended.recipes already there (a background check may have landed)")"
        fi
    else
        result FAIL "a desk without reopen shows under Ended at the next check" "no ended.garden within 10 s of Check now"
    fi
    sleep 1
    click_id "button.checkNow" > /dev/null
    if wait_id "ended.recipes" 10; then
        result PASS "a desk whose last shell exited shows under Ended" "ended.recipes found"
    else
        result FAIL "a desk whose last shell exited shows under Ended" "no ended.recipes within 10 s of Check now"
        snap no-ended
        stop_app
        return
    fi
    sleep 1
    missing=""
    for v in blog garden recipes shop; do
        grep -q '^found' <<<"$(wax find "ended.$v")" || missing="$missing $v"
    done
    v=$(val "ended.heading")
    if [ -z "$missing" ] && [ "$v" = "Ended" ]; then
        result PASS "the Ended group lists the four desks that ended" "heading reads: $v; blog, garden, recipes and shop are there"
    else
        result FAIL "the Ended group lists the four desks that ended" "heading reads: ${v:-nothing}; missing:${missing:- none}"
    fi
    # website is permanent: it stays among the desks as closed, and is not under Ended.
    v=$(val "desk.website")
    if [[ "$v" == *"Closed"* ]] && absent_id "ended.website"; then
        result PASS "a permanent desk that closed stays among the desks" "desk.website reads: $v; no ended.website"
    else
        result FAIL "a permanent desk that closed stays among the desks" \
            "$(app_down "desk.website reads: ${v:-nothing}, or ended.website is there")"
    fi
    missing=""
    for b in "startAgain:Start again" "keep:Start again and keep it" "forget:Forget"; do
        v=$(val "ended.recipes.${b%%:*}")
        [ "$v" = "${b#*:}" ] || missing="$missing [${b%%:*}: ${v:-none}]"
    done
    if [ -z "$missing" ]; then
        result PASS "an ended desk has its three buttons" "Start again, Start again and keep it, Forget"
    else
        result FAIL "an ended desk has its three buttons" "missing or wrong:$missing"
    fi
    expect_value "Start again and keep it says what keep it means" "ended.recipes.keepHelp" \
        "Kept: the desk stays, closed, when its last shell exits." 3
    v=$(val "ended.recipes.second")
    # shellcheck disable=SC2016,SC2088 # the row's text, a tilde and $HOME as shown
    want='~/Development/my recipes · started with claude --continue "fix it" $HOME'
    result "$([ "$v" = "$want" ] && echo PASS || echo FAIL)" "the row has the folder and its startup command" "it reads: ${v:-nothing}"
    v=$(val "ended.recipes.when")
    result "$([[ "$v" == "ended about "[0-2][0-9]:[0-5][0-9] ]] && echo PASS || echo FAIL)" "the row says when it ended" "it reads: ${v:-nothing}"
    # Look step 2: Forget stands apart, at the right of its row, as Remove… does in a desk's details. A finding.
    local kr fl
    kr=$(right "ended.recipes.keep"); fl=$(box "ended.recipes.forget" | awk 'NF == 4 { print $1 }')
    if [ -n "$kr" ] && [ -n "$fl" ] && [ "$fl" -ge $((kr + 24)) ]; then
        result PASS "Forget stands apart at the right of its row" "Start again and keep it ends at $kr, Forget starts at $fl"
    else
        result DIFFERS "Forget stands apart at the right of its row" "Start again and keep it ends at ${kr:-?}, Forget starts at ${fl:-?}"
    fi
    snap ended-group

    # shop's name is held by a permanent desk again: both Start again buttons are off, with the reason; Forget is not.
    v="$(wax enabled "ended.shop.startAgain" | grep '^enabled' | tail -n 1) $(wax enabled "ended.shop.keep" | grep '^enabled' | tail -n 1) $(wax enabled "ended.shop.forget" | grep '^enabled' | tail -n 1)"
    if [ "$v" = "enabled false enabled false enabled true" ]; then
        result PASS "a taken name has both Start again buttons off" "Start again, keep it, Forget: $v"
    else
        result FAIL "a taken name has both Start again buttons off" "Start again, keep it, Forget: $v"
    fi
    expect_value "a taken name says why under its buttons" "ended.shop.note" "Attic already has a desk called shop." 3
    # shop's command is longer than its line: the picture shows the line cut, and the text behind it is whole. A
    # finding: whether the accessibility value of a cut line is the whole text is not something the app decides.
    v=$(val "ended.shop.second")
    # shellcheck disable=SC2088 # the row's text, a tilde and all
    want="~/Development/shop · started with npm run dev -- --port 4000 --host 0.0.0.0 --open --watch --verbose --log-level debug --no-cache"
    result "$([ "$v" = "$want" ] && echo PASS || echo DIFFERS)" "a long command is whole behind its cut line" "it reads: ${v:-nothing}"

    # Start again on recipes: one call, the same desk, its folder with a space and its command as one argument.
    # Look step 4: the Kept line under each row's buttons pushes recipes' below the window's bottom at the default size.
    into_view ended.recipes.startAgain
    since=$(moment)
    click_id "ended.recipes.startAgain" > /dev/null
    sleep 0.6
    v=$(val "ended.recipes.startAgain")
    result "$([ "$v" = "Starting…" ] && echo PASS || echo DIFFERS)" "Start again says Starting… while it runs" "it reads: ${v:-nothing}"
    snap starting
    # shellcheck disable=SC2016 # the remote command as sent, $HOME and all
    want='sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new recipes '"'"'/Users/alex/Development/my recipes'"'"' --reopen --command '"'"'claude --continue "fix it" $HOME'"'"
    expect_log "Start again sends the exact arguments" "$since" "$want"
    expect_log "Start again writes its log line" "$since" "window action: startAgain ok"
    expect_value "the page says what Start again did" "page.result" "Started recipes again on Attic." 10
    expect_log "Start again opens a tab on the desk" "$since" "menu action: tab connect (window)"
    if gone_id "ended.recipes" 8 && wait_id "desk.recipes" 8; then
        result PASS "after Start again the desk is among the desks and gone from Ended" "desk.recipes there, ended.recipes gone"
    else
        result FAIL "after Start again the desk is among the desks and gone from Ended" "$(app_down "ended.recipes still there, or no desk.recipes")"
    fi
    deadline=$((SECONDS + 8))
    v=$(val "desk.recipes.status")
    while [ "$v" != "No tab" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; v=$(val "desk.recipes.status"); done
    result "$([ "$v" = "No tab" ] && echo PASS || echo FAIL)" "once the check lands the desk's row is the check's" "desk.recipes.status reads: ${v:-nothing}"
    sleep 1
    snap after-start-again

    # Start again and keep it on garden: its own flags (no reopen, keep running) and --permanent.
    since=$(moment)
    into_view ended.garden.keep
    click_id "ended.garden.keep" > /dev/null
    expect_log "Start again and keep it sends --permanent with the desk's flags" "$since" \
        "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-new garden /Users/alex/Development/garden --no-reopen --keep --permanent --command claude"
    expect_value "the page says it is kept" "page.result" "Started garden again on Attic. It is kept when it exits." 10
    if gone_id "ended.garden" 8 && wait_id "desk.garden" 8; then
        result PASS "after Start again and keep it the desk is back" "desk.garden there, ended.garden gone"
    else
        result FAIL "after Start again and keep it the desk is back" "$(app_down "ended.garden still there, or no desk.garden")"
    fi
    sleep 2
    snap after-keep

    # Forget on blog: the line goes and nothing is sent.
    since=$(moment)
    into_view ended.blog.forget
    click_id "ended.blog.forget" > /dev/null
    if gone_id "ended.blog" 5; then
        result PASS "Forget removes the line" "ended.blog gone"
    else
        result FAIL "Forget removes the line" "$(app_down "ended.blog still there")"
    fi
    expect_log "Forget writes its log line" "$since" "window action: forget ok"
    sleep 2
    n=$(applog "$since" | grep -cF "sample ssh:")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "Forget sends nothing" "sample ssh lines since the click: $n"
    snap after-forget

    # The log lines the actions added name no desk, folder or command.
    v=$(applog "$start_moment" | grep -F "window action: " | grep -E "recipes|garden|blog|shop|claude" | head -n 1)
    result "$([ -z "$v" ] && echo PASS || echo FAIL)" "the action log lines have fixed words only" "${v:-no desk, folder or command in them}"

    # Closed and opened again, the window still lists shop: the list is the app's, not the window's.
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if [ -z "${cy:-}" ]; then
        result NOT-SHOWN "the window opened again still lists the ended desk" "no close button found"
        stop_app
        return
    fi
    say "click on the close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    if [ "$(wait_windows 0 5)" -ne 0 ]; then
        result NOT-SHOWN "the window opened again still lists the ended desk" "the window did not close"
        stop_app
        return
    fi
    sleep 3
    if open_window && wait_id "ended.shop" 6; then
        v=$(val "ended.shop.note")
        result PASS "the window opened again still lists the ended desk" "ended.shop there; its note reads: ${v:-nothing}"
    else
        result FAIL "the window opened again still lists the ended desk" "no ended.shop after opening the window again"
    fi
    sleep 1
    snap reopened
    stop_app
}

############################################################ the Settings page (issue 157)
# settings_file <name> [<sample>]: the window-settings sample's own saved file (workhorses.json or settings.json), in the
# temporary folder named after the app's process (SampleSettings.paths); with a sample's name, that sample's own folder
# (SampleSettings.paths(forSample:list:), "macmosh-sample-settings-<pid>-<sample>"); nothing, and false, when it is not
# there.
settings_file() {
    local d folder="macmosh-sample-settings-$app_pid${2:+-$2}"
    for d in "$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null)" "${TMPDIR:-}"; do
        [ -n "$d" ] || continue
        if [ -d "${d%/}/$folder/support" ]; then
            echo "${d%/}/$folder/support/$1"
            return 0
        fi
    done
    return 1
}

# json_changes <before> <after>: every field that differs between the two saved files, as "attic.mode=tabs" (or
# "attic.projectsFolder=(gone)"), joined with |; for settings.json, "terminal=iterm2". A missing file reads as empty.
json_changes() {
    python3 -I - "$1" "$2" <<'PY'
import json, sys
def read(path):
    try:
        with open(path) as f:
            d = json.load(f)
    except Exception:
        return {}
    if isinstance(d, dict) and "workhorses" in d:
        return {w.get("id", "?") + "." + k: v for w in d["workhorses"] for k, v in w.items()}
    return d if isinstance(d, dict) else {}
a, b = read(sys.argv[1]), read(sys.argv[2])
out = []
for k in sorted(set(a) | set(b)):
    if a.get(k) != b.get(k):
        v = b.get(k, "(gone)")
        out.append(k + "=" + (v if isinstance(v, str) else json.dumps(v)))
print("|".join(out))
PY
}

# setting_lines <since>: the Settings page's log lines since then, one per line.
setting_lines() { applog "$1" | grep -F "window action: setting" | sed 's/.*window action: /window action: /'; }

# settings_step <check> <file> <want changes> <want log: ok, failed or none> <command...>: keeps a copy of the
# sample's file, runs the command (a click or keys), waits for the page's log line, and checks that the file
# changed in exactly those fields (none for "") and that exactly that one line was logged. The lines are counted
# from the start of the page ($settings_since), so a line of the step before is never taken for this one's.
settings_step() {
    local check=$1 name=$2 want=$3 line=$4 file before got lines n0 deadline want_lines=""
    shift 4
    if ! file=$(settings_file "$name"); then
        result NOT-SHOWN "$check" "the sample's $name was not found"
        return 1
    fi
    before=$(mktemp)
    cp "$file" "$before" 2>/dev/null || : > "$before"
    n0=$(setting_lines "$settings_since" | wc -l | tr -d ' ')
    "$@"
    if [ "$line" = none ]; then
        sleep 2.5
    else
        deadline=$((SECONDS + 10))
        while [ "$(setting_lines "$settings_since" | wc -l | tr -d ' ')" -le "$n0" ] && [ "$SECONDS" -lt "$deadline" ]; do
            sleep 0.5
        done
    fi
    sleep 0.5
    got=$(json_changes "$before" "$file")
    lines=$(setting_lines "$settings_since" | tail -n +"$((n0 + 1))" | tr '\n' '|' | sed 's/|$//')
    [ "$line" != none ] && want_lines="window action: setting $line"
    if [ "$got" = "$want" ] && [ "$lines" = "$want_lines" ]; then
        result PASS "$check" "changed: ${got:-nothing}; log: ${lines:-nothing}"
    else
        result FAIL "$check" "changed: ${got:-nothing} (expected: ${want:-nothing}); log: ${lines:-nothing} (expected: ${want_lines:-nothing})"
    fi
    mv "$before" "$OUT/ax/.settings-before-$shotn.json" 2>/dev/null || true
}

# click_radio <group identifier> <title>: a posted click on that choice of a radio group, only inside the window's
# frame, as click_id.
click_radio() {
    local found x y
    found=$(wax radio "$1" "$2" | grep '^found' | tail -n 1)
    read -r _ x y _ <<< "$found"
    if [ -z "${y:-}" ]; then
        say "no radio [$2] in [$1]"
        return 1
    fi
    inside_window "radio [$2] of [$1]" "$x" "$y" || return 1
    say "click on radio [$2] of [$1] at $x,$y"
    tool click "$x" "$y" > /dev/null
}

# chosen <group identifier>: the title of its chosen radio button, or "none".
chosen() { wax chosen "$1" | grep '^chosen' | tail -n 1 | sed 's/^chosen //'; }

# type_and <identifier> <text> <tab|return>: empties the field, types the text, then leaves it with Tab or Return.
type_and() {
    clear_field "$1" || return 1
    [ -n "$2" ] && tool type "$2" > /dev/null
    sleep 0.3
    if [ "$3" = tab ]; then tool keys 48 1 100 > /dev/null; else tool keys 36 1 100 > /dev/null; fi
}

# The "window-settings" sample: Attic (Mosh, Adaptive, ~/Development) and Spare (Tabs, Never), Ready, whose
# settings the page saves into the sample's own saved list in a temporary folder. It fails when the page does not
# open from the sidebar, a click on a choice or an edit of a field does not save exactly that field with its log
# line, a bad value is not refused with its sentence or saves anything, the name does not show in the sidebar and
# the workhorse's page at once, a button does not send its exact tab command, Command-V does not paste into the
# Name field, a click or key press on the page sets off the menu-open signal, or the window opened again does not
# show the saved values. How a picture looks never fails it.
settings_sample() {
    local page_since v want file deadline
    start_app window-settings || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    if file=$(settings_file workhorses.json); then
        result PASS "the sample's saved list is in its own temporary folder" "$(basename "$(dirname "$(dirname "$file")")")/support/workhorses.json"
    else
        result FAIL "the sample's saved list is in its own temporary folder" "no macmosh-sample-settings-$app_pid folder"
        stop_app
        return
    fi
    page_since=$(moment)
    settings_since=$page_since
    if ! click_id "sidebar.settings" || ! wait_id "settings.heading" 6; then
        result FAIL "Settings in the sidebar opens the page" "no settings.heading"
        snap no-settings
        stop_app
        return
    fi
    sleep 1
    result PASS "Settings in the sidebar opens the page" "settings.heading found"
    snap page
    # Look step 4: the saving line under the heading, and Remove apart, last in Attic's panel, with its grey line.
    expect_value "under the heading the page says changes save themselves" "settings.howSaved" \
        "Each change is saved as you make it." 3
    expect_value "Remove MacMosh from this remote Mac… has its grey line" "settings.attic.remove.about" \
        "Opens a terminal tab that lists what goes and asks first." 3
    local kb rmb ab rr
    kb=$(box settings.attic.checklist); rmb=$(box settings.attic.remove); ab=$(box settings.attic.remove.about)
    rr=$(wax find "settings.attic.remove" | grep '^found' | tail -n 1 | awk '{ print $NF }')
    if [ "$rr" = AXButton ] && awk -v k="$kb" -v r="$rmb" -v a="$ab" 'BEGIN {
            split(k, x, " "); split(r, y, " "); split(a, z, " ")
            if (x[4] == "" || y[4] == "" || z[4] == "") exit 1
            exit !(y[2] >= x[2] + x[4] && z[2] >= y[2] + y[4]) }'; then
        result PASS "Remove MacMosh… is last in its panel, on a line of its own, and still a button" \
            "checklist $kb, Remove $rmb ($rr), its line $ab"
    else
        result FAIL "Remove MacMosh… is last in its panel, on a line of its own, and still a button" \
            "checklist ${kb:-?}, Remove ${rmb:-?} (${rr:-not found}), its line ${ab:-?}"
    fi
    v="$(val settings.attic.heading)|$(val settings.spare.heading)"
    result "$([ "$v" = "Attic|Spare" ] && echo PASS || echo FAIL)" "one section per workhorse, in saved order" "headings: $v"
    v="$(chosen settings.thisMac.terminal)|$(chosen settings.attic.connection)|$(chosen settings.attic.prediction)|$(chosen settings.spare.connection)|$(chosen settings.spare.prediction)"
    result "$([ "$v" = "Pick for me|Mosh|Adaptive|Tabs|Never" ] && echo PASS || echo FAIL)" "the choices show what is saved" "$v"
    expect_value "an empty projects folder says what New desk does then" "settings.spare.projectsFolder.line" \
        "Not set. New desk has no folders to list until it is." 3
    v=$(val settings.thisMac.pickForMe)
    result "$([[ "$v" == "Pick for me opens tabs in iTerm2 when it is in the Applications folder, and in Terminal when it isn't. On this Mac that is "* ]] && echo PASS || echo FAIL)" "the line says what Pick for me picks" "${v:-nothing}"

    # The terminal: each choice saves settings.json's one field and nothing in the saved list.
    settings_step "Terminal: iTerm2 is saved" settings.json "terminal=iterm2" ok click_radio settings.thisMac.terminal "iTerm2"
    if gone_id "settings.spare.connection.inTerminal" 3; then
        result PASS "with tabs in iTerm2 Spare's Tabs has no Mosh line" "no settings.spare.connection.inTerminal"
    else
        result FAIL "with tabs in iTerm2 Spare's Tabs has no Mosh line" "$(app_down "it reads: $(val settings.spare.connection.inTerminal)")"
    fi
    settings_step "Terminal: Terminal is saved" settings.json "terminal=appleTerminal" ok click_radio settings.thisMac.terminal "Terminal"
    deadline=$((SECONDS + 3))
    while v=$(val "settings.spare.connection.inTerminal"); [ "$v" != "This Mac opens tabs in Terminal, so Mosh is used instead." ] \
            && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    want="with tabs in Terminal Spare's Tabs says Mosh is used instead, and Mosh's Attic says nothing"
    if [ "$v" = "This Mac opens tabs in Terminal, so Mosh is used instead." ] && absent_id "settings.attic.connection.inTerminal"; then
        result PASS "$want" "settings.spare.connection.inTerminal reads: $v; no settings.attic.connection.inTerminal"
    else
        result FAIL "$want" "$(app_down "settings.spare.connection.inTerminal reads: ${v:-nothing}, or settings.attic.connection.inTerminal is there")"
    fi
    into_view settings.spare.remove.about
    rest_on_title
    snap spare-panel
    # Look step 5b: the About panel, last on the page, with the app's name, the version the build wrote into the app,
    # the licence and the two credit lines word for word.
    into_view settings.about.credit.1
    rest_on_title
    snap about
    expect_value "About names the app" "settings.about.name" "MacMosh" 3
    want=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null)
    expect_value "About's version is the one the build wrote into the app" "settings.about.version" \
        "Version ${want:-(no CFBundleShortVersionString in $APP)}" 3
    expect_value "About names the licence" "settings.about.licence" "Open source under the MIT licence." 3
    local c0 c1 hb sb
    c0=$(val settings.about.credit.0); c1=$(val settings.about.credit.1)
    if [ "$c0" = "Mac and macOS are trademarks of Apple Inc., registered in the U.S. and other countries and regions." ] \
        && [ "$c1" = "MacMosh is an independent project, not affiliated with Apple or with the mosh project." ]; then
        result PASS "About's credit lines are word for word" "$c0 | $c1"
    else
        result FAIL "About's credit lines are word for word" "credit.0: ${c0:-nothing} | credit.1: ${c1:-nothing}"
    fi
    hb=$(box settings.about.heading); sb=$(box settings.spare.remove.about)
    if awk -v h="$hb" -v s="$sb" 'BEGIN {
            split(h, x, " "); split(s, y, " ")
            if (x[4] == "" || y[4] == "") exit 1
            exit !(x[2] >= y[2] + y[4]) }'; then
        result PASS "About comes after the last Mac's panel" "About's heading $hb, Spare's last line $sb"
    else
        result FAIL "About comes after the last Mac's panel" "About's heading ${hb:-?}, Spare's last line ${sb:-?}"
    fi
    into_view settings.thisMac.terminal
    settings_step "Terminal: Pick for me is saved" settings.json "terminal=(gone)" ok click_radio settings.thisMac.terminal "Pick for me"
    expect_value "the terminal's line says what uses it next" "settings.thisMac.terminal.line" "Saved. Used by the next tab MacMosh opens." 3

    # Attic's connection and typing prediction: each click saves that one field of Attic.
    settings_step "Connection: Tabs is saved" workhorses.json "attic.mode=tabs" ok click_radio settings.attic.connection "Tabs"
    expect_value "the line under Connection is the chosen one's" "settings.attic.connection.about" \
        "Every window of a desk as a real iTerm2 tab. When the Wi-Fi drops or the lid closes, the tabs close; your work keeps running, and reconnecting brings the tabs back. Needs iTerm2." 3
    settings_step "Connection: Plain ssh is saved" workhorses.json "attic.mode=ssh" ok click_radio settings.attic.connection "Plain ssh"
    snap after-connection
    settings_step "Connection: Mosh is saved" workhorses.json "attic.mode=mosh" ok click_radio settings.attic.connection "Mosh"
    for v in Always Never Experimental Adaptive; do
        want=$(tr '[:upper:]' '[:lower:]' <<< "$v")
        settings_step "Typing prediction: $v is saved" workhorses.json "attic.prediction=$want" ok \
            click_radio settings.attic.prediction "$v"
    done
    expect_value "the saved line says what uses it next" "settings.attic.prediction.line" "Saved. Used by the next Mosh tab you open." 3
    # A click on the choice already saved writes nothing and logs nothing.
    settings_step "a click on the saved choice saves nothing" workhorses.json "" none click_radio settings.attic.connection "Mosh"

    # The name: typed, then the field left with Tab. The sidebar and the page's heading show it at once.
    settings_step "a new name is saved when the field is left" workhorses.json "attic.name=Loft" ok type_and settings.attic.name "Loft" tab
    expect_value "the name's line says what uses it next" "settings.attic.name.line" "Saved. The menu shows it at its next check." 3
    expect_value "the section's heading shows the new name" "settings.attic.heading" "Loft" 3
    v=$(val sidebar.attic)
    result "$([[ "$v" == *Loft* ]] && echo PASS || echo DIFFERS)" "the sidebar shows the new name at once" "sidebar.attic reads: ${v:-nothing}"
    snap after-name

    # An empty name: its sentence, nothing saved, and the field back to the saved name.
    settings_step "an empty name is refused and saves nothing" workhorses.json "" failed type_and settings.attic.name "" return
    expect_value "an empty name says what is wrong" "settings.attic.name.line" "The name can't be empty." 3
    expect_value "the refused field goes back to the saved name" "settings.attic.name" "Loft" 3
    snap refused-name

    # Command-V pastes into the Name field, and Return saves it.
    printf '%s' "Attic" | pbcopy
    if [ "$(pbpaste)" = "Attic" ]; then
        clear_field "settings.attic.name"
        tool chord v cmd > /dev/null
        sleep 0.8
        v=$(val settings.attic.name)
        result "$([ "$v" = "Attic" ] && echo PASS || echo FAIL)" "Command-V pastes into the Name field" "the field reads: ${v:-nothing}"
        settings_step "the pasted name is saved with Return" workhorses.json "attic.name=Attic" ok tool keys 36 1 100
    else
        result NOT-SHOWN "Command-V pastes into the Name field" "the clipboard was not set"
    fi

    # The projects folder, saved and then emptied.
    # shellcheck disable=SC2088 # the text typed, a tilde and all
    settings_step "a projects folder is saved with Return" workhorses.json "attic.projectsFolder=~/Projects" ok \
        type_and settings.attic.projectsFolder "~/Projects" return
    expect_value "the folder's line says what uses it next" "settings.attic.projectsFolder.line" "Saved. Used by the next New desk." 3
    settings_step "an emptied projects folder is saved as not set" workhorses.json "attic.projectsFolder=(gone)" ok \
        type_and settings.attic.projectsFolder "" return
    expect_value "the emptied folder's line says so" "settings.attic.projectsFolder.line" \
        "Saved. New desk has no folders to list until it is set." 3

    # Advanced, closed at first, holds the ssh key file.
    if absent_id "settings.attic.keyFile"; then
        result PASS "Advanced is closed at first" "no settings.attic.keyFile"
    else
        result FAIL "Advanced is closed at first" "$(app_down "settings.attic.keyFile is there")"
    fi
    into_view settings.attic.advanced
    if click_id "settings.attic.advanced" && wait_id "settings.attic.keyFile" 4; then
        result PASS "Advanced opens with a click" "settings.attic.keyFile found"
        into_view settings.attic.keyFile
        if empty_id settings.attic.keyFile; then
            result PASS "the key file is empty for MacMosh's own key" "it reads: nothing"
        else
            result FAIL "the key file is empty for MacMosh's own key" "$(app_down "it reads: ${empty_read:-nothing}")"
        fi
        snap advanced-open
        # shellcheck disable=SC2088 # the text typed, a tilde and all
        settings_step "a key file with no file there is refused" workhorses.json "" failed \
            type_and settings.attic.keyFile "~/.ssh/no_such_key" return
        expect_value "a missing key file says what is wrong" "settings.attic.keyFile.line" \
            "There is no file at ~/.ssh/no_such_key on this Mac, so it was not saved." 3
        snap refused-key
        settings_step "a key file that is not a full path is refused" workhorses.json "" failed \
            type_and settings.attic.keyFile "keys/work" return
        expect_value "a relative key file says what is wrong" "settings.attic.keyFile.line" \
            "Type a full path, starting with / or with ~." 3
        snap relative-key
        # An empty file in ~/.ssh, on a GitHub runner only: never in a person's own ~/.ssh.
        if [ -n "${GITHUB_ACTIONS:-}" ]; then
            mkdir -p "$HOME/.ssh" && : > "$HOME/.ssh/sample_work_key"
            # shellcheck disable=SC2088 # the text typed, a tilde and all
            settings_step "a key file that is there is saved as typed" workhorses.json "attic.identityFile=~/.ssh/sample_work_key" ok \
                type_and settings.attic.keyFile "~/.ssh/sample_work_key" return
            settings_step "an emptied key file is MacMosh's own key again" workhorses.json "attic.identityFile=(gone)" ok \
                type_and settings.attic.keyFile "" return
            expect_value "the emptied key file's line says so" "settings.attic.keyFile.line" \
                "Saved. MacMosh's own key is used from the next check on." 3
        else
            result NOT-SHOWN "a key file that is there is saved as typed" "not on a GitHub runner, so no file is made in ~/.ssh"
        fi
    else
        result FAIL "Advanced opens with a click" "no settings.attic.keyFile after the click"
    fi

    # The two buttons open today's tabs through the menu's path.
    local since
    into_view settings.attic.checklist
    since=$(moment)
    click_id "settings.attic.checklist" > /dev/null
    expect_ran "Run the checklist… opens the checklist's tab" "$since" "tab prepare attic --pause"
    sleep 1
    into_view settings.attic.remove
    since=$(moment)
    click_id "settings.attic.remove" > /dev/null
    expect_ran "Remove MacMosh from this remote Mac… opens remove's tab" "$since" "tab remove attic"

    # No click or key press on the page set off the menu-open signal.
    v=$(applog "$page_since" | grep -cE "menu opened|menu tracking")
    if [ "$v" -eq 0 ]; then
        result PASS "the page sets off no menu-open signal" "no 'menu opened' or 'menu tracking' line"
    else
        result FAIL "the page sets off no menu-open signal" "$v line(s): $(applog "$page_since" | grep -E "menu opened|menu tracking" | sed 's/.*menu/menu/' | tr '\n' '|')"
    fi
    v=$(applog "$page_since" | grep -F "window action: setting" | grep -vE "window action: setting (ok|failed)$" | head -n 1)
    result "$([ -z "$v" ] && echo PASS || echo FAIL)" "the page's log lines have fixed words only" "${v:-only 'setting ok' and 'setting failed'}"

    # Text typed and not left, then another sidebar line chosen: what the page shows afterwards is what is saved.
    local typed_since cx cy rest_since signals typed_log
    typed_since=$(moment)
    rest_since=$typed_since
    into_view settings.spare.name
    clear_field "settings.spare.name" && tool type "Typed" > /dev/null
    sleep 0.5
    v=$(val settings.spare.name)
    result "$([ "$v" = "Typed" ] && echo PASS || echo FAIL)" "the typed text reached Spare's name" "the field reads: ${v:-nothing}"
    click_id "sidebar.attic" > /dev/null
    sleep 1.5
    v=$(val page.headline)
    result "$([ "$v" = "Attic · Ready" ] && echo PASS || echo FAIL)" "the workhorse's page heading has the saved name" "page.headline reads: ${v:-nothing}"
    click_id "sidebar.settings" > /dev/null
    wait_id "settings.spare.name" 5 > /dev/null
    sleep 1
    v=$(val settings.spare.name)
    file=$(settings_file workhorses.json)
    want=$(python3 -I -c 'import json,sys; print(next(w["name"] for w in json.load(open(sys.argv[1]))["workhorses"] if w["id"] == "spare"))' "$file" 2>/dev/null)
    result "$([ "$v" = "$want" ] && echo PASS || echo FAIL)" "text not left before another sidebar line shows as saved or not at all" \
        "the field reads: ${v:-nothing}; saved: ${want:-?}; log: $(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')"

    # Text typed and not left, then the window closed and opened again: the saved values, and the typed text only
    # if it was saved.
    typed_since=$(moment)
    into_view settings.spare.projectsFolder
    # shellcheck disable=SC2088 # the text typed, a tilde and all
    clear_field "settings.spare.projectsFolder" && tool type "~/Typed" > /dev/null
    sleep 0.5
    v=$(val settings.spare.projectsFolder)
    # shellcheck disable=SC2088 # the text expected, a tilde and all
    result "$([ "$v" = "~/Typed" ] && echo PASS || echo FAIL)" "the typed text reached Spare's projects folder" "the field reads: ${v:-nothing}"
    # The menu-open signal, counted up to the close: opening the window again goes through the menu.
    signals=$(applog "$rest_since" | grep -cE "menu opened|menu tracking")
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if [ -z "${cy:-}" ]; then
        result NOT-SHOWN "the window opened again shows the saved values" "no close button found"
        stop_app
        return
    fi
    say "click on the close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    if [ "$(wait_windows 0 5)" -ne 0 ]; then
        result NOT-SHOWN "the window opened again shows the saved values" "the window did not close"
        stop_app
        return
    fi
    sleep 2
    # What the file and the log hold while the window is closed: told, never failed, as either is sound.
    want=$(python3 -I -c 'import json,sys; print(next(w.get("projectsFolder", "") for w in json.load(open(sys.argv[1]))["workhorses"] if w["id"] == "spare"))' "$file" 2>/dev/null)
    result PASS "while the window is closed, text typed and not sent is saved or not" \
        "saved folder: ${want:-nothing}; log: $(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')"
    if ! open_window || ! click_id "sidebar.settings" || ! wait_id "settings.heading" 6; then
        result FAIL "the window opened again shows the saved values" "the Settings page did not open again"
        stop_app
        return
    fi
    rest_since=$(moment)
    sleep 1.5
    want=$(python3 -I -c 'import json,sys; print(next(w.get("projectsFolder", "") for w in json.load(open(sys.argv[1]))["workhorses"] if w["id"] == "spare"))' "$file" 2>/dev/null)
    v=$(val settings.spare.projectsFolder)
    typed_log=$(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')
    # A saved empty folder is met only by a found field with no text, and its FAIL says why (issue #445).
    if [ -n "$want" ] || empty_id settings.spare.projectsFolder; then
        result "$([ "$v" = "$want" ] && echo PASS || echo FAIL)" "text not left before the window closed shows as saved or not at all" \
            "the field reads: ${v:-nothing}; saved: ${want:-nothing}; log: $typed_log"
    else
        result FAIL "text not left before the window closed shows as saved or not at all" \
            "$(app_down "the field reads: ${empty_read:-nothing}; saved: nothing; log: $typed_log")"
    fi
    v="$(val settings.attic.name)|$(chosen settings.attic.connection)|$(chosen settings.attic.prediction)|$(val settings.attic.projectsFolder)|$(chosen settings.thisMac.terminal)"
    result "$([ "$v" = "Attic|Mosh|Adaptive||Pick for me" ] && echo PASS || echo FAIL)" "the window opened again shows the saved values" "$v"
    snap reopened

    # A change made outside the page (as `macmosh set` would make it) shows at the next check, without leaving it.
    local outside_since
    outside_since=$(moment)
    python3 -I - "$file" <<'PY'
import json, os, sys
path = sys.argv[1]
with open(path) as f:
    d = json.load(f)
for w in d["workhorses"]:
    if w["id"] == "attic":
        w["projectsFolder"] = "~/Elsewhere"
with open(path + ".w6", "w") as f:
    json.dump(d, f)
os.replace(path + ".w6", path)
PY
    # shellcheck disable=SC2088 # the text expected, a tilde and all
    expect_value "the page follows a change made outside it at the next check" "settings.attic.projectsFolder" "~/Elsewhere" 6
    v=$(setting_lines "$outside_since" | tr '\n' '|' | sed 's/|$//')
    result "$([ -z "$v" ] && echo PASS || echo FAIL)" "a change made outside the page logs nothing of the page's" "log: ${v:-nothing}"

    # A key file typed and not sent, then another sidebar line chosen: it is refused as focus leaves, and the page
    # opened again still says why, under the field, with Advanced open by itself.
    into_view settings.attic.advanced
    if click_id "settings.attic.advanced" && wait_id "settings.attic.keyFile" 4; then
        typed_since=$(moment)
        into_view settings.attic.keyFile
        # shellcheck disable=SC2088 # the text typed, a tilde and all
        clear_field "settings.attic.keyFile" && tool type "~/.ssh/still_no_key" > /dev/null
        sleep 0.5
        # What the field holds before the page is left, for the FAIL row below: whether the typed text reached it or
        # was not sent as the page went (issue #272). val prints nothing for a read that got no value; wax's answer is
        # in driver.log, unless no app was started.
        local key_held
        key_held=$(val settings.attic.keyFile)
        click_id "sidebar.attic" > /dev/null
        sleep 1.5
        click_id "sidebar.settings" > /dev/null
        if wait_id "settings.attic.keyFile.line" 5; then
            expect_value "a key file refused as the page was left is still explained there" "settings.attic.keyFile.line" \
                "There is no file at ~/.ssh/still_no_key on this Mac, so it was not saved." 3
            if empty_id settings.attic.keyFile; then
                result PASS "the refused key file's field shows what is stored" \
                    "it reads: nothing; log: $(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')"
            else
                result FAIL "the refused key file's field shows what is stored" \
                    "$(app_down "it reads: ${empty_read:-nothing}; log: $(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')")"
            fi
            snap refusal-kept
        else
            result FAIL "a key file refused as the page was left is still explained there" \
                "no settings.attic.keyFile.line; field held: \"$key_held\"; log: $(setting_lines "$typed_since" | tr '\n' '|' | sed 's/|$//')"
            snap refusal-lost
        fi
    else
        result FAIL "a key file refused as the page was left is still explained there" "Advanced did not open"
    fi

    # Again, for the steps after the first count, leaving out the menu that opened the window again.
    v=$((signals + $(applog "$rest_since" | grep -cE "menu opened|menu tracking")))
    result "$([ "$v" -eq 0 ] && echo PASS || echo FAIL)" "the page sets off no menu-open signal, to its last step" \
        "$v 'menu opened' or 'menu tracking' line(s), leaving out the menu that opened the window again"

    # Look step 7: text typed and not sent, MacMosh put behind another app, then a Mac's state line clicked in the
    # menu. The field sends what it holds before the page changes, as it does for a click in the sidebar. Finder is
    # brought forward with open, as try-select.sh does, on a GitHub runner only.
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
        local front behind_before
        into_view settings.spare.name
        clear_field "settings.spare.name" && tool type "Den" > /dev/null
        sleep 0.5
        lim 15 open -a Finder >> "$LOG" 2>&1
        sleep 2
        front=$(wax front | grep '^front' | tail -n 1)
        result "$([[ "$front" == *"active=false"* ]] && echo PASS || echo DIFFERS)" \
            "with Finder brought forward MacMosh is not the active app" "${front:-no answer}"
        # Issue #265: the windows' order before the click. Finder has no window of its own here unless one is open, so
        # MacMosh's window may already be first.
        behind_before=$(order_line)
        settings_step "a value typed and not sent is sent when a state line shows another page" workhorses.json \
            "spare.name=Den" ok state_line_order "Attic" "Attic · Ready" \
            "with MacMosh behind another app, a state line shows its Mac's page" typed-then-state-line
        if [ -z "$behind_after" ]; then
            result NOT-SHOWN "with MacMosh behind another app, the M's line brings its window in front" \
                "Attic's line was not clicked; before: ${behind_before:-no order line}"
        else
            result "$([ "$behind_first" = MacMosh ] && echo PASS || echo DIFFERS)" \
                "with MacMosh behind another app, the M's line brings its window in front" \
                "before the click: ${behind_before:-no order line}; after it: $behind_after"
        fi
        lim 15 osascript -e 'tell application "Finder" to close every window' >> "$LOG" 2>&1 \
            || say "Finder's windows were not closed"
    else
        result NOT-SHOWN "a value typed and not sent is sent when a state line shows another page" \
            "not on a GitHub runner, so no other app is brought forward"
    fi
    stop_app
}

############################################################ in-app updates (issue #231)
# offered_version: the version the update samples offer, the running version's next minor (1.0.0 offers 1.1.0), as
# SampleUpdates.offered works it out. The running version is read as build-app.sh reads it.
offered_version() {
    local v major minor
    v=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' "$root/Sources/MacMoshKit/MacMoshKit.swift")
    IFS=. read -r major minor _ <<< "$v"
    if [ -z "${major:-}" ] || [ -z "${minor:-}" ]; then
        say "no version in Sources/MacMoshKit/MacMoshKit.swift"
        return 1
    fi
    echo "$major.$((minor + 1)).0"
}

# updates_settings: opens Settings from the sidebar and scrolls to the About panel's last line, as settings_sample does,
# so the version row, the lines and the box above it are in the window; false, with a failed check and a picture, when
# the page does not open.
updates_settings() {
    if ! click_id "sidebar.settings" || ! wait_id "settings.heading" 6; then
        result FAIL "Settings in the sidebar opens the page" "no settings.heading"
        snap no-settings
        return 1
    fi
    sleep 1
    # A section still out of view fails the checks that read it, not this step.
    into_view settings.about.credit.1
    return 0
}

# The "window-updates" sample: Attic, Ready, whose About section goes through the update states with stand-ins
# (SampleUpdates): Check Now offers the next minor version with Release Notes, its download takes ten steps 0.6 s apart and
# half a second of staging, and Install and Restart fails after 6 s with the swap's line. It fails when a state's button,
# line or box is not exactly design section 1's, the menu has no "Update to N…" line or it does not show Settings, Release
# Notes or Download does not reach the stand-in, Install and Restart quits the app, or a click in the window sets off the
# menu-open signal.
updates_sample() {
    local n page_since rest_since signals since install_since v idx x y name shown=no
    if ! n=$(offered_version); then
        sample=window-updates
        result FAIL "the offered version is worked out" "no version in Sources/MacMoshKit/MacMoshKit.swift"
        return
    fi
    start_app window-updates || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    page_since=$(moment)
    if ! updates_settings; then stop_app; return; fi
    expect_value "with nothing new the button is Check Now" "settings.about.update.button" "Check Now" 3
    v=$(checked settings.about.update.automatic)
    result "$([ "$v" = "checked 1" ] && echo PASS || echo FAIL)" "the box is ticked when nothing was saved" \
        "settings.about.update.automatic: ${v:-no answer}"
    rest_on_title
    snap updates-nothing

    into_view settings.about.update.button
    click_id "settings.about.update.button" > /dev/null
    expect_value "Check Now finds the newer version" "settings.about.update.line.0" "Version $n is available." 5
    expect_value "a newer version's button is Download" "settings.about.update.button" "Download" 3
    expect_value "a newer version has its Release Notes link" "settings.about.update.releaseNotes" "Release Notes" 3
    rest_on_title
    snap updates-available

    # The menu's one line, above Open MacMosh, shows Settings: clicked while the window shows Attic's page, so it is the
    # line that brings Settings back. The menu it opens is left out of the menu-open count. When the line is missing or
    # does not show Settings, the sidebar does, so the checks after it still read the About section.
    click_id "sidebar.attic" > /dev/null
    sleep 1.5
    signals=$(applog "$page_since" | grep -cE "menu opened|menu tracking")
    if ! open_menu; then
        result FAIL "the menu has the update line" "no menu window within 6 s of the click on the menu-bar item"
    else
        read -r idx x y name <<< "$(max find top "Update to $n" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
        if [ -z "${y:-}" ]; then
            result FAIL "the menu has the update line" "no line starting [Update to $n] in the menu"
            snap_screen updates-menu
            close_menu
        else
            result "$([ "$name" = "Update to ${n}…" ] && echo PASS || echo FAIL)" "the menu has the update line" \
                "line $idx reads: $name"
            snap_screen updates-menu
            say "click on line $idx [$name] at $x,$y"
            tool click "$x" "$y" > /dev/null
            if wait_id "settings.heading" 6; then
                result PASS "the menu's update line shows Settings" "settings.heading found"
                shown=yes
            else
                result FAIL "the menu's update line shows Settings" "no settings.heading; page.headline reads: $(val page.headline)"
            fi
        fi
    fi
    sleep 2.5
    # What the click alone shows, before any into_view below: Settings scrolled so the About panel is in view.
    if [ "$shown" = yes ]; then
        rest_on_title
        snap updates-from-menu
    fi
    if [ "$shown" != yes ]; then
        close_menu
        if ! updates_settings; then stop_app; return; fi
    fi
    rest_since=$(moment)
    into_view settings.about.update.releaseNotes

    since=$(moment)
    click_id "settings.about.update.releaseNotes" > /dev/null
    expect_log "Release Notes opens the release's page" "$since" "sample update opened: v$n"

    # The stand-in's download ends about 6.5 s after the click (ten steps 0.6 s apart, then 0.5 s of staging), so the
    # bar is read and pictured first, about 3 s in.
    into_view settings.about.update.button
    click_id "settings.about.update.button" > /dev/null
    # No run has shown yet whether a SwiftUI ProgressView's identifier reaches the accessibility tree, so a bar not found
    # is a finding (the picture shows it); Cancel and the states after it are the checks that fail.
    if wait_id "settings.about.update.progress" 3; then
        result PASS "Download shows the progress bar" "settings.about.update.progress found"
    else
        result DIFFERS "Download shows the progress bar" "no settings.about.update.progress within 3 s"
    fi
    expect_value "the download has Cancel" "settings.about.update.cancel" "Cancel" 2
    snap updates-downloading
    expect_value "the download ends ready" "settings.about.update.line.0" "Version $n is ready." 14
    expect_value "a ready update's button is Install and Restart" "settings.about.update.button" "Install and Restart" 3
    if gone_id "settings.about.update.automatic" 2; then
        result PASS "a ready update has no box" "no settings.about.update.automatic"
    else
        result FAIL "a ready update has no box" "$(app_down "settings.about.update.automatic is there")"
    fi
    rest_on_title
    snap updates-ready

    # The stand-in's install fails 6 s after the click, so Installing… is read and pictured first. expect_value counts
    # whole seconds, so its 3 s wait ends between 2 and 3 s after the click, well before the failure.
    into_view settings.about.update.button
    install_since=$(moment)
    click_id "settings.about.update.button" > /dev/null
    expect_value "Install and Restart reads Installing… while it runs" "settings.about.update.button" "Installing…" 3
    snap updates-installing
    expect_value "a swap that failed says so" "settings.about.update.line.0" \
        "Couldn't replace MacMosh. The old version is still here." 12
    expect_value "after a failed swap the button is Download" "settings.about.update.button" "Download" 3
    rest_on_title
    snap updates-failed
    v=$(applog "$install_since" | grep -cF "app quitting")
    if kill -0 "$app_pid" 2>/dev/null && [ "$v" -eq 0 ]; then
        result PASS "Install and Restart in the sample never quits" "pid $app_pid is running; no 'app quitting' line"
    else
        result FAIL "Install and Restart in the sample never quits" "running: $(kill -0 "$app_pid" 2>/dev/null && echo yes || echo no); $v 'app quitting' line(s)"
    fi

    v=$((signals + $(applog "$rest_since" | grep -cE "menu opened|menu tracking")))
    result "$([ "$v" -eq 0 ] && echo PASS || echo FAIL)" "the About section's clicks set off no menu-open signal" \
        "$v 'menu opened' or 'menu tracking' line(s), leaving out the menu that showed the update line"
    stop_app
}

# The "window-updates-current" sample: Attic, Ready, started as if the offered version had not been installed. It fails
# when that line is not there at first, Check Now with nothing newer does not say MacMosh is up to date (and drop the
# line), the words stay after the page was left, or the box does not save checksForUpdates false into the sample's own
# settings.json with the page's log line.
updates_current_sample() {
    local n v since file
    if ! n=$(offered_version); then
        sample=window-updates-current
        result FAIL "the offered version is worked out" "no version in Sources/MacMoshKit/MacMoshKit.swift"
        return
    fi
    start_app window-updates-current || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    if ! updates_settings; then stop_app; return; fi
    expect_value "a version that was not installed says so" "settings.about.update.line.0" "Version $n wasn't installed." 3
    expect_value "after a version that was not installed the button is Check Now" "settings.about.update.button" "Check Now" 3
    rest_on_title
    snap updates-not-installed

    into_view settings.about.update.button
    click_id "settings.about.update.button" > /dev/null
    expect_value "Check Now with nothing newer says MacMosh is up to date" "settings.about.update.beside" \
        "MacMosh is up to date." 5
    if gone_id "settings.about.update.line.0" 2; then
        result PASS "being up to date drops the not-installed line" "no settings.about.update.line.0"
    else
        result FAIL "being up to date drops the not-installed line" "$(app_down "line.0 reads: $(val settings.about.update.line.0)")"
    fi
    rest_on_title
    snap updates-up-to-date

    click_id "sidebar.attic" > /dev/null
    sleep 1.5
    if ! updates_settings; then stop_app; return; fi
    if wait_id "settings.about.update.button" 3 && gone_id "settings.about.update.beside" 2; then
        result PASS "MacMosh is up to date goes when the page is left" "no settings.about.update.beside"
    else
        result FAIL "MacMosh is up to date goes when the page is left" "$(app_down "beside reads: $(val settings.about.update.beside)")"
    fi

    into_view settings.about.update.automatic
    since=$(moment)
    click_id "settings.about.update.automatic" > /dev/null
    expect_log "the box logs its save as a setting" "$since" "window action: setting ok"
    v=""
    if file=$(settings_file settings.json window-updates-current); then
        v=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("checksForUpdates"))' "$file" 2>/dev/null)
    fi
    result "$([ "$v" = False ] && echo PASS || echo FAIL)" "the box saves into the sample's settings.json" \
        "checksForUpdates: ${v:-nothing} in ${file:-no settings.json of the sample}"
    v=$(checked settings.about.update.automatic)
    result "$([ "$v" = "checked 0" ] && echo PASS || echo FAIL)" "the box shows what was saved" \
        "settings.about.update.automatic: ${v:-no answer}"
    stop_app
}

# The "window-updates-elsewhere" sample: Attic, Ready, offered a version this copy can't install (as from a disk image).
# It fails when Check Now does not show the offer with the grey line that says why, or Download does not open the
# release's page (the stand-in's log line) or shows a progress bar.
updates_elsewhere_sample() {
    local n since v
    if ! n=$(offered_version); then
        sample=window-updates-elsewhere
        result FAIL "the offered version is worked out" "no version in Sources/MacMoshKit/MacMoshKit.swift"
        return
    fi
    start_app window-updates-elsewhere || return
    if ! open_window; then stop_app; return; fi
    sleep 1
    if ! updates_settings; then stop_app; return; fi
    into_view settings.about.update.button
    click_id "settings.about.update.button" > /dev/null
    expect_value "Check Now finds the newer version" "settings.about.update.line.0" "Version $n is available." 5
    expect_value "a copy outside Applications says why it can't update itself" "settings.about.update.line.1" \
        "Move MacMosh to Applications to update from here." 3
    expect_value "it still offers Download" "settings.about.update.button" "Download" 3
    rest_on_title
    snap updates-elsewhere

    into_view settings.about.update.button
    since=$(moment)
    click_id "settings.about.update.button" > /dev/null
    expect_log "Download where the app can't update itself opens the release's page" "$since" "sample update opened: v$n"
    if absent_id "settings.about.update.progress"; then
        result PASS "Download where the app can't update itself downloads nothing" "no settings.about.update.progress"
    else
        result FAIL "Download where the app can't update itself downloads nothing" \
            "$(app_down "settings.about.update.progress is there")"
    fi
    stop_app
}

############################################################ a regular app (issue #241)
# The helpers regular_app's steps use; window_keys, forms_sample, six_desks and window_names_sample use some of them
# too. None records a check, except command_q_hides, which records the one it is given.

# alive: true while the app started last runs. A process that has ended and that the shell has not reaped yet (state Z)
# counts as ended, which kill -0 would not tell.
alive() {
    local st
    [ -n "$app_pid" ] || return 1
    st=$(ps -o stat= -p "$app_pid" 2>/dev/null | tr -d ' ')
    [ -n "$st" ] && [ "${st#Z}" = "$st" ]
}

# has <line> <word>: true when the line holds that word ("hidden=true" in app_state's line).
has() {
    case " $1 " in *" $2 "*) return 0 ;; esac
    return 1
}

# wait_state <word> <seconds>: until app_state's line holds that word; prints the last line read ("no app line" when
# windowtool found no app).
wait_state() {
    local deadline=$((SECONDS + $2)) s
    while :; do
        s=$(app_state)
        has "$s" "$1" && { echo "$s"; return 0; }
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    echo "${s:-no app line}"
    return 1
}

# first_kind <skip|gone>: the result for the first check of a step that is not done. FAIL when MacMosh was found gone
# just before that step (gone); NOT-SHOWN when an earlier step's row already says why (skip). The step's other checks
# are NOT-SHOWN either way.
first_kind() { if [ "$1" = gone ]; then echo FAIL; else echo NOT-SHOWN; fi; }

# title_click: a posted click on the middle of the window's title bar, as open_window does; false when the app has no
# MacMosh window to click.
title_click() {
    local fx fy fw
    read -r _ fx fy fw _ <<< "$(wax frame | grep '^frame' | tail -n 1)"
    if [ -z "${fw:-}" ]; then say "no window frame for a click on the title bar"; return 1; fi
    say "click on the window's title bar at $((fx + fw / 2)),$((fy + 12))"
    tool click "$((fx + fw / 2))" "$((fy + 12))" > /dev/null
}

# bars_now: menu-ax.applescript's bars line ("bars 5 1"). When it gives none, osascript's own answer and its exit status
# instead ("max bars gave no bars line: osascript said: <answer> (exit 1)"), leaving out max's own log line, so a
# detail says why.
bars_now() {
    local r b answer ex
    r=$(max bars)
    b=$(grep '^bars' <<< "$r" | tail -n 1)
    if [ -n "$b" ]; then echo "$b"; return 0; fi
    answer=$(grep -v ' drv max\[' <<< "$r" | tr '\n' ' ' | sed 's/ *$//')
    ex=$(sed -n 's/.* drv max\[bars\] exit=\([0-9]*\).*/\1/p' <<< "$r" | tail -n 1)
    echo "max bars gave no bars line: osascript said: ${answer:-nothing}${ex:+ (exit $ex)}"
}

# two_bars <line>: true when bars_now's line lists exactly two menu bars, one of them with one item (MacMosh's own and
# the M's).
two_bars() {
    local n1 n2 more
    case "$1" in "bars "*) read -r _ n1 n2 more <<< "$1" ;; *) return 1 ;; esac
    [ -n "${n2:-}" ] && [ -z "${more:-}" ] && { [ "$n1" = 1 ] || [ "$n2" = 1 ]; }
}

# one_item_bar <line>: true when bars_now's line lists a menu bar with exactly one item (the M's); false for any other
# line, an osascript answer included (issue #241).
one_item_bar() {
    case "$1" in "bars"*) ;; *) return 1 ;; esac
    case " ${1#bars} " in *" 1 "*) return 0 ;; esac
    return 1
}

# bars_read <reads>: bars_now until it gives a bars line with a count in it, at most that many reads 0.5 s apart.
# bars_got is the last line it gave, and bars_reads how many reads were made; true when a line with a count came. Once,
# in window-dark (macos-26) on pull request #464, System Events answered "Can't get menu bar 1 of process "MacMosh".
# Invalid index. (-1719)" to the one read, with MacMosh a regular app in front, while the same read gave bars 5 1 earlier
# and later in that job (issue #469). So an answer with no count, an error or a bars line with none (as wait_m_bar takes
# it), is read again. A line with a count is System Events' answer and is never read again, so what counts as two bars
# is the same as for one read. Reads only, no click. Called as it is, not in $( ), so that both values reach the caller.
bars_got=""
bars_reads=0
bars_read() {
    bars_reads=0
    while :; do
        bars_got=$(bars_now)
        bars_reads=$((bars_reads + 1))
        case "$bars_got" in "bars "[0-9]*) return 0 ;; esac
        [ "$bars_reads" -ge "$1" ] && return 1
        sleep 0.5
    done
}

# full_screen_bars: window-forms' check "the full-screen picture shows MacMosh's Dock icon and menu bar" (regular-app
# design 7.2), at the keys-screen picture of the whole screen with the window in front. app_state says policy=regular
# and active=true, and, read only with MacMosh in front, bars_now lists two menu bars, one of them the M's, as in
# regular_app's first check. Reads only, no click: menu-ax.applescript's bars counts each bar's items and is expected
# to open no menu and so to write nothing to the log forms_sample reads from keys_since. Apple's pages read for the
# design do not say whether an accessibility read of a menu bar does that; the first run settles it (a menu tracking
# line here would fail "the editing keys set off no menu-open signal"). The bars are read through bars_read, so one
# answer with no bars line in it is read again before the check is judged (issue #469); the detail says how many reads.
full_screen_bars() {
    local ks="the full-screen picture shows MacMosh's Dock icon and menu bar" state bars
    state=$(wait_state active=true 3)
    snap_screen keys-screen
    bars="menu bars not read: MacMosh was not in front"
    if has "$state" active=true; then
        bars_read 3
        bars="$bars_got; max bars asked $bars_reads time(s), at most 3"
    fi
    if has "$state" policy=regular && has "$state" active=true && two_bars "$bars_got"; then
        result PASS "$ks" "$state; $bars"
    else
        result FAIL "$ks" "wanted policy=regular, active=true and two bars, one with one item: $state; $bars"
    fi
}

# from_text <text>: of the lines on stdin, the last that holds the text, from the text on; nothing when none does.
from_text() { awk -v t="$1" 'index($0, t) { l = substr($0, index($0, t)) } END { if (l != "") print l }'; }

# end_strays <id to leave>: pids is pgrep -x MacMosh's list on one line. For each other id, ps -o pid=,command= -p <id>
# is read first; only when its command is this run's app ($APP/Contents/MacOS/MacMosh) is that process ended, by its
# id, and otherwise nothing is ended. strays says, for each other id, what ps read and what was done; it is empty when
# pgrep listed no other id.
end_strays() {
    local id line
    strays=""
    pids=$(pgrep -x MacMosh | tr '\n' ' ' | sed 's/ *$//')
    for id in $pids; do
        [ "$id" = "$1" ] && continue
        line=$(ps -o pid=,command= -p "$id" | sed 's/^ *//; s/^\([0-9]*\)  */\1 /')
        case "$line" in
            "$id $APP/Contents/MacOS/MacMosh" | "$id $APP/Contents/MacOS/MacMosh "*)
                say "end MacMosh process $id, a copy of this run's app: $line"
                kill "$id" 2>/dev/null
                strays="${strays:+$strays; }ended $id, which ps read as: $line" ;;
            *)
                strays="${strays:+$strays; }did not end $id, which ps read as: ${line:-nothing}" ;;
        esac
    done
}

# one_process (regular-app design 7.2: a second open leaves exactly one MacMosh process): true when pgrep -x MacMosh
# lists exactly one id, $app_pid. Otherwise "a second MacMosh started", and each other id is ended as end_strays says.
# one_said says what was read, for the check's detail.
one_process() {
    end_strays "$app_pid"
    if [ -n "$app_pid" ] && [ "$pids" = "$app_pid" ]; then
        one_said="one MacMosh process, $app_pid"
        return 0
    fi
    if [ -n "$strays" ]; then
        one_said="a second MacMosh started: pgrep -x MacMosh lists [$pids], the app started here is ${app_pid:-none}; $strays"
    else
        one_said="pgrep -x MacMosh lists [$pids], not only ${app_pid:-the app started here}"
    fi
    return 1
}

# design_menu <line>: true when a main-menu line ("main menu: MacMosh[cmd-,>…,cmd-h>hide:,…] File[cmd-w>…] …",
# MenuLog.mainMenu, debug builds) is design 1.2's as ruling 1 reads it (regular-app design 7.2): the titles are exactly
# MacMosh File Edit Window; File holds exactly one key, cmd-w, alone or followed by ">" and its action (File > Close is a
# button that is disabled while it closes nothing, since commit 6f3a25e, and a disabled item has no action in the
# menu; the two File > Close checks cover what it does); Edit has cmd-z, shift-cmd-z,
# cmd-x, cmd-c, cmd-v and cmd-a, Window cmd-m, and MacMosh cmd-, cmd-h and opt-cmd-h, each followed by ">" and an
# action; and no key is cmd-q. Other keys macOS adds are allowed (design 1.2). Otherwise it prints what it missed. A key
# can be a comma (cmd-,) or a space, so a menu's keys are the text between its brackets, and a key is found by what
# comes before it: the bracket or the comma that joins it to the key before.
design_menu() {
    perl -e '
        my $l = shift;
        my (@miss, @titles, %keys);
        $l =~ s/^.*?main menu: // or do { print "not a main menu line\n"; exit 1 };
        while ($l =~ /\G\s*([^\s\[\]]+)\[(.*?)\](?=\s+[^\s\[\]]+\[|\s*$)/gc) { push @titles, $1; $keys{$1} = $2; }
        my $rest = substr($l, pos($l) // 0);
        push @miss, "not read as menus from: $rest" if $rest !~ /^\s*$/;
        my $t = join(" ", @titles);
        push @miss, "the titles are [$t], not [MacMosh File Edit Window]" if $t ne "MacMosh File Edit Window";
        push @miss, "File holds [" . ($keys{File} // "no File menu") . "], not cmd-w alone, with or without its action"
            if ($keys{File} // "") !~ /^cmd-w(?:>[^,]+)?$/;
        for my $w (["Edit", "cmd-z"], ["Edit", "shift-cmd-z"], ["Edit", "cmd-x"], ["Edit", "cmd-c"], ["Edit", "cmd-v"],
                   ["Edit", "cmd-a"], ["Window", "cmd-m"], ["MacMosh", "cmd-,"], ["MacMosh", "cmd-h"],
                   ["MacMosh", "opt-cmd-h"]) {
            my ($m, $k) = @$w;
            push @miss, "$m has no $k with an action" unless ($keys{$m} // "") =~ /(?:^|,)\Q$k\E>[^,]/;
        }
        for my $m (@titles) { push @miss, "$m has cmd-q" if $keys{$m} =~ /(?:^|,)cmd-q(?:>|,|$)/; }
        if (@miss) { print join("; ", @miss), "\n"; exit 1; }
    ' "$1"
}

# ra_open_again <check> <picture> [shown] (Gate A4): a second open with open(1), with the sample's two variables and no
# -n ("-n Open a new instance of the application(s) even if one is already running.", regular-app design [S40]). PASS
# when, within 10 s, the app has one MacMosh window and the log has app reopened (with shown, also app_state's
# hidden=false), and one_process holds. Nobody has seen yet how many windows the accessibility API counts for a
# hidden app, or whether the open shows exactly one, so the detail has both counts, before and after. Each of steps 6 and
# 8 starts from a hidden MacMosh (closed, or after Command-Q); when app_state does not say hidden=true before the open,
# the open is still sent and a miss still FAILs, but what would have been a PASS is NOT-SHOWN, since that reopen was
# not the one the check names. Both calls pass shown: closing the window hides MacMosh (rule 5), and the accessibility
# count reads 1 for a hidden app's window, so on the count alone the check after a close could pass while MacMosh stays
# hidden.
ra_open_again() {
    local before before_state since out st n state reopened=0 ok=0 deadline log miss="" detail
    before_state=$(app_state)
    before="windows=$(windows); ${before_state:-no app line}"
    since=$(moment)
    say "open the app a second time: open --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR=$support_dir $APP"
    out=$(lim 20 open --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR="$support_dir" "$APP" 2>&1)
    st=$?
    [ -n "$out" ] && say "open said: $out"
    deadline=$((SECONDS + 10))
    while :; do
        n=$(windows)
        state=$(app_state)
        if [ "$reopened" -eq 0 ] && grep -qF "app reopened" <<< "$(applog "$since")"; then reopened=1; fi
        ok=0
        if [ "$n" = 1 ] && [ "$reopened" -eq 1 ]; then ok=1; fi
        if [ "${3:-}" = shown ] && ! has "$state" hidden=false; then ok=0; fi
        [ "$ok" -eq 1 ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    log=$(applog "$since")
    [ "$n" = 1 ] || miss="windows=${n:-?}, not 1"
    [ "$reopened" -eq 1 ] || miss="${miss:+$miss; }no app reopened line"
    if [ "${3:-}" = shown ] && ! has "$state" hidden=false; then miss="${miss:+$miss; }not hidden=false"; fi
    one_process || miss="${miss:+$miss; }$one_said"
    detail="windows=${n:-?}; ${state:-no app line}; app reopened: $(grep -cF "app reopened" <<< "$log"), window opened: $(grep -cF "window opened" <<< "$log") line(s); $one_said; before the open: $before"
    [ "$st" -ne 0 ] && detail="open exited $st (${out:-no output}); $detail"
    if [ -z "$miss" ] && ! has "$before_state" hidden=true; then
        result NOT-SHOWN "$1" "MacMosh was not hidden before the open; $detail"
    elif [ -z "$miss" ]; then
        result PASS "$1" "$detail"
    else
        result FAIL "$1" "within 10 s: $miss; $detail"
    fi
    snap_screen "$2"
}

# Step 1: the start, with the window kept open. The menu bars are read only with MacMosh in front. Apple's pages read for
# the design do not say how System Events numbers a regular app's menu bars (regular-app design risk 20), nor whether it
# lists them for an app that is not in front; this step's bars line shows what it lists with MacMosh in front.
ra_launch() {
    local c="MacMosh is a regular app at launch" since state act front_state="" bars why="" detail
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; return 0; fi
    since=$(moment)
    if ! start_app no-workhorses keep; then
        stop="the app did not start, or its window did not open at launch (see: the app starts, the window opens at launch)"
        result NOT-SHOWN "$c" "$stop"
        return 0
    fi
    launch_since=$since
    state=$(app_state)
    act=$(applog "$since" | from_text "activation policy:")
    has "$state" policy=regular || why="app_state does not say policy=regular"
    [ "$act" = "activation policy: regular" ] || why="${why:+$why; }the log has no activation policy: regular"
    if title_click && front_state=$(wait_state active=true 5); then front=1; fi
    detail="${state:-no app line}; log: ${act:-no activation policy line}"
    if [ "$front" -eq 1 ]; then
        bars=$(bars_now)
        if ! two_bars "$bars"; then
            why="${why:+$why; }max bars does not list two bars, one of them with one item"
        fi
        detail="$detail; $bars; in front: $front_state"
    else
        detail="$detail; MacMosh came to the front: not within 5 s of a click on its title bar (${front_state:-no title bar found}), so its menu bars were not read"
    fi
    if [ -n "$why" ]; then
        result FAIL "$c" "$why; $detail"
    elif [ "$front" -eq 0 ]; then
        result NOT-SHOWN "$c" "$detail"
    else
        result PASS "$c" "$detail"
    fi
    snap_screen launch
}

# Step 2 (Gate A3, ruling 1): the newest main-menu line since the start. The debug build writes two each time the window
# opens, the second about 2 s after the first, so it waits up to 5 s for the second. Then whether the app hid View and
# Help: MainMenuTrim writes main menu hid: with the titles it hid each time it hides one (debug builds).
ra_main_menu() {
    local c="the main menu is the design's" h="the app hid the View and Help menus" deadline log line miss hids t last
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; result NOT-SHOWN "$h" "$2"; return 0; fi
    deadline=$((SECONDS + 5))
    while :; do
        log=$(applog "$launch_since")
        [ "$(grep -cF "main menu: " <<< "$log")" -ge 2 ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 1
    done
    line=$(from_text "main menu: " <<< "$log")
    if [ -z "$line" ]; then
        result FAIL "$c" "no main menu: line in the log since the start"
    elif miss=$(design_menu "$line"); then
        result PASS "$c" "$line"
    else
        result FAIL "$c" "$miss; $line"
    fi
    hids=$(grep -F "main menu hid: " <<< "$log" | sed 's/.*main menu hid: //' |
        awk -F ', ' '{ for (i = 1; i <= NF; i++) print $i }')
    miss=""
    for t in View Help; do grep -qxF "$t" <<< "$hids" || miss="${miss:+$miss, }$t"; done
    last=$(from_text "main menu hid: " <<< "$log")
    line="$(grep -cF "main menu hid: " <<< "$log") main menu hid: line(s) since the start; the last: ${last:-none}"
    if [ -z "$miss" ]; then result PASS "$h" "$line"; else result FAIL "$h" "never named: $miss; $line"; fi
}

# Step 3 (Review Focus 5): each of MacMosh's own menus opened with a posted click, pictured, and closed with Escape. The
# menu-layer windows are never counted here. Whether menutool's count includes a menu of MacMosh's own menu bar has not
# been measured, and the design does not cover it, so nothing here relies on that count.
ra_menu_bar() {
    local c="a click in MacMosh's menu bar logs no menu opened" since pair t word x y clicked="" missed="" log opened mm others detail
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; return 0; fi
    if [ "$front" -eq 0 ]; then
        result NOT-SHOWN "$c" "MacMosh did not come to the front at the start, so its menu bar's places are not known"
        return 0
    fi
    since=$(moment)
    for pair in MacMosh:macmosh File:file Edit:edit Window:window; do
        t=${pair%%:*}
        read -r word x y <<< "$(max appbar "$t" | grep -E '^(appbar|notfound)' | tail -n 1)"
        if [ "$word" != appbar ] || [ -z "${y:-}" ]; then
            missed="${missed:+$missed, }$t [${word:-no answer}; $(bars_now)]"
            continue
        fi
        say "open MacMosh's $t menu: click at $x,$y"
        tool click "$x" "$y" > /dev/null
        sleep 1
        snap_screen "${pair#*:}-menu"
        tool keys 53 1 300 > /dev/null
        clicked="$clicked $t"
    done
    log=$(applog "$since")
    opened=$(grep -cF "menu opened" <<< "$log")
    mm=$(grep -cF "menu tracking: object=mainMenu" <<< "$log")
    others=$(grep -F "menu tracking: " <<< "$log" | grep -vcF "object=mainMenu")
    detail="clicked:${clicked:- none}; not in the menu bar: ${missed:-none}; since the first click: $opened menu opened, $mm menu tracking: object=mainMenu, $others other menu tracking line(s)"
    # A title not found fails the check whatever the log says: its picture is missing. Only the absence of the
    # main-menu tracking line is a finding.
    if [ "$opened" -ne 0 ]; then
        result FAIL "$c" "$detail: $(grep -E "menu opened|menu tracking" <<< "$log" | sed 's/.*menu /menu /' | tr '\n' '|')"
    elif [ -n "$missed" ]; then
        result FAIL "$c" "$detail"
    elif [ "$mm" -eq 0 ]; then
        result DIFFERS "$c" "$detail"
    else
        result PASS "$c" "$detail"
    fi
}

# Step 4: About MacMosh in the MacMosh menu opens Settings at its About section (design 1.2).
ra_about() {
    local c="About MacMosh opens Settings at About" word x y about ax ay
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; return 0; fi
    if [ "$front" -eq 0 ]; then
        result NOT-SHOWN "$c" "MacMosh did not come to the front at the start, so its menu bar's places are not known"
        return 0
    fi
    read -r word x y <<< "$(max appbar MacMosh | grep -E '^(appbar|notfound)' | tail -n 1)"
    if [ "$word" != appbar ] || [ -z "${y:-}" ]; then
        result FAIL "$c" "no MacMosh item in MacMosh's menu bar: max appbar MacMosh read: ${word:-nothing}"
        return 0
    fi
    say "open MacMosh's MacMosh menu: click at $x,$y"
    tool click "$x" "$y" > /dev/null
    sleep 1
    about=$(max appitem MacMosh "About MacMosh" | grep -E '^(found|notfound)' | tail -n 1)
    read -r word ax ay _ <<< "$about"
    if [ "$word" != found ] || [ -z "${ay:-}" ]; then
        tool keys 53 1 300 > /dev/null
        result FAIL "$c" "no About MacMosh row in the open MacMosh menu: max appitem read: ${about:-nothing}"
        return 0
    fi
    say "click on About MacMosh at $ax,$ay"
    tool click "$ax" "$ay" > /dev/null
    if wait_id settings.about.heading 5; then
        result PASS "$c" "$about; settings.about.heading found"
    else
        tool keys 53 1 300 > /dev/null
        result FAIL "$c" "clicked [$about]; no settings.about.heading within 5 s; windows=$(windows); $(app_state)"
    fi
}

# Step 5 (design rule 5): the close button closes the window and hides MacMosh, which keeps running.
ra_close() {
    local c="closing the window hides MacMosh" cx cy n state deadline miss=""
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; return 0; fi
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if [ -z "${cy:-}" ]; then
        result FAIL "$c" "no close button found; windows=$(windows); $(app_state)"
        return 0
    fi
    say "close the window: click on its close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    deadline=$((SECONDS + 5))
    while :; do
        n=$(windows)
        state=$(app_state)
        [ "$n" = 0 ] && has "$state" hidden=true && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    [ "$n" = 0 ] || miss="windows=${n:-?}, not 0"
    has "$state" hidden=true || miss="${miss:+$miss; }not hidden=true"
    alive || miss="${miss:+$miss; }the process ended"
    if [ -z "$miss" ]; then
        result PASS "$c" "windows=0; $state; pid $app_pid still there"
    else
        result FAIL "$c" "within 5 s: $miss; windows=${n:-?}; ${state:-no app line}"
    fi
    snap_screen after-close
}

# Step 6 (Gate A4): a second open with the window closed and MacMosh hidden.
ra_open_closed() {
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "a second open shows the window (closed)" "$2"; return 0; fi
    ra_open_again "a second open shows the window (closed)" reopened-closed shown
}

# Step 7 (design rule 6): Command-Q with the window in front hides MacMosh (command_q_hides).
ra_command_q() {
    local c="Command-Q hides MacMosh and leaves it running"
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; return 0; fi
    command_q_hides "$c" after-command-q
}

# command_q_hides <check> <picture> (design rule 6): Command-Q with the window in front hides MacMosh and leaves it
# running. A posted key reaches only the active app (ruling 6, regular-app design risk 21), so it is pressed only once
# app_state says MacMosh is active after a click on its title bar; NOT-SHOWN otherwise. It fails unless the process
# still runs, app_state says hidden=true and the log has app hidden. Then a picture of the whole screen. Used by
# regular_app's step 7 and by window_keys.
command_q_hides() {
    local c=$1 front_state since state n hid=0 miss=""
    if ! title_click || ! front_state=$(wait_state active=true 5); then
        result NOT-SHOWN "$c" "MacMosh did not come to the front within 5 s of a click on its title bar, so Command-Q was not pressed: ${front_state:-no title bar found}; windows=$(windows)"
        return 0
    fi
    since=$(moment)
    tool chord q cmd > /dev/null
    sleep 3
    state=$(app_state)
    n=$(windows)
    wait_log "$since" "app hidden" 5 > /dev/null && hid=1
    alive || miss="the process ended"
    has "$state" hidden=true || miss="${miss:+$miss; }not hidden=true"
    [ "$hid" -eq 1 ] || miss="${miss:+$miss; }no app hidden line in the log"
    if [ -z "$miss" ]; then
        result PASS "$c" "pid $app_pid still there; $state; log: app hidden; windows=${n:-?}"
    else
        result FAIL "$c" "$miss; ${state:-no app line}; windows=${n:-?}"
    fi
    snap_screen "$2"
}

# Step 8: a second open while MacMosh is hidden with its window open; it must also show MacMosh again.
ra_open_hidden() {
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "a second open shows the window (hidden)" "$2"; return 0; fi
    ra_open_again "a second open shows the window (hidden)" reopened-hidden shown
}

# Step 9 (Review Focus 2) and the coordinator's check after it: Command-Q with no window. Command-W closes the window,
# which hides MacMosh (rule 5); an activate event is meant to bring it to the front with no window, though no page the
# design quotes says what an activate event does to a hidden app with no window. When it does not (a window shows, or
# MacMosh is not in front with no window within 5 s), the step is NOT-SHOWN, saying what happened, or FAIL when
# one_process found a second MacMosh after the event; then Command-Q. Nothing in Apple's pages says whether a scene's
# commands stay in the main menu while its window is closed, so the main-menu line the debug build writes at that
# Command-Q, right after app hidden, is read as step 2's was.
ra_command_q_no_window() {
    local c="Command-Q with no window hides MacMosh" m="the main menu is the design's with the window closed"
    local front_state n out st state one=0 since pressed deadline log line hid miss="" detail
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$c" "$2"; result NOT-SHOWN "$m" "$2"; return 0; fi
    if [ -z "$bundle_id" ]; then
        result NOT-SHOWN "$c" "no CFBundleIdentifier read from $APP/Contents/Info.plist, so no activate event"
        result NOT-SHOWN "$m" "Command-Q was not pressed (see: $c)"
        return 0
    fi
    if ! title_click || ! front_state=$(wait_state active=true 5); then
        result NOT-SHOWN "$c" "MacMosh did not come to the front within 5 s of a click on its title bar, so Command-W was not pressed: ${front_state:-no title bar found}; windows=$(windows)"
        result NOT-SHOWN "$m" "Command-Q was not pressed (see: $c)"
        return 0
    fi
    tool chord w cmd > /dev/null
    n=$(wait_windows 0 5)
    if [ "$n" != 0 ]; then
        # Hidden, the close ran and only the count is in doubt, as at the start; not hidden (or no line), Command-W did
        # not close the window.
        state=$(app_state)
        if has "$state" hidden=true; then
            result NOT-SHOWN "$c" "Command-W left windows=$n after 5 s with MacMosh hidden, so there was no state with no window: $state"
        else
            result FAIL "$c" "Command-W did not close the window: windows=$n after 5 s; ${state:-no app line}"
        fi
        result NOT-SHOWN "$m" "Command-Q was not pressed (see: $c)"
        return 0
    fi
    say "bring MacMosh to the front: tell application id $bundle_id to activate"
    out=$(lim 20 osascript -e "tell application id \"$bundle_id\" to activate" 2>&1)
    st=$?
    one_process || one=1
    deadline=$((SECONDS + 5))
    while :; do
        state=$(app_state)
        n=$(windows)
        [ -n "$n" ] && [ "$n" != 0 ] && break
        [ "$n" = 0 ] && has "$state" active=true && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    detail="osascript exit $st${out:+ ($out)}; $one_said"
    if [ "$n" != 0 ] || ! has "$state" active=true; then
        if [ -n "$n" ] && [ "$n" != 0 ]; then
            detail="a window showed after the activate event: windows=$n; ${state:-no app line}; $detail"
        else
            detail="MacMosh was not in front with no window within 5 s of the activate event: windows=${n:-?}; ${state:-no app line}; $detail"
        fi
        if [ "$one" -eq 1 ]; then result FAIL "$c" "$detail"; else result NOT-SHOWN "$c" "$detail"; fi
        result NOT-SHOWN "$m" "Command-Q was not pressed (see: $c)"
        return 0
    fi
    since=$(moment)
    pressed=$SECONDS
    tool chord q cmd > /dev/null
    sleep 3
    state=$(app_state)
    n=$(windows)
    # The first main-menu line after app hidden: the two are written one after the other at Command-Q. Lines before
    # app hidden (the second line of the window's opening in step 8 can fall in the second before the press) are not it.
    deadline=$((pressed + 5))
    while :; do
        log=$(applog "$since")
        line=$(awk '/app hidden/ { h = 1; next } h && index($0, "main menu: ") { print substr($0, index($0, "main menu: ")); exit }' <<< "$log")
        [ -n "$line" ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    hid=$(grep -cF "app hidden" <<< "$log")
    alive || miss="the process ended"
    has "$state" hidden=true || miss="${miss:+$miss; }not hidden=true"
    [ "$hid" -ge 1 ] || miss="${miss:+$miss; }no app hidden line in the log"
    [ "$one" -eq 0 ] || miss="${miss:+$miss; }$one_said"
    detail="${state:-no app line}; windows=${n:-?}; app hidden: $hid line(s); after the activate: osascript exit $st${out:+ ($out)}, $one_said"
    if [ -z "$miss" ]; then
        result PASS "$c" "pid $app_pid still there; $detail"
    else
        result FAIL "$c" "$miss; $detail"
    fi
    if [ -z "$line" ]; then
        result FAIL "$m" "no main menu: line after app hidden within 5 s of Command-Q; app hidden: $hid line(s), main menu: $(grep -cF "main menu: " <<< "$log") line(s) since the second before the press"
    elif miss=$(design_menu "$line"); then
        result PASS "$m" "$line"
    else
        result FAIL "$m" "$miss; $line"
    fi
}

# Step 10 (design 1.4): the M's Quit MacMosh shows no key, and quits. MacMosh is hidden with no window here, so the M's
# menu opening at all is Gate A6.
ra_quit_from_m() {
    local k="the M's Quit MacMosh has no key" q="the M's Quit MacMosh quits"
    local found word idx x y name attrs ch mods since deadline quit_log=0 miss=""
    if [ -n "${1:-}" ]; then result "$(first_kind "$1")" "$k" "$2"; result NOT-SHOWN "$q" "$2"; return 0; fi
    if ! open_menu; then
        result NOT-SHOWN "$k" "the M's menu did not open within 6 s of the click (Gate A6), with MacMosh: $(app_state)"
        result NOT-SHOWN "$q" "the M's menu did not open (see: $k)"
        close_menu
        return 0
    fi
    found=$(max find top "Quit MacMosh" | grep -E '^(found|notfound)' | tail -n 1)
    read -r word idx x y name <<< "$found"
    if [ "$word" != found ] || [ -z "${y:-}" ]; then
        result FAIL "$k" "no Quit MacMosh row in the M's menu: max find read: ${found:-nothing}"
        result NOT-SHOWN "$q" "no Quit MacMosh row to click (see: $k)"
        close_menu
        return 0
    fi
    attrs=$(max attrs top "$idx")
    ch=$(grep '^AXMenuItemCmdChar=' <<< "$attrs" | head -n 1)
    mods=$(grep '^AXMenuItemCmdModifiers=' <<< "$attrs" | head -n 1)
    if [ "$ch" = "AXMenuItemCmdChar=" ]; then
        result PASS "$k" "row $idx [$name]: $ch; ${mods:-no AXMenuItemCmdModifiers line}"
    elif [ -z "$ch" ]; then
        result FAIL "$k" "row $idx [$name]: no AXMenuItemCmdChar line; max attrs read: $(head -n 3 <<< "$attrs" | tr '\n' '|')"
    else
        result FAIL "$k" "row $idx [$name]: $ch; ${mods:-no AXMenuItemCmdModifiers line}"
    fi
    since=$(moment)
    say "click on Quit MacMosh at $x,$y"
    tool click "$x" "$y" > /dev/null
    deadline=$((SECONDS + 5))
    while alive && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    if alive; then miss="the process is still running 5 s after the click: $(app_state)"; fi
    wait_log "$since" "app quitting" 5 > /dev/null && quit_log=1
    [ "$quit_log" -eq 1 ] || miss="${miss:+$miss; }no app quitting line in the log"
    if [ -z "$miss" ]; then
        result PASS "$q" "the process ended within 5 s; log: app quitting"
    else
        result FAIL "$q" "$miss"
    fi
    if ! alive; then
        wait "$app_pid" 2>/dev/null
        app_pid=""
    fi
}

# Step 11 (design rule 7): a fresh start, then a quit Apple event, the nearest a runner gets to the Dock's Quit (design
# 7.2). The event is sent by bundle identifier. Which copy that reaches, and whether it starts one when none runs, is not
# covered by the design's sources; pgrep after the event shows it, and any copy found then is ended as in one_process.
ra_quit_event() {
    local c="a quit Apple event quits" since out st deadline quit_log=0 miss="" detail after
    if [ -z "$bundle_id" ]; then
        result NOT-SHOWN "$c" "no CFBundleIdentifier read from $APP/Contents/Info.plist, so no quit event"
        return 0
    fi
    if ! start_app no-workhorses; then
        result NOT-SHOWN "$c" "the app did not start again (see: the app starts, the window opens at launch)"
        return 0
    fi
    since=$(moment)
    say "send the app a quit event: tell application id $bundle_id to quit"
    out=$(lim 20 osascript -e "tell application id \"$bundle_id\" to quit" 2>&1)
    st=$?
    deadline=$((SECONDS + 10))
    while alive && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    if alive; then
        miss="the process is still running 10 s after the event: $(app_state)"
    else
        wait "$app_pid" 2>/dev/null
        app_pid=""
    fi
    wait_log "$since" "app quitting" 5 > /dev/null && quit_log=1
    [ "$quit_log" -eq 1 ] || miss="${miss:+$miss; }no app quitting line in the log"
    # Afterwards no MacMosh runs. The app started here, if it is still running, is left to stop_app below.
    end_strays "$app_pid"
    [ -z "$strays" ] || miss="${miss:+$miss; }a MacMosh is running after the event: $strays"
    # pgrep again once the clean-up is done. A copy it ended may take a moment to go, so when it ended any, this polls
    # up to 5 s until the list holds nothing but the app started here (nothing, once that has quit).
    deadline=$((SECONDS + 5))
    while :; do
        after=$(pgrep -x MacMosh | tr '\n' ' ' | sed 's/ *$//')
        [ -z "$strays" ] && break
        [ "$after" = "$app_pid" ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    detail="osascript exit $st${out:+ ($out)}; pgrep -x MacMosh before the clean-up: [$pids], after it: [$after]"
    if [ -z "$miss" ]; then
        result PASS "$c" "the process ended within 10 s; log: app quitting; $detail"
    else
        result FAIL "$c" "$miss; $detail"
    fi
    if [ -n "$app_pid" ]; then stop_app; fi
}

# opened_pid <ids before>: a MacMosh process that pgrep -x MacMosh lists now and did not list before (the ids on one line),
# taken only when ps -o pid=,command= -p <id> reads its command as this run's app ($APP/Contents/MacOS/MacMosh), as
# end_strays reads one, never by name alone; nothing, and false, when there is none.
opened_pid() {
    local id line
    for id in $(pgrep -x MacMosh | tr '\n' ' '); do
        case " $1 " in *" $id "*) continue ;; esac
        line=$(ps -o pid=,command= -p "$id" | sed 's/^ *//; s/^\([0-9]*\)  */\1 /')
        case "$line" in
            "$id $APP/Contents/MacOS/MacMosh" | "$id $APP/Contents/MacOS/MacMosh "*) echo "$id"; return 0 ;;
        esac
    done
    return 1
}

# saved_state_sample (Task 20, regular-app design rule 1 and 3.2, note of 6 December 2026), the only sample of
# drive-window.sh saved-state: one check, "a start through open shows the window when macOS holds saved state". It
# guards a person who keeps windows at quit (System Settings' "Close windows when quitting an application" turned off,
# regular-app design [S41]): opening MacMosh must still show the window (rule 1). The probe runs showed it on both
# machines; nothing else checks a person's start in that state. It needs the runner's global NSQuitAlwaysKeepsWindows on.
# No script in the repository changes a setting (AppBundleTests), so the pictures job's step "Keep windows at quit" turns
# it on, on the runner, before this run, and its step "Close windows at quit again" turns it off after it, whatever
# happened. This script only reads it: when it does not read 1, the check is NOT-SHOWN and nothing is started.
saved_state_sample() {
    local c="a start through open shows the window when macOS holds saved state" bundle_id reads
    sample=saved-state
    shotn=0
    say "== $sample: a start through open with saved state"
    reads=$(lim 10 defaults read -g NSQuitAlwaysKeepsWindows 2>&1)
    say "NSQuitAlwaysKeepsWindows reads: ${reads:-nothing}"
    if [ "$reads" != 1 ]; then
        result NOT-SHOWN "$c" "the runner's global NSQuitAlwaysKeepsWindows reads ${reads:-nothing}, not 1; the workflow's step Keep windows at quit turns it on before this run; nothing was started"
        return 0
    fi
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)
    if [ -z "$bundle_id" ]; then
        result NOT-SHOWN "$c" "no CFBundleIdentifier read from $APP/Contents/Info.plist, so no quit event; nothing was started"
        return 0
    fi
    saved_state_steps "$c"
}

# saved_state_steps <check>: the steps of saved_state_sample, with NSQuitAlwaysKeepsWindows on. A start as start_app makes
# it, its window kept open, ended with a quit Apple event as ra_quit_event sends one, leaves saved state (the window was
# open at a quit with windows kept). Then open -n, with the two variables passed as ra_open_again passes them, and the
# process found by opened_pid. PASS when, within 15 s, the log since the open has window opened and windowtool counts
# one MacMosh window; FAIL otherwise, saying what was missing; NOT-SHOWN when open exits other than 0 (with its words), or
# when the first start or its quit did not happen, since then no saved state is known. The process open started is
# ended with a quit Apple event, and by its id when it still runs 5 s later. Last, opened_pid looks again for any process
# of this run's app that was not there before the open, and each one found is ended by its id, so none is left running
# for the steps after this one. start_app names its own two checks after the sample menu it starts, no-workhorses; the
# check's row is under saved-state.
saved_state_steps() {
    local c=$1 out st since support before pid="" opened=0 n="" deadline quit="" miss="" detail ended="" id left="" seen
    if ! start_app no-workhorses keep; then
        sample=saved-state
        result NOT-SHOWN "$c" "the first start failed, so no saved state was made (see: the app starts, the window opens at launch)"
        return 0
    fi
    sample=saved-state
    since=$(moment)
    say "quit the app with its window open: tell application id $bundle_id to quit"
    out=$(lim 20 osascript -e "tell application id \"$bundle_id\" to quit" 2>&1)
    st=$?
    deadline=$((SECONDS + 10))
    while alive && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    if alive; then
        detail="the first start still ran 10 s after a quit event (osascript exit $st${out:+: $out}); $(app_state)"
        stop_app
        result NOT-SHOWN "$c" "$detail; it was ended by its id, so no saved state from a quit with windows kept is known"
        return 0
    fi
    wait "$app_pid" 2>/dev/null
    app_pid=""
    if wait_log "$since" "app quitting" 5 > /dev/null; then quit="the first start quit (log: app quitting)"
    else quit="the first start ended within 10 s of a quit event, with no app quitting line"; fi

    support=$(mktemp -d)
    before=$(pgrep -x MacMosh | tr '\n' ' ' | sed 's/ *$//')
    since=$(moment)
    say "open the app with saved state: open -n --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR=$support $APP"
    out=$(lim 20 open -n --env MACMOSH_SAMPLE_MENU=no-workhorses --env MACMOSH_SUPPORT_DIR="$support" "$APP" 2>&1)
    st=$?
    [ -n "$out" ] && say "open said: $out"
    if [ "$st" -eq 0 ]; then
        deadline=$((SECONDS + 15))
        while :; do
            if [ -z "$pid" ]; then pid=$(opened_pid "$before") && app_pid=$pid; fi
            if [ "$opened" -eq 0 ] && grep -qF "window opened" <<< "$(applog "$since")"; then opened=1; fi
            [ -n "$pid" ] && n=$(windows)
            [ -n "$pid" ] && [ "$opened" -eq 1 ] && [ "${n:-0}" = 1 ] && break
            [ "$SECONDS" -ge "$deadline" ] && break
            sleep 0.5
        done
    else
        pid=$(opened_pid "$before") && app_pid=$pid
    fi

    if [ -n "$pid" ]; then
        say "quit the app open started (pid $pid): tell application id $bundle_id to quit"
        lim 20 osascript -e "tell application id \"$bundle_id\" to quit" >> "$LOG" 2>&1
        deadline=$((SECONDS + 5))
        while alive && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
        if alive; then
            say "MacMosh $pid still runs 5 s after the quit event: end it by its id"
            ended="pid $pid still ran 5 s after a quit event and was ended by its id"
            stop_app
        else
            ended="pid $pid quit on a quit event"
            app_pid=""
        fi
    fi
    # No process open started is left running: one more look, by command and against the list taken before the open.
    seen=$before
    while id=$(opened_pid "$seen"); do
        say "end MacMosh process $id, which was not there before the open and still runs: $(ps -o command= -p "$id")"
        kill "$id" 2>/dev/null
        left="${left:+$left, }$id"
        seen="$seen $id"
    done
    [ -n "$left" ] && ended="${ended:+$ended; }still running at the end and ended by its id: $left"

    if [ "$st" -ne 0 ]; then
        result NOT-SHOWN "$c" "open exited $st: ${out:-no output}${ended:+; a MacMosh started anyway: $ended}; $quit"
        return 0
    fi
    [ -n "$pid" ] || miss="no process: pgrep -x MacMosh lists [$(pgrep -x MacMosh | tr '\n' ' ' | sed 's/ *$//')], none new with this run's app as its command (before the open: [$before])"
    [ "$opened" -eq 1 ] || miss="${miss:+$miss; }no 'window opened' line"
    if [ -n "$pid" ] && [ "${n:-0}" != 1 ]; then miss="${miss:+$miss; }windows=${n:-?}"; fi
    if [ -z "$miss" ]; then
        result PASS "$c" "within 15 s: windows=1; log: window opened; $ended; $quit"
    else
        result FAIL "$c" "within 15 s: $miss${ended:+; $ended}; $quit"
    fi
}

# regular_app (regular-app design 1.2, 1.4 and 7.2, Task 8), first in the run, on the no-workhorses sample: steps 1 to
# 10 run on one start with the window kept open, in this order, and each step after the first runs only while the app
# still runs. When the app is found gone before a step, that step's first check FAILs, saying so and naming the last
# step that ran, and every later one is NOT-SHOWN; step 11 starts the app again. No check that counts
# menu tracking lines runs here, and every other sample runs after it, so its clicks in MacMosh's own menu bar fall in
# none of their measured stretches.
regular_app() {
    # The steps read and set these.
    local bundle_id front=0 stop="" launch_since="" step step_no=0 a3_since a3_log a3_line a3_miss a3_count
    a3_since=$(moment)
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)
    say "regular_app: the app's bundle identifier is ${bundle_id:-not read}"
    for step in ra_launch ra_main_menu ra_menu_bar ra_about ra_close ra_open_closed ra_command_q ra_open_hidden \
        ra_command_q_no_window ra_quit_from_m; do
        step_no=$((step_no + 1))
        # The gate trips only here, before steps 2 to 10: never after a failed start (ra_launch sets stop itself) and
        # never after step 10's quit, which is the last step of the loop. The step it trips on fails its first check.
        if [ -z "$stop" ] && [ "$step_no" -gt 1 ] && ! alive; then
            stop="MacMosh (pid ${app_pid:-none}) was no longer running before step $step_no; the last step that ran was step $((step_no - 1))"
            "$step" gone "$stop"
            continue
        fi
        if [ -n "$stop" ]; then "$step" skip "$stop"; else "$step"; fi
    done
    if [ -n "$app_pid" ]; then stop_app; fi
    ra_quit_event
    # Gate A3: whether SwiftUI brought View or Help back by the end. The count says how often the app hid them again.
    # NOT-SHOWN only when the app never wrote its own line for the sample's start (SampleMenu.startedLine): then the
    # start's own check already fails, and one cause should not fail two checks. A start with no main menu: line FAILs.
    a3_log=$(applog "$a3_since")
    a3_line=$(from_text "main menu: " <<< "$a3_log")
    a3_count="$(grep -cF "main menu hid: " <<< "$a3_log") main menu hid: line(s) in the sample (it starts the app twice;"
    a3_count="$a3_count each start writes at least one)"
    if ! grep -qF "sample menu: no-workhorses" <<< "$a3_log"; then
        result NOT-SHOWN "the View and Help menus stayed hidden" "the app never started: no sample menu: no-workhorses line in the sample's log; $a3_count"
    elif [ -z "$a3_line" ]; then
        result FAIL "the View and Help menus stayed hidden" "no main menu: line in the sample's log; $a3_count"
    elif a3_miss=$(design_menu "$a3_line"); then
        result PASS "the View and Help menus stayed hidden" "$a3_count; $a3_line"
    else
        result FAIL "the View and Help menus stayed hidden" "$a3_miss; $a3_count; $a3_line"
    fi
}

############################################################ the script update (issue #253)
# script_version_in_repo: the version of the remote Mac's script this build carries, MACMOSH_HOST_VERSION in
# host/macmosh-host, the file the app embeds; false, with a line in the driver's log, when there is none.
script_version_in_repo() {
    local v
    v=$(sed -n 's/^MACMOSH_HOST_VERSION=\([0-9][0-9.]*\)$/\1/p' "$root/host/macmosh-host" | head -n 1)
    if [ -z "$v" ]; then
        say "no MACMOSH_HOST_VERSION in host/macmosh-host"
        return 1
    fi
    echo "$v"
}

# The "window-script-update" sample: Attic, Ready with the app's own script, and Spare, Ready with script 0.13.1, whose
# copy the stand-in copier fails at once (SampleScriptUpdate); the stand-in sends nothing and writes the fixed line
# "sample script copy". It fails when Spare's page does not say the update failed with Finish setting up… under the
# line and Run the checklist… still on the page, a click in the window sets off the menu-open signal, Spare's menu line
# is not "Spare · Needs an update" or Attic's is not its name alone, an About line does not read its Mac's script
# version, the triangle is not on Spare's About line or is on Attic's, or the app's log does not hold exactly one
# stand-in copy with the copy's and its failure's lines.
script_update_sample() {
    local v since clicks_since n name ly lh fy fh cy
    if ! v=$(script_version_in_repo); then
        sample=window-script-update
        result FAIL "the script's version is read" "no MACMOSH_HOST_VERSION in host/macmosh-host"
        return
    fi
    # The copy is ordered in the app's first round, which start_app already waits for, so a moment taken after it would
    # miss the stand-in's line.
    since=$(moment)
    start_app window-script-update || return
    if ! open_window; then stop_app; return; fi
    clicks_since=$(moment)
    wait_log "$since" "sample script copy" 10 > /dev/null
    click_id sidebar.spare > /dev/null
    expect_value "Spare's page is Ready" "page.headline" "Spare · Ready" 5
    # The failure shows from the round after the copy: a second or two later in a sample.
    expect_value "Spare's page says its script update failed" "page.updateLine" "Couldn't update MacMosh's script on Spare." 10
    expect_value "Finish setting up… is on Spare's page" "button.menu.prepare.spare.--fix.--pause" "Finish setting up…" 3
    # The boxes are read together, with the page scrolled as it is, so the checklist at the foot is brought into view
    # first (it may sit below the window) and the page is taken back to its top before the picture. y grows downward,
    # as in details_beside_and_under: a box starts at its y and ends at y plus its height.
    into_view button.menu.prepare.spare.--pause
    read -r _ ly _ lh <<< "$(box page.updateLine)"
    read -r _ fy _ fh <<< "$(box button.menu.prepare.spare.--fix.--pause)"
    read -r _ cy _ _ <<< "$(box button.menu.prepare.spare.--pause)"
    if [ -n "${ly:-}" ] && [ -n "${lh:-}" ] && [ -n "${fy:-}" ] && [ -n "${fh:-}" ] && [ -n "${cy:-}" ] && [ "$fy" -ge $((ly + lh)) ] && [ "$fy" -lt "$cy" ]; then
        result PASS "Finish setting up… is under the line" \
            "the line ends at $((ly + lh)), Finish setting up… starts at $fy and the checklist at $cy"
    else
        result FAIL "Finish setting up… is under the line" \
            "the line is at ${ly:-?} high ${lh:-?}, Finish setting up… at ${fy:-?} high ${fh:-?}, the checklist at ${cy:-?} (it starts at or below the line's end and above the checklist)"
    fi
    expect_value "Run the checklist… is still on the page" "button.menu.prepare.spare.--pause" "Run the checklist…" 3
    into_view page.updateLine
    # The pointer leaves the page before the picture, as after the other scrolls: a help tag once showed in one.
    rest_on_title
    snap script-update-page

    n=$(applog "$clicks_since" | grep -cE "menu opened|menu tracking")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the window's clicks set off no menu-open signal" \
        "$n 'menu opened' or 'menu tracking' line(s)"
    if ! open_menu; then
        result FAIL "Spare's menu line says it needs an update" "no menu window within 6 s of the click on the menu-bar item"
        result FAIL "Attic's menu line is its name alone" "no menu window within 6 s of the click on the menu-bar item"
    else
        name=""
        read -r _ _ _ name <<< "$(max find top "Spare" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
        result "$([ "$name" = "Spare · Needs an update" ] && echo PASS || echo FAIL)" \
            "Spare's menu line says it needs an update" "Spare's line reads: ${name:-nothing}"
        name=""
        read -r _ _ _ name <<< "$(max find top "Attic" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
        result "$([ "$name" = "Attic" ] && echo PASS || echo FAIL)" "Attic's menu line is its name alone" \
            "Attic's line reads: ${name:-nothing}"
        snap_screen script-update-menu
    fi
    close_menu

    if ! click_id "sidebar.settings" || ! wait_id "settings.heading" 6; then
        result FAIL "Settings in the sidebar opens the page" "no settings.heading"
        snap no-settings
    fi
    sleep 1
    # A line still out of view fails the checks that read it, not this step.
    into_view settings.about.script.spare
    expect_value "About has Attic's script version" "settings.about.script.attic" "Attic: script $v" 5
    expect_value "About has Spare's script version" "settings.about.script.spare" "Spare: script 0.13.1" 3
    if wait_id settings.about.script.spare.mark 3; then
        result PASS "Spare's About line has the triangle" "settings.about.script.spare.mark found"
    else
        result FAIL "Spare's About line has the triangle" "no settings.about.script.spare.mark within 3 s"
    fi
    if gone_id settings.about.script.attic.mark 2; then
        result PASS "Attic's About line has no triangle" "no settings.about.script.attic.mark"
    else
        result FAIL "Attic's About line has no triangle" "$(app_down "settings.about.script.attic.mark is there")"
    fi
    snap script-update-about

    # A failed copy is tried again only after 600 s, so the run sees one copy: Spare's. Attic's script is the app's.
    n=$(applog "$since" | grep -cF "sample script copy")
    result "$([ "$n" -eq 1 ] && echo PASS || echo FAIL)" "the stand-in copied once, to Spare only" \
        "$n 'sample script copy' line(s) (expected exactly 1)"
    expect_log "the log has the copy from 0.13.1" "$since" "script update: copy 0.13.1 to $v"
    expect_log "the log has the copy's failure" "$since" "script update: copy failed (exit 1)"
    stop_app
}

############################################################ This Mac's two boxes (issue #241)
# login_read: what the page shows of Open at login now. lg_box is the checkbox's answer ("checked 1" or "checked 0"),
# lg_allow the words of the button under it and lg_line the words of the sentence under it, each "no" when it is not
# there (the page shows at most one of the two).
login_read() {
    lg_box=$(checked settings.thisMac.openAtLogin)
    lg_allow=no
    lg_line=no
    if present settings.thisMac.openAtLogin.allow; then lg_allow=$(val settings.thisMac.openAtLogin.allow); fi
    if present settings.thisMac.openAtLogin.line; then lg_line=$(val settings.thisMac.openAtLogin.line); fi
}

# login_wait <box 0|1> <button words|no> <line words|no>: reads the page until it shows exactly that of Open at login,
# for 4 s at most (the box follows the app's model, which changes when the app's work for a click has come back); true
# when it does. lg_box, lg_allow and lg_line hold the last read, and lg_first the first one ("checked 1, button no, line
# no"), so a box that showed the wrong state for a moment leaves a trace in the check's detail.
login_wait() {
    local deadline=$((SECONDS + 4))
    lg_first=""
    while :; do
        login_read
        [ -n "$lg_first" ] || lg_first="$lg_box, button $lg_allow, line $lg_line"
        if [ "$lg_box" = "checked $1" ] && [ "$lg_allow" = "$2" ] && [ "$lg_line" = "$3" ]; then return 0; fi
        [ "$SECONDS" -ge "$deadline" ] && return 1
        sleep 0.5
    done
}

# login_lines <since>: the log lines of a change of Open at login since then, one per line, as the page writes them
# ("login item: on ok", "login item: off ok" or "login item: failed"). The stand-in's own line, "sample login item:
# opened Login Items", and the trial's "login item status: …" are not among them.
login_lines() { applog "$1" | grep -E ' login item: (on ok|off ok|failed)$' | sed 's/.* login item: /login item: /'; }

# login_count: how many of those lines the run has so far, counted from $login_since.
login_count() { login_lines "$login_since" | wc -l | tr -d ' '; }

# login_open: the Settings page from the sidebar, with Open at login in view. False when the page does not open.
login_open() {
    click_id sidebar.settings > /dev/null || return 1
    wait_id settings.heading 6 || return 1
    sleep 1
    into_view settings.thisMac.openAtLogin || :
}

# login_reopen (issue #241, "reopen the page"): a click on Add a Mac in the sidebar, then on Settings, then the box in
# view. The page reads macOS's answer again and forgets how the last change ended (ruling 5).
login_reopen() {
    click_id sidebar.addMac > /dev/null || return 1
    sleep 1.5
    login_open
}

# login_click: a click on the Open at login box, in view first.
login_click() {
    into_view settings.thisMac.openAtLogin || :
    click_id settings.thisMac.openAtLogin > /dev/null
}

# login_step <check> <log line|""> <box 0|1> <button words|no> <line words|no> <picture|""> <command...>: runs the command
# (a click on the box, or the page opened again), then, for a log line, waits up to 10 s for the next line of a change of
# Open at login, counted as settings_step counts, so a line of the step before is never taken for this one's. The box
# reads from the app's model, which changes only when the app's work for the click has come back, so the page is read
# after that line (and a second more), and a row whose box ends as it began (a refused tick) is judged on the line
# first. PASS when the line is exactly the wanted one (for no line: no line came at all, as when the page is opened
# again, which never registers or unregisters) and the page shows exactly the wanted box, button and sentence. False,
# with a FAIL, when the command found nothing to click: the stand-in's script then is out of step with the drive.
login_step() {
    local check=$1 want=$2 box=$3 allow=$4 line=$5 pic=$6 n0 deadline got ok=1
    shift 6
    n0=$(login_count)
    if ! "$@"; then
        result FAIL "$check" "the page had nothing to click or open here: $*"
        return 1
    fi
    if [ -n "$want" ]; then
        deadline=$((SECONDS + 10))
        while [ "$(login_count)" -le "$n0" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
        sleep 0.7
    fi
    login_wait "$box" "$allow" "$line" || ok=0
    # A page opened again writes no line, and a late one must not be missed: wait as settings_step does for none.
    [ -n "$want" ] || sleep 2
    got=$(login_lines "$login_since" | sed -n "$((n0 + 1))p")
    [ "$got" = "$want" ] || ok=0
    if [ -n "$pic" ]; then
        into_view settings.thisMac.showInMenuBar || :
        rest_on_title
        snap "$pic"
    fi
    if [ "$ok" -eq 1 ]; then
        result PASS "$check" "log: ${got:-no new login item line}; Open at login: $lg_box; button: $lg_allow; line: $lg_line; first read: $lg_first"
    else
        result FAIL "$check" "log: ${got:-no new login item line}; Open at login: ${lg_box:-no answer}; button: $lg_allow; line: $lg_line; first read: ${lg_first:-none} (expected log: ${want:-no new login item line}; checked $box; button: $allow; line: $line)"
    fi
}

# The "window-login" sample: Attic, Ready, whose stand-in for macOS's login-item service answers from a script
# (SampleLoginItem.windowLogin, five registers and three unregisters, consumed in order), so one click too many or too few
# shifts every later row. The page is opened from the sidebar, so no click goes to the M. It goes through every row of the
# login rule (regular-app design rule 12, section 7.2), one picture each, and fails when a row's box, button, sentence or
# log line is not the rule's, when the page opened again registers or unregisters anything, when the button does not ask for
# Login Items, when a click sets off the menu-open signal, when the start is logged as a start at login, or when the
# sample's settings.json holds anything about login (the box is macOS's record, never a saved setting).
login_sample() {
    local allow="Allow in Login Items…" failed="Couldn't change Open at login." n v file
    login_since=$(moment)
    start_app window-login keep || return
    title_click || say "no window frame for a click on the title bar"
    sleep 0.5
    login_step "Open at login starts clear, with no line" "" 0 no no login-off login_open || { stop_app; return; }
    v=$(checked settings.thisMac.showInMenuBar)
    result "$([ "$v" = "checked 1" ] && echo PASS || echo FAIL)" "Show in menu bar starts ticked" "settings.thisMac.showInMenuBar: ${v:-no answer}"
    # Desks on this Mac (#136): the sample's settings.json has no such key, and absent is off.
    v=$(checked settings.thisMac.desksOnThisMac)
    result "$([ "$v" = "checked 0" ] && echo PASS || echo FAIL)" "Desks on this Mac starts clear" "settings.thisMac.desksOnThisMac: ${v:-no answer}"
    login_step "ticking Open at login registers it and shows it ticked" "login item: on ok" 1 no no login-on login_click || { stop_app; return; }
    login_step "the page opened again shows Open at login ticked, with no line" "" 1 no no login-enabled login_reopen || { stop_app; return; }
    login_step "clearing Open at login unregisters it and shows it clear" "login item: off ok" 0 no no login-cleared login_click || { stop_app; return; }
    login_step "ticking Open at login when it is already registered shows it ticked" "login item: on ok" 1 no no login-already login_click || { stop_app; return; }
    login_step "clearing Open at login when it is already unregistered shows it clear" "login item: off ok" 0 no no login-job-not-found login_click || { stop_app; return; }
    login_step "ticking Open at login when macOS wants approval shows it ticked, with the button Allow in Login Items…" "login item: failed" 1 "$allow" no login-approval login_click || { stop_app; return; }
    # The button's action: in a sample, one fixed log line, and no window of System Settings.
    into_view settings.thisMac.openAtLogin.allow || :
    if ! click_id settings.thisMac.openAtLogin.allow > /dev/null; then
        result FAIL "Allow in Login Items… asks for the Login Items of System Settings" "no settings.thisMac.openAtLogin.allow in the window"
        stop_app
        return
    fi
    wait_log "$login_since" "sample login item: opened Login Items" 10 > /dev/null
    n=$(applog "$login_since" | grep -cF "sample login item: opened Login Items")
    result "$([ "$n" -eq 1 ] && echo PASS || echo FAIL)" "Allow in Login Items… asks for the Login Items of System Settings" \
        "$n 'sample login item: opened Login Items' line(s) (expected exactly 1)"
    login_step "the page opened again still shows Open at login ticked, with the button" "" 1 "$allow" no login-approval-reopened login_reopen || { stop_app; return; }
    login_step "clearing Open at login after the button shows it clear, with no line" "login item: off ok" 0 no no "" login_click || { stop_app; return; }
    login_step "a refused tick leaves Open at login clear and says it couldn't change it" "login item: failed" 0 no "$failed" login-failed login_click || { stop_app; return; }
    login_step "a second refused tick leaves Open at login clear, with the same line" "login item: failed" 0 no "$failed" "" login_click || { stop_app; return; }
    login_step "the page opened again shows Open at login clear, with no line" "" 0 no no login-not-found login_reopen || { stop_app; return; }

    n=$(applog "$login_since" | grep -cF "menu opened")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the window's clicks set off no menu-open signal" "$n 'menu opened' line(s)"
    n=$(applog "$login_since" | grep -cF "started at login")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the sample's start is not a start at login" "$n 'started at login' line(s)"
    if file=$(settings_file settings.json window-login); then
        if [ -f "$file" ]; then
            n=$(grep -ci login "$file")
            result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the sample's settings.json holds nothing about login" \
                "$n line(s) with login in it: $(head -c 300 "$file" | tr '\n' ' ')"
        else
            result PASS "the sample's settings.json holds nothing about login" "no settings.json was written"
        fi
    else
        result NOT-SHOWN "the sample's settings.json holds nothing about login" "no macmosh-sample-settings-$app_pid-window-login folder"
    fi
    stop_app
}

# wait_m_bar <yes|no> <seconds>: reads menu-ax.applescript's bars until a bar with one item (the M's) is there (yes) or
# none is (no), for that many seconds at most, one read at least; prints the last bars_now line; true when it is as wanted.
# MacMosh must be in front for the read, as for regular_app's. A line with no count in it is never "no bar".
wait_m_bar() {
    local deadline=$((SECONDS + $2)) b
    while :; do
        b=$(bars_now)
        if one_item_bar "$b"; then
            if [ "$1" = yes ]; then echo "$b"; return 0; fi
        elif [ "$1" = no ]; then
            case "$b" in "bars "[0-9]*) echo "$b"; return 0 ;; esac
        fi
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    echo "$b"
    return 1
}

# two_refreshes <since> <seconds>: true when the app's log since then gets two more "menu refreshed" lines within that
# time, counted from the call. refresh_said says how many came. The window-no-m sample changes its menu at each check,
# so each check writes a line (ruling 11).
two_refreshes() {
    local n0 n deadline=$((SECONDS + $2))
    n0=$(applog "$1" | grep -cF "menu refreshed")
    while :; do
        n=$(applog "$1" | grep -cF "menu refreshed")
        [ "$n" -ge $((n0 + 2)) ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    refresh_said="$((n - n0)) new 'menu refreshed' line(s) within $2 s"
    [ "$n" -ge $((n0 + 2)) ]
}

# The "window-no-m" sample: Attic, alternately Ready and Locked at each check, started with Show in menu bar cleared in the
# sample's own settings.json. It fails when the app does not run with no M, the window does not open, a bar with one item
# is there at the start, the checks stop logging, the box does not start clear, ticking it does not bring a bar with one
# item within 5 s with showsInMenuBar true in the sample's settings.json and the page's log line, clearing it does not
# take that bar away or logs the drag's line "menu-bar icon removed" (only a person's drag of the M writes it, never
# the box), or, Gate B1 (risk 11), the app does not run on 5 s after the M was removed and the window closed with the
# two checks that follow. Its clicks are in the window only.
no_m_sample() {
    local since c why="" front=0 front_state bars state v file cx cy n tick_since closed_since
    since=$(moment)
    start_app window-no-m keep || return
    # The launch: the process runs, the window opened, no bar has one item (so no M), and the checks go on.
    c="with Show in menu bar off the app runs and its window opens"
    bars="menu bars not read: MacMosh did not come to the front"
    if title_click && front_state=$(wait_state active=true 5); then
        front=1
        bars=$(bars_now)
    fi
    alive || why="the process is not running"
    n=$(applog "$since" | grep -cF "window opened")
    [ "$n" -ge 1 ] || why="${why:+$why; }no 'window opened' line in the log"
    if one_item_bar "$bars"; then why="${why:+$why; }a menu bar has one item: $bars"; fi
    two_refreshes "$since" 5 || why="${why:+$why; }$refresh_said"
    if [ -n "$why" ]; then
        result FAIL "$c" "$why; $bars; $refresh_said; $(app_state)"
    elif [ "$front" -eq 0 ]; then
        result NOT-SHOWN "$c" "$bars (${front_state:-no title bar found}); $refresh_said"
    else
        # A PASS needs a real answer: a bars line with a count in it, as wait_m_bar no requires.
        case "$bars" in
            "bars "[0-9]*) result PASS "$c" "alive, window opened; $bars; $refresh_said" ;;
            *) result NOT-SHOWN "$c" "MacMosh was in front, but the menu bars were not read: $bars; $refresh_said" ;;
        esac
    fi
    snap_screen no-m-launch

    # Settings from the sidebar: the box is clear; ticking it brings the M back within 5 s.
    if ! click_id sidebar.settings > /dev/null || ! wait_id settings.heading 6; then
        result FAIL "Settings in the sidebar opens the page" "no settings.heading"
        snap no-settings
        stop_app
        return
    fi
    sleep 1
    into_view settings.thisMac.showInMenuBar || :
    v=$(checked settings.thisMac.showInMenuBar)
    result "$([ "$v" = "checked 0" ] && echo PASS || echo FAIL)" "Show in menu bar starts clear when it is saved off" \
        "settings.thisMac.showInMenuBar: ${v:-no answer}"
    tick_since=$(moment)
    click_id settings.thisMac.showInMenuBar > /dev/null
    why=""
    bars=$(wait_m_bar yes 5) || why="no bar with one item within 5 s: $bars"
    wait_log "$tick_since" "window action: setting ok" 10 > /dev/null || why="${why:+$why; }no 'window action: setting ok' line"
    v=""
    if file=$(settings_file settings.json window-no-m); then
        v=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("showsInMenuBar"))' "$file" 2>/dev/null)
    fi
    [ "$v" = True ] || why="${why:+$why; }showsInMenuBar: ${v:-nothing} in ${file:-no settings.json of the sample}"
    # The bars are read only with MacMosh in front: when it never came to the front at the launch, NOT-SHOWN, as the
    # launch check is (here and in the next check).
    if [ "$front" -eq 0 ]; then
        result NOT-SHOWN "ticking Show in menu bar brings the M back" "MacMosh did not come to the front at the launch, so the menu bars' reads are not known; ${why:-$bars; showsInMenuBar: $v}"
    elif [ -z "$why" ]; then
        result PASS "ticking Show in menu bar brings the M back" "$bars; showsInMenuBar: $v; log: window action: setting ok"
    else
        result FAIL "ticking Show in menu bar brings the M back" "$why"
    fi
    into_view settings.thisMac.showInMenuBar || :
    rest_on_title
    snap_screen no-m-ticked

    # Cleared again: the bar goes, and the log has no line of a drag, because the box is not a drag.
    click_id settings.thisMac.showInMenuBar > /dev/null
    why=""
    bars=$(wait_m_bar no 5) || why="a bar with one item is still there after 5 s: $bars"
    if ! alive; then
        why="MacMosh (pid ${app_pid:-none}) was no longer running after the box was cleared; log: $(applog "$since" | grep -oE 'app quitting|menu-bar icon removed' | tr '\n' '|' | sed 's/|$//')"
    fi
    sleep 1.5
    n=$(applog "$since" | grep -cF "menu-bar icon removed")
    [ "$n" -eq 0 ] || why="${why:+$why; }$n 'menu-bar icon removed' line(s) in the log"
    if [ "$front" -eq 0 ]; then
        result NOT-SHOWN "clearing Show in menu bar takes the M away and logs no menu-bar icon removed" \
            "MacMosh did not come to the front at the launch, so the menu bars' reads are not known; ${why:-$bars; no 'menu-bar icon removed' line in the log}"
    elif [ -z "$why" ]; then
        result PASS "clearing Show in menu bar takes the M away and logs no menu-bar icon removed" \
            "$bars; no 'menu-bar icon removed' line in the log"
    else
        result FAIL "clearing Show in menu bar takes the M away and logs no menu-bar icon removed" "$why"
    fi

    # Gate B1 (risk 11): with no M and no window, MacMosh runs on. The box is in the window, so the M is removed with
    # the window open and the window is closed afterwards; the rows written after the close say so.
    c="removing the M with the window closed keeps MacMosh running"
    local order="the M was removed with the window open (the box is in the window), then the window closed; "
    if ! alive; then
        result FAIL "$c" "MacMosh ended when the M was removed, before the window closed (Gate B1); log: $(applog "$since" | grep -oE 'app quitting|menu-bar icon removed' | tr '\n' '|' | sed 's/|$//')"
        stop_app
        return
    fi
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if ! [[ "${cx:-}" =~ ^[0-9]+$ && "${cy:-}" =~ ^[0-9]+$ ]]; then
        result FAIL "$c" "no close button found; $(app_state)"
        no_m_put_back
        stop_app
        return
    fi
    say "close the window: click on its close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    n=$(wait_windows 0 5)
    state=$(app_state)
    if [ "$n" -ne 0 ] && ! has "$state" hidden=true; then
        result FAIL "$c" "the window did not close: windows=$n; ${state:-no app line}"
        no_m_put_back
        stop_app
        return
    fi
    closed_since=$(moment)
    sleep 5
    if alive; then
        if two_refreshes "$closed_since" 5; then
            result PASS "$c" "${order}the process still runs 5 s after the window closed; $refresh_said; $(app_state)"
        else
            result FAIL "$c" "${order}the process still runs, but the checks stopped: $refresh_said; $(app_state)"
        fi
    else
        result FAIL "$c" "${order}MacMosh (pid ${app_pid:-none}) was no longer running 5 s after the window closed with no M (Gate B1); log: $(applog "$closed_since" | grep -oE 'app quitting|menu-bar icon removed|app hidden' | tr '\n' '|' | sed 's/|$//')"
    fi
    snap_screen no-m-removed-closed

    n=$(applog "$since" | grep -cF "menu opened")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the window's clicks set off no menu-open signal" "$n 'menu opened' line(s)"
    n=$(applog "$since" | grep -cF "started at login")
    result "$([ "$n" -eq 0 ] && echo PASS || echo FAIL)" "the sample's start is not a start at login" "$n 'started at login' line(s)"
    no_m_put_back
    stop_app
}

# no_m_put_back: the no-M sample's last act leaves the M removed, so this puts it back before the app is ended. The
# sample's settings file is its own (MACMOSH_SUPPORT_DIR), so that cannot reach the next start; but Apple's pages read
# for the regular-app design do not say whether the status item's removal is also kept in the app's preferences, which
# every sample of the debug app shares (one bundle identifier). If it were, the samples after this one and the later menu
# steps would start without the M and the run would be lost. The first rows after this sample that open the M's menu
# ("the menu opens") show whether the M was there.
# A second open as ra_open_again sends it, with this sample's variables, and the wait for one window; then the Settings
# page from the sidebar, the box in view and one click on it, only when it reads clear (a click on a ticked box would
# take the M away); then wait_m_bar yes 5. say lines only: no result row, never a failure. MacMosh must still run: an
# open with no MacMosh running would start one this script has no id for.
no_m_put_back() {
    local out st n v b state
    if ! alive; then say "the M was not put back: MacMosh is not running"; return 0; fi
    say "put the M back: open --env MACMOSH_SAMPLE_MENU=window-no-m --env MACMOSH_SUPPORT_DIR=$support_dir $APP"
    out=$(lim 20 open --env MACMOSH_SAMPLE_MENU=window-no-m --env MACMOSH_SUPPORT_DIR="$support_dir" "$APP" 2>&1)
    st=$?
    [ -n "$out" ] && say "open said: $out"
    [ "$st" -ne 0 ] && say "open exited $st"
    # The accessibility count reads 1 for a hidden app's window too, so MacMosh showing again is waited for as well.
    n=$(wait_windows 1 10)
    state=$(wait_state hidden=false 5)
    # As ra_open_again's one_process does: a second MacMosh the open started is ended by its id (end_strays).
    end_strays "$app_pid"
    if [ -n "$strays" ]; then
        say "a second MacMosh after the open: pgrep -x MacMosh lists [$pids], the app started here is $app_pid; $strays"
    else
        say "one MacMosh process after the open: pgrep -x MacMosh lists [$pids]"
    fi
    if ! click_id sidebar.settings > /dev/null || ! wait_id settings.heading 6; then
        say "the M was not put back: the Settings page did not open (windows=$n; $state)"
        return 0
    fi
    sleep 1
    into_view settings.thisMac.showInMenuBar || :
    v=$(checked settings.thisMac.showInMenuBar)
    if [ "$v" = "checked 0" ]; then
        click_id settings.thisMac.showInMenuBar > /dev/null
    else
        say "Show in menu bar reads ${v:-no answer}, so it was not clicked"
    fi
    if b=$(wait_m_bar yes 5); then
        say "the M is back: $b"
    else
        say "the M did not come back within 5 s: $b"
    fi
}

# login_trial: the runner's one real registration of the login item, with the ad hoc debug app (regular-app design 7.2,
# risk 8). Never run on a person's Mac, nor on a self-hosted runner, which sets GITHUB_ACTIONS too: it starts nothing
# unless GITHUB_ACTIONS is set and RUNNER_ENVIRONMENT is exactly github-hosted. GitHub: "RUNNER_ENVIRONMENT: The
# environment of the runner executing the job. Possible values are: github-hosted for GitHub-hosted runners provided by
# GitHub, and self-hosted for self-hosted runners configured by the repository owner."; "GITHUB_ACTIONS: Always set to
# true when GitHub Actions is running the workflow." (regular-app design [S59]). The app's executable is started with no
# sample, MACMOSH_LOGIN_TRIAL=1 and a new temporary MACMOSH_SUPPORT_DIR; it registers, reads the status, unregisters and
# reads the status again, writing each answer to the log, then quits. Within 30 s the process must have ended and the log
# must hold two "login item: " lines and two "login item status: " lines. PASS with the four lines as the detail,
# whatever they say (a refusal there is the truth for an ad hoc build); FAIL only when lines are missing or the process
# did not end (it is then ended by its recorded id). A second row, which never fails, says whether the runner was left
# with no login item: DIFFERS unless the second status line is "login item status: notRegistered".
login_trial() {
    local c="the runner's one real registration writes two login item lines and two status lines, and the app ends"
    local since dir deadline st="" lines="" nl=0 ns=0 why="" second ga="GITHUB_ACTIONS unset" re="RUNNER_ENVIRONMENT unset"
    sample=login-trial
    shotn=0
    if [ -z "${GITHUB_ACTIONS:-}" ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ]; then
        [ -n "${GITHUB_ACTIONS+set}" ] && ga="GITHUB_ACTIONS=$GITHUB_ACTIONS"
        [ -n "${RUNNER_ENVIRONMENT+set}" ] && re="RUNNER_ENVIRONMENT=$RUNNER_ENVIRONMENT"
        result NOT-SHOWN "$c" "not on a GitHub-hosted runner ($ga, $re), so no login item is registered and nothing was started"
        return 0
    fi
    since=$(moment)
    dir=$(mktemp -d)
    say "== $sample: one real registration of the login item (MACMOSH_LOGIN_TRIAL=1, no sample, support folder $dir)"
    env -u MACMOSH_SAMPLE_MENU MACMOSH_LOGIN_TRIAL=1 MACMOSH_SUPPORT_DIR="$dir" "$APP/Contents/MacOS/MacMosh" \
        >> "$OUT/app-stderr.txt" 2>&1 &
    app_pid=$!
    deadline=$((SECONDS + 30))
    while alive && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.5; done
    if alive; then
        why="the process (pid $app_pid) did not end within 30 s and was ended by its id"
        stop_app
    else
        wait "$app_pid" 2>/dev/null
        st=$?
        app_pid=""
    fi
    # The log may lag the process's end by a moment.
    deadline=$((SECONDS + 10))
    while :; do
        lines=$(applog "$since" | grep -E ' login item: (on ok|off ok|failed)$| login item status: [A-Za-z]+$' | sed 's/.* login item/login item/')
        nl=$(grep -c '^login item: ' <<< "$lines")
        ns=$(grep -c '^login item status: ' <<< "$lines")
        if [ "$nl" -ge 2 ] && [ "$ns" -ge 2 ]; then break; fi
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 1
    done
    [ "$nl" -eq 2 ] || why="${why:+$why; }$nl 'login item: ' line(s), not 2"
    [ "$ns" -eq 2 ] || why="${why:+$why; }$ns 'login item status: ' line(s), not 2"
    if [ -z "$why" ]; then
        result PASS "$c" "$(tr '\n' '|' <<< "$lines" | sed 's/|$//')${st:+ (exit status $st)}"
    else
        result FAIL "$c" "$why; log: $(tr '\n' '|' <<< "$lines" | sed 's/|$//')"
    fi
    second=$(grep '^login item status: ' <<< "$lines" | sed -n 2p)
    if [ "$second" = "login item status: notRegistered" ]; then
        result PASS "the runner is left with no login item" "$second"
    else
        result DIFFERS "the runner is left with no login item" "the second status line reads: ${second:-nothing}"
    fi
}

############################################################ the window behind another app's (issue #265)
# order_line: windowtool's order line, every app's on-screen windows front to back with their bounds ("order MacMosh
# [x,y wxh] > Finder [x,y wxh]", "order none", "order unreadable"); nothing when there is no app started.
order_line() { wax order | grep '^order' | tail -n 1; }

# first_owner <order line>: the owner of the front window; none when there is none, unreadable when the list was not
# read.
first_owner() {
    case "$1" in
        "" | "order none") echo none ;;
        "order unreadable") echo unreadable ;;
        *) sed 's/^order //; s/ \[.*//' <<< "$1" ;;
    esac
}

# after_click <moment>: the seconds from that moment (a now) to now, to one decimal.
after_click() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }'; }

# until_3s <moment>: sleeps until 3 s after that moment (a now); at once when they have passed.
until_3s() { sleep "$(awk -v a="$1" -v b="$(now)" 'BEGIN { r = 3 - (b - a); if (r < 0) r = 0; printf "%.2f", r }')"; }

# state_line_order <menu_line_page's arguments>: menu_line_page, then windowtool's order once it returns and, when
# MacMosh's window is not first then, again 3 s after the click. behind_after holds each read with its seconds after the
# click, behind_first the front window's owner at the last read; nothing is read, and behind_after stays empty, when
# there was no click. For look step 7's state line in settings_sample, so that step's own checks are menu_line_page's.
state_line_order() {
    local o
    behind_after=""
    behind_first=none
    menu_line_page "$@"
    [ -n "$line_clicked_at" ] || return 0
    behind_after="at $(after_click "$line_clicked_at") s:"
    o=$(order_line)
    behind_after="$behind_after ${o:-no order line}"
    behind_first=$(first_owner "$o")
    if [ "$behind_first" != MacMosh ]; then
        until_3s "$line_clicked_at"
        behind_after="$behind_after; at $(after_click "$line_clicked_at") s:"
        o=$(order_line)
        behind_after="$behind_after ${o:-no order line}"
        behind_first=$(first_owner "$o")
    fi
}

# window_behind_sample, last in the run so that nothing it leaves behind can reach another sample: the "window-behind"
# checks, on the "no-workhorses" sample menu, with the debug app started with MACMOSH_SAMPLE_NO_ACTIVATE=1 (start_app's
# third argument), so that Open MacMosh leaves out its request to become the active app, as when macOS does not grant
# it; GitHub's runners granted it in every try of issue #265's probe. start_app names its own two checks after the
# sample menu it starts, no-workhorses; this sample's rows are under window-behind. The window is kept open at the
# start, a Finder window is set over the screen's visible part (the probe's cover), and Open MacMosh is clicked in the
# M's menu as open_window finds and clicks it; open_window itself is not called, because it waits for a window opened
# line, which a window already open does not write, and then clicks the title bar, which makes MacMosh active.
# The app's log must have show MacMosh: no activation request (sample) within 10 s (wait_log): without it the request
# was not left out, so "Open MacMosh puts the window in front of another app's window" fails whatever the order says
# and the second check is NOT-SHOWN, both with that reason. With it, the first check fails unless windowtool's order
# names MacMosh first 1 s or 3 s after the click; its detail holds the order before and after and app_state's line.
# "without the request MacMosh is in front and not the active app" is a finding, never a failure: PASS when app_state
# says active=false 3 s after the click, DIFFERS when it says active=true (macOS activated it anyway). Both are
# NOT-SHOWN when the window is not open or MacMosh is hidden after the start, when MacMosh's window is still first after
# the cover, or when Open MacMosh could not be clicked: the menu did not open, the line was not found, no place was read
# for it, or it was still below the visible bottom after two scrolls (open_window would click there; this does not).
# A picture of the window's place on the
# screen (snap, after-click) shows which window is in front there. Every Finder window is closed at the end, whatever
# happened. On a GitHub runner only, as look step 7 brings Finder forward.
window_behind_sample() {
    local c1="Open MacMosh puts the window in front of another app's window"
    local c2="without the request MacMosh is in front and not the active app"
    local why="" n state screen_h vx vy vw vh fl ft fr fb r st o0="" o1 o3 s3 since t0 idx x y name try noact detail
    sample=window-behind
    shotn=0
    if [ -z "${GITHUB_ACTIONS:-}" ]; then
        result NOT-SHOWN "$c1" "not on a GitHub runner, so no other app is brought forward"
        result NOT-SHOWN "$c2" "not on a GitHub runner, so no other app is brought forward"
        return 0
    fi
    if ! start_app no-workhorses keep MACMOSH_SAMPLE_NO_ACTIVATE=1; then
        sample=window-behind
        result NOT-SHOWN "$c1" "the app did not start with its window open (see: the app starts, the window opens at launch, under no-workhorses)"
        result NOT-SHOWN "$c2" "the app did not start with its window open (see: the app starts, the window opens at launch, under no-workhorses)"
        return 0
    fi
    sample=window-behind

    # 1. The window is open and MacMosh is not hidden.
    n=$(windows)
    state=$(app_state)
    if [ "${n:-0}" -lt 1 ] || [[ "$state" != *" hidden=false "* ]]; then
        why="after the start: windows=${n:-none}; ${state:-no app line}"
    fi

    # 2. Cover: Finder in front, with a window over the main screen's visible part, as the probe's cover set it: menutool's
    # "display main bounds=(0.0, 0.0, 1024.0, 768.0) screens=["(…) visible=(0.0, 62.0, 1024.0, 681.0) …"]" (AppKit counts
    # y up from the bottom), turned into Finder's {left, top, right, bottom}, which counts y down from the top; 1024 by 768
    # with the visible part at 0, 63, 1024 by 680 when not read.
    if [ -z "$why" ]; then
        screen_h=$(sed -n 's/.*display main bounds=([0-9.]*, [0-9.]*, [0-9.]*, \([0-9]*\).*/\1/p' <<< "$preflight" | head -n 1)
        read -r vx vy vw vh <<< "$(sed -n 's/.*visible=(\([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*).*/\1 \2 \3 \4/p' <<< "$preflight" | head -n 1)"
        screen_h=${screen_h:-768}
        vx=${vx:-0}; vy=${vy:-63}; vw=${vw:-1024}; vh=${vh:-680}
        fl=$vx; ft=$((screen_h - vy - vh)); fr=$((vx + vw)); fb=$((screen_h - vy))
        lim 15 open "$HOME" >> "$LOG" 2>&1 || say "open of the home folder failed"
        sleep 1
        r=$(lim 15 osascript -e "tell application \"Finder\" to set bounds of front window to {$fl, $ft, $fr, $fb}" 2>&1)
        st=$?
        say "Finder's bounds set to {$fl, $ft, $fr, $fb}: exit=$st ${r}"
        sleep 2
        o0=$(order_line)
        if [ "$(first_owner "$o0")" = MacMosh ]; then
            why="MacMosh's window was still first after Finder's window was set over it: ${o0:-no order line} (Finder's bounds: exit $st${r:+, $r})"
        fi
    fi

    # 3. Open MacMosh in the M's menu, found and clicked as open_window does, with its scroll for a tall menu.
    if [ -z "$why" ]; then
        if ! open_menu; then
            why="the M's menu did not open"
        else
            read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
            if [ -z "${y:-}" ]; then
                why="no Open MacMosh line in the M's menu"
                close_menu
            else
                for try in 30 -30; do
                    [ "$y" -le $((visible_bottom - 12)) ] && break
                    say "Open MacMosh is at $x,$y, below the visible bottom ($visible_bottom): scroll the menu by $try lines"
                    tool scroll "$x" $((visible_bottom - 20)) "$try" > /dev/null
                    sleep 1.5
                    read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
                    [ -z "${y:-}" ] && y=$((visible_bottom + 1))
                done
                # Unlike open_window, no click below the menu's visible part or at a place not read.
                if ! [[ "${x:-}" =~ ^[0-9]+$ && "${y:-}" =~ ^[0-9]+$ ]]; then
                    why="no place read for Open MacMosh (x=${x:-none}, y=${y:-none})"
                    close_menu
                elif [ "$y" -gt $((visible_bottom - 12)) ]; then
                    why="Open MacMosh is at $x,$y, below the visible bottom ($visible_bottom) after two scrolls"
                    close_menu
                else
                    since=$(moment)
                    say "click on line $idx [$name] at $x,$y"
                    tool click "$x" "$y" > /dev/null
                    t0=$(now)
                fi
            fi
        fi
    fi

    # 4 and 5. The order at 1 s and 3 s after the click, and whether MacMosh is the active app at 3 s.
    if [ -z "$why" ]; then
        sleep 1
        o1=$(order_line)
        until_3s "$t0"
        o3=$(order_line)
        s3=$(app_state)
        close_menu
        snap after-click
        detail="before the click: ${o0:-no order line}; 1 s after: ${o1:-no order line}; 3 s after: ${o3:-no order line}; ${s3:-no app line}"
        # Without the no-activation line the request was sent, so the runner may have granted it and the order says
        # nothing about orderFrontRegardless(): c1 fails and c2 is not shown. The log can lag, so it is waited for.
        if ! wait_log "$since" "show MacMosh: no activation request (sample)" 10; then
            noact="the request was not left out: the log has no no-activation line, so this run did not show the ordering"
            result FAIL "$c1" "$noact; $detail"
            result NOT-SHOWN "$c2" "$noact; $detail"
        else
            detail="$detail; the no-activation line in the log: yes"
            if [ "$(first_owner "$o1")" = MacMosh ] || [ "$(first_owner "$o3")" = MacMosh ]; then
                result PASS "$c1" "$detail"
            else
                result FAIL "$c1" "$detail"
            fi
            case "$s3" in
                *" active=false"*) result PASS "$c2" "3 s after the click: $s3; ${o3:-no order line}" ;;
                *" active=true"*) result DIFFERS "$c2" "macOS made MacMosh active anyway: 3 s after the click: $s3; ${o3:-no order line}" ;;
                *) result NOT-SHOWN "$c2" "no app line 3 s after the click; ${o3:-no order line}" ;;
            esac
        fi
    else
        say "window-behind: $why"
        result NOT-SHOWN "$c1" "$why"
        result NOT-SHOWN "$c2" "$why"
    fi

    # 6. Uncover, whatever happened above.
    lim 15 osascript -e 'tell application "Finder" to close every window' >> "$LOG" 2>&1 \
        || say "Finder's windows were not closed"
    stop_app
}

# crash_reports <folder>: copies every MacMosh report there to crashes/, the menu's step's included. Each crash report
# newer than this run's start (find -newermt: "a direct date specification") is a crash during these checks: one FAIL
# row naming it (issue #303). Apple, "Interpreting the JSON format of a crash report": "Starting with iOS 15 and macOS
# 12, apps that generate crash reports store the data as JSON in files with an .ips extension", and bug_type is "Type
# 309 for the crash reports this article describes. You might encounter other types." So only a MacMosh*.ips file
# whose bug_type is 309 counts; the name's MacMosh start is this script's own filter, which no Apple page states.
crash_reports() {
    local report
    mkdir -p "$OUT/crashes"
    find "$1" -name 'MacMosh*' -exec cp {} "$OUT/crashes/" \; 2>/dev/null
    while IFS= read -r report; do
        grep -qE '"bug_type" *: *"?309"?[ ,}]' "$report" || continue
        result FAIL "MacMosh does not crash during the run" "crash report ${report##*/}"
    done < <(find "$1" -name 'MacMosh*.ips' -newermt "$run_since" 2>/dev/null)
}

############################################################ the run
say "driving the window of $APP on $os ($(sw_vers -productVersion))"
# The bottom of the main screen's visible part, above the Dock, from menutool's "display main bounds=(0.0, 0.0, 1024.0,
# 768.0) screens=["(…) visible=(0.0, 62.0, 1024.0, 681.0) …"]": the screen's height less the visible part's lowest y
# (AppKit counts y up from the bottom); 768 less 63 when not read.
preflight=$(tool preflight)
screen_bottom=$(sed -n 's/.*display main bounds=([0-9.]*, [0-9.]*, [0-9.]*, \([0-9]*\).*/\1/p' <<< "$preflight" | head -n 1)
visible_low=$(sed -n 's/.*visible=([0-9.]*, \([0-9]*\).*/\1/p' <<< "$preflight" | head -n 1)
visible_bottom=$(( ${screen_bottom:-768} - ${visible_low:-63} ))
lim 10 "$TOOL" move 600 500 > /dev/null

if [ "$mode" = saved-state ]; then
    saved_state_sample
else
    regular_app
    forms_sample
    forms_older_script
    repository_sample
    window_keys
    window_names_sample
    six_desks
    windows_sample
    ready_then_locked
    two_workhorses
    sidebar_sample
    this_mac_sample
    long_folder
    unreadable_list
    no_workhorses
    ended_sample
    settings_sample
    login_sample
    no_m_sample
    login_trial
    updates_sample
    updates_current_sample
    updates_elsewhere_sample
    script_update_sample
    window_behind_sample
fi

applog "$run_since" > "$OUT/app-log.txt"
sample=""
crash_reports "$HOME/Library/Logs/DiagnosticReports"
say "done: $failures failed check(s)"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "### Window pictures on $os${mode:+ ($mode)}"
        echo
        echo "| result | sample | check | detail |"
        echo "|---|---|---|---|"
        awk -F '\t' '{ printf "| %s | %s | %s | %s |\n", $1, $3, $4, $5 }' "$RESULTS"
    } >> "$GITHUB_STEP_SUMMARY"
fi
cat "$RESULTS"
[ "$failures" -eq 0 ]
