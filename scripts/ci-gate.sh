#!/bin/bash
# The required check of one macOS version in CI (issue #274). It passes only when both lanes of that version passed, and
# the name files the lanes uploaded show that each host test was given to exactly one of them.
#
# Usage: scripts/ci-gate.sh <os> <attempt> "tests and app" <result> "release tests" <result> <folder>
#
# <attempt> is the round's attempt number, which every artifact name carries. <result> is the lane's
# needs.<job_id>.result, one of success, failure, cancelled or skipped (GitHub's contexts page,
# https://docs.github.com/en/actions/reference/workflows-and-actions/contexts, read on 14 December 2026). Anything but
# success fails, an empty result too. The results are checked before any file, so a lane that failed is reported as
# that, not as a missing file.
#
# <folder> holds one folder for each lane's artifact, as the gate's download steps lay it out:
#
#   host-tests-other-<os>-<attempt>/host-tests-other.txt and host-tests-all.txt, from "tests and app"
#   host-tests-release-<os>-<attempt>/host-tests-release.txt and host-tests-all.txt, from "release tests"
#
# scripts/test-target.sh writes them, one test name a line. The gate proves that both lanes saw the same list and that
# the two parts split it with nothing left over and nothing given twice. It does not prove that the tests ran: the count
# check of test-target.sh does that inside each lane. It prints counts, never the names, and runs nothing from the files.
#
# Written for /bin/bash 3.2 on macOS, where its tests run, and the bash of ubuntu-latest, where CI runs it: only POSIX
# flags of sort, uniq, comm and wc.
set -euo pipefail

usage() {
    echo 'ci-gate.sh: usage: scripts/ci-gate.sh <os> <attempt> "tests and app" <result> "release tests" <result> <folder>' >&2
    exit 64
}
if [ $# -ne 7 ] || ! [[ $1 =~ ^[a-z][a-z0-9.-]*$ ]] || ! [[ $2 =~ ^[1-9][0-9]*$ ]] || [ -z "$7" ]; then
    usage
fi
os=$1
attempt=$2
folder=$7

# Each lane once: a lane given twice leaves the other without a result.
tests_result=""
tests_given=""
release_result=""
release_given=""
take() {
    case $1 in
        "tests and app")
            [ -z "$tests_given" ] || usage
            tests_given=1
            tests_result=$2
            ;;
        "release tests")
            [ -z "$release_given" ] || usage
            release_given=1
            release_result=$2
            ;;
        *) usage ;;
    esac
}
take "$3" "$4"
take "$5" "$6"

# The files of a part's lane: its own part, and the list of every host test it saw.
part_file() {
    echo "$folder/host-tests-$1-$os-$attempt/host-tests-$1.txt"
}
all_file() {
    echo "$folder/host-tests-$1-$os-$attempt/host-tests-all.txt"
}
# Lines, counting a last line that has no newline after it: sort ends every line with one.
count() {
    LC_ALL=C sort "$@" | wc -l | tr -d ' '
}
# The names, sorted, each once, for comm.
names() {
    LC_ALL=C sort -u "$@"
}

# The results: one line for each lane, then what to do about each that did not pass.
result_line() {
    local file
    file=$(part_file "$2")
    if [ "$3" != success ]; then
        echo "ci-gate.sh: $1 ($os): ${3:-no result}"
    elif [ -f "$file" ] && [ -s "$file" ]; then
        echo "ci-gate.sh: $1 ($os): success, $(count "$file") host tests"
    else
        echo "ci-gate.sh: $1 ($os): success"
    fi
}
lane_failed() {
    if [ "$3" = success ]; then
        return 1
    fi
    if [ "$3" = failure ]; then
        echo "ci-gate.sh: FAILED. The failing tests are at the end of the log of \"$1 ($os)\"." >&2
    elif [ -z "$3" ]; then
        echo "ci-gate.sh: FAILED. \"$1 ($os)\" gave no result." >&2
    else
        echo "ci-gate.sh: FAILED. The result of \"$1 ($os)\" is $3, not success." >&2
    fi
    echo "ci-gate.sh: to run that part on a Mac: scripts/check.sh host-$2" >&2
}
result_line "tests and app" other "$tests_result"
result_line "release tests" release "$release_result"
failed=""
if lane_failed "tests and app" other "$tests_result"; then
    failed=1
fi
if lane_failed "release tests" release "$release_result"; then
    failed=1
fi
if [ -n "$failed" ]; then
    exit 1
fi

# Both lanes passed, so each uploaded its files. One that is missing was not uploaded under this attempt's name, as when
# "Re-run failed jobs" runs one lane again and the other's artifact keeps the earlier attempt's number.
missing=""
for part in other release; do
    if [ "$part" = other ]; then
        lane="tests and app"
    else
        lane="release tests"
    fi
    for file in "$(part_file "$part")" "$(all_file "$part")"; do
        if ! [ -f "$file" ]; then
            echo "ci-gate.sh: FAILED. \"$lane ($os)\" passed, but $file is missing." >&2
            missing=1
        elif ! [ -s "$file" ]; then
            echo "ci-gate.sh: FAILED. $file is empty." >&2
            failed=1
        fi
    done
done
if [ -n "$missing" ]; then
    echo "ci-gate.sh: re-run all jobs of this round." >&2
fi
if [ -n "$missing" ] || [ -n "$failed" ]; then
    exit 1
fi

# The split, compared after sorting: no name twice in a file, the same list in both lanes, and the two parts together
# that list, each name in one part only.
other=$(part_file other)
release=$(part_file release)
all=$(all_file other)
all_release=$(all_file release)
for file in "$other" "$all" "$release" "$all_release"; do
    twice=$(LC_ALL=C sort "$file" | uniq -d | wc -l | tr -d ' ')
    if [ "$twice" -ne 0 ]; then
        echo "ci-gate.sh: FAILED. $file: names held more than once: $twice" >&2
        failed=1
    fi
done
differ=$(LC_ALL=C comm -3 <(names "$all") <(names "$all_release") | wc -l | tr -d ' ')
if [ "$differ" -ne 0 ]; then
    echo "ci-gate.sh: FAILED. The two lanes listed different host tests; names in one list only: $differ" >&2
    failed=1
fi
both=$(LC_ALL=C comm -12 <(names "$other") <(names "$release") | wc -l | tr -d ' ')
if [ "$both" -ne 0 ]; then
    echo "ci-gate.sh: FAILED. Host tests in both parts: $both" >&2
    failed=1
fi
neither=$(LC_ALL=C comm -23 <(names "$all") <(names "$other" "$release") | wc -l | tr -d ' ')
if [ "$neither" -ne 0 ]; then
    echo "ci-gate.sh: FAILED. Host tests in neither part: $neither" >&2
    failed=1
fi
unknown=$(LC_ALL=C comm -13 <(names "$all") <(names "$other" "$release") | wc -l | tr -d ' ')
if [ "$unknown" -ne 0 ]; then
    echo "ci-gate.sh: FAILED. Names in a part but not in the list of every host test: $unknown" >&2
    failed=1
fi
if [ -n "$failed" ]; then
    exit 1
fi

echo "ci-gate.sh: every host test was given to one lane: $(($(count "$other") + $(count "$release"))) of $(count "$all")"
