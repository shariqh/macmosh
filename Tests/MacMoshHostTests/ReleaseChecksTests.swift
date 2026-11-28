import CryptoKit
import Foundation
import Testing

private let usage = """
    usage: scripts/release-checks.sh built --app <MacMosh.app> --version <X.Y.Z> --sdk <X.Y|record> [--check <name>]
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

        @Test func builtRunsOneCheckWhenAsked() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["built", "--app", app, "--version", "0.1.0", "--sdk", "15.5", "--check", "sdk"], script: checks)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "release-checks.sh: built: sdk passed")
            #expect(steps(h) == ["otool -l \(app)/Contents/MacOS/MacMosh", "otool -l \(app)/Contents/Helpers/macmosh"]) }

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
                              ["signed", "--app", app, "--version", "0.1.0", "--out", "dist/c/checks", "--check", "identity"],
                              ["signed", "--app", app, "--version", "0.1.0", "--out", "dist/c/checks", "--check", "team"],
                              ["notarized", "--app", app], ["download", "--app", app, "--out", "x"]] {
                let out = h.run(arguments, script: checks)
                #expect(out.exitCode == 2 && out.stderr == usage, "\(arguments): \(out.stderr)") }
            #expect(steps(h).isEmpty) }
    }
}
