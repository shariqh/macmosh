#!/bin/bash
# Has Apple notarize MacMosh, and staples the ticket to the app (issue #36; the release's Notarize job).
#
#   scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>
#
# It decodes the App Store Connect team key into a private file under RUNNER_TEMP, removed when the script ends
# whatever happened; sends the zip with xcrun notarytool and waits up to 30 minutes; requires Apple's answer to be
# Accepted; downloads Apple's log, checks it is for this submission and this zip, and lists its issues; then staples
# the ticket to the app and validates it, trying again after a passing network fault as Agent Inbox's release does
# (15, 30, 60 and 120 seconds, five tries). Last it writes <out>/notary-receipt.json.
#
# It reads, from the step's environment (names only):
#   APPLE_NOTARY_PRIVATE_KEY_BASE64   the team key's .p8 file in base64 (a secret)
#   APPLE_NOTARY_KEY_ID               the team key's ID (a variable)
#   APPLE_NOTARY_ISSUER_ID            the team key's issuer (a variable)
# The key's value is read only by printf (a builtin) into base64 -d, so it never stands on a command line. The key
# file is named AuthKey_<key ID>.p8, the name Agent Inbox's working releases use (whether notarytool accepts another
# name is not found); its path is never printed. When notarytool cannot send the zip, what it said is printed with
# the key ID's and the issuer's values replaced by their names. Everything else Apple answers stays in <out>, which
# is never uploaded.
#
# The rm -f line removes the decoded key file. It is removed, not moved to a Trash folder, because a key file moved
# elsewhere on the runner would stay readable for the rest of the job (plan open point 4).
#
# Exit codes: 0 when the app is notarized, stapled and validated, 1 for a refusal or a failure, 2 for a usage error.
set -euo pipefail
set +o xtrace # a trace the step inherits (SHELLOPTS, BASH_ENV, or bash started with -x) would print the key

usage() {
    echo "usage: scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>" >&2
    exit 2
}

fail() {
    echo "notarize.sh: FAILED: $1" >&2
    exit 1
}

zip=""
app=""
out=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --zip | --app | --out)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --zip) zip=$2 ;;
                --app) app=$2 ;;
                --out) out=$2 ;;
            esac
            shift
            ;;
        *) usage ;;
    esac
    shift
done
if [ -z "$zip" ] || [ -z "$app" ] || [ -z "$out" ]; then
    usage
fi

for name in APPLE_NOTARY_PRIVATE_KEY_BASE64 APPLE_NOTARY_KEY_ID APPLE_NOTARY_ISSUER_ID; do
    [ -n "${!name:-}" ] || fail "$name is empty; set it in the macos-release environment."
done
[ -f "$zip" ] || fail "$zip does not exist."
[ -d "$app" ] || fail "$app does not exist."
zip_name=${zip##*/}

umask 077
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/macmosh-notary.XXXXXXXX")
key="$work/AuthKey_$APPLE_NOTARY_KEY_ID.p8"
remove_key() {
    rm -f -- "$key"
    rmdir "$work" 2> /dev/null || true
}
trap remove_key EXIT
if ! printf '%s' "$APPLE_NOTARY_PRIVATE_KEY_BASE64" | base64 -d > "$key" 2> /dev/null ||
    [ "$(base64 -i "$key")" != "$APPLE_NOTARY_PRIVATE_KEY_BASE64" ]; then
    fail "APPLE_NOTARY_PRIVATE_KEY_BASE64 is not one unbroken base64 text, so it was not decoded."
fi
mkdir -p "$out"

# masked <file>: each line, with the key ID's and the issuer's values replaced by their names.
masked() {
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line//"$APPLE_NOTARY_KEY_ID"/APPLE_NOTARY_KEY_ID}
        line=${line//"$APPLE_NOTARY_ISSUER_ID"/APPLE_NOTARY_ISSUER_ID}
        echo "notarize.sh: notarytool said: $line" >&2
    done < "$1"
}

# json <key path> <file>: the value, or nothing when plutil cannot read it. Only plutil's exit status tells: on the
# macos-15 runner plutil writes its error on stdout (seen in CI on pull request #206).
json() {
    local value
    if value=$(plutil -extract "$1" raw -o - "$2" 2> /dev/null); then
        printf '%s\n' "$value"
    fi
}

echo "notarize.sh: sending $zip_name to Apple's notary service; this waits up to 30 minutes"
xcrun notarytool submit "$zip" --key "$key" --key-id "$APPLE_NOTARY_KEY_ID" --issuer "$APPLE_NOTARY_ISSUER_ID" \
    --wait --timeout 30m --output-format json > "$out/notary-submit.json" 2> "$out/notary-submit.err" || true
id=$(json id "$out/notary-submit.json")
status=$(json status "$out/notary-submit.json")
if [ -z "$id" ]; then
    # <out> is never uploaded, and the agent must tell a passing fault from a real one, so notarytool's words are
    # printed here, masked.
    masked "$out/notary-submit.err"
    masked "$out/notary-submit.json"
    fail "notarytool could not send $zip_name to Apple; what it said is above."
fi
if [ -z "$status" ] || [ "$status" = "In Progress" ]; then
    fail "Apple had not finished after 30 minutes; submission $id goes on without this run."
fi

# Apple's log is kept and its issues shown even when the answer is Accepted.
log="$out/notary-log.json"
if ! xcrun notarytool log "$id" "$log" --key "$key" --key-id "$APPLE_NOTARY_KEY_ID" --issuer "$APPLE_NOTARY_ISSUER_ID" \
    > "$out/notary-log.txt" 2>&1; then
    fail "could not download Apple's notary log for submission $id, so nothing was stapled."
fi
zip_sha=$(shasum -a 256 "$zip" | sed 's/ .*//')
logged_sha=$(json sha256 "$log" | tr 'A-F' 'a-f')
# Apple's documented log shows the submission ID in upper case, and submit prints it in lower case.
if [ "$(json jobId "$log" | tr 'A-F' 'a-f')" != "$(tr 'A-F' 'a-f' <<< "$id")" ] || [ "$(json archiveFilename "$log")" != "$zip_name" ] || [ "$logged_sha" != "$zip_sha" ]; then
    fail "Apple's notary log is not for submission $id of $zip_name (job ID, file name or SHA-256 differ), so nothing was stapled."
fi
issues=$(json issues "$log")
case "$issues" in
    "" | *[!0-9]*) issues=0 ;;
esac
if [ "$issues" -eq 0 ]; then
    echo "notarize.sh: Apple's notary log lists no issues."
else
    echo "notarize.sh: Apple's notary log lists $issues issue(s):"
    i=0
    while [ "$i" -lt "$issues" ]; do
        echo "  $(json "issues.$i.severity" "$log"): $(json "issues.$i.path" "$log"): $(json "issues.$i.message" "$log")"
        i=$((i + 1))
    done
fi
if [ "$status" != Accepted ]; then
    fail "Apple's answer is $status, not Accepted, so nothing was stapled; the whole log is in $log."
fi
log_status=$(json status "$log")
log_code=$(json statusCode "$log")
if [ "$log_status" != Accepted ] || [ "$log_code" != 0 ]; then
    fail "Apple's notary log for submission $id says $log_status (status code $log_code), not Accepted, so nothing was stapled; the whole log is in $log."
fi
echo "notarize.sh: Apple accepted submission $id"

# staple_action <staple|validate>: up to five tries; a passing fault waits 15, 30, 60 then 120 seconds.
staple_action() {
    local action=$1 try=1 wait
    while :; do
        if xcrun stapler "$action" "$app" > "$out/stapler-$action.txt" 2>&1; then
            cat "$out/stapler-$action.txt" >&2
            return 0
        fi
        cat "$out/stapler-$action.txt" >&2
        if [ "$try" -lt 5 ] && grep -qF -e NSURLErrorDomain -e "network connection" -e "CloudKit's response is inconsistent" \
            -e "Record not found" "$out/stapler-$action.txt"; then
            case "$try" in
                1) wait=15 ;;
                2) wait=30 ;;
                3) wait=60 ;;
                *) wait=120 ;;
            esac
            echo "notarize.sh: xcrun stapler $action hit a passing fault; trying again in $wait seconds (try $try of 5)"
            sleep "$wait"
            try=$((try + 1))
            continue
        fi
        fail "xcrun stapler $action $app failed after $try tries; its output is above."
    done
}
staple_action staple
staple_action validate

{
    printf '{\n'
    printf '  "schema": 1,\n'
    printf '  "submission_id": "%s",\n' "$id"
    printf '  "status": "%s",\n' "$status"
    printf '  "zip_sha256": "%s",\n' "$zip_sha"
    printf '  "stapled": true\n'
    printf '}\n'
} > "$out/notary-receipt.json"
echo "notarize.sh: stapled and validated $app"
