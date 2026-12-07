#!/bin/bash
# CI only (.github/workflows/disk-image-pictures.yml; issue #246, design section 7.2 item 1). Makes the files that give
# the disk image its look: the window's background picture and Finder's layout of the window. It drives Finder on a
# GitHub runner and attaches disk images: never run it on your own Mac.
#
#   scripts/ci/disk-image-layout.sh <out-folder>
#
# <out-folder> must not hold anything yet. On success it holds exactly:
#   background.png      640 by 400 pixels   (scripts/disk-image/draw-background.swift)
#   background@2x.png   1280 by 800 pixels  (the same drawing at twice the scale)
#   background.tiff     both pictures in one file (tiffutil)
#   layout.DS_Store     the .DS_Store Finder wrote on a disk named MacMosh, which make-disk-image.sh copies into the image
# The agent commits the last two beside the PNGs as scripts/disk-image/background.tiff and layout.DS_Store.
#
# What the window looks like is set in scripts/disk-image/layout-settings.txt, read here with sed and never sourced.
#
# Every step says what it is about to do on a line starting "disk-image-layout: ". A step that fails prints the tool's own
# output first, then "disk-image-layout: FAILED: <what>" and exits 1, so a run that stops says which step and why.
#
# Finder saves its .DS_Store on its own schedule: "since Finder saves its .DS_Store files asynchronously, it is hard to
# guarantee that the changes will actually be saved when you want them to be" [S15]; "Finder may not save the changes to
# the .DS_Store file immediately" [S13]. So the script waits for the file to stop changing, and the next job's pictures
# are the proof that the layout shows.
#
# Exit codes: 0 when all four files were made, 1 for a failure, 2 for a usage error.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
disk_image="$here/../disk-image"
settings="$disk_image/layout-settings.txt"

usage() {
    echo "usage: scripts/ci/disk-image-layout.sh <out-folder>" >&2
    exit 2
}

fail() {
    echo "disk-image-layout: FAILED: $1" >&2
    exit 1
}

step() {
    echo "disk-image-layout: $1"
}

[ "$#" -eq 1 ] && [ -n "$1" ] || usage
out=$1

# One value of the settings file. The file is text: "key=value" lines, never run.
setting() {
    local value
    value=$(sed -n "s/^$1=//p" "$settings") || fail "could not read $settings."
    case "$value" in
        '' | *$'\n'*) fail "$settings has no single line $1=<value>." ;;
    esac
    echo "$value"
}

# A value that must be whole numbers, one or two of them: "128" or "160,200".
number() {
    case "$2" in
        '' | *[!0-9]*) fail "$settings: $1=$2 is not a whole number." ;;
    esac
    echo "$2"
}

pair() {
    local first=${2%%,*}
    local second=${2#*,}
    [ "$second" != "$2" ] || fail "$settings: $1=$2 is not <x>,<y>."
    number "$1" "$first" > /dev/null
    number "$1" "$second" > /dev/null
}

[ -f "$settings" ] || fail "$settings is missing."
icon_size=$(setting icon_size)
content_width=$(setting content_width)
content_height=$(setting content_height)
window_origin=$(setting window_origin)
app_position=$(setting app_position)
applications_position=$(setting applications_position)
number icon_size "$icon_size" > /dev/null
number content_width "$content_width" > /dev/null
number content_height "$content_height" > /dev/null
pair window_origin "$window_origin"
pair app_position "$app_position"
pair applications_position "$applications_position"
origin_x=${window_origin%%,*}
origin_y=${window_origin#*,}
app_x=${app_position%%,*}
app_y=${app_position#*,}
applications_x=${applications_position%%,*}
applications_y=${applications_position#*,}

# What is attached, so that the exit trap can detach it when a step stops.
volume="/Volumes/MacMosh"
writable_attached=""
mount=""
mount_attached=""
work=""
stuck=""

# Detaches what is attached at $1, giving the busy device a few tries: `hdiutil detach` takes a mount point as its
# argument ("As of Mac OS X 10.4, dev_name can also be a mountpoint" [P1]). Prints the tool's own output above any
# failure. $2 is "-force" only in the exit trap ("-force ignore open files on mounted volumes, etc." [S8]).
detach() {
    local attempt=1
    while [ "$attempt" -le 4 ]; do
        if hdiutil detach "$1" ${2:+"$2"}; then
            return 0
        fi
        echo "disk-image-layout: detach of $1 failed (try $attempt of 4)" >&2
        attempt=$((attempt + 1))
        sleep 3
    done
    return 1
}

# Runs when the script ends, however it ends: detaches whatever is still attached, then moves the scratch folders to
# the Trash. A folder whose volume would not detach stays where it is, with a line that says so.
tidy() {
    local status=$?
    trap - EXIT
    if [ -n "$writable_attached" ]; then
        detach "$volume" -force || stuck="$volume"
    fi
    if [ -n "$mount_attached" ]; then
        detach "$mount" -force || stuck="$mount"
    fi
    if [ -n "$stuck" ]; then
        echo "disk-image-layout: could not detach $stuck; it is still attached, and the scratch folders stay." >&2
    else
        mkdir -p "$HOME/.Trash" || true
        for folder in "$work" "$mount"; do
            if [ -n "$folder" ] && [ -d "$folder" ]; then
                mv "$folder" "$HOME/.Trash/${folder##*/}" || true
            fi
        done
    fi
    exit "$status"
}
trap tidy EXIT

[ ! -e "$out" ] || [ -d "$out" ] || fail "$out is not a folder."
if [ -d "$out" ] && [ -n "$(ls -A "$out")" ]; then
    fail "$out already holds files; give an empty folder."
fi
mkdir -p "$out" || fail "could not make the folder $out."
out=$(cd "$out" && pwd)

# The templates are given in full: the mount point must be absolute ("-mountpoint path" [P1]) and mktemp -t would use
# the per-user temporary folder before TMPDIR.
base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
work=$(mktemp -d "${base%/}/macmosh-disk-image-layout.XXXXXX") || fail "could not make a scratch folder under $base."

# 1. The two pictures, drawn by our own program (Ruling 2). `swift <file>` runs it with what a runner has.
step "drawing background.png and background@2x.png with draw-background.swift"
if ! swift "$disk_image/draw-background.swift" "$out"; then
    fail "draw-background.swift did not draw the pictures; its output is above."
fi
[ -s "$out/background.png" ] && [ -s "$out/background@2x.png" ] || fail "draw-background.swift left no background.png and background@2x.png in $out."

# 2. One TIFF holding both. "-cathidpicheck can be used to write an output file conforming to Apple's guidelines for
# resolution independent bitmap images, and will generate warnings if the supplied images do not have the recommended
# size relationship. For best results, ensure that the larger file has a filename of the form <basename>@2x.png." [S11]
# So any line it prints is a failure: a warning means the TIFF is not the pair Finder expects.
step "joining the two pictures into background.tiff with tiffutil -cathidpicheck"
if ! tiffed=$(tiffutil -cathidpicheck "$out/background.png" "$out/background@2x.png" -out "$out/background.tiff" 2>&1); then
    echo "$tiffed" >&2
    fail "tiffutil could not make background.tiff; its output is above."
fi
if [ -n "$tiffed" ]; then
    echo "$tiffed" >&2
    fail "tiffutil printed a warning about the two pictures; its output is above."
fi
[ -s "$out/background.tiff" ] || fail "tiffutil left no background.tiff in $out."

# 3. What the writable disk holds: an empty folder named MacMosh.app (only its name matters to the layout), the link
# named Applications, and the picture in .background. These are the names the release image has (design 4.1.5).
step "making the staging folder: MacMosh.app, Applications, .background/background.tiff"
staging="$work/staging"
mkdir "$staging" "$staging/MacMosh.app" "$staging/.background" || fail "could not make the staging folder in $work."
ln -s /Applications "$staging/Applications" || fail "could not make the Applications link in the staging folder."
cp "$out/background.tiff" "$staging/.background/background.tiff" || fail "could not copy background.tiff into the staging folder."

# 4. "UDRW - UDIF read/write image" [S8]; "-fs filesystem where filesystem is one of several options such as HFS+, HFS+J
# (JHFS+), HFSX, JHFS+X, APFS, ..." [S8]; "-volname volname The newly-created filesystem will be named volname." [S8];
# "-srcfolder source ... Its size will be that of the source data plus some padding for filesystem overhead." [S8]
# The release image is APFS (design 4.1.3), so the layout is made on the same kind of disk it is shown on. The disk's
# name is MacMosh, as the release image's is, because the layout finds the picture through an Alias record that names
# the disk [S14].
image="$work/layout.dmg"
step "making a writable APFS disk image named MacMosh with hdiutil create"
if ! hdiutil create -volname MacMosh -srcfolder "$staging" -fs APFS -format UDRW "$image"; then
    fail "hdiutil could not make the writable image; its output is above."
fi
[ -f "$image" ] || fail "hdiutil create left no $image."

# 5. Attached as Finder will see it. A volume is invisible to Finder only with "-nobrowse" [S8], so it is not given, and
# no -mountpoint: the volume mounts "in /Volumes", where Finder finds a disk by name. "hdiutil defaults to
# -noautoopen" [S8], so no window opens until the script asks for one.
[ ! -e "$volume" ] || fail "$volume already exists; the layout needs the name MacMosh for its own disk."
step "attaching the writable image at $volume, visible to Finder"
if ! attached=$(hdiutil attach -noautoopen "$image" 2>&1); then
    echo "$attached" >&2
    fail "hdiutil could not attach the writable image; its output is above."
fi
echo "$attached"
writable_attached=1
[ -d "$volume" ] || fail "the writable image is attached, but not at $volume."

# 6. Finder sets the window (Finder's scripting dictionary, Finder.sdef [S23]): a disk is a container, whose
# "container window" is a Finder window with "current view" (icon view), "toolbar visible", "statusbar visible",
# "bounds" ("the boundary rectangle for the window"), and "icon view options", which has "icon size" and
# "background picture"; an item's "position" is "the position of the item within its parent window (can only be set
# for an item in a window viewed as icons or buttons)" [S23]. The values come from the settings as arguments to the
# script's run handler ("Any arguments following the script will be passed as a list of strings to the direct
# parameter of the run handler" [man osascript]). The bounds are the origin and the origin plus the content size.
# What Finder does with the numbers is not documented: the next job's pictures show it.
script="$work/layout.applescript"
cat > "$script" << 'APPLESCRIPT'
on run argv
    set iconSize to (item 1 of argv) as integer
    set leftEdge to (item 2 of argv) as integer
    set topEdge to (item 3 of argv) as integer
    set rightEdge to (item 4 of argv) as integer
    set bottomEdge to (item 5 of argv) as integer
    set appX to (item 6 of argv) as integer
    set appY to (item 7 of argv) as integer
    set applicationsX to (item 8 of argv) as integer
    set applicationsY to (item 9 of argv) as integer
    tell application "Finder"
        tell disk "MacMosh"
            open
            set theWindow to container window
            set current view of theWindow to icon view
            set toolbar visible of theWindow to false
            set statusbar visible of theWindow to false
            set bounds of theWindow to {leftEdge, topEdge, rightEdge, bottomEdge}
            set viewOptions to icon view options of theWindow
            set icon size of viewOptions to iconSize
            set background picture of viewOptions to file ".background:background.tiff"
            set position of item "MacMosh.app" of theWindow to {appX, appY}
            set position of item "Applications" of theWindow to {applicationsX, applicationsY}
            close theWindow
        end tell
    end tell
end run
APPLESCRIPT
step "telling Finder to lay out the window of the disk MacMosh with osascript"
if ! told=$(osascript "$script" "$icon_size" "$origin_x" "$origin_y" "$((origin_x + content_width))" "$((origin_y + content_height))" \
    "$app_x" "$app_y" "$applications_x" "$applications_y" 2>&1); then
    echo "$told" >&2
    fail "Finder could not be driven: osascript's own words are above."
fi
[ -z "$told" ] || echo "$told"

# 7. Wait for Finder to save the layout [S13][S15]: the .DS_Store must exist, and have the same size on two reads five
# seconds apart. Reads are five seconds apart for at most sixty seconds.
step "waiting for Finder to save .DS_Store (the same size on two reads 5 seconds apart, at most 60 seconds)"
previous=""
waited=0
saved=""
while [ "$waited" -le 60 ]; do
    if [ -f "$volume/.DS_Store" ]; then
        size=$(stat -f %z "$volume/.DS_Store") || fail "could not read the size of $volume/.DS_Store."
        if [ "$size" -gt 0 ] && [ "$size" = "$previous" ]; then
            saved=$size
            break
        fi
        previous=$size
    fi
    sleep 5
    waited=$((waited + 5))
done
[ -n "$saved" ] || fail "Finder did not save a .DS_Store that stayed the same size within 60 seconds (last size: ${previous:-none})."
step ".DS_Store is $saved bytes after about $waited seconds"

# 8. Detach, so that nothing of Finder's is still unwritten, then attach again read-only at a folder of our own, so
# the file that is copied out is the one on the disk. "-readonly force the resulting device to be read-only" [S8];
# "-nobrowse render any volumes invisible in applications such as the macOS Finder" [S8], so Finder cannot touch it.
step "detaching the writable image"
detach "$volume" || fail "could not detach $volume; it is still attached."
writable_attached=""
mount=$(mktemp -d "${base%/}/macmosh-image-mount.XXXXXX") || fail "could not make a folder to attach the image at."
step "attaching the image again, read-only, at $mount"
if ! attached=$(hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image" 2>&1); then
    echo "$attached" >&2
    fail "hdiutil could not attach the image read-only; its output is above."
fi
echo "$attached"
mount_attached=1

step "copying .DS_Store out as layout.DS_Store"
[ -f "$mount/.DS_Store" ] || fail "the image holds no .DS_Store: Finder did not save the layout."
[ -s "$mount/.DS_Store" ] || fail "the image's .DS_Store is empty."
cp "$mount/.DS_Store" "$out/layout.DS_Store" || fail "could not copy .DS_Store to $out/layout.DS_Store."
[ -s "$out/layout.DS_Store" ] || fail "$out/layout.DS_Store is empty."

step "detaching the read-only image"
detach "$mount" || fail "could not detach $mount; it is still attached."
mount_attached=""

# The four files, and nothing else.
count=0
for file in background.png background@2x.png background.tiff layout.DS_Store; do
    [ -s "$out/$file" ] || fail "$out has no $file."
done
for entry in "$out"/* "$out"/.[!.]*; do
    if [ -e "$entry" ] || [ -L "$entry" ]; then
        count=$((count + 1))
    fi
done
[ "$count" -eq 4 ] || fail "$out holds $count entries instead of exactly background.png, background@2x.png, background.tiff and layout.DS_Store."
step "made background.png, background@2x.png, background.tiff and layout.DS_Store in $out"
