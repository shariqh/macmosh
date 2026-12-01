import Foundation
import Testing
@testable import MacMoshKit

/// Lines written to the log, collected behind a lock.
private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

/// A command runner that holds every call until released, so a test can act while one runs.
private final class HeldRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var made = 0
    var calls: Int { lock.withLock { made } }

    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             stdin: Data?, timeout: Duration) async -> CommandResult {
        await withCheckedContinuation { c in lock.withLock { made += 1; waiting.append(c) } }
        return FakeRunner.ok()
    }

    func release() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in defer { waiting = [] }; return waiting }
        all.forEach { $0.resume() }
    }

    func waitFor(_ count: Int) async -> Bool {
        for _ in 0..<5_000 {
            if lock.withLock({ waiting.count }) >= count { return true }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return false
    }
}

/// Each Mac's script version and whether it is Locked, for the next check; a test changes them and checks again.
private final class Macs: @unchecked Sendable {
    private let lock = NSLock()
    private var versions: [String: String]
    private var locked: Set<String> = []
    init(_ versions: [String: String]) { self.versions = versions }
    func version(_ id: String) -> String { lock.withLock { versions[id] ?? "0.13.0" } }
    func isLocked(_ id: String) -> Bool { lock.withLock { locked.contains(id) } }
    func set(_ id: String, version: String) { lock.withLock { versions[id] = version } }
    func setLocked(_ id: String) { lock.withLock { _ = locked.insert(id) } }
}

/// Attic (Ready, script 0.14.0, projects folder ~/Development) and Den (Ready, script 0.13.0 unless `den` says
/// otherwise) saved in a temporary store, a refresher that has checked both once, the stand-in ssh, the tabs, the log
/// and the runner.
@MainActor private struct Rig {
    let store: WorkhorseStore
    let refresher: MenuRefresher
    let tabs: RecordingTabs
    let lines: Lines
    let runner: WindowActionRunner
    let macs: Macs

    init(ssh: CommandRunner, den: String = "0.13.0") async throws {
        let macs = Macs(["attic": "0.14.0", "den": den])
        self.macs = macs
        let paths = try temporaryPaths()
        store = WorkhorseStore(paths: paths)
        var attic = Workhorse.sample(id: "attic", name: "Attic", user: "alex", projectsFolder: "~/Development")
        attic.lastDeskCommand = "claude"
        let den = Workhorse.sample(id: "den", name: "Den", user: "alex")
        try store.save([attic, den])
        let board = try HostStatus.parse(fixture("status/desks-board.txt"))
        let lines = Lines()
        self.lines = lines
        let store = self.store
        refresher = MenuRefresher(load: { try store.load() }, gather: { list in
            list.map { w in
                var status = board
                status.scriptVersion = macs.version(w.id)
                if macs.isLocked(w.id) { return .checked(.sample(.locked, workhorse: w)) }
                return .checked(.sample(.ready(signIns: true), workhorse: w, status: status, answeredAt: "192.168.1.20"))
            }
        }, save: { _ in }, log: { lines.add($0) }, pause: { _ in })
        let tabs = RecordingTabs()
        self.tabs = tabs
        let menuActions = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh", tabs: tabs,
                                           runner: FakeRunner { _ in FakeRunner.ok() }, records: scratchTabRecords())
        runner = WindowActionRunner(refresher: refresher, commands: ssh, paths: paths, menuActions: menuActions,
                                    log: { lines.add($0) })
        await refresher.refresh()
    }

    /// The form on Attic's page with `address`.
    func form(_ address: String = "git@example.com:alex/orchard.git", openInTab: Bool = false) async throws -> RepositoryDeskForm {
        var f = try #require(await runner.repositoryDeskForm("attic"))
        f.setAddress(address)
        f.openInTab = openInTab
        return f
    }
}

/// The window's runner for New desk from a repository (issue #218, design section 5): one call to the chosen Mac,
/// nothing saved, fixed log words, and the address nowhere but the call.
@MainActor @Suite struct RepositoryDeskRunnerTests {
    @Test func theFormListsEverySavedMacFromItsLastCheck() async throws {
        let rig = try await Rig(ssh: FakeRunner { _ in FakeRunner.ok() })
        let f = try #require(await rig.runner.repositoryDeskForm("attic"))
        #expect(f.macs.map(\.id) == ["attic", "den"] && f.chosen == "attic" && f.notChoosable.map(\.id) == ["den"])
    }

    @Test func makeDeskIsOneCallToTheChosenMacWithTheClone() async throws {
        let ssh = FakeRunner { _ in FakeRunner.ok() }
        let rig = try await Rig(ssh: ssh)
        let result = await rig.runner.newDeskFromRepository(try await rig.form())
        #expect(ssh.calls.count == 1)
        #expect(ssh.calls.first?.argv.last == "~/.macmosh/macmosh-host desk-new orchard '~/Development/orchard' --reopen --window-name orchard --clone git@example.com:alex/orchard.git")
        #expect(result == .done("Created the desk orchard on Attic. The clone is running in it."))
        await rig.runner.idle()
    }

    @Test func theLogNeverHoldsTheAddress() async throws {   // Review Focus 2
        let exits = Lines()
        let ssh = FakeRunner { _ in
            exits.add("call")
            return exits.all.count == 1 ? FakeRunner.ok() : FakeRunner.failed(8)
        }
        let rig = try await Rig(ssh: ssh)
        let logged = rig.lines.all.count
        _ = await rig.runner.newDeskFromRepository(try await rig.form())
        _ = await rig.runner.newDeskFromRepository(try await rig.form("git@example.com:alex/garden2.git"))
        await rig.runner.idle()
        let mine = rig.lines.all.dropFirst(logged).filter { $0.hasPrefix("window action") }
        #expect(Array(mine) == ["window action: newDeskFromRepository ok", "window action: newDeskFromRepository failed"])
        #expect(!rig.lines.all.contains { $0.contains("example.com") })
    }

    @Test func nothingIsSavedForTheNextForm() async throws {
        let rig = try await Rig(ssh: FakeRunner { _ in FakeRunner.ok() })
        _ = await rig.runner.newDeskFromRepository(try await rig.form())
        await rig.runner.idle()
        let attic = try #require(try rig.store.load().first { $0.id == "attic" })
        #expect(attic.lastDeskCommand == "claude" && attic.projectsFolder == "~/Development")
    }

    @Test func oneNewDeskPerMacAtATimeWhicheverForm() async throws {
        let ssh = HeldRunner()
        let rig = try await Rig(ssh: ssh)
        var plain = try #require(await rig.runner.newDeskForm("attic"))
        plain.setTypedPath("~/Development/plot")
        let made = Task { await rig.runner.newDesk(plain) }
        #expect(await ssh.waitFor(1))
        #expect(await rig.runner.newDeskFromRepository(try await rig.form())
                == .failed("A new desk is being made on Attic. Wait for it to finish."))
        ssh.release()
        _ = await made.value
        await rig.runner.idle()
        #expect(ssh.calls == 1)
    }

    /// The page whose desk buttons go off is the chosen Mac's, not the page the form came from (design section 5).
    @Test func theChosenMacIsTheOneBeingMadeOn() async throws {
        let ssh = HeldRunner()
        let rig = try await Rig(ssh: ssh, den: "0.14.0")
        var f = try await rig.form("git@example.com:alex/plot.git")
        f.choose("den")
        #expect(f.chosen == "den")
        let made = Task { await rig.runner.newDeskFromRepository(f) }
        #expect(await ssh.waitFor(1))
        #expect(rig.runner.activity("den").making && !rig.runner.activity("attic").making)
        ssh.release()
        #expect(await made.value == .done("Created the desk plot on Den. The clone is running in it."))
        await rig.runner.idle()
    }

    /// The form is a snapshot: Make desk reads the chosen Mac's check again, and DeskFlow checks the gate and the
    /// script's version before any ssh (design section 5).
    @Test func makeDeskReadsTheChosenMacsCheckAgain() async throws {
        let ssh = FakeRunner { _ in FakeRunner.ok() }
        let rig = try await Rig(ssh: ssh, den: "0.14.0")
        var older = try await rig.form()
        older.choose("den")
        rig.macs.set("den", version: "0.13.0")
        await rig.refresher.refresh()
        #expect(rig.refresher.latest["den"]?.status?.scriptVersion == "0.13.0")
        let refused = await rig.runner.newDeskFromRepository(older)
        #expect(refused == .failed(
            "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Den has 0.13.0. Run the checklist… on its page to see how to update it."), "\(refused)")
        await rig.runner.idle()   // the check that follows a refusal, so the next refresh is not folded into it
        let locked = try await rig.form()
        rig.macs.setLocked("attic")
        await rig.refresher.refresh()
        #expect(rig.refresher.latest["attic"]?.state == .locked)
        let result = await rig.runner.newDeskFromRepository(locked)
        #expect(result == .failed(DeskFormat.notReady(try #require(rig.refresher.latest["attic"]), for: .window)), "\(result)")
        await rig.runner.idle()
        #expect(ssh.calls.isEmpty)
    }

    @Test func aFolderThatIsThereKeepsTheFormOpenWithTheSentence() async throws {
        let rig = try await Rig(ssh: FakeRunner { _ in FakeRunner.failed(8) })
        let result = await rig.runner.newDeskFromRepository(try await rig.form("git@example.com:alex/orchard.git"))
        #expect(result == .refused(.folderExists, "~/Development/orchard is already there on Attic, so nothing was made. Choose another folder, or use New desk… to make a desk in that folder."))
        await rig.runner.idle()
        #expect(rig.refresher.results["attic"] == "The desk orchard wasn't made. ~/Development/orchard is already there on Attic, so nothing was made. Choose another folder, or use New desk… to make a desk in that folder.")
    }

    /// Exit 9: no git. The form puts it under Mac; the page's result line keeps the long sentence.
    @Test func noGitIsRefusedForTheFormToShowUnderMac() async throws {
        let rig = try await Rig(ssh: FakeRunner { _ in FakeRunner.failed(9) })
        var f = try await rig.form("git@example.com:alex/orchard.git")
        let result = await rig.runner.newDeskFromRepository(f)
        guard case .refused(.gitMissing, let why) = result else { Issue.record("\(result)"); return }
        #expect(why.hasPrefix("git isn't installed on Attic, so nothing was made."))
        f.refuse(.gitMissing)
        #expect(f.macMessage == "Git isn't installed on Attic.")
        await rig.runner.idle()
    }

    @Test func openItInATabNowOpensTheChosenMacsDesk() async throws {
        let rig = try await Rig(ssh: FakeRunner { _ in FakeRunner.ok() })
        _ = await rig.runner.newDeskFromRepository(try await rig.form(openInTab: true))
        await rig.runner.idle()
        #expect(rig.tabs.opened.count == 1)
        #expect(rig.tabs.opened.first?.line.hasSuffix(ButtonRules.connect(workhorse: "attic", desk: "orchard").words.joined(separator: " ")) == true)
        #expect(rig.refresher.notice == "Created the desk orchard on Attic. The clone is running in it.")
    }

    @Test func theKindsWordsAreTheDesigns() {
        let attic = Workhorse.sample(id: "attic", name: "Attic", user: "alex")
        let garden = DeskName("garden")!
        #expect(WindowActionKind.newDeskFromRepository.progress == "Cloning…")
        #expect(DeskFormat.windowDone(.newDeskFromRepository, desk: garden, to: nil, on: attic)
                == "Created the desk garden on Attic. The clone is running in it.")
        #expect(DeskFormat.windowFailed(.newDeskFromRepository, desk: "garden", reason: "Why.") == "The desk garden wasn't made. Why.")
        #expect(DeskFormat.windowUnsure(.newDeskFromRepository, desk: "garden", on: attic).hasSuffix("The next check shows whether it was made."))
    }
}
