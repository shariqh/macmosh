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
        /// no test. `one`, `zero`, `quiet`, `stuck`, `ends-when-sampled` and `slow-build` are made up. `stuck` prints a line
        /// after each of three quiet stretches, then ignores SIGTERM, as does the sleep it starts, and writes both process
        /// numbers to `swift-pids` in the harness folder. `ends-when-sampled` passes once the stand-in `sample` has begun.
        static let swift = #"""
            #!/bin/bash
            echo "swift $*" >> "$STANDIN_LOG"
            case "${STANDIN_SWIFT:-}" in
                passed) echo "Test run started."; echo "Test run with 1765 tests in 104 suites passed after 3.376 seconds." ;;
                passed-older) echo "Test run with 2159 tests passed after 2609.160 seconds." ;;
                one) echo "Test run with 1 test in 1 suite passed after 0.001 seconds." ;;
                quiet) echo "Test run started."; /bin/sleep 6; echo "Test run with 1 test in 1 suite passed after 6.001 seconds." ;;
                stuck) echo "Test run started."; for n in 1 2 3; do /bin/sleep 4; echo "Test line $n"; done
                    trap '' TERM; /bin/sleep 30 & echo "$$ $!" > "$(dirname "$STANDIN_LOG")/swift-pids"; wait
                    echo "Test run with 1 test in 1 suite passed after 42.001 seconds." ;;
                ends-when-sampled) echo "Test run started."
                    for _ in $(seq 200); do [ -f "$(dirname "$STANDIN_LOG")/sampled" ] && break; /bin/sleep 0.1; done
                    echo "Test run with 1 test in 1 suite passed after 2.001 seconds." ;;
                slow-build) echo "Compiling MacMoshKit"; /bin/sleep 7; echo "Test run started."; echo "Test run with 1 test in 1 suite passed after 0.001 seconds." ;;
                none) echo "warning: No matching test cases were run" >&2 ;;
                zero) echo "Test run with 0 tests in 0 suites passed after 0.001 seconds." ;;
                failed) echo "Test run with 2320 tests failed after 3323.425 seconds with 6 issues."; exit 1 ;;
                *) echo "stand-in swift: STANDIN_SWIFT is not set" >&2; exit 98 ;;
            esac

            """#

        /// A stand-in `sample`, for the tests that read the samples: `/usr/bin/sample` may refuse a platform binary such as
        /// `/bin/sleep`, and then no sample is printed to be counted. It marks the harness folder `sampled`, writes its call
        /// to the file after `-file`, and returns at once, or after `STANDIN_SAMPLE_SECONDS`, as `sample <pid> 2` would.
        static let sample = #"""
            #!/bin/bash
            : > "$(dirname "$STANDIN_LOG")/sampled"
            echo "stand-in sample: $*" > "$4"
            /bin/sleep "${STANDIN_SAMPLE_SECONDS:-0}"

            """#

        func harness(sample: Bool = false) throws -> ReleaseHarness {
            let h = try ReleaseHarness(scripts: ["test-target.sh"], standInBuild: false)
            try ReleaseHarness.write(Self.swift, to: h.root.appendingPathComponent("stubs/swift"), executable: true)
            if sample { try ReleaseHarness.write(Self.sample, to: h.root.appendingPathComponent("stubs/sample"), executable: true) }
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

        /// Output that stops for `MACMOSH_QUIET_SECONDS` gets one round of samples of the run's processes, printed as soon
        /// as it is taken and not again after the run, and the run still passes (issues #426 and #452). A quiet stretch
        /// shorter than `MACMOSH_STUCK_SECONDS` does not stop the run. `quiet` is six seconds without a line, timed by the
        /// real sleep, not the harness's stand-in.
        @Test func aQuietRunIsSampledOnceAndPrintedAtOnce() throws {
            let h = try harness(sample: true); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh",
                            environment: ["STANDIN_SWIFT": "quiet", "MACMOSH_QUIET_SECONDS": "1", "MACMOSH_STUCK_SECONDS": "8"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.contains("test-target.sh: the output went quiet (issue #426): the log of MacMoshKitTests did not grow for 1 seconds (round 1,"))
            #expect(out.stdout.components(separatedBy: "went quiet").count == 2)
            // Each sample once, under its own heading, and none printed again after the run.
            let reports = out.stdout.split(separator: "\n").filter { $0.hasPrefix("----- ") }
            #expect(!reports.isEmpty && Set(reports).count == reports.count, "\(reports)")
            #expect(reports.allSatisfy { $0.range(of: #"^----- round-1-[0-9]+\.sample\.txt$"#, options: .regularExpression) != nil }, "\(reports)")
            #expect(out.stdout.components(separatedBy: "stand-in sample: ").count == reports.count + 1, "\(out.stdout)")
            #expect(out.stdout.range(of: #"stand-in sample: [0-9]+ 2 -file \S+/round-1-[0-9]+\.sample\.txt"#, options: .regularExpression) != nil)
            #expect(!out.stdout.contains("stopping the run"))
            // Each process line gives its number, its parent, its group, its state, its command and its threads.
            let sleep = out.stdout.split(separator: "\n").first { $0.contains("/bin/sleep 6") }.map(String.init) ?? ""
            #expect(sleep.range(of: #"^ *[0-9]+ +[0-9]+ +[0-9]+ +\S+ +/bin/sleep 6 \(threads: 1\)$"#, options: .regularExpression) != nil, "\(sleep)")
            // The round comes while the run is quiet, before its summary line.
            let summary = out.stdout.range(of: "Test run with 1 test")
            let quiet = out.stdout.range(of: "went quiet")
            let process = out.stdout.range(of: "/bin/sleep 6 (threads:")
            #expect(summary != nil && quiet != nil && process != nil
                    && quiet!.lowerBound < summary!.lowerBound && process!.lowerBound < summary!.lowerBound, "\(out.stdout)") }

        /// A run whose log stands still for `MACMOSH_STUCK_SECONDS` after "Test run started" gets one more round, printed,
        /// though the phase's three rounds were used before it, and is stopped: every process of the run
        /// ends, though `stuck` ignores SIGTERM, and the script fails (issue #452).
        @Test func aStuckRunIsSampledAndStopped() throws {
            let h = try harness(sample: true); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh",
                            environment: ["STANDIN_SWIFT": "stuck", "MACMOSH_QUIET_SECONDS": "1", "MACMOSH_STUCK_SECONDS": "5"])
            #expect(out.exitCode == 1, "\(out.stdout)")
            #expect(!out.stdout.contains("Test run with"))
            // The phase's three rounds at one quiet second (a busy Mac can move the third into the stuck stretch), then
            // round 4 when the run sticks, then the stop.
            for taken in 1...3 { #expect(out.stdout.contains("did not grow for 1 seconds (round \(taken),"), "\(out.stdout)") }
            let round = out.stdout.range(of: "test-target.sh: the output went quiet (issue #426): the log of MacMoshKitTests did not grow for 5 seconds (round 4,")
            let stopping = out.stdout.range(of: "test-target.sh: stopping the run of MacMoshKitTests: its log did not grow for 5 seconds after the tests started.")
            #expect(round != nil && stopping != nil && round!.lowerBound < stopping!.lowerBound, "\(out.stdout)")
            #expect(out.stdout.contains("/bin/sleep 30 (threads: 1)"))
            #expect(out.stdout.components(separatedBy: "went quiet").count == 5)
            #expect(out.stdout.range(of: #"----- round-4-[0-9]+\.sample\.txt"#, options: .regularExpression) != nil)
            #expect(out.stderr.contains("test-target.sh: FAILED: the tests of MacMoshKitTests were stopped after 5 quiet seconds."), "\(out.stderr)")
            // Both stand-in processes are gone; an ended process can take a moment to be reaped, so the wait has a limit.
            let pids = ((try? String(contentsOf: h.root.appendingPathComponent("swift-pids"), encoding: .utf8)) ?? "")
                .split(whereSeparator: \.isWhitespace).compactMap { pid_t($0) }
            #expect(pids.count == 2)
            try? waitFor(seconds: 5) { !pids.contains { kill($0, 0) == 0 } }
            for pid in pids {
                #expect(kill(pid, 0) == -1 && errno == ESRCH, "process \(pid) is still there")
                if kill(pid, 0) == 0 { kill(pid, SIGKILL) } } }

        /// The build before "Test run started" is never stopped, however long its log stands still (issue #452).
        @Test func theBuildIsNeverStopped() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh",
                            environment: ["STANDIN_SWIFT": "slow-build", "MACMOSH_QUIET_SECONDS": "100", "MACMOSH_STUCK_SECONDS": "1"])
            #expect(out.exitCode == 0, "\(out.stdout)\(out.stderr)")
            #expect(out.stdout.contains("Test run with 1 test"))
            #expect(!out.stdout.contains("stopping the run"))
            #expect(!out.stderr.contains("FAILED")) }

        /// A run that ends by itself while the stop round is being taken is not stopped, and keeps its own exit status
        /// (issue #452).
        @Test func aRunThatEndsDuringTheStopRoundIsNotStopped() throws {
            let h = try harness(sample: true); defer { h.cleanUp() }
            let out = h.run(["MacMoshKitTests"], script: "test-target.sh",
                            environment: ["STANDIN_SWIFT": "ends-when-sampled", "STANDIN_SAMPLE_SECONDS": "2",
                                          "MACMOSH_QUIET_SECONDS": "100", "MACMOSH_STUCK_SECONDS": "1"])
            #expect(out.exitCode == 0, "\(out.stdout)\(out.stderr)")
            #expect(out.stdout.contains("(round 1,"), "\(out.stdout)")
            #expect(out.stdout.contains("Test run with 1 test"))
            #expect(!out.stdout.contains("stopping the run"))
            #expect(!out.stderr.contains("FAILED")) }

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
