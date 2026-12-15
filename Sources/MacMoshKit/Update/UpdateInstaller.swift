import Darwin
import Foundation

// Design 4.4 steps 2 to 5, on the person's click "Install and Restart". The order is the safety: nothing is renamed
// before the attempt and the marker are on disk, so a start after a crash can tell what happened (4.5); and every
// failure leaves the old app installed and running, with the attempt cleared and the marker gone, except the double
// failure of step 5 described there. Every refusal logs one fixed line naming its step. Step 1 (feasibility,
// the offered version, no window action running) is the caller's, through `feasibility()`.
//
// Between the swap and the return nothing reads a file from inside the app's bundle: on disk the bundle is the new
// version by then, while the old code is still running (design 10.2). The waiter's text is a constant in the code.

/// What the caller does next.
public enum InstallResult: Sendable, Equatable {
    /// The new app is installed: the caller quits now. The waiter is running, except in the double failure of step 5,
    /// where the person reopens the app.
    case installed
    /// The old app is still installed and this one keeps running; the caller shows the swap's line (design 1).
    case failed
}

public protocol UpdateInstalling: Sendable {
    /// nil when this copy can update itself (design section 6).
    func feasibility() -> Infeasible?
    func install(_ staged: StagedUpdate, from: UpdateVersion, to: UpdateVersion) -> InstallResult
}

public struct UpdateInstaller: UpdateInstalling {
    private let installedApp: URL
    private let bundleID: String
    private let paths: Paths
    private let feasibilityCheck: UpdateFeasibility
    private let signature: SignatureChecker
    private let renamer: BundleRenamer
    private let launcher: WaiterLauncher
    private let pid: Int32
    private let now: @Sendable () -> Date
    private let log: @Sendable (String) -> Void

    /// `bundleID` and `signature` are the ones the stager was given: the staged copy is checked again with them.
    public init(installedApp: URL, bundleID: String, paths: Paths, feasibility: UpdateFeasibility,
                signature: SignatureChecker, renamer: BundleRenamer, launcher: WaiterLauncher, pid: Int32 = getpid(),
                now: @escaping @Sendable () -> Date = { Date() },
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) }) {
        self.installedApp = installedApp
        self.bundleID = bundleID
        self.paths = paths
        self.feasibilityCheck = feasibility
        self.signature = signature
        self.renamer = renamer
        self.launcher = launcher
        self.pid = pid
        self.now = now
        self.log = log
    }

    public func feasibility() -> Infeasible? {
        feasibilityCheck.check()
    }

    public func install(_ staged: StagedUpdate, from: UpdateVersion, to: UpdateVersion) -> InstallResult {
        log(UpdateLog.installing(from: from, to: to))
        // The stager made the folder so and checked its copy, but the click may come days later: the folder, then the
        // stager's content checks (one app that only this user can change, this app's identifier at version `to`,
        // rule 3's signature) are asked again. Gatekeeper is not.
        guard Self.isStillAsStaged(staged),
              (try? StagedCopy.check(folder: staged.folder, bundleID: bundleID, version: to,
                                     signature: signature)) != nil else {
            log(UpdateLog.stagedChanged)
            return .failed
        }
        // The installed path may have been replaced by hand or by a package manager while this copy runs (#232): the
        // swap would then exchange whatever is there. It must still be a real directory (not a link) whose Info.plist
        // names this app's identifier at the running version.
        let installedInfo = StagedCopy.infoPlist(installedApp)
        guard StagedCopy.kind(installedApp) == S_IFDIR,
              installedInfo?["CFBundleIdentifier"] as? String == bundleID,
              installedInfo?["CFBundleShortVersionString"] as? String == from.description else {
            log(UpdateLog.installedChanged)
            return .failed
        }

        // Step 2: the attempt, then the marker. The attempt is read back, because a state file of a later schema
        // is left as it is by `save` and would hold no attempt. The store keeps dates to the whole second, so the
        // time is rounded down first, or the read-back would never match.
        let store = UpdateStateStore(paths: paths)
        let at = Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
        let attempt = UpdateAttempt(from: from, to: to, at: at, installed: installedApp.path,
                                    staged: staged.folder.path)
        do {
            try store.update { $0.attempt = attempt }
            guard store.load().attempt == attempt else { throw POSIXError(.EIO) }
            try makeMarker()
        } catch {
            forgetAttempt(store)
            log(UpdateLog.notRecorded)
            return .failed
        }

        // Steps 3 and 4: one atomic swap, which moves nothing when it fails.
        do {
            try UpdateSwap.swap(staged: staged.app, installed: installedApp, renamer: renamer)
        } catch {
            forgetAttempt(store)
            log(UpdateLog.swapFailed)
            return .failed
        }
        log(UpdateLog.swapped)

        // Step 5. A waiter that cannot start would leave nothing to reopen the app after the quit, so the swap is
        // undone at once while this process, the one that changed the bundle, still runs (plan open point 4).
        // If that swap back fails too, the new app stays installed: the attempt and the marker stay as they match
        // the disk, and the caller quits rather than run on top of the new bundle. The next start of either copy
        // then finds the record design 4.5 expects (step 1 for the new one, step 2 for the old one).
        do {
            try launcher.launch(UpdateWaiter.script(),
                                arguments: UpdateWaiter.arguments(pid: pid, installed: installedApp,
                                                                  marker: paths.updatesMarker, old: staged.app))
        } catch {
            do {
                try UpdateSwap.swap(staged: staged.app, installed: installedApp, renamer: renamer)
            } catch {
                log(UpdateLog.waiterFailedSwapBackFailed)
                return .installed
            }
            forgetAttempt(store)
            log(UpdateLog.waiterFailed)
            return .failed
        }
        return .installed
    }

    /// The staged folder is a real directory (not a link) owned by this user at mode exactly 0700 with no access
    /// list, and holds a real directory `MacMosh.app`; both read with `lstat`, so a link is never followed.
    private static func isStillAsStaged(_ staged: StagedUpdate) -> Bool {
        var folder = stat(), app = stat()
        return lstat(staged.folder.path, &folder) == 0 && folder.st_mode & S_IFMT == S_IFDIR
            && folder.st_uid == getuid() && folder.st_mode & 0o7777 == 0o700
            && !StagedCopy.hasAccessList(staged.folder.path)
            && lstat(staged.app.path, &app) == 0 && app.st_mode & S_IFMT == S_IFDIR
    }

    /// An empty `Updates/installing` at 0600, in `Updates` at 0700. An existing link is not followed.
    private func makeMarker() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.updatesDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.updatesDir.path)
        let fd = open(paths.updatesMarker.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard fchmod(fd, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// After a failure: the attempt cleared and the marker gone, so the next start finds nothing in flight.
    private func forgetAttempt(_ store: UpdateStateStore) {
        try? store.update { $0.attempt = nil }
        unlink(paths.updatesMarker.path)
    }
}
