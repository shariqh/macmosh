import ArgumentParser
import Foundation
import MacMoshKit

/// Finds the workhorse, checks it and saves what the check learned. A check that can't start
/// (an unknown name, unreadable settings) is a failed result, with the words for it.
func checkedForDesk(_ name: String) async -> Result<CheckResult, DeskResult> {
    let paths = Paths.standard()
    let store = WorkhorseStore(paths: paths)
    let found: Workhorse
    do { found = try store.find(name) } catch { return .failure(.failure(StatusFormat.storeMessage(error))) }
    let result = await makeChecker(paths: paths).check(found)
    save([result], in: store)
    return .success(result)
}

func deskFlow() -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: ProcessRunner(), paths: Paths.standard()))
}

extension DeskResult {
    /// Prints the reason on standard error, and ends the command with exit code 1 (or the result's).
    func finishPlainly() throws {
        if let reason { printError(reason) }
        if code != 0 { throw ExitCode(code) }
    }
}

struct DeskCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "desk",
        abstract: "Make, rename or remove a desk on a remote Mac, add or name a window, or print a window's history.",
        subcommands: [
            New.self,
            Rename.self,
            Remove.self,
            Window.self,
            NameWindow.self,
            History.self,
        ]
    )

    struct New: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "new",
            abstract: "Make a desk. With no desk name or folder it asks for them, its first window's name and a command to start. With --clone, it clones a repository into a new folder.",
            discussion: """
                A new desk opens again by itself after the remote Mac restarts, unless you say --no-reopen. \
                When you close its last window (typing exit, for example), the desk is removed and its name \
                is free again, unless you say --permanent: a permanent desk stays in the menu, marked closed, \
                and opens again with one click.
                """
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name: letters, digits, - and _ only. Leave it out to be asked.")
        var desk: String?

        @Option(help: "The folder on the remote Mac, a full path or one starting with ~. Leave it out to pick from the projects folder.")
        var folder: String?

        @Flag(help: "Open the desk again after the remote Mac restarts. This is what happens anyway, unless you say --no-reopen.")
        var reopen = false

        @Flag(name: .customLong("no-reopen"), help: "Don't open the desk again after the remote Mac restarts.")
        var noReopen = false

        @Flag(help: "Keep the desk when its last window is closed, so it can be opened again from the menu. Without this, closing its last window removes the desk.")
        var permanent = false

        @Flag(help: "The startup command is kept running (not active yet).")
        var keep = false

        @Option(help: "A command to type into the desk when it starts. Given here, it isn't asked for.")
        var command: String?

        @Option(name: .customLong("window-name"), help: ArgumentHelp(NewDeskRequest.windowNameHelp))
        var windowName: String?

        @Option(name: .customLong("clone"), help: ArgumentHelp(NewDeskRequest.cloneHelp, valueName: "address"))
        var clone: String?

        func run() async throws {
            let request: NewDeskRequest
            do {
                request = try NewDeskRequest.fromFlags(name: desk, folder: folder, reopen: reopen, noReopen: noReopen,
                                                       keep: keep, permanent: permanent, command: command,
                                                       windowName: windowName, clone: clone)
            } catch let mistake as DeskUsageError {
                throw ValidationError(mistake.description)
            }
            let ui = TerminalInteraction()
            var outcome: DeskResult
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): outcome = failed
            case .success(let check): outcome = await deskFlow().newDesk(check, request: request, ui: ui)
            }
            guard request.isInteractive else { return try outcome.finishPlainly() }
            // It runs in a terminal tab: on a failure say why and wait for a key, so the tab doesn't vanish.
            outcome.code = ui.finish(outcome.code, reason: outcome.reason)
            if outcome.code != 0 { throw ExitCode(outcome.code) }
            // The form ends by opening the desk it just made, in this same tab.
            if let made = outcome.desk {
                let code = await connectToDesk(workhorse, desk: made, mode: nil, ui: ui)
                if code != 0 { throw ExitCode(code) }
            }
        }
    }

    struct Remove: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "remove",
            abstract: "Remove a desk. What is running in it keeps running unless you say --kill."
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name.")
        var desk: String

        @Flag(help: "Also close the desk's windows and whatever runs in them.")
        var kill = false

        @Flag(help: "Say what will close and ask first. On yes the desk's windows close too, as with --kill. This is what the menu's Remove runs.")
        var ask = false

        func run() async throws {
            let ui = TerminalInteraction()
            var outcome: DeskResult
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): outcome = failed
            case .success(let check):
                outcome = ask ? await deskFlow().removeDeskAsking(check, name: desk, ui: ui)
                              : await deskFlow().removeDesk(check, name: desk, kill: kill, ui: ui)
            }
            guard ask else { return try outcome.finishPlainly() }
            // It runs in a tab from the menu: it stays open until a key is pressed.
            outcome.code = ui.finishTab(outcome.code, reason: outcome.reason)
            if outcome.code != 0 { throw ExitCode(outcome.code) }
        }
    }

    struct Rename: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rename",
            abstract: "Rename a desk. With no new name it asks for one.",
            discussion: """
                The desk keeps its windows and whatever runs in them, its folder, its startup command, and \
                whether it comes back after a restart or is permanent. Tabs that are open on it keep working; \
                their titles may still say the old name.
                """
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name now.")
        var desk: String

        @Argument(help: "The new name: letters, digits, - and _ only. Leave it out to be asked.")
        var newName: String?

        func run() async throws {
            let ui = TerminalInteraction()
            var outcome: DeskResult
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): outcome = failed
            case .success(let check): outcome = await deskFlow().renameDesk(check, from: desk, to: newName, ui: ui)
            }
            guard newName == nil else { return try outcome.finishPlainly() }
            // The form that asks runs in a tab from the menu: it stays open until a key is pressed.
            outcome.code = ui.finishTab(outcome.code, reason: outcome.reason)
            if outcome.code != 0 { throw ExitCode(outcome.code) }
        }
    }

    struct NameWindow: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "name-window",
            abstract: "Name one window of a desk, or let it follow its program's name again. What isn't given is asked.",
            discussion: """
                The window is given by its id, such as @3, never by its number or its name. With no window it lists the \
                desk's windows and asks which; with no name it asks for one, and Enter alone lets the window \
                follow its program's name again, as --auto does. \(WindowName.rule) Names are not kept across a \
                restart of the remote Mac. Needs the MacMosh script 0.11.0 or newer.
                """
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name.")
        var desk: String

        @Argument(help: "The window's new name, as one argument (quote it when it has a space). Leave it out to be asked.")
        var name: String?

        @Option(help: "The window, by its id, such as @3. Leave it out to pick it from a list.")
        var window: String?

        @Flag(help: "Let the window follow its program's name again, in place of a name.")
        var auto = false

        func run() async throws {
            if auto && name != nil { throw ValidationError("Give a name or --auto, not both.") }
            let wanted: WantedWindowName? = auto ? .afterItsProgram : name.map(WantedWindowName.name)
            let ui = TerminalInteraction()
            var outcome: DeskResult
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): outcome = failed
            case .success(let check):
                outcome = await deskFlow().nameWindow(check, desk: desk, window: window, to: wanted, ui: ui)
            }
            guard window == nil || wanted == nil else { return try outcome.finishPlainly() }
            // The form that asks runs in a tab from the menu: it stays open until a key is pressed.
            outcome.code = ui.finishTab(outcome.code, reason: outcome.reason)
            if outcome.code != 0 { throw ExitCode(outcome.code) }
        }
    }

    /// Reading one window's history (issue #184): fetched in one call, then printed whole on standard output, and
    /// nothing else goes there. Every failure goes to standard error, with a non-zero exit code.
    struct History: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "history",
            abstract: "Print the recent history of one window of a desk, as plain text.",
            discussion: """
                The last 2000 lines of the window's history, then its screen, or all of it with --all. The window is \
                given by its number, as name-window lists it, or by its id, such as @3. Needs the MacMosh script \
                0.15.0 or newer.
                """
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name.")
        var desk: String

        @Option(help: "The window, by its number or its id, such as 3 or @3. Needed when the desk has more than one window.")
        var window: String?

        @Option(help: "How many lines of history to print, counted as the window shows them, from 1 to 9999999. 2000 when left out.")
        var lines: Int?

        @Flag(help: "Print all of the window's history.")
        var all = false

        func run() async throws {
            let amount: HistoryAmount
            do {
                amount = try HistoryAmount.chosen(lines: lines, all: all)
            } catch let usage as HistoryUsageError {
                throw ValidationError(usage.description)
            }
            let check: CheckResult
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): return try failed.finishPlainly()
            case .success(let found): check = found
            }
            let desk = desk, window = window
            guard let fetched = await Self.stoppedByCtrlC({
                await deskFlow().history(check, desk: desk, window: window, amount: amount)
            }) else {
                // 128 + SIGINT, as a shell reports a command that Ctrl-C stopped (bash(1), EXIT STATUS).
                throw ExitCode(130)
            }
            if let text = fetched.text, !text.isEmpty {
                FileHandle.standardOutput.write(Data(text.utf8))
            }
            try fetched.result.finishPlainly()
        }

        /// Runs `fetch` with Ctrl-C caught, and gives nil when Ctrl-C stopped it. A fetch may take minutes, and ssh runs
        /// in a process group of its own (`ProcessRunner.run`), so Ctrl-C's default action would end this program and
        /// leave ssh running until it next writes. Here Ctrl-C cancels the fetch instead, and `ProcessRunner` then stops
        /// ssh's whole group.
        ///
        /// man dispatch_source_create (DISPATCH_SOURCE_TYPE_SIGNAL): "a dispatch source does not install a signal handler
        /// or otherwise alter the behavior of signal delivery. Therefore, applications must ignore or at least catch any
        /// signal that terminates a process by default." man 2 kqueue (EVFILT_SIGNAL): "The filter will record all
        /// attempts to deliver a signal to a process, even if the signal has been marked as SIG_IGN".
        ///
        /// Ctrl-C is ignored before ssh can start, so it never ends this program with ssh left behind; one pressed in
        /// the moment before the source is listening is lost, and a second press stops the fetch.
        static func stoppedByCtrlC<T: Sendable>(_ fetch: @escaping @Sendable () async -> T) async -> T? {
            let previous = signal(SIGINT, SIG_IGN)
            defer { signal(SIGINT, previous) }
            let task = Task { await fetch() }
            let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
            source.setEventHandler { task.cancel() }
            source.resume()
            defer { source.cancel() }
            let value = await task.value
            return task.isCancelled ? nil : value
        }
    }

    struct Window: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "window",
            abstract: "Add a window to an open desk."
        )

        @Argument(help: ArgumentHelp("The remote Mac's id or name.", valueName: "mac"))
        var workhorse: String

        @Argument(help: "The desk's name.")
        var desk: String

        func run() async throws {
            switch await checkedForDesk(workhorse) {
            case .failure(let failed): try failed.finishPlainly()
            case .success(let check):
                try await deskFlow().newWindow(check, desk: desk, ui: TerminalInteraction()).finishPlainly()
            }
        }
    }
}
