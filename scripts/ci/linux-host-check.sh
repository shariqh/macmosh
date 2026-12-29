#!/bin/bash
# CI only (.github/workflows/host-linux.yml, issue #225): runs the branch's host/macmosh-host on GitHub's Ubuntu 24.04
# runner against Ubuntu's own tmux, procps, coreutils and systemd, and compares its status report with the Linux
# report the app's tests parse (Tests/MacMoshKitTests/Fixtures/status/linux.txt). It starts tmux and changes this
# account's lingering: never run it on your own machine.
#
#   scripts/ci/linux-host-check.sh
#
# Nothing proves this script before its first run on a runner, so it never stops at a failed step: every check writes
# one row, PASS, FAIL or NOTE, with the command's exit status and the first line of its stderr, and one run shows
# everything that is wrong. It exits 1 when any row is a FAIL. The rows go to the log, to results.tsv in the work
# folder and, on a runner, to the job's summary as a "| Fact | Found |" table. No row prints the environment, a key or
# a file from the runner's own home: the script runs with a temporary HOME, MACMOSH_HOME and a tmux socket of its own
# (macmosh-test-linux-<pid>), and the key the uninstall step looks for is made up here from one repeated letter.
#
# The steps, in order (plan Task 3.2, and the steps the review of the script's Linux side added to it):
#   1. Facts the script relies on: uname, id -un, ps's terminal column for a process with none, ps -A's pid and ppid
#      columns, loginctl's Linger, locale -a, os-release, no scutil or pmset, systemd-run.
#   2. The app's install and update commands (Fixtures/host-install/commands.txt), under /bin/sh and /bin/bash, with
#      the right byte count and with a wrong one.
#   3. The desk commands on the installed script, a stale lock among them, and no window named [tmux].
#   4. The report's record types against the fixture's.
#   5. Lingering: the desk server started again, through systemd-run when lingering can be turned on.
#   6. uninstall --key --disable-linger, with a plain authorized_keys and with one that is a link.
#   7. Clean-up: the test desk server ends; the work folder is left for the runner to discard.
set -uo pipefail

# Stop before any step anywhere but on a GitHub-hosted Linux runner. On a Mac, uninstall would reach the real launchctl
# and boot out the person's own login agent (its label is fixed; the temporary HOME moves only the agent's file), and on
# a person's own Linux server, or their self-hosted runner, which sets GITHUB_ACTIONS too, the lingering steps would
# change their account's lingering. GitHub: "GITHUB_ACTIONS: Always set to true when GitHub Actions is running the
# workflow."; "RUNNER_ENVIRONMENT: ... github-hosted for GitHub-hosted runners provided by GitHub, and self-hosted for
# self-hosted runners configured by the repository owner." (regular-app design [S59], as in scripts/ci/drive-window.sh).
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ] || [ "$(uname -s)" != Linux ]; then
    echo "linux-host-check: runs only on a GitHub-hosted Linux runner; nothing was run" >&2
    exit 1
fi

here=$(cd "$(dirname "$0")/../.." && pwd)
SOURCE="$here/host/macmosh-host"
FIXTURE="$here/Tests/MacMoshKitTests/Fixtures/status/linux.txt"
COMMANDS="$here/Tests/MacMoshKitTests/Fixtures/host-install/commands.txt"

if ! WORK=$(mktemp -d "${RUNNER_TEMP:-/tmp}/host-linux.XXXXXX"); then
    echo "linux-host-check: could not make a work folder" >&2
    exit 1
fi
RESULTS="$WORK/results.tsv"
: > "$RESULTS"
failures=0

# The script's own world: nothing it writes reaches the runner's home or another tmux server.
HOME="$WORK/home"
MACMOSH_HOME="$HOME/.macmosh"
MACMOSH_SOCKET="macmosh-test-linux-$$"
export HOME MACMOSH_HOME MACMOSH_SOCKET
mkdir -p "$HOME"
HOST="$MACMOSH_HOME/macmosh-host"
trap 'tmux -L "$MACMOSH_SOCKET" kill-server > /dev/null 2>&1' EXIT

# One row: PASS, FAIL or NOTE, the check, and what was found, on one line.
row() {
    local detail
    detail=$(printf '%s' "$3" | tr '\t\n\r' '   ')
    printf '%s\t%s\t%s\n' "$1" "$2" "$detail" >> "$RESULTS"
    printf '%s  %s: %s\n' "$1" "$2" "$detail"
    if [ "$1" = FAIL ]; then failures=$((failures + 1)); fi
}

# Runs a command with no input and a time limit of 60 seconds, so a command that hangs is a FAIL and not a job that
# runs into its own limit. Sets STATUS, OUT (the whole stdout) and ERR1 (the first line of stderr).
run() {
    STATUS=0
    timeout 60 "$@" < /dev/null > "$WORK/out" 2> "$WORK/err" || STATUS=$?
    OUT=$(cat "$WORK/out")
    ERR1=$(head -n 1 "$WORK/err")
}

said() { printf 'exit %s; stderr: %s' "$STATUS" "${ERR1:-none}"; }

# A check that passes when the command exits 0.
expect_ok() {
    local name=$1
    shift
    run "$@"
    if [ "$STATUS" = 0 ]; then row PASS "$name" "$(said)"; else row FAIL "$name" "$(said)"; fi
}

# The record types of a report, each once, in the order each first appears (R22 of the plan).
types() { awk -F '\t' '!seen[$1]++ { printf "%s ", $1 }' "$1"; }

# A value of /etc/os-release, its outer double quotes taken off. Read, never run.
os_release() { sed -n "s/^$1=//p" /etc/os-release | head -n 1 | tr -d '"'; }

# The last result the host log gives for one subcommand.
last_log() { awk -F '\t' -v sub_="$1" '$2 == sub_ { last = $3 } END { print last }' "$MACMOSH_HOME/host.log" 2> /dev/null; }

linger_now() { loginctl show-user "$(id -un)" --property=Linger --value 2> /dev/null; }

############################################################ 1. facts

system=$(uname -s 2>&1)
if [ "$system" = Linux ]; then row PASS "uname -s" "$system"; else row FAIL "uname -s" "$system"; fi
row NOTE "uname -m" "$(uname -m 2>&1)"

me=$(id -un 2>&1)
if [ "$me" = "${USER:-}" ]; then
    row PASS "id -un equals USER" "$me"
else
    row FAIL "id -un equals USER" "id -un: $me; USER: ${USER:-not set}"
fi

# mm_ps_tty reads procps's "?" for a process with no terminal as "??". setsid gives the sleep a session with no
# terminal; it is not a process group leader here, so setsid runs it in its own process (setsid(1): it forks only for
# a group leader; unverified here, the command column below shows which process was read).
setsid sleep 20 < /dev/null > /dev/null 2>&1 &
sleeper=$!
sleep 1
run ps -o tty= -p "$sleeper"
tty=$(printf '%s' "$OUT" | tr -d ' ')
command_name=$(ps -o comm= -p "$sleeper" 2> /dev/null)
row NOTE "ps -o tty= of a process with no terminal" "[$OUT] for ${command_name:-no process}; $(said)"
case "$tty" in
    '?' | '??') row PASS "ps -o tty= is ? or ?? with no terminal" "[$tty]" ;;
    *) row FAIL "ps -o tty= is ? or ?? with no terminal" "[$tty] for ${command_name:-no process}; $(said)" ;;
esac

# mm_server_children splits ps -A's lines into pid and ppid.
if ps -A -o pid=,ppid= | awk -v me="$$" -v parent="$PPID" '$1 == me && $2 == parent { found = 1 } END { exit !found }'; then
    row PASS "ps -A -o pid=,ppid= has this script's pid and ppid" "$$ $PPID"
else
    row FAIL "ps -A -o pid=,ppid= has this script's pid and ppid" "no line [$$ $PPID]"
fi

run loginctl show-user "$me" --property=Linger --value
linger_before=$OUT
case "$OUT" in
    yes | no) row PASS "loginctl show-user --property=Linger --value" "$OUT" ;;
    *) row FAIL "loginctl show-user --property=Linger --value" "[$OUT]; $(said)" ;;
esac

run locale -a
row NOTE "locale -a" "$(printf '%s\n' "$OUT" | head -n 20 | tr '\n' ' ')($(printf '%s\n' "$OUT" | grep -c .) names); $(said)"
if grep -qx 'en_US.utf8' <<< "$OUT"; then
    row NOTE "en_US.utf8 is in locale -a" yes
else
    row NOTE "en_US.utf8 is in locale -a" no
fi

os_id=$(os_release ID)
os_version=$(os_release VERSION_ID)
if [ "$os_id" = ubuntu ]; then row PASS "ID of /etc/os-release" "$os_id"; else row FAIL "ID of /etc/os-release" "[$os_id]"; fi
if [ "$os_version" = 24.04 ]; then
    row PASS "VERSION_ID of /etc/os-release" "$os_version"
else
    row FAIL "VERSION_ID of /etc/os-release" "[$os_version]"
fi

mac_tools=$(command -v scutil pmset)
if [ -z "$mac_tools" ]; then row PASS "command -v scutil pmset finds nothing" none; else row FAIL "command -v scutil pmset finds nothing" "$mac_tools"; fi

systemd_run=$(command -v systemd-run)
if [ -n "$systemd_run" ]; then row PASS "command -v systemd-run" "$systemd_run"; else row FAIL "command -v systemd-run" "not found"; fi

if [ -n "${XDG_RUNTIME_DIR:-}" ]; then row NOTE "XDG_RUNTIME_DIR in the job" set; else row NOTE "XDG_RUNTIME_DIR in the job" "not set"; fi

############################################################ 2. install and update

size=$(wc -c < "$SOURCE" | tr -d ' ')
token=0123456789abcdef
template() { awk -F '\t' -v name="$1" '$1 == name { sub(/^[^\t]*\t/, ""); print; exit }' "$COMMANDS"; }
fill() {
    local text=$1
    text=${text//'{N}'/$2}
    printf '%s' "${text//'{T}'/$token}"
}
leftover() { compgen -G "$MACMOSH_HOME/macmosh-host.new*" > /dev/null; }

for name in install update; do
    if [ -z "$(template "$name")" ]; then row FAIL "the $name line of commands.txt" missing; fi
done
for shell in /bin/sh /bin/bash; do
    for name in install update; do
        line=$(template "$name")
        STATUS=0
        timeout 60 "$shell" -c "$(fill "$line" "$size")" < "$SOURCE" > "$WORK/out" 2> "$WORK/err" || STATUS=$?
        ERR1=$(head -n 1 "$WORK/err")
        if [ "$STATUS" = 0 ] && cmp -s "$SOURCE" "$HOST" && ! leftover; then
            row PASS "$name under $shell" "$(said)"
        else
            row FAIL "$name under $shell" "$(said); same bytes: $(cmp -s "$SOURCE" "$HOST" && echo yes || echo no); a .new file left: $(leftover && echo yes || echo no)"
        fi
        STATUS=0
        timeout 60 "$shell" -c "$(fill "$line" "$((size + 1))")" < "$SOURCE" > "$WORK/out" 2> "$WORK/err" || STATUS=$?
        ERR1=$(head -n 1 "$WORK/err")
        if [ "$STATUS" = 1 ] && ! leftover && cmp -s "$SOURCE" "$HOST"; then
            row PASS "$name under $shell with a wrong byte count" "$(said)"
        else
            row FAIL "$name under $shell with a wrong byte count" "$(said); a .new file left: $(leftover && echo yes || echo no)"
        fi
    done
done
# The later steps need the script in place, so a failed install is followed by a plain copy and they still run.
if [ ! -x "$HOST" ] || ! cmp -s "$SOURCE" "$HOST"; then
    mkdir -p "$MACMOSH_HOME" && cp "$SOURCE" "$HOST" && chmod 755 "$HOST"
    row NOTE "the script was copied by hand" "the install commands did not leave it in place"
fi

############################################################ 3. desk commands

desks="$WORK/desks"
mkdir -p "$desks/den" "$desks/loft" "$desks/shed"
expect_ok "start" "$HOST" start
row NOTE "host log after start" "$(last_log start)"

# mm_lock removes a lock folder older than 30 seconds, through mm_stat_mtime, which is GNU stat -c %Y here. GNU
# touch's -d takes a date such as "10 minutes ago" (unverified here; the NOTE below shows what it set).
lock="$MACMOSH_HOME/lock"
mkdir "$lock" 2> /dev/null
touch -d '10 minutes ago' "$lock"
row NOTE "stat -c %Y of the lock folder" "$(stat -c %Y "$lock" 2>&1); date +%s: $(date +%s)"
run "$HOST" desk-new Den "$desks/den"
if [ "$STATUS" = 0 ] && [ ! -e "$lock" ]; then
    row PASS "desk-new Den past a stale lock" "$(said)"
else
    row FAIL "desk-new Den past a stale lock" "$(said); lock folder still there: $([ -e "$lock" ] && echo yes || echo no)"
fi

expect_ok "desk-new Loft --no-reopen" "$HOST" desk-new Loft "$desks/loft" --no-reopen
expect_ok "desk-new Shed --command" "$HOST" desk-new Shed "$desks/shed" --command 'sleep 600'
expect_ok "desk-rename Den Attic" "$HOST" desk-rename Den Attic
expect_ok "window-new Attic" "$HOST" window-new Attic
window=$(tmux -L "$MACMOSH_SOCKET" list-windows -t '=Attic' -F '#{window_id}' 2> /dev/null | tail -n 1)
row NOTE "the new window of Attic" "${window:-none}"
expect_ok "window-name Attic <window> Spare" "$HOST" window-name Attic "${window:-@0}" Spare
expect_ok "keep Attic" "$HOST" keep Attic

for args in "--dry-run Attic" "--cc --dry-run Loft"; do
    # shellcheck disable=SC2086 # the words of $args are the options and the desk
    run "$HOST" attach $args
    if [ "$STATUS" = 0 ] && [ "$OUT" = ok ]; then
        row PASS "attach $args" "$(said)"
    else
        row FAIL "attach $args" "printed [$OUT]; $(said)"
    fi
done

run "$HOST" status
printf '%s\n' "$OUT" > "$WORK/status.txt"
if [ "$STATUS" = 0 ] && [ "$(tail -n 1 "$WORK/status.txt")" = end ]; then
    row PASS "status" "$(said)"
else
    row FAIL "status" "last line [$(tail -n 1 "$WORK/status.txt")]; $(said)"
fi
# The app's ssh runs status with no LANG or LC_* (issue #243).
run env -u LANG -u LC_ALL -u LC_CTYPE "$HOST" status
printf '%s\n' "$OUT" > "$WORK/status-no-locale.txt"
if [ "$STATUS" = 0 ] && [ "$(tail -n 1 "$WORK/status-no-locale.txt")" = end ] \
    && [ "$(types "$WORK/status-no-locale.txt")" = "$(types "$WORK/status.txt")" ]; then
    row PASS "status with no LANG, LC_ALL or LC_CTYPE" "$(said)"
else
    row FAIL "status with no LANG, LC_ALL or LC_CTYPE" "types [$(types "$WORK/status-no-locale.txt")]; $(said)"
fi

# Review Focus 2 of the plan: on Ubuntu, a window named [tmux] after desk-new --command or attach --cc --dry-run.
sleep 2
names=$(tmux -L "$MACMOSH_SOCKET" list-windows -a -F '#{session_name}:#{window_name}' 2>&1)
row NOTE "window names" "$(printf '%s\n' "$names" | tr '\n' ' ')"
reported=$(awk -F '\t' '$1 == "window" { print $2 ":" $4 }' "$WORK/status.txt" "$WORK/status-no-locale.txt")
windows=$(printf '%s\n%s\n' "$names" "$reported")
if grep -q ':\[tmux\]$' <<< "$windows"; then
    row FAIL "no window named [tmux]" "$(grep ':\[tmux\]$' <<< "$windows" | tr '\n' ' ')"
else
    row PASS "no window named [tmux]" none
fi

expect_ok "desk-remove Shed --kill" "$HOST" desk-remove Shed --kill

############################################################ 4. the contract

run "$HOST" status
printf '%s\n' "$OUT" > "$WORK/status-two-desks.txt"
report="$WORK/status-two-desks.txt"
if [ "$STATUS" != 0 ]; then row FAIL "status with two desks" "$(said)"; fi
want=$(types "$FIXTURE")
got=$(types "$report")
if [ "$got" = "$want" ]; then
    row PASS "record types, first appearances" "$got"
else
    row FAIL "record types, first appearances" "found: $got; fixture: $want"
fi
extra=""
for type in $got; do
    case " $want" in
        *" $type "*) ;;
        *) extra="$extra $type" ;;
    esac
done
if [ -z "$extra" ]; then row PASS "no record type the fixture lacks" none; else row FAIL "no record type the fixture lacks" "$extra"; fi
if awk -F '\t' '$1 == "view" { found = 1 } END { exit !found }' "$report"; then row FAIL "no view record" "a view record"; fi
desks_left=$(awk -F '\t' '$1 == "desk" { printf "%s ", $2 }' "$report")
if [ "$desks_left" = "Attic Loft " ] || [ "$desks_left" = "Loft Attic " ]; then
    row PASS "the desks left" "$desks_left"
else
    row FAIL "the desks left" "[$desks_left]"
fi
console=$(awk -F '\t' '$1 == "console" { print NF " " $NF; exit }' "$report")
if [ "$console" = "3 self" ]; then row PASS "console has three fields ending self" "$console"; else row FAIL "console has three fields ending self" "[$console]"; fi
os_record=$(awk -F '\t' '$1 == "os" { print $2; exit }' "$report")
if [ "$os_record" = "$os_version" ]; then row PASS "os record's version" "$os_record"; else row FAIL "os record's version" "[$os_record], os-release [$os_version]"; fi
system_record=$(awk -F '\t' '$1 == "system" { print $2 " " $3; exit }' "$report")
if [ "$system_record" = "linux $os_id" ]; then row PASS "system record" "$system_record"; else row FAIL "system record" "[$system_record]"; fi
row NOTE "linger record" "$(awk -F '\t' '$1 == "linger" { print $2; exit }' "$report")"

############################################################ 5. lingering

# The server is stopped first, so start really starts one and the host log says how.
tmux -L "$MACMOSH_SOCKET" kill-server > /dev/null 2>&1
# Lingering may be on already (it is for a hosted runner's account), and turning it on without sudo may be refused.
# What the start must do follows from what Linger says after the try, not from whether the try was allowed.
run loginctl enable-linger
enabled=0
if [ "$STATUS" = 0 ]; then
    enabled=1
    row NOTE "loginctl enable-linger without sudo" "$(said); Linger now: $(linger_now)"
else
    row NOTE "loginctl enable-linger without sudo" "not allowed: $(said); Linger now: $(linger_now)"
fi
if [ "$(linger_now)" = yes ]; then
    # systemd-run --user needs the user manager's bus. An ssh login gets XDG_RUNTIME_DIR from pam_systemd; this job
    # is no login, so when the job has none and lingering has made /run/user/<uid>, it is set here as a login would
    # have it (unverified; the NOTE says whether it was set). The wait is for the bus socket in that folder, since the
    # folder appears before the user manager listens.
    if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
        runtime="/run/user/$(id -u)"
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
            [ -S "$runtime/bus" ] && break
            sleep 1
        done
        if [ -d "$runtime" ]; then
            export XDG_RUNTIME_DIR="$runtime"
            row NOTE "XDG_RUNTIME_DIR for the start" "set here to /run/user/<uid>; its bus socket is there: $([ -S "$runtime/bus" ] && echo yes || echo no)"
        else
            row NOTE "XDG_RUNTIME_DIR for the start" "not set: /run/user/<uid> did not appear"
        fi
    fi
    expect_ok "start again, lingering on" "$HOST" start
    started=$(last_log start)
    case "$started" in
        "started through systemd-run") row PASS "host log: started through systemd-run" "$started" ;;
        "started, systemd-run exit "*) row FAIL "host log: started through systemd-run" "systemd-run exit ${started##* }" ;;
        *) row FAIL "host log: started through systemd-run" "[$started]" ;;
    esac
else
    expect_ok "start again, lingering off" "$HOST" start
    started=$(last_log start)
    if [ "$started" = started ]; then
        row PASS "host log: started" "$started"
    else
        row FAIL "host log: started" "[$started]"
    fi
fi
run "$HOST" status
server=$(printf '%s\n' "$OUT" | awk -F '\t' '$1 == "server" { print $2; exit }')
if [ "$server" = up ]; then row PASS "the desk server is up after start" "$(said)"; else row FAIL "the desk server is up after start" "server [$server]; $(said)"; fi

############################################################ 6. uninstall

# A made-up key the script's rule accepts (base64 characters, at least 60), and another line that must stay.
key=$(printf '%080d' 0 | tr 0 A)
other=$(printf '%080d' 0 | tr 0 B)
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
keys="$HOME/.ssh/authorized_keys"
printf 'ssh-ed25519 %s made-up\nssh-ed25519 %s other\n' "$key" "$other" > "$keys"
chmod 640 "$keys"

# Checks one uninstall run: $1 the case, $2 the mode authorized_keys must have after it.
check_uninstall() {
    local first mode
    first=$(head -n 1 "$WORK/out")
    if [ "$STATUS" = 0 ]; then row PASS "uninstall, $1" "$(said)"; else row FAIL "uninstall, $1" "$(said)"; fi
    if [ "$first" = "$(printf 'key-lines-removed\t1')" ]; then
        row PASS "uninstall, $1: key-lines-removed 1" "$first"
    else
        row FAIL "uninstall, $1: key-lines-removed 1" "[$first]"
    fi
    if grep -qF "$other" "$keys" && ! grep -qF "$key" "$keys"; then
        row PASS "uninstall, $1: only the key's line went" "$(grep -c . "$keys") line(s) left"
    else
        row FAIL "uninstall, $1: only the key's line went" "other line kept: $(grep -qF "$other" "$keys" && echo yes || echo no); key line gone: $(grep -qF "$key" "$keys" && echo no || echo yes)"
    fi
    mode=$(stat -L -c %a "$keys" 2>&1)
    case "$mode" in
        '' | *[!0-7]*) row FAIL "uninstall, $1: mode $2" "[$mode]" ;;
        *)
            if [ "$mode" = "$2" ] && [ $((8#$mode & 8#022)) = 0 ]; then
                row PASS "uninstall, $1: mode $2" "$mode"
            else
                row FAIL "uninstall, $1: mode $2" "$mode"
            fi
            ;;
    esac
    row NOTE "uninstall, $1: line after key-lines-removed" "$(sed -n 2p "$WORK/out" | grep . || echo none)"
    row NOTE "uninstall, $1: Linger after" "$(linger_now)"
}

run "$HOST" uninstall --key "$key" --disable-linger
check_uninstall "plain file" 640
if tmux -L "$MACMOSH_SOCKET" list-sessions > /dev/null 2>&1; then server=up; else server=down; fi
row NOTE "the desk server after uninstall --disable-linger" "$server"

# Now authorized_keys is a link to a mode-600 file in another folder. uninstall removed the installed script, so the
# checkout's copy runs, the same bytes. The plain file is moved aside, not deleted.
elsewhere="$WORK/elsewhere"
mkdir -p "$elsewhere"
printf 'ssh-ed25519 %s made-up\nssh-ed25519 %s other\n' "$key" "$other" > "$elsewhere/authorized_keys"
chmod 600 "$elsewhere/authorized_keys"
mv "$keys" "$WORK/authorized_keys.plain"
ln -s "$elsewhere/authorized_keys" "$keys"
run "$SOURCE" uninstall --key "$key" --disable-linger
check_uninstall "linked file" 600
if [ -L "$keys" ]; then row NOTE "uninstall, linked file: authorized_keys after" "still a link"; else row NOTE "uninstall, linked file: authorized_keys after" "a file of its own"; fi
row NOTE "uninstall, linked file: the link's old target" "holds the key's line: $(grep -qF "$key" "$elsewhere/authorized_keys" && echo yes || echo no)"

############################################################ 7. clean-up, and what is left for the sitting

tmux -L "$MACMOSH_SOCKET" kill-server > /dev/null 2>&1
if [ "$enabled" = 1 ] && [ "$(linger_now)" = yes ] && [ "$linger_before" != yes ]; then
    run loginctl disable-linger
    row NOTE "loginctl disable-linger without sudo, at the end" "$(said)"
fi
row NOTE "left for the maintainer's sitting" "a real attach under a pseudo-terminal (mm_open_view, the hang-up of spare shells)"
row NOTE "left for the maintainer's sitting" "a sign-out with desks open (loginctl show-user --property=State then, and whether the definitions stay)"
row NOTE "left for the maintainer's sitting" "a user bus over a plain ssh login"

echo "linux-host-check: $failures failed check(s); rows in $RESULTS"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "### host-linux on $(uname -s) $os_version"
        echo
        echo "| Fact | Found |"
        echo "| --- | --- |"
        awk -F '\t' '{ gsub(/\|/, "\\|", $3); printf "| %s | %s: %s |\n", $2, $1, $3 }' "$RESULTS"
    } >> "$GITHUB_STEP_SUMMARY"
fi
# An exit of its own, so the clean-up trap cannot change the result.
if [ "$failures" -eq 0 ]; then exit 0; fi
exit 1
