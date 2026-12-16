import CryptoKit
import Foundation
import Testing
@testable import MacMoshKit

/// The modes of `Updates` and of a download's own folder (design 4.2, section 5 rule 5; issue #232).
@Suite struct UpdateDownloaderFolderModeTests {
    let zipAddress = "https://github.com/shariqh/macmosh/releases/download/v1.1.0/MacMosh-1.1.0.zip"
    let assets = "https://release-assets.githubusercontent.com/z"
    let body = Data(repeating: 7, count: 1_000)

    var offer: UpdateOffer {
        let digest = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return UpdateOffer(version: UpdateVersion(1, 1, 0), zipAddress: URL(string: zipAddress)!,
                           size: Int64(body.count), sha256: digest, checksumAddress: nil, showsReleaseNotes: true)
    }

    @Test func anUpdatesFolderThatIsALinkIsRefused() async throws {
        // `Updates` is a link to another folder of this user's. The link is not followed: the other folder keeps its
        // mode and gets no download, and nothing is fetched.
        let paths = try temporaryPaths()
        let fm = FileManager.default
        let elsewhere = paths.supportDir.deletingLastPathComponent().appendingPathComponent("Den", isDirectory: true)
        defer { try? fm.removeItem(at: paths.supportDir.deletingLastPathComponent()) }
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try TestFiles.setMode(0o755, of: elsewhere)
        try fm.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: paths.updatesDir, withDestinationURL: elsewhere)
        let net = FakeNetwork([zipAddress: .redirect(assets), assets: .ok([body])]), log = Box<[String]>([])

        await #expect(throws: UpdateFailure.downloadStopped) {
            _ = try await UpdateDownloader(network: net, paths: paths, appVersion: "1.0.0",
                                           log: { log.value.append($0) }).download(offer, progress: { _ in })
        }
        #expect(net.requests.isEmpty)
        #expect(StagedCopy.kind(paths.updatesDir) == S_IFLNK)
        #expect(try fm.attributesOfItem(atPath: elsewhere.path)[.posixPermissions] as? Int == 0o755)
        #expect(try fm.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
        #expect(log.value == [UpdateLog.downloadStarted, UpdateLog.downloadEnded(.downloadStopped)])
    }
}
