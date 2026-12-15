import CryptoKit
import Darwin
import Foundation
import Testing
@testable import MacMoshKit

/// The downloader's edges that `UpdateDownloaderTests` leaves out (#232): a `.part` file that cannot be made, a
/// cancel that comes between two pieces, and an `Updates` folder that is a symbolic link.
@Suite struct UpdateDownloaderEdgeTests {
    let zipAddress = "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip"
    let body = Data(repeating: 7, count: 300_000)

    /// The body in three pieces of 100,000 bytes.
    var chunks: [Data] { [body.prefix(100_000), body.dropFirst(100_000).prefix(100_000), body.suffix(100_000)] }

    /// Release 1.1.0 whose zip is `body`.
    var offer: UpdateOffer {
        let digest = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return UpdateOffer(version: UpdateVersion(1, 1, 0), zipAddress: URL(string: zipAddress)!, size: Int64(body.count),
                           sha256: digest, checksumAddress: nil, showsReleaseNotes: true)
    }

    /// `temporaryPaths()` and the folder that holds them, which the test removes when it ends.
    func freshPaths() throws -> (paths: Paths, root: URL) {
        let paths = try temporaryPaths()
        return (paths, paths.sshDir.deletingLastPathComponent())
    }

    func downloader(_ net: UpdateNetwork, _ paths: Paths, log: Box<[String]>) -> UpdateDownloader {
        UpdateDownloader(network: net, paths: paths, appVersion: "1.0.0", log: { log.value.append($0) })
    }

    /// What `folder` holds, by name; empty when it does not exist.
    func names(_ folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    /// Calls `before` on each request, then answers as `fake` does.
    struct HookedNetwork: UpdateNetwork {
        let fake: FakeNetwork
        let before: @Sendable () -> Void

        func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse {
            before()
            return try await fake.get(url, headers: headers, timeout: timeout)
        }
    }

    @Test func aPartFileThatCannotBeMadeLeavesNothing() async throws {
        let (paths, root) = try freshPaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let closed = Box<[URL]>([])
        // The download's folder is made before the first request, and the `.part` file only once the answer is in;
        // closing the folder to writes in between leaves the file nowhere to go.
        let net = HookedNetwork(fake: FakeNetwork([zipAddress: .ok(chunks)])) {
            for name in names(paths.updatesDir) {
                let folder = paths.updatesDir.appendingPathComponent(name)
                guard chmod(folder.path, 0o500) == 0 else { continue }
                closed.value.append(folder)
            }
        }
        defer { closed.value.forEach { _ = chmod($0.path, 0o700) } }

        let seen = Box<[Double]>([]), log = Box<[String]>([])
        await #expect(throws: UpdateFailure.downloadStopped) {
            _ = try await downloader(net, paths, log: log).download(offer, progress: { seen.value.append($0) })
        }
        #expect(closed.value.count == 1)
        #expect(names(paths.updatesDir).isEmpty)
        #expect(seen.value.isEmpty)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadEnded(.downloadStopped)])
    }

    @Test(.timeLimit(.minutes(1))) func aCancelBetweenTwoPiecesWritesNoMore() async throws {
        let (paths, root) = try freshPaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let seen = Box<[Double]>([]), log = Box<[String]>([])
        // All three pieces wait in the stream from the start. The task is cancelled once the first is written, so
        // only the check on each piece can stop the next one being written.
        let loader = downloader(FakeNetwork([zipAddress: .ok(chunks)]), paths, log: log)
        let task = Task {
            try await loader.download(offer, progress: { fraction in
                seen.value.append(fraction)
                withUnsafeCurrentTask { $0?.cancel() }
            })
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(seen.value.count == 1)
        #expect(names(paths.updatesDir).isEmpty)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadCancelled])
    }

    /// `supportDir/Updates` as a symbolic link to `root/Elsewhere`, a folder at 0755.
    func linkedUpdates() throws -> (paths: Paths, root: URL, target: URL) {
        let (paths, root) = try freshPaths()
        let fm = FileManager.default
        let target = root.appendingPathComponent("Elsewhere", isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        try fm.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: paths.updatesDir, withDestinationURL: target)
        return (paths, root, target)
    }

    /// The file type bits `lstat` reports for `url`, a link being a link.
    func kind(_ url: URL) -> mode_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT
    }

    @Test func aLinkedUpdatesFolderIsFollowedAndClosed() async throws {
        let (paths, root, target) = try linkedUpdates()
        defer { try? FileManager.default.removeItem(at: root) }
        let log = Box<[String]>([])
        let zip = try await downloader(FakeNetwork([zipAddress: .ok(chunks)]), paths, log: log)
            .download(offer, progress: { _ in })

        // The link stays a link, and what it points to is set to 0700 and holds the download.
        #expect(kind(paths.updatesDir) == S_IFLNK)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: paths.updatesDir.path) == target.path)
        #expect(try mode(target) == 0o700)
        let folder = zip.deletingLastPathComponent()
        #expect(names(target) == [folder.lastPathComponent])
        let landed = target.appendingPathComponent(folder.lastPathComponent)
        #expect(kind(landed) == S_IFDIR)
        #expect(try mode(landed) == 0o700)
        #expect(try Data(contentsOf: landed.appendingPathComponent("MacMosh-1.1.0.zip")) == body)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadEnded(nil)])
    }

    @Test func aFailureThroughALinkedFolderLeavesNothingThere() async throws {
        let (paths, root, target) = try linkedUpdates()
        defer { try? FileManager.default.removeItem(at: root) }
        let log = Box<[String]>([])
        await #expect(throws: UpdateFailure.mismatch) {
            _ = try await downloader(FakeNetwork([zipAddress: .ok([body.dropLast()])]), paths, log: log)
                .download(offer, progress: { _ in })
        }
        #expect(kind(paths.updatesDir) == S_IFLNK)
        #expect(names(target).isEmpty)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadEnded(.mismatch)])
    }
}
