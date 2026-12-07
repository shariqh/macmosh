#!/bin/bash
# Has Apple notarize MacMosh, and staples the ticket (issue #36; the release's Notarize job).
#
#   scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>
#   scripts/notarize.sh --disk-image <MacMosh-X.Y.Z.dmg> --out <folder>      (issue #246)
#
# It decodes the App Store Connect team key into a private file under RUNNER_TEMP, removed when the script ends
# whatever happened; sends the zip (or the disk image) with xcrun notarytool and waits up to 30 minutes; requires
# Apple's answer to be Accepted; downloads Apple's log, checks it is for this submission and this file, and lists its
# issues; then staples the ticket to the app (or the disk image) and validates it, trying again after a passing network
# fault as Agent Inbox's release does (15, 30, 60 and 120 seconds, five tries). Last it writes
# <out>/notary-receipt.json.
#
# The two forms print the same lines. They differ in the prefix of every line the script writes itself (`notarize.sh: `
# for the zip, `notarize.sh: disk image: ` for the disk image; the output of stapler is relayed as it is), in the lead
# of an issue line, in the receipt's key for the file sent (zip_sha256, sent_sha256) and in what is stapled.
#
# It reads, from the step's environment (names only):
#   APPLE_NOTARY_PRIVATE_KEY_BASE64   the team key's .p8 file in base64 (a secret)
#   APPLE_NOTARY_KEY_ID               the team key's ID (a variable)
#   APPLE_NOTARY_ISSUER_ID            the team key's issuer (a variable)
# The key's value is read only by printf (a builtin) into base64 -d, so it never stands on a command line. The key
# file is named AuthKey_<key ID>.p8, the name Agent Inbox's working releases use (whether notarytool accepts another
# name is not found); its path is never printed. When notarytool cannot send the zip or the disk image, what it said is
# printed with the key ID's and the issuer's values replaced by their names. Everything else Apple answers stays in
# <out>, which is never uploaded.
#
# The rm -f line removes the decoded key file. It is removed, not moved to a Trash folder, because a key file moved
# elsewhere on the runner would stay readable for the rest of the job (plan open point 4).
#
# Exit codes: 0 when the app (or the disk image) is notarized, stapled and validated, 1 for a refusal or a failure, 2 for a
# usage error.
set -euo pipefail
set +o xtrace # a trace the step inherits (SHELLOPTS, BASH_ENV, or bash started with -x) would print the key

usage() {
    echo "usage: scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>" >&2
    echo "       scripts/notarize.sh --disk-image <MacMosh-X.Y.Z.dmg> --out <folder>" >&2
    exit 2
}

# Every line the script writes itself starts with the prefix of its form, set once the arguments are read.
prefix="notarize.sh: "

fail() {
    echo "${prefix}FAILED: $1" >&2
    exit 1
}

zip=""
app=""
image=""
out=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --zip | --app | --disk-image | --out)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                usage
            fi
            case "$1" in
                --zip) zip=$2 ;;
                --app) app=$2 ;;
                --disk-image) image=$2 ;;
                --out) out=$2 ;;
            esac
            shift
            ;;
        *) usage ;;
    esac
    shift
done
if [ -n "$image" ]; then
    if [ -n "$zip" ] || [ -n "$app" ] || [ -z "$out" ]; then
        usage
    fi
    form=image
    prefix="notarize.sh: disk image: "
    sent=$image
    staple_target=$image
else
    if [ -z "$zip" ] || [ -z "$app" ] || [ -z "$out" ]; then
        usage
    fi
    form=zip
    sent=$zip
    staple_target=$app
fi

for name in APPLE_NOTARY_PRIVATE_KEY_BASE64 APPLE_NOTARY_KEY_ID APPLE_NOTARY_ISSUER_ID; do
    [ -n "${!name:-}" ] || fail "$name is empty; set it in the macos-release environment."
done
[ -f "$sent" ] || fail "$sent does not exist."
if [ "$form" = zip ]; then
    [ -d "$app" ] || fail "$app does not exist."
fi
sent_name=${sent##*/}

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
        echo "${prefix}notarytool said: $line" >&2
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

echo "${prefix}sending $sent_name to Apple's notary service; this waits up to 30 minutes"
xcrun notarytool submit "$sent" --key "$key" --key-id "$APPLE_NOTARY_KEY_ID" --issuer "$APPLE_NOTARY_ISSUER_ID" \
    --wait --timeout 30m --output-format json > "$out/notary-submit.json" 2> "$out/notary-submit.err" || true
id=$(json id "$out/notary-submit.json")
status=$(json status "$out/notary-submit.json")
if [ -z "$id" ]; then
    # <out> is never uploaded, and the agent must tell a passing fault from a real one, so notarytool's words are
    # printed here, masked.
    masked "$out/notary-submit.err"
    masked "$out/notary-submit.json"
    fail "notarytool could not send $sent_name to Apple; what it said is above."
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
sent_sha=$(shasum -a 256 "$sent" | sed 's/ .*//')
logged_sha=$(json sha256 "$log" | tr 'A-F' 'a-f')
# Apple's documented log shows the submission ID in upper case, and submit prints it in lower case.
if [ "$(json jobId "$log" | tr 'A-F' 'a-f')" != "$(tr 'A-F' 'a-f' <<< "$id")" ] || [ "$(json archiveFilename "$log")" != "$sent_name" ] || [ "$logged_sha" != "$sent_sha" ]; then
    fail "Apple's notary log is not for submission $id of $sent_name (job ID, file name or SHA-256 differ), so nothing was stapled."
fi
issues=$(json issues "$log")
case "$issues" in
    "" | *[!0-9]*) issues=0 ;;
esac
if [ "$issues" -eq 0 ]; then
    echo "${prefix}Apple's notary log lists no issues."
else
    echo "${prefix}Apple's notary log lists $issues issue(s):"
    # The zip form indents an issue line; the disk image form starts it with its prefix, so that every line has one.
    lead="  "
    if [ "$form" = image ]; then
        lead="${prefix}issue: "
    fi
    i=0
    while [ "$i" -lt "$issues" ]; do
        echo "$lead$(json "issues.$i.severity" "$log"): $(json "issues.$i.path" "$log"): $(json "issues.$i.message" "$log")"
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
echo "${prefix}Apple accepted submission $id"

# staple_action <staple|validate>: up to five tries; a passing fault waits 15, 30, 60 then 120 seconds.
staple_action() {
    local action=$1 try=1 wait
    while :; do
        if xcrun stapler "$action" "$staple_target" > "$out/stapler-$action.txt" 2>&1; then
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
            echo "${prefix}xcrun stapler $action hit a passing fault; trying again in $wait seconds (try $try of 5)"
            sleep "$wait"
            try=$((try + 1))
            continue
        fi
        fail "xcrun stapler $action $staple_target failed after $try tries; its output is above."
    done
}
staple_action staple
staple_action validate

{
    printf '{\n'
    printf '  "schema": 1,\n'
    printf '  "submission_id": "%s",\n' "$id"
    printf '  "status": "%s",\n' "$status"
    if [ "$form" = image ]; then
        printf '  "sent_sha256": "%s",\n' "$sent_sha"
    else
        printf '  "zip_sha256": "%s",\n' "$sent_sha"
    fi
    printf '  "stapled": true\n'
    printf '}\n'
} > "$out/notary-receipt.json"
echo "${prefix}stapled and validated $staple_target"
