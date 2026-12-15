import Foundation
import MacMoshKit
import Testing

private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"]

extension HostScriptTests {
    /// Runs the two copy commands of the tmux fix (issue #261), exactly as the app builds them, under each login shell
    /// a remote Mac might have, in a temporary folder that is `HOME`. A small shell script stands in for tmux. It
    /// reaches no remote Mac and starts no tmux.
    @Suite struct ToolCopyCommandTests {
        private static let token = "0123456789abcdef"
        private static let version = "tmux 3.8a"
        private static let goodProgram = "#!/bin/sh\necho 'tmux 3.8a'\n"
        private static let wrongVersionProgram = "#!/bin/sh\necho 'tmux 3.7'\n"
        /// What a program macOS refuses is expected to look like from here: nothing on standard output, a non-zero
        /// exit (unverified; the tools probe and the sitting check it).
        private static let failingProgram = "#!/bin/sh\necho 'it did not start' >&2\nexit 1\n"
        /// Cut off by a few bytes, it still prints the right line, so only the size check can refuse it.
        private static let paddedProgram = "#!/bin/sh\necho 'tmux 3.8a'\n# padding\n"
        private static let oldProgram = "#!/bin/sh\necho 'tmux 3.7'\n# old\n"
        private static let licences = Data((0..<300).map { UInt8($0 % 256) })
        private static let oldLicences = Data("old licences".utf8)

        /// A temporary home, with nothing in it unless a test puts something there.
        private struct Home {
            let folder: URL
            var bin: URL { folder.appendingPathComponent(".macmosh/tools/bin") }
            var licenses: URL { folder.appendingPathComponent(".macmosh/tools/licenses") }
            var tmux: URL { bin.appendingPathComponent("tmux") }
            var licenceFile: URL { licenses.appendingPathComponent("tmux-LICENSES.tar.gz") }

            init() throws {
                let hex = String(format: "%08x", UInt32.random(in: .min ... .max))
                folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-tool-copy-test-\(hex)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: folder) }

            func put(_ data: Data, at url: URL, mode: Int) throws {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
                try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
            }

            /// The names in `folder` that are one call's temporary file.
            func leftovers(in folder: URL) -> [String] {
                ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.contains(".new-") }
            }

            func bytes(_ url: URL) -> Data? { try? Data(contentsOf: url) }

            func mode(_ url: URL) -> Int {
                ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int) ?? -1
            }

            /// As in `ScriptUpdateCommandTests`: every variable that points a shell at startup files or at a home is set
            /// to this folder or emptied.
            var environment: [String: String] {
                ["HOME": folder.path, "ZDOTDIR": folder.path, "BASH_ENV": "", "ENV": "",
                 "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            }

            /// `echo ~` first, which must print this folder; only then the command, with `input` on standard input.
            func run(_ shell: String, _ command: String, input: Data) async throws -> CommandResult {
                try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")
                let home = await ProcessRunner().run(shell, ["-c", "echo ~"], environment: environment, stdin: nil,
                                                     timeout: .seconds(60))
                let printed = home.stdout.trimmingCharacters(in: .newlines)
                try #require(printed == folder.path, "\(shell): ~ is \(printed), not \(folder.path) (stderr: \(home.stderr))")
                return await ProcessRunner().run(shell, ["-c", command], environment: environment, stdin: input,
                                                 timeout: .seconds(60))
            }
        }

        private static func tmuxCommand(byteCount: Int) -> String {
            Checklist.toolCopyCommand(token: token, byteCount: byteCount, version: version)
        }

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): stdout \(r.stdout), stderr \(r.stderr), timedOut \(r.timedOut)"
        }

        @Test func theCommandsAreTheDesignedOnes() {
            #expect(Self.tmuxCommand(byteCount: 1_877_800) == "mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && wc -c < ~/.macmosh/tools/bin/tmux.new-0123456789abcdef | grep -qx ' *1877800' && chmod 755 ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && ~/.macmosh/tools/bin/tmux.new-0123456789abcdef -V | grep -qx 'tmux 3.8a' && mv ~/.macmosh/tools/bin/tmux.new-0123456789abcdef ~/.macmosh/tools/bin/tmux || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-0123456789abcdef; exit 1'")
            #expect(Checklist.licenceCopyCommand(token: Self.token, byteCount: 5_923) == "mkdir -p ~/.macmosh/tools/licenses && cat > ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef && wc -c < ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef | grep -qx ' *5923' && chmod 644 ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef && mv ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz || /bin/sh -c 'rm -f ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef; exit 1'")
        }

        @Test(arguments: shells)
        func aWholeProgramThatRunsGoesIntoPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let program = Data(Self.goodProgram.utf8)
            let r = try await home.run(shell, Self.tmuxCommand(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.tmux) == program, Self.describe(shell, r))
            #expect(home.mode(home.tmux) == 0o755, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aCutOffProgramIsNeverPutInPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(Self.oldProgram.utf8), at: home.tmux, mode: 0o755)
            let program = Data(Self.paddedProgram.utf8)
            let r = try await home.run(shell, Self.tmuxCommand(byteCount: program.count), input: program.prefix(program.count - 3))
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.tmux) == Data(Self.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aProgramThatPrintsAnotherVersionIsRemoved(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(Self.oldProgram.utf8), at: home.tmux, mode: 0o755)
            let program = Data(Self.wrongVersionProgram.utf8)
            let r = try await home.run(shell, Self.tmuxCommand(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.tmux) == Data(Self.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aProgramThatFailsIsRemovedAndItsMessageComesBack(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(Self.oldProgram.utf8), at: home.tmux, mode: 0o755)
            let program = Data(Self.failingProgram.utf8)
            let r = try await home.run(shell, Self.tmuxCommand(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(r.stderr.contains("it did not start"), Self.describe(shell, r))
            #expect(home.bytes(home.tmux) == Data(Self.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func theWholeLicenceFileGoesIntoPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let command = Checklist.licenceCopyCommand(token: Self.token, byteCount: Self.licences.count)
            let r = try await home.run(shell, command, input: Self.licences)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.licenceFile) == Self.licences, Self.describe(shell, r))
            #expect(home.mode(home.licenceFile) == 0o644, Self.describe(shell, r))
            #expect(home.leftovers(in: home.licenses) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aCutOffLicenceFileIsNeverPutInPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Self.oldLicences, at: home.licenceFile, mode: 0o644)
            let command = Checklist.licenceCopyCommand(token: Self.token, byteCount: Self.licences.count)
            let r = try await home.run(shell, command, input: Self.licences.prefix(100))
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.licenceFile) == Self.oldLicences, Self.describe(shell, r))
            #expect(home.leftovers(in: home.licenses) == [], Self.describe(shell, r))
        }
    }
}
