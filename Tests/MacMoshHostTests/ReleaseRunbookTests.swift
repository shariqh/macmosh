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

        // The comment's form: every fixed piece of the script's echo line is on the page's line of that form.
        let closing = try #require(approve.split(separator: "\n").first { $0.hasPrefix("closing=\"") })
        #expect(page.contains(String(closing.dropFirst("closing=\"".count).dropLast())))
        for (start, form) in [("echo \"v$version ", "v<version> ")] {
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

    /// The guide and the earlier design's table name the disk image (issue #246): each new text is present, each replaced sentence gone.
    @Test func theRunbookNamesTheDiskImage() throws {
        let page = try text("docs/releasing.md")
        let added = [
            "- A **disk image** (`.dmg`) is a file that opens as a disk; `diskutil image` makes it. `codesign` signs the app and the disk image. `notarytool` sends each to Apple's notary service, Apple's automatic check for malware. `stapler` attaches Apple's ticket, the record that the check passed, to the app and to the disk image. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app or disk image first opens.",
            "  - `scripts/release-checks.sh` checks the app at each stage: built, signed, notarized, and as a downloaded copy; and the disk image when it is made, signed and notarized.",
            "  - `scripts/make-disk-image.sh` makes the disk image from the signed app and the window's layout in `scripts/disk-image/`.",
            "  - `scripts/sign-disk-image.sh` signs the disk image.",
            "  - `scripts/notarize.sh` sends the app, and then the disk image, to Apple, checks Apple's answer and staples the ticket.",
            "A last job downloads the public zip and disk image as a user would and checks them.",
            "and so did the step that removed the keychain and the steps that made, signed and checked the disk image;",
            "- for Publish: Notarize shows, for the app and for the disk image, Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the copy and a SHA-256, and that the app in the disk image is the notarized app; `verify-publication` shows the same two SHA-256 values; no other release or draft exists for the tag; no higher version is published.",
            "It reads the public release (published, latest, four files, the notes) and the table of the `check-download` job. Then, on your own Mac, it downloads the zip from the public address, checks the checksum, opens the app as a downloaded copy and runs `macmosh --version`. It downloads the disk image, checks its checksum, attaches it read-only and hidden with `diskutil image attach --readOnly --nobrowse`, checks its signature, ticket and Gatekeeper's answer, checks that its app is the zip's app, runs that app's `macmosh --version`, and ejects it with `diskutil eject`.",
            "published, marked latest, the four files, and this run's marker",
            "- `make-disk-image.sh: FAILED: …`: the disk image could not be made from the signed app. The agent reads the run and fixes it by a pull request.",
            "- `sign-disk-image.sh: FAILED: …`: `codesign` could not sign the disk image. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request.",
            "- `notarize.sh: FAILED: …` or `notarize.sh: disk image: FAILED: …`: Apple refused, or did not answer in 30 minutes, or the ticket would not staple. What notarytool said is printed above it, with the key's ID and issuer replaced by their names. A passing fault gets one re-run (section 5).",
        ]
        for part in added { #expect(page.contains(part), "missing: \(part)") }
        let replaced = [
            "`codesign` signs the app. `notarytool` sends it to Apple's notary service",
            "to the app. Gatekeeper (`spctl`) is the check a Mac makes when a downloaded app first opens.",
            "and as a downloaded copy.\n",
            "`scripts/notarize.sh` sends the app to Apple, checks",
            "A last job downloads the public zip as a user would and checks it.",
            "and so did the step that removed the keychain;",
            "Notarize shows Apple's Accepted answer with a submission ID, a validated staple, Gatekeeper's acceptance, a passed check of the unpacked copy and a SHA-256; `verify-publication` shows the same SHA-256;",
            "(published, latest, two files, the notes)",
            "published, marked latest, the two files, and this run's marker",
            "- `notarize.sh: FAILED: …`: Apple refused",
        ]
        for part in replaced { #expect(!page.contains(part), "still there: \(part)") }

        // The app's signing has its line too, worded as the disk image's (issue #264), and in the order a run signs them.
        let signApp = "- `sign-app.sh: FAILED: …`: `codesign` could not sign the app. The agent reads the run; a certificate fault is set again as for `import-signing.sh`, anything else is fixed by a pull request.\n"
        let appLine = try #require(page.range(of: signApp), "missing: \(signApp)")
        let imageLine = try #require(page.range(of: "- `make-disk-image.sh: FAILED: …`"))
        #expect(appLine.upperBound == imageLine.lowerBound, "the app's line comes just before make-disk-image.sh's")

        let design = try text("docs/superpowers/specs/2026-11-27-release-from-github-design.md")
        #expect(design.components(separatedBy: "`notarize`, the app's and the disk image's notarize steps").count == 3, "the table's two notarize rows")
        #expect(!design.contains("`notarize`, notarize step"), "`notarize`, notarize step")
        #expect(design.contains("\nAmended by `2026-12-06-release-disk-image-design.md`, section 5.2, when approved.\n"), "the amendment line") }

    @Test func theV1DesignSaysReleasesComeFromATag() throws {
        let lines = try text("docs/superpowers/specs/2026-11-18-macmosh-v1-design.md").components(separatedBy: "\n")
        // Looked for as a whole line, not by its number, so a row added higher up does not fail it.
        #expect(lines.contains("- **Releases** are built, signed, notarized and published by GitHub Actions from a pushed version tag; the certificate and the notary key are secrets in a protected environment (`docs/superpowers/specs/2026-11-27-release-from-github-design.md`). CI only builds and runs tests.")) }
}
