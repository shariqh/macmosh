import Foundation
import Testing
@testable import MacMoshKit

/// The script and its login agent on the Mac you sit at (#136, Task 7a). Every file goes into the folder
/// `temporaryPaths()` makes; nothing reaches the real `~/.macmosh`, and the agent's call goes only to a `FakeRunner`.
@Suite struct LocalInstallerTests {
    static let token = "0123456789abcdef"

    /// An installer over `paths` whose look never finds a real tmux; `writeFile` replaces the real write.
    private func installer(_ paths: Paths, runner: FakeRunner = FakeRunner { _ in FakeRunner.ok() },
                           writeFile: (@Sendable (Data, URL) throws -> Void)? = nil) -> LocalInstaller {
        let look = LocalLook(scriptExists: LocalLook.standard.scriptExists, tmuxPath: { _ in nil })
        if let writeFile {
            return LocalInstaller(paths: paths, runner: runner, look: look, token: { Self.token }, writeFile: writeFile)
        }
        return LocalInstaller(paths: paths, runner: runner, look: look, token: { Self.token })
    }

    private func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    /// `hostHome` made, with `text` as its script.
    private func installScript(_ text: String, in paths: Paths) throws {
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: try #require(LocalInvocation.scriptFile(paths)))
    }

    private func report(agentInstalled: Bool) -> CheckResult {
        var s = HostStatus()
        s.agentInstalled = agentInstalled
        s.serverUp = true
        s.consoleUser = "alex"
        return .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"), status: s)
    }

    // MARK: the step

    @Test func theStepFollowsTheDesign() {
        #expect(LocalInstaller.step(scriptExists: false, tmuxFound: false, last: nil) == .waitForTmux)
        #expect(LocalInstaller.step(scriptExists: false, tmuxFound: true, last: nil) == .firstInstall)
        #expect(LocalInstaller.step(scriptExists: false, tmuxFound: true, last: report(agentInstalled: false))
                == .firstInstall)
        #expect(LocalInstaller.step(scriptExists: true, tmuxFound: true, last: report(agentInstalled: false))
                == .installAgent)
        #expect(LocalInstaller.step(scriptExists: true, tmuxFound: false, last: report(agentInstalled: false))
                == .installAgent)
        #expect(LocalInstaller.step(scriptExists: true, tmuxFound: true, last: report(agentInstalled: true)) == .nothing)
        #expect(LocalInstaller.step(scriptExists: true, tmuxFound: true,
                                    last: .sample(.notSetUp(.hostScriptOutdated), workhorse: .thisMac(user: "alex")))
                == .nothing)
        #expect(LocalInstaller.step(scriptExists: true, tmuxFound: true, last: nil) == .nothing)
    }

    // MARK: the first install

    @Test func theFirstInstallWritesTheScript() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        #expect(!FileManager.default.fileExists(atPath: home.path))
        try installer(paths).firstInstall()
        let script = home.appendingPathComponent("macmosh-host")
        #expect(try Data(contentsOf: script) == Data(HostScript.source.utf8))
        let mode = try FileManager.default.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int
        #expect(mode == 0o755)
        #expect(names(in: home) == ["macmosh-host"])
    }

    @Test func aShortWriteLeavesNothing() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let short = installer(paths, writeFile: { data, url in
            try data.prefix(10).write(to: url, options: .withoutOverwriting)
        })
        #expect(throws: LocalInstallProblem.sizeDiffers) { try short.firstInstall() }
        #expect(names(in: home) == [])
    }

    @Test func aFailedWriteLeavesNothing() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let failing = installer(paths, writeFile: { _, url in
            try Data("part".utf8).write(to: url, options: .withoutOverwriting)
            throw CocoaError(.fileWriteOutOfSpace)
        })
        do {
            try failing.firstInstall()
            Issue.record("the install went on after a failed write")
        } catch {
            guard case .couldNotWrite = error else { Issue.record("\(error)"); return }
        }
        #expect(names(in: home) == [])
    }

    @Test func aLinkInPlaceOfTheFolderIsRefused() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let elsewhere = try temporaryFolder()
        try FileManager.default.createSymbolicLink(at: home, withDestinationURL: elsewhere)
        #expect(throws: LocalInstallProblem.notAFolder) { try installer(paths).firstInstall() }
        #expect(names(in: elsewhere) == [])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: home.path) == elsewhere.path)
    }

    @Test func aFileInPlaceOfTheFolderIsRefused() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        try Data("Attic".utf8).write(to: home)
        #expect(throws: LocalInstallProblem.notAFolder) { try installer(paths).firstInstall() }
        #expect(try Data(contentsOf: home) == Data("Attic".utf8))
    }

    @Test func anotherCallsTemporaryFileIsLeftAlone() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let other = home.appendingPathComponent("macmosh-host.new-ffffffffffffffff")
        try Data("another call's".utf8).write(to: other)
        let short = installer(paths, writeFile: { data, url in
            try data.prefix(10).write(to: url, options: .withoutOverwriting)
        })
        #expect(throws: LocalInstallProblem.sizeDiffers) { try short.firstInstall() }
        #expect(names(in: home) == ["macmosh-host.new-ffffffffffffffff"])
        #expect(try Data(contentsOf: other) == Data("another call's".utf8))
    }

    /// The real write refuses a file already at this call's own name, which only another call with the same token can
    /// have made: that file stays as it is and the install stops.
    @Test func aFileAtThisCallsOwnNameIsKept() throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let same = home.appendingPathComponent("macmosh-host.new-" + Self.token)
        try Data("another call's".utf8).write(to: same)
        do {
            try installer(paths).firstInstall()
            Issue.record("the install went on over another call's file")
        } catch {
            guard case .couldNotWrite = error else { Issue.record("\(error)"); return }
        }
        #expect(names(in: home) == ["macmosh-host.new-" + Self.token])
        #expect(try Data(contentsOf: same) == Data("another call's".utf8))
    }

    @Test func withNoHostHomeNothingIsWritten() throws {
        let t = try temporaryPaths()
        let paths = Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: nil)
        #expect(throws: LocalInstallProblem.noHostHome) { try installer(paths).firstInstall() }
        #expect(!FileManager.default.fileExists(atPath: try #require(t.hostHome).path))
    }

    // MARK: the agent

    @Test func theAgentIsInstalledThroughTheLocalLine() async throws {
        let paths = try temporaryPaths()
        try installScript("#!/bin/bash\n", in: paths)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await installer(paths, runner: runner).installAgent())
        #expect(runner.calls.count == 1)
        let call = try #require(runner.calls.first)
        #expect(call.argv == LocalInvocation.argv(paths, ["install-agent"]))
        #expect(call.argv.last == "install-agent")
        #expect(call.timeout == .seconds(30))
        #expect(call.stdin == nil && call.environment == [:])

        #expect(await !installer(paths, runner: FakeRunner { _ in FakeRunner.failed(1) }).installAgent())
        let timedOut = FakeRunner { _ in CommandResult(exitCode: 0, stdout: "", stderr: "", timedOut: true) }
        #expect(await !installer(paths, runner: timedOut).installAgent())
    }

    @Test func withNoScriptTheAgentIsNotTried() async throws {
        let paths = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await !installer(paths, runner: runner).installAgent())
        #expect(runner.calls.isEmpty)
    }

    // MARK: the removal (#494)

    /// Remove MacMosh from this Mac runs the script's own `uninstall --keep-key` through the local line, with the
    /// install's 30 seconds: never `desk-remove`, never `--key`, so `~/.ssh/authorized_keys` is not touched.
    @Test func removeRunsTheScriptsUninstallWithKeepKey() async throws {
        let paths = try temporaryPaths()
        try installScript("#!/bin/bash\n", in: paths)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await installer(paths, runner: runner).uninstall())
        #expect(runner.calls.count == 1)
        let call = try #require(runner.calls.first)
        #expect(call.argv == LocalInvocation.argv(paths, ["uninstall", "--keep-key"]))
        #expect(Array(call.argv.suffix(2)) == ["uninstall", "--keep-key"])
        #expect(!call.argv.contains("desk-remove") && !call.argv.contains("--key"))
        #expect(call.timeout == .seconds(30))
        #expect(call.stdin == nil && call.environment == [:])

        #expect(await !installer(paths, runner: FakeRunner { _ in FakeRunner.failed(1) }).uninstall())
        let timedOut = FakeRunner { _ in CommandResult(exitCode: 0, stdout: "", stderr: "", timedOut: true) }
        #expect(await !installer(paths, runner: timedOut).uninstall())
    }

    @Test func withNoScriptNothingIsRemoved() async throws {
        let paths = try temporaryPaths()
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await !installer(paths, runner: runner).uninstall())
        #expect(runner.calls.isEmpty)
    }

    // MARK: the update

    @Test func theUpdateKeepsThePreviousScript() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let old = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n"
        try installScript(old, in: paths)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await installer(paths, runner: runner).update() == .ok)
        let script = home.appendingPathComponent("macmosh-host")
        #expect(try Data(contentsOf: script) == Data(HostScript.source.utf8))
        let mode = try FileManager.default.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int
        #expect(mode == 0o755)
        #expect(try Data(contentsOf: home.appendingPathComponent("macmosh-host.previous")) == Data(old.utf8))
        #expect(names(in: home) == ["macmosh-host", "macmosh-host.previous"])
        #expect(runner.calls.isEmpty)
    }

    @Test func anOlderPreviousCopyIsReplaced() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let old = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n"
        try installScript(old, in: paths)
        try Data("older still".utf8).write(to: home.appendingPathComponent("macmosh-host.previous"))
        #expect(await installer(paths).update() == .ok)
        #expect(try Data(contentsOf: home.appendingPathComponent("macmosh-host.previous")) == Data(old.utf8))
    }

    @Test func aNewerScriptWrittenSinceTheCheckIsKept() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let newer = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"99.0.0\"\n"
        try installScript(newer, in: paths)
        #expect(await installer(paths).update() == .ok)
        #expect(try Data(contentsOf: home.appendingPathComponent("macmosh-host")) == Data(newer.utf8))
        #expect(names(in: home) == ["macmosh-host"])
    }

    @Test func anUpdateWithTheScriptGoneDoesNothing() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await installer(paths, runner: runner).update() == .failed(exitCode: 1))
        #expect(names(in: home) == [])
        #expect(runner.calls.isEmpty)
    }

    @Test func aFailedUpdateWriteLeavesTheOldScript() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let old = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n"
        try installScript(old, in: paths)
        let short = installer(paths, writeFile: { data, url in
            try data.prefix(10).write(to: url, options: .withoutOverwriting)
        })
        #expect(await short.update() == .failed(exitCode: 1))
        #expect(try Data(contentsOf: home.appendingPathComponent("macmosh-host")) == Data(old.utf8))
        #expect(!names(in: home).contains { $0.hasPrefix("macmosh-host.new-") })
    }

    @Test func anUpdateThroughALinkIsRefused() async throws {
        let paths = try temporaryPaths()
        let home = try #require(paths.hostHome)
        let elsewhere = try temporaryFolder()
        let old = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n"
        try Data(old.utf8).write(to: elsewhere.appendingPathComponent("macmosh-host"))
        try FileManager.default.createSymbolicLink(at: home, withDestinationURL: elsewhere)
        #expect(await installer(paths).update() == .failed(exitCode: 1))
        #expect(names(in: elsewhere) == ["macmosh-host"])
        #expect(try Data(contentsOf: elsewhere.appendingPathComponent("macmosh-host")) == Data(old.utf8))
    }

    // MARK: where the tracker's copy goes

    /// `MenuRefresher.scriptCopier`: a remote Mac's copy goes to the remote installer, over ssh to the address given,
    /// and This Mac's to this installer, which runs nothing.
    @Test func theTrackersCopyGoesToTheRemoteOrTheLocalInstaller() async throws {
        let paths = try temporaryPaths()
        let old = "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n"
        try installScript(old, in: paths)
        let script = try #require(LocalInvocation.scriptFile(paths))
        let remoteRunner = FakeRunner { _ in FakeRunner.ok() }, localRunner = FakeRunner { _ in FakeRunner.ok() }
        let copy = MenuRefresher.scriptCopier(remote: HostInstaller(runner: remoteRunner, paths: paths, token: { Self.token }),
                                              local: installer(paths, runner: localRunner))

        _ = await copy(.sample(id: "attic", name: "Attic"), "192.168.1.20")
        #expect(remoteRunner.calls.count == 1)
        let call = try #require(remoteRunner.calls.first)
        #expect(isRemoteLine(call.argv) && call.argv.contains { $0.contains("192.168.1.20") }, "\(call.argv)")
        #expect(try Data(contentsOf: script) == Data(old.utf8))

        #expect(await copy(.thisMac(user: "alex"), "") == .ok)
        #expect(try Data(contentsOf: script) == Data(HostScript.source.utf8))
        #expect(remoteRunner.calls.count == 1)
        #expect(localRunner.calls.isEmpty)
    }

    // MARK: the version and the retry rule

    @Test func theVersionIsReadFromAnyScriptsText() {
        #expect(HostScript.version(in: "#!/bin/bash\nMACMOSH_HOST_VERSION=\"0.1.0\"\n") == "0.1.0")
        #expect(HostScript.version(in: "#!/bin/bash\n") == "" && HostScript.version(in: HostScript.source) == HostScript.version)
    }

    @Test func aRetryIsTheNextRoundThenEveryTenMinutes() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var retry = LocalSetupRetry()
        // `mayTry` is mutating, which `#expect` can't call inside its expression; each answer is taken first.
        let first = retry.mayTry(.firstInstall, now: t0)
        #expect(first)
        retry.ended(.firstInstall, ok: false, now: t0)
        let nextRound = retry.mayTry(.firstInstall, now: t0 + 30)
        #expect(nextRound)
        retry.ended(.firstInstall, ok: false, now: t0 + 30)
        let tooSoon = retry.mayTry(.firstInstall, now: t0 + 30 + 599)
        #expect(!tooSoon)
        let tenMinutes = retry.mayTry(.firstInstall, now: t0 + 30 + 600)
        #expect(tenMinutes)
    }

    @Test func aGoodRunOrAnotherStepStartsAfresh() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var retry = LocalSetupRetry()
        retry.ended(.installAgent, ok: false, now: t0)
        retry.ended(.installAgent, ok: false, now: t0 + 30)
        let tooSoon = retry.mayTry(.installAgent, now: t0 + 60)
        #expect(!tooSoon)
        retry.ended(.installAgent, ok: true, now: t0 + 60)
        let afterAGoodRun = retry.mayTry(.installAgent, now: t0 + 90)
        #expect(afterAGoodRun)

        retry.ended(.firstInstall, ok: false, now: t0)
        retry.ended(.firstInstall, ok: false, now: t0 + 30)
        let anotherStep = retry.mayTry(.installAgent, now: t0 + 60)
        #expect(anotherStep)
    }
}
