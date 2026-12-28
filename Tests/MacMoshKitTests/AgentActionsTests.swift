import Foundation
import Testing
@testable import MacMoshKit

/// The agent's actions (issue #99, design 2). The four desk actions an agent runs with no question: arguments checked
/// before any ssh, the remote Mac found and checked, what the check learned saved, the rename guard (design 7), then
/// the window's flow with a `QuietInteraction`, and one result in the window's words. The two lists, `list_macs` and
/// `list_desks`. And a tool's arguments, read and checked by `call` before the action runs.
private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// A Ready report with the desk Loft open, from a script of that version.
private func ready(_ version: String = "0.12.0") -> ScriptedCheck {
    var status = HostStatus.recoveryReady(desks: ["Loft"])
    status.scriptVersion = version
    return ScriptedCheck(.ready(signIns: true), status: status, answeredAt: "192.168.1.20")
}

private let locked = ScriptedCheck.usual(.locked)

private let timesOut: @Sendable ([String]) -> CommandResult = { _ in
    CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true)
}

private func ends(_ code: Int32) -> @Sendable ([String]) -> CommandResult {
    { _ in FakeRunner.failed(code) }
}

/// Collects what an action warns about, on standard error in the real command.
private final class Warnings: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func add(_ line: String) { lock.withLock { lines.append(line) } }
}

/// The remote Macs saved in a temporary folder, a checker that answers from a script, and ssh on a `FakeRunner`.
private struct Fixture {
    let paths: Paths
    let store: WorkhorseStore
    let checker: ScriptedChecker
    let host: FakeRunner
    let warnings = Warnings()
    let actions: AgentActions

    init(saved: [Workhorse] = [attic], check: ScriptedCheck = ready(),
         host answer: @escaping @Sendable ([String]) -> CommandResult = { _ in FakeRunner.ok() }) throws {
        paths = try temporaryPaths()
        store = WorkhorseStore(paths: paths)
        try store.save(saved)
        checker = ScriptedChecker([check])
        host = FakeRunner(answer)
        let warnings = self.warnings
        actions = AgentActions(checker: checker, commands: HostCommands(runner: host, paths: paths), store: store,
                               warn: { warnings.add($0) })
    }

    /// The remote string of the host call: the last argument of the one ssh.
    var remote: String? { host.calls.last?.argv.last }

    func tool(_ input: NewDeskInput) async -> AgentResult { await actions.newDesk(input, face: .tool) }
    func cli(_ input: NewDeskInput) async -> AgentResult { await actions.newDesk(input, face: .commandLine) }
    func tool(_ r: Rename) async -> AgentResult {
        await actions.renameDesk(mac: r.mac, desk: r.desk, newName: r.newName, face: .tool)
    }
    func cli(_ r: Rename) async -> AgentResult {
        await actions.renameDesk(mac: r.mac, desk: r.desk, newName: r.newName, face: .commandLine)
    }
}

private func newDesk(mac: String? = "Attic", desk: String? = "Loft", folder: String? = "~/code/Loft",
                     reopen: Bool = false, noReopen: Bool = false, keep: Bool = false, permanent: Bool = false,
                     command: String? = nil, windowName: String? = nil) -> NewDeskInput {
    NewDeskInput(mac: mac, desk: desk, folder: folder, reopen: reopen, noReopen: noReopen, keep: keep,
                 permanent: permanent, command: command, windowName: windowName)
}

private struct Rename {
    var mac: String?
    var desk: String?
    var newName: String?
}

private func rename(mac: String? = "Attic", desk: String? = "Loft", newName: String? = "Den") -> Rename {
    Rename(mac: mac, desk: desk, newName: newName)
}

/// Puts a stand-in script where This Mac's goes in the fixture's temporary folder, so its desk commands run it there
/// (on the fixture's `FakeRunner`), and ticks the Desks on this Mac box or leaves it unticked.
private func addThisMac(to f: Fixture, ticked: Bool) throws {
    let script = try #require(LocalInvocation.scriptFile(f.paths))
    try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/bash\n".utf8).write(to: script)
    try f.store.updateSettings { $0.desksOnThisMac = ticked }
}

@Suite struct AgentActionsTests {
    @Test func newDeskOnAReadyMac() async throws {
        let f = try Fixture()
        let r = await f.tool(newDesk())
        #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        #expect(f.remote == "~/.macmosh/macmosh-host desk-new Loft '~/code/Loft' --reopen --window-name Loft")
        #expect(f.host.calls.count == 1)
        #expect(f.checker.checks == 1)
    }

    @Test func aLockedMacIsNotReadyWithNoHostCall() async throws {
        let f = try Fixture(check: locked)
        let check = await ScriptedChecker([locked]).check(try f.store.find("attic"))
        let results = [
            await f.tool(newDesk()),
            await f.tool(rename()),
            await f.actions.removeDesk(mac: "Attic", desk: "Loft", kill: true, face: .tool),
            await f.actions.addWindow(mac: "Attic", desk: "Loft", face: .tool),
        ]
        for r in results {
            #expect(r.cause == .notReady)
            #expect(r.state == "locked")
            #expect(r.reason == nil)
            #expect(r.exitCode == 10)
            #expect(r.message == DeskFormat.notReady(check, for: .window))
        }
        #expect(f.host.calls.isEmpty)
    }

    @Test func hostExitsBecomeCauses() async throws {
        func outcome(_ code: Int32, _ act: (Fixture) async -> AgentResult) async throws -> AgentResult {
            let f = try Fixture(host: ends(code))
            let r = await act(f)
            #expect(f.host.calls.count == 1)
            #expect(!(r.message ?? "").contains("macmosh "))
            return r
        }
        let new6 = try await outcome(6) { await $0.tool(newDesk()) }
        #expect(new6.cause == .badInput)
        #expect(new6.exitCode == 6)
        let new7 = try await outcome(7) { await $0.tool(newDesk()) }
        #expect(new7.cause == .alreadyExists)
        #expect(new7.exitCode == 7)
        let rename4 = try await outcome(4) { await $0.tool(rename()) }
        #expect(rename4.cause == .noSuchDesk)
        #expect(rename4.exitCode == 4)
        let rename7 = try await outcome(7) { await $0.tool(rename()) }
        #expect(rename7.cause == .alreadyExists)
        let remove4 = try await outcome(4) { await $0.actions.removeDesk(mac: "Attic", desk: "Loft", kill: true, face: .tool) }
        #expect(remove4.cause == .noSuchDesk)
        let window4 = try await outcome(4) { await $0.actions.addWindow(mac: "Attic", desk: "Loft", face: .tool) }
        #expect(window4.cause == .noSuchDesk)
    }

    @Test func aTimeoutClaimsNeitherOutcome() async throws {
        let new = try await Fixture(host: timesOut).tool(newDesk())
        #expect(new.message == DeskFormat.windowUnsure(.newDesk, desk: "Loft", on: attic))
        let renamed = try await Fixture(host: timesOut).tool(rename())
        #expect(renamed.message == DeskFormat.windowUnsure(.rename, desk: "Loft", on: attic))
        let removed = try await Fixture(host: timesOut).actions.removeDesk(mac: "Attic", desk: "Loft", kill: true, face: .tool)
        #expect(removed.message == DeskFormat.windowUnsure(.remove, desk: "Loft", on: attic))
        let window = try await Fixture(host: timesOut).actions.addWindow(mac: "Attic", desk: "Loft", face: .tool)
        #expect(window.message == HostCommands.noAnswer)
        for r in [new, renamed, removed, window] {
            #expect(r.cause == .noAnswer)
            #expect(r.exitCode == 11)
        }
    }

    @Test(arguments: [nil, ""] as [String?])
    func missingOrEmptyArgumentsAskNothing(value: String?) async throws {
        let f = try Fixture()
        let expected: [(AgentResult, String)] = [
            (await f.tool(newDesk(folder: value)), "new_desk needs a folder."),
            (await f.tool(newDesk(desk: value)), "new_desk needs a desk."),
            (await f.tool(newDesk(mac: value)), "new_desk needs a mac."),
            (await f.tool(rename(newName: value)), "rename_desk needs a newName."),
            (await f.tool(rename(desk: value)), "rename_desk needs a desk."),
            (await f.actions.removeDesk(mac: value, desk: "Loft", kill: true, face: .tool), "remove_desk needs a mac."),
            (await f.actions.addWindow(mac: "Attic", desk: value, face: .tool), "add_window needs a desk."),
            (await f.cli(newDesk(desk: value)), "desk new needs <desk>."),
            (await f.cli(newDesk(folder: value)), "desk new needs --folder."),
            (await f.cli(rename(newName: value)), "desk rename needs <new-name>."),
            (await f.cli(newDesk(mac: value)), "desk new needs <mac>."),
            (await f.actions.removeDesk(mac: "Attic", desk: value, kill: false, face: .commandLine), "desk remove needs <desk>."),
            (await f.actions.addWindow(mac: value, desk: "Loft", face: .commandLine), "desk window needs <mac>."),
        ]
        for (r, words) in expected {
            #expect(r.message == words)
            #expect(r.cause == .badInput)
            #expect(r.exitCode == 6)
        }
        // The first missing argument is the one named.
        #expect(await f.tool(newDesk(mac: value, desk: value, folder: value)).message == "new_desk needs a mac.")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func newDeskPassesItsOtherFlags() async throws {
        let f = try Fixture()
        let r = await f.cli(newDesk(noReopen: true, keep: true, permanent: true, command: "make", windowName: "Shed"))
        #expect(r.ok)
        let remote = try #require(f.remote)
        for part in [" --no-reopen", " --keep", " --permanent", " --window-name Shed", " --command make"] {
            #expect(remote.contains(part), "\(part)")
        }
        #expect(!remote.contains(" --reopen"))
    }

    @Test func aReopenClashIsBadInputWithNoCheck() async throws {
        let f = try Fixture()
        let r = await f.cli(newDesk(reopen: true, noReopen: true))
        #expect(r.cause == .badInput)
        #expect(r.message == DeskUsageError.reopenAndNoReopen.description)
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    /// The script would refuse a folder that is not a full path with its exit 6, and the window's words for that
    /// say the folder must exist, which may be false here; so it stops before any check, in the form's words.
    @Test(arguments: ["code/Loft", "./Loft", "~alex/Loft", " ~/code/Loft"])
    func aFolderThatIsNotAFullPathIsBadInput(folder: String) async throws {
        let f = try Fixture()
        for r in [await f.tool(newDesk(folder: folder)), await f.cli(newDesk(folder: folder))] {
            #expect(r.cause == .badInput)
            #expect(r.exitCode == 6)
            #expect(r.message == "Type a full path, starting with / or with ~.")
        }
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    /// Only the command line can give `--keep`; with no command there is nothing for it to keep.
    @Test(arguments: [nil, ""] as [String?])
    func keepWithNoCommandIsBadInput(command: String?) async throws {
        let f = try Fixture()
        let r = await f.cli(newDesk(keep: true, command: command))
        #expect(r.cause == .badInput)
        #expect(r.exitCode == 6)
        #expect(r.message == "--keep needs --command.")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    /// The first window's name the caller gave, refused before anything is sent: the caller's own argument, so
    /// `bad-input`, in the words the window's form shows for it.
    @Test(arguments: [("", "Type a name."), ("a/b", "A window name uses letters, digits, spaces, -, _ and full stops only.")])
    func aRefusedWindowNameIsBadInput(name: String, words: String) async throws {
        let f = try Fixture()
        for r in [await f.cli(newDesk(windowName: name)), await f.tool(newDesk(windowName: name))] {
            #expect(r.cause == .badInput)
            #expect(r.exitCode == 6)
            #expect(r.message == words)
        }
        #expect(f.host.calls.isEmpty)
    }

    @Test(arguments: ["\u{0}", "\t", "\n", "\u{1F}", "\u{7F}"])
    func aControlCharacterIsBadInput(c: String) async throws {
        let f = try Fixture()
        #expect(await f.tool(newDesk(folder: "~/x" + c)).message == "folder can't contain a control character.")
        let named = await f.tool(newDesk(desk: "Lo" + c + "ft"))
        #expect(named.cause == .badInput)
        #expect(named.message == "desk can't contain a control character.")
        #expect(await f.tool(newDesk(mac: "At" + c)).message == "mac can't contain a control character.")
        #expect(await f.cli(newDesk(mac: "At" + c)).message == "<mac> can't contain a control character.")
        #expect(await f.cli(newDesk(desk: c)).message == "<desk> can't contain a control character.")
        #expect(await f.cli(newDesk(folder: c + "~/x")).message == "--folder can't contain a control character.")
        #expect(await f.cli(newDesk(command: "make" + c)).message == "--command can't contain a control character.")
        #expect(await f.cli(newDesk(windowName: c)).message == "--window-name can't contain a control character.")
        #expect(await f.tool(rename(newName: "D" + c + "en")).message == "newName can't contain a control character.")
        #expect(await f.cli(rename(newName: "D" + c + "en")).message == "<new-name> can't contain a control character.")
        #expect(await f.tool(rename(desk: c)).message == "desk can't contain a control character.")
        let removed = await f.actions.removeDesk(mac: "Attic", desk: "Lo" + c, kill: true, face: .commandLine)
        #expect(removed.message == "<desk> can't contain a control character.")
        let window = await f.actions.addWindow(mac: "Attic" + c, desk: "Loft", face: .tool)
        #expect(window.message == "mac can't contain a control character.")
        #expect(window.cause == .badInput)
        #expect(window.exitCode == 6)
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func aBadDeskNameIsBadName() async throws {
        let f = try Fixture()
        let made = await f.tool(newDesk(desk: "bad name"))
        let removed = await f.actions.removeDesk(mac: "Attic", desk: "bad name", kill: true, face: .tool)
        let renamed = await f.tool(rename(newName: "bad name"))
        for r in [made, removed, renamed] {
            #expect(r.cause == .badName)
            #expect(r.exitCode == 13)
        }
        #expect(f.host.calls.isEmpty)
    }

    @Test func renameOnAnOldScriptStopsFirst() async throws {
        let f = try Fixture(check: ready("0.5.0"))
        let r = await f.tool(rename())
        #expect(r.cause == .needsNewerScript)
        #expect(r.exitCode == 16)
        #expect(f.host.calls.isEmpty)
        #expect(r.message == "Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has 0.5.0.")
        let unknown = try await Fixture(check: ready("")).cli(rename())
        #expect(unknown.cause == .needsNewerScript)
        #expect(unknown.message == "Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has an older one.")
    }

    @Test func renameOnAReadyMac() async throws {
        let f = try Fixture(check: ready("0.6.0"))
        let r = await f.tool(rename())
        #expect(r.line == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den on Attic.","ok":true,"renamedFrom":"Loft"}"#)
        #expect(f.remote == "~/.macmosh/macmosh-host desk-rename Loft Den")
    }

    @Test func removeFromTheToolClosesTheWindows() async throws {
        let f = try Fixture()
        let r = await f.actions.removeDesk(mac: "Attic", desk: "Den", kill: true, face: .tool)
        #expect(f.remote == "~/.macmosh/macmosh-host desk-remove Den --kill")
        #expect(r.message == "Removed the desk Den and closed its windows.")
        #expect(r.line == #"{"desk":"Den","mac":"attic","message":"Removed the desk Den and closed its windows.","ok":true}"#)
    }

    @Test func removeWithoutKillLeavesProgramsRunning() async throws {
        let f = try Fixture()
        let r = await f.actions.removeDesk(mac: "Attic", desk: "Den", kill: false, face: .commandLine)
        #expect(f.remote == "~/.macmosh/macmosh-host desk-remove Den")
        #expect(r.message == "Removed the desk Den. Anything running in it keeps running.")
        #expect(r.ok)
    }

    @Test func addWindow() async throws {
        let f = try Fixture()
        let r = await f.actions.addWindow(mac: "Attic", desk: "Loft", face: .tool)
        #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}"#)
        #expect(f.remote == "~/.macmosh/macmosh-host window-new Loft")
    }

    @Test func anUnknownMacIsUnknownMac() async throws {
        let f = try Fixture()
        let r = await f.actions.addWindow(mac: "Shed", desk: "Loft", face: .tool)
        #expect(r.line == #"{"cause":"unknown-mac","message":"No remote Mac called \"Shed\".","ok":false}"#)
        #expect(r.exitCode == 12)
        #expect(f.checker.checks == 0)
    }

    @Test func twoMacsWithOneNameAskForTheId() async throws {
        let f = try Fixture(saved: [attic, .sample(id: "attic-2", name: "Attic")])
        let r = await f.tool(newDesk())
        #expect(r.cause == .ambiguousMac)
        #expect(r.exitCode == 14)
        #expect(f.checker.checks == 0)
        #expect(r.message == "More than one remote Mac is called \"Attic\". Use its id.")
    }

    @Test func unreadableSettingsAreSettingsUnreadable() async throws {
        let f = try Fixture()
        try Data("not a list".utf8).write(to: f.paths.workhorsesFile)
        let r = await f.actions.addWindow(mac: "Attic", desk: "Loft", face: .commandLine)
        #expect(r.cause == .settingsUnreadable)
        #expect(r.exitCode == 15)
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func aMacFoundByNameAnswersWithItsId() async throws {
        let f = try Fixture()
        let r = await f.actions.addWindow(mac: "ATTIC", desk: "Loft", face: .tool)
        #expect(r.ok)
        #expect(r.mac == "attic")
    }

    /// `--json` finds its Mac by the plain form's rule (`WorkhorseList.forCommand(store, named: true)`, #494): the
    /// name This Mac in any case, or its id, works whether the Desks on this Mac box is ticked or not, and the script
    /// runs on this Mac, with no ssh.
    @Test(arguments: [false, true])
    func theFourActionsRunOnThisMacWhetherTheBoxIsTickedOrNot(ticked: Bool) async throws {
        let f = try Fixture()
        try addThisMac(to: f, ticked: ticked)
        let made = await f.cli(newDesk(mac: "This Mac"))
        #expect(made.line == #"{"desk":"Loft","mac":"@this-mac","message":"Created the desk Loft on This Mac.","ok":true}"#)
        let renamed = await f.cli(rename(mac: "this mac"))
        let removed = await f.actions.removeDesk(mac: "THIS MAC", desk: "Den", kill: false, face: .commandLine)
        let window = await f.actions.addWindow(mac: Workhorse.thisMacID, desk: "Loft", face: .commandLine)
        for r in [made, renamed, removed, window] {
            #expect(r.ok, "\(r.line)")
            #expect(r.mac == Workhorse.thisMacID, "\(r.line)")
        }
        #expect(f.checker.checks == 4)
        let local = try #require(LocalInvocation.argv(f.paths, []))
        #expect(f.host.calls.count == 4)
        for call in f.host.calls {
            #expect(!isRemoteLine(call.argv))
            #expect(Array(call.argv.prefix(local.count)) == local)
        }
        #expect(f.host.calls.map { Array($0.argv.dropFirst(local.count).prefix(1)) }
                == [["desk-new"], ["desk-rename"], ["desk-remove"], ["window-new"]])
        #expect(f.warnings.all.isEmpty)
    }

    /// The check's save goes through `store.absorb`, which finds no This Mac in the saved list and writes nothing: the
    /// saved remote Macs are as they were, byte for byte, with no This Mac row.
    @Test(arguments: [false, true])
    func anActionOnThisMacLeavesTheSavedRemoteMacsAsTheyWere(ticked: Bool) async throws {
        let f = try Fixture()
        try addThisMac(to: f, ticked: ticked)
        let before = try Data(contentsOf: f.paths.workhorsesFile)
        let r = await f.cli(newDesk(mac: "This Mac"))
        #expect(r.ok, "\(r.line)")
        #expect(try Data(contentsOf: f.paths.workhorsesFile) == before)
        #expect(try f.store.load().map(\.id) == ["attic"])
        #expect(f.warnings.all.isEmpty)
    }

    /// The plain form's rule looks in the saved list first, so a remote Mac saved under the name This Mac is the one
    /// found by that name; its id still names This Mac.
    @Test func aRemoteMacSavedAsThisMacIsFoundByThatName() async throws {
        let f = try Fixture(saved: [attic, .sample(id: "spare", name: "This Mac")])
        try addThisMac(to: f, ticked: true)
        #expect(await f.actions.addWindow(mac: "This Mac", desk: "Loft", face: .commandLine).mac == "spare")
        #expect(await f.actions.addWindow(mac: Workhorse.thisMacID, desk: "Loft", face: .commandLine).mac
                == Workhorse.thisMacID)
    }

    /// The rule is the command line's. A tool (the MCP server's face) finds saved remote Macs only, as its design
    /// says, so This Mac's name and id are unknown to it whether the box is ticked or not.
    @Test(arguments: [false, true])
    func aToolFindsOnlySavedRemoteMacs(ticked: Bool) async throws {
        let f = try Fixture()
        try addThisMac(to: f, ticked: ticked)
        let byName = await f.tool(newDesk(mac: "This Mac"))
        #expect(byName.line == #"{"cause":"unknown-mac","message":"No remote Mac called \"This Mac\".","ok":false}"#)
        let byID = await f.actions.addWindow(mac: Workhorse.thisMacID, desk: "Loft", face: .tool)
        #expect(byID.cause == .unknownMac, "\(byID.line)")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    /// With no `hostHome` (as under `MACMOSH_SUPPORT_DIR`) there is no This Mac, for `--json` as for the plain form.
    @Test func withNoHostHomeThisMacIsUnknownMac() async throws {
        let root = try temporaryPaths()
        let paths = Paths(supportDir: root.supportDir, sshDir: root.sshDir, hostHome: nil)
        let store = WorkhorseStore(paths: paths)
        try store.save([attic])
        let checker = ScriptedChecker([ready()])
        let actions = AgentActions(checker: checker, commands: HostCommands(runner: FakeRunner { _ in FakeRunner.ok() },
                                                                            paths: paths),
                                   store: store, warn: { _ in })
        let r = await actions.addWindow(mac: "This Mac", desk: "Loft", face: .commandLine)
        #expect(r.line == #"{"cause":"unknown-mac","message":"No remote Mac called \"This Mac\".","ok":false}"#)
        #expect(checker.checks == 0)
    }

    @Test func aDashNamedDeskIsRemovedWithDoubleDash() async throws {
        let f = try Fixture(check: ready("0.15.0"))
        let r = await f.actions.removeDesk(mac: "Attic", desk: "--old", kill: true, face: .tool)
        #expect(f.remote == "~/.macmosh/macmosh-host desk-remove --kill -- --old")
        #expect(r.ok)
    }

    @Test func whatACheckLearnedIsSaved() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic])
        let warnings = Warnings()
        let actions = AgentActions(checker: LearningChecker(), commands: HostCommands(runner: FakeRunner { _ in FakeRunner.ok() },
                                                                                       paths: paths),
                                   store: store, warn: { warnings.add($0) })
        let r = await actions.addWindow(mac: "attic", desk: "Loft", face: .tool)
        #expect(r.ok)
        #expect(try store.find("attic").osVersion == "27.3")
        #expect(warnings.all.isEmpty)
    }

    /// A save that fails is one warning and changes nothing in the result: here the check leaves a remote-Mac list
    /// from a newer MacMosh, which the save refuses to overwrite.
    @Test func aSaveThatFailsIsOneWarning() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic])
        let warnings = Warnings()
        let host = FakeRunner { _ in FakeRunner.ok() }
        let actions = AgentActions(checker: NewerListChecker(file: paths.workhorsesFile),
                                   commands: HostCommands(runner: host, paths: paths), store: store,
                                   warn: { warnings.add($0) })
        let r = await actions.newDesk(newDesk(), face: .tool)
        #expect(r.ok)
        #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        #expect(host.calls.count == 1)
        #expect(warnings.all == ["macmosh: could not save what was learned about Attic: "
                                 + StatusFormat.storeMessage(StoreError.newerVersion(2))])
    }

    @Test func noMessageNamesAMacmoshCommand() async throws {
        var results: [AgentResult] = []
        results.append(try await Fixture().tool(newDesk()))
        results.append(try await Fixture().cli(newDesk()))
        results.append(try await Fixture().tool(rename()))
        results.append(try await Fixture().actions.removeDesk(mac: "Attic", desk: "Den", kill: true, face: .tool))
        results.append(try await Fixture().actions.removeDesk(mac: "Attic", desk: "Den", kill: false, face: .commandLine))
        results.append(try await Fixture().actions.addWindow(mac: "Attic", desk: "Loft", face: .tool))
        for code: Int32 in [3, 4, 5, 6, 7, 1, 255] {
            results.append(try await Fixture(host: ends(code)).tool(newDesk()))
            results.append(try await Fixture(host: ends(code)).actions.addWindow(mac: "Attic", desk: "Loft", face: .commandLine))
        }
        results.append(try await Fixture(host: timesOut).tool(newDesk()))
        results.append(try await Fixture(check: locked).tool(newDesk()))
        results.append(try await Fixture(check: ready("0.5.0")).cli(rename()))
        results.append(try await Fixture().actions.addWindow(mac: "Shed", desk: "Loft", face: .commandLine))
        results.append(try await Fixture(saved: [attic, .sample(id: "attic-2", name: "Attic")]).cli(newDesk()))
        for r in results {
            #expect(!(r.message ?? "").contains("macmosh "), "\(r.line)")
            #expect(r.message?.isEmpty == false, "\(r.line)")
        }
    }

    // MARK: - The two lists (part 2)

    @Test func listMacsGivesTheStatusRows() async throws {
        let spare = Workhorse.sample(id: "spare", name: "Spare")
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic, spare])
        let checker = ByMacChecker(["attic": ready(), "spare": locked])
        let fixed = Date(timeIntervalSince1970: 1_800_000_600)
        let actions = AgentActions(checker: checker, commands: HostCommands(runner: FakeRunner { _ in FakeRunner.ok() },
                                                                            paths: paths),
                                   store: store, warn: { _ in }, now: { fixed })
        let r = await actions.listMacs()
        let results = [await checker.check(attic), await checker.check(spare)]
        let rows = try JSONValue.parse(StatusFormat.json(results, now: fixed))
        #expect(r.data == rows)
        #expect(r.mac == nil)
        #expect(r.message == nil)
        #expect(r.ok)
    }

    @Test func listMacsWithNoneSaved() async throws {
        let f = try Fixture(saved: [])
        let r = await f.actions.listMacs()
        #expect(r.line == #"{"data":[],"ok":true}"#)
        #expect(f.checker.checks == 0)
    }

    @Test func listMacsOnUnreadableSettings() async throws {
        let f = try Fixture()
        try Data("not a list".utf8).write(to: f.paths.workhorsesFile)
        let r = await f.actions.listMacs()
        #expect(r.cause == .settingsUnreadable)
        #expect(r.exitCode == 15)
        #expect(r.data == nil)
        #expect(f.checker.checks == 0)
    }

    @Test func listMacsSavesWhatEachCheckLearned() async throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        try store.save([attic])
        let warnings = Warnings()
        let actions = AgentActions(checker: LearningChecker(), commands: HostCommands(runner: FakeRunner { _ in FakeRunner.ok() },
                                                                                       paths: paths),
                                   store: store, warn: { warnings.add($0) })
        let r = await actions.listMacs()
        #expect(r.ok)
        #expect(try store.find("attic").osVersion == "27.3")
        #expect(warnings.all.isEmpty)
    }

    @Test func listDesksOnAReadyMac() async throws {
        let f = try Fixture()
        let r = await f.actions.listDesks(mac: "Attic", face: .tool)
        #expect(r.line == #"{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
        #expect(f.checker.checks == 1)
        #expect(f.host.calls.isEmpty)
    }

    @Test func listDesksOnALockedMacIsNotReady() async throws {
        let f = try Fixture(check: locked)
        let r = await f.actions.listDesks(mac: "Attic", face: .tool)
        #expect(r.cause == .notReady)
        #expect(r.data == nil)
        #expect(r.state == "locked")
        #expect(r.exitCode == 10)
        let check = await ScriptedChecker([locked]).check(attic)
        #expect(r.message == DeskFormat.notReady(check, for: .window))
    }

    @Test func listDesksChecksItsArgument() async throws {
        let f = try Fixture()
        #expect(await f.actions.listDesks(mac: nil, face: .tool).message == "list_desks needs a mac.")
        #expect(await f.actions.listDesks(mac: "At\n", face: .tool).message == "mac can't contain a control character.")
        #expect(await f.actions.listDesks(mac: "Shed", face: .tool).cause == .unknownMac)
        #expect(f.checker.checks == 0)
    }

    private func call(_ f: Fixture, _ tool: AgentTool, _ arguments: [String: JSONValue]) async -> AgentResult {
        await f.actions.call(tool, arguments: arguments)
    }

    @Test func anUnknownArgumentIsBadInput() async throws {
        let f = try Fixture()
        let unknown = await call(f, .newDesk, ["mac": "Attic", "desk": "Loft", "folder": "~/x", "colour": "red"])
        #expect(unknown.message == "new_desk has no argument colour.")
        #expect(unknown.cause == .badInput)
        #expect(await call(f, .listMacs, ["x": .int(1)]).message == "list_macs has no argument x.")
        // The first unknown key in sorted order is the one named.
        #expect(await call(f, .addWindow, ["zz": "1", "aa": "2", "mac": "Attic"]).message == "add_window has no argument aa.")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func aWrongTypeIsBadInput() async throws {
        let f = try Fixture()
        let r = await call(f, .newDesk, ["mac": .int(1), "desk": "Loft", "folder": "~/x"])
        #expect(r.message == "mac must be a string.")
        #expect(r.cause == .badInput)
        #expect(r.exitCode == 6)
        #expect(await call(f, .renameDesk, ["mac": "Attic", "desk": .null, "newName": .bool(true)]).message
            == "desk must be a string.")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func aMissingArgumentIsBadInputWithNoSsh() async throws {
        let f = try Fixture()
        let r = await call(f, .newDesk, ["mac": "Attic", "desk": "Loft"])
        #expect(r.line == #"{"cause":"bad-input","message":"new_desk needs a folder.","ok":false}"#)
        #expect(await call(f, .listDesks, [:]).message == "list_desks needs a mac.")
        #expect(f.checker.checks == 0)
        #expect(f.host.calls.isEmpty)
    }

    @Test func removeDeskFromTheToolKills() async throws {
        let f = try Fixture()
        let r = await call(f, .removeDesk, ["mac": "Attic", "desk": "Den"])
        #expect(r.ok)
        #expect(f.remote?.hasSuffix(" --kill") == true)
    }

    @Test func eachToolCallsItsAction() async throws {
        let made = try Fixture()
        #expect(await call(made, .newDesk, ["mac": "Attic", "desk": "Loft", "folder": "~/code/Loft"]).line
            == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        let renamed = try Fixture()
        #expect(await call(renamed, .renameDesk, ["mac": "Attic", "desk": "Loft", "newName": "Den"]).renamedFrom == "Loft")
        #expect(renamed.remote == "~/.macmosh/macmosh-host desk-rename Loft Den")
        let window = try Fixture()
        #expect(await call(window, .addWindow, ["mac": "Attic", "desk": "Loft"]).ok)
        #expect(window.remote == "~/.macmosh/macmosh-host window-new Loft")
        let listed = try Fixture()
        #expect(await call(listed, .listDesks, ["mac": "Attic"]).mac == "attic")
        #expect(await call(listed, .listMacs, [:]).ok)
    }

    @Test func theToolsTakeTheirProperties() {
        #expect(AgentTool.listMacs.properties == [])
        #expect(AgentTool.listDesks.properties == ["mac"])
        #expect(AgentTool.newDesk.properties == ["mac", "desk", "folder"])
        #expect(AgentTool.renameDesk.properties == ["mac", "desk", "newName"])
        #expect(AgentTool.addWindow.properties == ["mac", "desk"])
        #expect(AgentTool.removeDesk.properties == ["mac", "desk"])
    }
}

/// Answers each remote Mac by its id, whatever order the checks run in: `listMacs` checks them all at once.
private struct ByMacChecker: WorkhorseChecking {
    let answers: [String: ScriptedCheck]

    init(_ answers: [String: ScriptedCheck]) {
        self.answers = answers
    }

    func check(_ w: Workhorse) async -> CheckResult {
        let next = answers[w.id] ?? locked
        return CheckResult(workhorse: w, state: next.state, status: next.status, probes: next.probes,
                           answeredAt: next.answeredAt, homeReachable: nil,
                           checkedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }
}

/// A Ready check that, while it runs, leaves a remote-Mac list from a newer MacMosh in `file`, so the save after it
/// refuses to overwrite it (`StoreError.newerVersion`).
private struct NewerListChecker: WorkhorseChecking {
    let file: URL

    func check(_ w: Workhorse) async -> CheckResult {
        try? Data(#"{"version": 2, "workhorses": []}"#.utf8).write(to: file)
        var status = HostStatus.recoveryReady(desks: ["Loft"])
        status.scriptVersion = "0.12.0"
        return .sample(.ready(signIns: true), workhorse: w, status: status, answeredAt: "192.168.1.20")
    }
}

/// A check that learned Attic's macOS version, with a Ready report.
private struct LearningChecker: WorkhorseChecking {
    func check(_ w: Workhorse) async -> CheckResult {
        var learned = w
        learned.osVersion = "27.3"
        var status = HostStatus.recoveryReady(desks: ["Loft"])
        status.scriptVersion = "0.12.0"
        return .sample(.ready(signIns: true), workhorse: learned, status: status, answeredAt: "192.168.1.20")
    }
}
