#!/bin/bash
# A rehearsal of the release's build and checks on the owner's Mac (issue #36).
#
#   scripts/release.sh --rehearsal <version>
#
# Releases are made on GitHub by two workflows, from a pushed vX.Y.Z tag: .github/workflows/macos-release.yml builds
# the app and .github/workflows/macos-release-protected.yml signs it, has Apple notarize it, checks it and publishes
# it. docs/releasing.md says how. A rehearsal is what is left on the owner's Mac: on any branch, it builds and signs
# the app with the certificate named in MACMOSH_SIGN_IDENTITY (scripts/build-app.sh --into dist/rehearsal/<version>),
# runs the release's own checks on it (scripts/release-checks.sh built, with the SDK version printed and not checked,
# then scripts/release-checks.sh signed), and makes the zip a release would send to Apple. It sends nothing to Apple's
# notary service (signing still asks Apple's timestamp server for the time), and it never tags, pushes or publishes.
#
# It never prints the certificate's name: what names the certificate's owner stays in files under
# dist/rehearsal/<version>, which git ignores. The last rehearsal of a version goes to the Trash, never deleted.
#
# Exit codes: 0 for a finished rehearsal, 1 for a refusal or a failed check, 2 for a usage error.
set -euo pipefail

usage() {
    echo "usage: scripts/release.sh --rehearsal <version>" >&2
    exit 2
}

# Before anything is built.
refuse() {
    echo "release.sh: refused: $1" >&2
    exit 1
}

# After the build has started.
stop() {
    echo "release.sh: stopped: $1" >&2
    exit 1
}

[ "$#" -eq 2 ] && [ "$1" = --rehearsal ] || usage
wanted=$2
case "$wanted" in
    "" | -*) usage ;;
esac

cd "$(dirname "$0")/.."

# The version is read with build-app.sh's own line.
version=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift 2>/dev/null || true)
if [ -z "$version" ]; then
    refuse "could not read the app's version from Sources/MacMoshKit/MacMoshKit.swift."
fi
if [ "$wanted" != "$version" ]; then
    refuse "$wanted is not the app's version; Sources/MacMoshKit/MacMoshKit.swift says $version."
fi

if [ -z "${MACMOSH_SIGN_IDENTITY:-}" ]; then
    refuse "MACMOSH_SIGN_IDENTITY is empty, and a release is never signed ad hoc."
fi

if ! changes=$(git status --porcelain) || [ -n "$changes" ]; then
    refuse "the checkout has changes that are not committed."
fi

out="dist/rehearsal/$version"
app="$out/MacMosh.app"

# The last rehearsal of this version goes to the Trash first, under a name of its own.
if [ -e "$out" ]; then
    mkdir -p "$HOME/.Trash"
    last="$HOME/.Trash/rehearsal-$version-$(date +%Y%m%d-%H%M%S)"
    n=1
    while [ -e "$last" ]; do
        last="$HOME/.Trash/rehearsal-$version-$(date +%Y%m%d-%H%M%S)-$n"
        n=$((n + 1))
    done
    mv "$out" "$last"
    echo "release.sh: the last rehearsal of $version is in the Trash"
fi
echo "release.sh: building MacMosh $version into $out"
if ! scripts/build-app.sh --into "$out"; then
    stop "scripts/build-app.sh failed; its own message is above."
fi

# The release's own checks. The SDK version is printed, not checked: the release's build job checks it on its runner
# (issue #203), and this Mac's Xcode may record another.
if ! scripts/release-checks.sh built --app "$app" --version "$version" --sdk record; then
    stop "scripts/release-checks.sh built failed; its own message is above."
fi
if ! scripts/release-checks.sh signed --app "$app" --version "$version" --out "$out"; then
    stop "scripts/release-checks.sh signed failed; its own message is above."
fi

# The zip a release sends to Apple: notarytool takes a zip, and ditto keeps the bundle's signature intact in it.
ditto -c -k --keepParent "$app" "$out/for-notary.zip"

finished="release.sh: rehearsal finished. Nothing was sent to Apple's notary service, and nothing in $out is a release."
echo "$finished" > "$out/REHEARSAL.txt"
echo "$finished"
