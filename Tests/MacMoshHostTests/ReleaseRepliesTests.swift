import Foundation
import Testing

/// The stage release-approve.sh is asked about, and the job that waits at it.
enum ApprovalStage: String, CaseIterable {
    case sign, notarize, publish
    var job: String {
        switch self {
        case .sign: "Sign"
        case .notarize: "Notarize"
        case .publish: "Publish"
        }
    }
}

enum ApprovalKind { case release, trial }

/// The commits of the throwaway repository the recorded replies name, and two made-up checksums.
struct ApprovalCommits {
    let commit: String, tagObject: String, between: String, workflowSHA: String
    let zipSHA256 = String(repeating: "a1", count: 32)
    let finalSHA256 = String(repeating: "f2", count: 32)
}

/// The recorded GitHub replies of Tests/MacMoshHostTests/Fixtures/release-approve, reduced to the fields
/// release-approve.sh reads, with made-up names and placeholders for the commits (plan Task 9).
enum ApprovalReplies {
    static var fixtures: URL { HostHarness.repoRoot().appendingPathComponent("Tests/MacMoshHostTests/Fixtures/release-approve") }
    /// The protected workflow's jobs, in order (plan Task 14).
    static let jobs = ["Authorize trusted release source", "Verify handoff", "Sign", "Notarize", "Verify publication", "Publish", "Check the download"]

    /// Every fixture file, as a path relative to the fixtures folder.
    static func files() throws -> [String] {
        let root = fixtures.standardizedFileURL.path + "/"
        guard let walk = FileManager.default.enumerator(at: fixtures, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var names: [String] = []
        for case let url as URL in walk where (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
            names.append(String(url.standardizedFileURL.path.dropFirst(root.count)))
        }
        return names.sorted()
    }

    /// The history the replies describe, made with the real git and pushed to the harness's bare origin: a commit at
    /// version 0.0.9, the version-0.1.0 commit (`commit`) tagged v0.1.0 with "MacMosh 0.1.0 (#7)", a commit that
    /// touches scripts/ (`between`), and a last one that touches only docs/ (`workflowSHA`, HEAD). origin's URL is
    /// then the made-up github.com/sample/macmosh, which git rewrites to the bare repository.
    static func prepare(_ h: ReleaseHarness, versionBefore: String = "0.0.9") throws -> ApprovalCommits {
        let version = h.repo.appendingPathComponent("Sources/MacMoshKit/MacMoshKit.swift")
        func commit(_ message: String) throws {
            guard h.git(["add", "-A"]).exitCode == 0, h.git(["commit", "-q", "--allow-empty", "-m", message]).exitCode == 0 else {
                throw ReleaseHarnessError.setUp("git commit \(message) failed") }
        }
        func rev(_ name: String) -> String { h.git(["rev-parse", name]).stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
        try "    public static let version = \"\(versionBefore)\"\n".write(to: version, atomically: true, encoding: .utf8)
        try commit("version \(versionBefore)")
        try "    public static let version = \"0.1.0\"\n".write(to: version, atomically: true, encoding: .utf8)
        try commit("MacMosh 0.1.0 (#7)")
        let tagged = rev("HEAD")
        _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"])
        try "#!/bin/bash\n".write(to: h.repo.appendingPathComponent("scripts/x.sh"), atomically: true, encoding: .utf8)
        try commit("a script (#8)")
        let between = rev("HEAD")
        try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try "notes\n".write(to: h.repo.appendingPathComponent("docs/y.md"), atomically: true, encoding: .utf8)
        try commit("notes (#9)")
        let origin = h.root.appendingPathComponent("origin.git").path
        for arguments in [["push", "-q", "origin", "main", "v0.1.0"],
                          ["remote", "set-url", "origin", "https://github.com/sample/macmosh.git"],
                          ["config", "url.\(origin).insteadOf", "https://github.com/sample/macmosh.git"]] {
            guard h.git(arguments).exitCode == 0 else { throw ReleaseHarnessError.setUp("git \(arguments.joined(separator: " ")) failed") }
        }
        return ApprovalCommits(commit: tagged, tagObject: rev("refs/tags/v0.1.0"), between: between, workflowSHA: rev("HEAD"))
    }

    static func fill(_ text: String, _ c: ApprovalCommits) -> String {
        text.replacingOccurrences(of: "{{COMMIT}}", with: c.commit).replacingOccurrences(of: "{{TAG_OBJECT}}", with: c.tagObject)
            .replacingOccurrences(of: "{{BETWEEN}}", with: c.between).replacingOccurrences(of: "{{WORKFLOW_SHA}}", with: c.workflowSHA)
            .replacingOccurrences(of: "{{ZIP_SHA256}}", with: c.zipSHA256).replacingOccurrences(of: "{{FINAL_SHA256}}", with: c.finalSHA256)
    }

    /// Writes every fixture into `h.replies`, filled, as GitHub would answer while run 1001 waits at `stage`: the jobs
    /// before it succeeded, its job waits, the later ones have not started. A trial's producer run is a hand-started
    /// run on main, and its contexts and record say trial.
    static func write(_ h: ReleaseHarness, _ c: ApprovalCommits, stage: ApprovalStage, kind: ApprovalKind) throws {
        for name in try files() {
            var text = fill(try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8), c)
            if kind == .trial {
                text = text.replacingOccurrences(of: "\"kind\": \"release\"", with: "\"kind\": \"trial\"")
                    .replacingOccurrences(of: "\"tag\": \"v0.1.0\",\n  \"version\"", with: "\"tag\": \"\",\n  \"version\"")
                    .replacingOccurrences(of: "\"tag_object\": \"\(c.tagObject)\"", with: "\"tag_object\": \"\"")
                if name == "logs/5002.txt" {
                    // release-tag-gate.sh's context line for a trial.
                    text = text.replacingOccurrences(of: "release-tag-gate.sh: release v0.1.0 at ", with: "release-tag-gate.sh: trial main at ") }
                if name == "GET_actions_runs_2001.json" {
                    text = text.replacingOccurrences(of: "\"event\": \"push\"", with: "\"event\": \"workflow_dispatch\"")
                        .replacingOccurrences(of: "\"head_branch\": \"v0.1.0\"", with: "\"head_branch\": \"main\"") }
            }
            if name == "GET_actions_runs_1001_jobs.json" { text = try waiting(text, at: stage) }
            let url = h.replies.appendingPathComponent(fill(name, c))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// The jobs reply with the jobs before `stage` succeeded, its job waiting, and the rest not started.
    static func waiting(_ text: String, at stage: ApprovalStage) throws -> String {
        guard var reply = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              var list = reply["jobs"] as? [[String: Any]], let at = jobs.firstIndex(of: stage.job) else {
            throw ReleaseHarnessError.setUp("the jobs reply does not parse") }
        for index in list.indices {
            guard let name = list[index]["name"] as? String, let place = jobs.firstIndex(of: name), place >= at else { continue }
            list[index]["status"] = place == at ? "waiting" : "pending"
            list[index]["conclusion"] = NSNull()
            list[index]["steps"] = [Any]()
        }
        reply["jobs"] = list
        let data = try JSONSerialization.data(withJSONObject: reply, options: [.prettyPrinted, .sortedKeys])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

/// A made-up commit, for checks that need none of the repository.
private let madeUp = ApprovalCommits(commit: String(repeating: "c", count: 40), tagObject: String(repeating: "d", count: 40),
                                     between: String(repeating: "e", count: 40), workflowSHA: String(repeating: "b", count: 40))

extension HostScriptTests {
    /// The stand-in gh and the recorded GitHub replies release-approve.sh is tested on (issue #36).
    @Suite struct ReleaseRepliesTests {
        @Test func theStandInAnswersLikeGh() throws {
            let h = try ReleaseHarness(standInBuild: false); defer { h.cleanUp() }
            try "{\"event\":\"workflow_run\"}\n".write(to: h.replies.appendingPathComponent("GET_actions_runs_1001.json"), atomically: true, encoding: .utf8)
            let event = h.standIn("gh", ["api", "repos/sample/macmosh/actions/runs/1001", "--jq", ".event"])
            #expect(event.exitCode == 0 && event.stdout == "workflow_run\n", "\(event.stderr)")
            let missing = h.standIn("gh", ["api", "repos/sample/macmosh/actions/runs/1002"])
            #expect(missing.exitCode == 1 && missing.stdout == "{\"message\":\"Not Found\",\"status\":\"404\"}\n" && missing.stderr == "gh: Not Found (HTTP 404)\n")
            try "{}\n".write(to: h.replies.appendingPathComponent("GET_releases_latest.json"), atomically: true, encoding: .utf8)
            try "404\n".write(to: h.replies.appendingPathComponent("GET_releases_latest.json.status"), atomically: true, encoding: .utf8)
            let latest = h.standIn("gh", ["api", "--include", "repos/sample/macmosh/releases/latest"])
            #expect(latest.exitCode == 1 && latest.stdout.hasPrefix("HTTP/2.0 404 Not Found\n\n") && latest.stderr == "gh: Not Found (HTTP 404)\n")
            _ = h.standIn("gh", ["api", "--method", "POST", "repos/sample/macmosh/actions/runs/1001/pending_deployments", "-f", "state=approved"])
            let request = h.replies.appendingPathComponent("requests/1-POST-actions_runs_1001_pending_deployments.txt")
            #expect(try String(contentsOf: request, encoding: .utf8) == "state=approved\n")
            #expect(try String(contentsOf: h.replies.appendingPathComponent("read.txt"), encoding: .utf8)
                    == "GET_actions_runs_1001.json\nGET_releases_latest.json\n") }

        @Test func theStandInSkipsOptionValues() throws {
            let h = try ReleaseHarness(standInBuild: false); defer { h.cleanUp() }
            try "[{\"x\":1}]\n".write(to: h.replies.appendingPathComponent("GET_releases.json"), atomically: true, encoding: .utf8)
            let list = h.standIn("gh", ["api", "--paginate", "--jq", ".[].x", "-H", "Accept: y", "repos/sample/macmosh/releases?per_page=100"])
            #expect(list.exitCode == 0 && list.stdout == "1\n", "\(list.stderr)")
            try "".write(to: h.replies.appendingPathComponent("DELETE_releases_42.json"), atomically: true, encoding: .utf8)
            try "204\n".write(to: h.replies.appendingPathComponent("DELETE_releases_42.json.status"), atomically: true, encoding: .utf8)
            let deleted = h.standIn("gh", ["api", "--method", "DELETE", "repos/sample/macmosh/releases/42"])
            #expect(deleted.exitCode == 0 && deleted.stdout.isEmpty && deleted.stderr.isEmpty)
            #expect(h.standIn("gh", ["api", "--unknown", "repos/sample/macmosh/releases"]).exitCode == 97)
            #expect(h.standIn("gh", ["secret", "list"]).exitCode == 97) }

        @Test func theStandInDownloadsArtifactsAndLogs() throws {
            let h = try ReleaseHarness(standInBuild: false); defer { h.cleanUp() }
            let folder = h.replies.appendingPathComponent("artifacts/1001/evidence-sign")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "{}\n".write(to: folder.appendingPathComponent("evidence-sign.json"), atomically: true, encoding: .utf8)
            let into = h.root.appendingPathComponent("tmp/got").path
            #expect(h.standIn("gh", ["run", "download", "1001", "-n", "evidence-sign", "-D", into, "--repo", "sample/macmosh"]).exitCode == 0)
            #expect(FileManager.default.fileExists(atPath: into + "/evidence-sign.json"))
            let none = h.standIn("gh", ["run", "download", "1001", "-n", "evidence-other", "-D", into])
            #expect(none.exitCode == 1 && none.stderr == "no artifact matches any of the names or patterns provided\n")
            try FileManager.default.createDirectory(at: h.replies.appendingPathComponent("logs"), withIntermediateDirectories: true)
            try "a\tb\tc d\n".write(to: h.replies.appendingPathComponent("logs/5001.txt"), atomically: true, encoding: .utf8)
            try "{\"jobs\": [{\"id\": 5001}]}\n".write(to: h.replies.appendingPathComponent("GET_actions_runs_1001_jobs.json"), atomically: true, encoding: .utf8)
            // As gh 2.105.0: no job's log through run view while the run waits, even for a finished job.
            try "{\"status\": \"waiting\"}\n".write(to: h.replies.appendingPathComponent("GET_actions_runs_1001.json"), atomically: true, encoding: .utf8)
            let waiting = h.standIn("gh", ["run", "view", "--job", "5001", "--log", "--repo", "sample/macmosh"])
            #expect(waiting.exitCode == 1 && waiting.stdout.isEmpty
                    && waiting.stderr == "run 1001 is still in progress; logs will be available when it is complete\n", "\(waiting.stderr)")
            try "{\"status\": \"completed\"}\n".write(to: h.replies.appendingPathComponent("GET_actions_runs_1001.json"), atomically: true, encoding: .utf8)
            #expect(h.standIn("gh", ["run", "view", "--job", "5001", "--log", "--repo", "sample/macmosh"]).stdout == "a\tb\tc d\n")
            // The job-logs endpoint answers while the run waits, but prints a log's escape sequences only when allowed.
            let refused = h.standIn("gh", ["api", "repos/sample/macmosh/actions/jobs/5001/logs"])
            #expect(refused.exitCode == 1 && refused.stdout.isEmpty
                    && refused.stderr == "the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway\n")
            let log = h.standIn("gh", ["api", "repos/sample/macmosh/actions/jobs/5001/logs", "--allow-escape-sequences"])
            #expect(log.exitCode == 0 && log.stdout.hasSuffix("a\tb\tc d\n"), "\(log.stderr)")
            // The harness's text decoding drops a byte order mark, so its bytes are read in a script.
            let bytes = h.root.appendingPathComponent("bom.sh")
            try "gh api repos/sample/macmosh/actions/jobs/5001/logs --allow-escape-sequences | head -c 3 | od -An -tx1 | tr -d ' \\n'\n"
                .write(to: bytes, atomically: true, encoding: .utf8)
            #expect(h.runFile(bytes).stdout == "efbbbf") }

        @Test func everyReplyFileParses() throws {
            let names = try ApprovalReplies.files()
            #expect(names.count >= 20)
            for name in names where !name.hasPrefix("logs/") && !name.hasSuffix(".sha256") && !name.hasSuffix(".status") {
                let text = ApprovalReplies.fill(try String(contentsOf: ApprovalReplies.fixtures.appendingPathComponent(name), encoding: .utf8), madeUp)
                #expect((try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])) != nil, "\(name)") } }

        @Test func theRecordedRepliesNameNobody() throws {
            var owner: String?
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["config", "--get", "remote.origin.url"]; p.currentDirectoryURL = HostHarness.repoRoot()
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            let url = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let range = url.range(of: #"github\.com[:/]([^/]+)/"#, options: .regularExpression) {
                owner = String(url[range].dropFirst("github.com/".count).dropLast()) }
            for name in try ApprovalReplies.files() {
                let text = name + "\n" + (try String(contentsOf: ApprovalReplies.fixtures.appendingPathComponent(name), encoding: .utf8))
                #expect(!text.lowercased().contains("agent-inbox"), "\(name)")
                if let owner, !owner.isEmpty { #expect(!text.lowercased().contains(owner.lowercased()), "\(name) names the owner") }
                #expect(!text.contains("@"), "\(name)")
                #expect(text.replacingOccurrences(of: "github.com/sample/macmosh", with: "").range(of: "github.com/") == nil, "\(name)")
                #expect(text.range(of: "[0-9a-fA-F]{40}", options: .regularExpression) == nil, "\(name)")
                // A number of seven digits or more standing alone (a UUID's groups are not numbers).
                #expect(text.range(of: #"(?<![0-9A-Za-z-])[0-9]{7,}(?![0-9A-Za-z-])"#, options: .regularExpression) == nil, "\(name)") } }
    }
}
