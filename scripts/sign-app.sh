#!/bin/bash
# Signs MacMosh.app: the command in Contents/Helpers/macmosh first, then the app around it (issue #36).
#
#   scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> --adhoc
#       signs ad hoc, as scripts/build-app.sh does for a build without a certificate
#   scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> --identity <name or SHA-1> [--keychain <file>]
#       signs with the Developer ID certificate and a secure timestamp. With --keychain, codesign looks for the
#       identity only in that keychain file, and the identity must be the certificate's SHA-1 (40 hexadecimal
#       digits), as the release's Sign stage gives it from scripts/import-signing.sh.
#
# scripts/build-app.sh and the release's Sign stage both call it. It never verifies (build-app.sh's own
# codesign --verify and scripts/release-checks.sh signed do), and it never prints the identity: its one line of
# output says only "ad hoc" or "Developer ID".
#
# Exit codes: 0 when both are signed, 1 for a refusal or a failed codesign, 2 for a usage error.
set -euo pipefail

usage() {
    echo "usage: scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> (--adhoc | --identity <name or SHA-1> [--keychain <file>])" >&2
    exit 2
}

fail() {
    echo "sign-app.sh: FAILED: $1" >&2
    exit 1
}

app=""
entitlements=""
adhoc=0
identity=""
identity_given=0
keychain=""
keychain_given=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --app | --entitlements | --identity | --keychain)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --app) app=$2 ;;
                --entitlements) entitlements=$2 ;;
                --identity)
                    identity=$2
                    identity_given=1
                    ;;
                --keychain)
                    keychain=$2
                    keychain_given=1
                    ;;
            esac
            shift
            ;;
        --adhoc) adhoc=1 ;;
        *) usage ;;
    esac
    shift
done
if [ -z "$app" ] || [ -z "$entitlements" ] || [ "$adhoc" -eq "$identity_given" ]; then
    usage
fi
if [ "$adhoc" -eq 1 ] && [ "$keychain_given" -eq 1 ]; then
    usage
fi

if [ ! -f "$app/Contents/Helpers/macmosh" ]; then
    fail "$app has no Contents/Helpers/macmosh."
fi
if [ ! -f "$entitlements" ]; then
    fail "$entitlements does not exist."
fi
if [ "$keychain_given" -eq 1 ]; then
    if [ ! -f "$keychain" ]; then
        fail "the keychain $keychain does not exist."
    fi
    if ! printf '%s\n' "$identity" | grep -Eq '^[0-9A-Fa-f]{40}$'; then
        fail "with --keychain the identity is the certificate's SHA-1 (40 hexadecimal digits)."
    fi
fi

if [ "$adhoc" -eq 1 ]; then
    sign=(codesign --force --options runtime --entitlements "$entitlements" --sign -)
    how="ad hoc"
elif [ "$keychain_given" -eq 1 ]; then
    sign=(codesign --force --options runtime --timestamp --entitlements "$entitlements" --keychain "$keychain"
          --sign "$identity")
    how="Developer ID"
else
    sign=(codesign --force --options runtime --timestamp --entitlements "$entitlements" --sign "$identity")
    how="Developer ID"
fi
"${sign[@]}" "$app/Contents/Helpers/macmosh" || fail "codesign could not sign Contents/Helpers/macmosh; its output is above."
"${sign[@]}" "$app" || fail "codesign could not sign MacMosh.app; its output is above."
echo "sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app ($how)"
