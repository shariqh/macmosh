import Foundation
import Testing
@testable import MacMoshKit

/// Answers requests to `https://example.com/…` from a table, inside the session, so the real
/// `URLSessionUpdateNetwork` runs with no network. A body goes out one piece every 20 ms, so a test can stop it
/// part-way. Each test uses its own paths, because the table is shared by tests that run at the same time.
final class StandInProtocol: URLProtocol, @unchecked Sendable {
    enum Canned: Sendable {
        case answer(status: Int, headers: [String: String], pieces: [Data])
        /// 302 through `wasRedirectedTo`, the way a real HTTP load reports a redirect to the session. A session
        /// that follows it stops this load and asks for the target; one that refuses it gets the 302 itself as
        /// the response, sent a tick later.
        case redirect(to: String)
        case failure(URLError.Code)
    }

    struct Seen: Sendable {
        /// The headers of each request to this address, in order.
        var requests: [[String: String]] = []
        /// Pieces still unsent when the session stopped the load; nil if it was not stopped.
        var leftWhenStopped: Int?
        var finished = false
    }

    final class Book: @unchecked Sendable {
        private let lock = NSLock()
        private var canned: [String: Canned] = [:]
        private var seen: [String: Seen] = [:]

        func serve(_ path: String, _ answer: Canned) { lock.withLock { canned[StandInProtocol.address(path)] = answer } }
        func seen(_ path: String) -> Seen? { lock.withLock { seen[StandInProtocol.address(path)] } }
        fileprivate func canned(_ url: String) -> Canned? { lock.withLock { canned[url] } }
        fileprivate func note(_ url: String, _ change: (inout Seen) -> Void) {
            lock.withLock { change(&seen[url, default: Seen()]) }
        }
    }

    static let book = Book()

    static func address(_ path: String) -> String { "https://example.com/" + path }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "example.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    // Touched only on the thread the session calls `startLoading` and `stopLoading` on; the timer runs there too.
    private var timer: Timer?
    private var left: [Data] = []
    /// A response still to send: the 302 a session gets when it refuses the redirect.
    private var later: HTTPURLResponse?
    private var url: String { request.url?.absoluteString ?? "" }

    override func startLoading() {
        Self.book.note(url) { $0.requests.append(request.allHTTPHeaderFields ?? [:]) }
        guard let client, let address = request.url else { return }
        switch Self.book.canned(url) {
        case .answer(let status, let headers, let pieces)?:
            let response = HTTPURLResponse(url: address, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            left = pieces
            startSending()
        case .redirect(let target)?:
            let response = HTTPURLResponse(url: address, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": target])!
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!), redirectResponse: response)
            later = response
            startSending()
        case .failure(let code)?:
            client.urlProtocol(self, didFailWithError: URLError(code))
        case nil:
            client.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
        }
    }

    private func startSending() {
        let timer = Timer(timeInterval: 0.02, target: self, selector: #selector(sendNext), userInfo: nil, repeats: true)
        RunLoop.current.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func sendNext() {
        if let response = later {
            later = nil
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            return
        }
        guard !left.isEmpty else {
            timer?.invalidate()
            timer = nil
            Self.book.note(url) { $0.finished = true }
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didLoad: left.removeFirst())
    }

    override func stopLoading() {
        timer?.invalidate()
        timer = nil
        let left = left.count
        Self.book.note(url) { seen in
            if !seen.finished { seen.leftWhenStopped = left }
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct URLSessionUpdateNetworkTests {
    let net = URLSessionUpdateNetwork(protocolClasses: [StandInProtocol.self])
    let book = StandInProtocol.book

    func url(_ path: String) -> URL { URL(string: StandInProtocol.address(path))! }

    func get(_ path: String, headers: [String: String] = [:]) async throws -> UpdateHTTPResponse {
        try await net.get(url(path), headers: headers, timeout: .seconds(15))
    }

    /// Waits for `condition` on what the stand-in saw at `path`: 500 looks, 10 ms apart, so five seconds when nothing
    /// holds the test up. It counts looks, not time, because a test run can be held up for longer than five seconds
    /// (issue #267): a wait that ended by the clock gave up after a single look.
    func eventually(_ path: String, _ condition: (StandInProtocol.Seen) -> Bool) async -> Bool {
        for _ in 0..<500 {
            if let seen = book.seen(path), condition(seen) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return book.seen(path).map(condition) ?? false
    }

    /// A body long enough that a held-up test does not find it finished before stopping it (issue #267): 3,000
    /// pieces, a minute's worth at the stand-in's one every 20 ms, which is this suite's time limit.
    var long: [Data] { Array(repeating: Data(repeating: 0x61, count: 1_000), count: 3_000) }

    @Test func aTwoHundredGivesItsBodyThenEnds() async throws {
        book.serve("ok", .answer(status: 200, headers: [:], pieces: [Data("one".utf8), Data("two".utf8), Data("three".utf8)]))
        let response = try await get("ok")
        #expect(response.status == 200 && response.location == nil)
        var bytes = Data()
        for try await piece in response.body { bytes.append(piece) }
        #expect(bytes == Data("onetwothree".utf8))
        #expect(book.seen("ok")?.finished == true)
    }

    @Test func aRedirectIsTheResponseAndIsNotFollowed() async throws {
        book.serve("moved", .redirect(to: StandInProtocol.address("moved-to")))
        book.serve("moved-to", .answer(status: 200, headers: [:], pieces: [Data("followed".utf8)]))
        let response = try await get("moved")
        #expect(response.status == 302 && response.location == StandInProtocol.address("moved-to"))
        var bytes = Data()
        for try await piece in response.body { bytes.append(piece) }
        #expect(bytes.isEmpty)
        #expect(book.seen("moved")?.requests.count == 1)
        #expect(book.seen("moved-to") == nil)
    }

    /// The control for the test above: a session that follows redirects does reach the target through the stand-in.
    @Test func aPlainSessionFollowsTheStandInsRedirect() async throws {
        book.serve("plain-moved", .redirect(to: StandInProtocol.address("plain-moved-to")))
        book.serve("plain-moved-to", .answer(status: 200, headers: [:], pieces: [Data("followed".utf8)]))
        let session = plainSession()
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url("plain-moved"))
        #expect((response as? HTTPURLResponse)?.statusCode == 200 && data == Data("followed".utf8))
        #expect(book.seen("plain-moved-to")?.requests.count == 1)
    }

    /// An ephemeral session with the system's own redirect handling, and the stand-in.
    func plainSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StandInProtocol.self] + (configuration.protocolClasses ?? [])
        return URLSession(configuration: configuration)
    }

    @Test func droppingTheBodyStopsTheTransfer() async throws {
        book.serve("drop", .answer(status: 200, headers: [:], pieces: long))
        do {
            let response = try await get("drop")
            var reader = response.body.makeAsyncIterator()
            #expect(try await reader.next() != nil)
        }
        #expect(await eventually("drop") { ($0.leftWhenStopped ?? 0) > 0 })
        #expect(book.seen("drop")?.finished == false)
    }

    @Test func cancellingTheReaderStopsTheTransfer() async throws {
        book.serve("cancel", .answer(status: 200, headers: [:], pieces: long))
        let response = try await get("cancel")
        let reader = Task {
            for try await _ in response.body {}
        }
        #expect(await eventually("cancel") { _ in true })
        try await Task.sleep(for: .milliseconds(100))
        reader.cancel()
        #expect(await eventually("cancel") { ($0.leftWhenStopped ?? 0) > 0 })
        #expect(book.seen("cancel")?.finished == false)
        _ = await reader.result
    }

    /// Issue #232: bytes that arrive faster than they are read must not pile up past the reader's limit. Nobody reads
    /// this body until the transfer has stopped, so only the network can have stopped it, and what was buffered by then
    /// is whole pieces under the limit. Whether the session hands each 1,000-byte piece over in a call of its own is
    /// unverified, so the test asks only for what the limit promises.
    @Test func aBodyOverTheLimitThatNobodyReadsIsStopped() async throws {
        book.serve("over", .answer(status: 200, headers: [:], pieces: long))
        let response = try await net.get(url("over"), headers: [:], timeout: .seconds(15), byteLimit: 5_500)
        try #require(await eventually("over") { ($0.leftWhenStopped ?? 0) > 0 })
        #expect(book.seen("over")?.finished == false)
        var bytes = 0
        await #expect(throws: FetchProblem.tooLong) {
            for try await piece in response.body { bytes += piece.count }
        }
        #expect(bytes > 0 && bytes <= 5_500 && bytes % 1_000 == 0)
    }

    @Test func aBodyOfExactlyTheLimitArrivesWhole() async throws {
        let pieces = [Data(repeating: 0x61, count: 1_000), Data(repeating: 0x62, count: 1_000), Data(repeating: 0x63, count: 500)]
        book.serve("exact", .answer(status: 200, headers: [:], pieces: pieces))
        let response = try await net.get(url("exact"), headers: [:], timeout: .seconds(15), byteLimit: 2_500)
        var bytes = Data()
        for try await piece in response.body { bytes.append(piece) }
        #expect(bytes == pieces.reduce(Data(), +))
        #expect(book.seen("exact")?.finished == true)
    }

    @Test func aTransportErrorThrows() async {
        book.serve("down", .failure(.notConnectedToInternet))
        do {
            _ = try await get("down")
            Issue.record("no error")
        } catch {
            #expect((error as? URLError)?.code == .notConnectedToInternet)
        }
    }

    /// What reaches a `URLProtocol` is the request before the system's HTTP loading adds its own headers and
    /// cookies: a cookie seeded in the session's store is not attached here, and a stand-in's `Set-Cookie` is not
    /// stored. So the cookie half of this test cannot fail through the stand-in; `theSessionKeepsNoCookiesOrCredentials`
    /// pins the settings that keep cookies out.
    @Test func theRequestCarriesExactlyItsHeadersAndNoCookie() async throws {
        book.serve("cookie-set", .answer(status: 200, headers: ["Set-Cookie": "id=alex; Path=/"], pieces: [Data("x".utf8)]))
        book.serve("cookie-check", .answer(status: 200, headers: [:], pieces: [Data("x".utf8)]))
        let headers = ["Accept": "application/vnd.github+json", "User-Agent": "MacMosh/1.0.0"]
        for path in ["cookie-set", "cookie-check"] {
            for try await _ in try await get(path, headers: headers).body {}
        }
        #expect(book.seen("cookie-set")?.requests == [headers])
        #expect(book.seen("cookie-check")?.requests == [headers])
    }

    @Test func theSessionKeepsNoCookiesOrCredentials() {
        let configuration = URLSessionUpdateNetwork().configuration
        #expect(configuration.httpCookieAcceptPolicy == .never && configuration.httpShouldSetCookies == false)
        #expect(configuration.urlCredentialStorage == nil && configuration.urlCache == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
        #expect(configuration.protocolClasses?.contains { $0 == StandInProtocol.self } == false)
    }
}
