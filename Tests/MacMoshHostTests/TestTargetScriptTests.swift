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
        static let swift = #"""
            #!/bin/bash
            echo "swift $*" >> "$STANDIN_LOG"
            case "${STANDIN_SWIFT:-}" in
                passed) echo "Test run started."; echo "Test run with 1765 tests in 104 suites passed after 3.376 seconds." ;;
                passed-older) echo "Test run with 2159 tests passed after 2609.160 seconds." ;;
                one) echo "Test run with 1 test in 1 suite passed after 0.001 seconds." ;;
                quiet) echo "Test run started."; /bin/sleep 5; echo "Test run with 1 test in 1 suite passed after 5.001 seconds." ;;
                none) echo "warning: No matching test cases were run" >&2 ;;
                zero) echo "Test run with 0 tests in 0 suites passed after 0.001 seconds." ;;
                failed) echo "Test run with 2320 tests failed after 3323.425 seconds with 6 issues."; exit 1 ;;
                *) echo "stand-in swift: STANDIN_SWIFT is not set" >&2; exit 98 ;;
            esac

            """#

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
                #expect(!out.stdout.contains("went quiet"), "\(answer)")
                #expect(!out.stderr.contains("FAILED"), "\(answer)") } }

        /// Output that stops for `MACMOSH_QUIET_SECONDS` gets one round of samples of the run's processes, printed after
        /// the run, and the run still passes (issue #426). `quiet` is made up: five seconds without a line, timed by the real
        /// sleep, not the harness's stand-in.
        @Test func aQuietRunIsSampledOnce() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh",
                            environment: ["STANDIN_SWIFT": "quiet", "MACMOSH_QUIET_SECONDS": "2"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.contains("test-target.sh: the output went quiet (issue #426): the log of MacMoshKitTests did not grow for 2 seconds (round 1,"))
            #expect(out.stdout.components(separatedBy: "went quiet").count == 2)
            #expect(out.stdout.contains("sleep 5"))
            // The samples come after the run's own lines.
            let summary = out.stdout.range(of: "Test run with 1 test")
            let quiet = out.stdout.range(of: "went quiet")
            #expect(summary != nil && quiet != nil && summary!.lowerBound < quiet!.lowerBound) }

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

        /// `scripts/check.sh` runs the script once for each test target that `Package.swift` names, in that order, runs
        /// no `swift test` of its own, and lints the script.
        @Test func checkRunsEachTestTargetInAProcessOfItsOwn() throws {
            let root = HostHarness.repoRoot()
            let package = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
            let targets = package.components(separatedBy: ".testTarget(name: \"").dropFirst()
                .compactMap { $0.split(separator: "\"").first.map(String.init) }
            // Every test target is read: a line written another way would be left out of the list, not of the count.
            #expect(targets.count == package.components(separatedBy: ".testTarget(").count - 1 && targets.count >= 2)
            let check = try String(contentsOf: root.appendingPathComponent("scripts/check.sh"), encoding: .utf8)
            let code = check.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.hasPrefix("#") && !$0.hasPrefix("echo ") }
            #expect(code.filter { $0.contains("test-target.sh") && !$0.hasPrefix("shellcheck ") }
                    == targets.map { "scripts/test-target.sh \($0)" })
            for line in code {
                #expect(line.range(of: #"(^|[\s;&|(])swift\s+test(\s|$)"#, options: .regularExpression) == nil, "\(line)") }
            #expect(check.contains("\nshellcheck scripts/test-target.sh\n")) }
    }
}
