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

        /// The inherited values are handed to the harness, not set with `setenv`: that would change the environment of
        /// every other test running in the same process (issue #274).
        @Test func theHarnessDropsTheInheritedAppleValues() throws {
            let inherited = ProcessInfo.processInfo.environment.merging(
                ["APPLE_TEAM_ID": "INHERITED", "GH_TOKEN": "INHERITED"]) { _, new in new }
            let h = try ReleaseHarness(inherited: inherited); defer { h.cleanUp() }
            try ReleaseHarness.write("#!/bin/bash\nenv\n", to: h.repo.appendingPathComponent("scripts/print-env.sh"), executable: true)
            let out = h.run([], script: "print-env.sh")
            #expect(out.exitCode == 0)
            #expect(!out.stdout.contains("INHERITED"))
            #expect(out.stdout.contains("RUNNER_TEMP=\(h.root.path)/runner-temp\n")) }

        /// A name outside the dropped prefixes comes through, so the harness reads the values it is handed.
        @Test func theHarnessKeepsTheOtherInheritedValues() throws {
            let inherited = ProcessInfo.processInfo.environment.merging(["HARNESS_INHERITED": "kept"]) { _, new in new }
            let h = try ReleaseHarness(inherited: inherited); defer { h.cleanUp() }
            try ReleaseHarness.write("#!/bin/bash\nenv\n", to: h.repo.appendingPathComponent("scripts/print-env.sh"), executable: true)
            let out = h.run([], script: "print-env.sh")
            #expect(out.exitCode == 0)
            #expect(out.stdout.contains("\nHARNESS_INHERITED=kept\n") || out.stdout.hasPrefix("HARNESS_INHERITED=kept\n")) }

        @Test func theStandInSignsOnlyMadeUpIdentities() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            #expect(h.standIn("codesign", ["--force", "--sign", "Other (X)", "x"]).exitCode == 97)
            #expect(h.standIn("codesign", ["--force", "--sign", "-", "x"]).exitCode == 0)
            #expect(h.standIn("codesign", ["--force", "--sign", "ABCDEF0123456789ABCDEF0123456789ABCDEF01", "x"]).exitCode == 0) }

        /// As the real codesign (macOS 27, and trial 2's Sign job on macOS 15): the prefix comes only after "=". After a
        /// space it is a second path, which does not exist, so the call fails and writes nothing. Certificate 0 is the
        /// leaf; only the leaf has the imported certificate's hash.
        @Test func theStandInCodesignTakesThePrefixOnlyAfterAnEqualsSign() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/x/MacMosh.app"), withIntermediateDirectories: true)
            let spaced = h.standIn("codesign", ["--display", "--extract-certificates", "dist/x/c-", "dist/x/MacMosh.app"])
            #expect(spaced.exitCode == 1 && spaced.stderr.contains("dist/x/c-: No such file or directory"), "\(spaced.stderr)")
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/x/c-0").path))
            let joined = h.standIn("codesign", ["--display", "--extract-certificates=dist/x/c-", "dist/x/MacMosh.app"])
            #expect(joined.exitCode == 0, "\(joined.stderr)")
            let leaf = h.standIn("openssl", ["x509", "-inform", "DER", "-in", "dist/x/c-0", "-noout", "-fingerprint", "-sha1"])
            let ca = h.standIn("openssl", ["x509", "-inform", "DER", "-in", "dist/x/c-1", "-noout", "-fingerprint", "-sha1"])
            #expect(leaf.stdout == "sha1 Fingerprint=AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89:AB:CD:EF:01\n")
            #expect(ca.exitCode == 0 && ca.stdout != leaf.stdout)
            try "not DER\n".write(to: h.repo.appendingPathComponent("dist/x/text"), atomically: true, encoding: .utf8)
            #expect(h.standIn("openssl", ["x509", "-inform", "DER", "-in", "dist/x/text", "-noout", "-fingerprint", "-sha1"]).exitCode == 1) }

        /// Several faults at once, each found as a word of STANDIN_FAULT.
        @Test func theStandInsReadEveryFaultWord() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            #expect(h.standIn("spctl", ["--status"], fault: "intel gatekeeper-off").stdout == "assessments disabled\n")
            #expect(h.standIn("lipo", ["-archs", "a/Contents/MacOS/MacMosh"], fault: "gatekeeper-off intel").stdout == "x86_64 arm64\n")
            #expect(h.standIn("spctl", ["--status"], fault: "gatekeeper-offx").stdout == "assessments enabled\n") }
    }
}
