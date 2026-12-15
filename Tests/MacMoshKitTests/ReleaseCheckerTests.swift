import Foundation
import Testing
@testable import MacMoshKit

@Suite struct ReleaseCheckerTests: FeedSamples {
    let v100 = UpdateVersion(1, 0, 0)
    let latest = "https://api.github.com/repos/shariqh/macmosh/releases/latest"
    let sumAddress = Self.base + "MacMosh-1.1.0.zip.sha256"
    let hex = String(repeating: "0f", count: 32)
    let offer110 = UpdateOffer(
        version: UpdateVersion(1, 1, 0), zipAddress: URL(string: Self.base + "MacMosh-1.1.0.zip")!, size: 12_345_678,
        sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)

    func check(_ net: FakeNetwork) async -> UpdateCheckOutcome {
        await ReleaseChecker(network: net, appVersion: "1.0.0", sleep: Self.never).check(running: v100, highestVerified: nil)
    }

    /// A sleep that ends only when its task is cancelled, so the overall limit decides no test but its own.
    static let never: @Sendable (Duration) async -> Void = { _ in
        let (wait, keep) = AsyncStream<Never>.makeStream()
        for await _ in wait {}
        withExtendedLifetime(keep) {}
    }

    /// The answer of a release whose zip has a null digest, so the check reads the checksum file.
    var nullDigest: Data { answer(assets: [zip(digest: NSNull()), sum()]) }

    /// `body` with spaces after it, `count` bytes in all.
    func padded(_ body: Data, to count: Int) -> Data {
        body + Data(repeating: UInt8(ascii: " "), count: count - body.count)
    }

    /// `body` in two pieces, so a reader must add them up.
    func halves(_ body: Data) -> [Data] {
        [body.prefix(body.count / 2), body.dropFirst(body.count / 2)]
    }

    @Test func theCheckIsOneRequestWithTheDesignsHeaders() async {
        let net = FakeNetwork([latest: .ok([answer()])])
        #expect(await ReleaseChecker(network: net, appVersion: "1.0.0", sleep: Self.never).check(running: v100, highestVerified: nil) == .answered(offer110))
        #expect(net.requests.map(\.url) == ["https://api.github.com/repos/shariqh/macmosh/releases/latest"])
        #expect(net.requests[0].headers == ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/1.0.0"] && net.requests[0].timeout == .seconds(15))
    }

    @Test func noOfferIsStillAnAnswer() async {
        let net = FakeNetwork([latest: .ok([answer(draft: true)])])
        #expect(await check(net) == .answered(nil))
        #expect(net.requests.count == 1)
    }

    @Test(arguments: [403, 404, 500, 304]) func onlyTwoHundredIsAnAnswer(_ status: Int) async {
        let net = FakeNetwork([latest: .status(status)])
        #expect(await check(net) == .failed)
        #expect(net.requests.count == 1)
    }

    @Test func noNetworkOrABadBodyIsNoAnswer() async {
        #expect(await check(FakeNetwork([latest: .transportError])) == .failed)
        #expect(await check(FakeNetwork([latest: .ok([Data("not json".utf8)])])) == .failed)
        #expect(await check(FakeNetwork([latest: .breaksAfter(halves(answer()))])) == .failed)
        #expect(await check(FakeNetwork([latest: .ok(halves(padded(answer(), to: ReleaseFeed.answerLimit + 1)))])) == .failed)
        #expect(await check(FakeNetwork([latest: .ok(halves(padded(answer(), to: ReleaseFeed.answerLimit)))])) == .answered(offer110))
    }

    @Test func aNullDigestFetchesTheChecksumFileThroughItsRedirect() async {
        let net = FakeNetwork([
            latest: .ok([nullDigest]),
            sumAddress: .redirect("https://release-assets.githubusercontent.com/x"),
            "https://release-assets.githubusercontent.com/x": .ok([Data("\(hex)  MacMosh-1.1.0.zip\n".utf8)]),
        ])
        var wanted = offer110
        wanted.sha256 = hex
        wanted.checksumAddress = URL(string: sumAddress)!
        #expect(await check(net) == .answered(wanted))
        #expect(net.requests.map(\.url) == [latest, sumAddress, "https://release-assets.githubusercontent.com/x"])
        for request in net.requests.dropFirst() {
            #expect(request.headers == ["User-Agent": "MacMosh/1.0.0"] && request.timeout == .seconds(15))
        }
    }

    @Test func aChecksumFileThatCantBeReadIsNoAnswer() async {
        let file = Data("\(hex)  MacMosh-1.1.0.zip\n".utf8)
        let replies: [FakeNetwork.Reply] = [
            .status(404), .ok([Data("nothing".utf8)]), .transportError, .breaksAfter([file]),
            .redirect("https://example.com/x"), .ok(halves(padded(file, to: ReleaseFeed.checksumLimit + 1))),
        ]
        for reply in replies {
            #expect(await check(FakeNetwork([latest: .ok([nullDigest]), sumAddress: reply])) == .failed, "\(reply)")
        }
        guard case .answered(let offer?) = await check(FakeNetwork([
            latest: .ok([nullDigest]), sumAddress: .ok(halves(padded(file, to: ReleaseFeed.checksumLimit))),
        ])) else { Issue.record("a checksum file of exactly the limit is not read"); return }
        #expect(offer.sha256 == hex)
    }

    /// The bodies stay open until their gates open, so a reader that waited for the end of an over-long body
    /// would wait here until the time limit.
    @Test(.timeLimit(.minutes(1))) func readingStopsAtTheFirstByteOverTheLimit() async {
        let feedGate = Gate(), fileGate = Gate()
        let feed = FakeNetwork([latest: .gate([Data(count: ReleaseFeed.answerLimit), Data(count: 1)], feedGate)])
        #expect(await check(feed) == .failed)
        let file = FakeNetwork([
            latest: .ok([nullDigest]),
            sumAddress: .gate([Data(hex.utf8), Data(count: ReleaseFeed.checksumLimit - 64), Data(count: 1)], fileGate),
        ])
        #expect(await check(file) == .failed)
        for gate in [feedGate, fileGate] {
            #expect(await gate.reached())
            await gate.open()
        }
    }

    /// `checkTimeout` limits only silence. The stand-in has no silence limit, so a body that stays open stands here
    /// for one that sends a byte now and then and never ends. The injected sleep is the overall limit: it ends once
    /// the body is open, and the check must then give up without waiting for the body, during the feed's answer
    /// and during the checksum file alike.
    @Test(.timeLimit(.minutes(1))) func theWholeCheckHasATimeLimit() async {
        #expect(ReleaseFeed.checkDeadline == .seconds(60))
        let feedGate = Gate(), fileGate = Gate()
        let feed = FakeNetwork([latest: .gate([Data("{".utf8)], feedGate)])
        let file = FakeNetwork([latest: .ok([nullDigest]), sumAddress: .gate([Data(hex.prefix(10).utf8)], fileGate)])
        for (net, gate, urls) in [(feed, feedGate, [latest]), (file, fileGate, [latest, sumAddress])] {
            let asked = Asked()
            let checker = ReleaseChecker(network: net, appVersion: "1.0.0", sleep: { limit in
                await asked.add(limit)
                _ = await gate.reached()
            })
            #expect(await checker.check(running: v100, highestVerified: nil) == .failed)
            #expect(await asked.limits == [ReleaseFeed.checkDeadline])
            #expect(net.requests.map(\.url) == urls)
            await gate.open()
        }
    }

    @Test(arguments: ["http://release-assets.githubusercontent.com/x", "https://example.com/x",
                      "https://alex:pw@release-assets.githubusercontent.com/x", "https://release-assets.githubusercontent.com:8443/x",
                      "/shariqh/macmosh/x", "https://release-assets.githubusercontent.com.example.com/x"])
    func theseRedirectsAreRefused(_ location: String) {
        #expect(UpdateFetch.allowedRedirect(location, from: URL(string: "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip")!) == nil)
    }

    @Test func theTwoHostsAreAllowed() {
        let from = URL(string: Self.base + "MacMosh-1.1.0.zip")!
        for location in ["https://release-assets.githubusercontent.com/x?sig=1", "https://release-assets.githubusercontent.com:443/x",
                         "https://objects.githubusercontent.com/x?sig=1", "https://objects.githubusercontent.com:443/x"] {
            #expect(UpdateFetch.allowedRedirect(location, from: from) == URL(string: location)!, "\(location)")
        }
        #expect(UpdateFetch.redirectHosts == ["release-assets.githubusercontent.com", "objects.githubusercontent.com"])
        #expect(UpdateFetch.maxRedirects == 5)
    }

    /// `start`, then `count` redirects on the assets host, then a 200 with "zip".
    func chain(_ count: Int) -> (start: URL, net: FakeNetwork) {
        let start = Self.base + "MacMosh-1.1.0.zip"
        let hops = (1...count).map { "https://release-assets.githubusercontent.com/\($0)" }
        var replies: [String: FakeNetwork.Reply] = [hops[count - 1]: .ok([Data("zip".utf8)])]
        for (from, to) in Swift.zip([start] + hops.dropLast(), hops) { replies[from] = .redirect(to) }
        return (URL(string: start)!, FakeNetwork(replies))
    }

    @Test func fiveRedirectsAreFollowedAndSixAreNot() async throws {
        let five = chain(5)
        let body = try await UpdateFetch.follow(five.start, network: five.net, headers: ["User-Agent": "MacMosh/1.0.0"], timeout: .seconds(15))
        var bytes = Data()
        for try await piece in body { bytes.append(piece) }
        #expect(bytes == Data("zip".utf8))
        #expect(five.net.requests.count == 6)

        let six = chain(6)
        await #expect(throws: FetchProblem.tooManyRedirects) {
            _ = try await UpdateFetch.follow(six.start, network: six.net, headers: [:], timeout: .seconds(15))
        }
        #expect(six.net.requests.count == 6)
    }

    @Test func followNamesTheProblem() async {
        let start = Self.base + "MacMosh-1.1.0.zip"
        let cases: [(FakeNetwork.Reply, FetchProblem)] = [
            (.transportError, .transport), (.status(404), .status(404)), (.status(304), .status(304)),
            (.redirect("https://example.com/x"), .badRedirect), (.redirect("/shariqh/macmosh/x"), .badRedirect),
        ]
        for (reply, problem) in cases {
            await #expect(throws: problem) {
                _ = try await UpdateFetch.follow(URL(string: start)!, network: FakeNetwork([start: reply]), headers: [:], timeout: .seconds(15))
            }
        }
    }

    /// Issue #232: each request carries the limit its reader enforces, so the network stops a longer body before it
    /// piles up unread. The checksum file's limit goes with the redirect too.
    @Test func eachRequestCarriesItsReadersLimit() async {
        let net = FakeNetwork([
            latest: .ok([nullDigest]),
            sumAddress: .redirect("https://release-assets.githubusercontent.com/x"),
            "https://release-assets.githubusercontent.com/x": .ok([Data("\(hex)  MacMosh-1.1.0.zip\n".utf8)]),
        ])
        guard case .answered(_?) = await check(net) else { Issue.record("no offer"); return }
        let feed = Int64(ReleaseFeed.answerLimit), file = Int64(ReleaseFeed.checksumLimit)
        #expect(net.byteLimits == [feed, file, file])
    }

    @Test func followPassesItsLimitOnEveryRequest() async throws {
        let two = chain(2)
        for try await _ in try await UpdateFetch.follow(two.start, network: two.net, headers: [:], timeout: .seconds(15),
                                                        byteLimit: 3) {}
        #expect(two.net.byteLimits == [3, 3, 3])
        let none = chain(1)
        for try await _ in try await UpdateFetch.follow(none.start, network: none.net, headers: [:], timeout: .seconds(15)) {}
        #expect(none.net.byteLimits == [nil, nil])
    }

    /// A test's network that wraps the fake and has only the three-argument `get`, as other test branches write it.
    struct WrappedNetwork: UpdateNetwork {
        let fake: FakeNetwork

        func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse {
            try await fake.get(url, headers: headers, timeout: timeout)
        }
    }

    /// Such a network still conforms and still serves a request with a limit, unapplied; the fake records a nil limit
    /// for each call it gets, so its two lists stay the same length.
    @Test func aNetworkWithoutTheLimitStillServes() async throws {
        let one = chain(1)
        var bytes = Data()
        for try await piece in try await UpdateFetch.follow(one.start, network: WrappedNetwork(fake: one.net), headers: [:],
                                                            timeout: .seconds(15), byteLimit: 1) { bytes.append(piece) }
        #expect(bytes == Data("zip".utf8))
        #expect(one.net.requests.count == 2)
        #expect(one.net.byteLimits == [nil, nil])
    }
}

/// The limits a checker's sleep was asked for.
private actor Asked {
    private(set) var limits: [Duration] = []
    func add(_ limit: Duration) { limits.append(limit) }
}
