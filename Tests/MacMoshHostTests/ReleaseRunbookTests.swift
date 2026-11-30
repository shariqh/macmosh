import Foundation
import Testing

private func text(_ path: String) throws -> String {
    try String(contentsOf: HostHarness.repoRoot().appendingPathComponent(path), encoding: .utf8)
}

/// docs/releasing.md, the owner's page and the agent's standing direction for releases (issue #36; plan Task 17), and
/// the v1 design's sentence about releases.
@Suite struct ReleaseRunbookTests {
    @Test func theRunbookIsTheStandingDirection() throws {
        let page = try text("docs/releasing.md")
        for part in ["What happens when a release is made", "What you do once", "What you never do again", "scripts/release-approve.sh",
                     "Approved by Claude Code for the owner (standing direction: docs/releasing.md)", "macos-release",
                     "APPLE_DEVELOPER_ID_P12_BASE64", "APPLE_DEVELOPER_ID_P12_PASSWORD", "APPLE_NOTARY_PRIVATE_KEY_BASE64",
                     "APPLE_DEVELOPER_IDENTITY", "APPLE_TEAM_ID", "APPLE_NOTARY_KEY_ID", "APPLE_NOTARY_ISSUER_ID", "op read -n",
                     "Which one do I use?", "Renewing the certificate or the notary key", "scripts/release.sh --rehearsal",
                     "If something's off", "squash"] {
            #expect(page.contains(part), "\(part)") }
        // release-approve.sh check 10 refuses any other tag message, so a wrong line here would stop every release at Sign.
        for line in ["git tag -a vX.Y.Z -m \"MacMosh X.Y.Z (#N)\" <commit>", "git push origin vX.Y.Z"] {
            #expect(page.contains("`\(line)`") || page.contains("\n" + line + "\n"), "\(line)") }
        for line in page.split(separator: "\n").map(String.init) {
            #expect(!line.contains("--password") && !line.contains("store-credentials"), "\(line)")
            if line.contains("gh secret set") {
                #expect(!line.contains(" -b") && !line.contains("--body"), "\(line)") }
            // A variable's value is typed at gh's own prompt, never written after its name.
            if let range = line.range(of: "gh variable set ") {
                let command = line[range.upperBound...].prefix { $0 != "`" }
                let options = command.split(separator: " ").dropFirst()
                #expect(options.allSatisfy { $0.hasPrefix("--") || $0 == "macos-release" }, "\(line)") } } }

    /// The commands, comments, log lines, refusals, jobs and artifacts the page names are the ones the scripts print and
    /// the workflow has, so a change on one side only fails here.
    @Test func theRunbookMatchesTheScriptsAndTheWorkflows() throws {
        let page = try text("docs/releasing.md")
        let approve = try text("scripts/release-approve.sh")
        let gate = try text("scripts/release-tag-gate.sh")
        let protected = try ReleaseWorkflows.protected()

        #expect(approve.contains("usage: scripts/release-approve.sh <run-id> sign|notarize|publish"))
        for stage in ["sign", "notarize", "publish"] {
            #expect(page.contains("scripts/release-approve.sh <run-id> \(stage)") || page.contains("release-approve.sh \"$run\" \(stage)"), "\(stage)") }

        // The two comment forms: every fixed piece of the script's echo lines is on the page's line of that form.
        let closing = try #require(approve.split(separator: "\n").first { $0.hasPrefix("closing=\"") })
        #expect(page.contains(String(closing.dropFirst("closing=\"".count).dropLast())))
        for (start, form) in [("echo \"v$version ", "v<version> "), ("echo \"trial ", "trial <")] {
            let echo = try #require(approve.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix(start) })
            let line = try #require(page.split(separator: "\n").first { $0.hasPrefix(form) }, "\(form)")
            let fixed = echo.dropFirst(6).replacingOccurrences(of: #"\$\(short "\$[a-z_]+"\)|\$[a-z_]+|"$"#, with: "\u{0}", options: .regularExpression)
            for piece in fixed.split(separator: "\u{0}") where piece.count >= 4 { #expect(line.contains(piece), "\(form): \(piece)") } }

        // The workflow commit's log line and record.
        #expect(gate.contains("echo \"release-tag-gate.sh: workflow commit $workflow_sha\"") || gate.contains("release-tag-gate.sh: workflow commit $workflow_sha"))
        #expect(page.contains("release-tag-gate.sh: workflow commit <sha>") && gate.contains("\"workflow_sha\": \"%s\""))

        // Every job the page names in code is a job of the protected workflow, and every artifact it names is one a
        // workflow uploads.
        let jobs = Set(protected.jobs.map(\.id))
        let producer = try ReleaseWorkflows.producer()
        var uploaded = Set<String>()
        for file in [producer, protected] {
            for job in file.jobs { for step in job.steps where step.uses?.hasPrefix("actions/upload-artifact@") == true {
                uploaded.insert(step.with["name"] ?? "") } } }
        for job in ["authorize", "verify-handoff", "verify-publication", "check-download"] { #expect(jobs.contains(job) && page.contains("`\(job)`"), "\(job)") }
        let signed = ["developer-id-app", "final-notarized-release", "verified-publish-handoff"]
        #expect(page.contains(signed.map { "`\($0)`" }.joined(separator: ", ")))
        for name in signed + ["evidence-authorize"] { #expect(uploaded.contains(name), "\(name)") }

        // Each refusal the page maps to an outcome is a sentence release-approve.sh can print: every fixed piece of it,
        // between the "…" that stand for values, is in the script.
        let table = try #require(page.components(separatedBy: "### What each refusal means").dropFirst().first)
        var rows = 0
        for line in table.split(separator: "\n") where line.hasPrefix("| `") {
            rows += 1
            let quoted = line.split(separator: "`").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            for refusal in quoted {
                for piece in refusal.components(separatedBy: "…") where piece.trimmingCharacters(in: .whitespaces).count >= 3 {
                    #expect(approve.contains(piece), "\(refusal): \(piece)") } } }
        #expect(rows >= 3) }

    @Test func theV1DesignSaysReleasesComeFromATag() throws {
        let lines = try text("docs/superpowers/specs/2026-11-18-macmosh-v1-design.md").components(separatedBy: "\n")
        #expect(lines.count > 575)
        #expect(lines[574] == "- **Releases** are built, signed, notarized and published by GitHub Actions from a pushed version tag; the certificate and the notary key are secrets in a protected environment (`docs/superpowers/specs/2026-11-27-release-from-github-design.md`). CI only builds and runs tests.") }
}
