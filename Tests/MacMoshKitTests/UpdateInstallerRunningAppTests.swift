import Darwin
import Foundation
import Testing
@testable import MacMoshKit

/// Issue #232: the app at the installed path may have been replaced by hand or by a package manager while the old
/// one runs. Before anything is recorded, the installer confirms the installed copy is the running one: a real
/// directory whose Info.plist names this app's identifier at the running version `from`.
@Suite struct UpdateInstallerRunningAppTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let from = UpdateVersion(1, 0, 0), to = UpdateVersion(1, 1, 0)
    static let bundleID = "io.github.shariqh.macmosh"

    /// The layout of `UpdateInstallerTests`: `<tmp>/Applications/MacMosh.app` and the staged 1.1.0 beside it in a
    /// folder at 0700, with a temporary support folder.
    struct Layout {
        var root: URL
        var paths: Paths
        var installed: URL { root.appendingPathComponent("Applications/MacMosh.app") }
        var staged: StagedUpdate {
            StagedUpdate(folder: root.appendingPathComponent("Applications/.MacMosh-update-0123456789abcdef"))
        }
        var store: UpdateStateStore { UpdateStateStore(paths: paths) }
        var markerExists: Bool {
            var info = stat()
            return lstat(paths.updatesMarker.path, &info) == 0
        }
    }

    func layout(installedID: String = UpdateInstallerRunningAppTests.bundleID,
                installedVersion: String = "1.0.0") async throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let layout = Layout(root: root, paths: try temporaryPaths())
        try await TestApps.make(at: layout.installed, id: installedID, version: installedVersion)
        try await TestApps.make(at: layout.staged.app, version: "1.1.0")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: layout.staged.folder.path)
        return layout
    }

    func installer(_ l: Layout, renamer: BundleRenamer, launcher: WaiterLauncher,
                   log: Box<[String]>) -> UpdateInstaller {
        let facts = FileFacts(volumeIsReadOnly: { _ in false }, volumeSupportsSwap: { _ in true },
                              ownerOf: { _ in getuid() }, me: getuid())
        return UpdateInstaller(installedApp: l.installed, bundleID: Self.bundleID, paths: l.paths,
                               feasibility: UpdateFeasibility(installedApp: l.installed, signature: StubSignature(),
                                                              facts: facts),
                               signature: StubSignature(), renamer: renamer, launcher: launcher, pid: 4242,
                               now: { Self.now }, log: { log.value.append($0) })
    }

    /// What can be at the installed path once it is no longer the running copy.
    enum Replacement: CaseIterable {
        /// Another version with this app's identifier, as an update made outside the app leaves it.
        case otherVersion
        /// The running version under another identifier.
        case otherIdentifier
        /// A bundle with no Info.plist.
        case noInfoPlist
        /// A link to a copy that would pass the plist check, in the bundle's place.
        case replacedByALink
    }

    @Test(arguments: Replacement.allCases)
    func anInstalledAppThatIsNotTheRunningOneInstallsNothing(_ replacement: Replacement) async throws {
        let fm = FileManager.default
        let l: Layout
        switch replacement {
        case .otherVersion:
            l = try await layout(installedVersion: "1.0.5")
        case .otherIdentifier:
            l = try await layout(installedID: "io.example.macmosh")
        case .noInfoPlist:
            l = try await layout()
            try fm.removeItem(at: l.installed.appendingPathComponent("Contents/Info.plist"))
        case .replacedByALink:
            l = try await layout()
            let elsewhere = l.root.appendingPathComponent("elsewhere/MacMosh.app", isDirectory: true)
            try fm.createDirectory(at: elsewhere.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: l.installed, to: elsewhere)
            try fm.createSymbolicLink(at: l.installed, withDestinationURL: elsewhere)
        }
        let installedBefore = TestApps.version(of: l.installed)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.installedChanged])
        #expect(l.store.load().attempt == nil)
        #expect(!fm.fileExists(atPath: l.paths.updatesStateFile.path))
        #expect(!l.markerExists)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == installedBefore && TestApps.version(of: l.staged.app) == "1.1.0")
        if replacement == .replacedByALink { #expect(StagedCopy.kind(l.installed) == S_IFLNK) }
    }

    @Test func theRunningAppAtTheInstalledPathIsInstalledOver() async throws {
        let l = try await layout()
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: SystemRenamer(), launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .installed)
        #expect(!log.value.contains(UpdateLog.installedChanged))
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged.app) == "1.0.0")
        #expect(launcher.launches.count == 1)
    }

    @Test func theLogLineHoldsNoPathAndNoName() {
        #expect(UpdateLog.installedChanged == "update: the installed app is not the running one; not installing")
    }
}
