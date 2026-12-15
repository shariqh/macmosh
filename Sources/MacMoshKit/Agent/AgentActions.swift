import Foundation

/// The desk actions a program takes (issue #99, design 2): `macmosh desk ... --json` runs them, and so will an agent's
/// tools. Each finds the remote Mac in the saved list, checks it, saves what the check learned, and runs `DeskFlow` in
/// the window's words with a fresh `QuietInteraction`, so nothing is ever asked and no `macmosh` command is named. Each
/// returns the one `DeskJSON` object for it.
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

    /// `desk rename --json`. Without a new name nothing is checked or sent.
    public func renameDesk(mac: String, desk: String, newName: String?) async -> DeskJSON {
        guard let newName else { return .renameNeedsNewName }
        return await act(on: mac, desk: newName, renamedFrom: desk, unsure: .rename, unsureAbout: desk) { check, ui in
            await flow.renameDesk(check, from: desk, to: newName, ui: ui)
        }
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
        do { try store.absorb(result) } catch {
            warn("macmosh: could not save what was learned about \(result.workhorse.name): \(StatusFormat.storeMessage(error))")
        }
        return .found(result)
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
