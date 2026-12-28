import Foundation
import Testing
@testable import MacMoshKit

/// A count kept behind a lock, for a closure the refresher calls off the main actor.
private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var count: Int { lock.withLock { n } }
}

/// Collects what `save` was given. The closure is `@Sendable`, so the list sits behind a lock.
private final class Saved: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []

    func add(_ id: String) { lock.lock(); ids.append(id); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return ids }
}

@MainActor @Suite struct MenuRefresherTests {
    @Test func refreshBuildsTheMenuFromWhatWasGathered() async {
        let r = MenuRefresher(load: { [.sample(id: "mbp", name: "MacBook Pro")] },
                              gather: { list in list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) } },
                              save: { _ in })
        await r.refresh()
        #expect(r.menu.symbol == "checkmark.circle")
        #expect(headlines(r.menu).first == "MacBook Pro · Ready")
    }

    @Test func theMenuStartsAsStillLoading() {
        let r = MenuRefresher(load: { [] }, gather: { _ in [] }, save: { _ in })
        #expect(r.menu.symbol == "ellipsis.circle")
        #expect(r.menu.items == [MenuItem(title: "Checking…", action: .none, indent: 0, isSeparator: false)])
    }

    @Test func aDamagedListShowsAPlainMessageNotACrash() async {
        let r = MenuRefresher(load: { throw StoreError.unreadable("workhorses.json: not JSON") },
                              gather: { _ in Issue.record("gather must not run"); return [] },
                              save: { _ in Issue.record("save must not run") })
        await r.refresh()
        #expect(r.menu.symbol == "exclamationmark.triangle")
        #expect(r.menu.items == [MenuItem(title: "Can't read MacMosh's saved settings: workhorses.json: not JSON",
                                          action: .none, indent: 0, isSeparator: false)])
    }

    @Test func refreshSavesOnlyCheckedResults() async {
        let saved = Saved()
        let r = MenuRefresher(
            load: { [.sample(id: "a", name: "A"), .sample(id: "b", name: "B")] },
            gather: { list in
                let first: Gathered = .checked(.sampleReady(id: list[0].id, name: list[0].name))
                let second: Gathered = .stillChecking(list[1])
                return [first, second]
            },
            save: { saved.add($0.workhorse.id) })
        await r.refresh()
        #expect(saved.all == ["a"])
        #expect(headlines(r.menu).contains("B · Still checking…"))
    }

    /// A check's result is saved on a thread of its own, not one of Swift's shared threads: in the app the save is
    /// `absorb`, which waits on the store's lock while `macmosh set` or another writer holds it (issue #459).
    @Test func aCheckIsSavedOffSwiftsSharedThreads() async throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "attic", name: "Attic")])
        let learned = Workhorse.sample(id: "attic", name: "Attic", osVersion: "26.1")
        let savedOn = Box<[String?]>([])
        let r = MenuRefresher(load: { try store.load() },
                              gather: { _ in [.checked(.sample(.ready(signIns: true), workhorse: learned,
                                                                status: .sampleWithDesk))] },
                              save: { result in
                                  savedOn.value.append(Thread.current.name)
                                  try? store.absorb(result)
                              }, log: { _ in })
        await r.refresh()
        #expect(try store.load().first?.osVersion == "26.1")
        #expect(savedOn.value == ["MacMoshKit.awaitOnOwnThread"])
    }

    /// Counts gathers, how many run at once, and holds the first one open until released.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0, running = 0, mostAtOnce = 0, open = false
        var total: Int { lock.withLock { calls } }
        var peak: Int { lock.withLock { mostAtOnce } }
        var started: Bool { lock.withLock { calls > 0 } }
        func release() { lock.withLock { open = true } }
        func enter() -> Bool {
            lock.withLock {
                calls += 1; running += 1; mostAtOnce = max(mostAtOnce, running)
                return calls == 1
            }
        }
        func leave() { lock.withLock { running -= 1 } }
        func isOpen() -> Bool { lock.withLock { open } }
    }

    private func heldRefresher(_ gate: Gate) -> MenuRefresher {
        MenuRefresher(load: { [.sample()] },
                      gather: { list in
                          let first = gate.enter()
                          defer { gate.leave() }
                          while first && !gate.isOpen() { try? await Task.sleep(for: .milliseconds(10)) }
                          return list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) }
                      },
                      save: { _ in })
    }

    @Test(.timeLimit(.minutes(1))) func aRefreshWhileOneIsRunningRunsOnceMoreAfterIt() async {
        let gate = Gate()
        let r = heldRefresher(gate)
        async let first: Void = r.refresh()
        while !gate.started { try? await Task.sleep(for: .milliseconds(10)) }   // the first is now gathering
        await r.refresh()   // returns at once, and is remembered
        #expect(r.menu.symbol == "ellipsis.circle")
        gate.release()
        await first
        #expect(gate.total == 2)
        #expect(gate.peak == 1)
        #expect(r.menu.symbol == "checkmark.circle")
    }

    @Test(.timeLimit(.minutes(1))) func aRefreshAskedForDuringOneRunsOnceAfterIt() async {
        let gate = Gate()
        let r = heldRefresher(gate)
        async let first: Void = r.refresh()
        while !gate.started { try? await Task.sleep(for: .milliseconds(10)) }
        await r.refresh()
        await r.refresh()   // two asked for during one: still only one more
        gate.release()
        await first
        #expect(gate.total == 2)
        #expect(gate.peak == 1)
        await r.refresh()   // nothing is left over: a later one runs once, and only once
        #expect(gate.total == 3)
    }

    // MARK: background checks (Task 27)

    /// Counts refreshes and says which of them find a workhorse that can't be reached.
    private final class Misses: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private let pattern: [Bool]
        init(_ pattern: [Bool]) { self.pattern = pattern }
        func next() -> Bool {
            lock.withLock {
                defer { count += 1 }
                return count < pattern.count ? pattern[count] : false
            }
        }
        /// How many checks have run.
        var checks: Int { lock.withLock { count } }
    }

    /// Collects the waits a stand-in sleep was asked for, and ends the loop after `limit` of them.
    private final class Waits: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [Duration] = []
        let limit: Int
        init(limit: Int) { self.limit = limit }
        var all: [Duration] { lock.withLock { seen } }
        func record(_ wait: Duration) {
            let enough = lock.withLock { () -> Bool in
                seen.append(wait)
                return seen.count >= limit
            }
            // This runs inside the loop's own task, so this stops the loop.
            if enough { withUnsafeCurrentTask { $0?.cancel() } }
        }
    }

    /// `pattern` says which checks, in order, find the workhorse out of reach. `pauses` collects the
    /// waits before a second look; nothing really waits.
    private func refresher(missing pattern: [Bool], misses: Misses? = nil, pauses: Waits? = nil) -> MenuRefresher {
        let misses = misses ?? Misses(pattern)
        return MenuRefresher(
            load: { [.sample(id: "mbp", name: "MacBook Pro")] },
            gather: { list in
                let missed = misses.next()
                return list.map { w in
                    missed ? .checked(.sample(.cantReach(.nothingAnswers), workhorse: w))
                           : .checked(.sampleReady(id: w.id, name: w.name))
                }
            },
            save: { _ in },
            pause: { pauses?.record($0) })
    }

    @Test(.timeLimit(.minutes(1))) func theBackgroundLoopWaitsLongerAfterMisses() async {
        let waits = Waits(limit: 5)
        // The first miss is looked at twice before it counts, so it takes two entries here.
        let r = refresher(missing: [true, true, true, true, true, false])
        let task = Task { await r.runInBackground(sleep: { waits.record($0) }) }
        await task.value
        // Four refreshes in a row that miss: the wait grows to the cap. One that doesn't: back to 30.
        #expect(waits.all == [.seconds(30), .seconds(60), .seconds(120), .seconds(300), .seconds(30)])
    }

    // MARK: a second look before "Can't reach it" (issue #83)

    @Test func aFirstMissIsLookedAtAgainBeforeTheMenuSaysSo() async {
        // A Mac that has just woken has no network for a moment: the first check fails, the next works.
        let misses = Misses([true, false])
        let pauses = Waits(limit: .max)
        let r = refresher(missing: [], misses: misses, pauses: pauses)
        await r.refresh()
        #expect(r.menu.symbol == "checkmark.circle")
        #expect(misses.checks == 2)
        #expect(pauses.all == [.seconds(5)])
    }

    @Test func aMissThatIsStillThereAtTheSecondLookIsShown() async {
        let misses = Misses([true, true, true])
        let pauses = Waits(limit: .max)
        let r = refresher(missing: [], misses: misses, pauses: pauses)
        await r.refresh()
        #expect(r.menu.symbol == "wifi.slash")
        #expect(misses.checks == 2)
        // Once the menu says so, a check that misses again is not doubled.
        await r.refresh()
        #expect(r.menu.symbol == "wifi.slash")
        #expect(misses.checks == 3)
        #expect(pauses.all == [.seconds(5)])
    }

    /// With no `pause` given, the refresher's own wait runs: the real five seconds (issue #180).
    @Test(.timeLimit(.minutes(1))) func aFirstMissWaitsTheRealSecondLookWhenNoPauseIsGiven() async {
        let misses = Misses([true, false])
        let r = MenuRefresher(
            load: { [.sample(id: "mbp", name: "MacBook Pro")] },
            gather: { list in
                let missed = misses.next()
                return list.map { w in
                    missed ? .checked(.sample(.cantReach(.nothingAnswers), workhorse: w))
                           : .checked(.sampleReady(id: w.id, name: w.name))
                }
            },
            save: { _ in })
        let clock = ContinuousClock()
        let start = clock.now
        await r.refresh()
        let elapsed = clock.now - start
        #expect(misses.checks == 2)
        #expect(r.menu.symbol == "checkmark.circle")
        #expect(elapsed >= MenuRefresher.secondLook)
    }

    /// A `pause` that is given is used instead of the real wait. The refresher keeps one wait, the given one or
    /// `Task.sleep`, so it cannot run both; the time taken is not checked here, because the macOS 26 CI machine
    /// stalls the whole test run for about five seconds at times.
    @Test func aGivenPauseIsUsedInsteadOfTheRealWait() async {
        let pauses = Waits(limit: .max)
        let r = refresher(missing: [], misses: Misses([true, false]), pauses: pauses)
        await r.refresh()
        #expect(pauses.all == [.seconds(5)])
    }

    @Test func aCheckThatReachesEveryWorkhorseIsNotRepeated() async {
        let misses = Misses([false])
        let pauses = Waits(limit: .max)
        let r = refresher(missing: [], misses: misses, pauses: pauses)
        await r.refresh()
        #expect(r.menu.symbol == "checkmark.circle")
        #expect(misses.checks == 1)
        #expect(pauses.all.isEmpty)
    }

    @Test func afterAGoodCheckTheNextMissGetsItsSecondLookAgain() async {
        let misses = Misses([true, true, false, true, false])
        let pauses = Waits(limit: .max)
        let r = refresher(missing: [], misses: misses, pauses: pauses)
        await r.refresh()   // misses twice: shown
        await r.refresh()   // reaches it
        await r.refresh()   // misses once, then reaches it: never shown
        #expect(r.menu.symbol == "checkmark.circle")
        #expect(misses.checks == 5)
        #expect(pauses.all == [.seconds(5), .seconds(5)])
    }

    // MARK: each remote Mac has its own misses (issue #299)

    /// Says, gather by gather, which workhorses are out of reach; after the last step, the last again.
    private final class MissingByGather: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: [Set<String>]
        init(_ steps: [Set<String>]) { self.steps = steps }
        func next() -> Set<String> { lock.withLock { steps.count > 1 ? steps.removeFirst() : steps.first ?? [] } }
    }

    /// Attic and Den; `steps` says which of them each gather, in order, finds out of reach.
    private func twoMacs(_ steps: [Set<String>], pauses: Waits? = nil) -> MenuRefresher {
        let script = MissingByGather(steps)
        return MenuRefresher(
            load: { [.sample(id: "attic", name: "Attic"), .sample(id: "den", name: "Den")] },
            gather: { list in
                let missing = script.next()
                return list.map { w in
                    missing.contains(w.id) ? .checked(.sample(.cantReach(.noNetwork), workhorse: w))
                                           : .checked(.sampleReady(id: w.id, name: w.name))
                }
            },
            save: { _ in },
            pause: { pauses?.record($0) })
    }

    @Test func aMacThatIsAlwaysOffLeavesTheOthersTheirSecondLook() async {
        let pauses = Waits(limit: .max)
        let r = twoMacs([["den"], ["den"],              // Den is off: its first miss gets its second look
                         ["attic", "den"], ["den"]],    // Attic misses once, as after a wake, then answers
                        pauses: pauses)
        await r.refresh()
        await r.refresh()
        #expect(r.latest["attic"]?.state == .ready(signIns: true))
        #expect(pauses.all == [.seconds(5), .seconds(5)])
    }

    @Test(.timeLimit(.minutes(1))) func aMacThatHasJustStoppedAnsweringIsCheckedAgainSoon() async {
        let waits = Waits(limit: 6)
        // Den is off from the start. Attic stops answering in the fifth round; each first miss takes two gathers.
        let r = twoMacs([["den"], ["den"], ["den"], ["den"], ["den"],
                         ["attic", "den"], ["attic", "den"], ["attic", "den"]])
        let task = Task { await r.runInBackground(sleep: { waits.record($0) }) }
        await task.value
        // Den alone: the wait grows to the cap. Attic's first miss starts the waits again, as it would on its own.
        #expect(waits.all == [.seconds(30), .seconds(60), .seconds(120), .seconds(300), .seconds(30), .seconds(60)])
    }

    @Test(.timeLimit(.minutes(1))) func theBackgroundLoopStopsWhenCancelled() async {
        let r = refresher(missing: [])
        let task = Task { await r.runInBackground(sleep: { _ in try? await Task.sleep(for: .seconds(3600)) }) }
        while r.menu.symbol == "ellipsis.circle" { try? await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        await task.value   // returns; it would hang here if the loop ignored the cancel
        #expect(r.menu.symbol == "checkmark.circle")
    }

    /// Look step 7 (issue 200): a state line only shows its Mac's page, so it keeps the notice (the page shows it)
    /// and starts no check of its own (a window that opens asks for one).
    @Test func showingAPageKeepsTheNoticeAndChecksNothing() async {
        let gathered = Count()
        let r = MenuRefresher(
            load: { [.sample(id: "mbp", name: "MacBook Pro")] },
            gather: { list in
                gathered.add()
                return list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) }
            },
            save: { _ in },
            pause: { _ in })
        let fake = FakeRunner { argv in argv.contains("screen") ? FakeRunner.failed(1, stderr: "no screen sharing\n") : FakeRunner.ok() }
        let actions = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                       tabs: RecordingTabs(), runner: fake, records: scratchTabRecords())
        await r.perform(.line("Share screen", .run(["screen", "mbp"])), using: actions)
        let checks = gathered.count
        #expect(checks > 0)
        await r.perform(.showPage(workhorse: "mbp"), title: "Ready", from: .line, using: actions)
        #expect(r.notice == "no screen sharing" && gathered.count == checks)
    }

    @Test func anActionsSentenceShowsUntilTheNextAction() async {
        let r = refresher(missing: [])
        let fake = FakeRunner { argv in argv.contains("screen") ? FakeRunner.failed(1, stderr: "no screen sharing\n") : FakeRunner.ok() }
        let actions = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                       tabs: RecordingTabs(), runner: fake, records: scratchTabRecords())
        #expect(r.notice == nil)
        await r.perform(.line("Share screen", .run(["screen", "mbp"])), using: actions)
        #expect(r.notice == "no screen sharing")
        #expect(r.menu.symbol == "checkmark.circle")   // the check after the action ran
        await r.perform(.line("Check now", .refresh), using: actions)
        #expect(r.notice == nil)
    }

    /// Issue #293: a failed Share screen's notice can show on another Mac's page or in the menu, so it starts with the
    /// name of the remote Mac it is about. Other actions keep their notice as it is.
    @Test func aFailedShareScreenNamesItsRemoteMac() async {
        let r = MenuRefresher(
            load: { [.sample(id: "attic", name: "Attic")] },
            gather: { list in list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) } },
            save: { _ in },
            pause: { _ in })
        await r.refresh()
        let fake = FakeRunner { _ in FakeRunner.failed(1, stderr: "Tailscale is off on this Mac.\n") }
        let actions = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                       tabs: RecordingTabs(), runner: fake, records: scratchTabRecords())
        await r.perform(.line("Share screen", .run(["screen", "attic"])), using: actions)
        #expect(r.notice == "Attic · Tailscale is off on this Mac.")
        await r.perform(.line("New window", .run(["desk", "window", "attic", "website"])), using: actions)
        #expect(r.notice == "Tailscale is off on this Mac.")
        // A remote Mac the app has no check for keeps the sentence alone.
        await r.perform(.line("Share screen", .run(["screen", "loft"])), using: actions)
        #expect(r.notice == "Tailscale is off on this Mac.")
    }

    // MARK: the wait after a login (issue #88)

    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private static func found(_ state: WorkhorseState, id: String = "mbp", agent: Bool = true,
                              at offset: TimeInterval) -> Gathered {
        var status = HostStatus.sampleReady
        status.agentInstalled = agent
        status.serverUp = state != .notSetUp(.deskServerDown)
        return .checked(.sample(state, workhorse: .sample(id: id, name: "MacBook Pro"), status: status,
                                checkedAt: t0.addingTimeInterval(offset)))
    }

    private static func down(id: String = "mbp", agent: Bool = true, at offset: TimeInterval) -> Gathered {
        found(.notSetUp(.deskServerDown), id: id, agent: agent, at: offset)
    }

    /// Gives one scripted answer per refresh.
    private final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: [[Gathered]]
        init(_ steps: [[Gathered]]) { self.steps = steps }
        func next() -> [Gathered] { lock.withLock { steps.isEmpty ? [] : steps.removeFirst() } }
    }

    private func scripted(_ steps: [Gathered]) -> MenuRefresher {
        let script = Script(steps.map { [$0] })
        return MenuRefresher(load: { [.sample(id: "mbp", name: "MacBook Pro")] },
                             gather: { _ in script.next() }, save: { _ in })
    }

    // MARK: clearing old tab records (issue #120)

    private static let liveLabel = "aaaaaaaaaaaaaaaa", deadLabel = "bbbbbbbbbbbbbbbb"
    private static let otherLabel = "cccccccccccccccc", newLabel = "dddddddddddddddd"

    /// A Ready report from `id` whose desk has a view line for each label.
    private static func report(_ labels: [String], id: String = "mbp") -> Gathered {
        var status = HostStatus.sampleWithDesk
        status.desks[0].views = labels.enumerated().map {
            HostStatus.View(name: "website+\($0.offset)", windowId: "@\($0.offset)", tabs: 1, label: $0.element)
        }
        return .checked(.sample(.ready(signIns: true), workhorse: .sample(id: id, name: "MacBook Pro"), status: status))
    }

    /// Records of `mbp` (one live and seen, one dead, one live and new) and one dead record of `attic`.
    private func storeWithRecords() throws -> TabRecordStore {
        let store = scratchTabRecords(running: [1: 10, 3: 30, 4: 40])
        try store.write(sampleTabRecord(label: Self.liveLabel, workhorse: "mbp", pid: 1, started: 10,
                                        openedAt: Self.t0.addingTimeInterval(-3600)))
        try store.write(sampleTabRecord(label: Self.deadLabel, workhorse: "mbp", pid: 2, started: 20,
                                        openedAt: Self.t0.addingTimeInterval(-3600)))
        try store.write(sampleTabRecord(label: Self.newLabel, workhorse: "mbp", pid: 4, started: 40, openedAt: Self.t0))
        try store.write(sampleTabRecord(label: Self.otherLabel, workhorse: "attic", pid: 9, started: 90,
                                        openedAt: Self.t0.addingTimeInterval(-3600)))
        return store
    }

    private func sweeping(_ steps: [[Gathered]], store: TabRecordStore, clock: Box<Date>,
                          lines: LockedLines = LockedLines()) -> MenuRefresher {
        let script = Script(steps)
        return MenuRefresher(load: { [.sample(id: "mbp", name: "MacBook Pro"), .sample(id: "attic", name: "Attic")] },
                             gather: { _ in script.next() }, save: { _ in }, log: { lines.add($0) },
                             pause: { _ in }, tabRecords: store, now: { clock.value })
    }

    @Test func aGoodReportClearsThatWorkhorsesDeadAndLongUnseenRecordsOnly() async throws {
        let store = try storeWithRecords()
        let clock = Box(Self.t0)
        let lines = LockedLines()
        // Locked, with no report: not a miss, so no second look takes the next step.
        let r = sweeping([[Self.report([Self.liveLabel]), .checked(.sample(.locked, workhorse: .sample(id: "attic")))],
                          [Self.report([]), .stillChecking(.sample(id: "attic"))],
                          [Self.report([])]],
                         store: store, clock: clock, lines: lines)
        await r.refresh()
        // The dead one goes at once; the other workhorse's dead record stays, as it had no good report.
        #expect(store.records().map(\.label).sorted() == [Self.liveLabel, Self.otherLabel, Self.newLabel].sorted())
        #expect(lines.all.contains("tab records cleared: 1"))

        clock.value = Self.t0.addingTimeInterval(120)
        await r.refresh()
        // Two minutes exactly since the live one was last seen and the new one opened: both stay.
        #expect(store.records().map(\.label).sorted() == [Self.liveLabel, Self.otherLabel, Self.newLabel].sorted())

        clock.value = Self.t0.addingTimeInterval(121)
        await r.refresh()
        #expect(store.records().map(\.label) == [Self.otherLabel])
        #expect(lines.all.filter { $0.hasPrefix("tab records cleared") } == ["tab records cleared: 1", "tab records cleared: 2"])
    }

    @Test func aCheckWithNoReportClearsNothing() async throws {
        let store = try storeWithRecords()
        let r = sweeping([[.checked(.sample(.locked, workhorse: .sample(id: "mbp"))), .stillChecking(.sample(id: "attic"))],
                          [.checked(.sample(.cantReach(.tailscaleOff), workhorse: .sample(id: "mbp")))],
                          [.checked(.sample(.cantReach(.tailscaleOff), workhorse: .sample(id: "mbp")))]],
                         store: store, clock: Box(Self.t0.addingTimeInterval(3600)))
        await r.refresh()
        #expect(store.records().count == 4)
        await r.refresh()   // can't reach it, and the second look the same
        #expect(store.records().count == 4)
    }

    /// The refresher's default has no records to clear, so a test that gives none touches no folder.
    @Test func withNoRecordStoreNothingIsCleared() async {
        let r = scripted([Self.report([])])
        await r.refresh()
        #expect(r.menu.symbol == "checkmark.circle")
    }

    // MARK: this Mac's tabs reach the menu as a value (issue #124)

    /// Attic's report of the menu design's example, with its two website labels and notes' label.
    private static func windowsGathered(mode: ConnectionMode = .mosh) -> Gathered {
        .checked(.sample(.ready(signIns: true), workhorse: .sample(id: "attic", name: "Attic", mode: mode),
                         status: windowsReport(), homeReachable: true))
    }

    /// A store holding website's claude record, live, and zsh's, whose process has ended.
    private func windowsStore() throws -> TabRecordStore {
        let store = scratchTabRecords(running: [1: 10])
        try store.write(sampleTabRecord(label: "3f9a2c71e5b7d4a6", workhorse: "attic", pid: 1, started: 10,
                                        openedAt: Self.t0.addingTimeInterval(-600)))
        try store.write(sampleTabRecord(label: "b04e5d12c3a4f5e6", workhorse: "attic", pid: 2, started: 20,
                                        openedAt: Self.t0.addingTimeInterval(-600)))
        return store
    }

    private func withTabs(_ gathered: Gathered, store: TabRecordStore?, terminal: TerminalApp = .iterm2) -> MenuRefresher {
        let t0 = Self.t0
        return MenuRefresher(load: { [.sample(id: "attic", name: "Attic")] }, gather: { _ in [gathered] }, save: { _ in },
                             log: { _ in }, pause: { _ in }, tabRecords: store, now: { t0 }, tabTerminal: { terminal })
    }

    /// The refresher reads the live records (off the main actor, after clearing the old ones) and builds the
    /// menu with them: a live record's window is in a tab this Mac can find, a dead one's only in another tab.
    @Test func theLiveRecordsReachTheMenu() async throws {
        let store = try windowsStore()
        let r = withTabs(Self.windowsGathered(), store: store)
        #expect(r.tabsSeen == nil)
        await r.refresh()
        #expect(entry(r.menu.entries, "desk:attic:website:win:@1")?.title == "claude (in a tab)")
        #expect(entry(r.menu.entries, "desk:attic:website:win:@2")?.title == "zsh (open in another tab)")
        #expect(entry(r.menu.entries, "desk:attic:website:win:@1")?.action
                == .focus(label: "3f9a2c71e5b7d4a6", orOpen: ["connect", "attic", "website", "--window", "@1"]))
        // The dead record was cleared after the good report.
        #expect(store.records().map(\.label) == ["3f9a2c71e5b7d4a6"])
        let expected = MenuModel.build([Self.windowsGathered()],
                                       tabs: TabsOnThisMac(records: store.records(), terminal: .iterm2), now: Self.t0)
        #expect(r.menu == expected)
        // What the build had is kept for the window's board, which reads no record itself (issue #134).
        #expect(r.tabsSeen == TabsSeen(tabs: TabsOnThisMac(records: store.records(), terminal: .iterm2), at: Self.t0))
    }

    /// The terminal the refresher is told tabs open in decides the gate in Tabs mode, as connect would.
    @Test func whereTabsOpenDecidesTheGateInTabsMode() async throws {
        let inITerm = withTabs(Self.windowsGathered(mode: .tabs), store: try windowsStore(), terminal: .iterm2)
        await inITerm.refresh()
        // Changed on purpose after the owner's look (look step 7, issue 200): what the row said after the name is its
        // submenu's first line.
        #expect(entry(inITerm.menu.entries, "desk:attic:website:about")?.title == "3 windows: claude, zsh, vim, kept running, permanent")
        let inTerminal = withTabs(Self.windowsGathered(mode: .tabs), store: try windowsStore(), terminal: .appleTerminal)
        await inTerminal.refresh()
        #expect(entry(inTerminal.menu.entries, "desk:attic:website:about")?.title == "3 windows, 2 in tabs")
    }

    /// With no record store, the menu still has a line per window, with no tab this Mac can find.
    @Test func withNoRecordStoreTheMenuHasNoFindableTab() async {
        let r = withTabs(Self.windowsGathered(), store: nil)
        await r.refresh()
        #expect(entry(r.menu.entries, "desk:attic:website:win:@1")?.title == "claude (open in another tab)")
    }

    @Test func theSitting2LoginGoesFromWaitingForLoginToReady() async {
        let r = scripted([Self.found(.waitingForLogin, at: 0),
                          Self.down(at: 83),
                          Self.found(.ready(signIns: true), at: 112)])
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Waiting for login")
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Waiting for the desk server")
        #expect(r.menu.symbol == "ellipsis.circle")
        #expect(!r.menu.items.contains { $0.title == "Finish setting up…" })
        #expect(!r.menu.items.contains { $0.title.hasPrefix("Run: macmosh prepare") })
        // Changed on purpose after the owner's look (look step 7, issue 200): the checklist is on the Mac's page, and
        // the wait's line has no triangle: it needs nothing from the person.
        #expect(!r.menu.items.contains { $0.title == "Run the checklist…" } && r.menu.entries[0].mark == nil)
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Ready")
    }

    @Test func theLogLineTellsTheWaitApartFromTheOldWrongMenu() async {
        let lines = LockedLines()
        let script = Script([[Self.found(.waitingForLogin, at: 0)], [Self.down(at: 83)]])
        let r = MenuRefresher(load: { [.sample(id: "mbp", name: "MacBook Pro")] },
                              gather: { _ in script.next() }, save: { _ in }, log: { lines.add($0) })
        await r.refresh()
        await r.refresh()
        // Look step 7: 7 in 7a, with the Mac's name as a line of its own; 4 after the owner's look (its line, a
        // separator, Add a Mac…, Check now); 6 before look step 7.
        #expect(lines.all.last == "menu refreshed: symbol=ellipsis.circle workhorses=1 lines=4")
    }

    private final class LockedLines: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.withLock { lines.append(line) } }
        var all: [String] { lock.withLock { lines } }
    }

    @Test func aDeskServerThatStaysDownShowsTheFixAfterAMinute() async {
        var wait = DeskServerWait()
        #expect(wait.update([Self.found(.waitingForLogin, at: -30)]) == [])
        #expect(wait.update([Self.down(at: 0)]) == ["mbp"])
        #expect(wait.update([Self.down(at: 30)]) == ["mbp"])
        #expect(wait.update([Self.down(at: 60)]) == [])
        #expect(wait.update([Self.down(at: 90)]) == [])   // the wait does not start again

        let r = scripted([Self.found(.waitingForLogin, at: -30), Self.down(at: 0), Self.down(at: 30), Self.down(at: 60)])
        for _ in 0..<3 { await r.refresh() }
        #expect(headlines(r.menu).first == "MacBook Pro · Waiting for the desk server")
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Desk server is off")
        // Changed on purpose after the owner's look (look step 7, issue 200): the line carries the triangle; the fix,
        // Finish setting up…, is on the Mac's page.
        #expect(r.menu.entries[0].mark == .attention && r.menu.icon.showsTriangle)
    }

    @Test func aServerThatStopsWhileReadyShowsTheFixAtOnce() async {
        var wait = DeskServerWait()
        #expect(wait.update([Self.found(.ready(signIns: true), at: 0)]) == [])
        #expect(wait.update([Self.down(at: 30)]) == [])
        let r = scripted([Self.found(.ready(signIns: true), at: 0), Self.down(at: 30)])
        await r.refresh()
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Desk server is off")
        // Changed on purpose after the owner's look (look step 7, issue 200): the triangle at once; the fix is on the page.
        #expect(r.menu.entries[0].mark == .attention && r.menu.icon.showsTriangle)
    }

    @Test func noLoginAgentMeansNoWait() async {
        var wait = DeskServerWait()
        #expect(wait.update([Self.found(.waitingForLogin, at: 0)]) == [])
        #expect(wait.update([Self.down(agent: false, at: 30)]) == [])
        let r = scripted([Self.found(.waitingForLogin, at: 0), Self.down(agent: false, at: 30)])
        await r.refresh()
        await r.refresh()
        #expect(headlines(r.menu).first == "MacBook Pro · Desk server is off")
    }

    @Test func aFirstCheckWithTheServerDownWaitsAMinute() {
        var wait = DeskServerWait()
        #expect(wait.update([Self.down(at: 0)]) == ["mbp"])
        #expect(wait.update([Self.down(at: DeskServerWait.limit - 1)]) == ["mbp"])
        #expect(wait.update([Self.down(at: DeskServerWait.limit)]) == [])
    }

    @Test func aWaitThatAnotherStateClearsDoesNotComeBack() {
        // Ready ends a running wait, so a server that stops later shows the fix at once.
        var wait = DeskServerWait()
        _ = wait.update([Self.found(.waitingForLogin, at: -30)])
        #expect(wait.update([Self.down(at: 0)]) == ["mbp"])
        #expect(wait.update([Self.found(.ready(signIns: true), at: 30)]) == [])
        #expect(wait.update([Self.down(at: 45)]) == [])
        // So does a check that finds no login agent.
        var noAgent = DeskServerWait()
        #expect(noAgent.update([Self.down(at: 0)]) == ["mbp"])
        #expect(noAgent.update([Self.down(agent: false, at: 20)]) == [])
        #expect(noAgent.update([Self.down(at: 40)]) == [])
    }

    @Test func aClockSetBackDoesNotKeepTheWaitUp() {
        var wait = DeskServerWait()
        #expect(wait.update([Self.down(at: 0)]) == ["mbp"])
        #expect(wait.update([Self.down(at: -300)]) == [])
    }

    @Test func aLockedOrUnreachableWorkhorseThatComesBackLoggedInWaits() {
        var locked = DeskServerWait()
        _ = locked.update([Self.found(.locked, at: 0)])
        #expect(locked.update([Self.down(at: 30)]) == ["mbp"])

        var unreachable = DeskServerWait()
        _ = unreachable.update([Self.found(.cantReach(.nothingAnswers), at: 0)])
        #expect(unreachable.update([Self.down(at: 30)]) == ["mbp"])

        var broken = DeskServerWait()
        _ = broken.update([Self.found(.notSetUp(.hostScriptMissing), at: 0)])
        #expect(broken.update([Self.down(at: 30)]) == [])
    }

    @Test func stillCheckingNeitherStartsNorEndsTheWait() {
        var wait = DeskServerWait()
        _ = wait.update([Self.found(.waitingForLogin, at: -30)])
        #expect(wait.update([Self.down(at: 0)]) == ["mbp"])
        #expect(wait.update([.stillChecking(.sample(id: "mbp"))]) == [])
        #expect(wait.update([Self.down(at: 45)]) == ["mbp"])

        var afterReady = DeskServerWait()
        _ = afterReady.update([Self.found(.ready(signIns: true), at: 0)])
        _ = afterReady.update([.stillChecking(.sample(id: "mbp"))])
        #expect(afterReady.update([Self.down(at: 60)]) == [])
    }

    @Test func eachWorkhorseWaitsOnItsOwn() {
        var wait = DeskServerWait()
        _ = wait.update([Self.found(.waitingForLogin, id: "a", at: 0), Self.found(.ready(signIns: true), id: "b", at: 0)])
        #expect(wait.update([Self.down(id: "a", at: 30), Self.down(id: "b", at: 30)]) == ["a"])
    }

    // MARK: what the refresher keeps for the window (main window design 7.2)

    /// A refresher over a fixed list whose every gather gives the next scripted answer, with no waiting.
    private func keeping(_ list: [Workhorse], _ steps: [[Gathered]]) -> MenuRefresher {
        let script = Script(steps)
        return MenuRefresher(load: { list }, gather: { _ in script.next() },
                             save: { _ in }, pause: { _ in })
    }

    nonisolated private static let a = Workhorse.sample(id: "a", name: "A")
    nonisolated private static let b = Workhorse.sample(id: "b", name: "B")

    private static func ready(_ w: Workhorse, at offset: TimeInterval = 0) -> CheckResult {
        .sample(.ready(signIns: true), workhorse: w, status: .sampleWithDesk, checkedAt: t0.addingTimeInterval(offset))
    }

    @Test func nothingIsKeptBeforeTheFirstCheck() {
        let r = MenuRefresher(load: { [] }, gather: { _ in [] }, save: { _ in })
        #expect(r.latest.isEmpty)
        #expect(r.lastReady.isEmpty)
        #expect(r.checking.isEmpty)
        #expect(!r.isRefreshing)
        #expect(r.waitingForDeskServer.isEmpty)
    }

    @Test func latestKeepsTheLastRealResultWhileACheckIsStillRunning() async {
        let first = Self.ready(Self.a)
        let r = keeping([Self.a], [[.checked(first)], [.stillChecking(Self.a)]])
        await r.refresh()
        #expect(r.latest == ["a": first])
        await r.refresh()
        #expect(r.latest == ["a": first])
        // The menu still says so, exactly as before.
        #expect(headlines(r.menu).first == "A · Still checking…")
    }

    @Test func latestTakesEachNewResultAndLastReadyOnlyAReadyOne() async {
        let ready = Self.ready(Self.a)
        let locked = CheckResult.sample(.locked, workhorse: Self.a, checkedAt: Self.t0.addingTimeInterval(30))
        let again = Self.ready(Self.a, at: 60)
        let r = keeping([Self.a], [[.checked(ready)], [.checked(locked)], [.checked(again)]])
        await r.refresh()
        #expect(r.latest == ["a": ready])
        #expect(r.lastReady == ["a": ready])
        await r.refresh()
        #expect(r.latest == ["a": locked])
        #expect(r.lastReady == ["a": ready])
        await r.refresh()
        #expect(r.latest == ["a": again])
        #expect(r.lastReady == ["a": again])
    }

    @Test func aWorkhorseTakenOffTheListIsForgotten() async {
        let list = SavedList([Self.a, Self.b])
        let script = Script([[.checked(Self.ready(Self.a)), .checked(Self.ready(Self.b))], [.checked(Self.ready(Self.a))]])
        let r = MenuRefresher(load: { list.all }, gather: { _ in script.next() }, save: { _ in }, pause: { _ in })
        await r.refresh()
        #expect(Set(r.latest.keys) == ["a", "b"])
        list.set([Self.a])
        await r.refresh()
        #expect(Set(r.latest.keys) == ["a"])
        #expect(Set(r.lastReady.keys) == ["a"])
    }

    @Test(.timeLimit(.minutes(1))) func everyWorkhorseIsCheckingWhileARefreshRuns() async {
        let held = Held()
        let r = MenuRefresher(load: { [Self.a, Self.b] }, gather: { _ in await held.gather() }, save: { _ in },
                              pause: { _ in })
        async let done: Void = r.refresh()
        await held.untilGathering()
        #expect(r.isRefreshing)
        #expect(r.checking == ["a", "b"])
        held.answer([.checked(Self.ready(Self.a)), .stillChecking(Self.b)])
        await done
        #expect(!r.isRefreshing)
        // One that came back is no longer checking; one still being checked stays until it answers.
        #expect(r.checking == ["b"])
        #expect(held.calls == 1)   // no check of its own was added

        async let again: Void = r.refresh()
        await held.untilGathering()
        #expect(r.checking == ["a", "b"])
        held.answer([.checked(Self.ready(Self.a)), .checked(Self.ready(Self.b))])
        await again
        #expect(r.checking.isEmpty)
        #expect(held.calls == 2)
    }

    @Test func aListThatCantBeReadChecksNothingAndKeepsWhatItHad() async {
        let list = SavedList([Self.a])
        let first = Self.ready(Self.a)
        let r = MenuRefresher(load: { try list.load() }, gather: { _ in [.checked(first)] }, save: { _ in },
                              pause: { _ in })
        await r.refresh()
        list.breakIt()
        await r.refresh()
        #expect(r.checking.isEmpty)
        #expect(!r.isRefreshing)
        #expect(r.latest == ["a": first])
    }

    @Test func theWaitForTheDeskServerIsPublished() async {
        let r = scripted([Self.found(.waitingForLogin, at: 0), Self.down(at: 30), Self.found(.ready(signIns: true), at: 60)])
        await r.refresh()
        #expect(r.waitingForDeskServer.isEmpty)
        await r.refresh()
        #expect(r.waitingForDeskServer == ["mbp"])
        await r.refresh()
        #expect(r.waitingForDeskServer.isEmpty)
    }

    /// A saved list a test can change, or make unreadable, between refreshes.
    private final class SavedList: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Workhorse]
        private var broken = false
        init(_ list: [Workhorse]) { self.list = list }
        var all: [Workhorse] { lock.withLock { list } }
        func set(_ new: [Workhorse]) { lock.withLock { list = new } }
        func breakIt() { lock.withLock { broken = true } }
        func load() throws -> [Workhorse] {
            try lock.withLock {
                if broken { throw StoreError.unreadable("workhorses.json: not JSON") }
                return list
            }
        }
    }

    /// Holds each gather until the test answers it, and lets the test wait until one has begun. No sleeps.
    private final class Held: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: CheckedContinuation<[Gathered], Never>?
        private var waiter: CheckedContinuation<Void, Never>?
        private var begun = false
        private var count = 0
        var calls: Int { lock.withLock { count } }

        func gather() async -> [Gathered] {
            await withCheckedContinuation { c in
                let w: CheckedContinuation<Void, Never>? = lock.withLock {
                    count += 1
                    pending = c
                    if let w = waiter { waiter = nil; return w }
                    begun = true
                    return nil
                }
                w?.resume()
            }
        }

        func untilGathering() async {
            await withCheckedContinuation { c in
                let now: Bool = lock.withLock {
                    if begun { begun = false; return true }
                    waiter = c
                    return false
                }
                if now { c.resume() }
            }
        }

        func answer(_ gathered: [Gathered]) {
            let c: CheckedContinuation<[Gathered], Never>? = lock.withLock {
                defer { pending = nil }
                return pending
            }
            c?.resume(returning: gathered)
        }
    }

    /// Each check that ends is counted, a list that can't be read included, so the window can wait for the
    /// check after its action (step 4).
    @Test func everyCheckThatEndsIsCounted() async {
        let broken = BrokenFlag()
        let r = MenuRefresher(load: { if broken.on { throw StoreError.unreadable("x") }; return [.sample()] },
                              gather: { list in list.map { .checked(.sampleReady(id: $0.id, name: $0.name)) } },
                              save: { _ in })
        #expect(r.checksDone == 0)
        await r.refresh()
        await r.refresh()
        #expect(r.checksDone == 2)
        broken.on = true
        await r.refresh()
        #expect(r.checksDone == 3)
    }

    // MARK: the script update (issue #253)

    /// One copy the refresher asked for: to which remote Mac, at which address.
    private struct Copy: Equatable {
        let id: String
        let address: String
    }

    /// The stand-in copier: records each copy, answers the outcome queued for its remote Mac (else the next one
    /// queued, else `.ok`), and while shut holds every copy until `open()`. No sleeps.
    private final class Copies: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [Copy] = []
        private var queued: [ScriptCopyOutcome]
        private let byId: [String: ScriptCopyOutcome]
        private var shut: Bool
        private var held: [CheckedContinuation<Void, Never>] = []

        init(_ queued: [ScriptCopyOutcome] = [], byId: [String: ScriptCopyOutcome] = [:], shut: Bool = false) {
            self.queued = queued
            self.byId = byId
            self.shut = shut
        }

        var all: [Copy] { lock.withLock { made } }
        var isShut: Bool { lock.withLock { shut } }

        func copy(_ w: Workhorse, _ address: String) async -> ScriptCopyOutcome {
            let wait: Bool = lock.withLock {
                made.append(Copy(id: w.id, address: address))
                return shut
            }
            if wait {
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    let now: Bool = lock.withLock {
                        if shut { held.append(c); return false }
                        return true
                    }
                    if now { c.resume() }
                }
            }
            return lock.withLock {
                if let o = byId[w.id] { return o }
                return queued.isEmpty ? .ok : queued.removeFirst()
            }
        }

        func open() {
            let waiting: [CheckedContinuation<Void, Never>] = lock.withLock {
                shut = false
                defer { held = [] }
                return held
            }
            for c in waiting { c.resume() }
        }
    }

    /// A Ready result from that remote Mac, answered at 192.168.1.20, whose report's first line gave `version`.
    nonisolated private static func reading(_ version: String?, id: String = "attic") -> CheckResult {
        .sample(.ready(signIns: true), workhorse: .sample(id: id, name: id.capitalized), status: .sampleWithDesk,
                answeredAt: "192.168.1.20", reportedScriptVersion: version)
    }

    nonisolated private static func older(id: String = "attic") -> CheckResult { reading("0.13.1", id: id) }

    /// A refresher over `list` whose every gather gives the next scripted answer, the clock fixed at `t0`, the app's
    /// script `0.14.1` (an example passed in), and `copies` as its copier when given.
    private func updating(_ steps: [[Gathered]], list: [Workhorse] = [.sample(id: "attic", name: "Attic")],
                          copies: Copies?, lines: LockedLines) -> MenuRefresher {
        let script = Script(steps), t0 = Self.t0
        var copyScript: (@Sendable (Workhorse, String) async -> ScriptCopyOutcome)?
        if let copies { copyScript = { w, address in await copies.copy(w, address) } }
        return MenuRefresher(load: { list }, gather: { _ in script.next() }, save: { _ in },
                             log: { lines.add($0) }, pause: { _ in }, now: { t0 },
                             copyScript: copyScript, appScriptVersion: "0.14.1")
    }

    @Test func anOlderScriptGetsOneCopyToTheAddressThatAnswered() async {
        let copies = Copies(), lines = LockedLines()
        let r = updating([[.checked(Self.older())], [.checked(Self.older())]], copies: copies, lines: lines)
        await r.refresh()
        await r.copiesEnded()
        await r.refresh()
        #expect(copies.all == [Copy(id: "attic", address: "192.168.1.20")])
        #expect(lines.all.contains("script update: copy 0.13.1 to 0.14.1"))
    }

    @Test func nothingIsSentToACurrentOrSilentMac() async {
        let copies = Copies(), lines = LockedLines()
        let silent: Gathered = .checked(.sample(.cantReach(.nothingAnswers), workhorse: .sample(id: "attic", name: "Attic"),
                                                reportedScriptVersion: nil))
        // The third round can't reach it, so it looks a second time: two answers for that round.
        let r = updating([[.checked(Self.reading("0.14.1"))], [.checked(Self.reading("0.15.0"))], [silent], [silent]],
                         copies: copies, lines: lines)
        await r.refresh()
        await r.refresh()
        await r.refresh()
        await r.copiesEnded()
        #expect(copies.all.isEmpty)
        #expect(!lines.all.contains { $0.hasPrefix("script update: copy") })
    }

    @Test func aFailedCopyShowsInTheMenuAtTheNextCheck() async {
        let copies = Copies([.failed(exitCode: 1)]), lines = LockedLines()
        let r = updating([[.checked(Self.older())], [.checked(Self.older())]], copies: copies, lines: lines)
        await r.refresh()
        await r.copiesEnded()
        #expect(lines.all.contains("script update: copy failed (exit 1)"))
        #expect(r.scripts.failed.isEmpty)
        #expect(macLines(r.menu) == ["Attic"])
        await r.refresh()
        // Both set by that one round.
        #expect(r.scripts.failed == ["attic"])
        #expect(macLines(r.menu) == ["Attic · Needs an update"])
    }

    @Test(.timeLimit(.minutes(1))) func aCopyThatEndsDuringARoundIsJudgedByTheNextOne() async {
        let copies = Copies([.ok], shut: true), lines = LockedLines(), held = Held(), t0 = Self.t0
        let r = MenuRefresher(load: { [.sample(id: "attic", name: "Attic")] }, gather: { _ in await held.gather() },
                              save: { _ in }, log: { lines.add($0) }, pause: { _ in }, now: { t0 },
                              copyScript: { w, address in await copies.copy(w, address) },
                              appScriptVersion: "0.14.1")
        // Round 1 orders the copy, which is held.
        // The handler sits on the `async let`, not on `await one`: "capturing 'async let' variables is not supported"
        // (the compiler). This child task is cancelled with the test, so the handler still opens the held copy.
        async let one: Void = withTaskCancellationHandler { await r.refresh() } onCancel: { copies.open() }
        await held.untilGathering()
        held.answer([.checked(Self.older())])
        await one
        #expect(copies.isShut)
        // Round 2 starts, and its gather is held.
        async let two: Void = r.refresh()
        await held.untilGathering()
        // The copy ends while round 2 is under way.
        copies.open()
        await r.copiesEnded()
        #expect(lines.all.contains("script update: copy ok"))
        held.answer([.checked(Self.older())])
        await two
        #expect(r.scripts.failed.isEmpty)
        #expect(!lines.all.contains { $0.contains("read after the copy") })
        // Round 3 started after the copy ended, so it judges it.
        async let three: Void = r.refresh()
        await held.untilGathering()
        held.answer([.checked(Self.older())])
        await three
        #expect(r.scripts.failed == ["attic"])
        #expect(copies.all.count == 1)
    }

    @Test(.timeLimit(.minutes(1))) func theCopyNeverHoldsUpTheMenu() async {
        let copies = Copies(shut: true), lines = LockedLines()
        let r = updating([[.checked(Self.older())], [.checked(Self.older())]], copies: copies, lines: lines)
        await withTaskCancellationHandler { await r.refresh() } onCancel: { copies.open() }
        #expect(copies.isShut)
        // The round has ended and the menu is built while the copy still waits.
        #expect(r.checksDone == 1)
        #expect(macLines(r.menu) == ["Attic"])
        // The Mac is being copied to: no second copy.
        await withTaskCancellationHandler { await r.refresh() } onCancel: { copies.open() }
        #expect(copies.isShut)
        #expect(r.checksDone == 2)
        copies.open()
        await r.copiesEnded()
        #expect(copies.all.count == 1)
    }

    @Test func theAutomaticUpdateIsOneCopyAndNeverTheAgent() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let installer = HostInstaller(runner: runner, paths: .test)
        let steps: [[Gathered]] = [[.checked(Self.older())]]
            + Array(repeating: [.checked(Self.reading("0.14.1"))], count: 3)
        let script = Script(steps), plain = Script(steps), t0 = Self.t0
        let r = MenuRefresher(load: { [.sample(id: "attic", name: "Attic")] }, gather: { _ in script.next() },
                              save: { _ in }, log: { _ in }, pause: { _ in }, now: { t0 },
                              copyScript: { w, address in await installer.replaceScript(on: w, address: address) },
                              appScriptVersion: "0.14.1")
        // The same results through a refresher with no copier: what the menu would show with no update at all.
        let without = MenuRefresher(load: { [.sample(id: "attic", name: "Attic")] }, gather: { _ in plain.next() },
                                    save: { _ in }, log: { _ in }, pause: { _ in }, now: { t0 },
                                    appScriptVersion: "0.14.1")
        await r.refresh()
        await without.refresh()
        #expect(r.menu == without.menu)
        await r.copiesEnded()
        for _ in 0..<3 {
            await r.refresh()
            await without.refresh()
            #expect(r.menu == without.menu)
        }
        await r.copiesEnded()
        let calls = runner.calls
        #expect(calls.count == 1)
        #expect(calls.first.flatMap { sshTarget($0.argv) } == "alex@192.168.1.20")
        #expect(calls.first?.argv.last?.hasPrefix(
            "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-") == true)
        for call in calls {
            for word in ["install-agent", "sudo", "launchctl"] {
                #expect(!call.argv.contains { $0.contains(word) })
            }
        }
        #expect(r.scripts.failed.isEmpty)
    }

    @Test func withNoCopierNothingIsSentOrShown() async {
        let lines = LockedLines(), script = Script([[.checked(Self.older())], [.checked(Self.older())]]), t0 = Self.t0
        let r = MenuRefresher(load: { [.sample(id: "attic", name: "Attic")] }, gather: { _ in script.next() },
                              save: { _ in }, log: { lines.add($0) }, pause: { _ in }, now: { t0 })
        await r.refresh()
        await r.refresh()
        #expect(r.scripts.versions == ["attic": "0.13.1"])
        #expect(r.scripts.failed.isEmpty)
        #expect(macLines(r.menu) == ["Attic"])
        #expect(!lines.all.contains { $0.hasPrefix("script update:") })
    }

    /// Every order's end reaches the tracker, whatever the outcome: a copy whose end were lost would stay "copying"
    /// for the rest of the app's run, ordering nothing more and showing nothing.
    @Test func everyCopysEndIsReported() async {
        let copies = Copies(byId: ["attic": .timedOut, "spare": .noKey]), lines = LockedLines()
        let list: [Workhorse] = [.sample(id: "attic", name: "Attic"), .sample(id: "spare", name: "Spare")]
        let round: [Gathered] = [.checked(Self.older(id: "attic")), .checked(Self.older(id: "spare"))]
        let r = updating([round, round], list: list, copies: copies, lines: lines)
        await r.refresh()
        #expect(lines.all.filter { $0 == "script update: copy 0.13.1 to 0.14.1" }.count == 2)
        await r.copiesEnded()
        #expect(lines.all.contains("script update: copy failed (timed out)"))
        #expect(lines.all.contains("script update: copy failed (no key)"))
        await r.refresh()
        #expect(r.scripts.failed == ["attic", "spare"])
        #expect(Set(copies.all.map(\.id)) == ["attic", "spare"])
    }

    // MARK: This Mac's script and agent (#136, Task 7b)

    /// This Mac's check as a stand-in gather gives it: with no script, `Needs setting up`; else a report whose agent
    /// line says `agent`.
    nonisolated private static func thisMacFound(script: Bool = true, agent: Bool = false) -> Gathered {
        guard script else {
            return .checked(.sample(.notSetUp(.hostScriptMissing), workhorse: .thisMac(user: "alex")))
        }
        var s = HostStatus()
        s.agentInstalled = agent
        s.serverUp = true
        s.consoleUser = "alex"
        return .checked(.sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"), status: s,
                                reportedScriptVersion: HostScript.version))
    }

    /// A runner that records each line and, while shut, holds every call until `open()`. No sleeps.
    private final class HeldRunner: CommandRunner, @unchecked Sendable {
        private let lock = NSLock()
        private var made: [[String]] = []
        private var shut: Bool
        private var held: [CheckedContinuation<Void, Never>] = []

        init(shut: Bool) { self.shut = shut }

        var calls: [[String]] { lock.withLock { made } }

        func run(_ executable: String, _ arguments: [String], environment: [String: String],
                 stdin: Data?, timeout: Duration) async -> CommandResult {
            let wait: Bool = lock.withLock {
                made.append([executable] + arguments)
                return shut
            }
            if wait {
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    let now: Bool = lock.withLock {
                        if shut { held.append(c); return false }
                        return true
                    }
                    if now { c.resume() }
                }
            }
            return FakeRunner.ok()
        }

        func open() {
            let waiting: [CheckedContinuation<Void, Never>] = lock.withLock {
                shut = false
                defer { held = [] }
                return held
            }
            for c in waiting { c.resume() }
        }
    }

    /// `hostHome` made, with a script file in it.
    private func placeScript(in paths: Paths) throws {
        try FileManager.default.createDirectory(at: try #require(paths.hostHome), withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: try #require(LocalInvocation.scriptFile(paths)))
    }

    /// A refresher whose list is `load`'s and whose every gather gives the next of `steps` (the last one again once
    /// they run out); This Mac's installer writes only under `paths`, runs only `runner`, and finds tmux at `tmux`.
    /// The clock is `now`, `t0` by default.
    private func settingUp(_ paths: Paths, runner: CommandRunner, tmux: String? = "/opt/homebrew/bin/tmux",
                           load: @escaping @Sendable () -> [Workhorse] = { [.thisMac(user: "alex")] },
                           steps: [[Gathered]] = [[MenuRefresherTests.thisMacFound(script: false)]],
                           now: (@Sendable () -> Date)? = nil) -> MenuRefresher {
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in tmux })
        let setup = LocalInstaller(paths: paths, runner: runner, look: look, token: { "0123456789abcdef" })
        let script = Box(steps), t0 = Self.t0
        return MenuRefresher(load: load,
                             gather: { _ in
                                 let all = script.value
                                 if all.count > 1 { script.value = Array(all.dropFirst()) }
                                 return all.first ?? []
                             },
                             save: { _ in }, log: { _ in }, pause: { _ in }, now: now ?? { t0 }, thisMacSetup: setup)
    }

    @Test func nothingIsWrittenWithoutTmux() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.ok() }
        let r = settingUp(paths, runner: runner, tmux: nil)
        await r.refresh()
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(!FileManager.default.fileExists(atPath: try #require(paths.hostHome).path))
        #expect(runner.calls.isEmpty)
        #expect(r.thisMacProblem == nil)
    }

    @Test func theFirstRoundWritesTheScriptThenRunsTheAgent() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.ok() }
        let r = settingUp(paths, runner: runner)
        await r.refresh()
        await r.thisMacSetupEnded()
        let script = try #require(LocalInvocation.scriptFile(paths))
        #expect(FileManager.default.contents(atPath: script.path) == Data(HostScript.source.utf8))
        #expect(runner.calls.map(\.argv) == [try #require(LocalInvocation.argv(paths, ["install-agent"]))])
        #expect(r.thisMacProblem == nil)
    }

    @Test func aFailedSetupShowsOneSentence() async throws {
        let t = try temporaryPaths()
        let locked = t.sshDir.deletingLastPathComponent().appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let paths = Paths(supportDir: t.supportDir, sshDir: t.sshDir,
                          hostHome: locked.appendingPathComponent(".macmosh", isDirectory: true))
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let r = settingUp(paths, runner: runner)
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(r.thisMacProblem == "Couldn't set up MacMosh's script on This Mac.")
        #expect(LocalInstaller.couldntSetUp == "Couldn't set up MacMosh's script on This Mac.")
        // The agent is not tried after a failed first install.
        #expect(runner.calls.isEmpty)
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: locked.path)) ?? []).isEmpty)
    }

    @Test func theSentenceGoesWhenThisMacLeavesTheList() async throws {
        let t = try temporaryPaths()
        let notAFolder = t.sshDir.deletingLastPathComponent().appendingPathComponent(".macmosh")
        try Data("x".utf8).write(to: notAFolder)
        let paths = Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: notAFolder)
        let listed = Box(true)
        let r = settingUp(paths, runner: FakeRunner { _ in FakeRunner.ok() },
                          load: { listed.value ? [.thisMac(user: "alex")] : [] },
                          steps: [[Self.thisMacFound(script: false)], []])
        await r.refresh()
        #expect(r.thisMacProblem == LocalInstaller.couldntSetUp)
        listed.value = false
        await r.refresh()
        #expect(r.thisMacProblem == nil)
    }

    /// Leaving the list starts the retry record afresh: after two failed first installs, This Mac taken off the list
    /// and put back gets its first install in the next round, and the sentence again when it fails.
    @Test func comingBackToTheListTriesTheFirstInstallAtOnce() async throws {
        let t = try temporaryPaths()
        let notAFolder = t.sshDir.deletingLastPathComponent().appendingPathComponent(".macmosh")
        try Data("x".utf8).write(to: notAFolder)
        let paths = Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: notAFolder)
        let listed = Box(true)
        let missing = [Self.thisMacFound(script: false)]
        let r = settingUp(paths, runner: FakeRunner { _ in FakeRunner.ok() },
                          load: { listed.value ? [.thisMac(user: "alex")] : [] },
                          steps: [missing, missing, [], missing])
        await r.refresh()
        await r.refresh()   // the second failure: the next try waits ten minutes
        #expect(r.thisMacProblem == LocalInstaller.couldntSetUp)
        listed.value = false
        await r.refresh()
        #expect(r.thisMacProblem == nil)
        listed.value = true
        await r.refresh()   // the same moment: only a fresh record lets this round try
        #expect(r.thisMacProblem == LocalInstaller.couldntSetUp)
    }

    /// A round that finds the script there takes the sentence away, whoever put the script there.
    @Test func theSentenceGoesWhenTheScriptIsThere() async throws {
        let t = try temporaryPaths()
        let home = t.sshDir.deletingLastPathComponent().appendingPathComponent(".macmosh")
        try Data("x".utf8).write(to: home)
        let paths = Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: home)
        let r = settingUp(paths, runner: FakeRunner { _ in FakeRunner.ok() },
                          steps: [[Self.thisMacFound(script: false)], [Self.thisMacFound(agent: true)]])
        await r.refresh()
        #expect(r.thisMacProblem == LocalInstaller.couldntSetUp)
        try FileManager.default.removeItem(at: home)
        try placeScript(in: paths)
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(r.thisMacProblem == nil)
    }

    /// Only a step the round runs is asked of the retry record: a round with no report (a status time-out) leaves a
    /// failing agent's record, so the next report that says the agent is missing waits out `ScriptUpdates.retryAfter`
    /// (design part 9).
    @Test func aRoundWithNoReportKeepsTheAgentsRetryRecord() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.failed(1) }
        try placeScript(in: paths)
        let missing = [Self.thisMacFound(agent: false)]
        let noReport: [Gathered] = [.checked(.sample(.notSetUp(.unreadableReport), workhorse: .thisMac(user: "alex")))]
        let clock = Box(Self.t0)
        let r = settingUp(paths, runner: runner, steps: [missing, missing, noReport, missing],
                          now: { clock.value })
        for _ in 0..<3 {   // no report yet, then two failed agent runs
            await r.refresh()
            await r.thisMacSetupEnded()
        }
        #expect(runner.calls.count == 2)
        await r.refresh()   // the report from the round before is the time-out's
        await r.thisMacSetupEnded()
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(runner.calls.count == 2)
        clock.value = Self.t0.addingTimeInterval(ScriptUpdates.retryAfter)
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(runner.calls.count == 3)
        #expect(runner.calls.allSatisfy { $0.argv.last == "install-agent" })
    }

    @Test func theAgentIsNeverReinstalledWhileItIsThere() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.ok() }
        try placeScript(in: paths)
        let r = settingUp(paths, runner: runner, steps: [[Self.thisMacFound(agent: true)]])
        for _ in 0..<3 { await r.refresh() }
        await r.thisMacSetupEnded()
        #expect(!runner.calls.contains { $0.argv.contains("install-agent") })
        #expect(runner.calls.isEmpty)
    }

    /// A report taken before the agent's own install ended still says it is missing; only a check that started after
    /// that end is acted on (Review Focus 1).
    @Test func anAgentJustInstalledIsNotInstalledAgainFromAnEarlierReport() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.ok() }
        let missing = [Self.thisMacFound(agent: false)]
        let r = settingUp(paths, runner: runner, steps: [missing, missing, missing])
        await r.refresh()   // the first install, then the agent
        await r.thisMacSetupEnded()
        #expect(runner.calls.count == 1)
        await r.refresh()   // round 1's report was taken while the agent was being installed
        await r.thisMacSetupEnded()
        #expect(runner.calls.count == 1)
        await r.refresh()   // round 2's check started after the install ended, and still finds no agent
        await r.thisMacSetupEnded()
        #expect(runner.calls.count == 2)
        #expect(runner.calls.allSatisfy { $0.argv.last == "install-agent" })
    }

    @Test(.timeLimit(.minutes(1))) func aRoundNeverWaitsForTheAgent() async throws {
        let paths = try temporaryPaths(), runner = HeldRunner(shut: true)
        try placeScript(in: paths)
        let r = settingUp(paths, runner: runner, steps: [[Self.thisMacFound(agent: false)]])
        await r.refresh()   // no report yet: nothing to do
        #expect(runner.calls.isEmpty)
        await withTaskCancellationHandler { await r.refresh() } onCancel: { runner.open() }
        // The agent's run is held, and the round has ended.
        #expect(runner.calls.count == 1)
        #expect(r.checksDone == 2)
        await withTaskCancellationHandler { await r.refresh() } onCancel: { runner.open() }
        // One at a time: the run still held is not started again.
        #expect(r.checksDone == 3)
        #expect(runner.calls.count == 1)
        runner.open()
        await r.thisMacSetupEnded()
        #expect(runner.calls.first?.last == "install-agent")
    }

    @Test func nothingLocalRunsWhenThisMacIsNotListed() async throws {
        let paths = try temporaryPaths(), runner = FakeRunner { _ in FakeRunner.ok() }
        let r = settingUp(paths, runner: runner, load: { [.sample(id: "attic", name: "Attic")] },
                          steps: [[.checked(.sampleReady(id: "attic", name: "Attic"))]])
        await r.refresh()
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(!FileManager.default.fileExists(atPath: try #require(paths.hostHome).path))
        #expect(runner.calls.isEmpty)
        #expect(r.thisMacProblem == nil)
    }

    // MARK: The box (#136, Task 13)

    /// A refresher shaped like `standard()`'s, on `paths`: its list follows the box in settings.json, read each round;
    /// every Mac reads Ready, This Mac with its agent there; This Mac's installer runs only `runner`. `seen` gets each
    /// round's ids, in order.
    private func followingTheBox(_ paths: Paths, runner: CommandRunner, seen: Box<[[String]]>) -> MenuRefresher {
        let store = WorkhorseStore(paths: paths)
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in "/opt/homebrew/bin/tmux" })
        let setup = LocalInstaller(paths: paths, runner: runner, look: look, token: { "0123456789abcdef" })
        let t0 = Self.t0
        return MenuRefresher(load: { try WorkhorseList.loadFollowingTheBox(store) },
                             gather: { list in
                                 seen.value.append(list.map(\.id))
                                 return list.map {
                                     $0.isThisMac ? Self.thisMacFound(agent: true)
                                         : .checked(.sampleReady(id: $0.id, name: $0.name))
                                 }
                             },
                             save: { _ in }, log: { _ in }, pause: { _ in }, now: { t0 }, thisMacSetup: setup)
    }

    @Test func theMenuListsThisMacOnlyWhileTheBoxIsOn() async throws {
        let paths = try temporaryPaths(), store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", name: "Attic")])
        try placeScript(in: paths)
        let seen = Box<[[String]]>([])
        let r = followingTheBox(paths, runner: FakeRunner { _ in FakeRunner.ok() }, seen: seen)
        await r.refresh()
        #expect(r.latest[Workhorse.thisMacID] == nil)
        try store.updateSettings { $0.desksOnThisMac = true }
        await r.refresh()
        #expect(r.latest[Workhorse.thisMacID] != nil)
        #expect(seen.value == [["attic"], ["attic", "@this-mac"]])
    }

    /// Unticking takes This Mac off the list at the next round and runs nothing on it: no desk is removed and the
    /// script is not uninstalled, so desks keep running and the script stays.
    @Test func untickingHidesThisMacAndClosesNothing() async throws {
        let paths = try temporaryPaths(), store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", name: "Attic")])
        try store.updateSettings { $0.desksOnThisMac = true }
        try placeScript(in: paths)
        let runner = FakeRunner { _ in FakeRunner.ok() }, seen = Box<[[String]]>([])
        let r = followingTheBox(paths, runner: runner, seen: seen)
        await r.refresh()
        #expect(r.latest[Workhorse.thisMacID] != nil)
        try store.updateSettings { $0.desksOnThisMac = false }
        await r.refresh()
        await r.thisMacSetupEnded()
        #expect(r.latest[Workhorse.thisMacID] == nil)
        #expect(seen.value == [["attic", "@this-mac"], ["attic"]])
        #expect(runner.calls.allSatisfy { !$0.argv.contains("desk-remove") && !$0.argv.contains("uninstall") })
        #expect(FileManager.default.fileExists(atPath: try #require(LocalInvocation.scriptFile(paths)).path))
    }
}

/// Whether a test's saved list reads as damaged now.
private final class BrokenFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var on: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}
