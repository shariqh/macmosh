#!/bin/bash
# Runs the tests of one test target in a process of their own, and fails when none ran (issue #278). Given a part, it
# runs one of the two parts of the host tests: the release suites, or every other suite (issue #274).
#
# Usage: scripts/test-target.sh <test target> [release | other]
#
# Why a process for each target: a test of MacMoshHostTests waits for a script, and keeps a thread of Swift's shared
# pool for as long as it waits. A CI runner has three CPUs (GitHub's table of runners), and a sampled test process had
# as many pool threads as its Mac had CPUs (issue #278). In one process with MacMoshKitTests, two held calls of those
# tests and one host test left no thread, and no timed test went on until the host test ended.
#
# Why the count: for a pattern that matches no test, `swift test --filter` printed only "warning: No matching test
# cases were run" after its build lines and exited 0 (Swift 6.4.2, 8 December 2026). A wrong name would pass untested.
#
# Why the name files: a part first writes the name of every host test (`swift test list`) to .build/host-tests-all.txt,
# and splits it into .build/host-tests-release.txt and .build/host-tests-other.txt. Its run must count as many tests as
# its own file lists, so a filter that leaves tests out fails. On 14 December 2026 (Swift 6.4.2) `swift test list` named
# a test with arguments once, and a run of MacMoshKitTests counted 1766 tests, as many as the list named.
set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
    echo "test-target.sh: usage: scripts/test-target.sh <test target> [release | other]" >&2
    exit 64
}
if [ $# -lt 1 ] || [ $# -gt 2 ] || ! [[ $1 =~ ^[A-Za-z][A-Za-z0-9_]*$ ]]; then
    usage
fi
target=$1
part=${2-}
if [ $# -eq 2 ] && { [ "$target" != MacMoshHostTests ] || { [ "$part" != release ] && [ "$part" != other ]; }; }; then
    usage
fi

mkdir -p .build

if [ -n "$part" ]; then
    # The release suites: a whole suite segment named Release…Tests, the filter of the release Build job
    # (ReleaseWorkflows.testFilter). That `grep -E` and `swift test --filter` read it the same is unverified; the count
    # check below catches it if they do not.
    release_suites='[./]Release[A-Za-z]*Tests/'
    names=".build/host-tests-$part.txt"
    log=".build/test-target-$target-$part.log"
    title="$part suites"
    : > "$log"
    failed() {
        echo "test-target.sh: $target, $title: FAILED" >&2
        if [ -n "$1" ]; then
            echo "test-target.sh: $1" >&2
        fi
        # The run's own lines for a failed test or suite, as it printed them, but not its summary. A skipped test's
        # line has no "failed after", whatever its mark. Swift 6.4.2 wrote "Test eachPartRunsItsOwnSuites() failed after
        # 2.872 seconds with 15 issues." and "Suite TestTargetScriptTests failed after 34.624 seconds with 44 issues."
        # (14 December 2026).
        sed -nE '/Test run with /d; /(^|[[:space:]])(Test|Suite) .+ failed after /s/^/  /p' "$log" >&2
        echo "test-target.sh: to run this part on a Mac: scripts/check.sh host-$part" >&2
    }

    echo "test-target.sh: $target, $title"
    # Its errors go to a file of their own, so that none can land inside a name.
    if ! list=$(swift test list 2> .build/host-tests-list.err); then
        printf '%s\n' "$list" >&2
        cat .build/host-tests-list.err >&2
        failed "swift test list failed."
        exit 1
    fi
    # Only the target's tests: a test's full name starts with its target's name and a dot. Both parts write all three
    # files, so CI can check that the two parts split the list.
    grep -E "^${target}\\." <<< "$list" > .build/host-tests-all.txt || [ $? -eq 1 ]
    grep -E "$release_suites" .build/host-tests-all.txt > .build/host-tests-release.txt || [ $? -eq 1 ]
    grep -vE "$release_suites" .build/host-tests-all.txt > .build/host-tests-other.txt || [ $? -eq 1 ]
    if ! [ -s "$names" ]; then
        failed "$names lists no test."
        exit 1
    fi

    # Two name shapes: MacMoshHostTests.HostScriptTests/<suite>/… and the top-level MacMoshHostTests.<suite>/…, so the
    # release filter takes the target's name with or without more segments after it. The other part skips what the
    # release part runs: `swift test --filter ReleaseRunbookTests` ran 4 tests, and the same with
    # `--skip '[./]Release[A-Za-z]*Tests/'` ran 0 (Swift 6.4.2, 14 December 2026).
    if [ "$part" = release ]; then
        run=(--filter "^${target}(\\..*)?${release_suites}")
    else
        run=(--filter "^${target}\\." --skip "$release_suites")
    fi
    status=0
    swift test "${run[@]}" 2>&1 | tee "$log" || status=$?

    ran=$(sed -nE 's/.*Test run with ([0-9]+) tests? .*/\1/p' "$log" | tail -n 1)
    expected=$(wc -l < "$names" | tr -d " ")
    problem=""
    if [ -z "$ran" ] && [ "$status" -ne 0 ]; then
        # Its tests may have run, as when a test crashes the run.
        problem="the run ended with exit code $status before its summary."
    elif [ -z "$ran" ] || [ "$ran" -eq 0 ]; then
        problem="no test of $target ran."
    elif [ "$ran" -ne "$expected" ]; then
        problem="the run counted $ran, and $names lists $expected."
    fi
    if [ "$status" -ne 0 ] || [ -n "$problem" ]; then
        failed "$problem"
        if [ "$status" -eq 0 ]; then
            status=1
        fi
        exit "$status"
    fi
    exit 0
fi

log=".build/test-target-$target.log"

echo "test-target.sh: $target"
# A test's full name starts with its target's name and a dot (`swift test list`, Swift 6.4.2).
swift test --filter "^${target}\\." 2>&1 | tee "$log"

# The run's summary line: "Test run with 1765 tests in 104 suites passed after 3.376 seconds." (Swift 6.4.2), and
# "Test run with 2159 tests passed after 2609.160 seconds." (check (macos-15), 7 December 2026).
if ! grep -Eq 'Test run with [1-9][0-9]* tests? ' "$log"; then
    echo "test-target.sh: FAILED: no test of $target ran." >&2
    exit 1
fi
