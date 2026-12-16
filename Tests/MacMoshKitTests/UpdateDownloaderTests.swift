import CryptoKit
import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateDownloaderTests {
    let zipAddress = "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip"
    let assets = "https://release-assets.githubusercontent.com/z"
    let body = Data(repeating: 7, count: 300_000)

    /// The body in three pieces of 100,000 bytes.
    var chunks: [Data] { [body.prefix(100_000), body.dropFirst(100_000).prefix(100_000), body.suffix(100_000)] }

    func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Release 1.1.0 whose zip is `body`.
    var offer: UpdateOffer {
        UpdateOffer(version: UpdateVersion(1, 1, 0), zipAddress: URL(string: zipAddress)!, size: Int64(body.count),
                    sha256: hex(body), checksumAddress: nil, showsReleaseNotes: true)
    }

    /// The zip's address redirects once to GitHub's asset host, which answers `reply`.
    func network(_ reply: FakeNetwork.Reply) -> FakeNetwork {
        FakeNetwork([zipAddress: .redirect(assets), assets: reply])
    }

    func downloader(_ net: FakeNetwork, _ paths: Paths, log: Box<[String]> = Box([])) -> UpdateDownloader {
        UpdateDownloader(network: net, paths: paths, appVersion: "1.0.0", log: { log.value.append($0) })
    }

    /// What `updatesDir` holds, by name; empty when it does not exist.
    func leftovers(_ paths: Paths) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: paths.updatesDir.path)) ?? []
    }

    func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    /// Downloads `offer` and expects `failure`, with nothing left in `updatesDir`.
    func expectFailure(_ failure: UpdateFailure, _ net: FakeNetwork, offer: UpdateOffer? = nil) async throws {
        let paths = try temporaryPaths()
        let log = Box<[String]>([])
        await #expect(throws: failure) {
            _ = try await downloader(net, paths, log: log).download(offer ?? self.offer, progress: { _ in })
        }
        #expect(leftovers(paths).isEmpty)
        #expect(log.value.last == UpdateLog.downloadEnded(failure))
    }

    @Test func aGoodDownloadIsRenamedIntoItsFolder() async throws {
        let paths = try temporaryPaths()
        let net = network(.ok(chunks))
        let seen = Box<[Double]>([]), log = Box<[String]>([])
        let zip = try await downloader(net, paths, log: log).download(offer, progress: { seen.value.append($0) })

        let folder = zip.deletingLastPathComponent()
        #expect(zip.lastPathComponent == "MacMosh-1.1.0.zip")
        #expect(folder.deletingLastPathComponent().standardizedFileURL == paths.updatesDir.standardizedFileURL)
        #expect(folder.lastPathComponent.wholeMatch(of: /download-[0-9a-f]{16}/) != nil)
        #expect(try mode(paths.updatesDir) == 0o700)
        #expect(try mode(folder) == 0o700)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["MacMosh-1.1.0.zip"])
        #expect(try Data(contentsOf: zip) == body)

        #expect(seen.value == seen.value.sorted() && Set(seen.value).count == seen.value.count)
        #expect(seen.value.last == 1.0)
        #expect(net.requests.map(\.url) == [zipAddress, assets])
        #expect(net.requests.allSatisfy { $0.headers == ["User-Agent": "MacMosh/1.0.0"] && $0.timeout == .seconds(60) })
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadEnded(nil)])
    }

    @Test func anUpdatesFolderThatExistedIsSetTo0700() async throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.updatesDir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o755])
        _ = try await downloader(network(.ok(chunks)), paths).download(offer, progress: { _ in })
        #expect(try mode(paths.updatesDir) == 0o700)
    }

    @Test func aRedirectToAnotherHostLeavesNothing() async throws {
        let net = FakeNetwork([zipAddress: .redirect("https://example.com/z"), "https://example.com/z": .ok(chunks)])
        try await expectFailure(.downloadStopped, net)
        #expect(net.requests.map(\.url) == [zipAddress])
    }

    @Test func sixRedirectsLeaveNothing() async throws {
        let hops = (1...6).map { "https://release-assets.githubusercontent.com/\($0)" }
        var replies: [String: FakeNetwork.Reply] = [zipAddress: .redirect(hops[0])]
        for (index, hop) in hops.enumerated() {
            replies[hop] = index + 1 < hops.count ? .redirect(hops[index + 1]) : .ok(chunks)
        }
        try await expectFailure(.downloadStopped, FakeNetwork(replies))
    }

    /// The body stays open behind a shut gate, so only a downloader that stops at the first byte over the size returns.
    @Test(.timeLimit(.minutes(1))) func aStreamLongerThanTheSizeStops() async throws {
        let gate = Gate()
        try await expectFailure(.mismatch, network(.gate(chunks + [Data([7])], gate)))
        await gate.open()
    }

    @Test func aShortStreamIsAMismatch() async throws {
        try await expectFailure(.mismatch, network(.ok([body.dropLast()])))
    }

    @Test func aWrongDigestLeavesNothing() async throws {
        var wrong = offer
        wrong.sha256 = String(repeating: "ab", count: 32)
        try await expectFailure(.mismatch, network(.ok(chunks)), offer: wrong)

        // A digest that was never read is a mismatch before any request.
        var unknown = offer
        unknown.sha256 = nil
        let net = network(.ok(chunks))
        try await expectFailure(.mismatch, net, offer: unknown)
        #expect(net.requests.isEmpty)
    }

    @Test func aStreamThatStopsLeavesNothing() async throws {
        try await expectFailure(.downloadStopped, network(.breaksAfter([chunks[0]])))
    }

    @Test func aStatusOtherThan200LeavesNothing() async throws {
        try await expectFailure(.downloadStopped, network(.status(404)))
    }

    @Test func cancelLeavesNothing() async throws {
        let paths = try temporaryPaths()
        let gate = Gate()
        let seen = Box<[Double]>([]), log = Box<[String]>([])
        let loader = downloader(network(.gate([chunks[0]], gate)), paths, log: log)
        let task = Task { try await loader.download(offer, progress: { seen.value.append($0) }) }

        // The first piece is written and the rest is held back by the gate. The wait counts 500 looks, 10 ms apart,
        // instead of watching the clock, because a test run can be held up for longer than five seconds (issue #267).
        for _ in 0..<500 {
            if !seen.value.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(seen.value.count == 1)
        #expect(await gate.reached())
        #expect(leftovers(paths).count == 1)

        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        await gate.open()
        #expect(leftovers(paths).isEmpty)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadCancelled])
    }

    /// Issue #232: the release's size goes with every request, so the network stops a longer body before it piles up.
    @Test func eachRequestCarriesTheReleasesSize() async throws {
        let net = network(.ok(chunks))
        _ = try await downloader(net, try temporaryPaths()).download(offer, progress: { _ in })
        #expect(net.byteLimits == [offer.size, offer.size])
    }

    /// The real network against the stand-in: a body the network stops at the release's size is the same mismatch as
    /// a body the reader refuses, not a stopped download.
    @Test(.timeLimit(.minutes(1))) func aBodyTheNetworkStopsIsAMismatch() async throws {
        let piece = Data(repeating: 7, count: 1_000)
        StandInProtocol.book.serve("zip-over", .answer(status: 200, headers: [:], pieces: Array(repeating: piece, count: 5)))
        var over = offer
        over.zipAddress = URL(string: StandInProtocol.address("zip-over"))!
        over.size = 3_000
        over.sha256 = hex(Data(repeating: 7, count: 3_000))
        let paths = try temporaryPaths()
        let log = Box<[String]>([])
        let loader = UpdateDownloader(network: URLSessionUpdateNetwork(protocolClasses: [StandInProtocol.self]), paths: paths,
                                      appVersion: "1.0.0", log: { log.value.append($0) })
        await #expect(throws: UpdateFailure.mismatch) {
            _ = try await loader.download(over, progress: { _ in })
        }
        #expect(leftovers(paths).isEmpty)
        #expect(log.value.last == UpdateLog.downloadEnded(.mismatch))
    }
}
