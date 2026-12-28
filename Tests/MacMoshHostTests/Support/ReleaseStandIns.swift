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

    /// The made-up certificate name the codesign stand-in prints on a disk image's or the app's `ambiguous` refusal and its `Using
    /// identity` line, and that the tests look for. The phrase that starts a certificate name, with its colon and space, may
    /// not stand in any tracked file whole (`AppBundleTests.theSigningIdentityIsNeverInTheRepo`), so it is built here from
    /// pieces; the stand-in's script text interpolates this value, so the two cannot drift apart.
    static let sampleCertificateName = "Developer ID " + "Application:" + " Alex Example (EXAMPLE123)"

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
                            -|"Stand-in Signer (TEAM000000)"|ABCDEF0123456789ABCDEF0123456789ABCDEF01|abcdef0123456789abcdef0123456789abcdef01) signing=1; given=${args[$((i + 1))]} ;;
                            *)
                                # For a disk image only, a refused identity is named in the refusal (issue #246), so a test
                                # can tell whether a script prints it; the app's signing refuses in silence, as before.
                                for path in "$@"; do :; done
                                case "$path" in *.dmg) echo "${args[$((i + 1))]:-}: no identity found" >&2 ;; esac
                                exit 97
                                ;;
                        esac
                        ;;
                    --sign=*) exit 97 ;;
                esac
                i=$((i + 1))
            done
            if [ "$signing" -eq 1 ]; then
                # A disk image signed with -i <identifier> keeps it, for the --display of a later check (issue #246).
                previous=""
                identifier=""
                for path in "$@"; do
                    [ "$previous" = -i ] && identifier=$path
                    previous=$path
                done
                # Signing can be made to say something, a disk image's with image-sign-* (issue #246) and the app's two with
                # app-sign-* (issue #264): *-sign-ambiguous is a refusal that names two certificates, as the tool's own strings
                # show ("%s: ambiguous (matches "%s" and "%s" in %s)", read with strings on macOS 27.3); *-sign-says is a success
                # that writes a line. The names are made up.
                kind=app
                case "$path" in *.dmg) kind=image ;; esac
                if has "$kind-sign-ambiguous"; then
                    previous=""
                    keychain=""
                    for word in "$@"; do
                        [ "$previous" = --keychain ] && keychain=$word
                        previous=$word
                    done
                    echo "$given: ambiguous (matches \"\#(sampleCertificateName)\" and \"\#(sampleCertificateName)\" in $keychain)" >&2
                    exit 1
                fi
                has "$kind-sign-says" && echo "Using identity \"\#(sampleCertificateName)\"" >&2
                case "$path" in
                    *.dmg) [ -z "$identifier" ] || echo "$identifier" > "$(dirname "$STANDIN_LOG")/identifier-$(basename "$path")" ;;
                esac
                exit 0
            fi
            for path in "$@"; do :; done
            case "${1:-}" in
                --verify)
                    # A disk image nobody signed does not verify; nor does one with the image-verify-fails fault (issue #246).
                    case "$path" in
                        *.dmg)
                            if [ ! -f "$(dirname "$STANDIN_LOG")/identifier-$(basename "$path")" ]; then
                                echo "$path: code object is not signed at all" >&2
                                exit 1
                            fi
                            if has image-verify-fails; then
                                echo "$path: invalid signature (code or signature have been modified)" >&2
                                exit 1
                            fi
                            ;;
                    esac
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
                *" --extract-certificates"*)
                    # As the real tool (macOS 27, trial 2 on macOS 15): the prefix comes only after "=". Without it the
                    # prefix is "codesign", and every other word that is not an option is a path, which must exist.
                    prefix=codesign
                    paths=()
                    for word in "$@"; do
                        case "$word" in
                            --extract-certificates=*) prefix=${word#--extract-certificates=} ;;
                            -*) ;;
                            *) paths+=("$word") ;;
                        esac
                    done
                    for word in "${paths[@]}"; do
                        if [ ! -e "$word" ]; then
                            echo "$word: No such file or directory" >&2
                            exit 1
                        fi
                    done
                    echo "Executable=$path" >&2
                    has no-certificate && exit 0
                    # Certificate 0 is the leaf, then the CA and the root, as the real tool writes them.
                    echo "stand-in leaf" > "${prefix}0"
                    echo "stand-in ca" > "${prefix}1"
                    echo "stand-in root" > "${prefix}2"
                    exit 0
                    ;;
                *" -vvv "*)
                    # An app's full hash (issue #246): the SHA-256 of its program, or another value with image-other-cdhash for
                    # a path outside dist/ (the copy attached from a disk image). An app with no program shows no
                    # CandidateCDHashFull line. A short CandidateCDHash line is there too: no source shows it ([S22] and [P7] name only
                    # CandidateCDHashFull and CDHash), so it is the stand-in's choice, to catch a script that reads the wrong line.
                    team=TEAM000000
                    has other-team && team=TEAM999999
                    {
                        echo "Executable=$path/Contents/MacOS/MacMosh"
                        echo "Authority=$MACMOSH_SIGN_IDENTITY"
                        echo "TeamIdentifier=$team"
                        if [ -f "$path/Contents/MacOS/MacMosh" ]; then
                            hash=$(shasum -a 256 "$path/Contents/MacOS/MacMosh" | awk '{ print $1 }')
                            case "$path" in
                                dist/*) ;;
                                *) has image-other-cdhash && hash=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef ;;
                            esac
                            echo "CandidateCDHash sha256=${hash:0:40}"
                            echo "CandidateCDHashFull sha256=$hash"
                        fi
                    } >&2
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
                    # A disk image shows the identifier it was signed with; image-other-identifier shows another one and image-longer-identifier
                    # the right one with ".evil" after it.
                    shown=""
                    case "$path" in
                        *.dmg)
                            case " $* " in
                                *" --verbose=4 "*)
                                    if has image-other-identifier; then
                                        shown=io.example.other.dmg
                                    elif has image-longer-identifier; then
                                        shown=$(cat "$(dirname "$STANDIN_LOG")/identifier-$(basename "$path")").evil
                                    elif [ -f "$(dirname "$STANDIN_LOG")/identifier-$(basename "$path")" ]; then
                                        shown=$(cat "$(dirname "$STANDIN_LOG")/identifier-$(basename "$path")")
                                    fi
                                    ;;
                            esac
                            ;;
                    esac
                    {
                        # image-team-identifier-first: the TeamIdentifier= line comes before the Identifier= line.
                        if has image-team-identifier-first; then
                            case " $* " in *" --verbose=4 "*) echo "TeamIdentifier=$team" ;; esac
                        fi
                        [ -z "$shown" ] || echo "Identifier=$shown"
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
        // `stat -f %d <path>` answers a made-up device number for a folder the `diskutil` stand-in holds as attached, as
        // a mounted volume is another device than the folder it is mounted in; everything else is the real stat. Its
        // calls are not logged, so no script's list of calls changes.
        ("stat", #"""
            #!/bin/bash
            if [ "$#" -eq 3 ] && [ "$1" = -f ] && [ "$2" = %d ] && [ -n "${STANDIN_LOG:-}" ]; then
                attached="$(dirname "$STANDIN_LOG")/diskutil-attached"
                if [ -f "$attached" ]; then
                    while IFS='|' read -r at _ _; do
                        if [ -n "$at" ] && [ "$at" = "$3" ]; then
                            echo 999999
                            exit 0
                        fi
                    done < "$attached"
                fi
            fi
            exec /usr/bin/stat "$@"
            """#),
        ("ditto", #"""
            #!/bin/bash
            echo "ditto $*" >> "$STANDIN_LOG"
            \#(has)
            [ "${1:-}" = -c ] && has zip-fails && exit 1
            exec /usr/bin/ditto "$@"
            """#),
        // `hdiutil verify` only: `diskutil image` has no verb that checks an image's checksum ("diskutil image provides
        // subcommands for attach, create, resize, info, and chpass." man hdiutil, macOS 27.3), so release-checks.sh keeps
        // that one call (issue #276). Every other hdiutil verb is refused, so a script that still makes, attaches or
        // detaches an image with hdiutil fails its tests.
        ("hdiutil", #"""
            #!/bin/bash
            echo "hdiutil $*" >> "$STANDIN_LOG"
            \#(has)
            if [ "${1:-}" = verify ] && [ "$#" -eq 2 ]; then
                if has hdiutil-verify-fails; then
                    echo "hdiutil: verify failed: stand-in" >&2
                    exit 1
                fi
                exit 0
            fi
            exit 97
            """#),
        // A disk image is one header line, `stand-in disk image <n>`, and then a tar archive of what it holds, <n> bytes
        // long. attach reads exactly those <n> bytes, so bytes a stand-in staple appends are never read. Nothing is
        // mounted: attach unpacks into the mount point, and eject moves what is there to the Trash; ejecting an image
        // attached writable first packs what is at the mount point back into the image. `create blank` makes an image
        // that holds nothing, and `create from` copies an image that is not attached. What is attached is one
        // `<mount point>|<rw, rwq or ro>|<image>` line each in `diskutil-attached`, beside $STANDIN_LOG. A fault named
        // `image-*` shows on an image attached read-only only. `create blank` refuses a file-system option, as macOS 15
        // did (issue #276, run 50721907950). The fault `fseventsd-logs` stands in for the file-system events service on
        // the macos-26 runner, which wrote .fseventsd onto a writable blank (the same run): a writable attach makes the
        // folder, and its eject writes a log into it before packing, unless .fseventsd/no_log was in the image when it was
        // attached (`rwq`). That the service reads no_log only at the mount is this model's assumption; Apple's guide
        // says only to make the file. `info <mount point>` answers for an attached image only, with the made-up lines below:
        // an APFS volume named MacMosh, unless the fault `volume-not-apfs` (ExFAT) or `volume-other-name` (untitled) is
        // set; `info-fails` makes it fail. Its other lines hold a made-up identifier that no script may print. The faults
        // `attach-fails-2` and `eject-fails-2` fail only the second attach or the second eject of a harness.
        ("diskutil", #"""
            #!/bin/bash
            echo "diskutil $*" >> "$STANDIN_LOG"
            \#(has)
            export COPYFILE_DISABLE=1
            # A mount point must lie inside the harness folder, the folder of $STANDIN_LOG (the harness sets it for every
            # run): no path outside it, relative, empty or with a .. component is touched, and with no log named the
            # stand-in guesses no folder. A wrong variable in a script under test can then never reach a real folder.
            inside() {
                local root
                [ -n "${STANDIN_LOG:-}" ] || return 1
                root=$(dirname "$STANDIN_LOG")
                case "$root" in /) return 1 ;; /*) ;; *) return 1 ;; esac
                case "$1" in "$root"/?*) ;; *) return 1 ;; esac
                case "/$1/" in *"/../"*) return 1 ;; esac
                return 0
            }
            refuse() {
                echo "diskutil: the stand-in refuses a path outside the harness: ${1:-(none)}" >&2
                exit 97
            }
            [ -n "${STANDIN_LOG:-}" ] || exit 97
            attached="$(dirname "$STANDIN_LOG")/diskutil-attached"
            touch "$attached"
            # pack <folder> <image>; an empty <folder> makes an image that holds nothing.
            pack() {
                local size
                if [ -z "$1" ]; then
                    size=$(/usr/bin/tar -cf - -T /dev/null | wc -c | tr -d '[:space:]')
                    { printf 'stand-in disk image %s\n' "$size"; /usr/bin/tar -cf - -T /dev/null; } > "$2"
                    return
                fi
                size=$(/usr/bin/tar -cf - -C "$1" . | wc -c | tr -d '[:space:]')
                { printf 'stand-in disk image %s\n' "$size"; /usr/bin/tar -cf - -C "$1" .; } > "$2"
            }
            # The header of a stand-in image, or nothing; the real tool said "Error: The disk image is corrupted" when given
            # a file that is not an image (macOS 27.3, a trial).
            header() {
                local line
                line=$(head -n 1 "$1" 2> /dev/null || true)
                case "$line" in "stand-in disk image "[0-9]*) echo "$line" ;; esac
            }
            # The words that are neither an option nor an option's value, in order; the values of --mountPoint and --format.
            words=()
            mount=""
            format=""
            read_only=0
            previous=""
            for word in "$@"; do
                case "$previous" in
                    --mountPoint) mount=$word ;;
                    --format) format=$word ;;
                    --size | --volumeName) ;;
                    *)
                        case "$word" in
                            --readOnly) read_only=1 ;;
                            -*) ;;
                            *) words+=("$word") ;;
                        esac
                        ;;
                esac
                previous=$word
            done
            case "${words[0]:-} ${words[1]:-} ${words[2]:-}" in
                "image create blank")
                    for word in "$@"; do
                        case "$word" in
                            -fs | --fs)
                                echo "Error: the stand-in, as macOS 15, has no file-system option: $word" >&2
                                exit 97
                                ;;
                        esac
                    done
                    [ "${#words[@]}" -eq 4 ] && [ "$format" = RAW ] || exit 97
                    if has blank-fails; then
                        echo "Error: stand-in blank image failed" >&2
                        exit 1
                    fi
                    pack "" "${words[3]}"
                    echo "${words[3]} created"
                    exit 0
                    ;;
                "image create from")
                    [ "${#words[@]}" -eq 5 ] && [ -n "$format" ] || exit 97
                    source=${words[3]}
                    destination=${words[4]}
                    while IFS='|' read -r _ _ image; do
                        if [ "$image" = "$source" ]; then
                            echo "Error: stand-in: $source is attached" >&2
                            exit 1
                        fi
                    done < "$attached"
                    if [ -z "$(header "$source")" ]; then
                        echo "Error: The disk image is corrupted" >&2
                        exit 1
                    fi
                    if has create-fails; then
                        printf 'stand-in partial image' > "$destination"
                        echo "Error: stand-in create failed" >&2
                        exit 1
                    fi
                    # The real tool wrote over an existing destination and said nothing of it (macOS 27.3, a trial; the
                    # manual does not say), so the stand-in does too.
                    cat "$source" > "$destination"
                    echo "$destination created"
                    exit 0
                    ;;
                "image attach "*)
                    [ "${#words[@]}" -eq 3 ] || exit 97
                    image=${words[2]}
                    inside "$mount" || refuse "$mount"
                    if has attach-fails || { has attach-fails-2 && [ "$(grep -c '^diskutil image attach ' "$STANDIN_LOG")" -eq 2 ]; }; then
                        echo "Error: stand-in attach failed" >&2
                        exit 1
                    fi
                    while IFS='|' read -r at _ _; do
                        if [ "$at" = "$mount" ]; then
                            echo "Error: stand-in: something is attached at $mount already" >&2
                            exit 1
                        fi
                    done < "$attached"
                    first=$(header "$image")
                    if [ -z "$first" ]; then
                        echo "Error: The disk image is corrupted" >&2
                        exit 1
                    fi
                    size=${first#stand-in disk image }
                    skip=$(( ${#first} + 1 ))
                    mkdir -p "$mount"
                    tail -c +$(( skip + 1 )) "$image" | head -c "$size" | /usr/bin/tar -xpf - -C "$mount" || exit 1
                    mode=rw
                    if [ "$read_only" -eq 0 ] && [ -e "$mount/.fseventsd/no_log" ]; then
                        mode=rwq
                    elif [ "$read_only" -eq 0 ] && has fseventsd-logs; then
                        mkdir -p "$mount/.fseventsd"
                        : > "$mount/.fseventsd/fseventsd-uuid"
                    fi
                    if [ "$read_only" -eq 1 ]; then
                        mode=ro
                        has image-extra-entry && : > "$mount/stand-in-extra"
                        has image-other-layout && echo "stand-in other layout" > "$mount/.DS_Store"
                        if has image-other-app && [ -f "$mount/MacMosh.app/Contents/MacOS/MacMosh" ]; then
                            printf 'X' | dd of="$mount/MacMosh.app/Contents/MacOS/MacMosh" bs=1 seek=0 conv=notrunc 2> /dev/null
                        fi
                        if has image-other-link; then
                            link=$(find "$mount/MacMosh.app" -type l 2> /dev/null | sort | head -n 1)
                            [ -z "$link" ] || ln -sfn /stand-in-elsewhere "$link"
                        fi
                    fi
                    echo "$mount|$mode|$image" >> "$attached"
                    printf '/dev/disk9\tGUID_partition_scheme\n/dev/disk9s1\tApple_APFS\n/dev/disk10\tApple_APFS_Container\n'
                    printf '/dev/disk10s1\tApple_APFS_Volume\t%s\n' "$mount"
                    exit 0
                    ;;
            esac
            if [ "${words[0]:-}" = info ]; then
                [ "${#words[@]}" -eq 2 ] || exit 97
                device=${words[1]}
                inside "$device" || refuse "$device"
                if has info-fails; then
                    echo "Could not find disk: $device" >&2
                    exit 1
                fi
                found=""
                while IFS='|' read -r at _ _; do
                    [ "$at" != "$device" ] || found=1
                done < "$attached"
                if [ -z "$found" ]; then
                    echo "Could not find disk: $device" >&2
                    exit 1
                fi
                personality=APFS
                has volume-not-apfs && personality=ExFAT
                volume_name=MacMosh
                has volume-other-name && volume_name=untitled
                printf '   Device Identifier:         disk10s1\n'
                printf '   Volume Name:               %s\n' "$volume_name"
                printf '   Mounted:                   Yes\n'
                printf '   Mount Point:               %s\n' "$device"
                printf '   File System Personality:   %s\n' "$personality"
                printf '   Volume UUID:               STAND-IN-VOLUME-UUID-0000\n'
                printf '   Owners:                    Disabled\n'
                exit 0
            fi
            if [ "${words[0]:-}" = eject ]; then
                case "${#words[@]} ${words[1]:-}" in
                    "2 "*) device=${words[1]} ;;
                    "3 force") device=${words[2]} ;;
                    *) exit 97 ;;
                esac
                inside "$device" || refuse "$device"
                if has eject-fails || { has eject-fails-2 && [ "$(grep -c '^diskutil eject ' "$STANDIN_LOG")" -eq 2 ]; }; then
                    echo "Error: stand-in: $device is busy" >&2
                    exit 1
                fi
                found=""
                rest=""
                while IFS='|' read -r at mode image; do
                    if [ -z "$found" ] && [ "$at" = "$device" ]; then
                        found=$mode
                        source=$image
                    elif [ -n "$at" ]; then
                        rest="${rest}${at}|${mode}|${image}"$'\n'
                    fi
                done < "$attached"
                if [ -z "$found" ]; then
                    echo "Could not find disk: $device" >&2
                    exit 1
                fi
                if [ "$found" = rw ] && has fseventsd-logs; then
                    mkdir -p "$device/.fseventsd"
                    : > "$device/.fseventsd/0000000000000001"
                fi
                [ "$found" = ro ] || pack "$device" "$source"
                mkdir -p "$HOME/.Trash"
                n=1
                while [ -e "$HOME/.Trash/diskutil-ejected-$n" ]; do n=$((n + 1)); done
                mkdir "$HOME/.Trash/diskutil-ejected-$n"
                find "$device" -mindepth 1 -maxdepth 1 -exec mv {} "$HOME/.Trash/diskutil-ejected-$n/" \;
                printf '%s' "$rest" > "$attached"
                echo "Disk $device ejected"
                exit 0
            fi
            exit 97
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
                        job=${3:-}
                        has log-other-job && job=2efe2717-0000-4000-8000-0000000000ff
                        # Apple's documented log shows the submission ID in upper case.
                        has log-upper-job && job=$(tr 'a-f' 'A-F' <<< "$job")
                        name=$(basename "$zip")
                        has log-other-name && name=other.zip
                        status=Accepted
                        code=0
                        summary="Ready for distribution"
                        tickets="[{\"path\":\"$name/MacMosh.app\",\"digestAlgorithm\":\"SHA-256\",\"cdhash\":\"0\",\"arch\":\"arm64\"}]"
                        if has log-not-accepted || has json-notary-invalid; then
                            status=Invalid
                            code=2
                            summary="Archive contains critical validation errors"
                            tickets=null
                        fi
                        # Shaped like Apple's documented log (developer.apple.com/documentation/security/
                        # customizing-the-notarization-workflow): it holds JSON null, and an accepted app's issues
                        # are usually null.
                        issues=null
                        has log-issues && issues='[{"severity":"warning","path":"MacMosh.app/Contents/Helpers/macmosh","message":"stand-in warning"}]'
                        has log-no-issues && issues='[]'
                        printf '{"logFormatVersion":1,"jobId":"%s","status":"%s","statusSummary":"%s","statusCode":%s,"archiveFilename":"%s","uploadDate":"2026-11-30T10:00:00.000Z","sha256":"%s","ticketContents":%s,"issues":%s}\n' \
                            "$job" "$status" "$summary" "$code" "$name" "$sha" "$tickets" "$issues" > "$out"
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
                    case "$last" in
                        # A disk image gets its ticket as a last line after the stand-in archive, which attach never reads.
                        *.dmg) printf '\nstand-in ticket' >> "$last" ;;
                        *) touch "$last/Contents/stand-in-ticket" ;;
                    esac
                    echo "The staple and validate action worked!"
                    exit 0
                    ;;
                "stapler validate")
                    if has validate-fails; then
                        echo "stand-in: the ticket did not validate"
                        exit 65
                    fi
                    case "$last" in
                        *.dmg) tail -n 1 "$last" | grep -qxFa "stand-in ticket" || exit 65 ;;
                        *) [ -f "$last/Contents/stand-in-ticket" ] || exit 65 ;;
                    esac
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
            # A disk image, as Gatekeeper opens it (issue #246): [S5] gives this command. No source shows the lines of its
            # answer, so the source= and origin= lines (the signer's name, here the harness's placeholder) are the stand-in's
            # choice, made so that a script printing the whole answer is caught.
            if [ "${1:-}" = -a ]; then
                [ "$#" -eq 7 ] && [ "$2" = -t ] && [ "$3" = open ] && [ "$4" = -vvv ] && [ "$5" = --context ] &&
                    [ "$6" = context:primary-signature ] || exit 97
                path=$7
                case "$path" in *.dmg) ;; *) exit 97 ;; esac
                if has image-gatekeeper-rejects; then
                    echo "$path: rejected" >&2
                    echo "source=Unnotarized Developer ID" >&2
                    echo "origin=$MACMOSH_SIGN_IDENTITY" >&2
                    exit 3
                fi
                echo "$path: accepted" >&2
                echo "source=Notarized Developer ID" >&2
                echo "origin=$MACMOSH_SIGN_IDENTITY" >&2
                exit 0
            fi
            [ "${1:-}" = --assess ] || exit 97
            for path in "$@"; do :; done
            reject=0
            has gatekeeper-rejects && reject=1
            if has copy-gatekeeper-rejects; then
                case "$path" in dist/*) ;; *) reject=1 ;; esac
            fi
            # Like the answer for an image, a stand-in's choice (no source shows it): the signer's name on an origin= line.
            if [ "$reject" -eq 1 ]; then
                echo "$path: rejected" >&2
                echo "source=Unnotarized Developer ID" >&2
                echo "origin=$MACMOSH_SIGN_IDENTITY" >&2
                exit 3
            fi
            echo "$path: accepted" >&2
            echo "source=Notarized Developer ID" >&2
            echo "origin=$MACMOSH_SIGN_IDENTITY" >&2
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
            # Answers from $STANDIN_REPLIES: GET repos/<o>/<n>/a/b?q from GET_a_b.json, a <file>.status beside it
            # holding the HTTP status. It never reaches GitHub.
            echo "gh $*" >> "$STANDIN_LOG"
            \#(has)
            jq=@@JQ@@
            replies=$STANDIN_REPLIES
            mkdir -p "$replies"
            reason() {
                case "$1" in
                    200) echo OK ;;
                    201) echo Created ;;
                    204) echo "No Content" ;;
                    404) echo "Not Found" ;;
                    422) echo "Unprocessable Entity" ;;
                    500) echo "Internal Server Error" ;;
                    *) echo "Status $1" ;;
                esac
            }
            api() {
                local method=GET path="" expression="" include=0 input="" fields=() escapes=0
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        --method | -X) method=$2; shift ;;
                        --jq | -q) expression=$2; shift ;;
                        -f | --raw-field | -F | --field) fields+=("$1" "$2"); shift ;;
                        --input) input=$2; shift ;;
                        -H | --header | --repo | -R) shift ;;
                        --paginate | --silent | --verbose) ;;
                        --include | -i) include=1 ;;
                        --allow-escape-sequences) escapes=1 ;;
                        -*) exit 97 ;;
                        *)
                            [ -z "$path" ] || exit 97
                            path=$1
                            ;;
                    esac
                    shift
                done
                [ -n "$path" ] || exit 97
                local short
                short=$(sed -E 's#\?.*##; s#^/?repos/[^/]+/[^/]+/##; s#/#_#g' <<< "$path")
                # A job's log, from $STANDIN_REPLIES/logs/<job>.txt, as the real endpoint answers even while the run
                # waits: a byte order mark, then "<time> <text>" lines. Real logs colour their step headers, and gh
                # 2.105.0 refuses to print escape sequences without --allow-escape-sequences.
                if [[ "$method $short" =~ ^GET\ actions_jobs_([0-9]+)_logs$ ]]; then
                    local log="$replies/logs/${BASH_REMATCH[1]}.txt"
                    if [ ! -f "$log" ]; then
                        echo "gh: Not Found (HTTP 404)" >&2
                        exit 1
                    fi
                    if [ "$escapes" -eq 0 ]; then
                        echo "the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway" >&2
                        exit 1
                    fi
                    echo "logs/${BASH_REMATCH[1]}.txt" >> "$replies/read.txt"
                    printf '\357\273\277'
                    cat "$log"
                    exit 0
                fi
                local name="${method}_$short.json" file
                file="$replies/$name"
                if [ "${#fields[@]}" -gt 0 ] || [ -n "$input" ]; then
                    mkdir -p "$replies/requests"
                    local n i=0 value
                    n=$(( $(find "$replies/requests" -type f | wc -l) + 1 ))
                    : > "$replies/requests/$n-$method-$short.txt"
                    while [ "$i" -lt "${#fields[@]}" ]; do
                        value=${fields[$((i + 1))]}
                        case "${fields[$i]}:$value" in
                            -F:*=@* | --field:*=@*) value="${value%%=*}=$(cat "${value#*=@}")" ;;
                        esac
                        printf '%s\n' "$value" >> "$replies/requests/$n-$method-$short.txt"
                        i=$((i + 2))
                    done
                    [ -z "$input" ] || cat "$input" >> "$replies/requests/$n-$method-$short.txt"
                fi
                if [ "$method" = PATCH ] && has patch-fails; then
                    echo "gh: Internal Server Error (HTTP 500)" >&2
                    exit 1
                fi
                case "$name" in
                    GET_git_ref_tags_*)
                        if [ -e "$replies/.tag-moved" ] && [ -f "${file%.json}.moved.json" ]; then
                            file="${file%.json}.moved.json"
                        fi
                        ;;
                    GET_releases_*)
                        # After draft-changes-after-upload, a release reads as its .moved.json reply.
                        if [ -e "$replies/.draft-changed" ] && [ -f "${file%.json}.moved.json" ]; then
                            file="${file%.json}.moved.json"
                        fi
                        ;;
                esac
                if [ ! -f "$file" ]; then
                    echo '{"message":"Not Found","status":"404"}'
                    echo "gh: Not Found (HTTP 404)" >&2
                    exit 1
                fi
                echo "$name" >> "$replies/read.txt"
                local status=200
                [ ! -f "$file.status" ] || status=$(tr -d '[:space:]' < "$file.status")
                if [ "$include" -eq 1 ]; then
                    printf 'HTTP/2.0 %s %s\n\n' "$status" "$(reason "$status")"
                fi
                case "$status" in
                    2??) ;;
                    *)
                        cat "$file"
                        echo "gh: $(reason "$status") (HTTP $status)" >&2
                        exit 1
                        ;;
                esac
                [ -s "$file" ] || exit 0
                if [ -n "$expression" ]; then
                    "$jq" -r "$expression" "$file"
                    exit
                fi
                cat "$file"
            }
            run_download() {
                local id=$1 name="" dir=.
                shift
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        -n | --name) name=$2; shift ;;
                        -D | --dir) dir=$2; shift ;;
                        --repo | -R) shift ;;
                        *) exit 97 ;;
                    esac
                    shift
                done
                local from="$replies/artifacts/$id/$name"
                if [ -z "$name" ] || [ ! -d "$from" ]; then
                    echo "no artifact matches any of the names or patterns provided" >&2
                    exit 1
                fi
                mkdir -p "$dir"
                cp -R "$from/." "$dir/"
            }
            run_view() {
                local job="" log=0
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        --job | -j) job=$2; shift ;;
                        --log) log=1 ;;
                        --repo | -R) shift ;;
                        *) exit 97 ;;
                    esac
                    shift
                done
                [ -n "$job" ] && [ "$log" -eq 1 ] || exit 97
                # As gh 2.105.0 (pkg/cmd/run/view/view.go): no job's log while its run is not completed, as a run
                # waiting for an approval is not.
                local jobs run status
                for jobs in "$replies"/GET_actions_runs_*_jobs.json; do
                    [ -f "$jobs" ] && "$jq" -e --argjson j "$job" 'any(.jobs[]; .id == $j)' "$jobs" > /dev/null 2>&1 || continue
                    run=${jobs#"$replies"/GET_actions_runs_}
                    run=${run%_jobs.json}
                    status=$("$jq" -r '.status // ""' "$replies/GET_actions_runs_$run.json" 2> /dev/null || true)
                    if [ "$status" != completed ]; then
                        echo "run $run is still in progress; logs will be available when it is complete" >&2
                        exit 1
                    fi
                done
                if [ ! -f "$replies/logs/$job.txt" ]; then
                    echo "gh: Not Found (HTTP 404)" >&2
                    exit 1
                fi
                cat "$replies/logs/$job.txt"
            }
            release_upload() {
                local files=()
                shift   # the tag
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        --repo | -R) shift ;;
                        --clobber) ;;
                        -*) exit 97 ;;
                        *) files+=("$1") ;;
                    esac
                    shift
                done
                has upload-fails && exit 9
                mkdir -p "$replies/uploaded"
                cp "${files[@]}" "$replies/uploaded/"
                has tag-moves-after-upload && : > "$replies/.tag-moved"
                has draft-changes-after-upload && : > "$replies/.draft-changed"
                return 0
            }
            release_download() {
                local patterns=() dir=. from="$replies/uploaded" pattern file
                shift   # the tag
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        -p | --pattern) patterns+=("$2"); shift ;;
                        -D | --dir) dir=$2; shift ;;
                        --repo | -R) shift ;;
                        *) exit 97 ;;
                    esac
                    shift
                done
                [ ! -d "$replies/published" ] || from="$replies/published"
                mkdir -p "$dir"
                for pattern in "${patterns[@]}"; do
                    for file in "$from"/$pattern; do
                        [ -f "$file" ] || { echo "no assets match the file pattern" >&2; exit 1; }
                        cp "$file" "$dir/"
                        case "$file" in
                            *.zip) has download-differs && printf 'x' | dd of="$dir/${file##*/}" bs=1 seek=0 conv=notrunc 2> /dev/null ;;
                            *.dmg) has image-download-differs && printf 'x' | dd of="$dir/${file##*/}" bs=1 seek=0 conv=notrunc 2> /dev/null ;;
                        esac
                    done
                done
            }
            case "${1:-} ${2:-}" in
                "api "*) shift; api "$@" ;;
                "run download") shift 2; run_download "$@" ;;
                "run view") shift 2; run_view "$@" ;;
                "release upload") shift 2; release_upload "$@" ;;
                "release download") shift 2; release_download "$@" ;;
                *) exit 97 ;;
            esac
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
                    listed=ABCDEF0123456789ABCDEF0123456789ABCDEF01
                    has identity-other-hash && listed=FEDCBA9876543210FEDCBA9876543210FEDCBA98
                    echo "  1) $listed \"$APPLE_DEVELOPER_IDENTITY\""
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
                    has delete-keychain-fails && exit 50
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
                # Only a certificate the codesign stand-in wrote decodes; the CA and the root have their own hashes.
                certificate=$(cat "$file")
                case "$certificate" in
                    "stand-in leaf") ;;
                    "stand-in ca" | "stand-in root") ;;
                    *)
                        echo "Could not find or decode certificate" >&2
                        exit 1
                        ;;
                esac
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
                    if [ "$der" -eq 1 ] && [ "$certificate" != "stand-in leaf" ]; then
                        hash=11:22:33:44:55:66:77:88:99:00:11:22:33:44:55:66:77:88:99:00
                    fi
                    label="sha1 Fingerprint"
                    if has old-openssl || has spaced-openssl; then
                        label="SHA1 Fingerprint"
                    fi
                    if [ "$der" -eq 0 ] && has fingerprint-unreadable; then
                        echo "$label="
                        exit 0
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
                */Contents/MacOS/MacMosh)
                    has sdk-26 && sdk=26.5
                    has sdk-26-both && sdk=26.5
                    has sdk-27 && sdk=27.0
                    ;;
                */Contents/Helpers/macmosh) has sdk-26-both && sdk=26.0 ;;
            esac
            printf '%s\n' "$path:" "Load command 9" "      cmd LC_BUILD_VERSION" "  cmdsize 32" " platform 1" \
                "    minos 15.0" "      sdk $sdk" "   ntools 1"
            """#),
        // The real plutil, unlogged (it reads and writes only files). With plutil-errors-on-stdout it answers as the
        // macos-15 runner's did (seen in CI on pull request #206): an error goes to stdout, and the exit status is kept.
        ("plutil", #"""
            #!/bin/bash
            \#(has)
            if has plutil-errors-on-stdout; then
                answer=$(/usr/bin/plutil "$@" 2>&1)
                status=$?
                [ -z "$answer" ] || printf '%s\n' "$answer"
                exit "$status"
            fi
            exec /usr/bin/plutil "$@"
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
        has login-trial && echo "MACMOSH_LOGIN_TRIAL" >> "$app/Contents/MacOS/MacMosh"
        has wrong-version && version=0.0.9
        printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
            '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
            '<plist version="1.0"><dict>' \
            "<key>CFBundleShortVersionString</key><string>$version</string>" \
            '</dict></plist>' > "$app/Contents/Info.plist"
        echo "build-app.sh: built $app (stand-in)"
        """#
}
