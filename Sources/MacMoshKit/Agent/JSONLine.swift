import Foundation

/// A JSON value, as the MCP server reads and writes it (issue #99, design 3). Integers stay apart from other numbers,
/// because a request's id may be an integer but not a fraction, and is echoed as it was sent.
public enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// The value under `key`, when this is an object that has it.
    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    public var string: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    public var object: [String: JSONValue]? {
        if case .object(let fields) = self { return fields }
        return nil
    }
}

/// One JSON value on one line: the MCP stdio transport sends one message per line, with no newline inside it (S4).
public enum JSONLine {
    public struct NotJSON: Error {}

    /// The value `line` holds. A value on its own, such as `7`, is JSON too; whether it is a message is the server's
    /// question.
    public static func decode(_ line: String) throws -> JSONValue {
        let parsed: Any
        do { parsed = try JSONSerialization.jsonObject(with: Data(line.utf8), options: .fragmentsAllowed) } catch {
            throw NotJSON()
        }
        return try value(parsed)
    }

    /// `value` as one line: keys sorted by their bytes, nothing pretty-printed, slashes left as they are, and every
    /// control character escaped, so the line holds no newline or carriage return.
    public static func encode(_ value: JSONValue) -> String {
        var out = ""
        write(value, to: &out)
        return out
    }

    // MARK: - Pieces

    private static func value(_ parsed: Any) throws -> JSONValue {
        switch parsed {
        case is NSNull: return .null
        case let text as String: return .string(text)
        case let number as NSNumber: return value(number)
        case let items as [Any]: return .array(try items.map(value))
        case let fields as [String: Any]: return .object(try fields.mapValues(value))
        default: throw NotJSON()
        }
    }

    /// `JSONSerialization` gives every number and `true` and `false` as an `NSNumber`. A boolean is the shared
    /// `CFBoolean`; an integer is one whose type is not a floating-point one and whose digits read back the same. (Shown
    /// by JSONLineTests.numbersKeepTheirKind and decodesEveryKindOfValue.)
    private static func value(_ number: NSNumber) -> JSONValue {
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
        let type = String(cString: number.objCType)
        if type != "d", type != "f", let int = Int(number.stringValue) { return .int(int) }
        return .number(number.doubleValue)
    }

    private static func write(_ value: JSONValue, to out: inout String) {
        switch value {
        case .null: out += "null"
        case .bool(let flag): out += flag ? "true" : "false"
        case .int(let int): out += String(int)
        case .number(let number): out += number.isFinite ? "\(number)" : "null"
        case .string(let text): write(text, to: &out)
        case .array(let items):
            out += "["
            for (index, item) in items.enumerated() {
                if index > 0 { out += "," }
                write(item, to: &out)
            }
            out += "]"
        case .object(let fields):
            out += "{"
            let keys = fields.keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
            for (index, key) in keys.enumerated() {
                if index > 0 { out += "," }
                write(key, to: &out)
                out += ":"
                write(fields[key]!, to: &out)
            }
            out += "}"
        }
    }

    private static func write(_ text: String, to out: inout String) {
        out += "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{8}": out += "\\b"
            case "\u{C}": out += "\\f"
            case "\u{0}"..."\u{1F}": out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }
}
