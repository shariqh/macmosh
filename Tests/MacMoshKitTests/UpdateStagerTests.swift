import CoreServices
import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateStagerTests {
    static let bundleID = "io.github.shariqh.macmosh"

    /// `<tmp>/Applications/MacMosh.app` installed at 1.0.0, and the download folder for the zip under
    /// `<tmp>/support/Updates`, made but empty. `build` is where a test makes what goes in the zip.
    struct Layout {
        var root: URL
        var applications: URL { root.appendingPathComponent("Applications") }
        var installed: URL { applications.appendingPathComponent("MacMosh.app") }
        var build: URL { root.appendingPathComponent("build") }
        var download: URL
        var zip: URL { download.appendingPathComponent("MacMosh-1.1.0.zip") }

        /// What `Applications` holds besides the installed app.
        var stagedFolders: [String] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: applications.path)) ?? []
            return names.filter { $0.hasPrefix(".MacMosh-update-") }
        }
    }

    func layout(downloadName: String = "download-0123456789abcdef") async throws -> Layout {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let download = root.appendingPathComponent("support/Updates/\(downloadName)")
        try fm.createDirectory(at: download, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let layout = Layout(root: root, download: download)
        try fm.createDirectory(at: layout.build, withIntermediateDirectories: true)
        try await TestApps.make(at: layout.installed, version: "1.0.0")
        return layout
    }

    var offer: UpdateOffer {
        UpdateOffer(version: UpdateVersion(1, 1, 0),
                    zipAddress: ReleaseFeed.assetAddress("MacMosh-1.1.0.zip", UpdateVersion(1, 1, 0)),
                    size: 1, sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)
    }

    /// Makes `build/MacMosh.app` and zips it, folder name at the top, as the release does.
    func zipApp(_ l: Layout, id: String = bundleID, version: String = "1.1.0") async throws {
        let app = l.build.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, id: id, version: version)
        try await TestApps.zip(app, to: l.zip)
    }

    /// Zips what `folder` holds, without the folder itself at the top. Unlike `--keepParent`, this keeps the
    /// extended attributes of the top items themselves when `keepAttributes` is set.
    func zipContents(of folder: URL, to zip: URL, keepAttributes: Bool = false) async throws {
        let options = keepAttributes ? ["-c", "-k"] : ["-c", "-k", "--norsrc", "--noextattr", "--noacl"]
        let result = await ProcessRunner().run("/usr/bin/ditto", options + [folder.path, zip.path],
                                               environment: [:], stdin: nil, timeout: .seconds(60))
        try #require(result.exitCode == 0 && !result.timedOut, "ditto: \(result.stderr)")
    }

    func stager(_ l: Layout, _ signature: StubSignature, _ gatekeeper: StubGatekeeper,
                runner: CommandRunner = ProcessRunner(), log: Box<[String]>) -> UpdateStager {
        UpdateStager(installedApp: l.installed, bundleID: Self.bundleID, runner: runner,
                     signature: signature, gatekeeper: gatekeeper, log: { log.value.append($0) })
    }

    func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    // MARK: Refusals

    /// Every way a good download can still be refused here, and the outcome each gives.
    enum Refusal: CaseIterable {
        case emptyZip, nothingUnpacked, twoItems, link, wrongIdentifier, wrongVersion, signature, gatekeeper,
             quarantined

        var outcome: UpdateFailure {
            switch self {
            case .emptyZip, .nothingUnpacked, .twoItems, .link, .wrongIdentifier, .wrongVersion: .mismatch
            case .signature: .notSigned
            case .gatekeeper, .quarantined: .gatekeeper
            }
        }
    }

    struct Refused {
        var layout: Layout
        var signature: StubSignature
        var gatekeeper: StubGatekeeper
        /// The stand-in ditto of `.nothingUnpacked`; the real one otherwise.
        var fakeDitto: FakeRunner?
        var log: [String]
    }

    /// Lays out `refusal`'s zip, stages it and expects its outcome.
    func refuse(_ refusal: Refusal) async throws -> Refused {
        let l = try await layout()
        let fm = FileManager.default
        var fakeDitto: FakeRunner?
        switch refusal {
        case .emptyZip:
            // A zip of an empty folder: ditto will not make one, so it is the bare end-of-archive record, which is
            // all such a zip holds. ditto refuses to unpack it as well.
            try Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18)).write(to: l.zip)
        case .nothingUnpacked:
            // A ditto that says it unpacked but left the folder empty, so the count of items is what refuses.
            try await zipApp(l)
            fakeDitto = FakeRunner { _ in FakeRunner.ok() }
        case .twoItems:
            let two = l.build.appendingPathComponent("two")
            try await TestApps.make(at: two.appendingPathComponent("MacMosh.app"), version: "1.1.0")
            try Data("notes\n".utf8).write(to: two.appendingPathComponent("notes.txt"))
            try await zipContents(of: two, to: l.zip)
        case .link:
            // The link points at a good 1.1.0 app, so only the link itself can be what refuses it.
            let real = l.build.appendingPathComponent("real/MacMosh.app")
            try await TestApps.make(at: real, version: "1.1.0")
            let linked = l.build.appendingPathComponent("linked")
            try fm.createDirectory(at: linked, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: linked.appendingPathComponent("MacMosh.app"), withDestinationURL: real)
            try await zipContents(of: linked, to: l.zip)
        case .wrongIdentifier:
            try await zipApp(l, id: "io.github.alex.other")
        case .wrongVersion:
            try await zipApp(l, version: "1.2.0")
        case .signature, .gatekeeper:
            try await zipApp(l)
        case .quarantined:
            let folder = l.build.appendingPathComponent("marked")
            var app = folder.appendingPathComponent("MacMosh.app")
            try await TestApps.make(at: app, version: "1.1.0")
            var values = URLResourceValues()
            values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
            try app.setResourceValues(values)
            // `TestApps.zip` uses `--keepParent`, which leaves out the top folder's own attributes and so the mark;
            // zipping the folder that holds the app keeps it, and ditto puts it back on unpacking.
            try await zipContents(of: folder, to: l.zip, keepAttributes: true)
        }

        let signature = StubSignature(accepts: refusal != .signature)
        let gatekeeper = StubGatekeeper(accepts: refusal != .gatekeeper)
        let log = Box<[String]>([])
        let run = stager(l, signature, gatekeeper, runner: fakeDitto ?? ProcessRunner(), log: log)
        await #expect(throws: refusal.outcome, "\(refusal)") {
            _ = try await run.stage(zip: l.zip, offer: offer)
        }
        #expect(log.value.last == UpdateLog.staged(refusal.outcome), "\(refusal)")
        return Refused(layout: l, signature: signature, gatekeeper: gatekeeper, fakeDitto: fakeDitto, log: log.value)
    }

    // MARK: Tests

    @Test func theNamesAndLimitAreTheDesigns() {
        #expect(UpdateStager.folderPrefix == ".MacMosh-update-")
        #expect(UpdateStager.dittoTimeout == .seconds(120))
    }

    @Test func aGoodZipIsStagedBesideTheApp() async throws {
        let l = try await layout()
        try await zipApp(l)
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])

        let staged = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)

        #expect(staged.folder.deletingLastPathComponent().standardizedFileURL.path
                == l.applications.standardizedFileURL.path)
        #expect(staged.folder.lastPathComponent.wholeMatch(of: /\.MacMosh-update-[0-9a-f]{16}/) != nil)
        #expect(try mode(staged.folder) == 0o700)
        #expect(staged.app == staged.folder.appendingPathComponent("MacMosh.app"))
        #expect(TestApps.version(of: staged.app) == "1.1.0")
        #expect(signature.asked == [staged.app])
        #expect(gatekeeper.asked == [staged.app])
        #expect(!FileManager.default.fileExists(atPath: l.download.path))
        #expect(l.stagedFolders == [staged.folder.lastPathComponent])
        #expect(TestApps.version(of: l.installed) == "1.0.0")
        #expect(log.value == [UpdateLog.staged(nil)])
    }

    @Test func zeroOrTwoItemsAreRefused() async throws {
        for refusal in [Refusal.emptyZip, .nothingUnpacked, .twoItems] {
            let refused = try await refuse(refusal)
            #expect(refused.signature.asked.isEmpty, "\(refusal)")
            #expect(refused.gatekeeper.asked.isEmpty, "\(refusal)")
        }
    }

    @Test func dittoIsAskedExactlyIntoTheStagedFolder() async throws {
        let refused = try await refuse(.nothingUnpacked)
        let call = try #require(refused.fakeDitto?.calls.first)
        #expect(refused.fakeDitto?.calls.count == 1)
        #expect(call.argv.count == 5)
        #expect(Array(call.argv.prefix(4)) == ["/usr/bin/ditto", "-x", "-k", refused.layout.zip.path])
        let folder = URL(fileURLWithPath: call.argv[4])
        #expect(folder.deletingLastPathComponent().standardizedFileURL.path
                == refused.layout.applications.standardizedFileURL.path)
        #expect(folder.lastPathComponent.wholeMatch(of: /\.MacMosh-update-[0-9a-f]{16}/) != nil)
        #expect(call.environment == [:] && call.stdin == nil && call.timeout == .seconds(120))
    }

    @Test func aLinkNamedMacMoshAppIsRefused() async throws {
        let refused = try await refuse(.link)
        #expect(refused.signature.asked.isEmpty)
        #expect(refused.gatekeeper.asked.isEmpty)
        // The link's target, outside the staged folder, is left alone.
        #expect(TestApps.version(of: refused.layout.build.appendingPathComponent("real/MacMosh.app")) == "1.1.0")
    }

    @Test func aWrongIdentifierOrVersionIsRefused() async throws {
        for refusal in [Refusal.wrongIdentifier, .wrongVersion] {
            let refused = try await refuse(refusal)
            #expect(refused.signature.asked.isEmpty, "\(refusal)")
            #expect(refused.gatekeeper.asked.isEmpty, "\(refusal)")
        }
    }

    @Test func aSignatureRefusalIsNotSignedAndGatekeeperIsNotAsked() async throws {
        let refused = try await refuse(.signature)
        #expect(refused.signature.asked.count == 1)
        #expect(refused.signature.asked.first?.lastPathComponent == "MacMosh.app")
        #expect(refused.gatekeeper.asked.isEmpty)
        #expect(refused.log == [UpdateLog.staged(.notSigned)])
    }

    @Test func aGatekeeperRefusalIsGatekeeper() async throws {
        let refused = try await refuse(.gatekeeper)
        let asked = try #require(refused.gatekeeper.asked.first)
        #expect(refused.gatekeeper.asked.count == 1)
        #expect(refused.signature.asked == [asked])
        // The line names what spctl said, its path shown only as "MacMosh.app".
        #expect(refused.log == ["update: gatekeeper exit 3: MacMosh.app: rejected", UpdateLog.staged(.gatekeeper)])
        #expect(refused.log.allSatisfy { !$0.contains(refused.layout.root.lastPathComponent) })
    }

    @Test func aQuarantinedAppIsRefused() async throws {
        let refused = try await refuse(.quarantined)
        #expect(refused.signature.asked.count == 1)
        #expect(refused.gatekeeper.asked.count == 1)
        #expect(refused.log == [UpdateLog.staged(.gatekeeper)])
    }

    @Test func everyRefusalRemovesTheStagedFolderAndTheDownload() async throws {
        for refusal in Refusal.allCases {
            let refused = try await refuse(refusal)
            #expect(refused.layout.stagedFolders.isEmpty, "\(refusal)")
            #expect(!FileManager.default.fileExists(atPath: refused.layout.download.path), "\(refusal)")
            #expect(TestApps.version(of: refused.layout.installed) == "1.0.0", "\(refusal)")
        }
    }

    @Test func aZipDittoCannotReadIsAMismatch() async throws {
        let l = try await layout()
        try Data("not a zip\n".utf8).write(to: l.zip)
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])
        await #expect(throws: UpdateFailure.mismatch) {
            _ = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)
        }
        #expect(signature.asked.isEmpty)
        #expect(l.stagedFolders.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: l.download.path))
    }

    @Test func aStagedFolderThatCannotBeMadeIsSwapFailed() async throws {
        let l = try await layout()
        try await zipApp(l)
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: l.applications.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: l.applications.path) }
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])

        await #expect(throws: UpdateFailure.swapFailed) {
            _ = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)
        }
        #expect(signature.asked.isEmpty)
        #expect(l.stagedFolders.isEmpty)
        #expect(!fm.fileExists(atPath: l.download.path))
        #expect(log.value == [UpdateLog.staged(.swapFailed)])
    }

    @Test func onlyAFolderNamedLikeADownloadIsRemoved() async throws {
        // Success and a refusal alike leave a zip's folder alone unless its name is `download-<16 hex>`.
        for accepts in [true, false] {
            let l = try await layout(downloadName: "Attic")
            try await zipApp(l)
            let log = Box<[String]>([])
            let run = stager(l, StubSignature(accepts: accepts), StubGatekeeper(), log: log)
            _ = try? await run.stage(zip: l.zip, offer: offer)
            #expect(FileManager.default.fileExists(atPath: l.zip.path), "accepts: \(accepts)")
            #expect(l.stagedFolders.count == (accepts ? 1 : 0), "accepts: \(accepts)")
        }
    }
}
