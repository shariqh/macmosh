#!/bin/bash
# TEMPORARY PROBE for issue #265. It lives only on a probe/ branch and is not for main.
#
# The owner's report: with MacMosh's window open behind another app, Open MacMosh in the M's menu leaves the window in
# the background, because macOS declined MacMosh's activation request (NSApp.activate()). On GitHub's runners macOS
# usually grants it, so this probe imitates a declined request by leaving it out (the debug app's MACMOSH_PROBE_SHOW,
# Sources/MacMoshApp/MenuContent.swift). For each value it starts the debug app once with the no-workhorses sample,
# covers MacMosh's window with a Finder window five times and clicks Open MacMosh (case covered), then five times
# closes the window first, which hides MacMosh, and does the same (case hidden). It reads the order of the windows on
# screen (ordertool, scripts/ci/probe-order.swift) before the click and 1 s and 3 s after it. It checks nothing, prints
# lines that begin with PROBE, and exits 0. It moves the pointer and brings Finder forward: GitHub's runners only.
#
#   PROBE_OUT=<folder> scripts/ci/open-front-probe.sh
#
# The helpers are copies of scripts/ci/drive-window.sh's (lim, moment, applog, tool, max, wax, open_menu, close_menu,
# app_state, stop_app, wait_windows); the driver is not sourced, because it runs its samples.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
OUT=${PROBE_OUT:-$(mktemp -d)}
APP=$root/dist/debug/MacMosh.app
TOOL=$root/dist/debug/menutool
WTOOL=$root/dist/debug/windowtool
OTOOL=$root/dist/debug/ordertool
MAX="$here/menu-ax.applescript"
SAMPLE=no-workhorses
mkdir -p "$OUT"
LOG="$OUT/probe.log"
TRIES="$OUT/tries.tsv"
: > "$LOG"
: > "$TRIES"
app_pid=""
clicked_at=""
run_since=$(date '+%Y-%m-%d %H:%M:%S')

now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
# say: a line for the log only. probe: a line that begins with PROBE, printed and logged.
say() { printf '%s drv %s\n' "$(now)" "$*" >> "$LOG"; }
probe() { printf 'PROBE %s\n' "$*" | tee -a "$LOG"; }
# lim <seconds> <command...>: the command, stopped by SIGALRM after that many seconds.
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed"' "$@"; }
# A moment for `log show --start`: lines from the second before this one on.
moment() { date -v-1S '+%Y-%m-%d %H:%M:%S'; }

tool() { lim 20 "$TOOL" "$@" 2>&1 | tee -a "$LOG"; }
count() { lim 10 "$TOOL" count 2>/dev/null || echo 0; }

# max <args>: one System Events call on the menu (menu-ax.applescript). wax <args>: one read of the
# window through the accessibility API (windowtool), for the app started last.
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
        applog "$1" | grep -qF "$2" && return 0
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

# click_open: opens the M's menu and clicks Open MacMosh, as drive-window.sh's open_window does, with its scroll
# handling, and checks nothing. clicked_at is the second of the click, for the app's log; empty when there was none.
click_open() {
    local idx x y name try
    clicked_at=""
    if ! open_menu; then
        probe "    the menu did not open"
        return 1
    fi
    read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
    if [ -z "${y:-}" ]; then
        probe "    no Open MacMosh line in the menu"
        close_menu
        return 1
    fi
    for try in 30 -30; do
        [ "$y" -le $((visible_bottom - 12)) ] && break
        say "Open MacMosh is at $x,$y, below the visible bottom ($visible_bottom): scroll the menu by $try lines"
        tool scroll "$x" $((visible_bottom - 20)) "$try" > /dev/null
        sleep 1.5
        read -r idx x y name <<< "$(max find top "Open MacMosh" | grep '^found' | tail -n 1 | cut -d' ' -f2-)"
        [ -z "${y:-}" ] && y=$((visible_bottom + 1))
    done
    clicked_at=$(date '+%Y-%m-%d %H:%M:%S')
    say "click on line $idx [$name] at $x,$y"
    tool click "$x" "$y" > /dev/null
}

# order_line: ordertool's line, logged whole; front_line: windowtool's front line.
order_line() {
    local r
    r=$(lim 10 "$OTOOL" 2>&1 | grep '^order' | tail -n 1)
    say "${r:-no order line}"
    echo "$r"
}
front_line() { wax front | grep '^front' | tail -n 1; }

# first_owner <order line>: the owner of the front window, none when there is none.
first_owner() {
    case "$1" in
        "" | "order none") echo none ;;
        "order unreadable") echo unreadable ;;
        *) sed 's/^order //; s/ \[.*//' <<< "$1" ;;
    esac
}

# flag <line> <key>: the word after "<key>=" in that line, none when it is not there.
flag() {
    local v
    v=$(sed -n "s/.* $2=\([A-Za-z]*\).*/\1/p" <<< " $1")
    echo "${v:-none}"
}

# ensure_shown <label>: MacMosh's window is open and MacMosh not hidden; when not, Open MacMosh is clicked once.
ensure_shown() {
    local n state
    n=$(windows)
    state=$(app_state)
    if [ "${n:-0}" -lt 1 ] || [[ "$state" == *" hidden=true"* ]]; then
        say "windows=${n:-none}; ${state:-no app line}: click Open MacMosh to show the window"
        click_open
        wait_windows 1 10 > /dev/null
        sleep 1.5
        close_menu
        n=$(windows)
        state=$(app_state)
    fi
    probe "    $1 ready: windows=${n:-none}; ${state:-none}"
}

# cover: Finder in front, with a window over the screen's visible area.
cover() {
    local r st
    lim 15 /usr/bin/open "$HOME" >> "$LOG" 2>&1 || say "open of the home folder failed"
    sleep 1
    r=$(lim 15 osascript -e "tell application \"Finder\" to set bounds of front window to {$fl, $ft, $fr, $fb}" 2>&1)
    st=$?
    say "Finder's bounds set to {$fl, $ft, $fr, $fb}: exit=$st ${r}"
    [ "$st" -eq 0 ] || probe "    Finder's bounds were not set (exit $st): ${r:-no answer}"
}

uncover() {
    lim 15 osascript -e 'tell application "Finder" to close every window' >> "$LOG" 2>&1 \
        || probe "    Finder's windows were not closed"
}

# close_window: a click on MacMosh's close button (in the regular app this hides MacMosh).
close_window() {
    local cx="" cy="" n state
    read -r _ cx cy <<< "$(wax close | grep '^close' | tail -n 1)"
    if ! [[ "${cx:-}" =~ ^[0-9]+$ && "${cy:-}" =~ ^[0-9]+$ ]]; then
        probe "    no close button found; $(app_state)"
        return 1
    fi
    say "click on the window's close button at $cx,$cy"
    tool click "$cx" "$cy" > /dev/null
    n=$(wait_windows 0 5)
    sleep 1
    state=$(app_state)
    probe "    after the close button: windows=$n; ${state:-none}"
}

# start <value>: the debug app with MACMOSH_PROBE_SHOW=<value> and the sample, its window kept open.
start() {
    local value=$1 since n="" opened=0 deadline
    since=$(moment)
    say "== show=$value: start the app"
    env MACMOSH_PROBE_SHOW="$value" MACMOSH_SAMPLE_MENU="$SAMPLE" MACMOSH_SUPPORT_DIR="$(mktemp -d)" \
        "$APP/Contents/MacOS/MacMosh" -ApplePersistenceIgnoreState YES >> "$OUT/app-stderr.txt" 2>&1 &
    app_pid=$!
    wait_log "$since" "sample menu: $SAMPLE" 25 || true
    wait_log "$since" "menu refreshed" 15 > /dev/null || true
    sleep 2
    deadline=$((SECONDS + 15))
    while :; do
        if [ "$opened" -eq 0 ] && grep -qF "window opened" <<< "$(applog "$since")"; then opened=1; fi
        n=$(windows)
        [ "$opened" -eq 1 ] && [ "${n:-0}" -eq 1 ] && break
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 0.5
    done
    probe "show=$value started: pid $app_pid; 'window opened' seen: $opened; windows=${n:-none}; $(app_state)"
}

# one_try <value> <covered|hidden> <n>
one_try() {
    local value=$1 kind=$2 try=$3 o0 o1 o3 f0 f1 f3 s1 s3 t0 rest before after1 after3 active1 active3 hidden3
    local ordered=none extra=""
    ensure_shown "show=$value case=$kind try=$try"
    [ "$kind" = hidden ] && close_window
    cover
    sleep 2
    o0=$(order_line)
    f0=$(front_line)
    before=$(first_owner "$o0")
    [ "$before" = MacMosh ] && extra=" precondition=missed"
    say "before the click: ${o0:-no order line}; ${f0:-no front line}"
    click_open
    t0=$(now)
    sleep 1
    o1=$(order_line)
    f1=$(front_line)
    s1=$(app_state)
    say "1 s after the click: ${o1:-no order line}; ${f1:-no front line}; ${s1:-no app line}"
    rest=$(awk -v a="$t0" -v b="$(now)" 'BEGIN { r = 3 - (b - a); if (r < 0) r = 0; printf "%.2f", r }')
    sleep "$rest"
    o3=$(order_line)
    f3=$(front_line)
    s3=$(app_state)
    say "3 s after the click: ${o3:-no order line}; ${f3:-no front line}; ${s3:-no app line}"
    close_menu
    after1=$(first_owner "$o1")
    after3=$(first_owner "$o3")
    active1=$(flag "$s1" active)
    active3=$(flag "$s3" active)
    hidden3=$(flag "$s3" hidden)
    if [ -n "$clicked_at" ]; then
        ordered=$(applog "$clicked_at" | grep -cF "probe: ordered")
    fi
    probe "show=$value case=$kind try=$try before=$before after1=$after1 after3=$after3 active1=$active1 active3=$active3 hidden3=$hidden3 ordered=${ordered:-none}$extra"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$value" "$kind" "$try" "$before" "$after1" "$after3" \
        "$active1" "$active3" "$hidden3" "${ordered:-none}" >> "$TRIES"
    uncover
    sleep 1
}

############################################################ the run
say "probing on macOS $(sw_vers -productVersion)"
# The main screen's visible part, above the Dock and under the menu bar, from menutool's "display main bounds=(0.0,
# 0.0, 1024.0, 768.0) screens=["(…) visible=(0.0, 62.0, 1024.0, 681.0) …"]" (AppKit counts y up from the bottom),
# turned into Finder's {left, top, right, bottom}, which counts y down from the top. 1024 by 768 with the visible part
# at 0, 63, 1024 by 680 when not read.
preflight=$(tool preflight)
screen_h=$(sed -n 's/.*display main bounds=([0-9.]*, [0-9.]*, [0-9.]*, \([0-9]*\).*/\1/p' <<< "$preflight" | head -n 1)
read -r vx vy vw vh <<< "$(sed -n 's/.*visible=(\([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*, \([0-9-]*\)[0-9.]*).*/\1 \2 \3 \4/p' <<< "$preflight" | head -n 1)"
screen_h=${screen_h:-768}
vx=${vx:-0}; vy=${vy:-63}; vw=${vw:-1024}; vh=${vh:-680}
visible_bottom=$((screen_h - vy))
fl=$vx; ft=$((screen_h - vy - vh)); fr=$((vx + vw)); fb=$visible_bottom
probe "macOS $(sw_vers -productVersion); sample $SAMPLE; Finder's window at {$fl, $ft, $fr, $fb}"
lim 10 "$TOOL" move 600 500 > /dev/null

for value in plain no-ask regardless regardless-ask; do
    start "$value"
    for try in 1 2 3 4 5; do one_try "$value" covered "$try"; done
    for try in 1 2 3 4 5; do one_try "$value" hidden "$try"; done
    stop_app
done

for value in plain no-ask regardless regardless-ask; do
    for kind in covered hidden; do
        awk -F '\t' -v v="$value" -v k="$kind" '
            $1 == v && $2 == k { n++; if ($5 == "MacMosh") a1++; if ($6 == "MacMosh") a3++; if ($8 == "true") ac++ }
            END { printf "PROBE summary show=%s case=%s tries=%d first1=%d first3=%d active3=%d\n", v, k, n, a1, a3, ac }
        ' "$TRIES" | tee -a "$LOG"
    done
done

{
    echo "== the app's log since $run_since"
    applog "$run_since"
} >> "$LOG"
probe "done; the full log: $LOG"
exit 0
