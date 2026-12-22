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
# MACMOSH_QUIET_SECONDS (8), every process of the run is sampled once (`man sample`), at most three times a run, and
# the samples are printed after the run. A quiet run prints nothing more.
#
# The three rounds start again once the log has "Test run started" (issue #441): the build before it could use all three,
# and no sample then covered the 29-second stalls in the test phase of check (macos-26). The rounds are numbered
# across both phases (`taken`), so the test phase's files do not overwrite the build's.
quiet_after=${MACMOSH_QUIET_SECONDS:-8}
samples=$(mktemp -d "${TMPDIR:-/tmp}/test-target-quiet.XXXXXX")

descendants() {
    local child
    for child in $(pgrep -P "$1" || true); do
        echo "$child"
        descendants "$child"
    done
}

watch_quiet() {
    local run=$1 last=-1 quiet=0 sampled=0 rounds=0 taken=0 started=0 size pid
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
        # Diagnostic for pull request #448 (to be taken out before it merges): a second round at 180 quiet seconds of
        # the test phase, every round printed as soon as it is taken with each process's thread count, and the run
        # stopped after that second round, so a run that never ends shows where it stands in minutes.
        if [ "$started" -eq 1 ] && [ "$quiet" -eq 180 ]; then sampled=0; fi
        if [ "$quiet" -ge "$quiet_after" ] && [ "$sampled" -eq 0 ] && [ "$rounds" -lt 3 ]; then
            sampled=1
            rounds=$((rounds + 1))
            taken=$((taken + 1))
            echo "the log of $target did not grow for $quiet seconds (round $taken, $(date -u +%H:%M:%S) UTC)" \
                > "$samples/round-$taken.txt"
            for pid in $(descendants "$run"); do
                ps -o pid=,ppid=,pgid=,stat=,command= -p "$pid" >> "$samples/round-$taken.txt" 2> /dev/null || true
                echo "threads of $pid: $(ps -M -p "$pid" 2> /dev/null | wc -l)" >> "$samples/round-$taken.txt"
                sample "$pid" 2 -file "$samples/round-$taken-$pid.sample.txt" > /dev/null 2>&1 &
            done
            wait
            if [ "$started" -eq 1 ]; then
                echo "test-target.sh: diagnostic: $(head -n 1 "$samples/round-$taken.txt")"
                tail -n +2 "$samples/round-$taken.txt"
                for report in "$samples/round-$taken"-*.sample.txt; do
                    [ -f "$report" ] || continue
                    echo "----- $(basename "$report")"
                    cat "$report"
                done
                if [ "$quiet" -ge 180 ]; then
                    echo "test-target.sh: diagnostic: stopping the run after 180 quiet seconds"
                    for pid in $(descendants "$run"); do kill -KILL "$pid" 2> /dev/null || true; done
                fi
            fi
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

for round in "$samples"/round-[0-9].txt; do
    [ -f "$round" ] || continue
    echo "test-target.sh: the output went quiet (issue #426): $(head -n 1 "$round")"
    tail -n +2 "$round"
    for report in "${round%.txt}"-*.sample.txt; do
        [ -f "$report" ] || continue
        echo "----- $(basename "$report")"
        cat "$report"
    done
done
if [ "$status" -ne 0 ]; then
    exit "$status"
fi

# The run's summary line: "Test run with 1765 tests in 104 suites passed after 3.376 seconds." (Swift 6.4.2), and
# "Test run with 2159 tests passed after 2609.160 seconds." (check (macos-15), 7 December 2026).
if ! grep -Eq 'Test run with [1-9][0-9]* tests? ' "$log"; then
    echo "test-target.sh: FAILED: no test of $target ran." >&2
    exit 1
fi
