import Combine
import Foundation
import Testing
@testable import MacMoshKit

/// The one state machine the window and the menu draw (design 4.1 to 4.4 and 7), run on stand-ins for every part.
@MainActor
@Suite struct UpdateControllerTests {
    private static let running = UpdateVersion(1, 0, 0)
    private static let offered = UpdateVersion(1, 1, 0)

    private static func offer(_ v: UpdateVersion = offered) -> UpdateOffer {
        UpdateOffer(version: v, zipAddress: ReleaseFeed.assetAddress(ReleaseFeed.zipName(v), v), size: 1_000,
                    sha256: String(repeating: "ab", count: 32), checksumAddress: nil, showsReleaseNotes: true)
    }

    /// The controller and every stand-in it was given.
    @MainActor private struct Rig {
        let controller: UpdateController
        let checker: FakeChecker
        let downloader: FakeDownloader
        let stager: FakeStager
        let installer: FakeInstaller
        let state: UpdateStateStore
        let clock: Clock
        let zip: URL
        let staged: StagedUpdate
        let automatic: Box<Bool>
        let busy: Box<Bool>
        let opened: Box<[URL]>
        let quits: Box<Int>
        let lines: Box<[String]>
        let phases: Box<[UpdatePhase]>
        let watching: AnyCancellable

        var phase: UpdatePhase { controller.phase }
        var downloadingPhases: [UpdatePhase] {
            phases.value.filter { if case .downloading = $0 { true } else { false } }
        }
    }

    private func rig(_ checker: FakeChecker = FakeChecker([.answered(UpdateControllerTests.offer())]),
                     progress: [Double] = [], download: UpdateFailure? = nil, downloadGate: Gate? = nil,
                     stage: UpdateFailure? = nil, stageGate: Gate? = nil,
                     installer: FakeInstaller = FakeInstaller(), running: UpdateVersion = UpdateControllerTests.running,
                     automatic: Bool = true, startup: StartupResult = .carryOn,
                     setUp: (inout UpdateState) -> Void = { _ in }) throws -> Rig {
        let paths = try temporaryPaths()
        let state = UpdateStateStore(paths: paths)
        try state.update(setUp)
        let zip = paths.updatesDir.appendingPathComponent("download-0123456789abcdef/MacMosh-1.1.0.zip")
        let staged = StagedUpdate(folder: FileManager.default.temporaryDirectory
            .appendingPathComponent(".MacMosh-update-0123456789abcdef", isDirectory: true))
        let downloader = FakeDownloader(progress: progress, result: download.map { .failure($0) } ?? .success(zip),
                                        gate: downloadGate)
        let stager = FakeStager(stage.map { .failure($0) } ?? .success(staged), gate: stageGate)
        let clock = Clock()
        let box = Box(automatic), busy = Box(false), opened = Box<[URL]>([]), quits = Box(0), lines = Box<[String]>([])
        let parts = UpdateParts(runningVersion: running, checker: checker, downloader: downloader, stager: stager,
                                installer: installer, state: state,
                                automatic: { box.value }, windowBusy: { busy.value },
                                open: { opened.value.append($0) }, quit: { quits.value += 1 },
                                now: { clock.now }, log: { lines.value.append($0) })
        let controller = UpdateController(parts: parts, startup: startup)
        let phases = Box<[UpdatePhase]>([])
        let watching = controller.$phase.sink { phases.value.append($0) }
        return Rig(controller: controller, checker: checker, downloader: downloader, stager: stager,
                   installer: installer, state: state, clock: clock, zip: zip, staged: staged, automatic: box,
                   busy: busy, opened: opened, quits: quits, lines: lines, phases: phases, watching: watching)
    }

    /// Check Now with an offer, then the download: the rig ends `.ready`.
    private func ready(_ r: Rig) async {
        await r.controller.checkNow()
        await r.controller.download()
        #expect(r.phase == .ready(Self.offer(), r.staged))
    }

    // MARK: When a check runs (design 4.1 step 1)

    @Test func theScheduleLooksAfter30SecondsThenHourly() async throws {
        let r = try rig(FakeChecker([.answered(nil)]))
        let sleeps = Box<[Duration]>([])
        let schedule = Task {
            await r.controller.runSchedule(sleep: { duration in
                sleeps.value.append(duration)
                if sleeps.value.count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        await schedule.value
        #expect(sleeps.value == [.seconds(30), .seconds(3600), .seconds(3600)])
        // Two looks: the first was due (no check yet), the second an hour later was not.
        #expect(r.checker.calls.count == 1)
    }

    @Test func anAutomaticCheckIsDueAfter24Hours() async throws {
        let cases: [(lastCheck: TimeInterval?, calls: Int)] = [(nil, 1), (-86_399, 0), (-86_400, 1), (60, 1)]
        for (offset, calls) in cases {
            let now = Clock().now
            let r = try rig(FakeChecker([.answered(nil)])) { state in
                state.lastCheck = offset.map { now + $0 }
            }
            await r.controller.checkIfDue()
            #expect(r.checker.calls.count == calls, "lastCheck now + \(String(describing: offset))")
        }
    }

    @Test func theBoxOffMeansNoRequest() async throws {
        let r = try rig(FakeChecker([.answered(nil)]), automatic: false)
        await r.controller.checkIfDue()
        #expect(r.checker.calls.isEmpty)
        await r.controller.checkNow()
        #expect(r.checker.calls.count == 1)
    }

    /// Review Focus 2: an automatic check that gets no answer shows nothing, records nothing, and is due again.
    @Test func aFailedAutomaticCheckShowsNothingAndIsTriedNextHour() async throws {
        let before = Clock().now - 86_400
        let r = try rig(FakeChecker([.failed])) { $0.lastCheck = before }
        #expect(r.phase == .idle)
        await r.controller.checkIfDue()
        #expect(r.phase == .idle)
        #expect(r.phases.value == [.idle])
        #expect(r.state.load().lastCheck == before)
        #expect(r.lines.value.contains(UpdateLog.checkFailed))
        r.clock.advance(3_600)
        await r.controller.checkIfDue()
        #expect(r.checker.calls.count == 2)
    }

    /// The time of an answered check is kept in memory as well, so a state file that cannot be written still gives
    /// one automatic check a day, not one every hour.
    @Test func anAnsweredCheckIsRememberedWhenTheStateFileCantBeWritten() async throws {
        let r = try rig(FakeChecker([.answered(nil)]))
        // The support folder becomes a plain file, so the check's time cannot be saved.
        let support = r.state.paths.supportDir
        try FileManager.default.moveItem(at: support, to: support.appendingPathExtension("moved"))
        try Data("not a folder".utf8).write(to: support)
        await r.controller.checkIfDue()
        #expect(r.checker.calls.count == 1)
        #expect(r.lines.value.contains(UpdateLog.stateNotWritten))
        r.clock.advance(3_600)
        await r.controller.checkIfDue()
        r.clock.advance(86_400 - 3_600 - 1)
        await r.controller.checkIfDue()
        #expect(r.checker.calls.count == 1)
        r.clock.advance(1)
        await r.controller.checkIfDue()
        #expect(r.checker.calls.count == 2)
    }

    @Test func anAnsweredCheckRecordsItsTime() async throws {
        let r = try rig(FakeChecker([.answered(nil), .answered(Self.offer())]))
        await r.controller.checkNow()
        #expect(r.state.load().lastCheck == r.clock.now)
        r.clock.advance(60)
        await r.controller.checkNow()
        #expect(r.phase == .available(Self.offer()))
        #expect(r.state.load().lastCheck == r.clock.now)
    }

    @Test func checkNowIsNeverTwiceIn10Seconds() async throws {
        let r = try rig(FakeChecker([.answered(nil)]))
        await r.controller.checkNow()
        r.clock.advance(5)
        await r.controller.checkNow()
        r.clock.advance(5)
        await r.controller.checkNow()
        #expect(r.checker.calls.count == 2)
    }

    // MARK: What a check shows (design 1 and 4.1 step 5)

    @Test func checkNowWithNothingNewIsUpToDateUntilThePageIsLeft() async throws {
        let r = try rig(FakeChecker([.answered(nil), .answered(Self.offer())]))
        await r.controller.checkNow()
        #expect(r.phases.value == [.idle, .checking, .upToDate])
        r.controller.pageLeft()
        #expect(r.phase == .idle)
        r.clock.advance(10)
        await r.controller.checkNow()
        #expect(r.phase == .available(Self.offer()))
        r.controller.pageLeft()
        #expect(r.phase == .available(Self.offer()))
    }

    @Test func checkNowThatFailsSaysSo() async throws {
        let r = try rig(FakeChecker([.failed]))
        await r.controller.checkNow()
        #expect(r.phase == .failed(.couldntCheck, nil))
        #expect(r.state.load().lastCheck == nil)
    }

    @Test func anOfferIsAvailableAndOnTheMenu() async throws {
        let r = try rig(FakeChecker([.answered(Self.offer()), .answered(nil)]))
        #expect(r.controller.menuOffer == nil)
        await r.controller.checkNow()
        #expect(r.phase == .available(Self.offer()))
        #expect(r.controller.menuOffer == Self.offered)
        r.clock.advance(10)
        await r.controller.checkNow()
        #expect(r.phase == .upToDate)
        #expect(r.controller.menuOffer == nil)
    }

    @Test func theMarkIsPassedToTheCheck() async throws {
        let r = try rig(FakeChecker([.answered(nil)])) { $0.highestVerified = UpdateVersion(1, 2, 0) }
        await r.controller.checkNow()
        #expect(r.checker.calls == [FakeChecker.Call(running: Self.running, highestVerified: UpdateVersion(1, 2, 0))])
    }

    /// Review Focus 1: a copy that cannot update itself never downloads; Download opens the release page instead.
    @Test func anOfferThisCopyCantInstallOpensThePage() async throws {
        let r = try rig(installer: FakeInstaller(feasibility: [.moveToApplications]))
        await r.controller.checkNow()
        #expect(r.phase == .cannotUpdateHere(Self.offer(), .moveToApplications))
        #expect(r.controller.menuOffer == Self.offered)
        await r.controller.download()
        #expect(r.opened.value == [URL(string: "https://github.com/shariqh/macmosh/releases/tag/v1.1.0")!])
        #expect(r.downloader.calls == 0)
        #expect(r.stager.zips.isEmpty)
        #expect(r.phase == .cannotUpdateHere(Self.offer(), .moveToApplications))
        #expect(r.lines.value.contains(UpdateLog.cannotUpdateHere(.moveToApplications)))
    }

    // MARK: Download and stage (design 4.2 and 4.3)

    @Test func downloadThenReadyMarksTheVersionVerified() async throws {
        let r = try rig(progress: [0.5])
        await ready(r)
        #expect(r.downloadingPhases == [.downloading(Self.offer(), fraction: 0), .downloading(Self.offer(), fraction: 0.5),
                                        .downloading(Self.offer(), fraction: 1)])
        #expect(r.phases.value.last == .ready(Self.offer(), r.staged))
        #expect(r.stager.zips == [r.zip])
        #expect(r.state.load().highestVerified == Self.offered)
    }

    @Test func theMarkIsNeverLowered() async throws {
        let r = try rig { $0.highestVerified = UpdateVersion(1, 2, 0) }
        await ready(r)
        #expect(r.state.load().highestVerified == UpdateVersion(1, 2, 0))
    }

    @Test(arguments: [UpdateFailure.downloadStopped, .mismatch, .notSigned, .gatekeeper])
    func eachFailureShowsItsLineAndKeepsTheOffer(_ f: UpdateFailure) async throws {
        let byDownloader = f == .downloadStopped || f == .mismatch
        let r = try rig(download: byDownloader ? f : nil, stage: byDownloader ? nil : f)
        await r.controller.checkNow()
        await r.controller.download()
        #expect(r.phase == .failed(f, Self.offer()))
        #expect(r.controller.menuOffer == Self.offered)
        #expect(r.stager.zips.count == (byDownloader ? 0 : 1))
        #expect(r.state.load().highestVerified == nil)
        #expect(!r.phases.value.contains { if case .ready = $0 { true } else { false } })
        await r.controller.download()
        #expect(r.downloader.calls == 2)
        #expect(r.phase == .failed(f, Self.offer()))
    }

    @Test(.timeLimit(.minutes(1))) func cancelGoesBackToAvailable() async throws {
        let gate = Gate()
        let r = try rig(progress: [0.2], downloadGate: gate)
        await r.controller.checkNow()
        let download = Task { await r.controller.download() }
        #expect(await gate.reached())
        r.controller.cancelDownload()
        await gate.open()
        await download.value
        #expect(r.phase == .available(Self.offer()))
        #expect(r.stager.zips.isEmpty)
        #expect(r.stager.discarded.isEmpty)
        #expect(r.state.load().highestVerified == nil)
        // Nothing is left running: the next Download starts a new one.
        await r.controller.download()
        #expect(r.downloader.calls == 2)
        #expect(r.phase == .ready(Self.offer(), r.staged))
    }

    /// Cancelling the task that called `download()` stops the download as Cancel does: the downloader sees the cancel,
    /// nothing is staged, and the phase goes back to the offer.
    @Test(.timeLimit(.minutes(1))) func cancellingTheCallerStopsTheDownload() async throws {
        let gate = Gate()
        let r = try rig(progress: [0.2], downloadGate: gate)
        await r.controller.checkNow()
        let download = Task { await r.controller.download() }
        #expect(await gate.reached())
        download.cancel()
        await gate.open()
        await download.value
        #expect(r.phase == .available(Self.offer()))
        #expect(r.stager.zips.isEmpty)
        #expect(r.state.load().highestVerified == nil)
        // Nothing is left running: the next Download starts a new one.
        await r.controller.download()
        #expect(r.downloader.calls == 2)
        #expect(r.phase == .ready(Self.offer(), r.staged))
    }

    /// A cancel that lands while the stager runs: whatever the stager answers (its `ditto` stopped, or its last
    /// step done), the phase goes back to the offer, never a red line, and never stays on the bar.
    @Test(.timeLimit(.minutes(1)), arguments: [nil, UpdateFailure.mismatch])
    func aCancelWhileStagingGoesBackToAvailable(_ stage: UpdateFailure?) async throws {
        let gate = Gate()
        let r = try rig(stage: stage, stageGate: gate)
        await r.controller.checkNow()
        let download = Task { await r.controller.download() }
        #expect(await gate.reached())
        // The bar reaches 1 once the main actor has read the stager's start.
        for _ in 0..<500 where r.phase != .downloading(Self.offer(), fraction: 1) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(r.phase == .downloading(Self.offer(), fraction: 1))
        r.controller.cancelDownload()
        await gate.open()
        await download.value
        #expect(r.phase == .available(Self.offer()))
        #expect(r.state.load().highestVerified == nil)
    }

    /// A cancel that lands after the stager made its copy removes that copy at once, rather than leaving it for a
    /// start-up clean-up more than an hour later. A stager that failed has removed its own folder already.
    @Test(.timeLimit(.minutes(1)), arguments: [nil, UpdateFailure.mismatch])
    func aCancelAfterStagingDiscardsTheStagedCopy(_ stage: UpdateFailure?) async throws {
        let gate = Gate()
        let r = try rig(stage: stage, stageGate: gate)
        await r.controller.checkNow()
        let download = Task { await r.controller.download() }
        #expect(await gate.reached())
        r.controller.cancelDownload()
        await gate.open()
        await download.value
        #expect(r.phase == .available(Self.offer()))
        #expect(r.stager.discarded == (stage == nil ? [r.staged] : []))
    }

    @Test(.timeLimit(.minutes(1))) func checksAndDownloadsNeverOverlap() async throws {
        // A download held: no check of either kind starts, and no second download.
        let held = Gate()
        let r = try rig(downloadGate: held)
        await r.controller.checkNow()
        let download = Task { await r.controller.download() }
        #expect(await held.reached())
        r.clock.advance(86_400)
        await r.controller.checkNow()
        await r.controller.checkIfDue()
        await r.controller.download()
        #expect(r.checker.calls.count == 1)
        #expect(r.downloader.calls == 1)
        await held.open()
        await download.value
        #expect(r.phase == .ready(Self.offer(), r.staged))
        // Ready, and later installing: still no check.
        r.clock.advance(86_400)
        await r.controller.checkNow()
        await r.controller.checkIfDue()
        #expect(r.checker.calls.count == 1)

        // A check held (automatic, so the offer stays on screen): no second automatic check, and a Download clicked
        // meanwhile starts nothing beside it (the tests below say what it does once the check ends).
        let checking = Gate()
        let s = try rig(FakeChecker([.answered(Self.offer())], gate: checking, gatedCall: 2))
        await s.controller.checkNow()
        s.clock.advance(86_400)
        let check = Task { await s.controller.checkIfDue() }
        #expect(await checking.reached())
        #expect(s.phase == .available(Self.offer()))
        await s.controller.checkIfDue()
        let click = Task { await s.controller.download() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(s.downloader.calls == 0)
        #expect(s.checker.calls.count == 2)
        await checking.open()
        await check.value
        await click.value
        #expect(s.downloader.calls == 1)
    }

    // MARK: A click during an automatic check (final review F2)

    /// Check Now while an automatic check runs makes that check its own: Checking at once, no second request, and the
    /// answer shown as Check Now's, a failure included. The 10-second gap counts from this click.
    @Test(.timeLimit(.minutes(1)), arguments: [(UpdateCheckOutcome.answered(nil), UpdatePhase.upToDate),
                                                (.failed, .failed(.couldntCheck, nil))])
    func checkNowDuringAnAutomaticCheckIsAnsweredByIt(_ outcome: UpdateCheckOutcome, _ shown: UpdatePhase)
        async throws {
        let gate = Gate()
        let r = try rig(FakeChecker([outcome], gate: gate))
        let automatic = Task { await r.controller.checkIfDue() }
        #expect(await gate.reached())
        #expect(r.phase == .idle)
        let click = Task { await r.controller.checkNow() }
        for _ in 0..<500 where r.phase != .checking {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(r.phase == .checking)
        await gate.open()
        await automatic.value
        await click.value
        #expect(r.checker.calls.count == 1)
        #expect(r.phase == shown)
        #expect(r.phases.value == [.idle, .checking, shown])
        r.clock.advance(5)
        await r.controller.checkNow()
        #expect(r.checker.calls.count == 1)
        r.clock.advance(5)
        await r.controller.checkNow()
        #expect(r.checker.calls.count == 2)
    }

    /// Download while an automatic check runs waits for it; the check answers the same offer, so the download starts.
    @Test(.timeLimit(.minutes(1))) func downloadDuringAnAutomaticCheckStartsWhenTheOfferStands() async throws {
        let gate = Gate()
        let r = try rig(FakeChecker([.answered(Self.offer())], gate: gate, gatedCall: 2))
        await r.controller.checkNow()
        r.clock.advance(86_400)
        let automatic = Task { await r.controller.checkIfDue() }
        #expect(await gate.reached())
        let click = Task { await r.controller.download() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(r.downloader.calls == 0)
        await gate.open()
        await automatic.value
        await click.value
        #expect(r.checker.calls.count == 2)
        #expect(r.downloader.calls == 1)
        #expect(r.phase == .ready(Self.offer(), r.staged))
    }

    /// Download while an automatic check runs that finds no offer any more: nothing is downloaded or opened.
    @Test(.timeLimit(.minutes(1))) func downloadDuringAnAutomaticCheckThatFindsNoOfferDoesNothing() async throws {
        let gate = Gate()
        let r = try rig(FakeChecker([.answered(Self.offer()), .answered(nil)], gate: gate, gatedCall: 2))
        await r.controller.checkNow()
        r.clock.advance(86_400)
        let automatic = Task { await r.controller.checkIfDue() }
        #expect(await gate.reached())
        let click = Task { await r.controller.download() }
        try await Task.sleep(for: .milliseconds(100))
        await gate.open()
        await automatic.value
        await click.value
        #expect(r.checker.calls.count == 2)
        #expect(r.downloader.calls == 0)
        #expect(r.opened.value.isEmpty)
        #expect(r.phase == .idle)
    }

    // MARK: Install (design 4.4)

    /// Review Focus 4: Install and Restart waits for the window's own action to end.
    @Test func installIsRefusedWhileAWindowActionRuns() async throws {
        let r = try rig()
        await ready(r)
        r.busy.value = true
        await r.controller.install()
        #expect(r.installer.installs.isEmpty)
        #expect(r.phase == .ready(Self.offer(), r.staged))
        #expect(r.quits.value == 0)
        r.busy.value = false
        await r.controller.install()
        #expect(r.installer.installs.count == 1)
    }

    @Test func installChecksFeasibilityAndTheVersionAgain() async throws {
        // Feasible at the check and the download, not any more at the click.
        let r = try rig(installer: FakeInstaller(feasibility: [nil, nil, .cannotReplace]))
        await ready(r)
        await r.controller.install()
        #expect(r.phase == .cannotUpdateHere(Self.offer(), .cannotReplace))
        #expect(r.installer.installs.isEmpty)
        #expect(r.quits.value == 0)

        // The running version is already the offered one.
        let s = try rig(running: Self.offered)
        await ready(s)
        await s.controller.install()
        #expect(s.phase == .idle)
        #expect(s.installer.installs.isEmpty)
        #expect(s.quits.value == 0)
    }

    @Test func aGoodInstallQuits() async throws {
        let r = try rig()
        await ready(r)
        await r.controller.install()
        #expect(r.phases.value.contains(.installing(Self.offer())))
        #expect(r.installer.installs == [FakeInstaller.Install(staged: r.staged, from: Self.running, to: Self.offered,
                                                               onMainThread: false)])
        #expect(r.quits.value == 1)
    }

    @Test func aFailedInstallSaysSoAndKeepsRunning() async throws {
        let r = try rig(installer: FakeInstaller(result: .failed))
        await ready(r)
        await r.controller.install()
        #expect(r.phases.value.contains(.installing(Self.offer())))
        #expect(r.phase == .failed(.swapFailed, Self.offer()))
        #expect(r.quits.value == 0)
        #expect(r.controller.menuOffer == Self.offered)
    }

    /// A failed install leaves the old app installed, so the staged folder holds only the new copy, which goes.
    @Test func aFailedInstallDiscardsTheStagedCopy() async throws {
        let r = try rig(installer: FakeInstaller(result: .failed))
        await ready(r)
        #expect(r.stager.discarded.isEmpty)
        await r.controller.install()
        #expect(r.phase == .failed(.swapFailed, Self.offer()))
        #expect(r.stager.discarded == [r.staged])
    }

    /// The install, whose first step checks the staged copy's signature again, runs on a thread of its own, not one of
    /// Swift's shared threads (#451).
    @Test func installRunsOnAThreadOfItsOwn() async throws {
        let r = try rig()
        await ready(r)
        await r.controller.install()
        #expect(r.installer.installs.count == 1)
        #expect(r.installer.installedOn == ["MacMoshKit.awaitOnOwnThread"])
    }

    /// Removing a staged copy, the size of the app, runs on a thread of its own too (#451).
    @Test func aDiscardRunsOnAThreadOfItsOwn() async throws {
        let r = try rig(installer: FakeInstaller(result: .failed))
        await ready(r)
        await r.controller.install()
        #expect(r.stager.discarded == [r.staged])
        #expect(r.stager.discardedOn == ["MacMoshKit.awaitOnOwnThread"])
    }

    /// After a good install the staged folder holds the old app, the way back (design 4.4 step 5 and 4.5), so it stays.
    @Test func aGoodInstallKeepsTheStagedFolder() async throws {
        let r = try rig()
        await ready(r)
        await r.controller.install()
        #expect(r.quits.value == 1)
        #expect(r.stager.discarded.isEmpty)
    }

    /// Review Focus 5: the old version, reopened by the waiter, says so until the next check.
    @Test func aVersionThatWasntInstalledIsShownUntilTheNextCheck() async throws {
        let r = try rig(FakeChecker([.answered(nil)]), startup: .showNotInstalled(Self.offered))
        #expect(r.phase == .failed(.notInstalled(Self.offered), nil))
        #expect(r.controller.menuOffer == nil)
        await r.controller.checkNow()
        #expect(r.phase == .upToDate)
    }

    @Test func releaseNotesOpenTheReleasePageOnlyWhenTheFeedNamedIt() async throws {
        var plain = Self.offer()
        plain.showsReleaseNotes = false
        let r = try rig(FakeChecker([.answered(Self.offer()), .answered(plain)]))
        r.controller.openReleaseNotes()
        #expect(r.opened.value.isEmpty)
        await r.controller.checkNow()
        r.controller.openReleaseNotes()
        #expect(r.opened.value == [Self.offer().releasePage])
        r.clock.advance(10)
        await r.controller.checkNow()
        r.controller.openReleaseNotes()
        #expect(r.opened.value.count == 1)
    }

    // MARK: Progress, the log and the real parts

    @Test func progressIsPublishedInSteps() async throws {
        let r = try rig(progress: (1...1000).map { Double($0) / 1000 })
        await ready(r)
        let fractions = r.downloadingPhases.compactMap { phase -> Double? in
            if case .downloading(_, let f) = phase { f } else { nil }
        }
        #expect(fractions.count <= 101)
        #expect(fractions.count >= 50)
        #expect(fractions.first == 0)
        #expect(fractions.last == 1)
        #expect(fractions == fractions.sorted())
    }

    @Test func theLogHoldsNoAddressDigestOrPath() async throws {
        let r = try rig(FakeChecker([.failed, .answered(Self.offer())]),
                        installer: FakeInstaller(feasibility: [.fromSource, nil]))
        await r.controller.checkIfDue()
        await r.controller.checkNow()
        await r.controller.download()
        await r.controller.install()
        #expect(r.quits.value == 1)
        #expect(r.lines.value == [UpdateLog.checkStarted(manual: false), UpdateLog.checkFailed,
                                  UpdateLog.checkStarted(manual: true), UpdateLog.answered(Self.offered),
                                  UpdateLog.cannotUpdateHere(.fromSource)])
        for line in r.lines.value {
            #expect(!line.contains("/") && !line.contains("sha256") && !line.lowercased().contains("github"), "\(line)")
        }
    }

    @Test func aStateFileThatCantBeWrittenIsLoggedAndThePhasesStay() async throws {
        let r = try rig(progress: [0.5])
        // The support folder becomes a plain file, so neither the check's time nor the mark can be saved.
        let support = r.state.paths.supportDir
        try FileManager.default.moveItem(at: support, to: support.appendingPathExtension("moved"))
        try Data("not a folder".utf8).write(to: support)
        let notWritten = { r.lines.value.filter { $0 == UpdateLog.stateNotWritten }.count }

        await r.controller.checkNow()
        #expect(r.phase == .available(Self.offer()))
        #expect(notWritten() == 1)

        await r.controller.download()
        #expect(r.phase == .ready(Self.offer(), r.staged))
        #expect(notWritten() == 2)
    }

    @Test func theStandardPartsMakeNothing() throws {
        let paths = try temporaryPaths()
        let applications = try temporaryFolder().appendingPathComponent("Applications", isDirectory: true)
        let parts = UpdateParts.standard(installedApp: applications.appendingPathComponent("MacMosh.app"),
                                         runningVersion: Self.running, bundleID: "com.example.macmosh", paths: paths,
                                         automatic: { true }, windowBusy: { false }, open: { _ in }, quit: {})
        #expect(!FileManager.default.fileExists(atPath: paths.supportDir.path))
        #expect(!FileManager.default.fileExists(atPath: applications.path))
        #expect(parts.runningVersion == Self.running)
        // The app unwraps this when it makes the real parts (Task 20).
        #expect(UpdateVersion(MacMoshInfo.version) != nil)
    }
}
