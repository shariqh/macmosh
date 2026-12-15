import Foundation

/// What a finished command left behind.
public struct CommandResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

/// Runs a program and collects its output. Tests swap in a stand-in.
///
/// `environment` is added to the app's own environment. `removing` names variables taken out after
/// that, so a program can run without one the app was started with (the host script on this Mac,
/// issue #136). A runner that starts real programs implements both; a stand-in that never looks at
/// the environment may implement only the first.
public protocol CommandRunner: Sendable {
    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             stdin: Data?, timeout: Duration) async -> CommandResult
    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             removing: Set<String>, stdin: Data?, timeout: Duration) async -> CommandResult
}

extension CommandRunner {
    /// For stand-ins only: they start no program, so there is nothing to take variables out of.
    public func run(_ executable: String, _ arguments: [String], environment: [String: String],
                    removing: Set<String>, stdin: Data?, timeout: Duration) async -> CommandResult {
        await run(executable, arguments, environment: environment, stdin: stdin, timeout: timeout)
    }
}

/// Hands the terminal to a child program and waits for it to finish. `environment` and `removing`
/// work as in `CommandRunner`.
public protocol InteractiveRunner: Sendable {
    func runAttached(_ argv: [String], environment: [String: String]) async -> Int32
    func runAttached(_ argv: [String], environment: [String: String], removing: Set<String>) async -> Int32
}

extension InteractiveRunner {
    /// For stand-ins only, as in `CommandRunner`.
    public func runAttached(_ argv: [String], environment: [String: String], removing: Set<String>) async -> Int32 {
        await runAttached(argv, environment: environment)
    }
}
