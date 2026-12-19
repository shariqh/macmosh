import Foundation
import Testing

extension HostScriptTests {
    /// MacMosh's own tools folder on `PATH`, and the tmux that started the desk server kept as the one in use (issue
    /// #261). Homebrew's tmux, which CI installs, stays on the harness's `PATH`, so "MacMosh's tmux is found when
    /// nothing else is" is left to the tools probe.
    @Suite struct TmuxInUseTests {
        private func file(_ h: HostHarness, _ name: String) -> URL {
            h.home.appendingPathComponent(".macmosh/\(name)")
        }

        private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

        /// The tmux the script finds on its own `PATH` before any stand-in tmux is added.
        private func tmuxOnPath(_ h: HostHarness) -> String {
            h.shell("PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; command -v tmux").stdout
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// A stand-in tmux that writes each call to `stub-tmux.log` and hands it to `real`. With `version`, it prints
        /// that for `-V` instead.
        private func loggingTmux(_ h: HostHarness, real: String, version: String? = nil) throws {
            var body = "echo \"$*\" >> \"$HOME/stub-tmux.log\"\n"
            if let version { body += "if [ \"$1\" = -V ]; then echo '\(version)'; exit 0; fi\n" }
            body += "exec '\(real)' \"$@\"\n"
            try h.stub("tmux", script: body)
        }

        private func toolLine(_ status: String) -> String? {
            status.split(separator: "\n").map(String.init).first { $0.hasPrefix("tool\ttmux\t") }
        }

        @Test func macMoshsToolsFolderComesLastOnPath() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let name = "macmosh-test-tool-" + String(format: "%08x", UInt32.random(in: .min ... .max))
            let bin = h.home.appendingPathComponent(".macmosh/tools/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try "#!/bin/sh\nexit 0\n".write(to: bin.appendingPathComponent(name), atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent(name).path)
            // The status report runs mosh-server; this one reports the PATH it was given and what it finds there.
            try h.stub("mosh-server", script: """
                printf '%s\\n' "$PATH" > "$HOME/path.txt"
                command -v \(name) > "$HOME/found.txt"
                echo 'mosh-server (mosh 1.4.0) [build mosh 1.4.0]' >&2
                """)
            #expect(h.run(["status"]).exitCode == 0)
            let path = text(h.home.appendingPathComponent("path.txt"))?.trimmingCharacters(in: .newlines) ?? ""
            #expect(path.hasPrefix(h.stubFolder.path + ":"))
            #expect(path.hasSuffix(":/opt/homebrew/bin:/usr/local/bin:\(h.home.path)/.macmosh/tools/bin"), "\(path)")
            #expect(text(h.home.appendingPathComponent("found.txt")) == bin.appendingPathComponent(name).path + "\n")
        }

        /// Where Homebrew's tmux is installed, MacMosh uses it as before (issue #261): a tmux in MacMosh's own folder
        /// is never run while another is on `PATH`.
        @Test func aTmuxOnPathComesBeforeMacMoshsOwn() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            let bin = h.home.appendingPathComponent(".macmosh/tools/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try "#!/bin/sh\necho \"$*\" >> \"$HOME/own-tmux.log\"\nexit 1\n"
                .write(to: bin.appendingPathComponent("tmux"), atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("tmux").path)

            #expect(h.run(["start"]).exitCode == 0)
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
            let status = h.run(["status"]).stdout
            #expect(status.contains("\nserver\tup\n"))
            #expect(toolLine(status)?.hasPrefix("tool\ttmux\t\(real)\t") == true)
            #expect(text(h.home.appendingPathComponent("own-tmux.log")) == nil)
        }

        @Test func startRecordsTheTmuxThatStartsTheServer() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            #expect(h.run(["start"]).exitCode == 0)
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
            let names = (try? FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".macmosh").path)) ?? []
            #expect(!names.contains { $0.hasPrefix("tmux-in-use.") })
        }

        @Test func aTmuxThatComesFirstLaterIsNotUsedWhileTheServerIsUp() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            let realVersion = h.shell("'\(real)' -V").stdout.split(separator: " ").last
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            #expect(h.run(["start"]).exitCode == 0)
            try loggingTmux(h, real: real, version: "tmux 9.9")

            #expect(h.run(["start"]).exitCode == 0)
            #expect(h.run(["desk-new", "den", h.home.path]).exitCode == 0)
            let status = h.run(["status"]).stdout
            #expect(status.contains("\nserver\tup\n"))
            #expect(status.contains("\ndesk\tden\t"))
            // The report names the tmux in use, so the Full Disk Access step names it too.
            #expect(toolLine(status) == "tool\ttmux\t\(real)\t\(realVersion)")
            #expect(text(h.home.appendingPathComponent("stub-tmux.log")) == nil)
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
        }

        @Test func theNextStartTakesTheTmuxThenOnPath() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            #expect(h.run(["start"]).exitCode == 0)
            _ = h.tmux(["kill-server"])
            try loggingTmux(h, real: real)

            #expect(h.run(["start"]).exitCode == 0)
            let stub = h.stubFolder.appendingPathComponent("tmux").path
            #expect(text(file(h, "tmux-in-use")) == stub + "\n")
            #expect(text(h.home.appendingPathComponent("stub-tmux.log"))?.contains("start-server") == true)
            let status = h.run(["status"]).stdout
            #expect(status.contains("\nserver\tup\n"))
            #expect(toolLine(status)?.hasPrefix("tool\ttmux\t\(stub)\t") == true)
        }

        /// A record left from an older start names a tmux that no longer answers. The call that finds the server down
        /// asks the login agent to start it; that start records the tmux on PATH, and the call reads the record again
        /// while it waits, so it talks to the server the start brought up.
        @Test func aCallThatStartsTheServerTakesTheTmuxTheStartRecorded() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            let stale = h.home.appendingPathComponent("stale-tmux")
            try "#!/bin/sh\necho \"$*\" >> \"$HOME/stale-tmux.log\"\nexit 1\n".write(to: stale, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stale.path)
            try FileManager.default.createDirectory(at: h.home.appendingPathComponent(".macmosh"),
                                                    withIntermediateDirectories: true)
            try (stale.path + "\n").write(to: file(h, "tmux-in-use"), atomically: true, encoding: .utf8)
            // Someone is at the screen, and the login agent runs the script's `start`, as in `DeskTests`.
            try h.stub("stat", script: """
                if [ "$1" = "-f" ] && [ "$2" = "%Su" ] && [ "$3" = "/dev/console" ]; then echo alex; exit 0; fi
                exec /usr/bin/stat "$@"
                """)
            try h.stub("launchctl", script: """
                if [ "$1" = "kickstart" ]; then "\(h.scriptURL.path)" start; fi
                exit 0
                """)

            let r = h.run(["desk-new", "den", h.home.path])
            #expect(r.exitCode == 0, "\(r.stderr)")
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
            #expect(h.tmux(["has-session", "-t", "=den"]).exitCode == 0)
            // The stale record was the one in use until the start replaced it.
            #expect(text(h.home.appendingPathComponent("stale-tmux.log"))?.contains("list-sessions") == true)
        }

        @Test(arguments: ["/no/such/folder/tmux", "tmux", ""])
        func aRecordThatNamesNoProgramIsPassedOver(record: String) throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            try FileManager.default.createDirectory(at: h.home.appendingPathComponent(".macmosh"),
                                                    withIntermediateDirectories: true)
            try (record + "\n").write(to: file(h, "tmux-in-use"), atomically: true, encoding: .utf8)
            let status = h.run(["status"]).stdout
            #expect(toolLine(status)?.hasPrefix("tool\ttmux\t\(real)\t") == true)
            #expect(h.run(["start"]).exitCode == 0)
            #expect(h.run(["status"]).stdout.contains("\nserver\tup\n"))
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
        }

        @Test func aFolderIsNoProgram() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            try FileManager.default.createDirectory(at: h.home.appendingPathComponent(".macmosh"),
                                                    withIntermediateDirectories: true)
            try (h.home.path + "\n").write(to: file(h, "tmux-in-use"), atomically: true, encoding: .utf8)
            #expect(toolLine(h.run(["status"]).stdout)?.hasPrefix("tool\ttmux\t\(real)\t") == true)
        }

        // MARK: A newer tmux from a later MacMosh release (issue #261, "Later: new pins")

        /// MacMosh's tmux and a newer one waiting beside it at `tmux.next`, as the tools fix leaves them. Both are
        /// stand-ins that only answer `-V`: the tmux on the harness's `PATH` comes first, so neither starts a server.
        private func ownTmuxAndNext(_ h: HostHarness, next: String = "#!/bin/sh\necho 'tmux 3.9'\n") throws
            -> (tmux: URL, next: URL) {
            let bin = h.home.appendingPathComponent(".macmosh/tools/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let tmux = bin.appendingPathComponent("tmux")
            let waiting = bin.appendingPathComponent("tmux.next")
            try "#!/bin/sh\necho 'tmux 3.8a'\n".write(to: tmux, atomically: true, encoding: .utf8)
            try next.write(to: waiting, atomically: true, encoding: .utf8)
            for url in [tmux, waiting] {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            return (tmux, waiting)
        }

        private func nextLine(_ status: String) -> String? {
            status.split(separator: "\n").map(String.init).first { $0.hasPrefix("tool\ttmux-next\t") }
        }

        @Test func startMovesTheWaitingTmuxIntoPlaceWhenTheServerIsDown() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            let own = try ownTmuxAndNext(h)

            #expect(h.run(["start"]).exitCode == 0)
            #expect(text(own.tmux) == "#!/bin/sh\necho 'tmux 3.9'\n")
            #expect(!FileManager.default.fileExists(atPath: own.next.path))
            #expect(FileManager.default.isExecutableFile(atPath: own.tmux.path))
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
            let status = h.run(["status"]).stdout
            #expect(status.contains("\nserver\tup\n"))
            #expect(nextLine(status) == nil)
        }

        /// A `tools/bin` the move cannot write to (read-only here, through its mode in the temporary home): the move
        /// fails, says so in the log, and `start` goes on with the tmux on `PATH`.
        @Test func aMoveThatFailsIsLoggedAndStartGoesOn() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            let real = tmuxOnPath(h)
            try #require(real.hasPrefix("/"))
            let own = try ownTmuxAndNext(h)
            let bin = own.tmux.deletingLastPathComponent()
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: bin.path)
            // Runs before cleanUp, so the folder can be removed.
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path) }

            #expect(h.run(["start"]).exitCode == 0)
            #expect(text(own.tmux) == "#!/bin/sh\necho 'tmux 3.8a'\n")
            #expect(text(own.next) == "#!/bin/sh\necho 'tmux 3.9'\n")
            let log = text(file(h, "host.log")) ?? ""
            #expect(log.contains("\tstart\tcould not move tmux.next into place\n"), "\(log)")
            #expect(text(file(h, "tmux-in-use")) == real + "\n")
            #expect(h.run(["status"]).stdout.contains("\nserver\tup\n"))
        }

        /// A desk server that is up keeps the tmux it started with; the newer one waits for the next start.
        @Test func theWaitingTmuxStaysWhileTheServerIsUpAndIsReported() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            #expect(h.run(["start"]).exitCode == 0)
            let own = try ownTmuxAndNext(h)

            #expect(h.run(["start"]).exitCode == 0)
            #expect(text(own.tmux) == "#!/bin/sh\necho 'tmux 3.8a'\n")
            #expect(text(own.next) == "#!/bin/sh\necho 'tmux 3.9'\n")
            #expect(nextLine(h.run(["status"]).stdout) == "tool\ttmux-next\t\(own.next.path)\t3.9")
        }

        @Test func aWaitingTmuxThatDoesNotRunIsReportedWithoutAVersion() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            #expect(h.run(["start"]).exitCode == 0)
            let own = try ownTmuxAndNext(h, next: "#!/bin/sh\nexit 1\n")
            #expect(nextLine(h.run(["status"]).stdout) == "tool\ttmux-next\t\(own.next.path)\t-")
        }

        /// No line at all without a waiting tmux, so the report reads as before.
        @Test func noTmuxNextLineWithoutOne() throws {
            let h = try HostHarness(); defer { h.cleanUp() }
            #expect(h.run(["start"]).exitCode == 0)
            #expect(nextLine(h.run(["status"]).stdout) == nil)
        }
    }
}
