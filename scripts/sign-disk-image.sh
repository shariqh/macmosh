#!/bin/bash
# Signs the disk image people download, with the Developer ID certificate (issue #246; design section 4.2).
#
#   scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>
#       signs the image with a secure timestamp, looking for the identity only in that keychain file. The identity is
#       the certificate's SHA-1 (40 hexadecimal digits), as the release's Sign stage gives it from
#       scripts/import-signing.sh. The signature carries the identifier CFBundleIdentifier of App/Info.plist followed
#       by ".dmg", so the image names the app it holds and the checks (scripts/release-checks.sh) can read it back.
#
# There is no ad hoc form: an image the release publishes is always signed with the certificate. The release's Sign
# stage calls it, after scripts/make-disk-image.sh and before the signing key goes. It never verifies (the image-signed
# check does), and it never prints the identity: its one line of output names the image and says "Developer ID".
#
# Exit codes: 0 when the image is signed, 1 for a refusal or a failed codesign, 2 for a usage error.
set -euo pipefail

usage() {
    echo "usage: scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>" >&2
    exit 2
}

fail() {
    echo "sign-disk-image.sh: FAILED: $1" >&2
    exit 1
}

image=""
identity=""
keychain=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --image | --identity | --keychain)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --image) image=$2 ;;
                --identity) identity=$2 ;;
                --keychain) keychain=$2 ;;
            esac
            shift
            ;;
        *) usage ;;
    esac
    shift
done
[ -n "$image" ] && [ -n "$identity" ] && [ -n "$keychain" ] || usage

name=${image##*/}

[ -f "$image" ] || fail "$image does not exist."
[ -f "$keychain" ] || fail "the keychain $keychain does not exist."
if ! grep -Eq '^[0-9A-Fa-f]{40}$' <<< "$identity"; then
    fail "the identity is the certificate's SHA-1 (40 hexadecimal digits)."
fi
bundle=$(plutil -extract CFBundleIdentifier raw -o - App/Info.plist 2> /dev/null) || bundle=""
[ -n "$bundle" ] || fail "could not read CFBundleIdentifier from App/Info.plist."

codesign --force --timestamp --keychain "$keychain" --sign "$identity" -i "$bundle.dmg" "$image" \
    || fail "codesign could not sign $name; its output is above."
echo "sign-disk-image.sh: signed $name (Developer ID)"
