import Foundation
import Testing

/// A refusal: exit 1, one `release.sh: refused: ` sentence on stderr, and nothing built, signed or sent.
private func expectRefusal(_ h: ReleaseHarness, _ arguments: [String], _ sentence: String,
                           environment: [String: String?] = [:],
                           sourceLocation: SourceLocation = #_sourceLocation) {
    let out = h.run(arguments, environment: environment)
    #expect(out.exitCode == 1, "\(arguments)", sourceLocation: sourceLocation)
    #expect(out.stderr == "release.sh: refused: " + sentence + "\n", sourceLocation: sourceLocation)
    #expect(h.calls.allSatisfy { $0.hasPrefix("git ") }, "\(h.calls)", sourceLocation: sourceLocation)
}

/// A harness with release.sh and the checks it runs (plan Task 16).
private func harness() throws -> ReleaseHarness { try ReleaseHarness(scripts: ["release.sh", "release-checks.sh"]) }

/// The build, release-checks.sh built (arm64, then the SDK each program records), release-checks.sh signed without
/// identity and team (Task 5's order), and the zip for Apple, in order.
private let checks = ["build-app.sh --into dist/rehearsal/0.1.0",
    "lipo -archs dist/rehearsal/0.1.0/MacMosh.app/Contents/MacOS/MacMosh",
    "lipo -archs dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "otool -l dist/rehearsal/0.1.0/MacMosh.app/Contents/MacOS/MacMosh",
    "otool -l dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "codesign --verify --deep --strict --verbose=2 dist/rehearsal/0.1.0/MacMosh.app",
    "codesign --display --entitlements - --xml dist/rehearsal/0.1.0/MacMosh.app",
    "codesign --display --entitlements - --xml dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "codesign --display --verbose=4 dist/rehearsal/0.1.0/MacMosh.app",
    "codesign --display --verbose=4 dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "codesign --display --verbose=4 dist/rehearsal/0.1.0/MacMosh.app",
    "codesign --display --verbose=4 dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "lipo -archs dist/rehearsal/0.1.0/MacMosh.app/Contents/MacOS/MacMosh",
    "lipo -archs dist/rehearsal/0.1.0/MacMosh.app/Contents/Helpers/macmosh",
    "ditto -c -k --keepParent dist/rehearsal/0.1.0/MacMosh.app dist/rehearsal/0.1.0/for-notary.zip"]

/// Every stand-in call but git's.
private func steps(_ h: ReleaseHarness) -> [String] { h.calls.filter { !$0.hasPrefix("git ") } }

extension HostScriptTests {
    /// scripts/release.sh --rehearsal, run as a copy in a throwaway repository with stand-ins for every outside tool
    /// (issue #36). Releases are made by the two workflows; what the full mode checked is now in the release scripts,
    /// each with its own tests (plan Task 16's carry table).
    @Suite struct ReleaseScriptTests {
        @Test func refusesAWrongShape() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["0.1.0"], ["0.1.0", "--rehearsal"], ["--rehearse", "0.1.0"], ["--rehearsal"], ["--rehearsal", "-x"],
                              ["--rehearsal", "0.1.0", "0.1.0"]] {
                let out = h.run(arguments)
                #expect(out.exitCode == 2 && out.stderr == "usage: scripts/release.sh --rehearsal <version>\n", "\(arguments)")
                #expect(steps(h).isEmpty) } }

        @Test func refusesAVersionThatIsNotTheApps() throws {
            let h = try harness(); defer { h.cleanUp() }
            expectRefusal(h, ["--rehearsal", "0.2.0"], "0.2.0 is not the app's version; Sources/MacMoshKit/MacMoshKit.swift says 0.1.0.") }

        @Test func refusesWhenTheVersionCannotBeRead() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "// no version here\n".write(to: h.repo.appendingPathComponent("Sources/MacMoshKit/MacMoshKit.swift"),
                                             atomically: true, encoding: .utf8)
            expectRefusal(h, ["--rehearsal", "0.1.0"], "could not read the app's version from Sources/MacMoshKit/MacMoshKit.swift.") }

        @Test func refusesWithoutASigningIdentity() throws {
            let h = try harness(); defer { h.cleanUp() }
            for value in [nil, ""] as [String?] {
                expectRefusal(h, ["--rehearsal", "0.1.0"], "MACMOSH_SIGN_IDENTITY is empty, and a release is never signed ad hoc.",
                              environment: ["MACMOSH_SIGN_IDENTITY": value]) } }

        @Test func refusesUncommittedChanges() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "x\n".write(to: h.repo.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
            expectRefusal(h, ["--rehearsal", "0.1.0"], "the checkout has changes that are not committed.") }

        @Test func theHarnessStandsInForEveryToolThatReachesOut() throws {
            let h = try ReleaseHarness(); defer { h.cleanUp() }
            for tool in ["codesign", "xcrun", "spctl", "gh", "security", "lipo", "ditto", "git"] {   // a forgotten one would be real
                #expect(FileManager.default.isExecutableFile(atPath: h.root.appendingPathComponent("stubs/\(tool)").path), "\(tool)") } }

        @Test func theScriptKeepsItsOwnRules() throws {
            let url = HostHarness.repoRoot().appendingPathComponent("scripts/release.sh")
            let script = try String(contentsOf: url, encoding: .utf8)
            #expect(FileManager.default.isExecutableFile(atPath: url.path) && script.hasPrefix("#!/bin/bash\n"))
            for banned in ["/usr/bin/", "STANDIN", "defaults write", "--sign", "store-credentials \"", "notarytool history"] {
                #expect(!script.contains(banned), "\(banned)") }
            #expect(script.range(of: #"(^|[\s;|&(])rm\s"#, options: .regularExpression) == nil)
            for line in script.split(separator: "\n") {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("#") || code.hasPrefix("echo ") || code.hasPrefix("printf ") { continue }
                #expect(!code.hasPrefix("git tag") && !code.hasPrefix("git push"), "\(line)")
                // Nothing that reaches Apple's notary service or GitHub, anywhere on a line of code.
                #expect(code.range(of: #"(^|[\s;|&("$])(gh|xcrun|notarytool|stapler)(\s|$|")"#, options: .regularExpression) == nil, "\(line)") }
            let check = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("scripts/check.sh"), encoding: .utf8)
            #expect(check.contains("\nshellcheck scripts/release.sh\n")) }

        /// No fetch, no tag: a rehearsal on any branch, with a tag already there, sends nothing, with or without a notary
        /// profile in the shell.
        @Test(arguments: [nil, "stand-in-profile"] as [String?])
        func aRehearsalSendsNothing(profile: String?) throws {
            let h = try harness(); defer { h.cleanUp() }
            _ = h.git(["checkout", "-q", "-b", "try"]); _ = h.git(["tag", "v0.1.0"])
            let out = h.run(["--rehearsal", "0.1.0"], environment: ["MACMOSH_NOTARY_PROFILE": profile])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.hasSuffix("release.sh: rehearsal finished. Nothing was sent to Apple's notary service, and nothing in dist/rehearsal/0.1.0 is a release.\n"))
            #expect(out.stdout.contains("release-checks.sh: built: arm64 only, no build paths, no sample menu, version 0.1.0, sdk recorded, not checked\n"))
            #expect(out.stdout.contains("release-checks.sh: signed: signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version 0.1.0\n"))
            #expect(steps(h) == checks, "\(steps(h))")
            #expect(!h.calls.contains { $0.hasPrefix("git fetch") || $0.hasPrefix("git ls-remote") || $0.hasPrefix("git tag") || $0.hasPrefix("git push") })
            let folder = h.repo.appendingPathComponent("dist/rehearsal/0.1.0")
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            for name in ["MacMosh.app", "for-notary.zip", "REHEARSAL.txt", "signature-app.txt", "signature-command.txt"] {
                #expect(names.contains(name), "\(name)") }
            #expect(!names.contains { $0.hasPrefix("MacMosh-") || $0.hasSuffix(".sha256") })
            #expect(!(out.stdout + out.stderr).contains("Stand-in Signer"))
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/release").path)) }

        @Test func aRehearsalPutsTheLastOneInTheTrash() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.run(["--rehearsal", "0.1.0"]).exitCode == 0)
            #expect(h.run(["--rehearsal", "0.1.0"]).exitCode == 0)
            let trash = try FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".Trash").path)
            #expect(trash.filter { $0.hasPrefix("rehearsal-0.1.0-") }.count == 1) }

        @Test func aRehearsalStopsWhenACheckFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            var out = h.run(["--rehearsal", "0.1.0"], fault: "home-path")
            #expect(out.exitCode == 1)
            var lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.suffix(2) == ["release-checks.sh: FAILED: Contents/Helpers/macmosh contains a folder path from the Mac that built it (the text /Users/).",
                                        "release.sh: stopped: scripts/release-checks.sh built failed; its own message is above."], "\(out.stderr)")
            #expect(!steps(h).contains { $0.hasPrefix("codesign ") || $0.hasPrefix("ditto ") })
            out = h.run(["--rehearsal", "0.1.0"], fault: "no-timestamp")
            #expect(out.exitCode == 1)
            lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.suffix(2) == ["release-checks.sh: FAILED: MacMosh.app has no secure timestamp.",
                                        "release.sh: stopped: scripts/release-checks.sh signed failed; its own message is above."], "\(out.stderr)")
            #expect(!steps(h).contains { $0.hasPrefix("ditto ") }) }

        /// Issue #203: on the owner's Mac the SDK is printed, not checked; the release's build job checks it.
        @Test func aRehearsalRecordsTheSdkWithoutStopping() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--rehearsal", "0.1.0"], fault: "sdk-26")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.contains("release-checks.sh: Contents/MacOS/MacMosh records sdk 26.5\n")) }
    }
}
