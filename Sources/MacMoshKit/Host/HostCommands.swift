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
    /// Exit code 3 with the script's own line for it (script 0.14.4, issue #294): another account is logged in at
    /// the workhorse's screen, so the desk server can't start. An older script exits 5 here.
    case anotherAccountAtScreen
    /// Exit code 5: the desk server didn't start.
    case serverDidNotStart
    /// Exit code 8 (script 0.14.0, issue #218): the folder to clone into is already there.
    case folderExists
    /// Exit code 9 (script 0.14.0, issue #218): git isn't installed on the remote Mac.
    case gitMissing
    /// No answer within the time limit (issue #99): for a remote Mac, ssh's, which includes its own connect timeout,
    /// when nothing reached the remote Mac; for This Mac, `LocalInvocation.deskTimeLimit`.
    case noAnswer
    /// Anything else, in plain words. `exitCode` is the script's, or 255 when ssh itself didn't get through, or when
    /// the key can't be used.
    case failed(exitCode: Int32, message: String)

    /// The script's line for `anotherAccountAtScreen` (0.14.4), on its own line of standard error.
    static let anotherAccountLine = "Another account is logged in at this Mac's screen, so desks can't start. Log in first."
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

/// The desk commands, run on a workhorse through the workhorse script. Every call to a remote Mac is one batch ssh
/// to `address`, which is where a status check just got its answer; a call to This Mac (#136) runs its script
/// directly through `LocalInvocation`, and `address` is not used. Nothing here is checked for readiness: `DeskFlow`
/// does that first.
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

    /// Removes the desk's definition. Its open session is closed only with `kill`. A name that starts with `--`
    /// goes after `--kill` and `--` (`DeskArguments.script`); any other goes first, as before.
    public func removeDesk(on w: Workhorse, address: String, name: DeskName, kill: Bool) async throws {
        let kill = kill ? ["--kill"] : []
        let desk = DeskArguments.script(name.value)
        _ = try await run(w, address, desk.count > 1 ? ["desk-remove"] + kill + desk : ["desk-remove", name.value] + kill)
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
        let outcome = try await call(w, address, Self.nameWindowArguments(desk: desk, window: id, to: naming))
        if case .remoteFailed(4, let stderr) = outcome,
           stderr.split(whereSeparator: \.isNewline).contains(where: { $0 == WindowNameError.closedLine }) {
            throw WindowNameError.windowClosed
        }
        if case .ok = outcome { return }
        throw Self.error(for: outcome, on: w)
    }

    /// The names of the folders inside the workhorse's projects folder, sorted by the workhorse.
    /// The folder is sent as saved, so a leading `~` is expanded on the workhorse. Exit code 10 (script 0.14.4,
    /// issue #295) is a folder the login can't read; an older script lists such a folder as empty.
    public func folders(on w: Workhorse, address: String) async throws -> [String] {
        guard let projects = w.projectsFolder, !projects.isEmpty else { throw HostCommandError.noProjectsFolder }
        let outcome = try await call(w, address, ["folders", projects])
        if case .remoteFailed(10, _) = outcome {
            throw HostCommandError.failed(exitCode: 10, message: "MacMosh can't read \(projects) on \(w.name).")
        }
        guard case .ok(let out) = outcome else { throw Self.error(for: outcome, on: w) }
        return out.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    }

    // MARK: - One call

    /// Key first: with the key unusable no ssh runs at all (ssh would only warn, then quietly try the
    /// user's own keys). Returns the script's standard output.
    private func run(_ w: Workhorse, _ address: String, _ arguments: [String]) async throws -> String {
        let outcome = try await call(w, address, arguments)
        if case .ok(let stdout) = outcome { return stdout }
        throw Self.error(for: outcome, on: w)
    }

    /// The one ssh call, and how it ended. This Mac (#136) runs its script directly with the same arguments and no
    /// input, needs no key, and is read by its exit code alone; a script that isn't there (the gate checked status
    /// first, so a race) ends as bash ends for a file it can't find, with code 127.
    private func call(_ w: Workhorse, _ address: String, _ arguments: [String]) async throws -> ProbeOutcome {
        if w.isThisMac {
            guard let result = await LocalInvocation.run(paths, arguments, runner: runner,
                                                         timeout: LocalInvocation.deskTimeLimit) else {
                return .remoteFailed(exitCode: 127, stderr: "")
            }
            return LocalProbe.classify(result)
        }
        guard KeyManager(paths: paths, runner: runner).identityState(for: w) == .usable else {
            throw HostCommandError.failed(exitCode: 255, message: "Your ssh key is locked: MacMosh can't use its key file. Run: macmosh status \(w.id)")
        }
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false,
                                      remote: SSHInvocation.hostCommand(arguments))
        let result = await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil,
                                      timeout: Self.timeLimit)
        return SSHProbe.classify(result)
    }

    /// Why a call failed when it passed `timeLimit`: ssh here was stopped, which may be after the script there
    /// did its work (`DeskFormat.windowUnsure`).
    public static let noAnswer = "The remote Mac didn't answer within \(Int(timeLimit.components.seconds)) seconds."

    /// This Mac's `noAnswer` (#136): its script was stopped at `LocalInvocation.deskTimeLimit`, maybe after its work.
    static let noAnswerOnThisMac =
        "MacMosh's script on \(Workhorse.thisMacName) didn't finish within \(Int(LocalInvocation.deskTimeLimit.components.seconds)) seconds."

    /// Why a call to `w` failed when it passed the time limit.
    public static func noAnswer(for w: Workhorse) -> String {
        w.isThisMac ? noAnswerOnThisMac : noAnswer
    }

    /// True for either time-out sentence, so the window keeps its "unsure" line for This Mac too.
    public static func isNoAnswer(_ why: String) -> Bool {
        why == noAnswer || why == noAnswerOnThisMac
    }

    private static func error(for outcome: ProbeOutcome, on w: Workhorse) -> HostCommandError {
        func failed(_ message: String) -> HostCommandError { .failed(exitCode: 255, message: message) }
        switch outcome {
        case .ok:
            return failed("ssh answered, but not in a way MacMosh understands.")
        case .remoteFailed(let code, let stderr):
            switch code {
            case 3:
                let lines = stderr.split(whereSeparator: \.isNewline)
                return lines.contains(where: { $0 == HostCommandError.anotherAccountLine }) ? .anotherAccountAtScreen
                    : .nobodyLoggedIn
            case 4: return .noSuchDesk
            case 5: return .serverDidNotStart
            case 6: return .badInput
            case 7: return .alreadyExists
            case 8: return .folderExists
            case 9: return .gitMissing
            default: return .failed(exitCode: code, message: scriptMessage(code, stderr, on: w))
            }
        case .authDenied:
            return failed("The remote Mac turned MacMosh's key down. Check it with: macmosh status")
        case .hostKeyChanged:
            return failed("The remote Mac's host key is different from the one MacMosh saved. Stop, and check at the Mac.")
        case .hostKeyUnknown:
            return failed("MacMosh has no saved host key for this remote Mac. Pair it again with: macmosh pair")
        case .timedOut:
            return .noAnswer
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

    /// The script's own last line of complaint, without its `macmosh-host: ` prefix. With none, the sentence names
    /// This Mac, or "the remote Mac".
    private static func scriptMessage(_ code: Int32, _ stderr: String, on w: Workhorse) -> String {
        let last = stderr.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        let prefix = "macmosh-host: "
        let text = last.hasPrefix(prefix) ? String(last.dropFirst(prefix.count)) : last
        if text.isEmpty { return "The script on \(w.isThisMac ? w.name : "the remote Mac") stopped with exit code \(code)." }
        return text.prefix(1).uppercased() + text.dropFirst() + (text.hasSuffix(".") ? "" : ".")
    }
}
