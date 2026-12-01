#!/bin/bash
# The checks of each release stage, on MacMosh.app (issue #36; design section 7, the checks of scripts/release.sh).
#
#   scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]
#       the producer's build: arm64 only, no build paths (/Users/), no sample menu, the version, and the SDK version
#       both programs record (issue #203): --sdk 26 accepts any 26.x, so a point update of the runner's Xcode does
#       not stop a release; --sdk 15.5 accepts exactly 15.5; with --sdk record it is printed and not checked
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
        "usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]" \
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
            *) grep -Eq '^[0-9]+(\.[0-9]+)?$' <<< "$sdk" || usage ;;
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
    # Only plutil's exit status tells whether it read a version: on the macos-15 runner it writes its error on stdout.
    found=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist" 2> /dev/null) || found=""
    [ "$found" = "$version" ] || fail "MacMosh.app says version $found, not $version."
}

# The SDK each program records: the second word of the first line whose first word is sdk, after the line naming
# LC_BUILD_VERSION in otool -l. --sdk X.Y must be exactly that; --sdk X (a major version alone, issue #203) any X.y.
check_sdk() {
    local name load found wanted=$sdk
    case "$sdk" in record | *.*) ;; *) wanted="$sdk.x" ;; esac
    for name in $programs; do
        load=$(otool -l "$app/$name" 2> /dev/null || true)
        found=$(awk '/cmd LC_BUILD_VERSION/ { seen = 1; next } seen && $1 == "sdk" { print $2; exit }' <<< "$load")
        [ -n "$found" ] || fail "could not read the SDK version $name records (otool -l, LC_BUILD_VERSION)."
        echo "release-checks.sh: $name records sdk $found"
        case "$sdk" in
            record) ;;
            *.*) [ "$found" = "$sdk" ] || fail "$name records sdk $found, not $wanted; a change of the release's SDK is a decision (issue #203)." ;;
            *) [ "${found%%.*}" = "$sdk" ] || fail "$name records sdk $found, not $wanted; a change of the release's SDK is a decision (issue #203)." ;;
        esac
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
        case "$sdk" in *.*) ;; *) sdk="$sdk.x" ;; esac
        echo "release-checks.sh: built: arm64 only, no build paths, no sample menu, version $version, sdk $sdk"
    fi
}

# The two signed items: the app (the bundle), then the command inside it.
item_path() {
    if [ "$1" = app ]; then
        echo "$app"
    else
        echo "$app/Contents/Helpers/macmosh"
    fi
}

item_name() {
    if [ "$1" = app ]; then
        echo MacMosh.app
    else
        echo Contents/Helpers/macmosh
    fi
}

check_signature() {
    if ! codesign --verify --deep --strict --verbose=2 "$app"; then
        fail "the signature of $app did not verify (codesign --verify --deep --strict)."
    fi
}

check_entitlements() {
    local item path name
    plutil -convert xml1 -o "$out/entitlements-expected.xml" App/MacMosh.entitlements ||
        fail "could not read App/MacMosh.entitlements."
    for item in app command; do
        path=$(item_path "$item")
        name=$(item_name "$item")
        codesign --display --entitlements - --xml "$path" > "$out/entitlements-$item.plist" 2> /dev/null || true
        if ! plutil -convert xml1 -o "$out/entitlements-$item.xml" "$out/entitlements-$item.plist" > /dev/null 2>&1 ||
            ! cmp -s "$out/entitlements-$item.xml" "$out/entitlements-expected.xml"; then
            fail "the entitlements on $name are not exactly those of App/MacMosh.entitlements."
        fi
    done
}

# display <item>: codesign --display --verbose=4 into <out>/signature-<item>.txt, made again by each check that reads
# it, so no check reads another's file or a stale one. It names the certificate's owner and is never printed.
display() {
    codesign --display --verbose=4 "$(item_path "$1")" > "$out/signature-$1.txt" 2>&1 || true
}

check_runtime() {
    local item
    for item in app command; do
        display "$item"
        # A basic regular expression, in which ( is a plain character.
        if ! grep -q '^CodeDirectory .*flags=0x[0-9a-f]*([^)]*runtime' "$out/signature-$item.txt"; then
            fail "$(item_name "$item") does not have the hardened runtime switched on."
        fi
    done
}

check_timestamp() {
    local item
    for item in app command; do
        display "$item"
        if ! grep -q '^Timestamp=' "$out/signature-$item.txt"; then
            fail "$(item_name "$item") has no secure timestamp."
        fi
    done
}

check_team() {
    local item line
    [ -n "${APPLE_TEAM_ID:-}" ] || fail "APPLE_TEAM_ID is empty, so the team cannot be checked."
    for item in app command; do
        display "$item"
        line=$(grep -m 1 '^TeamIdentifier=' "$out/signature-$item.txt" || true)
        if [ "$line" != "TeamIdentifier=$APPLE_TEAM_ID" ]; then
            fail "the signature on $(item_name "$item") is not from the team in APPLE_TEAM_ID."
        fi
    done
}

# fingerprint <openssl's line>: the text after the first =, colons removed, upper case. OpenSSL prints
# "sha1 Fingerprint=AB:CD:…" and LibreSSL "SHA1 Fingerprint=AB:CD:…".
fingerprint() {
    local text=${1#*=}
    text=${text//:/}
    text=${text//[[:space:]]/}
    tr 'a-f' 'A-F' <<< "$text"
}

check_identity() {
    local expected item path name found
    if [ "$(grep -c '' "$identity_file" 2> /dev/null || true)" != 1 ] ||
        ! grep -Eqx '[0-9A-Fa-f]{40}' "$identity_file"; then
        fail "$identity_file does not hold a certificate's SHA-1 (40 hexadecimal digits)."
    fi
    expected=$(tr 'a-f' 'A-F' < "$identity_file")
    for item in app command; do
        path=$(item_path "$item")
        name=$(item_name "$item")
        found=""
        # The prefix only after "=": the real codesign takes a prefix after a space for a second path (trial 2).
        if codesign --display --extract-certificates="$out/certificate-$item-" "$path" > "$out/certificates-$item.txt" 2>&1; then
            found=$(openssl x509 -inform DER -in "$out/certificate-$item-0" -noout -fingerprint -sha1 2> /dev/null || true)
            found=$(fingerprint "$found")
        fi
        grep -Eqx '[0-9A-F]{40}' <<< "$found" || fail "could not read the certificate that signed $name."
        [ "$found" = "$expected" ] || fail "the certificate that signed $name is not the one import-signing.sh imported."
    done
}

run_signed() {
    local name passed
    mkdir -p "$out"
    for name in $names; do
        case "$name" in
            signature) check_signature ;;
            entitlements) check_entitlements ;;
            runtime) check_runtime ;;
            timestamp) check_timestamp ;;
            arm64) check_arm64 ;;
            build-paths) check_build_paths ;;
            sample-menu) check_sample_menu ;;
            version) check_version ;;
            identity) check_identity ;;
            team) check_team ;;
        esac
    done
    if [ -n "$only" ]; then
        echo "release-checks.sh: signed: $only passed"
        return 0
    fi
    passed="signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version $version"
    [ -n "$identity_file" ] && passed="$passed, identity"
    [ "$team" -eq 1 ] && passed="$passed, team"
    echo "release-checks.sh: signed: $passed"
}

# Gatekeeper, the check a Mac makes when a downloaded app first opens. Its answer names the certificate's owner, so
# it goes to a file; only its source= line is printed. On a Mac where assessments are off its answer proves nothing.
run_notarized() {
    local status source
    mkdir -p "$out"
    status=$(spctl --status 2>&1 || true)
    if ! grep -qx 'assessments enabled' <<< "$status"; then
        fail "Gatekeeper is off on this Mac (spctl --status: $(tr '\n' ' ' <<< "$status" | sed 's/ *$//')), so its answer would prove nothing."
    fi
    if ! spctl --assess --type execute -vv "$app" > "$out/gatekeeper.txt" 2>&1; then
        source=$(grep -m 1 '^source=' "$out/gatekeeper.txt" || true)
        fail "Gatekeeper did not accept $app ($source); its whole answer is in $out/gatekeeper.txt."
    fi
    source=$(grep -m 1 '^source=' "$out/gatekeeper.txt" || true)
    echo "release-checks.sh: notarized: Gatekeeper accepted $app ($source)"
}

# The folder the download is unpacked into goes to the Trash at the end, as scripts/release.sh's does.
check=""
tidy() {
    if [ -n "$check" ] && [ -d "$check" ]; then
        mkdir -p "$HOME/.Trash" || true
        mv "$check" "$HOME/.Trash/" || true
    fi
}

# The zip people download, made from the stapled app, and the same checks on a copy unpacked from it.
run_download() {
    local zip_name="MacMosh-$version.zip" base copy verdict="" sha
    mkdir -p "$out"
    # No AppleDouble (._) entries: ditto writes one for each extended attribute, and a plain unzip would turn each
    # into a file inside the app, which breaks its signature. The stapled ticket is a file in the bundle, so it stays.
    ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$out/$zip_name" || fail "could not make $zip_name from $app."
    # The template is given in full: mktemp -t would use the per-user temporary folder before TMPDIR.
    base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
    check=$(mktemp -d "${base%/}/macmosh-download.XXXXXXXX")
    trap tidy EXIT
    copy="$check/MacMosh.app"
    if ! ditto -x -k "$out/$zip_name" "$check" || ! codesign --verify --deep --strict --verbose=2 "$copy"; then
        verdict="did not verify"
    elif ! xcrun stapler validate "$copy"; then
        verdict="has no valid ticket"
    elif ! spctl --assess --type execute -vv "$copy" > "$out/gatekeeper-download.txt" 2>&1; then
        verdict="was not accepted by Gatekeeper ($(grep -m 1 '^source=' "$out/gatekeeper-download.txt" || true))"
    fi
    if [ -n "$verdict" ]; then
        mv "$out/$zip_name" "$out/NOT-FOR-RELEASE-$zip_name"
        fail "the copy unpacked from $zip_name $verdict, so the zip is renamed NOT-FOR-RELEASE-$zip_name and has no checksum."
    fi
    # The checksum, in shasum's own format, as the cask's sha256 wants it.
    (cd "$out" && shasum -a 256 "$zip_name") > "$out/$zip_name.sha256"
    sha=$(sed 's/ .*//' "$out/$zip_name.sha256")
    echo "release-checks.sh: download: the unpacked copy passed; $zip_name SHA-256 $sha"
}

case "$stage" in
    built) run_built ;;
    signed) run_signed ;;
    notarized) run_notarized ;;
    download) run_download ;;
esac
