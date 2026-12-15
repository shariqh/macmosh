#!/bin/bash
# Checks a waiting run of the release's protected workflow before the agent approves a stage (issue #36; design
# section 4). docs/releasing.md is the agent's standing direction for when it runs this and what it does after.
#
#   scripts/release-approve.sh <run-id> sign|notarize|publish
#
# The agent runs it before each of the three approvals, from a clean checkout of main at the run's workflow commit
# (the commit authorize recorded; check 9 below names it when the checkout is elsewhere). It never approves: it makes
# only GET requests (gh api, a job's log included, and gh run download), compares named fields, and prints either the approval
# comment, one line on stdout, or the one check that failed, one line on stderr ("release-approve.sh: refused: ...").
#
# The checks, every stage: the run is of .github/workflows/macos-release-protected.yml, started by workflow_run, titled
# "release run <producer run>.<attempt>"; exactly one environment waits, macos-release, and this account may approve
# it; the waiting job is the stage's; the producer run is of .github/workflows/macos-release.yml in this repository,
# succeeded, at that attempt; its event is a push of a vX.Y.Z tag (any other run is refused), and
# its release context agrees; authorize's record of the workflow commit is this checkout; a release's annotated tag is
# unchanged, and its message names a merged pull request whose merge commit is the tagged commit, which changed the
# version and passed both CI checks; the commit and the workflow commit are on main's first-parent history, in that order, and every
# commit between them that touches .github/ or scripts/ came from a merged pull request
# whose two checks passed (this assumes squash merges), and a check not finished yet is refused as such once no
# completed check has failed; every earlier job and every "Check ..." step succeeded. Then by stage: sign, the zip
# verify-handoff checked is the producer's, and its context is this run's tag, commit and version; notarize, Sign's named check steps, the keychain's removal
# and the steps that made, signed and checked the disk image succeeded;
# publish, Notarize's evidence for the app and the disk image (Accepted, stapled, Gatekeeper, the copies, the disk image's
# app is the notarized app) and verify-publication's two checksums agree,
# no release or draft has the tag, and no higher version is published. The evidence comes from the run's artifact when
# GitHub lists it, otherwise from fixed lines of the job's log; on success stderr says which was used.
#
# A CI check is the newest check run of its name that GitHub Actions made (app.slug github-actions), as main's branch
# rule requires; one of that name from another app is ignored. Each list (the run's jobs and artifacts, a commit's check
# runs) is read as one page of 100, and a reply whose total_count is not the number of entries it lists is refused.
#
# Exit codes: 0 with the comment printed, 1 for a refusal, 2 for a usage error.
set -euo pipefail

usage() {
    echo "usage: scripts/release-approve.sh <run-id> sign|notarize|publish" >&2
    exit 2
}

refuse() {
    echo "release-approve.sh: refused: $1" >&2
    exit 1
}

[ "$#" -eq 2 ] || usage
run_id=$1
stage=$2
case "$run_id" in
    "" | *[!0-9]*) usage ;;
esac
case "$stage" in
    sign) stage_job=Sign ;;
    notarize) stage_job=Notarize ;;
    publish) stage_job=Publish ;;
    *) usage ;;
esac

cd "$(dirname "$0")/.."

url=$(git config --get remote.origin.url || true)
repo=$(sed -nE 's#^(https://github\.com/|git@github\.com:)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$#\2#p' <<< "$url")
repo=${repo%.git}
[ -n "$repo" ] || refuse "origin is not a GitHub repository."

base=${TMPDIR:-/tmp}
work=$(mktemp -d "${base%/}/macmosh-approve.XXXXXXXX")
tidy() {
    mkdir -p "$HOME/.Trash" && mv "$work" "$HOME/.Trash/" || true
}
trap tidy EXIT

tab=$'\t'
# What each reply must hold. A field that is missing, or of another type, becomes the line "missing<TAB><field>".
# shellcheck disable=SC2016 # jq text, not shell
jq_defs='
def clean: tostring | gsub("[\t\n\r]"; " ");
def present($p): (if ($p | length) == 1 then . else (try getpath($p[:-1]) catch null) end) as $parent
    | ($parent | type) == "object" and ($parent | has($p[-1]));
def has_type($p; $types): present($p) and (((try getpath($p) catch null) | type) as $t | any($types[]; . == $t));
def text($p): getpath($p) | if . == null then "" else clean end;
def field($label; $p; $types): if has_type($p; $types) then "\($label)\t\(text($p))" else "missing\t\($label)" end;
'

# ask <path> <file> <jq filter> [<sentence>]: GitHub's reply to repos/<repo>/<path>, through the filter, into <file>;
# when GitHub does not answer, the refusal is <sentence>, or else that it could not be read.
ask() {
    local path=$1 out=$2 filter=$3 shown=${1%%\?*} missing
    if ! gh api "repos/$repo/$path" --jq "$jq_defs $filter" > "$out" 2> "$work/gh.err"; then
        refuse "${4:-could not read $shown from GitHub.}"
    fi
    missing=$(awk -F'\t' '$1 == "missing" { print $2; exit }' "$out")
    [ -z "$missing" ] || refuse "GitHub's reply to $shown has no $missing."
}

# one_page <file> <whose> <what>: the reply's line "total<TAB><total_count><TAB><entries>" shows the whole list, GitHub's
# count of it being the number of entries the reply holds. A longer list is refused, not read page by page.
one_page() {
    local total held
    total=$(awk -F'\t' '$1 == "total" { print $2; exit }' "$1")
    held=$(awk -F'\t' '$1 == "total" { print $3; exit }' "$1")
    if [ -z "$total" ] || [ "$total" != "$held" ]; then
        refuse "$2 has $total $3 and GitHub's reply lists $held; this script reads only one page of 100."
    fi
}

# value <file> <label>: the first value of that label.
value() {
    awk -F'\t' -v key="$2" '$1 == key { print substr($0, length(key) + 2); exit }' "$1"
}

is_hex() {
    grep -Eq "^[0-9a-f]{$2}\$" <<< "$1"
}

is_version() {
    grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' <<< "$1"
}

# read_key <key> <file>: one key of a file in the release context's one-key-per-line shape.
read_key() {
    sed -n "s/^  \"$1\": \"\{0,1\}\([^\",]*\)\"\{0,1\},\{0,1\}\$/\1/p" "$2"
}

# is_context <file>: exactly the shape scripts/release-tag-gate.sh writes.
is_context() {
    local file=$1 kind tag version commit object zip expected actual
    [ -f "$file" ] || return 1
    kind=$(read_key kind "$file")
    tag=$(read_key tag "$file")
    version=$(read_key version "$file")
    commit=$(read_key commit "$file")
    object=$(read_key tag_object "$file")
    zip=$(read_key zip_sha256 "$file")
    is_version "$version" && is_hex "$commit" 40 || return 1
    case "$kind" in
        release) [ "$tag" = "v$version" ] && is_hex "$object" 40 || return 1 ;;
        *) return 1 ;;
    esac
    if grep -q '^  "zip_sha256": ' "$file"; then
        is_hex "$zip" 64 || return 1
    fi
    expected=$(
        printf '{\n  "schema": 1,\n  "kind": "%s",\n  "tag": "%s",\n  "version": "%s",\n  "commit": "%s",\n' \
            "$kind" "$tag" "$version" "$commit"
        if [ -n "$zip" ]; then
            printf '  "tag_object": "%s",\n  "zip_sha256": "%s"\n}\n' "$object" "$zip"
        else
            printf '  "tag_object": "%s"\n}\n' "$object"
        fi
        printf x
    )
    actual=$(sed -n p "$file"; printf x)
    [ "$expected" = "$actual" ]
}

# The artifacts of run <run-id> GitHub lists; evidence <name> downloads one into $work/<name>, or returns 1.
listed() {
    awk -F'\t' -v name="$1" '$1 == "artifacts[].name" && $2 == name { found = 1 } END { exit found ? 0 : 1 }' "$work/artifacts.txt"
}
download() {
    gh run download "$1" -n "$2" -D "$work/$2" --repo "$repo" > /dev/null 2>&1
}

# log_text <job name>: the text of that job's log lines (after the byte order mark and "<time> "), or nothing. The
# job-logs endpoint answers for a finished job while its run waits; gh run view --log refuses until the whole run is
# complete. Real logs colour their step headers, so gh prints them only with --allow-escape-sequences.
log_text() {
    local id
    id=$(awk -F'\t' -v name="$1" '$1 == "job" && $3 == name { print $2; exit }' "$work/jobs.txt")
    [ -n "$id" ] || return 0
    gh api "repos/$repo/actions/jobs/$id/logs" --allow-escape-sequences 2> /dev/null | tr -d '\r' |
        LC_ALL=C sed -E $'s/^(\xef\xbb\xbf)?[^ ]* //' || true
}

short() {
    printf '%s' "${1:0:8}"
}

# note <line>: which evidence was read, printed on stderr only when every check passed, so a refusal stays one line.
read_from=""
note() {
    read_from="$read_from${read_from:+$'\n'}$1"
}

# 1 to 3: the run.
ask "actions/runs/$run_id" "$work/run.txt" \
    'field("path"; ["path"]; ["string"]), field("event"; ["event"]; ["string"]), field("display_title"; ["display_title"]; ["string"])'
[ "$(value "$work/run.txt" path)" = .github/workflows/macos-release-protected.yml ] ||
    refuse "run $run_id is not a run of .github/workflows/macos-release-protected.yml."
event=$(value "$work/run.txt" event)
[ "$event" = workflow_run ] || refuse "run $run_id was started by $event, not workflow_run."
title=$(value "$work/run.txt" display_title)
producer=$(sed -nE 's/^release run ([0-9]+)\.([0-9]+)$/\1/p' <<< "$title")
attempt=$(sed -nE 's/^release run ([0-9]+)\.([0-9]+)$/\2/p' <<< "$title")
[ -n "$producer" ] && [ -n "$attempt" ] || refuse "run $run_id is titled \"$title\", which names no producer run."

# 4: exactly one waiting environment, macos-release, which this account may approve.
ask "actions/runs/$run_id/pending_deployments" "$work/pending.txt" \
    'if type != "array" then "missing\tlist of waiting environments" else "count\t\(length)", (.[] | field("environment.name"; ["environment", "name"]; ["string"]), field("current_user_can_approve"; ["current_user_can_approve"]; ["boolean"])) end'
count=$(value "$work/pending.txt" count)
names=$(awk -F'\t' '$1 == "environment.name" { printf "%s%s", sep, $2; sep = ", " }' "$work/pending.txt")
if [ "$count" != 1 ] || [ "$names" != macos-release ]; then
    refuse "run $run_id waits on $count environment(s) (${names:-none}), not exactly macos-release."
fi
[ "$(value "$work/pending.txt" current_user_can_approve)" = true ] || refuse "this account cannot approve run $run_id."

# 5: the one waiting job is the stage's.
# shellcheck disable=SC2016 # jq text, not shell
ask "actions/runs/$run_id/jobs?per_page=100" "$work/jobs.txt" '
if has_type(["total_count"]; ["number"]) | not then "missing\ttotal_count"
elif has_type(["jobs"]; ["array"]) | not then "missing\tjobs"
else "total\t\(text(["total_count"]))\t\(.jobs | length)", (.jobs[] |
  if has_type(["id"]; ["number"]) | not then "missing\tjobs[].id"
  elif has_type(["name"]; ["string"]) | not then "missing\tjobs[].name"
  elif has_type(["status"]; ["string"]) | not then "missing\tjobs[].status"
  elif has_type(["conclusion"]; ["string", "null"]) | not then "missing\tjobs[].conclusion"
  elif has_type(["steps"]; ["array"]) | not then "missing\tjobs[].steps"
  else "job\t\(text(["id"]))\t\(text(["name"]))\t\(text(["status"]))\t\(text(["conclusion"]))",
    (text(["name"]) as $job | .steps[] |
      if has_type(["name"]; ["string"]) | not then "missing\tjobs[].steps[].name"
      elif has_type(["conclusion"]; ["string", "null"]) | not then "missing\tjobs[].steps[].conclusion"
      else "step\t\($job)\t\(text(["name"]))\t\(text(["conclusion"]))" end)
  end)
end'
one_page "$work/jobs.txt" "run $run_id" jobs
waiting=$(awk -F'\t' '$1 == "job" && $4 == "waiting" { printf "%s%s", sep, $3; sep = ", " }' "$work/jobs.txt")
[ "$waiting" = "$stage_job" ] || refuse "run $run_id waits at ${waiting:-nothing}, not at $stage_job."

# 6: the producer run.
ask "actions/runs/$producer" "$work/producer.txt" \
    'field("path"; ["path"]; ["string"]), field("head_repository.full_name"; ["head_repository", "full_name"]; ["string"]), field("conclusion"; ["conclusion"]; ["string"]), field("run_attempt"; ["run_attempt"]; ["number"]), field("event"; ["event"]; ["string"]), field("head_branch"; ["head_branch"]; ["string"]), field("head_sha"; ["head_sha"]; ["string"])'
[ "$(value "$work/producer.txt" path)" = .github/workflows/macos-release.yml ] ||
    refuse "producer run $producer is not a run of .github/workflows/macos-release.yml."
from=$(value "$work/producer.txt" head_repository.full_name)
[ "$from" = "$repo" ] || refuse "producer run $producer ran from $from, not $repo."
ended=$(value "$work/producer.txt" conclusion)
[ "$ended" = success ] || refuse "producer run $producer ended $ended, not success."
at=$(value "$work/producer.txt" run_attempt)
[ "$at" = "$attempt" ] || refuse "producer run $producer is at attempt $at, not $attempt."

# 7: a release, from the producer's event alone: a push of a vX.Y.Z tag. Any other run is refused.
producer_event=$(value "$work/producer.txt" event)
branch=$(value "$work/producer.txt" head_branch)
producer_sha=$(value "$work/producer.txt" head_sha)
tag=""
if [ "$producer_event" = push ] && [ "${branch#v}" != "$branch" ] && is_version "${branch#v}"; then
    kind=release
    tag=$branch
else
    refuse "producer run $producer's event $producer_event on $branch is not a pushed release tag."
fi

# 8: the producer's release context.
download "$producer" release-context || refuse "producer run $producer's release context is missing."
context="$work/release-context/release-context.json"
is_context "$context" || refuse "producer run $producer's release context is not in the gate's shape."
ctx_kind=$(read_key kind "$context")
[ "$ctx_kind" = "$kind" ] || refuse "producer run $producer's release context says $ctx_kind."
commit=$(read_key commit "$context")
[ "$commit" = "$producer_sha" ] || refuse "producer run $producer's release context names $commit, not $producer_sha."
[ "$(read_key tag "$context")" = "$tag" ] ||
    refuse "producer run $producer's release context names $(read_key tag "$context"), not $tag."
version=$(read_key version "$context")
tag_object=$(read_key tag_object "$context")
producer_zip=$(read_key zip_sha256 "$context")
escaped_version=${version//./\\.}

# 9: the workflow commit, from authorize's record: its artifact, or else its log line. Never the run's head_sha.
ask "actions/runs/$run_id/artifacts?per_page=100" "$work/artifacts.txt" \
    'if has_type(["total_count"]; ["number"]) | not then "missing\ttotal_count"
elif has_type(["artifacts"]; ["array"]) | not then "missing\tartifacts"
else "total\t\(text(["total_count"]))\t\(.artifacts | length)", (.artifacts[] | field("artifacts[].name"; ["name"]; ["string"])) end'
one_page "$work/artifacts.txt" "run $run_id" artifacts
workflow_sha=""
if listed evidence-authorize && download "$run_id" evidence-authorize; then
    record="$work/evidence-authorize/evidence-authorize.json"
    expected=$(printf '{\n  "schema": 1,\n  "stage": "authorize",\n  "kind": "%s",\n  "commit": "%s",\n  "workflow_sha": "%s"\n}\nx' \
        "$(read_key kind "$record")" "$(read_key commit "$record")" "$(read_key workflow_sha "$record")")
    [ "$expected" = "$(sed -n p "$record"; printf x)" ] || refuse "authorize's record is not in its shape."
    [ "$(read_key kind "$record")" = "$kind" ] || refuse "authorize's record says $(read_key kind "$record"), not $kind."
    [ "$(read_key commit "$record")" = "$commit" ] || refuse "authorize's record names $(read_key commit "$record"), not $commit."
    workflow_sha=$(read_key workflow_sha "$record")
    note "read evidence-authorize from the artifact"
else
    workflow_sha=$(log_text "Authorize trusted release source" |
        sed -nE 's/^release-tag-gate\.sh: workflow commit ([0-9a-f]{40})$/\1/p' | sed -n '$p')
    [ -z "$workflow_sha" ] || note "read evidence-authorize from the job log"
fi
[ -n "$workflow_sha" ] || refuse "authorize left no record of its workflow commit."
is_hex "$workflow_sha" 40 || refuse "authorize's record names no workflow commit."
head=$(git rev-parse HEAD)
[ "$head" = "$workflow_sha" ] ||
    refuse "this checkout is at $head, not the run's workflow commit $workflow_sha; check out main at $workflow_sha first."
changed=$(git status --porcelain --untracked-files=no) || refuse "could not read this checkout's status."
[ -z "$changed" ] || refuse "this checkout has changes that are not committed; run it from a clean checkout of main at $workflow_sha."

# checks_passed <commit>: the newest check (macos-15) and check (macos-26) that GitHub Actions made on it succeeded;
# prints "failed<TAB><name>" for the first that completed without success, or else "unfinished<TAB><name>" for the first
# that has not completed or is not there yet (issue #302). A check run of that name from another app is ignored: it
# neither passes nor fails one.
checks_passed() {
    local sha=$1 name newest unfinished=""
    ask "commits/$sha/check-runs?per_page=100" "$work/checks-$sha.txt" '
if has_type(["total_count"]; ["number"]) | not then "missing\ttotal_count"
elif has_type(["check_runs"]; ["array"]) | not then "missing\tcheck_runs"
else "total\t\(text(["total_count"]))\t\(.check_runs | length)", (.check_runs[] |
  if has_type(["id"]; ["number"]) | not then "missing\tcheck_runs[].id"
  elif has_type(["name"]; ["string"]) | not then "missing\tcheck_runs[].name"
  elif has_type(["app", "slug"]; ["string"]) | not then "missing\tcheck_runs[].app.slug"
  elif has_type(["status"]; ["string"]) | not then "missing\tcheck_runs[].status"
  elif has_type(["conclusion"]; ["string", "null"]) | not then "missing\tcheck_runs[].conclusion"
  else "run\t\(text(["id"]))\t\(text(["name"]))\t\(text(["status"]))\t\(text(["conclusion"]))\t\(text(["app", "slug"]))" end)
end'
    one_page "$work/checks-$sha.txt" "$(short "$sha")" "check runs"
    for name in "check (macos-15)" "check (macos-26)"; do
        newest=$(awk -F'\t' -v name="$name" '$1 == "run" && $3 == name && $6 == "github-actions"' "$work/checks-$sha.txt" |
            sort -t "$tab" -k2,2n | sed -n '$p' | cut -f4,5)
        if [ "${newest%%"$tab"*}" != completed ]; then
            [ -n "$unfinished" ] || unfinished=$name
        elif [ "${newest#*"$tab"}" != success ]; then
            echo "failed$tab$name"
            return 0
        fi
    done
    [ -z "$unfinished" ] || echo "unfinished$tab$unfinished"
}

# unfinished <result of checks_passed> <commit>: keeps the first check that has not finished, which a later run may
# pass. It is refused only after check 13, so a completed failure on any commit checked is named first.
not_finished=""
unfinished() {
    [ -n "$not_finished" ] || [ "${1%%"$tab"*}" != unfinished ] ||
        not_finished="${1#*"$tab"} has not finished on $(short "$2"); run this again when it has."
}

# 10 and 11: the release's tag and its pull request.
ask "git/ref/tags/$tag" "$work/ref.txt" 'field("object.type"; ["object", "type"]; ["string"]), field("object.sha"; ["object", "sha"]; ["string"])'
[ "$(value "$work/ref.txt" object.type)" = tag ] || refuse "the tag $tag is not annotated."
[ "$(value "$work/ref.txt" object.sha)" = "$tag_object" ] || refuse "the tag $tag is another tag object now."
ask "git/tags/$tag_object" "$work/tag.txt" \
    'field("object.type"; ["object", "type"]; ["string"]), field("object.sha"; ["object", "sha"]; ["string"]), field("message"; ["message"]; ["string"])'
tagged=$(value "$work/tag.txt" object.sha)
if [ "$(value "$work/tag.txt" object.type)" != commit ] || [ "$tagged" != "$commit" ]; then
    refuse "the tag $tag is on $tagged, not $commit."
fi
message=$(value "$work/tag.txt" message | sed 's/[[:space:]]*$//')
number=$(sed -nE "s/^MacMosh $escaped_version \\(#([0-9]+)\\)\$/\\1/p" <<< "$message")
[ -n "$number" ] || refuse "the tag's message names no pull request (\"$message\")."

ask "pulls/$number" "$work/pull.txt" \
    'field("merged_at"; ["merged_at"]; ["string", "null"]), field("merge_commit_sha"; ["merge_commit_sha"]; ["string", "null"])'
[ -n "$(value "$work/pull.txt" merged_at)" ] || refuse "pull request #$number is not merged."
merged_as=$(value "$work/pull.txt" merge_commit_sha)
[ "$merged_as" = "$commit" ] || refuse "pull request #$number was merged as $merged_as, not $commit."
if ! after_file=$(git show "$commit:Sources/MacMoshKit/MacMoshKit.swift" 2> /dev/null); then
    refuse "the commit $(short "$commit") is not in this checkout's history."
fi
after=$(sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p' <<< "$after_file")
before=$( (git show "$commit^1:Sources/MacMoshKit/MacMoshKit.swift" 2> /dev/null || true) |
    sed -n 's/^ *public static let version = "\([0-9][0-9.]*\)".*/\1/p')
if [ "$after" != "$version" ] || [ "$before" = "$after" ]; then
    refuse "$(short "$commit") does not change the version (it says ${before:-nothing} before and ${after:-nothing} after)."
fi
failed=$(checks_passed "$commit")
unfinished "$failed" "$commit"
[ "${failed%%"$tab"*}" != failed ] || refuse "${failed#*"$tab"} did not succeed on $(short "$commit")."

# 12: both commits on main's first-parent history, as origin has it now.
git fetch --quiet origin main > /dev/null 2>&1 || refuse "could not fetch main from origin."
first_parent=$(git rev-list --first-parent refs/remotes/origin/main 2> /dev/null || true)
grep -qxF -- "$commit" <<< "$first_parent" || refuse "$(short "$commit") is not on main's first-parent history."
grep -qxF -- "$workflow_sha" <<< "$first_parent" || refuse "$(short "$workflow_sha") is not on main's first-parent history."
git merge-base --is-ancestor "$commit" "$workflow_sha" 2> /dev/null ||
    refuse "the workflow commit $(short "$workflow_sha") is not $(short "$commit") or a commit after it on main."

# 13: every commit between them that touches .github/ or scripts/ came from a merged pull request whose two checks
# passed. Each commit on main is one squash-merged pull request's merge_commit_sha.
between=$(git rev-list --first-parent "$commit..$workflow_sha" -- .github scripts) ||
    refuse "could not list the commits between $(short "$commit") and $(short "$workflow_sha")."
for sha in $between; do
    ask "commits/$sha/pulls" "$work/pulls-$sha.txt" '
if type != "array" then "missing\tlist of pull requests" else .[] |
  if has_type(["merged_at"]; ["string", "null"]) | not then "missing\tmerged_at"
  elif has_type(["merge_commit_sha"]; ["string", "null"]) | not then "missing\tmerge_commit_sha"
  else "pull\t\(text(["merged_at"]))\t\(text(["merge_commit_sha"]))" end
end' "$(short "$sha") changed .github/ or scripts/ without a merged pull request whose two checks passed."
    if ! awk -F'\t' -v sha="$sha" '$1 == "pull" && $2 != "" && $3 == sha { found = 1 } END { exit found ? 0 : 1 }' "$work/pulls-$sha.txt"; then
        refuse "$(short "$sha") changed .github/ or scripts/ without a merged pull request whose two checks passed."
    fi
    failed=$(checks_passed "$sha")
    unfinished "$failed" "$sha"
    [ "${failed%%"$tab"*}" != failed ] ||
        refuse "$(short "$sha") changed .github/ or scripts/ without a merged pull request whose two checks passed."
done
[ -z "$not_finished" ] || refuse "$not_finished"

# 14: every job before the stage's succeeded, and so did each of their "Check ..." steps.
case "$stage" in
    sign) earlier="Authorize trusted release source|Verify handoff" ;;
    notarize) earlier="Authorize trusted release source|Verify handoff|Sign" ;;
    publish) earlier="Authorize trusted release source|Verify handoff|Sign|Notarize|Verify publication" ;;
esac
succeeded=""
old_ifs=$IFS
IFS='|'
for job in $earlier; do
    IFS=$old_ifs
    ended=$(awk -F'\t' -v name="$job" '$1 == "job" && $3 == name { print $5; exit }' "$work/jobs.txt")
    [ "$ended" = success ] || refuse "$job ended ${ended:-without a conclusion}."
    bad=$(awk -F'\t' -v name="$job" '$1 == "step" && $2 == name && substr($3, 1, 6) == "Check " && $4 != "success" { print $3 "\t" $4; exit }' "$work/jobs.txt")
    if [ -n "$bad" ]; then
        conclusion=${bad#*"$tab"}
        refuse "$job step \"${bad%%"$tab"*}\" ended ${conclusion:-without a conclusion}."
    fi
    succeeded="$succeeded${succeeded:+, }$job"
done
IFS=$old_ifs

# By stage.
if [ "$stage" = sign ]; then
    checked=""
    if listed protected-handoff && download "$run_id" protected-handoff; then
        handoff="$work/protected-handoff/release-context.json"
        checked=$(read_key zip_sha256 "$handoff")
        if [ "$(read_key version "$handoff")" != "${tag#v}" ]; then
            refuse "verify-handoff's context says version $(read_key version "$handoff"), not ${tag#v}."
        fi
        note "read protected-handoff from the artifact"
    else
        # The gate's last "release <tag> at <commit> (version <version>)" names this run's, as the artifact would.
        gate_log=$(log_text "Verify handoff")
        gate_line=$(sed -nE 's/^release-tag-gate\.sh: (release [^ ]+ at [^ ]+ \(version [^ )]+\))$/\1/p' <<< "$gate_log" | sed -n '$p')
        [ -n "$gate_line" ] || refuse "verify-handoff's log shows no release context."
        gate_names=${gate_line%%" at "*}
        gate_rest=${gate_line#*" at "}
        gate_commit=${gate_rest%%" (version "*}
        gate_version=${gate_rest##*" (version "}
        gate_version=${gate_version%")"}
        run_names="release $tag"
        [ "$gate_names" = "$run_names" ] || refuse "verify-handoff's context names $gate_names, not $run_names."
        [ "$gate_commit" = "$commit" ] || refuse "verify-handoff's context names $gate_commit, not $commit."
        [ "$gate_version" = "$version" ] || refuse "verify-handoff's context says version $gate_version, not $version."
        checked=$(sed -nE 's/^release-tag-gate\.sh: zip sha256 ([0-9a-f]{64})$/\1/p' <<< "$gate_log" | sed -n '$p')
        note "read protected-handoff from the job log"
    fi
    if [ -z "$checked" ] || [ "$checked" != "$producer_zip" ]; then
        refuse "the zip verify-handoff checked is not the producer's ($(short "${checked:-nothing}") against $(short "${producer_zip:-nothing}"))."
    fi
fi

if [ "$stage" = notarize ]; then
    for step in "Check signature" "Check entitlements" "Check hardened runtime" "Check timestamp" "Check arm64 only" \
        "Check no build paths" "Check no sample menu" "Check version" "Check identity" "Check team" "Remove the signing keychain" \
        "Make the disk image" "Sign the disk image" "Check the disk image"; do
        if ! awk -F'\t' -v name="$step" '$1 == "step" && $2 == "Sign" && $3 == name { found = 1 } END { exit found ? 0 : 1 }' "$work/jobs.txt"; then
            refuse "Sign's step \"$step\" is missing."
        fi
        ended=$(awk -F'\t' -v name="$step" '$1 == "step" && $2 == "Sign" && $3 == name { print $4; exit }' "$work/jobs.txt")
        [ "$ended" = success ] || refuse "Sign's step \"$step\" ended ${ended:-without a conclusion}."
    done
fi

if [ "$stage" = publish ]; then
    uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
    if listed evidence-notarize && download "$run_id" evidence-notarize; then
        evidence="$work/evidence-notarize/evidence-notarize.json"
        submission=$(read_key submission_id "$evidence")
        if [ "$(read_key status "$evidence")" != Accepted ] || ! grep -Eqx "$uuid" <<< "$submission"; then
            refuse "Notarize shows no Accepted answer with a submission ID."
        fi
        [ "$(read_key stapled "$evidence")" = true ] || refuse "Notarize shows no validated staple."
        [ "$(read_key gatekeeper "$evidence")" = accepted ] || refuse "Notarize shows no Gatekeeper acceptance."
        [ "$(read_key download "$evidence")" = passed ] || refuse "Notarize shows no passed check of the unpacked copy."
        [ "$(read_key commit "$evidence")" = "$commit" ] && [ "$(read_key version "$evidence")" = "$version" ] ||
            refuse "Notarize shows another commit or version."
        final_sha=$(read_key zip_sha256 "$evidence")
        image_submission=$(read_key disk_image_submission_id "$evidence")
        if [ "$(read_key disk_image_status "$evidence")" != Accepted ] || ! grep -Eqx "$uuid" <<< "$image_submission"; then
            refuse "Notarize shows no Accepted answer for the disk image with a submission ID."
        fi
        [ "$(read_key disk_image_stapled "$evidence")" = true ] || refuse "Notarize shows no validated staple of the disk image."
        [ "$(read_key disk_image_gatekeeper "$evidence")" = accepted ] || refuse "Notarize shows no Gatekeeper acceptance of the disk image."
        [ "$(read_key disk_image_check "$evidence")" = passed ] || refuse "Notarize shows no passed check of the mounted disk image."
        image_sha=$(read_key disk_image_sha256 "$evidence")
        app_cdhash=$(read_key app_cdhash "$evidence")
        image_app_cdhash=$(read_key disk_image_app_cdhash "$evidence")
        if ! is_hex "$app_cdhash" 64 || ! is_hex "$image_app_cdhash" 64 || [ "$app_cdhash" != "$image_app_cdhash" ]; then
            refuse "Notarize shows a disk image whose app is not the notarized app."
        fi
        note "read evidence-notarize from the artifact"
    else
        # Only the two scripts' own lines are kept: the step headers show the team and the key's IDs.
        log_text Notarize | grep -E '^(notarize|release-checks)\.sh: ' > "$work/notarize-log.txt" || true
        grep -Eqx "notarize\.sh: Apple accepted submission $uuid" "$work/notarize-log.txt" ||
            refuse "Notarize shows no Accepted answer with a submission ID."
        grep -qx 'notarize\.sh: stapled and validated dist/app/MacMosh\.app' "$work/notarize-log.txt" || refuse "Notarize shows no validated staple."
        grep -q '^release-checks\.sh: notarized: Gatekeeper accepted ' "$work/notarize-log.txt" ||
            refuse "Notarize shows no Gatekeeper acceptance."
        final_sha=$(sed -nE "s/^release-checks\\.sh: download: the unpacked copy passed; MacMosh-$escaped_version\\.zip SHA-256 ([0-9a-f]{64})\$/\\1/p" \
            "$work/notarize-log.txt" 2> /dev/null | sed -n '$p' || true)
        [ -n "$final_sha" ] || refuse "Notarize shows no passed check of the unpacked copy."
        grep -Eqx "notarize\.sh: disk image: Apple accepted submission $uuid" "$work/notarize-log.txt" ||
            refuse "Notarize shows no Accepted answer for the disk image with a submission ID."
        grep -qx "notarize\.sh: disk image: stapled and validated dist/signed/MacMosh-$escaped_version\.dmg" "$work/notarize-log.txt" ||
            refuse "Notarize shows no validated staple of the disk image."
        grep -q '^release-checks\.sh: image-notarized: Gatekeeper accepted the disk image ' "$work/notarize-log.txt" ||
            refuse "Notarize shows no Gatekeeper acceptance of the disk image."
        image_sha=$(sed -nE "s/^release-checks\\.sh: image-notarized: the mounted copy passed; MacMosh-$escaped_version\\.dmg SHA-256 ([0-9a-f]{64})\$/\\1/p" \
            "$work/notarize-log.txt" 2> /dev/null | sed -n '$p' || true)
        [ -n "$image_sha" ] || refuse "Notarize shows no passed check of the mounted disk image."
        note "read evidence-notarize from the job log"
    fi
    is_hex "$final_sha" 64 || refuse "Notarize shows no SHA-256 of the zip."
    is_hex "$image_sha" 64 || refuse "Notarize shows no SHA-256 of the disk image."

    verified=""
    image_verified=""
    if listed verified-publish-handoff && download "$run_id" verified-publish-handoff; then
        verified=$(sed -nE "s/^([0-9a-f]{64})  MacMosh-$escaped_version\\.zip\$/\\1/p" \
            "$work/verified-publish-handoff/MacMosh-$version.zip.sha256" 2> /dev/null || true)
        image_verified=$(sed -nE "s/^([0-9a-f]{64})  MacMosh-$escaped_version\\.dmg\$/\\1/p" \
            "$work/verified-publish-handoff/MacMosh-$version.dmg.sha256" 2> /dev/null || true)
        note "read verified-publish-handoff from the artifact"
    else
        verified_line=$(log_text "Verify publication" |
            sed -nE 's/^verify-publication: four assets, zip SHA-256 ([0-9a-f]{64}), disk image SHA-256 ([0-9a-f]{64})$/\1 \2/p' | sed -n '$p')
        verified=${verified_line%% *}
        image_verified=${verified_line#* }
        note "read verified-publish-handoff from the job log"
    fi
    [ "$verified" = "$final_sha" ] || refuse "verify-publication's checksum is not Notarize's."
    [ "$image_verified" = "$image_sha" ] || refuse "verify-publication's disk image checksum is not Notarize's."

    # Every release and draft (drafts are listed to an account with push access); releases/tags/<tag> would show
    # only a published one.
    if ! gh api --paginate "repos/$repo/releases?per_page=100" --jq "$jq_defs"'
if type != "array" then "missing\tlist of releases" else .[] |
  if has_type(["tag_name"]; ["string"]) | not then "missing\t[].tag_name"
  elif has_type(["draft"]; ["boolean"]) | not then "missing\t[].draft"
  else "release\t\(text(["tag_name"]))\t\(text(["draft"]))" end
end' > "$work/releases.txt" 2> "$work/gh.err"; then
        refuse "could not read releases from GitHub."
    fi
    missing=$(awk -F'\t' '$1 == "missing" { print $2; exit }' "$work/releases.txt")
    [ -z "$missing" ] || refuse "GitHub's reply to releases has no $missing."
    if awk -F'\t' -v tag="$tag" '$1 == "release" && $2 == tag { found = 1 } END { exit found ? 0 : 1 }' "$work/releases.txt"; then
        refuse "a release or draft for $tag already exists."
    fi

    # The latest published release, when there is one, is not a higher version.
    if gh api "repos/$repo/releases/latest" --jq "$jq_defs"' field("tag_name"; ["tag_name"]; ["string"])' > "$work/latest.txt" 2> "$work/latest.err"; then
        missing=$(awk -F'\t' '$1 == "missing" { print $2; exit }' "$work/latest.txt")
        [ -z "$missing" ] || refuse "GitHub's reply to releases/latest has no $missing."
        latest=$(value "$work/latest.txt" tag_name)
        higher=1
        if [ "${latest#v}" != "$latest" ] && is_version "${latest#v}"; then
            higher=0
            IFS=. read -r l1 l2 l3 <<< "${latest#v}"
            IFS=. read -r t1 t2 t3 <<< "$version"
            if [ "$l1" -gt "$t1" ] || { [ "$l1" -eq "$t1" ] && [ "$l2" -gt "$t2" ]; } ||
                { [ "$l1" -eq "$t1" ] && [ "$l2" -eq "$t2" ] && [ "$l3" -gt "$t3" ]; }; then
                higher=1
            fi
        fi
        [ "$higher" -eq 0 ] || refuse "$latest is published and higher than $tag."
    elif ! grep -q '(HTTP 404)' "$work/latest.err"; then
        refuse "could not read releases/latest from GitHub."
    fi
fi

if [ -n "$read_from" ]; then
    while IFS= read -r line; do
        echo "release-approve.sh: $line" >&2
    done <<< "$read_from"
fi
closing="Approved by Claude Code for the owner (standing direction: docs/releasing.md)."
echo "v$version $stage_job: tag $(short "$tag_object") -> $(short "$commit") unchanged and on main first-parent; succeeded so far: $succeeded. $closing"
