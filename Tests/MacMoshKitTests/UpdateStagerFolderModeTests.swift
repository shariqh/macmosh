import Foundation
import Testing
@testable import MacMoshKit

/// The staged folder's own mode (design section 5 rule 5): how it is made, and how it is set back when a zip
/// changed it (issue #232).
@Suite struct UpdateStagerFolderModeTests {
    /// `<tmp>/Applications/MacMosh.app` installed at 1.0.0, and a zip's download folder under `<tmp>/support/Updates`.
    struct Layout {
        var root: URL
        var applications: URL { root.appendingPathComponent("Applications") }
        var installed: URL { applications.appendingPathComponent("MacMosh.app") }
        var download: URL { root.appendingPathComponent("support/Updates/download-0123456789abcdef") }
        var zip: URL { download.appendingPathComponent("MacMosh-1.1.0.zip") }

        var stagedFolders: [URL] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: applications.path)) ?? []
            return names.filter { $0.hasPrefix(".MacMosh-update-") }.map { applications.appendingPathComponent($0) }
        }

        /// Sets every staged folder left behind back to 0700, so the temporary folder can go, then removes it.
        func clean() {
            for folder in stagedFolders { _ = chmod(folder.path, 0o700) }
            try? FileManager.default.removeItem(at: root)
        }
    }

    func layout() async throws -> Layout {
        let fm = FileManager.default
        let l = Layout(root: fm.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)"))
        try fm.createDirectory(at: l.download, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data("zip\n".utf8).write(to: l.zip)
        try await TestApps.make(at: l.installed, version: "1.0.0")
        return l
    }

    var offer: UpdateOffer {
        UpdateOffer(version: UpdateVersion(1, 1, 0),
                    zipAddress: ReleaseFeed.assetAddress("MacMosh-1.1.0.zip", UpdateVersion(1, 1, 0)),
                    size: 1, sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)
    }

    @Test func aZipThatChangesTheFolderAndThenFailsLeavesNothing() async throws {
        // A stand-in `ditto` that writes a file into the staged folder, sets the folder to 0500 as a zip entry `./`
        // can, and then fails or runs out of time. A folder at 0500 cannot be emptied, so unless it is set back to
        // 0700 first, the removal that follows the refusal leaves it behind.
        let endings = [FakeRunner.failed(1),
                       CommandResult(exitCode: 0, stdout: "", stderr: "", timedOut: true)]
        for ending in endings {
            let l = try await layout()
            defer { l.clean() }
            let ditto = FakeRunner { argv in
                let folder = URL(fileURLWithPath: argv[argv.count - 1])
                try? Data("ok".utf8).write(to: folder.appendingPathComponent("unpacked.txt"))
                _ = chmod(folder.path, 0o500)
                return ending
            }
            let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])
            let stager = UpdateStager(installedApp: l.installed, bundleID: "io.github.shariqh.macmosh", runner: ditto,
                                      signature: signature, gatekeeper: gatekeeper, log: { log.value.append($0) })

            await #expect(throws: UpdateFailure.mismatch, "\(ending)") {
                _ = try await stager.stage(zip: l.zip, offer: offer)
            }
            #expect(ditto.calls.count == 1, "\(ending)")
            #expect(signature.asked.isEmpty && gatekeeper.asked.isEmpty, "\(ending)")
            #expect(l.stagedFolders.isEmpty, "left behind: \(l.stagedFolders.map(\.lastPathComponent)) \(ending)")
            #expect(!FileManager.default.fileExists(atPath: l.download.path), "\(ending)")
            #expect(log.value == [UpdateLog.staged(.mismatch)], "\(ending)")
        }
    }
}
