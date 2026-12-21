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
# Every step says what it is about to do on a line starting "disk-image-layout: ". Every call that can wait on Finder, on
# a mount or on the screen has a time limit, and says so; `diskutil eject` has four tries instead of a limit, and
# sw_vers, stat, cp and ls have none. A step that fails prints the tool's own output first, then "disk-image-layout:
# FAILED: <what>" and exits 1, so a run that stops says which step and why. A call that hangs ends as such a failure
# line, not as the workflow's kill.
#
# Finder saves its .DS_Store on its own schedule: "since Finder saves its .DS_Store files asynchronously, it is hard to
# guarantee that the changes will actually be saved when you want them to be" [S15]; "Finder may not save the changes to
# the .DS_Store file immediately" [S13]. So the script waits for the file to stop changing, and the next job's pictures
# are the proof that the layout shows.
#
# The Finder steps (the properties, the order, the pause for the disk) follow create-dmg's published Finder script
# [S25]: it is the source for which forms Finder accepts and in which order; nothing of create-dmg is installed or run.
# Finder's dictionary [S23] names the properties and not the order.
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

# lim <seconds> <command...>: the command, stopped by SIGALRM after that many seconds (as scripts/ci/icon-pictures.sh).
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed"' "$@"; }

[ "$#" -eq 1 ] && [ -n "$1" ] || usage
out=$1

step "macOS $(sw_vers -productVersion)"

# The disk made below is named MacMosh and mounts at /Volumes/MacMosh. Checked first, before anything is drawn or made;
# and again just before the attach.
volume="/Volumes/MacMosh"
[ ! -e "$volume" ] || fail "$volume already exists; the layout needs the name MacMosh for its own disk."

# One value of the settings file. The file is text: "key=value" lines, never run.
setting() {
    local value
    value=$(sed -n "s/^$1=//p" "$settings") || fail "could not read $settings."
    case "$value" in
        '' | *$'\n'*) fail "$settings has no single line $1=<value>." ;;
    esac
    echo "$value"
}

# A value that must be whole numbers, one or two of them: "128" or "160,200". A leading zero is refused, so that no
# later arithmetic reads it as octal.
number() {
    case "$2" in
        '' | *[!0-9]*) fail "$settings: $1=$2 is not a whole number." ;;
        0?*) fail "$settings: $1=$2 has a leading zero." ;;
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
writable_attached=""
mount=""
mount_attached=""
work=""
stuck=""

# Ejects what is attached at $1, giving the busy device a few tries. The disk images are made and attached with
# `diskutil image`, not the deprecated hdiutil (issue #276): "In macOS 27.0, hdiutil is deprecated. Use diskutil image
# instead for all disk image operations." [man hdiutil] hdiutil's "detach" is "diskutil eject" (the table in man
# hdiutil), which takes a mount point: "In most cases, a "custom" mount point e.g. /your/custom/mountpoint/here is also
# accepted." [man diskutil, DEVICES] Prints the tool's own output above any failure. $2 is "force" only in the exit trap
# ("eject [force] device"; "Force will force-unmount the volumes" [man diskutil]). Its own tries are its limit.
detach() {
    local attempt=1
    while [ "$attempt" -le 4 ]; do
        if diskutil eject ${2:+"$2"} "$1"; then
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
        detach "$volume" force || stuck="$volume"
    fi
    if [ -n "$mount_attached" ]; then
        detach "$mount" force || stuck="$mount"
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

# The templates are given in full: a mount point is given as an absolute path, and mktemp -t would use the per-user
# temporary folder before TMPDIR.
base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
work=$(mktemp -d "${base%/}/macmosh-disk-image-layout.XXXXXX") || fail "could not make a scratch folder under $base."

# 1. The two pictures, drawn by our own program (Ruling 2). `swift <file>` runs it with what a runner has; the first run
# compiles it, so its limit is the longest.
step "drawing background.png and background@2x.png with draw-background.swift (limit 300 seconds)"
if ! lim 300 swift "$disk_image/draw-background.swift" "$out"; then
    fail "draw-background.swift did not draw the pictures, or ran past its 300 seconds; its output is above."
fi
[ -s "$out/background.png" ] && [ -s "$out/background@2x.png" ] || fail "draw-background.swift left no background.png and background@2x.png in $out."

# 2. One TIFF holding both. "-cathidpicheck can be used to write an output file conforming to Apple's guidelines for
# resolution independent bitmap images, and will generate warnings if the supplied images do not have the recommended
# size relationship. For best results, ensure that the larger file has a filename of the form <basename>@2x.png." [S11]
# The manual gives no wording for a warning. GitHub's run of 7 December 2026 (macOS 15.8.2) printed, with exit status 0,
# the one line "2 images written to <the -out path>." So exactly that line, built from the path the call writes to,
# passes; any other line, any further line and no line at all fail, with tiffutil's output shown, because a warning would
# mean the TIFF is not the pair Finder expects.
step "joining the two pictures into background.tiff with tiffutil -cathidpicheck (limit 60 seconds)"
if ! tiffed=$(lim 60 tiffutil -cathidpicheck "$out/background.png" "$out/background@2x.png" -out "$out/background.tiff" 2>&1); then
    echo "$tiffed" >&2
    fail "tiffutil could not make background.tiff, or ran past its 60 seconds; its output is above."
fi
expected_line="2 images written to $out/background.tiff."
if [ "$tiffed" != "$expected_line" ]; then
    echo "$tiffed" >&2
    fail "tiffutil printed something other than its line on success (\"2 images written to …\"); its output is above."
fi
step "tiffutil: $tiffed"
[ -s "$out/background.tiff" ] || fail "tiffutil left no background.tiff in $out."

# 3. What the writable disk holds: an empty folder named MacMosh.app, the link named Applications, and the picture in
# .background: the names the release image has (design 4.1.5). The layout is made for an item of that name; no source
# says whether Finder keys a position on anything else, so the stand-in is a folder and nothing more.
step "making the staging folder: MacMosh.app, Applications, .background/background.tiff"
staging="$work/staging"
mkdir "$staging" "$staging/MacMosh.app" "$staging/.background" || fail "could not make the staging folder in $work."
ln -s /Applications "$staging/Applications" || fail "could not make the Applications link in the staging folder."
cp "$out/background.tiff" "$staging/.background/background.tiff" || fail "could not copy background.tiff into the staging folder."

# 4. A blank writable APFS image named MacMosh, then filled while attached hidden, and ejected. "RAW - RAW read-write
# format (previously known as UDRW)"; "name creates a filesystem with the requested volume name on the image";
# "filesystemFormat creates a filesystem in the specified format, one of APFS / ExFAT / MS-DOS / None (default: APFS)"
# [man diskutil, macOS 27.3]. No file-system option is given: macOS 15's diskutil image create blank has none, and
# refused `-fs APFS` (macOS 15.8.3, the Disk image pictures run 50721907950; make-disk-image.sh step 1). 64 MiB holds
# the picture and an empty folder with room to spare. "nobrowse can be supplied to hide the mounted volume in the disk
# image from GUI applications (such as Finder)" [man diskutil, attach], so
# Finder first sees the disk in step 5, already holding what it holds, as it did when hdiutil made the image from the
# staging folder. "ditto src_directory dst_directory copies the contents of src_directory into dst_directory" [man ditto].
# The release image is APFS (design 4.1.3), so the layout is made on the same kind of disk it is shown on. The layout
# finds the picture through an Alias record, of which "The format of this structure is not documented" [S14], and whether
# Finder finds the picture on another disk of the same name is not known (design section 8, risk 1); so the disk's name
# is kept the same as the release image's, MacMosh.
image="$work/layout.dmg"
step "making a blank writable APFS disk image named MacMosh with diskutil image create blank (limit 120 seconds)"
if ! lim 120 diskutil image create blank --format RAW --size 64MiB --volumeName MacMosh "$image"; then
    fail "diskutil could not make the writable image, or ran past its 120 seconds; its output is above."
fi
[ -f "$image" ] || fail "diskutil image create blank left no $image."
mount=$(mktemp -d "${base%/}/macmosh-image-mount.XXXXXX") || fail "could not make a folder to attach the image at."
step "attaching it hidden at $mount and copying the staging folder in (limit 120 seconds)"
if ! attached=$(lim 120 diskutil image attach --nobrowse --mountPoint "$mount" "$image" 2>&1); then
    echo "$attached" >&2
    fail "diskutil could not attach the blank image, or ran past its 120 seconds; its output is above."
fi
echo "$attached"
mount_attached=1
ditto "$staging" "$mount" || fail "could not copy the staging folder into the image."
detach "$mount" || fail "could not eject $mount; it is still attached."
mount_attached=""

# 5. Attached for Finder, without --nobrowse, because the design's job attaches the disk "visible to Finder" at
# /Volumes/MacMosh. ([S25] attaches with -nobrowse and still addresses the disk in Finder, so hiding does not keep a disk
# from Finder's scripting.) No --mountPoint, so the volume mounts where macOS mounts a volume of that name; the check
# below stops when that is not $volume. [S25] names the disk by the last part of its mount point; ours is
# /Volumes/MacMosh with the volume name MacMosh, so both readings give the name MacMosh. The manual names no counterpart
# of hdiutil's -noautoopen among attach's options [man diskutil]; if Finder opens a window on its own, it is the window
# step 7 sets.
[ ! -e "$volume" ] || fail "$volume already exists; the layout needs the name MacMosh for its own disk."
step "attaching the writable image at $volume, visible to Finder (limit 120 seconds)"
if ! attached=$(lim 120 diskutil image attach "$image" 2>&1); then
    echo "$attached" >&2
    fail "diskutil could not attach the writable image, or ran past its 120 seconds; its output is above."
fi
echo "$attached"
writable_attached=1
[ -d "$volume" ] || fail "the writable image is attached, but not at $volume."

# 6. Wait until Finder knows the disk. Finder learns of a new volume on its own; [S25] pauses 5 seconds before its Finder
# script "to workaround occasional "Can’t get disk" (-1728) issues". Here the script asks Finder `exists disk "MacMosh"`
# ("Verify if an object exists" [S23]) once a second, for at most 30 seconds. If osascript itself fails, stop at once:
# this is the first place a runner that refuses Finder scripting shows itself, and it is not retried.
step "waiting for Finder to know the disk MacMosh (osascript, at most 30 seconds, limit 20 seconds a call)"
started=$SECONDS
known=""
while :; do
    if ! answer=$(lim 20 osascript -e 'tell application "Finder" to exists disk "MacMosh"' 2>&1); then
        echo "$answer" >&2
        fail "Finder could not be driven: osascript's own words are above."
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
    fail "Finder does not see a disk named MacMosh 30 seconds after it was attached."
fi
step "Finder knows the disk after $((SECONDS - started)) seconds"

# 7. Finder sets the window. The properties are Finder's dictionary [S23], the forms and their order are create-dmg's
# Finder script [S25]. A disk is a container with the element item, and its "container window" (typed only as a
# specifier, "the container window for this folder" [S23]) is addressed as [S25] does, in `tell container window`;
# positions are set on the disk's own items, not through the window. In that block: "current view" icon view, "toolbar
# visible" and "statusbar visible" false, and the bounds. Then "icon view options": "icon size", and "arrangement" ("the
# property by which to keep icons arranged" [S23]) set to not arranged before any position, as [S25] does, then the
# "background picture" as `file ".background:background.tiff"` and each item's "position" ("the position of the item
# within its parent window (can only be set for an item in a window viewed as icons or buttons)" [S23]). After the
# positions [S25] closes and opens the window and makes it 10 points smaller and sets it back, under the comment
# "Force saving of the size"; this script does the same, with [S25]'s delay of 1 second each time. [S25]'s further delay
# of 3 seconds is not taken: the wait for .DS_Store below follows. Nothing waits between `open` and the first setting,
# because [S25] has nothing there; and no `update`, which no source says saves .DS_Store.
#
# The bounds are the origin and the origin plus the content size. `bounds` is the whole window ("the boundary rectangle
# for the window" [S23]; create-dmg's help calls the same numbers the "size of the folder window" [S25]); the design's 640
# by 400 is the content area. The difference is the title bar, whose height no source gives, so no allowance is made:
# the read-back printed below and the pictures settle it at Gate G2.
#
# After the last setting, and before the final close, the script reads back what Finder holds and returns it, one
# "name: value" line each. Each read is in its own `try`, so a value Finder will not give becomes a line saying so and the
# layout still finishes. The values come from the settings, as arguments to the run handler ("Any arguments following the
# script will be passed as a list of strings to the direct parameter of the run handler" [man osascript]).
script="$work/layout.applescript"
cat > "$script" << 'APPLESCRIPT'
on listText(theList)
    set savedDelimiters to AppleScript's text item delimiters
    set AppleScript's text item delimiters to ", "
    set joined to (theList as text)
    set AppleScript's text item delimiters to savedDelimiters
    return joined
end listText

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
    set readBack to ""
    tell application "Finder"
        tell disk "MacMosh"
            open
            tell container window
                set current view to icon view
                set toolbar visible to false
                set statusbar visible to false
                set the bounds to {leftEdge, topEdge, rightEdge, bottomEdge}
            end tell
            set viewOptions to the icon view options of container window
            tell viewOptions
                set icon size to iconSize
                set arrangement to not arranged
            end tell
            set background picture of viewOptions to file ".background:background.tiff"
            set position of item "MacMosh.app" to {appX, appY}
            set position of item "Applications" to {applicationsX, applicationsY}
            close
            open
            -- Force saving of the size
            delay 1
            tell container window
                set the bounds to {leftEdge, topEdge, rightEdge - 10, bottomEdge - 10}
            end tell
            delay 1
            tell container window
                set the bounds to {leftEdge, topEdge, rightEdge, bottomEdge}
            end tell
            -- What Finder holds now
            try
                set theBounds to the bounds of container window
                set readBack to readBack & "bounds: " & my listText(theBounds) & linefeed
            on error errorText
                set readBack to readBack & "bounds: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theSpot to the position of item "MacMosh.app"
                set readBack to readBack & "position of MacMosh.app: " & my listText(theSpot) & linefeed
            on error errorText
                set readBack to readBack & "position of MacMosh.app: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theSpot to the position of item "Applications"
                set readBack to readBack & "position of Applications: " & my listText(theSpot) & linefeed
            on error errorText
                set readBack to readBack & "position of Applications: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theSize to the icon size of viewOptions
                set readBack to readBack & "icon size: " & (theSize as text) & linefeed
            on error errorText
                set readBack to readBack & "icon size: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theArrangement to the arrangement of viewOptions
                set readBack to readBack & "arrangement: " & (theArrangement as text) & linefeed
            on error errorText
                set readBack to readBack & "arrangement: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theView to the current view of container window
                set readBack to readBack & "current view: " & (theView as text) & linefeed
            on error errorText
                set readBack to readBack & "current view: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theToolbar to the toolbar visible of container window
                set readBack to readBack & "toolbar visible: " & (theToolbar as text) & linefeed
            on error errorText
                set readBack to readBack & "toolbar visible: could not read (" & errorText & ")" & linefeed
            end try
            try
                set theStatusbar to the statusbar visible of container window
                set readBack to readBack & "statusbar visible: " & (theStatusbar as text) & linefeed
            on error errorText
                set readBack to readBack & "statusbar visible: could not read (" & errorText & ")" & linefeed
            end try
            close
        end tell
    end tell
    return readBack
end run
APPLESCRIPT
step "telling Finder to lay out the window of the disk MacMosh with osascript (limit 120 seconds)"
if ! told=$(lim 120 osascript "$script" "$icon_size" "$origin_x" "$origin_y" "$((origin_x + content_width))" "$((origin_y + content_height))" \
    "$app_x" "$app_y" "$applications_x" "$applications_y" 2>&1); then
    echo "$told" >&2
    fail "Finder could not be driven: osascript's own words are above."
fi
step "what Finder reports after the layout:"
echo "$told"

# 8. Wait for Finder to save the layout [S13][S15]: the .DS_Store must exist, and have the same size on two reads five
# seconds apart. Reads are five seconds apart for at most sixty seconds, and the script does not sleep after the last.
step "waiting for Finder to save .DS_Store (the same size on two reads 5 seconds apart, at most 60 seconds)"
previous=""
waited=0
saved=""
size=""
while :; do
    if [ -f "$volume/.DS_Store" ]; then
        size=$(stat -f %z "$volume/.DS_Store") || fail "could not read the size of $volume/.DS_Store."
        if [ "$size" -gt 0 ] && [ "$size" = "$previous" ]; then
            saved=$size
            break
        fi
        previous=$size
    fi
    [ "$waited" -lt 60 ] || break
    sleep 5
    waited=$((waited + 5))
done
if [ -z "$saved" ]; then
    ls -la "$volume" >&2
    fail "Finder did not save a .DS_Store that stayed the same size within 60 seconds (last size: ${previous:-none})."
fi
step ".DS_Store is $saved bytes after about $waited seconds"

# 9. Eject, then attach again read-only at the folder of step 4, so the file that is copied out is the one on the disk.
# Ejecting first is an assumption no source states: that Finder has then written everything it holds. "If readOnly is
# specified, then the disk image is attached read-only"; "nobrowse can be supplied to hide the mounted volume in the disk
# image from GUI applications (such as Finder)" [man diskutil, attach].
step "ejecting the writable image"
detach "$volume" || fail "could not eject $volume; it is still attached."
writable_attached=""
step "attaching the image again, read-only, at $mount (limit 120 seconds)"
if ! attached=$(lim 120 diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$image" 2>&1); then
    echo "$attached" >&2
    fail "diskutil could not attach the image read-only, or ran past its 120 seconds; its output is above."
fi
echo "$attached"
mount_attached=1

step "copying .DS_Store out as layout.DS_Store"
if [ ! -f "$mount/.DS_Store" ]; then
    ls -la "$mount" >&2
    fail "the image holds no .DS_Store: Finder did not save the layout."
fi
if [ ! -s "$mount/.DS_Store" ]; then
    ls -la "$mount" >&2
    fail "the image's .DS_Store is empty."
fi
cp "$mount/.DS_Store" "$out/layout.DS_Store" || fail "could not copy .DS_Store to $out/layout.DS_Store."
[ -s "$out/layout.DS_Store" ] || fail "$out/layout.DS_Store is empty."

step "ejecting the read-only image"
detach "$mount" || fail "could not eject $mount; it is still attached."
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
