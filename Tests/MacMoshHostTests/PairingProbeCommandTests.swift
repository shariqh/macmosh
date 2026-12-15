import Foundation
@testable import MacMoshKit
import Testing

/// `/bin/csh` and `/bin/tcsh` read `if` and command substitution in their own way, so they are here with the
/// POSIX shells.
private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh", "/bin/tcsh"]

extension HostScriptTests {
    /// Runs pairing's key-works check, exactly as the app sends it, under each login shell a remote machine might
    /// have, the way sshd runs a command: the shell with `-c` (issue #225). Stand-in `uname`, `scutil` and
    /// `hostname` come first on `PATH`, in a temporary folder that is also `HOME`. It reaches no remote machine.
    @Suite struct PairingProbeCommandTests {
        private struct Machine {
            let folder: URL
            var bin: URL { folder.appendingPathComponent("bin") }

            /// `uname -s` prints `kind`. `scutil --get ComputerName` prints `computerName`, or fails as an unset
            /// name does when that is nil. `hostname` prints `hostname`.
            init(kind: String, computerName: String?, hostname: String) throws {
                let hex = String(format: "%08x", UInt32.random(in: .min ... .max))
                folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-probe-test-\(hex)")
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                try stub("uname", #"[ "$1" = -s ] || exit 2; echo "# + kind)
                let scutil = computerName.map { "echo '\($0)'" } ?? "echo 'ComputerName: not set' >&2; exit 1"
                try stub("scutil", #"[ "$1" = --get ] && [ "$2" = ComputerName ] || exit 2; "# + scutil)
                try stub("hostname", "echo '\(hostname)'")
            }

            private func stub(_ name: String, _ body: String) throws {
                let url = bin.appendingPathComponent(name)
                try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: folder) }

            /// Every variable that points a shell at startup files or at a home is set to this folder or emptied;
            /// `ProcessRunner` merges these into the test's own environment.
            var environment: [String: String] {
                ["HOME": folder.path, "ZDOTDIR": folder.path, "BASH_ENV": "", "ENV": "",
                 "PATH": "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin"]
            }

            func run(_ shell: String) async throws -> CommandResult {
                try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")
                return await ProcessRunner().run(shell, ["-c", Pairing.probeCommand], environment: environment,
                                                 stdin: nil, timeout: .seconds(60))
            }
        }

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): exit \(r.exitCode), stdout \(r.stdout.debugDescription), stderr \(r.stderr.debugDescription), timedOut \(r.timedOut)"
        }

        @Test(arguments: shells)
        func aMacAnswersItsKindThenItsComputerName(shell: String) async throws {
            let machine = try Machine(kind: "Darwin", computerName: "Spare MacBook Pro", hostname: "spare.example.com")
            defer { machine.cleanUp() }
            let r = try await machine.run(shell)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(r.stdout == "Darwin\nSpare MacBook Pro\n", Self.describe(shell, r))
            #expect(Pairing.system(from: r.stdout) == MachineSystem.darwin, Self.describe(shell, r))
            #expect(Pairing.computerName(from: r.stdout) == "Spare MacBook Pro", Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aFailingScutilFailsTheCheckOnAMac(shell: String) async throws {
            let machine = try Machine(kind: "Darwin", computerName: nil, hostname: "spare.example.com")
            defer { machine.cleanUp() }
            let r = try await machine.run(shell)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aLinuxServerAnswersItsKindThenItsHostname(shell: String) async throws {
            // scutil fails here, so a probe that ran it on Linux would fail the check.
            let machine = try Machine(kind: "Linux", computerName: nil, hostname: "Shed")
            defer { machine.cleanUp() }
            let r = try await machine.run(shell)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(r.stdout == "Linux\nShed\n", Self.describe(shell, r))
            #expect(Pairing.system(from: r.stdout) == MachineSystem.linux, Self.describe(shell, r))
            #expect(Pairing.computerName(from: r.stdout) == "Shed", Self.describe(shell, r))
        }
    }
}
