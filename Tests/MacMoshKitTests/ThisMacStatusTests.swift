import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): This Mac's status comes from one local run of the script, read by
/// `LocalStateResolver`, and "Needs tmux" is worded wherever a setup problem is (design part 5).
@Suite struct ThisMacStatusTests {
    // MARK: Samples

    /// A Ready report from This Mac, with tmux where Homebrew puts it.
    static var report: HostStatus {
        var s = HostStatus.recoveryReady()
        s.tools = [HostStatus.Tool(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8")]
        return s
    }

    /// The same report as the script prints it when tmux is missing: `tool tmux - -`.
    static var reportWithoutTmux: HostStatus {
        var s = report
        s.tools = [HostStatus.Tool(name: "tmux", path: nil, version: nil)]
        s.serverUp = false
        return s
    }

    /// The state for a local outcome, with an `.ok` output parsed as the checker parses it.
    static func state(_ outcome: LocalOutcome, tmuxFound: Bool = true) -> WorkhorseState {
        var parsed: Result<HostStatus, HostStatusError>?
        if case .ok(let text) = outcome {
            parsed = Result { try HostStatus.parse(text) }.mapError { $0 as? HostStatusError ?? .noHeader }
        }
        return LocalStateResolver.resolve(outcome, status: parsed, tmuxFound: tmuxFound)
    }

    /// Fresh temporary paths with no ssh key, whose host folder holds a script file (never run here).
    static func pathsWithScript() throws -> Paths {
        let paths = try temporaryPathsWithoutKey()
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: home.appendingPathComponent("macmosh-host"))
        return paths
    }

    // MARK: LocalStateResolver, rule by rule

    @Test func rule1NoScriptAndNoTmuxNeedsTmux() {
        #expect(Self.state(.scriptMissing, tmuxFound: false) == .notSetUp(.tmuxMissing))
    }

    @Test func rule2NoScriptNeedsSettingUp() {
        #expect(Self.state(.scriptMissing, tmuxFound: true) == .notSetUp(.hostScriptMissing))
    }

    @Test func rule3ATimedOutRunCantBeRead() {
        #expect(Self.state(.timedOut) == .notSetUp(.unreadableReport))
    }

    @Test(arguments: [Int32(126), 127])
    func rule4BashCouldNotRunTheScript(code: Int32) {
        #expect(Self.state(.scriptFailed(exitCode: code, stderr: "")) == .notSetUp(.hostScriptMissing))
    }

    @Test func rule5AnotherProtocolIsOutdated() {
        let text = "macmosh-host\t2\t9.0.0\nend\n"
        #expect(Self.state(.ok(stdout: text)) == .notSetUp(.hostScriptOutdated))
    }

    @Test func rule6AnythingElseCantBeRead() {
        #expect(Self.state(.ok(stdout: "macmosh-host\t1\t0.1.0\nos\t26.1\tarm64\n")) == .notSetUp(.unreadableReport))
        #expect(Self.state(.ok(stdout: "hello\n")) == .notSetUp(.unreadableReport))
        #expect(Self.state(.scriptFailed(exitCode: 1, stderr: "Connection refused")) == .notSetUp(.unreadableReport))
        #expect(Self.state(.scriptFailed(exitCode: 255, stderr: "")) == .notSetUp(.unreadableReport))
    }

    /// The script prints `tool tmux - -` when tmux is missing; with no tmux the server is down too, and that must
    /// not read "Desk server is off".
    @Test func rule7AReportWithoutTmuxNeedsTmuxBeforeTheServerRules() {
        #expect(Self.reportWithoutTmux.reportText.contains("tool\ttmux\t-\t-\n"))
        #expect(Self.state(.ok(stdout: Self.reportWithoutTmux.reportText)) == .notSetUp(.tmuxMissing))
        var nobody = Self.reportWithoutTmux
        nobody.consoleUser = nil
        #expect(Self.state(.ok(stdout: nobody.reportText)) == .notSetUp(.tmuxMissing))
    }

    /// Once the script is there, its report decides about tmux, whatever the app's own look would say.
    @Test func rule7TheReportDecidesOnceTheScriptIsThere() {
        #expect(Self.state(.ok(stdout: Self.report.reportText), tmuxFound: false) == .ready(signIns: true))
    }

    @Test func rule8NobodyAtTheScreenIsWaitingForLogin() {
        var s = Self.report
        s.consoleUser = nil
        s.serverUp = false
        #expect(Self.state(.ok(stdout: s.reportText)) == .waitingForLogin)
    }

    @Test func rule9TheServerDownIsDeskServerOff() {
        var s = Self.report
        s.serverUp = false
        #expect(Self.state(.ok(stdout: s.reportText)) == .notSetUp(.deskServerDown))
    }

    @Test func rule10OtherwiseReady() {
        #expect(Self.state(.ok(stdout: Self.report.reportText)) == .ready(signIns: true))
        var off = Self.report
        off.signIns = .no
        #expect(Self.state(.ok(stdout: off.reportText)) == .ready(signIns: false))
    }

    // MARK: StatusChecker

    /// One local run of `status`, with no ssh key on this Mac at all: no key check, the 15-second limit.
    @Test func thisMacIsOneLocalRunWithNoKeyCheck() async throws {
        let paths = try Self.pathsWithScript()
        let home = try #require(paths.hostHome)
        let runner = FakeRunner { _ in FakeRunner.ok(Self.report.reportText) }
        let checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine), findTool: { _ in nil })
        let r = await checker.check(.thisMac)

        #expect(r.state == .ready(signIns: true))
        #expect(r.status?.tools == Self.report.tools)
        #expect(r.answeredAt == nil)
        #expect(r.probes == ProbeSet())
        #expect(r.workhorse == .thisMac)
        #expect(r.reportedScriptVersion == Self.report.scriptVersion)
        #expect(runner.calls.count == 1)
        let call = try #require(runner.calls.first)
        #expect(call.argv == ["/bin/bash", home.appendingPathComponent("macmosh-host").path, "status"])
        #expect(call.timeout == .seconds(15))
        #expect(call.stdin == nil)
        #expect(call.environment == LocalInvocation.environment(paths))
        #expect(call.removing == LocalInvocation.removing)
    }

    @Test func noScriptRunsNothingAndLooksForTmux() async throws {
        let paths = try temporaryPathsWithoutKey()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let looked = Box<[String]>([])
        let without = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine),
                                    findTool: { looked.value.append($0); return nil })
        #expect(await without.check(.thisMac).state == .notSetUp(.tmuxMissing))
        let with = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine),
                                 findTool: { "/opt/homebrew/bin/" + $0 })
        #expect(await with.check(.thisMac).state == .notSetUp(.hostScriptMissing))
        #expect(looked.value == ["tmux"])
        #expect(runner.calls.isEmpty)
    }

    @Test func aRunThatTimesOutCantBeRead() async throws {
        let runner = FakeRunner { _ in CommandResult(exitCode: 15, stdout: "", stderr: "", timedOut: true) }
        let checker = StatusChecker(runner: runner, paths: try Self.pathsWithScript(), hints: FixedHints(.allFine))
        let r = await checker.check(.thisMac)
        #expect(r.state == .notSetUp(.unreadableReport))
        #expect(r.status == nil)
    }

    /// A remote Mac is checked over ssh as before.
    @Test func aRemoteMacStillGoesOverSSH() async throws {
        let paths = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok(Self.report.reportText) }
        let checker = StatusChecker(runner: runner, paths: paths, hints: FixedHints(.allFine))
        _ = await checker.check(.sample(id: "attic", name: "Attic"))
        #expect(runner.calls.first?.argv.first == "ssh")
    }

    // MARK: Words

    @Test func needsTmuxIsTheHeadlineWithNoHint() {
        let attic = CheckResult.sample(.notSetUp(.tmuxMissing), workhorse: .sample(id: "attic", name: "Attic"))
        #expect(StatusFormat.headline(attic) == "Attic · Needs tmux")
        #expect(StatusFormat.hint(attic) == nil)
        let here = CheckResult.sample(.notSetUp(.tmuxMissing), workhorse: .thisMac)
        #expect(StatusFormat.headline(here) == "This Mac · Needs tmux")
        #expect(StatusFormat.hint(here) == nil)
        #expect(StatusFormat.title(.notSetUp(.tmuxMissing)) == "Needs tmux")
        #expect(StatusFormat.stateName(.notSetUp(.tmuxMissing)) == "not-set-up")
        #expect(StatusFormat.reasonName(.notSetUp(.tmuxMissing)) == "tmuxMissing")
    }

    /// The hints for a setup problem point at `prepare`, `pair` or the ssh key, none of which apply to This Mac.
    @Test(arguments: [SetupProblem.notPaired, .identityUnusable, .hostScriptMissing, .hostScriptOutdated,
                      .unreadableReport, .deskServerDown, .tmuxMissing])
    func thisMacHasNoHintForASetupProblem(problem: SetupProblem) {
        #expect(StatusFormat.hint(.sample(.notSetUp(problem), workhorse: .thisMac)) == nil)
    }

    @Test func aRemoteMacKeepsItsHints() {
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        #expect(StatusFormat.hint(.sample(.notSetUp(.hostScriptMissing), workhorse: attic)) == "Run: macmosh prepare attic --fix")
        #expect(StatusFormat.hint(.sample(.notSetUp(.notPaired), workhorse: attic)) == "Run: macmosh pair attic")
    }

    @Test func thisMacKeepsTheHintsOfStatesThatAreNotSetupProblems() {
        #expect(StatusFormat.hint(.sample(.ready(signIns: false), workhorse: .thisMac))
                == "Tools that keep logins in the keychain look signed out here.")
        #expect(StatusFormat.hint(.sample(.waitingForLogin, workhorse: .thisMac))
                == "It is on and unlocked, but nobody has logged in.")
    }

    /// The installer never puts an older script over a newer one, so only a newer MacMosh clears it.
    @Test func aNewerScriptOnThisMacNeedsANewerMacMosh() {
        let newer = CheckResult.sample(.notSetUp(.hostScriptOutdated), workhorse: .thisMac, reportedScriptVersion: "99.0.0")
        #expect(StatusFormat.headline(newer) == "This Mac · Needs a newer MacMosh")
        let older = CheckResult.sample(.notSetUp(.hostScriptOutdated), workhorse: .thisMac, reportedScriptVersion: "0.0.1")
        #expect(StatusFormat.headline(older) == "This Mac · Needs setting up")
        let unknown = CheckResult.sample(.notSetUp(.hostScriptOutdated), workhorse: .thisMac)
        #expect(StatusFormat.headline(unknown) == "This Mac · Needs setting up")
        let remote = CheckResult.sample(.notSetUp(.hostScriptOutdated), workhorse: .sample(id: "attic", name: "Attic"),
                                        reportedScriptVersion: "99.0.0")
        #expect(StatusFormat.headline(remote) == "Attic · Needs setting up")
    }

    @Test func theCloneFormSaysNeedsTmux() {
        let den = Workhorse.sample(id: "den", name: "Den")
        let mac = RepositoryDeskForm.Mac(check: .sample(.notSetUp(.tmuxMissing), workhorse: den), saved: den)
        #expect(mac.whyNot == "needs tmux")
        #expect(RepositoryDeskForm.Words.needsTmux == "needs tmux")
    }

    @Test func removalCantUninstallWithoutTmux() {
        #expect(Removal.canUninstall(.notSetUp(.tmuxMissing)) == false)
    }
}
