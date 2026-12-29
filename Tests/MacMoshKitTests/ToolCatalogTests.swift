import Foundation
import Testing
@testable import MacMoshKit

/// The six tools as `tools/list` gives them (issue #99 part 2, design 3), pinned by a golden file.
@Suite struct ToolCatalogTests {
    @Test func theListIsTheGoldenFile() throws {
        let golden = try fixture("mcp/tools.json").trimmingCharacters(in: .newlines)
        #expect(ToolCatalog.tools.line() == golden)
    }

    @Test func removeDeskAsksEveryTime() {
        #expect(ToolCatalog.entry(.removeDesk).line() == #"{"_meta":{"anthropic/requiresUserInteraction":true},"annotations":{"destructiveHint":true},"description":"Removes a desk from a remote Mac, closing its windows and ending whatever runs in them.","inputSchema":{"additionalProperties":false,"properties":{"desk":{"description":"The desk's name.","type":"string"},"mac":{"description":"The remote Mac's id from list_macs, or its name.","type":"string"}},"required":["mac","desk"],"type":"object"},"name":"remove_desk"}"#)
    }

    @Test func onlyRemoveDeskHasMeta() {
        for tool in AgentTool.allCases where tool != .removeDesk {
            guard case .object(let entry) = ToolCatalog.entry(tool) else {
                Issue.record("\(tool.rawValue) is not an object")
                continue
            }
            #expect(entry["_meta"] == nil, "\(tool.rawValue)")
        }
    }

    @Test func noDescriptionSaysWorkhorse() {
        let all = AgentTool.allCases.flatMap(Self.descriptions)
        #expect(all.count == 6 + 11)
        for text in all {
            #expect(!text.lowercased().contains("workhorse"), "\(text)")
            #expect(!text.contains("\u{2019}"), "\(text)")
        }
    }

    @Test func eachDescriptionIsOneSentence() {
        for text in AgentTool.allCases.flatMap(Self.descriptions) {
            #expect(text.hasSuffix("."), "\(text)")
            #expect(!text.contains(". "), "\(text)")
        }
    }

    /// The tool's description and each of its properties' descriptions.
    static func descriptions(_ tool: AgentTool) -> [String] {
        guard case .object(let entry) = ToolCatalog.entry(tool) else { return [] }
        var texts: [String] = []
        if case .string(let d)? = entry["description"] { texts.append(d) }
        if case .object(let schema)? = entry["inputSchema"], case .object(let properties)? = schema["properties"] {
            for case .object(let property) in properties.values {
                if case .string(let d)? = property["description"] { texts.append(d) }
            }
        }
        return texts
    }
}
