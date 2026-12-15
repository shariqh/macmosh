import Foundation

/// The waiter of design section 4.4 step 6: constant `/bin/sh` text that the app starts just before it
/// quits. It changes no file. It waits for the old process to end, opens the installed app, waits for the
/// marker the new version removes as it starts (4.5), and if the marker stays, opens the old app from the
/// staged folder as the way back. Everything that varies arrives as an argument, never inside the text.
public enum UpdateWaiter {
    /// Half-second waits for the old process to end: 60 seconds.
    public static let exitPolls = 120
    /// Half-second waits for the marker to go: 30 seconds (design 10.3: may be tuned).
    public static let markerPolls = 60
    /// The only environment the waiter gets.
    public static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]

    /// The constant text. The app always uses the defaults; tests pass a stand-in `open` and fewer polls.
    public static func script(open: String = "/usr/bin/open", exitPolls: Int = UpdateWaiter.exitPolls,
                              markerPolls: Int = UpdateWaiter.markerPolls) -> String {
        let open = ShellQuote.posix(open)
        return """
        set -u
        [ "$#" -eq 4 ] || exit 64
        case $1 in ''|*[!0-9]*) exit 64 ;; esac
        pid=$1 app=$2 marker=$3 old=$4
        n=0
        while kill -0 "$pid" 2>/dev/null; do
            n=$((n + 1))
            [ "$n" -le \(exitPolls) ] || exit 75
            sleep 0.5
        done
        \(open) "$app"
        [ "$marker" = - ] && exit 0
        n=0
        while [ -e "$marker" ]; do
            n=$((n + 1))
            if [ "$n" -gt \(markerPolls) ]; then
                [ "$old" = - ] || \(open) "$old"
                exit 0
            fi
            sleep 0.5
        done
        exit 0

        """
    }

    /// [pid, installed path, marker path or "-", old app path or "-"].
    public static func arguments(pid: Int32, installed: URL, marker: URL?, old: URL?) -> [String] {
        [String(pid), installed.path, marker?.path ?? "-", old?.path ?? "-"]
    }
}

/// Starts the waiter. A protocol so the installer's tests start nothing.
public protocol WaiterLauncher: Sendable {
    func launch(_ script: String, arguments: [String]) throws
}

/// `/bin/sh` with `["-c", script, "macmosh-update-waiter"] + arguments`, the environment of
/// `UpdateWaiter.environment`, the folder `/`, and no terminal. It is started and never waited on, so it
/// goes on after the app has quit.
public struct ProcessWaiterLauncher: WaiterLauncher {
    public init() {}

    public func launch(_ script: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "macmosh-update-waiter"] + arguments
        process.environment = UpdateWaiter.environment
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
