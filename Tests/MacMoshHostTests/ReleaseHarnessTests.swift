import Foundation
import Testing

extension HostScriptTests {
    /// The throwaway harness every release script runs in (issue #36): what it copies, what it stands in for, and
    /// what it keeps from the person's own environment.
    @Suite struct ReleaseHarnessTests {
        @Test func theHarnessStandsInForEveryToolThatReachesOut() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            for tool in ["codesign", "security", "xcrun", "spctl", "gh", "curl", "lipo", "otool", "openssl", "ditto", "git", "sleep"] {
                #expect(FileManager.default.isExecutableFile(atPath: h.root.appendingPathComponent("stubs/\(tool)").path), "\(tool)") } }

        @Test func theHarnessCopiesOnlyTheScriptsItIsGiven() throws {
            let h = try ReleaseHarness(scripts: ["release-checks.sh"], standInBuild: false); defer { h.cleanUp() }
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent("scripts").path) == ["release-checks.sh"])
            let d = try ReleaseHarness(); defer { d.cleanUp() }
            #expect(try FileManager.default.contentsOfDirectory(atPath: d.repo.appendingPathComponent("scripts").path).sorted() == ["build-app.sh", "release.sh"])
            #expect(throws: ReleaseHarnessError.self) { _ = try ReleaseHarness(scripts: ["no-such-script.sh"], standInBuild: false) } }

        @Test func theHarnessDropsTheInheritedAppleValues() throws {
            setenv("APPLE_TEAM_ID", "INHERITED", 1)
            setenv("GH_TOKEN", "INHERITED", 1)
            defer { unsetenv("APPLE_TEAM_ID"); unsetenv("GH_TOKEN") }
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            try ReleaseHarness.write("#!/bin/bash\nenv\n", to: h.repo.appendingPathComponent("scripts/print-env.sh"), executable: true)
            let out = h.run([], script: "print-env.sh")
            #expect(out.exitCode == 0)
            #expect(!out.stdout.contains("INHERITED"))
            #expect(out.stdout.contains("RUNNER_TEMP=\(h.root.path)/runner-temp\n")) }

        @Test func theStandInSignsOnlyMadeUpIdentities() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            #expect(h.standIn("codesign", ["--force", "--sign", "Other (X)", "x"]).exitCode == 97)
            #expect(h.standIn("codesign", ["--force", "--sign", "-", "x"]).exitCode == 0)
            #expect(h.standIn("codesign", ["--force", "--sign", "ABCDEF0123456789ABCDEF0123456789ABCDEF01", "x"]).exitCode == 0) }

        /// Several faults at once, each found as a word of STANDIN_FAULT.
        @Test func theStandInsReadEveryFaultWord() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            #expect(h.standIn("spctl", ["--status"], fault: "intel gatekeeper-off").stdout == "assessments disabled\n")
            #expect(h.standIn("lipo", ["-archs", "a/Contents/MacOS/MacMosh"], fault: "gatekeeper-off intel").stdout == "x86_64 arm64\n")
            #expect(h.standIn("spctl", ["--status"], fault: "gatekeeper-offx").stdout == "assessments enabled\n") }
    }
}
