import Foundation

// Design 4.1, "Check", steps 2 to 6 (source [S8]: GitHub's REST API, "Get the latest release"):
// the app asks `GET https://api.github.com/repos/shariqh/macmosh/releases/latest` and reads
// `tag_name`, `draft`, `prerelease`, `html_url` and, for each asset, `name`, `size`,
// `browser_download_url` and `digest`. An offer exists only when the release is not a draft or a
// prerelease, the tag is `vX.Y.Z`, the version is higher than the running app's and not lower than
// the highest version ever verified (section 5, rule 6), exactly one asset is the zip at its exact
// address with a size of 1 to 200,000,000 bytes, and a SHA-256 is known: the asset's `digest`, or,
// when that is null, the first 64 hex characters of the `.sha256` asset at its own exact address.
// Anything else is "no offer". This file only reads bytes; it makes no request and touches no file.

/// What the check found worth offering. Every address is built here from the version, never taken
/// from the feed, so a feed cannot point the download anywhere else.
public struct UpdateOffer: Sendable, Equatable {
    public var version: UpdateVersion
    public var zipAddress: URL
    public var size: Int64
    /// 64 lower-case hex characters; nil until the checksum file has been read.
    public var sha256: String?
    /// Set only when the feed's digest was null.
    public var checksumAddress: URL?
    /// True only when the feed's `html_url` is exactly the release page (design 4.1.6).
    public var showsReleaseNotes: Bool
    public var releasePage: URL { ReleaseFeed.releasePage(version) }

    public init(version: UpdateVersion, zipAddress: URL, size: Int64, sha256: String?,
                checksumAddress: URL?, showsReleaseNotes: Bool) {
        self.version = version
        self.zipAddress = zipAddress
        self.size = size
        self.sha256 = sha256
        self.checksumAddress = checksumAddress
        self.showsReleaseNotes = showsReleaseNotes
    }
}

public enum FeedReading: Sendable, Equatable {
    /// The body is not a JSON object.
    case unreadable
    /// Anything design 4.1.4 does not allow.
    case noOffer
    case offer(UpdateOffer)
    /// The digest was null: `sha256` is nil and `checksumAddress` is set.
    case needsChecksum(UpdateOffer)
}

public enum ReleaseFeed {
    public static let latestAddress = URL(string: "https://api.github.com/repos/shariqh/macmosh/releases/latest")!
    public static let checkTimeout: Duration = .seconds(15)
    /// The longest a whole check may take, the checksum file included. `checkTimeout` limits only silence.
    public static let checkDeadline: Duration = .seconds(60)
    /// Bytes of the feed's body to accept.
    public static let answerLimit = 1_000_000
    /// Bytes of the `.sha256` file to accept.
    public static let checksumLimit = 4_096
    public static let sizeLimit: Int64 = 200_000_000

    /// Also where MacMosh's own build of mosh is published (design #261, step 10).
    static let downloadBase = "https://github.com/shariqh/macmosh/releases/download/"
    private static let pageBase = "https://github.com/shariqh/macmosh/releases/tag/"

    public static func headers(appVersion: String) -> [String: String] {
        ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/\(appVersion)"]
    }

    public static func zipName(_ v: UpdateVersion) -> String { "MacMosh-\(v).zip" }
    public static func checksumName(_ v: UpdateVersion) -> String { "MacMosh-\(v).zip.sha256" }

    public static func assetAddress(_ name: String, _ v: UpdateVersion) -> URL {
        URL(string: "\(downloadBase)v\(v)/\(name)")!
    }

    public static func releasePage(_ v: UpdateVersion) -> URL { URL(string: "\(pageBase)v\(v)")! }

    public static func read(_ body: Data, running: UpdateVersion, highestVerified: UpdateVersion?) -> FeedReading {
        guard let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return .unreadable }
        guard bool(root["draft"]) == false, bool(root["prerelease"]) == false,
              let tag = root["tag_name"] as? String, tag.hasPrefix("v"),
              let version = UpdateVersion(String(tag.dropFirst())),
              version > running, highestVerified.map({ version >= $0 }) ?? true,
              let assets = root["assets"] as? [Any] else { return .noOffer }

        let zip = zipName(version)
        let zips = assets.compactMap { $0 as? [String: Any] }.filter { $0["name"] as? String == zip }
        guard zips.count == 1, let entry = zips.first,
              entry["browser_download_url"] as? String == assetAddress(zip, version).absoluteString,
              let size = integer(entry["size"]), (1...sizeLimit).contains(size) else { return .noOffer }

        var offer = UpdateOffer(
            version: version, zipAddress: assetAddress(zip, version), size: size, sha256: nil,
            checksumAddress: nil, showsReleaseNotes: root["html_url"] as? String == releasePage(version).absoluteString)

        switch entry["digest"] {
        case nil, is NSNull:
            let sum = checksumName(version)
            let sums = assets.compactMap { $0 as? [String: Any] }.filter { $0["name"] as? String == sum }
            guard sums.count == 1,
                  sums[0]["browser_download_url"] as? String == assetAddress(sum, version).absoluteString
            else { return .noOffer }
            offer.checksumAddress = assetAddress(sum, version)
            return .needsChecksum(offer)
        case let text as String:
            guard text.hasPrefix("sha256:"), let hex = hex64(String(text.dropFirst("sha256:".count))) else { return .noOffer }
            offer.sha256 = hex
            return .offer(offer)
        default:
            return .noOffer
        }
    }

    /// The first 64 characters of a `.sha256` file, lower-cased, when all 64 are hex; else nil.
    public static func checksum(fromFile body: Data) -> String? {
        guard body.count >= 64, let head = String(data: body.prefix(64), encoding: .utf8) else { return nil }
        return hex64(head)
    }

    /// The text lower-cased, when it is exactly 64 ASCII hex characters.
    private static func hex64(_ text: String) -> String? {
        let scalars = text.unicodeScalars
        guard scalars.count == 64,
              scalars.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0) })
        else { return nil }
        return text.lowercased()
    }

    /// A JSON true or false, not a number or a string.
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// A JSON number with no fraction, not a boolean.
    private static func integer(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              !CFNumberIsFloatType(number) else { return nil }
        return number.int64Value
    }
}
