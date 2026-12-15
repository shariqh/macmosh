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
