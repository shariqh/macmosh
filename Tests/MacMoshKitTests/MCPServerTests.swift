import Foundation
import Testing
@testable import MacMoshKit

/// The MCP server's answers, one line at a time, in both protocol eras (issue #99 part 2, design 3, Rulings R10 and
/// R11), pinned by golden transcripts written from the code's own output over sample data.
private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// A Ready report with the desk Loft open, from a script new enough to name the first window.
private var ready: ScriptedCheck {
    var status = HostStatus.recoveryReady(desks: ["Loft"])
    status.scriptVersion = "0.12.0"
    return ScriptedCheck(.ready(signIns: true), status: status, answeredAt: "192.168.1.20")
}

/// A server over real `AgentActions`: Attic saved in a temporary folder, checks from a script, ssh on a `FakeRunner`
/// whose every call works.
private struct Server {
    let host = FakeRunner { _ in FakeRunner.ok() }
    let server: MCPServer

    init(checks: [ScriptedCheck] = [ready]) throws {
        server = MCPServer(agent: try actions(checker: ScriptedChecker(checks), runner: host))
    }

    func handle(_ text: String) async -> String? {
        await server.handle(.line(Data(text.utf8)))
    }
}

/// Real `AgentActions` over Attic, saved in a temporary folder, with checks from `checker` and ssh on `runner`.
private func actions(checker: ScriptedChecker, runner: any CommandRunner) throws -> AgentActions {
    let paths = try temporaryPaths()
    let store = WorkhorseStore(paths: paths)
    try store.save([attic])
    let fixed = Date(timeIntervalSince1970: 1_800_000_600)
    return AgentActions(checker: checker, commands: HostCommands(runner: runner, paths: paths),
                        store: store, warn: { _ in }, now: { fixed })
}

/// A transcript's lines, with the version put in where the file says `@VERSION@`.
private func lines(_ name: String) throws -> [String] {
    try fixture("mcp/\(name)")
        .replacingOccurrences(of: "@VERSION@", with: MacMoshInfo.version)
        .split(separator: "\n", omittingEmptySubsequences: true)
        .map(String.init)
}

/// The checks each transcript needs, in the order its calls make them: the new era's second call finds Attic Locked.
private func checks(_ name: String) -> [ScriptedCheck] {
    name == "new-era" ? [ready, .usual(.locked), ready] : [ready]
}

@Suite struct MCPServerTests {
    @Test(arguments: ["old-era", "new-era", "errors"])
    func theTranscriptIsAnsweredByteForByte(name: String) async throws {
        let s = try Server(checks: checks(name))
        var replies: [String] = []
        for line in try lines("\(name)-in.jsonl") {
            if let reply = await s.handle(line) { replies.append(reply) }
        }
        let expected = try lines("\(name)-out.jsonl")
        #expect(replies.count == expected.count)
        for (i, (got, want)) in zip(replies, expected).enumerated() {
            #expect(got == want, "reply \(i + 1)")
        }
    }

    /// The transcript `scripts/check.sh` pipes into the built binary, with no remote Mac saved, as there: every call
    /// stops before a check or any ssh.
    @Test func theSmokeTranscriptIsAnsweredByteForByte() async throws {
        let paths = try temporaryPaths()
        let checker = ScriptedChecker([ready])
        let host = FakeRunner { _ in FakeRunner.ok() }
        let server = MCPServer(agent: AgentActions(checker: checker, commands: HostCommands(runner: host, paths: paths),
                                                   store: WorkhorseStore(paths: paths), warn: { _ in },
                                                   now: { Date(timeIntervalSince1970: 1_800_000_600) }))
        var replies: [String] = []
        for line in try lines("smoke-in.jsonl") {
            if let reply = await server.handle(.line(Data(line.utf8))) { replies.append(reply) }
        }
        let expected = try lines("smoke-out.jsonl")
        #expect(replies.count == expected.count)
        for (i, (got, want)) in zip(replies, expected).enumerated() {
            #expect(got == want, "reply \(i + 1)")
        }
        #expect(checker.checks == 0)
        #expect(host.calls.isEmpty)
    }

    @Test func aMissingArgumentIsAnErrorResultWithNoSsh() async throws {
        let s = try Server()
        let meta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}"#
        let reply = await s.handle(#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"#
            + meta + #","name":"new_desk","arguments":{"mac":"Attic","desk":"Loft"}}}"#)
        let value = try JSONValue.parse(reply ?? "")
        guard case .object(let o) = value, case .object(let result)? = o["result"],
              case .array(let content)? = result["content"], case .object(let block)? = content.first else {
            Issue.record("not a result: \(reply ?? "nil")")
            return
        }
        #expect(result["isError"] == .bool(true))
        #expect(block["text"] == .string(#"{"cause":"bad-input","message":"new_desk needs a folder.","ok":false}"#))
        #expect(s.host.calls.isEmpty)
    }

    @Test func aNotificationIsNeverAnswered() async throws {
        let s = try Server()
        for text in [#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
                     #"{"jsonrpc":"2.0","method":"notifications/no-such"}"#,
                     #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#,
                     #"{"jsonrpc":"2.0"}"#] {
            #expect(await s.handle(text) == nil, "\(text)")
        }
    }

    /// A `ping` carrying the new era's `_meta` is a 2026-07-28 request, whose result "MUST include a `resultType`
    /// field" (2026-07-28 basic page): it gets the new era's wrapper and nothing else, and its `_meta` is checked as
    /// any other new-era request's. With no `_meta`, or after an `initialize`, it is `{}`.
    @Test func aNewEraPingAnswersAsOne() async throws {
        let s = try Server()
        let info = #""_meta":{"io.modelcontextprotocol/serverInfo":{"name":"macmosh","version":"\#(MacMoshInfo.version)"}}"#
        #expect(await s.handle(#"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"# + newEraMeta + "}}")
            == #"{"id":1,"jsonrpc":"2.0","result":{"# + info + #","resultType":"complete"}}"#)
        #expect(await s.handle(#"{"jsonrpc":"2.0","id":2,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#)
            == #"{"error":{"code":-32602,"message":"Missing _meta io.modelcontextprotocol/clientCapabilities."},"id":2,"jsonrpc":"2.0"}"#)
        #expect(await s.handle(#"{"jsonrpc":"2.0","id":3,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2099-01-01","io.modelcontextprotocol/clientCapabilities":{}}}}"#)
            == #"{"error":{"code":-32022,"data":{"requested":"2099-01-01","supported":["2026-07-28"]},"message":"Unsupported protocol version"},"id":3,"jsonrpc":"2.0"}"#)
        #expect(await s.handle(ping("4")) == #"{"id":4,"jsonrpc":"2.0","result":{}}"#)
        _ = await s.handle(#"{"jsonrpc":"2.0","id":5,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"example","version":"0.1.0"}}}"#)
        #expect(await s.handle(#"{"jsonrpc":"2.0","id":6,"method":"ping","params":{"# + newEraMeta + "}}")
            == #"{"id":6,"jsonrpc":"2.0","result":{}}"#)
    }

    @Test func aLineTooLongIsInvalidRequest() async throws {
        let server = try Server().server
        #expect(await server.handle(.tooLong) == #"{"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}"#)
    }

    @Test func everyNewEraResultCarriesResultTypeAndServerInfo() async throws {
        let serverInfo: JSONValue = .object(["name": "macmosh", "version": .string(MacMoshInfo.version)])
        var results = 0
        for line in try lines("new-era-out.jsonl") {
            guard case .object(let o) = try JSONValue.parse(line), case .object(let result)? = o["result"] else {
                continue
            }
            results += 1
            #expect(result["resultType"] == "complete", "\(line)")
            #expect(result["_meta"] == .object(["io.modelcontextprotocol/serverInfo": serverInfo]), "\(line)")
        }
        #expect(results == 5)
    }
}

// MARK: - The serve loop

/// A runner that holds every host call while its gate is shut and lets every call through once it is opened, so a
/// test can act while a call runs. As `HeldRunner` in `WindowActionRunnerTests`, but it stays open, as a desk action
/// may make more than one call.
private final class GateRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var shut = true
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var made: [[String]] = []
    var held: Int { lock.withLock { waiting.count } }
    /// Every call's arguments, in the order the calls came.
    var calls: [[String]] { lock.withLock { made } }

    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             stdin: Data?, timeout: Duration) async -> CommandResult {
        lock.withLock { made.append(arguments) }
        await withCheckedContinuation { c in
            let go = lock.withLock { () -> Bool in
                if shut { waiting.append(c) }
                return !shut
            }
            if go { c.resume() }
        }
        return FakeRunner.ok()
    }

    func open() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            shut = false
            defer { waiting = [] }
            return waiting
        }
        all.forEach { $0.resume() }
    }

    /// Waits until `count` calls are held; false if they never come.
    func waitFor(_ count: Int) async -> Bool {
        await until { self.held >= count }
    }
}

/// Asks `done` every 2 ms, at most 5,000 times, giving the other tasks turns; false if it never holds.
private func until(_ done: @Sendable () -> Bool) async -> Bool {
    for _ in 0..<5_000 {
        if done() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return false
}

/// The input `serve` reads, given a line at a time by the test. It counts how often it was asked for a line: `serve`
/// asks for the next one only after it has taken the one before, so `asked` past n means n lines have been read.
/// Cancelling the task that reads it ends it, as it does an `AsyncStream`.
private final class Feed: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [LineItem] = []
    private var ended = false
    private var waiter: CheckedContinuation<LineItem?, Never>?
    private var count = 0

    var asked: Int { lock.withLock { count } }

    var stream: AsyncStream<LineItem> {
        AsyncStream(unfolding: { await self.next() })
    }

    func send(_ text: String) {
        let item = LineItem.line(Data(text.utf8))
        let taker = lock.withLock { () -> CheckedContinuation<LineItem?, Never>? in
            guard let w = waiter else {
                lines.append(item)
                return nil
            }
            waiter = nil
            return w
        }
        taker?.resume(returning: item)
    }

    func end() {
        let taker = lock.withLock { () -> CheckedContinuation<LineItem?, Never>? in
            ended = true
            defer { waiter = nil }
            return waiter
        }
        taker?.resume(returning: nil)
    }

    /// Waits until `serve` has asked for `count` lines; false if it never does.
    func waitAsked(_ count: Int) async -> Bool {
        await until { self.asked >= count }
    }

    private func next() async -> LineItem? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<LineItem?, Never>) in
                let now = lock.withLock { () -> LineItem?? in
                    count += 1
                    if !lines.isEmpty { return .some(lines.removeFirst()) }
                    if ended { return .some(nil) }
                    waiter = c
                    return nil
                }
                if let now { c.resume(returning: now) }
            }
        } onCancel: {
            end()
        }
    }
}

/// The lines `serve` wrote, collected behind a lock; each write answers `answer`.
private final class Written: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private let answer: Bool

    init(answer: Bool = true) { self.answer = answer }

    func write(_ line: String) -> Bool {
        lock.withLock { lines.append(line) }
        return answer
    }

    var all: [String] { lock.withLock { lines } }

    /// Each written line's `id`, null for a line that has none.
    var ids: [JSONValue] {
        all.map { line in
            guard case .object(let o)? = try? JSONValue.parse(line) else { return .null }
            return o["id"] ?? .null
        }
    }
}

/// Set once, read from another task.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var set = false
    func raise() { lock.withLock { set = true } }
    var value: Bool { lock.withLock { set } }
}

/// A server over real `AgentActions` whose every host call waits at `gate` until the test opens it.
private struct HeldServer {
    let gate = GateRunner()
    let checker = ScriptedChecker([ready])
    let server: MCPServer

    init() throws {
        server = MCPServer(agent: try actions(checker: checker, runner: gate))
    }
}

private let newEraMeta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}"#

/// A new-era `new_desk` call for Den, which makes a host call.
private func newDesk(id: Int) -> String {
    #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"# + newEraMeta
        + #","name":"new_desk","arguments":{"mac":"Attic","desk":"Den","folder":"~/code/Den"}}}"#
}

/// A new-era `list_desks` call for Attic, which makes one check and no host call.
private func listDesks(id: Int) -> String {
    #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"# + newEraMeta
        + #","name":"list_desks","arguments":{"mac":"Attic"}}}"#
}

/// A new-era `remove_desk` call for Loft, which makes a host call.
private func removeDesk(id: Int) -> String {
    #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"# + newEraMeta
        + #","name":"remove_desk","arguments":{"mac":"Attic","desk":"Loft"}}}"#
}

/// A `ping` with `id`, given as JSON.
private func ping(_ id: String) -> String {
    #"{"jsonrpc":"2.0","id":\#(id),"method":"ping"}"#
}

/// The serve loop (issue #99 part 2, design 3 and 4, Ruling R10): answers in the order the lines came, the running
/// call and the queue answered at the end of input, a cancelled request's reply dropped, and nothing written after
/// a failed write or once its task is cancelled.
extension MCPServerTests {
    @Test func twoLinesGiveTwoAnswersInOrder() async throws {
        let server = try Server().server
        let (input, lines) = AsyncStream<LineItem>.makeStream()
        lines.yield(.line(Data(ping(#""a""#).utf8)))
        lines.yield(.line(Data(ping(#""b""#).utf8)))
        lines.finish()
        let written = Written()
        await server.serve(input, write: { written.write($0) })
        #expect(written.ids == ["a", "b"])
    }

    @Test func aRequestReadWhileACallRunsIsAnsweredAfterIt() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let serving = Task { await s.server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(ping("2"))
        #expect(await feed.waitAsked(3))
        #expect(written.all.isEmpty)
        s.gate.open()
        feed.end()
        await serving.value
        #expect(written.ids == [.int(1), .int(2)])
    }

    @Test func theEndOfInputWaitsForTheRunningCallAndTheQueue() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let returned = Flag()
        let serving = Task {
            await s.server.serve(feed.stream, write: { written.write($0) })
            returned.raise()
        }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(ping("2"))
        feed.end()
        #expect(await feed.waitAsked(3))
        try await Task.sleep(for: .milliseconds(50))
        #expect(!returned.value)
        #expect(written.all.isEmpty)
        s.gate.open()
        await serving.value
        #expect(written.ids == [.int(1), .int(2)])
    }

    @Test func aCancelledRequestGetsNoAnswer() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let serving = Task { await s.server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#)
        feed.send(ping("2"))
        #expect(await feed.waitAsked(4))
        s.gate.open()
        feed.end()
        await serving.value
        #expect(written.ids == [.int(2)])
    }

    /// A request cancelled while it waits behind a running call is never started, so a desk the person cancelled
    /// removing is not removed (the 2026-07-28 cancellation page: a server "SHOULD" "Stop processing the cancelled
    /// request").
    @Test func aRequestCancelledInTheQueueIsNotStarted() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let serving = Task { await s.server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(removeDesk(id: 2))
        feed.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":2}}"#)
        #expect(await feed.waitAsked(4))
        s.gate.open()
        feed.end()
        await serving.value
        #expect(written.ids == [.int(1)])
        #expect(!s.gate.calls.isEmpty)
        #expect(!s.gate.calls.contains { $0.joined(separator: " ").contains("Loft") })
        #expect(s.checker.checks == 1)
    }

    /// A cancel that comes after its request was answered drops nothing: the new era lets a client use the id again
    /// once it has its answer (2026-07-28 basic page), and the cancellation page says a late cancel must be handled
    /// gracefully.
    @Test func aCancelAfterTheAnswerLeavesTheNextRequestWithItsIdAlone() async throws {
        let server = try Server().server
        let feed = Feed()
        let written = Written()
        let serving = Task { await server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(ping("1"))
        #expect(await until { written.all.count == 1 })
        feed.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#)
        feed.send(ping("1"))
        feed.end()
        await serving.value
        #expect(written.ids == [.int(1), .int(1)])
    }

    /// A line that is not a valid request but has an id gets -32600 with that id, so a cancel for the id drops it too.
    @Test func aCancelledInvalidRequestGetsNoAnswer() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let serving = Task { await s.server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(#"{"jsonrpc":"2.0","id":2,"method":"ping","params":[]}"#)
        feed.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":2}}"#)
        #expect(await feed.waitAsked(4))
        s.gate.open()
        feed.end()
        await serving.value
        #expect(written.ids == [.int(1)])
    }

    @Test func aFailedWriteEndsTheLoop() async throws {
        let s = try HeldServer()
        let (input, lines) = AsyncStream<LineItem>.makeStream()
        lines.yield(.line(Data(listDesks(id: 1).utf8)))
        lines.yield(.line(Data(listDesks(id: 2).utf8)))
        // The input never ends: `serve` returns without waiting for it.
        let written = Written(answer: false)
        await s.server.serve(input, write: { written.write($0) })
        #expect(written.ids == [.int(1)])
        #expect(s.checker.checks == 1)
        withExtendedLifetime(lines) {}
    }

    @Test func aCancelledServeWritesNothingMore() async throws {
        let s = try HeldServer()
        let feed = Feed()
        let written = Written()
        let serving = Task { await s.server.serve(feed.stream, write: { written.write($0) }) }
        feed.send(newDesk(id: 1))
        #expect(await s.gate.waitFor(1))
        feed.send(ping("2"))
        #expect(await feed.waitAsked(3))
        serving.cancel()
        s.gate.open()
        // The input never ends: the cancelled `serve` returns without waiting for it.
        await serving.value
        #expect(written.all.isEmpty)
    }

    /// `handle` lets another line in while a call waits: an `initialize` read then turns the process to the old era,
    /// but the call still answers in the era it came in.
    @Test func aCallAnswersInTheEraItCameIn() async throws {
        let s = try HeldServer()
        let first = Task { await s.server.handle(.line(Data(newDesk(id: 1).utf8))) }
        #expect(await s.gate.waitFor(1))
        let initialize = await s.server.handle(.line(Data(
            #"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"example","version":"0.1.0"}}}"#.utf8)))
        #expect(initialize?.contains(#""protocolVersion":"2025-11-25""#) == true)
        s.gate.open()
        let text = await first.value ?? ""
        let reply = try JSONValue.parse(text)
        guard case .object(let o) = reply, case .object(let result)? = o["result"] else {
            Issue.record("not a result: \(text)")
            return
        }
        #expect(result["resultType"] == "complete")
        #expect(result["structuredContent"] != nil)
    }
}
