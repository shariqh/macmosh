import Foundation

/// The desk actions a program takes (issue #99, design 2): `macmosh desk ... --json` runs them, and an agent's tools
/// run them through `run`. Each desk action finds the remote Mac in the saved list, checks it, saves what the check
/// learned, and runs `DeskFlow` in the window's words with a fresh `QuietInteraction`, so nothing is ever asked and no
/// `macmosh` command is named. Each returns the one `DeskJSON` object for it, as do the two lists.
public struct AgentActions: Sendable {
    private let checker: StatusChecker
    private let flow: DeskFlow
    private let store: WorkhorseStore
    /// Where a warning goes that doesn't stop the action: standard error, for the command line.
    private let warn: @Sendable (String) -> Void

    public init(checker: StatusChecker, commands: HostCommands, store: WorkhorseStore,
                warn: @escaping @Sendable (String) -> Void) {
        self.checker = checker
        self.flow = DeskFlow(commands: commands, wording: DeskJSON.wording)
        self.store = store
        self.warn = warn
    }

    /// `desk new --json`: the desk `request` names, from its flags. Without a name or a folder nothing is checked or sent,
    /// as nothing may be asked.
    public func newDesk(mac: String, request: NewDeskRequest) async -> DeskJSON {
        guard let desk = request.name else { return .newNeedsDesk }
        guard request.folder != nil else { return .newNeedsFolder }
        return await act(on: mac, desk: desk, unsure: .newDesk) { check, ui in
            await flow.newDesk(check, request: request, ui: ui)
        }
    }

    /// `desk rename --json` and `rename_desk`. Without a new name nothing is checked or sent.
    public func renameDesk(mac: String, desk: String, newName: String?) async -> DeskJSON {
        guard let newName else { return .renameNeedsNewName }
        return await act(on: mac, desk: newName, renamedFrom: desk, unsure: .rename, unsureAbout: desk) { check, ui in
            if let refusal = Self.renameRefusal(check) { return refusal }
            return await flow.renameDesk(check, from: desk, to: newName, ui: ui)
        }
    }

    /// `desk-rename` is in the script from this version on (commit f71fe3a).
    public static let renameNeeds = "0.6.0"

    /// A Ready remote Mac whose script is older than 0.6.0 has no `desk-rename`. The status protocol didn't change
    /// with it, so such a script passes the check, and it would answer with its whole usage text and exit 2, which
    /// means nothing to a program (design 7). So nothing is sent. The guard is here, not in `DeskFlow`, so the words
    /// of the window and the terminal don't change. A remote Mac that isn't Ready is left to `DeskFlow`'s own gate.
    static func renameRefusal(_ check: CheckResult) -> DeskResult? {
        guard case .ready = check.state else { return nil }
        let version = check.status?.scriptVersion ?? ""
        guard !HostInstaller.isAtLeast(version, renameNeeds) else { return nil }
        let has = version.isEmpty ? "an older one" : version
        return .failure("Renaming a desk needs the MacMosh script \(renameNeeds) or newer, and \(check.workhorse.name) has \(has).",
                        cause: .needsNewerScript)
    }

    /// `desk remove --json`: with `kill` the desk's windows close too, with whatever runs in them.
    public func removeDesk(mac: String, desk: String, kill: Bool) async -> DeskJSON {
        await act(on: mac, desk: desk, unsure: .remove) { check, ui in
            await flow.removeDesk(check, name: desk, kill: kill, ui: ui)
        }
    }

    /// `desk window --json`.
    public func addWindow(mac: String, desk: String) async -> DeskJSON {
        await act(on: mac, desk: desk, unsure: nil) { check, ui in
            await flow.newWindow(check, desk: desk, ui: ui)
        }
    }

    // MARK: - The two lists

    /// `list_macs`: every saved remote Mac, checked, as `macmosh status --json` prints them. A remote Mac's state is in
    /// its row, so this fails only when the saved list can't be read.
    public func listMacs(now: Date = Date(), timeZone: TimeZone = .current) async -> DeskJSON {
        let list: [Workhorse]
        do { list = try store.load() } catch {
            return .failure(.failure(Self.storeMessage(error), cause: DeskFailure(error)))
        }
        let results = await checker.checkAll(list)
        results.forEach(save)
        return .macs(results, now: now, timeZone: timeZone)
    }

    /// `list_desks`: one remote Mac's desks beside its state. One that isn't Ready is a `not-ready` failure with its
    /// state, as `macmosh desks` fails for it.
    public func listDesks(mac: String) async -> DeskJSON {
        let check: CheckResult
        switch await checked(mac) {
        case .stopped(let object): return object
        case .found(let found): check = found
        }
        if case .failure(let refusal) = DeskFlow.gate(check, wording: DeskJSON.wording) {
            return .failure(refusal, check: check)
        }
        return .desks(of: check)
    }

    // MARK: - An agent's tools

    /// Runs `tool` with the arguments an agent gave. They are checked first, so a wrong one is a `bad-input` failure
    /// that names it, before any check or ssh, and nothing is ever asked.
    public func run(_ tool: AgentTool, arguments: [String: JSONValue]) async -> DeskJSON {
        let given: [String: String]
        switch Self.checked(arguments, for: tool) {
        case .refused(let object): return object
        case .given(let values): given = values
        }
        let mac = given["mac"] ?? "", desk = given["desk"] ?? ""
        switch tool {
        case .listMacs: return await listMacs()
        case .listDesks: return await listDesks(mac: mac)
        case .newDesk:
            // The same desk as `macmosh desk new <mac> <desk> --folder <folder>`: it comes back after a restart, is not
            // permanent, and with script 0.12.0 or newer its first window gets the desk's name.
            do {
                let request = try NewDeskRequest.fromFlags(name: desk, folder: given["folder"], reopen: false,
                                                           noReopen: false, keep: false, permanent: false, command: nil)
                return await newDesk(mac: mac, request: request)
            } catch {
                // Only --clone and --reopen with --no-reopen are refused, and neither is given here.
                return .failure(.failure("\(error)"))
            }
        case .renameDesk: return await renameDesk(mac: mac, desk: desk, newName: given["newName"])
        case .addWindow: return await addWindow(mac: mac, desk: desk)
        // Removing a desk closes its windows, as the window's Remove does.
        case .removeDesk: return await removeDesk(mac: mac, desk: desk, kill: true)
        }
    }

    enum Arguments {
        case given([String: String])
        case refused(DeskJSON)
    }

    /// The arguments of `tool` as strings, or the first problem with them. Every argument is a string that must be
    /// there and not be empty. A control character (below U+0020, or U+007F) is refused too: the arguments end up in
    /// one remote command, and a NUL or a newline has no place in a name or a folder.
    static func checked(_ arguments: [String: JSONValue], for tool: AgentTool) -> Arguments {
        let name = tool.rawValue
        if let unknown = arguments.keys.filter({ !tool.arguments.contains($0) }).sorted().first {
            return .refused(.failure(.failure("\(name) has no argument called \(unknown).", cause: .badInput)))
        }
        var values: [String: String] = [:]
        for argument in tool.arguments {
            guard let value = arguments[argument] else { return .refused(.needs("a \(argument)", for: name)) }
            guard case .string(let text) = value else { return .refused(.needs("a \(argument) as a string", for: name)) }
            if text.isEmpty { return .refused(.needs("a \(argument) that isn't empty", for: name)) }
            if text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
                return .refused(.needs("a \(argument) without control characters", for: name))
            }
            values[argument] = text
        }
        return .given(values)
    }

    // MARK: - Pieces

    /// Finds and checks the remote Mac, runs `body`, and makes the object. A call that got no answer in time may still
    /// have made, renamed or removed the desk, so for those its words claim neither outcome, as the window's do;
    /// adding a window has no such words and keeps `HostCommands.noAnswer`.
    private func act(on mac: String, desk: String, renamedFrom: String? = nil, unsure: WindowActionKind?,
                     unsureAbout: String? = nil,
                     _ body: (CheckResult, QuietInteraction) async -> DeskResult) async -> DeskJSON {
        let check: CheckResult
        switch await checked(mac) {
        case .stopped(let object): return object
        case .found(let found): check = found
        }
        let ui = QuietInteraction()
        var result = await body(check, ui)
        if result.cause == .noAnswer, let unsure {
            result.reason = DeskFormat.windowUnsure(unsure, desk: unsureAbout ?? desk, on: check.workhorse)
        }
        return DeskJSON.outcome(result, said: ui.said, check: check, desk: desk, renamedFrom: renamedFrom)
    }

    /// The remote Mac by its id or name, checked, with what the check learned saved. A failure to save is a warning:
    /// the action goes on.
    private func checked(_ mac: String) async -> Checked {
        let found: Workhorse
        do { found = try store.find(mac) } catch {
            return .stopped(.failure(.failure(Self.storeMessage(error), cause: DeskFailure(error))))
        }
        let result = await checker.check(found)
        save(result)
        return .found(result)
    }

    private func save(_ result: CheckResult) {
        do { try store.absorb(result) } catch {
            warn("macmosh: could not save what was learned about \(result.workhorse.name): \(StatusFormat.storeMessage(error))")
        }
    }

    private enum Checked {
        case found(CheckResult)
        /// The saved list couldn't give the remote Mac; nothing was checked.
        case stopped(DeskJSON)
    }

    /// What went wrong with the saved list, in the window's words: no `macmosh` command. Two remote Macs with one name
    /// keep the advice to use the id, which the plain words give with a command.
    static func storeMessage(_ error: Error) -> String {
        if case StoreError.ambiguous(let name) = error {
            return "More than one remote Mac is called \"\(name)\". Use its id."
        }
        return DeskFormat.withoutCommand(StatusFormat.storeMessage(error))
    }
}
