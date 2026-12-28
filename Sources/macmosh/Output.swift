import ArgumentParser
import Foundation
import MacMoshKit

/// Prints a line to standard error.
func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

/// Says what went wrong with the saved workhorses in plain words, then ends the command with exit code 1.
func failing(_ error: Error) -> ExitCode {
    printError(StatusFormat.storeMessage(error))
    return ExitCode(1)
}

/// Saves what a check learned. A failure to save is a warning: the check's answer is still shown.
func save(_ results: [CheckResult], in store: WorkhorseStore) {
    for result in results {
        do { try store.absorb(result) } catch {
            printError("macmosh: could not save what was learned about \(result.workhorse.name): \(StatusFormat.storeMessage(error))")
        }
    }
}

/// The checker the commands use: the real `ssh` and the real hints from this Mac.
func makeChecker(paths: Paths) -> StatusChecker {
    let runner = ProcessRunner()
    return StatusChecker(runner: runner, paths: paths, hints: SystemHints(runner: runner))
}

/// The agent's actions for `desk … --json`, on the real `ssh`, the real hints and the saved remote Macs. A failure to
/// save what a check learned goes to standard error, as `save` does.
func agentActions() -> AgentActions {
    let paths = Paths.standard()
    return AgentActions(checker: makeChecker(paths: paths), commands: HostCommands(runner: ProcessRunner(), paths: paths),
                        store: WorkhorseStore(paths: paths), warn: { printError($0) })
}

/// Prints the action's one JSON line, then ends the command with its exit code. The line is written straight to
/// standard output, not through `print`'s buffer, so nothing is lost when the command exits (Ruling R14).
func printJSON(_ result: AgentResult) throws {
    FileHandle.standardOutput.write(Data((result.line + "\n").utf8))
    if result.exitCode != 0 { throw ExitCode(result.exitCode) }
}
