import Darwin
import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateInstallerTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let pid: Int32 = 4242
    static let from = UpdateVersion(1, 0, 0), to = UpdateVersion(1, 1, 0)

    /// `<tmp>/Applications/MacMosh.app` installed at 1.0.0, the staged 1.1.0 in
    /// `<tmp>/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app` with the folder at 0700, as the stager
    /// leaves it, and a temporary support folder.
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

    func layout() async throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let layout = Layout(root: root, paths: try temporaryPaths())
        try await TestApps.make(at: layout.installed, version: "1.0.0")
        try await TestApps.make(at: layout.staged.app, version: "1.1.0")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: layout.staged.folder.path)
        return layout
    }

    /// File facts for a plain, writable, own-user copy.
    var usual: FileFacts {
        FileFacts(volumeIsReadOnly: { _ in false }, volumeSupportsSwap: { _ in true }, ownerOf: { _ in getuid() },
                  me: getuid())
    }

    func installer(_ l: Layout, renamer: BundleRenamer, launcher: WaiterLauncher, log: Box<[String]>,
                   signature: StubSignature = StubSignature(),
                   now: Date = UpdateInstallerTests.now) -> UpdateInstaller {
        UpdateInstaller(installedApp: l.installed, bundleID: "io.github.shariqh.macmosh", paths: l.paths,
                        feasibility: UpdateFeasibility(installedApp: l.installed, signature: StubSignature(),
                                                       facts: usual),
                        signature: signature, renamer: renamer, launcher: launcher, pid: Self.pid, now: { now },
                        log: { log.value.append($0) })
    }

    @Test func aGoodInstallRecordsSwapsAndStartsTheWaiter() async throws {
        let l = try await layout()
        let launcher = RecordingLauncher(), log = Box<[String]>([])
        let installer = installer(l, renamer: SystemRenamer(), launcher: launcher, log: log)
        #expect(installer.feasibility() == nil)

        #expect(installer.install(l.staged, from: Self.from, to: Self.to) == .installed)

        #expect(l.store.load().attempt == UpdateAttempt(from: Self.from, to: Self.to, at: Self.now,
                                                        installed: l.installed.path, staged: l.staged.folder.path))
        #expect(l.markerExists)
        var info = stat()
        #expect(lstat(l.paths.updatesMarker.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
            && info.st_mode & 0o7777 == 0o600 && info.st_size == 0)
        #expect(lstat(l.paths.updatesDir.path, &info) == 0 && info.st_mode & 0o7777 == 0o700)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged.app) == "1.0.0")
        #expect(launcher.launches == [RecordingLauncher.Launch(
            script: UpdateWaiter.script(),
            arguments: ["\(Self.pid)", l.installed.path, l.paths.updatesMarker.path, l.staged.app.path])])
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.swapped])
    }

    @Test func aFailedSwapClearsTheAttemptAndTheMarker() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .failed(EACCES))
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(renamer.swapCount == 1)
        #expect(l.store.load().attempt == nil)
        #expect(!l.markerExists)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(launcher.launches.isEmpty)
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.swapFailed])
    }

    @Test func aWaiterThatCantStartSwapsBack() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(fails: true), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(renamer.swapCount == 2)
        #expect(launcher.launches.count == 1)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(l.store.load().attempt == nil)
        #expect(!l.markerExists)
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.swapped,
                              UpdateLog.waiterFailed])
    }

    @Test func aWaiterThatCantStartAndAFailedSwapBackLeaveTheRecordAndQuit() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .failed(EACCES), failingFrom: 2)
        let launcher = RecordingLauncher(fails: true), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        // The record matches the disk, so the next start of either copy finds what design 4.5 expects.
        #expect(result == .installed)
        #expect(renamer.swapCount == 2)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged.app) == "1.0.0")
        #expect(l.store.load().attempt == UpdateAttempt(from: Self.from, to: Self.to, at: Self.now,
                                                        installed: l.installed.path, staged: l.staged.folder.path))
        #expect(l.markerExists)
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.swapped,
                              UpdateLog.waiterFailedSwapBackFailed])
        #expect(!log.value.contains(UpdateLog.waiterFailed))
    }

    @Test func aTimeWithAFractionOfASecondIsRecordedToTheWholeSecond() async throws {
        let l = try await layout()
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: SystemRenamer(), launcher: launcher, log: log,
                               now: Date(timeIntervalSince1970: 1_800_000_000.5))
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .installed)
        #expect(l.store.load().attempt?.at == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(TestApps.version(of: l.installed) == "1.1.0")
        #expect(launcher.launches.count == 1)
    }

    @Test func aStateThatCantBeWrittenInstallsNothing() async throws {
        let l = try await layout()
        try FileManager.default.createDirectory(at: l.paths.supportDir.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("not a folder".utf8).write(to: l.paths.supportDir)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(!l.markerExists)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.notRecorded])
    }

    @Test func aStateOfALaterSchemaHoldsNoAttemptSoNothingIsInstalled() async throws {
        let l = try await layout()
        // `save` leaves a file of a later schema as it is, so the attempt would not be on disk.
        try FileManager.default.createDirectory(at: l.paths.supportDir, withIntermediateDirectories: true)
        try Data(#"{"schema": 2}"#.utf8).write(to: l.paths.updatesStateFile)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(!l.markerExists)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.notRecorded])
    }

    @Test func aMarkerThatCantBeMadeClearsTheAttemptAndInstallsNothing() async throws {
        let l = try await layout()
        // The support folder can be written, but `Updates` is a plain file, so the marker cannot be made in it.
        try l.store.save(UpdateState())
        try Data("not a folder".utf8).write(to: l.paths.updatesDir)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(l.store.load().attempt == nil)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.notRecorded])
    }

    enum Change: CaseIterable { case modeOpened, replacedByALink, accessListAdded }

    @Test(arguments: Change.allCases)
    func aStagedFolderThatChangedInstallsNothing(_ change: Change) async throws {
        let l = try await layout()
        let fm = FileManager.default
        switch change {
        case .modeOpened:
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: l.staged.folder.path)
        case .replacedByALink:
            // The good copy moves elsewhere (still 0700, still holding a 1.1.0 app) and a link takes its place.
            let elsewhere = l.root.appendingPathComponent("elsewhere", isDirectory: true)
            try fm.moveItem(at: l.staged.folder, to: elsewhere)
            try fm.createSymbolicLink(at: l.staged.folder, withDestinationURL: elsewhere)
        case .accessListAdded:
            // Still 0700 and this user's, but the access list lets everyone add to it.
            try await TestFiles.addAccessList("everyone allow add_file", to: l.staged.folder)
        }
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(l.store.load().attempt == nil)
        #expect(!fm.fileExists(atPath: l.paths.updatesStateFile.path))
        #expect(!l.markerExists)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == "1.1.0")
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.stagedChanged])
    }

    /// What can change in the staged folder while `.ready` stands, the folder itself still as staged (0700, this
    /// user's): the stager's content checks run again just before the attempt is recorded.
    enum ContentChange: CaseIterable {
        case signatureRefused, olderGenuineVersion, twoItems
        // Something in the app that other users could change, or that runs as someone else.
        case accessListInside, writableByGroup, writableByOthers, setUserID, setGroupID, sticky
    }

    @Test(arguments: ContentChange.allCases)
    func aStagedCopyWhoseContentChangedInstallsNothing(_ change: ContentChange) async throws {
        let l = try await layout()
        let fm = FileManager.default
        var signature = StubSignature()
        let version = l.staged.app.appendingPathComponent("Contents/Resources/version.txt")
        let executable = l.staged.app.appendingPathComponent("Contents/MacOS/MacMosh")
        switch change {
        case .signatureRefused:
            // The right identifier and version, but a copy the running app's requirement refuses.
            try fm.removeItem(at: l.staged.app)
            try await TestApps.make(at: l.staged.app, version: "1.1.0")
            signature = StubSignature(accepts: false)
        case .olderGenuineVersion:
            try fm.removeItem(at: l.staged.app)
            try await TestApps.make(at: l.staged.app, version: "1.0.5")
        case .twoItems:
            try Data("notes\n".utf8).write(to: l.staged.folder.appendingPathComponent("notes.txt"))
        case .accessListInside:
            try await TestFiles.addAccessList("everyone allow write", to: version)
        case .writableByGroup:
            try TestFiles.setMode(0o664, of: version)
        case .writableByOthers:
            try TestFiles.setMode(0o646, of: version)
        case .setUserID:
            try TestFiles.setMode(0o4755, of: executable)
        case .setGroupID:
            try TestFiles.setMode(0o2755, of: executable)
        case .sticky:
            try TestFiles.setMode(0o1755, of: l.staged.app.appendingPathComponent("Contents/Resources"))
        }
        let staged = TestApps.version(of: l.staged.app)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = installer(l, renamer: renamer, launcher: launcher, log: log, signature: signature)
            .install(l.staged, from: Self.from, to: Self.to)

        #expect(result == .failed)
        #expect(log.value == [UpdateLog.installing(from: Self.from, to: Self.to), UpdateLog.stagedChanged])
        #expect(l.store.load().attempt == nil)
        #expect(!fm.fileExists(atPath: l.paths.updatesStateFile.path))
        #expect(!l.markerExists)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged.app) == staged)
        // Only a copy that passed every other check reaches the signature: the walk over modes and access lists runs
        // before it.
        #expect(signature.asked == (change == .signatureRefused ? [l.staged.app] : []))
    }

    @Test func theStagedCopyIsAskedAboutBeforeAGoodInstall() async throws {
        let l = try await layout()
        let signature = StubSignature(), log = Box<[String]>([])
        let result = installer(l, renamer: SystemRenamer(), launcher: RecordingLauncher(), log: log,
                               signature: signature).install(l.staged, from: Self.from, to: Self.to)
        #expect(result == .installed)
        #expect(signature.asked == [l.staged.app])
    }
}
