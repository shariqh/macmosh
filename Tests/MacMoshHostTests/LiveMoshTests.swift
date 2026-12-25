import Foundation
@testable import MacMoshKit
import Testing

private let environment = ProcessInfo.processInfo.environment

// In a file of its own: `swift test --filter` also matches a test's file name, so the probe's two steps each run only
// their own suite.
extension HostScriptTests {
    /// Design #261, the tools probe's steps for mosh alone (the test table's "Real files, real Macs" row). The tools probe
    /// runs it after `LiveToolDownloadTests`, whose copy of `mosh-server` in `MACMOSH_LIVE_TOOLS_HOME` it uses, and only
    /// with `MACMOSH_LIVE_TOOLS=1`. It installs mosh-client and mosh with the real `LocalTools.install` into a support
    /// folder whose name holds a space, runs `mosh --version` from there with the `PATH` the app gives mosh, replaces a
    /// running `mosh-server` with the fix's own copy command, and tries mosh to 127.0.0.1 with mosh's own `--local` under
    /// a pseudo-terminal from `/usr/bin/script`. No session key is printed. Each fact is a line that starts with
    /// `live-tools:`.
    @Suite struct LiveMoshTests {
        /// The four system folders without Homebrew's, so the script's `#!/usr/bin/env perl` finds /usr/bin/perl only.
        static let systemPath = "/usr/bin:/bin:/usr/sbin:/sbin"
        /// What the command on the server's side prints, looked for in what mosh-client draws.
        static let marker = "mosh-probe-marker"
        /// A copy of the `--server` line that the change turning on MacMosh's own mosh will ship (design #261, step 11,
        /// which adds `$HOME/.macmosh/tools/bin` for a remote Mac without Homebrew), not `ConnectPlanner`'s line of today.
        /// When `ConnectPlanner`'s own line changes, this moves to it. `MOSH_SERVER_NETWORK_TMOUT=20` instead of the
        /// app's week, so that a server whose client has gone ends soon.
        static let serverCommand =
            "MOSH_SERVER_NETWORK_TMOUT=20 PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.macmosh/tools/bin\" mosh-server"
        /// mosh's own failures before the network, by mosh.pl's lines at mosh-1.4.0: "requires Perl 5.14" (50), "Can't
        /// count colors" (314), Perl's own "Died at" from `close COLORCOUNT or die` (320; perlfunc's `die`: an empty
        /// LIST gives "Died", and " at" the script and line follow), "Cannot exec" (400, 411), "Bad MOSH" (419-433),
        /// "Did not find" (450, 458), and Perl's "Can't exec" warning when `exec {$client}` fails (465, which has no
        /// `or die`; perldiag's `Can't exec "%s": %s`); and either program's refusal of the locale. These are this
        /// Mac's files and settings, not UDP.
        static let scriptFailures = ["requires Perl 5.14", "Can't count colors", "Died at", "Cannot exec", "Can't exec",
                                     "Did not find remote IP", "Did not find mosh server startup message", "Bad MOSH",
                                     "needs a UTF-8 native locale"]
        /// What the shell under script prints once stty has set the size, just before it becomes mosh. Without it,
        /// mosh never started.
        static let starting = "mosh-probe-starting"

        /// The localhost try's verdict, which keeps "mosh never started" and "mosh stopped before the network" apart
        /// from "no UDP connection".
        static func verdict(timedOut: Bool, exitCode: Int32, text: String) -> String {
            let marker = text.contains(Self.marker)
            if timedOut { return "timed out after 45 seconds" }
            if !text.contains(starting) { return "mosh did not start: script or stty failed first (exit \(exitCode))" }
            if !marker && scriptFailures.contains(where: { text.contains($0) }) {
                return "mosh failed before the network (exit \(exitCode))"
            }
            if marker && exitCode == 0 { return "connected: the marker came back over UDP and mosh ended cleanly" }
            return marker ? "connected, then exit \(exitCode)" : "no connection (exit \(exitCode))"
        }

        private static func say(_ line: String) { LiveToolDownloadTests.say(line) }

        /// mosh-server's own line on standard error, "[mosh-server detached, pid = %d]" (mosh-server.cc, line 464).
        static func detachedPid(_ stderr: String) -> pid_t? {
            stderr.firstMatch(of: /\[mosh-server detached, pid = ([0-9]+)\]/).flatMap { pid_t($0.1) }
        }

        /// The UDP port of a "MOSH CONNECT <port> <key>" line. The key is never kept.
        static func connectPort(_ stdout: String) -> String? {
            stdout.firstMatch(of: /MOSH CONNECT ([0-9]+) [A-Za-z0-9\/+]{22}/).map { String($0.1) }
        }

        /// Output for the log: a "MOSH CONNECT" line's key hidden, control characters as "·", the last 400 characters.
        static func shown(_ text: String) -> String {
            let hidden = text.replacing(/MOSH CONNECT ([0-9]+) [A-Za-z0-9\/+]{22}/) { "MOSH CONNECT \($0.1) <key not shown>" }
            let flat = String(hidden.unicodeScalars.map { $0.properties.generalCategory == .control ? "·" : Character($0) })
            return String(flat.suffix(400))
        }

        private static func inode(_ url: URL) throws -> UInt64 {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return UInt64(info.st_ino)
        }

        /// `ps`'s command line for one process ID, or "" when there is none.
        private static func command(of pid: pid_t) async -> String {
            let r = await ProcessRunner().run("/bin/ps", ["-ww", "-o", "command=", "-p", String(pid)], environment: [:],
                                              stdin: nil, timeout: .seconds(10))
            return r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func isRunning(_ pid: pid_t) -> Bool {
            if kill(pid, 0) == 0 { return true }
            return errno == EPERM
        }

        /// SIGTERM to `pid` only when `ps`, read on the line before, still names the `mosh-server new` this test
        /// started. The server is a detached grandchild that ends by itself, so its number may since belong to another
        /// process: an older `ps` result is never enough. True when the signal was sent.
        private static func stop(_ pid: pid_t, startedAs server: URL) async -> Bool {
            let now = await command(of: pid)
            guard now.hasPrefix(server.path + " new ") else { return false }
            return kill(pid, SIGTERM) == 0
        }

        /// Looks five times a second, for up to `seconds`.
        private static func ended(_ pid: pid_t, within seconds: Int) async -> Bool {
            for _ in 0..<(seconds * 5) {
                if !isRunning(pid) { return true }
                try? await Task.sleep(for: .milliseconds(200))
            }
            return !isRunning(pid)
        }

        /// Runs everywhere: the helpers above against mosh-server's manual's own example lines (man mosh-server, mosh-1.4.0).
        @Test func theLogNeverShowsASessionKey() {
            let example = "\r\nMOSH CONNECT 60001 UAkFedSsVJs2LfMeKyQB5g\n"
            #expect(Self.connectPort(example) == "60001")
            #expect(!Self.shown(example).contains("UAkFedSsVJs2LfMeKyQB5g"))
            #expect(Self.shown(example).contains("MOSH CONNECT 60001 <key not shown>"))
            #expect(Self.shown(String(repeating: "x", count: 500)).count == 400)
            #expect(Self.detachedPid("mosh-server (mosh 1.4.0)\n\n[mosh-server detached, pid = 20443]\n") == 20443)
            #expect(Self.detachedPid("No connection within 60 seconds.\n") == nil)
        }

        /// Runs everywhere: the localhost try's verdict tells "mosh never started" and "mosh stopped before the network"
        /// apart from "no UDP connection".
        @Test func theLocalhostVerdictSaysWhetherMoshRan() {
            let started = "\(Self.starting)\r\n"
            #expect(Self.verdict(timedOut: false, exitCode: 1, text: "stty: stdin isn't a terminal\n")
                    == "mosh did not start: script or stty failed first (exit 1)")
            #expect(Self.verdict(timedOut: false, exitCode: 255,
                                 text: started + "mosh: Did not find mosh server startup message.\n")
                    == "mosh failed before the network (exit 255)")
            #expect(Self.verdict(timedOut: false, exitCode: 0, text: started + "\(Self.marker)\r\n")
                    == "connected: the marker came back over UDP and mosh ended cleanly")
            #expect(Self.verdict(timedOut: false, exitCode: 1, text: started) == "no connection (exit 1)")
            #expect(Self.verdict(timedOut: true, exitCode: -1, text: started) == "timed out after 45 seconds")
        }

        @Test(.enabled(if: environment["MACMOSH_LIVE_TOOLS"] == "1",
                       "runs the real mosh; the tools probe sets MACMOSH_LIVE_TOOLS=1"),
              .timeLimit(.minutes(4)))
        func moshRunsFromAFolderWithASpaceAndARunningServerOutlivesItsReplacement() async throws {
            let pin = ToolPins.mosh
            let bin = try LiveToolDownloadTests.folder("MACMOSH_LIVE_TOOLS_BIN")
            let home = try LiveToolDownloadTests.folder("MACMOSH_LIVE_TOOLS_HOME")
            let side = bin.deletingLastPathComponent()

            // 1. The real install, as on the Mac you sit at, in a support folder whose name holds a space.
            let paths = Paths(supportDir: side.appendingPathComponent("Application Support/MacMosh", isDirectory: true),
                              sshDir: side.appendingPathComponent("unused-ssh", isDirectory: true))
            let fetched: FetchedTool
            do {
                fetched = try await ToolFetcher(network: URLSessionUpdateNetwork()).fetch(pin)
            } catch {
                Self.say("mosh-local: fetch threw \(LiveToolDownloadTests.named(error))")
                throw error
            }
            do {
                try await LocalTools(paths: paths, runner: ProcessRunner()).install(fetched)
            } catch {
                Self.say("mosh-local: LocalTools.install threw \(error)")
                throw error
            }
            Self.say("mosh-local: installed by LocalTools.install into \(paths.toolsBinDir.path)")
            let client = paths.toolsBinDir.appendingPathComponent("mosh-client")
            let script = paths.toolsBinDir.appendingPathComponent("mosh")
            for (name, file) in [("mosh-client", client), ("mosh", script)] {
                #expect(try Data(contentsOf: file) == fetched.programs[name], "\(name)")
                Self.say("mosh-local: \(name) xattr -l: \(await LiveToolDownloadTests.attributes(file))")
            }
            let firstLine = String(decoding: try Data(contentsOf: script).prefix(80), as: UTF8.self)
                .split(separator: "\n").first.map(String.init) ?? ""
            Self.say("mosh-local: first line of mosh: \(firstLine)")
            #expect(firstLine == "#!/usr/bin/env perl")
            let colours = await ProcessRunner().run(client.path, ["-c"], environment: ["TERM": "xterm-256color"],
                                                    stdin: nil, timeout: .seconds(30))
            Self.say("mosh-local: mosh-client -c prints '\(colours.stdout.trimmingCharacters(in: .whitespacesAndNewlines))' "
                     + "(exit \(colours.exitCode))")

            // 2. mosh found and started as the app does (ConnectPlanner.plan): its folder first on PATH, and a UTF-8
            //    locale when none is set.
            let found = ToolFinder.find("mosh", path: Self.systemPath, folders: LocalTools.searchFolders(paths))
            Self.say("mosh-local: ToolFinder finds mosh at \(found ?? "nothing")")
            let mosh = try #require(found)
            #expect(mosh == script.path)
            let path = ConnectPlanner.pathWithFolderOf(mosh, in: Self.systemPath) ?? Self.systemPath
            var run = ["HOME": home.path, "ZDOTDIR": home.path, "BASH_ENV": "", "ENV": "", "PATH": path,
                       "TERM": "xterm-256color", "MOSH_TITLE_NOPREFIX": "1"]
            if let name = ConnectPlanner.localeVariableToSet(ProcessInfo.processInfo.environment) {
                run[name] = "en_US.UTF-8"
            }
            Self.say("mosh-local: PATH for mosh: \(path)")
            // The script finds mosh-client by name on this PATH (mosh.pl, lines 64, 314 and 465), as a shell does.
            let byName = await ProcessRunner().run("/bin/sh", ["-c", "command -v mosh-client"], environment: run,
                                                   stdin: nil, timeout: .seconds(10))
            let clientByName = byName.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            Self.say("mosh-local: mosh-client by name: \(clientByName.isEmpty ? "nothing" : clientByName)")
            #expect(clientByName == client.path)
            let version = await LiveToolDownloadTests.version(script, "mosh", environment: run)
            Self.say("mosh-local: mosh --version prints \(version.said)")
            #expect(version.first.hasPrefix("mosh \(pin.version) [build "))

            // 3. A running mosh-server, replaced by the fix's own copy command a second time. With no client its command
            //    never starts: the child waits for the parent's release (mosh-server.cc at mosh-1.4.0, lines 593-597),
            //    which comes only with the first client packet (822-828). So it ends on SIGTERM, or by itself 60 seconds
            //    after it started (682, 914-919).
            let server = home.appendingPathComponent(".macmosh/tools/bin/mosh-server")
            let bytes = try #require(fetched.programs["mosh-server"])
            let before = try Self.inode(server)
            let clock = ContinuousClock()
            let start = clock.now
            let started = await ProcessRunner().run(server.path,
                                                    ["new", "-i", "127.0.0.1", "-p", "0", "--", "/bin/sleep", "50"],
                                                    environment: run, stdin: nil, timeout: .seconds(20))
            // Its standard output holds the session key: only the port is read from it, and it is never printed.
            let port = Self.connectPort(started.stdout)
            let pid = Self.detachedPid(started.stderr)
            Self.say("mosh-server-replaced: mosh-server new: exit \(started.exitCode), MOSH CONNECT line "
                     + (port.map { "with UDP port \($0)" } ?? "missing") + ", detached pid \(pid.map(String.init) ?? "none")")
            let serverPid = try #require(pid, "mosh-server new: exit \(started.exitCode), stderr \(Self.shown(started.stderr))")
            #expect(port != nil)
            let listed = await Self.command(of: serverPid)
            Self.say("mosh-server-replaced: ps before the copy: '\(listed)'")
            try #require(listed.hasPrefix(server.path + " new "), "process \(serverPid) is not the mosh-server just started")

            do {
                let copy = Checklist.toolCopyCommand(name: "mosh-server", token: HostInstaller.newToken(),
                                                     byteCount: bytes.count,
                                                     versionTest: Checklist.versionTest(program: "mosh-server",
                                                                                        version: pin.version))
                let shell = ["HOME": home.path, "ZDOTDIR": home.path, "BASH_ENV": "", "ENV": "", "PATH": Self.systemPath]
                let c = await ProcessRunner().run("/bin/sh", ["-c", copy], environment: shell, stdin: bytes,
                                                  timeout: .seconds(120))
                try #require(!c.timedOut && c.exitCode == 0, "mosh-server copy: exit \(c.exitCode), stderr \(c.stderr)")
                let after = try Self.inode(server)
                #expect(after != before)
                #expect(try Data(contentsOf: server) == bytes)
                Self.say("mosh-server-replaced: copied again with toolCopyCommand: inode \(before) before, \(after) now; "
                         + "xattr -l: \(await LiveToolDownloadTests.attributes(server))")
                // With no client, mosh-server wakes at least every 5 seconds (mosh-server.cc, lines 688-690), so by now
                // it has run its own code after the copy.
                try await Task.sleep(for: .seconds(6))
                let running = Self.isRunning(serverPid)
                let still = await Self.command(of: serverPid)
                let elapsed = start.duration(to: clock.now).components.seconds
                if elapsed < 50 {
                    Self.say("mosh-server-replaced: after the copy, 6 seconds on and \(elapsed) seconds after mosh-server "
                             + "new, pid \(serverPid) is " + (running ? "running" : "gone") + "; ps: '\(still)'")
                    #expect(running && still.hasPrefix(server.path + " new "))
                } else {
                    // Too close to the 60 seconds after which a server with no client ends by itself: a missing process
                    // would say nothing about the replacement.
                    let reason = "not judged: the server's own 60-second no-client limit"
                    Self.say("mosh-server-replaced: after the copy, \(elapsed) seconds after mosh-server new: \(reason)")
                    Issue.record("\(reason) (the check ran \(elapsed) seconds after mosh-server new)")
                }
            } catch {
                // In a task of its own: when the error is the test's time limit, this task is cancelled, and
                // ProcessRunner stops a cancelled task's `ps` at once (ProcessRunner.run's onCancel), so `stop` would
                // read nothing and send nothing.
                let sent = await Task.detached { await Self.stop(serverPid, startedAs: server) }.value
                Self.say("mosh-server-replaced: SIGTERM to pid \(serverPid): "
                         + (sent ? "sent" : "not sent, ps no longer names it") + " (after a failure)")
                throw error
            }
            if await Self.stop(serverPid, startedAs: server) {
                let ended = await Self.ended(serverPid, within: 5)
                Self.say("mosh-server-replaced: SIGTERM to pid \(serverPid): "
                         + (ended ? "ended" : "still running after 5 seconds"))
                #expect(ended)
            } else {
                Self.say("mosh-server-replaced: SIGTERM to pid \(serverPid): not sent, ps no longer names it")
            }

            // 4. mosh to 127.0.0.1 with mosh's own --local: no ssh, the --server line through /bin/sh, mosh-client found by
            //    name on PATH, UDP on the loopback. script gives mosh-client the terminal it needs, stty gives it a size.
            //    The server's command starts only after the client's first packet reaches it (mosh-server.cc, lines
            //    593-597 and 822-828), so the marker cannot appear without UDP. Only mosh's own failures before the
            //    network fail the test; UDP's outcome is recorded.
            //    ProcessRunner stops script at 45 seconds. mosh-client runs in a session of its own (script's
            //    login_tty), and is bounded by its own limits: it starts a shutdown after 15 seconds with no answer
            //    (stmclient.cc, lines 532-539) and leaves when that shutdown is not acknowledged (520-523) or when
            //    reading its terminal fails (484-490). Whether closing the terminal also sends it SIGHUP is unverified.
            for folder in ToolFinder.extraFolders {
                #expect(!FileManager.default.fileExists(atPath: folder + "/mosh-server"), "\(folder) has a mosh-server")
            }
            let argv = ["-q", "/dev/null", "/bin/sh", "-c", "stty rows 24 cols 80 && echo \(Self.starting) && exec \"$@\"",
                        "sh", mosh, "--local", "--server=\(Self.serverCommand)", "127.0.0.1", "--",
                        "/bin/sh", "-c", "echo \(Self.marker); sleep 5"]
            let tried = await ProcessRunner().run("/usr/bin/script", argv, environment: run, stdin: nil, timeout: .seconds(45))
            let text = tried.stdout + tried.stderr
            let marker = text.contains(Self.marker)
            let exiting = text.contains("[mosh is exiting.]")
            let verdict = Self.verdict(timedOut: tried.timedOut, exitCode: tried.exitCode, text: text)
            Self.say("mosh-localhost: verdict: \(verdict); marker seen: \(marker ? "yes" : "no"); "
                     + "[mosh is exiting.] seen: \(exiting ? "yes" : "no")")
            Self.say("mosh-localhost: output, last 400 characters: \(Self.shown(text))")
            let early = Self.scriptFailures.filter { text.contains($0) }
            Self.say("mosh-localhost: mosh's own failures before the network: "
                     + (early.isEmpty ? "none" : early.joined(separator: ", ")))
            #expect(early.isEmpty)
            Self.say("mosh-live: done")
        }
    }
}
