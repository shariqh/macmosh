#!/bin/bash
# The checks of each release stage, on MacMosh.app (issue #36; design section 7, the checks of scripts/release.sh).
#
#   scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X.Y|record> [--check <name>]
#       the producer's build: arm64 only, no build paths (/Users/), no sample menu, the version, and the SDK version
#       both programs record (issue #203; with --sdk record it is printed and not checked)
#   scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team]
#                                    [--identity-sha1-file <file>] [--check <name>]
#       after signing: the signature, the entitlements, the hardened runtime, the secure timestamp, the built checks
#       but the SDK, and with --identity-sha1-file the certificate scripts/import-signing.sh imported, with --team the
#       team in APPLE_TEAM_ID
#   scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>
#       Gatekeeper, once spctl --status says it is on
#   scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>
#       makes MacMosh-<version>.zip from the stapled app, checks a copy unpacked from it, and writes its .sha256
#
# Without --check a stage runs every check it has, in the order above, each over Contents/MacOS/MacMosh (or, for the
# signature checks, MacMosh.app) and then Contents/Helpers/macmosh before the next starts. Check names: built has
# arm64, build-paths, sample-menu, version, sdk; signed has signature, entitlements, runtime, timestamp, arm64,
# build-paths, sample-menu, version, identity, team. One check at a time is how the release's Sign stage shows each
# as its own step.
#
# What names the certificate's owner (codesign --display, spctl, the certificates) goes to files in --out, which
# are never printed or uploaded. It never runs the app.
#
# Exit codes: 0 when every check passed, 1 for a failed check, 2 for a usage error.
set -euo pipefail

usage() {
    printf '%s\n' \
        "usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X.Y|record> [--check <name>]" \
        "       scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team] [--identity-sha1-file <file>] [--check <name>]" \
        "       scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>" \
        "       scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>" >&2
    exit 2
}

fail() {
    echo "release-checks.sh: FAILED: $1" >&2
    exit 1
}

[ "$#" -ge 1 ] || usage
stage=$1
shift
case "$stage" in
    built) allowed=" --app --version --sdk --check " ;;
    signed) allowed=" --app --version --out --team --identity-sha1-file --check " ;;
    notarized) allowed=" --app --out " ;;
    download) allowed=" --app --version --out " ;;
    *) usage ;;
esac

app=""
version=""
sdk=""
out=""
team=0
identity_file=""
only=""
while [ "$#" -gt 0 ]; do
    case "$allowed" in *" $1 "*) ;; *) usage ;; esac
    case "$1" in
        --team) team=1 ;;
        *)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --app) app=$2 ;;
                --version) version=$2 ;;
                --sdk) sdk=$2 ;;
                --out) out=$2 ;;
                --identity-sha1-file) identity_file=$2 ;;
                --check) only=$2 ;;
            esac
            shift
            ;;
    esac
    shift
done
[ -n "$app" ] || usage
case "$stage" in
    built)
        [ -n "$version" ] && [ -n "$sdk" ] || usage
        case "$sdk" in
            record) ;;
            *) grep -Eq '^[0-9]+\.[0-9]+$' <<< "$sdk" || usage ;;
        esac
        names="arm64 build-paths sample-menu version sdk"
        ;;
    signed)
        [ -n "$version" ] && [ -n "$out" ] || usage
        names="signature entitlements runtime timestamp arm64 build-paths sample-menu version"
        [ -n "$identity_file" ] && names="$names identity"
        [ "$team" -eq 1 ] && names="$names team"
        ;;
    notarized) [ -n "$out" ] || usage ;;
    download) [ -n "$version" ] && [ -n "$out" ] || usage ;;
esac
if [ -n "$only" ]; then
    case " ${names:-} " in *" $only "*) ;; *) usage ;; esac
    names=$only
fi

[ -d "$app" ] || fail "$app does not exist."

programs="Contents/MacOS/MacMosh Contents/Helpers/macmosh"

check_arm64() {
    local name archs
    for name in $programs; do
        archs=$(lipo -archs "$app/$name" 2> /dev/null || true)
        [ "$archs" = arm64 ] || fail "$name is built for $archs; the first release is for Apple silicon (arm64) only."
    done
}

# The match is never printed: it would show a folder name from the Mac that built it.
check_build_paths() {
    local name
    for name in $programs; do
        if LC_ALL=C grep -qaF /Users/ "$app/$name"; then
            fail "$name contains a folder path from the Mac that built it (the text /Users/)."
        fi
    done
}

check_sample_menu() {
    local name
    for name in $programs; do
        if LC_ALL=C grep -qaF MACMOSH_SAMPLE_MENU "$app/$name"; then
            fail "$name contains MACMOSH_SAMPLE_MENU, so it is not a release build."
        fi
    done
}

check_version() {
    local found
    found=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist" 2> /dev/null || true)
    [ "$found" = "$version" ] || fail "MacMosh.app says version $found, not $version."
}

# The SDK each program records: the second word of the first line whose first word is sdk, after the line naming
# LC_BUILD_VERSION in otool -l.
check_sdk() {
    local name load found
    for name in $programs; do
        load=$(otool -l "$app/$name" 2> /dev/null || true)
        found=$(awk '/cmd LC_BUILD_VERSION/ { seen = 1; next } seen && $1 == "sdk" { print $2; exit }' <<< "$load")
        [ -n "$found" ] || fail "could not read the SDK version $name records (otool -l, LC_BUILD_VERSION)."
        echo "release-checks.sh: $name records sdk $found"
        if [ "$sdk" != record ] && [ "$found" != "$sdk" ]; then
            fail "$name records sdk $found, not $sdk; a change of the release's SDK is a decision (issue #203)."
        fi
    done
}

run_built() {
    local name
    for name in $names; do
        case "$name" in
            arm64) check_arm64 ;;
            build-paths) check_build_paths ;;
            sample-menu) check_sample_menu ;;
            version) check_version ;;
            sdk) check_sdk ;;
        esac
    done
    if [ -n "$only" ]; then
        echo "release-checks.sh: built: $only passed"
    elif [ "$sdk" = record ]; then
        echo "release-checks.sh: built: arm64 only, no build paths, no sample menu, version $version, sdk recorded, not checked"
    else
        echo "release-checks.sh: built: arm64 only, no build paths, no sample menu, version $version, sdk $sdk"
    fi
}

case "$stage" in
    built) run_built ;;
    *) fail "the $stage stage is not written yet." ;;
esac
