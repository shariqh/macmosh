import Combine
import Foundation

/// The one object the MacMosh window's views observe: the board on screen, and the notice of the last
/// action (main window design, section 7.2). It is the window's own, as `MenuOnScreen` is the menu's.
///
/// It follows the values `MenuRefresher` publishes for the window (`latest`, `lastReady`, `checking`,
/// `waitingForDeskServer`, `tabsSeen`, the tabs the menu's last build had, and `ended`), builds the board from them
/// with `BoardModel.build`, and publishes it only
/// when it differs from the board on screen. The menu's view never observes this, and the window's
/// views never observe `MenuOnScreen`, so neither redraws the other. Nothing here changes the
/// refresher's menu: every change the window asks for goes through the refresher, and the menu takes
/// it through `MenuOnScreen` and `HoldStill` as it takes any other.
///
/// The board lists the workhorses on the saved list, in its order, which the refresher does not
/// publish. So this reads the saved list itself, off the main thread, when it starts, whenever a check
/// starts, and when the window opens; a list that can't be read leaves the last one in place and says so.
@MainActor
public final class BoardOnScreen: ObservableObject {
    /// The board the window shows. Changes only when it differs from the one on screen.
    @Published public private(set) var board: Board
    /// What the last action said, the sentence the menu shows as its first line; nil when there is none.
    @Published public private(set) var notice: String?
    /// The menu's sentence about a saved list that can't be read (`StatusFormat.storeMessage`), while the
    /// last read failed; nil once a read works. The board keeps the last list it read.
    @Published public private(set) var listProblem: String?

    /// Each page the menu asked the window to show (look step 7, issue 200), delivered once as a value: a window
    /// watching gets it at once; with none watching, the next one to start watching gets it first, once. Not a
    /// `@Published` property read back: Apple, Published (https://developer.apple.com/documentation/combine/published):
    /// "publishing occurs in the property's willSet block, meaning subscribers receive the new value before it's
    /// actually set on the property", so a view that read it, or cleared it, in its `onReceive` would see the old
    /// value or have its clear overwritten. A stored `let`, built once in init, so the view keeps one subscription.
    public let pagesAsked: AnyPublisher<PageAsk, Never>
    private let asks: PageAsks

    /// Checks the workhorses and does what a button asks; the same one the menu uses.
    public let refresher: MenuRefresher

    private struct Inputs {
        var latest: [String: CheckResult]
        var lastReady: [String: CheckResult]
        var checking: Set<String>
        var waitingForDeskServer: Set<String>
        var tabs: TabsSeen?
        var results: [String: String] = [:]
        var resultKinds: [String: ResultKind] = [:]
        var ended: [String: [EndedDesk]] = [:]
        var scripts = ScriptsSeen()
        /// `MenuRefresher.thisMacProblem` (#136).
        var thisMacProblem: String?
    }

    private let load: @Sendable () throws -> [Workhorse]
    private let log: @Sendable (String) -> Void
    private let now: @Sendable () -> Date
    private let timeZone: TimeZone
    private var inputs: Inputs
    private var order: [Workhorse] = []
    /// Numbers each read of the saved list, so that a slow earlier read can't replace a later one.
    private var reads: UInt64 = 0
    /// The number of the read whose list the board uses.
    private var shownRead: UInt64 = 0
    private var watches: [AnyCancellable] = []

    /// Follows `refresher` from now on. `load` reads the saved list (the refresher's own), `log` takes
    /// the lines of `MenuLog`, and `now` and `timeZone` shape the times the board shows.
    public init(refresher: MenuRefresher, load: @escaping @Sendable () throws -> [Workhorse],
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) },
                now: @escaping @Sendable () -> Date = { Date() }, timeZone: TimeZone = .current) {
        self.refresher = refresher
        self.load = load
        self.log = log
        self.now = now
        self.timeZone = timeZone
        let asks = PageAsks()
        self.asks = asks
        pagesAsked = asks.publisher
        inputs = Inputs(latest: refresher.latest, lastReady: refresher.lastReady, checking: refresher.checking,
                        waitingForDeskServer: refresher.waitingForDeskServer, tabs: refresher.tabsSeen,
                        ended: refresher.ended, scripts: refresher.scripts, thisMacProblem: refresher.thisMacProblem)
        notice = refresher.notice
        board = BoardModel.build(latest: inputs.latest, lastReady: inputs.lastReady, checking: inputs.checking,
                                 order: [], waitingForDeskServer: inputs.waitingForDeskServer, tabs: inputs.tabs,
                                 scripts: inputs.scripts, thisMacProblem: inputs.thisMacProblem, now: now(),
                                 timeZone: timeZone)
        // Apple, Published (https://developer.apple.com/documentation/combine/published): "publishing
        // occurs in the property's willSet block, meaning subscribers receive the new value before it's
        // actually set on the property". So the new values are read from the publishers, never from the
        // refresher, as `MenuOnScreen` does. The refresher is a main-actor class, so they arrive on the
        // main actor; `MainActor.assumeIsolated` "will crash" if that is ever not so
        // (https://developer.apple.com/documentation/swift/mainactor/assumeisolated(_:file:line:)).
        // A fifth value is joined with Apple's combineLatest(_:) (https://developer.apple.com/documentation/combine/publisher/combinelatest(_:)):
        // "Subscribes to an additional publisher and publishes a tuple upon receiving output from either publisher."
        watches.append(refresher.$latest
            .combineLatest(refresher.$lastReady, refresher.$checking, refresher.$waitingForDeskServer)
            .combineLatest(refresher.$tabsSeen)
            .sink { [weak self] four, tabs in
                let (latest, lastReady, checking, waiting) = four
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.take(Inputs(latest: latest, lastReady: lastReady, checking: checking,
                                     waitingForDeskServer: waiting, tabs: tabs, results: self.inputs.results,
                                     resultKinds: self.inputs.resultKinds, ended: self.inputs.ended,
                                     scripts: self.inputs.scripts, thisMacProblem: self.inputs.thisMacProblem))
                }
            })
        // The result line of the window's last action on each workhorse (step 4), and whether it worked. Only the
        // sentence is followed: `finishWindowAction` sets the kind first, so it is already there when the sentence
        // arrives, and the board is rebuilt once with the two together.
        watches.append(refresher.$results.sink { [weak self, weak refresher] results in
            MainActor.assumeIsolated {
                guard let self, let kinds = refresher?.resultKinds,
                      self.inputs.results != results || self.inputs.resultKinds != kinds else { return }
                self.inputs.results = results
                self.inputs.resultKinds = kinds
                self.rebuild()
            }
        })
        // The desks that ended (step 5), which the refresher's tracker lists from every check.
        watches.append(refresher.$ended.sink { [weak self] ended in
            MainActor.assumeIsolated {
                guard let self, self.inputs.ended != ended else { return }
                self.inputs.ended = ended
                self.rebuild()
            }
        })
        // The script versions the checks read and the updates that failed (issue #253). A round sets `latest` first and
        // `scripts` after it with no wait between (Ruling 5), so the `$latest` sink above rebuilds the board with the
        // `scripts` it holds, and this one rebuilds it in the same run of the main actor, with no hop, as `$ended` does.
        watches.append(refresher.$scripts.sink { [weak self] scripts in
            MainActor.assumeIsolated {
                guard let self, self.inputs.scripts != scripts else { return }
                self.inputs.scripts = scripts
                self.rebuild()
            }
        })
        // This Mac's setup sentence (#136), which the refresher sets in a round before its checks.
        watches.append(refresher.$thisMacProblem.sink { [weak self] problem in
            MainActor.assumeIsolated {
                guard let self, self.inputs.thisMacProblem != problem else { return }
                self.inputs.thisMacProblem = problem
                self.rebuild()
            }
        })
        watches.append(refresher.$notice.sink { [weak self] next in
            MainActor.assumeIsolated {
                guard let self, self.notice != next else { return }
                self.notice = next
            }
        })
        watches.append(refresher.$isRefreshing.sink { [weak self] starting in
            guard starting else { return }
            MainActor.assumeIsolated { self?.startReading() }
        })
        startReading()
    }

    /// Asks the window to show `page` (`pagesAsked`). A window watching gets it at once; with none watching, the next
    /// one to start watching gets it first, once. A later ask while none watches replaces an earlier one. The page
    /// is shown from its top.
    public func ask(_ page: WindowSelection) {
        asks.ask(PageAsk(page))
    }

    /// Asks the window for the Settings page at its About panel, as `ask` does: for the menu's update line, so the
    /// update rows are in view (in-app updates design, section 1: the line "opens the window on Settings").
    public func askAbout() {
        asks.ask(PageAsk(.settings, atAbout: true))
    }

    /// The page for the workhorse with that id, laid out with the time and time zone passed in; nil when
    /// it is not on the board.
    public func page(_ id: String, activity: WindowActivity = WindowActivity()) -> WorkhorsePage? {
        board.workhorses.first { $0.id == id }.map { WorkhorsePage($0, now: now(), timeZone: timeZone, activity: activity) }
    }

    /// The window came on screen: says so in the log, reads the saved list, and asks for one check.
    /// This is the only check the window adds; Check now asks for another.
    public func opened() async {
        log(MenuLog.windowOpened)
        await reloadList()
        await refresher.refresh()
    }

    /// Reads the saved list off the main thread and rebuilds the board with it. A list that can't be
    /// read keeps the last one and sets `listProblem`. A read that started before one already shown
    /// changes nothing.
    ///
    /// The read runs on a Dispatch queue, not on a thread of Swift's own pool: a slow disk then holds a Dispatch
    /// thread, and the pool's few threads stay free for the rest of the app (#279).
    public func reloadList() async {
        reads &+= 1
        let mine = reads
        let load = self.load
        let read = await withCheckedContinuation { (c: CheckedContinuation<Result<[Workhorse], any Error>, Never>) in
            DispatchQueue.global().async { c.resume(returning: Result { try load() }) }
        }
        guard mine > shownRead else { return }
        shownRead = mine
        switch read {
        case .success(let list):
            if listProblem != nil { listProblem = nil }
            order = list
            rebuild()
        case .failure(let error):
            let problem = StatusFormat.storeMessage(error)
            if listProblem != problem { listProblem = problem }
        }
    }

    private func startReading() {
        Task { [weak self] in await self?.reloadList() }
    }

    private func take(_ next: Inputs) {
        inputs = next
        rebuild()
    }

    private func rebuild() {
        let next = BoardModel.build(latest: inputs.latest, lastReady: inputs.lastReady, checking: inputs.checking,
                                    order: order, waitingForDeskServer: inputs.waitingForDeskServer, tabs: inputs.tabs,
                                    ended: inputs.ended, results: inputs.results, resultKinds: inputs.resultKinds,
                                    scripts: inputs.scripts, thisMacProblem: inputs.thisMacProblem, now: now(),
                                    timeZone: timeZone)
        if next != board { board = next }
    }
}

/// A page asked of the window (`BoardOnScreen.pagesAsked`). `atAbout`: Settings is shown at its About panel, for the
/// menu's update line (`BoardOnScreen.askAbout`); every other ask shows its page from the top.
public struct PageAsk: Sendable, Equatable {
    public var page: WindowSelection
    public var atAbout: Bool

    public init(_ page: WindowSelection, atAbout: Bool = false) {
        self.page = page
        self.atAbout = atAbout
    }
}

/// The pages asked of the window, and the one held while no window watches (`BoardOnScreen.pagesAsked`).
///
/// Apple, PassthroughSubject (https://developer.apple.com/documentation/combine/passthroughsubject): "Unlike
/// CurrentValueSubject, a PassthroughSubject doesn't have an initial value or a buffer of the most recently-published
/// element. A PassthroughSubject drops values if there are no subscribers", so the page asked while nobody watches is
/// held here, and the watchers are counted with Apple's handleEvents (https://developer.apple.com/documentation/combine/publisher/handleevents(receivesubscription:receiveoutput:receivecompletion:receivecancel:receiverequest:)):
/// "Performs the specified closures when publisher events occur." The held page is taken when a watcher subscribes,
/// with Apple's Deferred (https://developer.apple.com/documentation/combine/deferred): "A publisher that awaits
/// subscription before running the supplied closure to create a publisher for the new subscriber", and sent first with
/// prepend(_:) (https://developer.apple.com/documentation/combine/publisher/prepend(_:)-v9sb): "Prefixes a publisher's
/// output with the specified sequence." Every watcher subscribes on the main actor, as the window's views do: no Apple
/// page says so for onReceive, but the runners show it (runs 46184337363 and 46191175925, no crash, the pages arrived);
/// `MainActor.assumeIsolated` "will crash" if that is ever not so.
@MainActor
private final class PageAsks {
    private let subject = PassthroughSubject<PageAsk, Never>()
    private var held: PageAsk?
    private var watchers = 0

    func ask(_ page: PageAsk) {
        if watchers > 0 { subject.send(page) } else { held = page }
    }

    /// A new watcher takes the held page, if any, first; then every ask as it comes.
    var publisher: AnyPublisher<PageAsk, Never> {
        let subject = subject
        return Deferred { [weak self] in
            let first = MainActor.assumeIsolated { () -> PageAsk? in
                defer { self?.held = nil }
                return self?.held
            }
            return subject.prepend(first.map { [$0] } ?? [])
        }
        .handleEvents(receiveSubscription: { [weak self] _ in MainActor.assumeIsolated { self?.watchers += 1 } },
                      receiveCancel: { [weak self] in MainActor.assumeIsolated { self?.watchers -= 1 } })
        .eraseToAnyPublisher()
    }
}
