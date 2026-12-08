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

echo "test-target.sh: $target"
# A test's full name starts with its target's name and a dot (`swift test list`, Swift 6.4.2).
swift test --filter "^${target}\\." 2>&1 | tee "$log"

# The run's summary line: "Test run with 1765 tests in 104 suites passed after 3.376 seconds." (Swift 6.4.2), and
# "Test run with 2159 tests passed after 2609.160 seconds." (check (macos-15), 7 December 2026).
if ! grep -Eq 'Test run with [1-9][0-9]* tests? ' "$log"; then
    echo "test-target.sh: FAILED: no test of $target ran." >&2
    exit 1
fi
