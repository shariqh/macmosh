import CryptoKit
import Foundation
import Testing

private let usage = """
    usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X|X.Y|record> [--check <name>]
           scripts/release-checks.sh signed --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--team] [--identity-sha1-file <file>] [--check <name>]
           scripts/release-checks.sh notarized --app <MacMosh.app> --out <folder>
           scripts/release-checks.sh download --app <MacMosh.app> --version <X.Y.Z> --out <folder>
           scripts/release-checks.sh image-built --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>
           scripts/release-checks.sh image-signed --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder> [--identity-sha1-file <file>] [--team]
           scripts/release-checks.sh image-notarized --image <dmg> --app <MacMosh.app> --version <X.Y.Z> --out <folder>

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

// MARK: image-built helpers

private let imageApp = "dist/app/MacMosh.app"
private let imageFile = "dist/out/MacMosh-0.1.0.dmg"
private let imageName = "MacMosh-0.1.0.dmg"
private let imageMountPrefix = "macmosh-image-mount."

/// A harness with both scripts and the made-up layout files, a stand-in app in dist/app (holding a link,
/// Contents/Resources/current -> one, when asked), and the image Task 2's script makes from it in dist/out.
/// `appVersion` gives the app a readable Info.plist that says that version (image-notarized reads it).
/// Its main program, Contents/MacOS/MacMosh, is the app's one owner-executable file (mode 0755), as the real app's are.
private func imageHarness(link: Bool = false, appVersion: String? = nil) throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: ["make-disk-image.sh", checks], standInBuild: false, diskImageLayout: true)
    let files = FileManager.default
    let contents = h.repo.appendingPathComponent("\(imageApp)/Contents")
    try files.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    try "stand-in app\n".write(to: contents.appendingPathComponent("MacOS/MacMosh"), atomically: true, encoding: .utf8)
    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: contents.appendingPathComponent("MacOS/MacMosh").path)
    if let appVersion {
        try """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>CFBundleShortVersionString</key><string>\(appVersion)</string>
            </dict></plist>

            """.write(to: contents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
    } else {
        try "stand-in plist\n".write(to: contents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
    }
    if link {
        try files.createDirectory(at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try "one\n".write(to: contents.appendingPathComponent("Resources/one"), atomically: true, encoding: .utf8)
        try files.createSymbolicLink(atPath: contents.appendingPathComponent("Resources/current").path, withDestinationPath: "one")
    }
    let made = h.run(["--app", imageApp, "--version", "0.1.0", "--out", "dist/out"], script: "make-disk-image.sh")
    #expect(made.exitCode == 0, "\(made.stderr)")
    return h
}

/// An image the test makes itself, through the stand-in `diskutil` (`makeStandInImage`), from a folder shaped like a good image's: the
/// stand-in app, the committed layout and picture, and `Applications` a link to `applications` (a folder when nil);
/// `background: false` leaves `.background` out, `otherPicture` gives `.background/background.tiff` other bytes, `extra`
/// adds one more entry at the top level, `appLinkTo` makes `MacMosh.app` a link, and `appIsAFile` a regular file.
/// Below the top level: `backgroundExtra` adds a second file to `.background`, `backgroundLinkTo` makes `.background` a
/// link to that path, `layoutLinkTo` makes `.DS_Store` a link to that path and `pictureLinkTo` makes the picture one.
/// `appFileModes` sets the mode of files of the app in the image only, by path inside the app (`Contents/MacOS/MacMosh`).
private func makeCustomImage(_ h: ReleaseHarness, applications: String? = "/Applications", background: Bool = true,
                             otherPicture: Bool = false, extra: String? = nil, appLinkTo: String? = nil,
                             appIsAFile: Bool = false, backgroundExtra: Bool = false, backgroundLinkTo: String? = nil,
                             layoutLinkTo: String? = nil, pictureLinkTo: String? = nil,
                             appFileModes: [String: Int] = [:]) throws -> String {
    let files = FileManager.default
    let folder = h.repo.appendingPathComponent("dist/custom-src")
    let layout = h.repo.appendingPathComponent("scripts/disk-image")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    if appIsAFile {
        try "not an app\n".write(to: folder.appendingPathComponent("MacMosh.app"), atomically: true, encoding: .utf8)
    } else if let appLinkTo {
        try files.createSymbolicLink(atPath: folder.appendingPathComponent("MacMosh.app").path, withDestinationPath: appLinkTo)
    } else {
        try files.copyItem(at: h.repo.appendingPathComponent(imageApp), to: folder.appendingPathComponent("MacMosh.app"))
        for (path, mode) in appFileModes {
            try files.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.appendingPathComponent("MacMosh.app/\(path)").path)
        }
    }
    if let layoutLinkTo {
        try files.createSymbolicLink(atPath: folder.appendingPathComponent(".DS_Store").path, withDestinationPath: layoutLinkTo)
    } else {
        try files.copyItem(at: layout.appendingPathComponent("layout.DS_Store"), to: folder.appendingPathComponent(".DS_Store"))
    }
    if let backgroundLinkTo {
        try files.createSymbolicLink(atPath: folder.appendingPathComponent(".background").path, withDestinationPath: backgroundLinkTo)
    } else if background {
        try files.createDirectory(at: folder.appendingPathComponent(".background"), withIntermediateDirectories: true)
        let picture = folder.appendingPathComponent(".background/background.tiff")
        if otherPicture {
            try "stand-in other picture\n".write(to: picture, atomically: true, encoding: .utf8)
        } else if let pictureLinkTo {
            try files.createSymbolicLink(atPath: picture.path, withDestinationPath: pictureLinkTo)
        } else {
            try files.copyItem(at: layout.appendingPathComponent("background.tiff"), to: picture)
        }
        if backgroundExtra {
            try "stand-in extra\n".write(to: folder.appendingPathComponent(".background/stand-in-extra"), atomically: true, encoding: .utf8)
        }
    }
    if let applications {
        try files.createSymbolicLink(atPath: folder.appendingPathComponent("Applications").path, withDestinationPath: applications)
    } else {
        try files.createDirectory(at: folder.appendingPathComponent("Applications"), withIntermediateDirectories: true)
    }
    if let extra { try files.createDirectory(at: folder.appendingPathComponent(extra), withIntermediateDirectories: true) }
    // Named for the version the stage is given, as the stage requires.
    try files.createDirectory(at: h.repo.appendingPathComponent("dist/custom"), withIntermediateDirectories: true)
    try h.makeStandInImage(from: "dist/custom-src", to: "dist/custom/\(imageName)")
    return "dist/custom/\(imageName)"
}

/// `image-built` on `image` and the stand-in app, version 0.1.0, into dist/checks.
private func runImageBuilt(_ h: ReleaseHarness, image: String = imageFile, version: String = "0.1.0", fault: String? = nil,
                           environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    h.run(["image-built", "--image", image, "--app", imageApp, "--version", version, "--out", "dist/checks"], script: checks, fault: fault,
          environment: environment)
}

/// The calls of the two disk image tools, `hdiutil` (its `verify`) and `diskutil`, from call number `since` on.
private func imageToolCalls(_ h: ReleaseHarness, since: Int) -> [String] {
    h.calls.dropFirst(since).filter { $0.hasPrefix("hdiutil ") || $0.hasPrefix("diskutil ") }
}

/// The attach image-built, image-signed and image-notarized make: read-only, hidden, at `mount` (a prefix).
private func attachLine(_ mount: String) -> String { "diskutil image attach --readOnly --nobrowse --mountPoint \(mount)" }

/// The names in the runner's temporary folder that are mount folders.
private func mountFolders(_ h: ReleaseHarness) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix(imageMountPrefix) }
}

private func trashed(_ h: ReleaseHarness) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".Trash").path)) ?? []
}

/// Signs `image` through the codesign stand-in as scripts/sign-disk-image.sh does, so the stand-in remembers its identifier.
private func signImage(_ h: ReleaseHarness, _ image: String = imageFile) {
    let signed = h.standIn("codesign", ["--force", "--timestamp", "--sign", "ABCDEF0123456789ABCDEF0123456789ABCDEF01",
                                        "-i", "io.example.macmosh.dmg", image])
    #expect(signed.exitCode == 0, "\(signed.stderr)")
}

/// `image-signed` on `image` and the stand-in app, version 0.1.0, into dist/checks, with --identity-sha1-file (holding the
/// stand-in hash) and --team (APPLE_TEAM_ID=TEAM000000) unless asked not to.
private func runImageSigned(_ h: ReleaseHarness, image: String = imageFile, version: String = "0.1.0", fault: String? = nil,
                            identity: Bool = true, team: Bool = true,
                            environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    let file = h.runnerTemp.appendingPathComponent("id.sha1")
    try? "ABCDEF0123456789ABCDEF0123456789ABCDEF01\n".write(to: file, atomically: true, encoding: .utf8)
    var env: [String: String?] = ["APPLE_TEAM_ID": "TEAM000000"]
    for (name, value) in environment { env[name] = value }
    return h.run(["image-signed", "--image", image, "--app", imageApp, "--version", version, "--out", "dist/checks"]
                 + (identity ? ["--identity-sha1-file", file.path] : []) + (team ? ["--team"] : []),
                 script: checks, fault: fault, environment: env)
}

/// The codesign and openssl calls from call number `since` on.
private func signingCalls(_ h: ReleaseHarness, since: Int) -> [String] {
    h.calls.dropFirst(since).filter { $0.hasPrefix("codesign ") || $0.hasPrefix("openssl ") }
}

// MARK: image-notarized helpers

private let scratchPrefix = "macmosh-image-notarized."

/// An image whose app says `appVersion`, stapled through the stand-in `xcrun` as Task 9's notarize.sh does.
private func notarizedHarness(appVersion: String = "0.1.0", staple: Bool = true) throws -> ReleaseHarness {
    let h = try imageHarness(link: true, appVersion: appVersion)
    if staple { stapleImage(h) }
    return h
}

private func stapleImage(_ h: ReleaseHarness, _ image: String = imageFile) {
    let stapled = h.standIn("xcrun", ["stapler", "staple", image])
    #expect(stapled.exitCode == 0, "\(stapled.stderr)")
}

/// `image-notarized` on `image` and the stand-in app, version 0.1.0, into dist/checks.
private func runImageNotarized(_ h: ReleaseHarness, image: String = imageFile, version: String = "0.1.0", fault: String? = nil,
                               environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    h.run(["image-notarized", "--image", image, "--app", imageApp, "--version", version, "--out", "dist/checks"], script: checks,
          fault: fault, environment: environment)
}

private let notarizedChecks = "dist/checks"

/// The text of every file in the folder of codesign's answers, which the stage moved to the Trash.
private func trashedScratchText(_ h: ReleaseHarness) throws -> String {
    var text = ""
    for name in trashed(h) where name.hasPrefix(scratchPrefix) {
        let folder = h.home.appendingPathComponent(".Trash/\(name)")
        for file in try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() {
            text += try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        }
    }
    return text
}

/// What the owner's name would show as: in the stand-ins' answers, and never on a terminal.
private let ownerNeedles = ["Authority=", "TeamIdentifier=", "Stand-in Signer", "TEAM000000", "TEAM999999", "origin=", "Executable=",
                            "CandidateCDHash sha256=", "CandidateCDHashFull sha256=", "CodeDirectory"]

/// The names `image_allowed_extras` lists, read from the script's text.
private func allowedExtras() throws -> [String] {
    let text = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/release-checks.sh"), encoding: .utf8)
    let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("image_allowed_extras=") }, "no image_allowed_extras line")
    let value = line.dropFirst("image_allowed_extras=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    return value.split(separator: " ").map(String.init)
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
            ("login-trial", "Contents/MacOS/MacMosh contains MACMOSH_LOGIN_TRIAL, so it is not a release build."),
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
            ("login-trial", "Contents/MacOS/MacMosh contains MACMOSH_LOGIN_TRIAL, so it is not a release build."),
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

        /// A signature seals neither a file's mode nor an access list, and ditto -x gives the copy the modes the zip
        /// carries (issue #233; a run of ditto on macOS 27.3, 14 December 2026). So a copy that other accounts could
        /// write to is refused, and the zip with it.
        @Test(arguments: [("Contents/Info.plist", 0o666), ("Contents/MacOS/MacMosh", 0o757), ("Contents/Helpers", 0o775)])
        func downloadRefusesACopyOthersCouldWriteTo(_ path: String, _ mode: Int) throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: h.repo.appendingPathComponent("\(app)/\(path)").path)
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the copy unpacked from MacMosh-0.1.0.zip carries an access list or a group or other write mode (MacMosh.app/\(path)), so the zip is renamed NOT-FOR-RELEASE-MacMosh-0.1.0.zip and has no checksum.",
                    "\(out.stderr)")
            let names = try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent("dist/c/final").path)
            #expect(names.contains("NOT-FOR-RELEASE-MacMosh-0.1.0.zip") && !names.contains("MacMosh-0.1.0.zip") && !names.contains { $0.hasSuffix(".sha256") }) }

        /// The zip is made with --noacl, so an access list reaches the copy only from the folder it is unpacked in,
        /// whose inheritable entries every new file takes (chmod(1), "file_inherit"; seen in a run on 14 December 2026).
        /// The copy is refused all the same: what was checked is then not what people get.
        @Test func downloadRefusesACopyWithAnAccessList() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            let acl = Process(); acl.executableURL = URL(fileURLWithPath: "/bin/chmod")
            acl.arguments = ["+a", "everyone allow read,file_inherit,directory_inherit", h.runnerTemp.path]
            try acl.run(); acl.waitUntilExit()
            #expect(acl.terminationStatus == 0)
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the copy unpacked from MacMosh-0.1.0.zip carries an access list or a group or other write mode (MacMosh.app), so the zip is renamed NOT-FOR-RELEASE-MacMosh-0.1.0.zip and has no checksum.",
                    "\(out.stderr)") }

        @Test func downloadSaysWhenTheZipCannotBeMade() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.standIn("xcrun", ["stapler", "staple", app]).exitCode == 0)
            let out = h.run(["download", "--app", app, "--version", "0.1.0", "--out", "dist/c/final"], script: checks, fault: "zip-fails")
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: could not make MacMosh-0.1.0.zip from \(app).", "\(out.stderr)") }

        // MARK: image-built

        @Test func imageBuiltPassesAGoodImage() throws {
            let h = try imageHarness(link: true); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: image-built: \(imageName) passed\n", "\(out.stdout)")
            #expect(out.stderr.isEmpty, "\(out.stderr)")
            let calls = imageToolCalls(h, since: before)
            let mount = "\(h.runnerTemp.path)/\(imageMountPrefix)"
            try #require(calls.count == 4, "\(calls)")
            #expect(calls[0] == "hdiutil verify \(imageFile)", "\(calls)")
            #expect(calls[1].hasPrefix(attachLine(mount)) && calls[1].hasSuffix(" \(imageFile)"), "\(calls)")
            #expect(calls[3].hasPrefix("diskutil eject \(mount)"), "\(calls)")
            let mounted = calls[1].replacingOccurrences(of: attachLine(""), with: "").replacingOccurrences(of: " \(imageFile)", with: "")
            // The volume is checked where the image is attached: APFS, named MacMosh (issue #276).
            #expect(calls[2] == "diskutil info \(mounted)", "\(calls)")
            #expect(mounted == calls[3].replacingOccurrences(of: "diskutil eject ", with: ""), "\(calls)")
            #expect(!h.calls.dropFirst(before).contains { $0.hasPrefix("codesign ") }, "the stage calls no codesign")
            let checked = h.repo.appendingPathComponent("dist/checks")
            #expect(try FileManager.default.contentsOfDirectory(atPath: checked.path).sorted()
                    == ["app-executables.txt", "app-links.txt", "image-app-executables.txt", "image-app-links.txt", "image-listing.txt"])
            let listing = try String(contentsOf: checked.appendingPathComponent("image-listing.txt"), encoding: .utf8)
            #expect(Set(listing.split(separator: "\n").map(String.init)) == [".DS_Store", ".background", "Applications", "MacMosh.app"], "\(listing)")
            let inImage = try String(contentsOf: checked.appendingPathComponent("image-app-links.txt"), encoding: .utf8)
            let inApp = try String(contentsOf: checked.appendingPathComponent("app-links.txt"), encoding: .utf8)
            #expect(inImage == "./Contents/Resources/current -> one\n" && inApp == inImage, "\(inImage) \(inApp)")
            // The executable files of the app in the image and of the app it was made from: equal, not empty, and by name.
            let executablesInImage = try String(contentsOf: checked.appendingPathComponent("image-app-executables.txt"), encoding: .utf8)
            let executablesInApp = try String(contentsOf: checked.appendingPathComponent("app-executables.txt"), encoding: .utf8)
            #expect(executablesInImage == "./Contents/MacOS/MacMosh\n" && executablesInApp == executablesInImage, "\(executablesInImage) \(executablesInApp)")
            #expect(try mountFolders(h).isEmpty)
            #expect(trashed(h).contains { $0.hasPrefix(imageMountPrefix) }) }

        @Test(arguments: [
            ("hdiutil-verify-fails", "the disk image \(imageName) did not verify (hdiutil verify)."),
            ("attach-fails", "could not attach \(imageName) read-only."),
            ("info-fails", "could not read diskutil info for the volume of \(imageName)."),
            ("volume-not-apfs", "the volume of \(imageName) is not APFS (File System Personality: ExFAT)."),
            ("volume-other-name", "the volume of \(imageName) is not named MacMosh (Volume Name: untitled)."),
            ("image-extra-entry", "\(imageName) holds stand-in-extra at its top level, which is not allowed."),
            ("image-other-layout", ".DS_Store in \(imageName) is not scripts/disk-image/layout.DS_Store."),
            ("image-other-app", "the app in \(imageName) is not \(imageApp) file for file.")])
        func imageBuiltStopsOnEachCheck(_ fault: String, _ sentence: String) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            let calls = imageToolCalls(h, since: before)
            #expect(calls.contains("hdiutil verify \(imageFile)") == true)
            // A failed verify attaches nothing; a failed attach has nothing to detach; every other stop detaches.
            #expect(calls.contains { $0.hasPrefix("diskutil image attach ") } == (fault != "hdiutil-verify-fails"), "\(calls)")
            #expect(calls.contains { $0.hasPrefix("diskutil eject ") } == !["hdiutil-verify-fails", "attach-fails"].contains(fault), "\(calls)")
            // Of diskutil info only the file system and the volume name are ever printed.
            #expect(!out.stdout.contains("STAND-IN-VOLUME-UUID") && !out.stderr.contains("STAND-IN-VOLUME-UUID"))
            #expect(try mountFolders(h).isEmpty) }

        /// Images the test makes itself: a link to somewhere else, a folder for the link, and no `.background`.
        @Test(arguments: [
            ("/tmp" as String?, true, "Applications in \(imageName) is not a link to /Applications."),
            (nil, true, "Applications in \(imageName) is not a link to /Applications."),
            ("/Applications", false, "\(imageName) lacks .background at its top level.")] as [(String?, Bool, String)])
        func imageBuiltStopsOnAnImageTheTestMade(_ applications: String?, _ background: Bool, _ sentence: String) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, applications: applications, background: background)
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(try mountFolders(h).isEmpty) }

        /// The `passed` line is evidence for the version it names, so an image not named for its version stops before
        /// any tool runs (the coordinator's ruling on Task 3).
        @Test func imageBuiltRefusesAnImageNotNamedForItsVersion() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, version: "0.2.0")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-checks.sh: FAILED: the disk image \(imageName) is not named MacMosh-0.2.0.dmg.\n", "\(out.stderr)")
            #expect(imageToolCalls(h, since: before).isEmpty)
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        /// A failed run names the files that differ and prints none of their lines (here a text file, which diff
        /// without -q would print line by line).
        @Test func imageBuiltNamesTheFilesThatDifferAndPrintsNoBytes() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let out = runImageBuilt(h, fault: "image-other-app")
            #expect(out.exitCode == 1)
            #expect(out.stderr.contains("Contents/MacOS/MacMosh"), "\(out.stderr)")
            #expect(!out.stderr.contains("tand-in app"), "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) is not \(imageApp) file for file.", "\(out.stderr)") }

        /// Pre-flight ruling P-4: only an app that holds a link shows the fault.
        @Test func imageBuiltComparesLinksAsLinks() throws {
            let h = try imageHarness(link: true); defer { h.cleanUp() }
            let plain = runImageBuilt(h)
            #expect(plain.exitCode == 0, "\(plain.stderr)")
            let other = runImageBuilt(h, fault: "image-other-link")
            #expect(other.exitCode == 1)
            #expect(lastLine(other.stderr) == "release-checks.sh: FAILED: the app in \(imageName) is not \(imageApp) file for file.", "\(other.stderr)") }

        /// The picture in the image must be the committed one, byte for byte.
        @Test func imageBuiltStopsOnAnotherPicture() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, otherPicture: true)
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: .background/background.tiff in \(imageName) is not scripts/disk-image/background.tiff.", "\(out.stderr)")
            #expect(try mountFolders(h).isEmpty) }

        /// Below the top level the image holds exactly the layout and the picture: nothing else in `.background`, and
        /// neither `.background`, `.DS_Store` nor the picture a link, even where `cmp` would follow the link to the right
        /// bytes. Each image differs from a good one in one thing only.
        @Test(arguments: ["background-extra", "background-link", "layout-link", "picture-link"])
        func imageBuiltStopsOnWhatIsNotExactlyTheLayoutAndThePicture(_ which: String) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let layout = h.repo.appendingPathComponent("scripts/disk-image")
            let image: String
            let sentence: String
            let background = ".background in \(imageName) is not a folder that holds only background.tiff."
            switch which {
            case "background-extra":
                image = try makeCustomImage(h, backgroundExtra: true)
                sentence = background
            case "background-link":
                let target = h.repo.appendingPathComponent("dist/background-folder")
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: layout.appendingPathComponent("background.tiff"), to: target.appendingPathComponent("background.tiff"))
                image = try makeCustomImage(h, backgroundLinkTo: target.path)
                sentence = background
            case "layout-link":
                image = try makeCustomImage(h, layoutLinkTo: layout.appendingPathComponent("layout.DS_Store").path)
                sentence = ".DS_Store in \(imageName) is not scripts/disk-image/layout.DS_Store."
            default:
                image = try makeCustomImage(h, pictureLinkTo: layout.appendingPathComponent("background.tiff").path)
                sentence = ".background/background.tiff in \(imageName) is not scripts/disk-image/background.tiff."
            }
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        /// A name with a newline in it must not be read as two names: `ls -Aq` prints it as one name with a `?`.
        @Test func imageBuiltReadsAnEntryNamedWithANewlineAsOneName() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, extra: ".background\nApplications")
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: \(imageName) holds .background?Applications at its top level, which is not allowed.", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        /// Every `--mountPoint` is an absolute path (a Global Constraint), even where `RUNNER_TEMP` is not.
        @Test func imageBuiltMakesAnAbsoluteMountFolderFromARelativeRunnerTemp() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/relative-temp"), withIntermediateDirectories: true)
            let before = h.calls.count
            // The stand-in accepts a mount point only under the harness folder as the test names it (/var/...), and bash
            // takes $PWD from the environment when it names the current folder (else it reads /private/var/...).
            let out = runImageBuilt(h, environment: ["RUNNER_TEMP": "dist/relative-temp", "PWD": h.repo.path])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: image-built: \(imageName) passed\n", "\(out.stdout)")
            let attach = try #require(imageToolCalls(h, since: before).first { $0.hasPrefix("diskutil image attach ") })
            let value = try #require(attach.components(separatedBy: " --mountPoint ").last?.split(separator: " ").first.map(String.init), "\(attach)")
            #expect(value.hasPrefix("/"), "\(attach)")
            #expect(value.contains("/dist/relative-temp/\(imageMountPrefix)"), "\(attach)") }

        /// A folder for the mount that could not be made is not a failed attach: nothing was tried.
        @Test func imageBuiltSaysWhenItCannotMakeAFolderToAttachAt() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, environment: ["RUNNER_TEMP": "dist/no-such-folder"])
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: could not make a folder to attach \(imageName) at.", "\(out.stderr)")
            #expect(!imageToolCalls(h, since: before).contains { $0.hasPrefix("diskutil image attach ") })
            #expect(!out.stdout.contains("passed"), "\(out.stdout)") }

        /// An app that is a link in the image is not the signed app, even when the link leads to a real app with the same
        /// files (the harness's own, by its absolute path), and a regular file named MacMosh.app is not one either.
        @Test(arguments: [true, false])
        func imageBuiltRefusesAnAppThatIsNotAFolder(_ link: Bool) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = link ? try makeCustomImage(h, appLinkTo: h.repo.appendingPathComponent(imageApp).path)
                : try makeCustomImage(h, appIsAFile: true)
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) is not \(imageApp) file for file.", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        /// On macOS 27.3 `diff -rq --no-dereference` also reports a link that points elsewhere (seen on 6 December 2026,
        /// a trial, not a documented rule), so this run puts a `diff` of its own first on `PATH` that says nothing and
        /// exits 0: only the lists of the links in each app, compared with cmp, can then catch the retargeted link.
        @Test func imageBuiltCatchesARetargetedLinkWhenDiffSeesNothing() throws {
            let h = try imageHarness(link: true); defer { h.cleanUp() }
            let folder = h.root.appendingPathComponent("silent-diff")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let program = folder.appendingPathComponent("diff")
            try "#!/bin/bash\nexit 0\n".write(to: program, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            let path = "\(folder.path):\(h.root.path)/stubs:/usr/bin:/bin:/usr/sbin:/sbin"
            let plain = runImageBuilt(h, environment: ["PATH": path])
            #expect(plain.exitCode == 0, "\(plain.stderr)")
            let out = runImageBuilt(h, fault: "image-other-link", environment: ["PATH": path])
            #expect(out.exitCode == 1)
            #expect(out.stderr.components(separatedBy: "differ").count == 1, "diff said nothing: \(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) is not \(imageApp) file for file.", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        /// Modes are compared as which regular files of the app are owner-executable (issue #246, ruling P-19): the image's
        /// copy lost the bit of the main program, or gained one on a data file, and the contents are otherwise the same, so
        /// only this comparison sees it. Each run also stops with the image detached and its mount folder gone.
        @Test(arguments: [("Contents/MacOS/MacMosh", 0o644), ("Contents/Info.plist", 0o755)])
        func imageBuiltStopsWhenTheExecutableFilesDiffer(_ path: String, _ mode: Int) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, appFileModes: [path: mode])
            let before = h.calls.count
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) does not have the executable files of \(imageApp).", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            let calls = imageToolCalls(h, since: before)
            #expect(calls.contains { $0.hasPrefix("diskutil image attach ") } && calls.contains { $0.hasPrefix("diskutil eject ") }, "\(calls)")
            let checked = h.repo.appendingPathComponent("dist/checks")
            let inImage = try String(contentsOf: checked.appendingPathComponent("image-app-executables.txt"), encoding: .utf8)
            let inApp = try String(contentsOf: checked.appendingPathComponent("app-executables.txt"), encoding: .utf8)
            #expect(inApp == "./Contents/MacOS/MacMosh\n" && inImage != inApp, "\(inImage) \(inApp)")
            #expect(try mountFolders(h).isEmpty) }

        /// An app with no owner-executable file is never right, and two empty lists would be equal without having compared
        /// anything: the image's copy has none either, and the stage still refuses.
        @Test func imageBuiltRefusesAnAppThatHoldsNoExecutableFile() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            try FileManager.default.setAttributes([.posixPermissions: 0o644],
                                                  ofItemAtPath: h.repo.appendingPathComponent("\(imageApp)/Contents/MacOS/MacMosh").path)
            let image = try makeCustomImage(h)
            let before = h.calls.count
            let out = runImageBuilt(h, image: image)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: \(imageApp) holds no executable file.", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            let calls = imageToolCalls(h, since: before)
            #expect(calls.contains { $0.hasPrefix("diskutil image attach ") } && calls.contains { $0.hasPrefix("diskutil eject ") }, "\(calls)")
            let checked = h.repo.appendingPathComponent("dist/checks")
            #expect(try String(contentsOf: checked.appendingPathComponent("image-app-executables.txt"), encoding: .utf8).isEmpty)
            #expect(try String(contentsOf: checked.appendingPathComponent("app-executables.txt"), encoding: .utf8).isEmpty)
            #expect(try mountFolders(h).isEmpty) }

        /// Rule 4.1.5: the top level is the four entries and only the entries `image_allowed_extras` lists.
        @Test func imageBuiltAllowsOnlyTheListedExtras() throws {
            let listed = try allowedExtras()
            for name in Set(listed + [".Trashes", "stand-in-unlisted"]).sorted() {
                let h = try imageHarness(); defer { h.cleanUp() }
                let image = try makeCustomImage(h, extra: name)
                let out = runImageBuilt(h, image: image)
                if listed.contains(name) {
                    #expect(out.exitCode == 0, "\(name): \(out.stderr)")
                } else {
                    #expect(out.exitCode == 1, "\(name)")
                    #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: \(imageName) holds \(name) at its top level, which is not allowed.", "\(name): \(out.stderr)")
                }
            } }

        /// Ruling 10: a failed check never leaves the image attached.
        @Test func imageBuiltDetachesAfterAFailure() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, fault: "image-other-layout")
            #expect(out.exitCode == 1)
            let calls = imageToolCalls(h, since: before)
            let attach = try #require(calls.firstIndex { $0.hasPrefix("diskutil image attach ") }, "\(calls)")
            #expect(calls.dropFirst(attach + 1).filter { $0.hasPrefix("diskutil eject ") }.count == 1, "\(calls)")
            #expect(try mountFolders(h).isEmpty)
            #expect(trashed(h).contains { $0.hasPrefix(imageMountPrefix) }) }

        /// Ruling 10 and P-8: after a detach that failed the folder stays, the sentence says where, the detach is not
        /// tried twice, and no `passed` line is printed.
        @Test func imageBuiltLeavesAFolderItCouldNotDetach() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, fault: "eject-fails")
            #expect(out.exitCode == 1)
            let folders = try mountFolders(h)
            #expect(folders.count == 1, "\(folders)")
            let mount = "\(h.runnerTemp.path)/\(folders.first ?? "")"
            #expect(out.stderr.hasSuffix("release-checks.sh: FAILED: could not detach \(imageName); it is still attached at \(mount).\n"), "\(out.stderr)")
            #expect(out.stderr.components(separatedBy: "could not detach").count == 2, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(imageToolCalls(h, since: before).filter { $0.hasPrefix("diskutil eject ") }.count == 1)
            #expect(try !FileManager.default.contentsOfDirectory(atPath: mount).isEmpty)
            #expect(!trashed(h).contains { $0.hasPrefix(imageMountPrefix) }) }

        /// The `EXIT` trap's path: a check fails, and then the detach fails too. Both sentences, once each and in that
        /// order, and the folder stays where it is.
        @Test func imageBuiltSaysSoWhenTheDetachFailsAfterAFailedCheck() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageBuilt(h, fault: "image-other-layout eject-fails")
            #expect(out.exitCode == 1)
            let folders = try mountFolders(h)
            #expect(folders.count == 1, "\(folders)")
            let mount = "\(h.runnerTemp.path)/\(folders.first ?? "")"
            // The stand-in's own complaint, which the stage lets through, stands between the two sentences.
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(Array(lines.suffix(3)) == ["release-checks.sh: FAILED: .DS_Store in \(imageName) is not scripts/disk-image/layout.DS_Store.",
                                              "Error: stand-in: \(mount) is busy",
                                              "release-checks.sh: FAILED: could not detach \(imageName); it is still attached at \(mount)."], "\(out.stderr)")
            #expect(imageToolCalls(h, since: before).filter { $0.hasPrefix("diskutil eject ") }.count == 1)
            #expect(try !FileManager.default.contentsOfDirectory(atPath: mount).isEmpty)
            #expect(!trashed(h).contains { $0.hasPrefix(imageMountPrefix) })
            #expect(!out.stdout.contains("passed"), "\(out.stdout)") }

        // MARK: image-signed

        @Test func imageSignedPassesASignedImage() throws {
            let h = try imageHarness(link: true); defer { h.cleanUp() }
            signImage(h)
            let before = h.calls.count
            let out = runImageSigned(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: image-signed: \(imageName) passed\n", "\(out.stdout)")
            let calls = h.calls.dropFirst(before).filter { $0.hasPrefix("hdiutil ") || $0.hasPrefix("diskutil ") || $0.hasPrefix("codesign ") || $0.hasPrefix("openssl ") }
            let mount = "\(h.runnerTemp.path)/\(imageMountPrefix)"
            try #require(calls.count == 8, "\(calls)")
            // Everything image-built checks, then the signature, in the brief's order.
            #expect(calls[0] == "hdiutil verify \(imageFile)", "\(calls)")
            #expect(calls[1].hasPrefix(attachLine(mount)) && calls[1].hasSuffix(" \(imageFile)"), "\(calls)")
            #expect(calls[2].hasPrefix("diskutil info \(mount)"), "\(calls)")
            #expect(calls[3].hasPrefix("diskutil eject \(mount)"), "\(calls)")
            #expect(Array(calls[4...]) == ["codesign --verify --strict --verbose=2 \(imageFile)",
                                            "codesign --display --verbose=4 \(imageFile)",
                                            "codesign --display --extract-certificates=dist/checks/certificate-disk-image- \(imageFile)",
                                            "openssl x509 -inform DER -in dist/checks/certificate-disk-image-0 -noout -fingerprint -sha1"], "\(calls)")
            let checked = h.repo.appendingPathComponent("dist/checks")
            #expect(try FileManager.default.contentsOfDirectory(atPath: checked.path).sorted()
                    == ["app-executables.txt", "app-links.txt", "certificate-disk-image-0", "certificate-disk-image-1", "certificate-disk-image-2",
                        "certificates-disk-image.txt", "image-app-executables.txt", "image-app-links.txt", "image-listing.txt",
                        "signature-disk-image.txt"])
            let signature = try String(contentsOf: checked.appendingPathComponent("signature-disk-image.txt"), encoding: .utf8)
            #expect(signature.hasPrefix("Identifier=io.example.macmosh.dmg\n") && signature.contains("TeamIdentifier=TEAM000000"), "\(signature)")
            #expect(try mountFolders(h).isEmpty) }

        /// Without --identity-sha1-file and --team the stage reads neither the certificate nor the team.
        @Test func imageSignedChecksOnlyWhatItIsAskedTo() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let before = h.calls.count
            let out = runImageSigned(h, fault: "other-certificate other-team", identity: false, team: false)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: image-signed: \(imageName) passed\n", "\(out.stdout)")
            #expect(signingCalls(h, since: before) == ["codesign --verify --strict --verbose=2 \(imageFile)", "codesign --display --verbose=4 \(imageFile)"]) }

        /// Each failing check, its sentence, and the calls that show where the stage stopped: none after it.
        @Test(arguments: [
            ("image-verify-fails", "the signature of \(imageName) did not verify (codesign --verify --strict).", 1),
            ("image-other-identifier", "\(imageName) is not signed with the identifier io.example.macmosh.dmg.", 2),
            ("image-longer-identifier", "\(imageName) is not signed with the identifier io.example.macmosh.dmg.", 2),
            ("no-timestamp", "\(imageName) has no secure timestamp.", 2),
            ("other-certificate", "the certificate that signed \(imageName) is not the one import-signing.sh imported.", 4),
            ("other-team", "the signature on \(imageName) is not from the team in APPLE_TEAM_ID.", 4),
            ("image-other-app", "the app in \(imageName) is not \(imageApp) file for file.", 0)])
        func imageSignedStopsOnEachCheck(_ fault: String, _ sentence: String, _ codesignCalls: Int) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let before = h.calls.count
            let out = runImageSigned(h, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            // The calls made: image-built's three, then as many of the four signature calls as the stage reached.
            let signature = ["codesign --verify --strict --verbose=2 \(imageFile)", "codesign --display --verbose=4 \(imageFile)",
                             "codesign --display --extract-certificates=dist/checks/certificate-disk-image- \(imageFile)",
                             "openssl x509 -inform DER -in dist/checks/certificate-disk-image-0 -noout -fingerprint -sha1"]
            #expect(signingCalls(h, since: before) == Array(signature.prefix(codesignCalls)), "\(signingCalls(h, since: before))")
            #expect(try mountFolders(h).isEmpty) }

        /// image-signed runs image-built's checks first, so an image whose copy lost the main program's executable bit stops
        /// there, before any signature call. (image-notarized does not call image-built's checks.)
        @Test func imageSignedStopsWhenTheAppInTheImageLostAnExecutableBit() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, appFileModes: ["Contents/MacOS/MacMosh": 0o644])
            signImage(h, image)
            let before = h.calls.count
            let out = runImageSigned(h, image: image)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) does not have the executable files of \(imageApp).", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(signingCalls(h, since: before).isEmpty, "\(signingCalls(h, since: before))")
            #expect(try mountFolders(h).isEmpty) }

        /// An image nobody signed does not verify: the stand-in's codesign --verify refuses it (the stand-in's choice, as no
        /// source shows the real tool's words), and the stage stops at the verify, before it reads any identifier.
        @Test func imageSignedStopsOnAnImageNobodySigned() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageSigned(h)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the signature of \(imageName) did not verify (codesign --verify --strict).", "\(out.stderr)")
            #expect(signingCalls(h, since: before) == ["codesign --verify --strict --verbose=2 \(imageFile)"], "\(signingCalls(h, since: before))") }

        /// The stage reads the identifier from the start of a line: with a TeamIdentifier= line before the Identifier= line,
        /// the right image still passes. Read without the anchor, the first line holding "Identifier=" would be the team's.
        @Test func imageSignedReadsTheIdentifierAtTheStartOfALine() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let out = runImageSigned(h, fault: "image-team-identifier-first", identity: false, team: false)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "release-checks.sh: image-signed: \(imageName) passed\n", "\(out.stdout)")
            let signature = try String(contentsOf: h.repo.appendingPathComponent("dist/checks/signature-disk-image.txt"), encoding: .utf8)
            let lines = signature.split(separator: "\n").map(String.init)
            let team = try #require(lines.firstIndex { $0.hasPrefix("TeamIdentifier=") }, "\(signature)")
            let identifier = try #require(lines.firstIndex { $0.hasPrefix("Identifier=") }, "\(signature)")
            #expect(team < identifier && lines[team].contains("Identifier=") && lines[identifier] == "Identifier=io.example.macmosh.dmg", "\(signature)") }

        @Test func imageSignedStopsWithoutATeamOrAHashOrABundleIdentifier() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let empty = runImageSigned(h, environment: ["APPLE_TEAM_ID": ""])
            #expect(empty.exitCode == 1 && lastLine(empty.stderr) == "release-checks.sh: FAILED: APPLE_TEAM_ID is empty, so the team cannot be checked.", "\(empty.stderr)")
            let file = h.runnerTemp.appendingPathComponent("id.sha1")
            let wrong = h.run(["image-signed", "--image", imageFile, "--app", imageApp, "--version", "0.1.0", "--out", "dist/checks",
                               "--identity-sha1-file", file.path.replacingOccurrences(of: "id.sha1", with: "none.sha1")], script: checks)
            #expect(wrong.exitCode == 1 && lastLine(wrong.stderr)?.hasSuffix("does not hold a certificate's SHA-1 (40 hexadecimal digits).") == true, "\(wrong.stderr)")
            try "<plist version=\"1.0\"><dict></dict></plist>\n".write(to: h.repo.appendingPathComponent("App/Info.plist"), atomically: true, encoding: .utf8)
            let none = runImageSigned(h)
            #expect(none.exitCode == 1 && lastLine(none.stderr) == "release-checks.sh: FAILED: could not read CFBundleIdentifier from App/Info.plist.", "\(none.stderr)") }

        /// The hard rule: what codesign --display says names the certificate's owner, goes to the file and is never printed,
        /// on the passing run and on every failing one; a failure names the image and, for the identifier, the one expected.
        @Test(arguments: [nil, "image-verify-fails", "image-other-identifier", "image-longer-identifier", "no-timestamp",
                          "other-certificate", "other-team", "image-other-app", "no-certificate"] as [String?])
        func imageSignedKeepsTheOwnerOffTheTerminal(_ fault: String?) throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let out = runImageSigned(h, fault: fault)
            #expect((out.exitCode == 0) == (fault == nil), "\(fault ?? "none"): \(out.stderr)")
            for (stream, text) in [("stdout", out.stdout), ("stderr", out.stderr)] {
                for forbidden in ["Authority=", "TeamIdentifier=", "Stand-in Signer", "TEAM000000", "TEAM999999", "io.example.other", "dmg.evil", "Executable=", "CodeDirectory"] {
                    #expect(!text.contains(forbidden), "\(fault ?? "none") \(stream) shows \(forbidden): \(text)")
                }
            }
            if fault != "image-verify-fails" && fault != "image-other-app" {
                let signature = try String(contentsOf: h.repo.appendingPathComponent("dist/checks/signature-disk-image.txt"), encoding: .utf8)
                #expect(signature.contains("Authority=Stand-in Signer (TEAM000000)"), "\(signature)")
            } }

        /// An Info.plist plutil cannot read gives no identifier, even where plutil writes its error on stdout (as on the
        /// macos-15 runner): the error text is never taken for the bundle identifier.
        @Test func imageSignedTakesNoIdentifierFromAPlistPlutilCannotRead() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            try "not a plist\n".write(to: h.repo.appendingPathComponent("App/Info.plist"), atomically: true, encoding: .utf8)
            let out = runImageSigned(h, fault: "plutil-errors-on-stdout")
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasSuffix("release-checks.sh: FAILED: could not read CFBundleIdentifier from App/Info.plist.\n"), "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)") }

        @Test func imageSignedRefusesAnImageNotNamedForItsVersion() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            signImage(h)
            let before = h.calls.count
            let out = runImageSigned(h, version: "0.2.0")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-checks.sh: FAILED: the disk image \(imageName) is not named MacMosh-0.2.0.dmg.\n", "\(out.stderr)")
            #expect(!h.calls.dropFirst(before).contains { $0.hasPrefix("hdiutil ") || $0.hasPrefix("diskutil ") || $0.hasPrefix("codesign ") }) }

        // MARK: image-notarized

        @Test func imageNotarizedPassesAndWritesTheChecksumAndTheCDHashes() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let hex = try sha256Hex(h.repo.appendingPathComponent(imageFile))
            #expect(out.stdout == "release-checks.sh: image-notarized: Gatekeeper accepted the disk image (source=Notarized Developer ID)\n"
                    + "release-checks.sh: image-notarized: the mounted copy passed; \(imageName) SHA-256 \(hex)\n", "\(out.stdout)")
            // The calls, in design 4.2's order, the mounted app's three before the notarized app's one.
            let mount = "\(h.runnerTemp.path)/\(imageMountPrefix)"
            let calls = h.calls.dropFirst(before).filter {
                $0.hasPrefix("spctl ") || $0.hasPrefix("xcrun ") || $0.hasPrefix("hdiutil ") || $0.hasPrefix("diskutil ") || $0.hasPrefix("codesign ") }
            try #require(calls.count == 9, "\(calls)")
            #expect(calls[0] == "spctl --status", "\(calls)")
            #expect(calls[1] == "xcrun stapler validate \(imageFile)", "\(calls)")
            #expect(calls[2] == "spctl -a -t open -vvv --context context:primary-signature \(imageFile)", "\(calls)")
            #expect(calls[3].hasPrefix(attachLine(mount)) && calls[3].hasSuffix(" \(imageFile)"), "\(calls)")
            let mounted = calls[3].replacingOccurrences(of: attachLine(""), with: "").replacingOccurrences(of: " \(imageFile)", with: "")
            #expect(calls[4] == "codesign --verify --deep --strict --verbose=2 \(mounted)/MacMosh.app", "\(calls)")
            #expect(calls[5] == "codesign --display -vvv \(mounted)/MacMosh.app", "\(calls)")
            #expect(calls[6] == "codesign --display -vvv \(imageApp)", "\(calls)")
            #expect(calls[7] == "spctl --assess --type execute -vv \(mounted)/MacMosh.app", "\(calls)")
            #expect(calls[8] == "diskutil eject \(mounted)", "\(calls)")
            // Nothing ran the app: no call names a program inside it.
            #expect(!h.calls.dropFirst(before).contains { $0.contains("/Contents/MacOS/") || $0.contains("/Contents/Helpers/") })
            // Two lines, `app` and `disk-image-app`, with the same hex: the stand-in's, the SHA-256 of the app's program.
            let checked = h.repo.appendingPathComponent(notarizedChecks)
            let program = try sha256Hex(h.repo.appendingPathComponent("\(imageApp)/Contents/MacOS/MacMosh"))
            #expect(try String(contentsOf: checked.appendingPathComponent("cdhash.txt"), encoding: .utf8)
                    == "app \(program)\ndisk-image-app \(program)\n")
            #expect(try String(contentsOf: checked.appendingPathComponent("\(imageName).sha256"), encoding: .utf8) == "\(hex)  \(imageName)\n")
            #expect(try FileManager.default.contentsOfDirectory(atPath: checked.path).sorted()
                    == ["MacMosh-0.1.0.dmg.sha256", "cdhash.txt", "gatekeeper-disk-image-app.txt", "gatekeeper-disk-image.txt"])
            #expect(try mountFolders(h).isEmpty)
            #expect(try !FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).contains { $0.hasPrefix(scratchPrefix) })
            #expect(trashed(h).contains { $0.hasPrefix(imageMountPrefix) } && trashed(h).contains { $0.hasPrefix(scratchPrefix) }) }

        /// The checksum is of the image as it stands: stapled, and so not the bytes the image was made with.
        @Test func imageNotarizedChecksTheStapledImageAsItStands() throws {
            let h = try notarizedHarness(staple: false); defer { h.cleanUp() }
            let made = try sha256Hex(h.repo.appendingPathComponent(imageFile))
            stapleImage(h)
            let out = runImageNotarized(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let stapled = try sha256Hex(h.repo.appendingPathComponent(imageFile))
            #expect(stapled != made)
            #expect(lastLine(out.stdout) == "release-checks.sh: image-notarized: the mounted copy passed; \(imageName) SHA-256 \(stapled)", "\(out.stdout)") }

        @Test func imageNotarizedAsksWhetherGatekeeperIsOnFirst() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h, fault: "gatekeeper-off")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-checks.sh: FAILED: Gatekeeper is off on this Mac (spctl --status: assessments disabled), so its answer would prove nothing.\n", "\(out.stderr)")
            #expect(out.stdout.isEmpty)
            #expect(h.calls.dropFirst(before).filter { !$0.hasPrefix("git ") } == ["spctl --status"], "\(h.calls.dropFirst(before))")
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("\(notarizedChecks)/gatekeeper-disk-image.txt").path)) }

        /// Each failing check: its sentence as the last line, the calls that show where the stage stopped, and a detach after
        /// any attach. `appVersion` is what the stand-in app's Info.plist says; `attached` whether the stage got as far as
        /// the attach.
        @Test(arguments: [
            ("validate-fails", "0.1.0", "\(imageName) has no valid ticket (xcrun stapler validate).", false),
            ("image-gatekeeper-rejects", "0.1.0",
             "Gatekeeper did not accept the disk image (source=Unnotarized Developer ID); its whole answer is in \(notarizedChecks)/gatekeeper-disk-image.txt.", false),
            ("verify-fails", "0.1.0", "the app in \(imageName) did not verify (codesign --verify --deep --strict).", true),
            ("image-other-cdhash", "0.1.0",
             "the app in \(imageName) is not the notarized app (its CandidateCDHashFull sha256 differs).", true),
            ("copy-gatekeeper-rejects", "0.1.0",
             "Gatekeeper did not accept the app in \(imageName) (source=Unnotarized Developer ID).", true),
            (nil, "0.0.9", "the app in \(imageName) says version 0.0.9, not 0.1.0.", true)] as [(String?, String, String, Bool)])
        func imageNotarizedStops(_ fault: String?, _ appVersion: String, _ sentence: String, _ attached: Bool) throws {
            let h = try notarizedHarness(appVersion: appVersion); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h, fault: fault)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            let calls = imageToolCalls(h, since: before)
            if attached {
                try #require(calls.count == 2 && calls[0].hasPrefix(attachLine("")) && calls[0].hasSuffix(" \(imageFile)"), "\(calls)")
                #expect(calls[1].hasPrefix("diskutil eject \(h.runnerTemp.path)/\(imageMountPrefix)"), "\(calls)")
            } else {
                #expect(calls.isEmpty, "no attach, so no detach: \(calls)")
                #expect(!h.calls.dropFirst(before).contains { $0.hasPrefix("codesign ") }, "nothing reached codesign")
            }
            #expect(try mountFolders(h).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("\(notarizedChecks)/\(imageName).sha256").path)) }

        /// An image that was signed but never stapled has no ticket: the stand-in's exit 65, and no attach.
        @Test func imageNotarizedStopsOnAnImageNobodyStapled() throws {
            let h = try notarizedHarness(staple: false); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: \(imageName) has no valid ticket (xcrun stapler validate).", "\(out.stderr)")
            #expect(h.calls.dropFirst(before).filter { !$0.hasPrefix("git ") }
                    == ["spctl --status", "xcrun stapler validate \(imageFile)"], "\(h.calls.dropFirst(before))") }

        /// The two hashes are not written, nor the checksum, when they differ: the evidence of an image that is not the app.
        @Test func imageNotarizedWritesNoCDHashFileWhenTheyDiffer() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let out = runImageNotarized(h, fault: "image-other-cdhash")
            #expect(out.exitCode == 1)
            let checked = h.repo.appendingPathComponent(notarizedChecks)
            let names = try FileManager.default.contentsOfDirectory(atPath: checked.path)
            #expect(!names.contains("cdhash.txt") && !names.contains("\(imageName).sha256") && !names.contains("gatekeeper-disk-image-app.txt"), "\(names)") }

        /// A hash codesign does not show is read as nothing, and says whose: the mounted app's by name in the image, the
        /// notarized app's by its path.
        @Test func imageNotarizedSaysWhoseHashItCouldNotRead() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let tool = h.repo.appendingPathComponent("\(imageApp)/Contents/MacOS/MacMosh")
            try FileManager.default.removeItem(at: tool)
            let theApp = runImageNotarized(h)
            #expect(theApp.exitCode == 1)
            #expect(lastLine(theApp.stderr) == "release-checks.sh: FAILED: could not read the CandidateCDHashFull sha256 of \(imageApp).", "\(theApp.stderr)")
            #expect(try !FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent(notarizedChecks).path).contains("cdhash.txt"))
            #expect(try mountFolders(h).isEmpty)
            // An image made from that app has no program to hash either: the mounted copy is the first read.
            let image = try makeCustomImage(h)
            stapleImage(h, image)
            let theImage = runImageNotarized(h, image: image)
            #expect(theImage.exitCode == 1)
            #expect(lastLine(theImage.stderr) == "release-checks.sh: FAILED: could not read the CandidateCDHashFull sha256 of MacMosh.app in \(imageName).", "\(theImage.stderr)") }

        /// The stage reads the CandidateCDHashFull line and not the CandidateCDHash line, which the stand-in prints too (its own
        /// choice, so that a script reading the wrong line is caught).
        @Test func imageNotarizedReadsTheFullHashFromTheStartOfALine() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let out = runImageNotarized(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let shown = try trashedScratchText(h)
            let short = try #require(shown.split(separator: "\n").first { $0.hasPrefix("CandidateCDHash sha256=") }, "\(shown)")
            let full = try #require(shown.split(separator: "\n").first { $0.hasPrefix("CandidateCDHashFull sha256=") }, "\(shown)")
            #expect(short.count < full.count)
            let written = try String(contentsOf: h.repo.appendingPathComponent("\(notarizedChecks)/cdhash.txt"), encoding: .utf8)
            #expect(written.contains(full.dropFirst("CandidateCDHashFull sha256=".count)) && !written.contains("CandidateCDHash"), "\(written)") }

        /// A MacMosh.app that is a link is not the app in the image, whatever it points at.
        @Test func imageNotarizedRefusesAnAppThatIsALink() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let image = try makeCustomImage(h, appLinkTo: h.repo.appendingPathComponent(imageApp).path)
            stapleImage(h, image)
            let out = runImageNotarized(h, image: image)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) did not verify (codesign --verify --deep --strict).", "\(out.stderr)")
            #expect(try mountFolders(h).isEmpty) }

        /// The hard rule: what codesign --display and spctl say names the certificate's owner. It goes to files and is never
        /// printed, on the passing run and on every failing one. The needles are also proven where the stage stops: for each
        /// fault, what the stand-ins wrote before it stopped holds them (`answers`: Gatekeeper's answer for the image, for the
        /// mounted app, and codesign's, each as far as the stage got), so no run passes because a needle was never written.
        @Test(arguments: [
            (nil, [true, true, true]), ("gatekeeper-off", [false, false, false]), ("validate-fails", [false, false, false]),
            ("image-gatekeeper-rejects", [true, false, false]), ("verify-fails", [true, false, false]),
            ("image-other-cdhash", [true, false, true]), ("copy-gatekeeper-rejects", [true, true, true]),
            ("eject-fails", [true, true, true]), ("image-other-cdhash eject-fails", [true, false, true])] as [(String?, [Bool])])
        func imageNotarizedKeepsTheOwnerOffTheTerminal(_ fault: String?, _ answers: [Bool]) throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let out = runImageNotarized(h, fault: fault)
            #expect((out.exitCode == 0) == (fault == nil), "\(fault ?? "none"): \(out.stderr)")
            let checked = h.repo.appendingPathComponent(notarizedChecks)
            for (file, written) in [("gatekeeper-disk-image.txt", answers[0]), ("gatekeeper-disk-image-app.txt", answers[1])] where written {
                let answer = try String(contentsOf: checked.appendingPathComponent(file), encoding: .utf8)
                #expect(answer.contains("origin=Stand-in Signer (TEAM000000)") && answer.contains("source="), "\(fault ?? "none") \(file): \(answer)")
            }
            if answers[2] {
                let shown = try trashedScratchText(h)
                for needle in ["Authority=Stand-in Signer", "TeamIdentifier=TEAM000000", "Executable=", "CandidateCDHash sha256=",
                               "CandidateCDHashFull sha256="] {
                    #expect(shown.contains(needle), "\(fault ?? "none"): the stand-in's codesign answer lacks \(needle), so this test could not fail: \(shown)")
                }
            }
            for (stream, text) in [("stdout", out.stdout), ("stderr", out.stderr)] {
                for forbidden in ownerNeedles {
                    #expect(!text.contains(forbidden), "\(fault ?? "none") \(stream) shows \(forbidden): \(text)")
                }
            } }

        /// Ruling 10: after a detach that failed the folder stays and the sentence says where; no passed line.
        @Test func imageNotarizedLeavesAFolderItCouldNotDetach() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h, fault: "eject-fails")
            #expect(out.exitCode == 1)
            let folders = try mountFolders(h)
            #expect(folders.count == 1, "\(folders)")
            let mount = "\(h.runnerTemp.path)/\(folders.first ?? "")"
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: could not detach \(imageName); it is still attached at \(mount).", "\(out.stderr)")
            #expect(out.stderr.components(separatedBy: "could not detach").count == 2, "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(imageToolCalls(h, since: before).filter { $0.hasPrefix("diskutil eject ") }.count == 1)
            #expect(try !FileManager.default.contentsOfDirectory(atPath: mount).isEmpty)
            #expect(!trashed(h).contains { $0.hasPrefix(imageMountPrefix) })
            let names = try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent(notarizedChecks).path)
            #expect(!names.contains("\(imageName).sha256"), "no checksum for an image that could not be closed: \(names)")
            // Only the mount folder stays; the folder of codesign's answers is tidied.
            #expect(try !FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).contains { $0.hasPrefix(scratchPrefix) }) }

        /// The same after a failed check: both sentences, once each and in that order.
        @Test func imageNotarizedSaysSoWhenTheDetachFailsAfterAFailedCheck() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let out = runImageNotarized(h, fault: "image-other-cdhash eject-fails")
            #expect(out.exitCode == 1)
            let folders = try mountFolders(h)
            #expect(folders.count == 1, "\(folders)")
            let mount = "\(h.runnerTemp.path)/\(folders.first ?? "")"
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(Array(lines.suffix(3)) == ["release-checks.sh: FAILED: the app in \(imageName) is not the notarized app (its CandidateCDHashFull sha256 differs).",
                                              "Error: stand-in: \(mount) is busy",
                                              "release-checks.sh: FAILED: could not detach \(imageName); it is still attached at \(mount)."], "\(out.stderr)") }

        /// An app whose Info.plist plutil cannot read says no version, even where plutil writes its error on stdout (as on the
        /// macos-15 runner): the error text is never taken for the version.
        @Test func imageNotarizedTakesNoVersionFromAPlistPlutilCannotRead() throws {
            let h = try imageHarness(link: true); defer { h.cleanUp() }
            stapleImage(h)
            let out = runImageNotarized(h, fault: "plutil-errors-on-stdout")
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "release-checks.sh: FAILED: the app in \(imageName) says version , not 0.1.0.", "\(out.stderr)")
            #expect(!out.stdout.contains("passed"), "\(out.stdout)")
            #expect(try mountFolders(h).isEmpty) }

        @Test func imageNotarizedRefusesAnImageNotNamedForItsVersion() throws {
            let h = try notarizedHarness(); defer { h.cleanUp() }
            let before = h.calls.count
            let out = runImageNotarized(h, version: "0.2.0")
            #expect(out.exitCode == 1)
            #expect(out.stderr == "release-checks.sh: FAILED: the disk image \(imageName) is not named MacMosh-0.2.0.dmg.\n", "\(out.stderr)")
            #expect(!h.calls.dropFirst(before).contains { $0.hasPrefix("hdiutil ") || $0.hasPrefix("diskutil ") || $0.hasPrefix("codesign ") || $0.hasPrefix("spctl ") }) }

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
                              ["notarized", "--app", app], ["download", "--app", app, "--out", "x"],
                              ["image-built", "--app", app, "--version", "0.1.0", "--out", "x"],
                              ["image-built", "--image", "x.dmg", "--version", "0.1.0", "--out", "x"],
                              ["image-built", "--image", "x.dmg", "--app", app, "--out", "x"],
                              ["image-built", "--image", "x.dmg", "--app", app, "--version", "0.1.0"],
                              ["image-built", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--check", "team"],
                              ["image-built", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--team"],
                              ["image-built", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--identity-sha1-file", "x"],
                              ["image-signed", "--app", app, "--version", "0.1.0", "--out", "x"],
                              ["image-signed", "--image", "x.dmg", "--version", "0.1.0", "--out", "x"],
                              ["image-signed", "--image", "x.dmg", "--app", app, "--out", "x"],
                              ["image-signed", "--image", "x.dmg", "--app", app, "--version", "0.1.0"],
                              ["image-signed", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--check", "team"],
                              ["image-signed", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--sdk", "26"],
                              ["image-notarized", "--app", app, "--version", "0.1.0", "--out", "x"],
                              ["image-notarized", "--image", "x.dmg", "--version", "0.1.0", "--out", "x"],
                              ["image-notarized", "--image", "x.dmg", "--app", app, "--out", "x"],
                              ["image-notarized", "--image", "x.dmg", "--app", app, "--version", "0.1.0"],
                              ["image-notarized", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--team"],
                              ["image-notarized", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--identity-sha1-file", "x"],
                              ["image-notarized", "--image", "x.dmg", "--app", app, "--version", "0.1.0", "--out", "x", "--check", "team"]] {
                let out = h.run(arguments, script: checks)
                #expect(out.exitCode == 2 && out.stderr == usage, "\(arguments): \(out.stderr)") }
            #expect(steps(h).isEmpty)
            // Not usage errors: the shape is right and the thing named is not there (pre-flight ruling P-7).
            try "not a folder\n".write(to: h.repo.appendingPathComponent("dist/c/afile"), atomically: true, encoding: .utf8)
            let file = h.run(["image-built", "--image", "dist/c/afile", "--app", "dist/c/afile", "--version", "0.1.0", "--out", "x"], script: checks)
            #expect(file.exitCode == 1 && file.stderr == "release-checks.sh: FAILED: dist/c/afile does not exist.\n", "\(file.stderr)")
            let none = h.run(["image-built", "--image", "dist/none/MacMosh-0.1.0.dmg", "--app", app, "--version", "0.1.0", "--out", "x"], script: checks)
            #expect(none.exitCode == 1 && none.stderr == "release-checks.sh: FAILED: dist/none/MacMosh-0.1.0.dmg does not exist.\n", "\(none.stderr)")
            let folder = h.run(["image-built", "--image", "dist/c", "--app", app, "--version", "0.1.0", "--out", "x"], script: checks)
            #expect(folder.exitCode == 1 && folder.stderr == "release-checks.sh: FAILED: dist/c is not a file.\n", "\(folder.stderr)")
            #expect(steps(h).isEmpty) }
    }
}
