#!/bin/bash
# Runs the tests of one test target in a process of their own, and fails when none ran (issue #278).
#
# Usage: scripts/test-target.sh <test target>
#
# Why a process for each target: a test of MacMoshHostTests waits for a script, and keeps a thread of Swift's shared
# pool for as long as it waits. A CI runner has three CPUs (GitHub's table of runners), and a sampled test process had
# as many pool threads as its Mac had CPUs (issue #278). In one process with MacMoshKitTests, two held calls of those
# tests and one host test left no thread, and no timed test went on until the host test ended.
#
# Why the count: for a pattern that matches no test, `swift test --filter` printed only "warning: No matching test
# cases were run" after its build lines and exited 0 (Swift 6.4.2, 8 December 2026). A wrong name would pass untested.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ $# -ne 1 ] || ! [[ $1 =~ ^[A-Za-z][A-Za-z0-9_]*$ ]]; then
    echo "test-target.sh: usage: scripts/test-target.sh <test target>" >&2
    exit 64
fi
target=$1

mkdir -p .build
log=".build/test-target-$target.log"

# Why the watch (issue #426): in some runs of check (macos-15) the test output stopped for 28 to 120 seconds while
# tests that had ended after 3 seconds waited to be printed, and the timed tests failed. When the log does not grow for
# MACMOSH_QUIET_SECONDS (8), every process of the run is sampled once (`man sample`), at most three times a phase. A
# quiet run prints nothing more. Each round is printed as soon as it is taken (issue #452): the samples were printed
# after the run, so a run that never ended was cancelled at the job's limit with none shown (pull request #448).
#
# The three rounds start again once the log has "Test run started" (issue #441): the build before it could use all three,
# and no sample then covered the 29-second stalls in the test phase of check (macos-26). The rounds are numbered
# across both phases (`taken`), so the test phase's files do not overwrite the build's.
#
# Why the stop (issue #452): when the log has not grown for MACMOSH_STUCK_SECONDS (1500) after "Test run started", one
# more round is taken and every process of the run is ended, so the job fails before its limit and shows where the run
# stood. Not less: the test output reaches the log in blocks (about 16 KiB on CI), so a healthy run's log stands still
# from one block to the next. In four green runs of check (21 and 22 December 2026) that was up to 35 seconds for
# MacMoshKitTests and up to 675 seconds for MacMoshHostTests. Not more: the host tests start about 15 minutes into the
# 90-minute job and take about 60, and 1500 seconds still stops a run that sticks in their first 45 minutes. The build
# before "Test run started" is never stopped.
quiet_after=${MACMOSH_QUIET_SECONDS:-8}
stuck_after=${MACMOSH_STUCK_SECONDS:-1500}
samples=$(mktemp -d "${TMPDIR:-/tmp}/test-target-quiet.XXXXXX")

descendants() {
    local child
    for child in $(pgrep -P "$1" || true); do
        echo "$child"
        descendants "$child"
    done
}

# Prints a round at once: its heading, a line for each process (a stopped state or thousands of threads answers a
# question at once), then the samples once all of them have ended.
take_round() {
    local run=$1 quiet=$2 taken=$3 pid line threads report
    echo "test-target.sh: the output went quiet (issue #426): the log of $target did not grow for $quiet seconds" \
        "(round $taken, $(date -u +%H:%M:%S) UTC)"
    for pid in $(descendants "$run"); do
        line=$(ps -o pid=,ppid=,pgid=,stat=,command= -p "$pid" 2> /dev/null) || continue
        # `ps -M` prints a heading line, then one line a thread.
        threads=$(ps -M -p "$pid" 2> /dev/null | awk 'NR > 1 { n++ } END { print n + 0 }' || true)
        echo "$line (threads: $threads)"
        sample "$pid" 2 -file "$samples/round-$taken-$pid.sample.txt" > /dev/null 2>&1 &
    done
    # A sample takes 2 seconds and then names what it saw, which is slow for a large process on a busy runner. One still
    # there after 120 seconds is ended, so a sample that hangs cannot hold back the stop.
    # `jobs -pr` lists only samples this shell has not seen end, so no number used again by another process is signalled.
    for _ in $(seq 1200); do [ -n "$(jobs -pr)" ] || break; /bin/sleep 0.1; done
    for pid in $(jobs -pr); do kill -KILL "$pid" 2> /dev/null || true; done
    wait
    for report in "$samples/round-$taken"-*.sample.txt; do
        [ -f "$report" ] || continue
        echo "----- $(basename "$report")"
        cat "$report"
    done
}

# Ends the run's processes by their recorded numbers, never by a pattern: SIGTERM, then SIGKILL two seconds later.
stop_run() {
    local run=$1 quiet=$2 pids pid
    pids="$(descendants "$run") $run"
    echo "test-target.sh: stopping the run of $target: its log did not grow for $quiet seconds after the tests started."
    echo "$quiet" > "$samples/stopped"
    for pid in $pids; do kill -TERM "$pid" 2> /dev/null || true; done
    /bin/sleep 2
    # With any child a process that ignored SIGTERM started in those two seconds.
    for pid in $pids; do pids="$pids $(descendants "$pid")"; done
    for pid in $pids; do kill -KILL "$pid" 2> /dev/null || true; done
}

watch_quiet() {
    local run=$1 last=-1 quiet=0 sampled=0 rounds=0 taken=0 started=0 size
    while kill -0 "$run" 2> /dev/null; do
        # By its path: the scripts' test harness puts a stand-in sleep, which returns at once, first on PATH.
        /bin/sleep 1
        if [ "$started" -eq 0 ] && grep -q "Test run started" "$log" 2> /dev/null; then
            started=1
            rounds=0
        fi
        size=$(stat -f %z "$log" 2> /dev/null || echo 0)
        if [ "$size" != "$last" ]; then
            last=$size
            quiet=0
            sampled=0
            continue
        fi
        quiet=$((quiet + 1))
        if [ "$started" -eq 1 ] && [ "$quiet" -ge "$stuck_after" ]; then
            taken=$((taken + 1))
            take_round "$run" "$quiet" "$taken"
            # A run that ended while it was sampled is not stopped: it has its own exit status.
            if kill -0 "$run" 2> /dev/null; then stop_run "$run" "$quiet"; fi
            return
        fi
        if [ "$quiet" -ge "$quiet_after" ] && [ "$sampled" -eq 0 ] && [ "$rounds" -lt 3 ]; then
            sampled=1
            rounds=$((rounds + 1))
            taken=$((taken + 1))
            take_round "$run" "$quiet" "$taken"
        fi
    done
}

echo "test-target.sh: $target"
# A test's full name starts with its target's name and a dot (`swift test list`, Swift 6.4.2).
: > "$log"
(swift test --filter "^${target}\\." 2>&1 | tee "$log") &
run=$!
watch_quiet "$run" &
watcher=$!
status=0
wait "$run" || status=$?
wait "$watcher" || true

# A run that ended by itself between the check and the stop keeps its own exit status 0; a stopped run has a signal's.
if [ -f "$samples/stopped" ] && [ "$status" -ne 0 ]; then
    echo "test-target.sh: FAILED: the tests of $target were stopped after $(cat "$samples/stopped") quiet seconds." >&2
    exit 1
fi
if [ "$status" -ne 0 ]; then
    exit "$status"
fi

# The run's summary line: "Test run with 1765 tests in 104 suites passed after 3.376 seconds." (Swift 6.4.2), and
# "Test run with 2159 tests passed after 2609.160 seconds." (check (macos-15), 7 December 2026).
if ! grep -Eq 'Test run with [1-9][0-9]* tests? ' "$log"; then
    echo "test-target.sh: FAILED: no test of $target ran." >&2
    exit 1
fi
