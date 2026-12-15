import Foundation

/// What a run of the host script on this Mac means (issue #136). No ssh is involved, so there are
/// no sign-in, key or network outcomes.
public enum LocalOutcome: Sendable, Equatable {
    /// The script exited 0.
    case ok(stdout: String)
    /// There is no script file to run, so nothing ran.
    case scriptMissing
    /// The run was stopped at its time limit.
    case timedOut
    /// The script, or bash before it, exited with a code other than 0. `stderr` is its own message.
    case scriptFailed(exitCode: Int32, stderr: String)
}

/// Reads the result of a local run by its exit code and time-out only. It never uses
/// `SSHProbe.classify`, which reads ssh's error text anywhere in standard error: the script's own
/// message could hold the same words.
public enum LocalProbe {
    public static func classify(_ result: CommandResult) -> LocalOutcome {
        if result.timedOut { return .timedOut }
        if result.exitCode == 0 { return .ok(stdout: result.stdout) }
        return .scriptFailed(exitCode: result.exitCode, stderr: result.stderr)
    }
}
