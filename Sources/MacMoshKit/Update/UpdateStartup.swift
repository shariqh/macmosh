import Darwin
import Foundation

// Design 4.5: what the app does once, as it starts, before anything about updates is shown. Each state design 4.4
// can leave is met here:
//   - a good install, or the double failure of its step 5 (attempt and marker kept, new app installed): the new
//     version starts and clears the record (step 1);
//   - the new version did not come up, so the waiter opened the old app from the staged folder: that app swaps itself
//     back (step 2). It is the only rename at start-up, and it happens only when the attempt is on record, this app
//     runs its `from` version, it is the old app in the recorded staged folder (by file identity, not by spelling),
//     that folder has the stager's name and sits beside the recorded installed path, that path is a real directory
//     naming this app's identifier, and no copy from the installed path runs;
//   - anything else (a crash before the swap, an old copy started from elsewhere, a damaged record): the record is
//     cleared, one line is logged and nothing is shown (step 3);
//   - a marker with no attempt on record: the marker is removed, so the waiter opens no second copy.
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
    private let bundleID: String
    private let renamer: BundleRenamer
    private let launcher: WaiterLauncher
    private let installedIsRunning: @Sendable (URL) -> Bool
    private let facts: FileFacts
    private let pid: Int32
    private let now: @Sendable () -> Date
    private let log: @Sendable (String) -> Void

    /// `bundleID` is the running app's identifier: the recorded installed app must name it before any swap back.
    public init(paths: Paths, runningApp: URL, runningVersion: UpdateVersion, bundleID: String,
                renamer: BundleRenamer, launcher: WaiterLauncher, installedIsRunning: @escaping @Sendable (URL) -> Bool,
                facts: FileFacts = .system, pid: Int32 = getpid(), now: @escaping @Sendable () -> Date = { Date() },
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) }) {
        self.paths = paths
        self.runningApp = runningApp
        self.runningVersion = runningVersion
        self.bundleID = bundleID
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
                // Step 2. The swap names the recorded staged app, which `isTheWayBack` found to be this running app.
                let installed = URL(fileURLWithPath: attempt.installed)
                if installedIsRunning(installed) {
                    log(UpdateLog.installedRunning)
                    return .quit
                }
                log(UpdateLog.wayBack)
                do {
                    try UpdateSwap.swap(staged: StagedUpdate(folder: URL(fileURLWithPath: attempt.staged)).app,
                                        installed: installed, renamer: renamer)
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
                    do {
                        try launcher.launch(UpdateWaiter.script(),
                                            arguments: UpdateWaiter.arguments(pid: pid, installed: installed,
                                                                              marker: nil, old: nil))
                    } catch {
                        log(UpdateLog.wayBackWaiterFailed)
                    }
                    return .quit
                }
            } else {
                // Step 3: an attempt that matches neither copy.
                removeMarker()
                attemptStillRecorded = !change(store) { $0.attempt = nil }
                log(UpdateLog.staleRecordCleared)
            }
        } else {
            // A marker with no attempt on record (the record was lost after the install) would keep the waiter
            // waiting, and it would then open the old copy beside this one.
            removeMarker()
        }

        // Step 4 (design 4.5 step 3): shown once, then cleared. A version this copy already runs, or a later one,
        // was installed some other way since, so its line is not shown.
        if let version = state.notInstalled {
            _ = change(store) { $0.notInstalled = nil }
            log(UpdateLog.notInstalled(version))
            if result == .carryOn, version > runningVersion { result = .showNotInstalled(version) }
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

    /// Every condition of the way back but the running check: this copy runs `from`; it is the old app in the recorded
    /// staged folder; that folder has the stager's name and sits beside the recorded installed path; and that path is
    /// a real directory whose Info.plist names this app's identifier, as the stager and the installer left them.
    /// "Is" and "beside" are decided by file identity (`lstat`'s device and inode of real directories), so another
    /// spelling of the same folder still matches and a link never does. A record that says anything else never leads
    /// to a rename.
    private func isTheWayBack(_ attempt: UpdateAttempt) -> Bool {
        let staged = URL(fileURLWithPath: attempt.staged)
        let installed = URL(fileURLWithPath: attempt.installed)
        guard runningVersion == attempt.from, UpdateStager.isStagedName(staged.lastPathComponent),
              let running = FileID(directory: runningApp),
              running == FileID(directory: StagedUpdate(folder: staged).app),
              let folder = FileID(directory: staged.deletingLastPathComponent()),
              folder == FileID(directory: installed.deletingLastPathComponent()),
              StagedCopy.kind(installed) == S_IFDIR,
              StagedCopy.infoPlist(installed)?["CFBundleIdentifier"] as? String == bundleID else { return false }
        return true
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

/// A file's device and inode, so a folder is known whatever spelling of its path led to it.
private struct FileID: Hashable {
    var device: dev_t
    var inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }

    /// The identity of `url` when `lstat` shows a real directory; nil for anything else, a link included.
    init?(directory url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        self.init(info)
    }
}
