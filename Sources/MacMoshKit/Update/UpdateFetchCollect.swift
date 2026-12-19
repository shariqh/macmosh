import CryptoKit
import Foundation

// Design #261, step 2, Hashing: a body that is held in memory instead of written to a file, counted and hashed as it
// arrives, with a hard cap. `UpdateDownloader` keeps its own copy of this loop, because it also writes each piece to
// its `.part` file; the updater does not change.

public enum CollectProblem: Error, Sendable, Equatable {
    /// The body went past `maxBytes`.
    case tooManyBytes
}

extension UpdateFetch {
    /// The whole body and its lower-case hex SHA-256. Throws `CollectProblem.tooManyBytes` at the first piece that
    /// would go past `maxBytes` (the stream is then dropped, which ends the transfer, `UpdateNetwork.get`), the
    /// stream's own error when the transfer breaks, and `CancellationError` when the task is cancelled.
    public static func collect(_ body: AsyncThrowingStream<Data, Error>, maxBytes: Int) async throws -> (Data, String) {
        var bytes = Data()
        var hasher = SHA256()
        for try await piece in body {
            try Task.checkCancellation()
            guard piece.count <= maxBytes - bytes.count else { throw CollectProblem.tooManyBytes }
            bytes.append(piece)
            hasher.update(data: piece)
        }
        // A cancelled task's stream ends early without an error; that is a cancel, not a short body.
        try Task.checkCancellation()
        return (bytes, hasher.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
