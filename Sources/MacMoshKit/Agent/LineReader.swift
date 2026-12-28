import Foundation

/// One item read from the MCP server's standard input (issue #99 part 2, design 3).
public enum LineItem: Sendable, Equatable {
    /// A whole line's bytes, without its newline.
    case line(Data)
    /// A line longer than `LineSplitter.limit`, given once and thrown away up to its newline.
    case tooLong
}

/// Splits bytes into lines on `\n`. It works on bytes and hands on whole lines only, so a character whose bytes
/// arrive in two reads is decoded once, whole (the plan's review focus 1).
public struct LineSplitter: Sendable {
    public static let limit = 1_048_576

    private var pending: [UInt8] = []
    private var discarding = false

    public init() {}

    public mutating func feed(_ chunk: Data) -> [LineItem] {
        var items: [LineItem] = []
        let bytes = [UInt8](chunk)
        var start = 0
        while start < bytes.count {
            if let newline = bytes[start...].firstIndex(of: 0x0A) {
                if discarding {
                    discarding = false
                } else {
                    pending.append(contentsOf: bytes[start..<newline])
                    if let item = take() { items.append(item) }
                }
                pending.removeAll(keepingCapacity: true)
                start = newline + 1
            } else {
                if !discarding {
                    pending.append(contentsOf: bytes[start...])
                    // One byte more than the limit may still be the `\r` of a line that fits, so only a line past
                    // that is known to be too long before its newline comes.
                    if pending.count > Self.limit + 1 {
                        items.append(.tooLong)
                        pending.removeAll()
                        discarding = true
                    }
                }
                start = bytes.count
            }
        }
        return items
    }

    /// The last line, when the input ended without a newline.
    public mutating func finish() -> [LineItem] {
        defer {
            pending.removeAll()
            discarding = false
        }
        if discarding { return [] }
        return take().map { [$0] } ?? []
    }

    /// The pending line with one trailing `\r` taken off, nil when it is empty or only spaces. The length comes first,
    /// so a line of spaces past the limit is too long whether its newline came in the same read or a later one.
    private func take() -> LineItem? {
        var line = pending[...]
        if line.last == 0x0D { line = line.dropLast() }
        if line.count > Self.limit { return .tooLong }
        if line.allSatisfy({ $0 == 0x20 }) { return nil }
        return .line(Data(line))
    }
}

public enum LineReader {
    /// The lines read from `fd` until its end or a read error. `read(2)` blocks, so it runs on a thread of its own,
    /// never one of Swift's shared threads, as `ProcessRunner`'s collector does. The caller keeps `fd` open.
    public static func lines(from fd: Int32) -> AsyncStream<LineItem> {
        AsyncStream { continuation in
            let thread = Thread {
                var splitter = LineSplitter()
                var chunk = [UInt8](repeating: 0, count: 65536)
                while true {
                    let n = read(fd, &chunk, chunk.count)
                    if n > 0 {
                        for item in splitter.feed(Data(chunk[0..<n])) { continuation.yield(item) }
                    } else if n < 0 && errno == EINTR {
                        continue
                    } else {
                        break
                    }
                }
                for item in splitter.finish() { continuation.yield(item) }
                continuation.finish()
            }
            thread.name = "LineReader"
            thread.start()
        }
    }
}
