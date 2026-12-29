import Foundation
import Testing
@testable import MacMoshKit

@Suite struct HostInstallerTests {
    @Test(arguments: [(nil, "0.1.0", HostInstaller.Decision.install), ("0.1.0", "0.1.0", .keep),
                      ("0.0.9", "0.1.0", .replace), ("0.2.0", "0.1.0", .tooNew), ("0.9.0", "0.10.0", .replace)])
    func decidesByVersion(installed: String?, builtIn: String, expected: HostInstaller.Decision) {
        #expect(HostInstaller.decide(installed: installed, builtIn: builtIn) == expected)
    }

    /// The menu's gate (menu design 8.3) asks "0.8.0 or newer" with the same comparison.
    @Test(arguments: [("0.8.0", true), ("0.8.1", true), ("0.10.0", true), ("1.0", true), ("0.7.9", false),
                      ("0.7.0", false), ("", false), ("0.8", true), ("garbage", false)])
    func aVersionIsAtLeastAnotherByTheSameComparison(version: String, atLeast: Bool) {
        #expect(HostInstaller.isAtLeast(version, "0.8.0") == atLeast)
    }

    @Test func installPipesTheScriptThenLoadsTheAgent() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        try await HostInstaller(runner: runner, paths: .test).install(on: .sample(), address: "workhorse")
        #expect(runner.calls.count == 2)
        #expect(runner.calls[0].stdin == Data(HostScript.source.utf8))
        #expect(runner.calls[0].argv.last == HostInstaller.copyCommand(byteCount: HostScript.source.utf8.count))
        #expect(runner.calls[1].argv.last == "~/.macmosh/macmosh-host install-agent")
    }

    @Test func theChecklistCommandIsPinned() {
        // 117992 is an example the test passes, not read from the script;
        // theChecklistCopyChecksTheBytesItSends pins the real count (issue #254)
        #expect(HostInstaller.copyCommand(byteCount: 117992) == "mkdir -p ~/.macmosh && cat > ~/.macmosh/macmosh-host.new && wc -c < ~/.macmosh/macmosh-host.new | grep -qx ' *117992' && chmod 755 ~/.macmosh/macmosh-host.new && mv ~/.macmosh/macmosh-host.new ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f ~/.macmosh/macmosh-host.new; exit 1'")
    }

    @Test func theChecklistCopyChecksTheBytesItSends() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        try await HostInstaller(runner: runner, paths: .test).install(on: .sample(), address: "workhorse")
        let command = try #require(runner.calls.first?.argv.last)
        let stdin = try #require(runner.calls.first?.stdin)
        let parts = command.components(separatedBy: "grep -qx ' *")
        #expect(parts.count == 2, "one size check in \(command)")
        let count = parts.last.map { String($0.prefix { $0.isNumber }) }
        #expect(count == String(stdin.count))
    }

    @Test func bothCallsAreBatchSSHWithThePinnedKeyAndATimeLimit() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let w = Workhorse.sample()
        try await HostInstaller(runner: runner, paths: .test).install(on: w, address: "192.168.1.20")
        for call in runner.calls {
            #expect(call.argv.first == "ssh")
            #expect(sshTarget(call.argv) == "alex@192.168.1.20")
            #expect(call.argv.contains("BatchMode=yes"))
            #expect(call.argv.contains("StrictHostKeyChecking=yes"))
            #expect(call.argv.contains("HostKeyAlias=\(w.hostKeyAlias)"))
            #expect(call.timeout <= .seconds(60))
        }
        #expect(runner.calls[1].stdin == nil)
    }

    @Test func aFailedCopyStopsBeforeTheAgent() async {
        let runner = FakeRunner { _ in FakeRunner.failed(1, stderr: "mv: rename failed\n") }
        await #expect(throws: HostInstallerError.self) {
            try await HostInstaller(runner: runner, paths: .test).install(on: .sample(), address: "workhorse")
        }
        #expect(runner.calls.count == 1)
    }

    @Test func aFailedAgentLoadIsAnError() async {
        let runner = FakeRunner { argv in
            argv.last == "~/.macmosh/macmosh-host install-agent" ? FakeRunner.failed(5, stderr: "Bootstrap failed\n") : FakeRunner.ok()
        }
        await #expect(throws: HostInstallerError.self) {
            try await HostInstaller(runner: runner, paths: .test).install(on: .sample(), address: "workhorse")
        }
        #expect(runner.calls.count == 2)
    }

    @Test func noSSHRunsWithoutAUsableKey() async throws {
        let paths = try temporaryPaths()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.defaultIdentity.path)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        await #expect(throws: HostInstallerError.self) {
            try await HostInstaller(runner: runner, paths: paths).install(on: .sample(), address: "workhorse")
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: the automatic copy (issue #253)

    private let t = "0123456789abcdef"

    @Test func theAutomaticCommandIsPinned() {
        // 117992 is an example the test passes, not read from the script;
        // the test pins the string's form, and theAutomaticCopyIsOneCallThatKeepsTheOldScript pins the real count
        #expect(HostInstaller.updateCommand(token: t, byteCount: 117992) == "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > ~/.macmosh/macmosh-host.new-0123456789abcdef && wc -c < ~/.macmosh/macmosh-host.new-0123456789abcdef | grep -qx ' *117992' && chmod 755 ~/.macmosh/macmosh-host.new-0123456789abcdef && mv ~/.macmosh/macmosh-host.new-0123456789abcdef ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f ~/.macmosh/macmosh-host.new-0123456789abcdef; exit 1'")
    }

    @Test func theAutomaticCopyIsOneCallThatKeepsTheOldScript() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let token = t
        #expect(await HostInstaller(runner: runner, paths: .test, token: { token }).replaceScript(on: .sample(), address: "192.168.1.20") == .ok)
        #expect(runner.calls.count == 1)
        #expect(runner.calls[0].argv.last == HostInstaller.updateCommand(token: t, byteCount: HostScript.source.utf8.count))
        #expect(runner.calls[0].stdin == Data(HostScript.source.utf8))
        #expect(sshTarget(runner.calls[0].argv) == "alex@192.168.1.20" && runner.calls[0].argv.contains("BatchMode=yes"))
        #expect(runner.calls[0].timeout == .seconds(30))
        let forbidden = ["install-agent", "launchctl", "sudo", "tmux", "kill"]
        for argument in runner.calls[0].argv {
            for word in forbidden { #expect(!argument.contains(word), "\(word) in \(argument)") }
        }
    }

    @Test func eachCallHasItsOwnTemporaryName() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let installer = HostInstaller(runner: runner, paths: .test)
        _ = await installer.replaceScript(on: .sample(), address: "workhorse")
        _ = await installer.replaceScript(on: .sample(), address: "workhorse")
        #expect(runner.calls.count == 2)
        let commands = runner.calls.compactMap(\.argv.last)
        #expect(commands[0] != commands[1])
        var tokens: [String] = []
        for command in commands {
            let parts = command.components(separatedBy: "macmosh-host.new-")
            #expect(parts.count == 6, "the temporary name appears five times in \(command)")
            var names = Set<String>()
            for part in parts.dropFirst() {
                let name = String(part.prefix(16))
                #expect(name.count == 16 && name.allSatisfy { "0123456789abcdef".contains($0) }, "\(name) is not 16 hex characters")
                names.insert(name)
            }
            #expect(names.count == 1, "one name five times, got \(names)")
            tokens.append(contentsOf: names)
        }
        #expect(Set(tokens).count == 2)
    }

    @Test func aFailedOrSlowCopyIsAFailure() async {
        let failing = FakeRunner { _ in FakeRunner.failed(1, stderr: "ln: /Users/alex/.macmosh/macmosh-host: No such file or directory\n") }
        #expect(await HostInstaller(runner: failing, paths: .test, token: { "0123456789abcdef" }).replaceScript(on: .sample(), address: "workhorse") == .failed(exitCode: 1))
        let slow = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
        #expect(await HostInstaller(runner: slow, paths: .test, token: { "0123456789abcdef" }).replaceScript(on: .sample(), address: "workhorse") == .timedOut)
    }

    // MARK: the commands as a file the runner job also reads (issue #225)

    /// Each row of `Fixtures/host-install/commands.txt`: its name, then its command with `{N}` and `{T}` left in.
    /// Comment lines and empty lines are skipped.
    private func commandRows(_ text: String) -> [String: String] {
        var rows: [String: String] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            rows[String(parts[0])] = String(parts[1])
        }
        return rows
    }

    @Test func theContractFileHoldsTheCommandsTheAppSends() throws {
        let rows = commandRows(try fixture("host-install/commands.txt"))
        let install = try #require(rows["install"])
        let update = try #require(rows["update"])
        #expect(install.replacingOccurrences(of: "{N}", with: "117992") == HostInstaller.copyCommand(byteCount: 117992))
        #expect(update.replacingOccurrences(of: "{N}", with: "117992").replacingOccurrences(of: "{T}", with: t)
                == HostInstaller.updateCommand(token: t, byteCount: 117992))
    }

    @Test func noSSHWithoutAUsableKeyForTheCopy() async throws {
        let paths = try temporaryPaths()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.defaultIdentity.path)
        let runner = FakeRunner { _ in FakeRunner.ok() }
        #expect(await HostInstaller(runner: runner, paths: paths).replaceScript(on: .sample(), address: "workhorse") == .noKey)
        #expect(runner.calls.isEmpty)
    }
}
