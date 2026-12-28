import Combine
import Foundation

/// The one object the menu's view observes: the menu on screen, its notice line and its update line, and
/// whether the M is in the menu bar (`inMenuBar`), nothing else (issue #107).
///
/// `MenuRefresher` also publishes what the checks found, for the main window (`latest`, `lastReady`,
/// `checking`, `isRefreshing`, `waitingForDeskServer`), and each change to any of them would make every
/// view that observes the refresher draw again. A change to the menu's content closes an open submenu
/// (the trial, question 5), and whether drawing the same content again does was not tried. So the view
/// observes this instead. `shown` changes only when `HoldStill` lets a different menu through; `inMenuBar`
/// never passes through `HoldStill` and changes only through `bindingSet(_:)` (a person removed the M) or
/// `setInMenuBar(_:)` (the app's setting), never with the checks (regular-app design 3.5).
///
/// It also keeps the moment after each close: `HoldStill` holds changes from the close notice until
/// `closingWait` has passed, and this object schedules that wait and cancels it when the menu opens
/// again or closes again. A timer that still arrives late does nothing, because `HoldStill` checks
/// that its close is still the latest.
@MainActor
public final class MenuOnScreen: ObservableObject {
    /// How long after the menu closes a held change waits before it is shown. AppKit posts the end of
    /// tracking before it sends the clicked line's action (about 2 ms before, on the trial's macOS 15
    /// and 26 runners, question 6), so a change shown inside the close notice would reach the screen
    /// between a click and its action; this keeps it well clear of that.
    public static let closingWait: Duration = .milliseconds(300)

    /// What the menu shows. Changes only when it differs from what is on screen, and while the menu is
    /// open with a submenu only when the moment after it closes has passed or when it next opens.
    @Published public private(set) var shown: MenuShown

    /// Whether the M is in the menu bar. Apart from `shown`: it never passes through HoldStill, and nothing the refresher
    /// or the updater publishes changes it (issue #107).
    @Published public private(set) var inMenuBar: Bool

    /// Checks the workhorses and does what a line asks. Kept here so the app observes only this object.
    public let refresher: MenuRefresher

    /// The wait for the moment after the latest close, while it runs; nil otherwise.
    private(set) var closing: Task<Void, Never>?

    private var hold: HoldStill
    /// The latest of each part from its source, whether shown or held: the refresher's menu and notice,
    /// and the update line. Each change to one part is offered to `HoldStill` as this whole, so a new
    /// menu never drops the update line and a new update line never drops a held menu.
    private var latest: MenuShown
    private let log: @Sendable (String) -> Void
    private let sleep: @Sendable (Duration) async -> Void
    private var watch: AnyCancellable?
    private var updates: AnyCancellable?

    /// Follows `refresher`'s menu and notice from now on. `inMenuBar` is whether the M starts in the menu bar.
    /// `log` takes the lines of `MenuLog`; `sleep` is how the moment after a close is waited out; with none it is
    /// `Task.sleep`, and tests pass a stand-in that doesn't wait.
    public init(refresher: MenuRefresher, inMenuBar: Bool = true,
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) },
                sleep: (@Sendable (Duration) async -> Void)? = nil) {
        let first = MenuShown(menu: refresher.menu, notice: refresher.notice)
        shown = first
        self.inMenuBar = inMenuBar
        hold = HoldStill(first)
        latest = first
        self.refresher = refresher
        self.log = log
        // The real wait is written here, not as a default argument, so that only MacMoshKit compiles it. An open
        // Swift report (swiftlang/swift issue 92017) says each module that leaves out an async closure default
        // argument gets its own copy, and the copies can disagree. That this caused the abort in #180 is likely,
        // not proven.
        self.sleep = sleep ?? { try? await Task.sleep(for: $0) }
        // Apple, Published (https://developer.apple.com/documentation/combine/published): "publishing
        // occurs in the property's willSet block, meaning subscribers receive the new value before it's
        // actually set on the property". So this reads the new pair from the publishers, never from the
        // refresher. The refresher is a main-actor class, so its values are set on the main actor, and
        // this runs there; `MainActor.assumeIsolated` "will crash" if that is ever not so
        // (https://developer.apple.com/documentation/swift/mainactor/assumeisolated(_:file:line:)).
        watch = refresher.$menu.combineLatest(refresher.$notice)
            .sink { [weak self] menu, notice in
                MainActor.assumeIsolated { self?.offer(menu: menu, notice: notice) }
            }
    }

    /// From now on, the menu's update line is `UpdateWords.menuLine(v)` for each version `offers` sends,
    /// none for nil. It reaches `shown` through `HoldStill` like a new menu (issue #107), so it never
    /// changes an open menu with a submenu. The updater publishes on the main actor, as the refresher
    /// does, so this runs there too; `MainActor.assumeIsolated` traps if that is ever not so.
    public func follow(updateOffers offers: some Publisher<UpdateVersion?, Never>) {
        updates = offers.sink { [weak self] version in
            MainActor.assumeIsolated { self?.offer(update: version.map(UpdateWords.menuLine)) }
        }
    }

    /// Publishes only a change. What Settings' box and the saved setting use.
    public func setInMenuBar(_ on: Bool) {
        if inMenuBar != on { inMenuBar = on }
    }

    /// The M's isInserted binding's setter (regular-app design [S18], rule 9). A value equal to `inMenuBar` is ignored and
    /// gives false: that is SwiftUI echoing a change the app made itself, such as clearing the box. Any other value is
    /// published at once, writes MenuLog.iconRemoved when it is false, and gives true, meaning "save it".
    ///
    /// Apple: if the user removes the item from the menu bar, "the binding will be set to false"
    /// (regular-app design [S18]). Apple does not say whether SwiftUI also sets the binding when the app itself changes
    /// the value the getter returns, and nothing in the design settles it. It need not be settled: such a call brings
    /// the value `inMenuBar` already holds, and the guard on an equal value ignores it, so either way nothing is saved
    /// or logged twice.
    @discardableResult public func bindingSet(_ on: Bool) -> Bool {
        guard on != inMenuBar else { return false }
        inMenuBar = on
        if !on { log(MenuLog.iconRemoved) }
        return true
    }

    /// AppKit says the menu began tracking: the person is opening it. What was held is shown now, in
    /// case its close was never heard, and the moment after an earlier close is cancelled.
    public func menuBegan() {
        cancelClosing()
        if let next = hold.menuBegan() { show(next, log: MenuLog.heldShown(.opened)) }
    }

    /// AppKit says the menu ended tracking: it closed. Nothing is shown now, because AppKit sends the
    /// clicked line's action after this notice (the trial, question 6). What was held is shown once
    /// `closingWait` has passed, unless the menu begins to open again first.
    public func menuEnded() {
        cancelClosing()
        let ended = hold.menuEnded()
        let sleep = self.sleep
        closing = Task { [weak self] in
            await sleep(Self.closingWait)
            self?.closingPassed(ended)
        }
    }

    /// AppKit says a menu ended tracking; `object` is what the notice carried. It is the M's menu closing when the M's
    /// menu is open (its beginning counted, so this is its end whatever object the notice carries: the regular-app
    /// design quotes Apple on the object of the beginning notice only [S31]), or when `object` itself counts (a close
    /// whose opening was never heard). Then it does what `menuEnded()` does and gives true. Otherwise it is the end of
    /// a menu of the app's own menu bar: nothing is held, no wait starts, and it gives false (regular-app design
    /// rule 17).
    @discardableResult public func menuEnded(_ object: MenuTrackingObject) -> Bool {
        guard hold.isOpen || object.countsAsMenuOpen else { return false }
        menuEnded()
        return true
    }

    /// The moment after `ended` has passed. `HoldStill` does nothing if a later close or an opening
    /// came since, so a late timer cannot show a change while the menu is open.
    private func closingPassed(_ ended: HoldStill.Closing) {
        let next = hold.closingPassed(ended)
        // Closed now only if this was the latest close: its wait is over.
        if hold.phase == .closed { closing = nil }
        if let next { show(next, log: MenuLog.heldShown(.closed)) }
    }

    private func cancelClosing() {
        closing?.cancel()
        closing = nil
    }

    private func offer(menu: MenuLines, notice: String?) {
        latest.menu = menu
        latest.notice = notice
        offer(latest)
    }

    private func offer(update: String?) {
        latest.update = update
        offer(latest)
    }

    private func offer(_ next: MenuShown) {
        let wasWaiting = hold.waiting != nil
        if let now = hold.offer(next) {
            shown = now
        } else if !wasWaiting, hold.waiting != nil {
            log(MenuLog.held(hold.isOpen ? .open : .closing))
        }
    }

    private func show(_ next: MenuShown, log line: String) {
        shown = next
        log(line)
    }
}
