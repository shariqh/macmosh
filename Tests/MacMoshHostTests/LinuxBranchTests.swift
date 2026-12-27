import Foundation
import Testing

extension HostScriptTests {
/// The script's Linux branch (issue #225), run on this Mac with the stand-ins of `LinuxStandIns.swift` first on
/// PATH. tmux is the real one. These tests show which commands the script runs on Linux and what it does with their
/// answers; they do not show what GNU, procps or systemd tools print.
@Suite struct LinuxBranchTests {
    private func linuxHarness(osRelease: String = HostHarness.ubuntuOSRelease) throws -> HostHarness {
        let h = try HostHarness()
        try h.actAsLinux(osRelease: osRelease)
        return h
    }

    /// A harness for a test of the macOS side, which runs the script with the system's own `uname`. On any system but
    /// macOS the script would take its Linux branch there and could reach that system's own loginctl or systemd-run,
    /// so the test stops first.
    private func macHarness() throws -> HostHarness {
        let h = try HostHarness()
        let system = h.shell("uname -s").stdout
        if system != "Darwin\n" { h.cleanUp() }
        try #require(system == "Darwin\n", "a test of the macOS side on \(system)")
        return h
    }

    private func lines(_ text: String) -> [String] { text.split(separator: "\n").map(String.init) }

    /// The first field of every line of a report, in order.
    private func recordTypes(_ report: String) -> [String] {
        lines(report).map { String($0.split(separator: "\t", omittingEmptySubsequences: false)[0]) }
    }

    /// The first line of a report whose record type is `type`.
    private func record(_ report: String, _ type: String) -> String? {
        lines(report).first { $0.hasPrefix(type + "\t") }
    }

    /// The record types a Mac's report has and a server's report leaves out (R7 of the plan for issue #225).
    private static let macOnlyRecords = ["signins", "filevault", "authrestart", "power", "battery", "glance", "heat",
                                         "home", "firewall", "screensharing", "agent"]

    private func desksFile(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
    }

    private func defined(_ h: HostHarness, _ name: String) -> Bool {
        desksFile(h).split(separator: "\n").contains { $0.hasPrefix(name + "\t") }
    }

    private func hostLog(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/host.log"), encoding: .utf8)) ?? ""
    }

    private func isOpen(_ h: HostHarness, _ name: String) -> Bool {
        h.tmux(["has-session", "-t", "=\(name)"]).exitCode == 0
    }

    private func serverUp(_ h: HostHarness) -> Bool { h.tmux(["list-sessions"]).exitCode == 0 }

    private func serverPid(_ h: HostHarness) -> String { h.tmux(["display-message", "-p", "#{pid}"]).stdout }

    /// The call `mm_linger` makes, as the stand-in loginctl noted it.
    private static let lingerQuery = "show-user alex --property=Linger --value"

    /// The helpers `names` cut from the script as they are, then `lines`, run by /bin/bash in the harness's home.
    private func functions(_ h: HostHarness, _ names: [String], _ lines: String) throws
        -> (exitCode: Int32, stdout: String, stderr: String) {
        let file = h.home.appendingPathComponent("functions.sh")
        try (HostHarness.scriptFunctions(names) + lines + "\n").write(to: file, atomically: true, encoding: .utf8)
        return h.shell("/bin/bash \"$HOME/functions.sh\"")
    }

    private static let helpers = ["mm_stat_mtime", "mm_stat_mode", "mm_ps_all", "mm_ps_tty", "mm_default_shell",
                                  "mm_git_placeholder_ok"]

    // Made-up keys of base64: the first is 68 characters, as a real ed25519 key would be, and the second 69.
    private let keys = [
        "AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
        "AAAAC3NzaC1lZDI1NTE5AAAAIBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB",
    ]

    private func writeAuthorizedKeys(_ h: HostHarness, _ text: String, mode: Int = 0o600) throws -> URL {
        let dir = h.home.appendingPathComponent(".ssh")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("authorized_keys")
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
        return file
    }

    /// The `loginctl disable-linger` calls a stand-in noted; `start` asks `loginctl show-user` too.
    private func disableLingerCalls(_ h: HostHarness) -> [String] {
        h.standInCalls("loginctl").filter { $0.hasPrefix("disable-linger") }
    }

    /// Where a Mac's login agent file is; a server has none.
    private func agentFile(_ h: HostHarness) -> URL {
        h.home.appendingPathComponent("Library/LaunchAgents/io.github.shariqh.macmosh.host.plist")
    }

    /// No macOS tool ran: none of `HostHarness.macOnlyTools`, and not the console's `stat -f %Su`.
    private func expectNoMacTool(_ h: HostHarness, sourceLocation: SourceLocation = #_sourceLocation) {
        for tool in HostHarness.macOnlyTools {
            #expect(h.standInCalls(tool) == [], "\(tool) ran", sourceLocation: sourceLocation)
        }
        #expect(!h.standInCalls("stat").contains { $0.contains("%Su") }, sourceLocation: sourceLocation)
    }

    // MARK: - The helpers

    @Test func theSystemToolHelpersTakeTheirLinuxForms() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let f = h.home.appendingPathComponent("some file")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: f.path)
        let mtime = h.shell("/usr/bin/stat -f %m '\(f.path)'").stdout
        // Process 1 has no terminal: the stand-in ps prints "?" for it, and the helper gives the caller "??".
        let out = try functions(h, Self.helpers, """
            MM_OS=Linux
            mm_stat_mtime '\(f.path)'
            mm_stat_mode '\(f.path)'
            printf 'shell %s\\n' "$(mm_default_shell)"
            printf 'tty [%s]\\n' "$(mm_ps_tty 1 | tr -d ' ')"
            mm_ps_all | awk 'NR == 1 { print "fields", NF }'
            if mm_git_placeholder_ok; then echo "placeholder ok"; else echo "placeholder refused"; fi
            """)
        #expect(out.stdout == mtime + "640\nshell /bin/bash\ntty [??]\nfields 2\nplaceholder ok\n", "\(out.stderr)")
        #expect(h.standInCalls("stat").contains("-c %Y \(f.path)"))
        #expect(h.standInCalls("stat").contains("-L -c %a \(f.path)"))
        #expect(h.standInCalls("ps").contains("-o tty= -p 1"))
        #expect(h.standInCalls("ps").contains("-A -o pid=,ppid="))
        #expect(h.standInCalls("xcode-select") == [])
    }

    /// Without the Linux stand-ins, and with MM_OS unset as in a cut function: the macOS lines, unchanged.
    @Test func aMacsHelpersAreUnchanged() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("ps", script: "echo \"$*\" >> \"$HOME/ps.log\"; exec /bin/ps \"$@\"")
        try h.stub("stat", script: "echo \"$*\" >> \"$HOME/stat.log\"; exec /usr/bin/stat \"$@\"")
        try h.stub("xcode-select", script: "echo \"$*\" >> \"$HOME/xcode-select.log\"; exit 2")
        let f = h.home.appendingPathComponent("some file")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        let out = try functions(h, Self.helpers, """
            mm_stat_mtime '\(f.path)' >/dev/null
            mm_stat_mode '\(f.path)' >/dev/null
            printf 'shell %s\\n' "$(mm_default_shell)"
            printf 'tty [%s]\\n' "$(mm_ps_tty 1 | tr -d ' ')"
            mm_ps_all >/dev/null
            if mm_git_placeholder_ok; then echo "placeholder ok"; else echo "placeholder refused"; fi
            """)
        #expect(out.stdout == "shell /bin/zsh\ntty [??]\nplaceholder refused\n", "\(out.stderr)")
        // stat is called by its absolute path on a Mac, so the stand-in on PATH never runs.
        #expect(h.standInCalls("stat") == [])
        #expect(h.standInCalls("ps") == ["-o tty= -p 1", "-axo pid=,ppid="])
        #expect(h.standInCalls("xcode-select") == ["-p"])
    }

    // MARK: - Lingering

    @Test(arguments: [("yes\n", "yes"), ("no\n", "no"), ("maybe\n", "unknown"), ("", "unknown")])
    func lingerIsYesNoOrUnknown(answer: String, record expected: String) throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("linger", answer)
        let out = try functions(h, ["mm_linger"], "MM_OS=Linux\nmm_linger")
        #expect(out.stdout == expected, "\(out.stderr)")
        #expect(h.standInCalls("loginctl") == [Self.lingerQuery])
    }

    @Test func aFailingLoginctlGivesUnknown() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("linger", "yes\n")
        try h.setStandIn("loginctl-fails", "")
        let out = try functions(h, ["mm_linger"], "MM_OS=Linux\nmm_linger")
        #expect(out.stdout == "unknown", "\(out.stderr)")
        #expect(h.standInCalls("loginctl") == [Self.lingerQuery])
    }

    // MARK: - Starting the desk server

    @Test func aDeskCommandStartsTheServerItselfAndReopensDesks() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(!serverUp(h))
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(isOpen(h, "Den"))
        // The server goes down, as at a restart of the server; the next desk command starts it and brings Den back,
        // which is marked to reopen and is not permanent.
        _ = h.tmux(["kill-server"])
        try waitFor(seconds: 10) { !serverUp(h) }
        let second = h.run(["desk-new", "Loft", h.home.path])
        #expect(second.exitCode == 0, "\(second.stderr)")
        #expect(isOpen(h, "Den") && isOpen(h, "Loft"))
        #expect(hostLog(h).contains("start\tstarted"))
        #expect(h.standInCalls("launchctl").isEmpty)
        expectNoMacTool(h)
    }

    @Test func aServerThatWillNotStartGivesTodaysMessage() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stub("tmux", script: "exit 1")
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 5)
        #expect(made.stderr.contains("The desk server didn't start."), "\(made.stderr)")
        // The script tried to start the server itself and asked no login agent.
        #expect(hostLog(h).contains("start\tfailed: server did not start"))
        expectNoMacTool(h)
    }

    @Test func restartServerNeedsNobodyAtTheScreenOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("id-un", "")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let before = serverPid(h)
        let restarted = h.run(["restart-server", "--yes"])
        #expect(restarted.exitCode == 0, "\(restarted.stderr)")
        #expect(serverUp(h))
        #expect(serverPid(h) != before)
        // Den is marked to reopen, so it comes back with the new server.
        #expect(isOpen(h, "Den"))
        expectNoMacTool(h)
    }

    /// What `start` logged, one entry per line of the host log.
    private func startLines(_ h: HostHarness) -> [String] {
        lines(hostLog(h)).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            return f.count == 3 && f[1] == "start" ? String(f[2]) : nil
        }
    }

    /// Puts a tmux first on PATH that notes each call in `<home>/tmux.log` and runs the real one.
    private func noteTmuxCalls(_ h: HostHarness) throws {
        let real = h.shell("command -v tmux").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(real.hasPrefix("/"))
        try h.stub("tmux", script: "echo \"$*\" >> \"$HOME/tmux.log\"\nexec '\(real)' \"$@\"")
    }

    @Test func withLingerOnTheServerStartsThroughSystemdRun() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stubSystemdRun()
        try noteTmuxCalls(h)
        try h.setStandIn("linger", "yes\n")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        // The tmux in use is the tmux on PATH, which start records just before it starts the server (R6).
        let tmux = h.shell("command -v tmux").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let conf = h.home.appendingPathComponent(".macmosh/tmux.conf").path
        #expect(h.standInCalls("systemd-run") == ["--user --scope --quiet -- \(tmux) -u -L \(h.socket) -f \(conf) start-server"])
        // The one start of the server is the one systemd-run ran: no plain start came after it.
        #expect(h.standInCalls("tmux").filter { $0.hasSuffix(" start-server") }.count == 1)
        #expect(startLines(h) == ["started through systemd-run"])
    }

    @Test func aFailingSystemdRunFallsBackToAPlainStart() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stubSystemdRun()
        try h.setStandIn("linger", "yes\n")
        try h.setStandIn("systemd-run-fails", "")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        #expect(h.standInCalls("systemd-run").count == 1)
        #expect(startLines(h) == ["started, systemd-run exit 1"])
    }

    @Test func aSystemdRunThatSucceedsWithNoServerFallsBackToAPlainStart() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stub("systemd-run", script: "echo \"$*\" >> \"$HOME/systemd-run.log\"; exit 0")
        try h.setStandIn("linger", "yes\n")
        #expect(!serverUp(h))
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        #expect(h.standInCalls("systemd-run").count == 1)
        #expect(startLines(h) == ["started, systemd-run exit 0"])
    }

    @Test func withoutLingerOrSystemdRunTheStartIsPlain() throws {
        // Lingering off (the stand-in loginctl's answer when no linger file is set): lingering is read, and
        // systemd-run is not used.
        let off = try linuxHarness(); defer { off.cleanUp() }
        try off.stubSystemdRun()
        #expect(off.run(["start"]).exitCode == 0)
        #expect(serverUp(off))
        #expect(off.standInCalls("loginctl") == [Self.lingerQuery])
        #expect(off.standInCalls("systemd-run") == [])
        #expect(startLines(off) == ["started"])

        // Lingering on, but no systemd-run on PATH (this Mac has none). Where there is one, the test stops here, so it
        // never runs a real systemd-run.
        let missing = try linuxHarness(); defer { missing.cleanUp() }
        try missing.setStandIn("linger", "yes\n")
        try #require(missing.shell("command -v systemd-run").exitCode != 0)
        #expect(missing.run(["start"]).exitCode == 0)
        #expect(serverUp(missing))
        #expect(missing.standInCalls("loginctl") == [Self.lingerQuery])
        #expect(startLines(missing) == ["started"])
    }

    @Test func aMacsStartLineIsUnchanged() throws {
        let h = try macHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        #expect(startLines(h) == ["started"])
    }

    // MARK: - Desk commands

    @Test func aStaleLockIsAgedWithGNUStat() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        let lock = h.home.appendingPathComponent(".macmosh/lock")
        try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: lock.path)
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(h.standInCalls("stat").contains("-c %Y \(lock.path)"))
    }

    /// The Linux form of DeskViewTests.openingATabLeavesAHooksJobAlone: a job the desk server runs for a hook has
    /// no terminal, which procps is expected to show as "?" (unverified), and must not get a hang-up.
    @Test func openingATabLeavesAHooksJobAloneOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let proof = h.home.appendingPathComponent("hook-ran")
        #expect(h.tmux(["set-hook", "-g", "session-created", "run-shell -b 'sleep 1; touch \"\(proof.path)\"'"]).exitCode == 0)
        try h.startClient("one", ["/bin/bash", h.scriptURL.path, "attach", "--new-window", "Den"])
        try waitFor(seconds: 30) { h.clients().count == 1 }
        try waitFor(seconds: 10) { FileManager.default.fileExists(atPath: proof.path) }
        // The hook's job reached the terminal check, so the "?" answer was read.
        #expect(h.standInCalls("ps").contains { $0.hasPrefix("-o tty= -p ") })
        #expect(h.standInCalls("ps").contains("-A -o pid=,ppid="))
        #expect(!h.standInCalls("ps").contains("-axo pid=,ppid="))
        // As on a Mac, a spare shell that has a terminal was still ended, through the Linux form of the check.
        try waitFor(seconds: 10) { h.shellsWithoutAPane().isEmpty }
        #expect(h.shellsWithoutAPane() == [])
    }

    @Test func aCloneMayUseTheGitAtUsrBinOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        h.removeEnvironment(prefix: "GIT_")
        h.setEnvironment("GIT_CONFIG_NOSYSTEM", "1")
        h.setEnvironment("GIT_CONFIG_GLOBAL", "/dev/null")
        // A stand-in for the system's /usr/bin/git that only notes it ran.
        let git = h.home.appendingPathComponent("fake-usr-bin/git")
        try FileManager.default.createDirectory(at: git.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/bash\necho ran >> \"$HOME/placeholder.log\"\n".write(to: git, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path)
        h.setEnvironment("MACMOSH_GIT_PLACES", git.deletingLastPathComponent().path)
        h.setEnvironment("MACMOSH_GIT_PLACEHOLDER", git.path)
        #expect(h.run(["start"]).exitCode == 0)
        let made = h.run(["desk-new", "Den", "~/Development/garden", "--clone",
                          "file://" + h.home.appendingPathComponent("src/garden").path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        // The desk's first window ran the clone with that git: once it has finished, the stand-in has noted its run.
        try waitFor(seconds: 30) { hostLog(h).contains("first-window\tclone finished") }
        let ran = try String(contentsOf: h.home.appendingPathComponent("placeholder.log"), encoding: .utf8)
        #expect(ran == "ran\n")
        #expect(h.standInCalls("xcode-select") == [])
    }

    @Test func nobodyAtTheScreenDoesNotStopADeskOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("id-un", "")
        #expect(h.run(["start"]).exitCode == 0)
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(isOpen(h, "Den") && defined(h, "Den"))
        _ = h.tmux(["send-keys", "-t", "=Den:", "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", "=Den:", "Enter"])
        // The log line comes just after the desk list is written, so the test waits for the line.
        try waitFor(seconds: 30) { hostLog(h).contains("desk-closed\tremoved Den: its last shell exited") }
        #expect(!defined(h, "Den"))
        expectNoMacTool(h)
    }

    /// The call cmd_desk_closed makes on Linux to tell a sign-out.
    private static let stateQuery = "show-user alex --property=State --value"

    /// While loginctl says the user's sessions are closing (a sign-out), a desk whose last shell ended keeps its
    /// definition, as a Mac keeps it when nobody is at the screen.
    @Test func aDeskThatEndsWhileSigningOutIsKeptOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("user-state", "closing\n")
        #expect(h.run(["start"]).exitCode == 0)
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        _ = h.tmux(["send-keys", "-t", "=Den:", "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", "=Den:", "Enter"])
        try waitFor(seconds: 30) { hostLog(h).contains("desk-closed\tkept Den: signing out") }
        #expect(defined(h, "Den"))
        #expect(h.standInCalls("loginctl").contains(Self.stateQuery))
        // The desk list's lock was let go: the next desk command takes it.
        let next = h.run(["desk-new", "Loft", h.home.path])
        #expect(next.exitCode == 0, "\(next.stderr)")
        expectNoMacTool(h)
    }

    @Test func aDeskThatEndsWhileSignedInIsDroppedOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("user-state", "active\n")
        #expect(h.run(["start"]).exitCode == 0)
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        _ = h.tmux(["send-keys", "-t", "=Den:", "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", "=Den:", "Enter"])
        // The log line comes just after the desk list is written, so the test waits for the line.
        try waitFor(seconds: 30) { hostLog(h).contains("desk-closed\tremoved Den: its last shell exited") }
        #expect(!defined(h, "Den"))
        #expect(h.standInCalls("loginctl").contains(Self.stateQuery))
    }

    @Test func installAgentWritesNothingOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["install-agent"]).exitCode == 0)
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent("Library/LaunchAgents").path))
        #expect(h.standInCalls("launchctl").isEmpty)
        expectNoMacTool(h)
    }

    @Test func theDeskCommandsRunNoMacTool() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        let steps: [[String]] = [
            ["desk-new", "Den", h.home.path],
            ["desk-rename", "Den", "Loft"],
            ["window-new", "Loft"],
        ]
        for step in steps {
            let r = h.run(step)
            #expect(r.exitCode == 0, "\(step): \(r.stderr)")
        }
        let window = h.tmux(["list-windows", "-t", "=Loft", "-F", "#{window_id}"]).stdout
            .split(separator: "\n").first.map(String.init) ?? ""
        for step in [["window-name", "Loft", window, "notes"], ["keep", "Loft"], ["attach", "--dry-run", "Loft"],
                     ["desk-remove", "Loft", "--kill"]] {
            let r = h.run(step)
            #expect(r.exitCode == 0, "\(step): \(r.stderr)")
        }
        #expect(!isOpen(h, "Loft") && !defined(h, "Loft"))
        expectNoMacTool(h)
    }

    @Test func aCloneWithoutGitSaysServer() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let empty = h.home.appendingPathComponent("empty-bin")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        h.setEnvironment("MACMOSH_GIT_PLACES", empty.path)
        // first-window prints its lines on the desk's first window, then hands over to a login shell, which ends
        // here at once: its input is empty.
        let r = h.run(["first-window", "clone", h.home.appendingPathComponent("garden").path,
                       "file://" + h.home.appendingPathComponent("src/garden").path])
        #expect(r.stdout.contains("MacMosh: git isn't installed on this server, so nothing was cloned.\n"), "\(r.stdout)")
        #expect(!r.stdout.contains("this Mac"))
    }

    // MARK: - The status report

    @Test func aServersReportHasOnlyTheRecordsAServerHas() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let r = h.run(["status"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        let report = r.stdout
        #expect(recordTypes(report) == ["macmosh-host", "os", "system", "console", "server", "linger", "tool", "tool",
                                        "end"], "\(report)")
        #expect(lines(report).first == "macmosh-host\t1\t" + h.scriptVersion)
        #expect(record(report, "os") == "os\t24.04\tx86_64")
        #expect(record(report, "system") == "system\tlinux\tubuntu")
        #expect(record(report, "console") == "console\talex\tself")
        #expect(record(report, "server") == "server\tdown")
        #expect(record(report, "linger") == "linger\tno")
        let tools = lines(report).filter { $0.hasPrefix("tool\t") }.map { String($0.split(separator: "\t")[1]) }
        #expect(tools == ["mosh-server", "tmux"])
        for type in Self.macOnlyRecords {
            #expect(record(report, type) == nil, "a \(type) record")
        }
        #expect(!report.contains("tool\tbrew\t"))
        #expect(h.standInCalls("loginctl") == [Self.lingerQuery])
    }

    /// With the desk server up and a desk open, so the report's server-up path runs too: the keychain check the Mac's
    /// report makes through the desk server is not made.
    @Test func aServersReportRunsNoMacTool() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        let r = h.run(["status"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(record(r.stdout, "server") == "server\tup")
        #expect(lines(r.stdout).contains("desk\tDen\t1\t0"), "\(r.stdout)")
        #expect(lines(r.stdout).contains { $0.hasPrefix("def\tDen\t") }, "\(r.stdout)")
        #expect(record(r.stdout, "signins") == nil)
        #expect(lines(r.stdout).last == "end")
        expectNoMacTool(h)
    }

    @Test func aMacsReportSaysDarwinRightAfterItsOSLine() throws {
        let h = try macHarness(); defer { h.cleanUp() }
        let report = lines(h.run(["status"]).stdout)
        let os = try #require(report.firstIndex { $0.hasPrefix("os\t") })
        #expect(report[os + 1] == "system\tdarwin")
        #expect(report.filter { $0.hasPrefix("system\t") }.count == 1)
        // Everything a Mac reported before is still there, and nothing a server reports is added.
        for type in ["console", "server"] + Self.macOnlyRecords {
            #expect(report.contains { $0.hasPrefix(type + "\t") }, "no \(type) record")
        }
        #expect(report.contains { $0.hasPrefix("tool\tbrew\t") })
        #expect(!report.contains { $0.hasPrefix("linger\t") })
    }

    /// Values as os-release allows them: quoted, with a backslash, with a space; the first line of a key wins; and a
    /// line that would run a command in a shell is only read.
    @Test func anOddOSReleaseIsReadNotRun() throws {
        let cases: [(file: String, version: String, id: String)] = [
            ("ID=\"ubu\\\"ntu\"\nVERSION_ID='24.04'\nID=second\n", "24.04", "ubu\"ntu"),
            ("ID=\"Ubuntu Linux\"\nVERSION_ID=\"24.04 LTS\"\n", "24.04 LTS", "Ubuntu Linux"),
            ("ID=\"ub\\$un\\\\tu\"\nVERSION_ID=24.04\n", "24.04", "ub$un\\tu"),
            ("ID=\"ubuntu'\nVERSION_ID=\"\"\n", "", "\"ubuntu'"),
        ]
        for c in cases {
            let h = try linuxHarness(osRelease: c.file); defer { h.cleanUp() }
            let report = h.run(["status"]).stdout
            #expect(record(report, "os") == "os\t\(c.version)\tx86_64", "\(c.file)")
            #expect(record(report, "system") == "system\tlinux\t\(c.id)", "\(c.file)")
        }

        let h = try HostHarness(); defer { h.cleanUp() }
        let proof = h.home.appendingPathComponent("ran")
        try h.actAsLinux(osRelease: "ID=$(touch '\(proof.path)')\nVERSION_ID=`touch '\(proof.path)'`\n")
        let report = h.run(["status"]).stdout
        #expect(record(report, "system") == "system\tlinux\t$(touch '\(proof.path)')")
        #expect(record(report, "os") == "os\t`touch '\(proof.path)'`\tx86_64")
        #expect(!FileManager.default.fileExists(atPath: proof.path))
    }

    @Test func aMissingKeyOrFileGivesAnEmptyField() throws {
        let h = try linuxHarness(osRelease: "NAME=Ubuntu\n"); defer { h.cleanUp() }
        var report = h.run(["status"]).stdout
        #expect(record(report, "os") == "os\t\tx86_64")
        #expect(record(report, "system") == "system\tlinux\t")
        // With no file at MACMOSH_OS_RELEASE the script reads /usr/lib/os-release, a fixed path. This half holds only
        // where that file is missing too, as on a Mac.
        #expect(!FileManager.default.fileExists(atPath: "/usr/lib/os-release"))
        h.setEnvironment("MACMOSH_OS_RELEASE", h.home.appendingPathComponent("no-such-file").path)
        report = h.run(["status"]).stdout
        #expect(record(report, "os") == "os\t\tx86_64")
        #expect(record(report, "system") == "system\tlinux\t")
        #expect(lines(report).last == "end")
    }

    /// A tab, a carriage return or a newline in a value becomes a space, so each record stays one line with its
    /// fields where the app looks for them.
    @Test func theRecordsStayOneLineEach() throws {
        let h = try linuxHarness(osRelease: "ID=ubu\tntu\r\nVERSION_ID=\"24\t04\"\n"); defer { h.cleanUp() }
        try h.setStandIn("id-un", "al\tex\nsecond\n")
        let report = h.run(["status"]).stdout
        #expect(recordTypes(report) == ["macmosh-host", "os", "system", "console", "server", "linger", "tool", "tool",
                                        "end"], "\(report)")
        #expect(record(report, "os") == "os\t24 04\tx86_64")
        #expect(record(report, "system") == "system\tlinux\tubu ntu ")
        #expect(record(report, "console") == "console\tal ex second\tself")
    }

    // MARK: - Removal

    @Test func uninstallOnLinuxRemovesTheKeyAndFilesWithoutLaunchctl() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let file = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n",
                                           mode: 0o640)
        // A file where a Mac keeps its login agent: the Linux branch leaves it, since it runs none of the Mac lines.
        try FileManager.default.createDirectory(at: agentFile(h).deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try "".write(to: agentFile(h), atomically: true, encoding: .utf8)
        #expect(h.run(["start"]).exitCode == 0)
        try h.installScriptInHome()
        let r = h.run(["uninstall", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "key-lines-removed\t1\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "ssh-ed25519 \(keys[0]) first\n")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o640)
        #expect(h.standInCalls("stat").contains("-L -c %a \(file.path)"))
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
        #expect(FileManager.default.fileExists(atPath: agentFile(h).path))
        #expect(disableLingerCalls(h) == [])
        expectNoMacTool(h)
    }

    /// An authorized_keys that is a link: its mode is read through the link, so the file sshd then reads is not given
    /// the link's own mode, which is 777 on Linux (the stand-in stat answers so).
    @Test func uninstallOnLinuxKeepsTheModeOfALinkedAuthorizedKeys() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let dir = h.home.appendingPathComponent(".ssh")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("keys-elsewhere")
        try "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n"
            .write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        let link = dir.appendingPathComponent("authorized_keys")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let r = h.run(["uninstall", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "key-lines-removed\t1\n")
        #expect(try String(contentsOf: link, encoding: .utf8) == "ssh-ed25519 \(keys[0]) first\n")
        // The file sshd would read at that path, through a link if one is still there.
        let read = link.resolvingSymlinksInPath()
        let mode = try FileManager.default.attributesOfItem(atPath: read.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(h.standInCalls("stat").contains("-L -c %a \(link.path)"))
    }

    /// A mode that lets the group or others write becomes 600 on Linux, since sshd's StrictModes refuses such a file.
    @Test(arguments: [0o666, 0o620, 0o602])
    func uninstallOnLinuxLeavesNoAuthorizedKeysOthersCanWrite(mode: Int) throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let file = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n",
                                           mode: mode)
        let r = h.run(["uninstall", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(try String(contentsOf: file, encoding: .utf8) == "ssh-ed25519 \(keys[0]) first\n")
        let after = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(after == 0o600)
    }

    @Test func disableLingerRunsAfterTheKeyAndTheFilesAreGone() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        // The stand-in loginctl keeps what it found when it was asked to turn lingering off.
        try h.stub("loginctl", script: """
            echo "$*" >> "$HOME/loginctl.log"
            if [ "$1" = disable-linger ]; then
                cp "$HOME/.ssh/authorized_keys" "$HOME/keys-at-loginctl"
                if [ -e "$HOME/.macmosh/macmosh-host" ]; then echo present; else echo gone; fi > "$HOME/script-at-loginctl"
            fi
            exit 0
            """)
        _ = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n")
        #expect(h.run(["start"]).exitCode == 0)
        try h.installScriptInHome()
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "key-lines-removed\t1\n")
        #expect(disableLingerCalls(h) == ["disable-linger"])
        let keysThen = try String(contentsOf: h.home.appendingPathComponent("keys-at-loginctl"), encoding: .utf8)
        #expect(keysThen == "ssh-ed25519 \(keys[0]) first\n")
        #expect(try String(contentsOf: h.home.appendingPathComponent("script-at-loginctl"), encoding: .utf8) == "gone\n")
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
        expectNoMacTool(h)
    }

    @Test func aFailingDisableLingerStillExitsZeroAndSaysLingerOn() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        _ = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[1]) second\n")
        #expect(h.run(["start"]).exitCode == 0)
        try h.setStandIn("loginctl-fails", "")
        let r = h.run(["uninstall", "--disable-linger", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(lines(r.stdout) == ["key-lines-removed\t1", "linger on"])
        #expect(disableLingerCalls(h) == ["disable-linger"])
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
    }

    @Test func aRefusedUninstallLeavesLingerAlone() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let file = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[1]) second\n")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["uninstall", "--key", "AAAA", "--disable-linger"]).exitCode == 2)
        #expect(h.run(["uninstall", "--key", keys[1], "--keep-key", "--disable-linger"]).exitCode == 2)
        // A key that can't be removed: the folder of authorized_keys takes no new file. This relies on the folder's
        // mode, so it does not hold when the tests run as root.
        let dir = file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 1, "\(r.stderr)")
        #expect(r.stdout == "")
        #expect(FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh/tmux.conf").path))
        #expect(disableLingerCalls(h) == [])
    }

    @Test func keepKeyAndDisableLingerGoTogether() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let text = "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n"
        let file = try writeAuthorizedKeys(h, text)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        #expect(h.run(["start"]).exitCode == 0)
        let r = h.run(["uninstall", "--keep-key", "--disable-linger"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "")
        #expect(try Data(contentsOf: file) == Data(text.utf8))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date == before)
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
        #expect(disableLingerCalls(h) == ["disable-linger"])
        expectNoMacTool(h)
    }

    @Test func aMacTakesDisableLingerAndRunsNoLoginctl() throws {
        let h = try macHarness(); defer { h.cleanUp() }
        try h.stub("loginctl", script: "echo \"$*\" >> \"$HOME/loginctl.log\"; exit 0")
        let file = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n")
        #expect(h.run(["start"]).exitCode == 0)
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "key-lines-removed\t1\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "ssh-ed25519 \(keys[0]) first\n")
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
        #expect(h.standInCalls("loginctl") == [])
        #expect(h.standInCalls("launchctl").contains("bootout gui/\(getuid())/io.github.shariqh.macmosh.host"))
    }

    @Test func anUnknownOptionNamesAllThree() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let r = h.run(["uninstall", "--keep-key", "--linger"])
        #expect(r.exitCode == 2)
        #expect(r.stderr.contains("usage: uninstall --key <base64 key> | --keep-key [--disable-linger]"), "\(r.stderr)")
        // The script's usage list names the option too.
        let usage = h.run([])
        #expect(usage.exitCode == 2)
        #expect(usage.stderr.contains("  uninstall --key <base64 key> | --keep-key [--disable-linger]\n"), "\(usage.stderr)")
    }
}
}
