import Foundation
import Testing

/// The made-up hand-off and GitHub's replies for the publish step, written into a harness (issue #36; plan Task 15).
/// The release objects are cut down, as Task 9's recorded replies are, to the fields the step reads.
private struct PublishReplies {
    let h: ReleaseHarness
    let commit: String
    let tagObject: String
    let zipHex: String
    let zipSize: Int
    let sumSize: Int
    let imageSize: Int
    let imageSumSize: Int
    let script: URL

    var staging: String { "macmosh-release-staging run=2001.1 commit=\(commit) sha256=\(zipHex)" }
    var marker: String { "<!-- macmosh-release run=2001.1 commit=\(commit) sha256=\(zipHex) -->" }
    var notes: String { "MacMosh 0.1.0 for Macs with Apple silicon and macOS 15 or later.\n" }
    var handoff: URL { h.replies.appendingPathComponent("artifacts/1001/verified-publish-handoff") }

    /// A harness with the tag v0.1.0, the hand-off of run 1001, the step cut out of the workflow, and the replies of
    /// a good path whose latest release is v0.0.9.
    static func make() throws -> PublishReplies {
        let h = try ReleaseHarness(scripts: [], standInBuild: false)
        #expect(h.git(["tag", "-a", "v0.1.0", "-m", "MacMosh 0.1.0 (#7)"]).exitCode == 0)
        let commit = h.git(["rev-parse", "HEAD"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let tagObject = h.git(["rev-parse", "refs/tags/v0.1.0"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        let handoff = h.replies.appendingPathComponent("artifacts/1001/verified-publish-handoff")
        try FileManager.default.createDirectory(at: handoff, withIntermediateDirectories: true)
        let app = h.root.appendingPathComponent("zip-source/MacMosh.app/Contents")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try "stand-in app\n".write(to: app.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--keepParent", app.deletingLastPathComponent().path,
                           handoff.appendingPathComponent("MacMosh-0.1.0.zip").path]
        try ditto.run()
        ditto.waitUntilExit()
        let zip = try Data(contentsOf: handoff.appendingPathComponent("MacMosh-0.1.0.zip"))
        let hex = SHA256Hex.of(zip)
        let sum = "\(hex)  MacMosh-0.1.0.zip\n"
        try sum.write(to: handoff.appendingPathComponent("MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
        let image = Data("stand-in disk image\n".utf8)
        try image.write(to: handoff.appendingPathComponent("MacMosh-0.1.0.dmg"))
        let imageSum = "\(SHA256Hex.of(image))  MacMosh-0.1.0.dmg\n"
        try imageSum.write(to: handoff.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8)
        try "MacMosh 0.1.0 for Macs with Apple silicon and macOS 15 or later.\n"
            .write(to: handoff.appendingPathComponent("RELEASE_NOTES.md"), atomically: true, encoding: .utf8)
        try context(commit: commit, tagObject: tagObject).write(to: handoff.appendingPathComponent("release-context.json"),
                                                                atomically: true, encoding: .utf8)

        let step = try #require(ReleaseWorkflows.step(try ReleaseWorkflows.protected(), job: "publish", named: "Publish through a draft this run owns"))
        let script = h.runnerTemp.appendingPathComponent("publish.sh")
        try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)

        let replies = PublishReplies(h: h, commit: commit, tagObject: tagObject, zipHex: hex, zipSize: zip.count,
                                     sumSize: Data(sum.utf8).count, imageSize: image.count, imageSumSize: Data(imageSum.utf8).count,
                                     script: script)
        try replies.writeGoodPath()
        return replies
    }

    static func context(commit: String, tagObject: String) -> String {
        "{\n  \"schema\": 1,\n  \"kind\": \"release\",\n  \"tag\": \"v0.1.0\",\n  \"version\": \"0.1.0\",\n  \"commit\": \"\(commit)\",\n"
            + "  \"tag_object\": \"\(tagObject)\",\n  \"zip_sha256\": \"\(String(repeating: "c", count: 64))\"\n}\n"
    }

    func reply(_ name: String, _ json: Any, status: Int? = nil) throws {
        let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        try data.write(to: h.replies.appendingPathComponent(name))
        let statusFile = h.replies.appendingPathComponent(name + ".status")
        if let status {
            try "\(status)\n".write(to: statusFile, atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(at: statusFile)
        }
    }

    /// The draft's or the release's four assets: the zip, the disk image and their checksums.
    func assets(zipSize: Int? = nil) -> [[String: Any]] {
        [["name": "MacMosh-0.1.0.zip", "size": zipSize ?? self.zipSize], ["name": "MacMosh-0.1.0.zip.sha256", "size": sumSize],
         ["name": "MacMosh-0.1.0.dmg", "size": imageSize], ["name": "MacMosh-0.1.0.dmg.sha256", "size": imageSumSize]]
    }

    func writeGoodPath() throws {
        try reply("GET_releases.json", [Any]())
        try reply("GET_releases_latest.json", ["id": 41, "tag_name": "v0.0.9", "name": "MacMosh 0.0.9", "draft": false])
        try reply("POST_releases_generate-notes.json", ["name": "v0.1.0", "body": "## What's Changed\n* A stand-in change in #7"])
        try reply("GET_git_ref_tags_v0.1.0.json", ["ref": "refs/tags/v0.1.0", "object": ["type": "tag", "sha": tagObject]])
        try reply("GET_git_ref_tags_v0.1.0.moved.json",
                  ["ref": "refs/tags/v0.1.0", "object": ["type": "tag", "sha": String(repeating: "e", count: 40)]])
        try reply("GET_git_tags_\(tagObject).json",
                  ["tag": "v0.1.0", "object": ["type": "commit", "sha": commit], "message": "MacMosh 0.1.0 (#7)\n"])
        try reply("POST_releases.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0 staging 2001.1", "body": staging,
                                         "draft": true, "prerelease": false, "assets": [Any]()])
        try reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0 staging 2001.1", "body": staging,
                                           "draft": true, "prerelease": false, "assets": assets()])
        try reply("PATCH_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0", "draft": false])
        try Data().write(to: h.replies.appendingPathComponent("DELETE_releases_42.json"))
        try "204\n".write(to: h.replies.appendingPathComponent("DELETE_releases_42.json.status"), atomically: true, encoding: .utf8)
    }

    /// The release this run published, as GitHub returns it: its body with CRLF line ends.
    func writePublished(marker: String? = nil) throws {
        try reply("GET_releases.json", [["id": 42, "tag_name": "v0.1.0", "draft": false]])
        let body = (notes + "\n* A stand-in change in #7\n\n" + (marker ?? self.marker)).replacingOccurrences(of: "\n", with: "\r\n")
        try reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0", "body": body,
                                           "draft": false, "prerelease": false, "assets": assets()])
        let published = h.replies.appendingPathComponent("published")
        try FileManager.default.createDirectory(at: published, withIntermediateDirectories: true)
        for name in ["MacMosh-0.1.0.zip", "MacMosh-0.1.0.zip.sha256", "MacMosh-0.1.0.dmg", "MacMosh-0.1.0.dmg.sha256"] {
            try FileManager.default.copyItem(at: handoff.appendingPathComponent(name), to: published.appendingPathComponent(name)) }
    }

    func run(fault: String? = nil) -> (exitCode: Int32, stdout: String, stderr: String) {
        var environment: [String: String?] = [
            "GH_TOKEN": "stand-in-token", "GH_REPO": "sample/macmosh", "RELEASE_TAG": "v0.1.0", "RELEASE_VERSION": "0.1.0",
            "RELEASE_COMMIT": commit, "PRODUCER_RUN_ID": "2001", "PRODUCER_RUN_ATTEMPT": "1", "GITHUB_RUN_ID": "1001"]
        if let fault { environment["STANDIN_FAULT"] = fault }
        return h.runFile(script, environment: environment)
    }

    /// The calls that change something on GitHub, in order: `POST releases`, `release upload`, and so on.
    var changes: [String] {
        h.calls.compactMap { call in
            if call.hasPrefix("gh release upload ") { return "release upload" }
            guard call.hasPrefix("gh api --method ") else { return nil }
            let words = call.split(separator: " ").map(String.init)
            return words[3] + " " + words[4].replacingOccurrences(of: "repos/sample/macmosh/", with: "")
        }
    }

    func request(_ suffix: String) throws -> String {
        let folder = h.replies.appendingPathComponent("requests")
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: folder.path).first { $0.hasSuffix(suffix) })
        return try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }
}

private func lastLine(_ text: String) -> String { text.split(separator: "\n").last.map(String.init) ?? "" }

extension HostScriptTests {
    /// The publish job's one step, cut out of the workflow and run under /bin/bash against the stand-in gh.
    @Suite struct ReleasePublishStepTests {
        @Test func publishesThroughADraft() throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let out = p.run()
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "publish: published v0.1.0 as latest")
            #expect(p.changes == ["POST releases/generate-notes", "POST releases", "release upload", "PATCH releases/42"])
            // One upload call names the four files, each in the step's copy of the hand-off, then the repository.
            let uploads = p.h.calls.filter { $0.hasPrefix("gh release upload ") }
            #expect(uploads.count == 1, "\(uploads)")
            let words = (uploads.first ?? "").split(separator: " ").map(String.init)
            #expect(words.prefix(4) == ["gh", "release", "upload", "v0.1.0"] && words.suffix(2) == ["--repo", "sample/macmosh"], "\(words)")
            let files = words.dropFirst(4).dropLast(2)
            #expect(files.map { URL(fileURLWithPath: $0).lastPathComponent }
                    == ["MacMosh-0.1.0.zip", "MacMosh-0.1.0.zip.sha256", "MacMosh-0.1.0.dmg", "MacMosh-0.1.0.dmg.sha256"], "\(files)")
            #expect(Set(files.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }).count == 1, "\(files)")
            let draft = try p.request("-POST-releases.txt")
            #expect(draft.contains("tag_name=v0.1.0\n") && draft.contains("draft=true\n") && draft.contains("prerelease=false\n"))
            #expect(draft.contains("name=MacMosh 0.1.0 staging 2001.1\n") && draft.contains("body=\(p.staging)\n"))
            #expect(!draft.contains("target_commitish"))
            #expect(try p.request("-POST-releases_generate-notes.txt") == "tag_name=v0.1.0\nprevious_tag_name=v0.0.9\n")
            let patch = try p.request("-PATCH-releases_42.txt")
            #expect(patch.hasPrefix("name=MacMosh 0.1.0\nbody=\(p.notes)\n## What's Changed\n* A stand-in change in #7\n\n\(p.marker)\n"), "\(patch)")
            #expect(patch.hasSuffix("draft=false\nmake_latest=true\n"), "\(patch)")
            #expect(!p.h.calls.contains { $0.contains("--method DELETE") })
            let trash = try FileManager.default.contentsOfDirectory(atPath: p.h.home.appendingPathComponent(".Trash").path)
            #expect(trash.contains { $0.hasPrefix("macmosh-publish.") })
            #expect(!(try FileManager.default.contentsOfDirectory(atPath: p.h.runnerTemp.path)).contains { $0.hasPrefix("macmosh-publish.") }) }

        @Test func theFirstReleaseHasTheOpeningAndTheHistoryOnly() throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            try p.reply("GET_releases_latest.json", ["message": "Not Found", "status": "404"], status: 404)
            let out = p.run()
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(p.changes == ["POST releases", "release upload", "PATCH releases/42"])
            let patch = try p.request("-PATCH-releases_42.txt")
            #expect(patch.hasPrefix("name=MacMosh 0.1.0\nbody=\(p.notes)\nSee the history: https://github.com/sample/macmosh/commits/v0.1.0\n\n\(p.marker)\n"), "\(patch)") }

        @Test func anExactPublicMatchChangesNothing() throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            try p.writePublished()
            let out = p.run()
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "publish: v0.1.0 is already published from this run; nothing to do\n")
            #expect(p.changes.isEmpty) }

        enum Case: String, CaseIterable { case draftOtherBody, publicOtherMarker, publicOtherFiles, publicOtherBytes, latestHigher, latestFails,
                                               lightweight, otherTagObject, fifthFile, secondDiskImage, zipDiffers, imageDiffers, contextOther, publicOnlyTheZip }

        @Test(arguments: Case.allCases) func refusesWithoutChange(_ which: Case) throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let exists = "a release or draft for v0.1.0 already exists and is not this run's; nothing was changed."
            let tag = "the tag v0.1.0 is not the annotated tag on \(p.commit.prefix(8)) that was authorized."
            let handoffSentence = "the hand-off is not exactly the zip, the disk image, their checksums, the notes and the context."
            let sentence: String
            var fault: String?
            switch which {
            case .publicOtherBytes:
                // The same names and sizes, but the zip GitHub serves is not the hand-off's.
                try p.writePublished()
                fault = "download-differs"
                sentence = exists
            case .draftOtherBody:
                try p.reply("GET_releases.json", [["id": 42, "tag_name": "v0.1.0", "draft": true]])
                try p.reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0 staging 2001.1",
                                                     "body": "macmosh-release-staging run=2001.2", "draft": true, "assets": [Any]()])
                sentence = exists
            case .publicOtherMarker:
                try p.writePublished(marker: "<!-- macmosh-release run=2001.2 commit=\(p.commit) sha256=\(p.zipHex) -->")
                sentence = exists
            case .publicOtherFiles:
                try p.writePublished()
                try p.reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0", "body": p.notes + "\n" + p.marker,
                                                     "draft": false, "assets": p.assets(zipSize: p.zipSize + 1)])
                sentence = exists
            case .latestHigher:
                try p.reply("GET_releases_latest.json", ["id": 43, "tag_name": "v0.2.0", "draft": false])
                sentence = "v0.2.0 is published and higher than v0.1.0; an older run never becomes latest."
            case .latestFails:
                try p.reply("GET_releases_latest.json", ["message": "Server Error"], status: 500)
                sentence = "could not ask GitHub for the latest release."
            case .lightweight:
                try p.reply("GET_git_ref_tags_v0.1.0.json", ["ref": "refs/tags/v0.1.0", "object": ["type": "commit", "sha": p.commit]])
                sentence = tag
            case .otherTagObject:
                try p.reply("GET_git_ref_tags_v0.1.0.json", ["ref": "refs/tags/v0.1.0", "object": ["type": "tag", "sha": String(repeating: "d", count: 40)]])
                sentence = tag
            case .fifthFile:
                try "x\n".write(to: p.handoff.appendingPathComponent("extra.txt"), atomically: true, encoding: .utf8)
                sentence = handoffSentence
            case .secondDiskImage:
                try Data("stand-in disk image\n".utf8).write(to: p.handoff.appendingPathComponent("MacMosh-0.1.0 copy.dmg"))
                sentence = handoffSentence
            case .zipDiffers:
                try "\(String(repeating: "0", count: 64))  MacMosh-0.1.0.zip\n".write(
                    to: p.handoff.appendingPathComponent("MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
                sentence = "the zip is not the one its checksum names."
            case .imageDiffers:
                try "\(String(repeating: "0", count: 64))  MacMosh-0.1.0.dmg\n".write(
                    to: p.handoff.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8)
                sentence = "the disk image is not the one its checksum names."
            case .publicOnlyTheZip:
                // A release of this run that lists only the zip's two assets is not the release this step publishes.
                try p.writePublished()
                try p.reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0", "body": p.notes + "\n" + p.marker,
                                                     "draft": false, "assets": Array(p.assets().prefix(2))])
                sentence = exists
            case .contextOther:
                try PublishReplies.context(commit: String(repeating: "f", count: 40), tagObject: p.tagObject)
                    .write(to: p.handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8)
                sentence = "the hand-off's context is not this release's."
            }
            let out = p.run(fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "publish: FAILED: " + sentence, "\(which): \(out.stderr)")
            #expect(p.changes.isEmpty, "\(which): \(p.changes)") }

        @Test(arguments: ["upload-fails", "download-differs", "image-download-differs"])
        func deletesOnlyItsOwnDraftBeforeTheBoundary(fault: String) throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let out = p.run(fault: fault)
            #expect(out.exitCode == 1)
            #expect(p.changes.filter { $0 == "DELETE releases/42" }.count == 1 && !p.changes.contains("PATCH releases/42"), "\(p.changes)")
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.contains(fault == "upload-fails" ? "publish: FAILED: the upload to the draft failed."
                                                           : "publish: FAILED: the draft's files are not the hand-off's."), "\(out.stderr)")
            #expect(lastLine(out.stderr) == "publish: deleted this run's draft") }

        /// Plan Review Focus 3: a draft with one asset too few or too many is deleted, and nothing is published.
        @Test(arguments: ["draftLacksTheImage", "draftHasAFifthAsset"])
        func deletesItsDraftWhenTheAssetsAreNotTheFour(change: String) throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let listed = change == "draftLacksTheImage" ? p.assets().filter { $0["name"] as? String != "MacMosh-0.1.0.dmg" } : p.assets() + [["name": "extra.txt", "size": 2]]
            try p.reply("GET_releases_42.json", ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0 staging 2001.1", "body": p.staging,
                                                 "draft": true, "prerelease": false, "assets": listed])
            let out = p.run()
            #expect(out.exitCode == 1, "\(change)")
            #expect(p.changes.filter { $0 == "DELETE releases/42" }.count == 1 && !p.changes.contains("PATCH releases/42"), "\(change): \(p.changes)")
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.contains("publish: FAILED: the draft's files are not the hand-off's."), "\(change): \(out.stderr)")
            #expect(lastLine(out.stderr) == "publish: deleted this run's draft", "\(change): \(out.stderr)") }

        @Test func keepsTheDraftWhenTheTagMovedBeforeCleanup() throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let out = p.run(fault: "tag-moves-after-upload")
            #expect(out.exitCode == 1)
            #expect(!p.changes.contains("PATCH releases/42") && !p.changes.contains("DELETE releases/42"), "\(p.changes)")
            #expect(lastLine(out.stderr) == "publish: kept release 42 for v0.1.0; it is not provably this run's draft", "\(out.stderr)") }

        /// A draft renamed, given another body or published by someone else between the upload and the cleanup is not
        /// provably this run's, so it is kept (plan Task 15 step 10).
        @Test(arguments: ["name", "body", "draft"])
        func keepsADraftThatIsNoLongerProvablyItsOwn(change: String) throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            var release: [String: Any] = ["id": 42, "tag_name": "v0.1.0", "name": "MacMosh 0.1.0 staging 2001.1", "body": p.staging,
                                          "draft": true, "prerelease": false, "assets": p.assets()]
            switch change {
            case "name": release["name"] = "MacMosh 0.1.0 edited"
            case "body": release["body"] = p.staging + " edited"
            default: release["draft"] = false
            }
            try p.reply("GET_releases_42.moved.json", release)
            let out = p.run(fault: "draft-changes-after-upload")
            #expect(out.exitCode == 1)
            #expect(!p.changes.contains("PATCH releases/42") && !p.changes.contains("DELETE releases/42"), "\(change): \(p.changes)")
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.contains("publish: FAILED: the draft's files are not the hand-off's."), "\(change): \(out.stderr)")
            #expect(lastLine(out.stderr) == "publish: kept release 42 for v0.1.0; it is not provably this run's draft", "\(change): \(out.stderr)") }

        @Test func keepsTheReleaseAfterTheBoundary() throws {
            let p = try PublishReplies.make(); defer { p.h.cleanUp() }
            let out = p.run(fault: "patch-fails")
            #expect(out.exitCode == 1)
            #expect(p.changes.last == "PATCH releases/42" && !p.changes.contains("DELETE releases/42"), "\(p.changes)")
            #expect(lastLine(out.stderr) == "publish: FAILED: GitHub did not confirm the publication of v0.1.0; the release is kept for a re-run.") }

        @Test func thePublishStepStandsAlone() throws {
            let publish = try #require(try ReleaseWorkflows.protected().jobs.first { $0.id == "publish" })
            #expect(publish.steps.count == 1)
            let step = try #require(publish.steps.first)
            #expect(step.name == "Publish through a draft this run owns" && step.uses == nil && step.shell == "bash")
            #expect(step.env == ["GH_TOKEN": "${{ github.token }}", "GH_REPO": "${{ github.repository }}",
                                 "RELEASE_TAG": "${{ needs.authorize.outputs.tag }}", "RELEASE_VERSION": "${{ needs.authorize.outputs.version }}",
                                 "RELEASE_COMMIT": "${{ needs.authorize.outputs.commit }}",
                                 "PRODUCER_RUN_ID": "${{ github.event.workflow_run.id }}",
                                 "PRODUCER_RUN_ATTEMPT": "${{ github.event.workflow_run.run_attempt }}"])
            let run = step.run ?? ""
            #expect(!run.contains("target_commitish") && !run.contains("actions/"))
            for line in run.split(separator: "\n").map(String.init) {
                #expect(!ReleaseWorkflows.matches(line, #"(^\s*|[;|&(]\s*|\b(then|do|else|if|!)\s+)(git|jq)(\s|$)"#), "\(line)") } }

        /// Plan Review Focus 3: the step runs under bash 5 on ubuntu-latest and is tested here under bash 3.2.
        @Test func thePublishStepUsesOnlyToolsBothShellsHave() throws {
            let file = try ReleaseWorkflows.protected()
            for job in file.jobs {
                for step in job.steps {
                    let run = step.run ?? ""
                    #expect(ReleaseWorkflows.runProblems(run) == [], "\(job.id)")
                    for line in run.split(separator: "\n").map(String.init) {
                        #expect(!ReleaseWorkflows.matches(line, #"(^\s*|[;|&(]\s*|\b(then|do|else|if|!)\s+)jq(\s|$)"#), "\(job.id): \(line)") } } }
            let run = ReleaseWorkflows.step(file, job: "publish", named: "Publish through a draft this run owns")?.run ?? ""
            for banned in ["[[", "declare -A", "^^}", "<<<"] { #expect(!run.contains(banned), "\(banned)") }
            #expect(!ReleaseWorkflows.matches(run, #"\$\{[A-Za-z_][A-Za-z0-9_]*\^"#)) }
    }
}
