import CryptoKit
import Foundation
import Testing

private let usage = """
    usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]
           scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team] [--identity-sha1-file <file>] [--check <name>]
           scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>
           scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>

    """
private let checks = "release-checks.sh"
private let app = "dist/c/MacMosh.app"

/// A harness with release-checks.sh and the stand-in build, and the stand-in app built into dist/c with `fault`.
private func harness(_ fault: String? = nil) throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: [checks])
    let out = h.run(["--into", "dist/c"], script: "build-app.sh", fault: fault)
    #expect(out.exitCode == 0, "\(out.stderr)")
    return h
}

/// Every stand-in call but git's and the build's.
private func steps(_ h: ReleaseHarness) -> [String] {
    h.calls.filter { !$0.hasPrefix("git ") && !$0.hasPrefix("build-app.sh ") }
}

private func lastLine(_ text: String) -> String? { text.split(separator: "\n").last.map(String.init) }

/// The signed checks in their order, and the stand-in calls each makes.
private let signedOrder = ["signature", "entitlements", "runtime", "timestamp", "arm64", "build-paths", "sample-menu", "version", "identity", "team"]
private let command = "\(app)/Contents/Helpers/macmosh"
private let signedCalls: [String: [String]] = [
    "signature": ["codesign --verify --deep --strict --verbose=2 \(app)"],
    "entitlements": ["codesign --display --entitlements - --xml \(app)", "codesign --display --entitlements - --xml \(command)"],
    "runtime": ["codesign --display --verbose=4 \(app)", "codesign --display --verbose=4 \(command)"],
    "timestamp": ["codesign --display --verbose=4 \(app)", "codesign --display --verbose=4 \(command)"],
    "arm64": ["lipo -archs \(app)/Contents/MacOS/MacMosh", "lipo -archs \(command)"],
    "build-paths": [], "sample-menu": [], "version": [],
    "identity": ["codesign --display --extract-certificates=dist/c/checks/certificate-app- \(app)",
                 "openssl x509 -inform DER -in dist/c/checks/certificate-app-0 -noout -fingerprint -sha1",
                 "codesign --display --extract-certificates=dist/c/checks/certificate-command- \(command)",
                 "openssl x509 -inform DER -in dist/c/checks/certificate-command-0 -noout -fingerprint -sha1"],
    "team": ["codesign --display --verbose=4 \(app)", "codesign --display --verbose=4 \(command)"],
]

/// The codesign, openssl and lipo calls.
private func signedSteps(_ h: ReleaseHarness) -> [String] {
    h.calls.filter { $0.hasPrefix("codesign ") || $0.hasPrefix("openssl ") || $0.hasPrefix("lipo ") }
}

/// `signed` with --team, the hash file (holding `hash`) and APPLE_TEAM_ID=TEAM000000, unless `environment` says else.
private func runSigned(_ h: ReleaseHarness, fault: String? = nil, check: String? = nil, hash: String = "ABCDEF0123456789ABCDEF0123456789ABCDEF01",
                       environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    let file = h.runnerTemp.appendingPathComponent("id.sha1")
    try? (hash + "\n").write(to: file, atomically: true, encoding: .utf8)
    var env: [String: String?] = ["APPLE_TEAM_ID": "TEAM000000"]
    for (name, value) in environment { env[name] = value }
    return h.run(["signed", "--app", app, "--version", "0.1.0", "--out", "dist/c/checks", "--team", "--identity-sha1-file", file.path]
                 + (check.map { ["--check", $0] } ?? []), script: checks, fault: fault, environment: env)
}

extension HostScriptTests {
    /// scripts/release-checks.sh (issue #36): the checks of each release stage, one at a time.
    @Suite struct ReleaseChecksTests {
        @Test func builtPassesAReleaseBuild() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: Contents/MacOS/MacMosh records sdk 15.5\n"
                    + "release-checks.sh: Contents/Helpers/macmosh records sdk 15.5\n"
                    + "release-checks.sh: built: arm64 only, no build paths, no sample menu, version 0.1.0, sdk 15.5\n")
            #expect(steps(h) == ["lipo -archs \(app)/Contents/MacOS/MacMosh", "lipo -archs \(app)/Contents/Helpers/macmosh",
                                 "otool -l \(app)/Contents/MacOS/MacMosh", "otool -l \(app)/Contents/Helpers/macmosh"]) }

        @Test(arguments: [
            ("intel", "Contents/MacOS/MacMosh is built for x86_64 arm64; the first release is for Apple silicon (arm64) only."),
            ("home-path", "Contents/Helpers/macmosh contains a folder path from the Mac that built it (the text /Users/)."),
            ("sample-menu", "Contents/MacOS/MacMosh contains MACMOSH_SAMPLE_MENU, so it is not a release build."),
            ("wrong-version", "MacMosh.app says version 0.0.9, not 0.1.0."),
            ("sdk-26", "Contents/MacOS/MacMosh records sdk 26.5, not 15.5; a change of the release's SDK is a decision (issue #203)."),
            ("no-build-version", "could not read the SDK version Contents/MacOS/MacMosh records (otool -l, LC_BUILD_VERSION).")])
        func builtStopsOnEachCheck(_ fault: String, _ sentence: String) throws {
            let h = try harness(fault); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5"], script: checks, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)") }

        @Test func builtRecordsTheSdkWithoutStoppingWhenAsked() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "record"], script: checks, fault: "sdk-26")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.contains("release-checks.sh: Contents/MacOS/MacMosh records sdk 26.5\n"))
            #expect(out.stdout.hasSuffix("release-checks.sh: built: arm64 only, no build paths, no sample menu, version 0.1.0, sdk recorded, not checked\n")) }

        /// Issue #203, decided on 28 November 2026: a major version alone passes for any minor of it, so a point
        /// update of the runner's Xcode does not stop a release (here 26.5 and 26.0).
        @Test func builtAcceptsAnyMinorOfAMajorVersion() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "26"], script: checks, fault: "sdk-26-both")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: Contents/MacOS/MacMosh records sdk 26.5\n"
                    + "release-checks.sh: Contents/Helpers/macmosh records sdk 26.0\n"
                    + "release-checks.sh: built: arm64 only, no build paths, no sample menu, version 0.1.0, sdk 26.x\n") }

        /// A major version alone fails for another major (15.x, 27.x, or a 2 that only starts 26), and each program
        /// is checked; an exact version stays exact.
        @Test(arguments: [
            ("26", nil, "Contents/MacOS/MacMosh records sdk 15.5, not 26.x; a change of the release's SDK is a decision (issue #203)."),
            ("26", "sdk-27", "Contents/MacOS/MacMosh records sdk 27.0, not 26.x; a change of the release's SDK is a decision (issue #203)."),
            ("26", "sdk-26", "Contents/Helpers/macmosh records sdk 15.5, not 26.x; a change of the release's SDK is a decision (issue #203)."),
            ("2", "sdk-26-both", "Contents/MacOS/MacMosh records sdk 26.5, not 2.x; a change of the release's SDK is a decision (issue #203)."),
            ("26.5", "sdk-26-both", "Contents/Helpers/macmosh records sdk 26.0, not 26.5; a change of the release's SDK is a decision (issue #203).")]
            as [(String, String?, String)])
        func builtStopsOnAnotherSdk(_ sdk: String, _ fault: String?, _ sentence: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", sdk], script: checks, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)") }

        @Test func builtRunsOneCheckWhenAsked() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5", "--check", "sdk"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "release-checks.sh: built: sdk passed")
            #expect(steps(h) == ["otool -l \(app)/Contents/MacOS/MacMosh", "otool -l \(app)/Contents/Helpers/macmosh"]) }

        // MARK: signed

        @Test func signedRunsEveryCheckInOrder() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = runSigned(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "release-checks.sh: signed: signature, entitlements, hardened runtime, timestamp, arm64 only, no build paths, no sample menu, version 0.1.0, identity, team")
            #expect(signedSteps(h) == signedOrder.flatMap { signedCalls[$0]! }) }

        @Test(arguments: [
            ("verify-fails", "the signature of dist/c/MacMosh.app did not verify (codesign --verify --deep --strict)."),
            ("extra-entitlement", "the entitlements on MacMosh.app are not exactly those of App/MacMosh.entitlements."),
            ("no-runtime", "MacMosh.app does not have the hardened runtime switched on."),
            ("no-timestamp", "MacMosh.app has no secure timestamp."),
            ("helper-no-timestamp", "Contents/Helpers/macmosh has no secure timestamp."),
            ("other-team", "the signature on MacMosh.app is not from the team in APPLE_TEAM_ID."),
            ("other-certificate", "the certificate that signed MacMosh.app is not the one import-signing.sh imported."),
            ("no-certificate", "could not read the certificate that signed MacMosh.app."),
            ("intel", "Contents/MacOS/MacMosh is built for x86_64 arm64; the first release is for Apple silicon (arm64) only."),
            ("home-path", "Contents/Helpers/macmosh contains a folder path from the Mac that built it (the text /Users/)."),
            ("sample-menu", "Contents/MacOS/MacMosh contains MACMOSH_SAMPLE_MENU, so it is not a release build."),
            ("wrong-version", "MacMosh.app says version 0.0.9, not 0.1.0.")])
        func signedStopsOnEachCheck(_ fault: String, _ sentence: String) throws {
            let h = try harness(fault); defer { h.cleanUp() }
            let out = runSigned(h, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)") }

        @Test func signedStopsWithoutATeamOrAHash() throws {
            let h = try harness(); defer { h.cleanUp() }
            let empty = runSigned(h, environment: ["APPLE_TEAM_ID": ""])
            #expect(empty.exitCode == 1 && lastLine(empty.stderr) == "release-checks.sh: FAILED: APPLE_TEAM_ID is empty, so the team cannot be checked.")
            let file = h.runnerTemp.appendingPathComponent("id.sha1")
            let wrong = runSigned(h, hash: "xyz")
            #expect(wrong.exitCode == 1
                    && lastLine(wrong.stderr) == "release-checks.sh: FAILED: \(file.path) does not hold a certificate's SHA-1 (40 hexadecimal digits).") }

        /// Review Focus 2: OpenSSL 4.1.0's, LibreSSL's and a spaced shape of the fingerprint line all read the same.
        @Test(arguments: [nil, "old-openssl", "spaced-openssl"] as [String?])
        func signedReadsEveryFingerprintShape(_ fault: String?) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = runSigned(h, fault: fault)
            #expect(out.exitCode == 0, "\(out.stderr)") }

        @Test func signedKeepsTheOwnerOffTheTerminal() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = runSigned(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(!(out.stdout + out.stderr).contains("Stand-in Signer") && !(out.stdout + out.stderr).contains("TEAM000000"))
            let signature = try String(contentsOf: h.repo.appendingPathComponent("dist/c/checks/signature-app.txt"), encoding: .utf8)
            #expect(signature.contains("Authority=Stand-in Signer (TEAM000000)")) }

        /// Each check alone, in a fresh harness with an empty --out, as each step of the Sign job starts.
        @Test(arguments: signedOrder)
        func eachCheckRunsAlone(_ name: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = runSigned(h, check: name)
            #expect(out.exitCode == 0, "\(name): \(out.stderr)")
            #expect(lastLine(out.stdout) == "release-checks.sh: signed: \(name) passed")
            #expect(signedSteps(h) == signedCalls[name]!, "\(name)") }

        // MARK: notarized and download

        @Test func notarizedAsksWhetherGatekeeperIsOnFirst() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["notarized", "--app", app, "--out", "dist/c/checks"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(h.calls.filter { $0.hasPrefix("spctl ") } == ["spctl --status", "spctl --assess --type execute -vv \(app)"])
            // Log line 5 of the approval script (plan Task 10).
            #expect(out.stdout == "release-checks.sh: notarized: Gatekeeper accepted \(app) (source=Notarized Developer ID)\n") }

        @Test(arguments: [
            ("gatekeeper-off", "Gatekeeper is off on this Mac (spctl --status: assessments disabled), so its answer would prove nothing."),
            ("gatekeeper-rejects", "Gatekeeper did not accept \(app) (source=Unnotarized Developer ID); its whole answer is in dist/c/checks/gatekeeper.txt.")])
        func notarizedStops(_ fault: String, _ sentence: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["notarized", "--app", app, "--out", "dist/c/checks"], script: checks, fault: fault)
            #expect(out.exitCode == 1 && out.stderr == "release-checks.sh: FAILED: " + sentence + "\n", "\(out.stderr)")
            if fault == "gatekeeper-off" { #expect(!h.calls.contains { $0.hasPrefix("spctl --assess") }) } }

        @Test func downloadMakesTheZipFromTheStappledAppAndChecksTheCopy() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            let before = h.calls.count
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let copy = "\(h.runnerTemp.path)/macmosh-download."
            let expected = ["ditto -c -k --norsrc --noextattr --noacl --keepParent \(app) dist/c/final/MacMosh-0.1.0.zip", "ditto -x -k dist/c/final/MacMosh-0.1.0.zip \(copy)",
                            "codesign --verify --deep --strict --verbose=2 \(copy)", "xcrun stapler validate \(copy)",
                            "spctl --assess --type execute -vv \(copy)"]
            let made = h.calls.dropFirst(before).filter { !$0.hasPrefix("git ") }
            #expect(made.count == expected.count && zip(made, expected).allSatisfy { $0.hasPrefix($1) }, "\(made)")
            let final = h.repo.appendingPathComponent("dist/c/final")
            let hex = try sha256Hex(final.appendingPathComponent("MacMosh-0.1.0.zip"))
            #expect(try String(contentsOf: final.appendingPathComponent("MacMosh-0.1.0.zip.sha256"), encoding: .utf8) == "\(hex)  MacMosh-0.1.0.zip\n")
            // Log line 6 of the approval script (plan Task 10).
            #expect(lastLine(out.stdout) == "release-checks.sh: download: the unpacked copy passed; MacMosh-0.1.0.zip SHA-256 \(hex)")
            let look = h.root.appendingPathComponent("look")
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", final.appendingPathComponent("MacMosh-0.1.0.zip").path, look.path]; try p.run(); p.waitUntilExit()
            #expect(FileManager.default.fileExists(atPath: look.appendingPathComponent("MacMosh.app/Contents/stand-in-ticket").path))
            #expect(try !FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).contains { $0.hasPrefix("macmosh-download.") })
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".Trash").path).contains { $0.hasPrefix("macmosh-download.") }) }

        /// ditto writes an AppleDouble entry ("._name", "__MACOSX/") into a zip for each extended attribute unless told
        /// not to, and macOS puts one on every new file. A plain unzip turns such an entry into a file inside the
        /// app, and the app's signature no longer verifies (shown on a real build on 30 November 2026). So the zip
        /// people download holds none, even when a file in the app carries an attribute.
        @Test func downloadZipHoldsNoAppleDoubleEntries() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            let bundle = h.repo.appendingPathComponent(app)
            let files = try #require(FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: [.isRegularFileKey]))
            var marked = 0
            for case let url as URL in files where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                let mark = Process(); mark.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                mark.arguments = ["-w", "com.example.macmosh-test", "1", url.path]; try mark.run(); mark.waitUntilExit()
                if mark.terminationStatus == 0 { marked += 1 } }
            #expect(marked > 0)
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let list = Process(); list.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            list.arguments = ["-Z1", h.repo.appendingPathComponent("dist/c/final/MacMosh-0.1.0.zip").path]
            let pipe = Pipe(); list.standardOutput = pipe; try list.run()
            let names = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .split(separator: "\n").map(String.init)
            list.waitUntilExit()
            #expect(names.contains { $0.hasSuffix("MacMosh.app/") || $0.contains("MacMosh.app/") }, "\(names)")
            #expect(!names.contains { $0.hasPrefix("__MACOSX") || ($0.split(separator: "/").last?.hasPrefix("._") ?? false) }, "\(names)") }

        /// Each of the three checks of the copy: its signature, its ticket (an app never stapled has none) and
        /// Gatekeeper.
        @Test(arguments: [
            (true, "verify-fails", "did not verify"),
            (false, nil, "has no valid ticket"),
            (true, "copy-gatekeeper-rejects", "was not accepted by Gatekeeper (source=Unnotarized Developer ID)")] as [(Bool, String?, String)])
        func downloadRenamesAZipWhoseCopyFails(_ stapled: Bool, _ fault: String?, _ verdict: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            if stapled { #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0) }
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the copy unpacked from MacMosh-0.1.0.zip \(verdict), so the zip is renamed NOT-FOR-RELEASE-MacMosh-0.1.0.zip and has no checksum.",
                    "\(out.stderr)")
            let names = try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent("dist/c/final").path)
            #expect(names.contains("NOT-FOR-RELEASE-MacMosh-0.1.0.zip") && !names.contains("MacMosh-0.1.0.zip") && !names.contains { $0.hasSuffix(".sha256") }) }

        @Test func downloadSaysWhenTheZipCannotBeMade() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks, fault: "zip-fails")
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: could not make MacMosh-0.1.0.zip from \(app).", "\(out.stderr)") }

        /// An Info.plist plutil cannot read gives no version, even where plutil writes its error on stdout (the
        /// macos-15 runner, seen in CI on pull request #206): the error text is never taken for the version.
        @Test func anUnreadableInfoPlistHasNoVersion() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "not a plist\n".write(to: h.repo.appendingPathComponent("\(app)/Contents/Info.plist"), atomically: true, encoding: .utf8)
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5", "--check", "version"], script: checks,
                            fault: "plutil-errors-on-stdout")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-checks.sh: FAILED: MacMosh.app says version , not 0.1.0.\n", "\(out.stderr)") }

        @Test func refusesAMissingApp() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", "dist/none/MacMosh.app", "--version", "0.1.0", "--sdk", "15.5"], script: checks)
            #expect(out.exitCode == 1 && out.stderr == "release-checks.sh: FAILED: dist/none/MacMosh.app does not exist.\n") }

        @Test func refusesAWrongShape() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["check"], ["built", "--app", app, "--version", "0.1.0"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5", "--check", "team"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5", "--out", "x"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "26.x"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "26."],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "26.5.1"],
                              ["built", "--app", app, "--version", "0.1.0", "--sdk", "v26"],
                              ["signed", "--app", app, "--version", "0.1.0", "--out", "dist/c/checks", "--check", "identity"],
                              ["signed", "--app", app, "--version", "0.1.0", "--out", "dist/c/checks", "--check", "team"],
                              ["notarized", "--app", app], ["download", "--app", app, "--out", "x"]] {
                let out = h.run(arguments, script: checks)
                #expect(out.exitCode == 2 && out.stderr == usage, "\(arguments): \(out.stderr)") }
            #expect(steps(h).isEmpty) }
    }
}
