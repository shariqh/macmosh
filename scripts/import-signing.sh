#!/bin/bash
# Imports the Developer ID certificate into a throwaway keychain for the release's Sign job (issue #36; design
# sections 5 and 6). It runs only in that job, on a runner that is thrown away after it.
#
#   scripts/import-signing.sh import    makes the keychain, imports the certificate, and checks that the keychain
#                                       holds exactly one identity of that name, from the team in APPLE_TEAM_ID; it
#                                       records that identity's SHA-1 in $RUNNER_TEMP/macmosh-identity.sha1, which
#                                       scripts/sign-app.sh --identity and scripts/release-checks.sh signed read
#   scripts/import-signing.sh cleanup   puts the keychain list back and removes the keychain (the job's
#                                       "Remove the signing keychain" step, which runs whatever happened before it)
#
# It reads, from the step's environment (names only; the values are the macos-release environment's):
#   APPLE_DEVELOPER_ID_P12_BASE64     the certificate and its private key, a .p12 file in base64 (a secret)
#   APPLE_DEVELOPER_ID_P12_PASSWORD   the .p12 file's password (a secret)
#   APPLE_DEVELOPER_IDENTITY          the certificate's name (a variable)
#   APPLE_TEAM_ID                     the team the certificate must be from (a variable)
#
# Its files are in $RUNNER_TEMP/macmosh-signing: signing.keychain-db, developer-id.p12 (deleted as soon as it is
# imported, and on any failure), keychains-before.txt and import.txt. The hash file is outside that folder, so cleanup
# keeps it. Every file is made under umask 077.
#
# A secret's value is read only from its variable, by printf (a builtin) into base64 -d, so it never stands on a
# command line; the one exception is the .p12 password, which reaches security import -P on its command line, as in
# Agent Inbox's own release (design section 6 accepts it). Nothing it prints names the identity, the team, the
# password or the certificate: messages name the variable instead.
#
# The two rm -f lines remove the decoded .p12 file. It is removed, not moved to a Trash folder, because a key file
# moved elsewhere on the runner would stay readable for the rest of the job (plan open point 4).
#
# Exit codes: 0 when it passed, 1 for a refusal, 2 for a usage error.
set -euo pipefail
set +o xtrace # a trace the step inherits (SHELLOPTS, BASH_ENV, or bash started with -x) would print the secrets

usage() {
    echo "usage: scripts/import-signing.sh import|cleanup" >&2
    exit 2
}

fail() {
    echo "import-signing.sh: FAILED: $1" >&2
    exit 1
}

[ "$#" -eq 1 ] || usage
case "$1" in
    import | cleanup) mode=$1 ;;
    *) usage ;;
esac

[ -n "${RUNNER_TEMP:-}" ] || fail "RUNNER_TEMP is empty; this runs only in a GitHub Actions job."
state="$RUNNER_TEMP/macmosh-signing"
keychain="$state/signing.keychain-db"
p12="$state/developer-id.p12"
before="$state/keychains-before.txt"
hash_file="$RUNNER_TEMP/macmosh-identity.sha1"

# set_list [<keychain>]: the user's keychain list is the saved one, after <keychain> when one is given.
set_list() {
    local list=() line
    [ "$#" -eq 0 ] || list=("$1")
    while IFS= read -r line; do
        line=$(sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//' <<< "$line")
        [ -z "$line" ] || list+=("$line")
    done < "$before"
    security list-keychains -d user -s ${list[@]+"${list[@]}"}
}

# tidy: the list back as it was, the keychain and the .p12 gone, the other files to the Trash, the folder removed.
# Returns 1 when the keychain could not be removed; prints "removed" when it was.
tidy() {
    local status=0
    if [ -f "$before" ]; then
        set_list || status=1
    fi
    if [ -f "$keychain" ]; then
        if security delete-keychain "$keychain"; then
            echo removed
        else
            status=1
        fi
    fi
    rm -f -- "$p12"
    if [ -f "$before" ] || [ -f "$state/import.txt" ]; then
        mkdir -p "$HOME/.Trash"
        [ ! -f "$before" ] || mv "$before" "$HOME/.Trash/"
        [ ! -f "$state/import.txt" ] || mv "$state/import.txt" "$HOME/.Trash/"
    fi
    [ ! -d "$state" ] || rmdir "$state" 2> /dev/null || true
    return "$status"
}

on_failure() {
    tidy > /dev/null 2>&1 || true
}

if [ "$mode" = cleanup ]; then
    if ! said=$(tidy); then
        fail "could not remove the signing keychain $keychain."
    fi
    if [ "$said" = removed ]; then
        echo "import-signing.sh: removed the signing keychain"
    fi
    exit 0
fi

for name in APPLE_DEVELOPER_ID_P12_BASE64 APPLE_DEVELOPER_ID_P12_PASSWORD APPLE_DEVELOPER_IDENTITY APPLE_TEAM_ID; do
    [ -n "${!name:-}" ] || fail "$name is empty; set it in the macos-release environment."
done

# So the trial records the runner's own openssl, whose output shapes differ (plan Review Focus 2).
echo "import-signing.sh: openssl answers as $(openssl version 2>&1 | sed -n 1p)"
umask 077
mkdir -p "$state"
trap on_failure EXIT
security list-keychains -d user > "$before" || fail "could not read the keychain list."

if ! printf '%s' "$APPLE_DEVELOPER_ID_P12_BASE64" | base64 -d > "$p12" 2> /dev/null ||
    [ "$(base64 -i "$p12")" != "$APPLE_DEVELOPER_ID_P12_BASE64" ]; then
    fail "APPLE_DEVELOPER_ID_P12_BASE64 is not one unbroken base64 text, so it was not decoded."
fi

password=$(openssl rand -hex 32)
if ! security create-keychain -p "$password" "$keychain" ||
    ! security set-keychain-settings -lut 21600 "$keychain" ||
    ! security unlock-keychain -p "$password" "$keychain"; then
    fail "could not make the throwaway keychain."
fi
# import.txt holds what security said; it is never printed.
if ! security import "$p12" -k "$keychain" -P "$APPLE_DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign > "$state/import.txt" 2>&1; then
    fail "the certificate file did not import; APPLE_DEVELOPER_ID_P12_PASSWORD may be wrong, or APPLE_DEVELOPER_ID_P12_BASE64 is not the .p12 file."
fi
rm -f -- "$p12"
if ! security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" > /dev/null ||
    ! set_list "$keychain"; then
    fail "could not let codesign use the throwaway keychain."
fi

# The name and the team are matched by case patterns, a builtin, because any process on the runner can read a command
# line while it runs; the plan's security find-certificate -c below is the one command line that holds the name.
identities=$(security find-identity -v -p codesigning "$keychain" 2> /dev/null || true)
named=""
count=0
while IFS= read -r entry; do
    case "$entry" in
        *"\"$APPLE_DEVELOPER_IDENTITY\""*)
            named=$entry
            count=$((count + 1))
            ;;
    esac
done <<< "$identities"
[ "$count" = 1 ] || fail "the keychain holds $count identities named in APPLE_DEVELOPER_IDENTITY, not exactly one."

pem=$(security find-certificate -c "$APPLE_DEVELOPER_IDENTITY" -p "$keychain" 2> /dev/null || true)
# OpenSSL writes "OU=TEAM, ", LibreSSL "/OU=TEAM/", and some versions "OU = TEAM, "; each becomes ", OU=TEAM,".
subject=$(openssl x509 -noout -subject <<< "$pem" 2> /dev/null | sed -e 's/[[:space:]]*=[[:space:]]*/=/g' -e 's#/#, #g' || true)
case ", $subject, " in
    *", OU=$APPLE_TEAM_ID,"*) ;;
    *) fail "the certificate is not from the team in APPLE_TEAM_ID." ;;
esac

# The fingerprint: the text after the first =, colons removed, upper case.
line=$(openssl x509 -noout -fingerprint -sha1 <<< "$pem" 2> /dev/null || true)
sha1=${line#*=}
sha1=${sha1//:/}
sha1=${sha1//[[:space:]]/}
sha1=$(tr 'a-f' 'A-F' <<< "$sha1")
grep -Eqx '[0-9A-F]{40}' <<< "$sha1" || fail "could not read the certificate's SHA-1."
grep -qF "$sha1" <<< "$(tr 'a-f' 'A-F' <<< "$named")" || fail "the certificate's SHA-1 is not the identity the keychain lists."
printf '%s\n' "$sha1" > "$hash_file"

trap - EXIT
# shellcheck disable=SC2016 # the variable's name, not its value
echo 'import-signing.sh: imported one Developer ID identity into a throwaway keychain; its SHA-1 is in $RUNNER_TEMP/macmosh-identity.sha1'
