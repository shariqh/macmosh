#!/bin/bash
# The release's tag gate (issue #36; docs/superpowers/specs/2026-11-27-release-from-github-design.md, section 3).
#
#   scripts/release-tag-gate.sh context --ref <ref> --sha <commit> --output <file> [--zip <MacMosh-unsigned.zip>]
#       in the producer ("Release inputs") and again in the protected workflow's hand-off checks: refuses a ref that
#       is neither refs/tags/vX.Y.Z (a release) nor refs/heads/main (a trial), a checkout not at <commit>, a release
#       tag that is lightweight or names another commit, a version in Sources/MacMoshKit/MacMoshKit.swift that is not
#       the tag's, and uncommitted changes; with --zip, a zip that does not hold exactly the app's six files. Then it
#       writes the release context to <file>.
#   scripts/release-tag-gate.sh authorize --context <file> --event <event> --head-branch <branch> --head-sha <commit>
#                                         --main <ref> --workflow-sha <commit> --evidence <file>
#       in the protected workflow's first job, from main's workflow commit: the kind comes from the producer run's
#       event alone; the context must be one this gate wrote, of that kind and commit; a release's annotated tag must
#       be the one the producer read; the commit must be on main's first-parent history. It prints six lines,
#       kind=, tag=, version=, commit=, ref= and workflow_sha=, for $GITHUB_OUTPUT, and writes its record to
#       <file>. Its other lines go to stderr, the last of them "release-tag-gate.sh: workflow commit <sha>", which
#       scripts/release-approve.sh reads.
#
# The context (release-context.json) has exactly this shape, keys in this order, two-space indent, one key per line,
# ending in a newline; zip_sha256 only with --zip; a trial's tag and tag_object are empty strings:
#   {
#     "schema": 1,
#     "kind": "release",
#     "tag": "v0.1.0",
#     "version": "0.1.0",
#     "commit": "<40 lowercase hex>",
#     "tag_object": "<40 lowercase hex>",
#     "zip_sha256": "<64 lowercase hex>"
#   }
# Its readers (this script, the workflows' steps, scripts/release-approve.sh) read a key with sed, never jq, so the
# file must keep this shape. authorize's record has the same shape with schema, stage, kind, commit, workflow_sha.
#
# It runs on macOS and on Linux (ubuntu-latest) alike: only bash, git, sed, grep, sort, mkdir, unzip and sha256sum
# (or shasum where sha256sum is missing).
#
# Exit codes: 0 when it passed, 1 for a refusal, 2 for a usage error.
set -euo pipefail

usage() {
    printf '%s\n' \
        "usage: scripts/release-tag-gate.sh context --ref <ref> --sha <commit> --output <file> [--zip <MacMosh-unsigned.zip>]" \
        "       scripts/release-tag-gate.sh authorize --context <file> --event <event> --head-branch <branch> --head-sha <commit> --main <ref> --workflow-sha <commit> --evidence <file>" >&2
    exit 2
}

fail() {
    echo "release-tag-gate.sh: FAILED: $1" >&2
    exit 1
}

# A version is X.Y.Z, each part 0 or a number that does not start with 0.
is_version() {
    grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' <<< "$1"
}

# is_hex <text> <length>: lowercase hexadecimal of exactly that length.
is_hex() {
    grep -Eq "^[0-9a-f]{$2}\$" <<< "$1"
}

sha256_of() {
    if command -v sha256sum > /dev/null 2>&1; then
        sha256sum "$1" | sed 's/ .*//'
    else
        shasum -a 256 "$1" | sed 's/ .*//'
    fi
}

# read_key <key> <file>: the value of one key of a file in the context's shape.
read_key() {
    sed -n "s/^  \"$1\": \"\{0,1\}\([^\",]*\)\"\{0,1\},\{0,1\}\$/\1/p" "$2"
}

# write_context <kind> <tag> <version> <commit> <tag object> [<zip sha256>]
write_context() {
    printf '{\n'
    printf '  "schema": 1,\n'
    printf '  "kind": "%s",\n' "$1"
    printf '  "tag": "%s",\n' "$2"
    printf '  "version": "%s",\n' "$3"
    printf '  "commit": "%s",\n' "$4"
    if [ -n "${6:-}" ]; then
        printf '  "tag_object": "%s",\n' "$5"
        printf '  "zip_sha256": "%s"\n' "$6"
    else
        printf '  "tag_object": "%s"\n' "$5"
    fi
    printf '}\n'
}

app_version() {
    sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' Sources/MacMoshKit/MacMoshKit.swift 2> /dev/null || true
}

# The files of MacMosh.app (build-app.sh; the last is written by signing the bundle). Exact, never a pattern: the zip
# is made with ditto --norsrc --noextattr --noacl, which writes no ._ entries.
allowed="MacMosh.app/Contents/Info.plist
MacMosh.app/Contents/MacOS/MacMosh
MacMosh.app/Contents/Helpers/macmosh
MacMosh.app/Contents/Resources/Assets.car
MacMosh.app/Contents/Resources/AppIcon.icns
MacMosh.app/Contents/_CodeSignature/CodeResources"

# zip_difference <zip>: prints the first entry that differs from the allowlist, or nothing.
zip_difference() {
    local listing entry seen=""
    if ! listing=$(unzip -Z1 "$1" 2> /dev/null); then
        echo "the zip could not be listed"
        return 0
    fi
    while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        case "/$entry/" in
            //* | */../*)
                echo "$entry"
                return 0
                ;;
        esac
        case "$entry" in */) continue ;; esac
        if ! grep -qxF -- "$entry" <<< "$allowed" || grep -qxF -- "$entry" <<< "$seen"; then
            echo "$entry"
            return 0
        fi
        seen="$seen$entry
"
    done <<< "$listing"
    while IFS= read -r entry; do
        if ! grep -qxF -- "$entry" <<< "$seen"; then
            echo "$entry"
            return 0
        fi
    done <<< "$allowed"
}

context_mode() {
    local ref="" sha="" output="" zip="" zip_given=0
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --ref | --sha | --output | --zip)
                if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                    usage
                fi
                case "$1" in
                    --ref) ref=$2 ;;
                    --sha) sha=$2 ;;
                    --output) output=$2 ;;
                    --zip)
                        zip=$2
                        zip_given=1
                        ;;
                esac
                shift
                ;;
            *) usage ;;
        esac
        shift
    done
    if [ -z "$ref" ] || [ -z "$sha" ] || [ -z "$output" ]; then
        usage
    fi

    local kind tag="" version head peeled tag_object="" zip_sha="" changes difference
    case "$ref" in
        refs/heads/main) kind=trial ;;
        refs/tags/v*)
            tag=${ref#refs/tags/}
            is_version "${tag#v}" || fail "the ref $ref is neither refs/tags/vX.Y.Z nor refs/heads/main."
            kind=release
            ;;
        *) fail "the ref $ref is neither refs/tags/vX.Y.Z nor refs/heads/main." ;;
    esac
    is_hex "$sha" 40 || fail "$sha is not a full commit SHA."
    head=$(git rev-parse HEAD)
    [ "$head" = "$sha" ] || fail "the checkout is at $head, not $sha."
    if [ "$kind" = release ]; then
        git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null || fail "the tag $tag is not in this checkout."
        [ "$(git cat-file -t "refs/tags/$tag")" = tag ] || fail "$tag is a lightweight tag; a release tag is annotated (git tag -a)."
        peeled=$(git rev-parse "refs/tags/$tag^{commit}")
        [ "$peeled" = "$sha" ] || fail "the tag $tag names $peeled, not $sha."
        tag_object=$(git rev-parse "refs/tags/$tag")
    fi
    version=$(app_version)
    [ -n "$version" ] || fail "could not read the app's version from Sources/MacMoshKit/MacMoshKit.swift."
    if [ "$kind" = release ] && [ "$version" != "${tag#v}" ]; then
        fail "the tag says ${tag#v}, but Sources/MacMoshKit/MacMoshKit.swift says $version."
    fi
    if ! changes=$(git status --porcelain) || [ -n "$changes" ]; then
        fail "the checkout has changes that are not committed."
    fi
    if [ "$zip_given" -eq 1 ]; then
        [ -f "$zip" ] || fail "$zip does not exist."
        difference=$(zip_difference "$zip")
        [ -z "$difference" ] || fail "the zip does not hold exactly the app's files (first difference: $difference)."
        zip_sha=$(sha256_of "$zip")
    fi

    case "$output" in */*) mkdir -p "${output%/*}" ;; esac
    write_context "$kind" "$tag" "$version" "$sha" "$tag_object" "$zip_sha" > "$output"
    if [ "$kind" = release ]; then
        echo "release-tag-gate.sh: release $tag at $sha (version $version)"
    else
        echo "release-tag-gate.sh: trial main at $sha (version $version)"
    fi
    if [ "$zip_given" -eq 1 ]; then
        echo "release-tag-gate.sh: zip sha256 $zip_sha"
    fi
}

# is_context <file>: the file is exactly what write_context writes, with values of the right shape.
is_context() {
    local file=$1 kind tag version commit tag_object zip expected actual
    [ -f "$file" ] || return 1
    kind=$(read_key kind "$file")
    tag=$(read_key tag "$file")
    version=$(read_key version "$file")
    commit=$(read_key commit "$file")
    tag_object=$(read_key tag_object "$file")
    zip=$(read_key zip_sha256 "$file")
    is_version "$version" || return 1
    is_hex "$commit" 40 || return 1
    case "$kind" in
        release)
            [ "$tag" = "v$version" ] || return 1
            is_hex "$tag_object" 40 || return 1
            ;;
        trial)
            [ -z "$tag" ] && [ -z "$tag_object" ] || return 1
            ;;
        *) return 1 ;;
    esac
    if grep -q '^  "zip_sha256": ' "$file"; then
        is_hex "$zip" 64 || return 1
    fi
    expected=$(write_context "$kind" "$tag" "$version" "$commit" "$tag_object" "$zip"; printf x)
    actual=$(sed -n p "$file"; printf x)
    [ "$expected" = "$actual" ]
}

authorize_mode() {
    local context="" event="" branch="" head_sha="" main="" workflow_sha="" evidence="" given=""
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --context | --event | --head-branch | --head-sha | --main | --workflow-sha | --evidence)
                [ "$#" -ge 2 ] || usage
                case "$1" in
                    --context) context=$2 ;;
                    --event) event=$2 ;;
                    --head-branch) branch=$2 ;;
                    --head-sha) head_sha=$2 ;;
                    --main) main=$2 ;;
                    --workflow-sha) workflow_sha=$2 ;;
                    --evidence) evidence=$2 ;;
                esac
                given="$given $1"
                shift
                ;;
            *) usage ;;
        esac
        shift
    done
    local option
    for option in --context --event --head-branch --head-sha --main --workflow-sha --evidence; do
        case "$given " in *" $option "*) ;; *) usage ;; esac
    done
    if [ -z "$context" ] || [ -z "$main" ] || [ -z "$evidence" ]; then
        usage
    fi

    local kind tag="" ctx_kind ctx_tag ctx_version ctx_commit ctx_object first_parent head
    if [ "$event" = push ] && [ "${branch#v}" != "$branch" ] && is_version "${branch#v}"; then
        kind=release
        tag=$branch
    elif [ "$event" = workflow_dispatch ] && [ "$branch" = main ]; then
        kind=trial
    else
        fail "the producer run's event $event on $branch is neither a pushed release tag nor a hand-started run on main."
    fi
    is_context "$context" || fail "$context is not a release context this gate wrote."
    ctx_kind=$(read_key kind "$context")
    ctx_tag=$(read_key tag "$context")
    ctx_version=$(read_key version "$context")
    ctx_commit=$(read_key commit "$context")
    ctx_object=$(read_key tag_object "$context")
    [ "$ctx_kind" = "$kind" ] || fail "the context says $ctx_kind, but the event makes this a $kind."
    [ "$ctx_commit" = "$head_sha" ] || fail "the context names $ctx_commit, but the producer ran on $head_sha."
    if [ "$kind" = release ]; then
        if [ "$ctx_tag" != "$tag" ] || [ "$ctx_version" != "${tag#v}" ]; then
            fail "the context names $ctx_tag $ctx_version, but the producer ran for $branch."
        fi
        if [ "$(git cat-file -t "refs/tags/$tag" 2> /dev/null || true)" != tag ] ||
            [ "$(git rev-parse --quiet --verify "refs/tags/$tag" || true)" != "$ctx_object" ] ||
            [ "$(git rev-parse --quiet --verify "refs/tags/$tag^{commit}" || true)" != "$head_sha" ]; then
            fail "the tag $tag here is not the annotated tag the producer read (tag object or commit differs)."
        fi
    fi
    first_parent=$(git rev-list --first-parent "$main" 2> /dev/null || true)
    grep -qxF -- "$head_sha" <<< "$first_parent" || fail "the commit $head_sha is not on main's first-parent history."
    head=$(git rev-parse HEAD)
    if ! is_hex "$workflow_sha" 40 || [ "$head" != "$workflow_sha" ]; then
        fail "the checkout is at $head, not the workflow commit $workflow_sha."
    fi

    case "$evidence" in */*) mkdir -p "${evidence%/*}" ;; esac
    {
        printf '{\n'
        printf '  "schema": 1,\n'
        printf '  "stage": "authorize",\n'
        printf '  "kind": "%s",\n' "$kind"
        printf '  "commit": "%s",\n' "$head_sha"
        printf '  "workflow_sha": "%s"\n' "$workflow_sha"
        printf '}\n'
    } > "$evidence"
    local ref=refs/heads/main
    [ "$kind" = release ] && ref="refs/tags/$tag"
    printf '%s\n' "kind=$kind" "tag=$tag" "version=$ctx_version" "commit=$head_sha" "ref=$ref" "workflow_sha=$workflow_sha"
    if [ "$kind" = release ]; then
        echo "release-tag-gate.sh: release $tag at $head_sha is the annotated tag the producer read, on main's first-parent history" >&2
    else
        echo "release-tag-gate.sh: trial at $head_sha is on main's first-parent history" >&2
    fi
    echo "release-tag-gate.sh: workflow commit $workflow_sha" >&2
}

[ "$#" -ge 1 ] || usage
mode=$1
shift
case "$mode" in
    context) context_mode "$@" ;;
    authorize) authorize_mode "$@" ;;
    *) usage ;;
esac
