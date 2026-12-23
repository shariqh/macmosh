#!/bin/bash
# CI only (.github/workflows/disk-image-pictures.yml; issue #246, design section 7.2 item 2). Makes the real disk image
# with scripts/make-disk-image.sh, checks it with scripts/release-checks.sh image-built, writes down what a release needs
# to know about it, and takes pictures of its window in Finder in light and in dark. It attaches disk images, drives
# Finder and changes the runner's appearance: never run it on your own Mac. It needs the ad hoc app in
# dist/pictures/MacMosh.app (scripts/build-app.sh --adhoc --into dist/pictures) and the committed or just made
# scripts/disk-image/layout.DS_Store and background.tiff.
#
#   PICTURES_OUT=<folder> PICTURES_OS=<macos-15|macos-26> scripts/ci/disk-image-pictures.sh
#
# What it leaves in PICTURES_OUT (the workflow uploads the folder). No disk image is ever in it: a run's artifacts can be
# downloaded by anyone with read access to the repository ("Read access to the repository is required to perform these
# steps." GitHub, "Downloading workflow artifacts"), this repository is public, and a file named like a release, ad hoc
# signed and not notarized, is therefore kept out of them. The image and the signed copy live in the script's scratch folder, which the exit
# trap moves to the Trash; the last part moves any *.dmg it finds under PICTURES_OUT out and records a failed part.
#   image-built/                               what release-checks.sh image-built wrote (its listing and its link lists)
#   disk-image-$PICTURES_OS-listing.txt        ls -A of the attached image's top level (the allowlist is read from it)
#   disk-image-$PICTURES_OS-app-executables.txt the owner-executable files of MacMosh.app on the image, then of the app it was
#                                              made from (paths inside the app only; a record, never a failed part)
#   disk-image-$PICTURES_OS-signature-lines.txt the two lines the release scripts will read, then what a signed copy of
#                                              the image showed before and after one attach
#   disk-image-$PICTURES_OS-light.png          the screen with the image's window open, in light
#   disk-image-$PICTURES_OS-dark.png           the same after the runner switched to dark and the window was opened again
#
# The parts, in order: the version and the bundle identifier; the image; its listing; image-built (and diskutil list
# after it, to show nothing is still attached); the signature lines; the signed copy before and after an attach; the
# pictures. Each part runs even when an earlier one failed, wherever it still can: a part that needs the image says so
# when there is none. A failed part prints "disk-image-pictures: FAILED: <what>" at once, and at the very end the script
# prints one such line for each and exits 1; it exits 0 when no part failed. So the first run, in which image-built is
# expected to refuse until the allowlist is set, still gives the listing, the signature lines and the pictures. For the
# same reason there is no `set -e`.
#
# Every step says what it is about to do on a line starting "disk-image-pictures: ", and names the time limit of the tool
# it runs (lim, as scripts/ci/disk-image-layout.sh). The two signature lines are read from files that codesign --display
# wrote: the whole output is never printed, because it can name the owner of a certificate; only one line of each file is.
# An ad hoc signature names no owner, and the rule holds all the same.
#
# Exit codes: 0 when no part failed, 1 when one did, 2 for a usage error.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
cd "$root" || {
    echo "disk-image-pictures: FAILED: could not enter $root." >&2
    exit 1
}

usage() {
    echo "usage: PICTURES_OUT=<folder> PICTURES_OS=<macos-15|macos-26> scripts/ci/disk-image-pictures.sh" >&2
    exit 2
}

step() {
    echo "disk-image-pictures: $1"
}

# lim <seconds> <command...>: the command, stopped by SIGALRM after that many seconds (as scripts/ci/icon-pictures.sh).
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed"' "$@"; }

# The failed parts, one per line, and how many.
failures=""
failed_count=0

# part_failed <what>: says so at once, and remembers it for the end.
part_failed() {
    echo "disk-image-pictures: FAILED: $1" >&2
    failures="${failures}$1"$'\n'
    failed_count=$((failed_count + 1))
}

# What is attached or made, so that the exit trap can detach it and tidy up when the script ends.
volume="/Volumes/MacMosh"
shown_attached=""
mounts=""
work=""
stuck=""

# Ejects what is attached at $1, giving a busy device a few tries. Images are attached with `diskutil image`, not the
# deprecated hdiutil (issue #276): "In macOS 27.0, hdiutil is deprecated. Use diskutil image instead for all disk image
# operations." [man hdiutil] hdiutil's "detach" is "diskutil eject" (the table in man hdiutil), which takes a mount
# point: "In most cases, a "custom" mount point e.g. /your/custom/mountpoint/here is also accepted." [man diskutil,
# DEVICES] $2 is "force" only in the exit trap ("eject [force] device"; "Force will force-unmount the volumes" [man
# diskutil]). Each try has its limit of 60 seconds.
detach() {
    local attempt=1
    while [ "$attempt" -le 3 ]; do
        if lim 60 diskutil eject ${2:+"$2"} "$1"; then
            return 0
        fi
        echo "disk-image-pictures: detach of $1 failed (try $attempt of 3)" >&2
        attempt=$((attempt + 1))
        sleep 3
    done
    return 1
}

# trash_folder <folder>: no deleting, as in the release scripts; the folder goes to the Trash under its own name.
trash_folder() {
    mkdir -p "$HOME/.Trash" || true
    mv "$1" "$HOME/.Trash/${1##*/}" || true
}

# add_mount / drop_mount keep the list of mount folders that are attached at this moment.
add_mount() { mounts="${mounts}$1"$'\n'; }
drop_mount() {
    local rest="" line
    while IFS= read -r line; do
        if [ -n "$line" ] && [ "$line" != "$1" ]; then
            rest="${rest}${line}"$'\n'
        fi
    done <<< "$mounts"
    mounts=$rest
}

# Runs when the script ends, however it ends: detaches whatever is still attached, then moves the scratch folder to the
# Trash. A folder whose volume would not detach stays where it is, with a line that says so.
tidy() {
    local status=$? line
    trap - EXIT
    if [ -n "$shown_attached" ]; then
        detach "$volume" force || stuck="$volume"
    fi
    while IFS= read -r line; do
        if [ -n "$line" ]; then
            detach "$line" force || stuck="$line"
        fi
    done <<< "$mounts"
    if [ -n "$stuck" ]; then
        echo "disk-image-pictures: could not detach $stuck; it is still attached, and the scratch folders stay." >&2
    else
        while IFS= read -r line; do
            if [ -n "$line" ] && [ -d "$line" ]; then
                trash_folder "$line"
            fi
        done <<< "$mounts"
        if [ -n "$work" ] && [ -d "$work" ]; then
            trash_folder "$work"
        fi
    fi
    exit "$status"
}
trap tidy EXIT

[ -n "${PICTURES_OUT:-}" ] && [ -n "${PICTURES_OS:-}" ] || usage
os=$PICTURES_OS
case "$os" in
    */* | *[!A-Za-z0-9._-]*) usage ;;
esac

step "macOS $(lim 10 sw_vers -productVersion)"

if ! mkdir -p "$PICTURES_OUT"; then
    echo "disk-image-pictures: FAILED: could not make the folder $PICTURES_OUT." >&2
    exit 1
fi
out=$(cd "$PICTURES_OUT" && pwd)

# The templates are given in full: a mount point is given as an absolute path, as release-checks.sh gives its own, and
# mktemp -t would use the per-user temporary folder before TMPDIR.
base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
case "$base" in /*) ;; *) base=$PWD/$base ;; esac
work=$(mktemp -d "${base%/}/macmosh-disk-image-pictures.XXXXXX") || {
    echo "disk-image-pictures: FAILED: could not make a scratch folder under $base." >&2
    exit 1
}

# The two files codesign --display writes: never printed, never read but for the one named line and a count (part 5).
image_display="$work/image-display.txt"
app_display="$work/app-display.txt"
listing="$out/disk-image-$os-listing.txt"
signature_lines="$out/disk-image-$os-signature-lines.txt"
app_executables="$out/disk-image-$os-app-executables.txt"
light_picture="$out/disk-image-$os-light.png"
dark_picture="$out/disk-image-$os-dark.png"
: > "$signature_lines"

app="$root/dist/pictures/MacMosh.app"
version=""
app_id=""
image=""
copy=""
copy_signed=""

# need_image <part>: the part cannot run without the image, and says so.
need_image() {
    if [ -z "$image" ]; then
        part_failed "$1: there is no disk image, so this part could not run."
        return 1
    fi
}

# record <line>: a line of the signature file, also printed as a step.
record() {
    step "$1"
    printf '%s\n' "$1" >> "$signature_lines"
}

# attach_hidden <image> <part>: attaches the image read-only, hidden from Finder, at a folder of our own (an absolute path),
# as release-checks.sh does. "If readOnly is specified, then the disk image is attached read-only"; "nobrowse can be
# supplied to hide the mounted volume in the disk image from GUI applications (such as Finder)" [man diskutil, attach].
# Sets $mount.
mount=""
attach_hidden() {
    local text
    mount=$(mktemp -d "${base%/}/macmosh-image-mount.XXXXXX") || {
        part_failed "$2: could not make a folder to attach ${1##*/} at."
        mount=""
        return 1
    }
    step "attaching ${1##*/} read-only and hidden at $mount (limit 120 seconds)"
    if ! text=$(lim 120 diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$1" 2>&1); then
        echo "$text" >&2
        part_failed "$2: diskutil could not attach ${1##*/} read-only, or ran past its 120 seconds; its output is above."
        trash_folder "$mount"
        mount=""
        return 1
    fi
    echo "$text"
    add_mount "$mount"
}

# detach_hidden <part>: detaches $mount; the empty folder goes to the Trash only after a detach that worked.
detach_hidden() {
    step "detaching $mount (three tries, limit 60 seconds each)"
    if ! detach "$mount"; then
        part_failed "$1: could not detach $mount; it is still attached."
        return 1
    fi
    drop_mount "$mount"
    trash_folder "$mount"
    mount=""
}

# xattr_names <file>: the names of its extended attributes on one line, or "none". "In the first form of the command
# (without any other mode option specified), the names of all extended attributes are listed." [man xattr]
xattr_names() {
    local text
    if ! text=$(lim 30 xattr "$1" 2>&1); then
        echo "could not read (xattr said: $text)"
    elif [ -z "$text" ]; then
        echo none
    else
        tr '\n' ' ' <<< "$text" | sed 's/ *$//'
    fi
}

# Part 1. The version of the app and the bundle identifier, as make-disk-image.sh's caller (the release) gets them:
# the version from Sources/MacMoshKit/MacMoshKit.swift as scripts/build-app.sh reads it; the identifier from the
# checkout's App/Info.plist, with ".dmg" after it, as the design names the image's code signing identifier.
part_prepare() {
    step "reading the version and the bundle identifier"
    version=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift 2> /dev/null || true)
    case "$version" in
        '' | *$'\n'*)
            version=""
            part_failed "reading the version: Sources/MacMoshKit/MacMoshKit.swift has no single line public static let version = \"<X.Y.Z>\"."
            ;;
        *) step "the app's version is $version" ;;
    esac
    # On macOS 15 plutil prints text on standard output when it fails, so its output counts only when it succeeds
    # (as scripts/ci/icon-pictures.sh).
    if app_id=$(lim 20 plutil -extract CFBundleIdentifier raw App/Info.plist 2> /dev/null) && [ -n "$app_id" ]; then
        step "the bundle identifier is $app_id"
    else
        app_id=""
        part_failed "reading the bundle identifier: App/Info.plist has no CFBundleIdentifier."
    fi
    if [ ! -d "$app" ]; then
        part_failed "finding the app: $app is not there; scripts/build-app.sh --adhoc --into dist/pictures makes it."
    fi
}

# Part 2. The image, by the real script, into a folder of the scratch area and not of PICTURES_OUT.
part_make() {
    if [ -z "$version" ] || [ ! -d "$app" ]; then
        part_failed "making the disk image: could not run without the app and its version."
        return 1
    fi
    step "making the disk image with make-disk-image.sh (limit 300 seconds)"
    if ! lim 300 scripts/make-disk-image.sh --app "$app" --version "$version" --out "$work/image"; then
        part_failed "making the disk image: make-disk-image.sh did not make MacMosh-$version.dmg, or ran past its 300 seconds; its output is above."
        return 1
    fi
    if [ ! -f "$work/image/MacMosh-$version.dmg" ]; then
        part_failed "making the disk image: make-disk-image.sh left no MacMosh-$version.dmg in $work/image."
        return 1
    fi
    image="$work/image/MacMosh-$version.dmg"
    step "the image is $image"
}

# Part 3. The image's top level, as diskutil and its volume make it: release-checks.sh allows only four entries and
# what image_allowed_extras lists, so this listing is what the list is read from (plan Ruling 6; Gate G3). Printed first,
# so that a listing exists even when image-built refuses an entry.
part_listing() {
    local on_image from_app
    need_image "the listing" || return 1
    attach_hidden "$image" "the listing" || return 1
    step "listing the top level of the image with ls -A"
    if ! ls -A "$mount" > "$listing"; then
        part_failed "the listing: ls could not list $mount."
    else
        step "the top level of ${image##*/}:"
        sed 's/^/disk-image-pictures:     /' "$listing"
    fi
    # Which files of the app are owner-executable, on the image and in the app it was made from: a record for the decision
    # about file modes, never a failed part. The paths are inside MacMosh.app only.
    step "listing the owner-executable files of the app on the image and of the app it was made from (limit 60 seconds each)"
    if on_image=$(cd "$mount/MacMosh.app" && lim 60 find . -type f -perm -u+x | LC_ALL=C sort) &&
        from_app=$(cd "$app" && lim 60 find . -type f -perm -u+x | LC_ALL=C sort); then
        if ! {
            echo "the owner-executable files of MacMosh.app on the image:"
            [ -z "$on_image" ] || echo "$on_image"
            echo "the owner-executable files of the app the image was made from:"
            [ -z "$from_app" ] || echo "$from_app"
        } > "$app_executables"; then
            step "the owner-executable files could not be written to ${app_executables##*/}; nothing was recorded, and the result does not depend on it"
        elif [ "$on_image" = "$from_app" ]; then
            step "the owner-executable files of the app on the image and of the app it was made from are the same"
        else
            step "the owner-executable files of the app on the image and of the app it was made from differ: $(printf '%s' "$on_image" | grep -c '') lines on the image, $(printf '%s' "$from_app" | grep -c '') lines in the app it was made from"
        fi
    else
        step "could not list the owner-executable files within 60 seconds each; nothing was recorded, and the result does not depend on it"
    fi
    detach_hidden "the listing" || return 1
}

# Part 4. release-checks.sh image-built; its own output is shown, pass or fail. Then diskutil list, so that the run shows
# whether anything is still attached (pre-flight ruling P-16: the manual does not say whether ejecting a mount point
# releases the whole image; on macOS 27.3 it did, a trial of 18 December 2026). "List disks, including internal and
# external disks, whole disks and partitions, and various kinds of virtual or offline disks." [man diskutil]
part_built() {
    if need_image "image-built"; then
        step "checking the image with release-checks.sh image-built (limit 300 seconds)"
        if ! lim 300 scripts/release-checks.sh image-built --image "$image" --app "$app" --version "$version" --out "$out/image-built"; then
            part_failed "image-built: release-checks.sh did not pass ${image##*/}, or ran past its 300 seconds; its output is above."
        fi
    fi
    # Printed whether or not there was an image to check, so that the run shows what is attached either way.
    step "what is attached now: diskutil list (limit 60 seconds)"
    if ! lim 60 diskutil list; then
        echo "disk-image-pictures: diskutil list did not answer" >&2
    fi
}

# Part 5. Two lines a release will read, each from a file of codesign --display output, of which only that line is read
# or printed (plan Ruling 5): the Identifier= line of an ad hoc signed copy of the image, and the CandidateCDHashFull
# sha256= line of the ad hoc app. "-i, --identifier identifier: During signing, explicitly specify the unique identifier
# string that is embedded in code signatures."; "If identity is the single letter "-" (dash), ad-hoc signing is
# performed." [man codesign]. The copy is made with cp -X ("Do not copy Extended Attributes (EAs) or resource forks."
# [man cp]), so that nothing an earlier attach stored on the image comes along, and is signed in place.
# describe_display <file> <codesign's exit status>: what to write in place of a line that is missing, without printing any
# of the file: the status, the number of lines and four yes or no answers (wc -l and grep -q only). Nothing in the output
# is a line of the file. So that one run settles why a line is absent (Gate G4).
describe_display() {
    local starts_identifier=no has_identifier=no starts_cdhash=no starts_candidate=no
    grep -q '^Identifier=' "$1" && starts_identifier=yes
    grep -q 'Identifier' "$1" && has_identifier=yes
    grep -q '^CDHash=' "$1" && starts_cdhash=yes
    grep -q '^CandidateCDHashFull' "$1" && starts_candidate=yes
    echo "none (codesign --display exited $2; $(wc -l < "$1" | tr -d ' ') lines; a line starting \"Identifier=\": $starts_identifier; a line containing \"Identifier\": $has_identifier; a line starting \"CDHash=\": $starts_cdhash; a line starting \"CandidateCDHashFull\": $starts_candidate)"
}

part_signatures() {
    local status image_line="none: the image was not signed" app_line="none: the app's signature was not read"
    if need_image "the signature lines"; then
        if [ -z "$app_id" ]; then
            part_failed "the signature lines: without the bundle identifier the image cannot be signed with its name."
        else
            mkdir "$work/signed" || part_failed "the signature lines: could not make a folder for the signed copy."
            step "copying the image to sign the copy (limit 120 seconds)"
            if ! lim 120 cp -X "$image" "$work/signed/${image##*/}"; then
                part_failed "the signature lines: could not copy ${image##*/}, or the copy ran past its 120 seconds."
            else
                step "signing the copy ad hoc with the identifier $app_id.dmg (limit 60 seconds)"
                if ! lim 60 codesign --force --sign - -i "$app_id.dmg" "$work/signed/${image##*/}"; then
                    part_failed "the signature lines: codesign could not sign the copy of ${image##*/} ad hoc; its output is above."
                else
                    copy="$work/signed/${image##*/}"
                    copy_signed=1
                    step "reading the copy's signature into a file that is never printed (limit 60 seconds)"
                    lim 60 codesign --display --verbose=4 "$copy" > "$image_display" 2>&1
                    status=$?
                    if [ "$status" -ne 0 ]; then
                        part_failed "the signature lines: codesign could not read the copy's signature."
                    fi
                    image_line=$(grep -m 1 '^Identifier=' "$image_display" || true)
                    if [ "$status" -ne 0 ] || [ -z "$image_line" ]; then
                        image_line=$(describe_display "$image_display" "$status")
                    fi
                fi
            fi
        fi
    fi
    if [ -d "$app" ]; then
        step "reading the app's signature into a file that is never printed (limit 60 seconds)"
        lim 60 codesign --display -vvv "$app" > "$app_display" 2>&1
        status=$?
        if [ "$status" -ne 0 ]; then
            part_failed "the signature lines: codesign could not read the app's signature."
        fi
        app_line=$(grep -m 1 '^CandidateCDHashFull sha256=' "$app_display" || true)
        if [ "$status" -ne 0 ] || [ -z "$app_line" ]; then
            app_line=$(describe_display "$app_display" "$status")
        fi
    else
        part_failed "the signature lines: $app is not there, so its signature cannot be read."
    fi
    # The two lines, as codesign wrote them, are the first two lines of the file.
    printf '%s\n%s\n' "$image_line" "$app_line" > "$signature_lines"
    step "the image's line: $image_line"
    step "the app's line: $app_line"
}

# Part 6. Whether one attach disturbs a signed image (pre-flight ruling P-17). Of hdiutil's attach its manual says "If
# hdiutil can write to an image it has verified, attach will store an attribute with the image so that it will not be
# verified again unless its timestamp changes." [man hdiutil, -[no]verify]; of `diskutil image attach` the manual says
# nothing either way [man diskutil]. Nothing says whether such an attribute breaks `codesign --verify --strict` on a signed
# image, so the copy is verified, attached once as image-built attaches, ejected and verified again. image-built runs
# `hdiutil verify` before it attaches and the copy is only attached, without that, so the attach itself is what may store
# an attribute, and that is the thing this step looks for; the extended attributes
# of the copy and of the original image are written down. "--strict ... apply additional restrictions beyond the
# defaults" [man codesign]. A failed verify is a finding that is recorded, not a failed part.
part_verify() {
    local status after_attach
    if [ -z "$copy_signed" ]; then
        record "verify before attach: not run (there is no signed copy)"
        part_failed "the signed copy before and after an attach: there is no signed copy of the image, so this part could not run."
        return 1
    fi
    step "verifying the signed copy before an attach (limit 60 seconds)"
    if lim 60 codesign --verify --strict "$copy"; then
        record "verify before attach: ok"
    else
        status=$?
        record "verify before attach: failed ($status)"
    fi
    record "extended attributes of the copy before the attach: $(xattr_names "$copy")"
    after_attach="the attach of the copy was not made"
    if attach_hidden "$copy" "the signed copy before and after an attach"; then
        after_attach="done"
        detach_hidden "the signed copy before and after an attach" || after_attach="the copy could not be detached"
    fi
    step "attach of the copy: $after_attach"
    record "extended attributes of the copy after the attach: $(xattr_names "$copy")"
    record "extended attributes of the original image: $(xattr_names "$image")"
    step "verifying the signed copy after the attach (limit 60 seconds)"
    if lim 60 codesign --verify --strict "$copy"; then
        record "verify after attach: ok"
    else
        status=$?
        record "verify after attach: failed ($status)"
    fi
}

# finder_disk <open|close>: Finder's window of the disk MacMosh, in the forms the layout script uses, which are those of
# create-dmg's Finder script [S25]: tell application "Finder", tell disk "MacMosh", open and close. Several -e make one
# script ("Multiple -e options may be given to build up a multi-line script." [man osascript]).
finder_disk() {
    lim 30 osascript -e 'tell application "Finder"' -e 'tell disk "MacMosh"' -e "$1" -e 'end tell' -e 'end tell'
}

# bring_to_front <what>: Finder's own dictionary has the command: "activate: Activate the specified window (or the Finder)",
# whose parameter is "the window to activate (if not specified, activates the Finder)" (Finder.sdef, line 16, in
# /System/Library/CoreServices/Finder.app/Contents/Resources). A failure is a failed part; the picture is still taken.
bring_to_front() {
    step "bringing Finder to the front with activate (limit 30 seconds)"
    if ! lim 30 osascript -e 'tell application "Finder" to activate'; then
        part_failed "$1: Finder could not be brought to the front; osascript's own words are above."
    fi
}

# show_window <what>: opens the disk's window, prints the bounds Finder reports for it and brings Finder to the front.
show_window() {
    local bounds
    step "telling Finder to open the window of the disk MacMosh (limit 30 seconds)"
    if ! finder_disk open; then
        part_failed "$1: Finder could not open the window of the disk MacMosh; osascript's own words are above."
        return 1
    fi
    if bounds=$(lim 30 osascript -e 'tell application "Finder"' -e 'tell disk "MacMosh"' -e 'get the bounds of container window' -e 'end tell' -e 'end tell' 2>&1); then
        step "Finder reports the window's bounds: $bounds"
    else
        step "Finder would not report the window's bounds: $bounds"
    fi
    bring_to_front "$1"
}

# take_picture <file> <what>: "-x Do not play sounds"; "files where to save the screen capture" [man screencapture], as
# scripts/ci/icon-pictures.sh takes its pictures: the whole screen, after a wait for Finder to draw. The wait is 15
# seconds, the later of that script's two pictures ("Two pictures, 3 and 15 seconds after the reveal: Finder may still be
# loading its icons at the first."): one picture for each appearance, taken after the wait.
take_picture() {
    step "waiting 15 seconds for Finder to draw, then taking ${1##*/} (limit 30 seconds)"
    sleep 15
    if ! lim 30 screencapture -x "$1"; then
        part_failed "$2: screencapture did not take ${1##*/}, or ran past its 30 seconds."
        return 1
    fi
    if [ ! -s "$1" ]; then
        part_failed "$2: screencapture left no picture in ${1##*/}."
        return 1
    fi
}

# Part 7. The pictures: the image as a person sees it. Attached without --nobrowse and without --mountPoint, so that it
# stands at /Volumes/MacMosh ("nobrowse can be supplied to hide the mounted volume in the disk image from GUI applications
# (such as Finder)" [man diskutil, attach]); the check below stops when it is not there. The manual names no counterpart
# of hdiutil's -noautoopen [man diskutil]; show_window opens the window either way. The signed copy,
# which has the same volume name, is never attached at the same time (part 6 detached it).
part_pictures() {
    local text started known answer style
    need_image "the pictures" || return 1
    if [ -e "$volume" ]; then
        ls -la /Volumes >&2
        part_failed "the pictures: $volume already exists; the shown image needs that name."
        return 1
    fi
    step "attaching ${image##*/} read-only, visible to Finder, at $volume (limit 120 seconds)"
    if ! text=$(lim 120 diskutil image attach --readOnly "$image" 2>&1); then
        echo "$text" >&2
        part_failed "the pictures: diskutil could not attach ${image##*/}, or ran past its 120 seconds; its output is above."
        return 1
    fi
    echo "$text"
    shown_attached=1
    if [ ! -d "$volume" ]; then
        part_failed "the pictures: the image is attached, but not at $volume."
        return 1
    fi

    # Finder learns of a new volume on its own: as the layout script does, ask it once a second, for at most 30 seconds.
    step "waiting for Finder to know the disk MacMosh (osascript, at most 30 seconds, limit 20 seconds a call)"
    started=$SECONDS
    known=""
    while :; do
        if ! answer=$(lim 20 osascript -e 'tell application "Finder" to exists disk "MacMosh"' 2>&1); then
            echo "$answer" >&2
            part_failed "the pictures: Finder could not be driven: osascript's own words are above."
            return 1
        fi
        if [ "$answer" = true ]; then
            known=1
            break
        fi
        [ $((SECONDS - started)) -lt 30 ] || break
        sleep 1
    done
    if [ -z "$known" ]; then
        ls -la /Volumes >&2
        part_failed "the pictures: Finder does not see a disk named MacMosh 30 seconds after it was attached."
        return 1
    fi
    step "Finder knows the disk after $((SECONDS - started)) seconds"

    style=$(lim 10 defaults read -g AppleInterfaceStyle 2> /dev/null || true)
    step "the light picture: AppleInterfaceStyle reads: ${style:-nothing}"
    show_window "the light picture" && take_picture "$light_picture" "the light picture"

    # The switch to dark, and its read-back, as the "Turn on dark" step of .github/workflows/icon-pictures.yml does them:
    # a run that stayed light is a setup failure, not a set of light pictures.
    step "switching the runner to dark through System Events (limit 30 seconds)"
    lim 30 osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
    style=$(lim 10 defaults read -g AppleInterfaceStyle 2> /dev/null || true)
    step "AppleInterfaceStyle reads: ${style:-nothing}"
    if [ "$style" = Dark ]; then
        # The window was drawn in light. Closing it and opening it again is the assumption this script makes for the dark
        # picture to show a window drawn in dark; no source says that Finder then redraws it. The dark picture shows whether it holds.
        step "closing the window of the disk MacMosh (limit 30 seconds)"
        finder_disk close || echo "disk-image-pictures: Finder did not close the window before the dark picture" >&2
        sleep 3
        show_window "the dark picture" && take_picture "$dark_picture" "the dark picture"
    else
        part_failed "the dark picture: The runner did not switch to dark; no dark pictures were taken."
    fi

    # Close Finder's windows, then detach. A failure to close changes no result.
    step "closing Finder's windows (limit 15 seconds)"
    lim 15 osascript -e 'tell application "Finder" to close every window' || echo "disk-image-pictures: Finder's windows were not closed" >&2
    step "detaching $volume (three tries, limit 60 seconds each)"
    if ! detach "$volume"; then
        part_failed "the pictures: could not detach $volume; it is still attached."
        return 1
    fi
    shown_attached=""
}

# The last part. No disk image may be in the folder that is uploaded: any *.dmg under PICTURES_OUT (case ignored) is
# moved into the scratch area, and that is a failed part.
part_guard() {
    local found
    step "looking for a disk image under $out"
    found=$(find "$out" -iname '*.dmg' 2> /dev/null || true)
    if [ -n "$found" ]; then
        mkdir -p "$work/moved-out"
        while IFS= read -r line; do
            if [ -n "$line" ]; then
                mv "$line" "$work/moved-out/" || echo "disk-image-pictures: could not move $line out of $out" >&2
            fi
        done <<< "$found"
        part_failed "a disk image was in the folder that is uploaded; it was moved out."
    fi
}

part_prepare
part_make
part_listing
part_built
part_signatures
part_verify
part_pictures
part_guard

if [ "$failed_count" -eq 0 ]; then
    step "no part failed"
else
    step "$failed_count part(s) failed:"
    while IFS= read -r line; do
        if [ -n "$line" ]; then
            echo "disk-image-pictures: FAILED: $line" >&2
        fi
    done <<< "$failures"
fi
# The script's own status, which the exit trap keeps: 0 when no part failed, 1 when one did.
[ "$failed_count" -eq 0 ]
