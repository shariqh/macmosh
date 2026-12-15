import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): the app's script and login agent go on This Mac through `LocalInstaller`,
/// in Swift and inside `paths.hostHome`, and routine updates go through the same tracker as a remote Mac's (design
/// part 9). Every test keeps its files in a temporary folder.
@Suite struct ThisMacInstallerTests {
    // MARK: Samples

    private static let token = "ab12cd34ab12cd34"
    private static let tmux: @Sendable (String) -> String? = { $0 == "tmux" ? "/opt/homebrew/bin/tmux" : nil }
    private static let noTools: @Sendable (String) -> String? = { _ in nil }
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Fresh temporary paths whose host folder is not made yet; with `key`, a stand-in key that ssh calls could use.
    private static func freshPaths(key: Bool = false) throws -> (Paths, URL) {
        let paths = try key ? temporaryPaths() : temporaryPathsWithoutKey()
        return (paths, try #require(paths.hostHome))
    }

    /// Fresh temporary paths whose host folder holds a script that says it is `version`.
    private static func pathsWithScript(version: String, key: Bool = false) throws -> (Paths, URL) {
        let (paths, home) = try freshPaths(key: key)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data(oldScript(version).utf8).write(to: home.appendingPathComponent("macmosh-host"))
        return (paths, home)
    }

    private static func oldScript(_ version: String) -> String {
        "#!/bin/bash\nMACMOSH_HOST_VERSION=\(version)\n"
    }

    private static func installer(_ paths: Paths, runner: FakeRunner = FakeRunner { _ in FakeRunner.ok() },
                                  findTool: @escaping @Sendable (String) -> String? = tmux,
                                  files: ScriptFiles = .standard) -> LocalInstaller {
        LocalInstaller(runner: runner, paths: paths, findTool: findTool, token: { token }, files: files)
    }

    private static func text(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber).intValue
    }

    private static func names(_ home: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).sorted()
    }

    /// This Mac's last check, as `StatusChecker` gives it.
    private static func last(_ state: WorkhorseState, agent: Bool = true, version: String? = nil) -> CheckResult {
        var report = HostStatus.recoveryReady()
        report.agentInstalled = agent
        return .sample(state, workhorse: .thisMac, status: report, reportedScriptVersion: version)
    }

    /// One file step made to fail, the others as they are.
    enum Broken: CaseIterable, Sendable { case makeFolder, write, size, mode, link, rename }

    private static func broken(_ step: Broken) -> ScriptFiles {
        var f = ScriptFiles.standard
        struct Failed: Error {}
        switch step {
        case .makeFolder: f.makeFolder = { _ in throw Failed() }
        case .write: f.writeNew = { _, _ in throw Failed() }
        case .size: f.size = { _ in 1 }
        case .mode: f.makeExecutable = { _ in throw Failed() }
        case .link: f.link = { _, _ in false }
        case .rename: f.rename = { _, _ in false }
        }
        return f
    }

    // MARK: First install

    @Test func theFirstInstallWritesTheAppsScriptThenLoadsTheAgent() async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await Self.installer(paths, runner: runner).ensure(last: nil)
        #expect(outcome == .done(.install))
        let script = home.appendingPathComponent("macmosh-host")
        #expect(Self.text(script) == HostScript.source)
        #expect(try Self.mode(script) == 0o755)
        // No `.previous` (nothing to keep) and no temporary file left.
        #expect(Self.names(home) == ["macmosh-host"])
        #expect(runner.calls.map(\.argv) == [["/bin/bash", script.path, "install-agent"]])
        #expect(runner.calls.first?.timeout == LocalInvocation.agentTimeLimit)
        #expect(runner.calls.first?.environment["MACMOSH_HOME"] == home.path)
        #expect(runner.calls.first?.stdin == nil)
    }

    @Test func withNoTmuxNothingIsWrittenAndNothingRuns() async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await Self.installer(paths, runner: runner, findTool: Self.noTools).ensure(last: nil)
        #expect(outcome == .needsTmux)
        #expect(outcome.problem == nil)
        #expect(!FileManager.default.fileExists(atPath: home.path))
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: [Broken.makeFolder, .write, .size, .mode, .rename])
    func aFirstInstallStepThatFailsLeavesNothingAndLoadsNoAgent(step: Broken) async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await Self.installer(paths, runner: runner, files: Self.broken(step)).ensure(last: nil)
        #expect(outcome == .failed(.install, problem: LocalInstaller.setUpFailed))
        #expect(outcome.problem == "Couldn't set up MacMosh's script on This Mac.")
        #expect(Self.names(home).isEmpty)
        #expect(runner.calls.isEmpty)
    }

    /// The temporary file's name is this call's own; a file already there under it is another call's, and is never
    /// written over or removed. That `Data.write` with `.withoutOverwriting` refuses an existing file is shown here.
    @Test func anotherCallsFileIsNeitherWrittenOverNorRemoved() async throws {
        let (paths, home) = try Self.freshPaths()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let theirs = home.appendingPathComponent("macmosh-host.new-\(Self.token)")
        try Data("another call's file\n".utf8).write(to: theirs)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await Self.installer(paths, runner: runner).ensure(last: nil)
        #expect(outcome == .failed(.install, problem: LocalInstaller.setUpFailed))
        #expect(Self.text(theirs) == "another call's file\n")
        #expect(Self.names(home) == ["macmosh-host.new-\(Self.token)"])
        #expect(runner.calls.isEmpty)
    }

    @Test func anAgentThatDoesntLoadIsASetUpProblemWithTheScriptInPlace() async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.failed(1, stderr: "Bootstrap failed\n") }
        let outcome = await Self.installer(paths, runner: runner).ensure(last: nil)
        #expect(outcome == .failed(.install, problem: LocalInstaller.setUpFailed))
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
    }

    @Test func withNoHostFolderNothingHappens() async throws {
        let paths = Paths(supportDir: FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID())"),
                          sshDir: FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID())"),
                          hostHome: nil)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let i = LocalInstaller(runner: runner, paths: paths, findTool: Self.tmux)
        #expect(await i.ensure(last: nil) == .nothing)
        #expect(await i.update() == .failed(exitCode: 1))
        #expect(runner.calls.isEmpty)
    }

    // MARK: Update

    @Test func anOlderScriptIsReplacedAndKeptAsPrevious() async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0")
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await Self.installer(paths, runner: runner).update() == .ok)
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
        #expect(try Self.mode(home.appendingPathComponent("macmosh-host")) == 0o755)
        #expect(Self.text(home.appendingPathComponent("macmosh-host.previous")) == Self.oldScript("0.1.0"))
        #expect(Self.names(home) == ["macmosh-host", "macmosh-host.previous"])
        // The update never touches the agent.
        #expect(runner.calls.isEmpty)
    }

    @Test func anOldPreviousIsReplacedByTheScriptBeforeIt() async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0")
        try Data("older still\n".utf8).write(to: home.appendingPathComponent("macmosh-host.previous"))
        #expect(await Self.installer(paths).update() == .ok)
        #expect(Self.text(home.appendingPathComponent("macmosh-host.previous")) == Self.oldScript("0.1.0"))
    }

    /// `HostInstaller.decide` on the script that is there: the same version or a newer one is kept as it is.
    @Test func theSameOrANewerScriptIsKept() async throws {
        for version in [HostScript.version, "99.0.0"] {
            let (paths, home) = try Self.pathsWithScript(version: version)
            #expect(await Self.installer(paths).update() == .ok, "\(version)")
            #expect(Self.text(home.appendingPathComponent("macmosh-host")) == Self.oldScript(version))
            #expect(Self.names(home) == ["macmosh-host"])
        }
    }

    @Test func aScriptGoneMeanwhileIsNotPutBackByTheUpdate() async throws {
        let (paths, home) = try Self.freshPaths()
        #expect(await Self.installer(paths).update() == .failed(exitCode: 1))
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test(arguments: [Broken.link, .write, .size, .mode, .rename])
    func anUpdateStepThatFailsLeavesTheOldScript(step: Broken) async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0")
        #expect(await Self.installer(paths, files: Self.broken(step)).update() == .failed(exitCode: 1))
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == Self.oldScript("0.1.0"))
        #expect(!Self.names(home).contains { $0.hasPrefix("macmosh-host.new") })
    }

    // MARK: What ensure does each round

    @Test func ensureReplacesAnOlderScriptWhenTheLastCheckSaidItSpeaksAnotherProtocol() async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0")
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let outcome = await Self.installer(paths, runner: runner)
            .ensure(last: Self.last(.notSetUp(.hostScriptOutdated), version: "0.1.0"))
        #expect(outcome == .done(.update))
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
        #expect(runner.calls.isEmpty)
    }

    /// A routine update is the tracker's (`ScriptUpdates`), and a newer script is never replaced.
    @Test func ensureLeavesARoutineUpdateAndANewerScriptAlone() async throws {
        let (older, olderHome) = try Self.pathsWithScript(version: "0.1.0")
        #expect(await Self.installer(older).ensure(last: Self.last(.ready(signIns: true), version: "0.1.0")) == .nothing)
        #expect(Self.text(olderHome.appendingPathComponent("macmosh-host")) == Self.oldScript("0.1.0"))
        let (newer, newerHome) = try Self.pathsWithScript(version: "99.0.0")
        #expect(await Self.installer(newer).ensure(last: Self.last(.notSetUp(.hostScriptOutdated), version: "99.0.0"))
                == .nothing)
        #expect(Self.text(newerHome.appendingPathComponent("macmosh-host")) == Self.oldScript("99.0.0"))
    }

    @Test func ensureLoadsTheAgentOnlyWhenTheLastReportSaysItIsMissing() async throws {
        let (paths, home) = try Self.pathsWithScript(version: HostScript.version)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let i = Self.installer(paths, runner: runner)
        #expect(await i.ensure(last: nil) == .nothing)
        #expect(await i.ensure(last: Self.last(.ready(signIns: true), agent: true)) == .nothing)
        #expect(await i.ensure(last: .sample(.notSetUp(.unreadableReport), workhorse: .thisMac)) == .nothing)
        #expect(runner.calls.isEmpty)
        #expect(await i.ensure(last: Self.last(.notSetUp(.deskServerDown), agent: false)) == .done(.agent))
        #expect(runner.calls.map(\.argv) == [["/bin/bash", home.appendingPathComponent("macmosh-host").path, "install-agent"]])
    }

    @Test func anAgentThatFailsToLoadIsASetUpProblem() async throws {
        let (paths, _) = try Self.pathsWithScript(version: HostScript.version)
        let runner = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
        let outcome = await Self.installer(paths, runner: runner)
            .ensure(last: Self.last(.notSetUp(.deskServerDown), agent: false))
        #expect(outcome == .failed(.agent, problem: LocalInstaller.setUpFailed))
    }

    /// A script removed meanwhile (by another Mac's Remove, say) is put back by the next round while This Mac is listed.
    @Test func aScriptRemovedMeanwhileIsPutBack() async throws {
        let (paths, home) = try Self.freshPaths()
        let outcome = await Self.installer(paths).ensure(last: Self.last(.ready(signIns: true), version: HostScript.version))
        #expect(outcome == .done(.install))
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
    }

    @Test func nothingRunForThisMacStartsSSHOrMosh() async throws {
        let (paths, _) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let i = Self.installer(paths, runner: runner)
        _ = await i.ensure(last: nil)
        _ = await i.ensure(last: Self.last(.notSetUp(.deskServerDown), agent: false))
        _ = await i.update()
        #expect(!runner.calls.isEmpty)
        for call in runner.calls {
            #expect(!ThisMacSweepTests.startsSSHOrMosh(call.argv), "\(call.argv)")
            #expect(call.argv.first == "/bin/bash")
        }
    }

    // MARK: Trying again

    @Test func aFailedStepIsTriedAgainNextRoundThenEveryTenMinutes() async throws {
        var retry = LocalSetupRetry()
        #expect(retry.mayTry(.install, now: Self.t0))
        retry.took(.failed(.install, problem: LocalInstaller.setUpFailed), now: Self.t0)
        #expect(retry.mayTry(.install, now: Self.t0.addingTimeInterval(30)))
        retry.took(.failed(.install, problem: LocalInstaller.setUpFailed), now: Self.t0.addingTimeInterval(30))
        #expect(!retry.mayTry(.install, now: Self.t0.addingTimeInterval(60)))
        #expect(!retry.mayTry(.install, now: Self.t0.addingTimeInterval(30 + 599)))
        #expect(retry.mayTry(.install, now: Self.t0.addingTimeInterval(30 + 600)))
        // A clock set back does not hold it up.
        #expect(retry.mayTry(.install, now: Self.t0.addingTimeInterval(-60)))
        // Another step is tried at once, and anything but a failure starts the count again.
        #expect(retry.mayTry(.agent, now: Self.t0.addingTimeInterval(60)))
        retry.took(.waiting(.install), now: Self.t0.addingTimeInterval(60))
        #expect(!retry.mayTry(.install, now: Self.t0.addingTimeInterval(90)))
        retry.took(.nothing, now: Self.t0.addingTimeInterval(90))
        #expect(retry.mayTry(.install, now: Self.t0.addingTimeInterval(120)))
    }

    @Test func aStepThatMayNotBeTriedYetWaitsAndRunsNothing() async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        var retry = LocalSetupRetry()
        retry.took(.failed(.install, problem: LocalInstaller.setUpFailed), now: Self.t0)
        retry.took(.failed(.install, problem: LocalInstaller.setUpFailed), now: Self.t0)
        let outcome = await Self.installer(paths, runner: runner)
            .ensure(last: nil, retry: retry, now: Self.t0.addingTimeInterval(60))
        #expect(outcome == .waiting(.install))
        #expect(outcome.problem == nil)
        #expect(!FileManager.default.fileExists(atPath: home.path))
        #expect(runner.calls.isEmpty)
    }

    // MARK: The tracker orders This Mac's copy

    @Test func thisMacWithAnOlderScriptIsOrderedOneCopyWithNoAddress() {
        var u = ScriptUpdates()
        let thisMac = CheckResult.sample(.ready(signIns: true), workhorse: .thisMac, answeredAt: nil,
                                         reportedScriptVersion: "0.13.1")
        let remote = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "attic", name: "Attic"),
                                        answeredAt: nil, reportedScriptVersion: "0.13.1")
        let out = u.take([thisMac, remote], round: 1, onList: [ThisMac.id, "attic"], appVersion: "0.14.1",
                         copies: true, now: Self.t0)
        #expect(out.orders.map(\.workhorse.id) == [ThisMac.id])
        #expect(out.orders.map(\.address) == [""])
        let second = u.take([thisMac, remote], round: 2, onList: [ThisMac.id, "attic"], appVersion: "0.14.1",
                            copies: true, now: Self.t0)
        #expect(second.orders.isEmpty)
    }

    @Test func aFailedLocalCopyShowsAsFailed() throws {
        var u = ScriptUpdates()
        let thisMac = CheckResult.sample(.ready(signIns: true), workhorse: .thisMac, reportedScriptVersion: "0.13.1")
        let out = u.take([thisMac], round: 1, onList: [ThisMac.id], appVersion: "0.14.1", copies: true, now: Self.t0)
        let serial = try #require(out.orders.first).serial
        _ = u.copyEnded(id: ThisMac.id, serial: serial, outcome: .failed(exitCode: 1), nextRound: 2, now: Self.t0)
        _ = u.take([thisMac], round: 2, onList: [ThisMac.id], appVersion: "0.14.1", copies: true, now: Self.t0)
        #expect(u.seen.failed == [ThisMac.id])
    }

    // MARK: The refresher

    /// Hands out one scripted round of results per gather, and notes whether the script was there when it was asked.
    private final class Rounds: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: [[Gathered]]
        private var seen: [Bool] = []
        private let script: URL?

        init(_ steps: [[Gathered]], script: URL? = nil) {
            self.steps = steps
            self.script = script
        }

        func next() -> [Gathered] {
            let there = script.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            return lock.withLock {
                seen.append(there)
                return steps.count > 1 ? steps.removeFirst() : steps.first ?? []
            }
        }

        var scriptThereAtEachGather: [Bool] { lock.withLock { seen } }
    }

    @MainActor
    private func refresher(_ list: [Workhorse], rounds: Rounds, installer: LocalInstaller?,
                           copyScript: (@Sendable (Workhorse, String) async -> ScriptCopyOutcome)? = nil) -> MenuRefresher {
        let t0 = Self.t0
        return MenuRefresher(load: { list }, gather: { _ in rounds.next() }, save: { _ in }, log: { _ in },
                             pause: { _ in }, now: { t0 }, copyScript: copyScript, appScriptVersion: HostScript.version,
                             localInstaller: installer)
    }

    @MainActor
    @Test func aRoundWithThisMacSetsItUpBeforeItsCheck() async throws {
        let (paths, home) = try Self.freshPaths()
        let script = home.appendingPathComponent("macmosh-host")
        let rounds = Rounds([[.checked(Self.last(.ready(signIns: true), version: HostScript.version))]], script: script)
        let r = refresher([.thisMac], rounds: rounds, installer: Self.installer(paths))
        await r.refresh()
        #expect(rounds.scriptThereAtEachGather == [true])
        #expect(r.thisMacProblem == nil)
    }

    @MainActor
    @Test func aFailedSetUpIsPublishedUntilAStepWorks() async throws {
        let (paths, _) = try Self.freshPaths()
        let agentWorks = Box(false)
        let runner = FakeRunner { _ in agentWorks.value ? FakeRunner.ok() : FakeRunner.failed(1) }
        let rounds = Rounds([[.checked(Self.last(.notSetUp(.deskServerDown), agent: false))]])
        let r = refresher([.thisMac], rounds: rounds, installer: Self.installer(paths, runner: runner))
        await r.refresh()
        #expect(r.thisMacProblem == LocalInstaller.setUpFailed)
        agentWorks.value = true
        await r.refresh()
        #expect(r.thisMacProblem == nil)
        #expect(runner.calls.map { $0.argv.last } == ["install-agent", "install-agent"])
    }

    @MainActor
    @Test func withoutThisMacOnTheListNothingIsSetUp() async throws {
        let (paths, home) = try Self.freshPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let rounds = Rounds([[.checked(.sampleReady(id: "attic", name: "Attic"))]])
        let r = refresher([.sample(id: "attic", name: "Attic")], rounds: rounds,
                          installer: Self.installer(paths, runner: runner))
        await r.refresh()
        #expect(!FileManager.default.fileExists(atPath: home.path))
        #expect(runner.calls.isEmpty)
        #expect(r.thisMacProblem == nil)
    }

    /// The real copier: This Mac's copy goes to `LocalInstaller.update`, which ignores the address; every other Mac's
    /// goes over ssh as before.
    @MainActor
    @Test func theCopierSendsThisMacToTheLocalInstaller() async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0", key: true)
        try writePublicKey(blob: sampleKeyBlob, in: paths)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let copy = MenuRefresher.copier(installer: HostInstaller(runner: runner, paths: paths, token: { Self.token }),
                                        local: Self.installer(paths, runner: runner))
        #expect(await copy(.thisMac, "") == .ok)
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
        #expect(runner.calls.isEmpty)
        _ = await copy(.sample(id: "attic", name: "Attic"), "192.168.1.20")
        #expect(runner.calls.count == 1)
        #expect(runner.calls.first.flatMap { sshTarget($0.argv) } == "alex@192.168.1.20")
    }

    @MainActor
    @Test func thisMacsOlderScriptIsUpdatedThroughTheTracker() async throws {
        let (paths, home) = try Self.pathsWithScript(version: "0.1.0")
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let local = Self.installer(paths, runner: runner)
        let rounds = Rounds([[.checked(Self.last(.ready(signIns: true), version: "0.1.0"))]])
        let r = refresher([.thisMac], rounds: rounds, installer: local,
                          copyScript: MenuRefresher.copier(installer: HostInstaller(runner: runner, paths: paths), local: local))
        await r.refresh()
        await r.copiesEnded()
        #expect(Self.text(home.appendingPathComponent("macmosh-host")) == HostScript.source)
        #expect(runner.calls.isEmpty)
    }
}
