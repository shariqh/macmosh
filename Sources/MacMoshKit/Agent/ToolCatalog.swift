import Foundation

/// The six tools as `tools/list` gives them (issue #99 part 2, design 3), in `AgentTool.allCases` order so the
/// list is the same every time (S5, "deterministic order").
public enum ToolCatalog {
    public static var tools: JSONValue {
        .array(AgentTool.allCases.map(entry))
    }

    public static func entry(_ tool: AgentTool) -> JSONValue {
        var entry: [String: JSONValue] = [
            "name": .string(tool.rawValue),
            "description": .string(description(tool)),
            "inputSchema": inputSchema(tool),
        ]
        if let annotations = annotations(tool) {
            entry["annotations"] = annotations
        }
        if tool == .removeDesk {
            // Claude Code asks the person before every call of a tool marked so; the value must be the JSON
            // Boolean true (design S7).
            entry["_meta"] = .object(["anthropic/requiresUserInteraction": .bool(true)])
        }
        return .object(entry)
    }

    static func description(_ tool: AgentTool) -> String {
        switch tool {
        case .listMacs: return "Lists every remote Mac with its state and its desks."
        case .listDesks: return "Lists the desks on a remote Mac."
        case .newDesk: return "Makes a desk on a remote Mac, in a folder that already exists there."
        case .renameDesk: return "Renames a desk on a remote Mac."
        case .addWindow: return "Adds a window to an open desk on a remote Mac."
        case .removeDesk: return "Removes a desk from a remote Mac, closing its windows and ending whatever runs in them."
        }
    }

    /// `mac` in words of its own, which point an agent to `list_macs` (settled 28 December 2026); the others are the
    /// `macmosh desk` commands' help, up to its first sentence: `desk` as `desk remove` and `desk window` give it
    /// (`desk new` and `desk rename` say more), `folder` as `desk new --folder` and `newName` as `desk rename`'s new
    /// name.
    static func propertyDescription(_ key: String) -> String {
        switch key {
        case "mac": return "The remote Mac's id from list_macs, or its name."
        case "desk": return "The desk's name."
        case "folder": return "The folder on the remote Mac, a full path or one starting with ~."
        case "newName": return "The new name: letters, digits, - and _ only."
        default: return ""
        }
    }

    /// Every argument is a required string and no other is taken. `list_macs`, which takes none, has no
    /// `properties` (S5's recommended schema for a tool with no arguments).
    static func inputSchema(_ tool: AgentTool) -> JSONValue {
        var schema: [String: JSONValue] = ["type": "object", "additionalProperties": .bool(false)]
        if !tool.properties.isEmpty {
            schema["properties"] = .object(Dictionary(uniqueKeysWithValues: tool.properties.map { key in
                (key, JSONValue.object(["type": "string", "description": .string(propertyDescription(key))]))
            }))
            schema["required"] = .array(tool.properties.map { .string($0) })
        }
        return .object(schema)
    }

    /// The hints of design 2's tool table. `destructiveHint` is given as false on the two tools that only add,
    /// because its default is true (S6); `rename_desk` has none.
    static func annotations(_ tool: AgentTool) -> JSONValue? {
        switch tool {
        case .listMacs, .listDesks: return .object(["readOnlyHint": .bool(true)])
        case .newDesk, .addWindow: return .object(["destructiveHint": .bool(false)])
        case .renameDesk: return nil
        case .removeDesk: return .object(["destructiveHint": .bool(true)])
        }
    }
}
