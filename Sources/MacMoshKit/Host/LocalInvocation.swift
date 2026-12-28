import Foundation

/// How the app runs the host script on the Mac you sit at (desks on this Mac, #136): one argument list, no shell
/// string and no standard input, so a desk name reaches the script as it stands and nothing needs quoting.
public enum LocalInvocation {
    /// Variables the script must not see from the app's own environment: tmux's, so a local attach does not nest
    /// inside a tmux session the app or `macmosh` was started from, and the hook delay the host tests set.
    public static let removed = ["TMUX", "TMUX_PANE", "TMUX_TMPDIR", "XDG_CONFIG_HOME", "MACMOSH_HOOK_DELAY"]

    /// The remote limits: an ssh status call's (`StatusChecker`), `HostCommands.timeLimit` and
    /// `HostInstaller.timeLimit`.
    public static let statusTimeLimit: Duration = .seconds(15)
    public static let deskTimeLimit: Duration = .seconds(15)
    public static let installTimeLimit: Duration = .seconds(30)

    /// `hostHome/macmosh-host`; nil when there is no `hostHome`.
    public static func scriptFile(_ paths: Paths) -> URL? {
        paths.hostHome?.appendingPathComponent("macmosh-host")
    }

    /// The line that runs the script with `args`; nil when there is no `hostHome`. `/usr/bin/env -u` removes each
    /// variable of `removed` before it runs the rest (`man env`, macOS 27.3, read 26 December 2026), so the
    /// runners need no new parameter. `socket` is for the host test only; the app never passes it.
    public static func argv(_ paths: Paths, _ args: [String], socket: String = "macmosh") -> [String]? {
        guard let home = paths.hostHome, let script = scriptFile(paths) else { return nil }
        let removing = removed.flatMap { ["-u", $0] }
        return ["/usr/bin/env"] + removing
            + ["MACMOSH_HOME=\(home.path)", "MACMOSH_SOCKET=\(socket)", "/bin/bash", script.path] + args
    }

    /// Runs the script with `args`. nil when there is no `hostHome` or the script file is missing: the script is
    /// missing, and no exit code is guessed at. The runner is given no variables of its own, so `ProcessRunner` starts
    /// `env` with the app's own environment (`Spawn.mergedEnvironment` of nothing); `env -u` then removes the names
    /// in `removed` and the line sets `MACMOSH_HOME` and `MACMOSH_SOCKET` before the script runs.
    public static func run(_ paths: Paths, _ args: [String], runner: CommandRunner,
                           timeout: Duration) async -> CommandResult? {
        guard let script = scriptFile(paths), FileManager.default.fileExists(atPath: script.path),
              let argv = argv(paths, args) else { return nil }
        return await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil, timeout: timeout)
    }

    /// Where the app looks for tmux on this Mac besides `PATH`: Homebrew's folders, then the script's own
    /// `tools/bin`, which the script searches too since 0.17.0. Empty when there is no `hostHome`.
    public static func tmuxFolders(_ paths: Paths) -> [String] {
        guard let home = paths.hostHome else { return [] }
        return ToolFinder.extraFolders + [home.appendingPathComponent("tools/bin", isDirectory: true).path]
    }
}

/// What the app looks at on this Mac before the script runs; tests pass stand-ins.
public struct LocalLook: Sendable {
    public var scriptExists: @Sendable (Paths) -> Bool
    public var tmuxPath: @Sendable (Paths) -> String?

    public init(scriptExists: @escaping @Sendable (Paths) -> Bool, tmuxPath: @escaping @Sendable (Paths) -> String?) {
        self.scriptExists = scriptExists
        self.tmuxPath = tmuxPath
    }

    /// The real look: the script file in `hostHome`, and tmux on `PATH` or in `LocalInvocation.tmuxFolders`.
    public static let standard = LocalLook(
        scriptExists: { paths in
            guard let script = LocalInvocation.scriptFile(paths) else { return false }
            return FileManager.default.fileExists(atPath: script.path)
        },
        tmuxPath: { paths in
            ToolFinder.find("tmux", path: ProcessInfo.processInfo.environment["PATH"],
                            folders: LocalInvocation.tmuxFolders(paths))
        })
}
