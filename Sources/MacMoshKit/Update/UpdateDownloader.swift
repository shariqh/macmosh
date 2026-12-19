import CryptoKit
import Foundation

// Design 4.2 steps 2 to 5, and section 5 rule 1 (the exact file): the zip is streamed from its exact address, with
// redirects followed by hand (`UpdateFetch.follow`), into a folder made for this download under `Updates/`, mode
// 0700. The bytes are counted and hashed as they arrive; the release's size is a hard cap, so a longer stream stops
// at the first piece over it. Only when the stream ends with the exact size and SHA-256 is the `.part` file renamed
// to `MacMosh-X.Y.Z.zip`. Every failure, and a cancel, removes the folder. Stopping the read drops the body
// stream, which ends the transfer (`UpdateNetwork.get`).

public protocol UpdateDownloading: Sendable {
    /// The verified zip, `<updatesDir>/download-<16 hex>/MacMosh-X.Y.Z.zip`. `progress` gets bytes / size, rising.
    /// Throws `UpdateFailure.downloadStopped` or `.mismatch`, or `CancellationError`; every throw leaves no folder.
    func download(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
}

public struct UpdateDownloader: UpdateDownloading {
    /// The longest silence allowed. There is no overall limit: a slow connection may take as long as it needs.
    public static let idleTimeout: Duration = .seconds(60)

    private let network: UpdateNetwork
    private let paths: Paths
    private let appVersion: String
    private let log: @Sendable (String) -> Void

    public init(network: UpdateNetwork, paths: Paths, appVersion: String,
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) }) {
        self.network = network
        self.paths = paths
        self.appVersion = appVersion
        self.log = log
    }

    public func download(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        log(UpdateLog.downloadStarted)
        do {
            let zip = try await fetch(offer, progress: progress)
            log(UpdateLog.downloadEnded(nil))
            return zip
        } catch let failure as UpdateFailure {
            log(UpdateLog.downloadEnded(failure))
            throw failure
        } catch is CancellationError {
            log(UpdateLog.downloadCancelled)
            throw CancellationError()
        } catch {
            // `fetch` throws only the two above today; anything else is a stop, never mistaken for a cancel.
            log(UpdateLog.downloadEnded(.downloadStopped))
            throw UpdateFailure.downloadStopped
        }
    }

    /// The zip in its new folder; on any throw the folder is gone.
    private func fetch(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        // A release whose SHA-256 is unknown can never pass rule 1, so nothing is fetched.
        guard let expected = offer.sha256?.lowercased() else { throw UpdateFailure.mismatch }
        let folder = try makeFolder()
        do {
            return try await fill(folder, offer: offer, expected: expected, progress: progress)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// `updatesDir` at 0700 (set again when it already existed), and in it a new `download-<16 hex>` at 0700. Each is
    /// set and proved through a descriptor (`PrivateFolder.claim`), so a link in the place of either is refused, not
    /// followed.
    private func makeFolder() throws -> URL {
        let fm = FileManager.default
        let hex = (0..<8).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        let folder = paths.updatesDir.appendingPathComponent("download-\(hex)", isDirectory: true)
        do {
            try fm.createDirectory(at: paths.updatesDir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            throw UpdateFailure.downloadStopped
        }
        guard PrivateFolder.claim(paths.updatesDir), mkdir(folder.path, 0o700) == 0 else {
            throw UpdateFailure.downloadStopped
        }
        guard PrivateFolder.claim(folder) else {
            try? fm.removeItem(at: folder)
            throw UpdateFailure.downloadStopped
        }
        return folder
    }

    private func fill(_ folder: URL, offer: UpdateOffer, expected: String,
                      progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let name = ReleaseFeed.zipName(offer.version)
        let part = folder.appendingPathComponent(name + ".part")
        let (count, digest) = try await stream(offer, into: part, progress: progress)
        guard count == offer.size, digest == expected else { throw UpdateFailure.mismatch }
        let zip = folder.appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: part, to: zip)
        } catch {
            throw UpdateFailure.downloadStopped
        }
        return zip
    }

    /// Writes the body to `part` and returns its byte count and lower-case hex SHA-256. Throws `.mismatch` at the
    /// first piece that would go past `offer.size`, here or in the network, `.downloadStopped` when the fetch, the
    /// stream or a write fails, and `CancellationError` when the task is cancelled.
    private func stream(_ offer: UpdateOffer, into part: URL,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> (Int64, String) {
        let body: AsyncThrowingStream<Data, Error>
        do {
            body = try await UpdateFetch.follow(offer.zipAddress, network: network,
                                                headers: ["User-Agent": "MacMosh/\(appVersion)"], timeout: Self.idleTimeout,
                                                byteLimit: offer.size)
        } catch {
            try Task.checkCancellation()
            throw UpdateFailure.downloadStopped
        }

        guard FileManager.default.createFile(atPath: part.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let file = try? FileHandle(forWritingTo: part) else { throw UpdateFailure.downloadStopped }
        defer { try? file.close() }

        var hasher = SHA256()
        var count: Int64 = 0
        do {
            for try await piece in body {
                try Task.checkCancellation()
                guard Int64(piece.count) <= offer.size - count else { throw UpdateFailure.mismatch }
                try file.write(contentsOf: piece)
                hasher.update(data: piece)
                count += Int64(piece.count)
                progress(Double(count) / Double(offer.size))
            }
        } catch let failure as UpdateFailure {
            throw failure
        } catch FetchProblem.tooLong {
            // The network stopped the body at the same size the guard above refuses, so it is the same mismatch.
            throw UpdateFailure.mismatch
        } catch {
            try Task.checkCancellation()
            throw UpdateFailure.downloadStopped
        }
        // A cancelled task's stream ends early without an error; that is a cancel, not a short download.
        try Task.checkCancellation()
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (count, digest)
    }
}
