import Foundation

/// The six tools an agent is offered (issue #99, design 2 and 3), in the order `tools/list` gives them (S5). Each
/// takes only strings, every one of them required.
public enum AgentTool: String, CaseIterable, Sendable {
    case listMacs = "list_macs"
    case listDesks = "list_desks"
    case newDesk = "new_desk"
    case renameDesk = "rename_desk"
    case addWindow = "add_window"
    case removeDesk = "remove_desk"

    /// The names of its arguments, in the order they are checked.
    public var arguments: [String] {
        switch self {
        case .listMacs: return []
        case .listDesks: return ["mac"]
        case .newDesk: return ["mac", "desk", "folder"]
        case .renameDesk: return ["mac", "desk", "newName"]
        case .addWindow, .removeDesk: return ["mac", "desk"]
        }
    }
}

/// What `tools/list` answers with, and the calls behind it: each goes to `AgentActions.run`, and its object comes back
/// as the tool's result. The descriptions are words a person reads when a client asks whether a tool may run, so they
/// say "remote Mac", one short sentence each.
public struct ToolCatalog: MCPTools {
    private let actions: AgentActions

    public init(actions: AgentActions) {
        self.actions = actions
    }

    public var entries: [JSONValue] { AgentTool.allCases.map(Self.entry) }

    /// The server calls only a tool from `entries`, and a `DeskJSON` of strings, numbers and flags always encodes, so
    /// the plain failure at the end is never expected.
    public func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        guard let tool = AgentTool(rawValue: name) else { return Self.failed }
        let object = await actions.run(tool, arguments: arguments)
        return (try? MCPToolResult(object)) ?? Self.failed
    }

    private static let failed = MCPToolResult(
        object: .object(["cause": .string(DeskFailure.failed.rawValue), "message": .string("The tool failed."),
                         "ok": .bool(false)]), isError: true)

    // MARK: - The entries

    static func description(_ tool: AgentTool) -> String {
        switch tool {
        case .listMacs: return "Check every remote Mac and list each one's state and desks."
        case .listDesks: return "List the desks on a remote Mac, with each desk's windows and attached tabs."
        case .newDesk: return "Make a desk on a remote Mac, in a folder that already exists there."
        case .renameDesk: return "Rename a desk on a remote Mac."
        case .addWindow: return "Add a window to a desk on a remote Mac."
        case .removeDesk: return "Remove a desk from a remote Mac and close its windows, with whatever runs in them."
        }
    }

    /// What an argument is, in the words of the matching `macmosh desk` argument's help.
    static func description(of argument: String, for tool: AgentTool) -> String {
        switch (argument, tool) {
        case ("mac", _): return "The remote Mac's id or name."
        case ("desk", .newDesk): return "The new desk's name: letters, digits, - and _ only."
        case ("desk", .renameDesk): return "The desk's name now."
        case ("folder", _): return "The folder on the remote Mac, a full path or one starting with ~."
        case ("newName", _): return "The new name: letters, digits, - and _ only."
        default: return "The desk's name."
        }
    }

    /// The hints (S6). `destructiveHint` defaults to true, so the two tools that only add say false; `rename_desk`
    /// gives none.
    static func annotations(_ tool: AgentTool) -> [String: JSONValue]? {
        switch tool {
        case .listMacs, .listDesks: return ["readOnlyHint": .bool(true)]
        case .newDesk, .addWindow: return ["destructiveHint": .bool(false)]
        case .renameDesk: return nil
        case .removeDesk: return ["destructiveHint": .bool(true)]
        }
    }

    /// One tool's entry. Its schema refuses an argument it doesn't name (S5). Removing a desk asks the person every
    /// time in Claude Code, or is denied where nothing can answer the prompt (S7); other clients may not read that key
    /// (design 6).
    static func entry(_ tool: AgentTool) -> JSONValue {
        var schema: [String: JSONValue] = ["type": .string("object"), "additionalProperties": .bool(false)]
        if !tool.arguments.isEmpty {
            schema["properties"] = .object(Dictionary(uniqueKeysWithValues: tool.arguments.map { argument in
                (argument, JSONValue.object(["type": .string("string"),
                                             "description": .string(description(of: argument, for: tool))]))
            }))
            schema["required"] = .array(tool.arguments.map(JSONValue.string))
        }
        var fields: [String: JSONValue] = ["name": .string(tool.rawValue), "description": .string(description(tool)),
                                           "inputSchema": .object(schema)]
        if let annotations = annotations(tool) { fields["annotations"] = .object(annotations) }
        if tool == .removeDesk { fields["_meta"] = .object(["anthropic/requiresUserInteraction": .bool(true)]) }
        return .object(fields)
    }
}
