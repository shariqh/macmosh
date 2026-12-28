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
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic])
        let fixed = Date(timeIntervalSince1970: 1_800_000_600)
        let actions = AgentActions(checker: ScriptedChecker(checks), commands: HostCommands(runner: host, paths: paths),
                                   store: store, warn: { _ in }, now: { fixed })
        server = MCPServer(agent: actions)
    }

    func handle(_ text: String) async -> String? {
        await server.handle(.line(Data(text.utf8)))
    }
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
