import Foundation
import os

/// The MCP server's answers, one input line at a time (issue #99 part 2, design 3, Rulings R10 and R11), and the
/// loop that reads its input and writes them (`serve`). It speaks both protocol eras: the new one (2026-07-28), where
/// each request carries its version in `_meta`, and the old one (2025-11-25), which an `initialize` selects for the
/// rest of the process.
public actor MCPServer {
    public static let modernVersion = "2026-07-28"
    public static let legacyVersion = "2025-11-25"

    private let agent: any AgentCalling
    private let version: String
    /// Set by an `initialize`: "An `initialize` request selects legacy semantics, scoped to the stdio process"
    /// (2025-11-25 versioning page, Ruling R11).
    private var legacy = false

    public init(agent: any AgentCalling, version: String = MacMoshInfo.version) {
        self.agent = agent
        self.version = version
    }

    // MARK: - The serve loop

    /// Reads `input` and writes each reply with `write`, one at a time and in the order the lines came (design 3 and
    /// 4). It keeps reading while a call runs, so a `notifications/cancelled` line is seen at once. A request it names
    /// that still waits in the queue is never started and gets no reply, as the cancellation page says a server
    /// "SHOULD" "Stop processing the cancelled request"; one that is already running is not stopped, but its reply is
    /// dropped, as the stdio transport says a server must send nothing more for a request the client cancelled
    /// (Ruling R10, revised 28 December 2026). At the end of input it finishes the running call and goes through the
    /// queue, then returns. It returns at once when `write` returns false (the client has gone), and once its task is
    /// cancelled it writes nothing more. `write` may block on a full pipe, so it runs on a thread of its own.
    ///
    /// It never waits for `input` to end: when it returns early it cancels the task that reads `input`, and relies on
    /// an `AsyncStream`'s iterator then giving nil (unverified in Apple's documentation; `aFailedWriteEndsTheLoop`
    /// shows `serve` returning over an `AsyncStream` that never ends). A `LineReader` thread behind `input` then stays
    /// in `read(2)` until its descriptor reaches its end; the lines it reads meanwhile go nowhere.
    ///
    /// Each line gets its place in the input. A cancel applies only to an earlier line with its id, and it is
    /// forgotten once the loop reaches it: by then every earlier line is answered or passed over. So a cancel that
    /// comes after its answer drops nothing, and a later request may use the id again, which the 2026-07-28 basic
    /// page allows once the client has its answer (its cancellation page: a late cancel "MUST" be handled
    /// gracefully).
    public func serve(_ input: AsyncStream<LineItem>, write: @escaping @Sendable (String) -> Bool) async {
        let cancelled = OSAllocatedUnfairLock<[(id: RPCID, at: Int)]>(initialState: [])
        /// Whether a cancel read after the line at `at` names its id; that cancel is then used up.
        func takeCancel(_ item: LineItem, _ at: Int) -> Bool {
            guard let id = Self.requestID(item) else { return false }
            return cancelled.withLock { entries in
                guard let i = entries.firstIndex(where: { $0.id == id && $0.at > at }) else { return false }
                entries.remove(at: i)
                return true
            }
        }
        let (queue, queued) = AsyncStream<(at: Int, item: LineItem)>.makeStream()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                var at = 0
                for await item in input {
                    if let id = Self.cancelledID(item) { cancelled.withLock { [at] in $0.append((id, at)) } }
                    queued.yield((at, item))
                    at += 1
                }
                queued.finish()
            }
            for await (at, item) in queue {
                guard !Task.isCancelled else { break }
                if Self.cancelledID(item) != nil { cancelled.withLock { $0.removeAll { $0.at == at } } }
                // Cancelled before it started: not started at all.
                if takeCancel(item, at) { continue }
                guard let reply = await handle(item) else { continue }
                guard !Task.isCancelled else { break }
                // Cancelled while it ran: it finished, but its reply is not written.
                if takeCancel(item, at) { continue }
                guard await awaitOnOwnThread({ write(reply) }) else { break }
            }
            group.cancelAll()
        }
    }

    /// The request id a `notifications/cancelled` line names in `params.requestId`, nil for any other line.
    private static func cancelledID(_ item: LineItem) -> RPCID? {
        guard case .line(let data) = item,
              RPCMessage.read(data) == .success(.notification(method: "notifications/cancelled")),
              case .object(let o)? = try? JSONValue.parse(data),
              case .object(let params)? = o["params"] else { return nil }
        switch params["requestId"] {
        case .string(let s)?: return .string(s)
        case .int(let i)?: return .int(i)
        default: return nil
        }
    }

    /// The id a line's reply carries: a request's, or that of a line refused with its own id (-32600). Nil for any
    /// other line.
    private static func requestID(_ item: LineItem) -> RPCID? {
        guard case .line(let data) = item else { return nil }
        switch RPCMessage.read(data) {
        case .success(.request(let id, _, _)): return id
        case .failure(let error): return error.id
        case .success(.notification): return nil
        }
    }

    // MARK: - One line

    /// The reply line for one input line, or nil when there is none (a notification).
    public func handle(_ item: LineItem) async -> String? {
        guard case .line(let data) = item else { return RPCError.invalid(nil).line() }
        switch RPCMessage.read(data) {
        case .failure(let error):
            return error.line()
        case .success(.notification):
            // `notifications/cancelled` stops no running work (a non-goal); `serve` does not start a request it names
            // that still waits, and drops the reply of one that runs (Ruling R10).
            return nil
        case .success(.request(let id, let method, let params)):
            switch await answer(method, params ?? [:]) {
            case .success(let result):
                return JSONValue.object(["id": id.json, "jsonrpc": "2.0", "result": result]).line()
            case .failure(let error):
                return RPCError(code: error.code, message: error.message, data: error.data, id: id).line()
            }
        }
    }

    // MARK: - Methods

    private func answer(_ method: String, _ params: [String: JSONValue]) async -> Result<JSONValue, RPCError> {
        switch method {
        case "ping":
            // Answered in both eras: answering it costs nothing (design 3, Ruling R10). One that carries the new era's
            // `_meta` is a 2026-07-28 request, whose result "MUST include a `resultType` field" (basic page), so it is
            // checked and wrapped as any other; one with no such `_meta`, or after an `initialize`, gets `{}`.
            guard !legacy, Self.carriesNewEraMeta(params) else { return .success(.object([:])) }
            if let error = Self.checkMeta(params) { return .failure(error) }
            return .success(modern([:]))
        case "initialize":
            legacy = true
            return .success(.object([
                "protocolVersion": .string(Self.legacyVersion),
                "capabilities": Self.capabilities,
                "serverInfo": serverInfo,
            ]))
        case "server/discover" where !legacy:
            if let error = Self.checkMeta(params) { return .failure(error) }
            return .success(modern([
                "supportedVersions": .array([.string(Self.modernVersion)]),
                "capabilities": Self.capabilities,
            ], cached: true))
        case "tools/list":
            if !legacy, let error = Self.checkMeta(params) { return .failure(error) }
            guard !legacy else { return .success(.object(["tools": ToolCatalog.tools])) }
            return .success(modern(["tools": ToolCatalog.tools], cached: true))
        case "tools/call":
            if !legacy, let error = Self.checkMeta(params) { return .failure(error) }
            return await call(params)
        default:
            // A method this era does not serve, before any `_meta` check (Ruling R11).
            return .failure(Self.error(-32601, "Method not found"))
        }
    }

    /// `tools/call`: -32602 only for a name that is not a string, an unknown tool or `arguments` that are not an
    /// object (S5); every other problem is the tool's own `isError` result (design 2). No `arguments` key is `{}`
    /// (Ruling R11).
    private func call(_ params: [String: JSONValue]) async -> Result<JSONValue, RPCError> {
        // The era the request came in, read before the call: an actor lets another line in while it waits.
        let legacy = self.legacy
        guard case .string(let name)? = params["name"] else {
            return .failure(Self.error(-32602, "Invalid params for tools/call: 'name' must be a string"))
        }
        guard let tool = AgentTool(rawValue: name) else {
            return .failure(Self.error(-32602, "Unknown tool: \(name)"))
        }
        let arguments: [String: JSONValue]
        switch params["arguments"] {
        case nil: arguments = [:]
        case .object(let o)?: arguments = o
        default: return .failure(Self.error(-32602, "Invalid params for tools/call: 'arguments' must be an object"))
        }
        let result = await agent.call(tool, arguments: arguments)
        // One text block with the action's object as one line, so `cause` reaches the model in both eras; the new
        // era also gives the object as `structuredContent`, which the text mirrors (S13).
        var o: [String: JSONValue] = [
            "content": .array([.object(["type": "text", "text": .string(result.line)])]),
            "isError": .bool(!result.ok),
        ]
        guard !legacy else { return .success(.object(o)) }
        o["structuredContent"] = result.object
        return .success(modern(o))
    }

    // MARK: - The new era

    /// The new era's request `_meta`, in Ruling R11's order: the version present and a string, then equal to
    /// 2026-07-28 (-32022 with what was asked and what is served, S2), then the client's capabilities an object.
    private static func checkMeta(_ params: [String: JSONValue]) -> RPCError? {
        var meta: [String: JSONValue] = [:]
        if case .object(let o)? = params["_meta"] { meta = o }
        guard case .string(let requested)? = meta["io.modelcontextprotocol/protocolVersion"] else {
            return error(-32602, "Missing _meta io.modelcontextprotocol/protocolVersion.")
        }
        guard requested == modernVersion else {
            return RPCError(code: -32022, message: "Unsupported protocol version",
                            data: .object(["supported": .array([.string(modernVersion)]),
                                           "requested": .string(requested)]),
                            id: nil)
        }
        guard case .object? = meta["io.modelcontextprotocol/clientCapabilities"] else {
            return error(-32602, "Missing _meta io.modelcontextprotocol/clientCapabilities.")
        }
        return nil
    }

    /// Whether `params._meta` holds either of the new era's request fields, complete or not.
    private static func carriesNewEraMeta(_ params: [String: JSONValue]) -> Bool {
        guard case .object(let meta)? = params["_meta"] else { return false }
        return meta["io.modelcontextprotocol/protocolVersion"] != nil
            || meta["io.modelcontextprotocol/clientCapabilities"] != nil
    }

    /// Every new-era result built here says it is complete and names the server (S13). A `ping`'s `{}`, with no new
    /// era `_meta` or in the old era, never comes here (Ruling R10).
    private func modern(_ result: [String: JSONValue], cached: Bool = false) -> JSONValue {
        var o = result
        if cached { o.merge(Self.cache) { given, _ in given } }
        o["resultType"] = "complete"
        o["_meta"] = .object(["io.modelcontextprotocol/serverInfo": serverInfo])
        return .object(o)
    }

    /// A cacheable result must say for how long and for whom (2026-07-28 changelog item 5, `schema.md`
    /// `CacheableResult`, Ruling R10). The list never changes while the server runs; one hour is the spec's own
    /// example value.
    private static let cache: [String: JSONValue] = ["cacheScope": "public", "ttlMs": .int(3_600_000)]

    private static let capabilities: JSONValue = .object(["tools": .object([:])])

    private var serverInfo: JSONValue {
        .object(["name": "macmosh", "version": .string(version)])
    }

    private static func error(_ code: Int, _ message: String) -> RPCError {
        RPCError(code: code, message: message, data: nil, id: nil)
    }
}
