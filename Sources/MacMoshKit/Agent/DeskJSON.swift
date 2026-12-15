import Foundation

/// The one JSON object a desk action gives a program (issue #99): what `macmosh desk ... --json` prints as one line,
/// and what an agent's tool gets back. The keys, the cause names and the exit codes are a promise to programs that read
/// them, so they don't change once released; whose words `message` is in is `wording`. Both live here alone, so a
/// different choice is a change to this file.
///
/// - `ok`: true or false.
/// - `cause`: on a failure only (`DeskFailure`).
/// - `state` and `reason`: on `not-ready` only, the names `macmosh status --json` uses; `reason` may be null.
/// - `message`: on every desk action and every failure.
/// - `desk`, `mac` (the remote Mac's id) and `renamedFrom` (a rename): on success.
/// - `data`: on success of the two lists, with no `message`.
public struct DeskJSON: Sendable, Equatable {
    public var ok: Bool
    public var cause: DeskFailure?
    public var state: String?
    public var reason: String?
    public var message: String?
    public var desk: String?
    public var mac: String?
    public var renamedFrom: String?
    var data: Listing?

    /// The words of `message`: the window's, which never name a `macmosh` command, as an agent can't type one. A
    /// desk action runs its `DeskFlow` in this wording, and a success message keeps only the sentences it allows.
    public static let wording: DeskFormat.Wording = .window

    /// What the two lists carry in `data`.
    enum Listing: Sendable, Equatable {
        /// One remote Mac's desks, beside its state.
        case desks(state: String, reason: String?, desks: [StatusFormat.DeskRow])
        /// Every remote Mac, as `macmosh status --json` prints them.
        case macs([StatusFormat.StatusRow])
    }

    // MARK: Building one

    /// A desk action that worked.
    public static func done(message: String, desk: String, mac: String, renamedFrom: String? = nil) -> DeskJSON {
        DeskJSON(ok: true, message: message, desk: desk, mac: mac, renamedFrom: renamedFrom)
    }

    /// A failure: its cause and its words. `check` is the check of the remote Mac, when there was one; a `not-ready`
    /// failure takes its state and reason from it.
    public static func failure(_ result: DeskResult, check: CheckResult? = nil) -> DeskJSON {
        let cause = result.cause ?? .failed
        var object = DeskJSON(ok: false, cause: cause, message: result.reason ?? "")
        if cause == .notReady, let check {
            object.state = StatusFormat.stateName(check.state)
            object.reason = StatusFormat.reasonName(check.state)
        }
        return object
    }

    /// How a desk action ended. `said` is what it said on the way (`QuietInteraction.said`); `desk` the desk it acted
    /// on, by its new name for a rename, and `renamedFrom` the old one.
    public static func outcome(_ result: DeskResult, said: [String], check: CheckResult, desk: String,
                               renamedFrom: String? = nil) -> DeskJSON {
        guard result.code == 0 else { return failure(result, check: check) }
        return done(message: message(said, for: wording), desk: result.desk?.value ?? desk, mac: check.workhorse.id,
                    renamedFrom: renamedFrom)
    }

    /// What a desk action said, as one message. In the window's words, without a sentence that names a `macmosh`
    /// command ("Open it from the menu, or run: macmosh connect attic Loft"). It runs over the joined lines, because
    /// `withoutCommand` keeps a message that is nothing but such a sentence.
    static func message(_ said: [String], for wording: DeskFormat.Wording) -> String {
        let joined = said.joined(separator: " ")
        return wording == .window ? DeskFormat.withoutCommand(joined) : joined
    }

    /// An argument that is missing: `cause` `bad-input`, and nothing was checked or sent.
    public static func needs(_ what: String, for action: String) -> DeskJSON {
        failure(.failure("\(action) needs \(what).", cause: .badInput))
    }

    /// `desk new <mac> --json` with no desk name.
    public static let newNeedsDesk = needs("a desk name", for: "desk new")
    /// `desk new <mac> <desk> --json` with no `--folder`.
    public static let newNeedsFolder = needs("a folder", for: "desk new")
    /// `desk rename <mac> <desk> --json` with no new name.
    public static let renameNeedsNewName = needs("a new name", for: "desk rename")

    /// The help of `--json` on `desk new`, `rename`, `remove` and `window`.
    public static let flagHelp = "Ask nothing, print the result as one line of JSON for programs, and exit with a code that says what happened."
    /// `desk new --json --clone`: refused as a usage mistake, with no JSON.
    public static let notWithClone = "--json can't be used with --clone."
    /// `desk remove --json --ask`: refused as a usage mistake, with no JSON, because `--ask` asks.
    public static let notWithAsk = "--json can't be used with --ask."

    /// One remote Mac's desks: the rows of `macmosh desks --json`, beside its state. For a check that is Ready.
    public static func desks(of check: CheckResult) -> DeskJSON {
        let listing = Listing.desks(state: StatusFormat.stateName(check.state), reason: StatusFormat.reasonName(check.state),
                                    desks: (check.status?.desks ?? []).map(StatusFormat.DeskRow.init))
        return DeskJSON(ok: true, mac: check.workhorse.id, data: listing)
    }

    /// Every remote Mac, as `macmosh status --json` prints them. A remote Mac's state is in its row, never a failure.
    public static func macs(_ results: [CheckResult], now: Date = Date(), timeZone: TimeZone = .current) -> DeskJSON {
        DeskJSON(ok: true, data: .macs(StatusFormat.statusRows(results, now: now, timeZone: timeZone)))
    }

    // MARK: Ending

    /// What `--json` exits with: 0 when it worked, else its cause's code.
    public var exitCode: Int32 { ok ? 0 : (cause ?? .failed).exitCode }

    /// The object as one line, with sorted keys and nothing pretty-printed; a newline in a message is escaped.
    public func line() throws -> String {
        try StatusFormat.encode(self)
    }
}

extension DeskFailure {
    /// The exit code of `--json` for this cause. 3 to 9 are the host script's own, used where the meaning is the same.
    /// Not Ready is 10, because it covers more than nobody logged in. 2 is never used, because the host script means a
    /// usage error by it, and 64 is the argument parser's own, for a mistake in how the command was typed.
    public var exitCode: Int32 {
        switch self {
        case .failed: return 1
        case .nobodyLoggedIn: return 3
        case .noSuchDesk: return 4
        case .serverDidNotStart: return 5
        case .badInput: return 6
        case .alreadyExists: return 7
        case .folderExists: return 8
        case .gitMissing: return 9
        case .notReady: return 10
        case .noAnswer: return 11
        case .unknownMac: return 12
        case .badName: return 13
        case .ambiguousMac: return 14
        case .settingsUnreadable: return 15
        case .needsNewerScript: return 16
        }
    }
}

extension DeskJSON: Encodable {
    enum CodingKeys: String, CodingKey { case ok, cause, state, reason, message, desk, mac, renamedFrom, data }

    /// Only the keys that apply. `state` and `reason` go together on `not-ready`, and `reason` is null there when the
    /// state has no finer reason, as in `macmosh status --json`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ok, forKey: .ok)
        try c.encodeIfPresent(cause?.rawValue, forKey: .cause)
        if cause == .notReady, let state {
            try c.encode(state, forKey: .state)
            try c.encode(reason, forKey: .reason)
        }
        try c.encodeIfPresent(message, forKey: .message)
        try c.encodeIfPresent(desk, forKey: .desk)
        try c.encodeIfPresent(mac, forKey: .mac)
        try c.encodeIfPresent(renamedFrom, forKey: .renamedFrom)
        try c.encodeIfPresent(data, forKey: .data)
    }
}

extension DeskJSON.Listing: Encodable {
    private enum DesksKeys: String, CodingKey { case desks, reason, state }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .desks(let state, let reason, let desks):
            var c = encoder.container(keyedBy: DesksKeys.self)
            try c.encode(desks, forKey: .desks)
            try c.encode(reason, forKey: .reason)
            try c.encode(state, forKey: .state)
        case .macs(let rows):
            var c = encoder.singleValueContainer()
            try c.encode(rows)
        }
    }
}
