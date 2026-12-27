import Foundation
import Testing

/// Runs `host/macmosh-host` against a throwaway tmux socket and a temporary HOME.
///
/// Safety rules, kept in one place:
/// - the socket name always starts with `macmosh-test-`, and `init` fails otherwise;
/// - `TMUX`, `TMUX_PANE`, `XDG_CONFIG_HOME` and `MACMOSH_HOME` are removed from the environment;
/// - `launchctl` and `stat` are stand-ins from the start, so nothing reaches the real ones; so is `id -un`;
/// - the argument-list `execute` refuses a list or environment that could reach another socket (see there).
final class HostHarness {
    struct Output {
        var exitCode: Int32
        var stdout: String
        var stderr: String
    }

    let home: URL
    let socket: String

    /// The folder holding the stand-in tools; it comes first on `PATH`.
    var stubFolder: URL { home.appendingPathComponent("stubs") }

    private var baseEnvironment: [String: String]

    init() throws {
        let hex = (0..<4).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        socket = "macmosh-test-" + hex
        guard socket.hasPrefix("macmosh-test-") else { throw HarnessError.badSocketName(socket) }

        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-host-test-" + hex)
        home = base
        try FileManager.default.createDirectory(at: base.appendingPathComponent("stubs"),
                                                withIntermediateDirectories: true)
        // The test process that owns this server, so a later run can tell a leftover from a live test (issue #429).
        try String(getpid()).write(to: base.appendingPathComponent(Self.ownerFile), atomically: true, encoding: .utf8)
        _ = Self.staleServersEnded

        var env = ProcessInfo.processInfo.environment
        for name in ["TMUX", "TMUX_PANE", "XDG_CONFIG_HOME", "MACMOSH_HOME", "TMUX_TMPDIR"] {
            env.removeValue(forKey: name)
        }
        env["HOME"] = base.path
        env["MACMOSH_SOCKET"] = socket
        // A desk server's closing hook waits a minute; a second is enough here.
        env["MACMOSH_HOOK_DELAY"] = "1"
        let inherited = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = base.appendingPathComponent("stubs").path + ":" + inherited
        baseEnvironment = env

        try stub("launchctl", script: """
            echo "$*" >> "$HOME/launchctl.log"
            exit 1
            """)
        try stub("stat", script: """
            if [ "$1" = "-f" ] && [ "$2" = "%Su" ] && [ "$3" = "/dev/console" ]; then
                echo tester
                exit 0
            fi
            exec /usr/bin/stat "$@"
            """)
        // The account the script runs as is tester too, so the account at the screen is this one.
        try stub("id", script: """
            if [ "$1" = "-un" ]; then
                echo tester
                exit 0
            fi
            exec /usr/bin/id "$@"
            """)
    }

    /// Sets one variable for every later call. Set it before `start`: the desk server hands its
    /// environment to the shells inside the desks.
    func setEnvironment(_ name: String, _ value: String) {
        baseEnvironment[name] = value
    }

    /// Removes every variable whose name starts with `prefix`, for every later call (set before `start`, as above).
    /// The clone tests drop `GIT_`, so the desk's git reads nothing of the test Mac's own git settings.
    func removeEnvironment(prefix: String) {
        for name in baseEnvironment.keys where name.hasPrefix(prefix) { baseEnvironment.removeValue(forKey: name) }
    }

    var scriptURL: URL { Self.repoRoot().appendingPathComponent("host/macmosh-host") }

    /// The `MACMOSH_HOST_VERSION=` line of the script.
    var scriptVersion: String {
        let text = (try? String(contentsOf: scriptURL, encoding: .utf8)) ?? ""
        for line in text.split(separator: "\n") where line.hasPrefix("MACMOSH_HOST_VERSION=") {
            return String(line.dropFirst("MACMOSH_HOST_VERSION=".count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return ""
    }

    /// An executable stand-in placed first on `PATH`. `script` is the body; a `#!/bin/bash` line is added.
    func stub(_ tool: String, script: String) throws {
        let url = stubFolder.appendingPathComponent(tool)
        let body = script.hasPrefix("#!") ? script : "#!/bin/bash\n" + script
        try (body.hasSuffix("\n") ? body : body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    func run(_ arguments: [String], stdin: String? = nil) -> (exitCode: Int32, stdout: String, stderr: String) {
        let out = execute(scriptURL.path, arguments, stdin: stdin)
        return (out.exitCode, out.stdout, out.stderr)
    }

    /// Runs tmux, always with `-L <socket>`.
    func tmux(_ arguments: [String]) -> (exitCode: Int32, stdout: String) {
        let out = execute("/usr/bin/env", ["tmux", "-L", socket] + arguments, stdin: nil)
        return (out.exitCode, out.stdout)
    }

    /// Copies the script to `<home>/.macmosh/macmosh-host`.
    func installScriptInHome() throws {
        let folder = home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("macmosh-host")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: scriptURL, to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
    }

    /// `/bin/sh -c`, with the same environment as `run`.
    func shell(_ commandLine: String) -> (exitCode: Int32, stdout: String, stderr: String) {
        let out = execute("/bin/sh", ["-c", commandLine], stdin: nil)
        return (out.exitCode, out.stdout, out.stderr)
    }

    /// Stops the throwaway tmux server, ends what it left running, and removes the temporary folder.
    func cleanUp() {
        guard socket.hasPrefix("macmosh-test-") else { return }
        // The server's children are found through it, so they are read while it still runs. Only those
        // with a terminal are of interest: a job the server ran for a hook has none and ends by itself.
        let children = serverPid().map(terminalChildren(of:)) ?? []
        _ = tmux(["kill-server"])
        endLeftovers(children)
        // tmux leaves its socket file behind after kill-server; this one is ours, so remove it.
        let uid = getuid()
        let socketFile = "/private/tmp/tmux-\(uid)/\(socket)"
        let plain = "/tmp/tmux-\(uid)/\(socket)"
        for path in [socketFile, plain] where FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }
        try? FileManager.default.removeItem(at: home)
    }

    /// The file in the harness folder that holds the owning test process's ID.
    static let ownerFile = ".macmosh-test-owner"

    /// The leftovers of earlier runs, ended once per test process, before its first harness starts a server.
    private static let staleServersEnded: [String] = endStaleServers()

    /// Ends the tmux servers that earlier test runs left behind, and removes their sockets and folders (issue #429).
    /// The script turns `exit-empty` off, so a test server whose test process was stopped before `cleanUp` stays up
    /// for ever. A server counts as left behind only when its socket is named `macmosh-test-<8 hex>`, its harness
    /// folder holds an owner file, and that process no longer exists; any other server is left alone. Returns the
    /// socket names it ended.
    static func endStaleServers(socketFolder: String = "/private/tmp/tmux-\(getuid())",
                                tempFolder: URL = FileManager.default.temporaryDirectory) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: socketFolder)) ?? []
        var ended: [String] = []
        for name in names.sorted() where name.range(of: #"^macmosh-test-[0-9a-f]{8}$"#, options: .regularExpression) != nil {
            let folder = tempFolder.appendingPathComponent("macmosh-host-test-" + name.dropFirst("macmosh-test-".count))
            guard let text = try? String(contentsOf: folder.appendingPathComponent(ownerFile), encoding: .utf8),
                  let owner = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), owner > 1,
                  kill(owner, 0) == -1, errno == ESRCH else { continue }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["tmux", "-L", name, "kill-server"]
            var env = ProcessInfo.processInfo.environment
            for variable in ["TMUX", "TMUX_PANE", "TMUX_TMPDIR"] { env.removeValue(forKey: variable) }
            process.environment = env
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { continue }
            let deadline = Date().addingTimeInterval(5)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
            if process.isRunning { process.terminate(); continue }
            try? FileManager.default.removeItem(atPath: socketFolder + "/" + name)
            try? FileManager.default.removeItem(at: folder)
            ended.append(name)
        }
        return ended
    }

    /// Ends the processes a test's tmux server left running. Its panes' shells go by themselves when the
    /// server does. A process that stays keeps its terminal device, and a Mac has a fixed number of those:
    /// a shell tmux discarded with its window can wait for ever for a terminal nobody holds (issue 223),
    /// and a process may take no notice of a hang-up. Only a process recorded as this server's child is
    /// touched, and only while it has a terminal and no parent but launchd (1). Each is given a second to
    /// go, then a hang-up and another second, then it is killed.
    private func endLeftovers(_ recorded: [pid_t]) {
        var left = recorded
        for signal in [nil, SIGHUP, SIGKILL] as [Int32?] {
            if let signal {
                for pid in left {
                    // ps pads the terminal's name, so the line is split at spaces and at its end.
                    let f = shell("ps -o ppid=,tty= -p \(pid)").stdout.split(whereSeparator: { $0 == " " || $0 == "\n" })
                    if f.count == 2, f[0] == "1", f[1] != "??" { kill(pid, signal) }
                }
            }
            let deadline = Date().addingTimeInterval(1)
            while true {
                left = left.filter { kill($0, 0) == 0 }
                if left.isEmpty { return }
                if Date() > deadline { break }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
    }

    // MARK: - Process plumbing

    /// Runs one argument list as the app's runners do: `argv[0]` is the program, with no standard input.
    /// `environment` goes over the harness's own, its values winning; the harness has removed `TMUX` and
    /// `TMUX_PANE`, so a test that wants them gives them here.
    ///
    /// A list is built by the app's code, so it could name the real `macmosh` server. Before anything runs this entry
    /// point refuses, with an issue and exit code -1: a `MACMOSH_SOCKET=` word other than the harness's own socket; a
    /// list that starts with `/usr/bin/env` and names the script (`macmosh-host`) with no such word; and an
    /// `environment` that sets `MACMOSH_SOCKET`, `MACMOSH_HOME`, `HOME` or `PATH`, or a `TMUX_TMPDIR` outside the
    /// harness's folder.
    func execute(_ argv: [String], environment: [String: String], limit: TimeInterval = 60) -> Output {
        if let why = refusal(argv, environment) {
            Issue.record("the harness refused \(why)")
            return Output(exitCode: -1, stdout: "", stderr: "harness: refused \(why)")
        }
        return execute(argv[0], Array(argv.dropFirst()), stdin: nil, limit: limit, overriding: environment)
    }

    /// Why `execute(_:environment:limit:)` must not run `argv` with `environment`, or nil. Names only, never a value
    /// from the environment.
    private func refusal(_ argv: [String], _ environment: [String: String]) -> String? {
        let own = "MACMOSH_SOCKET=" + socket
        let sockets = argv.filter { $0.hasPrefix("MACMOSH_SOCKET=") }
        if sockets.contains(where: { $0 != own }) { return "a socket that is not its own" }
        if argv.first == "/usr/bin/env", argv.contains(where: { ($0 as NSString).lastPathComponent == "macmosh-host" }),
           sockets.isEmpty {
            return "the script with no socket"
        }
        for name in ["MACMOSH_SOCKET", "MACMOSH_HOME", "HOME", "PATH"] where environment[name] != nil {
            return "an environment that sets \(name)"
        }
        // A test may give `TMUX_TMPDIR` to see that the local line removes it; only a folder in the harness's own is
        // taken, so tmux can find no server but its own there even if it leaked.
        if let folder = environment["TMUX_TMPDIR"],
           !URL(fileURLWithPath: folder).standardizedFileURL.path.hasPrefix(home.standardizedFileURL.path + "/") {
            return "an environment that sets TMUX_TMPDIR outside the harness's folder"
        }
        return nil
    }

    /// Every call goes through here. `limit` is in seconds; a test of the limit itself passes a short one.
    func execute(_ executable: String, _ arguments: [String], stdin: String?, limit: TimeInterval = 60,
                 overriding: [String: String] = [:]) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = baseEnvironment.merging(overriding) { $1 }
        process.currentDirectoryURL = home

        // Output goes to files, not pipes: a tmux server that outlives the script would keep a pipe open.
        let outURL = home.appendingPathComponent(".out-" + UUID().uuidString)
        let errURL = home.appendingPathComponent(".err-" + UUID().uuidString)
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        defer {
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.removeItem(at: errURL)
        }
        guard let outHandle = try? FileHandle(forWritingTo: outURL),
              let errHandle = try? FileHandle(forWritingTo: errURL) else {
            return Output(exitCode: -1, stdout: "", stderr: "harness: cannot open output files")
        }
        process.standardOutput = outHandle
        process.standardError = errHandle

        let inPipe = Pipe()
        process.standardInput = inPipe

        do { try process.run() } catch {
            return Output(exitCode: -1, stdout: "", stderr: "harness: \(error)")
        }
        if let stdin, let data = stdin.data(using: .utf8) {
            try? inPipe.fileHandleForWriting.write(contentsOf: data)
        }
        try? inPipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(limit)
        var ended = true
        while process.isRunning {
            if Date() > deadline {
                let call = ([URL(fileURLWithPath: executable).lastPathComponent] + arguments.prefix(1))
                    .joined(separator: " ")
                Issue.record("\(call) ran past \(String(format: "%g", limit)) seconds")
                ended = stop(process)
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        // Only a call that has ended is waited for, so a call that outlives even SIGKILL cannot hold the run up.
        if ended { process.waitUntilExit() }
        try? outHandle.close()
        try? errHandle.close()

        let stdout = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        return Output(exitCode: ended ? process.terminationStatus : -1, stdout: stdout, stderr: stderr)
    }

    /// Ends a call that ran past its limit, with what it started in its process group (a tmux client, a sleep).
    /// The script ignores SIGTERM while it makes a view, and a trap waits for the command in front to finish
    /// (man bash, SIGNALS), so SIGKILL follows two seconds later. Only the call's own process, or the group it
    /// leads, is signalled. `Process` has no setting for a process group, but each call has led a group of its
    /// own (seen in HarnessTimeLimitTests on this Mac); if one does not, only its own process is signalled.
    /// Returns whether the call has ended.
    private func stop(_ process: Process) -> Bool {
        let pid = process.processIdentifier
        let target = getpgid(pid) == pid ? -pid : pid
        kill(target, SIGTERM)
        var until = Date().addingTimeInterval(2)
        while process.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.02) }
        // A child may ignore SIGTERM as the script can, so the group is killed even when the script has gone.
        if target < 0 || process.isRunning { kill(target, SIGKILL) }
        until = Date().addingTimeInterval(5)
        while process.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.02) }
        return !process.isRunning
    }

    static func repoRoot() -> URL {
        let file = #filePath
        // <root>/Tests/MacMoshHostTests/Support/HostHarness.swift
        return URL(fileURLWithPath: file)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The functions `names` cut from `host/macmosh-host` as they are, after a `set -u` line, so a test can run the
    /// very command lines the script runs. Each one must start with "name() {" and end with a "}" line of its own.
    static func scriptFunctions(_ names: [String]) throws -> String {
        let text = try String(contentsOf: repoRoot().appendingPathComponent("host/macmosh-host"), encoding: .utf8)
        var script = "set -u\n"
        for name in names {
            guard let body = text.components(separatedBy: "\n\(name)() {\n").dropFirst().first?
                .components(separatedBy: "\n}\n").first else { throw HarnessError.noSuchFunction(name) }
            script += "\(name)() {\n\(body)\n}\n"
        }
        return script
    }
}

enum HarnessError: Error {
    case badSocketName(String)
    case timedOut
    case noSuchFunction(String)
}

/// Checks `condition` every tenth of a second; throws when `seconds` run out.
func waitFor(seconds: Double, _ condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return }
        Thread.sleep(forTimeInterval: 0.1)
    }
    if condition() { return }
    throw HarnessError.timedOut
}
