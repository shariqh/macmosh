import Foundation
import Testing
@testable import MacMoshKit

/// `DeskFlow.history` (issue #184, design part 3): the script's version gate, the window by its number or its id, and
/// the words for each ending. The terminal's `desk history` runs it.
private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// Attic Ready with the menu design's report (website: @1, @2, @3 as windows 0 to 2; notes: @7 alone), from a script of
/// that version.
private func checked(_ version: String = "0.15.0") -> CheckResult {
    .sample(.ready(signIns: true), workhorse: attic, status: windowsReport(version: version), answeredAt: "192.168.1.20")
}

private func flow(_ runner: CommandRunner, _ wording: DeskFormat.Wording = .terminal) -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: runner, paths: .test), wording: wording)
}

private func ends(_ exitCode: Int32, stdout: String = "", stderr: String = "") -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: exitCode, stdout: stdout, stderr: stderr, timedOut: false) }
}

private func remote(_ runner: FakeRunner, _ index: Int = 0) -> String? {
    runner.calls[index].argv.last
}

@Suite struct HistoryFlowTests {
    // MARK: the gate

    @Test func theGateIsTheEmbeddedScriptsVersion() {
        #expect(DeskFlow.historyNeeds == "0.15.0")
        #expect(DeskFlow.historyNeeds == HostScript.version)
    }

    @Test func anOlderScriptIsRefusedWithNoCall() async {
        let runner = FakeRunner { _ in FakeRunner.ok("a\n") }
        let terminal = await flow(runner).history(checked("0.14.3"), desk: "website", window: "@2", amount: .standard)
        #expect(terminal.result == .failure("Reading a window's history needs the MacMosh script 0.15.0 or newer, and Attic has 0.14.3. Update it with: macmosh prepare attic --fix"))
        #expect(terminal.text == nil)
        let window = await flow(runner, .window).history(checked("0.14.3"), desk: "website", window: "@2", amount: .standard)
        #expect(window.result == .failure("Reading a window's history needs the MacMosh script 0.15.0 or newer, and Attic has 0.14.3."))
        #expect(runner.calls.isEmpty)
    }

    /// A stale report let the call through, and the old script answered with its usage text: the gate's sentence,
    /// without the report's version, which passed the gate.
    @Test func anOldScriptReachedAnywayGetsTheGatesSentence() async {
        let usage = "usage: macmosh-host <subcommand>\n  version   print the script version\n  uninstall --key <base64 key>\n"
        let got = await flow(ends(2, stderr: usage)).history(checked(), desk: "website", window: "@2", amount: .standard)
        #expect(got.result == .failure("Reading a window's history needs the MacMosh script 0.15.0 or newer, and Attic has an older one. Update it with: macmosh prepare attic --fix"))
        #expect(got.text == nil)
    }

    // MARK: the window

    @Test func aWindowByItsIdIsSentAsGiven() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let got = await flow(runner).history(checked(), desk: "website", window: "@2", amount: .standard)
        #expect(got.result == .success)
        #expect(got.text == "one\n")
        #expect(remote(runner) == "~/.macmosh/macmosh-host history website @2 --lines 2000")
        // One the report doesn't list is still sent: the script decides.
        _ = await flow(runner).history(checked(), desk: "website", window: "@40", amount: .all)
        #expect(remote(runner, 1) == "~/.macmosh/macmosh-host history website @40 --all")
    }

    @Test func aWindowByItsNumberIsItsIdFromTheReport() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let got = await flow(runner).history(checked(), desk: "website", window: "2", amount: .lines(10))
        #expect(got.result == .success)
        #expect(remote(runner) == "~/.macmosh/macmosh-host history website @3 --lines 10")
    }

    @Test func anUnknownNumberOrABadWindowMakesNoCall() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let unknown = await flow(runner).history(checked(), desk: "website", window: "7", amount: .standard)
        #expect(unknown.result == .failure("There is no window 7 in website."))
        for bad in ["x", "@", "@x", "-1", "2a", " 2", ""] {
            let got = await flow(runner).history(checked(), desk: "website", window: bad, amount: .standard)
            #expect(got.result == .failure("A window is given by its number or its id, such as 3 or @3."), "\(bad)")
            #expect(got.text == nil)
        }
        #expect(runner.calls.isEmpty)
    }

    /// A number needs the report's ids, and the desk in the report.
    @Test func aNumberWithoutTheReportsIdsMakesNoCall() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        var report = windowsReport(version: "0.15.0")
        for d in report.desks.indices { for i in report.desks[d].windows.indices { report.desks[d].windows[i].id = nil } }
        let noIDs = CheckResult.sample(.ready(signIns: true), workhorse: attic, status: report, answeredAt: "192.168.1.20")
        let got = await flow(runner).history(noIDs, desk: "website", window: "1", amount: .standard)
        #expect(got.result == .failure("The remote Mac's report doesn't say which windows website has, so MacMosh can't ask which one."))
        let gone = await flow(runner).history(checked(), desk: "garden", window: "1", amount: .standard)
        #expect(gone.result == .failure(DeskFormat.message(HostCommandError.noSuchDesk, workhorse: attic)))
        #expect(runner.calls.isEmpty)
    }

    @Test func noWindowAndOneWindowUsesIt() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let got = await flow(runner).history(checked(), desk: "notes", window: nil, amount: .standard)
        #expect(got.result == .success)
        #expect(remote(runner) == "~/.macmosh/macmosh-host history notes @7 --lines 2000")
    }

    @Test func noWindowAndSeveralListsThemWithNoCall() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let got = await flow(runner).history(checked(), desk: "website", window: nil, amount: .standard)
        #expect(got.result == .failure("""
            The windows of website:
              0  claude
              1  zsh
              2  vim
            Name one with --window, such as --window 3.
            """))
        #expect(got.text == nil)
        let gone = await flow(runner).history(checked(), desk: "garden", window: nil, amount: .standard)
        #expect(gone.result == .failure(DeskFormat.message(HostCommandError.noSuchDesk, workhorse: attic)))
        #expect(runner.calls.isEmpty)
    }

    // MARK: the endings

    @Test func aFullScreenProgramAndAClosedWindowGiveTheirSentences() async {
        for wording in [DeskFormat.Wording.terminal, .window] {
            let full = await flow(ends(10, stderr: "That window shows a full-screen program and has no earlier history.\n"), wording)
                .history(checked(), desk: "website", window: "@1", amount: .standard)
            #expect(full.result == .failure("That window shows a full-screen program and has no earlier history."))
            #expect(full.text == nil)
            let closed = await flow(ends(4, stderr: "That window has closed.\n"), wording)
                .history(checked(), desk: "website", window: "@1", amount: .standard)
            #expect(closed.result == .failure("That window has closed."))
        }
    }

    @Test func otherFailuresAreTheUsualWords() async {
        let desk = await flow(ends(4, stderr: "macmosh-host: no such desk: website\n"))
            .history(checked(), desk: "website", window: "@1", amount: .standard)
        #expect(desk.result == .failure(DeskFormat.message(HostCommandError.noSuchDesk, workhorse: attic)))
        let slow = await flow(FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) })
            .history(checked(), desk: "website", window: "@1", amount: .all)
        #expect(slow.result == .failure("The remote Mac didn't answer within 600 seconds."))
        #expect(slow.text == nil)
    }

    @Test func notReadyMakesNoCall() async {
        let runner = FakeRunner { _ in FakeRunner.ok("one\n") }
        let off = CheckResult.sample(.locked, workhorse: attic, status: windowsReport(version: "0.15.0"))
        let got = await flow(runner).history(off, desk: "website", window: "@1", amount: .standard)
        #expect(got.result.code != 0)
        #expect(got.text == nil)
        #expect(runner.calls.isEmpty)
    }

    /// Nothing left after trimming is a success with no text to print.
    @Test func anEmptyWindowIsASuccessWithEmptyText() async {
        let got = await flow(ends(0, stdout: "\n\n  \n")).history(checked(), desk: "website", window: "@1", amount: .standard)
        #expect(got.result == .success)
        #expect(got.text == "")
    }
}

/// How much `macmosh desk history` reads, from its `--lines` and `--all`, checked before any check or ssh.
@Suite struct HistoryAmountChoiceTests {
    @Test func neitherIsTheStandardAmount() throws {
        #expect(try HistoryAmount.chosen(lines: nil, all: false) == .lines(2000))
    }

    @Test func linesOrAllAreTakenAsGiven() throws {
        #expect(try HistoryAmount.chosen(lines: 1, all: false) == .lines(1))
        #expect(try HistoryAmount.chosen(lines: 9_999_999, all: false) == .lines(9_999_999))
        #expect(try HistoryAmount.chosen(lines: nil, all: true) == .all)
    }

    @Test func bothAreRefused() {
        #expect(throws: HistoryUsageError.linesAndAll) { try HistoryAmount.chosen(lines: 10, all: true) }
        #expect(HistoryUsageError.linesAndAll.description == "Give --lines or --all, not both.")
    }

    @Test func linesOutsideTheRangeAreRefused() {
        for n in [0, -1, 10_000_000, Int.max] {
            #expect(throws: HistoryUsageError.linesOutOfRange, "\(n)") { try HistoryAmount.chosen(lines: n, all: false) }
        }
        #expect(HistoryUsageError.linesOutOfRange.description == "--lines takes a whole number from 1 to 9999999.")
    }
}
