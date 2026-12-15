import Foundation
import Testing

extension HostScriptTests {
    /// The stages of `scripts/check.sh` (issue #274): each stage can run alone, the stages run in one fixed order, and
    /// with no argument the script runs everything, as before, with lint before the build.
    @Suite struct CheckScriptTests {
        /// The stages the script runs when it is given none.
        static let everything = ["rules", "lint", "build", "kit", "host"]

        /// A copy of `check.sh` in a throwaway checkout. `swift`, `swiftc` and `shellcheck` are stand-ins on `PATH`,
        /// and the scripts it calls are stand-ins beside it; each writes its call to the log and does nothing else.
        func harness() throws -> ReleaseHarness {
            let h = try ReleaseHarness(scripts: ["check.sh"], standInBuild: false)
            for tool in ["swift", "swiftc", "shellcheck"] {
                try ReleaseHarness.write("#!/bin/bash\necho \"\(tool) $*\" >> \"$STANDIN_LOG\"\n",
                                         to: h.root.appendingPathComponent("stubs/\(tool)"), executable: true) }
            for script in ["test-target.sh", "embed-host-script.sh", "embed-dot-art.sh"] {
                try ReleaseHarness.write("#!/bin/bash\necho \"scripts/\(script) $*\" >> \"$STANDIN_LOG\"\n",
                                         to: h.repo.appendingPathComponent("scripts/\(script)"), executable: true) }
            // A Tests folder for the rule about real folders to read, and a host script for lint to find.
            for folder in ["Tests", "host"] {
                try FileManager.default.createDirectory(at: h.repo.appendingPathComponent(folder), withIntermediateDirectories: true) }
            try ReleaseHarness.write("// A stand-in test file.\n", to: h.repo.appendingPathComponent("Tests/StandIn.swift"), executable: false)
            try ReleaseHarness.write("#!/bin/bash\n", to: h.repo.appendingPathComponent("host/macmosh-host"), executable: true)
            return h
        }

        /// Runs the script with these arguments, and returns what it printed and the calls of this run alone.
        func check(_ h: ReleaseHarness, _ arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String, calls: [String]) {
            let before = h.calls.count
            let out = h.run(arguments, script: "check.sh")
            return (out.exitCode, out.stdout, out.stderr, Array(h.calls.dropFirst(before)))
        }

        /// One harness serves every case: making one takes a few seconds.
        @Test func theStagesRunInOneOrderAndEverythingRunsThemAll() throws {
            let h = try harness(); defer { h.cleanUp() }
            var alone: [String: [String]] = [:]
            for stage in Self.everything + ["host-release", "host-other"] {
                let out = check(h, [stage])
                #expect(out.exitCode == 0, "\(stage): \(out.stderr)")
                #expect(!out.calls.isEmpty, "\(stage)")
                alone[stage] = out.calls }
            #expect(alone["rules"] == ["scripts/embed-host-script.sh --check", "scripts/embed-dot-art.sh --check",
                                       "swiftc -typecheck scripts/draw-icon/main.swift Sources/MacMoshKit/Look/IconArt.swift",
                                       "swiftc -typecheck scripts/disk-image/draw-background.swift"])
            #expect(alone["lint"]?.allSatisfy { $0.hasPrefix("shellcheck ") } == true)
            #expect(alone["lint"]?.contains("shellcheck host/macmosh-host") == true)
            #expect(alone["lint"]?.contains("shellcheck scripts/test-target.sh") == true)
            #expect(alone["build"] == ["swift build"])
            #expect(alone["kit"] == ["scripts/test-target.sh MacMoshKitTests"])
            #expect(alone["host"] == ["scripts/test-target.sh MacMoshHostTests"])
            #expect(alone["host-release"] == ["scripts/test-target.sh MacMoshHostTests release"])
            #expect(alone["host-other"] == ["scripts/test-target.sh MacMoshHostTests other"])

            // With no argument: every stage of `everything`, in order, so lint comes before the build.
            let all = check(h, [])
            #expect(all.exitCode == 0, "\(all.stderr)")
            #expect(all.calls == Self.everything.flatMap { alone[$0] ?? [] })
            if let build = all.calls.firstIndex(of: "swift build"), let lint = all.calls.lastIndex(where: { $0.hasPrefix("shellcheck ") }) {
                #expect(lint < build)
            } else { Issue.record("no build or no lint in \(all.calls)") }
            #expect(all.stdout.hasSuffix("check.sh: all checks passed\n"))

            // Given out of order, or twice, the stages run once each, in the fixed order.
            for (arguments, stages) in [(["host-other", "kit", "build"], ["build", "kit", "host-other"]),
                                        (["lint", "rules"], ["rules", "lint"]),
                                        (["host-other", "host-release"], ["host-release", "host-other"]),
                                        (["kit", "kit"], ["kit"]),
                                        (["build", "kit", "build", "kit"], ["build", "kit"])] {
                let out = check(h, arguments)
                #expect(out.exitCode == 0, "\(arguments): \(out.stderr)")
                #expect(out.calls == stages.flatMap { alone[$0] ?? [] }, "\(arguments)") } }

        /// `host` runs the release suites too, so it is never given with a part, and a stage the script does not know
        /// is refused. Either way nothing runs.
        @Test func aWrongStageRunsNothing() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [["host", "host-release"], ["host-other", "host"], ["host", "host-release", "host-other"],
                              ["kit", "host", "host-other"]] {
                let out = check(h, arguments)
                #expect(out.exitCode == 64, "\(arguments)")
                #expect(out.calls.isEmpty && out.stdout.isEmpty, "\(arguments)")
                #expect(out.stderr.contains("check.sh: host runs every host test"), "\(arguments)") }
            for arguments in [["lints"], ["rules", "all"], [""], ["--help"], ["host-"], ["Host"], ["kit", "host release"]] {
                let out = check(h, arguments)
                #expect(out.exitCode == 64, "\(arguments)")
                #expect(out.calls.isEmpty && out.stdout.isEmpty, "\(arguments)")
                #expect(out.stderr.contains("check.sh: usage: scripts/check.sh [stage ...]"), "\(arguments)") }
            #expect(h.calls.isEmpty) }
    }
}
