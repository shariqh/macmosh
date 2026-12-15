#!/bin/bash
# CI only (.github/workflows/menu-pictures.yml): starts the debug app with each sample menu
# (MACMOSH_SAMPLE_MENU, issue #113), opens its menu with posted pointer events (menutool), takes a
# picture at each step, and checks the app's log. It moves the pointer and presses keys: never run it
# on your own Mac. It needs scripts/build-app.sh --debug and the built menutool and windowtool first.
#
#   MENU_OUT=<folder> [MENU_SAMPLES="<sample function> …"] scripts/ci/drive-menu.sh
#
# MENU_SAMPLES names the sample functions to run, in order (the workflow's dark job runs "six_desks two_workhorses");
# without it every sample runs.
#
# What it leaves in MENU_OUT:
#   pictures/<os>-<sample>-<nn>-<step>.png   a screenshot of the whole screen at each step
#   ax/<os>-<sample>-<nn>-<step>.txt         the menu's rows as the accessibility tree reads them
#   driver.log    every step, menutool's and System Events' answers
#   app-log.txt   the app's own log lines (MenuLog) for the whole run
#   results.tsv   one line per check: PASS, FAIL, DIFFERS (a finding that does not fail the job) or
#                 NOT-SHOWN (the step could not be done, so nothing is known)
#
# The job fails only when the app does not start, its menu does not open, a click runs the wrong row
# or none, the app's log does not say whether a row or a line was clicked (issue #128), an open
# submenu closes under the pointer, or a held change is shown before the clicked
# row has run. In the "changing" sample it also fails when the hold could not be tested (the
# submenu never opened, fewer than two changes landed during the wait, or the held change was never
# shown), so the job cannot go green without testing it. Since look step 7 (issue 200) it also fails when a
# click on a Mac's line does not run its row or open the window, or when the two-Mac menu is not the lines the step
# gives it (after the owner's look, 30 November 2026: the Mac that needs you first, one line each, desks by name), or
# a desk's submenu does not start with what its row said after its name. How a picture looks never fails it.
# Since the regular app (issue #241) the window opens at launch: each start waits for it and closes it with its close
# button, so the menu is driven with MacMosh hidden, as before with no window. The check "the window opens at start and
# closes" fails the job when the window does not open, does not close, or leaves MacMosh not hidden; the sample goes on,
# because no check of the menu needs the window.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
OUT=${MENU_OUT:?set MENU_OUT to the folder for pictures and logs}
APP=${MENU_APP:-$root/dist/debug/MacMosh.app}
TOOL=${MENU_TOOL:-$root/dist/debug/menutool}
WTOOL=${WINDOW_TOOL:-$root/dist/debug/windowtool}
AX="$here/menu-ax.applescript"
LOG="$OUT/driver.log"
RESULTS="$OUT/results.tsv"
mkdir -p "$OUT/pictures" "$OUT/ax"
: > "$RESULTS"
os="macos$(sw_vers -productVersion | cut -d. -f1)"
failures=0
sample=""
shotn=0
app_pid=""
run_since=$(date '+%Y-%m-%d %H:%M:%S')

now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
say() { printf '%s drv %s\n' "$(now)" "$*" | tee -a "$LOG"; }
# lim <seconds> <command...>: the command, stopped by SIGALRM after that many seconds.
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed"' "$@"; }
# A moment for `log show --start`: lines from the second before this one on. The log's timestamps
# run about 0.1 s behind this clock and --start takes whole seconds, so a line written just after
# this moment can carry the previous second (a run on macOS 15 missed 'sample menu: changing' so).
moment() { date -v-1S '+%Y-%m-%d %H:%M:%S'; }
# The time now as the app's log writes it (local time, to the millisecond), to bound lines exactly.
stamp_ms() { perl -MTime::HiRes=time -MPOSIX=strftime -e '$t = time; printf "%s.%03d", strftime("%Y-%m-%d %H:%M:%S", localtime $t), ($t - int $t) * 1000'; }
# between <from stamp> <to stamp>: the log lines on stdin written from the first to the second.
between() { awk -v from="$1" -v to="$2" '{ t = $1 " " $2 } t >= from && t <= to'; }

# result <PASS|FAIL|DIFFERS|NOT-SHOWN> <check> <detail>
result() {
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$os" "$sample" "$2" "$3" >> "$RESULTS"
    say "RESULT $1 [$sample] $2: $3"
    if [ "$1" = FAIL ]; then failures=$((failures + 1)); fi
}

tool() { lim 20 "$TOOL" "$@" 2>&1 | tee -a "$LOG"; }
count() { lim 10 "$TOOL" count 2>/dev/null || echo 0; }

# wax <args>: one read of the window through the accessibility API (windowtool), for the app started last; its answer
# goes to the log by its first line, and to stdout. wax, windows, wait_windows and app_state are drive-window.sh's.
wax() {
    local r st
    if [ -z "$app_pid" ]; then echo "noapp"; return; fi
    r=$(lim 20 "$WTOOL" "$app_pid" "$@" 2>&1)
    st=$?
    printf '%s\n' "$r" | head -n 1 | sed "s/^/$(now) wax[$1] /" >> "$LOG"
    [ "$st" -ne 0 ] && say "wax[$1] exit=$st"
    printf '%s\n' "$r"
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

# app_state: windowtool's line for the app started last, "app policy=regular hidden=true active=false"; nothing when
# there is none.
app_state() { wax app | grep '^app' | tail -n 1; }

# ax <args>: one System Events call; its answer goes to the log and to stdout.
ax() {
    local r st
    r=$(lim 25 osascript "$AX" "$@" 2>&1)
    st=$?
    printf '%s\n' "$r" | sed "s/^/$(now) ax[$1] /" >> "$LOG"
    [ "$st" -ne 0 ] && say "ax[$1] exit=$st"
    printf '%s\n' "$r"
}

# find_xy <place> <prefix>: "index x y name" of that row.
find_xy() { ax find "$1" "$2" | grep '^found' | tail -n 1 | cut -d' ' -f2-; }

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

# wait_menus <want> <seconds>: until at least <want> menu windows are on screen (0: until none);
# prints how many there are then.
wait_menus() {
    local want=$1 deadline n
    deadline=$(($(date +%s) + $2))
    while :; do
        n=$(count)
        if [ "$want" -eq 0 ]; then [ "$n" -eq 0 ] && break; else [ "$n" -ge "$want" ] && break; fi
        [ "$(date +%s)" -ge "$deadline" ] && break
        sleep 0.2
    done
    printf '%s drv menu windows: want %s, have %s\n' "$(now)" "$want" "$n" >> "$LOG"
    echo "$n"
}

# snap <step>: a picture of the screen and the top menu's rows, numbered within the sample.
snap() {
    shotn=$((shotn + 1))
    local name
    name=$(printf '%s-%s-%02d-%s' "$os" "$sample" "$shotn" "$1")
    lim 15 screencapture -x "$OUT/pictures/$name.png" >> "$LOG" 2>&1 || say "screencapture failed for $name"
    if [ "$(count)" -ge 1 ]; then ax names top > "$OUT/ax/$name.txt"; fi
    say "picture $name.png"
}

bar_centre() {
    local b pos size
    b=$(ax barpos | grep '^bar' | tail -n 1)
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

# start_app <sample>: true once the app has logged that it shows the sample; then the window that opened at launch is
# closed (close_at_start), and a failure there does not make it false.
start_app() {
    sample=$1
    shotn=0
    local since support
    since=$(moment)
    support=$(mktemp -d)
    say "== $sample: start the app"
    # -ApplePersistenceIgnoreState YES: why, in drive-window.sh's start_app.
    env MACMOSH_SAMPLE_MENU="$sample" MACMOSH_SUPPORT_DIR="$support" "$APP/Contents/MacOS/MacMosh" \
        -ApplePersistenceIgnoreState YES >> "$OUT/app-stderr.txt" 2>&1 &
    app_pid=$!
    if ! wait_log "$since" "sample menu: $sample" 25 || ! kill -0 "$app_pid" 2>/dev/null; then
        result FAIL "the app starts" "no 'sample menu: $sample' line, or the process ended"
        stop_app
        return 1
    fi
    wait_log "$since" "menu refreshed" 15 > /dev/null || true
    sleep 1
    result PASS "the app starts" "pid $app_pid"
    close_at_start "$since"
}

# close_at_start <moment of the start>: the window opens at launch (issue #241, regular-app design rule 1): the log has
# window opened and the app one MacMosh window, within 15 s. Then a click on its close button closes it, which hides
# MacMosh and leaves it running (rule 5, [S12], [S27]). The close button, not Command-W: a posted key reaches only the
# active app, and an app started from its executable may not be the active one (the plan's ruling 6, design risk 21).
# One check, "the window opens at start and closes": PASS only when the count is 0 and windowtool's app line says
# hidden=true. The function always returns true, so the sample goes on after a FAIL. It counts no menu windows (MacMosh
# may be in front with its own menu bar until the close), and opens no menu.
close_at_start() {
    local check="the window opens at start and closes" opened=0 n missing cx cy state deadline=$((SECONDS + 15))
    while :; do
        if [ "$opened" -eq 0 ] && grep -qF "window opened" <<< "$(applog "$1")"; then opened=1; fi
        n=$(windows)
        [ "$opened" -eq 1 ] && [ "${n:-0}" -eq 1 ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    if [ "$opened" -eq 0 ] || [ "${n:-0}" -ne 1 ]; then
        missing=""
        [ "$opened" -eq 1 ] || missing="no 'window opened' line in the log"
        [ "${n:-0}" -eq 1 ] || missing="${missing:+$missing, and }windows=${n:-?}, not 1"
        result FAIL "$check" "within 15 s: $missing; the window was not closed"
        return 0
    fi
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    # windowtool says "close ? ?" for a button with no frame: only two whole numbers are a place to click.
    if ! [[ "${cx:-}" =~ ^[0-9]+$ && "${cy:-}" =~ ^[0-9]+$ ]]; then
        state=$(app_state)
        result FAIL "$check" "log: window opened, windows=1; no close button found; ${state:-no app line}"
        return 0
    fi
    say "close the window opened at launch: click on its close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    n=$(wait_windows 0 5)
    state=$(app_state)
    if [ "$n" -ne 0 ]; then
        # hidden=false: the click missed. hidden=true: the close ran and the accessibility API still counts a window.
        result FAIL "$check" "log: window opened; windows=$n after the click on its close button; ${state:-no app line}"
    elif [ -z "$state" ]; then
        result FAIL "$check" "log: window opened; windows=0 after the click, and no app line (notfound or no answer)"
    elif [[ "$state" != *" hidden=true "* ]]; then
        # A closed window that left MacMosh showing, or a failed accessibility read, which also says windows 0.
        result FAIL "$check" "log: window opened; windows=0 after the click, but MacMosh is not hidden; $state"
    else
        result PASS "$check" "log: window opened; windows=0 after the click on its close button; $state"
    fi
    return 0
}

stop_app() {
    close_menu
    [ -n "$app_pid" ] && kill "$app_pid" 2>/dev/null
    [ -n "$app_pid" ] && wait "$app_pid" 2>/dev/null
    app_pid=""
    sleep 1
}

# opened_or_fail <when>: opens the menu, or records that it did not open.
opened_or_fail() {
    if open_menu; then
        result PASS "the menu opens ($1)" "menu windows=$(count)"
        return 0
    fi
    result FAIL "the menu opens ($1)" "no menu window within 6 s of the click"
    return 1
}

# rest_on <row prefix> <step>: rests the pointer on a top-level row and takes a picture of its submenu.
rest_on() {
    local idx x y name n
    read -r idx x y name <<< "$(find_xy top "$1")"
    if [ -z "${y:-}" ]; then
        result NOT-SHOWN "rest on [$1]" "no such row in the accessibility tree"
        return 1
    fi
    say "rest on row $idx [$name] at $x,$y"
    tool move "$x" "$y" > /dev/null
    sleep 1
    n=$(wait_menus 2 3)
    if [ "$n" -ge 2 ]; then
        result PASS "resting on [$1] opens its submenu" "menu windows=$n"
    else
        result DIFFERS "resting on [$1] opens its submenu" "menu windows=$n"
    fi
    snap "$2"
    ax dump "$1" > "$OUT/ax/$(printf '%s-%s-%02d-%s' "$os" "$sample" "$shotn" "$2")-submenu.txt"
    ax selected top > /dev/null
}

# expect_row <check> <moment> <row id>: the app's log since then names exactly that row.
expect_row() {
    local ran
    wait_log "$2" "sample row ran: " 10 > /dev/null
    sleep 1
    ran=$(applog "$2" | grep -F "sample row ran: " | sed 's/.*sample row ran: //' | tr '\n' ' ' | sed 's/ $//')
    if [ -z "$ran" ]; then
        result FAIL "$1" "no row ran (expected $3)"
    elif [ "$ran" = "$3" ]; then
        result PASS "$1" "the log says row $ran ran"
    else
        result FAIL "$1" "expected $3, the log says: $ran"
    fi
}

# expect_asked <check> <moment> <line>: the app's log since then has that action line, which says whether
# a row's own click or a line ran it (issue #128).
expect_asked() {
    if wait_log "$2" "$3" 6 > /dev/null; then
        result PASS "$1" "log: $3"
    else
        result FAIL "$1" "no '$3' line after the click"
    fi
}

# click_in_submenu <parent prefix> <line prefix>: with the submenu open, moves sideways into it at the
# parent row's height (onto its first line, so it stays open) and clicks the line. Prints the x y it
# clicked, or nothing.
click_in_submenu() {
    local idx py sidx sx sy rest
    read -r idx _ py rest <<< "$(find_xy top "$1")"
    read -r sidx sx sy rest <<< "$(find_xy "$1" "$2")"
    if [ -z "${sy:-}" ] || [ -z "${py:-}" ]; then
        say "no position for [$2] in [$1]"
        return 1
    fi
    say "click line $sidx [$rest] of [$1] at $sx,$sy (in from $sx,$py)"
    tool move "$sx" "$py" > /dev/null
    tool click "$sx" "$sy" > /dev/null
}

############################################################ the samples
plain_sample() {
    start_app "$1" || return
    if opened_or_fail "first click"; then snap menu; fi
    stop_app
}

six_desks() {
    local since n idx x y name
    start_app six-desks || return
    if ! opened_or_fail "first click"; then stop_app; return; fi
    snap menu
    # Look step 7 (issue 200) after the owner's look: the Mac's line is its name, "Workhorse", and has the submenu;
    # a desk's row is its name, with no spaces in front: the mark's room is its indent.
    rest_on "Workhorse" workhorse-submenu
    rest_on "website" open-desk-submenu
    about_line "website" "3 windows: claude, zsh, vim, kept running, permanent, open in 2 tabs"
    rest_on "garden" closed-desk-submenu
    about_line "garden" "closed"

    # A click on a desk's row opens that desk: its primary action, here a log line naming the row.
    read -r idx x y name <<< "$(find_xy top "website")"
    since=$(moment)
    say "click on row $idx [$name] at $x,$y"
    tool click "$x" "$y" > /dev/null
    expect_row "a click on a desk's row runs that desk's row" "$since" "desk:workhorse:website"
    expect_asked "a click on a desk's row is logged as the row" "$since" "menu action: tab connect (row)"
    n=$(wait_menus 0 2)
    if [ "$n" -eq 0 ]; then
        result PASS "the menu closes after the click" "menu windows=0"
    else
        result DIFFERS "the menu closes after the click" "menu windows=$n"
    fi
    snap after-desk-click

    # New window, in a desk's submenu.
    if opened_or_fail "for New window"; then
        rest_on "api" api-submenu
        since=$(moment)
        if click_in_submenu "api" "New window"; then
            expect_row "a click on New window in api's submenu runs that line" "$since" "desk:workhorse:api:window"
            expect_asked "a click on New window in api's submenu is logged as a line" "$since" "menu action: run desk (line)"
        else
            result NOT-SHOWN "a click on New window in api's submenu" "the line was not found"
        fi
        snap after-new-window
    fi

    # Escape closes the menu.
    if opened_or_fail "for Escape"; then
        tool keys 53 1 300 > /dev/null
        n=$(wait_menus 0 3)
        if [ "$n" -eq 0 ]; then
            result PASS "Escape closes the menu" "menu windows=0"
        else
            result DIFFERS "Escape closes the menu" "menu windows=$n"
        fi
        snap after-escape
    fi

    # Look step 7 (issue 200): a click on the Ready Mac's row shows the Mac's page in the window, its primary action.
    # After the owner's look the row is the Mac's name, "Workhorse"; the checks keep 7a's names.
    if opened_or_fail "for the Ready line"; then
        read -r idx x y name <<< "$(find_xy top "Workhorse")"
        if [ -z "${y:-}" ]; then
            result FAIL "a click on the Ready line runs its row" "no row named Workhorse in the accessibility tree"
        else
            since=$(moment)
            say "click on row $idx [$name] at $x,$y"
            tool click "$x" "$y" > /dev/null
            expect_row "a click on the Ready line runs its row" "$since" "wh:workhorse"
            expect_asked "a click on the Ready line is logged as the row" "$since" "menu action: page (row)"
            # since is one to two seconds before the click. When the start saw its own window opened (close_at_start), that
            # line is many steps and seconds earlier, so only a new line counts. A window that opened after the start's 15 s
            # can log its line after since and satisfy this wait; the start's own check has then FAILed, so the job fails.
            if wait_log "$since" "window opened" 10; then
                result PASS "a click on the Ready line opens the window" "log: window opened"
            else
                result FAIL "a click on the Ready line opens the window" "no 'window opened' line within 10 s of the click"
            fi
        fi
        sleep 1
        snap after-ready-click
    fi
    stop_app
}

# window_click <check> <line prefix> <row id> <log text> <step> <action line>: with the menu open, rests on
# website's row (a picture named after <step>), clicks that line of its submenu, and checks that the log
# names that row, the action as a line's (issue #128), and the action's outcome.
window_click() {
    local since
    rest_on "website" "$5"
    since=$(moment)
    if click_in_submenu "website" "$2"; then
        expect_row "$1" "$since" "$3"
        expect_asked "$1: logged as a line" "$since" "$6"
        if wait_log "$since" "$4" 6 > /dev/null; then
            result PASS "$1: the action ran" "log: $4"
        else
            result FAIL "$1: the action ran" "no '$4' line after the click"
        fi
    else
        result FAIL "$1" "the line [$2] was not found in website's submenu"
    fi
}

# The sample with a line per window (issue #124): the top level, a desk's submenu with a window in a tab, one
# open in another tab and one with no tab, a click on a window line with no tab and on one in a tab, the
# workhorse's submenu with the summary one fact per line, and the submenus of shop and garden.
windows_sample() {
    local n base since
    start_app windows || return
    if ! opened_or_fail "first click"; then stop_app; return; fi
    snap menu
    base=$(printf '%s-%s' "$os" "$sample")
    window_click "a click on a window line with no tab runs that line" "vim" "desk:workhorse:website:win:@3" \
        "menu action done: tab connect: tab opened" website-submenu "menu action: tab connect (line)"
    n=$(wait_menus 0 2)
    if [ "$n" -eq 0 ]; then
        result PASS "the menu closes after the window line's click" "menu windows=0"
    else
        result DIFFERS "the menu closes after the window line's click" "menu windows=$n"
    fi
    snap after-window-click
    if opened_or_fail "for the window line in a tab"; then
        window_click "a click on a window line in a tab runs that line" "claude (in a tab)" \
            "desk:workhorse:website:win:@1" "menu action done: focus connect: tab selected" website-submenu-again \
            "menu action: focus connect (line)"
        snap after-tab-click
    fi
    # Name a window… (issue 144): the sample's script is 0.11.0, so website's submenu has it right after New
    # window; a click opens a tab with the form that asks, logged as a line, as Rename… is.
    if opened_or_fail "for Name a window…"; then
        rest_on "website" name-window-submenu
        ax names "website" > "$OUT/ax/$base-website-submenu-names.txt"
        if [ "$(grep -A1 -x "New window" "$OUT/ax/$base-website-submenu-names.txt" | sed -n 2p)" = "Name a window…" ]; then
            result PASS "Name a window… comes right after New window" "see ax/$base-website-submenu-names.txt"
        else
            result FAIL "Name a window… comes right after New window" "see ax/$base-website-submenu-names.txt"
        fi
        since=$(moment)
        if click_in_submenu "website" "Name a window"; then
            expect_row "a click on Name a window… runs that line" "$since" "desk:workhorse:website:nameWindow"
            expect_asked "a click on Name a window… is logged as a line" "$since" "menu action: tab desk (line)"
            if wait_log "$since" "menu action done: tab desk: tab opened" 6 > /dev/null; then
                result PASS "a click on Name a window… opens a tab" "log: menu action done: tab desk: tab opened"
            else
                result FAIL "a click on Name a window… opens a tab" "no 'menu action done: tab desk: tab opened' line after the click"
            fi
        else
            result FAIL "a click on Name a window… runs that line" "the line was not found in website's submenu"
        fi
        snap after-name-window-click
    fi
    if opened_or_fail "for the workhorse's submenu"; then
        # Look step 7 (issue 200) after the owner's look: the Mac's line, "Workhorse", has the submenu.
        rest_on "Workhorse" workhorse-submenu
        ax names "Workhorse" > "$OUT/ax/$base-workhorse-submenu-names.txt"
        if grep -qx "Sign-ins working" "$OUT/ax/$base-workhorse-submenu-names.txt" \
            && grep -qx "On power, 82%" "$OUT/ax/$base-workhorse-submenu-names.txt"; then
            result PASS "the summary is one fact per line" "lines 'Sign-ins working' … 'On power, 82%' in the workhorse's submenu"
        else
            result FAIL "the summary is one fact per line" "see ax/$base-workhorse-submenu-names.txt"
        fi
        # Two more desks: a window in two tabs beside a window of the same name, and a closed permanent desk.
        rest_on "shop" shop-submenu
        about_line "shop" "2 windows, 1 in a tab"
        rest_on "garden" garden-submenu
    fi
    stop_app
}

# Look step 7 (issue 200), after the owner's look (30 November 2026): two Macs, Workhorse Ready and Spare Locked,
# saved in that order. The Mac that needs you comes first, each on one line: Spare's with the yellow triangle and its
# state's words, Workhorse's its name alone, then its desks by name, each with the green dot or the dot's room. The
# rows' names (AXTitle) are their words. A click on Spare's line runs its row and opens the window.
two_workhorses() {
    local since base idx x y name
    start_app two-workhorses || return
    if ! opened_or_fail "first click"; then stop_app; return; fi
    snap menu
    base=$(printf '%s-%s' "$os" "$sample")
    ax names top > "$OUT/ax/$base-names.txt"
    cat > "$OUT/ax/$base-names-wanted.txt" <<'NAMES'
Spare · Locked after a restart
Workhorse
website
api
notes
blog
shop
garden
New desk…
<no name>
Add a Mac…
Check now
<no name>
Open MacMosh
Quit MacMosh
NAMES
    if diff "$OUT/ax/$base-names-wanted.txt" "$OUT/ax/$base-names.txt" >> "$LOG" 2>&1; then
        result PASS "the Mac that needs you comes first, one line each" "ax/$base-names.txt is the wanted list, line for line"
    else
        result FAIL "the Mac that needs you comes first, one line each" "ax/$base-names.txt differs from ax/$base-names-wanted.txt (the diff is in driver.log)"
    fi
    # Every attribute of Spare's line, website's and garden's, and of what is inside each. On macOS 15 and 26 a menu
    # line has its title and no description, so VoiceOver hears the line's words and not the marks' meaning
    # (MenuRow.spoken); a finding, never a failure.
    local described=0
    for idx in 1 3 8; do
        ax attrs top "$idx" > "$OUT/ax/$base-attrs-$idx.txt"
        grep -q '^AXDescription=.' "$OUT/ax/$base-attrs-$idx.txt" && described=$((described + 1))
    done
    result DIFFERS "a marked line's accessibility has the marks' meaning" "$described of 3 marked lines have an AXDescription; see ax/$base-attrs-*.txt"
    ax dump top > "$OUT/ax/$base-dump-top.txt"
    rest_on "website" website-submenu
    read -r idx x y name <<< "$(find_xy top "Spare")"
    if [ -z "${y:-}" ]; then
        result FAIL "a click on the state line runs that Mac's row" "no row named Spare… in the accessibility tree"
    else
        since=$(moment)
        say "click on row $idx [$name] at $x,$y"
        tool click "$x" "$y" > /dev/null
        expect_row "a click on the state line runs that Mac's row" "$since" "wh:spare"
        expect_asked "a click on the state line is logged as a line" "$since" "menu action: page (line)"
        # since is one to two seconds before the click. When the start saw its own window opened (close_at_start), that line
        # is many steps and seconds earlier, so only a new line counts. A window that opened after the start's 15 s can
        # log its line after since and satisfy this wait; the start's own check has then FAILed, so the job fails.
        if wait_log "$since" "window opened" 10; then
            result PASS "a click on the state line opens the window" "log: window opened"
        else
            result FAIL "a click on the state line opens the window" "no 'window opened' line within 10 s of the click"
        fi
    fi
    sleep 1
    snap after-state-click
    stop_app
}

# about_line <desk> <words>: with that desk's submenu open, its first line is <words> (look step 7 after the owner's
# look: what the desk's row said after its name) and the line after it has no name (the separator).
about_line() {
    local names first second
    names=$(ax names "$1")
    printf '%s\n' "$names" > "$OUT/ax/$(printf '%s-%s' "$os" "$sample")-$1-submenu-names.txt"
    first=$(sed -n 1p <<< "$names")
    second=$(sed -n 2p <<< "$names")
    if [ "$first" = "$2" ] && [ "$second" = "<no name>" ]; then
        result PASS "$1's submenu starts with what its row said" "[$first], then a separator"
    else
        result FAIL "$1's submenu starts with what its row said" "first [$first], second [$second]; wanted [$2], then a separator"
    fi
}

changing() {
    local since open_since hold_since click_since n idx x y name watch fewest changes lines row_at shown_at base
    local watch_from watch_to gap shown_change api_change
    local sel_before sel_after quick ms before
    start_app changing || return
    open_since=$(moment)
    if ! opened_or_fail "first click"; then stop_app; return; fi
    snap menu

    # Rest on a desk's row until its submenu is open, then wait across at least two changes.
    read -r idx x y name <<< "$(find_xy top "website")"
    say "rest on row $idx [$name] at $x,$y"
    tool move "$x" "$y" > /dev/null
    n=$(wait_menus 2 4)
    if [ "$n" -lt 2 ]; then
        result FAIL "the submenu stays open while the menu changes" "the hold was not tested: the submenu never opened (menu windows=$n)"
    else
        sleep 0.3
        base=$(printf '%s-%s' "$os" "$sample")
        ax names top > "$OUT/ax/$base-hold-before-top.txt"
        ax dump "website" > "$OUT/ax/$base-hold-before-submenu.txt"
        sel_before=$(ax selected top | grep '^selected' | tail -n 1)
        snap submenu-open-before-the-wait
        hold_since=$(moment)
        # The last change the app had made when the wait began; the menu on screen shows it or an older one.
        shown_change=$(applog "$open_since" | sed -n 's/.*sample changed: change=\([0-9]*\).*/\1/p' | tail -n 1)
        watch_from=$(stamp_ms)
        watch=$(tool watch 7.5 hold)
        watch_to=$(stamp_ms)
        fewest=$(sed -n 's/.*done after .* fewest=\([0-9]*\).*/\1/p' <<< "$watch")
        gap=$(sed -n 's/.*done after .* about \([0-9]*\) ms apart.*/\1/p' <<< "$watch")
        snap submenu-open-after-7s
        ax names top > "$OUT/ax/$base-hold-after-top.txt"
        ax dump "website" > "$OUT/ax/$base-hold-after-submenu.txt"
        sel_after=$(ax selected top | grep '^selected' | tail -n 1)
        n=$(count)
        # Only the changes that landed while the menu windows were being watched count.
        changes=$(applog "$hold_since" | between "$watch_from" "$watch_to" | grep -c "sample changed:")
        if [ "${fewest:-0}" -ge 2 ] && [ "$n" -ge 2 ] && [ "$changes" -ge 2 ]; then
            result PASS "the submenu stays open while the menu changes" "menu windows never below 2 in 7.5 s (a sample about every ${gap:-?} ms); $changes sample changes during the watch"
        elif [ "${fewest:-0}" -ge 2 ] && [ "$n" -ge 2 ]; then
            result FAIL "the submenu stays open while the menu changes" "the hold was not tested: only $changes sample change(s) during the 7.5 s watch"
        else
            result FAIL "the submenu stays open while the menu changes" "fewest menu windows ${fewest:-?}, now $n; $changes sample changes during the watch"
        fi
        if [[ "$sel_before" == *"website"* ]] && [ "$sel_after" = "$sel_before" ] \
            && cmp -s "$OUT/ax/$base-hold-before-submenu.txt" "$OUT/ax/$base-hold-after-submenu.txt"; then
            result PASS "the accessibility tree shows the submenu still open" "website's row still highlighted; the submenu at the same place with the same lines"
        else
            result FAIL "the accessibility tree shows the submenu still open" "highlighted before [$sel_before], after [$sel_after]; see ax/$base-hold-*-submenu.txt"
        fi
        # From the start of the wait up to the click: no held change may be shown in that time.
        if grep -qF "menu showed the held change" <<<"$(applog "$hold_since" | between "$watch_from" "$(stamp_ms)")"; then
            result FAIL "no held change is shown while the menu is open" "a 'menu showed the held change' line during the wait, before the click"
        else
            result PASS "no held change is shown while the menu is open" "no 'menu showed the held change' line from the start of the wait to the click"
        fi
        if cmp -s "$OUT/ax/$base-hold-before-top.txt" "$OUT/ax/$base-hold-after-top.txt"; then
            result PASS "the open menu's rows did not change" "the accessibility tree reads the same rows before and after"
        else
            result FAIL "the open menu's rows did not change" "see ax/$base-hold-*-top.txt"
        fi
        # HoldStill holds whenever the open menu has submenu rows (spec 6.4), so this line can come
        # before the pointer reaches a row: it shows a change was held while the menu was open, not
        # that a submenu window was up at that moment.
        if wait_log "$open_since" "menu held a change: open with a submenu" 5; then
            result PASS "the app held a change" "log: menu held a change: open with a submenu (written while the menu was open)"
        else
            result FAIL "the app held a change" "no 'menu held a change: open with a submenu' line"
        fi

        # A click on a line in the open submenu runs it, and the held change waits until after it.
        click_since=$(moment)
        if click_in_submenu "website" "New window"; then
            expect_row "a click on New window in the held submenu runs that line" "$click_since" "desk:workhorse:website:window"
            wait_log "$click_since" "menu showed the held change" 6 > /dev/null
            lines=$(applog "$click_since")
            printf '%s\n' "$lines" | sed 's/^/app since the click: /' >> "$LOG"
            row_at=$(printf '%s\n' "$lines" | grep -nF "sample row ran: desk:workhorse:website:window" | head -n 1 | cut -d: -f1)
            shown_at=$(printf '%s\n' "$lines" | grep -nF "menu showed the held change" | head -n 1 | cut -d: -f1)
            if [ -z "$shown_at" ]; then
                result FAIL "the held change is shown after the clicked row ran" "no 'menu showed the held change' line after the click"
            elif [ -z "$row_at" ]; then
                result FAIL "the held change is shown after the clicked row ran" "the change was shown and the row never ran"
            elif [ "$shown_at" -gt "$row_at" ]; then
                result PASS "the held change is shown after the clicked row ran" "$(printf '%s\n' "$lines" | sed -n "${shown_at}p" | sed 's/.*\] //')"
            else
                result FAIL "the held change is shown after the clicked row ran" "the change came first"
            fi
        else
            result FAIL "a click on New window in the held submenu" "the hold was not tested: the line was not found"
        fi
        sleep 1

        # Opened again, the menu shows what changed.
        if opened_or_fail "again after the held change"; then
            snap reopened-shows-the-change
            if ! cmp -s "$OUT/ax/$base-hold-before-top.txt" "$OUT/ax/$(printf '%s-%02d' "$base" "$shotn")-reopened-shows-the-change.txt"; then
                result PASS "the reopened menu shows the change" "the rows differ from before the wait"
            else
                # Since look step 7 after the owner's look a desk's row is its name alone, so the top rows differ only
                # while scratch comes and goes (every other change). api's second window is named after each change,
                # and its submenu's first line says so: there the reopened menu must show a later change.
                rest_on "api" reopened-api-submenu
                api_change=$(ax names "api" | sed -n 1p | sed -n 's/.*tests \([0-9]*\).*/\1/p')
                if [ -n "$api_change" ] && [ -n "$shown_change" ] && [ "$api_change" -gt "$shown_change" ]; then
                    result PASS "the reopened menu shows the change" "the top rows read the same; api's submenu names change $api_change, after change $shown_change before the wait"
                else
                    result FAIL "the reopened menu shows the change" "the top rows read the same, and api's submenu names change ${api_change:-none}, change ${shown_change:-none} before the wait"
                fi
            fi
            close_menu
        fi
    fi

    # A click on a desk's row that lands before its submenu has opened.
    sleep 1
    if opened_or_fail "for the quick click"; then
        read -r idx x y name <<< "$(find_xy top "website")"
        since=$(moment)
        say "quick click on row $idx [$name] at $x,$y"
        quick=$(tool rushclick "$x" "$y")
        ms=$(sed -n 's/.*button down \([0-9]*\) ms after.*/\1/p' <<< "$quick")
        before=$(sed -n 's/.*menu windows just before it: \([0-9]*\).*/\1/p' <<< "$quick")
        if [ "${ms:-999}" -le 100 ] && [ "${before:-0}" -eq 1 ]; then
            result PASS "the quick click lands before the submenu opens" "button down ${ms} ms after the pointer arrived; 1 menu window just before it"
        else
            result NOT-SHOWN "the quick click lands before the submenu opens" "button down ${ms:-?} ms after the pointer arrived; ${before:-?} menu window(s) just before it"
        fi
        expect_row "a click on a desk's row before its submenu opens runs that desk's row" "$since" "desk:workhorse:website"
        snap after-quick-click
    fi
    stop_app
}

############################################################ the run
say "driving $APP on $os ($(sw_vers -productVersion))"
tool preflight > /dev/null
lim 10 "$TOOL" move 600 500 > /dev/null

if [ -n "${MENU_SAMPLES:-}" ]; then
    for f in $MENU_SAMPLES; do
        case "$f" in
            six_desks | windows_sample | two_workhorses | changing) "$f" ;;
            *) say "MENU_SAMPLES names no sample function [$f]"; failures=$((failures + 1)) ;;
        esac
    done
else
    six_desks
    windows_sample
    plain_sample sign-ins-off
    plain_sample locked
    plain_sample waiting-for-login
    two_workhorses
    plain_sample no-workhorses
    changing
fi

applog "$run_since" > "$OUT/app-log.txt"
sample=""
say "done: $failures failed check(s)"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "### Menu pictures on $os"
        echo
        echo "| result | sample | check | detail |"
        echo "|---|---|---|---|"
        awk -F '\t' '{ printf "| %s | %s | %s | %s |\n", $1, $3, $4, $5 }' "$RESULTS"
    } >> "$GITHUB_STEP_SUMMARY"
fi
cat "$RESULTS"
[ "$failures" -eq 0 ]
