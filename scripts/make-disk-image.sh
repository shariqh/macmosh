#!/bin/bash
# Makes the disk image people download, from the signed app (issue #246; design section 4.2; issue #276).
#
#   scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>
#       makes a blank APFS disk image named MacMosh, attaches it hidden from Finder to turn off the file-system events
#       log on it, attaches it again and puts in a copy of the app, a link named Applications to /Applications, the
#       committed background picture and the committed window layout (scripts/disk-image/), ejects it, and converts it
#       into <folder>/MacMosh-<X.Y.Z>.dmg, compressed (UDZO)
#
# It uses `diskutil image`: "In macOS 27.0, hdiutil is deprecated. Use diskutil image instead for all disk image
# operations." [man hdiutil] "Starting with macOS 13.0, the verb "image" can be used to allow attaching disk images" and
# "Starting with macOS 14.0, disk images can be created and resized." [man diskutil, HISTORY] So it runs on the macos-15
# and macos-26 runners. `diskutil image` makes no image from a folder: "source-path should be the source for the disk
# image to be created from (e.g. disk3 / existing disk image)." [man diskutil, create from] Hence the steps below.
#
# It verifies nothing: those are checks (scripts/release-checks.sh), which run after the signing key is gone. It refuses
# an --out folder that already holds a disk image, so no stage passes on a second one. The scratch folder (the blank
# image and the folder it is attached at) goes to the Trash at the end, once nothing is attached there, and a partial
# image after a failure.
#
# Exit codes: 0 when the image was made, 1 for a refusal or a failure, 2 for a usage error.
set -euo pipefail

usage() {
    echo "usage: scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>" >&2
    exit 2
}

fail() {
    echo "make-disk-image.sh: FAILED: $1" >&2
    exit 1
}

app=""
version=""
out=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --app | --version | --out)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --app) app=$2 ;;
                --version) version=$2 ;;
                --out) out=$2 ;;
            esac
            shift
            ;;
        *) usage ;;
    esac
    shift
done
[ -n "$app" ] && [ -n "$version" ] && [ -n "$out" ] || usage

name="MacMosh-$version.dmg"

[ -e "$app" ] || fail "$app does not exist."
[ -d "$app" ] || fail "$app is not a folder."
for file in layout.DS_Store background.tiff; do
    [ -f "scripts/disk-image/$file" ] || fail "scripts/disk-image/$file is missing."
done
# Never overwrite, and never leave two images for a later stage to choose from, whatever the case of the ending.
# `diskutil image create from` wrote over an existing file and said nothing of it (macOS 27.3, a trial on 18 December
# 2026; the manual does not say), and on a disk that ignores case MacMosh-X.Y.Z.DMG is the file it is asked to write; the
# branch below that moves a partial image to the Trash would then move a file this run did not write.
shopt -s nocaseglob
for other in "$out"/*.dmg; do
    if [ -e "$other" ] || [ -L "$other" ]; then
        fail "$out already holds a disk image (${other##*/})."
    fi
done
shopt -u nocaseglob
mkdir -p "$out" || fail "could not make the folder $out."

# Ejects the blank image if it may still be attached and something is mounted at the mount point ("eject [force]
# device"; "Force will force-unmount the volumes" [man diskutil]), then moves the scratch folder to the Trash; mktemp gave
# it a name that is its own. A folder an image is still attached at stays, with a line that says so. A volume mounted at
# the folder is another device than the scratch folder that holds it; stat -f %d gives, of the format field d, "Device
# upon which file resides (st_dev)." [man stat, macOS 27.3]
scratch=""
attached=0
mounted() {
    local here there
    [ -d "$mount" ] || return 1
    here=$(stat -f %d "$mount" 2> /dev/null) || return 1
    there=$(stat -f %d "$scratch" 2> /dev/null) || return 1
    [ "$here" != "$there" ]
}
tidy() {
    if [ "$attached" -eq 1 ] && mounted; then
        attached=0
        if ! diskutil eject force "$mount" > /dev/null; then
            echo "make-disk-image.sh: the blank disk image is still attached at $mount; $scratch stays." >&2
            scratch=""
        fi
    fi
    if [ -n "$scratch" ] && [ -d "$scratch" ]; then
        mkdir -p "$HOME/.Trash" || true
        mv "$scratch" "$HOME/.Trash/" || true
    fi
    scratch=""
}
# The template is given in full: mktemp -t would use the per-user temporary folder before TMPDIR. man mktemp on macOS:
# with -t the template is "based on the prefix and the _CS_DARWIN_USER_TEMP_DIR configuration variable if available.
# Fallback locations if _CS_DARWIN_USER_TEMP_DIR is not available are TMPDIR, the -p option's tmpdir if set, and /tmp."
# The mount point is an absolute path, as release-checks.sh gives its own.
base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
case "$base" in /*) ;; *) base=$PWD/$base ;; esac
prepared="could not prepare the contents of $name; the failing command's output is above."
scratch=$(mktemp -d "${base%/}/macmosh-disk-image.XXXXXX") || fail "$prepared"
trap tidy EXIT
blank="$scratch/blank.dmg"
mount="$scratch/volume"
mkdir "$mount" || fail "$prepared"

# 1. A blank APFS image named MacMosh: "RAW - RAW read-write format (previously known as UDRW)"; "name creates a
# filesystem with the requested volume name on the image"; "filesystemFormat creates a filesystem in the specified
# format, one of APFS / ExFAT / MS-DOS / None (default: APFS)" [man diskutil, macOS 27.3]; "After image creation an APFS
# volume with specified volume name (default: untitled) will be created on the disk image." [diskutil image create blank
# --help, macOS 27.3] No file-system option is given: macOS 15 has none, and refused `-fs APFS` with "Error: The value
# 'APFS' is invalid for '-f <format>'" and the usage "diskutil image create blank [--encrypt] [--verbose]
# [--stdinpassphrase] [--plist] [--format <format>] --size <size> [--volumeName <volumeName>] <image-path>" (macOS
# 15.8.3, the Disk image pictures run 50721907950). No manual of macOS 15 or 26 at hand says APFS is their default, and no
# run has shown it yet (that macos-26 run still gave -fs APFS; the macos-15 one never attached), so step 2 checks the
# volume, and release-checks.sh image-built checks it again on the finished image. Its size is the app's
# (du -sk: "Display block counts in 1024-byte (1 kiB) blocks." [man du]), a quarter more for the file system's own records
# and the two layout files, and 32 MiB more so that a small app still leaves room for APFS; given in bytes, since "An
# integer without a suffix is taken to mean an exact number of bytes" [man diskutil, SIZES]. The free space is zeros
# that the compression of step 4 takes away: on macOS 27.3 a 40 MiB blank image holding a few small files became a
# 13,824-byte UDZO image (a trial, 18 December 2026).
app_kib=$(du -sk "$app" | sed 's/[^0-9].*//') || fail "$prepared"
size=$(((app_kib + app_kib / 4 + 32768) * 1024))
diskutil image create blank --format RAW --size "$size" --volumeName MacMosh "$blank" ||
    fail "diskutil could not make a blank disk image for $name; its output is above."

# Attached writable and hidden in the scratch folder: "nobrowse can be supplied to hide the mounted volume in the disk
# image from GUI applications (such as Finder)"; "In case mountPoint is supplied, then it will be used as the path to view
# into the volume." [man diskutil, attach] It counts as attached from the call on, so that the exit trap ejects an image an
# attach left mounted when it failed.
attach_blank() {
    attached=1
    diskutil image attach --nobrowse --mountPoint "$mount" "$blank" ||
        fail "diskutil could not attach the blank disk image for $name; its output is above."
}
# Ejected: hdiutil's "detach" is "diskutil eject" (the table in man hdiutil); "The disk's volumes will first be
# unmounted." [man diskutil, eject] A mount point names the disk: "In most cases, a "custom" mount point e.g.
# /your/custom/mountpoint/here is also accepted." [man diskutil, DEVICES] On macOS 27.3 ejecting the mount point released
# the whole image (a trial, 18 December 2026).
eject_blank() {
    diskutil eject "$mount" || fail "diskutil could not eject the blank disk image for $name; its output is above."
    attached=0
}

# 2. The file-system events service kept off the image. On the macos-26 runner it wrote .fseventsd onto the attached
# blank, and the image held it (run 50721907950). Apple's File System Events Programming Guide, "Preventing File System
# Event Storage": "To disable logging on a per-volume basis (for creating a backup volume, for example), you must do the
# following: Create a .fseventsd directory at the top level of the volume. Create an empty no_log file in that
# directory." The guide does not say whether the service reads no_log only when a volume mounts, so the blank is
# attached once to write it, and ejected; the folder may already be there, made by the service. While it is attached,
# its volume is checked: APFS, named MacMosh. On macOS 27.3 diskutil info printed "   Volume Name:               MacMosh"
# and "   File System Personality:   APFS" for it (a trial, 20 December 2026); only those two values are ever printed.
attach_blank
info=$(diskutil info "$mount" 2>&1) || fail "diskutil could not read the volume of the blank disk image for $name."
personality=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*File System Personality:[[:space:]]*//p' | head -n 1)
volume_name=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Volume Name:[[:space:]]*//p' | head -n 1)
if [ "$personality" != APFS ] || [ "$volume_name" != MacMosh ]; then
    fail "the blank disk image for $name is not an APFS volume named MacMosh (File System Personality: $personality; Volume Name: $volume_name)."
fi
mkdir -p "$mount/.fseventsd" || fail "$prepared"
: > "$mount/.fseventsd/no_log" || fail "$prepared"
eject_blank

# 3. Attached again, with no_log there from the start, and filled. The folder itself must not reach the image
# (release-checks.sh image-built refuses it), so it goes into the scratch folder, and so to the Trash, just before the
# eject; with no_log read at the mount, nothing should write it again. Nothing documented promises that, so
# release-checks.sh image-built, which attaches the finished image read-only, is the check that it is gone.
attach_blank
ditto "$app" "$mount/MacMosh.app" || fail "$prepared"
ln -s /Applications "$mount/Applications" || fail "$prepared"
mkdir "$mount/.background" || fail "$prepared"
cp scripts/disk-image/background.tiff "$mount/.background/background.tiff" || fail "$prepared"
cp scripts/disk-image/layout.DS_Store "$mount/.DS_Store" || fail "$prepared"
if [ -e "$mount/.fseventsd" ]; then
    mv "$mount/.fseventsd" "$scratch/fseventsd" || fail "$prepared"
fi
eject_blank

# 4. Converted: "UDZO - UDIF read-only zlib-compressed" [man diskutil, create from], the format the image has always had.
if ! diskutil image create from --format UDZO "$blank" "$out/$name"; then
    # A partial file under the image's name would look like an image to a later stage.
    if [ -e "$out/$name" ]; then
        mkdir -p "$HOME/.Trash" || true
        destination="$HOME/.Trash/$name"
        [ ! -e "$destination" ] || destination="$destination.$$"
        mv "$out/$name" "$destination" || true
    fi
    fail "diskutil could not make $name; its output is above."
fi
tidy
echo "make-disk-image.sh: made $name"
