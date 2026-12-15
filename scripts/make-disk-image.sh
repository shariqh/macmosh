#!/bin/bash
# Makes the disk image people download, from the signed app (issue #246; design section 4.2).
#
#   scripts/make-disk-image.sh --app <MacMosh.app> --version <X.Y.Z> --out <folder>
#       puts a copy of the app, a link named Applications to /Applications, the committed background picture and the
#       committed window layout (scripts/disk-image/) into a staging folder, and makes <folder>/MacMosh-<X.Y.Z>.dmg
#       from it with hdiutil
#
# It verifies nothing and attaches nothing: those are checks (scripts/release-checks.sh), which run after the signing
# key is gone. It refuses an --out folder that already holds a disk image, so no stage passes on a second one. Every
# file in the staging folder is the user's own, because hdiutil prompts when it meets one that is not [S8], and nobody
# answers a prompt on a runner. The staging folder goes to the Trash at the end, and a partial image after a failure.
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
# Never overwrite, and never leave two images for a later stage to choose from, whatever the case of the ending. On a
# disk that ignores case MacMosh-X.Y.Z.DMG is the file hdiutil create is asked to write, and "The default is not to
# overwrite existing files." [P1]; the branch below that moves a partial image to the Trash would then move a file this
# run did not write.
shopt -s nocaseglob
for other in "$out"/*.dmg; do
    if [ -e "$other" ] || [ -L "$other" ]; then
        fail "$out already holds a disk image (${other##*/})."
    fi
done
shopt -u nocaseglob
mkdir -p "$out" || fail "could not make the folder $out."

# Moves the staging folder to the Trash; mktemp gave it a name that is its own.
staging=""
tidy() {
    if [ -n "$staging" ] && [ -d "$staging" ]; then
        mkdir -p "$HOME/.Trash" || true
        mv "$staging" "$HOME/.Trash/" || true
    fi
    staging=""
}
# The template is given in full: mktemp -t would use the per-user temporary folder before TMPDIR. man mktemp on macOS:
# with -t the template is "based on the prefix and the _CS_DARWIN_USER_TEMP_DIR configuration variable if available.
# Fallback locations if _CS_DARWIN_USER_TEMP_DIR is not available are TMPDIR, the -p option's tmpdir if set, and /tmp."
base=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
prepared="could not prepare the contents of $name; the failing command's output is above."
staging=$(mktemp -d "${base%/}/macmosh-disk-image.XXXXXX") || fail "$prepared"
trap tidy EXIT

ditto "$app" "$staging/MacMosh.app" || fail "$prepared"
ln -s /Applications "$staging/Applications" || fail "$prepared"
mkdir "$staging/.background" || fail "$prepared"
cp scripts/disk-image/background.tiff "$staging/.background/background.tiff" || fail "$prepared"
cp scripts/disk-image/layout.DS_Store "$staging/.DS_Store" || fail "$prepared"

if ! hdiutil create -volname MacMosh -srcfolder "$staging" -fs APFS -format UDZO "$out/$name"; then
    # A partial file under the image's name would look like an image to a later stage.
    if [ -e "$out/$name" ]; then
        mkdir -p "$HOME/.Trash" || true
        destination="$HOME/.Trash/$name"
        [ ! -e "$destination" ] || destination="$destination.$$"
        mv "$out/$name" "$destination" || true
    fi
    fail "hdiutil could not make $name; its output is above."
fi
tidy
echo "make-disk-image.sh: made $name"
