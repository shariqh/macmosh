import Foundation

/// The subset of YAML the two release workflows are written in, read line by line (issue #36; plan Task 12): two-space
/// indentation, block maps, block lists of scalars or of maps (`- name:` / `- uses:`), plain or double-quoted scalars,
/// whole-line and trailing comments, and `|`, `|-`, `>` and `>-` block scalars. Anything else throws
/// `WorkflowFileError.unsupported(line:)`, so a construct the reader does not know is never read wrongly: a tab, an
/// anchor or alias (`&x`, `*x`), a flow map (`{`), a flow list (`[`), a `? ` key, indentation that is not a multiple
/// of two, or a key written twice in one map.
struct WorkflowFile {
    let text: String
    private let root: YAMLNode

    init(_ url: URL) throws {
        try self.init(text: String(contentsOf: url, encoding: .utf8))
    }

    init(text: String) throws {
        self.text = text
        var parser = YAMLParser(text: text)
        root = try parser.parseDocument()
    }

    /// The scalar at a dotted path (`"permissions.contents"`), or nil for a list, a map, an empty value or no value.
    func scalar(_ path: String) -> String? {
        if case let .scalar(value, _, _)? = node(path) { return value }
        return nil
    }

    /// The scalars of a block list at a dotted path (`"on.push.tags"`), or nil when that is not a list of scalars.
    func list(_ path: String) -> [String]? {
        guard case let .list(items, _)? = node(path) else { return nil }
        var values: [String] = []
        for item in items {
            guard case let .scalar(value, _, _) = item else { return nil }
            values.append(value)
        }
        return values
    }

    /// The keys of the map at a dotted path, in file order; empty when there is none. `""` is the top level.
    func keys(_ path: String) -> [String] {
        guard case let .map(entries)? = path.isEmpty ? root : node(path) else { return [] }
        return entries.map(\.key)
    }

    var jobs: [Job] {
        guard case let .map(entries)? = node("jobs") else { return [] }
        return entries.map { Job(id: $0.key, $0.value) }
    }

    /// The line numbers (1-based) of every value written directly in some step's `env:` map.
    var stepEnvValueLines: Set<Int> {
        var lines = Set<Int>()
        for job in jobs { for step in job.steps { lines.formUnion(step.envValueLines) } }
        return lines
    }

    private func node(_ path: String) -> YAMLNode? {
        var current: YAMLNode? = root
        for key in path.split(separator: ".").map(String.init) {
            guard case let .map(entries)? = current, let next = entries.first(where: { $0.key == key }) else { return nil }
            current = next.value
        }
        return current
    }
}

struct Job {
    let id: String
    let name: String?
    let runsOn: String?
    let needs: [String]
    let environment: String?
    let condition: String?
    let permissions: [String: String]
    let outputs: [String: String]
    let env: [String: String]
    let steps: [Step]

    fileprivate init(id: String, _ node: YAMLNode) {
        self.id = id
        name = node.scalar("name")
        runsOn = node.scalar("runs-on")
        if let one = node.scalar("needs") {
            needs = [one]
        } else {
            needs = node.child("needs")?.scalars ?? []
        }
        // GitHub also takes `permissions: write-all` and an environment given as a map of name and url, so each key is
        // seen whatever its shape: a rule about who may write, or which job has an environment, is never blind to it.
        switch node.child("permissions") {
        case nil: permissions = [:]
        case let .scalar(value, _, _)?: permissions = ["(all)": value]
        case let .map(entries)? where !entries.isEmpty: permissions = YAMLNode.map(entries).scalarMap
        case _?: permissions = ["(unread)": ""]
        }
        switch node.child("environment") {
        case nil: environment = nil
        case let .scalar(value, _, _)?: environment = value
        case _?: environment = "(map)"
        }
        condition = node.scalar("if")
        outputs = node.child("outputs")?.scalarMap ?? [:]
        env = node.child("env")?.scalarMap ?? [:]
        if case let .list(items, _)? = node.child("steps") {
            steps = items.map(Step.init)
        } else {
            steps = []
        }
    }
}

struct Step {
    let name: String?
    let id: String?
    let uses: String?
    /// The text after ` # ` on the `uses:` line, such as `v7.0.1`.
    let usesComment: String?
    /// The script with its indentation removed, ending in a newline.
    let run: String?
    let shell: String?
    let condition: String?
    let timeoutMinutes: String?
    let continueOnError: String?
    let env: [String: String]
    let with: [String: String]
    /// The line (1-based) of the step's `- ` in the file.
    let firstLine: Int
    fileprivate let envValueLines: Set<Int>

    fileprivate init(_ node: YAMLNode) {
        name = node.scalar("name")
        id = node.scalar("id")
        uses = node.scalar("uses")
        if case let .scalar(_, _, comment)? = node.child("uses") { usesComment = comment } else { usesComment = nil }
        if let text = node.scalar("run") {
            run = text.hasSuffix("\n") ? text : text + "\n"
        } else {
            run = nil
        }
        shell = node.scalar("shell")
        condition = node.scalar("if")
        timeoutMinutes = node.scalar("timeout-minutes")
        continueOnError = node.scalar("continue-on-error")
        env = node.child("env")?.scalarMap ?? [:]
        with = node.child("with")?.scalarMap ?? [:]
        firstLine = node.line
        var lines = Set<Int>()
        if case let .map(entries)? = node.child("env") {
            for entry in entries { if case let .scalar(_, line, _) = entry.value { lines.insert(line) } }
        }
        envValueLines = lines
    }
}

enum WorkflowFileError: Error, Equatable {
    case unsupported(line: Int)
}

// MARK: - The tree and the parser

fileprivate struct YAMLEntry {
    let key: String
    let value: YAMLNode
    let line: Int
}

fileprivate indirect enum YAMLNode {
    case scalar(String, line: Int, comment: String?)
    case map([YAMLEntry])
    case list([YAMLNode], line: Int)
    case empty(line: Int)

    var line: Int {
        switch self {
        case let .scalar(_, line, _), let .list(_, line), let .empty(line): return line
        case let .map(entries): return entries.first?.line ?? 0
        }
    }

    func child(_ key: String) -> YAMLNode? {
        guard case let .map(entries) = self else { return nil }
        return entries.first { $0.key == key }?.value
    }

    func scalar(_ key: String) -> String? {
        if case let .scalar(value, _, _)? = child(key) { return value }
        return nil
    }

    var scalars: [String]? {
        guard case let .list(items, _) = self else { return nil }
        return items.compactMap { if case let .scalar(value, _, _) = $0 { return value } else { return nil } }
    }

    var scalarMap: [String: String] {
        guard case let .map(entries) = self else { return [:] }
        var map: [String: String] = [:]
        for entry in entries { if case let .scalar(value, _, _) = entry.value { map[entry.key] = value } }
        return map
    }
}

fileprivate struct YAMLParser {
    private let lines: [String]
    private var index = 0
    /// A list item `- key: value` is read as a map whose first line is the item's text, indented past the `- `.
    private var replaced: [Int: (indent: Int, content: String)] = [:]

    init(text: String) {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        self.lines = lines
    }

    mutating func parseDocument() throws -> YAMLNode {
        for (n, line) in lines.enumerated() where line.contains("\t") { throw WorkflowFileError.unsupported(line: n + 1) }
        let node = try parseBlock(minimumIndent: 0)
        if let left = nextSignificant() { throw WorkflowFileError.unsupported(line: left + 1) }
        return node
    }

    private func split(_ k: Int) -> (indent: Int, content: String) {
        if let replaced = replaced[k] { return replaced }
        let raw = lines[k]
        let indent = raw.prefix { $0 == " " }.count
        let content = String(raw.dropFirst(indent))
        return (indent, String(content.reversed().drop { $0 == " " }.reversed()))
    }

    private func nextSignificant() -> Int? {
        var k = index
        while k < lines.count {
            let content = split(k).content
            if !content.isEmpty && !content.hasPrefix("#") { return k }
            k += 1
        }
        return nil
    }

    private func checkStructural(_ k: Int, _ indent: Int, _ content: String) throws {
        if indent % 2 != 0 || content.hasPrefix("? ") || content == "?" { throw WorkflowFileError.unsupported(line: k + 1) }
    }

    private mutating func parseBlock(minimumIndent: Int) throws -> YAMLNode {
        guard let k = nextSignificant() else { return .empty(line: lines.count) }
        let (indent, content) = split(k)
        if indent < minimumIndent { return .empty(line: k + 1) }
        if content == "-" || content.hasPrefix("- ") { return try parseList(indent: indent) }
        return try parseMap(indent: indent)
    }

    private mutating func parseMap(indent: Int) throws -> YAMLNode {
        var entries: [YAMLEntry] = []
        while let k = nextSignificant() {
            let (lineIndent, content) = split(k)
            if lineIndent < indent { break }
            try checkStructural(k, lineIndent, content)
            if lineIndent > indent { throw WorkflowFileError.unsupported(line: k + 1) }
            if content == "-" || content.hasPrefix("- ") { break }
            index = k + 1
            let key: String
            let rest: String
            if let colon = content.range(of: ": ") {
                key = String(content[..<colon.lowerBound])
                rest = String(content[colon.upperBound...])
            } else if content.hasSuffix(":") {
                key = String(content.dropLast())
                rest = ""
            } else {
                throw WorkflowFileError.unsupported(line: k + 1)
            }
            if key.isEmpty || key.contains(" #") || ["\"", "'", "&", "*", "{", "[", "!"].contains(where: { key.hasPrefix($0) }) {
                throw WorkflowFileError.unsupported(line: k + 1)
            }
            // A key twice in one map: the reader would read one value and GitHub might use the other.
            if entries.contains(where: { $0.key == key }) { throw WorkflowFileError.unsupported(line: k + 1) }
            entries.append(YAMLEntry(key: key, value: try parseValue(rest, keyIndent: indent, line: k + 1), line: k + 1))
        }
        return .map(entries)
    }

    private mutating func parseList(indent: Int) throws -> YAMLNode {
        var items: [YAMLNode] = []
        var first = 0
        while let k = nextSignificant() {
            let (lineIndent, content) = split(k)
            if lineIndent < indent { break }
            try checkStructural(k, lineIndent, content)
            if lineIndent > indent { throw WorkflowFileError.unsupported(line: k + 1) }
            guard content == "-" || content.hasPrefix("- ") else { break }
            if first == 0 { first = k + 1 }
            let rest = content == "-" ? "" : String(content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                index = k + 1
                items.append(try parseBlock(minimumIndent: indent + 1))
            } else if !rest.hasPrefix("\"") && (rest.contains(": ") || rest.hasSuffix(":")) {
                replaced[k] = (indent + 2, rest)
                items.append(try parseMap(indent: indent + 2))
            } else {
                index = k + 1
                items.append(try scalar(rest, line: k + 1))
            }
        }
        return .list(items, line: first)
    }

    private mutating func parseValue(_ rest: String, keyIndent: Int, line: Int) throws -> YAMLNode {
        let value = rest.trimmingCharacters(in: .whitespaces)
        if value.isEmpty || value.hasPrefix("#") {
            guard let k = nextSignificant(), split(k).indent > keyIndent else { return .empty(line: line) }
            return try parseBlock(minimumIndent: keyIndent + 1)
        }
        if ["|", "|-", ">", ">-"].contains(value) { return blockScalar(value, keyIndent: keyIndent, line: line) }
        return try scalar(value, line: line)
    }

    /// The lines after the key that are blank or indented past it, with the first content line's indentation removed.
    private mutating func blockScalar(_ style: String, keyIndent: Int, line: Int) -> YAMLNode {
        var collected: [String] = []
        var blockIndent: Int?
        var k = index
        while k < lines.count {
            let raw = lines[k]
            if raw.trimmingCharacters(in: .whitespaces).isEmpty {
                collected.append("")
                k += 1
                continue
            }
            let indent = raw.prefix { $0 == " " }.count
            if indent <= keyIndent || indent < (blockIndent ?? 0) { break }
            if blockIndent == nil { blockIndent = indent }
            collected.append(String(raw.dropFirst(blockIndent ?? 0)))
            k += 1
        }
        index = k
        while collected.last == "" { collected.removeLast() }
        let text: String
        if style.hasPrefix("|") {
            text = collected.joined(separator: "\n") + (style == "|" ? "\n" : "")
        } else {
            var folded = ""
            for part in collected {
                if part.isEmpty {
                    folded += "\n"
                } else {
                    if !folded.isEmpty && !folded.hasSuffix("\n") { folded += " " }
                    folded += part
                }
            }
            text = folded + (style == ">" ? "\n" : "")
        }
        return .scalar(text, line: line, comment: nil)
    }

    private func scalar(_ value: String, line: Int) throws -> YAMLNode {
        if value.hasPrefix("\"") {
            var result = ""
            var escaped = false
            var end: String.Index?
            var position = value.index(after: value.startIndex)
            while position < value.endIndex {
                let character = value[position]
                if escaped {
                    switch character {
                    case "\"", "\\": result.append(character)
                    case "n": result.append("\n")
                    default: throw WorkflowFileError.unsupported(line: line)
                    }
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    end = position
                    break
                } else {
                    result.append(character)
                }
                position = value.index(after: position)
            }
            guard let end else { throw WorkflowFileError.unsupported(line: line) }
            let after = value[value.index(after: end)...].trimmingCharacters(in: .whitespaces)
            guard after.isEmpty || after.hasPrefix("#") else { throw WorkflowFileError.unsupported(line: line) }
            let comment = after.isEmpty ? nil : after.dropFirst().trimmingCharacters(in: .whitespaces)
            return .scalar(result, line: line, comment: comment)
        }
        if ["&", "*", "{", "[", "'", "!", "%", "@", "`"].contains(where: { value.hasPrefix($0) }) {
            throw WorkflowFileError.unsupported(line: line)
        }
        var plain = value
        var comment: String?
        if let hash = value.range(of: " #") {
            comment = value[hash.upperBound...].trimmingCharacters(in: .whitespaces)
            plain = value[..<hash.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        // YAML reads ": " in a plain scalar as a second key, so GitHub would not load it.
        if plain.contains(": ") || plain.hasSuffix(":") { throw WorkflowFileError.unsupported(line: line) }
        return .scalar(plain, line: line, comment: comment)
    }
}
