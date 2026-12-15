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

echo "check.sh: macmosh mcp and desk --json on the built binary"
# Issue #99: the built command, not only the library, speaks the protocol. No remote Mac is saved in the support
# folder used here, so neither command reaches ssh or a key. The answers on standard output must match the expected
# file byte for byte, which shows that standard output carries only protocol lines and that the server exits at the
# end of its input.
smoke=$(mktemp -d)
version=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift)
[ -n "$version" ] || { echo "check.sh: FAILED: no version in Sources/MacMoshKit/MacMoshKit.swift" >&2; exit 1; }
sed "s/@VERSION@/$version/g" Tests/MacMoshKitTests/Fixtures/mcp/smoke-out.jsonl > "$smoke/expected"

# Runs "$@" with standard input from $1 and a deadline of 30 seconds; its exit status goes in $status, its standard
# output in $smoke/out. Only the recorded process is stopped, as scripts/ci/drive-window.sh does.
run_with_deadline() {
    local input=$1; shift
    MACMOSH_SUPPORT_DIR="$smoke/support" "$@" < "$input" > "$smoke/out" 2> "$smoke/err" &
    local pid=$! deadline=$((SECONDS + 30))
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$SECONDS" -ge "$deadline" ]; then
            kill "$pid" 2>/dev/null || true
            echo "check.sh: FAILED: $* did not finish within 30 seconds" >&2
            exit 1
        fi
        sleep 1
    done
    status=0
    wait "$pid" || status=$?
}

run_with_deadline Tests/MacMoshKitTests/Fixtures/mcp/smoke-in.jsonl .build/debug/macmosh mcp
[ "$status" -eq 0 ] || { echo "check.sh: FAILED: macmosh mcp exited $status" >&2; cat "$smoke/err" >&2; exit 1; }
if ! cmp -s "$smoke/expected" "$smoke/out"; then
    echo "check.sh: FAILED: macmosh mcp's answers differ from smoke-out.jsonl" >&2
    diff "$smoke/expected" "$smoke/out" >&2 || true
    cat "$smoke/err" >&2
    exit 1
fi

# shellcheck disable=SC2088 # a folder on the remote Mac, tilde and all
run_with_deadline /dev/null .build/debug/macmosh desk new Attic Loft --folder '~/x' --json
[ "$status" -eq 12 ] || { echo "check.sh: FAILED: desk new --json exited $status, expected 12" >&2; cat "$smoke/err" >&2; exit 1; }
grep -qx '{"cause":"unknown-mac",.*"ok":false}' "$smoke/out" || {
    echo "check.sh: FAILED: desk new --json gave no unknown-mac line" >&2; cat "$smoke/out" "$smoke/err" >&2; exit 1; }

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

echo "check.sh: shellcheck scripts/sitting-2"
shellcheck scripts/sitting-2/record.sh scripts/sitting-2/start.sh scripts/sitting-2/restart.sh

echo "check.sh: all checks passed"
