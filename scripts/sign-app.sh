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
# output says only "ad hoc" or "Developer ID". With a certificate, nothing codesign writes is printed, on success or on
# failure: a failure prints fixed phrases and the exit status. Ad hoc, codesign's output is shown as it comes.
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
    if ! grep -Eq '^[0-9A-Fa-f]{40}$' <<<"$identity"; then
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
# With a certificate, nothing codesign writes is printed (issue #264): its words can name the certificate, and the
# release's log is public. The tool's own strings (`strings` on the codesign program, macOS 27.3, read on 7 December
# 2026) hold `%s: ambiguous (matches "%s" and "%s" in %s)`, `%s: ambiguous (matches "%s" in %s and "%s" in %s)` and
# `Using identity "%s"`. When codesign fails, only the phrases of this list that its output holds are printed, in the
# list's order, never a part of its line. It is the list of scripts/sign-disk-image.sh, whose comment says which
# phrases have a source. Ad hoc signing uses no certificate, so there codesign's output stays in view for a local build that fails.
phrases=(
    "no identity found"
    "ambiguous (matches"
    "this identity cannot be used for signing code"
    "is already signed"
    "check your system clock"
    "errSecInternalComponent"
    "The timestamp service is not available"
)
sign_one() {
    local path=$1 name=$2 said status=0 shown=0 phrase
    if [ "$adhoc" -eq 1 ]; then
        "${sign[@]}" "$path" || fail "codesign could not sign $name; its output is above."
        return 0
    fi
    said=$("${sign[@]}" "$path" 2>&1) || status=$?
    if [ "$status" -ne 0 ]; then
        [ -z "$said" ] || shown=$(printf '%s\n' "$said" | wc -l)
        for phrase in "${phrases[@]}"; do
            if [[ $said == *"$phrase"* ]]; then
                echo "sign-app.sh: codesign said: $phrase" >&2
            fi
        done
        fail "codesign could not sign $name (exit $status, $((shown)) line(s) of output not shown: they can name the certificate)."
    fi
}
sign_one "$app/Contents/Helpers/macmosh" "Contents/Helpers/macmosh"
sign_one "$app" "MacMosh.app"
echo "sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app ($how)"
