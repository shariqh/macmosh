import Foundation

/// Why a desk command on the workhorse didn't work. The first five and the two after them are
/// the workhorse script's exit codes 6, 7, 4, (no projects folder, which is checked here) and 3 and 5.
public enum HostCommandError: Error, Equatable {
    /// Exit code 6: a bad desk name, folder or startup command.
    case badInput
    /// Exit code 7: a desk with that name is already there.
    case alreadyExists
    /// Exit code 4: no such desk.
    case noSuchDesk
    /// The workhorse has no projects folder saved, so there is nothing to list.
    case noProjectsFolder
    /// Exit code 3: nobody is logged in at the workhorse's screen, so the desk server can't start.
    case nobodyLoggedIn
    /// Exit code 5: the desk server didn't start.
    case serverDidNotStart
    /// Exit code 8 (script 0.14.0, issue #218): the folder to clone into is already there.
    case folderExists
    /// Exit code 9 (script 0.14.0, issue #218): git isn't installed on the remote Mac.
    case gitMissing
    /// Anything else, in plain words. `exitCode` is the script's, or 255 when ssh itself didn't get through.
    case failed(exitCode: Int32, message: String)
}

/// What a window is to be named: a name, or after the program running in it, as tmux names it (`--auto`).
public enum WindowNaming: Sendable, Equatable {
    case named(WindowName)
    case afterItsProgram
}

/// Why naming a window didn't work, besides `HostCommandError`.
public enum WindowNameError: Error, Equatable {
    /// Exit code 4 with the script's own line for it: the window is not one of the desk's windows now.
    case windowClosed

    /// The script's line for it (0.11.0), on its own line of standard error, and the app's words too.
    static let closedLine = "That window has closed."
}

/// How much of a window's history to read (issue #184): the last N lines of it, then the visible screen, or all of it.
public enum HistoryAmount: Sendable, Equatable {
    case lines(Int)
    case all

    /// What a fetch reads when nothing is said: 2,000 lines (design question 4, the recommended answer).
    public static let standard = HistoryAmount.lines(2000)
    /// The most `--lines` takes: seven digits, as the script checks.
    public static let maxLines = 9_999_999

    /// The amount from `--lines` and `--all` as typed, checked before any check or ssh.
    public static func chosen(lines: Int?, all: Bool) throws -> HistoryAmount {
        if lines != nil && all { throw HistoryUsageError.linesAndAll }
        if all { return .all }
        guard let lines else { return .standard }
        guard (1...maxLines).contains(lines) else { throw HistoryUsageError.linesOutOfRange }
        return .lines(lines)
    }
}

/// A mistake in how `macmosh desk history` was typed. The text says what to type instead.
public enum HistoryUsageError: Error, Equatable, CustomStringConvertible {
    case linesAndAll
    case linesOutOfRange

    public var description: String {
        switch self {
        case .linesAndAll: return "Give --lines or --all, not both."
        case .linesOutOfRange: return "--lines takes a whole number from 1 to \(HistoryAmount.maxLines)."
        }
    }
}

/// Why reading a window's history didn't work, besides `HostCommandError` and `WindowNameError.windowClosed`.
public enum HistoryError: Error, Equatable {
    /// Exit code 10 (script 0.15.0): a full-screen program shows in the window, and there is no history from before it.
    case fullScreen
    /// Exit code 2 with the usage text of a script that has no `history` command.
    case scriptTooOld
}

/// The desk commands, run on a workhorse through the workhorse script. Every call is one batch ssh
/// to `address`, which is where a status check just got its answer. Nothing here is checked for
/// readiness: `DeskFlow` does that first.
public struct HostCommands: Sendable {
    /// One call gets this long. ssh's own connect limit is 5 seconds (`SSHInvocation`); the script
    /// may wait up to 5 more for the desk server.
    static let timeLimit: Duration = .seconds(15)

    private let runner: CommandRunner
    private let paths: Paths

    public init(runner: CommandRunner, paths: Paths) {
        self.runner = runner
        self.paths = paths
    }

    /// The script's arguments for a new desk, in this order: `--reopen` or `--no-reopen`, always one of
    /// the two, so the result never rests on the script's own default; then `--keep`, `--permanent`,
    /// `--window-name <name>` (script 0.12.0, issue 163) and `--command <text>`, each only when asked for. An empty
    /// command is no command. `SSHInvocation.hostCommand` quotes each one once for the remote shell, so the
    /// folder, the window's name and the command arrive exactly as given. A repository's address (script 0.14.0,
    /// issue #218) goes last, as `--clone <address>`.
    public static func newDeskArguments(name: DeskName, folder: String, reopen: Bool, keep: Bool,
                                        permanent: Bool, command: String?, windowName: String? = nil,
                                        clone: String? = nil) -> [String] {
        var args = ["desk-new", name.value, folder]
        args.append(reopen ? "--reopen" : "--no-reopen")
        if keep { args.append("--keep") }
        if permanent { args.append("--permanent") }
        if let windowName { args += ["--window-name", windowName] }
        if let command, !command.isEmpty { args += ["--command", command] }
        if let clone { args += ["--clone", clone] }
        return args
    }

    public func newDesk(on w: Workhorse, address: String, name: DeskName, folder: String,
                        reopen: Bool, keep: Bool, permanent: Bool, command: String?,
                        windowName: String? = nil, clone: String? = nil) async throws {
        _ = try await run(w, address, Self.newDeskArguments(name: name, folder: folder, reopen: reopen,
                                                            keep: keep, permanent: permanent, command: command,
                                                            windowName: windowName, clone: clone))
    }

    /// Removes the desk's definition. Its open session is closed only with `kill`.
    public func removeDesk(on w: Workhorse, address: String, name: DeskName, kill: Bool) async throws {
        _ = try await run(w, address, ["desk-remove", name.value] + (kill ? ["--kill"] : []))
    }

    /// Renames a desk. It keeps its windows, what runs in them and the rest of its definition.
    public func renameDesk(on w: Workhorse, address: String, from old: DeskName, to new: DeskName) async throws {
        _ = try await run(w, address, ["desk-rename", old.value, new.value])
    }

    public func newWindow(on w: Workhorse, address: String, desk: DeskName) async throws {
        _ = try await run(w, address, ["window-new", desk.value])
    }

    /// The script's arguments for naming one window (script 0.11.0, issue 144): the desk, the window by its id,
    /// then the name as one argument, or `--auto` to give the name back to tmux. `SSHInvocation.hostCommand` quotes
    /// each once, so a name with spaces arrives as typed.
    public static func nameWindowArguments(desk: DeskName, window id: String, to naming: WindowNaming) -> [String] {
        switch naming {
        case .named(let name): return ["window-name", desk.value, id, name.value]
        case .afterItsProgram: return ["window-name", desk.value, id, "--auto"]
        }
    }

    /// Names a window of a desk, or lets it follow its program's name again. The script's exit code 4 with its
    /// own sentence for it is `WindowNameError.windowClosed`; any other exit code 4 is `noSuchDesk`.
    public func nameWindow(on w: Workhorse, address: String, desk: DeskName, window id: String,
                           to naming: WindowNaming) async throws {
        let outcome = try await call(w, address, Self.nameWindowArguments(desk: desk, window: id, to: naming)).outcome
        if case .remoteFailed(4, let stderr) = outcome,
           stderr.split(whereSeparator: \.isNewline).contains(where: { $0 == WindowNameError.closedLine }) {
            throw WindowNameError.windowClosed
        }
        if case .ok = outcome { return }
        throw Self.error(for: outcome)
    }

    /// The names of the folders inside the workhorse's projects folder, sorted by the workhorse.
    /// The folder is sent as saved, so a leading `~` is expanded on the workhorse.
    public func folders(on w: Workhorse, address: String) async throws -> [String] {
        guard let projects = w.projectsFolder, !projects.isEmpty else { throw HostCommandError.noProjectsFolder }
        let out = try await run(w, address, ["folders", projects])
        return out.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    }

    // MARK: Reading a window's history (issue #184)

    /// The script's arguments for reading one window's history (script 0.15.0): the desk, the window by its id, then
    /// `--lines N` or `--all`, always one of the two. N is written from an `Int`, so it never has a leading zero.
    public static func historyArguments(desk: DeskName, window id: String, amount: HistoryAmount) -> [String] {
        switch amount {
        case .lines(let n): return ["history", desk.value, id, "--lines", String(n)]
        case .all: return ["history", desk.value, id, "--all"]
        }
    }

    /// How long a history fetch may take. Both are placeholders until a fetch over a slow link has been measured
    /// (design task 8).
    static func historyTimeLimit(for amount: HistoryAmount) -> Duration {
        switch amount {
        case .lines: return .seconds(120)
        case .all: return .seconds(600)
        }
    }

    /// The script's size limit for one fetch, in bytes (`MM_HISTORY_CAP` in the script; a placeholder until a fetch has
    /// been measured). Text larger than this is refused here too, in case a different script sent it. It does not
    /// bound memory: `ProcessRunner` has already collected the whole output.
    static let historyCap = 33_554_432
    /// The script's sentence for a fetch over the cap, and the app's words too.
    static let historyTooLarge = "That window's history is too large to fetch at once. Fetch fewer lines with --lines."
    /// The first line of the usage text a script prints for a command it doesn't have (`usage` in `host/macmosh-host`,
    /// exit 2), so a script older than 0.15.0.
    static let usageLine = "usage: macmosh-host <subcommand>"

    /// Reads one window's history: its text, cleaned and with the blank lines at its end dropped, or "" when nothing is
    /// left. The whole output is collected before anything is returned, so a dropped link ends in an error, never in a
    /// copy that looks whole. No compression is asked for (design task 9).
    public func history(on w: Workhorse, address: String, desk: DeskName, window id: String,
                        amount: HistoryAmount) async throws -> String {
        let limit = Self.historyTimeLimit(for: amount)
        let ended = try await call(w, address, Self.historyArguments(desk: desk, window: id, amount: amount), timeout: limit)
        switch ended.outcome {
        case .ok(let stdout):
            guard stdout.utf8.count <= Self.historyCap else {
                throw HostCommandError.failed(exitCode: 1, message: Self.historyTooLarge)
            }
            return Self.trimmed(Self.cleaned(stdout))
        case .remoteFailed(10, _):
            throw HistoryError.fullScreen
        case .remoteFailed(4, let stderr) where Self.hasLine(stderr, WindowNameError.closedLine):
            throw WindowNameError.windowClosed
        case .remoteFailed(2, let stderr) where Self.hasLine(stderr, Self.usageLine):
            throw HistoryError.scriptTooOld
        case .timedOut where ended.timedOut:
            // Stopped here at the limit: the sentence names the limit used. ssh's own connect time-out keeps the
            // words of every other call.
            throw HostCommandError.failed(exitCode: 255, message: Self.noAnswer(within: limit))
        default:
            throw Self.error(for: ended.outcome)
        }
    }

    /// The text without control characters, so nothing from the remote Mac can act on the person's terminal. It works
    /// on Unicode scalars, not `Character`s, since "\r\n" is one `Character`. Dropped: U+0000 to U+001F but tab and
    /// newline, U+007F, and U+0080 to U+009F. Whether `capture-pane` without `-e` can pass a raw escape through is
    /// unverified, so this runs whatever tmux does.
    static func cleaned(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09, 0x0A: kept.append(scalar)
            case 0x00...0x1F, 0x7F, 0x80...0x9F: continue
            default: kept.append(scalar)
            }
        }
        return String(kept)
    }

    /// The text with its trailing lines that are empty or only spaces dropped (a fresh pane's blank screen, and the
    /// spaces `-J` keeps), each line ending in a newline; "" when nothing is left.
    static func trimmed(_ text: String) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        while let last = lines.last, last.allSatisfy({ $0 == " " }) { lines.removeLast() }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    /// Whether `line` is one of the lines of `stderr`, as it stands.
    private static func hasLine(_ stderr: String, _ line: String) -> Bool {
        stderr.split(whereSeparator: \.isNewline).contains { $0 == line }
    }

    // MARK: - One call

    /// Key first: with the key unusable no ssh runs at all (ssh would only warn, then quietly try the
    /// user's own keys). Returns the script's standard output.
    private func run(_ w: Workhorse, _ address: String, _ arguments: [String]) async throws -> String {
        let outcome = try await call(w, address, arguments).outcome
        if case .ok(let stdout) = outcome { return stdout }
        throw Self.error(for: outcome)
    }

    /// The one ssh call, and how it ended. `timedOut` says whether ssh was stopped here at `timeout`; `SSHProbe`
    /// gives `.timedOut` for that and for ssh's own connect time-out alike. `extraOptions` go to ssh before the
    /// destination.
    private func call(_ w: Workhorse, _ address: String, _ arguments: [String], timeout: Duration = timeLimit,
                      extraOptions: [String] = []) async throws -> (outcome: ProbeOutcome, timedOut: Bool) {
        guard KeyManager(paths: paths, runner: runner).identityState(for: w) == .usable else {
            throw HostCommandError.failed(exitCode: 255, message: "Your ssh key is locked: MacMosh can't use its key file. Run: macmosh status \(w.id)")
        }
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false,
                                      extraOptions: extraOptions, remote: SSHInvocation.hostCommand(arguments))
        let result = await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil,
                                      timeout: timeout)
        return (SSHProbe.classify(result), result.timedOut)
    }

    /// Why a call failed when it passed `timeLimit`: ssh here was stopped, which may be after the script there
    /// did its work (`DeskFormat.windowUnsure`).
    public static let noAnswer = "The remote Mac didn't answer within \(Int(timeLimit.components.seconds)) seconds."

    /// The same sentence for a call that had a limit of its own.
    static func noAnswer(within limit: Duration) -> String {
        "The remote Mac didn't answer within \(Int(limit.components.seconds)) seconds."
    }

    private static func error(for outcome: ProbeOutcome) -> HostCommandError {
        func failed(_ message: String) -> HostCommandError { .failed(exitCode: 255, message: message) }
        switch outcome {
        case .ok:
            return failed("ssh answered, but not in a way MacMosh understands.")
        case .remoteFailed(let code, let stderr):
            switch code {
            case 3: return .nobodyLoggedIn
            case 4: return .noSuchDesk
            case 5: return .serverDidNotStart
            case 6: return .badInput
            case 7: return .alreadyExists
            case 8: return .folderExists
            case 9: return .gitMissing
            default: return .failed(exitCode: code, message: scriptMessage(code, stderr))
            }
        case .authDenied:
            return failed("The remote Mac turned MacMosh's key down. Check it with: macmosh status")
        case .hostKeyChanged:
            return failed("The remote Mac's host key is different from the one MacMosh saved. Stop, and check at the Mac.")
        case .hostKeyUnknown:
            return failed("MacMosh has no saved host key for this remote Mac. Pair it again with: macmosh pair")
        case .timedOut:
            return failed(noAnswer)
        case .refused:
            return failed("The remote Mac refused the connection. Is Remote Login on?")
        case .unresolved:
            return failed("MacMosh couldn't find the remote Mac's address.")
        case .unreachable(let detail):
            return failed(detail.isEmpty ? "ssh couldn't connect to the remote Mac." : "ssh couldn't connect: \(detail)")
        case .identityUnusable(let detail):
            return failed("MacMosh can't use its ssh key: \(detail)")
        }
    }

    /// The script's own last line of complaint, without its `macmosh-host: ` prefix.
    private static func scriptMessage(_ code: Int32, _ stderr: String) -> String {
        let last = stderr.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        let prefix = "macmosh-host: "
        let text = last.hasPrefix(prefix) ? String(last.dropFirst(prefix.count)) : last
        if text.isEmpty { return "The script on the remote Mac stopped with exit code \(code)." }
        return text.prefix(1).uppercased() + text.dropFirst() + (text.hasSuffix(".") ? "" : ".")
    }
}
