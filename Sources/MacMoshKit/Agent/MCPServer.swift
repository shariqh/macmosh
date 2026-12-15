import Foundation

/// The tools an MCP server offers: the catalog's entries and the actions behind them, passed in.
public protocol MCPTools: Sendable {
    /// The entries `tools/list` answers with, in a fixed order (S5). Each has a `name`.
    var entries: [JSONValue] { get }
    /// Runs the tool called `name`, one of the entries, with `arguments`. A problem with the arguments is an `isError`
    /// result, never a protocol error (S5).
    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult
}

/// What a tool gives back: its object as one line of text, the same object as JSON, and whether it failed.
public struct MCPToolResult: Sendable, Equatable {
    public var text: String
    public var structured: JSONValue
    public var isError: Bool

    public init(object: JSONValue, isError: Bool) {
        self.text = JSONLine.encode(object)
        self.structured = object
        self.isError = isError
    }

    /// A desk action's object. The text is the very line `--json` prints, so an agent and a script read the same.
    public init(_ object: DeskJSON) throws {
        text = try object.line()
        structured = try JSONLine.decode(text)
        isError = !object.ok
    }
}

/// The MCP server (issue #99, design 3): one JSON-RPC message per line in, at most one answer per line out. It speaks
/// the new era (2026-07-28), where every request carries its version in `_meta`, and the old one (2025-11-25), which
/// starts with `initialize`. Sources S1 to S14 are in the design.
public actor MCPServer {
    public static let newVersion = "2026-07-28"
    public static let oldVersion = "2025-11-25"
    static let versionKey = "io.modelcontextprotocol/protocolVersion"
    static let capabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    static let serverInfoKey = "io.modelcontextprotocol/serverInfo"

    private let tools: any MCPTools
    /// An `initialize` was answered: the client speaks the old era from then on.
    private var oldEra = false

    public init(tools: any MCPTools) {
        self.tools = tools
    }

    /// Answers each item in the order it was read, one at a time, and writes each answer with its newline. The reader
    /// goes on reading while a call runs; what it reads waits its turn. Returns at the end of input, once every item
    /// read has been answered.
    public func serve(_ items: AsyncStream<LineReader.Item>, write: @Sendable (String) -> Void) async {
        for await item in items {
            // A stopped server answers nothing more, even what it has already read.
            if Task.isCancelled { break }
            if let answer = await handle(item) { write(answer + "\n") }
        }
    }

    public func handle(_ item: LineReader.Item) async -> String? {
        switch item {
        case .line(let line): return await handle(line)
        case .tooLong: return Self.error(nil, -32600, "Invalid Request")
        case .notUTF8: return Self.error(nil, -32700, "Parse error")
        }
    }

    /// The answer to one line, or nil for a notification, which never gets one, whatever its method (S13).
    public func handle(_ line: String) async -> String? {
        guard let message = try? JSONLine.decode(line) else { return Self.error(nil, -32700, "Parse error") }
        // A batch is not one message (S13).
        guard let fields = message.object else { return Self.error(nil, -32600, "Invalid Request") }
        guard let id = fields["id"] else { return nil }
        // An id is a string or an integer, never null (S13); one that can't be read is left out of the error.
        switch id {
        case .string, .int: break
        default: return Self.error(nil, -32600, "Invalid Request")
        }
        guard let method = fields["method"]?.string else { return Self.error(id, -32600, "Invalid Request") }
        let params = fields["params"]?.object ?? [:]
        if method == "initialize" {
            oldEra = true
            return answer(id, ["protocolVersion": .string(Self.oldVersion), "capabilities": Self.capabilities,
                               "serverInfo": Self.serverInfo])
        }
        let methods = ["ping", "tools/list", "tools/call"] + (oldEra ? [] : ["server/discover"])
        guard methods.contains(method) else { return Self.error(id, -32601, "Method not found") }
        if !oldEra, let refusal = Self.versionRefusal(params, id: id) { return refusal }
        switch method {
        case "server/discover":
            // The server's identity goes only in `_meta`, which `answer` adds, as the discover page's example and its
            // DiscoverResult list show (S2; https://modelcontextprotocol.io/specification/2026-07-28/server/discover.md).
            return answer(id,["supportedVersions": .array([.string(Self.newVersion)]), "capabilities": Self.capabilities])
        case "tools/list":
            return answer(id, ["tools": .array(tools.entries)])
        case "tools/call":
            return await call(id, params)
        default:
            return answer(id, [:])
        }
    }

    // MARK: - Pieces

    private func call(_ id: JSONValue, _ params: [String: JSONValue]) async -> String {
        guard let name = params["name"]?.string else {
            return Self.error(id, -32602, "Invalid params for tools/call: 'name' must be a string")
        }
        guard tools.entries.contains(where: { $0["name"]?.string == name }) else {
            return Self.error(id, -32602, "Unknown tool: \(name)")
        }
        let arguments: [String: JSONValue]
        switch params["arguments"] {
        case nil: arguments = [:]
        case .object(let given)?: arguments = given
        default: return Self.error(id, -32602, "Invalid params for tools/call: 'arguments' must be an object")
        }
        let result = await tools.call(name, arguments: arguments)
        var fields: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(result.text)])]),
            "isError": .bool(result.isError),
        ]
        // The old era's result is the new era's without `resultType` and `structuredContent`; that shape is unverified
        // for 2025-11-25, whose tools page was not read for the design.
        if !oldEra { fields["structuredContent"] = result.structured }
        return answer(id, fields)
    }

    /// A result. In the new era every result says it is complete and names the server (S13).
    private func answer(_ id: JSONValue, _ result: [String: JSONValue]) -> String {
        var result = result
        if !oldEra {
            result["resultType"] = .string("complete")
            result["_meta"] = .object([Self.serverInfoKey: Self.serverInfo])
        }
        return JSONLine.encode(.object(["jsonrpc": .string("2.0"), "id": id, "result": .object(result)]))
    }

    /// In the new era a request without its version and the client's capabilities in `_meta` is malformed (S1), and a
    /// version this server doesn't speak gets the list of those it does (S2). The version is checked first, because
    /// another version may want other capabilities.
    private static func versionRefusal(_ params: [String: JSONValue], id: JSONValue) -> String? {
        let meta = params["_meta"]?.object ?? [:]
        guard let version = meta[versionKey]?.string else { return error(id, -32602, "Missing _meta \(versionKey).") }
        guard version == newVersion else {
            return error(id, -32022, "Unsupported protocol version",
                         data: .object(["supported": .array([.string(newVersion)]), "requested": .string(version)]))
        }
        guard meta[capabilitiesKey]?.object != nil else { return error(id, -32602, "Missing _meta \(capabilitiesKey).") }
        return nil
    }

    private static let capabilities: JSONValue = .object(["tools": .object([:])])
    private static let serverInfo: JSONValue = .object(["name": .string("macmosh"), "version": .string(MacMoshInfo.version)])

    /// An error answer; `id` is nil when the request's id could not be read (S13).
    private static func error(_ id: JSONValue?, _ code: Int, _ message: String, data: JSONValue? = nil) -> String {
        var error: [String: JSONValue] = ["code": .int(code), "message": .string(message)]
        if let data { error["data"] = data }
        var fields: [String: JSONValue] = ["jsonrpc": .string("2.0"), "error": .object(error)]
        if let id { fields["id"] = id }
        return JSONLine.encode(.object(fields))
    }
}
