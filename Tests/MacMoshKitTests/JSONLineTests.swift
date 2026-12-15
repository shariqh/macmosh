import Foundation
import Testing
@testable import MacMoshKit

/// One JSON-RPC message per line (issue #99, design 3, S4): the small JSON value, its one-line codec, and the reader
/// that cuts standard input into lines.

/// A reader that hands out `chunks` one per `read(2)`, then the end of input.
private func reader(_ chunks: [[UInt8]], limit: Int = LineReader.limit) -> LineReader {
    var rest = chunks
    return LineReader(limit: limit) { buffer in
        guard !rest.isEmpty else { return 0 }
        let chunk = rest.removeFirst()
        precondition(chunk.count <= buffer.count, "a test chunk must fit one read")
        buffer.copyBytes(from: chunk)
        return chunk.count
    }
}

private func reader(_ text: String, limit: Int = LineReader.limit) -> LineReader {
    reader([Array(text.utf8)], limit: limit)
}

/// Every item the reader gives before the end of input.
private func items(_ reader: LineReader) -> [LineReader.Item] {
    var all: [LineReader.Item] = []
    while let item = reader.next() { all.append(item) }
    return all
}

@Suite struct JSONLineTests {
    // MARK: the codec

    @Test func decodesEveryKindOfValue() throws {
        let value = try JSONLine.decode(#"{"a":[1,-2,1.5,"x",true,false,null],"b":{}}"#)
        #expect(value == .object([
            "a": .array([.int(1), .int(-2), .number(1.5), .string("x"), .bool(true), .bool(false), .null]),
            "b": .object([:]),
        ]))
    }

    @Test func aValueOnItsOwnIsJSONToo() throws {
        #expect(try JSONLine.decode("7") == .int(7))
        #expect(try JSONLine.decode(#""7""#) == .string("7"))
        #expect(try JSONLine.decode("[]") == .array([]))
    }

    @Test func badJSONIsRefused() {
        #expect(throws: (any Error).self) { try JSONLine.decode("{not json") }
        #expect(throws: (any Error).self) { try JSONLine.decode("") }
        #expect(throws: (any Error).self) { try JSONLine.decode(#"{"a":1} x"#) }
    }

    @Test func encodesWithSortedKeysAndNothingPretty() {
        let value: JSONValue = .object([
            "jsonrpc": .string("2.0"), "id": .int(1), "_meta": .object([:]),
            "result": .object(["b": .bool(false), "a": .null, "c": .array([.int(-3), .number(0.5)])]),
        ])
        #expect(JSONLine.encode(value) == #"{"_meta":{},"id":1,"jsonrpc":"2.0","result":{"a":null,"b":false,"c":[-3,0.5]}}"#)
    }

    @Test func slashesAreNotEscaped() {
        #expect(JSONLine.encode(.object(["io.modelcontextprotocol/serverInfo": .string("~/code/Loft")]))
                == #"{"io.modelcontextprotocol/serverInfo":"~/code/Loft"}"#)
    }

    @Test func noEncodedLineHoldsANewline() throws {
        let text = "one\ntwo\r\nthree\u{2028}four\u{2029}five\u{85}six\u{0}\u{1F}\t\u{8}\u{C}\"\\"
        let line = JSONLine.encode(.object(["text": .string(text), "key\nwith newline": .array([.string("\r")])]))
        #expect(!line.utf8.contains(0x0A))
        #expect(!line.utf8.contains(0x0D))
        #expect(line.contains(#"one\ntwo\r\nthree"#))
        #expect(line.contains(#"six\u0000\u001f\t\b\f\"\\"#))
        #expect(try JSONLine.decode(line) == .object(["text": .string(text), "key\nwith newline": .array([.string("\r")])]))
    }

    @Test func unicodeSurvivesARoundTrip() throws {
        let text = "Attic · Loft — ça marche, 東京, 🙂"
        let line = JSONLine.encode(.array([.string(text)]))
        #expect(line == "[\"\(text)\"]")
        #expect(try JSONLine.decode(line) == .array([.string(text)]))
        #expect(try JSONLine.decode(#"["ça 🙂"]"#) == .array([.string("ça 🙂")]))
    }

    @Test func numbersKeepTheirKind() throws {
        #expect(try JSONLine.decode("[7,-7,0,9007199254740993]") == .array([.int(7), .int(-7), .int(0), .int(9007199254740993)]))
        #expect(try JSONLine.decode("1.5") == .number(1.5))
        #expect(try JSONLine.decode("true") == .bool(true))
        #expect(try JSONLine.decode("1") != .bool(true))
        #expect(JSONLine.encode(.array([.int(Int.max), .number(1.5), .number(.infinity)])) == "[\(Int.max),1.5,null]")
    }

    @Test func theAccessorsReadOneKind() throws {
        let value = try JSONLine.decode(#"{"name":"new_desk","arguments":{"mac":"Attic"}}"#)
        #expect(value["name"]?.string == "new_desk")
        #expect(value["arguments"]?.object == ["mac": .string("Attic")])
        #expect(value["missing"] == nil)
        #expect(value["name"]?.object == nil)
        #expect(JSONValue.string("x")["name"] == nil)
    }

    // MARK: the reader

    @Test func linesAreSplitOnNewlines() {
        #expect(items(reader("{\"a\":1}\n{\"b\":2}\n")) == [.line(#"{"a":1}"#), .line(#"{"b":2}"#)])
    }

    @Test func aLastLineWithNoNewlineStillCounts() {
        #expect(items(reader("one\ntwo")) == [.line("one"), .line("two")])
    }

    @Test func aLineCutAcrossReadsComesOutWhole() {
        let bytes = Array("{\"id\":1}\r\n{\"id\":2}\n".utf8)
        #expect(items(reader(bytes.map { [$0] })) == [.line(#"{"id":1}"#), .line(#"{"id":2}"#)])
    }

    @Test func aCRLFLineIsReadAsItsLFForm() {
        #expect(items(reader("one\r\ntwo\r\n")) == [.line("one"), .line("two")])
        // Only one carriage return goes.
        #expect(items(reader("one\r\r\n")) == [.line("one\r")])
    }

    @Test func aBlankLineIsSkipped() {
        #expect(items(reader("\n   \n\t \r\n\none\n  \n")) == [.line("one")])
        #expect(items(reader("")) == [])
    }

    @Test func aLineThatIsNotUTF8IsMarked() {
        #expect(items(reader([[0x6F, 0x6B, 0x0A, 0xFF, 0xFE, 0x0A, 0x6F, 0x6B, 0x0A]])) == [.line("ok"), .notUTF8, .line("ok")])
        // A character cut in half is not UTF-8 either.
        #expect(items(reader([[0xC3, 0x0A]])) == [.notUTF8])
    }

    @Test func aLineUpToTheLimitIsKept() {
        #expect(items(reader("12345678\n", limit: 8)) == [.line("12345678")])
        // A CRLF line is read as its LF form, so its carriage return doesn't count, even when it comes in a read of
        // its own before the newline.
        #expect(items(reader("12345678\r\n", limit: 8)) == [.line("12345678")])
        #expect(items(reader([Array("12345678\r".utf8), [0x0A]], limit: 8)) == [.line("12345678")])
        // A carriage return with more of the line after it counts.
        #expect(items(reader([Array("12345678\r".utf8), Array("9\nnext\n".utf8)], limit: 8)) == [.tooLong, .line("next")])
        #expect(items(reader("123456789\r\n", limit: 8)) == [.tooLong])
    }

    @Test func aLinePastTheLimitIsMarkedAndTheNextLineIsReadAsUsual() {
        #expect(items(reader("123456789\nnext\n", limit: 8)) == [.tooLong, .line("next")])
        // Cut across reads, the long line is dropped up to its newline, and marked once.
        let chunks = [Array("1234".utf8), Array("5678".utf8), Array("9abc".utf8), Array("def\nne".utf8), Array("xt\n".utf8)]
        #expect(items(reader(chunks, limit: 8)) == [.tooLong, .line("next")])
        // A long line at the end of input is marked too.
        #expect(items(reader("123456789", limit: 8)) == [.tooLong])
    }

    @Test func theLimitIsOneMebibyte() {
        #expect(LineReader.limit == 1_048_576)
        let long = [UInt8](repeating: 0x61, count: LineReader.limit + 1)
        let next = Array("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}\n".utf8)
        let chunks = stride(from: 0, to: long.count, by: 65_536).map { Array(long[$0..<min($0 + 65_536, long.count)]) }
            + [[0x0A], next]
        #expect(items(reader(chunks)) == [.tooLong, .line(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)])
        let exactly = [UInt8](repeating: 0x61, count: LineReader.limit)
        let kept = stride(from: 0, to: exactly.count, by: 65_536).map { Array(exactly[$0..<$0 + 65_536]) } + [[0x0A]]
        #expect(items(reader(kept)) == [.line(String(repeating: "a", count: LineReader.limit))])
        let keptCRLF = stride(from: 0, to: exactly.count, by: 65_536).map { Array(exactly[$0..<$0 + 65_536]) } + [[0x0D, 0x0A]]
        #expect(items(reader(keptCRLF)) == [.line(String(repeating: "a", count: LineReader.limit))])
    }

    @Test func theReaderReadsAFileDescriptor() throws {
        let pipe = Pipe()
        pipe.fileHandleForWriting.write(Data("one\ntwo\n".utf8))
        try pipe.fileHandleForWriting.close()
        let reader = LineReader(fileDescriptor: pipe.fileHandleForReading.fileDescriptor)
        #expect(items(reader) == [.line("one"), .line("two")])
    }

    @Test func theItemsCanBeAwaited() async {
        var all: [LineReader.Item] = []
        for await item in reader("one\ntwo\n").items() { all.append(item) }
        #expect(all == [.line("one"), .line("two")])
    }

    // MARK: the server's answer to a line that is not a request it can read

    private static let parseError = #"{"error":{"code":-32700,"message":"Parse error"},"jsonrpc":"2.0"}"#
    private static let invalid = #"{"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}"#

    private func answer(_ item: LineReader.Item) async -> String? {
        await MCPServer(tools: NoTools()).handle(item)
    }

    @Test func badJSONGetsAParseError() async {
        #expect(await answer(.line("{not json")) == Self.parseError)
        #expect(await answer(.line(#"{"jsonrpc":"2.0","id":1,"method":"ping"} x"#)) == Self.parseError)
    }

    @Test func aLineThatIsNotUTF8GetsAParseError() async {
        #expect(await answer(.notUTF8) == Self.parseError)
        #expect(items(reader([[0xFF, 0x0A]])) == [.notUTF8])
    }

    @Test func aLineTooLongIsAnInvalidRequest() async {
        #expect(await answer(.tooLong) == Self.invalid)
    }

    @Test func aBatchIsAnInvalidRequest() async {
        #expect(await answer(.line(#"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#)) == Self.invalid)
        #expect(await answer(.line("[]")) == Self.invalid)
        #expect(await answer(.line("7")) == Self.invalid)
    }

    @Test func anIdThatIsNotAStringOrAnIntegerIsAnInvalidRequest() async {
        for id in ["null", "1.5", "true", "{}", "[1]"] {
            #expect(await answer(.line(#"{"jsonrpc":"2.0","id":\#(id),"method":"ping"}"#)) == Self.invalid, "\(id)")
        }
    }

    @Test func aRequestWithNoMethodIsAnInvalidRequestWithItsId() async {
        #expect(await answer(.line(#"{"jsonrpc":"2.0","id":"x"}"#))
                == #"{"error":{"code":-32600,"message":"Invalid Request"},"id":"x","jsonrpc":"2.0"}"#)
        #expect(await answer(.line(#"{"jsonrpc":"2.0","id":3,"method":7}"#))
                == #"{"error":{"code":-32600,"message":"Invalid Request"},"id":3,"jsonrpc":"2.0"}"#)
    }

    @Test func anUnknownMethodIsNotFound() async {
        #expect(await answer(.line(#"{"jsonrpc":"2.0","id":10,"method":"no/such"}"#))
                == #"{"error":{"code":-32601,"message":"Method not found"},"id":10,"jsonrpc":"2.0"}"#)
    }

    @Test func aNotificationNeverGetsAnAnswer() async {
        for method in ["notifications/initialized", "notifications/cancelled", "notifications/no-such", "ping", "no/such"] {
            #expect(await answer(.line(#"{"jsonrpc":"2.0","method":"\#(method)"}"#)) == nil, "\(method)")
        }
        #expect(await answer(.line(#"{"jsonrpc":"2.0"}"#)) == nil)
    }

    @Test func aLinePastOneMebibyteIsRefusedAndTheNextLineIsAnswered() async {
        let ping = #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#
        let long = [UInt8](repeating: 0x61, count: LineReader.limit + 1)
        let chunks = stride(from: 0, to: long.count, by: 65_536).map { Array(long[$0..<min($0 + 65_536, long.count)]) }
            + [Array(("\n" + ping + "\n").utf8)]
        let server = MCPServer(tools: NoTools())
        var answers: [String] = []
        for await item in reader(chunks).items() {
            if let answer = await server.handle(item) { answers.append(answer) }
        }
        #expect(answers.count == 2)
        #expect(answers.first == Self.invalid)
        #expect(answers.last?.hasPrefix(#"{"id":1,"jsonrpc":"2.0","result":{"#) == true)
    }
}

/// A server with no tools, for the answers that never reach one.
private struct NoTools: MCPTools {
    var entries: [JSONValue] { [] }
    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        MCPToolResult(object: .object([:]), isError: true)
    }
}
