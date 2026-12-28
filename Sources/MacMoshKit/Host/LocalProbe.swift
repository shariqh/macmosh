import Foundation

/// Reads the answer of the script run on this Mac (desks on this Mac, #136). Only the exit code and the time-out
/// count. It never uses `SSHProbe.classify`, which reads ssh's words in standard error: no ssh ran, so a line such
/// as "Connection refused" from the script is the script's own and is kept as it stands.
public enum LocalProbe {
    public static func classify(_ result: CommandResult) -> ProbeOutcome {
        if result.timedOut { return .timedOut }
        if result.exitCode == 0 { return .ok(stdout: result.stdout) }
        return .remoteFailed(exitCode: result.exitCode, stderr: result.stderr)
    }
}
