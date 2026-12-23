import Combine
import Foundation

// Design 7, `UpdateController`: the one state machine the window's About rows and the menu's line draw (design 1).
// It runs the check (4.1), the download and its staging (4.2, 4.3) and the install (4.4), one at a time: a check never
// overlaps a download or an install, and a second download never starts. The parts write their own log lines
// (download, staging, install); the controller writes only what is its own: a check, its answer or failure, that
// this copy cannot update itself, and that the state file could not be written.

/// What the About rows show (design 1). Each phase is something a person sees, so none claims more than happened.
public enum UpdatePhase: Sendable, Equatable {
    case idle, checking, upToDate
    case available(UpdateOffer)
    /// Also while the stager runs, at fraction 1.
    case downloading(UpdateOffer, fraction: Double)
    case ready(UpdateOffer, StagedUpdate)
    case installing(UpdateOffer)
    case failed(UpdateFailure, UpdateOffer?)
    case cannotUpdateHere(UpdateOffer, Infeasible)

    public var offer: UpdateOffer? {
        switch self {
        case .idle, .checking, .upToDate:
            nil
        case .available(let offer), .downloading(let offer, _), .ready(let offer, _), .installing(let offer),
             .cannotUpdateHere(let offer, _):
            offer
        case .failed(_, let offer):
            offer
        }
    }
}

/// Everything the controller works with, so a test can stand in for each part (`UpdateParts.standard` makes the real
/// ones).
public struct UpdateParts: Sendable {
    public var runningVersion: UpdateVersion
    public var checker: UpdateChecking
    public var downloader: UpdateDownloading
    public var stager: UpdateStaging
    public var installer: UpdateInstalling
    public var state: UpdateStateStore
    /// The Settings box "Check for updates automatically", read before each automatic check.
    public var automatic: @Sendable () -> Bool
    /// True while the window runs an action of its own (design 1: Install and Restart waits for it).
    public var windowBusy: @MainActor @Sendable () -> Bool
    public var open: @MainActor @Sendable (URL) -> Void
    public var quit: @MainActor @Sendable () -> Void
    public var now: @Sendable () -> Date
    /// Takes the lines of `UpdateLog` only.
    public var log: @Sendable (String) -> Void

    public init(runningVersion: UpdateVersion, checker: UpdateChecking, downloader: UpdateDownloading,
                stager: UpdateStaging, installer: UpdateInstalling, state: UpdateStateStore,
                automatic: @escaping @Sendable () -> Bool,
                windowBusy: @escaping @MainActor @Sendable () -> Bool,
                open: @escaping @MainActor @Sendable (URL) -> Void,
                quit: @escaping @MainActor @Sendable () -> Void,
                now: @escaping @Sendable () -> Date,
                log: @escaping @Sendable (String) -> Void) {
        self.runningVersion = runningVersion
        self.checker = checker
        self.downloader = downloader
        self.stager = stager
        self.installer = installer
        self.state = state
        self.automatic = automatic
        self.windowBusy = windowBusy
        self.open = open
        self.quit = quit
        self.now = now
        self.log = log
    }
}

@MainActor
public final class UpdateController: ObservableObject {
    @Published public private(set) var phase: UpdatePhase {
        didSet {
            let version = phase.offer?.version
            if version != menuOffer { menuOffer = version }
        }
    }

    /// The offer's version while the phase carries one; nil otherwise. Changes only when it differs (for the menu).
    @Published public private(set) var menuOffer: UpdateVersion?

    /// Design 4.1 step 1: whether a check is due is looked at 30 seconds after the start, then every hour; one is due
    /// 24 hours after the last answered check; Check Now never runs twice within 10 seconds.
    public static let firstLook: Duration = .seconds(30)
    public static let lookEvery: Duration = .seconds(3_600)
    public static let due: TimeInterval = 86_400
    public static let checkNowGap: TimeInterval = 10
    /// The download's bar moves in steps of at least this much, so a fast stream does not redraw it for every piece.
    static let progressStep = 0.01

    private let parts: UpdateParts
    /// A check of either kind is running. An automatic check leaves the phase as it is, so this flag, not the phase,
    /// keeps a download from starting beside it.
    private var checking = false
    /// The running check answers a Check Now: it started as one, or Check Now took over the automatic check.
    private var checkIsManual = false
    /// A Check Now that took over the running check, and a Download clicked during it, wait here for its end.
    private var waitingForCheck: [CheckedContinuation<Void, Never>] = []
    /// When the last Check Now that ran started.
    private var lastCheckNow: Date?
    /// When the last check that got an answer ended, kept here as well as in the state file, so a file that cannot be
    /// written does not make the automatic check run every hour.
    private var lastAnswered: Date?
    /// The download and its staging while they run; `cancelDownload` cancels it.
    private var work: Task<StagedUpdate, Error>?
    private var cancelRequested = false

    /// `startup` is what `UpdateStartup.run()` returned: `.showNotInstalled(v)` shows its line until the next check.
    public init(parts: UpdateParts, startup: StartupResult = .carryOn) {
        self.parts = parts
        if case .showNotInstalled(let version) = startup {
            phase = .failed(.notInstalled(version), nil)
        } else {
            phase = .idle
        }
    }

    // MARK: Check (design 4.1)

    /// Ignores the Settings box and the last check's time, but never runs twice within `checkNowGap`. Clicked while an
    /// automatic check runs, it takes that check over: the phase is checking at once, and that check's answer is shown
    /// as this click's, a failure included, with no second request (the button looks enabled during an automatic check,
    /// so the click is not lost).
    public func checkNow() async {
        guard phaseAllowsCheck, !(checking && checkIsManual) else { return }
        let now = parts.now()
        if let last = lastCheckNow {
            let elapsed = now.timeIntervalSince(last)
            if elapsed >= 0, elapsed < Self.checkNowGap { return }
        }
        lastCheckNow = now
        phase = .checking
        if checking {
            checkIsManual = true
            await checkEnded()
        } else {
            await check(manual: true)
        }
    }

    /// The automatic check: only with the Settings box on, and only when no answered check is on record, the record
    /// is later than now (the clock moved back), or it is at least `due` old. The phase stays as it is while it runs.
    public func checkIfDue() async {
        guard !checking, phaseAllowsCheck, parts.automatic() else { return }
        if let last = [parts.state.load().lastCheck, lastAnswered].compactMap({ $0 }).max() {
            let now = parts.now()
            guard last > now || now.timeIntervalSince(last) >= Self.due else { return }
        }
        await check(manual: false)
    }

    /// `sleep(firstLook)`, then `checkIfDue` and `sleep(lookEvery)` until the task is cancelled.
    public func runSchedule(sleep: @escaping @Sendable (Duration) async -> Void) async {
        await sleep(Self.firstLook)
        while !Task.isCancelled {
            await checkIfDue()
            await sleep(Self.lookEvery)
        }
    }

    /// No check while a download, a staged update or an install is under way.
    private var phaseAllowsCheck: Bool {
        switch phase {
        case .downloading, .ready, .installing: false
        default: true
        }
    }

    private func check(manual: Bool) async {
        checking = true
        checkIsManual = manual
        defer {
            checking = false
            let waiting = waitingForCheck
            waitingForCheck = []
            waiting.forEach { $0.resume() }
        }
        parts.log(UpdateLog.checkStarted(manual: manual))
        let outcome = await parts.checker.check(running: parts.runningVersion,
                                                highestVerified: parts.state.load().highestVerified)
        // Read after the request: Check Now may have taken this automatic check over meanwhile.
        let answersCheckNow = checkIsManual
        switch outcome {
        case .failed:
            // Design 4.1 step 5: a failure is shown only after Check Now; the next hourly look tries again.
            parts.log(UpdateLog.checkFailed)
            if answersCheckNow { phase = .failed(.couldntCheck, nil) }
        case .answered(let offer):
            let now = parts.now()
            lastAnswered = now
            write { $0.lastCheck = now }
            parts.log(UpdateLog.answered(offer?.version))
            if let offer {
                if let why = infeasible() {
                    phase = .cannotUpdateHere(offer, why)
                } else {
                    phase = .available(offer)
                }
            } else {
                // Being up to date is said only when asked (design 1).
                phase = answersCheckNow ? .upToDate : .idle
            }
        }
    }

    /// Returns when the running check has ended.
    private func checkEnded() async {
        await withCheckedContinuation { waitingForCheck.append($0) }
    }

    /// Changes the state file; a write that fails is logged and changes nothing else, as the state only remembers.
    private func write(_ change: (inout UpdateState) -> Void) {
        do {
            try parts.state.update(change)
        } catch {
            parts.log(UpdateLog.stateNotWritten)
        }
    }

    /// The installer's feasibility (design 6), logged when this copy cannot update itself.
    private func infeasible() -> Infeasible? {
        let why = parts.installer.feasibility()
        if let why { parts.log(UpdateLog.cannotUpdateHere(why)) }
        return why
    }

    // MARK: Download and stage (design 4.2 and 4.3)

    /// From an offer that is available, cannot be installed here, or failed. A copy that cannot update itself opens
    /// the release page instead and downloads nothing (design 4.2 step 1), so a build that is not a Developer ID
    /// build never downloads. Clicked while an automatic check runs, it waits for that check to end and then goes on
    /// with the phase the check left: a download while an offer stands, the page when this copy cannot update itself,
    /// and nothing when no offer is left. A download never runs beside a check. Cancelling the task that called it
    /// stops the download as `cancelDownload` does.
    public func download() async {
        while checking { await checkEnded() }
        guard work == nil else { return }
        let offer: UpdateOffer
        switch phase {
        case .available(let o), .cannotUpdateHere(let o, _), .failed(_, let o?): offer = o
        default: return
        }
        if let why = infeasible() {
            phase = .cannotUpdateHere(offer, why)
            parts.open(offer.releasePage)
            return
        }

        phase = .downloading(offer, fraction: 0)
        cancelRequested = false
        // The parts run off the main actor; their progress, and the moment staging starts, come back through a
        // stream read here in order, so the bar has caught up before it shows staging, and before the result.
        let (steps, feed) = AsyncStream<DownloadStep>.makeStream()
        let downloader = parts.downloader, stager = parts.stager
        let task = Task.detached { () async throws -> StagedUpdate in
            defer { feed.finish() }
            let zip = try await downloader.download(offer, progress: { feed.yield(.fraction($0)) })
            feed.yield(.staging)
            return try await stager.stage(zip: zip, offer: offer)
        }
        work = task

        // The work runs in a detached task, which the caller's cancel does not reach by itself, so the handler passes
        // it on; the caller's cancel then counts as a Cancel.
        let result = await withTaskCancellationHandler {
            var shown = 0.0
            for await step in steps {
                let fraction: Double
                switch step {
                case .fraction(let f): fraction = min(max(f, 0), 1)
                case .staging: fraction = 1
                }
                if fraction - shown >= Self.progressStep || (fraction == 1 && shown < 1) {
                    shown = fraction
                    phase = .downloading(offer, fraction: fraction)
                }
            }
            return await task.result
        } onCancel: {
            task.cancel()
        }
        let cancelled = cancelRequested || Task.isCancelled
        work = nil
        cancelRequested = false
        switch result {
        case .success(let staged) where !cancelled:
            write { $0.highestVerified = max($0.highestVerified ?? offer.version, offer.version) }
            phase = .ready(offer, staged)
        case .failure(let failure as UpdateFailure) where !cancelled:
            phase = .failed(failure, offer)
        default:
            // A cancel, whenever it landed. A stager whose `ditto` was stopped by it reports a mismatch, which is
            // not shown; a staged copy finished despite it will not be installed, so it goes now.
            phase = .available(offer)
            if case .success(let staged) = result { await discard(staged) }
        }
    }

    /// Removes a staged copy that will not be installed, off the main actor, as it is the size of the app, and on a
    /// thread of its own rather than one of Swift's shared threads (#451).
    private func discard(_ staged: StagedUpdate) async {
        let stager = parts.stager
        await awaitOnOwnThread { stager.discard(staged) }
    }

    /// Stops the download, or the staging, that is running; the phase goes back to the offer when it has stopped.
    public func cancelDownload() {
        guard let work else { return }
        cancelRequested = true
        work.cancel()
    }

    private enum DownloadStep: Sendable {
        case fraction(Double)
        case staging
    }

    // MARK: Install (design 4.4)

    /// From `.ready` only. Step 1 is checked here: no window action is running, this copy can still update itself,
    /// and the offered version is still higher than the running one. Then the installer runs off the main actor.
    public func install() async {
        guard case .ready(let offer, let staged) = phase, !parts.windowBusy() else { return }
        if let why = infeasible() {
            phase = .cannotUpdateHere(offer, why)
            return
        }
        guard offer.version > parts.runningVersion else {
            phase = .idle
            return
        }
        phase = .installing(offer)
        // The install checks the staged copy's signature again, which waits for work handed to Dispatch, so it runs
        // on a thread of its own rather than one of Swift's shared threads (#451).
        let installer = parts.installer, from = parts.runningVersion
        let result = await awaitOnOwnThread { installer.install(staged, from: from, to: offer.version) }
        switch result {
        case .installed:
            // The staged folder now holds the old app, the way back (design 4.4 step 5 and 4.5): it stays.
            parts.quit()
        case .failed:
            // The old app is still installed, so the staged folder holds only the new copy.
            phase = .failed(.swapFailed, offer)
            await discard(staged)
        }
    }

    // MARK: The page

    /// Opens the release's page, only when the feed named it exactly (design 4.1 step 6).
    public func openReleaseNotes() {
        guard let offer = phase.offer, offer.showsReleaseNotes else { return }
        parts.open(offer.releasePage)
    }

    /// "MacMosh is up to date." stands until the page is left (design 1); nothing else changes.
    public func pageLeft() {
        if phase == .upToDate { phase = .idle }
    }
}
