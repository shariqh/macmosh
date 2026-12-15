import Foundation
import Testing

extension HostScriptTests {
    /// `scripts/test-target.sh` and its calls in `scripts/check.sh` (issue #278): the tests of each test target run in a
    /// process of their own, and a run in which no test ran fails.
    @Suite struct TestTargetScriptTests {
        /// A stand-in `swift`. It writes its call to the log, then prints and exits as `STANDIN_SWIFT` says. The
        /// summary lines are those of real runs, without the mark that begins them: Swift 6.4.2 on 8 December 2026
        /// (`passed`), `check (macos-15)` on 7 December 2026 (`passed-older`) and on 8 December 2026 (`failed`). The
        /// warning is all that Swift 6.4.2 printed after its build lines, with exit code 0, for a pattern that matches
        /// no test. `one` and `zero` are made up.
        ///
        /// `swift test list` answers as `STANDIN_LIST` says: build lines, then test names of both shapes, written as
        /// Swift 6.4.2 printed them on 14 December 2026 (`all`), or the same without the release suites (`no-release`)
        /// or without the others (`no-other`). Kit names are in it too, one of them a release suite's, and must be left
        /// out. `release` and `other` are the runs of those two parts of `all`; `other-failed` is that run failing. The
        /// marks before a skipped test are those of `check (macos-15)` and `check (macos-26)` (jobs 151966932860 and
        /// 151966932243). A failed test's and a failed suite's lines are worded as Swift 6.4.2 wrote them on this Mac
        /// (14 December 2026); no CI log has one yet. The times, and the counts of the two parts, are made up.
        /// `ended-early` is a run that stops before its summary, as a crash would; its exit code is made up. A list
        /// that `fails` stops on a build error; its wording is made up.
        static let swift = #"""
            #!/bin/bash
            echo "swift $*" >> "$STANDIN_LOG"
            if [ "$*" = "test list" ]; then
                echo "Building for debugging..."
                if [ "${STANDIN_LIST:-}" = fails ]; then
                    echo "error: the stand-in build failed" >&2
                    exit 1
                fi
                echo "[5/6] MacMoshKitTests-product"
                echo "Build complete! (0.41 sec)"
                echo "MacMoshKitTests.BoardTests/aTest()"
                echo "MacMoshKitTests.ReleaseFeedTests/readsTheFeed()"
                case "${STANDIN_LIST:-}" in all | no-other)
                    echo "MacMoshHostTests.HostScriptTests/ReleaseApproveTests/acceptsALowerLatestRelease()"
                    echo "MacMoshHostTests.HostScriptTests/ReleaseDiskImageTests/SigningTheImage/signsTheImage()"
                    echo "MacMoshHostTests.HostScriptTests/ReleaseSignAppTests/refuses(_:_:)"
                    echo "MacMoshHostTests.ReleaseRunbookTests/theRunbookIsTheStandingDirection()" ;;
                esac
                case "${STANDIN_LIST:-}" in all | no-release)
                    echo "MacMoshHostTests.HostScriptTests/DeskTests/aFailedWriteStillReleasesTheLock()"
                    echo "MacMoshHostTests.HostScriptTests/DeskRenameTests/renameKeepsEveryWindow()"
                    echo "MacMoshHostTests.HostScriptTests/ScriptUpdateCommandTests/aRetryAfterAFailedTryWorks(shell:)" ;;
                esac
                case "${STANDIN_LIST:-}" in all | no-other | no-release) ;;
                    *) echo "stand-in swift: STANDIN_LIST is not set" >&2; exit 98 ;;
                esac
                exit 0
            fi
            case "${STANDIN_SWIFT:-}" in
                passed) echo "Test run started."; echo "Test run with 1765 tests in 104 suites passed after 3.376 seconds." ;;
                passed-older) echo "Test run with 2159 tests passed after 2609.160 seconds." ;;
                one) echo "Test run with 1 test in 1 suite passed after 0.001 seconds." ;;
                none) echo "warning: No matching test cases were run" >&2 ;;
                zero) echo "Test run with 0 tests in 0 suites passed after 0.001 seconds." ;;
                failed) echo "Test run with 2320 tests failed after 3323.425 seconds with 6 issues."; exit 1 ;;
                release) echo "Test run with 4 tests in 5 suites passed after 9.250 seconds." ;;
                other) echo "Test run with 3 tests passed after 5.125 seconds." ;;
                other-failed)
                    echo "◇ Test run started."
                    echo "✔ Test aFailedWriteStillReleasesTheLock() passed after 2.633 seconds."
                    echo "✘ Test aRetryAfterAFailedTryWorks(shell:) skipped."
                    echo "➜ Test aRetryAfterAFailedTryWorks(shell:) skipped."
                    echo "✘ Test renameKeepsEveryWindow() recorded an issue at DeskRenameTests.swift:40:9: Expectation failed: windows == 2"
                    echo "✘ Test renameKeepsEveryWindow() failed after 4.210 seconds with 1 issue."
                    echo "✘ Suite DeskRenameTests failed after 61.003 seconds with 1 issue."
                    echo "✘ Test run with 3 tests failed after 66.000 seconds with 1 issue."
                    exit 1 ;;
                ended-early)
                    echo "◇ Test run started."
                    echo "✔ Test aFailedWriteStillReleasesTheLock() passed after 2.633 seconds."
                    exit 134 ;;
                *) echo "stand-in swift: STANDIN_SWIFT is not set" >&2; exit 98 ;;
            esac

            """#

        /// The calls of the two parts: `swift test list` for the name files, then the run.
        static let releaseRun = #"swift test --filter ^MacMoshHostTests(\..*)?[./]Release[A-Za-z]*Tests/"#
        static let otherRun = #"swift test --filter ^MacMoshHostTests\. --skip [./]Release[A-Za-z]*Tests/"#

        /// The host names of the `all` list, in its order, and the two parts.
        static let release = ["MacMoshHostTests.HostScriptTests/ReleaseApproveTests/acceptsALowerLatestRelease()",
                              "MacMoshHostTests.HostScriptTests/ReleaseDiskImageTests/SigningTheImage/signsTheImage()",
                              "MacMoshHostTests.HostScriptTests/ReleaseSignAppTests/refuses(_:_:)",
                              "MacMoshHostTests.ReleaseRunbookTests/theRunbookIsTheStandingDirection()"]
        static let other = ["MacMoshHostTests.HostScriptTests/DeskTests/aFailedWriteStillReleasesTheLock()",
                            "MacMoshHostTests.HostScriptTests/DeskRenameTests/renameKeepsEveryWindow()",
                            "MacMoshHostTests.HostScriptTests/ScriptUpdateCommandTests/aRetryAfterAFailedTryWorks(shell:)"]

        /// The text of a file the script wrote in the harness's checkout, or nil when there is none.
        func file(_ h: ReleaseHarness, _ path: String) -> String? {
            try? String(contentsOf: h.repo.appendingPathComponent(path), encoding: .utf8)
        }

        /// Names as a name file holds them: one a line.
        func text(_ names: [String]) -> String { names.map { $0 + "\n" }.joined() }

        func harness() throws -> ReleaseHarness {
            let h = try ReleaseHarness(scripts: ["test-target.sh"], standInBuild: false)
            try ReleaseHarness.write(Self.swift, to: h.root.appendingPathComponent("stubs/swift"), executable: true)
            return h
        }

        /// One harness serves every case of a test: making one takes a few seconds.
        @Test func aRunWithTestsPasses() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (index, answer) in ["passed", "passed-older", "one"].enumerated() {
                let out = h.run(["MacMoshKitTests"], script: "test-target.sh", environment: ["STANDIN_SWIFT": answer])
                #expect(out.exitCode == 0, "\(answer): \(out.stderr)")
                // One call each time, for that target's tests only, and the run's own lines are passed on.
                #expect(h.calls == Array(repeating: #"swift test --filter ^MacMoshKitTests\."#, count: index + 1), "\(answer)")
                #expect(out.stdout.contains("Test run with "), "\(answer)")
                #expect(!out.stderr.contains("FAILED"), "\(answer)") } }

        @Test func aRunInWhichNoTestRanFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (index, answer) in ["none", "zero"].enumerated() {
                let out = h.run(["MacMoshHostTests"], script: "test-target.sh", environment: ["STANDIN_SWIFT": answer])
                #expect(out.exitCode == 1, "\(answer)")
                #expect(h.calls == Array(repeating: #"swift test --filter ^MacMoshHostTests\."#, count: index + 1), "\(answer)")
                #expect(out.stderr.contains("test-target.sh: FAILED: no test of MacMoshHostTests ran."), "\(answer)") } }

        /// A failed run fails with the run's own exit code, and is not called a run without tests.
        @Test func aFailedRunFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh", environment: ["STANDIN_SWIFT": "failed"])
            #expect(out.exitCode == 1)
            #expect(out.stdout.contains("failed after 3323.425 seconds with 6 issues."))
            #expect(!out.stderr.contains("no test of")) }

        @Test func aWrongCallRunsNothing() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["MacMoshKitTests", "MacMoshHostTests"], ["Mac Mosh"], ["-x"], ["Kit.Tests"], [""]] as [[String]] {
                let out = h.run(arguments, script: "test-target.sh", environment: ["STANDIN_SWIFT": "passed"])
                #expect(out.exitCode == 64, "\(arguments)")
                #expect(out.stderr.contains("test-target.sh: usage: scripts/test-target.sh <test target>"), "\(arguments)") }
            #expect(h.calls.isEmpty) }

        // MARK: The two parts of the host tests (issue #274)

        /// Each part writes the three name files from `swift test list`, then runs its own suites with a log of its
        /// own. The run counts as many tests as the part's file names.
        @Test func eachPartRunsItsOwnSuites() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (part, run, names) in [("release", Self.releaseRun, Self.release), ("other", Self.otherRun, Self.other)] {
                let before = h.calls.count
                let out = h.run(["MacMoshHostTests", part], script: "test-target.sh",
                                environment: ["STANDIN_SWIFT": part, "STANDIN_LIST": "all"])
                #expect(out.exitCode == 0, "\(part): \(out.stderr)")
                #expect(Array(h.calls.dropFirst(before)) == ["swift test list", run], "\(part)")
                #expect(out.stdout.contains("Test run with \(names.count) tests"), "\(part)")
                #expect(!out.stdout.contains("MacMoshHostTests.HostScriptTests/"), "\(part): the list is not printed")
                // Only the host tests, in the list's order, without the build lines or the kit tests.
                #expect(file(h, ".build/host-tests-all.txt") == text(Self.release + Self.other), "\(part)")
                #expect(file(h, ".build/host-tests-release.txt") == text(Self.release), "\(part)")
                #expect(file(h, ".build/host-tests-other.txt") == text(Self.other), "\(part)")
                #expect(file(h, ".build/test-target-MacMoshHostTests-\(part).log")?.contains("Test run with \(names.count) tests") == true, "\(part)") }
            // Each part kept its own log, and neither wrote the log of the whole target.
            #expect(file(h, ".build/test-target-MacMoshHostTests-release.log")?.contains("Test run with 4 tests") == true)
            #expect(file(h, ".build/test-target-MacMoshHostTests.log") == nil) }

        /// A part is given only with the host tests, and only as `release` or `other`.
        @Test func aWrongPartRunsNothing() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [["MacMoshKitTests", "release"], ["MacMoshKitTests", "other"], ["MacMoshHostTests", "rest"],
                              ["MacMoshHostTests", "Release"], ["MacMoshHostTests", ""], ["MacMoshHostTests", "release", "other"],
                              ["MacMoshHostTests", "other", "MacMoshHostTests"]] as [[String]] {
                let out = h.run(arguments, script: "test-target.sh", environment: ["STANDIN_SWIFT": "other", "STANDIN_LIST": "all"])
                #expect(out.exitCode == 64, "\(arguments)")
                #expect(out.stderr.contains("test-target.sh: usage: scripts/test-target.sh <test target> [release | other]"), "\(arguments)") }
            #expect(h.calls.isEmpty) }

        /// A part with no test in its name file fails before it runs anything.
        @Test func anEmptyPartFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (part, list) in [("release", "no-release"), ("other", "no-other")] {
                let before = h.calls.count
                let out = h.run(["MacMoshHostTests", part], script: "test-target.sh", environment: ["STANDIN_SWIFT": part, "STANDIN_LIST": list])
                #expect(out.exitCode == 1, "\(part)")
                #expect(Array(h.calls.dropFirst(before)) == ["swift test list"], "\(part)")
                #expect(out.stderr.contains("test-target.sh: .build/host-tests-\(part).txt lists no test."), "\(part): \(out.stderr)")
                #expect(out.stderr.hasSuffix("test-target.sh: to run this part on a Mac: scripts/check.sh host-\(part)\n"), "\(part)") } }

        /// The run must count as many tests as the part's file names: a run that left tests out, or ran none, fails.
        @Test func aCountThatDoesNotMatchFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            for (part, answer, problem) in [("other", "release", "the run counted 4, and .build/host-tests-other.txt lists 3."),
                                            ("release", "other", "the run counted 3, and .build/host-tests-release.txt lists 4."),
                                            ("release", "one", "the run counted 1, and .build/host-tests-release.txt lists 4."),
                                            ("other", "none", "no test of MacMoshHostTests ran."),
                                            ("release", "zero", "no test of MacMoshHostTests ran.")] {
                let out = h.run(["MacMoshHostTests", part], script: "test-target.sh", environment: ["STANDIN_SWIFT": answer, "STANDIN_LIST": "all"])
                let title = part == "release" ? "release suites" : "other suites"
                #expect(out.exitCode == 1, "\(part), \(answer)")
                #expect(out.stderr.hasSuffix("""
                    test-target.sh: MacMoshHostTests, \(title): FAILED
                    test-target.sh: \(problem)
                    test-target.sh: to run this part on a Mac: scripts/check.sh host-\(part)

                    """), "\(part), \(answer): \(out.stderr)") } }

        /// A failed run ends with its own failed tests and suites, as it printed them, and the command that runs the part
        /// again. A skipped test is left out, whatever its mark, and so are the issue lines and the run's summary.
        @Test func aFailedPartListsItsFailures() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshHostTests", "other"], script: "test-target.sh", environment: ["STANDIN_SWIFT": "other-failed", "STANDIN_LIST": "all"])
            #expect(out.exitCode == 1)
            #expect(out.stdout.contains("✘ Test run with 3 tests failed after 66.000 seconds with 1 issue."))
            #expect(out.stderr.hasSuffix("""
                test-target.sh: MacMoshHostTests, other suites: FAILED
                  ✘ Test renameKeepsEveryWindow() failed after 4.210 seconds with 1 issue.
                  ✘ Suite DeskRenameTests failed after 61.003 seconds with 1 issue.
                test-target.sh: to run this part on a Mac: scripts/check.sh host-other

                """), "\(out.stderr)")
            #expect(!out.stderr.contains("skipped") && !out.stderr.contains("recorded an issue")) }

        /// A part whose run stops before its summary fails with the run's own exit code, and is not called a run
        /// without tests: its tests did run.
        @Test func aPartThatEndsBeforeItsSummaryFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshHostTests", "other"], script: "test-target.sh", environment: ["STANDIN_SWIFT": "ended-early", "STANDIN_LIST": "all"])
            #expect(out.exitCode == 134)
            #expect(out.stdout.contains("✔ Test aFailedWriteStillReleasesTheLock() passed after 2.633 seconds."))
            #expect(!out.stderr.contains("no test of"))
            #expect(out.stderr.hasSuffix("""
                test-target.sh: MacMoshHostTests, other suites: FAILED
                test-target.sh: the run ended with exit code 134 before its summary.
                test-target.sh: to run this part on a Mac: scripts/check.sh host-other

                """), "\(out.stderr)") }

        /// A part whose `swift test list` fails passes on the list's own lines, and runs nothing more.
        @Test func aPartWhoseListFailsRunsNothing() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshHostTests", "release"], script: "test-target.sh", environment: ["STANDIN_SWIFT": "release", "STANDIN_LIST": "fails"])
            #expect(out.exitCode == 1)
            #expect(h.calls == ["swift test list"])
            #expect(out.stderr.contains("Building for debugging..."))
            #expect(out.stderr.contains("error: the stand-in build failed"))
            #expect(out.stderr.hasSuffix("""
                test-target.sh: MacMoshHostTests, release suites: FAILED
                test-target.sh: swift test list failed.
                test-target.sh: to run this part on a Mac: scripts/check.sh host-release

                """), "\(out.stderr)") }

        /// Every host suite, inside `HostScriptTests` or top-level like `ReleaseRunbookTests`, is in exactly one part in
        /// both name shapes, and the run of each part selects what its name file holds. The patterns are read from the
        /// script: the release suites are those of the release Build job's filter, `ReleaseWorkflows.testFilter`.
        @Test func everyHostSuiteIsInExactlyOnePart() throws {
            let root = HostHarness.repoRoot()
            let script = try String(contentsOf: root.appendingPathComponent("scripts/test-target.sh"), encoding: .utf8)
            let assignment = try #require(script.range(of: #"(?m)^[ \t]*release_suites='[^']*'$"#, options: .regularExpression))
            let pattern = String(script[assignment].split(separator: "'")[1])
            #expect(pattern == ReleaseWorkflows.testFilter)
            #expect(Self.releaseRun.hasSuffix(ReleaseWorkflows.testFilter) && Self.otherRun.hasSuffix(" --skip \(ReleaseWorkflows.testFilter)"))
            let releaseFilter = String(Self.releaseRun.dropFirst("swift test --filter ".count))

            // Every type declared in the host tests' sources: a suite, or a helper, which must not break the rule either.
            var suites: Set<String> = []
            let tests = root.appendingPathComponent("Tests/MacMoshHostTests")
            let files = try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
            for case let url as URL in files where url.pathExtension == "swift" {
                var rest = Substring(try String(contentsOf: url, encoding: .utf8))
                while let range = rest.range(of: #"(?m)^[ \t]*(@[A-Za-z]+(\([^\n]*\))?[ \t]+)*((final|private|fileprivate|public|internal|indirect)[ \t]+)*(struct|class|enum|actor)[ \t]+[A-Za-z0-9_]+"#,
                                             options: .regularExpression) {
                    suites.insert(rest[range].split(whereSeparator: { $0 == " " || $0 == "\t" }).last.map(String.init) ?? "")
                    rest = rest[range.upperBound...] } }
            #expect(suites.count >= 40, "\(suites.sorted())")
            for known in ["HostScriptTests", "ReleaseRunbookTests", "ReleaseApproveTests", "TestTargetScriptTests", "DeskTests"] {
                #expect(suites.contains(known), "\(known)") }

            for suite in suites.sorted() {
                for name in ["MacMoshHostTests.HostScriptTests/\(suite)/aTest()", "MacMoshHostTests.\(suite)/aTest()",
                             "MacMoshHostTests.HostScriptTests/ReleaseDiskImageTests/\(suite)/aTest()"] {
                    let inReleaseFile = ReleaseWorkflows.matches(name, pattern)
                    let releaseRuns = ReleaseWorkflows.matches(name, releaseFilter)
                    let otherRuns = ReleaseWorkflows.matches(name, #"^MacMoshHostTests\."#) && !ReleaseWorkflows.matches(name, pattern)
                    #expect(releaseRuns != otherRuns, "\(name)")
                    #expect(releaseRuns == inReleaseFile, "\(name)") } }
            // The release suites are those whose own name is Release…Tests, in both shapes, and the suites inside them.
            #expect(ReleaseWorkflows.matches("MacMoshHostTests.ReleaseRunbookTests/aTest()", releaseFilter))
            #expect(ReleaseWorkflows.matches("MacMoshHostTests.HostScriptTests/ReleaseApproveTests/aTest()", releaseFilter))
            #expect(!ReleaseWorkflows.matches("MacMoshHostTests.HostScriptTests/DeskTests/aFailedWriteStillReleasesTheLock()", releaseFilter))
            #expect(!ReleaseWorkflows.matches("MacMoshKitTests.ReleaseFeedTests/aTest()", releaseFilter)) }

        /// `scripts/check.sh` runs the script once for each test target that `Package.swift` names, in that order, in
        /// the stages it runs when given none (issue #274). Its only other calls are the two parts of the host tests,
        /// each in a stage of its own. It runs no `swift test` of its own, and lints the script.
        @Test func checkRunsEachTestTargetInAProcessOfItsOwn() throws {
            let root = HostHarness.repoRoot()
            let package = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
            let targets = package.components(separatedBy: ".testTarget(name: \"").dropFirst()
                .compactMap { $0.split(separator: "\"").first.map(String.init) }
            // Every test target is read: a line written another way would be left out of the list, not of the count.
            #expect(targets.count == package.components(separatedBy: ".testTarget(").count - 1 && targets.count >= 2)
            let check = try String(contentsOf: root.appendingPathComponent("scripts/check.sh"), encoding: .utf8)

            // Each call of the script, with the stage it stands in. A stage is a block from `if want <stage>; then` to
            // its `fi`. Its body is not indented, so an `if` inside it starts its line too: every `if` and `fi` at
            // the start of a line opens or closes a block.
            var open: [String?] = []
            var calls: [(stage: String?, call: String)] = []
            for line in check.split(separator: "\n").map(String.init) {
                if line.hasPrefix("if ") {
                    let stage = line.range(of: #"^if want [a-z-]+; then$"#, options: .regularExpression) == nil ? nil
                        : String(line.dropFirst("if want ".count).dropLast("; then".count))
                    open.append(stage)
                } else if line == "fi" || line.hasPrefix("fi ") {
                    #expect(open.popLast() != nil, "a fi with no if")
                }
                let code = line.trimmingCharacters(in: .whitespaces)
                guard code.contains("test-target.sh"), !code.hasPrefix("#"), !code.hasPrefix("echo "), !code.hasPrefix("shellcheck ") else { continue }
                // A call may set variables for itself first: `NAME=value scripts/test-target.sh <target>`.
                var call = code
                while let assignment = call.range(of: #"^[A-Za-z_][A-Za-z0-9_]*=[^\s]*\s+"#, options: .regularExpression) {
                    call.removeSubrange(assignment) }
                #expect(call.range(of: #"^scripts/test-target\.sh [A-Za-z][A-Za-z0-9_]*( [a-z]+)?$"#, options: .regularExpression) != nil, "\(line)")
                calls.append((open.compactMap { $0 }.first, call)) }
            #expect(open.isEmpty, "an if with no fi")

            // Once for each target in the run with no argument, and nowhere outside a stage.
            #expect(calls.filter { CheckScriptTests.everything.contains($0.stage ?? "") }.map { $0.call }
                    == targets.map { "scripts/test-target.sh \($0)" })
            #expect(calls.allSatisfy { $0.stage != nil }, "\(calls)")
            // The host tests: the whole target, and its two parts, each in a stage of its own.
            let host = calls.filter { $0.call.hasPrefix("scripts/test-target.sh MacMoshHostTests") }
            #expect(host.map { "\($0.stage ?? "none"): \($0.call)" }
                    == ["host: scripts/test-target.sh MacMoshHostTests",
                        "host-release: scripts/test-target.sh MacMoshHostTests release",
                        "host-other: scripts/test-target.sh MacMoshHostTests other"])
            for line in check.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            where !line.hasPrefix("#") && !line.hasPrefix("echo ") {
                #expect(line.range(of: #"(^|[\s;&|(])swift\s+test(\s|$)"#, options: .regularExpression) == nil, "\(line)") }
            #expect(check.contains("\nshellcheck scripts/test-target.sh\n")) }
    }
}
