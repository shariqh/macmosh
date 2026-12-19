import Foundation
import MacMoshKit
import Testing

extension HostScriptTests {
    @Suite struct RemoteStringTests {
        /// Review Focus item 1: a folder and a startup command full of characters the shell treats
        /// as special reach the workhorse exactly as typed. The remote string is run with
        /// `/bin/sh -c`, as sshd runs it, against the real script.
        @Test func remoteStringSurvivesTheRemoteShell() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            try h.installScriptInHome()
            let odd = h.home.appendingPathComponent("My \"Proj\" $HOME it's é")
            try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
            _ = h.run(["start"])
            let args = HostCommands.newDeskArguments(name: DeskName("odd")!, folder: odd.path, reopen: false, keep: false,
                                                     permanent: true, command: "echo \"$((6*7))\" > out.txt")
            let remote = SSHInvocation.hostCommand(args)[0]
            #expect(h.shell(remote).exitCode == 0)            // /bin/sh -c <remote>, as sshd's shell would run it
            let path = h.tmux(["display-message", "-p", "-t", "=odd:", "#{session_path}"]).stdout
                .trimmingCharacters(in: .newlines)
            #expect(path == odd.path)
            try waitFor(seconds: 5) { FileManager.default.fileExists(atPath: odd.appendingPathComponent("out.txt").path) }
            #expect(try String(contentsOf: odd.appendingPathComponent("out.txt"), encoding: .utf8) == "42\n")
        }

        /// Issue #148: a folder and a startup command with a backslash before a single quote and at the end reach
        /// the remote Mac byte for byte, whichever of these login shells reads the remote string. ssh hands it to
        /// the login shell with `-c` (man sshd, quoted in HostInstaller.swift); here `/bin/sh -c` starts that shell
        /// the same way, with its startup files pointed at the test's own home. fish is not in this list because it
        /// may not be installed (unverified for a stock Mac), so it is covered only by ShellQuoteTests: no
        /// single-quoted part of the string holds a backslash.
        @Test(arguments: ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/csh"])
        func backslashesSurviveEveryLoginShell(shell: String) throws {
            try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not on this Mac")
            let h = try HostHarness(); defer { h.cleanUp() }
            try h.installScriptInHome()
            let folder = h.home.appendingPathComponent(#"back\slash it's\"#)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            _ = h.run(["start"])
            let command = #"printf '%s\n' 'a\' "it's" \\"#
            let args = HostCommands.newDeskArguments(name: DeskName("odd")!, folder: folder.path, reopen: false,
                                                     keep: false, permanent: true, command: command)
            let remote = SSHInvocation.hostCommand(args)[0]
            let r = h.shell(#"exec env ZDOTDIR="$HOME" BASH_ENV= ENV= "# + shell + " -c " + ShellQuote.posix(remote))
            #expect(r.exitCode == 0, "\(shell): \(r.stderr)")
            let desks = (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
            #expect(desks.hasPrefix("odd\t") && desks.hasSuffix("\t\(folder.path)\t\(command)\n"), "\(shell): \(desks)")
            let path = h.tmux(["display-message", "-p", "-t", "=odd:", "#{session_path}"]).stdout
                .trimmingCharacters(in: .newlines)
            #expect(path == folder.path, "\(shell)")
        }
    }
}
