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

    @Test func theV1DesignSaysReleasesComeFromATag() throws {
        let lines = try text("docs/superpowers/specs/2026-11-18-macmosh-v1-design.md").components(separatedBy: "\n")
        #expect(lines.count > 575)
        #expect(lines[574] == "- **Releases** are built, signed, notarized and published by GitHub Actions from a pushed version tag; the certificate and the notary key are secrets in a protected environment (`docs/superpowers/specs/2026-11-27-release-from-github-design.md`). CI only builds and runs tests.") }
}
