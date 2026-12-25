import Foundation
@testable import MacMoshKit
import Testing

/// `/bin/csh` is left out: `NAME=value command` is sh syntax, which csh does not read.
private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash"]

extension HostScriptTests {
    /// Runs the `--server` command of a Mosh connection under each login shell a remote Mac might have, as ssh hands it
    /// over, with `-c` (issue #261). Its last word is swapped for a stand-in, so no mosh-server starts. The home's name
    /// holds a space, so the test shows `$HOME` stays one word.
    @Suite struct ServerPathTests {
        /// A temporary home, `macmosh-server-path-<hex>/Home Folder`, with nothing in it unless a test puts something
        /// there.
        private struct Home {
            let parent: URL
            var folder: URL { parent.appendingPathComponent("Home Folder") }
            var bin: URL { folder.appendingPathComponent(".macmosh/tools/bin") }

            init() throws {
                let hex = String(format: "%08x", UInt32.random(in: .min ... .max))
                parent = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-server-path-\(hex)")
                try FileManager.default.createDirectory(at: parent.appendingPathComponent("Home Folder"),
                                                        withIntermediateDirectories: true)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: parent) }

            /// As in `ToolCopyCommandTests`: every variable that points a shell at startup files or at a home is set to
            /// this folder or emptied.
            var environment: [String: String] {
                ["HOME": folder.path, "ZDOTDIR": folder.path, "BASH_ENV": "", "ENV": "",
                 "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            }

            /// `echo ~` first, which must print this folder; only then the command.
            func run(_ shell: String, _ command: String) async throws -> CommandResult {
                try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")
                let home = await ProcessRunner().run(shell, ["-c", "echo ~"], environment: environment, stdin: nil,
                                                     timeout: .seconds(60))
                let printed = home.stdout.trimmingCharacters(in: .newlines)
                try #require(printed == folder.path, "\(shell): ~ is \(printed), not \(folder.path) (stderr: \(home.stderr))")
                return await ProcessRunner().run(shell, ["-c", command], environment: environment, stdin: nil,
                                                 timeout: .seconds(60))
            }
        }

        /// The app's `--server` command with ` mosh-server`, its last word, replaced by `last`.
        private static func command(endingWith last: String) throws -> String {
            let command = ConnectPlanner.serverCommand()
            try #require(command.hasSuffix(" mosh-server"), "\(command) does not end in mosh-server")
            return String(command.dropLast(" mosh-server".count)) + " " + last
        }

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): stdout \(r.stdout), stderr \(r.stderr), timedOut \(r.timedOut)"
        }

        @Test(arguments: shells)
        func theServersPathEndsWithMacMoshsFolder(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let r = try await home.run(shell, Self.command(endingWith: "printenv PATH"))
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(r.stdout == "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:\(home.folder.path)/.macmosh/tools/bin\n",
                    Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aServerInMacMoshsFolderIsFound(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let stub = home.bin.appendingPathComponent("macmosh-server-path-stub")
            try FileManager.default.createDirectory(at: home.bin, withIntermediateDirectories: true)
            try Data("#!/bin/sh\necho \"found $MOSH_SERVER_NETWORK_TMOUT\"\n".utf8).write(to: stub)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
            let r = try await home.run(shell, Self.command(endingWith: "macmosh-server-path-stub"))
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(r.stdout == "found 604800\n", Self.describe(shell, r))
        }
    }
}
