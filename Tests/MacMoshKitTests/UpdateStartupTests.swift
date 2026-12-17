import Darwin
import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateStartupTests {
    static let pid: Int32 = 4242
    static let from = UpdateVersion(1, 0, 0), to = UpdateVersion(1, 1, 0)
    static let at = Date(timeIntervalSince1970: 1_800_000_000)

    /// The layout the installer's suite uses, after a good install: `<tmp>/Applications/MacMosh.app` and
    /// `<tmp>/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app`, a temporary support folder, and (when asked
    /// for) the attempt of 1.0.0 to 1.1.0 and the marker, as design 4.4 leaves them.
    struct Layout {
        var root: URL
        var paths: Paths
        var applications: URL { root.appendingPathComponent("Applications", isDirectory: true) }
        var installed: URL { applications.appendingPathComponent("MacMosh.app") }
        var stagedFolder: URL { applications.appendingPathComponent(".MacMosh-update-0123456789abcdef") }
        var stagedApp: URL { stagedFolder.appendingPathComponent("MacMosh.app") }
        var store: UpdateStateStore { UpdateStateStore(paths: paths) }
        var attempt: UpdateAttempt {
            UpdateAttempt(from: UpdateStartupTests.from, to: UpdateStartupTests.to, at: UpdateStartupTests.at,
                          installed: installed.path, staged: stagedFolder.path)
        }
        var markerExists: Bool {
            var info = stat()
            return lstat(paths.updatesMarker.path, &info) == 0
        }
    }

    func layout(installed: String = "1.1.0", staged: String = "1.0.0", attempt: Bool = true) async throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let l = Layout(root: root, paths: try temporaryPaths())
        try await TestApps.make(at: l.installed, version: installed)
        try await TestApps.make(at: l.stagedApp, version: staged)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: l.stagedFolder.path)
        if attempt {
            var state = UpdateState()
            state.attempt = l.attempt
            try l.store.save(state)
            try FileManager.default.createDirectory(at: l.paths.updatesDir, withIntermediateDirectories: true)
            #expect(FileManager.default.createFile(atPath: l.paths.updatesMarker.path, contents: Data()))
        }
        return l
    }

    func startup(_ l: Layout, running app: URL, version: UpdateVersion, renamer: BundleRenamer = SystemRenamer(),
                 launcher: WaiterLauncher = RecordingLauncher(), installedIsRunning: Bool = false,
                 asked: Box<[URL]> = Box([]), log: Box<[String]> = Box([])) -> UpdateStartup {
        UpdateStartup(paths: l.paths, runningApp: app, runningVersion: version, bundleID: "io.github.shariqh.macmosh",
                      renamer: renamer, launcher: launcher,
                      installedIsRunning: { asked.value.append($0); return installedIsRunning },
                      pid: Self.pid, log: { log.value.append($0) })
    }

    /// Sets the modification date of `url` itself (a link stays a link) to `age` seconds ago.
    func age(_ url: URL, _ age: TimeInterval) {
        let seconds = Int(Date().timeIntervalSince1970 - age)
        let times = [timeval(tv_sec: seconds, tv_usec: 0), timeval(tv_sec: seconds, tv_usec: 0)]
        #expect(lutimes(url.path, times) == 0)
    }

    func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    // MARK: Steps 1 to 4

    @Test func theNewVersionClearsTheAttemptAndTheMarker() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = startup(l, running: l.installed, version: Self.to, renamer: renamer, launcher: launcher, log: log)
            .run()

        #expect(result == .carryOn)
        #expect(l.store.load().attempt == nil)
        #expect(!l.markerExists)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        // The staged folder holding the old app stays for an hour: the way back.
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
        #expect(log.value == [UpdateLog.startedAsNew(Self.to)])
    }

    @Test func theOldAppFromTheStagedFolderSwapsItselfBack() async throws {
        let l = try await layout()
        let launcher = RecordingLauncher(), asked = Box<[URL]>([]), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: Self.from, launcher: launcher, asked: asked, log: log)
            .run()

        #expect(result == .quit)
        #expect(asked.value.map(\.path) == [l.installed.path])
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.stagedApp) == "1.1.0")
        #expect(!l.markerExists)
        let state = l.store.load()
        #expect(state.notInstalled == Self.to)
        #expect(state.attempt == nil)
        #expect(launcher.launches == [RecordingLauncher.Launch(
            script: UpdateWaiter.script(), arguments: ["\(Self.pid)", l.installed.path, "-", "-"])])
        #expect(log.value == [UpdateLog.wayBack])
    }

    @Test func aWaiterThatCantStartAfterTheSwapBackIsLoggedAndStillQuits() async throws {
        let l = try await layout()
        let launcher = RecordingLauncher(fails: true), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: Self.from, launcher: launcher, log: log).run()

        #expect(result == .quit)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.stagedApp) == "1.1.0")
        #expect(l.store.load().notInstalled == Self.to)
        #expect(launcher.launches.count == 1)
        #expect(log.value == [UpdateLog.wayBack, UpdateLog.wayBackWaiterFailed])
    }

    @Test func itDoesNothingWhenTheInstalledOneIsRunning() async throws {
        let l = try await layout()
        let before = try Data(contentsOf: l.paths.updatesStateFile)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: Self.from, renamer: renamer, launcher: launcher,
                             installedIsRunning: true, log: log).run()

        #expect(result == .quit)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(try Data(contentsOf: l.paths.updatesStateFile) == before)
        #expect(l.store.load().attempt == l.attempt)
        #expect(l.markerExists)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
        #expect(log.value == [UpdateLog.installedRunning])
    }

    @Test func aSwapBackThatFailsKeepsRunningAndSaysSo() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .failed(EACCES))
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: Self.from, renamer: renamer, launcher: launcher,
                             log: log).run()

        #expect(result == .showNotInstalled(Self.to))
        #expect(renamer.swapCount == 1)
        let state = l.store.load()
        #expect(state.attempt == nil)
        #expect(state.notInstalled == nil)
        #expect(!l.markerExists)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
        #expect(log.value == [UpdateLog.wayBack, UpdateLog.notInstalled(Self.to)])
    }

    @Test func aRecordedFailureIsShownOnceAndCleared() async throws {
        let l = try await layout(installed: "1.0.0", staged: "1.1.0", attempt: false)
        var state = UpdateState()
        state.notInstalled = Self.to
        try l.store.save(state)
        let log = Box<[String]>([])

        let first = startup(l, running: l.installed, version: Self.from, log: log).run()

        #expect(first == .showNotInstalled(Self.to))
        #expect(l.store.load().notInstalled == nil)
        #expect(log.value == [UpdateLog.notInstalled(Self.to)])

        let second = startup(l, running: l.installed, version: Self.from, log: log).run()

        #expect(second == .carryOn)
        #expect(log.value == [UpdateLog.notInstalled(Self.to)])
    }

    @Test(arguments: [UpdateStartupTests.to, UpdateVersion(1, 0, 5)])
    func aRecordedFailureAtOrBelowTheRunningVersionIsClearedAndNotShown(_ version: UpdateVersion) async throws {
        // The old app was swapped back in, then the person installed that version or a later one some other way.
        let l = try await layout(attempt: false)
        var state = UpdateState()
        state.notInstalled = version
        try l.store.save(state)
        let log = Box<[String]>([])

        let result = startup(l, running: l.installed, version: Self.to, log: log).run()

        #expect(result == .carryOn)
        #expect(l.store.load().notInstalled == nil)
        #expect(log.value == [UpdateLog.notInstalled(version)])
    }

    @Test func aMarkerWithNoRecordedAttemptIsRemoved() async throws {
        // The record was lost after the install: a marker left in place would make the waiter open the old copy as
        // a second app beside the new one.
        let l = try await layout(attempt: false)
        try FileManager.default.createDirectory(at: l.paths.updatesDir, withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: l.paths.updatesMarker.path, contents: Data()))
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = startup(l, running: l.installed, version: Self.to, renamer: renamer, launcher: launcher,
                             log: log).run()

        #expect(result == .carryOn)
        #expect(!l.markerExists)
        #expect(l.store.load().attempt == nil)
        #expect(renamer.swapCount == 0)
        #expect(launcher.launches.isEmpty)
        #expect(log.value.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
    }

    @Test func anAttemptThatMatchesNeitherIsCleared() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), asked = Box<[URL]>([]), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: UpdateVersion(1, 0, 5), renamer: renamer,
                             launcher: launcher, asked: asked, log: log).run()

        #expect(result == .carryOn)
        #expect(l.store.load().attempt == nil)
        #expect(!l.markerExists)
        #expect(renamer.swapCount == 0)
        #expect(asked.value.isEmpty)
        #expect(launcher.launches.isEmpty)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
        #expect(log.value == [UpdateLog.staleRecordCleared])
    }

    @Test func theOldVersionAtAnotherPathNeverSwaps() async throws {
        // The old version running from the installed path (the swap never happened), or from a staged folder that
        // does not sit beside the installed app: the record is cleared and nothing is renamed.
        let l = try await layout(installed: "1.0.0", staged: "1.1.0")
        let elsewhere = l.root.appendingPathComponent("Elsewhere/.MacMosh-update-fedcba9876543210")
        try await TestApps.make(at: elsewhere.appendingPathComponent("MacMosh.app"), version: "1.0.0")

        let cases = [(l.installed, l.stagedFolder), (elsewhere.appendingPathComponent("MacMosh.app"), elsewhere)]
        for (app, staged) in cases {
            var state = UpdateState()
            state.attempt = UpdateAttempt(from: Self.from, to: Self.to, at: Self.at, installed: l.installed.path,
                                          staged: staged.path)
            try l.store.save(state)
            let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
            let launcher = RecordingLauncher(), log = Box<[String]>([])

            let result = startup(l, running: app, version: Self.from, renamer: renamer, launcher: launcher, log: log)
                .run()

            #expect(result == .carryOn)
            #expect(l.store.load().attempt == nil)
            #expect(renamer.swapCount == 0)
            #expect(launcher.launches.isEmpty)
            #expect(log.value == [UpdateLog.staleRecordCleared])
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.stagedApp) == "1.1.0")
    }

    @Test func theWayBackHoldsWhenTheRunningAppIsSpelledThroughALink() async throws {
        // The same folder by another path: a link to the staged folder. What decides is the file, not the spelling.
        let l = try await layout()
        let den = l.root.appendingPathComponent("Den")
        try FileManager.default.createSymbolicLink(at: den, withDestinationURL: l.stagedFolder)
        let launcher = RecordingLauncher(), log = Box<[String]>([])

        let result = startup(l, running: den.appendingPathComponent("MacMosh.app"), version: Self.from,
                             launcher: launcher, log: log).run()

        #expect(result == .quit)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.stagedApp) == "1.1.0")
        #expect(l.store.load().attempt == nil)
        #expect(l.store.load().notInstalled == Self.to)
        #expect(launcher.launches.count == 1)
        #expect(log.value == [UpdateLog.wayBack])
    }

    enum InstalledEntry: CaseIterable { case plainFile, folderWithoutInfoPlist, anotherApp }

    @Test(arguments: InstalledEntry.allCases)
    func anInstalledPathThatIsNotThisAppNeverSwaps(_ entry: InstalledEntry) async throws {
        // Everything else matches the way back: this copy runs `from` from the recorded staged folder, beside the
        // recorded installed path. Only what that path names is wrong.
        let l = try await layout()
        let installed: URL
        switch entry {
        case .plainFile:
            installed = l.applications.appendingPathComponent("notes.txt")
            try Data("notes\n".utf8).write(to: installed)
        case .folderWithoutInfoPlist:
            installed = l.applications.appendingPathComponent("Attic.app")
            try FileManager.default.createDirectory(at: installed.appendingPathComponent("Contents"),
                                                    withIntermediateDirectories: true)
        case .anotherApp:
            installed = l.applications.appendingPathComponent("Spare.app")
            try await TestApps.make(at: installed, id: "io.github.alex.spare", version: "1.1.0")
        }
        var state = UpdateState()
        state.attempt = UpdateAttempt(from: Self.from, to: Self.to, at: Self.at, installed: installed.path,
                                      staged: l.stagedFolder.path)
        try l.store.save(state)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)
        let launcher = RecordingLauncher(), asked = Box<[URL]>([]), log = Box<[String]>([])

        let result = startup(l, running: l.stagedApp, version: Self.from, renamer: renamer, launcher: launcher,
                             asked: asked, log: log).run()

        #expect(result == .carryOn)
        #expect(renamer.swapCount == 0)
        #expect(asked.value.isEmpty)
        #expect(launcher.launches.isEmpty)
        #expect(l.store.load().attempt == nil)
        #expect(!l.markerExists)
        #expect(log.value == [UpdateLog.staleRecordCleared])
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
        #expect(exists(installed))
    }

    @Test func aDamagedStateFileIsCarriedOn() async throws {
        let l = try await layout(attempt: false)
        try FileManager.default.createDirectory(at: l.paths.supportDir, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: l.paths.updatesStateFile)
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: nil)

        let result = startup(l, running: l.stagedApp, version: Self.from, renamer: renamer).run()

        #expect(result == .carryOn)
        #expect(renamer.swapCount == 0)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.stagedApp) == "1.0.0")
    }

    // MARK: Step 5, the clean-up

    @Test func oldFoldersGoByExactNameOnly() async throws {
        let l = try await layout(attempt: false)
        let fm = FileManager.default
        let twoHours: TimeInterval = 7_200, tenMinutes: TimeInterval = 600
        func folder(_ place: URL, _ name: String, age seconds: TimeInterval) throws -> URL {
            let url = place.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            age(url, seconds)
            return url
        }

        // The staged folder of the layout holds the running app here.
        let running = l.stagedApp
        age(l.stagedFolder, twoHours)
        let oldDownload = try folder(l.paths.updatesDir, "download-0123456789abcdef", age: twoHours)
        let oldStaged = try folder(l.applications, ".MacMosh-update-1111111111111111", age: twoHours)
        let newDownload = try folder(l.paths.updatesDir, "download-2222222222222222", age: tenMinutes)
        let newStaged = try folder(l.applications, ".MacMosh-update-3333333333333333", age: tenMinutes)
        let badName = try folder(l.paths.updatesDir, "download-xyz", age: twoHours)
        let upperCase = try folder(l.applications, ".MacMosh-update-ABCDEF0123456789", age: twoHours)
        let someoneElses = try folder(l.applications, ".MacMosh-update-aaaaaaaaaaaaaaaa", age: twoHours)
        let target = try folder(l.root, "Target", age: twoHours)
        let link = l.applications.appendingPathComponent(".MacMosh-update-fedcba9876543210")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        age(link, twoHours)
        let facts = FileFacts(volumeIsReadOnly: { _ in false }, volumeSupportsSwap: { _ in true },
                              ownerOf: { url in
                                  url.lastPathComponent == someoneElses.lastPathComponent
                                      ? getuid() + 1 : FileFacts.system.ownerOf(url)
                              },
                              me: getuid())

        let count = UpdateCleanup.clean(updatesDir: l.paths.updatesDir, besides: [l.applications], keep: running,
                                        facts: facts, now: Date())

        #expect(count == 2)
        #expect(!exists(oldDownload) && !exists(oldStaged))
        for kept in [newDownload, newStaged, badName, upperCase, someoneElses, target, link, l.stagedFolder, running,
                     l.installed] {
            #expect(exists(kept), "\(kept.lastPathComponent) was removed")
        }
        #expect(TestApps.version(of: running) == "1.0.0")
    }

    @Test func aStartCleansBesideTheAppAndWhereTheAttemptPointed() async throws {
        // The new version runs from a folder it was moved to; the old staged folder is beside the installed path the
        // attempt recorded, and goes once it is an hour old.
        let l = try await layout()
        let moved = l.root.appendingPathComponent("Moved/MacMosh.app")
        try await TestApps.make(at: moved, version: "1.1.0")
        let besideMoved = l.root.appendingPathComponent("Moved/.MacMosh-update-4444444444444444")
        try FileManager.default.createDirectory(at: besideMoved, withIntermediateDirectories: true)
        let download = l.paths.updatesDir.appendingPathComponent("download-0123456789abcdef")
        try FileManager.default.createDirectory(at: download, withIntermediateDirectories: true)
        for url in [l.stagedFolder, besideMoved, download] { age(url, 7_200) }
        let log = Box<[String]>([])

        let result = startup(l, running: moved, version: Self.to, log: log).run()

        #expect(result == .carryOn)
        #expect(!exists(l.stagedFolder) && !exists(besideMoved) && !exists(download))
        #expect(exists(l.installed) && exists(moved))
        #expect(log.value == [UpdateLog.startedAsNew(Self.to), UpdateLog.cleaned(3)])
    }
}
