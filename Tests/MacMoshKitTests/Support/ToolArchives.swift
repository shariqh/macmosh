import Compression
import CryptoKit
import Foundation
@testable import MacMoshKit

/// Builds tar and gzip archives by hand, so the unpacker's tests choose every header field. The DEFLATE body comes
/// from Apple's Compression framework, whose `COMPRESSION_ZLIB` is raw DEFLATE (`compression.h` in the macOS SDK).
enum ToolArchives {
    /// One 512-byte ustar header and its data, padded to 512. `magic` is POSIX's `ustar\0` with version `00`
    /// unless a test asks for GNU's `ustar  \0`.
    static func entry(_ name: String, prefix: String = "", type: Character = "0", body: Data = Data(),
                      gnu: Bool = false) -> Data {
        var header = Data(count: 512)
        put(name, at: 0, width: 100, in: &header)
        put("0000755", at: 100, width: 8, in: &header)
        put("0000765", at: 108, width: 8, in: &header)
        put("0000024", at: 116, width: 8, in: &header)
        put(String(format: "%011o", body.count), at: 124, width: 12, in: &header)
        put("14723456701", at: 136, width: 12, in: &header)
        header[156] = type.asciiValue ?? 0
        if gnu {
            put("ustar  ", at: 257, width: 8, in: &header)
        } else {
            put("ustar", at: 257, width: 6, in: &header)
            put("00", at: 263, width: 2, in: &header)
        }
        put("alex", at: 265, width: 32, in: &header)
        put("staff", at: 297, width: 32, in: &header)
        put(prefix, at: 345, width: 155, in: &header)
        // The checksum: the header's bytes summed with the checksum field read as eight spaces.
        put("        ", at: 148, width: 8, in: &header)
        let sum = header.reduce(0) { $0 + Int($1) }
        put(String(format: "%06o", sum) + "\0 ", at: 148, width: 8, in: &header)
        return header + body + Data(count: (512 - body.count % 512) % 512)
    }

    /// A pax extended header (`x`, or `g` for a global one) carrying these records, each "<length> key=value\n".
    static func pax(_ records: [(String, String)], type: Character = "x") -> Data {
        var text = ""
        for (key, value) in records {
            let rest = " \(key)=\(value)\n"
            var length = rest.utf8.count + 1
            while String(length).utf8.count + rest.utf8.count != length { length += 1 }
            text += String(length) + rest
        }
        return entry("PaxHeader/tmux", type: type, body: Data(text.utf8))
    }

    /// Entries followed by the two zero blocks that end a tar archive.
    static func tar(_ entries: [Data]) -> Data {
        entries.reduce(Data(), +) + Data(count: 1024)
    }

    /// `data` in gzip's layout: magic, method 8, flags, then the optional fields the flags name, the DEFLATE body,
    /// and the CRC-32 and length of the data.
    static func gzip(_ data: Data, name: String? = nil, extra: Data? = nil, comment: String? = nil,
                     headerCRC: Bool = false, method: UInt8 = 8) -> Data {
        var flags: UInt8 = 0
        if headerCRC { flags |= 0x02 }
        if extra != nil { flags |= 0x04 }
        if name != nil { flags |= 0x08 }
        if comment != nil { flags |= 0x10 }
        var out = Data([0x1f, 0x8b, method, flags, 0, 0, 0, 0, 0, 3])
        if let extra {
            out += le16(extra.count) + extra
        }
        if let name { out += Data(name.utf8) + Data([0]) }
        if let comment { out += Data(comment.utf8) + Data([0]) }
        if headerCRC { out += le16(Int(crc32(out) & 0xffff)) }
        out += deflate(data)
        out += le32(crc32(data)) + le32(UInt32(truncatingIfNeeded: data.count))
        return out
    }

    /// Raw DEFLATE, by the Compression framework.
    static func deflate(_ data: Data) -> Data {
        let capacity = data.count + 4096
        var out = Data(count: capacity)
        let written = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_encode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        precondition(written > 0, "deflate failed")
        return out.prefix(written)
    }

    /// gzip's CRC-32 (the reflected polynomial 0xedb88320), a byte at a time from a 256-entry table.
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        crcTable.withUnsafeBufferPointer { table in
            data.withUnsafeBytes { bytes in
                for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8) }
            }
        }
        return ~crc
    }

    /// Each byte's CRC-32 step, worked out bit by bit once.
    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
        return crc
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// A stand-in program: bytes a test can tell apart, about the size of a small file.
    static func program(_ seed: UInt8 = 7, count: Int = 3_000) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(seed)) })
    }

    /// The member pin for `program` stored as `path`.
    static func member(_ program: Data, path: String = "tmux") -> PinnedMember {
        PinnedMember(path: path, size: program.count, sha256: sha256(program))
    }

    private static func put(_ text: String, at offset: Int, width: Int, in header: inout Data) {
        let bytes = Array(text.utf8.prefix(width))
        header.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
    }

    private static func le16(_ value: Int) -> Data { Data([UInt8(value & 0xff), UInt8((value >> 8) & 0xff)]) }

    private static func le32(_ value: UInt32) -> Data {
        Data((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }
}
