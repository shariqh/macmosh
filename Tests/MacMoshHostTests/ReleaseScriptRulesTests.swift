import Foundation
import Testing

private let releaseScripts = ["sign-app.sh", "release-tag-gate.sh", "release-checks.sh", "import-signing.sh", "notarize.sh",
                              "release-approve.sh", "release.sh"]

private func text(_ name: String) throws -> String {
    try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("scripts/\(name)"), encoding: .utf8)
}

/// The lines that are code: not comments, not blank.
private func codeLines(_ script: String) -> [String] {
    script.split(separator: "\n").map(String.init).filter {
        let line = $0.trimmingCharacters(in: .whitespaces)
        return !line.isEmpty && !line.hasPrefix("#")
    }
}

private func matches(_ line: String, _ pattern: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }

extension HostScriptTests {
    /// The release scripts' own rules (issue #36; plan Global Constraints and Review Focus 4): bash 3.2 and strict mode,
    /// tools by name, no tracing, no secret printed, the built app never run, and GitHub only read.
    @Suite struct ReleaseScriptRulesTests {
        @Test func everyReleaseScriptKeepsTheShellRules() throws {
            for name in releaseScripts {
                let url = HostHarness.repoRoot().appendingPathComponent("scripts/\(name)")
                let script = try text(name)
                #expect(FileManager.default.isExecutableFile(atPath: url.path), "\(name)")
                #expect(script.hasPrefix("#!/bin/bash\n"), "\(name)")
                let firstCode = script.split(separator: "\n").dropFirst().first { !$0.hasPrefix("#") }
                #expect(firstCode == "set -euo pipefail", "\(name)")
                #expect(!script.contains("STANDIN") && !script.contains("mapfile"), "\(name)")
                #expect(!matches(script, #"\$\{[A-Za-z_][A-Za-z0-9_]*,,"#), "\(name)")
                for line in script.split(separator: "\n").map(String.init) where matches(line, #"(^|[\s;|&(])/(usr/)?bin/"#) {
                    #expect(name == "import-signing.sh" && line.contains("-T /usr/bin/codesign"), "\(name): \(line)") }
                for line in codeLines(script) where matches(line, #"(^|[\s;|&(])rm\s"#) {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    #expect((name == "import-signing.sh" && code == "rm -f -- \"$p12\"") || (name == "notarize.sh" && code == "rm -f -- \"$key\""),
                            "\(name): \(line)") } } }

        @Test func noReleaseScriptTracesItsCommands() throws {
            for name in releaseScripts {
                let script = try text(name)
                for banned in ["set -x", "set -o xtrace", "bash -x"] { #expect(!script.contains(banned), "\(name): \(banned)") } } }

        /// No step before the download check runs MacMosh or macmosh: a command word that is one of the programs.
        @Test func noReleaseScriptRunsTheBuiltApp() throws {
            for name in ["release-checks.sh", "sign-app.sh", "import-signing.sh", "notarize.sh"] {
                for line in codeLines(try text(name)) {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("echo ") || code.hasPrefix("printf ") { continue }
                    for command in code.components(separatedBy: CharacterSet(charactersIn: ";|&")) {
                        var words = command.split(separator: " ").map(String.init)
                        while let first = words.first, ["if", "elif", "then", "else", "while", "until", "do", "!", "{", "("].contains(first) {
                            words.removeFirst() }
                        guard let word = words.first else { continue }
                        let runs = ["\"$app/", "\"$copy/", "\"$check/"].contains { word.hasPrefix($0) }
                            || word.hasSuffix("MacOS/MacMosh\"") || word.hasSuffix("Helpers/macmosh\"")
                        #expect(!runs, "\(name): \(line)") } } } }

        /// A line that prints a value names APPLE_ only to pipe it straight into base64 -d (a builtin's output, never
        /// on a command line or the terminal).
        @Test func noReleaseScriptPrintsASecret() throws {
            for name in releaseScripts {
                for line in try text(name).split(separator: "\n").map(String.init) where matches(line, #"(echo|printf)[^#]*\$\{?APPLE_"#) {
                    #expect(matches(line, #"^\s*(if ! )?printf '%s' "\$APPLE_[A-Z0-9_]+" \| base64 -d > "\$[a-z0-9]+"( 2> /dev/null)?( \|\|)?$"#),
                            "\(name): \(line)") } } }

        @Test func onlyReleaseApproveTalksToGitHub() throws {
            for name in releaseScripts {
                for line in codeLines(try text(name)) {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("echo ") || code.hasPrefix("printf ") { continue }
                    guard matches(code, #"(^|[\s;|&(!])gh "#) else { continue }
                    #expect(name == "release-approve.sh", "\(name): \(line)")
                    let allowed = code.contains("gh api \"repos/$repo/") || code.contains("gh api --paginate \"repos/$repo/")
                        || code.contains("gh run download ") || code.contains("gh run view ")
                    #expect(allowed, "\(name): \(line)")
                    for write in ["--method", "-X ", " -f ", " -F ", "--input", "--field", "--raw-field"] { #expect(!code.contains(write), "\(name): \(line)") } } } }

        @Test func checkLintsEveryReleaseScript() throws {
            let check = try text("check.sh")
            for name in releaseScripts { #expect(check.contains("\nshellcheck scripts/\(name)\n"), "\(name)") } }
    }
}
