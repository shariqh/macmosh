import Combine
import Foundation

/// How one change on the Settings page ended.
public enum SettingOutcome: Sendable, Equatable {
    /// Saved: the grey line says so and what uses it next.
    case saved(SettingLine)
    /// Nothing was saved: the line says why, in one sentence.
    case refused(SettingLine)
    /// The value is what was stored already: nothing was written or logged.
    case unchanged
}

/// Writes one change to the saved files, off the main thread: `macmosh set`'s path for a workhorse setting
/// (`WorkhorseSetting.apply` inside `WorkhorseStore.update`, under the store's lock), and `macmosh settings
/// terminal`'s for the terminal (`applyTerminal` inside `WorkhorseStore.updateSettings`). Every save of settings.json
/// reads, changes its own key and writes under that lock, so a key another writer saved in between is kept. Nothing
/// here uses ssh or asks anything.
public struct SettingsWriter: Sendable {
    public let store: WorkhorseStore
    /// The home folder, for a leading `~` in a key file's path when the file is looked for.
    let home: String
    /// Whether there is a file at that full path on this Mac.
    let keyFileExists: @Sendable (String) -> Bool

    public init(store: WorkhorseStore, home: String, keyFileExists: @escaping @Sendable (String) -> Bool) {
        self.store = store
        self.home = home
        self.keyFileExists = keyFileExists
    }

    /// One field of one workhorse. `name` is the workhorse's name as the page showed it, for the sentence when it
    /// has left the list. The value is decided against the record read now (`SettingsRules.plan`); then the store's
    /// `update` reads the record again under the lock and changes only that field, so a field another process or a
    /// background check wrote in between is kept. A refused value writes nothing at all.
    public func save(_ field: SettingField, of id: String, name: String, typed: String) -> SettingOutcome {
        func refused(_ words: String) -> SettingOutcome { .refused(SettingLine(field: field, words: words, isProblem: true)) }
        let current: Workhorse
        do {
            guard let found = try store.load().first(where: { $0.id == id }) else { return refused(SettingsWords.gone(name)) }
            current = found
        } catch {
            return refused(StatusFormat.storeMessage(error))
        }
        let plan = SettingsRules.plan(field, typed: typed, stored: current, keyFileExists: keyFileExists, home: home)
        switch plan {
        case .unchanged:
            return .unchanged
        case .refused(let why):
            return refused(why)
        case .set(let key, let value):
            var failure: Error?
            var after = current
            do {
                try store.update(id: id) { w in
                    do { try WorkhorseSetting.apply(key: key, value: value, to: &w) } catch { failure = error }
                    after = w
                }
            } catch StoreError.notFound {
                return refused(SettingsWords.gone(name))
            } catch {
                return refused(StatusFormat.storeMessage(error))
            }
            if let failure { return refused("\(failure)") }
            return .saved(SettingLine(field: field, words: SettingsWords.saved(field, after), isProblem: false))
        }
    }

    /// The terminal choice: `auto`, `iterm2` or `terminal`.
    public func saveTerminal(_ value: String) -> SettingOutcome {
        func refused(_ words: String) -> SettingOutcome { .refused(SettingLine(field: .terminal, words: words, isProblem: true)) }
        do {
            let settings = try store.loadSettings()
            switch SettingsRules.planTerminal(value, stored: settings) {
            case .unchanged:
                return .unchanged
            case .refused(let why):
                return refused(why)
            case .set:
                // Read again and changed under the lock, so a key another writer saved since the read above is kept.
                try store.updateSettings { try WorkhorseSetting.applyTerminal(value, to: &$0) }
                return .saved(SettingLine(field: .terminal, words: SettingsWords.saved(.terminal, nil), isProblem: false))
            }
        } catch {
            return refused(StatusFormat.storeMessage(error))
        }
    }

    /// The "Check for updates automatically" box (in-app updates design, section 7): only its key changes, so the
    /// terminal choice stays. False when nothing was saved, for a file that can't be read as much as a failed write.
    public func saveChecksForUpdates(_ on: Bool) -> Bool {
        do {
            try store.updateSettings { $0.checksForUpdates = on }
            return true
        } catch {
            return false
        }
    }

    /// The "Show in menu bar" box (regular-app design, section 3.5): only its key changes, so the terminal choice
    /// and the updates box stay. False when nothing was saved, for a file that can't be read as much as a failed write.
    public func saveShowsInMenuBar(_ on: Bool) -> Bool {
        do {
            try store.updateSettings { $0.showsInMenuBar = on }
            return true
        } catch {
            return false
        }
    }

    /// The "Desks on this Mac" box (#136, design 5 (c)): only its key changes, read and written under the store's
    /// lock (`updateSettings`). It writes settings.json and nothing else: no file of the script or the agent. False
    /// when nothing was saved, for a file that can't be read as much as a failed write.
    public func saveDesksOnThisMac(_ on: Bool) -> Bool {
        do {
            try store.updateSettings { $0.desksOnThisMac = on }
            return true
        } catch {
            return false
        }
    }
}

/// Runs the Settings page's saves (main window design, section 7.1 F, issue 157): one call per change, each a
/// `SettingsWriter` save off the main thread, then one fixed-words log line (`window action: setting ok` or
/// `failed`; nothing for a value left as it was), the section's line, a fresh read of the saved list and settings,
/// and, after a save, `saved`, which the app uses to have the window's board read the list again, so the sidebar
/// shows a new name at once. After a save of the connection or the terminal, which decide whether a desk shows one
/// line per window (`WindowLinesGate`, from the last check), it also calls `check`, which asks for one ordinary check
/// and returns at once: nothing here waits for a check, and nothing here uses ssh. The menu takes a new name from the
/// list its next check loads. It belongs to the app, like `WindowActionRunner`, so a save started just before the
/// window closes still ends.
@MainActor
public final class SettingsRunner: ObservableObject {
    /// The saved list as last read; empty when it can't be read (`listProblem`).
    @Published public private(set) var list: [Workhorse] = []
    @Published public private(set) var listProblem: String?
    /// The app's settings as last read; nil when the file can't be read (`settingsProblem`).
    @Published public private(set) var settings: AppSettings? = AppSettings()
    @Published public private(set) var settingsProblem: String?
    /// The last change's line, by section (`SettingsPage.thisMacID` or a workhorse id).
    @Published public private(set) var lines: [String: SettingLine] = [:]
    /// What Pick for me picks on this Mac, as last asked.
    @Published public private(set) var pickForMe: TerminalApp = .iterm2
    /// The changes being saved now, as "<section>.<field>". The same field is not saved twice at once: a second call
    /// waits its turn (`takeTurn`), so pressing Return and then leaving the field saves once and then finds the value
    /// already stored (or, when the first was refused, is refused again), and a value typed while the first is saved
    /// is saved after it (issue #160, item 5).
    @Published public private(set) var saving: Set<String> = []
    /// The newest call for each field, by number, and the calls waiting for that field's save to end: of the calls
    /// that wait, only the newest runs; one a later call has replaced returns `.unchanged`.
    private var fieldCalls = 0
    private var newestCall: [String: Int] = [:]
    private var waitingCalls: [String: [CheckedContinuation<Void, Never>]] = [:]
    /// The "Show in menu bar" box as this run knows it, which an unreadable file cannot keep (regular-app design,
    /// rule 15): it changes with every `setShowsInMenuBar`, whether or not the save worked.
    @Published public private(set) var showsInMenuBar: Bool
    /// The Open at login box: macOS's own record (`LoginRule.isOn`), never a saved setting (regular-app design rule 12).
    @Published public private(set) var openAtLogin = false
    /// The one line under that box (`LoginRule.line`), from the status and the last change.
    @Published public private(set) var loginLine: LoginLine?
    /// Whether MacMosh's script is in `hostHome`, as the last read looked (#494).
    @Published public private(set) var scriptOnThisMac = false
    /// The last Remove MacMosh from this Mac… did not end well, until the page opens again or a removal works.
    @Published public private(set) var removeFailed = false
    /// True while Remove MacMosh from this Mac… runs: a second one is not started meanwhile.
    @Published public private(set) var removingFromThisMac = false

    private let writer: SettingsWriter
    private let pick: @Sendable () -> TerminalApp
    private let log: @Sendable (String) -> Void
    private let saved: @MainActor @Sendable () async -> Void
    private let check: @MainActor @Sendable () -> Void
    private let setInMenuBar: @MainActor @Sendable (Bool) -> Void
    private let loginItem: LoginItemService
    /// The script and its login agent on this Mac, for Remove MacMosh from this Mac… (#494).
    private let thisMac: LocalInstaller
    /// How the last `register()` or `unregister()` ended, until the page opens again (ruling 5).
    private var lastLoginChange: LoginItemChange?
    /// Tests only: runs after a read of the files and before it is shown, with the read's number.
    var holdRead: (@MainActor @Sendable (Int) async -> Void)?
    /// The reads started, and the newest one shown: a read that started before one already shown changes nothing,
    /// as in `BoardOnScreen.reloadList`.
    private var reads = 0
    private var shownRead = 0
    /// The last piece of work asked through `inOrder`, which the next one waits for. The rule: the runner's detached
    /// work runs one piece after another, in the order it was asked. Without it, two pieces asked close together end
    /// in no fixed order, and three things go wrong: Show in menu bar cleared then ticked can leave `false` in the file
    /// while the box and the M show on, so the M is gone at the next start; Open at login ticked then cleared can run
    /// `unregister()` before `register()`, so macOS keeps the login item while the box is clear; and the saves of the
    /// terminal, the updates box, the menu-bar box and the desks box each change one key of `settings.json`, and two
    /// changes of one key would end in no fixed order (the store's lock, `updateSettings`, keeps the other keys, here
    /// and for a writer outside this runner, such as `WindowActionRunner.updateThisMac`). The queue orders only the
    /// work, not what each caller then does on the main actor: that is the turn wait in `inOrder` (`turns`), without
    /// which a read asked before a change of Open at login could still show its older status after the change's newer
    /// one, and the log lines of two changes could swap (issue #435).
    ///
    /// A workhorse field's save (`save(_:of:typed:shown:)`, another file, under the store's own lock) does not go
    /// through it, and runs on a thread of its own instead; nor do the removals, which are not this runner's.
    ///
    /// Two caveats. The order between two clicks rests on the main-actor tasks that call the runner starting in the
    /// order they were created: the place in the order is taken when the call reaches the runner. And a `status()`
    /// that never returns now holds every later settings save behind it, where before it held only its own read; the M
    /// dragged out still goes at once, because the M's own state changes before the save (`MenuOnScreen.bindingSet`).
    ///
    /// The work runs on a serial Dispatch queue of the runner's own, not on Swift's shared pool: `status()` and
    /// `register()` block their thread, and a blocked thread of the pool (three on a CI runner) can hold up every
    /// other task in the process until it returns.
    private let order = DispatchQueue(label: "io.github.shariqh.macmosh.settings-runner")
    /// The pieces asked through `inOrder`, the last one returned, and the callers waiting for their turn to return, by
    /// place in the order. A resumed continuation goes back through Swift's shared pool before it reaches the main
    /// actor, so two pieces that ended in one order can reach it in the other (issue #435); each caller waits here
    /// until the one before it has returned.
    private var asked = 0
    private var returned = 0
    private var turns: [Int: CheckedContinuation<Void, Never>] = [:]
    /// Tests only: runs in `inOrder` after a piece's work has ended and before it waits for its turn, as a slow trip
    /// back to the main actor would.
    var holdReturn: (@MainActor @Sendable () async -> Void)?

    /// `store` is the saved list and settings (the real ones, or a sample's stand-in); `home` and `keyFileExists`
    /// check a key file's path; `pickForMe` is `TabOpener.terminal` with no setting; `log` takes `MenuLog`'s lines;
    /// `saved` runs after each save; `check` asks for one check without waiting for it (`SettingField.asksForCheck`).
    /// `loginItem` is macOS's login-item service, or a stand-in. `showsInMenuBar` is the box when the app starts;
    /// `setInMenuBar` puts the M in or takes it out of the menu bar. `thisMac` runs the script on this Mac for Remove
    /// MacMosh from this Mac…; with none, the script in the store's own `hostHome`, run for real.
    public init(store: WorkhorseStore, home: String, keyFileExists: @escaping @Sendable (String) -> Bool,
                pickForMe: @escaping @Sendable () -> TerminalApp,
                log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) },
                saved: (@MainActor @Sendable () async -> Void)? = nil,
                check: @escaping @MainActor @Sendable () -> Void = {},
                loginItem: LoginItemService,
                showsInMenuBar: Bool = true,
                setInMenuBar: @escaping @MainActor @Sendable (Bool) -> Void = { _ in },
                thisMac: LocalInstaller? = nil) {
        self.thisMac = thisMac ?? LocalInstaller(paths: store.paths, runner: ProcessRunner())
        self.showsInMenuBar = showsInMenuBar
        self.setInMenuBar = setInMenuBar
        self.loginItem = loginItem
        writer = SettingsWriter(store: store, home: home, keyFileExists: keyFileExists)
        pick = pickForMe
        self.log = log
        // With none, nothing runs after a save. The empty closure is written here, not as a default argument, so that
        // only MacMoshKit compiles it: an open Swift report (swiftlang/swift issue 92017) says each module that leaves
        // out an async closure default argument gets its own copy, and the copies can disagree (#180).
        self.saved = saved ?? {}
        self.check = check
    }

    /// The page, from what was last read and the last change of each section.
    public var page: SettingsPage {
        SettingsPage(list: list, listProblem: listProblem, settings: settings, settingsProblem: settingsProblem,
                     pickForMe: pickForMe, lines: lines, login: LoginBox(isOn: openAtLogin, line: loginLine),
                     showsInMenuBar: showsInMenuBar, scriptOnThisMac: scriptOnThisMac, removeFailed: removeFailed)
    }

    /// Runs `work` off the main thread after every piece of work asked earlier through this function has ended, and
    /// returns its value (`order`) once every call asked earlier has returned, so what each caller does on the main
    /// actor next, up to its next suspension, runs in the same order (`turns`). The place in the order is taken before
    /// the first suspension, so two calls made one after the other on the main actor keep that order.
    func inOrder<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        asked &+= 1
        let mine = asked
        let value = await withCheckedContinuation { (done: CheckedContinuation<T, Never>) in
            order.async { done.resume(returning: work()) }
        }
        if let holdReturn { await holdReturn() }
        if returned != mine &- 1 {
            await withCheckedContinuation { (turn: CheckedContinuation<Void, Never>) in turns[mine] = turn }
        }
        returned = mine
        turns.removeValue(forKey: mine &+ 1)?.resume()
        return value
    }

    /// What is stored for that field now, as the page shows it: a field goes back to it after a refusal.
    public func stored(_ field: SettingField, of id: String) -> String {
        list.first { $0.id == id }.map { SettingsRules.shown(field, $0) } ?? ""
    }

    /// Reads the saved list and settings again, off the main thread. `clearingLines`, as when the page comes on
    /// screen again, forgets the "Saved." lines but keeps a refusal under its field, so a value refused as the page
    /// was left is still explained (a line about a workhorse no longer listed goes too). A read that started before
    /// one already shown changes nothing. The same read asks macOS for the login item's status and nothing else: it
    /// never registers or unregisters. `clearingLines` also forgets how the last change of Open at login ended, so
    /// its line goes; a read without it keeps that line (ruling 5). It also looks whether MacMosh's script is on this
    /// Mac, for Remove MacMosh from this Mac…, and `clearingLines` forgets a removal that did not end well.
    public func reload(clearingLines: Bool = false) async {
        reads &+= 1
        let mine = reads
        let store = writer.store, pick = self.pick, loginItem = self.loginItem
        let look = thisMac.look, hostPaths = thisMac.paths
        let read = await inOrder { () -> (Result<[Workhorse], ReadProblem>, Result<AppSettings, ReadProblem>, TerminalApp, LoginItemStatus, Bool) in
            let list: Result<[Workhorse], ReadProblem>
            do { list = .success(try store.load()) } catch { list = .failure(ReadProblem(StatusFormat.storeMessage(error))) }
            let settings: Result<AppSettings, ReadProblem>
            do { settings = .success(try store.loadSettings()) } catch {
                settings = .failure(ReadProblem(StatusFormat.storeMessage(error)))
            }
            return (list, settings, pick(), loginItem.status(), look.scriptExists(hostPaths))
        }
        if let holdRead { await holdRead(mine) }
        guard mine > shownRead else { return }
        shownRead = mine
        switch read.0 {
        case .success(let list):
            self.list = list
            listProblem = nil
        case .failure(let problem):
            list = []
            listProblem = problem.words
        }
        switch read.1 {
        case .success(let settings):
            self.settings = settings
            settingsProblem = nil
        case .failure(let problem):
            settings = nil
            settingsProblem = problem.words
        }
        if pickForMe != read.2 { pickForMe = read.2 }
        if scriptOnThisMac != read.4 { scriptOnThisMac = read.4 }
        if clearingLines {
            lastLoginChange = nil
            if removeFailed { removeFailed = false }
        }
        showLogin(status: read.3)
        if clearingLines {
            let listed = Set(list.map(\.id))
            lines = lines.filter { $0.value.isProblem && ($0.key == SettingsPage.thisMacID || listed.contains($0.key)) }
        }
    }

    /// Saves one field of one workhorse: a choice when it is clicked, a text field when it is left or Return is
    /// pressed. A value equal to the stored one does nothing. `shown` is what a text field showed before the person
    /// typed: text equal to it is no change, whatever the file holds now, so a field passed through without typing
    /// never writes back a value another writer (`macmosh set`) has changed since. The save runs on a thread of its
    /// own (`awaitOnOwnThread`), not on Swift's shared pool: it waits on the store's lock while `macmosh set` or a
    /// check holds it, and a pool thread held that way can hold up every other task in the process (issue #279).
    @discardableResult
    public func save(_ field: SettingField, of id: String, typed: String, shown: String? = nil) async -> SettingOutcome {
        if let shown, SettingsRules.sameAsShown(field, typed: typed, shown: shown) { return .unchanged }
        let key = "\(id).\(field.rawValue)"
        guard await takeTurn(key) else { return .unchanged }
        defer { endTurn(key) }
        let name = list.first { $0.id == id }?.name ?? id
        let writer = self.writer
        let outcome = await awaitOnOwnThread { writer.save(field, of: id, name: name, typed: typed) }
        await finish(outcome, section: id, field: field)
        return outcome
    }

    /// Saves the terminal choice, when it is clicked.
    @discardableResult
    public func chooseTerminal(_ value: String) async -> SettingOutcome {
        let key = "\(SettingsPage.thisMacID).\(SettingField.terminal.rawValue)"
        guard await takeTurn(key) else { return .unchanged }
        defer { endTurn(key) }
        let writer = self.writer
        let outcome = await inOrder { writer.saveTerminal(value) }
        await finish(outcome, section: SettingsPage.thisMacID, field: .terminal)
        return outcome
    }

    /// Waits until no save of `key` runs, then marks it as running (`saving`). The place is taken before the first
    /// suspension, so calls made one after the other keep their order. False when a later call for the same field came
    /// while this one waited: the later value replaces this one, so this one saves nothing.
    private func takeTurn(_ key: String) async -> Bool {
        fieldCalls &+= 1
        let mine = fieldCalls
        newestCall[key] = mine
        while saving.contains(key), newestCall[key] == mine {
            await withCheckedContinuation { waitingCalls[key, default: []].append($0) }
        }
        guard newestCall[key] == mine else { return false }
        saving.insert(key)
        return true
    }

    /// Ends the running save of `key` and wakes the calls waiting for it.
    private func endTurn(_ key: String) {
        saving.remove(key)
        waitingCalls.removeValue(forKey: key)?.forEach { $0.resume() }
    }

    /// Whether the app looks for updates by itself, as last read.
    public var checksAutomatically: Bool { settings?.checksAutomatically ?? true }

    /// Saves the "Check for updates automatically" box. It is logged like any setting but has no line under it and
    /// asks for no check or list read: the page shows the box from the settings read here.
    public func setChecksForUpdates(_ on: Bool) async {
        let writer = self.writer
        let ok = await inOrder { writer.saveChecksForUpdates(on) }
        log(MenuLog.windowSetting(ok: ok))
        await reload()
    }

    /// Saves the "Show in menu bar" box, for the box's click and for the M dragged out (regular-app design, section
    /// 3.5, step 4): the save runs off the main thread, then the box's value is set and `setInMenuBar` is called once
    /// with `on` whether or not the save worked, so the M follows the person for this run even when the file cannot
    /// be written (step 5). It is logged like any setting but has no line under it.
    public func setShowsInMenuBar(_ on: Bool) async {
        let writer = self.writer
        let ok = await inOrder { writer.saveShowsInMenuBar(on) }
        showsInMenuBar = on
        setInMenuBar(on)
        log(MenuLog.windowSetting(ok: ok))
        await reload()
    }

    /// Saves the "Desks on this Mac" box (#136): through `inOrder`, as the other boxes, since it rewrites
    /// settings.json too. It is logged like any setting but has no line under it; the box then shows the file as read
    /// again. After a save, `saved` has the window's board read the list again and `check` asks for one round now
    /// (design part 9), so This Mac shows or goes without waiting for the next check. A save that failed asks for
    /// neither: nothing changed.
    public func setDesksOnThisMac(_ on: Bool) async {
        let writer = self.writer
        let ok = await inOrder { writer.saveDesksOnThisMac(on) }
        log(MenuLog.windowSetting(ok: ok))
        await reload()
        guard ok else { return }
        await saved()
        check()
    }

    /// Remove MacMosh from this Mac… (#494, Open point 2 (a)), after the page's confirmation: the script's own
    /// `uninstall --keep-key` (`LocalInstaller.uninstall`). Refused here, whatever the page shows, while the box is
    /// on: the box is read again from settings.json in the runner's order (`inOrder`), after any box save asked
    /// before it, and then nothing runs, is written or logged. Otherwise one log line, as for a setting, says how it
    /// ended, a failure leaves the page's one line, and the files are read again, so the button goes once the script
    /// has. A box ticked while the script runs is saved at once; the next round then puts the script back.
    @discardableResult
    public func removeFromThisMac() async -> Bool {
        guard !removingFromThisMac else { return false }
        removingFromThisMac = true
        defer { removingFromThisMac = false }
        let store = writer.store
        let boxOn = await inOrder { AppSettings.desksOnThisMac(in: store) }
        guard !boxOn else {
            await reload()
            return false
        }
        let ok = await thisMac.uninstall()
        removeFailed = !ok
        log(MenuLog.windowSetting(ok: ok))
        await reload()
        return ok
    }

    /// Ticks or clears Open at login (regular-app design rule 12): `register()` or `unregister()`, then `status()`,
    /// off the main thread; the box and its line then come from that status and how the change ended, and one log
    /// line says `login item: on ok`, `off ok` or `failed`. "Already registered" and "already unregistered" are what
    /// the person asked for, so they are `ok` (`LoginItemChange.isWhatWasAsked`); a refusal for approval is `failed`.
    /// It does not read the settings file or the list, and writes nothing to `settings.json`: macOS's record is the
    /// only one.
    ///
    /// It always publishes once the answer is in (`objectWillChange.send()`), even when neither the box nor its line
    /// changes, as after a second refused tick in a row: otherwise nothing is published, the view never reads the
    /// box's binding again, and the checkbox the click ticked can stay ticked while the runner and macOS say off.
    /// Apple's pages read for the regular-app design do not say what a SwiftUI checkbox shows after a click its
    /// binding did not take; the picture run's refused-tick rows are the evidence.
    public func setOpenAtLogin(_ on: Bool) async {
        let loginItem = self.loginItem
        let (change, status) = await inOrder { () -> (LoginItemChange, LoginItemStatus) in
            let change = on ? loginItem.register() : loginItem.unregister()
            return (change, loginItem.status())
        }
        objectWillChange.send()
        lastLoginChange = change
        showLogin(status: status)
        log(MenuLog.loginItem(on: on, ok: change.isWhatWasAsked))
    }

    /// The button's action: System Settings at Login Items.
    public func allowInLoginItems() {
        loginItem.openSystemSettingsLoginItems()
    }

    private func showLogin(status: LoginItemStatus) {
        let isOn = LoginRule.isOn(status)
        if openAtLogin != isOn { openAtLogin = isOn }
        let line = LoginRule.line(status: status, change: lastLoginChange)
        if loginLine != line { loginLine = line }
    }

    private func finish(_ outcome: SettingOutcome, section: String, field: SettingField) async {
        switch outcome {
        case .unchanged:
            return
        case .saved(let line):
            log(MenuLog.windowSetting(ok: true))
            lines[section] = line
        case .refused(let line):
            log(MenuLog.windowSetting(ok: false))
            lines[section] = line
        }
        await reload()
        if case .saved = outcome {
            await saved()
            if field.asksForCheck { check() }
        }
    }
}

/// A saved file that can't be read, in the menu's words.
struct ReadProblem: Error {
    let words: String
    init(_ words: String) { self.words = words }
}
