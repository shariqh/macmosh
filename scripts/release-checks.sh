#!/bin/bash
# The checks of each release stage, on MacMosh.app (issue #36; design section 7, the checks of scripts/release.sh).
#
#   scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]
#       the producer's build: arm64 only, no build paths (/Users/), no sample menu or login trial, the version, and
#       the SDK version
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
#   scripts/release-checks.sh image-built --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>
#       the disk image (issue #246), attached read-only and not opened: it verifies, its top level is MacMosh.app,
#       Applications (a link to /Applications), .background and .DS_Store and only what image_allowed_extras lists,
#       .DS_Store and .background/background.tiff are the committed scripts/disk-image/ files byte for byte, .background
#       holds only background.tiff, none of the three is a link, and the app in it is --app, file for file and link for
#       link, and with the same owner-executable regular files (at least one); run from the checkout's root, it detaches the
#       image again.
#       It calls no codesign and writes only image-listing.txt, image-app-links.txt, app-links.txt,
#       image-app-executables.txt and app-executables.txt to --out
#   scripts/release-checks.sh image-signed --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>
#                                          [--identity-sha1-file <file>] [--team]
#       after scripts/sign-disk-image.sh: everything image-built checks, then the signature (codesign --verify --strict),
#       and from codesign --display --verbose=4, which goes to signature-disk-image.txt in --out and is never printed, the
#       identifier (CFBundleIdentifier of App/Info.plist followed by .dmg), the secure timestamp, with
#       --identity-sha1-file the certificate scripts/import-signing.sh imported and with --team the team in APPLE_TEAM_ID
#   scripts/release-checks.sh image-notarized --image <dmg> --app <the notarized MacMosh.app> --version <X.Y.Z> --out <folder>
#       after Apple notarized the image and it was stapled: Gatekeeper is on, the image has a valid ticket and Gatekeeper
#       accepts it (gatekeeper-disk-image.txt); then, attached read-only and not opened, the app in it verifies, has the
#       CandidateCDHashFull sha256 of --app (cdhash.txt, written only when the two are equal), Gatekeeper accepts it
#       (gatekeeper-disk-image-app.txt) and it says --version; the image is detached again and <image>.sha256 is written.
#       codesign --display -vvv goes to files in a temporary folder and is never printed; only the one hash line is read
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

# Entries the making of an image itself adds at its top level, from the listings of the Disk image pictures workflow on
# macos-15 and macos-26 (design rule 4.1.5); set in #246's stage 3, changed only with new listings (issue #276: the image
# is now made with diskutil image, and the pictures run shows whether that adds any).
image_allowed_extras=""

usage() {
    printf '%s\n' \
        "usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]" \
        "       scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team] [--identity-sha1-file <file>] [--check <name>]" \
        "       scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>" \
        "       scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>" \
        "       scripts/release-checks.sh image-built --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>" \
        "       scripts/release-checks.sh image-signed --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--identity-sha1-file <file>] [--team]" \
        "       scripts/release-checks.sh image-notarized --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>" >&2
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
    image-built) allowed=" --image --app --version --out " ;;
    image-signed) allowed=" --image --app --version --out --team --identity-sha1-file " ;;
    image-notarized) allowed=" --image --app --version --out " ;;
    *) usage ;;
esac

app=""
image=""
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
                --image) image=$2 ;;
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
    image-built | image-signed | image-notarized) [ -n "$image" ] && [ -n "$version" ] && [ -n "$out" ] || usage ;;
esac
if [ -n "$only" ]; then
    case " ${names:-} " in *" $only "*) ;; *) usage ;; esac
    names=$only
fi

[ -d "$app" ] || fail "$app does not exist."
case "$stage" in
    image-built | image-signed | image-notarized)
        [ -e "$image" ] || fail "$image does not exist."
        [ -f "$image" ] || fail "$image is not a file."
        # The passed line is evidence for the version it names.
        [ "${image##*/}" = "MacMosh-$version.dmg" ] || fail "the disk image ${image##*/} is not named MacMosh-$version.dmg."
        ;;
esac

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

# The sample menus and the runner's login trial (issue #325) are debug-only, and so is the variable that starts each.
check_sample_menu() {
    local name variable
    for name in $programs; do
        for variable in MACMOSH_SAMPLE_MENU MACMOSH_LOGIN_TRIAL; do
            if LC_ALL=C grep -qaF "$variable" "$app/$name"; then
                fail "$name contains $variable, so it is not a release build."
            fi
        done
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

# The signed items: the app (the bundle), then the command inside it; the disk image (image-signed) is a third.
item_path() {
    case "$1" in
        app) echo "$app" ;;
        disk-image) echo "$image" ;;
        *) echo "$app/Contents/Helpers/macmosh" ;;
    esac
}

item_name() {
    case "$1" in
        app) echo MacMosh.app ;;
        disk-image) echo "${image##*/}" ;;
        *) echo Contents/Helpers/macmosh ;;
    esac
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

# timestamp_of <item>: reads <out>/signature-<item>.txt, which display made.
timestamp_of() {
    if ! grep -q '^Timestamp=' "$out/signature-$1.txt"; then
        fail "$(item_name "$1") has no secure timestamp."
    fi
}

check_timestamp() {
    local item
    for item in app command; do
        display "$item"
        timestamp_of "$item"
    done
}

# team_of <item>: reads <out>/signature-<item>.txt, which display made.
team_of() {
    local line
    [ -n "${APPLE_TEAM_ID:-}" ] || fail "APPLE_TEAM_ID is empty, so the team cannot be checked."
    line=$(grep -m 1 '^TeamIdentifier=' "$out/signature-$1.txt" || true)
    if [ "$line" != "TeamIdentifier=$APPLE_TEAM_ID" ]; then
        fail "the signature on $(item_name "$1") is not from the team in APPLE_TEAM_ID."
    fi
}

check_team() {
    local item
    [ -n "${APPLE_TEAM_ID:-}" ] || fail "APPLE_TEAM_ID is empty, so the team cannot be checked."
    for item in app command; do
        display "$item"
        team_of "$item"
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

# identity_of <item>: the certificate that signed the item is the one --identity-sha1-file holds. What codesign says
# goes to <out>/certificates-<item>.txt.
identity_of() {
    local expected item=$1 path name found
    if [ "$(grep -c '' "$identity_file" 2> /dev/null || true)" != 1 ] ||
        ! grep -Eqx '[0-9A-Fa-f]{40}' "$identity_file"; then
        fail "$identity_file does not hold a certificate's SHA-1 (40 hexadecimal digits)."
    fi
    expected=$(tr 'a-f' 'A-F' < "$identity_file")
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
}

check_identity() {
    local item
    for item in app command; do
        identity_of "$item"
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

# On a Mac where assessments are off, Gatekeeper's answer proves nothing.
require_gatekeeper_on() {
    local status
    status=$(spctl --status 2>&1 || true)
    if ! grep -qx 'assessments enabled' <<< "$status"; then
        fail "Gatekeeper is off on this Mac (spctl --status: $(tr '\n' ' ' <<< "$status" | sed 's/ *$//')), so its answer would prove nothing."
    fi
}

# Gatekeeper, the check a Mac makes when a downloaded app first opens. Its answer names the certificate's owner, so
# it goes to a file; only its source= line is printed.
run_notarized() {
    local source
    mkdir -p "$out"
    require_gatekeeper_on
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
    local zip_name="MacMosh-$version.zip" base copy verdict="" sha open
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
    # A signature seals neither a mode nor an access list, and ditto -x gives the copy the modes the zip carries (a run
    # on macOS 27.3, issue #233), so no entry may be one other accounts could write to. find(1): -perm, -acl. A failed
    # find refuses the zip too.
    elif ! open=$(find "$copy" \( -perm -g+w -o -perm -o+w -o -acl \) -print) || [ -n "$open" ]; then
        open=${open%%$'\n'*}
        verdict="carries an access list or a group or other write mode${open:+ (${open#"$check/"})}"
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

# The disk image (issue #246). It is attached read-only at a folder of its own, made with the template given in full, as
# every mount folder of this plan is; the EXIT trap detaches it after any failure, and the folder goes to the Trash
# only once the image is detached. A failed detach leaves the folder where it is and says so, once.
image_name=${image##*/}
mount=""
attached=0
# A folder of the stage's own (image-notarized: codesign's answers), moved to the Trash at exit like the mount folder.
scratch=""

# Moves the mount folder to the Trash; only for a folder nothing is attached at.
tidy_mount() {
    if [ -n "$mount" ] && [ -d "$mount" ]; then
        mkdir -p "$HOME/.Trash" || true
        mv "$mount" "$HOME/.Trash/" || true
    fi
    mount=""
}

# detach_image <fail|trap>: detaches the image if it is attached. After a failed detach it says where the image is
# still attached and leaves the folder; with fail it also stops the stage.
detach_image() {
    [ "$attached" -eq 1 ] || return 0
    attached=0
    # hdiutil's "detach" is "diskutil eject" (the table in man hdiutil); a mount point names the disk: "In most cases, a
    # "custom" mount point e.g. /your/custom/mountpoint/here is also accepted." [man diskutil, DEVICES]
    if diskutil eject "$mount" > /dev/null; then
        tidy_mount
        return 0
    fi
    echo "release-checks.sh: FAILED: could not detach $image_name; it is still attached at $mount." >&2
    # Nothing tidies a folder an image is still attached at.
    mount=""
    [ "${1:-fail}" = trap ] || exit 1
}

# Moves the scratch folder to the Trash.
tidy_scratch() {
    if [ -n "$scratch" ] && [ -d "$scratch" ]; then
        mkdir -p "$HOME/.Trash" || true
        mv "$scratch" "$HOME/.Trash/" || true
    fi
    scratch=""
}

image_net() {
    detach_image trap
    tidy_mount
    tidy_scratch
}

# diskutil's own output goes nowhere on success: the stage prints its own sentences, and a tool's failure output.
# "If readOnly is specified, then the disk image is attached read-only"; "nobrowse can be supplied to hide the mounted
# volume in the disk image from GUI applications (such as Finder)"; "In case mountPoint is supplied, then it will be used
# as the path to view into the volume." [man diskutil, attach] "Starting with macOS 13.0, the verb "image" can be used to
# allow attaching disk images" [man diskutil, HISTORY], so the macos-15 runners have it.
attach_image() {
    local base
    base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
    # Every --mountPoint is an absolute path.
    case "$base" in /*) ;; *) base=$PWD/$base ;; esac
    mount=$(mktemp -d "${base%/}/macmosh-image-mount.XXXXXX") || fail "could not make a folder to attach $image_name at."
    trap image_net EXIT
    diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$image" > /dev/null ||
        fail "could not attach $image_name read-only."
    attached=1
}

# The symbolic links under <tree> with their targets, one "<path> -> <target>" line each, sorted.
link_list() {
    local tree=$1 link
    (
        cd "$tree" &&
            find . -type l -print | LC_ALL=C sort | while IFS= read -r link; do
                printf '%s -> %s\n' "$link" "$(readlink "$link")"
            done
    )
}

# The regular files under <tree> whose owner-executable bit is set, one ./path line each, sorted. man find says of -perm:
# "If the mode is preceded by a dash (“-”), this primary evaluates to true if at least all of the bits in the mode are set
# in the file's mode bits." [S26] The form was run inside the app on a mounted read-only image and inside the app the
# image was made from, on GitHub's macOS 15 and 26 runners (run 47925950414, 7 December 2026): both printed
# ./Contents/Helpers/macmosh and ./Contents/MacOS/MacMosh.
executable_list() {
    local tree=$1
    (
        cd "$tree" &&
            find . -type f -perm -u+x | LC_ALL=C sort
    )
}

# volume_field <name> <diskutil info text>: the value of the line "<name>: <value>", leading blanks taken off; on macOS
# 27.3 diskutil info printed "   Volume Name:               MacMosh" and "   File System Personality:   APFS" for a
# volume of an attached image (a trial, 20 December 2026).
volume_field() {
    printf '%s\n' "$2" | sed -n "s/^[[:space:]]*$1:[[:space:]]*//p" | head -n 1
}

# The volume is APFS and named MacMosh (design 4.1.3; issue #276). make-disk-image.sh gives diskutil image create blank no
# file-system option, because macOS 15 has none, and no manual of macOS 15 or 26 at hand says APFS is their default; so
# this is the check. Of diskutil info's answer only those two values are ever printed.
check_image_volume() {
    local info personality volume_name
    info=$(diskutil info "$mount" 2>&1) || fail "could not read diskutil info for the volume of $image_name."
    personality=$(volume_field "File System Personality" "$info")
    volume_name=$(volume_field "Volume Name" "$info")
    [ "$personality" = APFS ] || fail "the volume of $image_name is not APFS (File System Personality: $personality)."
    [ "$volume_name" = MacMosh ] || fail "the volume of $image_name is not named MacMosh (Volume Name: $volume_name)."
}

# Everything after the image verified and is attached at $mount.
check_image_contents() {
    local entry listing="$out/image-listing.txt" allowed_entry known
    mkdir -p "$out"
    ls -Aq "$mount" > "$listing"
    for entry in .DS_Store .background Applications MacMosh.app; do
        [ -e "$mount/$entry" ] || [ -L "$mount/$entry" ] || fail "$image_name lacks $entry at its top level."
    done
    while IFS= read -r entry; do
        known=0
        for allowed_entry in .DS_Store .background Applications MacMosh.app $image_allowed_extras; do
            [ "$entry" != "$allowed_entry" ] || known=1
        done
        [ "$known" -eq 1 ] || fail "$image_name holds $entry at its top level, which is not allowed."
    done < "$listing"
    if [ ! -L "$mount/Applications" ] || [ "$(readlink "$mount/Applications")" != /Applications ]; then
        fail "Applications in $image_name is not a link to /Applications."
    fi
    # Below the top level the image holds exactly the layout and the picture, none of them a link: cmp follows links.
    if [ -L "$mount/.DS_Store" ] || [ ! -f "$mount/.DS_Store" ] ||
        ! cmp -s "$mount/.DS_Store" scripts/disk-image/layout.DS_Store; then
        fail ".DS_Store in $image_name is not scripts/disk-image/layout.DS_Store."
    fi
    if [ -L "$mount/.background" ] || [ ! -d "$mount/.background" ] ||
        [ "$(ls -Aq "$mount/.background")" != background.tiff ]; then
        fail ".background in $image_name is not a folder that holds only background.tiff."
    fi
    if [ -L "$mount/.background/background.tiff" ] || [ ! -f "$mount/.background/background.tiff" ] ||
        ! cmp -s "$mount/.background/background.tiff" scripts/disk-image/background.tiff; then
        fail ".background/background.tiff in $image_name is not scripts/disk-image/background.tiff."
    fi
    # Files and bytes with diff -q, which names the files that differ and prints none of their lines; links as links
    # (Ruling 19). The manual says of --no-dereference "do not follow symbolic links" and, of directory mode, "In directory
    # mode only regular files and directories are compared. If a non-regular file such as a device special file or FIFO
    # is encountered, a diagnostic message is printed." [P8]; it does not say how two links are compared. On macOS 27.3
    # diff -rq --no-dereference was seen to report a link that points elsewhere (6 December 2026, a trial, not a
    # documented rule), so the lists of the links in each tree, with their targets, are compared too: that check does
    # not depend on diff.
    if [ -L "$mount/MacMosh.app" ] || [ ! -d "$mount/MacMosh.app" ] ||
        ! diff -rq --no-dereference "$mount/MacMosh.app" "$app" >&2 ||
        ! link_list "$mount/MacMosh.app" > "$out/image-app-links.txt" ||
        ! link_list "$app" > "$out/app-links.txt" ||
        ! cmp -s "$out/image-app-links.txt" "$out/app-links.txt"; then
        fail "the app in $image_name is not $app file for file."
    fi
    # The owner-executable files of the two apps are compared too (design 4.2), and there must be at least one: two empty
    # lists would be equal without having compared anything. Extended attributes are never compared.
    if ! executable_list "$mount/MacMosh.app" > "$out/image-app-executables.txt" ||
        ! executable_list "$app" > "$out/app-executables.txt"; then
        fail "the app in $image_name does not have the executable files of $app."
    fi
    [ -s "$out/app-executables.txt" ] || fail "$app holds no executable file."
    cmp -s "$out/image-app-executables.txt" "$out/app-executables.txt" ||
        fail "the app in $image_name does not have the executable files of $app."
}

# Everything image-built checks: the image verifies, and what it holds is right. It is detached again afterwards.
# The one hdiutil call left (issue #276): diskutil image has no verb that checks an image's checksum ("diskutil image
# provides subcommands for attach, create, resize, info, and chpass." [man hdiutil, WHAT'S NEW, macOS 27.3]), and
# Apple names hdiutil for it: "You can verify the integrity of a disk image by running the hdiutil utility" [S2].
# Kept on purpose; issue #440 tracks replacing it once diskutil can verify an image or hdiutil goes.
check_image_built() {
    mkdir -p "$out"
    hdiutil verify "$image" > /dev/null || fail "the disk image $image_name did not verify (hdiutil verify)."
    attach_image
    check_image_volume
    check_image_contents
    detach_image
}

run_image_built() {
    check_image_built
    echo "release-checks.sh: image-built: $image_name passed"
}

# The image after scripts/sign-disk-image.sh. What codesign --display says names the certificate's owner: it goes to
# <out>/signature-disk-image.txt and is never printed, and a failure names the image and, for the identifier, the one
# expected, never what was found. Only single lines are read from the file.
check_image_identifier() {
    local bundle expected line
    bundle=$(plutil -extract CFBundleIdentifier raw -o - App/Info.plist 2> /dev/null) || bundle=""
    [ -n "$bundle" ] || fail "could not read CFBundleIdentifier from App/Info.plist."
    expected="$bundle.dmg"
    # Read from the start of the line, because another line of the same output, TeamIdentifier=, also contains "Identifier=".
    line=$(grep -m 1 '^Identifier=' "$out/signature-disk-image.txt" || true)
    [ "$line" = "Identifier=$expected" ] || fail "$image_name is not signed with the identifier $expected."
}

run_image_signed() {
    check_image_built
    codesign --verify --strict --verbose=2 "$image" || fail "the signature of $image_name did not verify (codesign --verify --strict)."
    display disk-image
    check_image_identifier
    timestamp_of disk-image
    [ -z "$identity_file" ] || identity_of disk-image
    [ "$team" -eq 0 ] || team_of disk-image
    echo "release-checks.sh: image-signed: $image_name passed"
}

# The image after Apple notarized it and it was stapled (design 4.2). What codesign --display and spctl say names the
# certificate's owner: codesign's answers go to files in a folder of their own, moved to the Trash at exit, Gatekeeper's to
# files in --out, and none of it is printed but the source= text. It never runs the app: its version is read from its
# Info.plist.

# cdhash_of <app path> <what to call it in a sentence> <file>: the CandidateCDHashFull sha256 that codesign --display -vvv
# shows for the app, into $cdhash. The line is read from its start and by its whole key, CandidateCDHashFull sha256=,
# the line [P7] names.
cdhash=""
cdhash_of() {
    local line
    codesign --display -vvv "$1" > "$3" 2>&1 || true
    line=$(grep -m 1 '^CandidateCDHashFull sha256=' "$3" || true)
    cdhash=${line#CandidateCDHashFull sha256=}
    grep -Eqx '[0-9A-Fa-f]{64}' <<< "$cdhash" || fail "could not read the CandidateCDHashFull sha256 of $2."
}

run_image_notarized() {
    local source base mounted_hex app_hex found sum
    mkdir -p "$out"
    require_gatekeeper_on
    # stapler's own words go to stderr, so that the stage's stdout holds only its own two lines.
    xcrun stapler validate "$image" >&2 || fail "$image_name has no valid ticket (xcrun stapler validate)."
    if ! spctl -a -t open -vvv --context context:primary-signature "$image" > "$out/gatekeeper-disk-image.txt" 2>&1; then
        source=$(grep -m 1 '^source=' "$out/gatekeeper-disk-image.txt" || true)
        fail "Gatekeeper did not accept the disk image ($source); its whole answer is in $out/gatekeeper-disk-image.txt."
    fi
    source=$(grep -m 1 '^source=' "$out/gatekeeper-disk-image.txt" || true)
    echo "release-checks.sh: image-notarized: Gatekeeper accepted the disk image ($source)"

    base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
    scratch=$(mktemp -d "${base%/}/macmosh-image-notarized.XXXXXX") || fail "could not make a folder for codesign's answers."
    trap image_net EXIT
    attach_image
    # A link named MacMosh.app is no app in the image, whatever it points at.
    if [ -L "$mount/MacMosh.app" ] || [ ! -d "$mount/MacMosh.app" ] ||
        ! codesign --verify --deep --strict --verbose=2 "$mount/MacMosh.app"; then
        fail "the app in $image_name did not verify (codesign --verify --deep --strict)."
    fi
    cdhash_of "$mount/MacMosh.app" "MacMosh.app in $image_name" "$scratch/disk-image-app.txt"
    mounted_hex=$cdhash
    cdhash_of "$app" "$app" "$scratch/app.txt"
    app_hex=$cdhash
    [ "$mounted_hex" = "$app_hex" ] ||
        fail "the app in $image_name is not the notarized app (its CandidateCDHashFull sha256 differs)."
    printf 'app %s\ndisk-image-app %s\n' "$app_hex" "$mounted_hex" > "$out/cdhash.txt"
    if ! spctl --assess --type execute -vv "$mount/MacMosh.app" > "$out/gatekeeper-disk-image-app.txt" 2>&1; then
        source=$(grep -m 1 '^source=' "$out/gatekeeper-disk-image-app.txt" || true)
        fail "Gatekeeper did not accept the app in $image_name ($source)."
    fi
    # Only plutil's exit status tells whether it read a version, as in check_version.
    found=$(plutil -extract CFBundleShortVersionString raw -o - "$mount/MacMosh.app/Contents/Info.plist" 2> /dev/null) || found=""
    [ "$found" = "$version" ] || fail "the app in $image_name says version $found, not $version."
    detach_image
    # The checksum, in shasum's own format, of the image as it stands.
    sum=$(cd "$(dirname "$image")" && shasum -a 256 "$image_name") || fail "could not compute the SHA-256 of $image_name."
    printf '%s\n' "$sum" > "$out/$image_name.sha256"
    echo "release-checks.sh: image-notarized: the mounted copy passed; $image_name SHA-256 ${sum%% *}"
}

case "$stage" in
    built) run_built ;;
    signed) run_signed ;;
    notarized) run_notarized ;;
    download) run_download ;;
    image-built) run_image_built ;;
    image-signed) run_image_signed ;;
    image-notarized) run_image_notarized ;;
esac
