import Darwin
import Foundation

// Design 4.5: what the app does once, as it starts, before anything about updates is shown. Each state design 4.4
// can leave is met here:
//   - a good install, or the double failure of its step 5 (attempt and marker kept, new app installed): the new
//     version starts and clears the record (step 1);
//   - the new version did not come up, so the waiter opened the old app from the staged folder: that app swaps itself
//     back (step 2). It is the only rename at start-up, and it happens only when the attempt is on record, this app
//     runs its `from` version, its own path is exactly the old app's path in the recorded staged folder, that folder
//     has the stager's name and sits beside the recorded installed app, and no copy from the installed path runs;
//   - anything else (a crash before the swap, an old copy started from elsewhere, a damaged record): the record is
//     cleared and nothing is shown (step 3).
// Nothing here throws: a state file that cannot be written leaves the record as it was, and the start carries on.

/// What the caller does after `UpdateStartup.run()`.
public enum StartupResult: Sendable, Equatable {
    case carryOn
    /// Carry on, and show `Version X.Y.Z wasn't installed.` until the next check.
    case showNotInstalled(UpdateVersion)
    /// Quit now, before drawing anything.
    case quit
}

public struct UpdateStartup: Sendable {
    /// Download and staged folders older than this go at start-up, so the way back lasts at least this long.
    public static let cleanAfter: TimeInterval = 3_600

    private let paths: Paths
    private let runningApp: URL
    private let runningVersion: UpdateVersion
    private let renamer: BundleRenamer
    private let launcher: WaiterLauncher
    private let installedIsRunning: @Sendable (URL) -> Bool
    private let facts: FileFacts
    private let pid: Int32
    private let now: @Sendable () -> Date
    private let log: @Sendable (String) -> Void

    public init(paths: Paths, runningApp: URL, runningVersion: UpdateVersion, renamer: BundleRenamer,
                launcher: WaiterLauncher, installedIsRunning: @escaping @Sendable (URL) -> Bool,
                facts: FileFacts = .system, pid: Int32 = getpid(), now: @escaping @Sendable () -> Date = { Date() },
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) }) {
        self.paths = paths
        self.runningApp = runningApp
        self.runningVersion = runningVersion
        self.renamer = renamer
        self.launcher = launcher
        self.installedIsRunning = installedIsRunning
        self.facts = facts
        self.pid = pid
        self.now = now
        self.log = log
    }

    /// Design 4.5 steps 1 to 4, in order, synchronously. `.quit` means: quit now, before drawing anything.
    public func run() -> StartupResult {
        let store = UpdateStateStore(paths: paths)
        let state = store.load()
        // Noted before anything clears the attempt: the clean-up also looks where it pointed.
        let attemptFolder = state.attempt.map { URL(fileURLWithPath: $0.staged).deletingLastPathComponent() }
        var result = StartupResult.carryOn
        var attemptStillRecorded = false

        if let attempt = state.attempt {
            if runningVersion == attempt.to {
                // Step 1: the new version started. Removing the marker tells the waiter so.
                removeMarker()
                attemptStillRecorded = !change(store) { $0.attempt = nil }
                log(UpdateLog.startedAsNew(attempt.to))
            } else if isTheWayBack(attempt) {
                // Step 2.
                let installed = URL(fileURLWithPath: attempt.installed)
                if installedIsRunning(installed) {
                    log(UpdateLog.installedRunning)
                    return .quit
                }
                log(UpdateLog.wayBack)
                do {
                    try UpdateSwap.swap(staged: runningApp, installed: installed, renamer: renamer)
                } catch {
                    // Nothing moved: the new app stays installed and this copy keeps running (plan open point 5).
                    removeMarker()
                    attemptStillRecorded = !change(store) { $0.attempt = nil }
                    log(UpdateLog.notInstalled(attempt.to))
                    result = .showNotInstalled(attempt.to)
                }
                if result == .carryOn {
                    removeMarker()
                    _ = change(store) {
                        $0.attempt = nil
                        $0.notInstalled = attempt.to
                    }
                    // This copy's bundle on disk is now the new version, so it quits even when the waiter cannot
                    // start; the old app is installed again and shows the record when it is next opened.
                    try? launcher.launch(UpdateWaiter.script(),
                                         arguments: UpdateWaiter.arguments(pid: pid, installed: installed,
                                                                           marker: nil, old: nil))
                    return .quit
                }
            } else {
                // Step 3: an attempt that matches neither copy.
                removeMarker()
                attemptStillRecorded = !change(store) { $0.attempt = nil }
            }
        }

        // Step 4 (design 4.5 step 3): shown once, then cleared.
        if let version = state.notInstalled {
            _ = change(store) { $0.notInstalled = nil }
            log(UpdateLog.notInstalled(version))
            if result == .carryOn { result = .showNotInstalled(version) }
        }

        // Step 5 (design 4.5 step 4). An attempt that could not be cleared still points at its staged folder, which
        // must not go, so nothing is cleaned on such a start.
        if !attemptStillRecorded {
            let besides = [runningApp.deletingLastPathComponent()] + (attemptFolder.map { [$0] } ?? [])
            let count = UpdateCleanup.clean(updatesDir: paths.updatesDir, besides: besides, keep: runningApp,
                                            facts: facts, now: now())
            if count > 0 { log(UpdateLog.cleaned(count)) }
        }
        return result
    }

    /// Every condition of the way back but the running check: this copy runs `from`, from exactly the old app's path
    /// in the recorded staged folder, and that folder has the stager's name and sits beside the installed app, as the
    /// stager and the installer left it. A record that says anything else never leads to a rename.
    private func isTheWayBack(_ attempt: UpdateAttempt) -> Bool {
        let staged = URL(fileURLWithPath: attempt.staged)
        let installed = URL(fileURLWithPath: attempt.installed)
        return runningVersion == attempt.from
            && runningApp.path == attempt.staged + "/MacMosh.app"
            && UpdateStager.isStagedName(staged.lastPathComponent)
            && staged.deletingLastPathComponent().path == installed.deletingLastPathComponent().path
    }

    /// `unlink`, so a link in the marker's place is removed and not followed.
    private func removeMarker() {
        unlink(paths.updatesMarker.path)
    }

    /// The state changed and saved; false when it could not be written.
    private func change(_ store: UpdateStateStore, _ edit: (inout UpdateState) -> Void) -> Bool {
        (try? store.update(edit)) != nil
    }
}

/// The start-up clean-up of design 4.5: only what the update code made, by exact name.
public enum UpdateCleanup {
    /// Removes, by exact name (^download-[0-9a-f]{16}$ in `updatesDir`; ^\.MacMosh-update-[0-9a-f]{16}$ in each of
    /// `besides`), only real directories (lstat, not a link) owned by `facts.me` whose modification date is more than
    /// `cleanAfter` before `now`, never `keep` or a folder that contains it. Returns how many went.
    public static func clean(updatesDir: URL, besides: [URL], keep: URL, facts: FileFacts, now: Date) -> Int {
        let held = identities(holding: keep)
        let cutoff = now.addingTimeInterval(-UpdateStartup.cleanAfter)
        let places: [(URL, (String) -> Bool)] = [(updatesDir, UpdateStager.isDownloadName)]
            + besides.map { ($0, UpdateStager.isStagedName) }
        var count = 0
        for (place, isOurs) in places {
            guard let info = lstatInfo(place.path), info.st_mode & S_IFMT == S_IFDIR,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: place.path) else { continue }
            for name in names where isOurs(name) {
                let folder = place.appendingPathComponent(name, isDirectory: true)
                guard let info = lstatInfo(folder.path), info.st_mode & S_IFMT == S_IFDIR,
                      facts.ownerOf(folder) == facts.me,
                      !held.contains(FileID(info)),
                      keep.path != folder.path, !keep.path.hasPrefix(folder.path + "/"),
                      modified(info) < cutoff else { continue }
                if (try? FileManager.default.removeItem(at: folder)) != nil { count += 1 }
            }
        }
        return count
    }

    /// A file's device and inode, so a folder holding `keep` is known whatever spelling of its path led to it.
    private struct FileID: Hashable {
        var device: dev_t
        var inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    /// `keep` and every folder above it, as `stat` finds them.
    private static func identities(holding keep: URL) -> Set<FileID> {
        var ids = Set<FileID>()
        var path = keep.standardizedFileURL.path
        while !path.isEmpty {
            var info = stat()
            if stat(path, &info) == 0 { ids.insert(FileID(info)) }
            if path == "/" { break }
            path = (path as NSString).deletingLastPathComponent
        }
        return ids
    }

    private static func lstatInfo(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    private static func modified(_ info: stat) -> Date {
        Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
    }
}
