import Foundation
import Testing
@testable import MacMoshKit

/// Reading the MCP server's standard input: lines split by hand (issue #99 part 2, design 3) and each line read as a
/// JSON-RPC message under Ruling R11's envelope rules.
@Suite struct JSONLineTests {
    @Test func badJSONAndBadUTF8AreParseErrors() {
        #expect(RPCMessage.read(Data("{not json".utf8)) == .failure(.parse))
        #expect(RPCMessage.read(Data([0x7B, 0xFF, 0x7D])) == .failure(.parse))
        #expect(RPCError.parse.line() == #"{"error":{"code":-32700,"message":"Parse error"},"jsonrpc":"2.0"}"#)
    }

    @Test func aBatchANullIdAndAFractionIdAreInvalid() {
        for text in [#"[{"jsonrpc":"2.0","id":11,"method":"ping"}]"#, #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#,
                     #"{"jsonrpc":"2.0","id":1.5,"method":"ping"}"#, #"{"jsonrpc":"2.0","id":{},"method":"ping"}"#, "7"] {
            #expect(RPCMessage.read(Data(text.utf8)) == .failure(.invalid(nil)), "\(text)")
        }
        #expect(RPCError.invalid(nil).line() == #"{"error":{"code":-32600,"message":"Invalid Request"},"jsonrpc":"2.0"}"#)
    }

    @Test func idsKeepTheirType() {
        #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#.utf8))
            == .success(.request(id: .int(7), method: "ping", params: nil)))
        #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","id":"7","method":"ping"}"#.utf8))
            == .success(.request(id: .string("7"), method: "ping", params: nil)))
    }

    @Test func noIdIsANotification() {
        #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","method":"notifications/no-such"}"#.utf8))
            == .success(.notification(method: "notifications/no-such")))
        #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0"}"#.utf8)) == .success(.notification(method: nil)))
        #expect(RPCMessage.read(Data(#"{"jsonrpc":"2.0","method":4}"#.utf8)) == .success(.notification(method: nil)))
    }

    @Test func aWrongEnvelopeKeepsItsId() {
        for text in [#"{"jsonrpc":"1.0","id":3,"method":"ping"}"#, #"{"jsonrpc":"2.0","id":3,"method":4}"#,
                     #"{"jsonrpc":"2.0","id":3,"method":"ping","params":[1]}"#] {
            #expect(RPCMessage.read(Data(text.utf8)) == .failure(.invalid(.int(3))), "\(text)")
        }
    }

    @Test func blankLinesAreSkippedAndCRLFIsLF() {
        var s = LineSplitter()
        #expect(s.feed(Data("\n   \r\n{\"a\":1}\r\n".utf8)) == [.line(Data("{\"a\":1}".utf8))])
    }

    @Test func aLineTooLongIsOneMarkerAndTheNextLineIsRead() {
        var s = LineSplitter()
        let items = s.feed(Data(repeating: 0x61, count: 1_048_577) + Data("\n{}\n".utf8))
        #expect(items == [.tooLong, .line(Data("{}".utf8))])
    }

    @Test func aLineTooLongInReadSizedChunksIsOneMarker() {
        var s = LineSplitter()
        var items: [LineItem] = []
        for _ in 0..<17 { items += s.feed(Data(repeating: 0x61, count: 65536)) }
        items += s.feed(Data("\n{}\n".utf8))
        #expect(items == [.tooLong, .line(Data("{}".utf8))])
    }

    @Test func aLineOfExactlyTheLimitWithCRLFIsKept() {
        let line = Data(repeating: 0x61, count: LineSplitter.limit)
        var whole = LineSplitter()
        #expect(whole.feed(line + Data("\r\n".utf8)) == [.line(line)])
        var chunked = LineSplitter()
        var items: [LineItem] = []
        for start in stride(from: 0, to: line.count, by: 65536) { items += chunked.feed(line[start..<start + 65536]) }
        items += chunked.feed(Data("\r".utf8))
        items += chunked.feed(Data("\n".utf8))
        #expect(items == [.line(line)])
    }

    @Test func aLineOfSpacesTooLongIsTooLong() {
        var s = LineSplitter()
        #expect(s.feed(Data(repeating: 0x20, count: LineSplitter.limit + 1) + Data("\n".utf8)) == [.tooLong])
    }

    @Test func aCharacterSplitAcrossReadsIsOneLine() {
        var s = LineSplitter()
        let bytes = Array("\"é\"\n".utf8)
        #expect(s.feed(Data(bytes[..<2])) == [])
        #expect(s.feed(Data(bytes[2...])) == [.line(Data("\"é\"".utf8))])
    }

    @Test func theLastLineWithoutANewlineIsRead() {
        var s = LineSplitter()
        #expect(s.feed(Data("{}".utf8)) == [])
        #expect(s.finish() == [.line(Data("{}".utf8))])
    }

    @Test func theReaderEndsAtTheEndOfInput() async throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        try await runOnOwnThread {
            writer.write(Data("{}\n{}\n".utf8))
            try writer.close()
        }
        var items: [LineItem] = []
        for await item in LineReader.lines(from: pipe.fileHandleForReading.fileDescriptor) {
            items.append(item)
        }
        withExtendedLifetime(pipe) {}
        #expect(items == [.line(Data("{}".utf8)), .line(Data("{}".utf8))])
    }

    @Test func noEncodedLineHoldsANewline() {
        let line = RPCError(code: -32602, message: "a\nb", data: nil, id: .int(1)).line()
        #expect(!line.contains("\n"))
        #expect(line == #"{"error":{"code":-32602,"message":"a\nb"},"id":1,"jsonrpc":"2.0"}"#)
    }
}
