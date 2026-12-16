// Debug builds only, like `SampleMenu`, `SampleWindow` and `SampleSettings`. A release build has none of this, and
// `scripts/build-app.sh` checks that the release app does not even contain the sample variable's name.
#if DEBUG
import Foundation

/// The updater of the samples (in-app updates, issue #231), for CI's pictures of the About section of Settings in each
/// state of design section 1. The real `UpdateController` runs on stand-in parts: no network, no file outside the
/// sample's own folder (only its `updates.json`), no swap and no quit. A page the real app would open in the browser is
/// a log line instead (`sample update opened: v1.1.0`). None of them checks by itself, so the hourly look never changes
/// a state the drive is reading. Samples never run `UpdateStartup`; `window-updates-current` is made with the result it
/// would give after a version that was not installed.
public enum SampleUpdates {
    /// What a sample's updater does.
    enum Stand: Sendable {
        /// Every sample but the three below: Check Now finds nothing newer.
        case quiet
        /// `window-updates`: Check Now offers `offered` with Release Notes; the download, the staging and a failed
        /// install take the times of `Pace.drive`.
        case offers
        /// `window-updates-current`: starts with `offered`'s not-installed line; Check Now finds nothing newer.
        case current
        /// `window-updates-elsewhere`: offers `offered`, which this copy can't install (as from a disk image).
        case elsewhere
    }

    /// How long the `offers` sample's steps take. `drive` is what drive-window.sh's waits are written against.
    struct Pace: Sendable {
        /// Before each of the download's ten steps of 0.1.
        var step: Duration
        var staging: Duration
        /// Before the install fails; the installer is synchronous, so its thread waits.
        var install: TimeInterval

        /// The download ends about 6.5 s after Download and the install fails 6 s after Install and Restart, so each state
        /// is read and pictured well before it changes, on a slow runner too.
        static let drive = Pace(step: .milliseconds(600), staging: .milliseconds(500), install: 6)
    }

    /// The running version's next minor (1.0.0 offers 1.1.0), so the pictures stay right as the version moves on.
    /// drive-window.sh works it out the same way.
    public static let offered: UpdateVersion = UpdateVersion(running.major, running.minor + 1, 0)

    static let running = UpdateVersion(MacMoshInfo.version) ?? UpdateVersion(1, 0, 0)

    /// The line a sample writes where the real app opens a page: the address's last part, which holds the version only.
    static func openedLine(_ url: URL) -> String {
        "sample update opened: \(url.lastPathComponent)"
    }

    static func stand(_ window: SampleWindow) -> Stand {
        switch window {
        case .updates: .offers
        case .updatesCurrent: .current
        case .updatesElsewhere: .elsewhere
        default: .quiet
        }
    }

    static func startup(_ stand: Stand) -> StartupResult {
        stand == .current ? .showNotInstalled(offered) : .carryOn
    }

    /// The updater of every sample that is not about updates.
    @MainActor static func quiet(paths: Paths) -> UpdateController {
        controller(.quiet, paths: paths)
    }

    /// A controller on the stand-ins, keeping its state file in `paths` (the sample's own folder).
    @MainActor static func controller(_ stand: Stand, paths: Paths, pace: Pace = .drive,
                                      open: @escaping @MainActor @Sendable (URL) -> Void = { MenuLog.write(openedLine($0)) },
                                      quit: @escaping @MainActor @Sendable () -> Void = {}) -> UpdateController {
        let offer: UpdateOffer?
        switch stand {
        case .quiet, .current: offer = nil
        case .offers: offer = Self.offer(releaseNotes: true)
        case .elsewhere: offer = Self.offer(releaseNotes: false)
        }
        let parts = UpdateParts(
            runningVersion: running,
            checker: Checker(offer: offer),
            downloader: Downloader(zip: paths.updatesDir.appendingPathComponent("download-sample", isDirectory: true)
                .appendingPathComponent(ReleaseFeed.zipName(offered)), step: pace.step),
            stager: Stager(staged: StagedUpdate(folder: paths.supportDir.appendingPathComponent(
                UpdateStager.folderPrefix + "sample", isDirectory: true)), wait: pace.staging),
            installer: Installer(infeasible: stand == .elsewhere ? .moveToApplications : nil, wait: pace.install),
            state: UpdateStateStore(paths: paths),
            automatic: { false },
            windowBusy: { false },
            open: open,
            quit: quit,
            now: { Date() },
            log: { MenuLog.write($0) })
        return UpdateController(parts: parts, startup: startup(stand))
    }

    /// An offer as the checker makes one, at the release's own address, with a made-up digest nothing reads.
    private static func offer(releaseNotes: Bool) -> UpdateOffer {
        UpdateOffer(version: offered, zipAddress: ReleaseFeed.assetAddress(ReleaseFeed.zipName(offered), offered),
                    size: 1_000_000, sha256: String(repeating: "0", count: 64), checksumAddress: nil,
                    showsReleaseNotes: releaseNotes)
    }

    private struct Checker: UpdateChecking {
        let offer: UpdateOffer?
        func check(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome {
            .answered(offer)
        }
    }

    /// Ten steps of 0.1, `step` apart; a cancel ends the wait. It returns the address a zip would have and writes
    /// nothing.
    private struct Downloader: UpdateDownloading {
        let zip: URL
        let step: Duration
        func download(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
            for i in 1...10 {
                try await Task.sleep(for: step)
                progress(Double(i) / 10)
            }
            return zip
        }
    }

    /// Ready after `wait`, with a staged folder that is never made.
    private struct Stager: UpdateStaging {
        let staged: StagedUpdate
        let wait: Duration
        func stage(zip: URL, offer: UpdateOffer) async throws -> StagedUpdate {
            try await Task.sleep(for: wait)
            return staged
        }

        func discard(_ staged: StagedUpdate) {}
    }

    /// Never swaps: after `wait` the install fails, so the controller shows the swap's line and nothing quits.
    private struct Installer: UpdateInstalling {
        let infeasible: Infeasible?
        let wait: TimeInterval
        func feasibility() -> Infeasible? { infeasible }
        func install(_ staged: StagedUpdate, from: UpdateVersion, to: UpdateVersion) -> InstallResult {
            // `install` is synchronous (`UpdateInstalling`), and the controller runs it in a detached task, off the main
            // thread, so blocking this thread for the wait holds up nothing the window draws.
            Thread.sleep(forTimeInterval: wait)
            return .failed
        }
    }
}
#endif
