import Foundation
import Testing

private let usage = "usage: scripts/sign-app.sh --app <MacMosh.app> --entitlements <file> (--adhoc | --identity <name or SHA-1> [--keychain <file>])\n"
private let app = "dist/x/MacMosh.app"
private let entitlements = "App/MacMosh.entitlements"
private let hash = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"

/// A harness with only sign-app.sh and a two-program app tree in dist/x.
private func harness() throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: ["sign-app.sh"], standInBuild: false)
    let contents = h.repo.appendingPathComponent(app + "/Contents")
    for (folder, file) in [("Helpers", "macmosh"), ("MacOS", "MacMosh")] {
        try FileManager.default.createDirectory(at: contents.appendingPathComponent(folder), withIntermediateDirectories: true)
        try "stand-in\n".write(to: contents.appendingPathComponent("\(folder)/\(file)"), atomically: true, encoding: .utf8)
    }
    return h
}

/// Every stand-in call but git's.
private func steps(_ h: ReleaseHarness) -> [String] { h.calls.filter { !$0.hasPrefix("git ") } }

extension HostScriptTests {
    /// scripts/sign-app.sh, build-app.sh's signing on its own (issue #36): the command first, then the app.
    @Suite struct ReleaseSignAppTests {
        @Test func signsAdHocHelperFirst() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", app, "--entitlements", entitlements, "--adhoc"], script: "sign-app.sh")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(steps(h) == ["codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - dist/x/MacMosh.app/Contents/Helpers/macmosh",
                                 "codesign --force --options runtime --entitlements App/MacMosh.entitlements --sign - dist/x/MacMosh.app"])
            #expect(out.stdout == "sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app (ad hoc)\n") }

        @Test func signsWithAHashFromOneKeychain() throws {
            let h = try harness(); defer { h.cleanUp() }
            let keychain = h.runnerTemp.appendingPathComponent("k.keychain-db").path
            FileManager.default.createFile(atPath: keychain, contents: Data())
            let out = h.run(["--app", app, "--entitlements", entitlements, "--identity", hash, "--keychain", keychain], script: "sign-app.sh")
            #expect(out.exitCode == 0, "\(out.stderr)")
            let part = "--timestamp --entitlements App/MacMosh.entitlements --keychain \(keychain) --sign \(hash)"
            #expect(steps(h) == ["codesign --force --options runtime \(part) dist/x/MacMosh.app/Contents/Helpers/macmosh",
                                 "codesign --force --options runtime \(part) dist/x/MacMosh.app"])
            #expect(out.stdout == "sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app (Developer ID)\n") }

        @Test func neverPrintsTheIdentity() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", app, "--entitlements", entitlements, "--identity", "Stand-in Signer (TEAM000000)"], script: "sign-app.sh")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(!(out.stdout + out.stderr).contains("Stand-in Signer"))
            #expect(steps(h).count == 2 && steps(h).allSatisfy { $0.contains("--timestamp --entitlements App/MacMosh.entitlements --sign Stand-in Signer (TEAM000000) ") }) }

        @Test(arguments: [
            [String](),
            ["--app", app, "--adhoc"],
            ["--entitlements", entitlements, "--adhoc"],
            ["--app", app, "--entitlements", entitlements],
            ["--app", app, "--entitlements", entitlements, "--adhoc", "--identity", hash],
            ["--app", app, "--entitlements", entitlements, "--adhoc", "--keychain", "k"],
            ["--app"],
            ["--app", "", "--entitlements", entitlements, "--adhoc"],
            ["--app", app, "--entitlements", entitlements, "--identity"],
            ["--app", app, "--entitlements", entitlements, "--adhoc", "--verbose"],
            ["--app", app, "--entitlements", entitlements, "--adhoc", "extra"]])
        func refusesAWrongShape(_ arguments: [String]) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: "sign-app.sh")
            #expect(out.exitCode == 2 && out.stderr == usage, "\(arguments): \(out.stderr)")
            #expect(steps(h).isEmpty) }

        @Test(arguments: [
            (["--app", "dist/none/MacMosh.app", "--entitlements", entitlements, "--adhoc"], "dist/none/MacMosh.app has no Contents/Helpers/macmosh."),
            (["--app", app, "--entitlements", "App/missing.entitlements", "--adhoc"], "App/missing.entitlements does not exist."),
            (["--app", app, "--entitlements", entitlements, "--identity", hash, "--keychain", "missing.keychain-db"], "the keychain missing.keychain-db does not exist."),
            (["--app", app, "--entitlements", entitlements, "--identity", "Stand-in Signer (TEAM000000)", "--keychain", entitlements],
             "with --keychain the identity is the certificate's SHA-1 (40 hexadecimal digits).")])
        func refuses(_ arguments: [String], _ sentence: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: "sign-app.sh")
            #expect(out.exitCode == 1 && out.stderr == "sign-app.sh: FAILED: " + sentence + "\n", "\(out.stderr)")
            #expect(steps(h).isEmpty) }

        /// A codesign that fails ends in one FAILED line, and the app is not signed after a command that was not.
        @Test func aFailedCodesignEndsInOneLine() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", app, "--entitlements", entitlements, "--identity", "Other Signer (TEAM111111)"], script: "sign-app.sh")
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(out.stderr == "sign-app.sh: FAILED: codesign could not sign Contents/Helpers/macmosh (exit 97, 0 line(s) of output not shown: they can name the certificate).\n", "\(out.stderr)")
            #expect(steps(h).count == 1) }

        /// With a certificate, nothing codesign writes is printed (issue #264): its words about two certificates with one
        /// name hold the owner's name and team. Only the phrase `ambiguous (matches` and the exit status are, and the app is
        /// not signed after the command was refused.
        @Test func neverPrintsWhatCodesignSaysOfAnAmbiguousIdentity() throws {
            let h = try harness(); defer { h.cleanUp() }
            let keychain = h.runnerTemp.appendingPathComponent("k.keychain-db").path
            FileManager.default.createFile(atPath: keychain, contents: Data())
            let said = h.standIn("codesign", ["--force", "--timestamp", "--keychain", keychain, "--sign", hash, "\(app)/Contents/Helpers/macmosh"],
                                 fault: "app-sign-ambiguous")
            #expect(said.exitCode == 1 && said.stderr.contains("Alex Example (EXAMPLE123)") && said.stderr.contains("\""), "\(said.stderr)")
            let before = steps(h).count
            let out = h.run(["--app", app, "--entitlements", entitlements, "--identity", hash, "--keychain", keychain], script: "sign-app.sh",
                            fault: "app-sign-ambiguous")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "sign-app.sh: codesign said: ambiguous (matches\n"
                    + "sign-app.sh: FAILED: codesign could not sign Contents/Helpers/macmosh (exit 1, 1 line(s) of output not shown: they can name the certificate).\n", "\(out.stderr)")
            #expect(out.stdout.isEmpty, "\(out.stdout)")
            let all = out.stdout + out.stderr
            for forbidden in ["Alex Example", "EXAMPLE123", "\"", hash, hash.lowercased(), keychain] {
                #expect(!all.contains(forbidden), "\(forbidden): \(all)")
            }
            #expect(steps(h).count == before + 1, "\(steps(h))") }

        /// On success nothing codesign writes is printed either, with a hash and a keychain or with a name: the one line only.
        @Test func printsOnlyItsOwnLineWhenCodesignSaysSomething() throws {
            let h = try harness(); defer { h.cleanUp() }
            let keychain = h.runnerTemp.appendingPathComponent("k.keychain-db").path
            FileManager.default.createFile(atPath: keychain, contents: Data())
            let said = h.standIn("codesign", ["--force", "--timestamp", "--keychain", keychain, "--sign", hash, app], fault: "app-sign-says")
            #expect(said.exitCode == 0 && said.stderr.contains("Using identity \"\(ReleaseHarness.sampleCertificateName)\""), "\(said.stderr)")
            for identity in [["--identity", hash, "--keychain", keychain], ["--identity", "Stand-in Signer (TEAM000000)"]] {
                let out = h.run(["--app", app, "--entitlements", entitlements] + identity, script: "sign-app.sh", fault: "app-sign-says")
                #expect(out.exitCode == 0, "\(out.stderr)")
                #expect(out.stdout == "sign-app.sh: signed Contents/Helpers/macmosh, then MacMosh.app (Developer ID)\n" && out.stderr.isEmpty,
                        "\(identity): \(out.stdout)\(out.stderr)")
            } }

        /// Ad hoc signing uses no certificate, so what codesign writes stays in view: it helps when a local build fails.
        @Test func adHocKeepsWhatCodesignSays() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", app, "--entitlements", entitlements, "--adhoc"], script: "sign-app.sh", fault: "app-sign-ambiguous")
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasPrefix("-: ambiguous (matches \""), "\(out.stderr)")
            #expect(out.stderr.hasSuffix("\nsign-app.sh: FAILED: codesign could not sign Contents/Helpers/macmosh; its output is above.\n"), "\(out.stderr)")
            #expect(steps(h).count == 1)
            let says = h.run(["--app", app, "--entitlements", entitlements, "--adhoc"], script: "sign-app.sh", fault: "app-sign-says")
            #expect(says.exitCode == 0 && says.stderr.contains("Using identity \""), "\(says.stderr)") }

        @Test func theBuildScriptSignsThroughSignApp() throws {
            let script = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
            let adhocCall = "scripts/sign-app.sh --app \"$app\" --entitlements \"$entitlements\" --adhoc"
            let identityCall = "scripts/sign-app.sh --app \"$app\" --entitlements \"$entitlements\" --identity \"$MACMOSH_SIGN_IDENTITY\""
            #expect(!script.contains("codesign --force"))
            for part in ["signing ad hoc.", "signing with the Developer ID certificate"] { #expect(script.contains(part), "\(part)") }
            let branch = try #require(script.range(of: "if [ \"$adhoc\" -eq 1 ]; then"))
            let adhoc = try #require(script.range(of: adhocCall))
            let otherwise = try #require(script.range(of: "\nelse\n", range: adhoc.upperBound..<script.endIndex))
            let identity = try #require(script.range(of: identityCall))
            #expect(branch.upperBound < adhoc.lowerBound && adhoc.upperBound < otherwise.lowerBound && otherwise.upperBound < identity.lowerBound) }
    }
}
