import Foundation
import Testing

private let script = "release-approve.sh"
private let closing = "Approved by Claude Code for the owner (standing direction: docs/releasing.md)."
private let succeeded: [ApprovalStage: String] = [
    .sign: "Authorize trusted release source, Verify handoff",
    .notarize: "Authorize trusted release source, Verify handoff, Sign",
    .publish: "Authorize trusted release source, Verify handoff, Sign, Notarize, Verify publication",
]

/// A harness with only release-approve.sh, the history the replies describe, and the replies of run 1001 waiting at
/// `stage`.
private func approval(_ stage: ApprovalStage, versionBefore: String = "0.0.9") throws -> (ReleaseHarness, ApprovalCommits) {
    let h = try ReleaseHarness(scripts: [script], standInBuild: false)
    do {
        let c = try ApprovalReplies.prepare(h, versionBefore: versionBefore)
        try ApprovalReplies.write(h, c, stage: stage)
        return (h, c)
    } catch {
        h.cleanUp()
        throw error
    }
}

/// Runs the script on run 1001 and checks, for every run of this suite, that it made only GET requests.
private func approve(_ h: ReleaseHarness, _ stage: ApprovalStage, sourceLocation: SourceLocation = #_sourceLocation)
    -> (exitCode: Int32, stdout: String, stderr: String) {
    let out = h.run(["1001", stage.rawValue], script: script)
    for call in h.calls where call.hasPrefix("gh ") {
        let allowed = call.hasPrefix("gh api repos/sample/macmosh/") || call.hasPrefix("gh api --paginate repos/sample/macmosh/")
            || call.hasPrefix("gh run download ")
        let writes = [" --method", " -X ", " -f ", " -F ", " --input", " --field", " --raw-field"].contains { call.contains($0) }
        #expect(allowed && !writes, "\(call)", sourceLocation: sourceLocation)
    }
    #expect(!FileManager.default.fileExists(atPath: h.replies.appendingPathComponent("requests").path), sourceLocation: sourceLocation)
    return out
}

private func comment(_ stage: ApprovalStage, _ c: ApprovalCommits) -> String {
    "v0.1.0 \(stage.job): tag \(c.tagObject.prefix(8)) -> \(c.commit.prefix(8)) unchanged and on main first-parent; succeeded so far: \(succeeded[stage]!). \(closing)\n"
}

// MARK: - Changing the written replies

private func reply(_ h: ReleaseHarness, _ name: String) -> URL { h.replies.appendingPathComponent(name) }

private func replace(_ h: ReleaseHarness, _ name: String, _ from: String, _ to: String) throws {
    let url = reply(h, name)
    let text = try String(contentsOf: url, encoding: .utf8)
    try #require(text.contains(from), "\(name) has no \(from)")
    try text.replacingOccurrences(of: from, with: to).write(to: url, atomically: true, encoding: .utf8)
}

private func remove(_ h: ReleaseHarness, _ name: String) throws {
    try FileManager.default.removeItem(at: reply(h, name))
}

/// Replaces `from` by `to` in every reply file, as if GitHub named another commit everywhere.
private func replaceEverywhere(_ h: ReleaseHarness, _ from: String, _ to: String) throws {
    guard let walk = FileManager.default.enumerator(at: h.replies, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
    for case let url as URL in walk where (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
        let text = try String(contentsOf: url, encoding: .utf8)
        if text.contains(from) { try text.replacingOccurrences(of: from, with: to).write(to: url, atomically: true, encoding: .utf8) }
    }
}

/// The replies as GitHub gave them for a trial before issue #231: the producer run was started by hand
/// (workflow_dispatch) on main, and its contexts, authorize's record and Verify handoff's log line say trial.
private func asAHandStartedRunOnMain(_ h: ReleaseHarness, _ c: ApprovalCommits) throws {
    try replaceEverywhere(h, "\"kind\": \"release\"", "\"kind\": \"trial\"")
    try replaceEverywhere(h, "\"tag\": \"v0.1.0\",\n  \"version\"", "\"tag\": \"\",\n  \"version\"")
    try replaceEverywhere(h, "\"tag_object\": \"\(c.tagObject)\"", "\"tag_object\": \"\"")
    try replace(h, "logs/5002.txt", "release-tag-gate.sh: release v0.1.0 at ", "release-tag-gate.sh: trial main at ")
    try replace(h, "GET_actions_runs_2001.json", "\"event\": \"push\"", "\"event\": \"workflow_dispatch\"")
    try replace(h, "GET_actions_runs_2001.json", "\"head_branch\": \"v0.1.0\"", "\"head_branch\": \"main\"")
}

/// GitHub lists no artifact of run 1001, so the script reads the evidence from the job logs.
private func noArtifacts(_ h: ReleaseHarness) throws {
    try "{\"total_count\": 0, \"artifacts\": []}\n".write(to: reply(h, "GET_actions_runs_1001_artifacts.json"), atomically: true, encoding: .utf8)
}

private func setJSON(_ h: ReleaseHarness, _ name: String, _ change: (inout Any) throws -> Void) throws {
    let url = reply(h, name)
    var object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    try change(&object)
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]).write(to: url)
}

/// Removes one key, `path` naming objects by key and arrays by index ("jobs", "0", "steps", "0", "name").
private func removing(_ path: [String]) -> (inout Any) throws -> Void {
    func strip(_ value: Any, _ rest: ArraySlice<String>) -> Any {
        guard let key = rest.first else { return value }
        if var list = value as? [Any], let index = Int(key), list.indices.contains(index) {
            list[index] = rest.count == 1 ? list[index] : strip(list[index], rest.dropFirst()); return list }
        if var map = value as? [String: Any] {
            if rest.count == 1 { map.removeValue(forKey: key) } else if let inner = map[key] { map[key] = strip(inner, rest.dropFirst()) }
            return map }
        return value
    }
    return { object in object = strip(object, path[...]) }
}

private func setJob(_ h: ReleaseHarness, _ job: String, conclusion: String? = nil, step: String? = nil, stepConclusion: String? = nil,
                    dropStep: String? = nil) throws {
    try setJSON(h, "GET_actions_runs_1001_jobs.json") { object in
        guard var reply = object as? [String: Any], var jobs = reply["jobs"] as? [[String: Any]] else { return }
        for i in jobs.indices where jobs[i]["name"] as? String == job {
            if let conclusion { jobs[i]["conclusion"] = conclusion }
            var steps = jobs[i]["steps"] as? [[String: Any]] ?? []
            if let dropStep { steps.removeAll { $0["name"] as? String == dropStep } }
            for s in steps.indices where steps[s]["name"] as? String == step { steps[s]["conclusion"] = stepConclusion ?? NSNull() }
            jobs[i]["steps"] = steps
        }
        reply["jobs"] = jobs
        object = reply
    }
}

/// Sets `total_count` in one list reply (issue #207: GitHub's count of the whole list, beside the page it sends).
private func setTotal(_ h: ReleaseHarness, _ name: String, _ value: Any) throws {
    try setJSON(h, name) { object in
        guard var reply = object as? [String: Any] else { return }
        reply["total_count"] = value
        object = reply
    }
}

private func git(_ h: ReleaseHarness, _ arguments: [String]) throws {
    try #require(h.git(arguments).exitCode == 0, "git \(arguments)")
}

// MARK: - The refusals

private struct Mismatch: CustomTestStringConvertible, Sendable {
    let name: String
    let stage: ApprovalStage
    var versionBefore = "0.0.9"
    let change: @Sendable (ReleaseHarness, ApprovalCommits) throws -> Void
    let sentence: @Sendable (ApprovalCommits) -> String
    var testDescription: String { name }
    /// A change to the repository, not only to the replies: it needs a harness of its own.
    var repository: Bool { versionBefore != "0.0.9" || name.hasPrefix("9 checkout") || name.hasPrefix("12 ") }
}

private let other64 = String(repeating: "b3", count: 32)

private let mismatches: [Mismatch] = [
    Mismatch(name: "1 path", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_1001.json", "macos-release-protected.yml", "other.yml") },
             sentence: { _ in "run 1001 is not a run of .github/workflows/macos-release-protected.yml." }),
    Mismatch(name: "2 event", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_1001.json", "\"workflow_run\"", "\"push\"") },
             sentence: { _ in "run 1001 was started by push, not workflow_run." }),
    Mismatch(name: "3 title", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_1001.json", "release run 2001.1", "Notarized release") },
             sentence: { _ in "run 1001 is titled \"Notarized release\", which names no producer run." }),
    Mismatch(name: "4 two environments", stage: .sign, change: { h, _ in
        try setJSON(h, "GET_actions_runs_1001_pending_deployments.json") { object in
            guard var list = object as? [[String: Any]], var second = list.first else { return }
            second["environment"] = ["id": 3002, "name": "other"]; list.append(second); object = list } },
             sentence: { _ in "run 1001 waits on 2 environment(s) (macos-release, other), not exactly macos-release." }),
    Mismatch(name: "4 nothing waits", stage: .sign, change: { h, _ in
        try "[]\n".write(to: reply(h, "GET_actions_runs_1001_pending_deployments.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "run 1001 waits on 0 environment(s) (none), not exactly macos-release." }),
    Mismatch(name: "4 not a list", stage: .sign, change: { h, _ in
        try "{}\n".write(to: reply(h, "GET_actions_runs_1001_pending_deployments.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "GitHub's reply to actions/runs/1001/pending_deployments has no list of waiting environments." }),
    Mismatch(name: "4 another environment", stage: .sign, change: { h, _ in
        try replace(h, "GET_actions_runs_1001_pending_deployments.json", "\"name\": \"macos-release\"", "\"name\": \"other\"") },
             sentence: { _ in "run 1001 waits on 1 environment(s) (other), not exactly macos-release." }),
    Mismatch(name: "4 a reply cut short", stage: .sign, change: { h, _ in
        try "[{\"environment\": {\"id\": 3001,\n".write(to: reply(h, "GET_actions_runs_1001_pending_deployments.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "could not read actions/runs/1001/pending_deployments from GitHub." }),
    Mismatch(name: "4 cannot approve", stage: .sign, change: { h, _ in
        try replace(h, "GET_actions_runs_1001_pending_deployments.json", "\"current_user_can_approve\": true", "\"current_user_can_approve\": false") },
             sentence: { _ in "this account cannot approve run 1001." }),
    Mismatch(name: "5 another stage waits", stage: .notarize, change: { h, c in try ApprovalReplies.write(h, c, stage: .sign) },
             sentence: { _ in "run 1001 waits at Sign, not at Notarize." }),
    Mismatch(name: "5 more jobs than a page", stage: .sign, change: { h, _ in try setTotal(h, "GET_actions_runs_1001_jobs.json", 101) },
             sentence: { _ in "run 1001 has 101 jobs and GitHub's reply lists 7; this script reads only one page of 100." }),
    Mismatch(name: "5 a job count that is not a number", stage: .sign, change: { h, _ in try setTotal(h, "GET_actions_runs_1001_jobs.json", "7") },
             sentence: { _ in "GitHub's reply to actions/runs/1001/jobs has no total_count." }),
    Mismatch(name: "6 producer path", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_2001.json", "macos-release.yml", "other.yml") },
             sentence: { _ in "producer run 2001 is not a run of .github/workflows/macos-release.yml." }),
    Mismatch(name: "6 producer repository", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_2001.json", "\"sample/macmosh\"", "\"fork/macmosh\"") },
             sentence: { _ in "producer run 2001 ran from fork/macmosh, not sample/macmosh." }),
    Mismatch(name: "6 producer failed", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_2001.json", "\"success\"", "\"failure\"") },
             sentence: { _ in "producer run 2001 ended failure, not success." }),
    Mismatch(name: "6 producer attempt", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_2001.json", "\"run_attempt\": 1", "\"run_attempt\": 2") },
             sentence: { _ in "producer run 2001 is at attempt 2, not 1." }),
    Mismatch(name: "7 producer event", stage: .sign, change: { h, _ in try replace(h, "GET_actions_runs_2001.json", "\"push\"", "\"pull_request\"") },
             sentence: { _ in "producer run 2001's event pull_request on v0.1.0 is not a pushed release tag." }),
    // Issue #231: a hand-started run on main, as a trial was, is refused at every stage.
    Mismatch(name: "7 hand-started on main at sign", stage: .sign, change: { h, c in try asAHandStartedRunOnMain(h, c) },
             sentence: { _ in "producer run 2001's event workflow_dispatch on main is not a pushed release tag." }),
    Mismatch(name: "7 hand-started on main at notarize", stage: .notarize, change: { h, c in try asAHandStartedRunOnMain(h, c) },
             sentence: { _ in "producer run 2001's event workflow_dispatch on main is not a pushed release tag." }),
    Mismatch(name: "7 hand-started on main at publish", stage: .publish, change: { h, c in try asAHandStartedRunOnMain(h, c) },
             sentence: { _ in "producer run 2001's event workflow_dispatch on main is not a pushed release tag." }),
    Mismatch(name: "7 hand-started on the tag", stage: .sign, change: { h, _ in
        try replace(h, "GET_actions_runs_2001.json", "\"event\": \"push\"", "\"event\": \"workflow_dispatch\"") },
             sentence: { _ in "producer run 2001's event workflow_dispatch on v0.1.0 is not a pushed release tag." }),
    Mismatch(name: "7 pushed to main", stage: .sign, change: { h, _ in
        try replace(h, "GET_actions_runs_2001.json", "\"head_branch\": \"v0.1.0\"", "\"head_branch\": \"main\"") },
             sentence: { _ in "producer run 2001's event push on main is not a pushed release tag." }),
    Mismatch(name: "7 pushed to a v branch that is no version", stage: .sign, change: { h, _ in
        try replace(h, "GET_actions_runs_2001.json", "\"head_branch\": \"v0.1.0\"", "\"head_branch\": \"vmain\"") },
             sentence: { _ in "producer run 2001's event push on vmain is not a pushed release tag." }),
    Mismatch(name: "8 no context", stage: .sign, change: { h, _ in try remove(h, "artifacts/2001/release-context") },
             sentence: { _ in "producer run 2001's release context is missing." }),
    Mismatch(name: "8 context shape", stage: .sign, change: { h, _ in try replace(h, "artifacts/2001/release-context/release-context.json", "  \"schema\": 1,\n", "") },
             sentence: { _ in "producer run 2001's release context is not in the gate's shape." }),
    Mismatch(name: "8 context kind", stage: .sign, change: { h, c in
        try replace(h, "artifacts/2001/release-context/release-context.json", "\"kind\": \"release\",\n  \"tag\": \"v0.1.0\"", "\"kind\": \"trial\",\n  \"tag\": \"\"")
        try replace(h, "artifacts/2001/release-context/release-context.json", c.tagObject, "") },
             sentence: { _ in "producer run 2001's release context is not in the gate's shape." }),
    Mismatch(name: "8 context commit", stage: .sign, change: { h, c in try replace(h, "GET_actions_runs_2001.json", c.commit, c.between) },
             sentence: { c in "producer run 2001's release context names \(c.commit), not \(c.between)." }),
    Mismatch(name: "8 context tag", stage: .sign, change: { h, _ in
        try replace(h, "artifacts/2001/release-context/release-context.json", "\"tag\": \"v0.1.0\",\n  \"version\": \"0.1.0\"",
                    "\"tag\": \"v0.1.1\",\n  \"version\": \"0.1.1\"") },
             sentence: { _ in "producer run 2001's release context names v0.1.1, not v0.1.0." }),
    Mismatch(name: "9 more artifacts than a page", stage: .sign, change: { h, _ in try setTotal(h, "GET_actions_runs_1001_artifacts.json", 101) },
             sentence: { _ in "run 1001 has 101 artifacts and GitHub's reply lists 5; this script reads only one page of 100." }),
    Mismatch(name: "9 one artifact more than listed", stage: .sign, change: { h, _ in try setTotal(h, "GET_actions_runs_1001_artifacts.json", 6) },
             sentence: { _ in "run 1001 has 6 artifacts and GitHub's reply lists 5; this script reads only one page of 100." }),
    Mismatch(name: "9 no record", stage: .sign, change: { h, _ in try remove(h, "artifacts/1001/evidence-authorize"); try remove(h, "logs/5001.txt") },
             sentence: { _ in "authorize left no record of its workflow commit." }),
    Mismatch(name: "9 another workflow commit", stage: .sign, change: { h, c in
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", c.workflowSHA, c.between) },
             sentence: { c in "this checkout is at \(c.workflowSHA), not the run's workflow commit \(c.between); check out main at \(c.between) first." }),
    Mismatch(name: "9 record kind", stage: .sign, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", "\"release\"", "\"trial\"") },
             sentence: { _ in "authorize's record says trial, not release." }),
    Mismatch(name: "9 record shape", stage: .sign, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", "  \"schema\": 1,\n", "") },
             sentence: { _ in "authorize's record is not in its shape." }),
    Mismatch(name: "9 record commit", stage: .sign, change: { h, c in
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", "\"commit\": \"\(c.commit)\"", "\"commit\": \"\(c.between)\"") },
             sentence: { c in "authorize's record names \(c.between), not \(c.commit)." }),
    Mismatch(name: "9 record names no commit", stage: .sign, change: { h, c in
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", c.workflowSHA, "main") },
             sentence: { _ in "authorize's record names no workflow commit." }),
    Mismatch(name: "9 checkout behind", stage: .sign, change: { h, _ in try git(h, ["checkout", "-q", "HEAD~1"]) },
             sentence: { c in "this checkout is at \(c.between), not the run's workflow commit \(c.workflowSHA); check out main at \(c.workflowSHA) first." }),
    Mismatch(name: "9 checkout changed", stage: .sign, change: { h, _ in
        try "notes\nedited here\n".write(to: h.repo.appendingPathComponent("docs/y.md"), atomically: true, encoding: .utf8) },
             sentence: { c in "this checkout has changes that are not committed; run it from a clean checkout of main at \(c.workflowSHA)." }),
    Mismatch(name: "10 lightweight", stage: .sign, change: { h, _ in try replace(h, "GET_git_ref_tags_v0.1.0.json", "\"tag\"", "\"commit\"") },
             sentence: { _ in "the tag v0.1.0 is not annotated." }),
    Mismatch(name: "10 tag moved", stage: .sign, change: { h, c in try replace(h, "GET_git_ref_tags_v0.1.0.json", c.tagObject, c.between) },
             sentence: { _ in "the tag v0.1.0 is another tag object now." }),
    Mismatch(name: "10 tag on another commit", stage: .sign, change: { h, c in try replace(h, "GET_git_tags_\(c.tagObject).json", c.commit, c.between) },
             sentence: { c in "the tag v0.1.0 is on \(c.between), not \(c.commit)." }),
    Mismatch(name: "10 message", stage: .sign, change: { h, c in try replace(h, "GET_git_tags_\(c.tagObject).json", "MacMosh 0.1.0 (#7)", "MacMosh 0.1.0") },
             sentence: { _ in "the tag's message names no pull request (\"MacMosh 0.1.0\")." }),
    Mismatch(name: "11 not merged", stage: .sign, change: { h, _ in try replace(h, "GET_pulls_7.json", "\"2026-11-28T10:00:00Z\"", "null") },
             sentence: { _ in "pull request #7 is not merged." }),
    Mismatch(name: "11 merged as another", stage: .sign, change: { h, c in try replace(h, "GET_pulls_7.json", c.commit, c.between) },
             sentence: { c in "pull request #7 was merged as \(c.between), not \(c.commit)." }),
    Mismatch(name: "11 version unchanged", stage: .sign, versionBefore: "0.1.0", change: { _, _ in },
             sentence: { c in "\(c.commit.prefix(8)) does not change the version (it says 0.1.0 before and 0.1.0 after)." }),
    Mismatch(name: "11 macos-26 failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"failure\"") },
             sentence: { c in "check (macos-26) did not succeed on \(c.commit.prefix(8))." }),
    Mismatch(name: "11 the newest macos-15 failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"id\": 5999", "\"id\": 6999") },
             sentence: { c in "check (macos-15) did not succeed on \(c.commit.prefix(8))." }),
    Mismatch(name: "11 macos-26 only from another app", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json",
                    "\"id\": 6002, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\",\n      \"app\": { \"id\": 15368, \"slug\": \"github-actions\" }",
                    "\"id\": 6002, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\",\n      \"app\": { \"id\": 99, \"slug\": \"other-checks\" }") },
             // Issue #302: no check of that name from GitHub Actions is there yet, which is a check not finished.
             sentence: { c in "check (macos-26) has not finished on \(c.commit.prefix(8)); run this again when it has." }),
    Mismatch(name: "11 a check run of no app", stage: .sign, change: { h, c in
        try setJSON(h, "GET_commits_\(c.commit)_check-runs.json") { object in
            guard var reply = object as? [String: Any], var runs = reply["check_runs"] as? [[String: Any]], !runs.isEmpty else { return }
            runs[runs.count - 1]["app"] = NSNull(); reply["check_runs"] = runs; object = reply } },
             sentence: { c in "GitHub's reply to commits/\(c.commit)/check-runs has no check_runs[].app.slug." }),
    Mismatch(name: "11 more check runs than a page", stage: .sign, change: { h, c in try setTotal(h, "GET_commits_\(c.commit)_check-runs.json", 101) },
             sentence: { c in "\(c.commit.prefix(8)) has 101 check runs and GitHub's reply lists 4; this script reads only one page of 100." }),
    Mismatch(name: "11 commit not here", stage: .sign, change: { h, c in try replaceEverywhere(h, c.commit, "0123456789abcdef0123456789abcdef01234567") },
             sentence: { _ in "the commit 01234567 is not in this checkout's history." }),
    Mismatch(name: "12 tagged commit not on main", stage: .sign, change: { h, c in
        // origin's main moves back to the commit before the tagged one, so the tagged commit is not on it.
        let parent = h.git(["rev-parse", "\(c.commit)^1"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(h.git(["update-ref", "refs/heads/main", parent], in: h.root.appendingPathComponent("origin.git")).exitCode == 0) },
             sentence: { c in "\(c.commit.prefix(8)) is not on main's first-parent history." }),
    Mismatch(name: "12 no origin", stage: .sign, change: { h, _ in
        try FileManager.default.moveItem(at: h.root.appendingPathComponent("origin.git"), to: h.root.appendingPathComponent("origin-gone.git")) },
             sentence: { _ in "could not fetch main from origin." }),
    Mismatch(name: "12 workflow commit not pushed", stage: .sign, change: { h, c in
        try git(h, ["commit", "-q", "--allow-empty", "-m", "not pushed"])
        let head = h.git(["rev-parse", "HEAD"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", c.workflowSHA, head) },
             sentence: { _ in "" }),   // filled in the test: the new commit's first 8 digits
    Mismatch(name: "12 workflow commit before the commit", stage: .sign, change: { h, c in
        // authorize's record names the tagged commit's parent, and this checkout is at it: both are on main, in the
        // wrong order, so no commit lies between them.
        let parent = h.git(["rev-parse", "\(c.commit)^1"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try git(h, ["checkout", "-q", parent])
        try replace(h, "artifacts/1001/evidence-authorize/evidence-authorize.json", c.workflowSHA, parent) },
             sentence: { _ in "" }),   // filled in the test: the parent's first 8 digits
    Mismatch(name: "13 no pull request", stage: .sign, change: { h, c in try remove(h, "GET_commits_\(c.between)_pulls.json") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
    Mismatch(name: "13 not merged", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.between)_pulls.json", "\"merged_at\": \"2026-11-28T10:00:00Z\"", "\"merged_at\": null") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
    Mismatch(name: "13 another merge commit", stage: .sign, change: { h, c in try replace(h, "GET_commits_\(c.between)_pulls.json", "\"merge_commit_sha\": \"\(c.between)\"", "\"merge_commit_sha\": \"\(c.commit)\"") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
    Mismatch(name: "13 checks failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.between)_check-runs.json", "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"cancelled\"") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
    Mismatch(name: "13 one check run more than listed", stage: .sign, change: { h, c in try setTotal(h, "GET_commits_\(c.between)_check-runs.json", 3) },
             sentence: { c in "\(c.between.prefix(8)) has 3 check runs and GitHub's reply lists 2; this script reads only one page of 100." }),
    Mismatch(name: "14 job failed", stage: .sign, change: { h, _ in try setJob(h, "Verify handoff", conclusion: "failure") },
             sentence: { _ in "Verify handoff ended failure." }),
    Mismatch(name: "14 check step failed", stage: .sign, change: { h, _ in try setJob(h, "Verify handoff", step: "Check the handoff", stepConclusion: "failure") },
             sentence: { _ in "Verify handoff step \"Check the handoff\" ended failure." }),
    Mismatch(name: "sign: another zip", stage: .sign, change: { h, c in try replace(h, "artifacts/1001/protected-handoff/release-context.json", c.zipSHA256, other64) },
             sentence: { c in "the zip verify-handoff checked is not the producer's (\(other64.prefix(8)) against \(c.zipSHA256.prefix(8)))." }),
    Mismatch(name: "sign: another zip in the log", stage: .sign, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5002.txt", c.zipSHA256, other64) },
             sentence: { c in "the zip verify-handoff checked is not the producer's (\(other64.prefix(8)) against \(c.zipSHA256.prefix(8)))." }),
    Mismatch(name: "sign: another version", stage: .sign, change: { h, _ in
        try replace(h, "artifacts/1001/protected-handoff/release-context.json", "\"version\": \"0.1.0\"", "\"version\": \"0.1.1\"") },
             sentence: { _ in "verify-handoff's context says version 0.1.1, not 0.1.0." }),
    // Issue #207: on the log path, the gate's line "release <tag> at <commit> (version <version>)" names this run's.
    Mismatch(name: "sign: another version in the log", stage: .sign, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5002.txt", "(version 0.1.0)", "(version 0.1.1)") },
             sentence: { _ in "verify-handoff's context says version 0.1.1, not 0.1.0." }),
    Mismatch(name: "sign: another commit in the log", stage: .sign, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5002.txt", "at \(c.commit) (version", "at \(c.between) (version") },
             sentence: { c in "verify-handoff's context names \(c.between), not \(c.commit)." }),
    Mismatch(name: "sign: another tag in the log", stage: .sign, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5002.txt", "release v0.1.0 at ", "release v0.1.1 at ") },
             sentence: { _ in "verify-handoff's context names release v0.1.1, not release v0.1.0." }),
    Mismatch(name: "sign: a trial's line in a release's log", stage: .sign, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5002.txt", "release v0.1.0 at ", "trial main at ") },
             sentence: { _ in "verify-handoff's log shows no release context." }),
    Mismatch(name: "sign: no context in the log", stage: .sign, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5002.txt", "release-tag-gate.sh: release v0.1.0 at ", "release-tag-gate.sh: read v0.1.0 at ") },
             sentence: { _ in "verify-handoff's log shows no release context." }),
    Mismatch(name: "sign: a later line in the log names another version", stage: .sign, change: { h, c in
        try noArtifacts(h)
        let url = reply(h, "logs/5002.txt")
        let later = "2026-11-28T10:00:01.0000000Z release-tag-gate.sh: release v0.1.0 at \(c.commit) (version 0.1.1)\n"
        try (try String(contentsOf: url, encoding: .utf8) + later).write(to: url, atomically: true, encoding: .utf8) },
             sentence: { _ in "verify-handoff's context says version 0.1.1, not 0.1.0." }),
    Mismatch(name: "notarize: a step missing", stage: .notarize, change: { h, _ in try setJob(h, "Sign", dropStep: "Check team") },
             sentence: { _ in "Sign's step \"Check team\" is missing." }),
    Mismatch(name: "notarize: keychain kept", stage: .notarize, change: { h, _ in try setJob(h, "Sign", step: "Remove the signing keychain", stepConclusion: "failure") },
             sentence: { _ in "Sign's step \"Remove the signing keychain\" ended failure." }),
    Mismatch(name: "notarize: Sign's step Make the disk image is missing", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", dropStep: "Make the disk image") },
             sentence: { _ in "Sign's step \"Make the disk image\" is missing." }),
    Mismatch(name: "notarize: Sign's step Sign the disk image is missing", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", dropStep: "Sign the disk image") },
             sentence: { _ in "Sign's step \"Sign the disk image\" is missing." }),
    Mismatch(name: "notarize: Sign's step Check the disk image is missing", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", dropStep: "Check the disk image") },
             sentence: { _ in "Sign's step \"Check the disk image\" is missing." }),
    Mismatch(name: "notarize: Sign failed at the disk image", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", conclusion: "failure", step: "Make the disk image", stepConclusion: "failure") },
             sentence: { _ in "Sign ended failure." }),
    Mismatch(name: "notarize: the disk image was not signed", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", step: "Sign the disk image", stepConclusion: "failure") },
             sentence: { _ in "Sign's step \"Sign the disk image\" ended failure." }),
    // Check 14 reads a "Check ..." step of an earlier job before the stage's own list does.
    Mismatch(name: "notarize: the disk image check failed", stage: .notarize, change: { h, _ in
        try setJob(h, "Sign", step: "Check the disk image", stepConclusion: "failure") },
             sentence: { _ in "Sign step \"Check the disk image\" ended failure." }),
    Mismatch(name: "publish: not accepted", stage: .publish, change: { h, _ in try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"Accepted\"", "\"Invalid\"") },
             sentence: { _ in "Notarize shows no Accepted answer with a submission ID." }),
    Mismatch(name: "publish: not stapled", stage: .publish, change: { h, _ in try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"stapled\": true", "\"stapled\": false") },
             sentence: { _ in "Notarize shows no validated staple." }),
    Mismatch(name: "publish: no submission ID", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "2efe2717-0000-4000-8000-000000000036", "none") },
             sentence: { _ in "Notarize shows no Accepted answer with a submission ID." }),
    Mismatch(name: "publish: no Gatekeeper", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"gatekeeper\": \"accepted\"", "\"gatekeeper\": \"rejected\"") },
             sentence: { _ in "Notarize shows no Gatekeeper acceptance." }),
    Mismatch(name: "publish: the copy failed", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"download\": \"passed\"", "\"download\": \"failed\"") },
             sentence: { _ in "Notarize shows no passed check of the unpacked copy." }),
    Mismatch(name: "publish: another commit", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"commit\": \"\(c.commit)\"", "\"commit\": \"\(c.between)\"") },
             sentence: { _ in "Notarize shows another commit or version." }),
    Mismatch(name: "publish: no SHA-256", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", c.finalSHA256, "none") },
             sentence: { _ in "Notarize shows no SHA-256 of the zip." }),
    Mismatch(name: "publish: the log shows no staple", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "notarize.sh: stapled and validated ", "notarize.sh: tried ") },
             sentence: { _ in "Notarize shows no validated staple." }),
    Mismatch(name: "publish: the log shows only the disk image's staple", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "notarize.sh: stapled and validated dist/app/MacMosh.app",
                    "notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg") },
             sentence: { _ in "Notarize shows no validated staple." }),
    Mismatch(name: "publish: the app's staple line with more after it", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "notarize.sh: stapled and validated dist/app/MacMosh.app",
                    "notarize.sh: stapled and validated dist/app/MacMosh.app.extra") },
             sentence: { _ in "Notarize shows no validated staple." }),
    Mismatch(name: "publish: the app's staple line naming another path", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "notarize.sh: stapled and validated dist/app/MacMosh.app",
                    "notarize.sh: stapled and validated dist/signed/MacMosh-0.1.0.dmg") },
             sentence: { _ in "Notarize shows no validated staple." }),
    Mismatch(name: "publish: the log shows no Accepted answer", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "notarize.sh: Apple accepted submission ", "notarize.sh: Apple answered submission ") },
             sentence: { _ in "Notarize shows no Accepted answer with a submission ID." }),
    Mismatch(name: "publish: the log shows no Gatekeeper acceptance", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "notarized: Gatekeeper accepted ", "notarized: Gatekeeper rejected ") },
             sentence: { _ in "Notarize shows no Gatekeeper acceptance." }),
    Mismatch(name: "publish: the log shows no passed copy", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "the unpacked copy passed", "the unpacked copy failed") },
             sentence: { _ in "Notarize shows no passed check of the unpacked copy." }),
    Mismatch(name: "publish: the log shows another checksum", stage: .publish, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5005.txt", c.finalSHA256, other64) },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    Mismatch(name: "publish: the log shows no verification", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5005.txt", "four assets, zip SHA-256", "one asset, zip SHA-256") },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    Mismatch(name: "publish: the disk image not accepted", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"disk_image_status\": \"Accepted\"", "\"disk_image_status\": \"Invalid\"") },
             sentence: { _ in "Notarize shows no Accepted answer for the disk image with a submission ID." }),
    Mismatch(name: "publish: no submission ID for the disk image", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "2efe2717-0000-4000-8000-000000000037", "none") },
             sentence: { _ in "Notarize shows no Accepted answer for the disk image with a submission ID." }),
    Mismatch(name: "publish: the disk image not stapled", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"disk_image_stapled\": true", "\"disk_image_stapled\": false") },
             sentence: { _ in "Notarize shows no validated staple of the disk image." }),
    Mismatch(name: "publish: no Gatekeeper for the disk image", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"disk_image_gatekeeper\": \"accepted\"", "\"disk_image_gatekeeper\": \"rejected\"") },
             sentence: { _ in "Notarize shows no Gatekeeper acceptance of the disk image." }),
    Mismatch(name: "publish: the mounted copy failed", stage: .publish, change: { h, _ in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"disk_image_check\": \"passed\"", "\"disk_image_check\": \"failed\"") },
             sentence: { _ in "Notarize shows no passed check of the mounted disk image." }),
    Mismatch(name: "publish: no SHA-256 of the disk image", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", c.imageSHA256, "none") },
             sentence: { _ in "Notarize shows no SHA-256 of the disk image." }),
    Mismatch(name: "publish: the disk image's app is another", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"disk_image_app_cdhash\": \"\(c.appCDHash)\"", "\"disk_image_app_cdhash\": \"\(other64)\"") },
             sentence: { _ in "Notarize shows a disk image whose app is not the notarized app." }),
    Mismatch(name: "publish: the disk image's app has no cdhash", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"app_cdhash\": \"\(c.appCDHash)\"", "\"app_cdhash\": \"none\"") },
             sentence: { _ in "Notarize shows a disk image whose app is not the notarized app." }),
    // Both values wrong in the same way: only the form check, not the equality test, refuses two values that agree.
    Mismatch(name: "publish: neither cdhash is 64 hex", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/evidence-notarize/evidence-notarize.json", "\"\(c.appCDHash)\"", "\"none\"") },
             sentence: { _ in "Notarize shows a disk image whose app is not the notarized app." }),
    Mismatch(name: "publish: another disk image checksum", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/verified-publish-handoff/MacMosh-0.1.0.dmg.sha256", c.imageSHA256, other64) },
             sentence: { _ in "verify-publication's disk image checksum is not Notarize's." }),
    // A hand-off without the image's checksum file reads as an empty value, which is refused, not skipped.
    Mismatch(name: "publish: the hand-off has no disk image checksum", stage: .publish, change: { h, _ in
        try FileManager.default.removeItem(at: reply(h, "artifacts/1001/verified-publish-handoff/MacMosh-0.1.0.dmg.sha256")) },
             sentence: { _ in "verify-publication's disk image checksum is not Notarize's." }),
    // Review Focus 2: Notarize's own step, which no evidence key and no "Check ..." step shows, ended failure.
    Mismatch(name: "publish: Notarize failed at the disk image", stage: .publish, change: { h, _ in
        try setJob(h, "Notarize", conclusion: "failure", step: "Notarize and staple the disk image", stepConclusion: "failure") },
             sentence: { _ in "Notarize ended failure." }),
    Mismatch(name: "publish: the log shows only the app's staple", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "notarize.sh: disk image: stapled and validated ", "notarize.sh: disk image: tried ") },
             sentence: { _ in "Notarize shows no validated staple of the disk image." }),
    Mismatch(name: "publish: the log shows only the app's Accepted answer", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "notarize.sh: disk image: Apple accepted submission ", "notarize.sh: disk image: Apple answered submission ") },
             sentence: { _ in "Notarize shows no Accepted answer for the disk image with a submission ID." }),
    Mismatch(name: "publish: the log shows no Gatekeeper acceptance of the disk image", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "image-notarized: Gatekeeper accepted ", "image-notarized: Gatekeeper rejected ") },
             sentence: { _ in "Notarize shows no Gatekeeper acceptance of the disk image." }),
    Mismatch(name: "publish: the log shows no passed check of the mounted disk image", stage: .publish, change: { h, _ in
        try noArtifacts(h); try replace(h, "logs/5004.txt", "the mounted copy passed", "the mounted copy failed") },
             sentence: { _ in "Notarize shows no passed check of the mounted disk image." }),
    // The one pattern then matches nothing, so `verified` is empty and the zip's check, which comes first, refuses.
    Mismatch(name: "publish: the log shows no disk image checksum", stage: .publish, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5005.txt", ", disk image SHA-256 \(c.imageSHA256)", "") },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    Mismatch(name: "publish: the log shows another disk image checksum", stage: .publish, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5005.txt", c.imageSHA256, other64) },
             sentence: { _ in "verify-publication's disk image checksum is not Notarize's." }),
    Mismatch(name: "publish: the log shows the two-asset line", stage: .publish, change: { h, c in
        try noArtifacts(h)
        try replace(h, "logs/5005.txt", "four assets, zip SHA-256 \(c.finalSHA256), disk image SHA-256 \(c.imageSHA256)", "two assets, SHA-256 \(c.finalSHA256)") },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    // Review Focus 4: each log line is matched whole, so more after it is no match.
    Mismatch(name: "publish: the disk image's staple line with more after it", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg",
                    "notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg.part") },
             sentence: { _ in "Notarize shows no validated staple of the disk image." }),
    Mismatch(name: "publish: the disk image's Accepted line with more after it", stage: .publish, change: { h, _ in
        try noArtifacts(h)
        try replace(h, "logs/5004.txt", "Apple accepted submission 2efe2717-0000-4000-8000-000000000037",
                    "Apple accepted submission 2efe2717-0000-4000-8000-000000000037 x") },
             sentence: { _ in "Notarize shows no Accepted answer for the disk image with a submission ID." }),
    Mismatch(name: "publish: verify-publication's line with more after it", stage: .publish, change: { h, c in
        try noArtifacts(h); try replace(h, "logs/5005.txt", "disk image SHA-256 \(c.imageSHA256)", "disk image SHA-256 \(c.imageSHA256) x") },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    Mismatch(name: "publish: latest cannot be read", stage: .publish, change: { h, _ in
        try "500\n".write(to: reply(h, "GET_releases_latest.json.status"), atomically: true, encoding: .utf8) },
             sentence: { _ in "could not read releases/latest from GitHub." }),
    Mismatch(name: "publish: another checksum", stage: .publish, change: { h, c in
        try replace(h, "artifacts/1001/verified-publish-handoff/MacMosh-0.1.0.zip.sha256", c.finalSHA256, other64) },
             sentence: { _ in "verify-publication's checksum is not Notarize's." }),
    Mismatch(name: "publish: a draft", stage: .publish, change: { h, _ in
        try "[{\"tag_name\": \"v0.1.0\", \"draft\": true, \"name\": \"MacMosh 0.1.0\"}]\n".write(to: reply(h, "GET_releases.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "a release or draft for v0.1.0 already exists." }),
    Mismatch(name: "publish: a release", stage: .publish, change: { h, _ in
        try "[{\"tag_name\": \"v0.1.0\", \"draft\": false, \"name\": \"MacMosh 0.1.0\"}]\n".write(to: reply(h, "GET_releases.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "a release or draft for v0.1.0 already exists." }),
    Mismatch(name: "publish: a higher one", stage: .publish, change: { h, _ in
        try remove(h, "GET_releases_latest.json.status")
        try "{\"tag_name\": \"v0.2.0\", \"name\": \"MacMosh 0.2.0\"}\n".write(to: reply(h, "GET_releases_latest.json"), atomically: true, encoding: .utf8) },
             sentence: { _ in "v0.2.0 is published and higher than v0.1.0." }),
]

/// Issue #302: a check that is queued, still running or not made yet is told apart from one that failed, on the tagged
/// commit (11) and on a commit between it and the workflow commit (13). A failed check is named before one not finished,
/// on the same commit and across commits.
private let unfinishedChecks: [Mismatch] = [
    Mismatch(name: "11 macos-26 still running", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"name\": \"check (macos-26)\", \"status\": \"in_progress\", \"conclusion\": null") },
             sentence: { c in "check (macos-26) has not finished on \(c.commit.prefix(8)); run this again when it has." }),
    Mismatch(name: "11 a newer macos-15 queued", stage: .sign, change: { h, c in
        try setJSON(h, "GET_commits_\(c.commit)_check-runs.json") { object in
            guard var reply = object as? [String: Any], var runs = reply["check_runs"] as? [[String: Any]] else { return }
            runs.append(["id": 7002, "name": "check (macos-15)", "status": "queued", "conclusion": NSNull(),
                         "app": ["id": 15368, "slug": "github-actions"]])
            reply["check_runs"] = runs; reply["total_count"] = runs.count; object = reply } },
             sentence: { c in "check (macos-15) has not finished on \(c.commit.prefix(8)); run this again when it has." }),
    Mismatch(name: "11 macos-15 running and macos-26 failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"id\": 6001, \"name\": \"check (macos-15)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6001, \"name\": \"check (macos-15)\", \"status\": \"in_progress\", \"conclusion\": null")
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"failure\"") },
             sentence: { c in "check (macos-26) did not succeed on \(c.commit.prefix(8))." }),
    Mismatch(name: "13 checks still running", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.between)_check-runs.json", "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"in_progress\", \"conclusion\": null") },
             sentence: { c in "check (macos-26) has not finished on \(c.between.prefix(8)); run this again when it has." }),
    Mismatch(name: "13 no check runs yet", stage: .sign, change: { h, c in
        try "{\"total_count\": 0, \"check_runs\": []}\n".write(to: reply(h, "GET_commits_\(c.between)_check-runs.json"), atomically: true, encoding: .utf8) },
             sentence: { c in "check (macos-15) has not finished on \(c.between.prefix(8)); run this again when it has." }),
    Mismatch(name: "13 one check running and one failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.between)_check-runs.json", "\"id\": 6011, \"name\": \"check (macos-15)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6011, \"name\": \"check (macos-15)\", \"status\": \"in_progress\", \"conclusion\": null")
        try replace(h, "GET_commits_\(c.between)_check-runs.json", "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"failure\"") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
    // A check not finished on the tagged commit waits until every commit between has been looked at for a failure.
    Mismatch(name: "11 running and 13 failed", stage: .sign, change: { h, c in
        try replace(h, "GET_commits_\(c.commit)_check-runs.json", "\"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"name\": \"check (macos-26)\", \"status\": \"in_progress\", \"conclusion\": null")
        try replace(h, "GET_commits_\(c.between)_check-runs.json", "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"success\"",
                    "\"id\": 6012, \"name\": \"check (macos-26)\", \"status\": \"completed\", \"conclusion\": \"failure\"") },
             sentence: { c in "\(c.between.prefix(8)) changed .github/ or scripts/ without a merged pull request whose two checks passed." }),
]

/// Each field the script reads, removed from its reply, with the path and the label it names.
private struct Lacking: Sendable {
    let stage: ApprovalStage
    let file: @Sendable (ApprovalCommits) -> String
    let remove: [String]
    let path: @Sendable (ApprovalCommits) -> String
    let label: String
}

private let lackingFields: [Lacking] = {
    var list: [Lacking] = []
    func add(_ stage: ApprovalStage, _ file: @escaping @Sendable (ApprovalCommits) -> String, _ path: @escaping @Sendable (ApprovalCommits) -> String,
             _ fields: [([String], String)]) {
        for (remove, label) in fields { list.append(Lacking(stage: stage, file: file, remove: remove, path: path, label: label)) }
    }
    add(.sign, { _ in "GET_actions_runs_1001.json" }, { _ in "actions/runs/1001" },
        [(["path"], "path"), (["event"], "event"), (["display_title"], "display_title")])
    add(.sign, { _ in "GET_actions_runs_1001_pending_deployments.json" }, { _ in "actions/runs/1001/pending_deployments" },
        [(["0", "environment", "name"], "environment.name"), (["0", "current_user_can_approve"], "current_user_can_approve")])
    add(.sign, { _ in "GET_actions_runs_1001_jobs.json" }, { _ in "actions/runs/1001/jobs" },
        [(["total_count"], "total_count"), (["jobs"], "jobs"), (["jobs", "0", "id"], "jobs[].id"), (["jobs", "0", "name"], "jobs[].name"), (["jobs", "0", "status"], "jobs[].status"),
         (["jobs", "0", "conclusion"], "jobs[].conclusion"), (["jobs", "0", "steps"], "jobs[].steps"),
         (["jobs", "0", "steps", "0", "name"], "jobs[].steps[].name"), (["jobs", "0", "steps", "0", "conclusion"], "jobs[].steps[].conclusion")])
    add(.sign, { _ in "GET_actions_runs_2001.json" }, { _ in "actions/runs/2001" },
        [(["path"], "path"), (["head_repository", "full_name"], "head_repository.full_name"), (["conclusion"], "conclusion"),
         (["run_attempt"], "run_attempt"), (["event"], "event"), (["head_branch"], "head_branch"), (["head_sha"], "head_sha")])
    add(.sign, { _ in "GET_actions_runs_1001_artifacts.json" }, { _ in "actions/runs/1001/artifacts" },
        [(["total_count"], "total_count"), (["artifacts"], "artifacts"), (["artifacts", "0", "name"], "artifacts[].name")])
    add(.sign, { _ in "GET_git_ref_tags_v0.1.0.json" }, { _ in "git/ref/tags/v0.1.0" },
        [(["object", "type"], "object.type"), (["object", "sha"], "object.sha")])
    add(.sign, { c in "GET_git_tags_\(c.tagObject).json" }, { c in "git/tags/\(c.tagObject)" },
        [(["object", "type"], "object.type"), (["object", "sha"], "object.sha"), (["message"], "message")])
    add(.sign, { _ in "GET_pulls_7.json" }, { _ in "pulls/7" }, [(["merged_at"], "merged_at"), (["merge_commit_sha"], "merge_commit_sha")])
    add(.sign, { c in "GET_commits_\(c.commit)_check-runs.json" }, { c in "commits/\(c.commit)/check-runs" },
        [(["total_count"], "total_count"), (["check_runs"], "check_runs"), (["check_runs", "0", "id"], "check_runs[].id"),
         (["check_runs", "0", "name"], "check_runs[].name"), (["check_runs", "0", "app"], "check_runs[].app.slug"),
         (["check_runs", "0", "app", "slug"], "check_runs[].app.slug"), (["check_runs", "0", "status"], "check_runs[].status"),
         (["check_runs", "0", "conclusion"], "check_runs[].conclusion")])
    add(.sign, { c in "GET_commits_\(c.between)_pulls.json" }, { c in "commits/\(c.between)/pulls" },
        [(["0", "merged_at"], "merged_at"), (["0", "merge_commit_sha"], "merge_commit_sha")])
    return list
}()

extension HostScriptTests {
    /// scripts/release-approve.sh (issue #36): GET requests only, on recorded replies; it prints the approval
    /// comment, or the one check that failed.
    @Suite struct ReleaseApproveTests {
        @Test(arguments: ApprovalStage.allCases)
        func printsTheCommentForEachStage(_ stage: ApprovalStage) throws {
            let (h, c) = try approval(stage); defer { h.cleanUp() }
            let out = approve(h, stage)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == comment(stage, c))
            #expect(!out.stderr.contains("refused"))
            #expect(out.stderr.contains("release-approve.sh: read evidence-authorize from the artifact\n")) }

        /// Issue #231: a producer run started by hand on main, as a trial was, is refused at check 7 for every stage,
        /// before its release context, the tag, any pull request or any check run is read.
        @Test(arguments: ApprovalStage.allCases)
        func refusesAHandStartedRunOnMain(_ stage: ApprovalStage) throws {
            let (h, c) = try approval(stage); defer { h.cleanUp() }
            try asAHandStartedRunOnMain(h, c)
            let out = approve(h, stage)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-approve.sh: refused: producer run 2001's event workflow_dispatch on main is not a pushed release tag.\n",
                    "\(out.stderr)")
            #expect(out.stdout.isEmpty)
            #expect(!h.calls.contains { $0.hasPrefix("gh run download ") || $0.contains("/git/") || $0.contains("/pulls") || $0.contains("/commits/") },
                    "\(h.calls)") }

        /// Issue #231: a hand-started run on main whose own commit changed scripts/ is refused before any commit is
        /// checked.
        @Test func refusesAHandStartedRunOfTheCommitThatChangedScripts() throws {
            let (h, c) = try approval(.sign); defer { h.cleanUp() }
            try asAHandStartedRunOnMain(h, c)
            try replaceEverywhere(h, c.commit, c.between)
            let out = approve(h, .sign)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-approve.sh: refused: producer run 2001's event workflow_dispatch on main is not a pushed release tag.\n",
                    "\(out.stderr)")
            #expect(!h.calls.contains { $0.contains("/commits/") }) }

        /// The changes to the repository, each in a harness of its own.
        @Test(arguments: mismatches.filter(\.repository))
        fileprivate func refusesEachMismatchOfTheRepository(_ mismatch: Mismatch) throws {
            let (h, c) = try approval(mismatch.stage, versionBefore: mismatch.versionBefore); defer { h.cleanUp() }
            try expectRefusal(h, c, mismatch) }

        /// The changes to the replies alone, one harness for each stage, the replies written again before each.
        @Test func refusesEachMismatchOfTheReplies() throws {
            for stage in ApprovalStage.allCases {
                let cases = mismatches.filter { !$0.repository && $0.stage == stage }
                guard !cases.isEmpty else { continue }
                let (h, c) = try approval(stage); defer { h.cleanUp() }
                for mismatch in cases {
                    try ApprovalReplies.write(h, c, stage: stage)
                    try expectRefusal(h, c, mismatch) } } }

        /// Issue #302: each check that has not finished, in a harness of its own.
        @Test(arguments: unfinishedChecks)
        fileprivate func refusesACheckThatHasNotFinished(_ mismatch: Mismatch) throws {
            let (h, c) = try approval(mismatch.stage); defer { h.cleanUp() }
            try expectRefusal(h, c, mismatch) }

        fileprivate func expectRefusal(_ h: ReleaseHarness, _ c: ApprovalCommits, _ mismatch: Mismatch) throws {
            try mismatch.change(h, c)
            var sentence = mismatch.sentence(c)
            if mismatch.name == "12 workflow commit not pushed" {
                let head = h.git(["rev-parse", "HEAD"]).stdout.prefix(8)
                sentence = "\(head) is not on main's first-parent history."
            }
            if mismatch.name == "12 workflow commit before the commit" {
                let head = h.git(["rev-parse", "HEAD"]).stdout.prefix(8)
                sentence = "the workflow commit \(head) is not \(c.commit.prefix(8)) or a commit after it on main."
            }
            let out = approve(h, mismatch.stage)
            #expect(out.exitCode == 1, "\(mismatch.name)")
            #expect(out.stderr == "release-approve.sh: refused: " + sentence + "\n", "\(mismatch.name)")
            #expect(out.stdout.isEmpty, "\(mismatch.name)") }

        /// Ruling 15 of the disk-image plan (#246): no refusal test is dropped or renamed. The three sets are written out
        /// by hand, not computed from the code, which would always agree with itself: copied from the files as they stood at
        /// 06175fd, plus the names the disk image's stage 4 added since (Task 11's two, this fix wave's one and Task 17's disk
        /// image cases, in the first set). A later task may add a case; a renamed or dropped one fails here.
        @Test func noRefusalTestIsDropped() {
            let approveMismatches: Set<String> = [
                "1 path",
                "2 event",
                "3 title",
                "4 two environments",
                "4 nothing waits",
                "4 not a list",
                "4 another environment",
                "4 a reply cut short",
                "4 cannot approve",
                "5 another stage waits",
                "5 more jobs than a page",
                "5 a job count that is not a number",
                "6 producer path",
                "6 producer repository",
                "6 producer failed",
                "6 producer attempt",
                "7 producer event",
                "7 hand-started on main at sign",
                "7 hand-started on main at notarize",
                "7 hand-started on main at publish",
                "7 hand-started on the tag",
                "7 pushed to main",
                "7 pushed to a v branch that is no version",
                "8 no context",
                "8 context shape",
                "8 context kind",
                "8 context commit",
                "8 context tag",
                "9 more artifacts than a page",
                "9 one artifact more than listed",
                "9 no record",
                "9 another workflow commit",
                "9 record kind",
                "9 record shape",
                "9 record commit",
                "9 record names no commit",
                "9 checkout behind",
                "9 checkout changed",
                "10 lightweight",
                "10 tag moved",
                "10 tag on another commit",
                "10 message",
                "11 not merged",
                "11 merged as another",
                "11 version unchanged",
                "11 macos-26 failed",
                "11 the newest macos-15 failed",
                "11 macos-26 only from another app",
                "11 a check run of no app",
                "11 more check runs than a page",
                "11 commit not here",
                "12 tagged commit not on main",
                "12 no origin",
                "12 workflow commit not pushed",
                "12 workflow commit before the commit",
                "13 no pull request",
                "13 not merged",
                "13 another merge commit",
                "13 checks failed",
                "13 one check run more than listed",
                "14 job failed",
                "14 check step failed",
                "sign: another zip",
                "sign: another zip in the log",
                "sign: another version",
                "sign: another version in the log",
                "sign: another commit in the log",
                "sign: another tag in the log",
                "sign: a trial's line in a release's log",
                "sign: no context in the log",
                "sign: a later line in the log names another version",
                "notarize: a step missing",
                "notarize: keychain kept",
                "publish: not accepted",
                "publish: not stapled",
                "publish: no submission ID",
                "publish: no Gatekeeper",
                "publish: the copy failed",
                "publish: another commit",
                "publish: no SHA-256",
                "publish: the log shows no staple",
                "publish: the log shows only the disk image's staple",
                "publish: the app's staple line with more after it",
                "publish: the app's staple line naming another path",
                "publish: the log shows no Accepted answer",
                "publish: the log shows no Gatekeeper acceptance",
                "publish: the log shows no passed copy",
                "publish: the log shows another checksum",
                "publish: the log shows no verification",
                "publish: latest cannot be read",
                "publish: another checksum",
                "publish: a draft",
                "publish: a release",
                "publish: a higher one",
                "notarize: Sign's step Make the disk image is missing",
                "notarize: Sign's step Sign the disk image is missing",
                "notarize: Sign's step Check the disk image is missing",
                "notarize: Sign failed at the disk image",
                "notarize: the disk image was not signed",
                "notarize: the disk image check failed",
                "publish: the disk image not accepted",
                "publish: no submission ID for the disk image",
                "publish: the disk image not stapled",
                "publish: no Gatekeeper for the disk image",
                "publish: the mounted copy failed",
                "publish: no SHA-256 of the disk image",
                "publish: the disk image's app is another",
                "publish: the disk image's app has no cdhash",
                "publish: neither cdhash is 64 hex",
                "publish: another disk image checksum",
                "publish: the hand-off has no disk image checksum",
                "publish: Notarize failed at the disk image",
                "publish: the log shows only the app's staple",
                "publish: the log shows only the app's Accepted answer",
                "publish: the log shows no Gatekeeper acceptance of the disk image",
                "publish: the log shows no passed check of the mounted disk image",
                "publish: the log shows no disk image checksum",
                "publish: the log shows another disk image checksum",
                "publish: the log shows the two-asset line",
                "publish: the disk image's staple line with more after it",
                "publish: the disk image's Accepted line with more after it",
                "publish: verify-publication's line with more after it",
            ]
            let publishCases: Set<String> = [
                "draftOtherBody",
                "publicOtherMarker",
                "publicOtherFiles",
                "publicOtherBytes",
                "latestHigher",
                "latestFails",
                "lightweight",
                "otherTagObject",
                "fifthFile",
                "zipDiffers",
                "contextOther",
            ]
            let verifyPublicationCases: Set<String> = [
                "an extra file",
                "another context",
                "a zip that is not its checksum's",
            ]
            // Issue #302's cases of a check that has not finished.
            let unfinishedCases: Set<String> = [
                "11 macos-26 still running",
                "11 a newer macos-15 queued",
                "11 macos-15 running and macos-26 failed",
                "13 checks still running",
                "13 no check runs yet",
                "13 one check running and one failed",
                "11 running and 13 failed",
            ]
            #expect(Set(mismatches.map(\.name)).isSuperset(of: approveMismatches),
                    "\(approveMismatches.subtracting(mismatches.map(\.name)).sorted())")
            #expect(Set(unfinishedChecks.map(\.name)).isSuperset(of: unfinishedCases),
                    "\(unfinishedCases.subtracting(unfinishedChecks.map(\.name)).sorted())")
            #expect(Set(HostScriptTests.ReleasePublishStepTests.Case.allCases.map(\.rawValue)).isSuperset(of: publishCases),
                    "\(publishCases.subtracting(HostScriptTests.ReleasePublishStepTests.Case.allCases.map(\.rawValue)).sorted())")
            #expect(Set(ReleaseWorkflowTests.verifyPublicationRefusals.map(\.name)).isSuperset(of: verifyPublicationCases),
                    "\(verifyPublicationCases.subtracting(ReleaseWorkflowTests.verifyPublicationRefusals.map(\.name)).sorted())") }

        @Test func checksTheCommitsBetweenTheTagAndTheWorkflowCommit() throws {
            for stage in ApprovalStage.allCases {
                let (h, c) = try approval(stage); defer { h.cleanUp() }
                #expect(approve(h, stage).exitCode == 0)
                #expect(h.calls.contains { $0.hasPrefix("gh api repos/sample/macmosh/commits/\(c.between)/pulls ") })
                #expect(h.calls.contains { $0.hasPrefix("gh api repos/sample/macmosh/commits/\(c.between)/check-runs") })
                #expect(!h.calls.contains { $0.contains("/commits/\(c.workflowSHA)/") }) } }

        @Test func readsTheEvidenceFromTheLogWhenNoArtifactIsListed() throws {
            for stage in ApprovalStage.allCases {
                let (h, c) = try approval(stage); defer { h.cleanUp() }
                try "{\"total_count\": 0, \"artifacts\": []}\n".write(to: reply(h, "GET_actions_runs_1001_artifacts.json"), atomically: true, encoding: .utf8)
                let out = approve(h, stage)
                #expect(out.exitCode == 0, "\(stage): \(out.stderr)")
                #expect(out.stdout == comment(stage, c))
                #expect(out.stderr.contains("release-approve.sh: read evidence-authorize from the job log\n"), "\(out.stderr)")
                #expect(!h.calls.contains { $0.hasPrefix("gh run download 1001 ") })
                if stage == .sign { #expect(out.stderr.contains("read protected-handoff from the job log")) }
                if stage == .publish { #expect(out.stderr.contains("read evidence-notarize from the job log") && out.stderr.contains("read verified-publish-handoff from the job log")) } } }

        /// Issue #231: with no artifact listed, so that the evidence would come from the job logs, a hand-started run
        /// on main is refused all the same, and no log is read.
        @Test func refusesAHandStartedRunOnMainFromTheLog() throws {
            for stage in [ApprovalStage.sign, .notarize] {
                let (h, c) = try approval(stage); defer { h.cleanUp() }
                try asAHandStartedRunOnMain(h, c)
                try noArtifacts(h)
                let out = approve(h, stage)
                #expect(out.exitCode == 1)
                #expect(out.stderr == "release-approve.sh: refused: producer run 2001's event workflow_dispatch on main is not a pushed release tag.\n",
                        "\(out.stderr)")
                #expect(out.stdout.isEmpty)
                #expect(!h.calls.contains { $0.contains("/logs") }, "\(h.calls)") } }

        /// Issue #207: a check run of that name from another app neither passes a commit nor fails one. Here a newer
        /// failed "check (macos-15)" of another app is ignored.
        @Test func ignoresACheckRunOfAnotherApp() throws {
            let (h, c) = try approval(.sign); defer { h.cleanUp() }
            try setJSON(h, "GET_commits_\(c.commit)_check-runs.json") { object in
                guard var reply = object as? [String: Any], var runs = reply["check_runs"] as? [[String: Any]] else { return }
                runs.append(["id": 7001, "name": "check (macos-15)", "status": "completed", "conclusion": "failure",
                             "app": ["id": 99, "slug": "other-checks"]])
                reply["check_runs"] = runs
                reply["total_count"] = runs.count
                object = reply }
            let out = approve(h, .sign)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == comment(.sign, c)) }

        @Test func everyRecordedReplyIsRead() throws {
            var reached: Set<String> = []
            let runs: [(ApprovalStage, Bool)] = ApprovalStage.allCases.map { ($0, false) } + ApprovalStage.allCases.map { ($0, true) }
            var commits: ApprovalCommits?
            for (stage, fromLogs) in runs {
                let (h, c) = try approval(stage); defer { h.cleanUp() }
                commits = c
                if fromLogs {
                    try "{\"total_count\": 0, \"artifacts\": []}\n".write(to: reply(h, "GET_actions_runs_1001_artifacts.json"), atomically: true, encoding: .utf8) }
                #expect(approve(h, stage).exitCode == 0)
                let read = (try? String(contentsOf: h.replies.appendingPathComponent("read.txt"), encoding: .utf8)) ?? ""
                for name in read.split(separator: "\n") { reached.insert(String(name)); reached.insert(String(name) + ".status") }
                for call in h.calls {
                    let words = call.split(separator: " ").map(String.init)
                    if call.hasPrefix("gh run download "), let n = words.firstIndex(of: "-n") { reached.insert("artifacts/\(words[3])/\(words[n + 1])") } } }
            let c = try #require(commits)
            for name in try ApprovalReplies.files() {
                let filled = ApprovalReplies.fill(name, c)
                let artifact = filled.split(separator: "/").prefix(3).joined(separator: "/")
                #expect(reached.contains(filled) || (filled.hasPrefix("artifacts/") && reached.contains(artifact)), "\(name) is never read") } }

        /// Review Focus 5: each field, removed from its reply, in one harness whose replies are written again each time.
        @Test func refusesAReplyThatLacksAField() throws {
            let (h, c) = try approval(.sign); defer { h.cleanUp() }
            for lacking in lackingFields {
                try ApprovalReplies.write(h, c, stage: lacking.stage)
                try setJSON(h, lacking.file(c), removing(lacking.remove))
                let out = approve(h, lacking.stage)
                #expect(out.exitCode == 1, "\(lacking.remove)")
                #expect(out.stderr == "release-approve.sh: refused: GitHub's reply to \(lacking.path(c)) has no \(lacking.label).\n", "\(lacking.remove)") } }

        @Test func refusesAReleaseListOrLatestThatLacksAField() throws {
            for (body, latest, sentence) in [("[{\"draft\": false}]", nil, "GitHub's reply to releases has no [].tag_name."),
                                             ("[{\"tag_name\": \"v0.0.1\"}]", nil, "GitHub's reply to releases has no [].draft."),
                                             ("[]", "{\"name\": \"MacMosh 0.0.9\"}", "GitHub's reply to releases/latest has no tag_name.")] as [(String, String?, String)] {
                let (h, _) = try approval(.publish); defer { h.cleanUp() }
                try (body + "\n").write(to: reply(h, "GET_releases.json"), atomically: true, encoding: .utf8)
                if let latest {
                    try remove(h, "GET_releases_latest.json.status")
                    try (latest + "\n").write(to: reply(h, "GET_releases_latest.json"), atomically: true, encoding: .utf8) }
                let out = approve(h, .publish)
                #expect(out.exitCode == 1 && out.stderr == "release-approve.sh: refused: " + sentence + "\n", "\(out.stderr)") } }

        @Test func acceptsALowerLatestRelease() throws {
            let (h, c) = try approval(.publish); defer { h.cleanUp() }
            try remove(h, "GET_releases_latest.json.status")
            try "{\"tag_name\": \"v0.0.9\"}\n".write(to: reply(h, "GET_releases_latest.json"), atomically: true, encoding: .utf8)
            let out = approve(h, .publish)
            #expect(out.exitCode == 0 && out.stdout == comment(.publish, c), "\(out.stderr)") }

        @Test func makesOnlyGetRequests() throws {
            let (h, _) = try approval(.publish); defer { h.cleanUp() }
            #expect(approve(h, .publish).exitCode == 0)
            #expect(h.calls.contains { $0.hasPrefix("gh api --paginate repos/sample/macmosh/releases") }) }

        @Test func refusesAWrongShape() throws {
            let h = try ReleaseHarness(scripts: [script], standInBuild: false); defer { h.cleanUp() }
            for arguments in [[], ["abc", "sign"], ["1001", "approve"], ["1001"], ["1001", "sign", "now"]] {
                let out = h.run(arguments, script: script)
                #expect(out.exitCode == 2 && out.stderr == "usage: scripts/release-approve.sh <run-id> sign|notarize|publish\n", "\(arguments)") }
            #expect(!h.calls.contains { $0.hasPrefix("gh ") }) }

        @Test func refusesAnOriginThatIsNotOnGitHub() throws {
            let h = try ReleaseHarness(scripts: [script], standInBuild: false); defer { h.cleanUp() }
            let out = h.run(["1001", "sign"], script: script)
            #expect(out.exitCode == 1 && out.stderr == "release-approve.sh: refused: origin is not a GitHub repository.\n") }
    }
}

