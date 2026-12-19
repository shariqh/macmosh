import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 2, Hashing: `UpdateFetch.collect` keeps a body in memory, stops at the first piece past the cap,
/// and gives the bytes with their lower-case hex SHA-256.
struct UpdateFetchCollectTests {
    func stream(_ pieces: [Data], then error: Error? = nil) -> AsyncThrowingStream<Data, Error> {
        let (body, feed) = AsyncThrowingStream<Data, Error>.makeStream()
        pieces.forEach { feed.yield($0) }
        feed.finish(throwing: error)
        return body
    }

    @Test func itGivesTheBytesAndTheirDigest() async throws {
        let (bytes, digest) = try await UpdateFetch.collect(stream([Data("a".utf8), Data("bc".utf8)]), maxBytes: 3)
        #expect(bytes == Data("abc".utf8))
        // SHA-256 of "abc", as `shasum -a 256` gives it.
        #expect(digest == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func anEmptyBodyIsTheDigestOfNothing() async throws {
        let (bytes, digest) = try await UpdateFetch.collect(stream([]), maxBytes: 10)
        #expect(bytes.isEmpty)
        #expect(digest == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func oneByteOverTheCapStops() async {
        await #expect(throws: CollectProblem.tooManyBytes) {
            try await UpdateFetch.collect(self.stream([Data("ab".utf8), Data("cd".utf8)]), maxBytes: 3)
        }
    }

    /// It stops at the first piece past the cap and reads no further, so a body that would break later never does.
    @Test func itStopsAtTheFirstPiecePastTheCap() async {
        let body = stream([Data(count: 4), Data(count: 1)], then: URLError(.networkConnectionLost))
        await #expect(throws: CollectProblem.tooManyBytes) {
            try await UpdateFetch.collect(body, maxBytes: 3)
        }
    }

    @Test func aStreamThatThrowsThrowsItsOwnError() async {
        let body = stream([Data("ab".utf8)], then: URLError(.networkConnectionLost))
        do {
            _ = try await UpdateFetch.collect(body, maxBytes: 100)
            Issue.record("no error")
        } catch {
            #expect((error as? URLError)?.code == .networkConnectionLost)
        }
    }
}
