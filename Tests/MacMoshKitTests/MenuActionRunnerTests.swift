import Foundation
import Testing
@testable import MacMoshKit

@Suite struct MenuActionRunnerTests {
    private static let path = "/Applications/MacMosh.app/Contents/Helpers/macmosh"

    private func runner(tabs: RecordingTabs = RecordingTabs(), fake: FakeRunner = FakeRunner { _ in FakeRunner.ok() },
                        path: String = MenuActionRunnerTests.path) -> MenuActionRunner {
        MenuActionRunner(macmoshPath: path, tabs: tabs, runner: fake, records: scratchTabRecords())
    }

    /// Look step 7 (issue 200): showing a page opens no tab and runs no command.
    @Test func showingAPageRunsNothing() async {
        let tabs = RecordingTabs(), fake = FakeRunner { _ in FakeRunner.ok() }
        #expect(await runner(tabs: tabs, fake: fake).outcome(of: .showPage(workhorse: "spare"), title: "Locked after a restart")
                == ActionOutcome(summary: "nothing to run", notice: nil))
        #expect(tabs.opened.isEmpty && fake.calls.isEmpty)
    }

    @Test func aTabActionOpensATabRunningTheBundledCommand() async throws {
        let tabs = RecordingTabs()
        let runner = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                      tabs: tabs, runner: FakeRunner { _ in FakeRunner.ok() }, records: scratchTabRecords())
        let said = await runner.perform(.tab(["connect", "mbp", "website"]), title: "website (2 windows: zsh, vim)")
        #expect(said == nil)
        #expect(tabs.opened.map(\.line) == ["/Applications/MacMosh.app/Contents/Helpers/macmosh connect mbp website"])
        #expect(tabs.titles == ["website"])
    }

    /// Issue #298: a copy named `MacMosh 2.app`, or one in a folder whose name has a space, opens its tabs.
    @Test(arguments: ["/Applications/MacMosh 2.app/Contents/Helpers/macmosh",
                      "/Users/alex/My Apps/MacMosh.app/Contents/Helpers/macmosh"])
    func anAppWithASpaceInItsPathOpensItsTab(_ path: String) async {
        let tabs = RecordingTabs()
        let outcome = await runner(tabs: tabs, path: path).outcome(of: .tab(["pair"]), title: "Add a Mac…")
        #expect(outcome == ActionOutcome(summary: "tab opened", notice: nil))
        #expect(tabs.opened.map(\.argv) == [[path, "pair"]])
    }

    /// A path no tab can carry (here one with a line break) still says to move the app.
    @Test func anAppPathNoTabCanCarrySaysToMoveIt() async {
        let tabs = RecordingTabs()
        let said = await runner(tabs: tabs, path: Self.brokenPath).perform(.tab(["pair"]), title: "Add a Mac…")
        #expect(said == "MacMosh can't open terminal tabs from where it is now. Move it to the Applications folder and open it again.")
        #expect(tabs.opened.isEmpty)
    }

    private static let brokenPath = "/Users/alex/My\nApps/MacMosh.app/Contents/Helpers/macmosh"

    @Test func aRunActionRunsTheBundledCommandWithATimeLimit() async {
        let fake = FakeRunner { _ in FakeRunner.ok() }
        let said = await runner(fake: fake).perform(.run(["desk", "window", "mbp", "website"]), title: "New window in website")
        #expect(said == nil)
        #expect(fake.calls.count == 1)
        #expect(fake.calls.first?.argv == [Self.path, "desk", "window", "mbp", "website"])
        #expect(fake.calls.first?.timeout == .seconds(30))
    }

    @Test func aFailedRunActionSaysWhatTheCommandSaid() async {
        let fake = FakeRunner { _ in FakeRunner.failed(4, stderr: "macmosh: first line\nmacmosh: There is no desk called website.\n") }
        let said = await runner(fake: fake).perform(.run(["screen", "mbp"]), title: "Share screen")
        #expect(said == "macmosh: There is no desk called website.")
    }

    @Test func aFailedRunActionWithNothingPrintedGivesTheExitCode() async {
        let fake = FakeRunner { _ in FakeRunner.failed(3) }
        let said = await runner(fake: fake).perform(.run(["screen", "mbp"]), title: "Share screen")
        #expect(said == "That didn't work (exit code 3).")
        let blank = FakeRunner { _ in FakeRunner.failed(5, stderr: "\n  \n") }
        #expect(await runner(fake: blank).perform(.run(["screen", "mbp"]), title: "x") == "That didn't work (exit code 5).")
    }

    /// Issue #293: "Opening Screen Sharing at …" is never why a run failed. A run the app stopped at its limit after
    /// that line says it didn't finish in time; any other failed run with only that line gives its exit code.
    @Test func theOpeningLineIsNeverTheReason() async {
        let opening = "Opening Screen Sharing at 192.168.1.20.\n"
        let stopped = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: opening, timedOut: true) }
        #expect(await runner(fake: stopped).perform(.run(["screen", "attic"]), title: "Share screen")
                == "That didn't finish in time.")
        let ended = FakeRunner { _ in FakeRunner.failed(1, stderr: opening) }
        #expect(await runner(fake: ended).perform(.run(["screen", "attic"]), title: "Share screen")
                == "That didn't work (exit code 1).")
    }

    /// Issue #293: the cases around the "Opening…" line keep the notice they had.
    @Test func aReasonAfterTheOpeningLineOrNoLineKeepsItsNotice() async {
        let notOpened = FakeRunner { _ in
            FakeRunner.failed(1, stderr: "Opening Screen Sharing at 192.168.1.20.\nScreen Sharing didn't open.\n")
        }
        #expect(await runner(fake: notOpened).perform(.run(["screen", "attic"]), title: "Share screen")
                == "Screen Sharing didn't open.")
        let silent = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
        #expect(await runner(fake: silent).perform(.run(["screen", "attic"]), title: "Share screen")
                == "That didn't work (exit code -1).")
        let window = FakeRunner { _ in
            CommandResult(exitCode: -1, stdout: "", stderr: "first line\nThe desk server didn't answer.\n", timedOut: true)
        }
        #expect(await runner(fake: window).perform(.run(["desk", "window", "attic", "website"]), title: "New window")
                == "The desk server didn't answer.")
    }

    @Test func theTabOpenersNoticeIsPassedOn() async {
        let tabs = RecordingTabs(notice: "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
        let said = await runner(tabs: tabs).perform(.tab(["prepare", "mbp", "--pause"]), title: "Run the checklist…")
        #expect(said == "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
    }

    @Test func aTabThatDidNotOpenSaysWhy() async {
        let failed = RecordingTabs(failure: LaunchError.failed("iTerm2 is not installed."))
        #expect(await runner(tabs: failed).perform(.tab(["pair"]), title: "Add a Mac…")
                == "The tab didn't open. iTerm2 is not installed.")
        let denied = RecordingTabs(failure: LaunchError.automationDenied(.appleTerminal))
        let said = await runner(tabs: denied).perform(.tab(["pair"]), title: "Add a Mac…")
        #expect(said?.contains("System Settings > Privacy & Security > Automation") == true)
    }

    @Test func aNoneActionDoesNothing() async {
        let tabs = RecordingTabs()
        let fake = FakeRunner { _ in FakeRunner.ok() }
        #expect(await runner(tabs: tabs, fake: fake).perform(.none, title: "Home address reachable from here: yes") == nil)
        #expect(await runner(tabs: tabs, fake: fake).perform(.refresh, title: "Check now") == nil)
        #expect(tabs.opened.isEmpty)
        #expect(fake.calls.isEmpty)
    }

    // MARK: several tabs (issue #120)

    private static let windows = (1...3).map { ["connect", "mbp", "website", "--window", "@\($0)"] }

    /// A runner whose pause notes itself in the stand-in's events, so the order can be read.
    private func pausing(_ tabs: RecordingTabs) -> MenuActionRunner {
        MenuActionRunner(macmoshPath: Self.path, tabs: tabs, runner: FakeRunner { _ in FakeRunner.ok() },
                         records: scratchTabRecords(), pause: { tabs.note("pause \($0)") })
    }

    @Test func severalTabsOpenInOrderWithAPauseBetweenEach() async {
        let tabs = RecordingTabs()
        let outcome = await pausing(tabs).outcome(of: .tabs(Self.windows), title: "Open website in 3 tabs")
        #expect(outcome == ActionOutcome(summary: "tabs opened: 3", notice: nil))
        #expect(tabs.events == [
            "open \(Self.path) connect mbp website --window @1",
            "pause 0.4 seconds",
            "open \(Self.path) connect mbp website --window @2",
            "pause 0.4 seconds",
            "open \(Self.path) connect mbp website --window @3",
        ])
        #expect(tabs.titles == ["website", "website", "website"])
        #expect(MenuActionRunner.tabsPause == .milliseconds(400))
    }

    /// With no `pause` given, the runner's own wait runs between two tabs: the real 0.4 seconds (issue #180).
    @Test func twoTabsWaitTheRealPauseWhenNoPauseIsGiven() async {
        let tabs = RecordingTabs()
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await runner(tabs: tabs).outcome(of: .tabs(Array(Self.windows.prefix(2))),
                                                       title: "Open website in 2 tabs")
        let elapsed = clock.now - start
        #expect(outcome == ActionOutcome(summary: "tabs opened: 2", notice: nil))
        #expect(tabs.events == [
            "open \(Self.path) connect mbp website --window @1",
            "open \(Self.path) connect mbp website --window @2",
        ])
        #expect(elapsed >= MenuActionRunner.tabsPause)
    }

    @Test func severalTabsStopAtTheFirstThatFailsAndSayHowManyOpened() async {
        let tabs = RecordingTabs(failure: LaunchError.failed("execution error: iTerm2 got an error. (-1728)"), failFrom: 1)
        let outcome = await pausing(tabs).outcome(of: .tabs(Self.windows), title: "Open website in 3 tabs")
        #expect(tabs.events == [
            "open \(Self.path) connect mbp website --window @1",
            "pause 0.4 seconds",
            "open \(Self.path) connect mbp website --window @2",
        ])
        #expect(outcome.summary == "tabs opened: 1 of 3, then tab did not open (error -1728)")
        #expect(outcome.notice == "1 of 3 tabs opened. The tab didn't open. execution error: iTerm2 got an error. (-1728)")
    }

    /// The first failing gives exactly the notice a single tab gives today.
    @Test func whenTheFirstTabFailsTheNoticeIsASingleTabs() async {
        let denied = RecordingTabs(failure: LaunchError.automationDenied(.iterm2))
        let outcome = await pausing(denied).outcome(of: .tabs(Self.windows), title: "x")
        let single = await runner(tabs: RecordingTabs(failure: LaunchError.automationDenied(.iterm2)))
            .outcome(of: .tab(Self.windows[0]), title: "x")
        #expect(denied.events.count == 1)
        #expect(outcome.notice == single.notice)
        #expect(outcome.notice == "macOS hasn't let MacMosh control iTerm2. To allow it: System Settings > Privacy & Security > Automation.")
        #expect(outcome.summary == "tabs opened: 0 of 3, then not allowed to control the terminal app")

        let moved = MenuActionRunner(macmoshPath: Self.brokenPath,
                                     tabs: RecordingTabs(), runner: FakeRunner { _ in FakeRunner.ok() }, records: scratchTabRecords())
        let movedOutcome = await moved.outcome(of: .tabs(Self.windows), title: "x")
        #expect(movedOutcome.notice == MenuActionRunner.moveIt)
        #expect(movedOutcome.summary == "tabs opened: 0 of 3, then the app's path can't go in a tab")
    }

    @Test func tabsOpenedAnotherWayKeepTheFirstNotice() async {
        let tabs = RecordingTabs(notice: "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
        let outcome = await pausing(tabs).outcome(of: .tabs(Self.windows), title: "x")
        #expect(outcome.summary == "tabs opened: 3 (another way: 3)")
        #expect(outcome.notice == "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way.")
    }

    @Test func oneTabOpensWithNoPause() async {
        let tabs = RecordingTabs()
        let outcome = await pausing(tabs).outcome(of: .tabs([Self.windows[0]]), title: "x")
        #expect(outcome == ActionOutcome(summary: "tabs opened: 1", notice: nil))
        #expect(tabs.events == ["open \(Self.path) connect mbp website --window @1"])
    }

    @Test func noTabsOpensNothingAndDoesNotPause() async {
        let tabs = RecordingTabs()
        #expect(await pausing(tabs).outcome(of: .tabs([]), title: "x") == ActionOutcome(summary: "tabs opened: 0", notice: nil))
        #expect(tabs.events.isEmpty)
    }

    // MARK: bringing a tab forward (issue #120)

    private static let label = "9f3a1c2e9f3a1c2e"
    private static let started: Int64 = 1_800_000_000_123_456
    private static let fallback = ["connect", "mbp", "website", "--window", "@3"]
    private static let focus = MenuAction.focus(label: label, orOpen: fallback)
    private static let closed = "That tab has closed, so MacMosh opened a new one."

    /// A record store holding one record for `label`, whose process runs unless `running` says otherwise.
    private func records(tty: String = "/dev/ttys004", terminal: TabRecord.Terminal = .iterm2,
                         running: [Int32: Int64] = [4242: started]) throws -> TabRecordStore {
        let store = scratchTabRecords(running: running)
        try store.write(sampleTabRecord(label: Self.label, pid: 4242, started: Self.started, tty: tty, terminal: terminal))
        return store
    }

    private func focusing(_ tabs: RecordingTabs, _ store: TabRecordStore,
                          fake: FakeRunner = FakeRunner { _ in FakeRunner.ok() }) -> MenuActionRunner {
        MenuActionRunner(macmoshPath: Self.path, tabs: tabs, runner: fake, records: store)
    }

    @Test func aLiveTabIsBroughtForwardByItsDeviceInItsTerminal() async throws {
        let tabs = RecordingTabs(selection: .success(.selected))
        let store = try records(tty: "/dev/ttys004", terminal: .terminal)
        let fake = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await focusing(tabs, store, fake: fake).outcome(of: Self.focus, title: "vim (in a tab)")
        #expect(outcome == ActionOutcome(summary: "tab selected", notice: nil))
        #expect(tabs.events == ["select /dev/ttys004 terminal"])
        #expect(store.record(label: Self.label) != nil)
        // Not the background helper: nothing ran `macmosh`.
        #expect(fake.calls.isEmpty)
    }

    @Test func aRecordOfAnUnknownTerminalIsHandedOnAsUnknown() async throws {
        let tabs = RecordingTabs()
        _ = await focusing(tabs, try records(terminal: .unknown)).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["select /dev/ttys004 unknown"])
    }

    @Test func aTabTheTerminalCantFindIsRemovedAndOpenedAgain() async throws {
        let tabs = RecordingTabs(selection: .success(.gone))
        let store = try records()
        let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["select /dev/ttys004 iterm2", "open \(Self.path) connect mbp website --window @3"])
        #expect(tabs.titles == ["website"])
        #expect(outcome == ActionOutcome(summary: "tab gone (not in the terminal), opened a new one", notice: Self.closed))
        #expect(store.record(label: Self.label) == nil)
    }

    @Test func noRecordOpensANewTabWithoutAsking() async throws {
        let tabs = RecordingTabs()
        let outcome = await focusing(tabs, scratchTabRecords()).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["open \(Self.path) connect mbp website --window @3"])
        #expect(outcome == ActionOutcome(summary: "tab gone (no record), opened a new one", notice: Self.closed))
    }

    @Test(arguments: [[Int32: Int64](), [4242: 1_800_000_999_000_000]])
    func aRecordWhoseProcessEndedIsRemovedAndOpenedAgain(_ running: [Int32: Int64]) async throws {
        let tabs = RecordingTabs()
        let store = try records(running: running)
        let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["open \(Self.path) connect mbp website --window @3"])
        #expect(outcome == ActionOutcome(summary: "tab gone (process ended), opened a new one", notice: Self.closed))
        #expect(store.record(label: Self.label) == nil)
    }

    @Test(arguments: ["", "/dev/tty004", "/dev/ttys004; x", "/dev/ttys"])
    func aRecordWithNoUsableDeviceIsRemovedAndOpenedAgain(_ tty: String) async throws {
        let tabs = RecordingTabs()
        let store = try records(tty: tty)
        let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["open \(Self.path) connect mbp website --window @3"])
        #expect(outcome == ActionOutcome(summary: "tab gone (no terminal device), opened a new one", notice: Self.closed))
        #expect(store.record(label: Self.label) == nil)
    }

    /// A word that is not a label never names a file, so nothing is read or removed, and a new tab opens.
    @Test(arguments: ["../9f3a1c2e9f3a1c2e", "", "9F3A1C2E", "9f3a 1c2e"])
    func aWordThatIsNotALabelIsTreatedAsGone(_ word: String) async throws {
        let tabs = RecordingTabs()
        let store = try records()
        let outcome = await focusing(tabs, store).outcome(of: .focus(label: word, orOpen: Self.fallback), title: "x")
        #expect(tabs.events == ["open \(Self.path) connect mbp website --window @3"])
        #expect(outcome.summary == "tab gone (no record), opened a new one")
        #expect(store.record(label: Self.label) != nil)
    }

    /// A refusal gives the sentence opening a tab gives, word for word, and keeps the record.
    @Test func aRefusalGivesTodaysSentence() async throws {
        let tabs = RecordingTabs(selection: .failure(LaunchError.automationDenied(.iterm2)))
        let store = try records()
        let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
        let single = await runner(tabs: RecordingTabs(failure: LaunchError.automationDenied(.iterm2)))
            .outcome(of: .tab(Self.fallback), title: "x")
        #expect(outcome == single)
        #expect(outcome == ActionOutcome(summary: "not allowed to control the terminal app",
                                         notice: "macOS hasn't let MacMosh control iTerm2. To allow it: System Settings > Privacy & Security > Automation."))
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(store.record(label: Self.label) != nil)
    }

    @Test func anyOtherFailureSaysTheTabCouldntBeBroughtForward() async throws {
        let failed = RecordingTabs(selection: .failure(LaunchError.failed("execution error: iTerm2 got an error. (-1728)")))
        let store = try records()
        let outcome = await focusing(failed, store).outcome(of: Self.focus, title: "x")
        #expect(outcome == ActionOutcome(summary: "tab not selected (error -1728)",
                                         notice: "Couldn't bring that tab forward. execution error: iTerm2 got an error. (-1728)"))
        #expect(failed.events == ["select /dev/ttys004 iterm2"])
        #expect(store.record(label: Self.label) != nil)

        let slow = RecordingTabs(selection: .failure(LaunchError.failed("iTerm2 did not answer in time.")))
        #expect(await focusing(slow, try records()).outcome(of: Self.focus, title: "x")
                == ActionOutcome(summary: "tab not selected (no answer in time)",
                                 notice: "Couldn't bring that tab forward. iTerm2 did not answer in time."))

        struct Other: Error {}
        let other = RecordingTabs(selection: .failure(Other()))
        #expect(await focusing(other, try records()).outcome(of: Self.focus, title: "x")
                == ActionOutcome(summary: "tab not selected", notice: "Couldn't bring that tab forward."))
    }

    /// A select script that stopped at a step (issue #129): fixed words with the step and the error number for the
    /// log, and the usual sentence with a plain reason for the person. The record is kept.
    @Test func aStoppedStepSaysWhichStep() async throws {
        for (step, letter, reason) in [(SelectStep.a, "A", "iTerm2 couldn't un-minimize the tab's window (error -1728)."),
                                       (.b, "B", "iTerm2 couldn't bring the tab's window to the front (error -1728)."),
                                       (.c, "C", "iTerm2 couldn't select the tab (error -1728).")] {
            let tabs = RecordingTabs(selection: .failure(LaunchError.selectStopped(.iterm2, step: step, error: -1728)))
            let store = try records()
            let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
            #expect(outcome == ActionOutcome(summary: "tab not selected (step \(letter), error -1728)",
                                             notice: "Couldn't bring that tab forward. \(reason)"))
            #expect(tabs.events == ["select /dev/ttys004 iterm2"])
            #expect(store.record(label: Self.label) != nil)
        }
    }

    /// When the new tab doesn't open either, that failure is what is said.
    @Test func aFallbackThatFailsSaysWhy() async throws {
        let tabs = RecordingTabs(failure: LaunchError.failed("execution error: iTerm2 got an error. (-1728)"))
        let outcome = await focusing(tabs, scratchTabRecords()).outcome(of: Self.focus, title: "x")
        #expect(outcome == ActionOutcome(summary: "tab gone (no record), then tab did not open (error -1728)",
                                         notice: "The tab didn't open. execution error: iTerm2 got an error. (-1728)"))
        let moved = MenuActionRunner(macmoshPath: Self.brokenPath,
                                     tabs: RecordingTabs(), runner: FakeRunner { _ in FakeRunner.ok() },
                                     records: scratchTabRecords())
        #expect(await moved.outcome(of: Self.focus, title: "x").notice == MenuActionRunner.moveIt)
    }

    /// The terminal answers `gone` and the new tab doesn't open either: the record is still removed, and the
    /// notice is a single tab's.
    @Test func aGoneTabWhoseFallbackFailsIsRemovedAndSaysWhy() async throws {
        let tabs = RecordingTabs(failure: LaunchError.failed("execution error: iTerm2 got an error. (-1728)"),
                                 selection: .success(.gone))
        let store = try records()
        let outcome = await focusing(tabs, store).outcome(of: Self.focus, title: "x")
        #expect(tabs.events == ["select /dev/ttys004 iterm2", "open \(Self.path) connect mbp website --window @3"])
        #expect(outcome == ActionOutcome(summary: "tab gone (not in the terminal), then tab did not open (error -1728)",
                                         notice: "The tab didn't open. execution error: iTerm2 got an error. (-1728)"))
        #expect(store.record(label: Self.label) == nil)
    }

    @Test func aFallbackOpenedAnotherWaySaysBoth() async throws {
        let other = "macOS hasn't let MacMosh control iTerm2, so the tab was opened another way."
        let outcome = await focusing(RecordingTabs(notice: other), scratchTabRecords()).outcome(of: Self.focus, title: "x")
        #expect(outcome == ActionOutcome(summary: "tab gone (no record), opened a new one another way",
                                         notice: "\(Self.closed) \(other)"))
    }

    // MARK: a tab opened a moment ago (review of #127)

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A store with one live record, opened `ago` seconds before `now`, asked with `target`.
    private func fresh(asked: String = "@3", target: String? = "window", desk: String = "website",
                       workhorse: String = "mbp", ago: TimeInterval = 5,
                       running: [Int32: Int64] = [4242: started]) throws -> TabRecordStore {
        let store = scratchTabRecords(running: running)
        var record = sampleTabRecord(label: Self.label, workhorse: workhorse, desk: desk, askedWindow: asked,
                                     pid: 4242, started: Self.started, openedAt: Self.now.addingTimeInterval(-ago))
        record.target = target
        try store.write(record)
        return store
    }

    private func clocked(_ tabs: RecordingTabs, _ store: TabRecordStore) -> MenuActionRunner {
        MenuActionRunner(macmoshPath: Self.path, tabs: tabs, runner: FakeRunner { _ in FakeRunner.ok() },
                         records: store, pause: { tabs.note("pause \($0)") }, now: { Self.now })
    }

    /// The menu still offers the window until a check sees the new tab; a second click goes to that tab.
    @Test func aWindowWithATabOpenedAMomentAgoIsBroughtForwardNotOpenedAgain() async throws {
        let tabs = RecordingTabs()
        let outcome = await clocked(tabs, try fresh()).outcome(of: .tab(Self.fallback), title: "vim")
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(outcome == ActionOutcome(summary: "tab already open, selected", notice: nil))
    }

    @Test func inSeveralTabsAWindowWithAFreshTabIsBroughtForwardAndCounted() async throws {
        let tabs = RecordingTabs()
        let outcome = await clocked(tabs, try fresh(asked: "@2")).outcome(of: .tabs(Self.windows), title: "Open website in 3 tabs")
        #expect(tabs.events == [
            "open \(Self.path) connect mbp website --window @1",
            "pause 0.4 seconds",
            "select /dev/ttys004 iterm2",
            "pause 0.4 seconds",
            "open \(Self.path) connect mbp website --window @3",
        ])
        #expect(outcome == ActionOutcome(summary: "tabs opened: 3 (already open: 1)", notice: nil))
    }

    @Test func aFreshViewTabIsBroughtForwardByASecondViewClick() async throws {
        let tabs = RecordingTabs()
        let store = try fresh(asked: "", target: "view", desk: "garden")
        let outcome = await clocked(tabs, store).outcome(of: .tab(["connect", "mbp", "garden", "--view"]), title: "Open garden")
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(outcome.summary == "tab already open, selected")
    }

    /// Only a tab made by the same option, workhorse and desk, still running, younger than `DeskTabs.freshFor`.
    @Test(arguments: [
        ("@4", "window", "website", "mbp", 5.0, true),      // another window
        ("", "new-window", "garden", "mbp", 5.0, true),     // a New window tab is not the desk's view
        ("", nil, "garden", "mbp", 5.0, true),              // an older record says nothing of its option
        ("", "view", "website", "mbp", 5.0, true),          // another desk
        ("", "view", "garden", "attic", 5.0, true),         // another workhorse
        ("", "view", "garden", "mbp", 121.0, true),         // too old: the report has it by now
        ("", "view", "garden", "mbp", 5.0, false),          // its process has ended
    ] as [(String, String?, String, String, TimeInterval, Bool)])
    func anyOtherRecordLetsTheTabOpen(_ c: (String, String?, String, String, TimeInterval, Bool)) async throws {
        let tabs = RecordingTabs()
        let store = try fresh(asked: c.0, target: c.1, desk: c.2, workhorse: c.3, ago: c.4,
                              running: c.5 ? [4242: Self.started] : [:])
        let asked = c.0 == "@4" ? Self.fallback : ["connect", "mbp", "garden", "--view"]
        let outcome = await clocked(tabs, store).outcome(of: .tab(asked), title: "x")
        #expect(tabs.events == ["open \(Self.path) \(asked.joined(separator: " "))"])
        #expect(outcome.summary == "tab opened")
    }

    @Test func aNewWindowClickAlwaysOpensATab() async throws {
        let tabs = RecordingTabs()
        let store = try fresh(asked: "", target: "new-window")
        _ = await clocked(tabs, store).outcome(of: .tab(["connect", "mbp", "website", "--new-window"]), title: "New window")
        #expect(tabs.events == ["open \(Self.path) connect mbp website --new-window"])
    }

    /// The fresh tab has gone from the terminal: its record goes, and the tab opens as asked.
    @Test func aFreshTabTheTerminalCantFindIsRemovedAndTheTabOpens() async throws {
        let tabs = RecordingTabs(selection: .success(.gone))
        let store = try fresh()
        let outcome = await clocked(tabs, store).outcome(of: .tab(Self.fallback), title: "vim")
        #expect(tabs.events == ["select /dev/ttys004 iterm2", "open \(Self.path) connect mbp website --window @3"])
        #expect(outcome.summary == "tab opened")
        #expect(store.record(label: Self.label) == nil)
    }

    /// A fresh tab whose select stopped at a step says so as a focus does, and opens nothing.
    @Test func aFreshTabWhoseSelectStoppedSaysWhichStep() async throws {
        let tabs = RecordingTabs(selection: .failure(LaunchError.selectStopped(.iterm2, step: .b, error: -1719)))
        let store = try fresh()
        let outcome = await clocked(tabs, store).outcome(of: .tab(Self.fallback), title: "vim")
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(outcome == ActionOutcome(summary: "tab not selected (step B, error -1719)",
                                         notice: "Couldn't bring that tab forward. iTerm2 couldn't bring the tab's window to the front (error -1719)."))
        #expect(store.record(label: Self.label) != nil)
    }

    /// A focus whose own tab has gone goes to a fresh tab on the same window rather than opening a third.
    @Test func aFocusFallbackGoesToAFreshTabOnTheSameWindow() async throws {
        let tabs = RecordingTabs()
        let outcome = await clocked(tabs, try fresh()).outcome(of: .focus(label: "0123456789abcdef", orOpen: Self.fallback),
                                                                title: "vim (in a tab)")
        #expect(tabs.events == ["select /dev/ttys004 iterm2"])
        #expect(outcome == ActionOutcome(summary: "tab gone (no record), selected another tab on its window", notice: nil))
    }

    @Test func theTabTitleIsTheDeskForConnect() {
        #expect(MenuActionRunner.tabTitle(for: ["connect", "mbp", "website"]) == "website")
        #expect(MenuActionRunner.tabTitle(for: ["restart", "mbp"]) == "restart")
        #expect(MenuActionRunner.tabTitle(for: ["pair"]) == "pair")
        #expect(MenuActionRunner.tabTitle(for: ["connect", "mbp"]) == "connect")
        #expect(MenuActionRunner.tabTitle(for: []) == "macmosh")
    }
}
