import Foundation
import Testing
@testable import MacMoshKit

/// Whether the script has been copied, shared between a test and its runner's closure.
private final class InstallState: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    var installed: Bool {
        get { lock.withLock { done } }
        set { lock.withLock { done = newValue } }
    }
}

/// A `Checklist` whose remote Mac answers the status call with `before` until MacMosh has copied its script
/// there, and with `after` from then on (nil: the shell can't find the script, exit 127). Every other call
/// succeeds, except the script's copy when `copyWorks` is false, the login agent's call when `agentWorks` is
/// false (then the script is there but the install failed), and the Homebrew install of mosh and tmux when
/// `brewWorks` is false. `beforeText`, when given, is the status answer before the copy instead of `before`'s.
/// Tools for a remote Mac or this Mac without Homebrew come from `network`, checked against `pins`. This Mac has
/// `programs`, and every real executable file in the fixture's support folder.
///
/// Like `ChecklistFixture`, whose status answer can't change partway through a press.
private struct OnePressFixture {
    let store: WorkhorseStore
    let runner: FakeRunner
    let checklist: Checklist

    init(before: HostStatus?, after: HostStatus?, beforeText: String? = nil, copyWorks: Bool = true,
         agentWorks: Bool = true, brewWorks: Bool = true, workhorse: Workhorse = .sample(),
         network: UpdateNetwork = FakeNetwork([:]), pins: [ToolPin] = ToolPins.all,
         programs: Set<String> = ["/opt/homebrew/bin/brew", "/opt/homebrew/bin/mosh"],
         token: @escaping @Sendable () -> String = HostInstaller.newToken) {
        let paths: Paths
        do { paths = try temporaryPaths() } catch { fatalError("could not make temporary paths: \(error)") }
        store = WorkhorseStore(paths: paths)
        do { try store.upsert(workhorse) } catch { fatalError("could not save the remote Mac: \(error)") }
        let state = InstallState()
        let statusCall = SSHInvocation.hostCommand(["status"])
        let versionCall = SSHInvocation.hostCommand(["version"])
        runner = FakeRunner { argv in
            guard argv.first == "ssh" else { return FakeRunner.ok() }
            let remote = sshRemote(argv)
            if remote == [scriptCopy] {
                guard copyWorks else { return FakeRunner.failed(1, stderr: "No space left on device\n") }
                state.installed = true
                return FakeRunner.ok()
            }
            if remote == [HostInstaller.agentCommand] {
                guard agentWorks else { return FakeRunner.failed(1, stderr: "Load failed: 5: Input/output error\n") }
                return FakeRunner.ok()
            }
            if remote == [brewCommand] && !brewWorks {
                return FakeRunner.failed(1, stderr: "Error: Download failed\n")
            }
            if remote == statusCall && !state.installed, let beforeText {
                return FakeRunner.ok(beforeText)
            }
            if remote == statusCall || remote == versionCall {
                guard let report = state.installed ? after : before else {
                    return FakeRunner.failed(127, stderr: "zsh:1: no such file or directory: /Users/alex/.macmosh/macmosh-host\n")
                }
                return FakeRunner.ok(remote == statusCall ? report.reportText : report.scriptVersion + "\n")
            }
            return FakeRunner.ok()
        }
        let hints = FixedHints(.allFine)
        checklist = Checklist(runner: runner, paths: paths, store: store,
                              checker: StatusChecker(runner: runner, paths: paths, hints: hints),
                              keys: KeyManager(paths: paths, runner: runner), hints: hints,
                              network: network,
                              local: fakeLocalMac(programs: programs, realFilesUnder: paths.supportDir),
                              pins: pins, token: token, quarantined: { _ in false })
    }

    /// How many times the status was asked for: one per look at the remote Mac.
    var looks: Int {
        runner.calls.filter { sshRemote($0.argv) == SSHInvocation.hostCommand(["status"]) }.count
    }

    /// Where the first call whose remote command is `remote` came, in call order.
    func position(of remote: String) -> Int? {
        runner.calls.firstIndex { sshRemote($0.argv) == [remote] }
    }

    /// Where the last call whose remote command is `remote` came, in call order.
    func lastPosition(of remote: String) -> Int? {
        runner.calls.lastIndex { sshRemote($0.argv) == [remote] }
    }

    func count(of remote: String) -> Int {
        runner.calls.filter { sshRemote($0.argv) == [remote] }.count
    }
}

/// A report from the current script: Homebrew there, mosh-server and tmux missing, the desk server down
/// with somebody logged in, and a home address not saved yet.
private var currentScriptNeedingTools: HostStatus {
    var s = HostStatus.everythingRight
    s.serverUp = false
    s.tools = [HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil),
               HostStatus.Tool(name: "mosh-server", path: nil, version: nil),
               HostStatus.Tool(name: "tmux", path: nil, version: nil)]
    return s
}

private let scriptCopy = HostInstaller.copyCommand(byteCount: HostScript.source.utf8.count)
private let brewCommand = Checklist.workhorseBrewCommand(["mosh", "tmux"])
private let kickstart = Checklist.kickstartCommand

/// #261 design, task 7: one press of the fix. After the script fix on a remote Mac that had no report or an
/// older script, the checklist looks again once and runs the automatic fixes that look finds and the first
/// pass didn't run.
@Suite struct ChecklistOnePressTests {
    @Test func aRemoteMacSetUpForTheFirstTimeGetsItsToolsInTheSamePress() async throws {
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { said.add($0) })
        #expect(f.count(of: HostInstaller.agentCommand) == 1)
        let agent = try #require(f.position(of: HostInstaller.agentCommand))
        let brew = try #require(f.position(of: brewCommand))
        let start = try #require(f.position(of: kickstart))
        #expect(agent < brew)
        #expect(brew < start)
        #expect(try f.store.find("mbp").homeAddress == "192.168.1.20")
        // The look before, the one extra look, and the look after the fixes.
        #expect(f.looks == 3)
        #expect(!said.all.contains("Nothing to fix automatically."))
    }

    /// The design's `--fix` example, on the Homebrew path that ships today: the script first, then the tools,
    /// then the desk server, each said once.
    @Test func theLinesComeInTheDesignsOrder() async {
        let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools, workhorse: attic)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: attic, progress: { said.add($0) })
        #expect(said.all == [
            "Installing macmosh-host \(HostScript.version) and its login agent on Attic.",
            "Installing mosh and tmux on Attic with its Homebrew: brew install mosh tmux. This can take a few minutes.",
            "Starting the desk server on Attic through its login agent.",
        ])
    }

    @Test func anOlderScriptIsLookedAtAgainOnceAndTheRestIsFixed() async throws {
        // An older script that reports no tools: its tools row waits for the new script (row 6).
        var older = HostStatus.everythingRight
        older.scriptVersion = "0.0.1"
        older.tools = []
        var current = currentScriptNeedingTools
        current.serverUp = true
        let saved = Workhorse.sample(homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: older, after: current, workhorse: saved)
        _ = await f.checklist.applyAutomaticFixes(for: saved, progress: { _ in })
        let agent = try #require(f.position(of: HostInstaller.agentCommand))
        let brew = try #require(f.position(of: brewCommand))
        #expect(agent < brew)
        #expect(f.looks == 3)
    }

    @Test func aFixTheFirstPassRanIsNotRunAgain() async {
        var older = HostStatus.everythingWrong
        older.scriptVersion = "0.0.1"
        var current = HostStatus.everythingWrong
        current.scriptVersion = HostScript.version
        current.agentInstalled = true
        let f = OnePressFixture(before: older, after: current)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { said.add($0) })
        #expect(f.count(of: brewCommand) == 1)
        #expect(f.count(of: HostInstaller.agentCommand) == 1)
        #expect(f.count(of: scriptCopy) == 1)
        #expect(said.all.filter { $0.hasPrefix("Saving ") }.count == 1)
        #expect(said.all.filter { $0.hasPrefix("Installing mosh on this Mac") }.isEmpty)
        // The tools went in on the first pass, so the extra pass has no reason to start the desk server again.
        #expect(f.count(of: kickstart) == 1)
    }

    @Test func aDeskServerTheExtraPassDidNotHelpIsStartedOnce() async {
        // An older script and no Homebrew on a Mac that can't run MacMosh's tmux and mosh (macOS 14): the tools row
        // opens Homebrew's tab before and after the new script and is never automatic, so nothing in the extra pass
        // could get the desk server going.
        var older = HostStatus.everythingRight
        older.scriptVersion = "0.0.1"
        older.osVersion = "14.7"
        older.serverUp = false
        older.tools = []
        var current = HostStatus.everythingRight
        current.osVersion = "14.7"
        current.serverUp = false
        current.tools = []
        let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: older, after: current, workhorse: attic)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: attic, progress: { said.add($0) })
        #expect(said.all.filter { $0 == "Starting the desk server on Attic through its login agent." }.count == 1)
        #expect(f.count(of: kickstart) == 1)
    }

    @Test func aFixThatFailsInTheExtraPassIsSaidOnceAndTheRestGoOn() async throws {
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools, brewWorks: false)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { said.add($0) })
        #expect(said.all.filter { $0 == "That didn't work (exit code 1): Error: Download failed" }.count == 1)
        let brew = try #require(f.position(of: brewCommand))
        let start = try #require(f.position(of: kickstart))
        #expect(brew < start)
        #expect(f.looks == 3)
    }

    @Test func aCurrentScriptWhoseReportCouldNotBeReadIsLookedAtAgain() async throws {
        // Only the report's header came back, naming the current version: the script row installs again
        // because the report couldn't be read, and the tools wait for the extra look.
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools,
                                beforeText: "macmosh-host\t1\t\(HostScript.version)\n")
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { _ in })
        let agent = try #require(f.position(of: HostInstaller.agentCommand))
        let brew = try #require(f.position(of: brewCommand))
        #expect(agent < brew)
        #expect(f.count(of: brewCommand) == 1)
        #expect(f.looks == 3)
    }

    @Test func aDeskServerStillDownAfterTheToolsGoInIsStartedAgain() async throws {
        // An older script that reports no Homebrew: the first pass starts the desk server without tmux, which
        // fails. The new script reports Homebrew, so the extra look installs the tools, then starts it again.
        var older = HostStatus.everythingRight
        older.scriptVersion = "0.0.1"
        older.serverUp = false
        older.tools = []
        let saved = Workhorse.sample(homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: older, after: currentScriptNeedingTools, workhorse: saved)
        _ = await f.checklist.applyAutomaticFixes(for: saved, progress: { _ in })
        let brew = try #require(f.position(of: brewCommand))
        let lastStart = try #require(f.lastPosition(of: kickstart))
        #expect(brew < lastStart)
        #expect(f.count(of: kickstart) == 2)
        #expect(f.looks == 3)
    }

    @Test func aReportWithNoScriptVersionIsLookedAtAgain() async throws {
        // A report whose header has no version: the script row installs the script, as for no script at all.
        var unversioned = HostStatus.everythingRight
        unversioned.scriptVersion = ""
        unversioned.tools = []
        var current = currentScriptNeedingTools
        current.serverUp = true
        let saved = Workhorse.sample(homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: unversioned, after: current, workhorse: saved)
        _ = await f.checklist.applyAutomaticFixes(for: saved, progress: { _ in })
        let agent = try #require(f.position(of: HostInstaller.agentCommand))
        let brew = try #require(f.position(of: brewCommand))
        #expect(agent < brew)
        #expect(f.looks == 3)
    }

    @Test func neverMoreThanOneExtraLook() async {
        // The script still can't be found after it went in: the second look offers the script fix again,
        // and it isn't run twice. With nothing left to run, the second look is the last.
        let f = OnePressFixture(before: nil, after: nil)
        let outcomes = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { _ in })
        #expect(f.count(of: HostInstaller.agentCommand) == 1)
        #expect(f.count(of: scriptCopy) == 1)
        #expect(f.looks == 2)
        #expect(outcome(.hostScriptCurrent, in: outcomes)?.passed == false)
    }

    @Test func aScriptThatWasNotCopiedGetsNoExtraLook() async {
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools, copyWorks: false)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { said.add($0) })
        #expect(f.count(of: HostInstaller.agentCommand) == 0)
        #expect(f.count(of: brewCommand) == 0)
        #expect(f.count(of: kickstart) == 0)
        #expect(f.looks == 2)
        #expect(said.all.contains { $0.hasPrefix("That didn't work. The script couldn't be copied") })
    }

    @Test func aScriptFixThatFailedGetsNoExtraLook() async {
        let f = OnePressFixture(before: nil, after: currentScriptNeedingTools, agentWorks: false)
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { _ in })
        #expect(f.count(of: brewCommand) == 0)
        #expect(f.looks == 2)
    }

    @Test func aCurrentScriptWhoseAgentWentInAgainGetsNoExtraLook() async {
        // The script is current and its report readable, but its login agent isn't installed, so the script
        // fix runs. The report after it shows the desk server down; that waits for the next press.
        var before = HostStatus.everythingRight
        before.agentInstalled = false
        var after = HostStatus.everythingRight
        after.serverUp = false
        let saved = Workhorse.sample(homeAddress: "192.168.1.20")
        let f = OnePressFixture(before: before, after: after, workhorse: saved)
        _ = await f.checklist.applyAutomaticFixes(for: saved, progress: { _ in })
        #expect(f.count(of: HostInstaller.agentCommand) == 1)
        #expect(f.count(of: kickstart) == 0)
        #expect(f.looks == 2)
    }

    @Test func aCurrentScriptGetsNoExtraLook() async {
        let f = OnePressFixture(before: currentScriptNeedingTools, after: currentScriptNeedingTools)
        _ = await f.checklist.applyAutomaticFixes(for: .sample(), progress: { _ in })
        #expect(f.count(of: HostInstaller.agentCommand) == 0)
        #expect(f.count(of: brewCommand) == 1)
        #expect(f.looks == 2)
    }

    // MARK: Without Homebrew (design #261, task 11)

    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")

    /// The new script on a remote Mac that fits, with no Homebrew, mosh-server or tmux, and the desk server down.
    static var afterWithoutHomebrew: HostStatus {
        var s = HostStatus.everythingRight
        s.serverUp = false
        s.tools = [ToolsFixTests.noBrew, ToolsFixTests.noMosh, ToolsFixTests.noTmux]
        return s
    }

    /// An older script on the same remote Mac: its tools row waits for the new script (row 6).
    static var olderScript: HostStatus {
        var s = HostStatus.everythingRight
        s.scriptVersion = "0.16.9"
        s.arch = "arm64"
        s.osVersion = "27.3"
        s.tools = [ToolsFixTests.noBrew, ToolsFixTests.noMosh, ToolsFixTests.noTmux]
        return s
    }

    /// The design's `--fix` example (design #261, "What the person gets").
    static let designsLines = [
        "Installing macmosh-host \(HostScript.version) and its login agent on Attic.",
        "Getting tmux 3.8a from github.com/tmux/tmux-builds.",
        "Copying tmux to Attic.",
        "Getting mosh 1.4.0 from MacMosh's releases on GitHub.",
        "Copying mosh-server to Attic.",
        "Starting the desk server on Attic through its login agent.",
    ]

    /// A fixture with stand-in tmux and mosh files and the pins that match them.
    private static func withoutHomebrew(before: HostStatus?, copyWorks: Bool = true,
                                programs: Set<String> = ["/opt/homebrew/bin/brew", "/opt/homebrew/bin/mosh"])
        -> (fixture: OnePressFixture, network: FakeNetwork) {
        let files = ToolsFixTests()
        let net = files.network()
        let f = OnePressFixture(before: before, after: afterWithoutHomebrew, copyWorks: copyWorks, workhorse: attic,
                                network: net, pins: [files.tmuxPin, files.moshPin], programs: programs,
                                token: { ToolsFixTests.token })
        return (f, net)
    }

    /// The calls that write into `~/.macmosh/tools` on the remote Mac, by their place in call order.
    private static func toolCalls(_ f: OnePressFixture) -> [Int] {
        f.runner.calls.indices.filter { sshRemote(f.runner.calls[$0].argv).contains { $0.contains(".macmosh/tools") } }
    }

    @Test func theDesignsFixExampleWithoutHomebrew() async {
        let (f, _) = Self.withoutHomebrew(before: nil)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        #expect(said.all == Self.designsLines)
        #expect(f.looks == 3)
    }

    @Test func bothMacsWithoutHomebrewInOnePress() async {
        let (f, net) = Self.withoutHomebrew(before: nil, programs: [])
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        #expect(said.all == [
            "Getting mosh 1.4.0 from MacMosh's releases on GitHub.",
            "Putting mosh on this Mac.",
            "Installing macmosh-host \(HostScript.version) and its login agent on Attic.",
            "Getting tmux 3.8a from github.com/tmux/tmux-builds.",
            "Copying tmux to Attic.",
            "Copying mosh-server to Attic.",
            "Starting the desk server on Attic through its login agent.",
        ])
        #expect(net.requests.map(\.url).sorted()
            == [ToolsFixTests.tmuxArchiveAddress, ToolsFixTests.tmuxLicencesAddress,
                ToolsFixTests.moshArchiveAddress, ToolsFixTests.moshLicencesAddress].sorted())
    }

    @Test func anOlderScriptWithoutHomebrewGetsItsToolsInTheSamePress() async throws {
        let (f, _) = Self.withoutHomebrew(before: Self.olderScript)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        let agent = try #require(f.position(of: HostInstaller.agentCommand))
        let tools = Self.toolCalls(f)
        #expect(!tools.isEmpty)
        #expect(tools.allSatisfy { $0 > agent })
        #expect(said.all == Self.designsLines)
    }

    @Test func aFailedScriptFixCopiesNoPrograms() async {
        let (f, net) = Self.withoutHomebrew(before: Self.olderScript, copyWorks: false)
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { _ in })
        #expect(Self.toolCalls(f).isEmpty)
        #expect(net.requests.isEmpty)
    }
}
