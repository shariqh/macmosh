import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): the desk commands run the script on this Mac from an argument list, and
/// the sentences that would point at a command that answers "not found" for This Mac read without it (design part 6).
@Suite struct ThisMacDeskTests {
    // MARK: Samples

    private static let den = DeskName("Den")!

    /// Fresh temporary paths with no ssh key, whose host folder holds a script file (never run here).
    private static func pathsWithScript() throws -> (Paths, URL) {
        let paths = try ThisMacStatusTests.pathsWithScript()
        let script = try #require(LocalInvocation.script(paths))
        return (paths, script)
    }

    /// A runner whose every call ends as the script would: `exitCode` with `stderr`.
    private static func scriptEnds(_ exitCode: Int32, stderr: String = "", stdout: String = "") -> FakeRunner {
        FakeRunner { _ in CommandResult(exitCode: exitCode, stdout: stdout, stderr: stderr, timedOut: false) }
    }

    private static func newDen(_ commands: HostCommands) async throws {
        try await commands.newDesk(on: .thisMac, address: "", name: den, folder: "/a", reopen: true, keep: false,
                                   permanent: false, command: nil)
    }

    // MARK: The command line

    /// Every desk command: `/bin/bash`, the script, then the script's own arguments as they stand. No key is asked
    /// for (these paths have none), nothing goes on standard input, and the call has the desk commands' limit.
    @Test func eachDeskCommandRunsTheScriptHereWithNoKeyAndNoStandardInput() async throws {
        let (paths, script) = try Self.pathsWithScript()
        let runner = FakeRunner { argv in FakeRunner.ok(argv.contains("folders") ? "alpha\nbeta\n" : "") }
        let commands = HostCommands(runner: runner, paths: paths)
        var withProjects = Workhorse.thisMac
        withProjects.projectsFolder = "~/Projects"

        try await commands.newDesk(on: .thisMac, address: "", name: Self.den, folder: "~/My Projects/den", reopen: false,
                                   keep: true, permanent: true, command: "npm run dev", windowName: "build logs")
        try await commands.removeDesk(on: .thisMac, address: "", name: Self.den, kill: true)
        try await commands.renameDesk(on: .thisMac, address: "", from: Self.den, to: DeskName("Loft")!)
        try await commands.newWindow(on: .thisMac, address: "", desk: Self.den)
        try await commands.nameWindow(on: .thisMac, address: "", desk: Self.den, window: "@3",
                                      to: .named(WindowName("front end")!))
        #expect(try await commands.folders(on: withProjects, address: "") == ["alpha", "beta"])

        let bash = ["/bin/bash", script.path]
        #expect(runner.calls.map(\.argv) == [
            bash + ["desk-new", "Den", "~/My Projects/den", "--no-reopen", "--keep", "--permanent",
                    "--window-name", "build logs", "--command", "npm run dev"],
            bash + ["desk-remove", "Den", "--kill"],
            bash + ["desk-rename", "Den", "Loft"],
            bash + ["window-new", "Den"],
            bash + ["window-name", "Den", "@3", "front end"],
            bash + ["folders", "~/Projects"],
        ])
        for call in runner.calls {
            #expect(call.stdin == nil)
            #expect(call.environment == LocalInvocation.environment(paths))
            #expect(call.removing == LocalInvocation.removing)
            #expect(call.timeout == .seconds(15))
        }
    }

    /// A remote Mac still goes over ssh, with its key checked first.
    @Test func aRemoteMacStillGoesOverSSH() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        try await HostCommands(runner: runner, paths: .test).newWindow(on: .sample(), address: "192.168.1.20", desk: Self.den)
        #expect(runner.calls.first?.argv.first == "ssh")
    }

    // MARK: How a run ends

    @Test func theScriptsOwnExitCodesKeepTheirMeaning() async throws {
        let (paths, _) = try Self.pathsWithScript()
        let codes: [(Int32, HostCommandError)] = [(3, .nobodyLoggedIn), (4, .noSuchDesk), (5, .serverDidNotStart),
                                                  (6, .badInput), (7, .alreadyExists), (8, .folderExists), (9, .gitMissing)]
        for (code, error) in codes {
            await #expect(throws: error) {
                try await Self.newDen(HostCommands(runner: Self.scriptEnds(code), paths: paths))
            }
        }
    }

    @Test func anotherExitCodeGivesTheScriptsLineOrNamesThisMac() async throws {
        let (paths, _) = try Self.pathsWithScript()
        await #expect(throws: HostCommandError.failed(exitCode: 1, message: "Could not lock the desk list.")) {
            try await Self.newDen(HostCommands(runner: Self.scriptEnds(1, stderr: "macmosh-host: could not lock the desk list\n"),
                                               paths: paths))
        }
        await #expect(throws: HostCommandError.failed(exitCode: 1, message: "The script on This Mac stopped with exit code 1.")) {
            try await Self.newDen(HostCommands(runner: Self.scriptEnds(1), paths: paths))
        }
    }

    /// A remote Mac's words for the same end are as before.
    @Test func aRemoteMacsScriptStillStopsOnTheRemoteMac() async {
        await #expect(throws: HostCommandError.failed(exitCode: 1, message: "The script on the remote Mac stopped with exit code 1.")) {
            try await HostCommands(runner: Self.scriptEnds(1), paths: .test).newWindow(on: .sample(), address: "w", desk: Self.den)
        }
    }

    @Test func aRunPastTheLimitSaysTheScriptDidntFinish() async throws {
        let (paths, _) = try Self.pathsWithScript()
        let slow = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
        await #expect(throws: HostCommandError.failed(exitCode: 255, message: "MacMosh's script on This Mac didn't finish within 15 seconds.")) {
            try await Self.newDen(HostCommands(runner: slow, paths: paths))
        }
        #expect(HostCommands.thisMacNoAnswer == "MacMosh's script on This Mac didn't finish within 15 seconds.")
    }

    /// No script file: nothing runs and no exit code is guessed at.
    @Test func aMissingScriptRunsNothing() async throws {
        let paths = try temporaryPathsWithoutKey()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        await #expect(throws: HostCommandError.failed(exitCode: 127, message: "MacMosh's script on This Mac is missing.")) {
            try await Self.newDen(HostCommands(runner: runner, paths: paths))
        }
        #expect(runner.calls.isEmpty)
    }

    /// The script's own line for a window that has closed still reads as that, here as over ssh.
    @Test func aClosedWindowIsStillToldApart() async throws {
        let (paths, _) = try Self.pathsWithScript()
        let closed = Self.scriptEnds(4, stderr: WindowNameError.closedLine + "\n")
        await #expect(throws: WindowNameError.windowClosed) {
            try await HostCommands(runner: closed, paths: paths).nameWindow(on: .thisMac, address: "", desk: Self.den,
                                                                            window: "@3", to: .afterItsProgram)
        }
    }

    // MARK: Through the flow

    @Test func aNewDeskOnThisMacIsMadeThroughTheFlow() async throws {
        let (paths, script) = try Self.pathsWithScript()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let check = CheckResult.sample(.ready(signIns: true), workhorse: .thisMac, status: ThisMacStatusTests.report)
        let ui = ScriptedInteraction()
        let result = await DeskFlow(commands: HostCommands(runner: runner, paths: paths))
            .newDesk(check, request: NewDeskRequest(name: "Den", folder: "/a"), ui: ui)
        #expect(result.code == 0)
        #expect(runner.calls.map { $0.argv.prefix(3) } == [["/bin/bash", script.path, "desk-new"]])
        #expect(ui.said.first == "Created the desk Den on This Mac.")
    }

    // MARK: The sentences

    @Test func theDeskServerDidntStartWithNoAdvice() {
        for wording in [DeskFormat.Wording.terminal, .window] {
            #expect(DeskFormat.message(HostCommandError.serverDidNotStart, workhorse: .thisMac, for: wording)
                    == "The desk server on This Mac didn't start.")
        }
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        #expect(DeskFormat.message(HostCommandError.serverDidNotStart, workhorse: attic, for: .terminal)
                == "The desk server on Attic didn't start. Run: macmosh prepare attic --fix")
        #expect(DeskFormat.message(HostCommandError.serverDidNotStart, workhorse: attic, for: .window)
                == "The desk server on Attic didn't start. Run the checklist on its page to fix it.")
    }

    /// The installer updates This Mac's script, so the sentence stops after what is missing.
    @Test func aNewerScriptIsNeededWithNoAdvice() {
        for wording in [DeskFormat.Wording.terminal, .window] {
            #expect(DeskFormat.cloneNeedsNewerScript(.thisMac, version: "0.13.0", for: wording)
                    == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and This Mac has 0.13.0.")
            #expect(DeskFormat.nameWindowNeedsNewerScript(.thisMac, version: "0.10.0", for: wording)
                    == "Naming a window needs the MacMosh script 0.11.0 or newer, and This Mac has 0.10.0.")
            #expect(DeskFormat.firstWindowNeedsNewerScript(.thisMac, version: "", for: wording)
                    == "Naming a new desk's first window needs the MacMosh script 0.12.0 or newer, and This Mac has an older one.")
        }
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        #expect(DeskFormat.nameWindowNeedsNewerScript(attic, version: "0.10.0", for: .terminal)
                == "Naming a window needs the MacMosh script 0.11.0 or newer, and Attic has 0.10.0. Update it with: macmosh prepare attic --fix")
        #expect(DeskFormat.cloneNeedsNewerScript(attic, version: "0.13.0", for: .window)
                == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has 0.13.0. Run the checklist… on its page to see how to update it.")
    }

    @Test func theReportWithoutWindowIDsIsThisMacs() {
        #expect(DeskFormat.noWindowIDs(Self.den, on: .thisMac)
                == "This Mac's report doesn't say which windows Den has, so MacMosh can't ask which one.")
        #expect(DeskFormat.noWindowIDs(Self.den, on: .sample())
                == "The remote Mac's report doesn't say which windows Den has, so MacMosh can't ask which one.")
    }

    /// The flow asks which window from the report; with no window ids there it says so, naming This Mac.
    @Test func theFlowNamesThisMacWhenItsReportHasNoWindowIDs() async throws {
        let (paths, _) = try Self.pathsWithScript()
        var report = ThisMacStatusTests.report
        report.scriptVersion = HostScript.version
        report.desks = [HostStatus.Desk(name: Self.den, windows: [HostStatus.Window(index: 0, name: "zsh")],
                                        windowCount: 1, attached: 0)]
        let check = CheckResult.sample(.ready(signIns: true), workhorse: .thisMac, status: report)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let result = await DeskFlow(commands: HostCommands(runner: runner, paths: paths))
            .nameWindow(check, desk: "Den", window: nil, to: .afterItsProgram, ui: ScriptedInteraction())
        #expect(result == .failure("This Mac's report doesn't say which windows Den has, so MacMosh can't ask which one."))
        #expect(runner.calls.isEmpty)
    }
}
