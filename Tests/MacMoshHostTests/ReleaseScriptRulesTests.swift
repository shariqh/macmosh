import Foundation
import Testing

private let releaseScripts = ["sign-app.sh", "release-tag-gate.sh", "release-checks.sh", "import-signing.sh", "notarize.sh",
                              "release-approve.sh", "release.sh", "make-disk-image.sh", "sign-disk-image.sh"]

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

/// Whether a code line runs the built app: a command word that starts under the app, its copy or the unpacked download,
/// or under the mount of a disk image, or one of the two programs. An echo or a printf only names them.
private func runsTheBuiltApp(_ line: String) -> Bool {
    let code = line.trimmingCharacters(in: .whitespaces)
    if code.hasPrefix("echo ") || code.hasPrefix("printf ") { return false }
    for command in code.components(separatedBy: CharacterSet(charactersIn: ";|&")) {
        var words = command.split(separator: " ").map(String.init)
        while let first = words.first, ["if", "elif", "then", "else", "while", "until", "do", "!", "{", "("].contains(first) {
            words.removeFirst() }
        guard var word = words.first else { continue }
        if word.hasPrefix("$(") { word.removeFirst(2) }
        let runs = ["\"$app/", "\"$copy/", "\"$check/", "\"$mount/"].contains { word.hasPrefix($0) }
            || word.hasSuffix("MacOS/MacMosh\"") || word.hasSuffix("Helpers/macmosh\"")
        if runs { return true } }
    return false
}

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

        /// No step before the download check runs MacMosh or macmosh: a command word that is one of the programs, or
        /// anything under the folder a disk image is attached at.
        @Test func noReleaseScriptRunsTheBuiltApp() throws {
            for name in ["release-checks.sh", "sign-app.sh", "import-signing.sh", "notarize.sh", "make-disk-image.sh", "sign-disk-image.sh"] {
                for line in codeLines(try text(name)) { #expect(!runsTheBuiltApp(line), "\(name): \(line)") } } }

        /// The check above catches a command that starts under the mount (issue #246, Ruling 11), and lets a path under
        /// it be an argument.
        @Test func theRulesCatchACommandUnderTheMount() {
            for line in ["\"$mount/MacMosh.app/Contents/Helpers/macmosh\" --version",
                         "\"$mount/MacMosh.app/Contents/Resources/anything\" --version",
                         "if \"$mount/tool\" > /dev/null; then",
                         "! \"$mount/tool\" || exit 1",
                         "$(\"$mount/tool\")"] {
                #expect(runsTheBuiltApp(line), "\(line)") }
            for line in ["plutil -extract CFBundleShortVersionString raw -o - \"$mount/MacMosh.app/Contents/Info.plist\"",
                         "codesign --verify --deep --strict --verbose=2 \"$mount/MacMosh.app\"",
                         "echo \"$mount/MacMosh.app/Contents/Helpers/macmosh\""] {
                #expect(!runsTheBuiltApp(line), "\(line)") } }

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
                        || code.contains("gh run download ")
                    #expect(allowed, "\(name): \(line)")
                    // gh run view --log refuses while the run waits for an approval (gh 2.105.0), so it is never used.
                    #expect(!code.contains("gh run view "), "\(name): \(line)")
                    for write in ["--method", "-X ", " -f ", " -F ", "--input", "--field", "--raw-field"] { #expect(!code.contains(write), "\(name): \(line)") } } } }

        @Test func checkLintsEveryReleaseScript() throws {
            let check = try text("check.sh")
            for name in releaseScripts { #expect(check.contains("\nshellcheck scripts/\(name)\n"), "\(name)") } }

        /// Issue #207: a workflow whose pull_request paths name scripts/build-app.sh also names every script it runs,
        /// so a change to one of those alone still starts that workflow. The workflows are read as text: one writes
        /// its paths as a flow list, which WorkflowFile does not read.
        @Test func everyWorkflowWatchingTheBuildWatchesTheScriptsItRuns() throws {
            var called: Set<String> = []
            for line in codeLines(try text("build-app.sh")) {
                var pieces = line
                for separator in ["&&", "||", ";", "|", "$(", "("] { pieces = pieces.replacingOccurrences(of: separator, with: "\n") }
                for piece in pieces.split(separator: "\n") {
                    var words = piece.split(separator: " ").map(String.init)
                    while let first = words.first, ["exec", "if", "!", "then", "else"].contains(first) { words.removeFirst() }
                    if let command = words.first, matches(command, #"^scripts/[A-Za-z0-9_-]+\.sh$"#) { called.insert(command) } } }
            #expect(called.contains("scripts/sign-app.sh"), "\(called)")
            #expect(!called.contains("scripts/build-app.sh"))

            let folder = HostHarness.repoRoot().appendingPathComponent(".github/workflows")
            var watching: [String] = []
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".yml") {
                let lines = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).components(separatedBy: "\n")
                guard let start = lines.firstIndex(where: { matches($0, #"^\s*pull_request:\s*$"#) }) else { continue }
                let indent = lines[start].prefix { $0 == " " }.count
                var block: [String] = []
                for line in lines[(start + 1)...] {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.isEmpty || code.hasPrefix("#") { continue }
                    if line.prefix(while: { $0 == " " }).count <= indent { break }
                    block.append(line) }
                var paths: Set<String> = []
                for line in block {
                    var rest = Substring(line)
                    while let range = rest.range(of: #"scripts/[^'",\s\]]+"#, options: .regularExpression) {
                        paths.insert(String(rest[range])); rest = rest[range.upperBound...] } }
                guard paths.contains("scripts/build-app.sh") else { continue }
                watching.append(name)
                for script in called.sorted() where !paths.contains("scripts/**") {
                    #expect(paths.contains(script), "\(name) watches scripts/build-app.sh but not \(script)") } }
            #expect(watching.count >= 2, "\(watching)") }
    }
}
