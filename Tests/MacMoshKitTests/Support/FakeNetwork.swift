import Foundation
@testable import MacMoshKit

/// A stand-in `UpdateNetwork`: answers each absolute URL from a table and records every request. An URL the
/// table does not hold is a transport error.
final class FakeNetwork: UpdateNetwork, @unchecked Sendable {
    enum Reply: Sendable {
        /// 200, the body in these pieces.
        case ok([Data])
        /// This status, no body.
        case status(Int)
        /// 302 with this Location, no body.
        case redirect(String)
        /// 200, these pieces, then the transfer breaks.
        case breaksAfter([Data])
        /// The request fails before any answer.
        case transportError
        /// 200, these pieces, then the body stays open until the test opens the gate (`Gate` of
        /// `SettingsRunnerTests.swift`, which holds one task, so one gate per reply).
        case gate([Data], Gate)
    }

    private let replies: [String: Reply]
    private let lock = NSLock()
    private var recorded: [(url: String, headers: [String: String], timeout: Duration)] = []

    /// The requests made so far, oldest first.
    var requests: [(url: String, headers: [String: String], timeout: Duration)] { lock.withLock { recorded } }

    init(_ replies: [String: Reply]) {
        self.replies = replies
    }

    func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse {
        try await get(url, headers: headers, timeout: timeout, byteLimit: nil)
    }

    /// Records the request and its byte limit together, so `requests` and `byteLimits` stay the same length.
    func get(_ url: URL, headers: [String: String], timeout: Duration, byteLimit: Int64?) async throws -> UpdateHTTPResponse {
        lock.withLock {
            recorded.append((url.absoluteString, headers, timeout))
            recordedLimits.append(byteLimit)
        }
        switch replies[url.absoluteString] ?? .transportError {
        case .ok(let pieces):
            return UpdateHTTPResponse(status: 200, location: nil, body: Self.body(pieces, then: nil))
        case .status(let status):
            return UpdateHTTPResponse(status: status, location: nil, body: Self.body([], then: nil))
        case .redirect(let location):
            return UpdateHTTPResponse(status: 302, location: location, body: Self.body([], then: nil))
        case .breaksAfter(let pieces):
            return UpdateHTTPResponse(status: 200, location: nil,
                                      body: Self.body(pieces, then: URLError(.networkConnectionLost)))
        case .transportError:
            throw URLError(.notConnectedToInternet)
        case .gate(let pieces, let gate):
            let (body, feed) = AsyncThrowingStream<Data, Error>.makeStream()
            pieces.forEach { feed.yield($0) }
            Task {
                await gate.hold()
                feed.finish()
            }
            return UpdateHTTPResponse(status: 200, location: nil, body: body)
        }
    }

    private static func body(_ pieces: [Data], then error: Error?) -> AsyncThrowingStream<Data, Error> {
        let (body, feed) = AsyncThrowingStream<Data, Error>.makeStream()
        pieces.forEach { feed.yield($0) }
        feed.finish(throwing: error)
        return body
    }

    private var recordedLimits: [Int64?] = []

    /// The byte limit of each request so far, oldest first. The fake records it and does not apply it, so a reader's
    /// own limit is still what a test of a long body sees.
    var byteLimits: [Int64?] { lock.withLock { recordedLimits } }
}
