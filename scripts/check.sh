#!/bin/bash
# Builds, tests and lints MacMosh. Stops at the first failure.
set -euo pipefail

cd "$(dirname "$0")/.."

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

echo "check.sh: swift build"
swift build

# The limits the timed tests run under, for reading a stall in the log (issue #441). A key this macOS lacks prints
# nothing and fails nothing.
echo "check.sh: $(sysctl -n hw.ncpu 2> /dev/null || true) CPUs, $(sysctl -n hw.activecpu 2> /dev/null || true) active," \
    "kern.wq_max_constrained_threads $(sysctl -n kern.wq_max_constrained_threads 2> /dev/null || true)"

echo "check.sh: swift test, a process for each test target"
# The host tests keep threads of Swift's shared pool that the timed tests of MacMoshKitTests need (issue #278).
scripts/test-target.sh MacMoshKitTests
scripts/test-target.sh MacMoshHostTests

if [ -f host/macmosh-host ]; then
    echo "check.sh: shellcheck host/macmosh-host"
    shellcheck host/macmosh-host
fi
echo "check.sh: shellcheck scripts/embed-host-script.sh scripts/embed-dot-art.sh"
shellcheck scripts/embed-host-script.sh scripts/embed-dot-art.sh

echo "check.sh: shellcheck scripts/test-target.sh"
shellcheck scripts/test-target.sh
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
shellcheck scripts/ci/linux-host-check.sh

echo "check.sh: shellcheck scripts/sitting-2"
shellcheck scripts/sitting-2/record.sh scripts/sitting-2/start.sh scripts/sitting-2/restart.sh

echo "check.sh: all checks passed"
