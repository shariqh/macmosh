import Foundation
import Testing

extension HostScriptTests {
/// The script's Linux branch (issue #225), run on this Mac with the stand-ins of `LinuxStandIns.swift` first on
/// PATH and a temporary os-release file. tmux is the real one. These tests show which commands the script runs on
/// Linux and what it does with their answers; they do not show what GNU or systemd tools print.
@Suite struct LinuxBranchTests {
    // Made-up keys, 68 characters of base64 each, as a real ed25519 key would be.
    private let keys = [
        "AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
        "AAAAC3NzaC1lZDI1NTE5AAAAIBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB",
    ]

    private func linuxHarness(osRelease: String = HostHarness.ubuntuOSRelease) throws -> HostHarness {
        let h = try HostHarness()
        try h.actAsLinux(osRelease: osRelease)
        return h
    }

    private func lines(_ text: String) -> [String] { text.split(separator: "\n").map(String.init) }

    /// The first field of every line of a report, in order.
    private func recordTypes(_ report: String) -> [String] {
        lines(report).map { String($0.split(separator: "\t", omittingEmptySubsequences: false)[0]) }
    }

    private func record(_ report: String, _ type: String) -> String? {
        lines(report).first { $0.hasPrefix(type + "\t") }
    }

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

    /// No macOS tool ran: not the login agent's `launchctl`, not the console's `stat -f %Su`, and none of
    /// `HostHarness.macOnlyTools`.
    private func expectNoMacTool(_ h: HostHarness, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(h.standInCalls("launchctl") == [], sourceLocation: sourceLocation)
        #expect(!h.standInCalls("stat").contains { $0.contains("%Su") }, sourceLocation: sourceLocation)
        for tool in HostHarness.macOnlyTools {
            #expect(h.standInCalls(tool) == [], "\(tool) ran", sourceLocation: sourceLocation)
        }
    }

    /// Runs `commands` in bash after loading the script's functions, with the harness's environment. The script
    /// runs its `version` subcommand while it loads (its last line runs `main "$@"`); that output is dropped.
    private func withFunctions(_ h: HostHarness, _ commands: String) throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let driver = h.home.appendingPathComponent("functions.sh")
        try ". '\(h.scriptURL.path)' version >/dev/null\n\(commands)\n".write(to: driver, atomically: true, encoding: .utf8)
        return h.shell("/bin/bash '\(driver.path)'")
    }

    private func writeAuthorizedKeys(_ h: HostHarness, _ text: String, mode: Int = 0o600) throws -> URL {
        let dir = h.home.appendingPathComponent(".ssh")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("authorized_keys")
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
        return file
    }

    // MARK: - The status report

    @Test func aServersReportHasOnlyTheRecordsAServerHas() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let report = h.run(["status"]).stdout
        #expect(recordTypes(report) == ["macmosh-host", "os", "system", "console", "server", "linger", "tool", "tool", "end"],
                "\(report)")
        #expect(lines(report).first == "macmosh-host\t1\t" + h.scriptVersion)
        #expect(record(report, "os") == "os\t24.04\tx86_64")
        #expect(record(report, "system") == "system\tlinux\tubuntu")
        #expect(record(report, "console") == "console\talex")
        #expect(record(report, "server") == "server\tdown")
        #expect(record(report, "linger") == "linger\tno")
        let tools = lines(report).filter { $0.hasPrefix("tool\t") }.map { $0.split(separator: "\t")[1] }
        #expect(tools == ["mosh-server", "tmux"])
        expectNoMacTool(h)
        #expect(h.standInCalls("loginctl") == ["show-user alex --property=Linger --value"])
    }

    @Test func aServersReportListsItsDesksWithNoKeychainCheck() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let report = h.run(["status"]).stdout
        #expect(record(report, "server") == "server\tup")
        #expect(lines(report).contains("desk\tDen\t1\t0"))
        #expect(lines(report).contains { $0.hasPrefix("def\tDen\t1\t0\t0\t") })
        #expect(record(report, "signins") == nil)
        #expect(lines(report).last == "end")
        expectNoMacTool(h)
    }

    @Test func aMacsReportSaysDarwinRightAfterItsOSLine() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let report = lines(h.run(["status"]).stdout)
        let os = try #require(report.firstIndex { $0.hasPrefix("os\t") })
        #expect(report[os + 1] == "system\tdarwin")
        #expect(report.filter { $0.hasPrefix("system\t") }.count == 1)
        // Everything a Mac reported before is still there.
        for type in ["console", "server", "signins", "filevault", "authrestart", "power", "battery", "home", "firewall",
                     "screensharing", "agent"] {
            #expect(report.contains { $0.hasPrefix(type + "\t") }, "no \(type) record")
        }
        #expect(report.contains { $0.hasPrefix("tool\tbrew\t") })
        #expect(!report.contains { $0.hasPrefix("linger\t") })
    }

    @Test func theSystemAndVersionComeFromOSRelease() throws {
        let file = """
            NAME="Ubuntu"
            ID_LIKE=debian
            VERSION_ID='22.04'
            ID="ubuntu"
            ID=second

            """
        let h = try linuxHarness(osRelease: file); defer { h.cleanUp() }
        let report = h.run(["status"]).stdout
        #expect(record(report, "os") == "os\t22.04\tx86_64")
        #expect(record(report, "system") == "system\tlinux\tubuntu")
    }

    @Test func anOSReleaseValueLosesOneLevelOfBackslashesAndKeepsItsRecordWhole() throws {
        let file = "ID=\"ub\\$un\\\\tu\"\nVERSION_ID=\"24\t04\"\n"
        let h = try linuxHarness(osRelease: file); defer { h.cleanUp() }
        let report = h.run(["status"]).stdout
        #expect(record(report, "system") == "system\tlinux\tub$un\\tu")
        #expect(record(report, "os") == "os\t24 04\tx86_64")
    }

    @Test func theOSReleaseFileIsReadNeverRun() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let proof = h.home.appendingPathComponent("ran")
        try h.actAsLinux(osRelease: "ID=$(touch '\(proof.path)')\nVERSION_ID=`touch '\(proof.path)'`\n")
        let report = h.run(["status"]).stdout
        #expect(record(report, "system") == "system\tlinux\t$(touch '\(proof.path)')")
        #expect(!FileManager.default.fileExists(atPath: proof.path))
    }

    @Test func aMissingKeyOrFileGivesAnEmptyField() throws {
        let h = try linuxHarness(osRelease: "NAME=Ubuntu\n"); defer { h.cleanUp() }
        var report = h.run(["status"]).stdout
        #expect(record(report, "os") == "os\t\tx86_64")
        #expect(record(report, "system") == "system\tlinux\t")
        // The script falls back to /usr/lib/os-release, a fixed path. This half depends on the machine: it holds
        // only where that file is missing, as on the Macs this ran on, where a missing file leaves both fields empty.
        h.setEnvironment("MACMOSH_OS_RELEASE", h.home.appendingPathComponent("no-such-file").path)
        report = h.run(["status"]).stdout
        #expect(record(report, "os") == "os\t\tx86_64")
        #expect(record(report, "system") == "system\tlinux\t")
        #expect(lines(report).last == "end")
    }

    @Test(arguments: [("yes\n", "yes"), ("no\n", "no"), ("maybe\n", "unknown"), ("", "unknown")])
    func lingerIsYesNoOrUnknown(answer: String, record expected: String) throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("linger", answer)
        #expect(record(h.run(["status"]).stdout, "linger") == "linger\t" + expected)
    }

    @Test func aFailingLoginctlGivesUnknown() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("linger", "yes\n")
        try h.setStandIn("loginctl-fails", "")
        #expect(record(h.run(["status"]).stdout, "linger") == "linger\tunknown")
    }

    // MARK: - Starting the desk server

    @Test func aDeskCommandStartsTheServerItselfAndReopensDesks() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(!serverUp(h))
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(isOpen(h, "Den"))
        // The server goes down, as at a restart; the next desk command starts it and brings Den back.
        _ = h.tmux(["kill-server"])
        try waitFor(seconds: 10) { !serverUp(h) }
        let second = h.run(["desk-new", "Loft", h.home.path])
        #expect(second.exitCode == 0, "\(second.stderr)")
        #expect(isOpen(h, "Den") && isOpen(h, "Loft"))
        #expect(hostLog(h).contains("start\tstarted"))
        expectNoMacTool(h)
    }

    @Test func nobodyAtTheScreenDoesNotStopADeskOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("id-un", "")
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(isOpen(h, "Den"))
        #expect(record(h.run(["status"]).stdout, "console") == "console\t")
    }

    @Test func aServerThatWillNotStartGivesTodaysMessage() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stub("tmux", script: "exit 1")
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 5)
        #expect(made.stderr == "The desk server didn't start.\n")
        expectNoMacTool(h)
    }

    @Test func restartServerNeedsNobodyAtTheScreenOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("id-un", "")
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let before = h.tmux(["display-message", "-p", "#{pid}"]).stdout
        let restarted = h.run(["restart-server", "--yes"])
        #expect(restarted.exitCode == 0, "\(restarted.stderr)")
        #expect(serverUp(h))
        #expect(h.tmux(["display-message", "-p", "#{pid}"]).stdout != before)
        // Den is marked to reopen, so it comes back with the new server.
        #expect(isOpen(h, "Den"))
        expectNoMacTool(h)
    }

    @Test func withLingerOnTheServerStartsThroughSystemdRun() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stubSystemdRun()
        try h.setStandIn("linger", "yes\n")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        let tmux = h.shell("command -v tmux").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let conf = h.home.appendingPathComponent(".macmosh/tmux.conf").path
        #expect(h.standInCalls("systemd-run") == ["--user --scope --quiet -- \(tmux) -u -L \(h.socket) -f \(conf) start-server"])
    }

    @Test func aFailingSystemdRunFallsBackToAPlainStart() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stubSystemdRun()
        try h.setStandIn("linger", "yes\n")
        try h.setStandIn("systemd-run-fails", "")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        #expect(h.standInCalls("systemd-run").count == 1)
    }

    @Test func aSystemdRunThatSucceedsWithNoServerFallsBackToAPlainStart() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stub("systemd-run", script: "echo \"$*\" >> \"$HOME/systemd-run.log\"; exit 0")
        try h.setStandIn("linger", "yes\n")
        #expect(!serverUp(h))
        #expect(h.run(["start"]).exitCode == 0)
        #expect(serverUp(h))
        #expect(h.standInCalls("systemd-run").count == 1)
    }

    @Test func withoutLingerOrSystemdRunTheStartIsPlain() throws {
        let off = try linuxHarness(); defer { off.cleanUp() }
        try off.stubSystemdRun()
        #expect(off.run(["start"]).exitCode == 0)
        #expect(serverUp(off))
        #expect(off.standInCalls("systemd-run") == [])

        // Lingering on, but no systemd-run on PATH (this Mac has none). This half asserts only the plain start's
        // result; on the base branch it passes too.
        let missing = try linuxHarness(); defer { missing.cleanUp() }
        try missing.setStandIn("linger", "yes\n")
        #expect(missing.run(["start"]).exitCode == 0)
        #expect(serverUp(missing))
    }

    // MARK: - Desks

    @Test func aDeskWhoseLastShellExitsIsRemovedWithNobodyAtTheScreen() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("id-un", "")
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        _ = h.tmux(["send-keys", "-t", "=Den:", "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", "=Den:", "Enter"])
        try waitFor(seconds: 30) { !defined(h, "Den") }
        #expect(hostLog(h).contains("desk-closed\tremoved Den: its last shell exited"))
    }

    @Test func aStaleLockIsAgedWithGNUStat() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let lock = h.home.appendingPathComponent(".macmosh/lock")
        try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: lock.path)
        let made = h.run(["desk-new", "Den", h.home.path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(h.standInCalls("stat").contains("-c %Y \(lock.path)"))
    }

    @Test func theSystemToolHelpersTakeTheirLinuxForms() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.stub("xcode-select", script: "echo \"$*\" >> \"$HOME/xcode-select.log\"; exit 2")
        // Process 1 has no terminal: the stand-in ps prints "?" for it, and the helper gives the caller "??".
        let out = try withFunctions(h, """
            printf 'shell %s\\n' "$(mm_default_shell)"
            printf 'tty [%s]\\n' "$(mm_ps_tty 1 | tr -d ' ')"
            mm_ps_all | head -n 1 | awk '{ print "fields", NF }'
            if mm_git_placeholder_ok; then echo "placeholder ok"; else echo "placeholder refused"; fi
            """)
        #expect(out.stdout == "shell /bin/bash\ntty [??]\nfields 2\nplaceholder ok\n", "\(out.stderr)")
        #expect(h.standInCalls("ps").contains("-o tty= -p 1"))
        #expect(h.standInCalls("ps").contains("-A -o pid=,ppid="))
        #expect(h.standInCalls("xcode-select") == [])
    }

    @Test func aMacsHelpersAreUnchanged() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("xcode-select", script: "exit 2")
        let out = try withFunctions(h, """
            printf 'shell %s\\n' "$(mm_default_shell)"
            if mm_git_placeholder_ok; then echo "placeholder ok"; else echo "placeholder refused"; fi
            """)
        #expect(out.stdout == "shell /bin/zsh\nplaceholder refused\n", "\(out.stderr)")
    }

    /// The Linux form of DeskViewTests.openingATabLeavesAHooksJobAlone: a job the desk server runs for a hook has
    /// no terminal, which procps is expected to show as "?" (unverified), and must not get a hang-up.
    @Test func openingATabLeavesAHooksJobAloneOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let proof = h.home.appendingPathComponent("hook-ran")
        #expect(h.tmux(["set-hook", "-g", "session-created", "run-shell -b 'sleep 1; touch \"\(proof.path)\"'"]).exitCode == 0)
        try h.startClient("one", ["/bin/bash", h.scriptURL.path, "attach", "--new-window", "Den"])
        try waitFor(seconds: 30) { h.clients().count == 1 }
        try waitFor(seconds: 10) { FileManager.default.fileExists(atPath: proof.path) }
        #expect(FileManager.default.fileExists(atPath: proof.path))
        // The hook's job reached the terminal check, so the "?" answer was read.
        #expect(h.standInCalls("ps").contains { $0.hasPrefix("-o tty= -p ") })
        #expect(h.standInCalls("ps").contains("-A -o pid=,ppid="))
        #expect(!h.standInCalls("ps").contains("-axo pid=,ppid="))
    }

    @Test func aCloneMayUseTheGitAtUsrBinOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let git = h.home.appendingPathComponent("fake-usr-bin/git")
        try FileManager.default.createDirectory(at: git.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/bash\necho ran >> \"$HOME/placeholder.log\"\n".write(to: git, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path)
        h.setEnvironment("MACMOSH_GIT_PLACES", git.deletingLastPathComponent().path)
        h.setEnvironment("MACMOSH_GIT_PLACEHOLDER", git.path)
        try h.stub("xcode-select", script: "echo \"$*\" >> \"$HOME/xcode-select.log\"; exit 2")
        _ = h.run(["start"])
        let made = h.run(["desk-new", "Den", "~/Development/garden", "--clone", "file://" + h.home.appendingPathComponent("src/garden").path])
        #expect(made.exitCode == 0, "\(made.stderr)")
        #expect(h.standInCalls("xcode-select") == [])
    }

    // MARK: - The login agent and removal

    @Test func installAgentWritesNothingOnLinux() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["install-agent"]).exitCode == 0)
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent("Library").path))
        expectNoMacTool(h)
    }

    @Test func uninstallOnLinuxRemovesTheKeyAndFilesWithoutLaunchctl() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        let text = "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n"
        let file = try writeAuthorizedKeys(h, text, mode: 0o640)
        _ = h.run(["start"])
        let r = h.run(["uninstall", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "")
        #expect(try String(contentsOf: file, encoding: .utf8) == "ssh-ed25519 \(keys[0]) first\n")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o640)
        #expect(h.standInCalls("stat").contains("-c %a \(file.path)"))
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh").path))
        #expect(!h.standInCalls("loginctl").contains { $0.hasPrefix("disable-linger") })
        expectNoMacTool(h)
    }

    @Test func disableLingerRunsAfterTheKeyAndTheFilesAreGone() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        // The stand-in loginctl keeps what it found when it ran.
        try h.stub("loginctl", script: """
            echo "$*" >> "$HOME/loginctl.log"
            if [ "$1" = disable-linger ]; then
                cp "$HOME/.ssh/authorized_keys" "$HOME/keys-at-loginctl"
                if [ -e "$HOME/.macmosh" ]; then echo present; else echo gone; fi > "$HOME/folder-at-loginctl"
            fi
            exit 0
            """)
        _ = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[0]) first\nssh-ed25519 \(keys[1]) second\n")
        _ = h.run(["start"])
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "")
        // start asked loginctl for lingering too; only disable-linger counts here.
        #expect(h.standInCalls("loginctl").filter { $0.hasPrefix("disable-linger") } == ["disable-linger"])
        let keysThen = try String(contentsOf: h.home.appendingPathComponent("keys-at-loginctl"), encoding: .utf8)
        #expect(keysThen == "ssh-ed25519 \(keys[0]) first\n")
        #expect(try String(contentsOf: h.home.appendingPathComponent("folder-at-loginctl"), encoding: .utf8) == "gone\n")
    }

    @Test func aFailingDisableLingerStillExitsZeroAndSaysLingerOn() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        try h.setStandIn("loginctl-fails", "")
        _ = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[1]) second\n")
        let r = h.run(["uninstall", "--disable-linger", "--key", keys[1]])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "linger on\n")
        #expect(h.standInCalls("loginctl") == ["disable-linger"])
    }

    @Test func aRefusedUninstallLeavesLingerAlone() throws {
        let h = try linuxHarness(); defer { h.cleanUp() }
        #expect(h.run(["uninstall", "--key", "AAAA", "--disable-linger"]).exitCode == 2)
        // A key that can't be removed: the folder of authorized_keys takes no new file. This relies on the
        // folder's mode, so it does not hold when the tests run as root.
        let file = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[1]) second\n")
        let dir = file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        _ = h.run(["start"])
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 1)
        #expect(FileManager.default.fileExists(atPath: h.home.appendingPathComponent(".macmosh/tmux.conf").path))
        #expect(!h.standInCalls("loginctl").contains { $0.hasPrefix("disable-linger") })
    }

    @Test func aMacTakesDisableLingerAndRunsNoLoginctl() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("loginctl", script: "echo \"$*\" >> \"$HOME/loginctl.log\"; exit 0")
        _ = try writeAuthorizedKeys(h, "ssh-ed25519 \(keys[1]) second\n")
        let r = h.run(["uninstall", "--key", keys[1], "--disable-linger"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "")
        #expect(h.standInCalls("loginctl") == [])
        #expect(h.standInCalls("launchctl").contains("bootout gui/\(getuid())/io.github.shariqh.macmosh.host"))
    }
}
}
