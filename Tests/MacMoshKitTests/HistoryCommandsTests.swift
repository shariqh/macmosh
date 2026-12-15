import Foundation
import Testing
@testable import MacMoshKit

/// Reading one window's history from the remote Mac (issue #184, design part 2): the script's `history` call as
/// `HostCommands` makes it, what each ending becomes, and the cleaning and trimming of the text that comes back.
private let den = DeskName("Den")!
private let attic = Workhorse.sample(id: "attic", name: "Attic")

private func remote(_ runner: FakeRunner, _ index: Int = 0) -> String? {
    runner.calls[index].argv.last
}

private func ends(_ exitCode: Int32, stdout: String = "", stderr: String = "", timedOut: Bool = false) -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: exitCode, stdout: stdout, stderr: stderr, timedOut: timedOut) }
}

private func fetch(_ runner: FakeRunner, _ amount: HistoryAmount = .standard) async throws -> String {
    try await HostCommands(runner: runner, paths: .test)
        .history(on: attic, address: "192.168.1.20", desk: den, window: "@3", amount: amount)
}

/// What a script older than 0.15.0 prints for a subcommand it doesn't have: its whole usage text, exit 2. The first
/// and last lines are those of script 0.14.3 (`host/macmosh-host` at 03ee659, `usage`).
private let oldUsage = """
    usage: macmosh-host <subcommand>
      version   print the script version
      start     start the desk server if it is down
      status    print the status report
      uninstall --key <base64 key>

    """

@Suite struct HistoryCommandsTests {
    // MARK: the call

    @Test func theArgumentsAreTheDeskTheWindowsIdAndHowMuch() {
        #expect(HostCommands.historyArguments(desk: den, window: "@3", amount: .lines(2000))
                == ["history", "Den", "@3", "--lines", "2000"])
        #expect(HostCommands.historyArguments(desk: den, window: "@12", amount: .lines(10))
                == ["history", "Den", "@12", "--lines", "10"])
        #expect(HostCommands.historyArguments(desk: den, window: "@3", amount: .all) == ["history", "Den", "@3", "--all"])
        #expect(HistoryAmount.standard == .lines(2000))
    }

    @Test func theCallIsOneBatchSSHWithTheLongerLimitAndNoCompression() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok("a\n") }
        _ = try await fetch(runner)
        _ = try await fetch(runner, .all)
        #expect(remote(runner, 0) == "~/.macmosh/macmosh-host history Den @3 --lines 2000")
        #expect(remote(runner, 1) == "~/.macmosh/macmosh-host history Den @3 --all")
        #expect(runner.calls[0].timeout == .seconds(120))
        #expect(runner.calls[1].timeout == .seconds(600))
        for call in runner.calls {
            #expect(call.argv[0] == "ssh")
            #expect(sshTarget(call.argv) == "alex@192.168.1.20")
            #expect(call.argv.contains("BatchMode=yes"))
            #expect(!call.argv.contains("-t"))
            #expect(!call.argv.contains("-C"))
            #expect(!call.argv.contains { $0.localizedCaseInsensitiveContains("compression") })
            #expect(call.stdin == nil)
        }
        // The options before the remote string are exactly those of every other desk call.
        let other = FakeRunner { _ in FakeRunner.ok() }
        try await HostCommands(runner: other, paths: .test).newWindow(on: attic, address: "192.168.1.20", desk: den)
        #expect(Array(runner.calls[0].argv.dropLast()) == Array(other.calls[0].argv.dropLast()))
    }

    /// The new parameters of `call` keep their old values for every other command.
    @Test func everyOtherCallKeepsFifteenSecondsAndNoExtraOption() async throws {
        let runner = FakeRunner { argv in FakeRunner.ok((argv.last ?? "").contains(" folders ") ? "a\n" : "") }
        let hc = HostCommands(runner: runner, paths: .test)
        let w = Workhorse.sample(id: "attic", name: "Attic", projectsFolder: "~/Development")
        try await hc.newDesk(on: w, address: "a", name: den, folder: "/a", reopen: true, keep: false, permanent: false, command: nil)
        try await hc.removeDesk(on: w, address: "a", name: den, kill: false)
        try await hc.renameDesk(on: w, address: "a", from: den, to: DeskName("Loft")!)
        try await hc.newWindow(on: w, address: "a", desk: den)
        try await hc.nameWindow(on: w, address: "a", desk: den, window: "@3", to: .afterItsProgram)
        _ = try await hc.folders(on: w, address: "a")
        #expect(runner.calls.count == 6)
        let expected = SSHInvocation.options(for: w, paths: .test, batch: true)
        for call in runner.calls {
            #expect(call.timeout == .seconds(15))
            #expect(Array(call.argv[1...expected.count]) == expected)
            #expect(call.argv[expected.count + 1] == "--")
        }
    }

    @Test func noSSHRunsWhenTheKeyIsMissing() async throws {
        let paths = try temporaryPaths()
        try FileManager.default.removeItem(at: paths.defaultIdentity)
        let runner = FakeRunner { _ in FakeRunner.ok("a\n") }
        await #expect(throws: HostCommandError.self) {
            _ = try await HostCommands(runner: runner, paths: paths)
                .history(on: attic, address: "a", desk: den, window: "@3", amount: .standard)
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: the outcome

    @Test func exitZeroGivesTheText() async throws {
        #expect(try await fetch(ends(0, stdout: "one\ntwo\n")) == "one\ntwo\n")
    }

    @Test func exitTenIsAFullScreenProgram() async {
        let stderr = "That window shows a full-screen program and has no earlier history.\n"
        await #expect(throws: HistoryError.fullScreen) { _ = try await fetch(ends(10, stderr: stderr)) }
    }

    @Test func exitFourWithTheClosedLineIsAClosedWindowAndOtherwiseNoSuchDesk() async {
        await #expect(throws: WindowNameError.windowClosed) {
            _ = try await fetch(ends(4, stderr: "That window has closed.\n"))
        }
        await #expect(throws: HostCommandError.noSuchDesk) {
            _ = try await fetch(ends(4, stderr: "macmosh-host: no such desk: Den\n"))
        }
    }

    /// An old script answers with its whole usage text. That is the gate's case, never the text's last line.
    @Test func exitTwoWithTheOldUsageTextIsAScriptTooOld() async {
        do {
            _ = try await fetch(ends(2, stderr: oldUsage))
            Issue.record("no error")
        } catch {
            #expect(error as? HistoryError == .scriptTooOld)
        }
    }

    @Test func exitTwoOrOneOtherwiseIsTheScriptsOwnLine() async {
        let cases: [(Int32, String, String)] = [
            (2, "macmosh-host: the window must be given by its id, such as @3\n", "The window must be given by its id, such as @3."),
            (2, "macmosh-host: --lines takes a whole number from 1 to 9999999\n", "--lines takes a whole number from 1 to 9999999."),
            (1, "The remote Mac couldn't read that window's history.\n", "The remote Mac couldn't read that window's history."),
            (1, "That window's history is too large to fetch at once. Fetch fewer lines with --lines.\n",
             "That window's history is too large to fetch at once. Fetch fewer lines with --lines."),
        ]
        for (code, stderr, want) in cases {
            do {
                _ = try await fetch(ends(code, stderr: stderr))
                Issue.record("no error for \(stderr)")
            } catch {
                #expect(error as? HostCommandError == .failed(exitCode: code, message: want))
            }
        }
    }

    /// Stopped at the limit: the sentence names the limit that was used, not the 15 seconds of other calls.
    @Test func stoppedAtTheLimitSaysTheLimitUsed() async {
        await #expect(throws: HostCommandError.failed(exitCode: 255, message: "The remote Mac didn't answer within 120 seconds.")) {
            _ = try await fetch(ends(-1, timedOut: true))
        }
        await #expect(throws: HostCommandError.failed(exitCode: 255, message: "The remote Mac didn't answer within 600 seconds.")) {
            _ = try await fetch(ends(-1, timedOut: true), .all)
        }
    }

    /// ssh's own connect time-out and a dropped link keep the words every desk call has.
    @Test func sshsOwnTimeOutAndADroppedLinkKeepTheExistingWords() async {
        await #expect(throws: HostCommandError.failed(exitCode: 255, message: HostCommands.noAnswer)) {
            _ = try await fetch(FakeRunner { _ in sshTimedOut })
        }
        let dropped = FakeRunner.failed(255, stderr: "Connection to 192.168.1.20 closed by remote host.\n")
        await #expect(throws: HostCommandError.failed(exitCode: 255,
                                                      message: "ssh couldn't connect: Connection to 192.168.1.20 closed by remote host.")) {
            _ = try await fetch(FakeRunner { _ in dropped })
        }
    }

    /// Text larger than the script's own cap is refused, with the script's sentence, whatever the script sent.
    @Test func moreThanTheCapIsRefused() async throws {
        let cap = HostCommands.historyCap
        #expect(cap == 33_554_432)
        let over = String(repeating: "a", count: cap) + "\n"
        await #expect(throws: HostCommandError.failed(exitCode: 1, message:
            "That window's history is too large to fetch at once. Fetch fewer lines with --lines.")) {
            _ = try await fetch(ends(0, stdout: over))
        }
        // The cap counts bytes: "é" is two.
        let bytesOver = String(repeating: "é", count: cap / 2) + "\n"
        await #expect(throws: HostCommandError.self) { _ = try await fetch(ends(0, stdout: bytesOver)) }
        let atCap = String(repeating: "a", count: cap - 1) + "\n"
        #expect(try await fetch(ends(0, stdout: atCap)).utf8.count == cap)
    }

    // MARK: cleaning and trimming

    @Test func controlCharactersAreRemoved() {
        #expect(HostCommands.cleaned("a\u{1B}[31mred\u{1B}[0m") == "a[31mred[0m")
        #expect(HostCommands.cleaned("bell\u{07} del\u{7F} csi\u{9B}2J nul\u{00} bs\u{08}") == "bell del csi2J nul bs")
        #expect(HostCommands.cleaned("over\rwrite") == "overwrite")
        #expect(HostCommands.cleaned("a\r\nb") == "a\nb")
        #expect(HostCommands.cleaned("\u{80}\u{9F}\u{A0}") == "\u{A0}")
    }

    @Test func newlinesTabsAndOtherTextAreKept() {
        let text = "tab\there\nnew line\nCafé 東京 🙂 \u{FFFD}\n"
        #expect(HostCommands.cleaned(text) == text)
    }

    @Test func trailingBlankLinesAreDropped() {
        #expect(HostCommands.trimmed("one\ntwo\n\n   \n\n") == "one\ntwo\n")
        #expect(HostCommands.trimmed("one  \n\ntwo") == "one  \n\ntwo\n")
        #expect(HostCommands.trimmed("\n\n  \n") == "")
        #expect(HostCommands.trimmed("") == "")
    }

    @Test func theTextComesBackCleanedThenTrimmed() async throws {
        #expect(try await fetch(ends(0, stdout: "$ ls\r\n\u{1B}]0;title\u{07}a  b\n\n  \n")) == "$ ls\n]0;titlea  b\n")
        #expect(try await fetch(ends(0, stdout: "\n\n\n")) == "")
        #expect(try await fetch(ends(0, stdout: "\u{1B}\n \u{07}\n")) == "")
    }
}
