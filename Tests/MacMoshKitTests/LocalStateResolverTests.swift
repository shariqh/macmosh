import Foundation
import Testing
@testable import MacMoshKit

/// A report from This Mac that is Ready: somebody logged in, the desk server up, sign-ins working, and tmux found.
private func readyReport(signIns: HostStatus.Tri = .yes) -> HostStatus {
    var s = HostStatus.sampleReady
    s.signIns = signIns
    s.tools = [HostStatus.Tool(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8")]
    return s
}

/// The script ran and printed `report`.
private func resolve(_ report: HostStatus, tmuxFound: Bool = true) -> WorkhorseState {
    LocalStateResolver.resolve(scriptExists: true, tmuxFound: tmuxFound, outcome: .ok(stdout: "report"),
                               report: .success(report))
}

/// The script ran, and its answer could not be read as a report.
private func resolve(_ outcome: ProbeOutcome, _ error: HostStatusError? = nil) -> WorkhorseState {
    LocalStateResolver.resolve(scriptExists: true, tmuxFound: true, outcome: outcome,
                               report: error.map { .failure($0) })
}

/// The status rules for This Mac (design part 5, with rule 8a of Ruling 9). Pure: reports are built in code or read
/// from `Fixtures/status`, whose `no-tmux.txt` has the layout of `full.txt` and made-up values.
@Suite struct LocalStateResolverTests {
    @Test func noScriptAndNoTmuxNeedsTmux() {
        #expect(LocalStateResolver.resolve(scriptExists: false, tmuxFound: false, outcome: nil, report: nil)
                == .notSetUp(.tmuxMissing))
    }

    @Test func noScriptNeedsSettingUp() {
        #expect(LocalStateResolver.resolve(scriptExists: false, tmuxFound: true, outcome: nil, report: nil)
                == .notSetUp(.hostScriptMissing))
    }

    @Test func aTimeOutIsAnUnreadableReportNeverCantReach() {
        #expect(resolve(.timedOut) == .notSetUp(.unreadableReport))
    }

    @Test(arguments: [Int32(126), 127])
    func aScriptThatCantRunIsMissing(_ code: Int32) {
        #expect(resolve(.remoteFailed(exitCode: code, stderr: "")) == .notSetUp(.hostScriptMissing))
    }

    @Test func anotherProtocolAboveIsNewerAndBelowIsOutdated() {
        let text = ProbeOutcome.ok(stdout: "report")
        #expect(resolve(text, .unsupportedProtocol(HostStatus.supportedProtocol + 1)) == .notSetUp(.newerScript))
        #expect(resolve(text, .unsupportedProtocol(0)) == .notSetUp(.hostScriptOutdated))
    }

    @Test func anyOtherFailureIsUnreadable() {
        let text = ProbeOutcome.ok(stdout: "report")
        #expect(resolve(text, .truncated) == .notSetUp(.unreadableReport))
        #expect(resolve(text, .noHeader) == .notSetUp(.unreadableReport))
        #expect(resolve(.remoteFailed(exitCode: 2, stderr: "x")) == .notSetUp(.unreadableReport))
    }

    @Test func aReportWithNoTmuxPathNeedsTmuxBeforeLoginOrServer() throws {
        var report = try HostStatus.parse(fixture("status/no-tmux.txt"))
        #expect(report.consoleUser == "alex" && !report.serverUp)
        #expect(report.tools.contains(HostStatus.Tool(name: "tmux", path: nil, version: nil)))
        #expect(resolve(report) == .notSetUp(.tmuxMissing))
        report.consoleUser = nil
        #expect(resolve(report) == .notSetUp(.tmuxMissing))
    }

    @Test func noConsoleUserIsWaitingForLogin() {
        var report = readyReport()
        report.consoleUser = nil
        #expect(resolve(report) == .waitingForLogin)
    }

    @Test func anotherAccountWithTheServerDownIsWaitingForLogin() {
        var report = readyReport()
        report.consoleIsAnotherAccount = true
        report.serverUp = false
        #expect(resolve(report) == .waitingForLogin)
        // With the server up, the other account at the screen does not stop the desks.
        report.serverUp = true
        #expect(resolve(report) == .ready(signIns: true))
    }

    @Test func theServerDownIsDeskServerOff() {
        var report = readyReport()
        report.serverUp = false
        #expect(resolve(report) == .notSetUp(.deskServerDown))
    }

    @Test func otherwiseReadyWithSignInsAsReported() {
        #expect(resolve(readyReport(signIns: .yes)) == .ready(signIns: true))
        #expect(resolve(readyReport(signIns: .no)) == .ready(signIns: false))
    }

    @Test func theAppsLookDecidesOnlyBeforeTheScriptExists() {
        #expect(resolve(readyReport(), tmuxFound: false) == .ready(signIns: true))
    }
}
