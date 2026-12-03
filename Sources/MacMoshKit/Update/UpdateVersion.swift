import Foundation

/// A MacMosh version, `major.minor.patch`. Release tags, file names and the feed carry it as text,
/// so the parser is strict: anything but three plain numbers is not a version.
public struct UpdateVersion: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int

    /// "X.Y.Z": three parts of ASCII digits, 1 to 9 digits each, no leading zero except "0" itself; nothing else.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            let scalars = part.unicodeScalars
            guard (1...9).contains(scalars.count),
                  scalars.allSatisfy({ ("0"..."9").contains($0) }),
                  part == "0" || scalars.first != "0",
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        self.init(numbers[0], numbers[1], numbers[2])
    }

    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (a: UpdateVersion, b: UpdateVersion) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let version = UpdateVersion(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a version"))
        }
        self = version
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
