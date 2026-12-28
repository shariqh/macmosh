import Combine
import Foundation
import Testing
@testable import MacMoshKit

/// The Settings page's saves (issue 157): one field of one workhorse, or the terminal, through `WorkhorseSetting`
/// and the store's lock, in a temporary folder only.
@MainActor @Suite struct SettingsRunnerTests {
    private let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20",
                                         projectsFolder: "~/Development")
    private let spare = Workhorse.sample(id: "spare", name: "Spare", mode: .tabs)

    private struct Rig {
        let paths: Paths
        let store: WorkhorseStore
        let runner: SettingsRunner
        let log: Box<[String]>
        let reloaded: Box<Int>
        /// How many checks a save asked for.
        let checks: Box<Int>
        /// What the M was told, one value per `setInMenuBar` call.
        let moved: Box<[Bool]>
        /// macOS's login item, as this rig's stand-in answers.
        let login: FakeLoginItem
    }

    /// `readFirst: false` leaves out the first read, for a stand-in whose first `status()` is held.
    /// `thisMac` answers the script's calls on this Mac (Remove MacMosh from this Mac); none reaches a real script.
    private func rig(_ list: [Workhorse]? = nil, keyFiles: Set<String> = [],
                     login: FakeLoginItem = FakeLoginItem(status: .notRegistered), readFirst: Bool = true,
                     thisMac: FakeRunner = FakeRunner { _ in FakeRunner.ok() }) async throws -> Rig {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save(list ?? [attic, spare])
        let log = Box<[String]>([]), reloaded = Box(0), checks = Box(0), moved = Box<[Bool]>([])
        let runner = SettingsRunner(store: store, home: "/Users/alex", keyFileExists: { keyFiles.contains($0) },
                                    pickForMe: { .iterm2 }, log: { line in log.value.append(line) },
                                    saved: { reloaded.value += 1 }, check: { checks.value += 1 },
                                    loginItem: login, showsInMenuBar: true, setInMenuBar: { moved.value.append($0) },
                                    thisMac: LocalInstaller(paths: paths, runner: thisMac))
        if readFirst { await runner.reload() }
        return Rig(paths: paths, store: store, runner: runner, log: log, reloaded: reloaded, checks: checks, moved: moved,
                   login: login)
    }

    /// The saved list's fields as JSON objects, to show exactly which changed.
    private func fields(_ store: WorkhorseStore) throws -> [String: [String: String]] {
        let data = try Data(contentsOf: store.paths.workhorsesFile)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = object?["workhorses"] as? [[String: Any]] ?? []
        var out: [String: [String: String]] = [:]
        for w in list {
            out[w["id"] as? String ?? "?"] = w.mapValues { "\($0)" }
        }
        return out
    }

    private func changed(_ before: [String: [String: String]], _ after: [String: [String: String]]) -> [String] {
        var keys: [String] = []
        for (id, fields) in after {
            let old = before[id] ?? [:]
            for key in Set(fields.keys).union(old.keys).sorted() where fields[key] != old[key] {
                keys.append("\(id).\(key)")
            }
        }
        return keys.sorted()
    }

    @Test func theRunnerReadsTheSavedListAndTheSettings() async throws {
        let r = try await rig()
        try r.store.saveSettings(AppSettings(terminal: .appleTerminal))
        await r.runner.reload()
        let page = r.runner.page
        #expect(page.workhorses.map(\.id) == ["attic", "spare"])
        #expect(page.thisMac.chosen == "terminal")
        #expect(page.thisMac.pickLine.hasSuffix("On this Mac that is iTerm2."))
    }

    // MARK: Each setting's save

    private func save(_ r: Rig, _ field: SettingField, _ id: String, _ typed: String) async throws
        -> (outcome: SettingOutcome, changed: [String]) {
        let before = try fields(r.store)
        let outcome = await r.runner.save(field, of: id, typed: typed)
        return (outcome, changed(before, try fields(r.store)))
    }

    @Test func aNameIsSavedAndOnlyThatFieldChanges() async throws {
        let r = try await rig()
        let (outcome, changed) = try await save(r, .name, "attic", "Loft")
        #expect(outcome == .saved(SettingLine(field: .name, words: "Saved. The menu shows it at its next check.", isProblem: false)))
        #expect(changed == ["attic.name"])
        #expect(try r.store.find("attic").name == "Loft")
        #expect(r.runner.page.workhorses[0].heading == "Loft")
        #expect(r.runner.page.workhorses[0].under(.name)?.words == "Saved. The menu shows it at its next check.")
        #expect(r.log.value == ["window action: setting ok"])
        // The window's board is asked to read the list again, so the sidebar shows the name at once.
        #expect(r.reloaded.value == 1)
    }

    @Test func connectionAndPredictionAreSavedWhenClicked() async throws {
        let r = try await rig()
        for mode in ["tabs", "ssh", "mosh"] {
            let (outcome, changed) = try await save(r, .connection, "attic", mode)
            #expect(outcome == .saved(SettingLine(field: .connection, words: "Saved. Used by the next tab you open on a desk.",
                                                  isProblem: false)))
            #expect(changed == ["attic.mode"])
            #expect(try r.store.find("attic").mode.rawValue == mode)
        }
        for p in ["always", "never", "experimental", "adaptive"] {
            let (outcome, changed) = try await save(r, .prediction, "attic", p)
            #expect(outcome == .saved(SettingLine(field: .prediction, words: "Saved. Used by the next Mosh tab you open.",
                                                  isProblem: false)))
            #expect(changed == ["attic.prediction"])
            #expect(try r.store.find("attic").prediction.rawValue == p)
        }
        #expect(r.log.value == Array(repeating: "window action: setting ok", count: 7))
    }

    @Test func theProjectsFolderIsSavedThenEmptied() async throws {
        let r = try await rig()
        var (outcome, changed) = try await save(r, .projectsFolder, "spare", " ~/Projects ")
        #expect(outcome == .saved(SettingLine(field: .projectsFolder, words: "Saved. Used by the next New desk.", isProblem: false)))
        #expect(changed == ["spare.projectsFolder"])
        #expect(try r.store.find("spare").projectsFolder == "~/Projects")
        (outcome, changed) = try await save(r, .projectsFolder, "spare", "")
        #expect(outcome == .saved(SettingLine(field: .projectsFolder,
                                              words: "Saved. New desk has no folders to list until it is set.", isProblem: false)))
        #expect(changed == ["spare.projectsFolder"])
        #expect(try r.store.find("spare").projectsFolder == nil)
    }

    @Test func aKeyFileIsSavedAsTypedAndEmptiedToMacMoshsOwn() async throws {
        let r = try await rig(keyFiles: ["/Users/alex/.ssh/id_work"])
        var (outcome, changed) = try await save(r, .keyFile, "attic", "~/.ssh/id_work")
        #expect(outcome == .saved(SettingLine(field: .keyFile, words: "Saved. Used for Attic from the next check on.", isProblem: false)))
        #expect(changed == ["attic.identityFile"])
        #expect(try r.store.find("attic").identityFile == "~/.ssh/id_work")
        (outcome, changed) = try await save(r, .keyFile, "attic", "")
        #expect(outcome == .saved(SettingLine(field: .keyFile, words: "Saved. MacMosh's own key is used from the next check on.",
                                              isProblem: false)))
        #expect(changed == ["attic.identityFile"])
        #expect(try r.store.find("attic").identityFile == nil)
    }

    /// A field's save waits on the store's lock while `macmosh set` or a check holds it, so it runs on a thread of its
    /// own, not on one of Swift's shared threads (issue #279). The key file's check runs inside the save.
    @Test func aFieldSaveRunsOffSwiftsSharedThreads() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic, spare])
        let checkedOn = Box<[String?]>([])
        let runner = SettingsRunner(store: store, home: "/Users/alex",
                                    keyFileExists: { _ in checkedOn.value.append(Thread.current.name); return true },
                                    pickForMe: { .iterm2 }, log: { _ in }, loginItem: FakeLoginItem(status: .notRegistered))
        await runner.reload()
        let outcome = await runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_work")
        #expect(outcome == .saved(SettingLine(field: .keyFile, words: "Saved. Used for Attic from the next check on.", isProblem: false)))
        #expect(!checkedOn.value.isEmpty)
        #expect(checkedOn.value.allSatisfy { $0 == "MacMoshKit.awaitOnOwnThread" }, "\(checkedOn.value)")
    }

    @Test func theTerminalIsSavedInEachOfItsValues() async throws {
        let r = try await rig()
        for (value, stored) in [("iterm2", TerminalApp.iterm2), ("terminal", .appleTerminal)] {
            let outcome = await r.runner.chooseTerminal(value)
            #expect(outcome == .saved(SettingLine(field: .terminal, words: "Saved. Used by the next tab MacMosh opens.", isProblem: false)))
            #expect(try r.store.loadSettings().terminal == stored)
            #expect(r.runner.page.thisMac.chosen == value)
        }
        _ = await r.runner.chooseTerminal("auto")
        #expect(try r.store.loadSettings().terminal == nil)
        #expect(r.runner.page.thisMac.line?.words == "Saved. Used by the next tab MacMosh opens.")
        // The saved list is not touched by the terminal.
        #expect(try r.store.load() == [attic, spare])
        #expect(r.log.value == Array(repeating: "window action: setting ok", count: 3))
    }

    // MARK: The updates box

    @Test func theBoxSavesOnlyItsKey() async throws {
        let r = try await rig()
        try Data(#"{"terminal":"iterm2"}"#.utf8).write(to: r.paths.settingsFile)
        await r.runner.reload()
        #expect(r.runner.checksAutomatically)
        await r.runner.setChecksForUpdates(false)
        let saved = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: r.paths.settingsFile))
        #expect(saved.terminal == .iterm2)
        #expect(saved.checksForUpdates == false)
        #expect(r.log.value == ["window action: setting ok"])
        #expect(r.runner.lines.isEmpty)
        #expect(!r.runner.checksAutomatically)       // reloaded
        #expect(AppSettings.checksAutomatically(in: r.store) == false)
    }

    @Test func choosingATerminalKeepsTheBox() async throws {
        let r = try await rig()
        await r.runner.setChecksForUpdates(false)
        _ = await r.runner.chooseTerminal("terminal")
        let saved = try r.store.loadSettings()
        #expect(saved.terminal == .appleTerminal)
        #expect(saved.checksForUpdates == false)
    }

    @Test func aDamagedFileSavesNothingAndCountsAsOn() async throws {
        let r = try await rig()
        try Data("not JSON".utf8).write(to: r.paths.settingsFile)
        await r.runner.setChecksForUpdates(false)
        #expect(r.log.value == ["window action: setting failed"])
        #expect(try Data(contentsOf: r.paths.settingsFile) == Data("not JSON".utf8))
        #expect(AppSettings.checksAutomatically(in: r.store))
        #expect(r.runner.checksAutomatically)        // unreadable settings: on
    }

    // MARK: The menu bar box

    @Test func theMenuBarBoxSavesOnlyItsKeyAndMovesTheM() async throws {
        let r = try await rig()
        try Data(#"{"terminal":"iterm2"}"#.utf8).write(to: r.paths.settingsFile)
        await r.runner.reload()
        await r.runner.setShowsInMenuBar(false)
        let saved = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: r.paths.settingsFile))
        #expect(saved.terminal == .iterm2)
        #expect(saved.showsInMenuBar == false)
        #expect(r.moved.value == [false])
        #expect(!r.runner.showsInMenuBar)
        #expect(r.log.value == ["window action: setting ok"])
        #expect(r.runner.lines.isEmpty)
    }

    /// With a settings file that can't be read, clearing the box saves nothing and leaves the file as it was, but the
    /// M still leaves the menu bar and the box still shows clear, for this run; no line shows under the box, and at
    /// the next start the M is back (design 3.5, step 5; rule 15).
    @Test func aDamagedFileSavesNothingAndTheMStillFollows() async throws {
        let r = try await rig()
        try Data("not JSON".utf8).write(to: r.paths.settingsFile)
        await r.runner.setShowsInMenuBar(false)
        #expect(r.log.value == ["window action: setting failed"])
        #expect(try Data(contentsOf: r.paths.settingsFile) == Data("not JSON".utf8))
        #expect(r.moved.value == [false])
        #expect(!r.runner.showsInMenuBar)
        #expect(r.runner.lines.isEmpty)
        #expect(AppSettings.inMenuBar(in: r.store))
    }

    @Test func aMenuBarSaveCreatesTheSettingsFile() async throws {
        let r = try await rig()
        #expect(!FileManager.default.fileExists(atPath: r.paths.settingsFile.path))
        await r.runner.setShowsInMenuBar(false)
        #expect(try r.store.loadSettings().showsInMenuBar == false)
        #expect(r.log.value == ["window action: setting ok"])
    }

    @Test func choosingATerminalKeepsTheMenuBarBox() async throws {
        let r = try await rig()
        await r.runner.setShowsInMenuBar(false)
        _ = await r.runner.chooseTerminal("terminal")
        let saved = try r.store.loadSettings()
        #expect(saved.terminal == .appleTerminal)
        #expect(saved.showsInMenuBar == false)
    }

    // MARK: Desks on this Mac

    /// #136, design 5 (c) and part 9: the box saves only its own key, keeps every other key of settings.json, and asks
    /// for one round at once, so This Mac shows or goes without waiting for the next check.
    @Test func tickingSavesOnlyItsKeyAndAsksForARound() async throws {
        let r = try await rig()
        try Data(#"{"terminal":"iterm2","showsInMenuBar":false,"thisMacProjectsFolder":"/Users/alex/Projects"}"#.utf8)
            .write(to: r.paths.settingsFile)
        await r.runner.reload()
        await r.runner.setDesksOnThisMac(true)
        let saved = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: r.paths.settingsFile))
        #expect(saved == AppSettings(terminal: .iterm2, showsInMenuBar: false, desksOnThisMac: true,
                                     thisMacProjectsFolder: "/Users/alex/Projects"))
        #expect(r.runner.page.thisMac.desksOnThisMac)
        #expect(r.checks.value == 1)
        #expect(r.reloaded.value == 1)
        #expect(r.log.value == ["window action: setting ok"])
        #expect(r.runner.lines.isEmpty)
        #expect(r.moved.value.isEmpty)
        #expect(try r.store.load() == [attic, spare])
    }

    /// Unticking saves false and nothing else: no file under `hostHome` (the script, the agent's files, the desks'
    /// folder) is written, moved or removed; desks keep running until they are closed.
    @Test func untickingWritesNothingElse() async throws {
        let r = try await rig()
        let hostHome = try #require(r.paths.hostHome)
        try FileManager.default.createDirectory(at: hostHome.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: hostHome.appendingPathComponent("macmosh-host"))
        try Data("x".utf8).write(to: hostHome.appendingPathComponent("bin/tmux"))
        func listing() throws -> [String: Data] {
            var out: [String: Data] = [:]
            let walker = FileManager.default.enumerator(at: hostHome, includingPropertiesForKeys: nil)
            while let url = walker?.nextObject() as? URL {
                out[url.path] = (try? Data(contentsOf: url)) ?? Data()
            }
            return out
        }
        await r.runner.setDesksOnThisMac(true)
        let before = try listing()
        let listBefore = try Data(contentsOf: r.paths.workhorsesFile)
        await r.runner.setDesksOnThisMac(false)
        #expect(try listing() == before)
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == listBefore)
        #expect(try r.store.loadSettings() == AppSettings(desksOnThisMac: false))
        #expect(!r.runner.page.thisMac.desksOnThisMac)
        #expect(r.log.value == ["window action: setting ok", "window action: setting ok"])
    }

    /// A file that can't be read: nothing is saved, the file stays as it was, the box reads off, and no round is asked.
    @Test func aDamagedFileSavesNoDesksBox() async throws {
        let r = try await rig()
        try Data("not JSON".utf8).write(to: r.paths.settingsFile)
        await r.runner.setDesksOnThisMac(true)
        #expect(r.log.value == ["window action: setting failed"])
        #expect(try Data(contentsOf: r.paths.settingsFile) == Data("not JSON".utf8))
        #expect(!r.runner.page.thisMac.desksOnThisMac)
        #expect(!AppSettings.desksOnThisMac(in: r.store))
        #expect(r.checks.value == 0)
        #expect(r.reloaded.value == 0)
    }

    // MARK: Remove MacMosh from this Mac (#494)

    /// A script file in this rig's own temporary `hostHome`, never the real `~/.macmosh`.
    private func putScript(_ paths: Paths) throws -> URL {
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let script = try #require(LocalInvocation.scriptFile(paths))
        try Data("#!/bin/bash\n".utf8).write(to: script)
        return script
    }

    /// The runner itself refuses while the box is on, whatever the view shows: nothing runs, nothing is written or
    /// logged, and the script stays.
    @Test func removeIsRefusedWhileTheBoxIsOn() async throws {
        let calls = FakeRunner { _ in FakeRunner.ok() }
        let r = try await rig(thisMac: calls)
        let script = try putScript(r.paths)
        await r.runner.setDesksOnThisMac(true)
        r.log.value = []
        let settingsBefore = try Data(contentsOf: r.paths.settingsFile)
        #expect(await !r.runner.removeFromThisMac())
        #expect(calls.calls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: script.path))
        #expect(try Data(contentsOf: r.paths.settingsFile) == settingsBefore)
        #expect(r.log.value.isEmpty)
        #expect(!r.runner.page.thisMac.canRemove)
        #expect(r.runner.page.thisMac.removeLine == nil)
    }

    /// With the box off and the script there, the button shows; a removal runs `uninstall --keep-key` once, and once
    /// the script has gone the button hides. settings.json and the saved list are not touched.
    @Test func aRemovalRunsTheScriptsUninstallAndHidesTheButton() async throws {
        let calls = FakeRunner { argv in
            // What the script's own uninstall does to its file, in this rig's temporary folder only.
            if let script = argv.first(where: { $0.hasSuffix("/macmosh-host") }) { unlink(script) }
            return FakeRunner.ok()
        }
        let r = try await rig(thisMac: calls)
        let script = try putScript(r.paths)
        await r.runner.reload()
        #expect(r.runner.page.thisMac.canRemove)
        let listBefore = try Data(contentsOf: r.paths.workhorsesFile)
        let settingsBefore = try? Data(contentsOf: r.paths.settingsFile)
        #expect(await r.runner.removeFromThisMac())
        #expect(calls.calls.count == 1)
        #expect(Array(try #require(calls.calls.first).argv.suffix(2)) == ["uninstall", "--keep-key"])
        #expect(!FileManager.default.fileExists(atPath: script.path))
        #expect(!r.runner.page.thisMac.canRemove)
        #expect(r.runner.page.thisMac.removeLine == nil)
        #expect(r.log.value == ["window action: setting ok"])
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == listBefore)
        #expect((try? Data(contentsOf: r.paths.settingsFile)) == settingsBefore)
        #expect(r.checks.value == 0)
    }

    /// A removal that fails says so under the button, as a refused save does, and the button stays; the line goes
    /// when the page opens again.
    @Test func aFailedRemovalSaysSoAndKeepsTheButton() async throws {
        let calls = FakeRunner { _ in FakeRunner.failed(1) }
        let r = try await rig(thisMac: calls)
        _ = try putScript(r.paths)
        await r.runner.reload()
        #expect(await !r.runner.removeFromThisMac())
        #expect(calls.calls.count == 1)
        #expect(r.runner.page.thisMac.removeLine == "MacMosh couldn’t be removed from this Mac.")
        #expect(r.runner.page.thisMac.canRemove)
        #expect(r.log.value == ["window action: setting failed"])
        await r.runner.reload(clearingLines: true)
        #expect(r.runner.page.thisMac.removeLine == nil)
    }

    // MARK: A key saved by another writer in between

    /// This Mac's three keys, as `WindowActionRunner.updateThisMac` or the desks box would save them while another
    /// save of settings.json waits for the store's lock.
    private let savedBetween = AppSettings(desksOnThisMac: true, thisMacProjectsFolder: "/Users/alex/Projects",
                                           thisMacLastDeskCommand: "make test")

    /// Takes the store's lock (the same `flock` on `supportDir/lock` the store takes), starts `work` on a thread of its
    /// own, waits long enough for a writer that reads settings.json before taking the lock to have read it, then saves
    /// `savedBetween` as another writer holding the lock would and lets the lock go. A writer that reads only under the
    /// lock reads `savedBetween` and keeps it; one that read before writes back its older copy and drops the three keys.
    /// The wait is a guess at "has read by now": too short, and an older writer would pass, never a correct one fail.
    private func savedWhileHeld<T: Sendable>(_ paths: Paths, _ work: @escaping @Sendable () -> T) async throws -> T {
        let fd = open(paths.supportDir.appendingPathComponent("lock").path, O_RDWR | O_CREAT, 0o600)
        try #require(fd >= 0)
        defer { close(fd) }
        try #require(flock(fd, LOCK_EX) == 0)
        let running = Task { await awaitOnOwnThread(work) }
        try await Task.sleep(for: .milliseconds(300))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(savedBetween).write(to: paths.settingsFile)
        flock(fd, LOCK_UN)
        return await running.value
    }

    @Test(.timeLimit(.minutes(1))) func aTerminalChoiceKeepsAKeySavedInBetween() async throws {
        let r = try await rig()
        let writer = SettingsWriter(store: r.store, home: "/Users/alex", keyFileExists: { _ in false })
        let outcome = try await savedWhileHeld(r.paths) { writer.saveTerminal("terminal") }
        #expect(outcome == .saved(SettingLine(field: .terminal, words: "Saved. Used by the next tab MacMosh opens.", isProblem: false)))
        var expected = savedBetween
        expected.terminal = .appleTerminal
        let saved = try r.store.loadSettings()
        #expect(saved == expected)
    }

    @Test(.timeLimit(.minutes(1))) func theUpdatesBoxKeepsAKeySavedInBetween() async throws {
        let r = try await rig()
        let writer = SettingsWriter(store: r.store, home: "/Users/alex", keyFileExists: { _ in false })
        #expect(try await savedWhileHeld(r.paths) { writer.saveChecksForUpdates(false) })
        var expected = savedBetween
        expected.checksForUpdates = false
        let saved = try r.store.loadSettings()
        #expect(saved == expected)
    }

    @Test(.timeLimit(.minutes(1))) func theMenuBarBoxKeepsAKeySavedInBetween() async throws {
        let r = try await rig()
        let writer = SettingsWriter(store: r.store, home: "/Users/alex", keyFileExists: { _ in false })
        #expect(try await savedWhileHeld(r.paths) { writer.saveShowsInMenuBar(false) })
        var expected = savedBetween
        expected.showsInMenuBar = false
        let saved = try r.store.loadSettings()
        #expect(saved == expected)
    }

    // MARK: Open at login

    /// macOS's record is the only one: the page reads it when it opens and never changes it (regular-app design rule 12).
    @Test func theBoxReadsMacOSsRecordWhenThePageOpens() async throws {
        let cases: [(LoginItemStatus, Bool, LoginLine?)] = [(.enabled, true, nil), (.requiresApproval, true, .allow),
                                                            (.notRegistered, false, nil), (.notFound, false, nil)]
        for (status, isOn, line) in cases {
            let login = FakeLoginItem(status: status)
            let r = try await rig(login: login)
            await r.runner.reload(clearingLines: true)
            #expect(r.runner.openAtLogin == isOn)
            #expect(r.runner.loginLine == line)
            #expect(r.runner.page.thisMac.openAtLogin == isOn)
            #expect(r.runner.page.thisMac.loginLine == line)
            #expect(!login.calls.contains("register"))
            #expect(!login.calls.contains("unregister"))
            #expect(login.calls.allSatisfy { $0 == "status" })
            #expect(r.log.value.isEmpty)
        }
    }

    @Test func tickingRegistersAndClearingUnregisters() async throws {
        let login = FakeLoginItem(status: .notRegistered)
        let r = try await rig(login: login)
        await r.runner.reload()
        var before = login.calls.count
        await r.runner.setOpenAtLogin(true)
        #expect(Array(login.calls.dropFirst(before)) == ["register", "status"])
        #expect(r.runner.openAtLogin)
        #expect(r.runner.loginLine == nil)
        #expect(r.log.value == ["login item: on ok"])
        before = login.calls.count
        await r.runner.setOpenAtLogin(false)
        #expect(Array(login.calls.dropFirst(before)) == ["unregister", "status"])
        #expect(!r.runner.openAtLogin)
        #expect(r.runner.loginLine == nil)
        #expect(r.log.value == ["login item: on ok", "login item: off ok"])
    }

    @Test func approvalShowsTheButton() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .launchDeniedByUser, registered: .requiresApproval)
        let r = try await rig(login: login)
        await r.runner.setOpenAtLogin(true)
        #expect(r.runner.openAtLogin)
        #expect(r.runner.loginLine == .allow)
        #expect(r.runner.page.thisMac.loginLine == .allow)
        #expect(r.log.value == ["login item: failed"])
        r.runner.allowInLoginItems()
        #expect(login.calls.last == "open")
    }

    /// Ruling 5: the line stays through the background re-reads and goes when the page opens again.
    @Test func aRefusalShowsItsLineUntilThePageOpensAgain() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .failed, registered: .notRegistered)
        let r = try await rig(login: login)
        await r.runner.setOpenAtLogin(true)
        #expect(!r.runner.openAtLogin)
        #expect(r.runner.loginLine == .failed)
        #expect(r.log.value == ["login item: failed"])
        await r.runner.reload()
        #expect(r.runner.loginLine == .failed)
        #expect(r.runner.page.thisMac.loginLine == .failed)
        await r.runner.reload(clearingLines: true)
        #expect(r.runner.loginLine == nil)
    }

    @Test func alreadyAskedIsNoLine() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .alreadyRegistered, registered: .enabled,
                                  unregister: .jobNotFound, unregistered: .notRegistered)
        let r = try await rig(login: login)
        await r.runner.setOpenAtLogin(true)
        #expect(r.runner.openAtLogin)
        #expect(r.runner.loginLine == nil)
        #expect(r.log.value == ["login item: on ok"])
        await r.runner.setOpenAtLogin(false)
        #expect(!r.runner.openAtLogin)
        #expect(r.runner.loginLine == nil)
        #expect(r.log.value == ["login item: on ok", "login item: off ok"])
    }

    /// Rule 12's row for `.enabled` is "ticked, none": once the person allows MacMosh in System Settings, the next read
    /// takes the button away, though the last change was a refusal for approval.
    @Test func theButtonGoesOnceMacOSSaysEnabled() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .launchDeniedByUser, registered: .requiresApproval)
        let r = try await rig(login: login)
        await r.runner.setOpenAtLogin(true)
        #expect(r.runner.loginLine == .allow)
        login.setStatus(.enabled)
        await r.runner.reload()
        #expect(r.runner.loginLine == nil)
        #expect(r.runner.openAtLogin)
    }

    /// Ruling 5: the refusal line stays through a background read and goes when the page opens again, or at the next
    /// change of the box that works.
    @Test func theRefusalLineGoesAtTheNextChange() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .failed, registered: .notRegistered)
        let r = try await rig(login: login)
        await r.runner.setOpenAtLogin(true)
        #expect(r.runner.loginLine == .failed)
        await r.runner.reload()
        #expect(r.runner.loginLine == .failed)
        await r.runner.reload(clearingLines: true)
        #expect(r.runner.loginLine == nil)
        await r.runner.setOpenAtLogin(true)
        #expect(r.runner.loginLine == .failed)
        await r.runner.setOpenAtLogin(false)
        #expect(r.runner.loginLine == nil)
    }

    /// A second refused tick changes neither the box nor its line, yet the click ticked the checkbox: the runner still
    /// publishes, so the view reads the box's value again (fix wave A1).
    @Test func aRefusedTickAlwaysPublishes() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .failed, registered: .notRegistered)
        let r = try await rig(login: login)
        let emitted = Box(0)
        let watching = r.runner.objectWillChange.sink { _ in emitted.value += 1 }
        await r.runner.setOpenAtLogin(true)
        let afterFirst = emitted.value
        #expect(afterFirst >= 1)
        await r.runner.setOpenAtLogin(true)
        #expect(emitted.value - afterFirst >= 1)
        #expect(!r.runner.openAtLogin)
        #expect(r.runner.loginLine == .failed)
        watching.cancel()
    }

    @Test func nothingAboutLoginIsSaved() async throws {
        let r = try await rig()
        try r.store.saveSettings(AppSettings(terminal: .iterm2))
        let bytes = try Data(contentsOf: r.paths.settingsFile)
        await r.runner.setOpenAtLogin(true)
        #expect(try Data(contentsOf: r.paths.settingsFile) == bytes)
        await r.runner.setOpenAtLogin(false)
        #expect(try Data(contentsOf: r.paths.settingsFile) == bytes)
        // An unreadable file does not stop the box: it does not use the file (rule 15).
        let damaged = try await rig()
        try Data("not JSON".utf8).write(to: damaged.paths.settingsFile)
        await damaged.runner.reload()
        await damaged.runner.setOpenAtLogin(true)
        #expect(damaged.login.calls.contains("register"))
        #expect(damaged.runner.openAtLogin)
        #expect(damaged.runner.settings == nil)
        #expect(try Data(contentsOf: damaged.paths.settingsFile) == Data("not JSON".utf8))
    }

    /// The page opened again forgets the last changes' lines; the next save sets only its own section's.
    @Test func openingThePageAgainClearsTheLinesAndTheNextSaveSetsOnlyItsOwn() async throws {
        let r = try await rig()
        _ = await r.runner.save(.name, of: "attic", typed: "Loft")
        _ = await r.runner.chooseTerminal("iterm2")
        #expect(r.runner.lines.count == 2)
        await r.runner.reload(clearingLines: true)
        #expect(r.runner.lines.isEmpty)
        _ = await r.runner.save(.connection, of: "spare", typed: "mosh")
        #expect(Array(r.runner.lines.keys) == ["spare"])
        #expect(r.runner.page.workhorses.map { $0.line?.field } == [nil, .connection])
        #expect(r.runner.page.thisMac.line == nil)
    }

    /// A desk's window lines depend on its connection and on the terminal (`WindowLinesGate`), which the last check
    /// read. A save of either asks for one ordinary check, which the save does not wait for; no other save asks.
    @Test func aConnectionOrTerminalSaveAsksForOneCheckAndDoesNotWaitForIt() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic, spare])
        let gate = Gate(), asked = Box(0)
        let runner = SettingsRunner(store: store, home: "/Users/alex", keyFileExists: { _ in true },
                                    pickForMe: { .iterm2 }, log: { _ in },
                                    check: { asked.value += 1; Task { await gate.hold() } },
                                    loginItem: FakeLoginItem(status: .notRegistered))
        await runner.reload()
        _ = await runner.save(.connection, of: "attic", typed: "tabs")
        #expect(asked.value == 1)
        // The save has returned while its check is still held.
        #expect(await gate.reached())
        await gate.open()
        _ = await runner.chooseTerminal("iterm2")
        #expect(asked.value == 2)
        #expect(await gate.reached())
        await gate.open()
        for (field, typed) in [(SettingField.name, "Loft"), (.prediction, "never"), (.projectsFolder, "~/Code"),
                               (.connection, "tabs"), (.name, "")] {
            _ = await runner.save(field, of: "attic", typed: typed)
        }
        // A name, a prediction, a folder, a value already saved and a refusal ask for none.
        #expect(asked.value == 2)
    }

    // MARK: Refusals

    @Test func anEmptyNameSavesNothingAndSaysWhy() async throws {
        let r = try await rig()
        let bytes = try Data(contentsOf: r.paths.workhorsesFile)
        let (outcome, changed) = try await save(r, .name, "attic", "  ")
        #expect(outcome == .refused(SettingLine(field: .name, words: "The name can't be empty.", isProblem: true)))
        #expect(changed.isEmpty)
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
        #expect(r.runner.page.workhorses[0].under(.name)?.words == "The name can't be empty.")
        #expect(r.runner.page.workhorses[0].name == "Attic")
        #expect(r.log.value == ["window action: setting failed"])
    }

    @Test func aKeyFileWithNoFileSavesNothing() async throws {
        let r = try await rig()
        let bytes = try Data(contentsOf: r.paths.workhorsesFile)
        let (outcome, _) = try await save(r, .keyFile, "attic", "~/.ssh/id_typo")
        #expect(outcome == .refused(SettingLine(field: .keyFile, words: "There is no file at ~/.ssh/id_typo on this Mac, so it was not saved.",
                                                isProblem: true)))
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
        let relative = await r.runner.save(.keyFile, of: "attic", typed: "keys/work")
        #expect(relative == .refused(SettingLine(field: .keyFile, words: "Type a full path, starting with / or with ~.",
                                                 isProblem: true)))
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
    }

    /// The page was shown with Den on it, then Den was taken off the list (by `macmosh remove`, say): nothing is
    /// written, and the page says so in one line.
    @Test func aWorkhorseRemovedBeforeTheClickIsNotWritten() async throws {
        let den = Workhorse.sample(id: "den", name: "Den")
        let r = try await rig([attic, den])
        #expect(r.runner.page.workhorses.map(\.id) == ["attic", "den"])
        try r.store.remove(id: "den")
        let bytes = try Data(contentsOf: r.paths.workhorsesFile)
        let outcome = await r.runner.save(.connection, of: "den", typed: "ssh")
        #expect(outcome == .refused(SettingLine(field: .connection, words: "Den is no longer on MacMosh's list, so nothing was saved.",
                                                isProblem: true)))
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
        #expect(try r.store.load().map(\.id) == ["attic"])
        #expect(r.runner.page.workhorses.map(\.id) == ["attic"])
        #expect(r.runner.page.notices == ["Den is no longer on MacMosh's list, so nothing was saved."])
        #expect(r.log.value == ["window action: setting failed"])
    }

    @Test func aFieldLeftUnchangedSavesNothingAndLogsNothing() async throws {
        let r = try await rig()
        let bytes = try Data(contentsOf: r.paths.workhorsesFile)
        #expect(await r.runner.save(.name, of: "attic", typed: "Attic") == .unchanged)
        #expect(await r.runner.save(.projectsFolder, of: "attic", typed: "~/Development") == .unchanged)
        #expect(await r.runner.save(.keyFile, of: "attic", typed: "") == .unchanged)
        #expect(await r.runner.save(.connection, of: "spare", typed: "tabs") == .unchanged)
        #expect(await r.runner.chooseTerminal("auto") == .unchanged)
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
        #expect(!FileManager.default.fileExists(atPath: r.paths.settingsFile.path))
        #expect(r.log.value.isEmpty)
        #expect(r.runner.page.workhorses.allSatisfy { $0.line == nil })
    }

    @Test func anUnreadableListSavesNothingAndGivesTheStoresSentence() async throws {
        let r = try await rig()
        try Data("not JSON".utf8).write(to: r.paths.workhorsesFile)
        let outcome = await r.runner.save(.name, of: "attic", typed: "Loft")
        guard case .refused(let line) = outcome else { Issue.record("not refused: \(outcome)"); return }
        #expect(line.words.hasPrefix("Can't read MacMosh's saved settings: workhorses.json:"))
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == Data("not JSON".utf8))
        #expect(r.runner.page.none?.hasPrefix("Can't read MacMosh's saved settings") == true)
    }

    /// The page left while a key file was being refused (focus leaving sends it): when the page opens again, the
    /// refusal is still under its field. Saved lines go, and so does a line about a workhorse no longer listed.
    @Test func aRefusalIsStillShownWhenThePageOpensAgain() async throws {
        let den = Workhorse.sample(id: "den", name: "Den")
        let r = try await rig([attic, spare, den])
        _ = await r.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_typo")
        _ = await r.runner.save(.name, of: "spare", typed: "Loft")
        try r.store.remove(id: "den")
        _ = await r.runner.save(.connection, of: "den", typed: "ssh")
        await r.runner.reload(clearingLines: true)
        let page = r.runner.page
        #expect(page.workhorses[0].under(.keyFile)?.words == "There is no file at ~/.ssh/id_typo on this Mac, so it was not saved.")
        #expect(page.workhorses[0].opensAdvanced)
        #expect(page.workhorses[1].line == nil)
        #expect(page.notices.isEmpty)
    }

    /// A field the person did not edit sends what it showed. If the file changed since (`macmosh set` in a
    /// terminal), that is not a change: nothing is written back over the other writer's value, and nothing is logged.
    @Test func aFieldPassedThroughWithoutTypingNeverWritesBackWhatItShowed() async throws {
        let r = try await rig(keyFiles: ["/Users/alex/.ssh/id_work", "/Users/alex/.ssh/id_new"])
        _ = await r.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_work")
        r.log.value = []
        try r.store.update(id: "attic") { w in
            w.projectsFolder = "~/Code"
            w.name = "Den"
            w.identityFile = "~/.ssh/id_new"
        }
        let bytes = try Data(contentsOf: r.paths.workhorsesFile)
        #expect(await r.runner.save(.projectsFolder, of: "attic", typed: "~/Development", shown: "~/Development") == .unchanged)
        #expect(await r.runner.save(.name, of: "attic", typed: "Attic ", shown: "Attic") == .unchanged)
        #expect(await r.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_work", shown: "~/.ssh/id_work") == .unchanged)
        #expect(try Data(contentsOf: r.paths.workhorsesFile) == bytes)
        #expect(r.log.value.isEmpty)
        // What the person did type is still saved, against the file as it is now.
        #expect(await r.runner.save(.projectsFolder, of: "attic", typed: "~/Notes", shown: "~/Development")
                == .saved(SettingLine(field: .projectsFolder, words: "Saved. Used by the next New desk.", isProblem: false)))
        let w = try r.store.find("attic")
        #expect(w.projectsFolder == "~/Notes" && w.name == "Den" && w.identityFile == "~/.ssh/id_new")
    }

    /// Two reads of the files that end out of order: the older never replaces what the newer showed.
    @Test func anOlderReadNeverReplacesANewerOne() async throws {
        let r = try await rig()
        let gate = Gate()
        r.runner.holdRead = { _ in await gate.hold() }
        let older = Task { await r.runner.reload() }
        #expect(await gate.reached())
        r.runner.holdRead = nil
        try r.store.update(id: "attic") { $0.name = "Loft" }
        await r.runner.reload()
        #expect(r.runner.page.workhorses[0].name == "Loft")
        await gate.open()
        await older.value
        #expect(r.runner.page.workhorses[0].name == "Loft")
    }

    // MARK: Issue #435: each caller's main-actor part runs in the order its work ended

    /// Holds the first piece of the runner's work that ends from now on, before it takes its turn to return, and counts
    /// every piece that ends. A resumed continuation goes back through Swift's shared pool before it reaches the main
    /// actor, so this order happens by itself now and then; the hold makes it happen every time.
    private func holdFirstReturn(_ runner: SettingsRunner) -> (Gate, Box<Int>) {
        let gate = Gate(), ended = Box(0)
        runner.holdReturn = {
            ended.value += 1
            if ended.value == 1 { await gate.hold() }
        }
        return (gate, ended)
    }

    /// Whether `condition` comes to hold, looked at between other main-actor work: 2,000 looks, 10 ms apart, so 20
    /// seconds when nothing holds the test up. It counts looks, not time, because a test run can be held up for longer
    /// than that (issue #267): a wait that ended by the clock gave up after a single look. With the gate's 30 seconds
    /// of looks, a test still ends within its one-minute limit when nothing holds it up.
    private func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// A read asked before a tick, whose work ended first but reached the main actor last: its older status never
    /// clears the box.
    @Test(.timeLimit(.minutes(1))) func anOlderReadShownAfterAChangeDoesNotUndoIt() async throws {
        let r = try await rig()
        let (gate, ended) = holdFirstReturn(r.runner)
        let read = Task { await r.runner.reload() }
        #expect(await gate.reached(within: .seconds(30)))
        let tick = Task { await r.runner.setOpenAtLogin(true) }
        #expect(await eventually { ended.value == 2 })
        await gate.open()
        await read.value
        await tick.value
        #expect(r.runner.openAtLogin)
    }

    /// The same order for a page opening asked before a refused tick: the refusal's line stays, because the page
    /// opened before the tick (ruling 5).
    @Test(.timeLimit(.minutes(1))) func anOlderPageOpeningShownAfterAChangeKeepsItsLine() async throws {
        let login = FakeLoginItem(status: .notRegistered, register: .failed, registered: .notRegistered)
        let r = try await rig(login: login)
        let (gate, ended) = holdFirstReturn(r.runner)
        let read = Task { await r.runner.reload(clearingLines: true) }
        #expect(await gate.reached(within: .seconds(30)))
        let tick = Task { await r.runner.setOpenAtLogin(true) }
        #expect(await eventually { ended.value == 2 })
        await gate.open()
        await read.value
        await tick.value
        #expect(r.runner.loginLine == .failed)
    }

    /// A tick then a clear, the tick's reaching the main actor last: the log lines and the box follow the clicks.
    @Test(.timeLimit(.minutes(1))) func aTickThenAClearLogInTheOrderClicked() async throws {
        let r = try await rig()
        let (gate, ended) = holdFirstReturn(r.runner)
        let tick = Task { await r.runner.setOpenAtLogin(true) }
        #expect(await gate.reached(within: .seconds(30)))
        let clear = Task { await r.runner.setOpenAtLogin(false) }
        #expect(await eventually { ended.value == 2 })
        await gate.open()
        await tick.value
        await clear.value
        #expect(r.log.value == ["login item: on ok", "login item: off ok"])
        #expect(!r.runner.openAtLogin)
    }

    // MARK: One order for the runner's work (the tests that hold a call are in `HeldCalls`, below)

    /// Off then on, asked one after the other: the file, the box and the M end on, every time.
    @Test func offThenOnKeepsOn() async throws {
        for _ in 0..<20 {
            let r = try await rig()
            let off = Task { await r.runner.setShowsInMenuBar(false) }
            let on = Task { await r.runner.setShowsInMenuBar(true) }
            await off.value
            await on.value
            #expect(try r.store.loadSettings().showsInMenuBar == true)
            #expect(r.runner.showsInMenuBar)
            #expect(r.moved.value.last == true)
        }
    }

    // MARK: Beside a background check

    /// A check's `absorb` writes the report's fields; a save writes one setting. Both go through `update` under the
    /// store's lock, so in either order, and at the same moment, the file ends with both, and `lastDeskCommand`
    /// stays.
    @Test func aSaveAndACheckForTheSameWorkhorseKeepBothWritesInEitherOrder() async throws {
        var start = attic
        start.lastDeskCommand = "claude --continue"
        let r = try await rig([start, spare])
        let seen = Date(timeIntervalSince1970: 1_800_000_000)
        func report(_ address: String) -> CheckResult {
            var w = attic
            w.homeAddress = address
            w.lastSeen = seen
            return CheckResult(workhorse: w, state: .ready(signIns: true), status: HostStatus.sampleWithDesk,
                               probes: ProbeSet(), answeredAt: address, homeReachable: true, checkedAt: seen)
        }
        // The check first, then the save.
        try r.store.absorb(report("192.168.1.21"))
        _ = await r.runner.save(.name, of: "attic", typed: "Loft")
        var w = try r.store.find("attic")
        #expect(w.name == "Loft" && w.homeAddress == "192.168.1.21" && w.lastSeen == seen)
        #expect(w.lastDeskCommand == "claude --continue")
        // The save first, then the check, whose workhorse still has the old name and folder.
        _ = await r.runner.save(.projectsFolder, of: "attic", typed: "~/Projects")
        try r.store.absorb(report("192.168.1.22"))
        w = try r.store.find("attic")
        #expect(w.name == "Loft" && w.projectsFolder == "~/Projects" && w.homeAddress == "192.168.1.22")
        #expect(w.lastDeskCommand == "claude --continue")
        // At the same moment, many times over: every save and every check lands.
        let store = r.store
        for round in 0..<20 {
            let address = "192.168.1.\(30 + round)"
            let result = report(address)
            let check = Task.detached { try store.absorb(result) }
            let value = round.isMultiple(of: 2) ? "never" : "always"
            _ = await r.runner.save(.prediction, of: "attic", typed: value)
            try await check.value
            w = try r.store.find("attic")
            #expect(w.prediction.rawValue == value && w.homeAddress == address)
            #expect(w.name == "Loft" && w.projectsFolder == "~/Projects" && w.lastDeskCommand == "claude --continue")
        }
        // Spare was never touched.
        #expect(try r.store.find("spare") == spare)
    }

    /// The runner's own write, under the lock, re-reads the record, so a field another process changed since the
    /// page was shown is kept.
    @Test func aChangeMadeElsewhereSinceThePageWasShownIsKept() async throws {
        let r = try await rig()
        try r.store.update(id: "attic") { $0.mode = .ssh }   // `macmosh set attic mode ssh`, say
        _ = await r.runner.save(.name, of: "attic", typed: "Loft")
        let w = try r.store.find("attic")
        #expect(w.name == "Loft" && w.mode == .ssh)
    }

    // MARK: Issue #160, item 5: a second value for one field, asked while the first is being saved

    /// A runner whose first key-file check waits for `gate`, so the first save is held while it runs, on a thread of
    /// its own. Each check records the path it looked for and the key file stored at that moment. A path that ends in
    /// `id_typo` has no file.
    private struct HeldSave {
        let store: WorkhorseStore
        let runner: SettingsRunner
        let gate: DispatchSemaphore
        let checks: Box<[String]>
        let log: Box<[String]>
    }

    private func heldSave() async throws -> HeldSave {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([attic, spare])
        let gate = DispatchSemaphore(value: 0), checks = Box<[String]>([]), log = Box<[String]>([])
        let runner = SettingsRunner(store: store, home: "/Users/alex", keyFileExists: { path in
            let stored = (try? store.find("attic"))?.identityFile ?? "none"
            checks.value.append("\(path) with \(stored)")
            if checks.value.count == 1 { _ = gate.wait(timeout: .now() + 120) }
            return !path.hasSuffix("id_typo")
        }, pickForMe: { .iterm2 }, log: { log.value.append($0) }, loginItem: FakeLoginItem(status: .notRegistered))
        await runner.reload()
        return HeldSave(store: store, runner: runner, gate: gate, checks: checks, log: log)
    }

    private let keyFileSaved = SettingOutcome.saved(SettingLine(field: .keyFile, words: "Saved. Used for Attic from the next check on.",
                                                                isProblem: false))

    /// Return pressed on one key file, then another typed and the field left before the first save has ended: the
    /// second waits until the first has ended and is then saved, so it is what is stored, and its caller gets its own
    /// outcome. Its check ran after the first value was written: the two saves never overlapped.
    @Test(.timeLimit(.minutes(1))) func aSecondValueAskedWhileTheFirstIsSavedIsSavedAfterIt() async throws {
        let h = try await heldSave()
        let first = Task { await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_a") }
        #expect(await eventually { h.checks.value.count == 1 })
        let asked = Box(0)
        let second = Task { asked.value += 1; return await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_b") }
        #expect(await eventually { asked.value == 1 })
        h.gate.signal()
        #expect(await first.value == keyFileSaved)
        #expect(await second.value == keyFileSaved)
        #expect(try h.store.find("attic").identityFile == "~/.ssh/id_b")
        #expect(h.checks.value == ["/Users/alex/.ssh/id_a with none", "/Users/alex/.ssh/id_b with ~/.ssh/id_a"])
        #expect(h.log.value == ["window action: setting ok", "window action: setting ok"])
        #expect(h.runner.stored(.keyFile, of: "attic") == "~/.ssh/id_b")
    }

    /// Three values asked while the first is being saved: the last one asked is what is stored, and its caller gets
    /// its own outcome.
    @Test(.timeLimit(.minutes(1))) func threeValuesAskedWhileTheFirstIsSavedLeaveTheLast() async throws {
        let h = try await heldSave()
        let first = Task { await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_a") }
        #expect(await eventually { h.checks.value.count == 1 })
        let asked = Box(0)
        var later: [Task<SettingOutcome, Never>] = []
        for name in ["id_b", "id_c", "id_d"] {
            later.append(Task { asked.value += 1; return await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/\(name)") })
            #expect(await eventually { asked.value == later.count })
        }
        h.gate.signal()
        _ = await first.value
        var outcomes: [SettingOutcome] = []
        for task in later { outcomes.append(await task.value) }
        #expect(outcomes.last == keyFileSaved)
        #expect(try h.store.find("attic").identityFile == "~/.ssh/id_d")
        #expect(h.runner.stored(.keyFile, of: "attic") == "~/.ssh/id_d")
    }

    /// A second value that is refused, asked while the first is being saved: its refusal is shown under the field, and
    /// the first value stays.
    @Test(.timeLimit(.minutes(1))) func aSecondValueRefusedWhileTheFirstIsSavedShowsItsRefusal() async throws {
        let h = try await heldSave()
        let first = Task { await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_a") }
        #expect(await eventually { h.checks.value.count == 1 })
        let asked = Box(0)
        let second = Task { asked.value += 1; return await h.runner.save(.keyFile, of: "attic", typed: "~/.ssh/id_typo") }
        #expect(await eventually { asked.value == 1 })
        h.gate.signal()
        let refusal = "There is no file at ~/.ssh/id_typo on this Mac, so it was not saved."
        #expect(await first.value == keyFileSaved)
        #expect(await second.value == .refused(SettingLine(field: .keyFile, words: refusal, isProblem: true)))
        #expect(h.runner.page.workhorses[0].under(.keyFile)?.words == refusal)
        #expect(try h.store.find("attic").identityFile == "~/.ssh/id_a")
        #expect(h.log.value == ["window action: setting ok", "window action: setting failed"])
    }
}


/// The tests that hold a call of the runner's work, `register()` or `status()` until they let it go. A held call blocks
/// the thread of the runner's own serial Dispatch queue (`SettingsRunner.order`), not a thread of Swift's shared pool
/// (issue #441). `.serialized` keeps it to one held call at a time in the whole run, each held for at most a few
/// hundred milliseconds; the stand-in's wait for a held call to begin (`FakeLoginItem.registerBegan()`, `statusBegan()`) runs on a Dispatch
/// queue, outside the pool.
extension SettingsRunnerTests {
    @MainActor @Suite(.serialized) struct HeldCalls {
        /// The enclosing suite's rig and its two workhorses.
        private let outer = SettingsRunnerTests()

        /// Work asked second waits until the work asked first has ended, however long that takes. The gate's limit is
        /// only there so that a test that never opens it does not hold a thread for good: it is two minutes, because a
        /// test run can be held up for longer than ten seconds (issue #267), and with a limit of ten the first work
        /// ended by itself in such a run, before this test had looked.
        @Test func workRunsInTheOrderAsked() async throws {
            let r = try await outer.rig()
            let recorded = Box<[String]>([])
            let gate = DispatchSemaphore(value: 0)
            let first = Task {
                await r.runner.inOrder {
                    _ = gate.wait(timeout: .now() + 120)
                    recorded.value.append("a")
                }
            }
            let second = Task { await r.runner.inOrder { recorded.value.append("b") } }
            try await Task.sleep(for: .milliseconds(200))
            #expect(recorded.value.isEmpty)
            gate.signal()
            await first.value
            await second.value
            #expect(recorded.value == ["a", "b"])
        }

        /// A tick then a clear, the second asked while the first's `register()` is still running: macOS ends with the
        /// item unregistered and the box clear.
        @Test func tickedThenClearedLeavesItClear() async throws {
            let login = FakeLoginItem(status: .notRegistered, holdFirstRegister: true)
            let r = try await outer.rig(login: login)
            let before = login.calls.count
            let tick = Task { await r.runner.setOpenAtLogin(true) }
            #expect(await login.registerBegan())
            let clear = Task { await r.runner.setOpenAtLogin(false) }
            try await Task.sleep(for: .milliseconds(100))
            login.letRegisterGo()
            await tick.value
            await clear.value
            #expect(Array(login.calls.dropFirst(before)) == ["register", "status", "unregister", "status"])
            #expect(!r.runner.openAtLogin)
            #expect(r.log.value == ["login item: on ok", "login item: off ok"])
        }

        /// A read asked before a tick, whose `status()` was still running: its older answer never undoes the tick's.
        @Test func anOlderReadDoesNotUndoAChange() async throws {
            let login = FakeLoginItem(status: .notRegistered, holdFirstStatus: true)
            let r = try await outer.rig(login: login, readFirst: false)
            let read = Task { await r.runner.reload() }
            #expect(await login.statusBegan())
            let tick = Task { await r.runner.setOpenAtLogin(true) }
            try await Task.sleep(for: .milliseconds(100))
            login.letStatusGo()
            await read.value
            await tick.value
            #expect(r.runner.openAtLogin)
        }

        /// The menu-bar box's save, asked while Open at login's `register()` runs, waits until that ends.
        @Test func theMenuBarSaveWaitsItsTurn() async throws {
            let login = FakeLoginItem(status: .notRegistered, holdFirstRegister: true)
            let r = try await outer.rig(login: login)
            let tick = Task { await r.runner.setOpenAtLogin(true) }
            #expect(await login.registerBegan())
            let menuBar = Task { await r.runner.setShowsInMenuBar(false) }
            try await Task.sleep(for: .milliseconds(200))
            #expect(AppSettings.inMenuBar(in: r.store))
            #expect(r.runner.showsInMenuBar)
            login.letRegisterGo()
            await tick.value
            await menuBar.value
            #expect(try r.store.loadSettings().showsInMenuBar == false)
            #expect(r.moved.value == [false])
        }

        /// The Desks on this Mac box's save, asked while Open at login's `register()` is held, waits behind it on the
        /// runner's serial queue (`inOrder`): nothing is saved and no check is asked until `register()` ends.
        @Test func theBoxSaveWaitsItsTurn() async throws {
            let login = FakeLoginItem(status: .notRegistered, holdFirstRegister: true)
            let r = try await outer.rig(login: login)
            let tick = Task { await r.runner.setOpenAtLogin(true) }
            #expect(await login.registerBegan())
            let box = Task { await r.runner.setDesksOnThisMac(true) }
            try await Task.sleep(for: .milliseconds(200))
            #expect(!AppSettings.desksOnThisMac(in: r.store))
            #expect(r.checks.value == 0)
            login.letRegisterGo()
            await tick.value
            await box.value
            #expect(try r.store.loadSettings().desksOnThisMac == true)
            #expect(r.runner.page.thisMac.desksOnThisMac)
            #expect(r.checks.value == 1)
        }

        /// Issue #160, item 5: two terminal choices clicked while the first waits its turn behind Open at login's
        /// `register()`. The second is not dropped: the last one clicked is what is saved.
        @Test func aSecondTerminalChoiceIsSavedAfterTheFirst() async throws {
            let login = FakeLoginItem(status: .notRegistered, holdFirstRegister: true)
            let r = try await outer.rig(login: login)
            let tick = Task { await r.runner.setOpenAtLogin(true) }
            #expect(await login.registerBegan())
            let asked = Box(0)
            let first = Task { asked.value += 1; return await r.runner.chooseTerminal("terminal") }
            let second = Task { asked.value += 1; return await r.runner.chooseTerminal("iterm2") }
            #expect(await outer.eventually { asked.value == 2 })
            login.letRegisterGo()
            await tick.value
            let saved = SettingOutcome.saved(SettingLine(field: .terminal, words: "Saved. Used by the next tab MacMosh opens.",
                                                         isProblem: false))
            #expect(await first.value == saved)
            #expect(await second.value == saved)
            #expect(try r.store.loadSettings().terminal == .iterm2)
            #expect(r.runner.page.thisMac.chosen == "iterm2")
        }
    }
}

/// Holds one task until the test opens it.
actor Gate {
    private var held: CheckedContinuation<Void, Never>?
    var waiting: Bool { held != nil }

    func hold() async {
        await withCheckedContinuation { held = $0 }
    }

    func open() {
        held?.resume()
        held = nil
    }

    /// Whether a task comes to be held. It looks every 10 ms for as many looks as fit in `within`: 500 by default, so
    /// five seconds when nothing holds the test up, and more where a test asks for longer, as the tests of issue #435
    /// do. It counts looks, not time, because a test run can be held up for longer than five seconds (issue #267): a
    /// wait that ended by the clock gave up after a single look, straight after a sleep that came back late.
    func reached(within: Duration = .seconds(5)) async -> Bool {
        for _ in 0..<Int(within / .milliseconds(10)) {
            if held != nil { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return held != nil
    }
}

/// The gate's own wait (issue #270): it must still say no when nothing is ever held, and yes when the hold comes late.
@Suite struct GateTests {
    @Test func aGateNothingReachesSaysSo() async {
        #expect(await Gate().reached(within: .milliseconds(50)) == false)
    }

    @Test func aHoldThatComesLateIsSeen() async {
        let gate = Gate()
        let held = Task {
            try? await Task.sleep(for: .milliseconds(50))
            await gate.hold()
        }
        // A hold nobody saw is not waited for: opening the gate before the hold would leave it held for good.
        guard await gate.reached() else {
            held.cancel()
            Issue.record("the hold was never seen")
            return
        }
        await gate.open()
        await held.value
    }
}
