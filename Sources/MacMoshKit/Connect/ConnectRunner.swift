import Foundation

/// Opens a desk in this terminal tab: says what is about to happen, names the tab, hands the terminal
/// to ssh or mosh and, in Tabs mode, tries again while the connection drops (design 5.4, 7.2). For This Mac (#136)
/// it says nothing first and hands the terminal to the script's `attach`, run directly on this Mac.
public struct ConnectRunner: Sendable {
    /// How long to wait before trying again after a drop (sitting 1, item 4).
    static let retryAfter: Duration = .seconds(3)
    /// ssh's exit code for a connection that failed or dropped.
    static let connectionLost: Int32 = 255

    private let interactive: InteractiveRunner
    private let sleep: @Sendable (Duration) async -> Void
    private let checkNow: @Sendable () async -> CheckResult

    /// `checkNow` is a fresh check of the workhorse; `sleep` waits between tries (tests pass one that returns at once).
    public init(interactive: InteractiveRunner, sleep: @escaping @Sendable (Duration) async -> Void,
                checkNow: @escaping @Sendable () async -> CheckResult) {
        self.interactive = interactive
        self.sleep = sleep
        self.checkNow = checkNow
    }

    /// For a fresh check that gives only the state, so it names no address that answered.
    public init(interactive: InteractiveRunner, sleep: @escaping @Sendable (Duration) async -> Void,
                stateNow: @escaping @Sendable () async -> WorkhorseState) {
        self.init(interactive: interactive, sleep: sleep, checkNow: { Self.result(await stateNow(), nil) })
    }

    // MARK: - run

    /// Says the intro unless it is empty (This Mac's is), prints the tab's name, hands over the terminal and, with
    /// `retryOnDrop`, runs it again after each exit code 255 while the workhorse is Ready or can't be reached. Any
    /// other state (a different key, a locked disk, nobody logged in) stops the loop with that state's words. Any
    /// non-zero end leaves the tab open with the reason and waits for a key.
    public func run(_ plan: ConnectPlan, title: String, ui: Interaction) async -> Int32 {
        await run(plan, title: title, workhorse: nil, ui: ui)
    }

    /// `connectionEnded` runs once the connection is over for good, before the tab says why and waits for a key.
    /// `replan` gives the plan for a fresh check that is Ready, or nil to keep the one in use.
    func run(_ plan: ConnectPlan, title: String, workhorse: Workhorse?, ui: Interaction,
             replan: (CheckResult) -> ConnectPlan? = { _ in nil },
             connectionEnded: () -> Void = {}) async -> Int32 {
        var plan = plan
        // This Mac's plan has no intro, and saying an empty one would print a blank line.
        if !plan.intro.isEmpty { ui.say(plan.intro) }
        ui.say(TabTitle.escape(title))
        var code = await interactive.runAttached(plan.argv, environment: plan.environment)
        while plan.retryOnDrop, code == Self.connectionLost {
            ui.say("Connection lost. Trying again in 3 seconds…")
            await sleep(Self.retryAfter)
            let fresh = await checkNow()
            let state = fresh.state
            switch state {
            case .ready, .cantReach:
                // A check is Ready at the first address that gets through (issue 290), which need not be
                // the one this tab dialled before.
                if case .ready = state, let next = replan(fresh) { plan = next }
                code = await interactive.runAttached(plan.argv, environment: plan.environment)
            default:
                connectionEnded()
                let result = Self.result(state, workhorse)
                ui.say(StatusFormat.headline(result))
                return ui.finish(code, reason: StatusFormat.hint(result))
            }
        }
        connectionEnded()
        return ui.finish(code, reason: Self.reason(for: code, tool: plan.argv.first, desk: title, workhorse: workhorse))
    }

    /// The workhorse script's exit code for "no such desk", which ssh hands on as its own.
    static let noSuchDesk: Int32 = 4

    private static func reason(for code: Int32, tool: String?, desk: String, workhorse: Workhorse?) -> String {
        if let workhorse, workhorse.isThisMac {
            // The script ran here: no connection was made, so none could fail or drop.
            if code == noSuchDesk {
                return "\(workhorse.name) has no desk named \(desk) now. If it was renamed or removed, open it again from the menu."
            }
            return "\(desk) ended with exit code \(code)."
        }
        let name = tool.map { ($0 as NSString).lastPathComponent } ?? "The connection"
        var sentence = "\(name) ended with exit code \(code)."
        if code == connectionLost {
            sentence += " It couldn't connect, or the connection dropped. Your work keeps running on the remote Mac."
        } else if code == noSuchDesk, name == "ssh" {
            // A tab keeps the desk's name it was opened with, and tries it again after a drop.
            sentence += " The remote Mac has no desk named \(desk) now. If it was renamed or removed, open it again from the menu."
        }
        return sentence
    }

    // MARK: - connect

    /// The checks before anything runs, then `run`. A workhorse that isn't Ready gets its headline and hint and
    /// nothing is connected to: a different key (Can't verify it), a locked disk, nobody logged in, nothing answering,
    /// a key that can't be used or a workhorse that isn't paired or set up. A desk server that is only off is let
    /// through: the script's `attach` asks the login agent to start it.
    ///
    /// `requestedMode` is `--mode`; without it the workhorse's own setting is used. Tabs outside iTerm2
    /// (`TERM_PROGRAM` isn't `iTerm.app`) becomes mosh, and says so. `findMosh` finds mosh on this Mac. Mosh
    /// becomes plain ssh when the report shows no `mosh-server` or this Mac has no mosh, with one line that says
    /// which, folded into the Tabs line when Tabs got there first.
    ///
    /// When a person is at the tab (`standardInputIsTerminal`) and there is no `tab`, that line asks
    /// "Install mosh now? [y/N]" instead. Yes runs `installMosh` (prepare's automatic fixes, true when they
    /// leave mosh on both Macs) and looks for mosh on this Mac again: found, it opens over mosh; not, over ssh
    /// with a line saying so. Anything else, or end of input, opens over ssh. It asks once at most.
    ///
    /// `tab` is `--window`, `--new-window` or `--view` (menu design 8.3). With one, the tab gets a label, a
    /// record (through `noting`, this process by default) and `attach --label <word>` with the option; the
    /// record is removed when the connection ends. Tabs mode refuses them, since it shows every window as its
    /// own tab already. The workhorse's script version is not checked: an older script refuses the option
    /// itself, and its message shows like any other `attach` failure.
    ///
    /// This Mac skips the mode, mosh and the question: its script's `attach` runs here, with the tab's label and
    /// option as for a remote Mac. Without a script folder (`paths.hostHome`) it is refused before anything runs.
    public func connect(_ check: CheckResult, desk: DeskName, requestedMode: ConnectionMode?, paths: Paths,
                        environment: [String: String], findMosh: () -> String?, ui: Interaction,
                        tab: TabTarget? = nil, noting: TabNoting? = nil, standardInputIsTerminal: Bool = false,
                        installMosh: (@Sendable () async -> Bool)? = nil) async -> Int32 {
        let w = check.workhorse
        guard Self.mayConnect(check.state) else {
            ui.say(StatusFormat.headline(check))
            return ui.finish(1, reason: StatusFormat.hint(check) ?? "MacMosh can't open a desk there yet.")
        }

        var mode = ConnectionMode.ssh
        var moshPath = ""
        if w.isThisMac {
            // This Mac's script runs here (desks on this Mac, design part 7): no mode, no mosh and nothing said
            // about either. The planner gives its local line whatever mode it is handed. With no script folder
            // there is nothing to run.
            guard paths.hostHome != nil else { return ui.finish(1, reason: ThisMac.refusal) }
        } else {
            let asked = requestedMode ?? w.mode
            mode = asked.used(inITerm2: environment["TERM_PROGRAM"] == "iTerm.app")
            var missing: String?
            if mode == .mosh {
                if Self.lacksMoshServer(check.status) {
                    missing = "mosh-server isn't installed on \(w.name)"
                } else if let found = findMosh() {
                    moshPath = found
                } else {
                    missing = "mosh isn't installed on this Mac"
                }
            }
            if let missing {
                // Without mosh on either Mac, Mosh mode opens over plain ssh (#261, design step 7), unless the
                // person at the tab has it installed first.
                let reason = asked == .tabs ? "Tabs mode needs iTerm2, and \(missing)." : "\(missing)."
                if tab == nil, standardInputIsTerminal, let installMosh {
                    let answer = ui.askOrEnd("\(reason) Install mosh now? [y/N] ")?.trimmingCharacters(in: .whitespaces).lowercased()
                    if answer == "y" || answer == "yes" {
                        if await installMosh(), let found = findMosh() {
                            moshPath = found
                        } else {
                            mode = .ssh
                            ui.say("mosh still isn't installed. Opening over ssh instead.")
                        }
                    } else {
                        mode = .ssh
                        ui.say("Opening over ssh instead.")
                    }
                } else {
                    mode = .ssh
                    ui.say("\(reason) Opening over ssh instead.")
                }
            } else if mode != asked {
                ui.say("Tabs mode needs iTerm2, and this isn't iTerm2. Opening over mosh instead.")
            }
            if tab != nil, mode == .tabs {
                return ui.finish(1, reason: "Tabs mode already shows every window as its own tab.")
            }
        }

        var request: TabRequest?
        var noted: (store: TabRecordStore, label: String)?
        if let tab {
            let noting = noting ?? TabNoting.thisProcess(paths: paths)
            let label = noting.makeLabel()
            request = TabRequest(label: label, target: tab)
            if Self.note(tab, label: label, workhorse: w, desk: desk, environment: environment, noting: noting) {
                noted = (noting.store, label)
            } else {
                ui.say("MacMosh couldn't note this tab, so the menu may not find it later.")
            }
        }

        let planAt = { (answered: CheckResult) in
            ConnectPlanner.plan(workhorse: w, desk: desk, mode: mode, address: answered.answeredAt ?? w.mainAddress,
                                paths: paths, moshPath: moshPath, localeEnvironment: environment,
                                path: environment["PATH"] ?? ProcessInfo.processInfo.environment["PATH"],
                                tab: request)
        }
        return await run(planAt(check), title: desk.value, workhorse: w, ui: ui, replan: planAt,
                         connectionEnded: { if let noted { noted.store.remove(label: noted.label) } })
    }

    /// Writes the tab's record. False when it can't: without this process's start time the record could
    /// never be trusted, so none is written.
    private static func note(_ tab: TabTarget, label: String, workhorse w: Workhorse, desk: DeskName,
                             environment: [String: String], noting: TabNoting) -> Bool {
        guard let started = noting.started else { return false }
        let record = TabRecord(label: label, workhorse: w.id, desk: desk.value, askedWindow: tab.askedWindow,
                               target: tab.recordWord,
                               pid: noting.pid, started: started, tty: noting.tty,
                               terminal: TabRecord.Terminal(environment: environment), openedAt: noting.now())
        do {
            try noting.store.write(record)
            return true
        } catch {
            return false
        }
    }

    /// True when the remote Mac's report has a `mosh-server` line with no path. No report, or a report without
    /// that line, says nothing either way.
    static func lacksMoshServer(_ status: HostStatus?) -> Bool {
        guard let tools = status?.tools.filter({ $0.name == "mosh-server" }), !tools.isEmpty else { return false }
        return tools.allSatisfy { $0.path == nil }
    }

    static func mayConnect(_ state: WorkhorseState) -> Bool {
        switch state {
        case .ready, .notSetUp(.deskServerDown): return true
        default: return false
        }
    }

    // MARK: - Pieces

    /// A result to take words from, for a state seen by a fresh check that only gave the state.
    private static func result(_ state: WorkhorseState, _ workhorse: Workhorse?) -> CheckResult {
        let w = workhorse ?? Workhorse(id: "", name: "The remote Mac", user: "", mainAddress: "", hostKey: "")
        return CheckResult(workhorse: w, state: state, status: nil, probes: ProbeSet(), answeredAt: nil,
                           homeReachable: nil, checkedAt: Date())
    }
}

extension ConnectionMode {
    /// The mode `connect` really uses in a tab: Tabs mode needs iTerm2, so outside it Tabs mode is mosh. The
    /// menu asks the same rule for the terminal its tabs open in (menu design 8.3).
    public func used(inITerm2: Bool) -> ConnectionMode {
        self == .tabs && !inITerm2 ? .mosh : self
    }
}
