import Foundation
import Testing

extension HostScriptTests {
    /// `scripts/ci-gate.sh`, the required check of one macOS version in CI (issue #274). It passes only when both lanes of
    /// that version passed, and the name files the lanes uploaded show that each host test was given to exactly one lane.
    @Suite struct CIGateScriptTests {
        /// Made-up test names of both shapes. The list of every host test is in another order than the parts, as
        /// `swift test list` may give it: the gate sorts the files itself.
        static let release = ["MacMoshHostTests.HostScriptTests/ReleaseApproveTests/acceptsALowerLatestRelease()",
                              "MacMoshHostTests.ReleaseRunbookTests/theRunbookIsTheStandingDirection()"]
        static let other = ["MacMoshHostTests.HostScriptTests/DeskTests/aFailedWriteStillReleasesTheLock()",
                            "MacMoshHostTests.HostScriptTests/DeskRenameTests/renameKeepsEveryWindow()",
                            "MacMoshHostTests.HostScriptTests/ScriptUpdateCommandTests/aRetryAfterAFailedTryWorks(shell:)"]
        static let all = [other[0], release[0], other[1], release[1], other[2]]

        /// The four files, as the gate's download steps lay them out for macos-15, attempt 1.
        static let otherPart = "host-tests-other-macos-15-1/host-tests-other.txt"
        static let otherAll = "host-tests-other-macos-15-1/host-tests-all.txt"
        static let releasePart = "host-tests-release-macos-15-1/host-tests-release.txt"
        static let releaseAll = "host-tests-release-macos-15-1/host-tests-all.txt"

        /// Names as a name file holds them: one a line.
        static func text(_ names: [String]) -> String { names.map { $0 + "\n" }.joined() }

        static let passing: [String: String] = [otherPart: text(other), otherAll: text(all),
                                                releasePart: text(release), releaseAll: text(all)]

        /// The lines of a passing round: one for each lane, in this order, and the coverage.
        static let passed = """
            ci-gate.sh: tests and app (macos-15): success, 3 host tests
            ci-gate.sh: release tests (macos-15): success, 2 host tests
            ci-gate.sh: every host test was given to one lane: 5 of 5

            """

        func harness() throws -> ReleaseHarness {
            try ReleaseHarness(scripts: ["ci-gate.sh"], standInBuild: false)
        }

        /// Lays out the folder `gate` afresh with `files` (a nil value leaves that file out), then runs the gate in the
        /// throwaway checkout with these arguments, by default macos-15, attempt 1, and the two results.
        func gate(_ h: ReleaseHarness, tests: String = "success", release: String = "success",
                  files: [String: String?] = passing, arguments: [String]? = nil) throws -> (exitCode: Int32, stdout: String, stderr: String) {
            let folder = h.repo.appendingPathComponent("gate")
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            for (path, text) in files {
                guard let text else { continue }
                let url = folder.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try ReleaseHarness.write(text, to: url, executable: false) }
            let out = h.run(arguments ?? ["macos-15", "1", "tests and app", tests, "release tests", release, "gate"], script: "ci-gate.sh")
            // It prints counts, never a name from the files.
            #expect(!out.stdout.contains("MacMoshHostTests") && !out.stderr.contains("MacMoshHostTests"), "\(out)")
            return out
        }

        /// The passing files with some changed: a nil value removes that file.
        static func changed(_ changes: [String: String?]) -> [String: String?] {
            var files: [String: String?] = passing
            for (path, text) in changes { files[path] = .some(text) }
            return files
        }

        /// Both lanes passed and their files split the list: the gate passes, and says so with counts. Names with no
        /// newline after the last line, and another OS and attempt, read the same.
        @Test func aFullSplitOfTwoPassedLanesPasses() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = try gate(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == Self.passed)
            #expect(out.stderr.isEmpty)

            let unended = Self.passing.mapValues { String($0.dropLast()) as String? }
            let noNewline = try gate(h, files: unended)
            #expect(noNewline.exitCode == 0, "\(noNewline.stderr)")
            #expect(noNewline.stdout == Self.passed)

            var later: [String: String?] = [:]
            for (path, text) in Self.passing { later[path.replacingOccurrences(of: "-macos-15-1/", with: "-macos-26-2/")] = text }
            let other = try gate(h, files: later, arguments: ["macos-26", "2", "release tests", "success", "tests and app", "success", "gate"])
            #expect(other.exitCode == 0, "\(other.stderr)")
            #expect(other.stdout == Self.passed.replacingOccurrences(of: "macos-15", with: "macos-26")) }

        /// A lane that did not end in success fails the gate, whatever the files say, and is named with the command that
        /// runs its part on a Mac. A failed lane with no files is reported as the lane, not as a missing file.
        @Test func aLaneThatDidNotPassFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            let failedTests = """
                ci-gate.sh: FAILED. The failing tests are at the end of the log of "tests and app (macos-15)".
                ci-gate.sh: to run that part on a Mac: scripts/check.sh host-other

                """
            let out = try gate(h, tests: "failure")
            #expect(out.exitCode == 1)
            #expect(out.stdout == """
                ci-gate.sh: tests and app (macos-15): failure
                ci-gate.sh: release tests (macos-15): success, 2 host tests

                """)
            #expect(out.stderr == failedTests)

            for (result, words) in [("cancelled", "The result of \"release tests (macos-15)\" is cancelled, not success."),
                                    ("skipped", "The result of \"release tests (macos-15)\" is skipped, not success."),
                                    ("", "\"release tests (macos-15)\" gave no result."),
                                    ("Success", "The result of \"release tests (macos-15)\" is Success, not success.")] {
                let out = try gate(h, release: result)
                #expect(out.exitCode == 1, "\(result)")
                #expect(out.stdout.hasPrefix("ci-gate.sh: tests and app (macos-15): success, 3 host tests\n"), "\(result)")
                #expect(out.stdout.hasSuffix("ci-gate.sh: release tests (macos-15): \(result.isEmpty ? "no result" : result)\n"), "\(result)")
                #expect(out.stderr == "ci-gate.sh: FAILED. \(words)\nci-gate.sh: to run that part on a Mac: scripts/check.sh host-release\n",
                        "\(result): \(out.stderr)") }

            // Both lanes failed, and neither uploaded its files.
            let none = try gate(h, tests: "failure", release: "cancelled", files: [:])
            #expect(none.exitCode == 1)
            #expect(none.stdout == "ci-gate.sh: tests and app (macos-15): failure\nci-gate.sh: release tests (macos-15): cancelled\n")
            #expect(none.stderr == failedTests + """
                ci-gate.sh: FAILED. The result of "release tests (macos-15)" is cancelled, not success.
                ci-gate.sh: to run that part on a Mac: scripts/check.sh host-release

                """)
            #expect(!none.stderr.contains("missing")) }

        /// Both lanes passed, but a file is missing, as after "Re-run failed jobs" gave one lane a new attempt, or empty.
        @Test func aMissingOrEmptyFileFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (path, lane) in [(Self.otherPart, "tests and app"), (Self.otherAll, "tests and app"),
                                 (Self.releasePart, "release tests"), (Self.releaseAll, "release tests")] {
                let out = try gate(h, files: Self.changed([path: nil]))
                #expect(out.exitCode == 1, "\(path)")
                #expect(out.stderr == """
                    ci-gate.sh: FAILED. "\(lane) (macos-15)" passed, but gate/\(path) is missing.
                    ci-gate.sh: re-run all jobs of this round.

                    """, "\(path): \(out.stderr)")

                let empty = try gate(h, files: Self.changed([path: ""]))
                #expect(empty.exitCode == 1, "\(path)")
                #expect(empty.stderr == "ci-gate.sh: FAILED. gate/\(path) is empty.\n", "\(path): \(empty.stderr)") }

            // The files of another attempt are not this round's.
            let attempt = try gate(h, arguments: ["macos-15", "2", "tests and app", "success", "release tests", "success", "gate"])
            #expect(attempt.exitCode == 1)
            #expect(attempt.stderr.contains("ci-gate.sh: FAILED. \"tests and app (macos-15)\" passed, but gate/host-tests-other-macos-15-2/host-tests-other.txt is missing."))
            #expect(attempt.stderr.hasSuffix("ci-gate.sh: re-run all jobs of this round.\n"))
            // Nothing was downloaded at all.
            let nothing = try gate(h, files: [:])
            #expect(nothing.exitCode == 1)
            #expect(nothing.stderr.components(separatedBy: " is missing.").count == 5, "\(nothing.stderr)") }

        /// The files must split the list: no name twice in a file, the same list in both lanes, no name in both parts, none
        /// in neither, and none in a part that the list lacks. The gate says which, with counts.
        @Test func filesThatDoNotSplitTheListFail() throws {
            let h = try harness(); defer { h.cleanUp() }
            let o = Self.other, r = Self.release
            let unknown = "MacMoshHostTests.HostScriptTests/DeskTests/aTestNoListHolds()"
            for (changes, problems) in [
                ([Self.otherPart: Self.text(o + [o[1]])], ["gate/\(Self.otherPart): names held more than once: 1"]),
                ([Self.releaseAll: Self.text(Self.all + [r[0], o[2]])], ["gate/\(Self.releaseAll): names held more than once: 2"]),
                ([Self.releaseAll: Self.text(Array(Self.all.dropLast()))], ["The two lanes listed different host tests; names in one list only: 1"]),
                ([Self.releasePart: Self.text(r + [o[0]])], ["Host tests in both parts: 1"]),
                ([Self.otherPart: Self.text([o[0], o[2]])], ["Host tests in neither part: 1"]),
                ([Self.otherPart: Self.text(o + [unknown])], ["Names in a part but not in the list of every host test: 1"]),
                ([Self.otherAll: Self.text(Self.all + [unknown]), Self.releaseAll: Self.text(Self.all + [unknown])], ["Host tests in neither part: 1"]),
            ] as [([String: String?], [String])] {
                let out = try gate(h, files: Self.changed(changes))
                #expect(out.exitCode == 1, "\(problems)")
                #expect(out.stdout.hasPrefix("ci-gate.sh: tests and app (macos-15): success, "), "\(problems)")
                #expect(!out.stdout.contains("every host test was given"), "\(problems)")
                #expect(out.stderr == problems.map { "ci-gate.sh: FAILED. \($0)\n" }.joined(), "\(problems): \(out.stderr)") } }

        /// A call without both lanes, each once, or with a malformed OS, attempt or folder, runs no check.
        @Test func aWrongCallFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["macos-15", "1", "tests and app", "success", "gate"],
                              ["macos-15", "1", "tests and app", "success", "tests and app", "success", "gate"],
                              ["macos-15", "1", "release tests", "success", "release tests", "success", "gate"],
                              ["macos-15", "1", "tests and app", "success", "Release tests", "success", "gate"],
                              ["macos-15", "1", "tests-15", "success", "release-15", "success", "gate"],
                              ["macos-15", "1", "tests and app", "success", "release tests", "success", ""],
                              ["macos 15", "1", "tests and app", "success", "release tests", "success", "gate"],
                              ["", "1", "tests and app", "success", "release tests", "success", "gate"],
                              ["macos-15", "0", "tests and app", "success", "release tests", "success", "gate"],
                              ["macos-15", "x", "tests and app", "success", "release tests", "success", "gate"],
                              ["macos-15", "1", "tests and app", "success", "release tests", "success", "gate", "extra"]] {
                let out = try gate(h, arguments: arguments)
                #expect(out.exitCode == 64, "\(arguments)")
                #expect(out.stdout.isEmpty, "\(arguments)")
                #expect(out.stderr.hasPrefix(#"ci-gate.sh: usage: scripts/ci-gate.sh <os> <attempt> "tests and app" <result> "release tests" <result> <folder>"#),
                        "\(arguments): \(out.stderr)") } }

        /// The script keeps the release scripts' shell rules, so it runs under /bin/bash 3.2 on a Mac, and check.sh lints it.
        @Test func theScriptKeepsTheShellRulesAndIsLinted() throws {
            let root = HostHarness.repoRoot()
            let url = root.appendingPathComponent("scripts/ci-gate.sh")
            let script = try String(contentsOf: url, encoding: .utf8)
            #expect(FileManager.default.isExecutableFile(atPath: url.path))
            #expect(script.hasPrefix("#!/bin/bash\n"))
            #expect(script.split(separator: "\n").dropFirst().first { !$0.hasPrefix("#") } == "set -euo pipefail")
            #expect(!script.contains("mapfile") && !script.contains("STANDIN"))
            let check = try String(contentsOf: root.appendingPathComponent("scripts/check.sh"), encoding: .utf8)
            #expect(check.contains("\nshellcheck scripts/ci-gate.sh\n")) }
    }
}
