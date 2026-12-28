import Foundation

/// Who asked for an action: an MCP tool, whose arguments are named by their keys, or `macmosh desk … --json`, whose
/// arguments are named as its usage line names them.
public enum AgentFace: Sendable {
    case tool, commandLine
}

/// The six things an agent can do (issue #99, design 2), by their tool names.
public enum AgentTool: String, Sendable, CaseIterable {
    case listMacs = "list_macs"
    case listDesks = "list_desks"
    case newDesk = "new_desk"
    case renameDesk = "rename_desk"
    case addWindow = "add_window"
    case removeDesk = "remove_desk"

    /// The `macmosh` command that does the same with `--json`; nil for the lists, which have none.
    public var commandName: String? {
        switch self {
        case .listMacs, .listDesks: return nil
        case .newDesk: return "desk new"
        case .renameDesk: return "desk rename"
        case .addWindow: return "desk window"
        case .removeDesk: return "desk remove"
        }
    }

    /// The tool's arguments, in the order they are checked; every one is required, and no other is taken.
    public var properties: [String] {
        switch self {
        case .listMacs: return []
        case .listDesks: return ["mac"]
        case .newDesk: return ["mac", "desk", "folder"]
        case .renameDesk: return ["mac", "desk", "newName"]
        case .addWindow, .removeDesk: return ["mac", "desk"]
        }
    }
}

/// What the MCP server calls a tool through, so its tests can hand it a stand-in.
public protocol AgentCalling: Sendable {
    func call(_ tool: AgentTool, arguments: [String: JSONValue]) async -> AgentResult
}

/// What `new_desk` or `desk new --json` was given. The tool gives only `mac`, `desk` and `folder`, so its flags are
/// all false and the desk is the one `macmosh desk new <mac> <desk> --folder <folder>` makes (design 2).
public struct NewDeskInput: Sendable, Equatable {
    public var mac: String?
    public var desk: String?
    public var folder: String?
    public var reopen: Bool
    public var noReopen: Bool
    public var keep: Bool
    public var permanent: Bool
    public var command: String?
    public var windowName: String?

    public init(mac: String? = nil, desk: String? = nil, folder: String? = nil, reopen: Bool = false,
                noReopen: Bool = false, keep: Bool = false, permanent: Bool = false, command: String? = nil,
                windowName: String? = nil) {
        self.mac = mac
        self.desk = desk
        self.folder = folder
        self.reopen = reopen
        self.noReopen = noReopen
        self.keep = keep
        self.permanent = permanent
        self.command = command
        self.windowName = windowName
    }
}

/// The desk actions an agent runs, through the MCP server or `--json` (issue #99, design 2). Each never asks: it
/// checks its arguments before any ssh, finds the Mac (a remote Mac, or on the command line This Mac), checks it
/// once, saves what the check learned, then runs the window's `DeskFlow` with a fresh `QuietInteraction`, so its
/// words name no `macmosh` command. It returns one `AgentResult`.
public struct AgentActions: Sendable {
    private let checker: any WorkhorseChecking
    private let flow: DeskFlow
    private let store: WorkhorseStore
    private let warn: @Sendable (String) -> Void
    /// The time the lists' rows are written against (`StatusFormat.json`).
    let now: @Sendable () -> Date

    /// The flow is built here with the window's wording, so no caller can hand it the terminal's (Ruling R7).
    /// `warn` gets a failure to save what a check learned, which goes to standard error in the command.
    public init(checker: any WorkhorseChecking, commands: HostCommands, store: WorkhorseStore,
                warn: @escaping @Sendable (String) -> Void, now: @escaping @Sendable () -> Date = { Date() }) {
        self.checker = checker
        self.flow = DeskFlow(commands: commands, wording: .window)
        self.store = store
        self.warn = warn
        self.now = now
    }

    // MARK: - The four desk actions

    public func newDesk(_ input: NewDeskInput, face: AgentFace) async -> AgentResult {
        let tool = AgentTool.newDesk
        if let stop = Self.needs(tool, face, [(.mac, input.mac), (.desk, input.desk), (.folder, input.folder)]) {
            return stop
        }
        let request: NewDeskRequest
        do {
            request = try NewDeskRequest.fromFlags(name: input.desk, folder: input.folder, reopen: input.reopen,
                                                   noReopen: input.noReopen, keep: input.keep,
                                                   permanent: input.permanent, command: input.command,
                                                   windowName: input.windowName)
        } catch {
            // Only `--reopen` with `--no-reopen` can be thrown here: the input has no clone.
            return .failed(.badInput, (error as? DeskUsageError)?.description ?? "\(error)")
        }
        if let stop = Self.controlCharacter(face, [(.mac, input.mac), (.desk, input.desk), (.folder, input.folder),
                                                   (.command, input.command), (.windowName, input.windowName)]) {
            return stop
        }
        // The window's form checks both before it sends, which is why the window's words for the script's exit 6 say
        // only that the folder must exist. Here nothing checked them, so they stop before any ssh, in words that fit.
        if !NewDeskForm.isFullPath(input.folder ?? "") {
            return .failed(.badInput, NewDeskForm.Words.typeAFullPath)
        }
        if input.keep && (input.command ?? "").isEmpty {
            return .failed(.badInput, "--keep needs --command.")
        }
        let desk = input.desk ?? ""
        return await act(on: input.mac ?? "", face: face, desk: desk, unsure: .newDesk, before: nil) { check, ui in
            await flow.newDesk(check, request: request, ui: ui)
        } done: { w, message in
            .done(desk: desk, mac: w.id, message: message)
        }
    }

    public func renameDesk(mac: String?, desk: String?, newName: String?, face: AgentFace) async -> AgentResult {
        let given: [(Argument, String?)] = [(.mac, mac), (.desk, desk), (.newName, newName)]
        if let stop = Self.needs(.renameDesk, face, given) { return stop }
        if let stop = Self.controlCharacter(face, given) { return stop }
        let old = desk ?? "", new = newName ?? ""
        return await act(on: mac ?? "", face: face, desk: old, unsure: .rename, before: Self.renameGuard) { check, ui in
            await flow.renameDesk(check, from: old, to: new, ui: ui)
        } done: { w, message in
            .done(desk: new, mac: w.id, message: message, renamedFrom: old)
        }
    }

    /// With `kill` the desk's windows close with whatever runs in them; without it they keep running. `remove_desk`
    /// always kills (design 2); `desk remove --json` passes its own `--kill`.
    public func removeDesk(mac: String?, desk: String?, kill: Bool, face: AgentFace) async -> AgentResult {
        let given: [(Argument, String?)] = [(.mac, mac), (.desk, desk)]
        if let stop = Self.needs(.removeDesk, face, given) { return stop }
        if let stop = Self.controlCharacter(face, given) { return stop }
        let name = desk ?? ""
        return await act(on: mac ?? "", face: face, desk: name, unsure: .remove, before: nil) { check, ui in
            await flow.removeDesk(check, name: name, kill: kill, ui: ui)
        } done: { w, message in
            .done(desk: name, mac: w.id, message: message)
        }
    }

    /// Adding a window has no `WindowActionKind`, so a timeout keeps `HostCommands.noAnswer(for:)` (design 2).
    public func addWindow(mac: String?, desk: String?, face: AgentFace) async -> AgentResult {
        let given: [(Argument, String?)] = [(.mac, mac), (.desk, desk)]
        if let stop = Self.needs(.addWindow, face, given) { return stop }
        if let stop = Self.controlCharacter(face, given) { return stop }
        let name = desk ?? ""
        return await act(on: mac ?? "", face: face, desk: name, unsure: nil, before: nil) { check, ui in
            await flow.newWindow(check, desk: name, ui: ui)
        } done: { w, message in
            .done(desk: name, mac: w.id, message: message)
        }
    }

    // MARK: - The two lists

    /// Checks every saved remote Mac at once and gives `macmosh status --json`'s rows, in the saved order (Ruling
    /// R8). A remote Mac's state is in its row, never a failure; only a list that can't be read is.
    public func listMacs() async -> AgentResult {
        let list: [Workhorse]
        do { list = try store.load() } catch { return Self.storeFailure(error) }
        let checker = self.checker
        let results = await withTaskGroup(of: (Int, CheckResult).self) { group in
            for (i, w) in list.enumerated() {
                group.addTask {
                    let check = await checker.check(w)
                    await save(check)
                    return (i, check)
                }
            }
            var results: [(Int, CheckResult)] = []
            for await pair in group { results.append(pair) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
        do {
            return .listed(try JSONValue.parse(StatusFormat.json(results, now: now())), mac: nil)
        } catch {
            return .failed(.failed, "\(error)")
        }
    }

    /// The desks on one remote Mac, with its state beside them. A remote Mac that is not Ready is `not-ready` with
    /// no rows, as `macmosh desks` exits 1 for it (design 2).
    public func listDesks(mac: String?, face: AgentFace) async -> AgentResult {
        let given: [(Argument, String?)] = [(.mac, mac)]
        if let stop = Self.needs(.listDesks, face, given) { return stop }
        if let stop = Self.controlCharacter(face, given) { return stop }
        let found: Workhorse
        do { found = try store.find(mac ?? "") } catch { return Self.storeFailure(error) }
        let check = await checker.check(found)
        await save(check)
        guard case .ready = check.state, let status = check.status else {
            return .notReady(check, message: DeskFormat.notReady(check, for: .window))
        }
        do {
            let desks = try JSONValue.parse(StatusFormat.desksJSON(status))
            let data: JSONValue = .object([
                "desks": desks,
                "state": .string(StatusFormat.stateName(check.state)),
                "reason": StatusFormat.reasonName(check.state).map(JSONValue.string) ?? .null,
            ])
            return .listed(data, mac: check.workhorse.id)
        } catch {
            return .failed(.failed, "\(error)")
        }
    }

    // MARK: - One action, after its arguments

    /// Finds the Mac, checks it once, saves what the check learned, runs `before` (the rename guard), then
    /// `body` with a fresh `QuietInteraction`, and turns its `DeskResult` into the agent's result. `desk` is the name
    /// as given, for the words of a timeout; `unsure` is the window's kind of action for them, nil for none.
    private func act(on mac: String, face: AgentFace, desk: String, unsure: WindowActionKind?,
                     before: ((CheckResult) -> AgentResult?)?,
                     _ body: (CheckResult, QuietInteraction) async -> DeskResult,
                     done: (Workhorse, String) -> AgentResult) async -> AgentResult {
        let found: Workhorse
        // The plain form's rule (`DeskCommand.swift`'s `checkedForDesk`, #494): a command given a Mac's name finds This
        // Mac whether the Desks on this Mac box is ticked or not. A tool finds saved remote Macs only, as its design
        // says (#99).
        let includeThisMac = face == .commandLine && WorkhorseList.forCommand(store, named: true)
        do { found = try WorkhorseList.find(store, includeThisMac: includeThisMac, mac) } catch {
            return Self.storeFailure(error)
        }
        let check = await checker.check(found)
        await save(check)
        if let stop = before?(check) { return stop }
        let ui = QuietInteraction()
        let result = await body(check, ui)
        let w = check.workhorse
        // `withoutCommand` runs over the joined lines, not line by line: it keeps a line that is nothing but a
        // command sentence ("Open it from the menu, or run: macmosh connect …"), but drops it from the whole.
        guard result.code != 0 else { return done(w, DeskFormat.withoutCommand(ui.said.joined(separator: " "))) }
        let reason = result.reason ?? ""
        switch result.cause ?? .failed {
        case .notReady:
            return .notReady(check, message: reason)
        case .noAnswer:
            // The script there may still have finished, so the words claim neither outcome (design 6).
            guard let unsure else { return .failed(.noAnswer, reason) }
            return .failed(.noAnswer, DeskFormat.windowUnsure(unsure, desk: desk, on: w))
        case let cause:
            return .failed(cause, reason)
        }
    }

    /// `desk-rename` arrived in script 0.6.0. An older script passes `gate` and would answer with its whole usage
    /// text, so on a Ready check below that version the rename stops here, before any ssh (design 7). A remote Mac
    /// that is not Ready goes on to the flow, which stops it as `not-ready`.
    private static func renameGuard(_ check: CheckResult) -> AgentResult? {
        guard case .ready = check.state else { return nil }
        let version = check.status?.scriptVersion ?? ""
        guard !HostInstaller.isAtLeast(version, DeskFlow.renameNeeds) else { return nil }
        return .failed(.needsNewerScript, DeskFormat.renameNeedsNewerScript(check.workhorse, version: version))
    }

    /// Saves what the check learned, on a thread of its own: the save waits on the store's lock while another writer
    /// holds it, and a shared thread held that way can hold up every other task (`OwnThread.swift`). A failure is a
    /// warning, as in the command's `save`: the action goes on.
    private func save(_ check: CheckResult) async {
        let store = self.store
        do {
            try await awaitOnOwnThread { () throws -> Void in try store.absorb(check) }
        } catch {
            warn("macmosh: could not save what was learned about \(check.workhorse.name): \(StatusFormat.storeMessage(error))")
        }
    }

    // MARK: - Arguments

    /// An argument, by its tool key (the raw value).
    enum Argument: String {
        case mac, desk, folder, newName, command, windowName

        /// What the words call it: the key for a tool, the usage line's name on the command line.
        func label(_ face: AgentFace) -> String {
            guard face == .commandLine else { return rawValue }
            switch self {
            case .mac: return "<mac>"
            case .desk: return "<desk>"
            case .folder: return "--folder"
            case .newName: return "<new-name>"
            case .command: return "--command"
            case .windowName: return "--window-name"
            }
        }
    }

    /// The first required argument, in order, that is missing or empty: `new_desk needs a folder.` for a tool,
    /// `desk new needs --folder.` on the command line (Ruling R18).
    private static func needs(_ tool: AgentTool, _ face: AgentFace, _ given: [(Argument, String?)]) -> AgentResult? {
        guard let argument = given.first(where: { ($0.1 ?? "").isEmpty })?.0 else { return nil }
        switch face {
        case .tool:
            return .failed(.badInput, "\(tool.rawValue) needs a \(argument.rawValue).")
        case .commandLine:
            return .failed(.badInput, "\(tool.commandName ?? tool.rawValue) needs \(argument.label(face)).")
        }
    }

    /// The first given string with a control character (below U+0020, or U+007F). The arguments end up in one
    /// remote command string, so a NUL or a new line must never reach ssh (design 2).
    private static func controlCharacter(_ face: AgentFace, _ given: [(Argument, String?)]) -> AgentResult? {
        let bad = given.first { _, value in
            value?.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F } == true
        }
        guard let argument = bad?.0 else { return nil }
        return .failed(.badInput, "\(argument.label(face)) can't contain a control character.")
    }

    /// `WorkhorseList.find`'s failures in words with no `macmosh` command: `unknown-mac` and `settings-unreadable` in
    /// `storeMessage`'s words, `ambiguous-mac` in its own, which says to use the id.
    static func storeFailure(_ error: Error) -> AgentResult {
        let cause = DeskFailure(error)
        switch error {
        case StoreError.ambiguous(let name):
            return .failed(cause, "More than one remote Mac is called \"\(name)\". Use its id.")
        case StoreError.notFound:
            return .failed(cause, DeskFormat.withoutCommand(StatusFormat.storeMessage(error)))
        default:
            return .failed(cause, StatusFormat.storeMessage(error))
        }
    }
}

extension AgentActions: AgentCalling {
    /// One tool call from the MCP server. Before anything else: an argument the tool does not take, the first in
    /// sorted key order; then, in the tool's order, a value that is not a string. A missing one is left to the
    /// action, which names it. `remove_desk` always closes the desk's windows, and `new_desk` takes only its three
    /// arguments (design 2).
    public func call(_ tool: AgentTool, arguments: [String: JSONValue]) async -> AgentResult {
        if let key = arguments.keys.sorted().first(where: { !tool.properties.contains($0) }) {
            return .failed(.badInput, "\(tool.rawValue) has no argument \(key).")
        }
        var given: [String: String] = [:]
        for key in tool.properties {
            guard let value = arguments[key] else { continue }
            guard case .string(let text) = value else { return .failed(.badInput, "\(key) must be a string.") }
            given[key] = text
        }
        let mac = given["mac"], desk = given["desk"]
        switch tool {
        case .listMacs:
            return await listMacs()
        case .listDesks:
            return await listDesks(mac: mac, face: .tool)
        case .newDesk:
            return await newDesk(NewDeskInput(mac: mac, desk: desk, folder: given["folder"]), face: .tool)
        case .renameDesk:
            return await renameDesk(mac: mac, desk: desk, newName: given["newName"], face: .tool)
        case .addWindow:
            return await addWindow(mac: mac, desk: desk, face: .tool)
        case .removeDesk:
            return await removeDesk(mac: mac, desk: desk, kill: true, face: .tool)
        }
    }
}
