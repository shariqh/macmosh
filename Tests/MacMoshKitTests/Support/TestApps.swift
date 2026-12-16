import Foundation
@testable import MacMoshKit

/// Small stand-in MacMosh apps for the update suites: a bundle whose executable is a copy of `/usr/bin/true` and
/// whose `Contents/Resources/version.txt` names its version, so a test can tell two copies apart after a swap.
/// Made only in temporary folders.
enum TestApps {
    enum Signing { case none, adHoc }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    /// Makes the bundle at `app`, its parent folders included. `.adHoc` signs it with `codesign --sign -`, which
    /// needs no certificate; `.none` leaves the bundle unsigned (its executable keeps the copy's own signature).
    static func make(at app: URL, id: String = "io.github.shariqh.macmosh", version: String,
                     sign: Signing = .none) async throws {
        let fm = FileManager.default
        let contents = app.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        let info: [String: Any] = [
            "CFBundleIdentifier": id,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": "MacMosh",
            "CFBundlePackageType": "APPL",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("MacMosh"))
        try Data(version.utf8).write(to: resources.appendingPathComponent("version.txt"))
        // The stager refuses an app the group or others could write to, so the modes are set here rather than left
        // to the test process's umask: directories and the executable 0755, files 0644.
        for (item, mode) in [(app, 0o755), (contents, 0o755), (macOS, 0o755), (resources, 0o755),
                             (macOS.appendingPathComponent("MacMosh"), 0o755),
                             (contents.appendingPathComponent("Info.plist"), 0o644),
                             (resources.appendingPathComponent("version.txt"), 0o644)] {
            try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: item.path)
        }

        if sign == .adHoc {
            try await run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        }
    }

    /// What `Contents/Resources/version.txt` holds, or nil when it cannot be read.
    static func version(of app: URL) -> String? {
        let file = app.appendingPathComponent("Contents/Resources/version.txt")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Zips `app` with its folder name at the top, as the release does. Without `keepAttributes` no resource
    /// forks, extended attributes or access lists go in.
    static func zip(_ app: URL, to zip: URL, keepAttributes: Bool = false) async throws {
        let options = keepAttributes
            ? ["-c", "-k", "--keepParent"]
            : ["-c", "-k", "--norsrc", "--noextattr", "--noacl", "--keepParent"]
        try await run("/usr/bin/ditto", options + [app.path, zip.path])
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        let result = await ProcessRunner().run(tool, arguments, environment: [:], stdin: nil, timeout: .seconds(60))
        guard result.exitCode == 0, !result.timedOut else {
            throw Failure(description: "\(tool) exited \(result.exitCode): \(result.stderr)")
        }
    }
}
