#!/bin/bash
# Builds, tests and lints MacMosh. Stops at the first failure.
#
# Usage: scripts/check.sh [stage ...]
#
# The stages are rules, lint, build, kit, host, host-release and host-other. Those given run in that order, whatever
# order they are given in, and each runs once. With none given it runs rules, lint, build, kit and host: everything.
# host runs every host test in one process; host-release and host-other run its two parts, the release suites and the
# rest, so host is never given with either. Lint comes before the build, so a lint error shows in seconds (issue #274).
set -euo pipefail

cd "$(dirname "$0")/.."

# The stages to run, each with a space on both sides, so `want` matches a whole name only.
stages=" "
for stage in "$@"; do
    case $stage in
        rules | lint | build | kit | host | host-release | host-other) stages="$stages$stage " ;;
        *)
            echo "check.sh: usage: scripts/check.sh [stage ...]" >&2
            echo "check.sh: the stages are rules, lint, build, kit, host, host-release and host-other." >&2
            exit 64
            ;;
    esac
done
if [ $# -eq 0 ]; then
    stages=" rules lint build kit host "
fi
want() {
    [[ $stages == *" $1 "* ]]
}
if want host && { want host-release || want host-other; }; then
    echo "check.sh: host runs every host test, the two parts included; give it alone, or give host-release and host-other." >&2
    exit 64
fi

# The body of each stage is not indented: tests read the lines below as text, each from the start of a line.

if want rules; then
echo "check.sh: tests must not use the real folders"
# Tests use temporary folders (Paths.test, temporaryPaths()). Paths.standard() points at the
# real ~/Library/Application Support/MacMosh and ~/.ssh, which no test may read or write.
if matches=$(grep -rnF --include='*.swift' 'Paths.standard(' Tests); then
    echo "check.sh: FAILED: a test uses Paths.standard(), the real ~/.ssh and Application Support folders." >&2
    echo "check.sh: use Paths.test or temporaryPaths() instead. Found:" >&2
    echo "$matches" >&2
    exit 1
fi

echo "check.sh: the built-in copies of the host script and the dotted mountain are up to date"
# The macmosh binary carries its own copy of host/macmosh-host (Sources/MacMoshKit/Host/HostScriptSource.swift).
# This fails, naming scripts/embed-host-script.sh, when the script changed and the copy was not regenerated.
scripts/embed-host-script.sh --check
scripts/embed-dot-art.sh --check

echo "check.sh: the icon's drawing script compiles with IconArt alone"
swiftc -typecheck scripts/draw-icon/main.swift Sources/MacMoshKit/Look/IconArt.swift

echo "check.sh: the disk image picture's drawing script compiles"
swiftc -typecheck scripts/disk-image/draw-background.swift
fi

if want lint; then
if [ -f host/macmosh-host ]; then
    echo "check.sh: shellcheck host/macmosh-host"
    shellcheck host/macmosh-host
fi
echo "check.sh: shellcheck scripts/embed-host-script.sh scripts/embed-dot-art.sh"
shellcheck scripts/embed-host-script.sh scripts/embed-dot-art.sh

echo "check.sh: shellcheck scripts/test-target.sh"
shellcheck scripts/test-target.sh
echo "check.sh: shellcheck scripts/ci-gate.sh"
shellcheck scripts/ci-gate.sh
echo "check.sh: shellcheck scripts/build-app.sh"
shellcheck scripts/build-app.sh
echo "check.sh: shellcheck scripts/sign-app.sh"
shellcheck scripts/sign-app.sh
echo "check.sh: shellcheck scripts/release.sh"
shellcheck scripts/release.sh
echo "check.sh: shellcheck scripts/release-tag-gate.sh"
shellcheck scripts/release-tag-gate.sh
echo "check.sh: shellcheck scripts/release-checks.sh"
shellcheck scripts/release-checks.sh
echo "check.sh: shellcheck scripts/import-signing.sh"
shellcheck scripts/import-signing.sh
echo "check.sh: shellcheck scripts/notarize.sh"
shellcheck scripts/notarize.sh
echo "check.sh: shellcheck scripts/release-approve.sh"
shellcheck scripts/release-approve.sh
echo "check.sh: shellcheck scripts/make-disk-image.sh"
shellcheck scripts/make-disk-image.sh
echo "check.sh: shellcheck scripts/sign-disk-image.sh"
shellcheck scripts/sign-disk-image.sh

echo "check.sh: shellcheck scripts/make-icon.sh"
shellcheck scripts/make-icon.sh

echo "check.sh: shellcheck scripts/ci"
shellcheck scripts/ci/drive-menu.sh scripts/ci/drive-window.sh scripts/ci/try-select.sh scripts/ci/try-title.sh
shellcheck scripts/ci/icon-pictures.sh
shellcheck scripts/ci/drive-menu-bar.sh
shellcheck scripts/ci/disk-image-layout.sh
shellcheck scripts/ci/disk-image-pictures.sh
shellcheck scripts/ci/app-starts.sh

echo "check.sh: shellcheck scripts/sitting-2"
shellcheck scripts/sitting-2/record.sh scripts/sitting-2/start.sh scripts/sitting-2/restart.sh
fi

if want build; then
echo "check.sh: swift build"
swift build
fi

# The host tests keep threads of Swift's shared pool that the timed tests of MacMoshKitTests need (issue #278), so each
# test target runs in a process of its own.
if want kit; then
echo "check.sh: swift test of MacMoshKitTests, in a process of its own"
scripts/test-target.sh MacMoshKitTests
fi

if want host; then
echo "check.sh: swift test of MacMoshHostTests, in a process of its own"
scripts/test-target.sh MacMoshHostTests
fi

if want host-release; then
echo "check.sh: swift test of MacMoshHostTests, the release suites"
scripts/test-target.sh MacMoshHostTests release
fi

if want host-other; then
echo "check.sh: swift test of MacMoshHostTests, every suite but the release suites"
scripts/test-target.sh MacMoshHostTests other
fi

echo "check.sh: all checks passed"
