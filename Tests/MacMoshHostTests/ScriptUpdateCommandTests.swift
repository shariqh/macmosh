import Foundation
import MacMoshKit
import Testing

private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"]

extension HostScriptTests {
    /// Runs the automatic copy's remote command, exactly as the app builds it, under each login shell a remote Mac
    /// might have, in a temporary folder that is `HOME` (issue #253). It reaches no remote Mac and starts no tmux.
    @Suite struct ScriptUpdateCommandTests {
        private static let token = "0123456789abcdef"
        private static let oldScript = "#!/bin/sh\necho old 0.13.1\n"

        /// A temporary home with `.macmosh/macmosh-host` holding a stand-in old script.
        private struct Home {
            let folder: URL
            var macmosh: URL { folder.appendingPathComponent(".macmosh") }
            var script: URL { macmosh.appendingPathComponent("macmosh-host") }
            var previous: URL { macmosh.appendingPathComponent("macmosh-host.previous") }

            init() throws {
                let hex = String(format: "%08x", UInt32.random(in: .min ... .max))
                folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-update-test-\(hex)")
                try FileManager.default.createDirectory(at: macmosh, withIntermediateDirectories: true)
                try Data(ScriptUpdateCommandTests.oldScript.utf8).write(to: script)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: folder) }

            /// The names in `.macmosh` that are one call's temporary file.
            func leftovers() throws -> [String] {
                try FileManager.default.contentsOfDirectory(atPath: macmosh.path).filter { $0.hasPrefix("macmosh-host.new-") }
            }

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
                let command = HostInstaller.updateCommand(token: ScriptUpdateCommandTests.token,
                                                          byteCount: HostScript.source.utf8.count)
                return await ProcessRunner().run(shell, ["-c", command], environment: environment, stdin: input,
                                                 timeout: .seconds(60))
            }
        }

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): stdout \(r.stdout), stderr \(r.stderr), timedOut \(r.timedOut)"
        }

        @Test(arguments: shells)
        func theWholeScriptReplacesTheOldOne(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Data(HostScript.source.utf8))
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect((try? home.bytes(home.script)) == Data(HostScript.source.utf8), Self.describe(shell, r))
            #expect((try? home.mode(home.script)) == 0o755, Self.describe(shell, r))
            #expect((try? home.bytes(home.previous)) == Data(Self.oldScript.utf8), Self.describe(shell, r))
            #expect((try? home.leftovers()) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aCutOffScriptIsNeverPutInPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let r = try await home.run(shell, input: Data(HostScript.source.utf8.prefix(50_000)))
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect((try? home.bytes(home.script)) == Data(Self.oldScript.utf8), Self.describe(shell, r))
            #expect((try? home.mode(home.script)) == 0o755, Self.describe(shell, r))
            #expect((try? home.leftovers()) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aRetryAfterAFailedTryWorks(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            // The second run finds `.previous` already linked to the same file as `macmosh-host`; no page states what
            // macOS `ln -f` does then, and this test keeps it true.
            let first = try await home.run(shell, input: Data(HostScript.source.utf8.prefix(50_000)))
            #expect(!first.timedOut && first.exitCode != 0, Self.describe(shell, first))
            let second = try await home.run(shell, input: Data(HostScript.source.utf8))
            #expect(!second.timedOut && second.exitCode == 0, Self.describe(shell, second))
            #expect((try? home.bytes(home.script)) == Data(HostScript.source.utf8), Self.describe(shell, second))
            #expect((try? home.bytes(home.previous)) == Data(Self.oldScript.utf8), Self.describe(shell, second))
            #expect((try? home.leftovers()) == [], Self.describe(shell, second))
        }
    }
}
