import Foundation
import Testing
@testable import MacMoshKit

@Suite struct ReleaseFeedTests {
    let v100 = UpdateVersion(1, 0, 0)
    static let base = "https://github.com/shariqh/macmosh/releases/download/v1.1.0/"
    static let page = "https://github.com/shariqh/macmosh/releases/tag/v1.1.0"
    static let digest = "sha256:" + String(repeating: "ab", count: 32)

    /// An asset as GitHub writes it; `digest: nil` leaves the key out, `NSNull()` writes null.
    func zip(name: String = "MacMosh-1.1.0.zip", size: Any = 12_345_678,
             url: String = base + "MacMosh-1.1.0.zip", digest: Any? = digest) -> [String: Any] {
        var asset: [String: Any] = ["name": name, "size": size, "browser_download_url": url]
        if let digest { asset["digest"] = digest }
        return asset
    }

    func sum(url: String = base + "MacMosh-1.1.0.zip.sha256") -> [String: Any] {
        ["name": "MacMosh-1.1.0.zip.sha256", "size": 100, "browser_download_url": url, "digest": NSNull()]
    }

    func answer(tag: Any = "v1.1.0", draft: Any = false, prerelease: Any = false, html: Any? = page,
                assets: [[String: Any]]? = nil) -> Data {
        var root: [String: Any] = ["tag_name": tag, "draft": draft, "prerelease": prerelease,
                                   "assets": assets ?? [zip()]]
        if let html { root["html_url"] = html }
        return try! JSONSerialization.data(withJSONObject: root)
    }

    func read(_ body: Data, running: UpdateVersion? = nil, floor: UpdateVersion? = nil) -> FeedReading {
        ReleaseFeed.read(body, running: running ?? v100, highestVerified: floor)
    }

    @Test func aGoodAnswerIsAnOffer() {
        #expect(read(answer()) == .offer(UpdateOffer(
            version: UpdateVersion(1, 1, 0),
            zipAddress: URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")!,
            size: 12_345_678, sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)))
    }

    @Test func theAddressesAreTheDesigns() {
        #expect(ReleaseFeed.latestAddress.absoluteString == "https://api.github.com/repos/shariqh/macmosh/releases/latest")
        #expect(ReleaseFeed.headers(appVersion: "1.0.0") == ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/1.0.0"])
        #expect(ReleaseFeed.releasePage(UpdateVersion(1, 1, 0)).absoluteString == Self.page)
        #expect(ReleaseFeed.checkTimeout == .seconds(15) && ReleaseFeed.sizeLimit == 200_000_000)
        let v = UpdateVersion(1, 1, 0)
        #expect(ReleaseFeed.zipName(v) == "MacMosh-1.1.0.zip" && ReleaseFeed.checksumName(v) == "MacMosh-1.1.0.zip.sha256")
        #expect(ReleaseFeed.assetAddress("MacMosh-1.1.0.zip", v).absoluteString == Self.base + "MacMosh-1.1.0.zip")
    }

    @Test func theOfferKnowsItsReleasePage() {
        guard case .offer(let offer) = read(answer()) else { Issue.record("no offer"); return }
        #expect(offer.releasePage.absoluteString == Self.page)
    }

    @Test func draftsAndPrereleasesAreNoOffer() {
        #expect(read(answer(draft: true)) == .noOffer)
        #expect(read(answer(prerelease: true)) == .noOffer)
        #expect(read(answer(draft: "false")) == .noOffer)
        #expect(read(answer(prerelease: "false")) == .noOffer)
        #expect(read(answer(draft: 0)) == .noOffer)
    }

    @Test(arguments: ["1.1.0", "v1.1", "v1.1.0-beta", "v1.1.0.1", "v01.1.0", "V1.1.0", "v1.1.0 "])
    func theTagMustBeVAndThreeNumbers(_ tag: String) {
        #expect(read(answer(tag: tag)) == .noOffer)
    }

    @Test func onlyAHigherVersionIsOffered() {
        #expect(read(answer(), running: UpdateVersion(1, 1, 0)) == .noOffer)
        #expect(read(answer(tag: "v0.9.9", html: nil), running: v100) == .noOffer)
        #expect(read(answer(), running: UpdateVersion(1, 2, 0)) == .noOffer)
    }

    @Test func theMarkIsAFloor() {
        #expect(read(answer(), floor: UpdateVersion(1, 2, 0)) == .noOffer)
        guard case .offer = read(answer(tag: "v1.2.0", assets: [zip(name: "MacMosh-1.2.0.zip",
            url: "https://github.com/shariqh/macmosh/releases/download/v1.2.0/MacMosh-1.2.0.zip")]),
                                 floor: UpdateVersion(1, 2, 0)) else { Issue.record("v1.2.0 is not offered"); return }
    }

    @Test func theZipMustBeNamedAndPlacedExactly() {
        let url = Self.base + "MacMosh-1.1.0.zip"
        #expect(read(answer(assets: [zip(name: "MacMosh-1.1.0-arm64.zip")])) == .noOffer)
        #expect(read(answer(assets: [zip(), zip()])) == .noOffer)
        #expect(read(answer(assets: [zip(url: url + "?x=1")])) == .noOffer)
        #expect(read(answer(assets: [zip(url: url.replacingOccurrences(of: "https", with: "http"))])) == .noOffer)
        #expect(read(answer(assets: [zip(url: "https://github.com/alex/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")])) == .noOffer)
        #expect(read(answer(assets: [])) == .noOffer)
        let noAssets = try! JSONSerialization.data(withJSONObject: ["tag_name": "v1.1.0", "draft": false, "prerelease": false])
        #expect(read(noAssets) == .noOffer)
    }

    @Test(arguments: [(0, false), (1, true), (200_000_000, true), (200_000_001, false), (-1, false)])
    func theSizeMustBeBetweenOneAnd200MB(_ size: Int, _ offered: Bool) {
        if case .offer(let offer) = read(answer(assets: [zip(size: size)])) {
            #expect(offered && offer.size == Int64(size))
        } else {
            #expect(!offered)
        }
    }

    @Test func aSizeThatIsNotAnIntegerIsNoOffer() {
        #expect(read(answer(assets: [zip(size: 12.5)])) == .noOffer)
        #expect(read(answer(assets: [zip(size: true)])) == .noOffer)
        #expect(read(answer(assets: [zip(size: "100")])) == .noOffer)
    }

    @Test func aMalformedDigestIsNoOffer() {
        let bad: [Any] = ["sha1:" + String(repeating: "ab", count: 20), "sha256:" + String(repeating: "a", count: 63),
                          "sha256:" + String(repeating: "a", count: 65), "sha256:" + String(repeating: "z", count: 64),
                          "SHA256:" + String(repeating: "ab", count: 32), String(repeating: "ab", count: 32), 7]
        for digest in bad {
            #expect(read(answer(assets: [zip(digest: digest), sum()])) == .noOffer, "\(digest)")
        }
    }

    @Test func anUpperCaseDigestIsLowerCased() {
        guard case .offer(let offer) = read(answer(assets: [zip(digest: "sha256:" + String(repeating: "AB", count: 32))])) else {
            Issue.record("no offer"); return
        }
        #expect(offer.sha256 == String(repeating: "ab", count: 32))
    }

    @Test func aNullDigestAsksForTheChecksumFile() {
        let address = URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip.sha256")!
        let wanted = UpdateOffer(
            version: UpdateVersion(1, 1, 0),
            zipAddress: URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")!,
            size: 12_345_678, sha256: nil, checksumAddress: address, showsReleaseNotes: true)
        #expect(read(answer(assets: [zip(digest: NSNull()), sum()])) == .needsChecksum(wanted))
        #expect(read(answer(assets: [zip(digest: nil), sum()])) == .needsChecksum(wanted))
        #expect(read(answer(assets: [zip(digest: NSNull())])) == .noOffer)
        #expect(read(answer(assets: [zip(digest: nil)])) == .noOffer)
        #expect(read(answer(assets: [zip(digest: NSNull()), sum(url: address.absoluteString + "?x=1")])) == .noOffer)
        #expect(read(answer(assets: [zip(digest: NSNull()), sum(), sum()])) == .noOffer)
    }

    @Test func theChecksumFileGivesItsFirst64HexCharacters() {
        let hex = String(repeating: "0f", count: 32)
        #expect(ReleaseFeed.checksum(fromFile: Data("\(hex)  MacMosh-1.1.0.zip\n".utf8)) == hex)
        #expect(ReleaseFeed.checksum(fromFile: Data(hex.uppercased().utf8)) == hex)
        #expect(ReleaseFeed.checksum(fromFile: Data(String(hex.dropLast()).utf8)) == nil)
        #expect(ReleaseFeed.checksum(fromFile: Data(("g" + hex.dropFirst()).utf8)) == nil)
        #expect(ReleaseFeed.checksum(fromFile: Data()) == nil)
        #expect(ReleaseFeed.checksum(fromFile: Data([0xff] + Array(hex.utf8))) == nil)
    }

    @Test func releaseNotesOnlyAtTheExactPage() {
        for html: String? in [Self.page + "/", nil, "https://github.com/alex/macmosh/releases/tag/v1.1.0"] {
            guard case .offer(let offer) = read(answer(html: html)) else { Issue.record("no offer for \(html ?? "nil")"); continue }
            #expect(!offer.showsReleaseNotes)
        }
    }

    @Test func onlyAnObjectIsReadable() {
        #expect(read(Data("not json".utf8)) == .unreadable)
        #expect(read(Data("[]".utf8)) == .unreadable)
        #expect(read(Data("\"x\"".utf8)) == .unreadable)
        #expect(read(Data()) == .unreadable)
        #expect(read(Data("{}".utf8)) == .noOffer)
    }
}
