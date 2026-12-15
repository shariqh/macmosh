import Foundation
import Testing
@testable import MacMoshKit

/// The MCP server for both protocol eras (issue #99, design 3), pinned by golden transcripts in `Fixtures/mcp/`: each
/// `<name>-in.jsonl` goes through the reader and the server, and what comes out must be `<name>-out.jsonl` byte for
/// byte, with `@VERSION@` standing for `MacMoshInfo.version`. The tools are stand-ins: the catalog and the actions come
/// later (design tasks 6 to 8); here they answer with objects `DeskJSON` builds.

private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// The protocol version a request in the new era names in `_meta`, with the client's capabilities.
private let meta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}"#

/// A stand-in for the tool catalog and the actions: two tools, each call answered with the next of `answers`.
private final class FakeTools: MCPTools, @unchecked Sendable {
    struct Call: Equatable {
        var name: String
        var arguments: [String: JSONValue]
    }

    let entries: [JSONValue] = ["new_desk", "list_desks"].map {
        .object(["name": .string($0), "description": .string("Stands in for the catalog."),
                 "inputSchema": .object(["type": .string("object")])])
    }

    private let lock = NSLock()
    private var answers: [MCPToolResult]
    private var recorded: [Call] = []
    private let wait: @Sendable () async -> Void

    var calls: [Call] { lock.withLock { recorded } }

    /// `wait` runs inside every call, before it answers.
    init(_ answers: [MCPToolResult], wait: @escaping @Sendable () async -> Void = {}) {
        self.answers = answers
        self.wait = wait
    }

    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        await wait()
        return lock.withLock {
            recorded.append(Call(name: name, arguments: arguments))
            return answers.removeFirst()
        }
    }
}

/// What the server wrote, line after line.
private final class Written: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    var all: String { lock.withLock { text } }
    func append(_ line: String) { lock.withLock { text += line } }
}

/// A reader that hands out `chunks` one per `read(2)`, then the end of input. `handedOut` hears the index of each chunk
/// as it goes.
private func reader(_ chunks: [String], handedOut: @escaping (Int) -> Void = { _ in }) -> LineReader {
    var index = 0
    return LineReader { buffer in
        guard index < chunks.count else { return 0 }
        let bytes = Array(chunks[index].utf8)
        buffer.copyBytes(from: bytes)
        handedOut(index)
        index += 1
        return bytes.count
    }
}

/// Serves `input` and returns everything written.
private func serve(_ input: [String], tools: FakeTools = FakeTools([])) async -> String {
    let written = Written()
    await MCPServer(tools: tools).serve(reader(input).items()) { written.append($0) }
    return written.all
}

private func created() throws -> MCPToolResult {
    try MCPToolResult(DeskJSON.done(message: "Created the desk Loft on Attic.", desk: "Loft", mac: "attic"))
}

private func locked() throws -> MCPToolResult {
    try MCPToolResult(DeskJSON.failure(
        .failure("Attic · Locked after a restart. The disk is locked until someone types the Mac's password. Unlock it at the Mac.",
                 cause: .notReady),
        check: CheckResult.sample(.locked, workhorse: attic)))
}

private func desks() throws -> MCPToolResult {
    var status = HostStatus.sampleReady
    status.scriptVersion = HostScript.version
    status.desks = [HostStatus.Desk(name: DeskName("Loft")!, windows: [], windowCount: 1, attached: 0)]
    return try MCPToolResult(DeskJSON.desks(of: .sample(.ready(signIns: true), workhorse: attic, status: status,
                                                        answeredAt: "192.168.1.20")))
}

private func needsFolder() throws -> MCPToolResult {
    try MCPToolResult(DeskJSON.needs("a folder", for: "new_desk"))
}

@Suite struct MCPServerTests {
    // MARK: the golden transcripts

    /// Serves `Fixtures/mcp/<name>-in.jsonl` and checks the answers against `<name>-out.jsonl`.
    private func transcript(_ name: String, tools: FakeTools) async throws {
        let input = try fixture("mcp/\(name)-in.jsonl")
        let expected = try fixture("mcp/\(name)-out.jsonl").replacingOccurrences(of: "@VERSION@", with: MacMoshInfo.version)
        let got = await serve([input], tools: tools)
        #expect(got == expected)
        let gotLines = got.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in expected.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where index >= gotLines.count || gotLines[index] != line {
            Issue.record("line \(index + 1): expected \(line), got \(index < gotLines.count ? gotLines[index] : "nothing")")
            break
        }
    }

    @Test func theOldEra() async throws {
        let tools = FakeTools([try created(), try needsFolder(), try desks()])
        try await transcript("old-era", tools: tools)
        let loft: [String: JSONValue] = ["mac": .string("Attic"), "desk": .string("Loft"), "folder": .string("~/code/Loft")]
        #expect(tools.calls == [
            .init(name: "new_desk", arguments: loft),
            .init(name: "new_desk", arguments: ["mac": .string("Attic"), "desk": .string("Loft")]),
            // A call with no arguments gets an empty object.
            .init(name: "list_desks", arguments: [:]),
        ])
    }

    @Test func theNewEra() async throws {
        let tools = FakeTools([try created(), try locked(), try desks(), try needsFolder()])
        try await transcript("new-era", tools: tools)
        #expect(tools.calls.map(\.name) == ["new_desk", "new_desk", "list_desks", "new_desk"])
        #expect(tools.calls[2].arguments == ["mac": .string("Attic")])
    }

    @Test func theTextOfAToolResultIsTheLineOfDeskJSON() throws {
        let message = "Attic · Locked\nafter a restart / today"
        let object = DeskJSON.failure(.failure(message, cause: .notReady), check: CheckResult.sample(.locked, workhorse: attic))
        let result = try MCPToolResult(object)
        #expect(result.text == (try object.line()))
        // The newline in the message is escaped, so the text is one line, and the message comes back whole.
        #expect(!result.text.utf8.contains(0x0A))
        #expect(result.structured["message"] == .string(message))
        #expect(result.isError)
        #expect(result.structured == (try JSONLine.decode(object.line())))
        #expect(try MCPToolResult(DeskJSON.done(message: "Added a window to Loft.", desk: "Loft", mac: "attic")).isError == false)
    }

    // MARK: the old era's handshake

    @Test func initializeAlwaysAnswersTheOneOldVersion() async {
        let asked = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"example","version":"0.1.0"}}}"#
        let reply = await MCPServer(tools: FakeTools([])).handle(asked)
        #expect(reply == #"{"id":1,"jsonrpc":"2.0","result":{"capabilities":{"tools":{}},"protocolVersion":"2025-11-25","serverInfo":{"name":"macmosh","version":"\#(MacMoshInfo.version)"}}}"#)
    }

    @Test func untilInitializeEveryRequestNeedsItsVersion() async {
        let server = MCPServer(tools: FakeTools([]))
        let ping = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        #expect(await server.handle(ping) == #"{"error":{"code":-32602,"message":"Missing _meta io.modelcontextprotocol/protocolVersion."},"id":1,"jsonrpc":"2.0"}"#)
        _ = await server.handle(#"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{}}"#)
        #expect(await server.handle(ping) == #"{"id":1,"jsonrpc":"2.0","result":{}}"#)
    }

    @Test func theVersionIsCheckedBeforeTheCapabilities() async {
        let request = #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2025-11-25"}}}"#
        #expect(await MCPServer(tools: FakeTools([])).handle(request)
                == #"{"error":{"code":-32022,"data":{"requested":"2025-11-25","supported":["2026-07-28"]},"message":"Unsupported protocol version"},"id":1,"jsonrpc":"2.0"}"#)
    }

    @Test func aVersionThatIsNotAStringIsMissing() async {
        let request = #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":20260728,"io.modelcontextprotocol/clientCapabilities":{}}}}"#
        #expect(await MCPServer(tools: FakeTools([])).handle(request)
                == #"{"error":{"code":-32602,"message":"Missing _meta io.modelcontextprotocol/protocolVersion."},"id":1,"jsonrpc":"2.0"}"#)
    }

    // MARK: the order of the answers

    @Test func twoLinesGiveTwoAnswersInOrder() async {
        let got = await serve([#"{"jsonrpc":"2.0","id":1,"method":"ping","params":{\#(meta)}}"# + "\n"
                               + #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{\#(meta)}}"# + "\n"])
        let lines = got.split(separator: "\n").map { (try? JSONLine.decode(String($0)))?["id"] }
        #expect(lines == [.int(1), .int(2)])
        #expect(got.hasSuffix("\n"))
    }

    /// A client stops the server with SIGINT or SIGTERM, which cancels its task: what it has read and not yet answered
    /// stays unanswered, and no call starts.
    @Test func aCancelledServerAnswersNothingItHasRead() async {
        let written = Written()
        let input = #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{\#(meta)}}"# + "\n"
            + #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{\#(meta)}}"# + "\n"
        let serving = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await MCPServer(tools: FakeTools([])).serve(reader([input]).items()) { written.append($0) }
        }
        await serving.value
        #expect(written.all == "")
    }

    @Test func aRequestReadWhileACallRunsIsAnsweredAfterIt() async throws {
        // The call waits until the reader has handed out the ping that follows it, so the ping is read while the
        // call runs. Then the input ends while the call still runs: both answers are still written, in order.
        // A reader that stopped while a call runs would never hand out the ping during the call; the wait gives up
        // after 5 seconds so that such a reader fails the test instead of hanging it.
        let pingRead = Flag()
        let pingReadDuringTheCall = Flag()
        let tools = FakeTools([try created()]) {
            for _ in 0..<500 where !pingRead.isSet { try? await Task.sleep(for: .milliseconds(10)) }
            if pingRead.isSet { pingReadDuringTheCall.set() }
        }
        let written = Written()
        let input = [#"{"jsonrpc":"2.0","id":"call","method":"tools/call","params":{\#(meta),"name":"new_desk","arguments":{}}}"# + "\n",
                     #"{"jsonrpc":"2.0","id":"ping","method":"ping","params":{\#(meta)}}"# + "\n"]
        let lineReader = reader(input) { index in if index == 1 { pingRead.set() } }
        await MCPServer(tools: tools).serve(lineReader.items()) { written.append($0) }
        #expect(pingReadDuringTheCall.isSet, "the reader did not read the ping while the call ran")
        let ids = written.all.split(separator: "\n").map { (try? JSONLine.decode(String($0)))?["id"] }
        #expect(ids == [.string("call"), .string("ping")])
    }
}

/// A flag one thread sets and another reads.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
