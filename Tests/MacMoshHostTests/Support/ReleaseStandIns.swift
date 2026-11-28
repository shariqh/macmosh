import Foundation

/// The stand-in tools of `ReleaseHarness`, first on `PATH` in every run (issue #36).
///
/// Every stand-in first writes `<name> <arguments>` to `$STANDIN_LOG`, so a test reads the calls in order. A fault is
/// a word in `STANDIN_FAULT`, which may hold several separated by spaces; each stand-in tests one with the `has`
/// function below, `case " ${STANDIN_FAULT:-} " in *" <fault> "*)`. A "copy" path is one that does not start with
/// `dist/`: the folder a script unpacks a download zip into. Every value a stand-in prints is made up.
extension ReleaseHarness {
    /// The fault test every stand-in starts with.
    private static let has = #"has() { case " ${STANDIN_FAULT:-} " in *" $1 "*) return 0 ;; esac; return 1; }"#

    static let stubs: [(String, String)] = [
        ("codesign", #"""
            #!/bin/bash
            echo "codesign $*" >> "$STANDIN_LOG"
            \#(has)
            # Signing: only the made-up identities, its hash, or ad hoc.
            args=("$@")
            i=0
            signing=0
            while [ "$i" -lt "$#" ]; do
                case "${args[$i]}" in
                    --sign|-s)
                        case "${args[$((i + 1))]:-}" in
                            -|"Stand-in Signer (TEAM000000)"|ABCDEF0123456789ABCDEF0123456789ABCDEF01) signing=1 ;;
                            *) exit 97 ;;
                        esac
                        ;;
                    --sign=*) exit 97 ;;
                esac
                i=$((i + 1))
            done
            [ "$signing" -eq 1 ] && exit 0
            for path in "$@"; do :; done
            case "${1:-}" in
                --verify)
                    if has verify-fails; then
                        echo "$path: a sealed resource is missing or invalid" >&2
                        exit 1
                    fi
                    echo "$path: valid on disk" >&2
                    exit 0
                    ;;
                --display) ;;
                *) exit 97 ;;
            esac
            case " $* " in
                *" --entitlements - --xml "*)
                    case "$path" in
                        */Contents/Helpers/macmosh) ;;
                        *)
                            if has extra-entitlement; then
                                printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
                                    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
                                    '<plist version="1.0"><dict>' \
                                    '<key>com.apple.security.automation.apple-events</key><true/>' \
                                    '<key>com.apple.security.get-task-allow</key><true/>' \
                                    '</dict></plist>'
                                exit 0
                            fi
                            ;;
                    esac
                    cat App/MacMosh.entitlements
                    exit 0
                    ;;
                *" --extract-certificates "*)
                    prefix=""
                    previous=""
                    for word in "$@"; do
                        [ "$previous" = --extract-certificates ] && prefix=$word
                        previous=$word
                    done
                    [ -n "$prefix" ] || exit 97
                    echo "stand-in leaf" > "${prefix}0"
                    exit 0
                    ;;
                *" --verbose=2 "* | *" --verbose=4 "*)
                    flags="0x10000(runtime)"
                    has no-runtime && flags="0x0(none)"
                    stamp="Timestamp=Nov 26, 2026 at 09:00:00"
                    has no-timestamp && stamp="Signed Time=Nov 26, 2026 at 09:00:00"
                    case "$path" in
                        */Contents/Helpers/macmosh)
                            has helper-no-timestamp && stamp="Signed Time=Nov 26, 2026 at 09:00:00" ;;
                    esac
                    team=TEAM000000
                    has other-team && team=TEAM999999
                    {
                        echo "Executable=$path"
                        echo "Authority=$MACMOSH_SIGN_IDENTITY"
                        echo "CodeDirectory v=20500 size=100 flags=$flags hashes=1+7 location=embedded"
                        echo "$stamp"
                        case " $* " in *" --verbose=4 "*) echo "TeamIdentifier=$team" ;; esac
                    } >&2
                    exit 0
                    ;;
            esac
            exit 97
            """#),
        ("lipo", #"""
            #!/bin/bash
            echo "lipo $*" >> "$STANDIN_LOG"
            \#(has)
            [ "${1:-}" = -archs ] || exit 97
            case "${2:-}" in
                */Contents/MacOS/MacMosh)
                    if has intel; then
                        echo "x86_64 arm64"
                        exit 0
                    fi
                    ;;
            esac
            echo arm64
            """#),
        ("ditto", #"""
            #!/bin/bash
            echo "ditto $*" >> "$STANDIN_LOG"
            exec /usr/bin/ditto "$@"
            """#),
        ("xcrun", #"""
            #!/bin/bash
            echo "xcrun $*" >> "$STANDIN_LOG"
            \#(has)
            root=$(dirname "$STANDIN_LOG")
            id=2efe2717-0000-4000-8000-000000000036
            for last in "$@"; do :; done
            # The team key's form (--key, JSON) and the keychain profile's form (release.sh) are told apart by --key.
            keyform=0
            case " $* " in *" --key "*) keyform=1 ;; esac
            case "${1:-} ${2:-}" in
                "notarytool submit")
                    if [ "$keyform" -eq 1 ]; then
                        key=""
                        keyid=""
                        issuer=""
                        previous=""
                        for word in "$@"; do
                            case "$previous" in
                                --key) key=$word ;;
                                --key-id) keyid=$word ;;
                                --issuer) issuer=$word ;;
                            esac
                            previous=$word
                        done
                        if [ -f "$key" ]; then
                            echo "key-file $(stat -f %Lp "$key")" >> "$STANDIN_LOG"
                        else
                            echo "key-file missing" >> "$STANDIN_LOG"
                        fi
                        printf '%s\n' "${3:-}" > "$root/last-submitted"
                        if has json-upload-fails; then
                            echo "Error: stand-in upload failure for key $keyid, issuer $issuer" >&2
                            exit 1
                        fi
                        status=Accepted
                        has json-notary-invalid && status=Invalid
                        has json-notary-unfinished && status="In Progress"
                        printf '{"id":"%s","status":"%s"}\n' "$id" "$status"
                        exit 0
                    fi
                    if has notary-upload-fails; then
                        echo "Error: stand-in upload failure" >&2
                        exit 1
                    fi
                    echo "Conducting pre-submission checks for for-notary.zip and initiating connection to the Apple notary service..."
                    echo "Submission ID received"
                    echo "  id: $id"
                    echo "Successfully uploaded file."
                    echo "  id: $id"
                    echo "  path: $3"
                    echo "Waiting for processing to complete."
                    has notary-unfinished && exit 1
                    status=Accepted
                    has notary-invalid && status=Invalid
                    echo "Processing complete"
                    echo "  createdDate: 2026-11-26T09:00:00.000Z"
                    echo "  id: $id"
                    echo "  name: for-notary.zip"
                    echo "  status: $status"
                    exit 0
                    ;;
                "notarytool log")
                    if [ "$keyform" -eq 1 ]; then
                        has log-fails && exit 1
                        out=${4:-}
                        zip=$(cat "$root/last-submitted")
                        sha=$(shasum -a 256 "$zip" | awk '{ print $1 }')
                        has log-other-sha && sha=0000000000000000000000000000000000000000000000000000000000000000
                        status=Accepted
                        code=0
                        if has log-not-accepted || has json-notary-invalid; then
                            status=Invalid
                            code=2
                        fi
                        printf '{"jobId":"%s","status":"%s","statusCode":%s,"archiveFilename":"%s","sha256":"%s","issues":[{"severity":"warning","path":"MacMosh.app/Contents/Helpers/macmosh","message":"stand-in warning"}]}\n' \
                            "${3:-}" "$status" "$code" "$(basename "$zip")" "$sha" > "$out"
                        exit 0
                    fi
                    if has notary-invalid; then
                        echo '{"status":"Invalid","issues":[{"severity":"error","path":"MacMosh.app/Contents/MacOS/MacMosh","message":"The signature does not include a secure timestamp."}]}' > "$last"
                    else
                        echo '{"status":"Accepted","issues":[{"severity":"warning","path":"MacMosh.app/Contents/Helpers/macmosh","message":"stand-in warning"}]}' > "$last"
                    fi
                    exit 0
                    ;;
                "stapler staple")
                    has staple-fails && exit 65
                    if has staple-passing-always; then
                        echo "Error: NSURLErrorDomain stand-in"
                        exit 65
                    fi
                    if has staple-passing-once && [ ! -e "$root/staple-tried" ]; then
                        : > "$root/staple-tried"
                        echo "Error: NSURLErrorDomain stand-in"
                        exit 65
                    fi
                    touch "$last/Contents/stand-in-ticket"
                    echo "The staple and validate action worked!"
                    exit 0
                    ;;
                "stapler validate")
                    if has validate-fails; then
                        echo "stand-in: the ticket did not validate"
                        exit 65
                    fi
                    [ -f "$last/Contents/stand-in-ticket" ] || exit 65
                    echo "The validate action worked!"
                    exit 0
                    ;;
            esac
            exit 97
            """#),
        ("spctl", #"""
            #!/bin/bash
            echo "spctl $*" >> "$STANDIN_LOG"
            \#(has)
            if [ "${1:-}" = --status ]; then
                if has gatekeeper-off; then
                    echo "assessments disabled"
                else
                    echo "assessments enabled"
                fi
                exit 0
            fi
            [ "${1:-}" = --assess ] || exit 97
            for path in "$@"; do :; done
            reject=0
            has gatekeeper-rejects && reject=1
            if has copy-gatekeeper-rejects; then
                case "$path" in dist/*) ;; *) reject=1 ;; esac
            fi
            if [ "$reject" -eq 1 ]; then
                echo "$path: rejected" >&2
                echo "source=Unnotarized Developer ID" >&2
                exit 3
            fi
            echo "$path: accepted" >&2
            echo "source=Notarized Developer ID" >&2
            exit 0
            """#),
        ("git", #"""
            #!/bin/bash
            echo "git $*" >> "$STANDIN_LOG"
            \#(has)
            if has ls-remote-fails && [ "${1:-}" = ls-remote ]; then
                exit 128
            fi
            exec /usr/bin/git "$@"
            """#),
        ("gh", #"""
            #!/bin/bash
            echo "gh $*" >> "$STANDIN_LOG"
            exit 97
            """#),
        ("security", #"""
            #!/bin/bash
            echo "security $*" >> "$STANDIN_LOG"
            \#(has)
            root=$(dirname "$STANDIN_LOG")
            case "${1:-}" in
                list-keychains)
                    case " $* " in *" -s "*) exit 0 ;; esac
                    echo '    "/Users/sample/Library/Keychains/login.keychain-db"'
                    exit 0
                    ;;
                create-keychain)
                    [ "${2:-}" = -p ] && [ -n "${4:-}" ] || exit 97
                    : > "$4"
                    exit 0
                    ;;
                set-keychain-settings | unlock-keychain | set-key-partition-list) exit 0 ;;
                import)
                    file=${2:-}
                    password=""
                    previous=""
                    for word in "$@"; do
                        [ "$previous" = -P ] && password=$word
                        previous=$word
                    done
                    if [ ! -f "$file" ]; then
                        echo "security: SecKeychainItemImport: stand-in: no such file" >&2
                        exit 1
                    fi
                    mode=$(stat -f %Lp "$file")
                    echo "p12-mode $mode" >> "$STANDIN_LOG"
                    if has p12-wrong-password || [ "$password" != stand-in-password ]; then
                        echo "security: SecKeychainItemImport: MAC verification failed during PKCS12 import (wrong password?)" >&2
                        exit 1
                    fi
                    [ "$mode" = 600 ] || exit 1
                    echo "1 identity imported."
                    exit 0
                    ;;
                find-identity)
                    if has no-identity; then
                        echo "     0 valid identities found"
                        exit 0
                    fi
                    echo "  1) ABCDEF0123456789ABCDEF0123456789ABCDEF01 \"$APPLE_DEVELOPER_IDENTITY\""
                    if has two-identities; then
                        echo "  2) 0123456789ABCDEF0123456789ABCDEF01234567 \"$APPLE_DEVELOPER_IDENTITY\""
                        echo "     2 valid identities found"
                        exit 0
                    fi
                    echo "     1 valid identities found"
                    exit 0
                    ;;
                find-certificate)
                    printf '%s\n' "-----BEGIN CERTIFICATE-----" "STANDIN" "-----END CERTIFICATE-----"
                    exit 0
                    ;;
                delete-keychain)
                    [ -f "${2:-}" ] || exit 50
                    mkdir -p "$root/trash"
                    mv "$2" "$root/trash/"
                    exit 0
                    ;;
            esac
            exit 97
            """#),
        ("openssl", #"""
            #!/bin/bash
            echo "openssl $*" >> "$STANDIN_LOG"
            \#(has)
            case "${1:-}" in
                version)
                    echo "OpenSSL 4.1.0 (stand-in)"
                    exit 0
                    ;;
                rand)
                    [ "${2:-} ${3:-}" = "-hex 32" ] || exit 97
                    echo "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
                    exit 0
                    ;;
                x509) ;;
                *) exit 97 ;;
            esac
            der=0
            case " $* " in *" -inform DER "*) der=1 ;; esac
            if [ "$der" -eq 1 ]; then
                file=""
                previous=""
                for word in "$@"; do
                    [ "$previous" = -in ] && file=$word
                    previous=$word
                done
                if [ ! -f "$file" ]; then
                    echo "Could not open file or uri for loading certificate from $file" >&2
                    exit 1
                fi
            else
                cat > /dev/null
            fi
            team=TEAM000000
            has other-team-certificate && team=TEAM999999
            case " $* " in
                *" -subject "*)
                    if has old-openssl; then
                        echo "subject= /CN=Stand-in Signer (TEAM000000)/OU=$team/O=Sample"
                    elif has spaced-openssl; then
                        echo "subject=CN = Stand-in Signer (TEAM000000), OU = $team, O = Sample"
                    else
                        echo "subject=CN=Stand-in Signer (TEAM000000), OU=$team, O=Sample"
                    fi
                    exit 0
                    ;;
                *" -fingerprint "*)
                    hash=AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89:AB:CD:EF:01
                    if [ "$der" -eq 1 ] && has other-certificate; then
                        hash=99:88:77:66:55:44:33:22:11:00:99:88:77:66:55:44:33:22:11:00
                    fi
                    label="sha1 Fingerprint"
                    if has old-openssl || has spaced-openssl; then
                        label="SHA1 Fingerprint"
                    fi
                    echo "$label=$hash"
                    exit 0
                    ;;
            esac
            exit 97
            """#),
        ("otool", #"""
            #!/bin/bash
            echo "otool $*" >> "$STANDIN_LOG"
            \#(has)
            [ "${1:-}" = -l ] || exit 97
            path=${2:-}
            if has no-build-version; then
                printf '%s\n' "$path:" "Load command 0" "      cmd LC_SEGMENT_64" "  cmdsize 72"
                exit 0
            fi
            sdk=15.5
            case "$path" in
                */Contents/MacOS/MacMosh) has sdk-26 && sdk=26.5 ;;
            esac
            printf '%s\n' "$path:" "Load command 9" "      cmd LC_BUILD_VERSION" "  cmdsize 32" " platform 1" \
                "    minos 15.0" "      sdk $sdk" "   ntools 1"
            """#),
        ("sleep", #"""
            #!/bin/bash
            echo "sleep $*" >> "$STANDIN_LOG"
            exit 0
            """#),
        ("curl", #"""
            #!/bin/bash
            echo "curl $*" >> "$STANDIN_LOG"
            exit 97
            """#),
    ]

    /// The stand-in for scripts/build-app.sh: it needs `--into F` and makes a two-program app in it.
    static let buildStandIn = #"""
        #!/bin/bash
        echo "build-app.sh $*" >> "$STANDIN_LOG"
        \#(has)
        into=""
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --into)
                    into=${2:-}
                    shift
                    ;;
            esac
            shift
        done
        if [ -z "$into" ]; then
            echo "stand-in build-app.sh: needs --into" >&2
            exit 2
        fi
        app="$into/MacMosh.app"
        mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
        echo "stand-in app" > "$app/Contents/MacOS/MacMosh"
        echo "stand-in command" > "$app/Contents/Helpers/macmosh"
        version=0.1.0
        has home-path && echo "/Users/sample/x" >> "$app/Contents/Helpers/macmosh"
        has sample-menu && echo "MACMOSH_SAMPLE_MENU" >> "$app/Contents/MacOS/MacMosh"
        has wrong-version && version=0.0.9
        printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
            '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
            '<plist version="1.0"><dict>' \
            "<key>CFBundleShortVersionString</key><string>$version</string>" \
            '</dict></plist>' > "$app/Contents/Info.plist"
        echo "build-app.sh: built $app (stand-in)"
        """#
}
