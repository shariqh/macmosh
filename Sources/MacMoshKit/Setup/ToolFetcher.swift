import Compression
import CryptoKit
import Foundation

// Design #261, step 2: on the Mac you sit at only, a tool's pinned archive and its licence file are downloaded the
// updater's way (`UpdateFetch.follow`: https, and redirects only to GitHub's two asset hosts), held in memory, and
// checked against the pin's size and SHA-256. The programs are then taken out of the archive in memory, because the
// command runner cannot carry binary output (`CommandResult.stdout` is a `String`), and each is checked against its
// member's size and SHA-256. Nothing is written to disk on this Mac, so no file here can get a quarantine mark.
//
// The archive is gzip around tar. Neither layout was read from its standard for this code: gzip's header (RFC 1952)
// and the ustar header are as design #261's own parse of the tmux-builds archive found them (its Source 8), and
// the hand-built archives of `ToolUnpackTests` and one made by `/usr/bin/tar` pin the rest down. Apple's
// Compression framework inflates the DEFLATE body: its `COMPRESSION_ZLIB` is "the raw DEFLATE format as described
// in IETF RFC 1951" (`compression.h` in the macOS SDK).

public enum ToolFetchProblem: Error, Sendable, Equatable {
    /// The request itself failed: no answer, a status other than 200, or a redirect `UpdateFetch` refuses.
    case fetch(FetchProblem)
    /// The body broke off partway.
    case stoppedPartway
    /// A file that is not the pinned one: too many or too few bytes, another SHA-256, an archive that can't be
    /// read, or a program that is missing, stored twice or differs from the pin.
    case mismatch
}

/// What a fetch brings back, checked, in memory.
public struct FetchedTool: Sendable, Equatable {
    /// Each pinned member's bytes, by its stored path.
    public var programs: [String: Data]
    public var licences: Data

    public init(programs: [String: Data], licences: Data) {
        self.programs = programs
        self.licences = licences
    }
}

public struct ToolFetcher: Sendable {
    /// Room in the inflated archive, besides the pinned members, for tar's headers and the entries it skips.
    static let headroom = 64 * 1024

    private let network: UpdateNetwork
    private let appVersion: String

    public init(network: UpdateNetwork, appVersion: String = MacMoshInfo.version) {
        self.network = network
        self.appVersion = appVersion
    }

    /// The pin's programs and licence file. The archive comes first, so a wrong archive fetches nothing more. Throws
    /// `ToolFetchProblem`, or `CancellationError` when the task is cancelled.
    public func fetch(_ pin: ToolPin) async throws -> FetchedTool {
        let archive = try await download(pin.archive)
        let programs = try Self.unpack(archive, members: pin.members)
        let licences = try await download(pin.licences)
        return FetchedTool(programs: programs, licences: licences)
    }

    /// The file's bytes when they are exactly the pinned size and SHA-256.
    func download(_ file: PinnedFile) async throws -> Data {
        let body: AsyncThrowingStream<Data, Error>
        do {
            body = try await UpdateFetch.follow(file.address, network: network,
                                                headers: ["User-Agent": "MacMosh/\(appVersion)"],
                                                timeout: UpdateDownloader.idleTimeout)
        } catch let problem as FetchProblem {
            try Task.checkCancellation()
            throw ToolFetchProblem.fetch(problem)
        }
        let bytes: Data
        let digest: String
        do {
            (bytes, digest) = try await UpdateFetch.collect(body, maxBytes: file.size)
        } catch CollectProblem.tooManyBytes {
            throw ToolFetchProblem.mismatch
        } catch {
            try Task.checkCancellation()
            throw ToolFetchProblem.stoppedPartway
        }
        guard bytes.count == file.size, digest == file.sha256 else { throw ToolFetchProblem.mismatch }
        return bytes
    }

    /// Every member's bytes from a `.tar.gz` held in memory, by stored path, when each is exactly its pinned size and
    /// SHA-256. Every other outcome throws `ToolFetchProblem.mismatch`.
    public static func unpack(_ archive: Data, members: [PinnedMember]) throws -> [String: Data] {
        guard !members.isEmpty else { throw ToolFetchProblem.mismatch }
        let tar = try gunzip([UInt8](archive), limit: members.map(\.size).reduce(headroom, +))
        let programs = try find(Set(members.map(\.path)), in: tar)
        for member in members {
            guard let program = programs[member.path], program.count == member.size,
                  sha256(program) == member.sha256 else { throw ToolFetchProblem.mismatch }
        }
        return programs
    }

    // MARK: - gzip

    /// The inflated bytes: the magic `1f 8b` and method 8, the optional fields FLG names skipped (FEXTRA, FNAME,
    /// FCOMMENT, FHCRC), the DEFLATE body inflated to at most `limit` bytes, and its length checked against the
    /// trailer's ISIZE. The trailer's CRC-32 is not checked: the member's SHA-256 covers the bytes that matter.
    static func gunzip(_ bytes: [UInt8], limit: Int) throws -> [UInt8] {
        let trailer = bytes.count - 8
        guard trailer >= 10, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { throw ToolFetchProblem.mismatch }
        let flags = bytes[3]
        var at = 10
        if flags & 0x04 != 0 {
            guard at + 2 <= trailer else { throw ToolFetchProblem.mismatch }
            at += 2 + (Int(bytes[at]) | Int(bytes[at + 1]) << 8)
        }
        for flag: UInt8 in [0x08, 0x10] where flags & flag != 0 {
            guard at < trailer, let end = bytes[at..<trailer].firstIndex(of: 0) else { throw ToolFetchProblem.mismatch }
            at = end + 1
        }
        if flags & 0x02 != 0 { at += 2 }
        guard at < trailer else { throw ToolFetchProblem.mismatch }
        let inflated = try inflate(bytes[at..<trailer], limit: limit)
        let size = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[trailer + 4 + $1]) << (8 * UInt32($1)) }
        guard UInt32(truncatingIfNeeded: inflated.count) == size else { throw ToolFetchProblem.mismatch }
        return inflated
    }

    /// Raw DEFLATE, inflated into room for `limit + 1` bytes, so a body that inflates past `limit` is caught without
    /// inflating the rest of it. One `compression_stream_process` call may take all the input and still hold output
    /// back: `compression.h` in the macOS SDK has the caller "repeat steps 2 and 3 as necessary to process the entire
    /// stream", and only `COMPRESSION_STATUS_END` means "there will be no further output from the stream". So the call
    /// is repeated while it returns `COMPRESSION_STATUS_OK`, and the body is refused on an error, when the room is
    /// full (past `limit`), or when a call neither took input nor produced output, which would repeat forever.
    private static func inflate(_ input: ArraySlice<UInt8>, limit: Int) throws -> [UInt8] {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK
        else { throw ToolFetchProblem.mismatch }
        defer { compression_stream_destroy(stream) }
        var out = [UInt8](repeating: 0, count: limit + 1)
        let produced = try input.withUnsafeBufferPointer { source in
            try out.withUnsafeMutableBufferPointer { room in
                guard let from = source.baseAddress, let to = room.baseAddress else { throw ToolFetchProblem.mismatch }
                stream.pointee.src_ptr = from
                stream.pointee.src_size = source.count
                stream.pointee.dst_ptr = to
                stream.pointee.dst_size = room.count
                while true {
                    let (inputLeft, roomLeft) = (stream.pointee.src_size, stream.pointee.dst_size)
                    // FINALIZE says no more input is coming, so a cut-short body ends in an error rather than a wait
                    // for more (`compression.h`, `compression_stream_process`).
                    let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                    if status == COMPRESSION_STATUS_END { return room.count - stream.pointee.dst_size }
                    let moved = stream.pointee.src_size < inputLeft || stream.pointee.dst_size < roomLeft
                    guard status == COMPRESSION_STATUS_OK, stream.pointee.dst_size > 0, moved else {
                        throw ToolFetchProblem.mismatch
                    }
                }
            }
        }
        guard produced <= limit else { throw ToolFetchProblem.mismatch }
        return Array(out.prefix(produced))
    }

    // MARK: - tar

    /// The data of each regular file (typeflag `0` or NUL) whose name, a ustar prefix and name joined with `/`,
    /// equals one of `paths` exactly, by that name. Directories, pax headers and entries whose last name part starts
    /// with `._` are skipped, and so is every other entry; a pax header that sets a `path` or a `size` refuses the
    /// whole archive, because it would change what the next header means, and so does a second entry with a name
    /// already found. The whole archive is read; a name it does not hold is left out, for the caller to refuse.
    static func find(_ paths: Set<String>, in tar: [UInt8]) throws -> [String: Data] {
        var found: [String: Data] = [:]
        var at = 0
        while at + 512 <= tar.count {
            let header = tar[at..<(at + 512)]
            if header.allSatisfy({ $0 == 0 }) { break }
            let size = try octal(header.dropFirst(124).prefix(12))
            let start = at + 512
            guard size <= tar.count - start else { throw ToolFetchProblem.mismatch }
            let data = tar[start..<(start + size)]
            let name = entryName(header)
            switch header[at + 156] {
            case UInt8(ascii: "x"), UInt8(ascii: "g"):
                if try paxKeys(data).contains(where: { $0 == "path" || $0 == "size" }) { throw ToolFetchProblem.mismatch }
            case UInt8(ascii: "0"), 0:
                let last = name.split(separator: "/").last ?? ""
                if !last.hasPrefix("._") && paths.contains(name) {
                    guard found[name] == nil else { throw ToolFetchProblem.mismatch }
                    found[name] = Data(data)
                }
            default:
                break
            }
            at = start + (size + 511) / 512 * 512
        }
        return found
    }

    /// The name field, with the prefix field before it when the header is POSIX ustar (`ustar\0`).
    private static func entryName(_ header: ArraySlice<UInt8>) -> String {
        func text(_ offset: Int, _ width: Int) -> String {
            let field = header.dropFirst(offset).prefix(width)
            return String(decoding: field.prefix { $0 != 0 }, as: UTF8.self)
        }
        let name = text(0, 100)
        let ustar = Array(header.dropFirst(257).prefix(6)) == Array("ustar\0".utf8)
        let prefix = ustar ? text(345, 155) : ""
        return prefix.isEmpty ? name : prefix + "/" + name
    }

    /// An octal number, after any leading spaces, ended by NUL, a space or the field's end.
    private static func octal(_ field: ArraySlice<UInt8>) throws -> Int {
        let digits = field.drop { $0 == UInt8(ascii: " ") }.prefix { $0 != 0 && $0 != UInt8(ascii: " ") }
        guard !digits.isEmpty, digits.count <= 11 else { throw ToolFetchProblem.mismatch }
        return try digits.reduce(0) { value, digit in
            guard (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(digit) else { throw ToolFetchProblem.mismatch }
            return value * 8 + Int(digit - UInt8(ascii: "0"))
        }
    }

    /// The keys of a pax header's records, each "<length> <key>=<value>\n" where the length counts the whole record.
    private static func paxKeys(_ data: ArraySlice<UInt8>) throws -> [String] {
        var keys: [String] = []
        var at = data.startIndex
        while at < data.endIndex {
            guard let space = data[at...].firstIndex(of: UInt8(ascii: " ")),
                  let length = Int(String(decoding: data[at..<space], as: UTF8.self)), length > space - at + 2,
                  length <= data.endIndex - at,
                  data[at + length - 1] == UInt8(ascii: "\n"),
                  let equals = data[(space + 1)..<(at + length)].firstIndex(of: UInt8(ascii: "=")) else {
                throw ToolFetchProblem.mismatch
            }
            keys.append(String(decoding: data[(space + 1)..<equals], as: UTF8.self))
            at += length
        }
        return keys
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
