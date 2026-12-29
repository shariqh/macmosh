import Foundation

/// A JSON-RPC request id. Only a string or an integer that fits Int64 is one (issue #99, Rulings R5 and R11).
public enum RPCID: Sendable, Equatable {
    case string(String)
    case int(Int64)

    public var json: JSONValue {
        switch self {
        case .string(let s): .string(s)
        case .int(let i): .int(i)
        }
    }
}

/// A JSON-RPC error answer. Its line comes from the same encoder as every other line (Ruling R5).
public struct RPCError: Error, Sendable, Equatable {
    public let code: Int
    public let message: String
    public let data: JSONValue?
    public let id: RPCID?

    public init(code: Int, message: String, data: JSONValue?, id: RPCID?) {
        self.code = code
        self.message = message
        self.data = data
        self.id = id
    }

    public static let parse = RPCError(code: -32700, message: "Parse error", data: nil, id: nil)

    public static func invalid(_ id: RPCID?) -> RPCError {
        RPCError(code: -32600, message: "Invalid Request", data: nil, id: id)
    }

    /// `{"error":{…},"id":…,"jsonrpc":"2.0"}`, with `id` left out when there is none.
    public func line() -> String {
        var error: [String: JSONValue] = ["code": .int(Int64(code)), "message": .string(message)]
        if let data { error["data"] = data }
        var o: [String: JSONValue] = ["error": .object(error), "jsonrpc": "2.0"]
        if let id { o["id"] = id.json }
        return JSONValue.object(o).line()
    }
}

/// One line of the MCP server's input, read as JSON-RPC 2.0.
public enum RPCMessage: Sendable, Equatable {
    case request(id: RPCID, method: String, params: [String: JSONValue]?)
    /// No `id`: never answered. `method` is nil when it is missing or not a string.
    case notification(method: String?)

    /// Ruling R11's envelope rules: bad JSON is -32700; a line that is not an object, or an `id` that is not a string
    /// or an integer, is -32600 with no id; no `id` key is a notification; then `jsonrpc` not `"2.0"`, `method` not a
    /// string or `params` present but not an object is -32600 with the request's id.
    public static func read(_ line: Data) -> Result<RPCMessage, RPCError> {
        guard let value = try? JSONValue.parse(line) else { return .failure(.parse) }
        guard case .object(let o) = value else { return .failure(.invalid(nil)) }
        guard let rawID = o["id"] else {
            if case .string(let method)? = o["method"] { return .success(.notification(method: method)) }
            return .success(.notification(method: nil))
        }
        let id: RPCID
        switch rawID {
        case .string(let s): id = .string(s)
        case .int(let i): id = .int(i)
        default: return .failure(.invalid(nil))
        }
        guard o["jsonrpc"] == .string("2.0"), case .string(let method)? = o["method"] else {
            return .failure(.invalid(id))
        }
        switch o["params"] {
        case nil: return .success(.request(id: id, method: method, params: nil))
        case .object(let params)?: return .success(.request(id: id, method: method, params: params))
        default: return .failure(.invalid(id))
        }
    }
}
