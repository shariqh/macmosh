import Foundation
import MacMoshKit
import Testing

private let shells = ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"]

extension HostScriptTests {
    /// Runs the two copy commands of the tools fix (issue #261), exactly as the app builds them, for tmux and for
    /// mosh-server, under each login shell a remote Mac might have, in a temporary folder that is `HOME`. A small shell
    /// script stands in for each program. It reaches no remote Mac and starts no tmux or mosh.
    @Suite struct ToolCopyCommandTests {
        private static let token = "0123456789abcdef"

        /// One program the fix copies, with the stand-ins that play it.
        struct Tool: Sendable, CustomTestStringConvertible {
            /// Its file name in `~/.macmosh/tools/bin`.
            let program: String
            /// Its licence file's first word, `<licence>-LICENSES.tar.gz`.
            let licence: String
            let version: String
            /// What the stand-in prints for the right version, and for another.
            let line: String
            let otherLine: String
            var testDescription: String { program }

            var goodProgram: String { "#!/bin/sh\necho '\(line)'\n" }
            var wrongVersionProgram: String { "#!/bin/sh\necho '\(otherLine)'\n" }
            /// Cut off by a few bytes, it still prints the right line, so only the size check can refuse it.
            var paddedProgram: String { "#!/bin/sh\necho '\(line)'\n# padding\n" }
            var oldProgram: String { "#!/bin/sh\necho '\(otherLine)'\n# old\n" }

            func command(byteCount: Int, asNext: Bool = false) -> String {
                Checklist.toolCopyCommand(name: program, token: ToolCopyCommandTests.token, byteCount: byteCount,
                                          versionTest: Checklist.versionTest(program: program, version: version),
                                          asNext: asNext)
            }

            func licenceCommand(byteCount: Int) -> String {
                Checklist.licenceCopyCommand(name: licence, token: ToolCopyCommandTests.token, byteCount: byteCount)
            }
        }

        static let tmux = Tool(program: "tmux", licence: "tmux", version: "3.8a", line: "tmux 3.8a", otherLine: "tmux 3.7")
        /// mosh prints "mosh-server (" PACKAGE_STRING ") [build " BUILD_VERSION "]" (design #261, step 1).
        static let moshServer = Tool(program: "mosh-server", licence: "mosh", version: "1.4.0",
                                     line: "mosh-server (mosh 1.4.0) [build mosh-1.4.0]",
                                     otherLine: "mosh-server (mosh 1.3.2) [build mosh-1.3.2]")
        static let tools = [tmux, moshServer]

        /// What a program macOS refuses is expected to look like from here: nothing on standard output, a non-zero
        /// exit (unverified; the tools probe and the sitting check it).
        private static let failingProgram = "#!/bin/sh\necho 'it did not start' >&2\nexit 1\n"
        private static let licences = Data((0..<300).map { UInt8($0 % 256) })
        private static let oldLicences = Data("old licences".utf8)

        /// A temporary home, with nothing in it unless a test puts something there.
        private struct Home {
            let folder: URL
            var bin: URL { folder.appendingPathComponent(".macmosh/tools/bin") }
            var licenses: URL { folder.appendingPathComponent(".macmosh/tools/licenses") }
            func program(_ tool: Tool) -> URL { bin.appendingPathComponent(tool.program) }
            func licenceFile(_ tool: Tool) -> URL { licenses.appendingPathComponent("\(tool.licence)-LICENSES.tar.gz") }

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

        private static func describe(_ shell: String, _ r: CommandResult) -> Comment {
            "\(shell): stdout \(r.stdout), stderr \(r.stderr), timedOut \(r.timedOut)"
        }

        /// Design #261, step 3, word for word.
        @Test func theCommandsAreTheDesignedOnes() {
            // tmux straight into place also removes an older tmux waiting at tmux.next, which start would move over it.
            #expect(Self.tmux.command(byteCount: 1_877_800) == "mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && wc -c < ~/.macmosh/tools/bin/tmux.new-0123456789abcdef | grep -qx ' *1877800' && chmod 755 ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && ~/.macmosh/tools/bin/tmux.new-0123456789abcdef -V | grep -qx 'tmux 3.8a' && mv ~/.macmosh/tools/bin/tmux.new-0123456789abcdef ~/.macmosh/tools/bin/tmux && rm -f ~/.macmosh/tools/bin/tmux.next || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-0123456789abcdef; exit 1'")
            #expect(Self.tmux.licenceCommand(byteCount: 5_923) == "mkdir -p ~/.macmosh/tools/licenses && cat > ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef && wc -c < ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef | grep -qx ' *5923' && chmod 644 ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef && mv ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz || /bin/sh -c 'rm -f ~/.macmosh/tools/licenses/tmux-LICENSES.tar.gz.new-0123456789abcdef; exit 1'")
            #expect(Self.moshServer.command(byteCount: 1_234_567) == "mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef && wc -c < ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef | grep -qx ' *1234567' && chmod 755 ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef && ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef --version | grep -q '(mosh 1.4.0)' && mv ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef ~/.macmosh/tools/bin/mosh-server || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/mosh-server.new-0123456789abcdef; exit 1'")
            // A newer tmux, where MacMosh's is in place, waits at tmux.next (design #261, "Later: new pins"); its
            // temporary file keeps the name uninstall removes.
            #expect(Self.tmux.command(byteCount: 1_877_800, asNext: true) == "mkdir -p ~/.macmosh/tools/bin && cat > ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && wc -c < ~/.macmosh/tools/bin/tmux.new-0123456789abcdef | grep -qx ' *1877800' && chmod 755 ~/.macmosh/tools/bin/tmux.new-0123456789abcdef && ~/.macmosh/tools/bin/tmux.new-0123456789abcdef -V | grep -qx 'tmux 3.8a' && mv ~/.macmosh/tools/bin/tmux.new-0123456789abcdef ~/.macmosh/tools/bin/tmux.next || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-0123456789abcdef; exit 1'")
            #expect(Self.moshServer.licenceCommand(byteCount: 45_678) == "mkdir -p ~/.macmosh/tools/licenses && cat > ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz.new-0123456789abcdef && wc -c < ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz.new-0123456789abcdef | grep -qx ' *45678' && chmod 644 ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz.new-0123456789abcdef && mv ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz.new-0123456789abcdef ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz || /bin/sh -c 'rm -f ~/.macmosh/tools/licenses/mosh-LICENSES.tar.gz.new-0123456789abcdef; exit 1'")
        }

        @Test(arguments: shells, tools)
        func aWholeProgramThatRunsGoesIntoPlace(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let program = Data(tool.goodProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == program, Self.describe(shell, r))
            #expect(home.mode(home.program(tool)) == 0o755, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        /// A later release's mosh-server replaces the one in place by the copy's `mv` (design #261, "Later: new pins").
        @Test(arguments: shells)
        func aNewerMoshServerReplacesTheOneInPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let tool = Self.moshServer
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(tool.goodProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == program, Self.describe(shell, r))
            #expect(home.mode(home.program(tool)) == 0o755, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        /// A later release's tmux goes to `tmux.next` and never over the tmux in place, which may run the desk server
        /// (design #261, "Later: new pins").
        @Test(arguments: shells)
        func aNewerTmuxWaitsBesideTheOneInPlace(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let tool = Self.tmux
            let next = home.bin.appendingPathComponent("tmux.next")
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(tool.goodProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count, asNext: true), input: program)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.bytes(next) == program, Self.describe(shell, r))
            #expect(home.mode(next) == 0o755, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        /// tmux straight into place removes an older tmux waiting at `tmux.next`, so the next `start` cannot move it over
        /// the new one.
        @Test(arguments: shells)
        func aDirectTmuxCopyRemovesAnOlderWaitingOne(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let tool = Self.tmux
            let next = home.bin.appendingPathComponent("tmux.next")
            try home.put(Data(tool.oldProgram.utf8), at: next, mode: 0o755)
            let program = Data(tool.goodProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == program, Self.describe(shell, r))
            #expect(home.bytes(next) == nil, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        /// A direct copy that fails changes nothing, the waiting tmux included.
        @Test(arguments: shells)
        func aDirectTmuxCopyThatFailsLeavesTheWaitingOne(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let tool = Self.tmux
            let next = home.bin.appendingPathComponent("tmux.next")
            try home.put(Data(tool.oldProgram.utf8), at: next, mode: 0o755)
            let program = Data(tool.wrongVersionProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == nil, Self.describe(shell, r))
            #expect(home.bytes(next) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells)
        func aNewerTmuxThatPrintsAnotherVersionNeitherWaitsNorReplaces(shell: String) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let tool = Self.tmux
            let next = home.bin.appendingPathComponent("tmux.next")
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(tool.wrongVersionProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count, asNext: true), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.bytes(next) == nil, Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells, tools)
        func aCutOffProgramIsNeverPutInPlace(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(tool.paddedProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program.prefix(program.count - 3))
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells, tools)
        func aProgramThatPrintsAnotherVersionIsRemoved(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(tool.wrongVersionProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells, tools)
        func aProgramThatFailsIsRemovedAndItsMessageComesBack(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Data(tool.oldProgram.utf8), at: home.program(tool), mode: 0o755)
            let program = Data(Self.failingProgram.utf8)
            let r = try await home.run(shell, tool.command(byteCount: program.count), input: program)
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(r.stderr.contains("it did not start"), Self.describe(shell, r))
            #expect(home.bytes(home.program(tool)) == Data(tool.oldProgram.utf8), Self.describe(shell, r))
            #expect(home.leftovers(in: home.bin) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells, tools)
        func theWholeLicenceFileGoesIntoPlace(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            let r = try await home.run(shell, tool.licenceCommand(byteCount: Self.licences.count), input: Self.licences)
            #expect(!r.timedOut && r.exitCode == 0, Self.describe(shell, r))
            #expect(home.bytes(home.licenceFile(tool)) == Self.licences, Self.describe(shell, r))
            #expect(home.mode(home.licenceFile(tool)) == 0o644, Self.describe(shell, r))
            #expect(home.leftovers(in: home.licenses) == [], Self.describe(shell, r))
        }

        @Test(arguments: shells, tools)
        func aCutOffLicenceFileIsNeverPutInPlace(shell: String, tool: Tool) async throws {
            let home = try Home(); defer { home.cleanUp() }
            try home.put(Self.oldLicences, at: home.licenceFile(tool), mode: 0o644)
            let r = try await home.run(shell, tool.licenceCommand(byteCount: Self.licences.count),
                                       input: Self.licences.prefix(100))
            #expect(!r.timedOut && r.exitCode != 0, Self.describe(shell, r))
            #expect(home.bytes(home.licenceFile(tool)) == Self.oldLicences, Self.describe(shell, r))
            #expect(home.leftovers(in: home.licenses) == [], Self.describe(shell, r))
        }
    }
}
