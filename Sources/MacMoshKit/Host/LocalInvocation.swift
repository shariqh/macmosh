import Foundation

/// The host script run on the Mac you sit at, for desks on this Mac (issue #136). The script runs
/// straight from an argument list with `/bin/bash`: no ssh, no shell string to quote, nothing on
/// standard input.
public enum LocalInvocation {
    /// The desk server's socket, the same one the script uses on a remote Mac (`host/macmosh-host`,
    /// `MACMOSH_SOCKET`).
    public static let socket = "macmosh"

    /// Taken out of the app's own environment: the variables the host tests strip before they run the
    /// script (`HostHarness`), so a tmux the app was started inside, or a tmux setting, never reaches
    /// it; and the hook delay those tests set for themselves.
    public static let removing: Set<String> = ["TMUX", "TMUX_PANE", "TMUX_TMPDIR", "XDG_CONFIG_HOME", "MACMOSH_HOOK_DELAY"]

    /// The same limits as the remote calls: a status check (`StatusChecker.sshTimeLimit`), a desk
    /// command (`HostCommands.timeLimit`) and `install-agent` (`HostInstaller.timeLimit`).
    public static let statusTimeLimit: Duration = .seconds(15)
    public static let deskTimeLimit: Duration = .seconds(15)
    public static let agentTimeLimit: Duration = .seconds(30)

    /// The script file, `macmosh-host` in `paths.hostHome`. Nil when there is no `hostHome`.
    public static func script(_ paths: Paths) -> URL? {
        paths.hostHome?.appendingPathComponent("macmosh-host")
    }

    /// `/bin/bash`, the script, then `arguments`, each as it stands. Nil when there is no `hostHome`.
    public static func argv(_ paths: Paths, _ arguments: [String]) -> [String]? {
        script(paths).map { ["/bin/bash", $0.path] + arguments }
    }

    /// The variables set on top of the app's own: the script's folder and socket, pinned so a value
    /// the app was started with is never used. `socket` is for the host tests' throwaway socket; the
    /// app always uses the default. Nil when there is no `hostHome`.
    public static func environment(_ paths: Paths, socket: String = LocalInvocation.socket) -> [String: String]? {
        paths.hostHome.map { ["MACMOSH_HOME": $0.path, "MACMOSH_SOCKET": socket] }
    }

    /// Runs the script with `arguments` and reads the result with `LocalProbe`. A missing script file,
    /// or no `hostHome`, runs nothing and gives `.scriptMissing`, so no exit code is guessed at.
    public static func run(_ paths: Paths, _ arguments: [String], runner: CommandRunner, timeout: Duration,
                           socket: String = LocalInvocation.socket) async -> LocalOutcome {
        guard let file = script(paths), FileManager.default.fileExists(atPath: file.path),
              let argv = argv(paths, arguments), let env = environment(paths, socket: socket) else {
            return .scriptMissing
        }
        let result = await runner.run(argv[0], Array(argv.dropFirst()), environment: env,
                                      removing: removing, stdin: nil, timeout: timeout)
        return LocalProbe.classify(result)
    }
}
