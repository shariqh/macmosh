import Foundation
import Testing
@testable import MacMoshKit

/// The tools an agent is offered (issue #99, design 3): `tools/list` is pinned byte for byte by golden transcripts in
/// `Fixtures/mcp/catalog-*.jsonl`, with its hints, `remove_desk`'s `requiresUserInteraction` and every description, and
/// the calls go through the real actions. No remote Mac is saved, so nothing reaches ssh.

/// The catalog over an empty saved list, and the runner that would run ssh.
private func emptyCatalog() throws -> (ToolCatalog, FakeRunner) {
    let paths = try temporaryPaths()
    let runner = FakeRunner { _ in FakeRunner.failed(1) }
    let checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine))
    let actions = AgentActions(checker: checker, commands: HostCommands(runner: runner, paths: paths),
                               store: WorkhorseStore(paths: paths), warn: { _ in })
    return (ToolCatalog(actions: actions), runner)
}

/// Every string in `value`, keys included.
private func strings(in value: JSONValue) -> [String] {
    switch value {
    case .string(let text): return [text]
    case .array(let items): return items.flatMap(strings)
    case .object(let fields): return fields.keys + fields.values.flatMap(strings)
    default: return []
    }
}

@Suite struct ToolCatalogTests {
    /// Serves `Fixtures/mcp/<name>-in.jsonl` one line at a time and checks the answers against `<name>-out.jsonl`, with
    /// `@VERSION@` standing for `MacMoshInfo.version`.
    private func transcript(_ name: String) async throws {
        let (catalog, runner) = try emptyCatalog()
        let server = MCPServer(tools: catalog)
        var got = ""
        for line in try fixture("mcp/\(name)-in.jsonl").split(separator: "\n") {
            if let answer = await server.handle(String(line)) { got += answer + "\n" }
        }
        let expected = try fixture("mcp/\(name)-out.jsonl").replacingOccurrences(of: "@VERSION@", with: MacMoshInfo.version)
        let gotLines = got.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in expected.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where index >= gotLines.count || gotLines[index] != line {
            Issue.record("line \(index + 1): expected \(line), got \(index < gotLines.count ? gotLines[index] : "nothing")")
            break
        }
        #expect(got == expected)
        #expect(runner.calls.isEmpty)
    }

    @Test func theNewEra() async throws {
        try await transcript("catalog-new-era")
    }

    @Test func theOldEra() async throws {
        try await transcript("catalog-old-era")
    }

    /// `scripts/check.sh` pipes `smoke-in.jsonl` into the built `macmosh mcp`, with no remote Mac saved, and compares
    /// what it writes with `smoke-out.jsonl` byte for byte (design, How it is tested). Here the same transcript goes
    /// through the library, so a change to the answers shows up in this suite before it fails the smoke step.
    @Test func theSmokeTranscriptOfCheckSh() async throws {
        try await transcript("smoke")
        let check = try String(contentsOf: repoRoot().appendingPathComponent("scripts/check.sh"), encoding: .utf8)
        #expect(check.contains("\nrun_with_deadline Tests/MacMoshKitTests/Fixtures/mcp/smoke-in.jsonl .build/debug/macmosh mcp\n"))
        #expect(check.contains(" Tests/MacMoshKitTests/Fixtures/mcp/smoke-out.jsonl > \"$smoke/expected\"\n"))
        #expect(check.contains("\nif ! cmp -s \"$smoke/expected\" \"$smoke/out\"; then\n"))
    }

    @Test func theToolsComeInAFixedOrder() throws {
        let (catalog, _) = try emptyCatalog()
        #expect(catalog.entries.map { $0["name"]?.string } == ["list_macs", "list_desks", "new_desk", "rename_desk",
                                                               "add_window", "remove_desk"])
        #expect(AgentTool.allCases.map(\.rawValue) == catalog.entries.compactMap { $0["name"]?.string })
    }

    @Test func onlyRemovingADeskAsksEveryTime() throws {
        let (catalog, _) = try emptyCatalog()
        for entry in catalog.entries {
            let asks = entry["_meta"]?["anthropic/requiresUserInteraction"]
            #expect(asks == (entry["name"] == .string("remove_desk") ? .bool(true) : nil), "\(entry)")
        }
    }

    @Test func everySchemaNamesItsArgumentsAndRefusesOthers() throws {
        let (catalog, _) = try emptyCatalog()
        for (tool, entry) in zip(AgentTool.allCases, catalog.entries) {
            let schema = entry["inputSchema"]
            #expect(schema?["type"] == .string("object"))
            #expect(schema?["additionalProperties"] == .bool(false))
            let required = tool.arguments.map(JSONValue.string)
            #expect(schema?["required"] == (required.isEmpty ? nil : .array(required)), "\(tool)")
            #expect((schema?["properties"]?.object?.keys).map { Set($0) } ?? [] == Set(tool.arguments), "\(tool)")
        }
    }

    @Test func noWordSaysWorkhorse() throws {
        let (catalog, _) = try emptyCatalog()
        for text in catalog.entries.flatMap(strings) {
            #expect(!text.lowercased().contains("workhorse"), "\(text)")
        }
    }

    @Test func aCallGivesTheLineOfItsObject() async throws {
        let (catalog, _) = try emptyCatalog()
        let result = await catalog.call("add_window", arguments: ["mac": .string("Attic"), "desk": .string("Loft")])
        #expect(result.isError)
        #expect(result.text == #"{"cause":"unknown-mac","message":"No remote Mac called \"Attic\".","ok":false}"#)
        #expect(result.structured == (try JSONLine.decode(result.text)))
        let listed = await catalog.call("list_macs", arguments: [:])
        #expect(!listed.isError)
        #expect(listed.text == #"{"data":[],"ok":true}"#)
    }
}
