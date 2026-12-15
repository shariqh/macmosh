import Foundation
import MacMoshKit
import Testing

private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"]

extension HostScriptTests {
    /// Runs the checklist's copy command, exactly as the app builds it, under each login shell a remote Mac might
    /// have, in a temporary folder that is `HOME` (issue #254). It reaches no remote Mac and starts no tmux.
    @Suite struct ScriptInstallCommandTests {
        private static let oldScript = "#!/bin/sh\necho old 0.13.1\n"

        /// A temporary home, with no `.macmosh` folder, or with `.macmosh/macmosh-host` holding a stand-in old script.
        private struct Home {
            let folder: URL
            var macmosh: URL { folder.appendingPathComponent(".macmosh") }
            var script: URL { macmosh.appendingPathComponent("macmosh-host") }
            var temporary: URL { macmosh.appendingPathComponent("macmosh-host.new") }

            init(withOldScript: Bool) throws {
                let hex = String(format: "%08x", UInt32.random(in: .min ... .max))
                folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-install-test-\(hex)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                guard withOldScript else { return }
                try FileManager.default.createDirectory(at: macmosh, withIntermediateDirectories: true)
                try Data(ScriptInstallCommandTests.oldScript.utf8).write(to: script)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: folder) }

            func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

            func bytes(_ url: URL) throws -> Data { try Data(contentsOf: url) }

            func mode(_ url: URL) throws -> Int {
                (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? -1
            }

            /// Every variable that points a shell at startup files or at a home is set to this folder or emptied;
            /// `ProcessRunner` merges these into the test's own environment.
            var environment: [String: String] {
                ["HOME": folder.path, "ZDOTDIR": folder.path, "BASH_ENV": "", "ENV": "",
                 "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            }

            /// `echo ~` first, which must print this folder; only then the command, with `input` on standard input.
            func run(_ shell: String, input: Data) async throws -> CommandResult {
                try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")
                let home = await ProcessRunner().run(shell, ["-c", "echo ~"], environment: environment, stdin: nil,
                                                     timeout: .seconds(60))
                let printed = home.stdout.trimmingCharacters(in: .newlines)
                try #require(printed == folder.path, "\(shell): ~ is \(printed), not \(folder.path) (stderr: \(home.stderr))")
                let command = HostInstaller.copyCommand(byteCount: HostScript.source.utf8.count)
                return await ProcessRunner().run(shell, ["-c", command], environment: environment, stdin: input,
                                                 timeout: .seconds(60))
            }
        }

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): stdout \(r.stdout), stderr \(r.stderr), timedOut \(r.timedOut)"
        }

        private static let whole = Data(HostScript.source.utf8)
        private static let cutOff = Data(HostScript.source.utf8.prefix(50_000))

        @Test(arguments: shells)
        func theWholeScriptIsInstalledOnAMacWithNone(shell: String) async throws {
            let home = try Home(withOldScript: false); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Self.whole)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect((try? home.bytes(home.script)) == Self.whole, Self.describe(shell, r))
            #expect((try? home.mode(home.script)) == 0o755, Self.describe(shell, r))
            #expect(!home.exists(home.temporary), Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func theWholeScriptReplacesTheOldOne(shell: String) async throws {
            let home = try Home(withOldScript: true); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Self.whole)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect((try? home.bytes(home.script)) == Self.whole, Self.describe(shell, r))
            #expect((try? home.mode(home.script)) == 0o755, Self.describe(shell, r))
            #expect(!home.exists(home.temporary), Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aCutOffScriptLeavesTheOldOneAlone(shell: String) async throws {
            let home = try Home(withOldScript: true); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Self.cutOff)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect((try? home.bytes(home.script)) == Data(Self.oldScript.utf8), Self.describe(shell, r))
            #expect((try? home.mode(home.script)) == 0o755, Self.describe(shell, r))
            #expect(!home.exists(home.temporary), Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aCutOffScriptIsNeverInstalledOnAMacWithNone(shell: String) async throws {
            let home = try Home(withOldScript: false); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Self.cutOff)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(!home.exists(home.script), Self.describe(shell, r))
            #expect(!home.exists(home.temporary), Self.describe(shell, r))
        }
    }
}
