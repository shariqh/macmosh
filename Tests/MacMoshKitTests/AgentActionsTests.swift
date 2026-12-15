import Foundation
import Testing
@testable import MacMoshKit

/// `macmosh desk new`, `rename`, `remove` and `window` with `--json` (issue #99, design 5). Each runs one `AgentActions`
/// function: it finds the remote Mac in the saved list, checks it, saves what the check learned, and runs the desk
/// action in the window's words with nothing asked. The saved list lives in a temporary folder, and the remote Mac is
/// a `FakeRunner` that answers the check with a report and the desk action with the answer a test gives.
private let checkTime = Date(timeIntervalSince1970: 1_800_000_000)

private let attic = Workhorse.sample(id: "attic", name: "Attic", mainAddress: "192.168.1.20")

/// Attic's report: Ready, from today's script unless a test names another version, with the desk Loft open.
private func readyReport(script: String = HostScript.version) throws -> CommandResult {
    let report = try fixture("status/full.txt")
        .replacingOccurrences(of: "macmosh-host\t1\t0.1.0", with: "macmosh-host\t1\t\(script)")
        .replacingOccurrences(of: "website", with: "Loft")
    return FakeRunner.ok(report)
}

/// Whether a call ran the script for a desk action rather than for the check.
private func isDeskAction(_ argv: [String]) -> Bool {
    let remote = sshRemote(argv).joined(separator: " ")
    return ["desk-new", "desk-rename", "desk-remove", "window-new"].contains { remote.contains(" \($0) ") }
}

/// The saved list, the fake remote Mac, and the actions over them.
private struct Rig {
    let store: WorkhorseStore
    let runner: FakeRunner
    let checker: StatusChecker
    let warnings: Box<[String]>
    let actions: AgentActions

    /// The remote command of every desk action sent, oldest first.
    var sent: [String] { runner.calls.map(\.argv).filter(isDeskAction).map { sshRemote($0).joined(separator: " ") } }
}

/// `check` answers the check (a Ready report unless a test says otherwise); `desk` answers the desk action.
private func rig(saved: [Workhorse] = [attic], check: CommandResult? = nil,
                 desk: CommandResult = FakeRunner.ok()) throws -> Rig {
    let paths = try temporaryPaths()
    let store = WorkhorseStore(paths: paths)
    try store.save(saved)
    let checkAnswer = try check ?? readyReport()
    let runner = FakeRunner { argv in
        guard argv.first == "ssh" else { return FakeRunner.failed(1) }
        return isDeskAction(argv) ? desk : checkAnswer
    }
    let checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine), now: { checkTime })
    let warnings = Box<[String]>([])
    let actions = AgentActions(checker: checker, commands: HostCommands(runner: runner, paths: paths), store: store,
                               warn: { line in warnings.value.append(line) })
    return Rig(store: store, runner: runner, checker: checker, warnings: warnings, actions: actions)
}

/// What the script is sent for these arguments, quoted as `HostCommands` quotes them.
private func remote(_ arguments: [String]) -> String {
    SSHInvocation.hostCommand(arguments).joined(separator: " ")
}

private func request(name: String? = "Loft", folder: String? = "~/code/Loft", noReopen: Bool = false,
                     permanent: Bool = false, command: String? = nil, windowName: String? = nil) throws -> NewDeskRequest {
    try NewDeskRequest.fromFlags(name: name, folder: folder, reopen: false, noReopen: noReopen, keep: false,
                                 permanent: permanent, command: command, windowName: windowName)
}

private let timedOut = CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true)

@Suite struct AgentActionsTests {
    // MARK: desk new --json

    @Test func newDeskMakesTheDeskAndSaysOneSentence() async throws {
        let rig = try rig()
        let object = await rig.actions.newDesk(mac: "Attic", request: try request())
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        #expect(object.exitCode == 0)
        // The same desk as `macmosh desk new Attic Loft --folder ~/code/Loft`: it comes back after a restart, and with
        // today's script its first window gets the desk's name.
        #expect(rig.sent == [remote(["desk-new", "Loft", "~/code/Loft", "--reopen", "--window-name", "Loft"])])
    }

    @Test func newDeskKeepsItsOtherFlags() async throws {
        let rig = try rig()
        let object = await rig.actions.newDesk(mac: "attic", request: try request(noReopen: true, permanent: true,
                                                                                    command: "npm run dev", windowName: "-"))
        #expect(object.ok)
        #expect(rig.sent == [remote(["desk-new", "Loft", "~/code/Loft", "--no-reopen", "--permanent", "--command", "npm run dev"])])
    }

    @Test func newDeskWithoutANameOrAFolderAsksNothingAndSendsNothing() async throws {
        let rig = try rig()
        let noName = await rig.actions.newDesk(mac: "Attic", request: try request(name: nil))
        #expect(noName == DeskJSON.newNeedsDesk)
        #expect(noName.exitCode == 6)
        let noFolder = await rig.actions.newDesk(mac: "Attic", request: try request(folder: nil))
        #expect(noFolder == DeskJSON.newNeedsFolder)
        #expect(noFolder.exitCode == 6)
        // Not even the check ran.
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func aDeskThatIsThereAlreadyIsExitSeven() async throws {
        let rig = try rig(desk: FakeRunner.failed(7))
        let object = await rig.actions.newDesk(mac: "Attic", request: try request())
        #expect(try object.line() == #"{"cause":"already-exists","message":"Attic already has a desk with that name. Pick another name.","ok":false}"#)
        #expect(object.exitCode == 7)
    }

    @Test func aBadDeskNameIsRefusedHereBeforeAnythingIsSent() async throws {
        let rig = try rig()
        let object = await rig.actions.newDesk(mac: "Attic", request: try request(name: "no spaces"))
        #expect(object.cause == .badName)
        #expect(object.exitCode == 13)
        #expect(rig.sent.isEmpty)
    }

    // MARK: desk rename --json

    @Test func renameDeskSaysTheNewNameAndWhereItCameFrom() async throws {
        let rig = try rig()
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(try object.line() == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den. Tabs that are open on it keep working; their titles may still say Loft.","ok":true,"renamedFrom":"Loft"}"#)
        #expect(rig.sent == [remote(["desk-rename", "Loft", "Den"])])
    }

    @Test func renameDeskWithoutANewNameAsksNothingAndSendsNothing() async throws {
        let rig = try rig()
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: nil)
        #expect(object == DeskJSON.renameNeedsNewName)
        #expect(object.exitCode == 6)
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func renamingADeskThatIsGoneIsExitFour() async throws {
        let rig = try rig(desk: FakeRunner.failed(4))
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(object.cause == .noSuchDesk)
        #expect(object.exitCode == 4)
        #expect(object.renamedFrom == nil && object.desk == nil)
    }

    // MARK: desk remove --json

    @Test func removeDeskWithKillClosesItsWindows() async throws {
        let rig = try rig()
        let object = await rig.actions.removeDesk(mac: "Attic", desk: "Loft", kill: true)
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Removed the desk Loft and closed its windows.","ok":true}"#)
        #expect(rig.sent == [remote(["desk-remove", "Loft", "--kill"])])
    }

    @Test func removeDeskWithoutKillLeavesWhatRunsInIt() async throws {
        let rig = try rig()
        let object = await rig.actions.removeDesk(mac: "Attic", desk: "Loft", kill: false)
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Removed the desk Loft. Anything running in it keeps running.","ok":true}"#)
        #expect(rig.sent == [remote(["desk-remove", "Loft"])])
    }

    // MARK: desk window --json

    @Test func addWindowSaysWhichDesk() async throws {
        let rig = try rig()
        let object = await rig.actions.addWindow(mac: "Attic", desk: "Loft")
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}"#)
        #expect(rig.sent == [remote(["window-new", "Loft"])])
    }

    @Test func aRefusedFolderIsBadInputWithExitSix() async throws {
        let rig = try rig(desk: FakeRunner.failed(6, stderr: "macmosh-host: no such folder: ~/code/Loft\n"))
        let object = await rig.actions.newDesk(mac: "Attic", request: try request())
        #expect(object.cause == .badInput)
        #expect(object.exitCode == 6)
    }

    // MARK: the saved list

    @Test func anUnknownMacIsExitTwelveAndNothingRuns() async throws {
        let rig = try rig()
        let object = await rig.actions.addWindow(mac: "Shed", desk: "Loft")
        #expect(try object.line() == #"{"cause":"unknown-mac","message":"No remote Mac called \"Shed\".","ok":false}"#)
        #expect(object.exitCode == 12)
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func twoMacsWithTheSameNameAreExitFourteen() async throws {
        let twin = Workhorse.sample(id: "attic-2", name: "Attic", mainAddress: "192.168.1.21")
        let rig = try rig(saved: [attic, twin])
        let object = await rig.actions.removeDesk(mac: "Attic", desk: "Loft", kill: true)
        #expect(try object.line() == #"{"cause":"ambiguous-mac","message":"More than one remote Mac is called \"Attic\". Use its id.","ok":false}"#)
        #expect(object.exitCode == 14)
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func aSavedListThatCantBeReadIsExitFifteen() async throws {
        let rig = try rig()
        try Data("not a list".utf8).write(to: rig.store.paths.workhorsesFile)
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(object.cause == .settingsUnreadable)
        #expect(object.exitCode == 15)
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func noMessageNamesAMacmoshCommand() async throws {
        let rig = try rig()
        for object in [await rig.actions.addWindow(mac: "Shed", desk: "Loft"),
                       await rig.actions.newDesk(mac: "Attic", request: try request())] {
            #expect(!(object.message ?? "").contains("macmosh "))
        }
    }

    @Test func whatTheCheckLearnedIsSaved() async throws {
        let rig = try rig()
        _ = await rig.actions.addWindow(mac: "Attic", desk: "Loft")
        let saved = try rig.store.find("attic")
        #expect(saved.osVersion == "27.3" && saved.arch == "arm64")
        #expect(saved.lastSeen == checkTime)
        #expect(rig.warnings.value.isEmpty)
    }

    // MARK: a remote Mac that isn't Ready, and one that doesn't answer

    @Test func aMacThatIsntReadyIsExitTenWithItsStateAndNothingIsSent() async throws {
        let rig = try rig(check: sshTimedOut)
        let object = await rig.actions.newDesk(mac: "Attic", request: try request())
        #expect(object.cause == .notReady)
        #expect(object.state == "cant-reach")
        #expect(object.reason == "nothingAnswers")
        #expect(object.exitCode == 10)
        #expect(rig.sent.isEmpty)
    }

    @Test func noAnswerToANewDeskARenameOrARemovalClaimsNeitherOutcome() async throws {
        let rig = try rig(desk: timedOut)
        let made = await rig.actions.newDesk(mac: "Attic", request: try request())
        let renamed = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        let removed = await rig.actions.removeDesk(mac: "Attic", desk: "Loft", kill: true)
        #expect(made.message == "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was made.")
        #expect(renamed.message == "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was renamed.")
        #expect(removed.message == "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was removed.")
        for object in [made, renamed, removed] {
            #expect(object.cause == .noAnswer)
            #expect(object.exitCode == 11)
        }
    }

    @Test func noAnswerToANewWindowKeepsThePlainWords() async throws {
        let rig = try rig(desk: timedOut)
        let object = await rig.actions.addWindow(mac: "Attic", desk: "Loft")
        #expect(object.cause == .noAnswer)
        #expect(object.message == HostCommands.noAnswer)
        #expect(object.exitCode == 11)
    }

    // MARK: the command line's own words

    @Test func theFlagsHelpAndTheTwoRefusals() {
        #expect(DeskJSON.flagHelp == "Ask nothing, print the result as one line of JSON for programs, and exit with a code that says what happened.")
        #expect(DeskJSON.notWithClone == "--json can't be used with --clone.")
        #expect(DeskJSON.notWithAsk == "--json can't be used with --ask.")
    }
}

/// The check's answer when the remote Mac turns the key down: Locked.
private let lockedAnswer = FakeRunner.failed(255, stderr: "alex@192.168.1.20: Permission denied (password,keyboard-interactive).\n")

/// Every argument a tool could take, filled in: Attic, the desk Loft in ~/code/Loft, renamed to Den.
private func allArguments(for tool: AgentTool) -> [String: JSONValue] {
    let values: [String: String] = ["mac": "Attic", "desk": "Loft", "folder": "~/code/Loft", "newName": "Den"]
    return Dictionary(uniqueKeysWithValues: tool.arguments.map { ($0, JSONValue.string(values[$0]!)) })
}

/// The four tools that act on one desk.
private let deskTools: [AgentTool] = [.newDesk, .renameDesk, .addWindow, .removeDesk]

/// What an agent's tools run (issue #99, design 2): the two lists, the rename guard, and every tool through `run`,
/// with its arguments checked before anything is checked or sent.
@Suite struct AgentToolActionsTests {
    // MARK: list_macs

    @Test func listMacsGivesTheRowsOfStatusJSON() async throws {
        let rig = try rig()
        let utc = TimeZone(identifier: "UTC")!
        let object = await rig.actions.listMacs(now: checkTime, timeZone: utc)
        let rows = try StatusFormat.json([await rig.checker.check(attic)], now: checkTime, timeZone: utc)
        #expect(try object.line() == #"{"data":\#(rows),"ok":true}"#)
        #expect(object.exitCode == 0)
        #expect(rows.contains(#""desks":[{"attached":1,"name":"Loft","windows":2}]"#))
        #expect(rig.sent.isEmpty)
        // What the check learned is saved, as `macmosh status` saves it.
        #expect(try rig.store.find("attic").lastSeen == checkTime)
    }

    @Test func listMacsIsNeverAnErrorForAMacsState() async throws {
        let rig = try rig(check: lockedAnswer)
        let object = await rig.actions.listMacs()
        #expect(object.ok)
        let line = try JSONLine.decode(object.line())
        guard case .array(let rows)? = line["data"] else { Issue.record("no rows in \(line)"); return }
        #expect(rows.map { $0["state"] } == [.string("locked")])
    }

    @Test func listMacsWithNoneSavedIsAnEmptyList() async throws {
        let rig = try rig(saved: [])
        #expect(try await rig.actions.listMacs().line() == #"{"data":[],"ok":true}"#)
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func listMacsWithAListThatCantBeReadIsExitFifteen() async throws {
        let rig = try rig()
        try Data("not a list".utf8).write(to: rig.store.paths.workhorsesFile)
        let object = await rig.actions.listMacs()
        #expect(object.cause == .settingsUnreadable)
        #expect(object.exitCode == 15)
        #expect(rig.runner.calls.isEmpty)
    }

    // MARK: list_desks

    @Test func listDesksOnAReadyMacGivesItsDesksBesideItsState() async throws {
        let rig = try rig()
        let object = await rig.actions.listDesks(mac: "Attic")
        #expect(try object.line() == #"{"data":{"desks":[{"attached":1,"name":"Loft","windows":2}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
        #expect(rig.sent.isEmpty)
    }

    @Test func listDesksOnALockedMacIsNotReadyWithItsState() async throws {
        let rig = try rig(check: lockedAnswer)
        let object = await rig.actions.listDesks(mac: "Attic")
        #expect(object.cause == .notReady)
        #expect(object.state == "locked")
        #expect(object.exitCode == 10)
        let line = try JSONLine.decode(object.line())
        #expect(line["data"] == nil)
        #expect(line["message"]?.string?.hasPrefix("Attic · Locked") == true)
    }

    @Test func listDesksOnAnUnknownMacIsExitTwelve() async throws {
        let rig = try rig()
        let object = await rig.actions.listDesks(mac: "Shed")
        #expect(object.cause == .unknownMac)
        #expect(rig.runner.calls.isEmpty)
    }

    // MARK: the rename guard (design 7)

    @Test func renamingOnAScriptOlderThanSixNeedsANewerOneAndSendsNothing() async throws {
        let rig = try rig(check: try readyReport(script: "0.5.0"))
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(try object.line() == #"{"cause":"needs-newer-script","message":"Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has 0.5.0.","ok":false}"#)
        #expect(object.exitCode == 16)
        #expect(rig.sent.isEmpty)
    }

    @Test func renamingOnScriptSixIsSent() async throws {
        let rig = try rig(check: try readyReport(script: "0.6.0"))
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(object.ok)
        #expect(rig.sent == [remote(["desk-rename", "Loft", "Den"])])
    }

    @Test func aScriptThatGivesNoVersionIsAnOlderOne() async throws {
        let rig = try rig(check: try readyReport(script: ""))
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(try object.line() == #"{"cause":"needs-newer-script","message":"Renaming a desk needs the MacMosh script 0.6.0 or newer, and Attic has an older one.","ok":false}"#)
        #expect(rig.sent.isEmpty)
    }

    @Test func aMacThatIsntReadyIsNotReadyBeforeTheRenameGuard() async throws {
        let rig = try rig(check: lockedAnswer)
        let object = await rig.actions.renameDesk(mac: "Attic", desk: "Loft", newName: "Den")
        #expect(object.cause == .notReady)
    }

    // MARK: every tool through run

    @Test func newDeskIsTheDeskOfTheCommandLine() async throws {
        let rig = try rig()
        let object = await rig.actions.run(.newDesk, arguments: allArguments(for: .newDesk))
        // Exactly one sentence: the one that would name a `macmosh` command is gone.
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        // It comes back after a restart, isn't permanent, and with today's script its first window gets its name.
        #expect(rig.sent == [remote(["desk-new", "Loft", "~/code/Loft", "--reopen", "--window-name", "Loft"])])
    }

    @Test func renameDeskRenames() async throws {
        let rig = try rig()
        let object = await rig.actions.run(.renameDesk, arguments: allArguments(for: .renameDesk))
        #expect(object.desk == "Den" && object.renamedFrom == "Loft")
        #expect(rig.sent == [remote(["desk-rename", "Loft", "Den"])])
    }

    @Test func addWindowAddsOne() async throws {
        let rig = try rig()
        let object = await rig.actions.run(.addWindow, arguments: allArguments(for: .addWindow))
        #expect(object.message == "Added a window to Loft.")
        #expect(rig.sent == [remote(["window-new", "Loft"])])
    }

    @Test func removeDeskClosesItsWindows() async throws {
        let rig = try rig()
        let object = await rig.actions.run(.removeDesk, arguments: allArguments(for: .removeDesk))
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Removed the desk Loft and closed its windows.","ok":true}"#)
        #expect(rig.sent == [remote(["desk-remove", "Loft", "--kill"])])
    }

    @Test func theListsRunThroughRunToo() async throws {
        let rig = try rig()
        #expect(await rig.actions.run(.listMacs, arguments: [:]).ok)
        #expect(await rig.actions.run(.listDesks, arguments: ["mac": .string("Attic")])
                == (await rig.actions.listDesks(mac: "Attic")))
    }

    @Test(arguments: deskTools)
    func aLockedMacIsNotReadyAndNothingIsSent(tool: AgentTool) async throws {
        let rig = try rig(check: lockedAnswer)
        let object = await rig.actions.run(tool, arguments: allArguments(for: tool))
        #expect(object.cause == .notReady)
        #expect(object.state == "locked")
        #expect(rig.sent.isEmpty)
    }

    @Test(arguments: deskTools)
    func theScriptsOwnRefusalsKeepTheirCauses(tool: AgentTool) async throws {
        for (code, cause) in [(Int32(4), DeskFailure.noSuchDesk), (6, .badInput), (7, .alreadyExists)] {
            let rig = try rig(desk: FakeRunner.failed(code))
            let object = await rig.actions.run(tool, arguments: allArguments(for: tool))
            #expect(object.cause == cause, "exit \(code)")
            #expect(object.exitCode == code)
            #expect(rig.sent.count == 1)
        }
    }

    @Test(arguments: deskTools)
    func noAnswerClaimsNeitherOutcome(tool: AgentTool) async throws {
        let rig = try rig(desk: timedOut)
        let object = await rig.actions.run(tool, arguments: allArguments(for: tool))
        #expect(object.cause == .noAnswer)
        let words: [AgentTool: String] = [
            .newDesk: "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was made.",
            .renameDesk: "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was renamed.",
            .removeDesk: "MacMosh didn't hear back from Attic about Loft within 15 seconds. The next check shows whether it was removed.",
            .addWindow: HostCommands.noAnswer,
        ]
        #expect(object.message == words[tool])
    }

    // MARK: the arguments, checked before anything is checked or sent

    /// Runs `tool` with `arguments` and checks it stopped with `bad-input` and `message`, with no ssh and no question.
    private func refused(_ tool: AgentTool, _ arguments: [String: JSONValue], _ message: String,
                         sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let rig = try rig()
        let object = await rig.actions.run(tool, arguments: arguments)
        #expect(try object.line() == JSONLine.encode(.object(["cause": .string("bad-input"), "message": .string(message),
                                                              "ok": .bool(false)])),
                sourceLocation: sourceLocation)
        #expect(object.exitCode == 6, sourceLocation: sourceLocation)
        #expect(rig.runner.calls.isEmpty, sourceLocation: sourceLocation)
    }

    @Test(arguments: AgentTool.allCases)
    func anUnknownArgumentIsRefused(tool: AgentTool) async throws {
        var arguments = allArguments(for: tool)
        arguments["colour"] = .string("blue")
        arguments["zone"] = .string("x")
        try await refused(tool, arguments, "\(tool.rawValue) has no argument called colour.")
    }

    @Test(arguments: AgentTool.allCases)
    func aMissingArgumentIsRefused(tool: AgentTool) async throws {
        for name in tool.arguments {
            var arguments = allArguments(for: tool)
            arguments[name] = nil
            try await refused(tool, arguments, "\(tool.rawValue) needs a \(name).")
        }
    }

    @Test(arguments: AgentTool.allCases)
    func anEmptyArgumentIsRefused(tool: AgentTool) async throws {
        for name in tool.arguments {
            var arguments = allArguments(for: tool)
            arguments[name] = .string("")
            try await refused(tool, arguments, "\(tool.rawValue) needs a \(name) that isn't empty.")
        }
    }

    @Test(arguments: AgentTool.allCases)
    func anArgumentThatIsntAStringIsRefused(tool: AgentTool) async throws {
        for name in tool.arguments {
            for wrong: JSONValue in [.int(7), .null, .bool(true), .array([.string("Loft")]), .object([:])] {
                var arguments = allArguments(for: tool)
                arguments[name] = wrong
                try await refused(tool, arguments, "\(tool.rawValue) needs a \(name) as a string.")
            }
        }
    }

    @Test(arguments: AgentTool.allCases)
    func aControlCharacterInAnArgumentIsRefused(tool: AgentTool) async throws {
        for name in tool.arguments {
            // NUL, a newline, a tab, escape and DEL: anything below U+0020, and U+007F.
            for bad in ["Lo\u{0}ft", "Loft\n", "Lo\tft", "\u{1B}[31mLoft", "Loft\u{7F}"] {
                var arguments = allArguments(for: tool)
                arguments[name] = .string(bad)
                try await refused(tool, arguments, "\(tool.rawValue) needs a \(name) without control characters.")
            }
        }
    }

    @Test func aBadDeskNameIsBadNameFromTheDesksOwnRule() async throws {
        let rig = try rig()
        var arguments = allArguments(for: .newDesk)
        arguments["desk"] = .string("no spaces")
        let object = await rig.actions.run(.newDesk, arguments: arguments)
        #expect(object.cause == .badName)
        #expect(rig.sent.isEmpty)
    }
}

/// Without `--json`, `desk new`, `rename`, `remove` and `window` print and exit exactly as before (design 5): the
/// command runs `DeskFlow` in the terminal's words, prints what it says, and exits 1 on any failure, whatever its cause.
@Suite struct DeskPlainFormTests {
    private let check: CheckResult = {
        var status = HostStatus.sampleReady
        status.scriptVersion = HostScript.version
        return .sample(.ready(signIns: true), workhorse: attic, status: status, answeredAt: "192.168.1.20")
    }()

    private func flow(_ answer: CommandResult = FakeRunner.ok()) -> DeskFlow {
        DeskFlow(commands: HostCommands(runner: FakeRunner { _ in answer }, paths: .test))
    }

    @Test func newDeskStillSaysHowToOpenIt() async throws {
        let ui = QuietInteraction()
        let result = await flow().newDesk(check, request: try request(), ui: ui)
        #expect(result.code == 0)
        #expect(ui.said == ["Created the desk Loft on Attic.", "Open it from the menu, or run: macmosh connect attic Loft"])
    }

    @Test func renameRemoveAndWindowSayWhatTheySaid() async throws {
        let renamed = QuietInteraction()
        #expect(await flow().renameDesk(check, from: "Loft", to: "Den", ui: renamed).code == 0)
        #expect(renamed.said == ["Renamed Loft to Den. Tabs that are open on it keep working; their titles may still say Loft."])
        let removed = QuietInteraction()
        #expect(await flow().removeDesk(check, name: "Loft", kill: false, ui: removed).code == 0)
        #expect(removed.said == ["Removed the desk Loft. Anything running in it keeps running."])
        let added = QuietInteraction()
        #expect(await flow().newWindow(check, desk: "Loft", ui: added).code == 0)
        #expect(added.said == ["Added a window to Loft."])
    }

    @Test func everyFailureStillExitsOne() async throws {
        let exists = await flow(FakeRunner.failed(7)).newDesk(check, request: try request(), ui: QuietInteraction())
        #expect(exists.code == 1)
        #expect(exists.reason == "Attic already has a desk with that name. Pick another name, or remove it with: macmosh desk remove attic <name>")
        let gone = await flow(FakeRunner.failed(4)).newWindow(check, desk: "Loft", ui: QuietInteraction())
        #expect(gone.code == 1)
        let locked = await flow().removeDesk(.sample(.locked, workhorse: attic), name: "Loft", kill: true, ui: QuietInteraction())
        #expect(locked.code == 1)
    }

    @Test func aTimeoutStillSaysThePlainWords() async throws {
        let result = await flow(timedOut).renameDesk(check, from: "Loft", to: "Den", ui: QuietInteraction())
        #expect(result.code == 1)
        #expect(result.reason == HostCommands.noAnswer)
    }
}
