import CryptoKit
import Foundation
import Testing

/// The release context in the gate's exact shape (plan Task 3): one key per line, keys in this order.
func releaseContextText(kind: String, tag: String, version: String, commit: String, tagObject: String,
                        zipSHA256: String? = nil) -> String {
    var lines = ["{", "  \"schema\": 1,", "  \"kind\": \"\(kind)\",", "  \"tag\": \"\(tag)\",", "  \"version\": \"\(version)\",",
                 "  \"commit\": \"\(commit)\","]
    if let zipSHA256 {
        lines += ["  \"tag_object\": \"\(tagObject)\",", "  \"zip_sha256\": \"\(zipSHA256)\""]
    } else {
        lines += ["  \"tag_object\": \"\(tagObject)\""]
    }
    return (lines + ["}"]).joined(separator: "\n") + "\n"
}

/// authorize's record, in the same shape.
func authorizeEvidenceText(kind: String, commit: String, workflowSHA: String) -> String {
    ["{", "  \"schema\": 1,", "  \"stage\": \"authorize\",", "  \"kind\": \"\(kind)\",", "  \"commit\": \"\(commit)\",",
     "  \"workflow_sha\": \"\(workflowSHA)\"", "}"].joined(separator: "\n") + "\n"
}

func sha256Hex(_ url: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
}

private let gate = "release-tag-gate.sh"
private let allowlist = ["Contents/Info.plist", "Contents/MacOS/MacMosh", "Contents/Helpers/macmosh",
                         "Contents/Resources/Assets.car", "Contents/Resources/AppIcon.icns", "Contents/_CodeSignature/CodeResources"]

private func harness() throws -> ReleaseHarness { try ReleaseHarness(scripts: [gate], standInBuild: false) }

private func rev(_ h: ReleaseHarness, _ name: String) -> String {
    h.git(["rev-parse", name]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// HEAD and the commit before it (an empty commit is added, so HEAD has a parent).
private func twoCommits(_ h: ReleaseHarness) -> (head: String, parent: String) {
    _ = h.git(["commit", "-q", "--allow-empty", "-m", "a second commit"])
    return (rev(h, "HEAD"), rev(h, "HEAD~1"))
}

private func run(_ h: ReleaseHarness, _ arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
    h.run(arguments, script: gate)
}

private func runTool(_ path: String, _ arguments: [String], in folder: URL) throws {
    let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments; p.currentDirectoryURL = folder
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try p.run(); p.waitUntilExit()
    #expect(p.terminationStatus == 0, "\(path) \(arguments)")
}

/// dist/z/MacMosh.app with the given files under it (any bytes), one of them given an extended attribute.
private func makeApp(_ h: ReleaseHarness, _ files: [String]) throws -> URL {
    let app = h.repo.appendingPathComponent("dist/z/MacMosh.app")
    for file in files {
        let url = app.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "stand-in \(file)\n".write(to: url, atomically: true, encoding: .utf8)
    }
    try runTool("/usr/bin/xattr", ["-w", "com.example.standin", "yes", app.appendingPathComponent("Contents/MacOS/MacMosh").path], in: h.repo)
    return app
}

private func zipApp(_ h: ReleaseHarness, _ app: URL, plain: Bool = false) throws {
    let flags = plain ? ["-c", "-k", "--keepParent"] : ["-c", "-k", "--norsrc", "--noextattr", "--noacl", "--keepParent"]
    try runTool("/usr/bin/ditto", flags + [app.path, h.repo.appendingPathComponent("dist/MacMosh-unsigned.zip").path], in: h.repo)
}

/// The gate's context mode for v0.1.0, tagged at HEAD, on the zip the test made.
private func contextOfTheZip(_ h: ReleaseHarness) -> (exitCode: Int32, stdout: String, stderr: String) {
    _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"])
    return run(h, ["context", "--ref", "refs/tags/v0.1.0", "--sha", rev(h, "HEAD"), "--output", h.runnerTemp.appendingPathComponent("c.json").path,
                   "--zip", "dist/MacMosh-unsigned.zip"])
}

private func zipSentence(_ entry: String) -> String {
    "release-tag-gate.sh: FAILED: the zip does not hold exactly the app's files (first difference: \(entry)).\n"
}

extension HostScriptTests {
    /// scripts/release-tag-gate.sh (issue #36): the release context of a tag, the zip's exact files, and the
    /// protected workflow's check from main. A run that is not from a pushed vX.Y.Z tag is refused (issue #231).
    @Suite struct ReleaseTagGateTests {
        @Test func writesTheContextOfAReleaseTag() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"]).exitCode == 0)
            let head = rev(h, "HEAD"), object = rev(h, "refs/tags/v0.1.0")
            let output = h.runnerTemp.appendingPathComponent("c.json")
            let out = run(h, ["context", "--ref", "refs/tags/v0.1.0", "--sha", head, "--output", output.path])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(try String(contentsOf: output, encoding: .utf8)
                    == releaseContextText(kind: "release", tag: "v0.1.0", version: "0.1.0", commit: head, tagObject: object))
            #expect(out.stdout == "release-tag-gate.sh: release v0.1.0 at \(head) (version 0.1.0)\n") }

        /// Issue #231: main is not a release, whatever is tagged; no context is written and nothing is printed.
        @Test func refusesTheContextOfMain() throws {
            let h = try harness(); defer { h.cleanUp() }
            let head = rev(h, "HEAD")
            for tagged in [false, true] {
                if tagged { #expect(h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"]).exitCode == 0) }
                let output = h.runnerTemp.appendingPathComponent("c.json")
                for extra in [[], ["--zip", "dist/MacMosh-unsigned.zip"]] {
                    let out = run(h, ["context", "--ref", "refs/heads/main", "--sha", head, "--output", output.path] + extra)
                    #expect(out.exitCode == 1, "\(tagged) \(extra)")
                    #expect(out.stderr == "release-tag-gate.sh: FAILED: the ref refs/heads/main is not refs/tags/vX.Y.Z.\n", "\(out.stderr)")
                    #expect(out.stdout.isEmpty)
                    #expect(!FileManager.default.fileExists(atPath: output.path)) } } }

        @Test(arguments: ["ref", "main", "not-a-version", "sha", "head", "lightweight", "no-tag", "tag-elsewhere", "no-version", "other-version",
                          "changes", "no-zip"])
        func refusesEachContextCheck(_ row: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let (head, parent) = twoCommits(h)
            func tag(_ commit: String) { _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)", commit]) }
            var ref = "refs/tags/v0.1.0", sha = head, extra: [String] = [], sentence = ""
            switch row {
            case "ref": ref = "refs/heads/try"; sentence = "the ref refs/heads/try is not refs/tags/vX.Y.Z."
            case "main": tag(head); ref = "refs/heads/main"; sentence = "the ref refs/heads/main is not refs/tags/vX.Y.Z."
            case "not-a-version": ref = "refs/tags/vmain"; sentence = "the ref refs/tags/vmain is not refs/tags/vX.Y.Z."
            case "sha": tag(head); sha = "HEAD~0"; sentence = "HEAD~0 is not a full commit SHA."
            case "head": tag(head); sha = parent; sentence = "the checkout is at \(head), not \(parent)."
            case "lightweight":
                _ = h.git(["tag", "v0.1.0"]); ref = "refs/tags/v0.1.0"
                sentence = "v0.1.0 is a lightweight tag; a release tag is annotated (git tag -a)."
            case "no-tag": ref = "refs/tags/v0.1.0"; sentence = "the tag v0.1.0 is not in this checkout."
            case "tag-elsewhere":
                _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)", parent]); ref = "refs/tags/v0.1.0"
                sentence = "the tag v0.1.0 names \(parent), not \(head)."
            case "no-version":
                try "// no version here\n".write(to: h.repo.appendingPathComponent("Sources/MacMoshKit/MacMoshKit.swift"), atomically: true, encoding: .utf8)
                _ = h.git(["commit", "-q", "-am", "no version"]); sha = rev(h, "HEAD"); tag(sha)
                sentence = "could not read the app's version from Sources/MacMoshKit/MacMoshKit.swift."
            case "other-version":
                _ = h.git(["tag", "-a", "v0.2.0", "-m", "MacMosh 0.2.0 (#7)"]); ref = "refs/tags/v0.2.0"
                sentence = "the tag says 0.2.0, but Sources/MacMoshKit/MacMoshKit.swift says 0.1.0."
            case "changes":
                tag(head)
                try "x\n".write(to: h.repo.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
                sentence = "the checkout has changes that are not committed."
            default: tag(head); extra = ["--zip", "dist/missing.zip"]; sentence = "dist/missing.zip does not exist."
            }
            let output = h.runnerTemp.appendingPathComponent("c.json")
            let out = run(h, ["context", "--ref", ref, "--sha", sha, "--output", output.path] + extra)
            #expect(out.exitCode == 1 && out.stderr == "release-tag-gate.sh: FAILED: " + sentence + "\n", "\(row): \(out.stderr)")
            #expect(out.stdout.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: output.path)) }

        /// Review Focus 1: the producer's exact zip command writes no `._` entries, even for a file with an extended
        /// attribute, so the six-file allowlist holds as it is.
        @Test func theGateAcceptsAZipMadeByTheRealDitto() throws {
            let h = try harness(); defer { h.cleanUp() }
            try zipApp(h, try makeApp(h, allowlist))
            #expect(h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"]).exitCode == 0)
            let head = rev(h, "HEAD"), object = rev(h, "refs/tags/v0.1.0")
            let output = h.runnerTemp.appendingPathComponent("c.json")
            let out = run(h, ["context", "--ref", "refs/tags/v0.1.0", "--sha", head, "--output", output.path, "--zip", "dist/MacMosh-unsigned.zip"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            let hex = try sha256Hex(h.repo.appendingPathComponent("dist/MacMosh-unsigned.zip"))
            #expect(try String(contentsOf: output, encoding: .utf8)
                    == releaseContextText(kind: "release", tag: "v0.1.0", version: "0.1.0", commit: head, tagObject: object, zipSHA256: hex))
            // Log line 2 of the approval script (plan Task 10), printed here.
            #expect(out.stdout.hasSuffix("\nrelease-tag-gate.sh: zip sha256 \(hex)\n")) }

        @Test func theGateRefusesAPlainDittoZip() throws {
            let h = try harness(); defer { h.cleanUp() }
            try zipApp(h, try makeApp(h, allowlist), plain: true)
            let out = contextOfTheZip(h)
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasPrefix("release-tag-gate.sh: FAILED: the zip does not hold exactly the app's files (first difference: "))
            #expect(out.stderr.contains("._"), "\(out.stderr)") }

        @Test func theGateRefusesAZipWithAnExtraFile() throws {
            let h = try harness(); defer { h.cleanUp() }
            try zipApp(h, try makeApp(h, allowlist + ["Contents/Resources/extra.txt"]))
            let out = contextOfTheZip(h)
            #expect(out.exitCode == 1 && out.stderr == zipSentence("MacMosh.app/Contents/Resources/extra.txt"), "\(out.stderr)") }

        @Test func theGateRefusesAZipWithAMissingFile() throws {
            let h = try harness(); defer { h.cleanUp() }
            try zipApp(h, try makeApp(h, allowlist.filter { $0 != "Contents/Resources/AppIcon.icns" }))
            let out = contextOfTheZip(h)
            #expect(out.exitCode == 1 && out.stderr == zipSentence("MacMosh.app/Contents/Resources/AppIcon.icns"), "\(out.stderr)") }

        @Test func theGateRefusesAZipWithAnEntryOutsideTheApp() throws {
            let h = try harness(); defer { h.cleanUp() }
            guard FileManager.default.isExecutableFile(atPath: "/usr/bin/zip") else {
                Issue.record("/usr/bin/zip is missing; macOS always ships it"); return }
            let folder = h.repo.appendingPathComponent("dist/inner")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "x\n".write(to: h.repo.appendingPathComponent("dist/x"), atomically: true, encoding: .utf8)
            try runTool("/usr/bin/zip", ["-q", "../MacMosh-unsigned.zip", "../x"], in: folder)
            let out = contextOfTheZip(h)
            #expect(out.exitCode == 1 && out.stderr == zipSentence("../x"), "\(out.stderr)") }

        @Test func authorizesARelease() throws {
            let h = try harness(); defer { h.cleanUp() }
            _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"])
            let head = rev(h, "HEAD"), context = h.runnerTemp.appendingPathComponent("c.json")
            #expect(run(h, ["context", "--ref", "refs/tags/v0.1.0", "--sha", head, "--output", context.path]).exitCode == 0)
            let evidence = h.runnerTemp.appendingPathComponent("e/evidence-authorize.json")
            let out = run(h, ["authorize", "--context", context.path, "--event", "push", "--head-branch", "v0.1.0", "--head-sha", head,
                              "--main", "HEAD", "--workflow-sha", head, "--evidence", evidence.path])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "kind=release\ntag=v0.1.0\nversion=0.1.0\ncommit=\(head)\nref=refs/tags/v0.1.0\nworkflow_sha=\(head)\n")
            // Log line 1 of the approval script (plan Task 10).
            #expect(out.stderr.split(separator: "\n").last.map(String.init) == "release-tag-gate.sh: workflow commit \(head)")
            #expect(try String(contentsOf: evidence, encoding: .utf8) == authorizeEvidenceText(kind: "release", commit: head, workflowSHA: head)) }

        /// Issue #231: a hand-started producer run on main is refused, with the context a trial had or a release's, and
        /// so is any event but push, or a push that is not of a vX.Y.Z tag. Nothing is written for $GITHUB_OUTPUT.
        @Test func refusesARunThatIsNotAPushedVersionTag() throws {
            let h = try harness(); defer { h.cleanUp() }
            _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"])
            let head = rev(h, "HEAD"), object = rev(h, "refs/tags/v0.1.0")
            let contexts = [releaseContextText(kind: "trial", tag: "", version: "0.1.0", commit: head, tagObject: ""),
                            releaseContextText(kind: "release", tag: "v0.1.0", version: "0.1.0", commit: head, tagObject: object)]
            for context in contexts {
                for (event, branch) in [("workflow_dispatch", "main"), ("workflow_dispatch", "v0.1.0"), ("push", "main"), ("push", "0.1.0"),
                                        ("push", "vmain"), ("schedule", "main"), ("", "")] {
                    let file = h.runnerTemp.appendingPathComponent("c.json")
                    try context.write(to: file, atomically: true, encoding: .utf8)
                    let evidence = h.runnerTemp.appendingPathComponent("e/evidence-authorize.json")
                    let out = run(h, ["authorize", "--context", file.path, "--event", event, "--head-branch", branch, "--head-sha", head,
                                      "--main", "HEAD", "--workflow-sha", head, "--evidence", evidence.path])
                    #expect(out.exitCode == 1, "\(event) \(branch)")
                    #expect(out.stderr == "release-tag-gate.sh: FAILED: the producer run's event \(event) on \(branch) is not a pushed release tag.\n",
                            "\(event) \(branch): \(out.stderr)")
                    #expect(out.stdout.isEmpty, "\(event) \(branch)")
                    #expect(!FileManager.default.fileExists(atPath: evidence.path), "\(event) \(branch)") } } }

        @Test(arguments: ["event", "branch", "shape", "kind", "commit", "tag-name", "tag-object", "first-parent", "workflow-sha"])
        func refusesEachAuthorizeCheck(_ row: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let (head, parent) = twoCommits(h)
            _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"])
            let object = rev(h, "refs/tags/v0.1.0")
            var context = releaseContextText(kind: "release", tag: "v0.1.0", version: "0.1.0", commit: head, tagObject: object)
            var event = "push", branch = "v0.1.0", sha = head, workflow = head, sentence = ""
            let file = h.runnerTemp.appendingPathComponent("c.json")
            switch row {
            case "event": event = "pull_request"
                sentence = "the producer run's event pull_request on v0.1.0 is not a pushed release tag."
            case "branch": branch = "try"
                sentence = "the producer run's event push on try is not a pushed release tag."
            case "shape": context = context.replacingOccurrences(of: "  \"schema\": 1,\n", with: "")
                sentence = "\(file.path) is not a release context this gate wrote."
            case "kind": context = releaseContextText(kind: "trial", tag: "", version: "0.1.0", commit: head, tagObject: "")
                sentence = "\(file.path) is not a release context this gate wrote."
            case "commit": sha = parent; sentence = "the context names \(head), but the producer ran on \(parent)."
            case "tag-name": branch = "v0.2.0"; sentence = "the context names v0.1.0 0.1.0, but the producer ran for v0.2.0."
            case "tag-object":
                _ = h.git(["tag", "-d", "v0.1.0"]); _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7), made again"])
                sentence = "the tag v0.1.0 here is not the annotated tag the producer read (tag object or commit differs)."
            case "first-parent":
                _ = h.git(["checkout", "-q", "-b", "side", parent])
                _ = h.git(["commit", "-q", "--allow-empty", "-m", "on the side"])
                let side = rev(h, "HEAD")
                _ = h.git(["checkout", "-q", "main"]); _ = h.git(["merge", "-q", "--no-ff", "-m", "merge side", "side"])
                _ = h.git(["tag", "-d", "v0.1.0"]); _ = h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)", side])
                context = releaseContextText(kind: "release", tag: "v0.1.0", version: "0.1.0", commit: side, tagObject: rev(h, "refs/tags/v0.1.0"))
                sha = side; workflow = rev(h, "HEAD")
                sentence = "the commit \(side) is not on main's first-parent history."
            default: workflow = parent; sentence = "the checkout is at \(head), not the workflow commit \(parent)."
            }
            try context.write(to: file, atomically: true, encoding: .utf8)
            let evidence = h.runnerTemp.appendingPathComponent("e/evidence-authorize.json")
            let out = run(h, ["authorize", "--context", file.path, "--event", event, "--head-branch", branch, "--head-sha", sha,
                              "--main", "HEAD", "--workflow-sha", workflow, "--evidence", evidence.path])
            #expect(out.exitCode == 1 && out.stderr == "release-tag-gate.sh: FAILED: " + sentence + "\n", "\(row): \(out.stderr)")
            #expect(out.stdout.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: evidence.path)) }

        @Test func refusesAWrongShape() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["context"], ["context", "--ref", "refs/tags/v0.1.0", "--sha"], ["check"],
                              ["authorize", "--context", "c.json"], ["context", "--ref", "refs/tags/v0.1.0", "--sha", "x", "--output", "o", "--other", "y"]] {
                let out = run(h, arguments)
                #expect(out.exitCode == 2 && out.stderr.hasPrefix("usage: scripts/release-tag-gate.sh context "), "\(arguments)") } }

        @Test func theGateRunsOnLinuxTools() throws {
            let script = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("scripts/release-tag-gate.sh"), encoding: .utf8)
            for banned in ["plutil", "sed -i", "date -d", "readlink -f", "mapfile"] { #expect(!script.contains(banned), "\(banned)") }
            if script.contains("shasum -a 256 \"") { #expect(script.contains("command -v sha256sum")) } }
    }
}
