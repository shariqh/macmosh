import Combine
import Foundation

/// Builds the menu and refreshes it; the menu's view reads it through `MenuOnScreen`, which holds it still
/// while it is open with a submenu. All logic the app needs that can be tested lives here, not in a view.
@MainActor
public final class MenuRefresher: ObservableObject {
    @Published public private(set) var menu: MenuLines
    /// The last sentence from an action, shown as the menu's first line until the next action.
    @Published public private(set) var notice: String?
    /// What the checks have read of each Mac's script, This Mac's included, and whose update failed (issue #253); the
    /// menu reads the failures. Set only at the end of a round, with the menu, so a copy's end shows from the next
    /// round's end (Ruling 5).
    @Published public private(set) var scripts = ScriptsSeen()

    // What the checks found, kept for the window (main window design, section 7.2). The menu reads
    // none of it: it is built from each check's own results, as before.

    /// The last real result for each workhorse on the list, by id. A check that comes back still
    /// running leaves the one before in place.
    @Published public private(set) var latest: [String: CheckResult] = [:]
    /// The last Ready result for each workhorse on the list, by id, kept while it is in another state.
    @Published public private(set) var lastReady: [String: CheckResult] = [:]
    /// The workhorses being checked. A check asks every one at once, so every id goes in when a check
    /// starts; each leaves when it answers, and one still being checked when the time is up stays in.
    @Published public private(set) var checking: Set<String> = []
    /// True from the start of a refresh until it ends, the one run after it included.
    @Published public private(set) var isRefreshing = false
    /// The workhorses shown as "Waiting for the desk server" (issue #88). Like `latest` and
    /// `lastReady`, it is left as it was when the saved list can't be read.
    @Published public private(set) var waitingForDeskServer: Set<String> = []
    /// What the menu's last build knew about this Mac's tabs: the live records, the terminal and the time it was
    /// given (issue #134). The window's board is built from these, so it reads no record itself and makes the
    /// menu's choices. nil until the first build.
    @Published public private(set) var tabsSeen: TabsSeen?
    /// By workhorse id, what the window's last desk action on it said (main window design, section 7.2): its
    /// result line. Set only by `finishWindowAction`.
    @Published public private(set) var results: [String: String] = [:]
    /// By workhorse id, whether that action worked (look design 6.3): beside `results`, set with it.
    @Published public private(set) var resultKinds: [String: ResultKind] = [:]
    /// How many checks have ended since the app started, whatever they found. The window waits on it for the
    /// check after its action (`WindowActionRunner`), which a steady stream of checks can't hold up.
    @Published public private(set) var checksDone = 0
    /// By workhorse id, the desks that ended (main window design, section 7.1 C): `EndedDeskTracker`, fed from
    /// every check here, so it keeps track while the window is closed. Memory only; the menu never reads it.
    @Published public private(set) var ended: [String: [EndedDesk]] = [:]
    /// The one sentence a failed first install of This Mac's script leaves (design #136, part 9): nil, or
    /// `LocalInstaller.couldntSetUp`. A good install clears it, and so does a round that finds the script there or
    /// that has This Mac off the list.
    @Published public private(set) var thisMacProblem: String?

    private let load: @Sendable () throws -> [Workhorse]
    private let gather: @Sendable ([Workhorse]) async -> [Gathered]
    private let save: @Sendable (CheckResult) -> Void
    private let log: @Sendable (String) -> Void
    private let pause: @Sendable (Duration) async -> Void
    /// This Mac's tab records, cleared after each good report (`TabRecordSweep`); nil clears nothing.
    private let tabRecords: TabRecordStore?
    private let now: @Sendable () -> Date
    /// Where a tab the menu opens will open (`TabOpener.terminal`), asked at each refresh off the main actor.
    private let tabTerminal: @Sendable () -> TerminalApp
    private var sweep = TabRecordSweep()
    /// The last "menu refreshed" line written, so that a check that changes nothing writes nothing.
    private var lastRefreshLine: String?
    private var refreshAgain = false
    /// By workhorse id, how many checks in a row found it out of reach; sets the wait in `runInBackground`. One count
    /// for each, so a remote Mac that is always off does not take the second look away from the others (issue #299).
    private var missesInARow: [String: Int] = [:]
    /// Which workhorses have just been logged in to and are given a minute to start their desk server (issue #88).
    private var deskServerWait = DeskServerWait()
    private var endedTracker = EndedDeskTracker()
    /// Sends the app's script to a Mac: a remote Mac at an address, This Mac through `LocalInstaller.update`
    /// (`scriptCopier`); nil sends nothing.
    private let copyScript: (@Sendable (Workhorse, String) async -> ScriptCopyOutcome)?
    /// The script version this app carries, which the scripts on the remote Macs and on This Mac are compared with.
    private let appScriptVersion: String
    private var scriptUpdates = ScriptUpdates()
    /// How many rounds have loaded the list since the app started; a round's number is the count once it is in.
    private var roundsStarted = 0
    /// Each copy still running, by its order's `serial`, so that two copies for one Mac are both kept.
    /// A copy's task removes itself when its end has reached `scriptUpdates`; nothing else removes or cancels one.
    private var copies: [Int: Task<Void, Never>] = [:]
    /// Puts the script and its login agent on This Mac while This Mac is listed (design #136, part 9); nil does
    /// nothing.
    private let thisMacSetup: LocalInstaller?
    /// When a failed setup step on This Mac is tried again.
    private var thisMacRetry = LocalSetupRetry()
    /// The `install-agent` run under way, in a task of its own: one at a time, and no round waits for it (Ruling 8).
    private var thisMacAgent: Task<Void, Never>?
    /// The round whose check gave This Mac's `latest` result, and the first round whose check started after the last
    /// good `install-agent` ended. A report from an earlier round may still say the agent is missing; acting on it
    /// would install the agent again while it is there (Review Focus 1).
    private var thisMacReportRound = 0
    private var thisMacAgentJudgedFrom = 0

    /// How long to wait before looking again at a workhorse that has just stopped answering.
    static let secondLook: Duration = .seconds(5)

    /// `load` reads the saved list, `gather` checks the workhorses, and `save` keeps what a report
    /// taught about one of them. Until the first refresh the menu is one line, `Checking…`.
    /// `log` takes the lines of `MenuLog`; the real one writes them to the Mac's system log.
    /// `pause` is how the wait before a second look is done; with none it is `Task.sleep`, and tests pass one
    /// that doesn't wait.
    /// `tabRecords` are the tab records to clear after good reports, with `now` the time that counts; the live
    /// ones, with `tabTerminal`'s answer, go into each menu (issue #124).
    /// `copyScript` sends the app's script to a Mac whose script is older (issue #253), This Mac included; with none,
    /// the default, nothing is sent and the versions read are still kept. `appScriptVersion` is the version compared with.
    /// `thisMacSetup` puts the script and the login agent on This Mac before each round's checks, while the list holds
    /// This Mac; with none, the default, nothing is written on this Mac.
    public init(load: @escaping @Sendable () throws -> [Workhorse],
                gather: @escaping @Sendable ([Workhorse]) async -> [Gathered],
                save: @escaping @Sendable (CheckResult) -> Void,
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) },
                pause: (@Sendable (Duration) async -> Void)? = nil,
                tabRecords: TabRecordStore? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                tabTerminal: @escaping @Sendable () -> TerminalApp = { .iterm2 },
                copyScript: (@Sendable (Workhorse, String) async -> ScriptCopyOutcome)? = nil,
                appScriptVersion: String = HostScript.version,
                thisMacSetup: LocalInstaller? = nil) {
        self.load = load
        self.gather = gather
        self.save = save
        self.log = log
        // The real wait is written here, not as a default argument, so that only MacMoshKit compiles it. An open
        // Swift report (swiftlang/swift issue 92017) says each module that leaves out an async closure default
        // argument gets its own copy, and the copies can disagree. That this caused the abort in #180 is likely,
        // not proven.
        self.pause = pause ?? { try? await Task.sleep(for: $0) }
        self.tabRecords = tabRecords
        self.now = now
        self.tabTerminal = tabTerminal
        self.copyScript = copyScript
        self.appScriptVersion = appScriptVersion
        self.thisMacSetup = thisMacSetup
        self.menu = MenuLines(symbol: MenuModel.stillCheckingSymbol,
                              entries: [MenuEntry(id: "top:checking", title: "Checking…")])
    }

    /// Loads the list, checks every workhorse, saves what the reports changed and builds the menu.
    /// A saved list that can't be read gives a menu with the warning symbol and one line saying so.
    /// Never two at once: a refresh asked for while one is running returns at once and is
    /// remembered, and exactly one more refresh runs right after the current one, however many were
    /// asked for. That keeps the check that follows an action from being lost to one already in flight.
    public func refresh() async {
        if isRefreshing {
            refreshAgain = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            await refreshOnce()
        } while refreshAgain
    }

    private func refreshOnce() async {
        defer { checksDone += 1 }
        let load = self.load
        let list: [Workhorse]
        do {
            list = try await Task.detached { try load() }.value
        } catch {
            if !checking.isEmpty { checking = [] }
            menu = MenuLines(symbol: "exclamationmark.triangle",
                             entries: [MenuEntry(id: "top:unreadable", title: StatusFormat.storeMessage(error))])
            missesInARow = [:]
            logRefresh(MenuLog.listUnreadable)
            return
        }
        roundsStarted += 1
        let round = roundsStarted

        // Written only when it changes. That saves a redraw only when nothing changed: in the usual
        // run `checking` goes from empty to every id here and back to empty in `keep`.
        let all = Set(list.map(\.id))
        if checking != all { checking = all }
        // Before the checks, so this round's check reads what the setup did (design #136, part 9).
        await setUpThisMac(listed: list.contains(where: \.isThisMac))
        var gathered = await gather(list)
        // One check that can't reach a workhorse is not news yet: a Mac that has just woken has no
        // network for a moment (issue #83). So the first miss gets a second look a few seconds
        // later, and the menu keeps what it showed until then. A miss that follows a miss is
        // shown at once. Each workhorse has its own count, so another one that stays off changes nothing.
        if PollSchedule.hasNewMiss(gathered, before: missesInARow) {
            await pause(Self.secondLook)
            gathered = await gather(list)
        }
        missesInARow = PollSchedule.missesInARow(after: gathered, before: missesInARow)
        let save = self.save
        let checked: [CheckResult] = gathered.compactMap {
            if case .checked(let result) = $0 { return result }
            return nil
        }
        // The saved list is written under a file lock, so it is done off the main thread, and on a thread of its own
        // rather than Swift's shared pool: the save waits on the lock while another writer holds it (issue #459).
        await awaitOnOwnThread { for result in checked { save(result) } }
        let now = self.now()
        let tabs = await tabsOnThisMac(after: gathered, now: now)
        // From here to the menu there is no wait, so the window's board takes the new results and the tabs
        // that go with them in the same turn of the main actor.
        keep(gathered, list: list)
        if gathered.contains(where: { if case .checked(let r) = $0 { return r.workhorse.isThisMac }; return false }) {
            thisMacReportRound = round
        }
        let (orders, lines) = scriptUpdates.take(checked, round: round, onList: all, appVersion: appScriptVersion,
                                                 copies: copyScript != nil, now: now)
        for line in lines { log(line) }
        let seen = TabsSeen(tabs: tabs, at: now)
        if tabsSeen != seen { tabsSeen = seen }
        let waiting = deskServerWait.update(gathered)
        if waitingForDeskServer != waiting { waitingForDeskServer = waiting }
        endedTracker.take(gathered, waiting: waiting, onList: Set(list.map(\.id)))
        publishEnded()
        // `scripts` and the menu one after the other, so the menu and the board change together (Ruling 5).
        if scripts != scriptUpdates.seen { scripts = scriptUpdates.seen }
        menu = MenuModel.build(gathered, waitingForDeskServer: waiting, tabs: tabs, updateFailed: scripts.failed,
                               now: now)
        logRefresh(MenuLog.refreshed(menu, workhorses: list.count))
        // Each copy in a task of its own: the round never waits for one (Ruling 5).
        if let copyScript { for order in orders { startCopy(order, with: copyScript) } }
    }

    /// Sends one ordered copy in its own task. Whatever the copy answers, its end is handed to `scriptUpdates` on
    /// the main actor with the order's own `serial`, and with the number of the first round to start after it, read
    /// when it ends: a round already under way then does not judge it (Ruling 6). It does not set `scripts`; the
    /// next round's end shows it. The task holds the refresher until then, and nothing cancels it.
    private func startCopy(_ order: ScriptCopyOrder,
                           with copyScript: @escaping @Sendable (Workhorse, String) async -> ScriptCopyOutcome) {
        copies[order.serial] = Task { @MainActor in
            let outcome = await copyScript(order.workhorse, order.address)
            let lines = self.scriptUpdates.copyEnded(id: order.workhorse.id, serial: order.serial, outcome: outcome,
                                                     nextRound: self.roundsStarted + 1, now: self.now())
            for line in lines { self.log(line) }
            self.copies[order.serial] = nil
        }
    }

    /// Waits for every copy started so far (tests).
    func copiesEnded() async {
        for task in Array(copies.values) { await task.value }
    }

    /// This Mac's setup step for one round (design #136, part 9; Rulings 6 and 8): chosen from a look at the script
    /// file and tmux, taken on a thread of its own, and This Mac's result from the round before. The first install is
    /// awaited here, on a thread of its own; `install-agent` runs in a task of its own. A failed step is tried again as
    /// `LocalSetupRetry` says. With This Mac off the list, or no installer, nothing is looked at or written.
    private func setUpThisMac(listed: Bool) async {
        guard listed, let setup = thisMacSetup else {
            if thisMacProblem != nil { thisMacProblem = nil }
            // Put back on the list, This Mac starts afresh: a failure from before would hold up the round it asks for.
            thisMacRetry = LocalSetupRetry()
            return
        }
        let (scriptExists, tmuxFound) = await awaitOnOwnThread {
            (setup.look.scriptExists(setup.paths), setup.look.tmuxPath(setup.paths) != nil)
        }
        if scriptExists, thisMacProblem != nil { thisMacProblem = nil }
        let step = LocalInstaller.step(scriptExists: scriptExists, tmuxFound: tmuxFound,
                                       last: latest[Workhorse.thisMacID])
        if step == .installAgent, thisMacAgent != nil || thisMacReportRound < thisMacAgentJudgedFrom { return }
        // Only a step that runs is asked about: asking about `.nothing` would drop a failing step's record, and a round
        // with no report gives `.nothing`.
        if step == .firstInstall || step == .installAgent, !thisMacRetry.mayTry(step, now: now()) { return }
        switch step {
        case .firstInstall:
            let ok = await awaitOnOwnThread { () -> Bool in
                do {
                    try setup.firstInstall()
                    return true
                } catch {
                    return false
                }
            }
            thisMacRetry.ended(.firstInstall, ok: ok, now: now())
            let problem = ok ? nil : LocalInstaller.couldntSetUp
            if thisMacProblem != problem { thisMacProblem = problem }
            if ok { startThisMacAgent(setup) }
        case .installAgent:
            startThisMacAgent(setup)
        case .nothing, .waitForTmux:
            break
        }
    }

    /// Runs `install-agent` on This Mac in a task of its own, unless one is running. Its 30 seconds exceed a round's
    /// budget, so no round waits for it (Ruling 8). A good run sets the first round whose check can show the agent.
    private func startThisMacAgent(_ setup: LocalInstaller) {
        guard thisMacAgent == nil else { return }
        thisMacAgent = Task { @MainActor in
            let ok = await setup.installAgent()
            self.thisMacRetry.ended(.installAgent, ok: ok, now: self.now())
            if ok { self.thisMacAgentJudgedFrom = self.roundsStarted + 1 }
            self.thisMacAgent = nil
        }
    }

    /// Waits for This Mac's `install-agent` run, if one is under way (tests).
    func thisMacSetupEnded() async {
        await thisMacAgent?.value
    }

    /// Where the tracker's copy goes: This Mac's to `LocalInstaller.update`, which needs no address, and every other
    /// Mac's to `HostInstaller.replaceScript` at the address that answered (design #136, part 9).
    nonisolated static func scriptCopier(remote: HostInstaller, local: LocalInstaller)
        -> @Sendable (Workhorse, String) async -> ScriptCopyOutcome {
        { w, address in
            w.isThisMac ? await local.update() : await remote.replaceScript(on: w, address: address)
        }
    }

    /// Takes in one check's results: each answer replaces that workhorse's `latest` (and its
    /// `lastReady`, when Ready) and takes it out of `checking`. A workhorse no longer on the list is forgotten.
    private func keep(_ gathered: [Gathered], list: [Workhorse]) {
        let ids = Set(list.map(\.id))
        var latest = self.latest.filter { ids.contains($0.key) }
        var lastReady = self.lastReady.filter { ids.contains($0.key) }
        var checking = self.checking
        for case .checked(let result) in gathered {
            let id = result.workhorse.id
            latest[id] = result
            if case .ready = result.state { lastReady[id] = result }
            checking.remove(id)
        }
        if self.latest != latest { self.latest = latest }
        if self.lastReady != lastReady { self.lastReady = lastReady }
        if self.checking != checking { self.checking = checking }
    }

    /// This Mac's tabs for the menu: removes the tab records `TabRecordSweep` says to, after the good reports
    /// among `gathered`, then hands on the records still live and where a new tab opens. The files are read
    /// and removed, and the terminal asked, off the main thread; "last seen" is kept here, in memory.
    private func tabsOnThisMac(after gathered: [Gathered], now: Date) async -> TabsOnThisMac {
        let store = tabRecords, terminal = tabTerminal
        let reports = TabRecordSweep.reports(gathered)
        let before = sweep
        let (after, cleared, tabs) = await Task.detached { () -> (TabRecordSweep, Int, TabsOnThisMac) in
            guard let store else { return (before, 0, TabsOnThisMac(records: [], terminal: terminal())) }
            var sweep = before
            let all = store.records()
            var labels: [String] = []
            if !reports.isEmpty {
                labels = sweep.clear(all, reports: reports, isLive: store.isLive, now: now)
                for label in labels { store.remove(label: label) }
            }
            let gone = Set(labels)
            let live = all.filter { !gone.contains($0.label) && store.isLive($0) }
            return (sweep, labels.count, TabsOnThisMac(records: live, terminal: terminal()))
        }.value
        sweep = after
        if cleared > 0 { log(MenuLog.recordsCleared(cleared)) }
        return tabs
    }

    /// The checks repeat every 30 seconds or so; only a change is worth a line.
    private func logRefresh(_ line: String) {
        if line == lastRefreshLine { return }
        lastRefreshLine = line
        log(line)
    }

    /// The menu was opened: says so in the log and checks again, so what is shown is fresh.
    public func menuOpened() async {
        log(MenuLog.opened)
        await refresh()
    }

    /// Refreshes, waits as long as `PollSchedule` says, and does it again, until the task is cancelled.
    /// `sleep` is how the waiting is done; tests pass a stand-in that doesn't wait.
    public func runInBackground(sleep: @escaping @Sendable (Duration) async -> Void) async {
        while !Task.isCancelled {
            await refresh()
            if Task.isCancelled { break }
            await sleep(PollSchedule.delay(missesInARow: PollSchedule.newestMisses(missesInARow)))
        }
    }

    /// Does what a menu item asks, keeps the sentence it gives back as the `notice`, and checks again.
    /// The notice from the action before is cleared first. An item is a line.
    public func perform(_ item: MenuItem, using actions: MenuActionRunner) async {
        await perform(item.action, title: item.title, from: .line, using: actions)
    }

    /// The same for one action and the title of its line or row: a row's primary action (`.row`), or a line
    /// (`.line`), which the log says. An action that shows a Mac's page (look step 7) is logged and does nothing
    /// more here: the window shows the page, which shows the notice (so it stays), and a window that opens asks
    /// for a check of its own.
    ///
    /// It gives back this action's own sentence, nil when it said nothing: by the time the check has ended, another
    /// action may have changed the notice (issue #301).
    @discardableResult
    public func perform(_ action: MenuAction, title: String, from click: MenuClick,
                        using actions: MenuActionRunner) async -> String? {
        if action.shownPage != nil {
            log(MenuLog.asked(action, from: click))
            log(MenuLog.finished(action, summary: "nothing to run"))
            return nil
        }
        notice = nil
        log(MenuLog.asked(action, from: click))
        let outcome = await actions.outcome(of: action, title: title)
        log(MenuLog.finished(action, summary: outcome.summary))
        notice = outcome.notice.map { named($0, after: action) }
        await refresh()
        return outcome.notice
    }

    /// A failed `screen` run's notice, with the name of the remote Mac it is about in front (issue #293): the menu and
    /// every page of the window show it, so it says which Mac. The log keeps no name. Any other action's notice, or one
    /// about a Mac the app has no check for, is left as it is.
    private func named(_ notice: String, after action: MenuAction) -> String {
        guard case .run(let arguments) = action, arguments.count == 2, arguments[0] == "screen",
              let name = (latest[arguments[1]] ?? lastReady[arguments[1]])?.workhorse.name else { return notice }
        return StatusFormat.named(name, notice)
    }

    /// A window action on that workhorse ended (main window design, section 7.2): `result` becomes its result
    /// line in the window and the menu's notice, so the menu says it too if the window was closed meanwhile.
    /// This and `perform` are the only places the notice is set. `kind` says whether it worked; it is set first, so
    /// the window has it by the time the sentence arrives.
    public func finishWindowAction(id: String, result: String, kind: ResultKind) {
        resultKinds[id] = kind
        results[id] = result
        notice = result
    }

    // MARK: Ended desks (step 5), for `WindowActionRunner`

    /// The window is about to remove or rename that desk: it never shows as ended (`EndedDeskTracker`).
    public func expectGone(id: String, desk: String) {
        endedTracker.expectGone(workhorse: id, desk: desk)
    }

    /// That removal or rename failed, or the check after it has landed.
    public func stopExpecting(id: String, desk: String) {
        endedTracker.stopExpecting(workhorse: id, desk: desk)
    }

    /// Takes the ended desk off the list: Forget, or Start again worked.
    public func forgetEnded(id: String, desk: String) {
        endedTracker.forget(workhorse: id, desk: desk)
        publishEnded()
    }

    /// Start again made that ended desk again from `definition`; the call returned at `at`. The entry leaves the list,
    /// and the desk counts as seen open then (`EndedDeskTracker.startedAgain`).
    public func startedAgain(id: String, desk: String, definition: HostStatus.Definition, at: Date) {
        endedTracker.startedAgain(workhorse: id, desk: desk, definition: definition, at: at)
        publishEnded()
    }

    /// Start again on that ended desk didn't work: it stays listed, with `reason`. `unsureSince`, after a timeout:
    /// when the call returned (`EndedDeskTracker.failed`).
    public func endedFailed(id: String, desk: String, reason: String, unsureSince: Date? = nil) {
        endedTracker.failed(workhorse: id, desk: desk, reason: reason, unsureSince: unsureSince)
        publishEnded()
    }

    private func publishEnded() {
        if ended != endedTracker.ended { ended = endedTracker.ended }
    }

    /// The real thing: this Mac's saved list and folders, the real checks with a 20-second budget,
    /// and `WorkhorseStore.absorb` to keep what the reports teach. With no workhorses saved it
    /// makes no ssh call at all. The only refresher that sends a Mac the app's script (Ruling 13), a remote Mac's over
    /// ssh and This Mac's through `LocalInstaller.update`, and the only one that sets up This Mac's (design #136, part
    /// 9), which it does only while the list holds This Mac.
    public static func standard() -> MenuRefresher {
        let paths = Paths.standard()
        let store = WorkhorseStore(paths: paths)
        let runner = ProcessRunner()
        let checker = StatusChecker(runner: runner, paths: paths, hints: SystemHints(runner: runner))
        let installer = HostInstaller(runner: runner, paths: paths)
        let local = LocalInstaller(paths: paths, runner: runner)
        return MenuRefresher(
            load: { try WorkhorseList.load(store, includeThisMac: false) },
            gather: { list in await MenuData.gather(list, checker: checker, budget: .seconds(20)) },
            save: { try? store.absorb($0) },
            tabRecords: TabRecordStore(paths: paths),
            tabTerminal: {
                TabOpener.terminal(settings: (try? store.loadSettings()) ?? AppSettings(),
                                   fileExists: { FileManager.default.fileExists(atPath: $0) })
            },
            copyScript: scriptCopier(remote: installer, local: local),
            thisMacSetup: local)
    }
}

/// Tells a login that has just happened from a desk server that stays down (issue #88).
///
/// Right after a login the workhorse's report has a console user and no desk server, because the
/// login agent hasn't started it yet. `StateResolver` calls that `notSetUp(.deskServerDown)`, and the
/// menu used to offer a fix for something that fixes itself. The result of the check is not changed:
/// this only decides, for the menu, which workhorses to show as waiting for a minute.
///
/// A wait begins on a check that finds the desk server down with the login agent installed, when the
/// check before it in this run of the app found nobody logged in or couldn't tell (or there was none).
/// It lasts while later checks say the same, for less than `limit` after the check that began it.
/// It uses each result's `checkedAt`, so it needs no clock.
struct DeskServerWait {
    /// How long after the first such check the menu waits before it says "Desk server is off".
    static let limit: TimeInterval = 60
    private var last: [String: WorkhorseState] = [:]   // what the last finished check found, by id
    private var since: [String: Date] = [:]            // when a wait began, by id, only while waiting

    /// Takes one refresh's results and returns the ids to show as "Waiting for the desk server".
    /// `.stillChecking` entries leave that workhorse's memory as it was.
    mutating func update(_ gathered: [Gathered]) -> Set<String> {
        var waiting: Set<String> = []
        for entry in gathered {
            guard case .checked(let r) = entry else { continue }
            let id = r.workhorse.id
            let before = last[id]
            last[id] = r.state
            guard r.state == .notSetUp(.deskServerDown), r.status?.agentInstalled == true else {
                since[id] = nil
                continue
            }
            if since[id] == nil, Self.mayBegin(after: before) { since[id] = r.checkedAt }
            if let began = since[id] {
                let elapsed = r.checkedAt.timeIntervalSince(began)
                if elapsed >= 0, elapsed < Self.limit {   // a clock set back ends the wait
                    waiting.insert(id)
                } else {
                    since[id] = nil
                }
            }
        }
        return waiting
    }

    /// Nobody logged in, or no way to tell, or no earlier check: a login may have just happened.
    private static func mayBegin(after before: WorkhorseState?) -> Bool {
        switch before {
        case nil, .waitingForLogin?, .locked?, .cantReach?: return true
        default: return false
        }
    }
}
