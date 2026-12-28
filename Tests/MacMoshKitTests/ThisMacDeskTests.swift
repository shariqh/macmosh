import Foundation
import Testing
@testable import MacMoshKit

/// Desk commands on This Mac (#136, design part 6): the script run directly with the same arguments, the script's own
/// exit codes read as for a remote Mac, and sentences that name This Mac and point at no `macmosh` command.
private let den = DeskName("Den")!
private let m = Workhorse.thisMac(user: "alex")

/// Paths with no key file, and the script written in `hostHome`: This Mac needs no key.
private func pathsWithScript() throws -> Paths {
    let paths = try temporaryPathsWithoutKey()
    try FileManager.default.createDirectory(at: try #require(paths.hostHome), withIntermediateDirectories: true)
    try Data("#!/bin/bash\n".utf8).write(to: try #require(LocalInvocation.scriptFile(paths)))
    return paths
}

/// A runner whose every call ends the way the script would: `exitCode` with `stderr`.
private func scriptEnds(_ exitCode: Int32, stderr: String = "") -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: exitCode, stdout: "", stderr: stderr, timedOut: false) }
}

private func timedOut() -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
}

/// What `newDesk` on `w` threw, or nil.
private func newDeskError(_ runner: CommandRunner, paths: Paths, on w: Workhorse = m) async -> HostCommandError? {
    do {
        try await HostCommands(runner: runner, paths: paths).newDesk(
            on: w, address: "", name: den, folder: "/Users/alex/Projects/Den", reopen: false, keep: false,
            permanent: false, command: nil)
        return nil
    } catch {
        return error as? HostCommandError
    }
}

@Suite struct ThisMacDeskTests {
    @Test func aDeskCommandIsTheLocalLineWithNoInput() async throws {
        let paths = try pathsWithScript()
        #expect(!FileManager.default.fileExists(atPath: paths.defaultIdentity.path))
        let runner = FakeRunner { _ in FakeRunner.ok() }
        try await HostCommands(runner: runner, paths: paths).newDesk(
            on: m, address: "", name: den, folder: "/Users/alex/Projects/Den", reopen: false, keep: false,
            permanent: false, command: nil)
        #expect(runner.calls.count == 1)
        let call = try #require(runner.calls.first)
        let arguments = HostCommands.newDeskArguments(name: den, folder: "/Users/alex/Projects/Den", reopen: false,
                                                      keep: false, permanent: false, command: nil)
        let script = try #require(LocalInvocation.scriptFile(paths)).path
        #expect(Array(call.argv.suffix(arguments.count + 2)) == ["/bin/bash", script] + arguments)
        #expect(call.argv == LocalInvocation.argv(paths, arguments))
        #expect(call.stdin == nil && call.environment == [:] && call.timeout == .seconds(15))
        #expect(!isRemoteLine(call.argv))
    }

    @Test func theScriptsOwnExitCodesMapAsForARemoteMac() async throws {
        let paths = try pathsWithScript()
        let expected: [(Int32, String, HostCommandError)] = [
            (3, "macmosh-host: some words\n", .nobodyLoggedIn),
            (3, "macmosh-host: some words\n" + HostCommandError.anotherAccountLine + "\n", .anotherAccountAtScreen),
            (4, "", .noSuchDesk), (5, "", .serverDidNotStart), (6, "", .badInput), (7, "", .alreadyExists),
            (8, "", .folderExists), (9, "", .gitMissing),
        ]
        for (code, stderr, want) in expected {
            #expect(await newDeskError(scriptEnds(code, stderr: stderr), paths: paths) == want, "exit code \(code)")
        }
    }

    @Test func aLocalTimeOutNamesThisMac() async throws {
        let paths = try pathsWithScript()
        // A time-out is `noAnswer` on This Mac too (issue #99), so `--json` gives the cause `no-answer`.
        #expect(await newDeskError(timedOut(), paths: paths) == .noAnswer)
        #expect(HostCommands.noAnswer(for: m) == "MacMosh's script on This Mac didn't finish within 15 seconds.")
        #expect(HostCommands.noAnswer(for: .sample(name: "Attic")) == HostCommands.noAnswer)
    }

    /// `noAnswer`'s words name This Mac's script on This Mac, and stay the remote Mac's sentence elsewhere.
    @Test func noAnswersWordsFollowTheMac() {
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        let thisMacs = "MacMosh's script on This Mac didn't finish within 15 seconds."
        #expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: m) == thisMacs)
        #expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: m, for: .window) == thisMacs)
        #expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: attic) == HostCommands.noAnswer)
        #expect(DeskFormat.message(HostCommandError.noAnswer, workhorse: attic, for: .window) == HostCommands.noAnswer)
    }

    @Test func bothTimeOutSentencesCountAsNoAnswer() {
        #expect(HostCommands.isNoAnswer(HostCommands.noAnswer))
        #expect(HostCommands.isNoAnswer("MacMosh's script on This Mac didn't finish within 15 seconds."))
        #expect(!HostCommands.isNoAnswer("The desk server on This Mac didn't start."))
    }

    @Test func anUnknownExitNamesThisMac() async throws {
        let paths = try pathsWithScript()
        #expect(await newDeskError(scriptEnds(12), paths: paths)
                == .failed(exitCode: 12, message: "The script on This Mac stopped with exit code 12."))
        // The script's own line is kept as it is, as for a remote Mac.
        #expect(await newDeskError(scriptEnds(12, stderr: "macmosh-host: could not create the desk\n"), paths: paths)
                == .failed(exitCode: 12, message: "Could not create the desk."))
        // A remote Mac's words are unchanged.
        #expect(await newDeskError(scriptEnds(12), paths: .test, on: .sample(name: "Attic"))
                == .failed(exitCode: 12, message: "The script on the remote Mac stopped with exit code 12."))
    }

    @Test func aMissingScriptIsExit127() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let noScript = try temporaryPathsWithoutKey()
        let t = try temporaryPathsWithoutKey()
        let noHostHome = Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: nil)
        for paths in [noScript, noHostHome] {
            let error = await newDeskError(runner, paths: paths)
            #expect(error == .failed(exitCode: 127, message: "The script on This Mac stopped with exit code 127."))
            #expect(DeskFormat.message(try #require(error), workhorse: m, for: .window)
                    == "The script on This Mac stopped with exit code 127.")
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func thisMacsSentencesHaveNoCommandAdvice() {
        #expect(DeskFormat.message(.serverDidNotStart, workhorse: m, for: .window) == "The desk server on This Mac didn't start.")
        #expect(DeskFormat.message(.serverDidNotStart, workhorse: m, for: .terminal) == "The desk server on This Mac didn't start.")
        for wording in [DeskFormat.Wording.window, .terminal] {
            #expect(DeskFormat.cloneNeedsNewerScript(m, version: "0.13.0", for: wording)
                    == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and This Mac has 0.13.0.")
            #expect(DeskFormat.nameWindowNeedsNewerScript(m, version: "0.10.0", for: wording)
                    == "Naming a window needs the MacMosh script 0.11.0 or newer, and This Mac has 0.10.0.")
            #expect(DeskFormat.firstWindowNeedsNewerScript(m, version: "", for: wording)
                    == "Naming a new desk's first window needs the MacMosh script 0.12.0 or newer, and This Mac has an older one.")
            #expect(DeskFormat.message(.noProjectsFolder, workhorse: m, for: wording) == "No projects folder is set for This Mac.")
            for text in [DeskFormat.message(.serverDidNotStart, workhorse: m, for: wording),
                         DeskFormat.message(.noProjectsFolder, workhorse: m, for: wording),
                         DeskFormat.cloneNeedsNewerScript(m, version: "", for: wording),
                         DeskFormat.nameWindowNeedsNewerScript(m, version: "", for: wording),
                         DeskFormat.firstWindowNeedsNewerScript(m, version: "", for: wording)] {
                #expect(!text.contains("macmosh ") && !text.contains("checklist"), "\(text)")
            }
        }
        #expect(DeskFormat.noWindowIDs(den, on: m)
                == "This Mac's report doesn't say which windows Den has, so MacMosh can't ask which one.")
    }

    @Test func aRemoteMacsSentencesAreUnchanged() {
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        #expect(DeskFormat.message(.serverDidNotStart, workhorse: attic, for: .window)
                == "The desk server on Attic didn't start. Run the checklist on its page to fix it.")
        #expect(DeskFormat.message(.serverDidNotStart, workhorse: attic, for: .terminal)
                == "The desk server on Attic didn't start. Run: macmosh prepare attic --fix")
        #expect(DeskFormat.message(.noProjectsFolder, workhorse: attic, for: .terminal)
                == "No projects folder is set for Attic. Set one with: macmosh set attic projects-folder <path>")
        #expect(DeskFormat.message(.noProjectsFolder, workhorse: attic, for: .window) == "No projects folder is set for Attic.")
        #expect(DeskFormat.cloneNeedsNewerScript(attic, version: "0.13.0", for: .window)
                == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has 0.13.0. Run the checklist… on its page to see how to update it.")
        #expect(DeskFormat.cloneNeedsNewerScript(attic, version: "0.13.0", for: .terminal)
                == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has 0.13.0. Update it with: macmosh prepare attic --fix")
        #expect(DeskFormat.nameWindowNeedsNewerScript(attic, version: "0.10.0", for: .window)
                == "Naming a window needs the MacMosh script 0.11.0 or newer, and Attic has 0.10.0.")
        #expect(DeskFormat.nameWindowNeedsNewerScript(attic, version: "0.10.0", for: .terminal)
                == "Naming a window needs the MacMosh script 0.11.0 or newer, and Attic has 0.10.0. Update it with: macmosh prepare attic --fix")
        #expect(DeskFormat.firstWindowNeedsNewerScript(attic, version: "0.11.0", for: .window)
                == "Naming a new desk's first window needs the MacMosh script 0.12.0 or newer, and Attic has 0.11.0.")
        #expect(DeskFormat.firstWindowNeedsNewerScript(attic, version: "0.11.0", for: .terminal)
                == "Naming a new desk's first window needs the MacMosh script 0.12.0 or newer, and Attic has 0.11.0. Update it with: macmosh prepare attic --fix")
        #expect(DeskFormat.noWindowIDs(den, on: attic)
                == "The remote Mac's report doesn't say which windows Den has, so MacMosh can't ask which one.")
    }

    /// The flow names This Mac when the report gives the desk's windows no ids, so it can't ask which one.
    @Test func theFlowSaysWhichMacsReportHasNoWindowIDs() async throws {
        let paths = try pathsWithScript()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        var status = windowsReport(version: "0.11.0")
        let api = try #require(status.desks.firstIndex { $0.name.value == "api" })
        status.desks[api].windows = status.desks[api].windows.map { var w = $0; w.id = nil; return w }
        let check = CheckResult.sample(.ready(signIns: true), workhorse: m, status: status)
        let result = await DeskFlow(commands: HostCommands(runner: runner, paths: paths))
            .nameWindow(check, desk: "api", window: nil, to: .name("logs"), ui: ScriptedInteraction())
        #expect(result == .failure("This Mac's report doesn't say which windows api has, so MacMosh can't ask which one."))
        #expect(runner.calls.isEmpty)
    }

    /// A time-out of This Mac's script keeps the window's "unsure" path, as a remote Mac's does
    /// (`NameWindowRunnerTests.aTimeoutSaysSoAndTheRowWaitsForTheCheck`). The list includes This Mac.
    @MainActor @Test func aLocalTimeOutStaysUnsureInTheWindow() async throws {
        let paths = try pathsWithScript()
        let store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", name: "Attic")])
        var status = try HostStatus.parse(fixture("status/desks-board.txt"))
        status.scriptVersion = "0.11.0"
        let report = status
        let refresher = MenuRefresher(
            load: { try WorkhorseList.load(store, includeThisMac: true) },
            gather: { list in list.map { .checked(.sample(.ready(signIns: true), workhorse: $0, status: report)) } },
            save: { _ in }, log: { _ in }, pause: { _ in })
        let menuActions = MenuActionRunner(macmoshPath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                           tabs: RecordingTabs(), runner: FakeRunner { _ in FakeRunner.ok() },
                                           records: scratchTabRecords())
        let local = timedOut()
        let runner = WindowActionRunner(refresher: refresher, commands: local, paths: paths, menuActions: menuActions,
                                        log: { _ in })
        runner.includeThisMac = { true }
        await refresher.refresh()
        var form = try #require(runner.nameWindowForm(Workhorse.thisMacID, desk: "website", window: "@3"))
        form.name = "api"
        let unsure = "MacMosh didn't hear back from This Mac about website within 15 seconds. The next check shows whether it was named."
        #expect(await runner.nameWindow(form, to: .afterItsProgram) == .failed(unsure))
        #expect(runner.activity(Workhorse.thisMacID).updating == ["website"])
        await runner.idle()
        #expect(refresher.results[Workhorse.thisMacID] == unsure)
        #expect(refresher.resultKinds[Workhorse.thisMacID] == .unknown)
        #expect(local.calls.count == 1)
        #expect(local.calls.allSatisfy { !isRemoteLine($0.argv) && $0.argv.first == "/usr/bin/env" })
    }
}
