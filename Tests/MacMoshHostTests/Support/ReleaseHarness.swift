import Foundation
import Testing

/// Runs copies of the release scripts in a throwaway repository, with stand-in tools first on `PATH` (issue #36).
///
/// Safety rules, kept in one place:
/// - `PATH` is `<root>/stubs:/usr/bin:/bin:/usr/sbin:/sbin`, and every tool that could sign, reach Apple, read the
///   keychain or reach GitHub (`codesign`, `xcrun`, `spctl`, `gh`, `curl`, `security`) is a stand-in there; `git`,
///   `ditto`, `lipo`, `otool`, `openssl`, `hdiutil`, `diskutil` and `sleep` are stand-ins too, so each call is written
///   to `calls.log` (the bodies are in ReleaseStandIns.swift; the `diskutil` image is a tar archive, and nothing is
///   mounted);
/// - `HOME`, `TMPDIR` and `RUNNER_TEMP` are inside the harness folder, so the Trash, the `mktemp` folders and every
///   private file are too;
/// - every `APPLE_*`, `MACMOSH_*`, `GH_*`, `GITHUB_*`, `RUNNER_*`, `STANDIN_*` and `GIT_*` variable the tests
///   inherit is dropped; `MACMOSH_SIGN_IDENTITY` and `MACMOSH_NOTARY_PROFILE` are made-up values, and no `APPLE_*`
///   is set unless a test passes one (`standInValues`);
/// - `GIT_CONFIG_NOSYSTEM=1` and `GIT_CONFIG_GLOBAL=/dev/null`, and the repository's `origin` is a bare repository
///   in the harness folder, so nothing reaches a real remote;
/// - `run` executes only `<root>/repo/scripts/<script>`, never the real checkout's scripts.
final class ReleaseHarness {
    /// `<temporaryDirectory>/macmosh-release-test-<8 hex>`.
    let root: URL
    /// The throwaway checkout; the scripts run here.
    var repo: URL { root.appendingPathComponent("repo") }
    /// `HOME`, so the Trash is `root/home/.Trash`.
    var home: URL { root.appendingPathComponent("home") }
    /// `RUNNER_TEMP`.
    var runnerTemp: URL { root.appendingPathComponent("runner-temp") }
    /// `STANDIN_REPLIES`: what the stand-in gh answers.
    var replies: URL { root.appendingPathComponent("replies") }
    /// One line per stand-in call, `<tool> <arguments>`, from `root/calls.log`.
    var calls: [String] {
        let text = (try? String(contentsOf: root.appendingPathComponent("calls.log"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// The seven made-up values of the plan's Global Constraints, for the scripts that read `APPLE_*`.
    static let standInValues: [String: String] = [
        "APPLE_DEVELOPER_ID_P12_BASE64": Data("stand-in p12".utf8).base64EncodedString(),
        "APPLE_DEVELOPER_ID_P12_PASSWORD": "stand-in-password",
        "APPLE_DEVELOPER_IDENTITY": "Stand-in Signer (TEAM000000)",
        "APPLE_TEAM_ID": "TEAM000000",
        "APPLE_NOTARY_PRIVATE_KEY_BASE64": Data("stand-in p8".utf8).base64EncodedString(),
        "APPLE_NOTARY_KEY_ID": "STANDINKEY",
        "APPLE_NOTARY_ISSUER_ID": "00000000-0000-4000-8000-0000000000aa",
    ]

    private var baseEnvironment: [String: String]
    private let scripts: [String]
    private let standInBuild: Bool
    private let diskImageLayout: Bool

    /// `scripts` names files under the real `scripts/`, copied into `repo/scripts/` with their mode; `standInBuild`
    /// writes the stand-in `scripts/build-app.sh`; `diskImageLayout` writes the made-up files of the disk image
    /// (`scripts/disk-image/layout.DS_Store` and `background.tiff`, and `App/Info.plist` with a made-up bundle
    /// identifier), which only the disk image tests ask for (issue #246).
    init(scripts: [String] = ["release.sh"], standInBuild: Bool = true, diskImageLayout: Bool = false) throws {
        self.scripts = scripts
        self.standInBuild = standInBuild
        self.diskImageLayout = diskImageLayout
        let hex = (0..<4).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-release-test-" + hex)
        var env = ProcessInfo.processInfo.environment
        for name in env.keys where ["APPLE_", "MACMOSH_", "GH_", "GITHUB_", "RUNNER_", "STANDIN_", "GIT_"].contains(where: { name.hasPrefix($0) }) {
            env.removeValue(forKey: name)
        }
        env["PATH"] = root.appendingPathComponent("stubs").path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOME"] = root.appendingPathComponent("home").path
        env["TMPDIR"] = root.appendingPathComponent("tmp").path
        env["RUNNER_TEMP"] = root.appendingPathComponent("runner-temp").path
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        env["GIT_CONFIG_GLOBAL"] = "/dev/null"
        for name in ["GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL"] {
            env[name] = "alex"
        }
        env["MACMOSH_SIGN_IDENTITY"] = "Stand-in Signer (TEAM000000)"
        env["MACMOSH_NOTARY_PROFILE"] = "stand-in-profile"
        env["STANDIN_LOG"] = root.appendingPathComponent("calls.log").path
        env["STANDIN_REPLIES"] = root.appendingPathComponent("replies").path
        baseEnvironment = env

        do { try setUp() } catch {
            cleanUp()   // a half-made harness leaves nothing behind
            throw error
        }
    }

    private func setUp() throws {
        let files = FileManager.default
        let real = HostHarness.repoRoot()
        for name in scripts where !files.isExecutableFile(atPath: real.appendingPathComponent("scripts/\(name)").path) {
            throw ReleaseHarnessError.setUp("scripts/\(name) is not an executable file in the checkout")
        }
        guard let jq = ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].first(where: { files.isExecutableFile(atPath: $0) }) else {
            throw ReleaseHarnessError.setUp("jq not found; the stand-in gh needs it for --jq")
        }
        for folder in ["stubs", "home", "tmp", "runner-temp", "replies", "repo/scripts", "repo/Sources/MacMoshKit", "repo/App"] {
            try files.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for (tool, body) in Self.stubs {
            try Self.write(body.replacingOccurrences(of: "@@JQ@@", with: jq),
                           to: root.appendingPathComponent("stubs/\(tool)"), executable: true)
        }

        // The throwaway checkout: copies of the real scripts, perhaps a stand-in build script, the version line and
        // the entitlements, committed as alex and pushed to a bare origin beside it.
        for name in scripts {
            try files.copyItem(at: real.appendingPathComponent("scripts/\(name)"),
                               to: repo.appendingPathComponent("scripts/\(name)"))
        }
        if standInBuild {
            try Self.write(Self.buildStandIn, to: repo.appendingPathComponent("scripts/build-app.sh"), executable: true)
        }
        try Self.write("    public static let version = \"0.1.0\"\n",
                       to: repo.appendingPathComponent("Sources/MacMoshKit/MacMoshKit.swift"), executable: false)
        try files.copyItem(at: real.appendingPathComponent("App/MacMosh.entitlements"),
                           to: repo.appendingPathComponent("App/MacMosh.entitlements"))
        try Self.write("dist/\n", to: repo.appendingPathComponent(".gitignore"), executable: false)
        if diskImageLayout {
            try files.createDirectory(at: repo.appendingPathComponent("scripts/disk-image"), withIntermediateDirectories: true)
            try Self.write("stand-in layout\n", to: repo.appendingPathComponent("scripts/disk-image/layout.DS_Store"), executable: false)
            try Self.write("stand-in picture\n", to: repo.appendingPathComponent("scripts/disk-image/background.tiff"), executable: false)
            try Self.write("""
                <?xml version="1.0" encoding="UTF-8"?>
                <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
                <plist version="1.0"><dict>
                <key>CFBundleIdentifier</key><string>io.example.macmosh</string>
                </dict></plist>

                """, to: repo.appendingPathComponent("App/Info.plist"), executable: false)
        }

        let origin = root.appendingPathComponent("origin.git")
        for (arguments, folder) in [(["init", "--bare", "-q", "-b", "main", origin.path], root),
                                    (["init", "-q", "-b", "main"], repo), (["add", "-A"], repo),
                                    (["commit", "-q", "-m", "the throwaway checkout"], repo),
                                    (["remote", "add", "origin", origin.path], repo),
                                    (["push", "-q", "origin", "main"], repo)] {
            let out = git(arguments, in: folder)
            guard out.exitCode == 0 else { throw ReleaseHarnessError.setUp("git \(arguments.joined(separator: " ")) failed") }
        }
    }

    /// Runs `root/repo/scripts/<script>` in `root/repo`. `fault` sets `STANDIN_FAULT`; a nil value in
    /// `environment` unsets that variable.
    func run(_ arguments: [String], script: String = "release.sh", fault: String? = nil,
             environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let path = repo.appendingPathComponent("scripts").appendingPathComponent(script)
        guard !script.contains("/"), FileManager.default.isExecutableFile(atPath: path.path), inside(path) else {
            Issue.record("the copy of \(script) is missing or outside the harness folder: \(path.path)")
            return (-1, "", "")
        }
        return execute(path.path, arguments, in: repo, environment: self.environment(fault, environment))
    }

    /// `/bin/bash <path>` in `root/repo`, for a workflow step's `run:` text cut out into a file in the harness.
    func runFile(_ path: URL, environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
        guard inside(path) else {
            Issue.record("\(path.path) is outside the harness folder")
            return (-1, "", "")
        }
        return execute("/bin/bash", [path.path], in: repo, environment: self.environment(nil, environment))
    }

    /// One stand-in, called directly in `root/repo` (its call is logged like any other).
    func standIn(_ tool: String, _ arguments: [String], fault: String? = nil,
                 environment: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let path = root.appendingPathComponent("stubs/\(tool)")
        guard !tool.contains("/"), FileManager.default.isExecutableFile(atPath: path.path) else {
            Issue.record("no stand-in \(tool)")
            return (-1, "", "")
        }
        return execute(path.path, arguments, in: repo, environment: self.environment(fault, environment))
    }

    /// A stand-in disk image at `image` holding what `folder` holds (both relative to the checkout), made the way
    /// make-disk-image.sh makes one (issue #276): a blank image, attached writable, the folder's contents copied in by
    /// the real `ditto`, ejected, and converted. Its four `diskutil` calls are logged like any other. The attach that
    /// writes .fseventsd/no_log is left out: the stand-in writes no .fseventsd unless the fault `fseventsd-logs` is set.
    func makeStandInImage(from folder: String, to image: String) throws {
        let name = UUID().uuidString
        let blank = root.appendingPathComponent("blank-\(name).dmg").path
        let mount = root.appendingPathComponent("fill-\(name)")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let steps: [[String]] = [["image", "create", "blank", "--format", "RAW", "--size", "100MiB", "--volumeName", "MacMosh", blank],
                                 ["image", "attach", "--nobrowse", "--mountPoint", mount.path, blank]]
        for arguments in steps {
            let out = standIn("diskutil", arguments)
            guard out.exitCode == 0 else { throw ReleaseHarnessError.setUp("diskutil \(arguments.joined(separator: " ")): \(out.stderr)") }
        }
        let copied = execute("/usr/bin/ditto", [repo.appendingPathComponent(folder).path, mount.path], in: repo, environment: baseEnvironment)
        guard copied.exitCode == 0 else { throw ReleaseHarnessError.setUp("ditto \(folder): \(copied.stderr)") }
        for arguments in [["eject", mount.path], ["image", "create", "from", "--format", "UDZO", blank, image]] {
            let out = standIn("diskutil", arguments)
            guard out.exitCode == 0 else { throw ReleaseHarnessError.setUp("diskutil \(arguments.joined(separator: " ")): \(out.stderr)") }
        }
    }

    /// The real git, not the stand-in, so the harness's own calls stay out of `calls`.
    func git(_ arguments: [String], in folder: URL? = nil) -> (exitCode: Int32, stdout: String) {
        let out = execute("/usr/bin/git", arguments, in: folder ?? repo, environment: baseEnvironment)
        return (out.exitCode, out.stdout)
    }

    func cleanUp() {
        guard root.lastPathComponent.hasPrefix("macmosh-release-test-") else { return }
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - Process plumbing

    private func inside(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
    }

    private func environment(_ fault: String?, _ changes: [String: String?]) -> [String: String] {
        var env = baseEnvironment
        if let fault { env["STANDIN_FAULT"] = fault }
        for (name, value) in changes { env[name] = value }
        return env
    }

    private func execute(_ executable: String, _ arguments: [String], in folder: URL, environment: [String: String])
        -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder

        // Output goes to files outside the checkout, so `git status` never sees them.
        let outURL = root.appendingPathComponent(".out-" + UUID().uuidString)
        let errURL = root.appendingPathComponent(".err-" + UUID().uuidString)
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        defer {
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.removeItem(at: errURL)
        }
        guard let outHandle = try? FileHandle(forWritingTo: outURL),
              let errHandle = try? FileHandle(forWritingTo: errURL) else {
            return (-1, "", "harness: cannot open output files")
        }
        process.standardOutput = outHandle
        process.standardError = errHandle
        process.standardInput = FileHandle.nullDevice

        do { try process.run() } catch {
            return (-1, "", "harness: \(error)")
        }
        let deadline = Date().addingTimeInterval(60)
        while process.isRunning {
            if Date() > deadline {
                process.terminate()
                Issue.record("\(URL(fileURLWithPath: executable).lastPathComponent) ran past 60 seconds")
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()
        try? outHandle.close()
        try? errHandle.close()
        let stdout = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        return (process.terminationStatus, stdout, stderr)
    }

    static func write(_ text: String, to url: URL, executable: Bool) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        if executable {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }
}

enum ReleaseHarnessError: Error {
    case setUp(String)
}
