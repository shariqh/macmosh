import Foundation

/// Cuts the MCP server's standard input into lines (issue #99, design 3). It reads in chunks with `read(2)` rather than
/// `readLine()`, which would hold a whole line before its length could be checked (unverified; the design says so
/// without a source). A line ends at `\n`; one `\r` before it goes and doesn't count toward the limit, and a line of
/// nothing but spaces and tabs is skipped.
///
/// One thread at a time uses a reader: `items()` hands it to a thread of its own.
public final class LineReader: @unchecked Sendable {
    public enum Item: Sendable, Equatable {
        case line(String)
        /// A line longer than the limit. Its bytes were dropped up to its newline.
        case tooLong
        /// A line that is not valid UTF-8.
        case notUTF8
    }

    /// The longest line kept, in bytes, without its newline: 1 MiB.
    public static let limit = 1 << 20
    private static let chunkSize = 1 << 16

    private let read: (UnsafeMutableRawBufferPointer) -> Int
    private let limit: Int
    private var pending: [UInt8] = []
    /// Dropping the rest of a line that went past the limit.
    private var dropping = false
    private var ready: [Item] = []
    private var ended = false

    /// `read` fills the buffer it is given and returns how many bytes it put there, or 0 at the end of input.
    init(limit: Int = LineReader.limit, read: @escaping (UnsafeMutableRawBufferPointer) -> Int) {
        self.limit = limit
        self.read = read
    }

    /// Reads `fileDescriptor`, which the reader does not close. A read that fails for a reason other than a signal
    /// counts as the end of input.
    public convenience init(fileDescriptor: Int32) {
        self.init { buffer in
            while true {
                let count = Darwin.read(fileDescriptor, buffer.baseAddress, buffer.count)
                if count < 0, errno == EINTR { continue }
                return max(count, 0)
            }
        }
    }

    /// The next item, or nil at the end of input. Blocks while the input has nothing more yet.
    public func next() -> Item? {
        while ready.isEmpty {
            if ended { return nil }
            fill()
        }
        return ready.removeFirst()
    }

    /// Every item, read on a thread of its own, so reading goes on while the items already read wait to be handled.
    public func items() -> AsyncStream<Item> {
        AsyncStream { continuation in
            Thread {
                while let item = self.next() { continuation.yield(item) }
                continuation.finish()
            }.start()
        }
    }

    // MARK: - Pieces

    private func fill() {
        var chunk = [UInt8](repeating: 0, count: Self.chunkSize)
        let count = chunk.withUnsafeMutableBytes { read($0) }
        guard count > 0 else {
            ended = true
            if !dropping, !pending.isEmpty { take(ArraySlice(), ends: true) }
            return
        }
        var rest = chunk[..<count]
        while let newline = rest.firstIndex(of: 0x0A) {
            take(rest[..<newline], ends: true)
            rest = rest[(newline + 1)...]
        }
        take(rest, ends: false)
    }

    /// Adds `bytes` to the line being read; `ends` says whether the line ends after them.
    private func take(_ bytes: ArraySlice<UInt8>, ends: Bool) {
        if dropping {
            if ends { dropping = false }
            return
        }
        pending.append(contentsOf: bytes)
        // A last `\r` may be the one that goes before the newline, so it doesn't count yet.
        if pending.count - (pending.last == 0x0D ? 1 : 0) > limit {
            pending = []
            ready.append(.tooLong)
            dropping = !ends
            return
        }
        guard ends else { return }
        var line = pending[...]
        pending = []
        if line.last == 0x0D { line = line.dropLast() }
        if line.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) { return }
        if let text = String(validating: line, as: UTF8.self) {
            ready.append(.line(text))
        } else {
            ready.append(.notUTF8)
        }
    }
}
