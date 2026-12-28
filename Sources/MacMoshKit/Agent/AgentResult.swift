import Foundation

/// What a desk action or a list gives back, as the one JSON object both `--json` and the MCP server print (issue #99,
/// design 2). The keys and the causes are stable from their first release.
///
/// `ok` is always there. `state` and `reason` are there only with `not-ready`, and then `reason` is written even when
/// it is null, so a program can tell `locked` from `cant-reach`. Every other key is there only when it has a value.
public struct AgentResult: Sendable, Equatable {
    public let cause: DeskFailure?
    public let message: String?
    public let state: String?
    public let reason: String?
    public let desk: String?
    public let mac: String?
    public let renamedFrom: String?
    public let data: JSONValue?

    init(cause: DeskFailure? = nil, message: String? = nil, state: String? = nil, reason: String? = nil,
         desk: String? = nil, mac: String? = nil, renamedFrom: String? = nil, data: JSONValue? = nil) {
        self.cause = cause
        self.message = message
        self.state = state
        self.reason = reason
        self.desk = desk
        self.mac = mac
        self.renamedFrom = renamedFrom
        self.data = data
    }

    public var ok: Bool { cause == nil }

    /// 0 on success, otherwise the cause's code (design 1).
    public var exitCode: Int32 { cause?.exitCode ?? 0 }

    public var object: JSONValue {
        var o: [String: JSONValue] = ["ok": .bool(ok)]
        if let cause { o["cause"] = .string(cause.rawValue) }
        if cause == .notReady {
            if let state { o["state"] = .string(state) }
            o["reason"] = reason.map(JSONValue.string) ?? .null
        }
        if let message { o["message"] = .string(message) }
        if let desk { o["desk"] = .string(desk) }
        if let mac { o["mac"] = .string(mac) }
        if let renamedFrom { o["renamedFrom"] = .string(renamedFrom) }
        if let data { o["data"] = data }
        return .object(o)
    }

    public var line: String { object.line() }

    /// A desk action that worked. `mac` is the remote Mac's id.
    public static func done(desk: String, mac: String, message: String, renamedFrom: String? = nil) -> AgentResult {
        AgentResult(message: message, desk: desk, mac: mac, renamedFrom: renamedFrom)
    }

    /// A list that worked: its rows in `data`, and no message.
    public static func listed(_ data: JSONValue, mac: String?) -> AgentResult {
        AgentResult(mac: mac, data: data)
    }

    public static func failed(_ cause: DeskFailure, _ message: String) -> AgentResult {
        AgentResult(cause: cause, message: message)
    }

    /// A remote Mac that is not Ready, with the state and reason names `macmosh status --json` uses.
    public static func notReady(_ check: CheckResult, message: String) -> AgentResult {
        AgentResult(cause: .notReady, message: message, state: StatusFormat.stateName(check.state),
                    reason: StatusFormat.reasonName(check.state))
    }
}
