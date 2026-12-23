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
            // The stager unpacks with `--noqtn`, so a mark in the zip does not arrive (see
            // `aQuarantineMarkInTheZipIsNotUnpacked`); a ditto that marks the copy after unpacking it stands for
            // anything else that could.
            try await zipApp(l)
        }

        let signature = StubSignature(accepts: refusal != .signature)
        let gatekeeper = StubGatekeeper(accepts: refusal != .gatekeeper)
        let log = Box<[String]>([])
        let runner: CommandRunner = fakeDitto ?? (refusal == .quarantined ? MarkingRunner() as CommandRunner
                                                                          : ProcessRunner())
        let run = stager(l, signature, gatekeeper, runner: runner, log: log)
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

    /// The signature check of the staged copy runs on a thread of its own, not one of Swift's shared threads (#451):
    /// Security's check hands work to Dispatch and waits for it, and three such checks at once held every shared thread
    /// on a CI runner (#450).
    @Test func theSignatureCheckRunsOnAThreadOfItsOwn() async throws {
        let l = try await layout()
        try await zipApp(l)
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])

        let staged = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)

        #expect(signature.asked == [staged.app])
        #expect(signature.askedOn == ["MacMoshKit.awaitOnOwnThread"])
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
        try #require(call.argv.count == 9)
        #expect(Array(call.argv.prefix(8)) == ["/usr/bin/ditto", "-x", "-k", "--norsrc", "--noextattr", "--noacl",
                                               "--noqtn", refused.layout.zip.path])
        let folder = URL(fileURLWithPath: call.argv[8])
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

    /// Makes `build/attributes/MacMosh.app` at 1.1.0, lets `mark` add to it, and zips the folder that holds it with
    /// ditto's defaults, so what `mark` added goes in, the app's own attributes included. The zip is first unpacked
    /// with a plain `ditto -x -k` into `build/control`, whose `MacMosh.app` is returned as `control` so a test can
    /// require that what it looks for does come back without the stager's flags; then the zip is staged with
    /// stand-ins that accept everything.
    func stageWithAttributes(_ mark: (URL) async throws -> Void) async throws -> (staged: StagedUpdate, control: URL) {
        let l = try await layout()
        let folder = l.build.appendingPathComponent("attributes")
        let app = folder.appendingPathComponent("MacMosh.app")
        try await TestApps.make(at: app, version: "1.1.0")
        try await mark(app)
        try await zipContents(of: folder, to: l.zip, keepAttributes: true)
        let control = l.build.appendingPathComponent("control")
        let unpacked = await ProcessRunner().run("/usr/bin/ditto", ["-x", "-k", l.zip.path, control.path],
                                                 environment: [:], stdin: nil, timeout: .seconds(60))
        try #require(unpacked.exitCode == 0 && !unpacked.timedOut, "ditto: \(unpacked.stderr)")
        let log = Box<[String]>([])
        let staged = try await stager(l, StubSignature(), StubGatekeeper(), log: log).stage(zip: l.zip, offer: offer)
        #expect(log.value == [UpdateLog.staged(nil)])
        return (staged, control.appendingPathComponent("MacMosh.app"))
    }

    @Test func accessListsAndExtendedAttributesInTheZipAreNotUnpacked() async throws {
        // Seen on macOS 27.3, in this test before the stager passed `--noextattr --noacl`: a plain `ditto -x -k` put
        // both back. The control copy shows the zip still carries them.
        let (staged, control) = try await stageWithAttributes { app in
            try await TestFiles.addAccessList("everyone allow write",
                                              to: app.appendingPathComponent("Contents/Resources/version.txt"))
            let plist = app.appendingPathComponent("Contents/Info.plist")
            let value = Data("x".utf8)
            try #require(value.withUnsafeBytes { setxattr(plist.path, "io.example.macmosh.test", $0.baseAddress,
                                                          value.count, 0, XATTR_NOFOLLOW) } == 0)
        }
        try #require(TestFiles.hasAccessList(control.appendingPathComponent("Contents/Resources/version.txt")))
        try #require(TestFiles.attributeNames(control.appendingPathComponent("Contents/Info.plist"))
            .contains("io.example.macmosh.test"))
        // Only this test's own attribute is looked for: in this test's first run, macOS 27.3 also showed
        // `com.apple.provenance` on every item ditto wrote, an attribute this code neither sets nor reads.
        let entries = TestFiles.tree(staged.folder)
        #expect(entries.count > 5)
        for entry in entries {
            #expect(!TestFiles.hasAccessList(entry), "\(entry.path)")
            #expect(!TestFiles.attributeNames(entry).contains("io.example.macmosh.test"), "\(entry.path)")
        }
    }

    @Test func aQuarantineMarkInTheZipIsNotUnpacked() async throws {
        // Seen on macOS 27.3, in this test before the stager passed `--noqtn`: the mark came back and step 7 refused.
        // The control copy shows the zip still carries it.
        let (staged, control) = try await stageWithAttributes { app in
            var app = app
            var values = URLResourceValues()
            values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
            try app.setResourceValues(values)
        }
        try #require(try control.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil)
        #expect(try staged.app.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties == nil)
    }

    @Test func aStagedFolderThatInheritsAnAccessListIsSwapFailed() async throws {
        // The folder that holds the app passes an entry on to every folder made in it, so the staged folder carries
        // an access list from the moment it is made, still 0700 and this user's.
        let l = try await layout()
        try await zipApp(l)
        try await TestFiles.addAccessList("everyone allow add_file,directory_inherit", to: l.applications)
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])

        await #expect(throws: UpdateFailure.swapFailed) {
            _ = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)
        }
        #expect(signature.asked.isEmpty && gatekeeper.asked.isEmpty)
        #expect(l.stagedFolders.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: l.download.path))
        #expect(log.value == [UpdateLog.staged(.swapFailed)])
    }

    @Test func anAccessListThatCannotBeReadCountsAsOne() throws {
        // `acl_get_link_np` returns NULL both for an item with no list and on an error; only the first may pass. On a
        // path whose folder cannot be searched the read fails (`man acl_get_file`: EACCES).
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let file = folder.appendingPathComponent("file.txt")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        #expect(!StagedCopy.hasAccessList(file.path))

        try TestFiles.setMode(0o000, of: folder)
        defer {
            _ = chmod(folder.path, 0o755)
            try? fm.removeItem(at: folder)
        }
        #expect(StagedCopy.hasAccessList(file.path))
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

    // MARK: Crafted zips (design 4.3 step 2 and section 5 rule 5)

    /// Entries `./` (a directory of mode 0777), `MacMosh.app/` and `MacMosh.app/Contents/ok.txt`. Seen on macOS 27.3:
    /// `ditto -x -k` exits 0 and sets the target folder's own mode to 0777, the reason the stager checks the folder
    /// again after unpacking. Other versions of macOS may not apply the mode; no test depends on which.
    static let dotmodeZip = "UEsDBBQAAAAAAAAAIQAAAAAAAAAAAAAAAAACAAAALi9QSwMEFAAAAAAAAAAhAAAAAAAAAAAAAAAAAAwAAABNYWNNb3NoLmFwcC9QSwMEFAAAAAAAAAAhAEfd3HkCAAAAAgAAABsAAABNYWNNb3NoLmFwcC9Db250ZW50cy9vay50eHRva1BLAQIUAxQAAAAAAAAAIQAAAAAAAAAAAAAAAAACAAAAAAAAAAAAEAD/QQAAAAAuL1BLAQIUAxQAAAAAAAAAIQAAAAAAAAAAAAAAAAAMAAAAAAAAAAAAEADtQSAAAABNYWNNb3NoLmFwcC9QSwECFAMUAAAAAAAAACEAR93ceQIAAAACAAAAGwAAAAAAAAAAAAAApIFKAAAATWFjTW9zaC5hcHAvQ29udGVudHMvb2sudHh0UEsFBgAAAAADAAMAswAAAIUAAAAAAA=="
    /// Entries `MacMosh.app/Contents/ok.txt`, `../escaped-dotdot.txt` and `MacMosh.app/../../escaped-nested.txt`. On
    /// macOS 27.3 `ditto -x -k` exits 0 and keeps every file inside the target, dropping the climbing parts.
    static let dotdotZip = "UEsDBBQAAAAAAFSpg11H3dx5AgAAAAIAAAAbAAAATWFjTW9zaC5hcHAvQ29udGVudHMvb2sudHh0b2tQSwMEFAAAAAAAVKmDXZlt6rkDAAAAAwAAABUAAAAuLi9lc2NhcGVkLWRvdGRvdC50eHRvdXRQSwMEFAAAAAAAVKmDXZlt6rkDAAAAAwAAACQAAABNYWNNb3NoLmFwcC8uLi8uLi9lc2NhcGVkLW5lc3RlZC50eHRvdXRQSwECFAMUAAAAAABUqYNdR93ceQIAAAACAAAAGwAAAAAAAAAAAAAAgAEAAAAATWFjTW9zaC5hcHAvQ29udGVudHMvb2sudHh0UEsBAhQDFAAAAAAAVKmDXZlt6rkDAAAAAwAAABUAAAAAAAAAAAAAAIABOwAAAC4uL2VzY2FwZWQtZG90ZG90LnR4dFBLAQIUAxQAAAAAAFSpg12Zbeq5AwAAAAMAAAAkAAAAAAAAAAAAAACAAXEAAABNYWNNb3NoLmFwcC8uLi8uLi9lc2NhcGVkLW5lc3RlZC50eHRQSwUGAAAAAAMAAwDeAAAAtgAAAAAA"
    /// Entries `MacMosh.app/link` (a symbolic link to `../../outside`), then `MacMosh.app/link/escaped-through-link.txt`.
    /// On macOS 27.3 `ditto -x -k` exits 1 and writes nothing through the link.
    static let symlinkZip = "UEsDBBQAAAAAAAAAIQBASv+xDQAAAA0AAAAQAAAATWFjTW9zaC5hcHAvbGluay4uLy4uL291dHNpZGVQSwMEFAAAAAAAVKmDXZlt6rkDAAAAAwAAACkAAABNYWNNb3NoLmFwcC9saW5rL2VzY2FwZWQtdGhyb3VnaC1saW5rLnR4dG91dFBLAQIUAxQAAAAAAAAAIQBASv+xDQAAAA0AAAAQAAAAAAAAAAAAAAD/oQAAAABNYWNNb3NoLmFwcC9saW5rUEsBAhQDFAAAAAAAVKmDXZlt6rkDAAAAAwAAACkAAABNYWNNb3NoLmFwcC9saW5rL2VzY2FwZWQtdGhyb3VnaC1saW5rLnR4dG91dFBLBQYAAAAAAgACAJUAAACFAAAAAAA="

    /// Stages `zip` with stand-ins that accept everything, and expects `.mismatch` with nothing left: no staged
    /// folder, no download, the installed app as it was, and neither checker asked.
    func refuseCrafted(_ l: Layout, _ zip: Data, _ name: String) async throws {
        try zip.write(to: l.zip)
        let signature = StubSignature(), gatekeeper = StubGatekeeper(), log = Box<[String]>([])
        await #expect(throws: UpdateFailure.mismatch, "\(name)") {
            _ = try await stager(l, signature, gatekeeper, log: log).stage(zip: l.zip, offer: offer)
        }
        #expect(signature.asked.isEmpty, "\(name)")
        #expect(gatekeeper.asked.isEmpty, "\(name)")
        #expect(log.value == [UpdateLog.staged(.mismatch)], "\(name)")
        #expect(l.stagedFolders.isEmpty, "\(name)")
        #expect(!FileManager.default.fileExists(atPath: l.download.path), "\(name)")
        #expect(TestApps.version(of: l.installed) == "1.0.0", "\(name)")
    }

    /// The names starting `escaped-` in the staged folder's parent and in its parent.
    func escaped(_ l: Layout) -> [String] {
        [l.applications, l.root].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("escaped-") }
        }
    }

    @Test func aZipCannotHaveTheStagedFolderOpenWhileItIsChecked() async throws {
        // The crafted zip itself: it holds no Info.plist, so it ends in `.mismatch` with no checker asked on any macOS.
        let l = try await layout()
        try await refuseCrafted(l, try #require(Data(base64Encoded: Self.dotmodeZip)), "dotmode")

        // The same `./` entry in front of an app every later step would accept. Rule 5 itself is pinned, not one
        // outcome: whatever `ditto` does with the entry's mode, no checker is asked while the folder is not 0700.
        let m = try await layout()
        let info = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": Self.bundleID, "CFBundleShortVersionString": "1.1.0",
        ], format: .xml, options: 0)
        try CraftedZip.make([
            .init(name: "./", mode: S_IFDIR | 0o777),
            .init(name: "MacMosh.app/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/Info.plist", mode: S_IFREG | 0o644, data: info),
        ]).write(to: m.zip)
        // The staged folder's mode, from `lstat`, at the moment each checker is asked (nil when it cannot be read).
        let modes = Box<[mode_t?]>([])
        let probe: @Sendable (URL) -> Void = { app in
            var folder = stat()
            modes.value.append(lstat(app.deletingLastPathComponent().path, &folder) == 0 ? folder.st_mode & 0o7777 : nil)
        }
        let signature = StubSignature(probe: probe), gatekeeper = StubGatekeeper(probe: probe), log = Box<[String]>([])

        do {
            // A macOS whose `ditto` does not apply the entry's mode: a good app in a folder that stayed 0700.
            let staged = try await stager(m, signature, gatekeeper, log: log).stage(zip: m.zip, offer: offer)
            #expect(try mode(staged.folder) == 0o700)
            #expect(modes.value.count == 2)
        } catch {
            // This Mac (macOS 27.3), where `ditto` opens the folder to 0777: refused before any checker.
            #expect(error as? UpdateFailure == .mismatch)
            #expect(signature.asked.isEmpty && gatekeeper.asked.isEmpty)
            #expect(log.value == [UpdateLog.staged(.mismatch)])
            #expect(m.stagedFolders.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: m.download.path))
            #expect(TestApps.version(of: m.installed) == "1.0.0")
        }
        #expect(modes.value.allSatisfy { $0 == 0o700 }, "modes when asked: \(modes.value)")
    }

    @Test func zipsThatClimbOutOfTheStagedFolderAreRefusedAndWriteNothingOutside() async throws {
        let dotdot = try await layout()
        try await refuseCrafted(dotdot, try #require(Data(base64Encoded: Self.dotdotZip)), "dotdot")
        #expect(escaped(dotdot).isEmpty)

        // An absolute name aimed at the staged folder's parent's parent, made here so the name is this test's own.
        // The checksums are the ones the crafted fixtures carry for the same bytes.
        #expect(CraftedZip.crc32(Data("ok".utf8)) == 0x79DC_DD47 && CraftedZip.crc32(Data("out".utf8)) == 0xB9EA_6D99)
        let absolute = try await layout()
        let target = absolute.root.appendingPathComponent("escaped-absolute.txt").path
        try await refuseCrafted(absolute, CraftedZip.make([
            .init(name: "MacMosh.app/Contents/ok.txt", mode: S_IFREG | 0o600, data: Data("ok".utf8)),
            .init(name: target, mode: S_IFREG | 0o600, data: Data("out".utf8)),
        ]), "absolute")
        #expect(escaped(absolute).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: target))
    }

    @Test func aZipWithALinkOutOfTheStagedFolderIsRefusedAndWritesNothingThroughIt() async throws {
        let l = try await layout()
        // `../../outside` from `<staged>/MacMosh.app` is the staged folder's parent; both it and the parent's parent
        // get an empty `outside`, so a write through the link would land in one of them.
        let outsides = [l.applications, l.root].map { $0.appendingPathComponent("outside", isDirectory: true) }
        for outside in outsides {
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        }
        try await refuseCrafted(l, try #require(Data(base64Encoded: Self.symlinkZip)), "symlink")
        for outside in outsides {
            #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty, "\(outside.path)")
        }
        #expect(escaped(l).isEmpty)
    }

    /// An app every later step would accept, written entry by entry so each mode is this test's own: directories
    /// 0755, files 0644, the executable 0755. `change` gives one entry, named as in the zip, another mode; `extra`
    /// entries are added at the end.
    func craftedApp(_ change: (name: String, mode: mode_t)? = nil, extra: [CraftedZip.Entry] = []) throws -> Data {
        let info = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": Self.bundleID, "CFBundleShortVersionString": "1.1.0",
        ], format: .xml, options: 0)
        var entries: [CraftedZip.Entry] = [
            .init(name: "MacMosh.app/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/Info.plist", mode: S_IFREG | 0o644, data: info),
            .init(name: "MacMosh.app/Contents/MacOS/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/MacOS/MacMosh", mode: S_IFREG | 0o755, data: Data("#!/bin/sh\n".utf8)),
            .init(name: "MacMosh.app/Contents/Resources/", mode: S_IFDIR | 0o755),
            .init(name: "MacMosh.app/Contents/Resources/version.txt", mode: S_IFREG | 0o644, data: Data("1.1.0".utf8)),
        ]
        if let change {
            let index = try #require(entries.firstIndex { $0.name == change.name })
            entries[index].mode = entries[index].mode & S_IFMT | change.mode
        }
        return CraftedZip.make(entries + extra)
    }

    @Test func aLinkInTheAppIsNotEntered() async throws {
        // A link that points out of the app to a folder anyone can write to. What it points to is not part of the
        // app, so the walk passes it. The zip gives the link mode 0777, but `ditto -x -k` makes it 0755 (seen in
        // this test on macOS 27.3), so the skip of a link's own mode is pinned by `aLinksOwnModeIsNotJudged`.
        let l = try await layout()
        let open = l.root.appendingPathComponent("open", isDirectory: true)
        try FileManager.default.createDirectory(at: open, withIntermediateDirectories: false)
        try TestFiles.setMode(0o777, of: open)
        try craftedApp(extra: [
            .init(name: "MacMosh.app/Contents/Resources/link", mode: S_IFLNK | 0o777, data: Data(open.path.utf8)),
        ]).write(to: l.zip)
        let log = Box<[String]>([])

        let staged = try await stager(l, StubSignature(), StubGatekeeper(), log: log).stage(zip: l.zip, offer: offer)

        let link = staged.app.appendingPathComponent("Contents/Resources/link")
        #expect(StagedCopy.kind(link) == S_IFLNK)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == open.path)
        #expect(log.value == [UpdateLog.staged(nil)])
    }

    @Test func aLinksOwnModeIsNotJudged() throws {
        // A link's own mode means nothing (`man 7 symlink`), so a link writable by others passes the walk. The link
        // points at a file that only this user can change, and `lchmod` sets the link's own mode.
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try TestFiles.setMode(0o755, of: folder)
        let file = folder.appendingPathComponent("file.txt"), link = folder.appendingPathComponent("link")
        try Data("x".utf8).write(to: file)
        try TestFiles.setMode(0o644, of: file)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "file.txt")
        try #require(lchmod(link.path, 0o777) == 0, "lchmod: \(String(cString: strerror(errno)))")
        var info = stat()
        try #require(lstat(link.path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK && info.st_mode & S_IWOTH != 0,
                     "the link's mode is \(String(info.st_mode & 0o7777, radix: 8))")

        #expect(StagedCopy.onlyThisUserCanChange(folder))
    }

    @Test func anAppWithOrdinaryModesIsStaged() async throws {
        let l = try await layout()
        try craftedApp().write(to: l.zip)
        let log = Box<[String]>([])

        let staged = try await stager(l, StubSignature(), StubGatekeeper(), log: log).stage(zip: l.zip, offer: offer)

        #expect(TestApps.version(of: staged.app) == "1.1.0")
        #expect(try mode(staged.app.appendingPathComponent("Contents/Resources")) == 0o755)
        #expect(try mode(staged.app.appendingPathComponent("Contents/Resources/version.txt")) == 0o644)
        #expect(log.value == [UpdateLog.staged(nil)])
    }

    @Test func anAppOtherUsersCouldChangeIsRefused() async throws {
        let changes: [(name: String, mode: mode_t)] = [
            ("MacMosh.app/Contents/Resources/version.txt", 0o666),
            ("MacMosh.app/Contents/Resources/version.txt", 0o664),
            ("MacMosh.app/Contents/Resources/", 0o777),
        ]
        for change in changes {
            let l = try await layout()
            try await refuseCrafted(l, try craftedApp(change), "\(change.name) \(String(change.mode, radix: 8))")
        }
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

    // MARK: Discard

    /// `discard` removes a staged folder with the stager's name; a folder with another name, and a link with the
    /// stager's name, are left alone, and nothing behind the link is touched.
    @Test func discardRemovesOnlyAStagedFolder() throws {
        let fm = FileManager.default
        let root = try temporaryFolder()
        let applications = root.appendingPathComponent("Applications", isDirectory: true)
        try fm.createDirectory(at: applications, withIntermediateDirectories: false)
        let run = UpdateStager(installedApp: applications.appendingPathComponent("MacMosh.app"), bundleID: Self.bundleID,
                               runner: FakeRunner { _ in FakeRunner.ok() }, signature: StubSignature(),
                               gatekeeper: StubGatekeeper(), log: { _ in })
        func folder(_ name: String, in parent: URL = applications) throws -> URL {
            let url = parent.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url.appendingPathComponent("MacMosh.app"), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            return url
        }

        let staged = try folder(".MacMosh-update-0123456789abcdef")
        run.discard(StagedUpdate(folder: staged))
        #expect(!fm.fileExists(atPath: staged.path))

        let other = try folder(".MacMosh-update-Attic")
        run.discard(StagedUpdate(folder: other))
        #expect(fm.fileExists(atPath: other.appendingPathComponent("MacMosh.app").path))

        let target = try folder("Den", in: root)
        let link = applications.appendingPathComponent(".MacMosh-update-fedcba9876543210")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        run.discard(StagedUpdate(folder: link))
        #expect(StagedCopy.kind(link) == S_IFLNK)
        #expect(fm.fileExists(atPath: target.appendingPathComponent("MacMosh.app").path))
    }
}

/// The real `ditto`, then a quarantine mark on `<target folder>/MacMosh.app`, its last argument being the target.
struct MarkingRunner: CommandRunner {
    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             stdin: Data?, timeout: Duration) async -> CommandResult {
        let result = await ProcessRunner().run(executable, arguments, environment: environment, stdin: stdin,
                                               timeout: timeout)
        if let target = arguments.last {
            var app = URL(fileURLWithPath: target).appendingPathComponent("MacMosh.app")
            var values = URLResourceValues()
            values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
            try? app.setResourceValues(values)
        }
        return result
    }
}

/// What the update suites read about files on disk, each without following a link.
enum TestFiles {
    /// `folder` and everything under it, a link being listed but not entered.
    static func tree(_ folder: URL) -> [URL] {
        var info = stat()
        guard lstat(folder.path, &info) == 0 else { return [] }
        guard info.st_mode & S_IFMT == S_IFDIR else { return [folder] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return [folder] + names.sorted().flatMap { tree(folder.appendingPathComponent($0)) }
    }

    /// Adds `entry` to `url`'s access list with `/bin/chmod +a`, and requires that it is there afterwards.
    static func addAccessList(_ entry: String, to url: URL) async throws {
        let added = await ProcessRunner().run("/bin/chmod", ["+a", entry, url.path],
                                              environment: [:], stdin: nil, timeout: .seconds(30))
        try #require(added.exitCode == 0 && !added.timedOut, "chmod: \(added.stderr)")
        try #require(hasAccessList(url))
    }

    /// Sets `url`'s mode with `chmod(2)`, and requires that `lstat` then shows exactly that mode.
    static func setMode(_ mode: mode_t, of url: URL) throws {
        try #require(chmod(url.path, mode) == 0)
        var info = stat()
        try #require(lstat(url.path, &info) == 0 && info.st_mode & 0o7777 == mode)
    }

    /// Whether `url` carries an access list with at least one entry.
    static func hasAccessList(_ url: URL) -> Bool {
        guard let acl = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        return acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry) == 0
    }

    /// The names of `url`'s extended attributes.
    static func attributeNames(_ url: URL) -> [String] {
        let size = listxattr(url.path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        guard listxattr(url.path, &buffer, size, XATTR_NOFOLLOW) == size else { return ["?"] }
        return buffer.split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }
}

/// A zip written byte by byte, its entries stored uncompressed, for entries an archiver would not write: a `./`
/// directory, an absolute name. Each entry's mode, type bits included, goes in the high half of the external
/// attributes, where Info-ZIP puts it and `ditto` reads it.
enum CraftedZip {
    struct Entry {
        var name: String
        var mode: mode_t
        var data = Data()
    }

    static func make(_ entries: [Entry]) -> Data {
        var local = Data(), central = Data()
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let offset = UInt32(local.count)
            local.append(le: UInt32(0x0403_4B50))
            local.append(le: UInt16(20)); local.append(le: UInt16(0)); local.append(le: UInt16(0))
            local.append(le: UInt16(0)); local.append(le: UInt16(0x21))         // 1980-01-01 00:00
            local.append(le: crc); local.append(le: UInt32(entry.data.count)); local.append(le: UInt32(entry.data.count))
            local.append(le: UInt16(name.count)); local.append(le: UInt16(0))
            local.append(name); local.append(entry.data)

            let dosDirectory: UInt32 = entry.mode & S_IFMT == S_IFDIR ? 0x10 : 0
            central.append(le: UInt32(0x0201_4B50))
            central.append(le: UInt16(0x031E)); central.append(le: UInt16(20))  // made on Unix; version 2.0
            central.append(le: UInt16(0)); central.append(le: UInt16(0))
            central.append(le: UInt16(0)); central.append(le: UInt16(0x21))
            central.append(le: crc); central.append(le: UInt32(entry.data.count)); central.append(le: UInt32(entry.data.count))
            central.append(le: UInt16(name.count)); central.append(le: UInt16(0)); central.append(le: UInt16(0))
            central.append(le: UInt16(0)); central.append(le: UInt16(0))
            central.append(le: UInt32(entry.mode) << 16 | dosDirectory)
            central.append(le: offset)
            central.append(name)
        }
        var zip = local
        zip.append(central)
        zip.append(le: UInt32(0x0605_4B50))
        zip.append(le: UInt16(0)); zip.append(le: UInt16(0))
        zip.append(le: UInt16(entries.count)); zip.append(le: UInt16(entries.count))
        zip.append(le: UInt32(central.count)); zip.append(le: UInt32(local.count))
        zip.append(le: UInt16(0))
        return zip
    }

    /// CRC-32 as zip uses it (polynomial 0xEDB88320, reflected).
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(le value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
