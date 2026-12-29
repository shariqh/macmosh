import Foundation
import Testing

extension HostScriptTests {
@Suite struct StatusReportTests {
    @Test func reportStartsWithTheHeaderAndEndsWithEnd() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let lines = h.run(["status"]).stdout.split(separator: "\n").map(String.init)
        #expect(lines.first == "macmosh-host\t1\t" + h.scriptVersion)
        #expect(lines.last == "end")
    }

    @Test func serverIsDownBeforeStart() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let out = h.run(["status"]).stdout
        #expect(out.contains("\nserver\tdown\n"))
        #expect(out.contains("\nsignins\tunknown\n"))
    }

    @Test func startKeepsAServerWithNoDesks() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.tmux(["list-sessions"]).exitCode == 0)
        #expect(h.run(["status"]).stdout.contains("\nserver\tup\n"))
    }

    @Test func signInsFollowTheKeychainCheck() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("security", script: "exit 0")
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["status"]).stdout.contains("\nsignins\tok\n"))
        try h.stub("security", script: "exit 36")
        #expect(h.run(["status"]).stdout.contains("\nsignins\toff\n"))
    }

    @Test func powerComesFromTheACSection() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("pmset", script: """
            if [ "$1 $2" = "-g custom" ]; then
            cat <<'OUT'
            Battery Power:
             lowpowermode         0
             sleep                1
             womp                 0
            AC Power:
             lowpowermode         0
             sleep                0
             womp                 1
            OUT
            fi
            """)
        #expect(h.run(["status"]).stdout
            .contains("\npower\tsleep=0\twomp=1\tautorestart=-\tdisablesleep=-\n"))
    }

    /// A stand-in `pmset` whose plain `pmset -g` prints `lines` (as recorded on macOS 27.3, the
    /// setting's own line is ` SleepDisabled`, two tabs, then the number). `pmset -g custom` lists
    /// the AC Power section and never the lid setting.
    private func stubPmset(_ h: HostHarness, plain lines: String) throws {
        try h.stub("pmset", script: """
            case "$*" in
            "-g custom")
            cat <<'OUT'
            AC Power:
             lowpowermode         0
             sleep                0
             womp                 1
            OUT
            ;;
            "-g")
            printf 'System-wide power settings:\\n'
            \(lines)
            printf 'Currently in use:\\n'
            printf ' standby              1\\n'
            ;;
            esac
            """)
    }

    @Test func lidSettingComesFromPlainPmsetWhenOn() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubPmset(h, plain: "printf ' SleepDisabled\\t\\t1\\n'")
        #expect(h.run(["status"]).stdout
            .contains("\npower\tsleep=0\twomp=1\tautorestart=-\tdisablesleep=1\n"))
    }

    @Test func lidSettingIsZeroWhenPmsetListsZero() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubPmset(h, plain: "printf ' SleepDisabled\\t\\t0\\n'")
        #expect(h.run(["status"]).stdout
            .contains("\npower\tsleep=0\twomp=1\tautorestart=-\tdisablesleep=0\n"))
    }

    @Test func lidSettingIsADashWhenPmsetHasNoLine() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubPmset(h, plain: "true")
        #expect(h.run(["status"]).stdout
            .contains("\npower\tsleep=0\twomp=1\tautorestart=-\tdisablesleep=-\n"))
    }

    @Test func lidSettingIgnoresOtherLinesThatMentionSleep() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubPmset(h, plain: "printf ' sleep                0\\n SleepDisabledSoon\\t\\t1\\n'")
        #expect(h.run(["status"]).stdout.contains("disablesleep=-\n"))
    }

    @Test func batteryOnALaptop() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("pmset", script: """
            if [ "$1 $2" = "-g batt" ]; then
            printf "Now drawing from 'AC Power'\\n"
            printf " -InternalBattery-0 (id=1234567)\\t76%%; AC attached; not charging present: true\\n"
            fi
            """)
        #expect(h.run(["status"]).stdout.contains("\nbattery\tpresent\tac\t76\n"))
    }

    @Test func batteryOnADesktop() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("pmset", script: """
            if [ "$1 $2" = "-g batt" ]; then
            printf "Now drawing from 'AC Power'\\n"
            fi
            """)
        #expect(h.run(["status"]).stdout.contains("\nbattery\tabsent\tac\t-\n"))
    }

    @Test func rootAtTheConsoleMeansNobody() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("stat", script: "echo root")
        #expect(h.run(["status"]).stdout.contains("\nconsole\t\n"))
        try h.stub("stat", script: "echo alex")
        #expect(h.run(["status"]).stdout.contains("\nconsole\talex\t"))
    }

    /// Another account at the screen gives this one no login session for its desk server (issue 294). The
    /// harness's `id -un` answers tester.
    @Test func theConsoleLineSaysWhetherTheScreenIsThisAccounts() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["status"]).stdout.contains("\nconsole\ttester\tself\n"))
        try h.stub("stat", script: "echo alex")
        #expect(h.run(["status"]).stdout.contains("\nconsole\talex\tother\n"))
    }

    @Test func fileVaultAndAuthRestart() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("fdesetup", script: """
            case "$1" in
              status) echo "FileVault is On." ;;
              supportsauthrestart) echo true ;;
            esac
            """)
        let out = h.run(["status"]).stdout
        #expect(out.contains("\nfilevault\ton\n"))
        #expect(out.contains("\nauthrestart\tyes\n"))
    }

    @Test func homeLine() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("route", script: "printf '   route to: default\\n  interface: en0\\n'")
        try h.stub("ipconfig", script: """
            case "$1 $2 $3" in
              "getifaddr en0 ") echo 192.168.1.20 ;;
              "getoption en0 subnet_mask") echo 255.255.255.0 ;;
              *) exit 1 ;;
            esac
            """)
        try h.stub("scutil", script: "echo workhorse")
        #expect(h.run(["status"]).stdout.contains("\nhome\t192.168.1.20\t24\tworkhorse.local\n"))
    }

    @Test func homeIsNeverTheTailscaleAddress() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("route", script: "printf '  interface: utun4\\n'")
        try h.stub("ipconfig", script: """
            case "$1 $2 $3" in
              "getifaddr utun4 ") echo 100.101.102.103 ;;
              "getifaddr en0 ") echo 192.168.1.20 ;;
              "getoption en0 subnet_mask") echo 255.255.255.0 ;;
              *) exit 1 ;;
            esac
            """)
        try h.stub("scutil", script: "echo workhorse")
        #expect(h.run(["status"]).stdout.contains("\nhome\t192.168.1.20\t24\tworkhorse.local\n"))

        // The same when the route names a normal interface that happens to hold a Tailscale address.
        try h.stub("route", script: "printf '  interface: en5\\n'")
        try h.stub("ipconfig", script: """
            case "$1 $2 $3" in
              "getifaddr en5 ") echo 100.64.0.9 ;;
              "getifaddr en0 ") echo 192.168.1.20 ;;
              "getoption en0 subnet_mask") echo 255.255.255.0 ;;
              *) exit 1 ;;
            esac
            """)
        #expect(h.run(["status"]).stdout.contains("\nhome\t192.168.1.20\t24\tworkhorse.local\n"))
    }

    @Test func aFixedAddressStillGivesAPrefixLength() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("route", script: "printf '  interface: en0\\n'")
        try h.stub("ipconfig", script: """
            case "$1 $2 $3" in
              "getifaddr en0 ") echo 10.0.4.7 ;;
              *) exit 1 ;;
            esac
            """)
        try h.stub("ifconfig", script: "printf '\\tinet 10.0.4.7 netmask 0xfffff800 broadcast 10.0.7.255\\n'")
        try h.stub("scutil", script: "echo workhorse")
        #expect(h.run(["status"]).stdout.contains("\nhome\t10.0.4.7\t21\tworkhorse.local\n"))
    }

    @Test func firewallFollowsSocketFilterFirewall() throws {
        // The script calls the tool by its full path, so only the text it prints can be checked here:
        // the real tool is read-only. The mapping itself is checked on whatever the Mac prints.
        let h = try HostHarness(); defer { h.cleanUp() }
        let out = h.run(["status"]).stdout
        let line = out.split(separator: "\n").first { $0.hasPrefix("firewall\t") }
        #expect(["firewall\ton", "firewall\toff", "firewall\tunknown"].contains(line.map(String.init) ?? ""))
    }

    @Test func screenSharingFollowsLaunchctl() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("launchctl", script: #"echo '\#t"com.apple.screensharing" => enabled'"#)
        #expect(h.run(["status"]).stdout.contains("\nscreensharing\ton\n"))
        try h.stub("launchctl", script: #"echo '\#t"com.apple.screensharing" => disabled'"#)
        #expect(h.run(["status"]).stdout.contains("\nscreensharing\toff\n"))
        // The default stand-in prints nothing and exits 1.
        let fresh = try HostHarness(); defer { fresh.cleanUp() }
        #expect(fresh.run(["status"]).stdout.contains("\nscreensharing\tunknown\n"))
    }

    @Test func aNewHarnessHidesTheRealLaunchctl() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let found = h.shell("command -v launchctl").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(found.hasPrefix(h.stubFolder.path))
        let stat = h.shell("command -v stat").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(stat.hasPrefix(h.stubFolder.path))
        // A status check reaches the stand-in, which keeps a log.
        _ = h.run(["status"])
        let log = try String(contentsOf: h.home.appendingPathComponent("launchctl.log"), encoding: .utf8)
        #expect(log.contains("print-disabled system"))
    }

    @Test func yourOwnTmuxSettingsWin() throws {
        // Without the file: the defaults.
        do {
            let h = try HostHarness(); defer { h.cleanUp() }
            #expect(h.run(["start"]).exitCode == 0)
            #expect(h.tmux(["show-options", "-gv", "history-limit"]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines) == "50000")
            #expect(h.tmux(["show-options", "-gv", "mouse"]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines) == "on")
        }
        // ~/.tmux.conf.
        do {
            let h = try HostHarness(); defer { h.cleanUp() }
            try "set -g history-limit 1234\n".write(to: h.home.appendingPathComponent(".tmux.conf"),
                                                    atomically: true, encoding: .utf8)
            #expect(h.run(["start"]).exitCode == 0)
            #expect(h.tmux(["show-options", "-gv", "history-limit"]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines) == "1234")
        }
        // ~/.config/tmux/tmux.conf.
        do {
            let h = try HostHarness(); defer { h.cleanUp() }
            let folder = h.home.appendingPathComponent(".config/tmux")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "set -g history-limit 1234\n".write(to: folder.appendingPathComponent("tmux.conf"),
                                                    atomically: true, encoding: .utf8)
            #expect(h.run(["start"]).exitCode == 0)
            #expect(h.tmux(["show-options", "-gv", "history-limit"]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines) == "1234")
        }
    }

    @Test func theWrittenTmuxConfHasTheDocumentedLines() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        let conf = try String(contentsOf: h.home.appendingPathComponent(".macmosh/tmux.conf"), encoding: .utf8)
        let expected = """
            # MacMosh defaults. Your own tmux settings are loaded next, so your settings win,
            # except the two after them that desks need: the server stays up with no desk open,
            # and a desk stays open when its last terminal leaves.
            set -g mouse on
            set -g history-limit 50000
            # Copying with the mouse reaches the clipboard of the Mac you sit at, also through mosh.
            set -as terminal-overrides ',xterm*:Ms=\\E]52;c%p1%.0s;%p2%s\\007'
            source-file -q "\(h.home.path)/.config/tmux/tmux.conf"
            set -s exit-empty off
            set -g destroy-unattached off

            """
        #expect(conf == expected)
        // The file is written to a temporary name and moved into place (issue #225), and no temporary file stays.
        let names = try FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".macmosh").path)
        #expect(!names.contains { $0.hasPrefix("tmux.conf.") }, "\(names)")
    }

    /// A folder where tmux.conf goes can't be written over: start says so and stops, and leaves no temporary file
    /// in either folder.
    @Test func aFolderInPlaceOfTmuxConfIsCannotWrite() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let folder = h.home.appendingPathComponent(".macmosh")
        let conf = folder.appendingPathComponent("tmux.conf")
        try FileManager.default.createDirectory(at: conf, withIntermediateDirectories: true)
        let r = h.run(["start"])
        #expect(r.exitCode == 5)
        #expect(r.stderr.contains("macmosh-host: cannot write \(folder.path)/tmux.conf\n"), "\(r.stderr)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: conf.path) == [])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!names.contains { $0.hasPrefix("tmux.conf.") }, "\(names)")
    }

    /// What `show-options -gv terminal-overrides` prints, one entry per line.
    private func terminalOverrides(_ h: HostHarness) -> String {
        h.tmux(["show-options", "-gv", "terminal-overrides"]).stdout
    }

    /// The entry MacMosh adds, as tmux prints it (show-options -v prints the backslashes as they are, and drops the leading comma).
    private static let msEntry = #"xterm*:Ms=\E]52;c%p1%.0s;%p2%s\007"#

    /// The lines of terminal-overrides that set Ms.
    private func msLines(_ h: HostHarness) -> [String] {
        terminalOverrides(h).split(separator: "\n").map(String.init).filter { $0.contains("Ms=") }
    }

    private func count(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    @Test func startPutsTheCopyEntryIntoTheServerOnce() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        #expect(msLines(h) == [Self.msEntry])
        // start runs often; the entry is not added again.
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["start"]).exitCode == 0)
        let after = terminalOverrides(h)
        #expect(count(of: Self.msEntry, in: after) == 1)
        #expect(count(of: "Ms=", in: after) == 1)
    }

    @Test func aRunningServerWithoutTheEntryGetsItAtTheNextStart() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        // A server started by an older script has no such entry.
        _ = h.tmux(["set-option", "-g", "terminal-overrides", ""])
        #expect(count(of: "Ms=", in: terminalOverrides(h)) == 0)
        #expect(h.run(["start"]).exitCode == 0)
        #expect(count(of: Self.msEntry, in: terminalOverrides(h)) == 1)
    }

    @Test func yourOwnCopyEntryIsKept() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try #"set -g terminal-overrides '*:Ms=\E]52;s0;%p2%s\007'"#.appending("\n")
            .write(to: h.home.appendingPathComponent(".tmux.conf"), atomically: true, encoding: .utf8)
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["start"]).exitCode == 0)
        let after = terminalOverrides(h)
        #expect(count(of: #"*:Ms=\E]52;s0;%p2%s\007"#, in: after) == 1)
        #expect(count(of: "Ms=", in: after) == 1)
        #expect(count(of: Self.msEntry, in: after) == 0)
    }

    @Test func yourOwnAppendedCopyEntryComesAfterOursAndNothingMoreIsAdded() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        // The common snippet: it appends an Ms entry that still sends an empty selection.
        try #"set -as terminal-overrides ',xterm*:Ms=\E]52;%p1%s;%p2%s\007'"#.appending("\n")
            .write(to: h.home.appendingPathComponent(".tmux.conf"), atomically: true, encoding: .utf8)
        let theirs = #"xterm*:Ms=\E]52;%p1%s;%p2%s\007"#
        #expect(h.run(["start"]).exitCode == 0)
        // Both are there, theirs after ours, so theirs is the one tmux uses.
        #expect(msLines(h) == [Self.msEntry, theirs])
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.run(["start"]).exitCode == 0)
        #expect(msLines(h) == [Self.msEntry, theirs])
    }

    @Test func startTwiceLeavesTheServerAlone() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        _ = h.tmux(["new-session", "-d", "-s", "keepme"])
        #expect(h.run(["start"]).exitCode == 0)
        #expect(h.tmux(["has-session", "-t", "=keepme"]).exitCode == 0)
    }

    @Test func desksAndTheirWindowsAreListed() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        _ = h.tmux(["new-session", "-d", "-s", "website", "-n", "zsh"])
        _ = h.tmux(["new-window", "-t", "=website:", "-n", "vim"])
        let out = h.run(["status"]).stdout
        #expect(out.contains("\ndesk\twebsite\t2\t0\nwindow\twebsite\t0\tzsh\nwindow\twebsite\t1\tvim\n"))
    }

    @Test func aSessionWithABadNameIsLeftOut() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        _ = h.tmux(["new-session", "-d", "-s", "has space"])
        _ = h.tmux(["new-session", "-d", "-s", "good_name-1"])
        let out = h.run(["status"]).stdout
        #expect(out.contains("\ndesk\tgood_name-1\t1\t0\n"))
        #expect(!out.contains("has space"))
    }

    @Test func definitionsComeFromDesksTsv() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let folder = h.home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "website\t1\t0\t1\t/Users/alex/Development/website\tnpm run dev\nplain\t0\t1\t0\t/Users/alex\t\n"
            .write(to: folder.appendingPathComponent("desks.tsv"), atomically: true, encoding: .utf8)
        let out = h.run(["status"]).stdout
        #expect(out.contains("\ndef\twebsite\t1\t0\t1\t/Users/alex/Development/website\tnpm run dev\n"))
        #expect(out.contains("\ndef\tplain\t0\t1\t0\t/Users/alex\t\n"))
    }

    @Test func definitionsFromBeforePermanentAreReportedAsNotPermanent() throws {
        // Lines written before script 0.5.0 have five fields. The report gives every line all six.
        let h = try HostHarness(); defer { h.cleanUp() }
        let folder = h.home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "website\t1\t0\t/Users/alex/Development/website\tnpm run dev\nplain\t0\t1\t/Users/alex\t\nbare\t1\t0\t/b\n"
            .write(to: folder.appendingPathComponent("desks.tsv"), atomically: true, encoding: .utf8)
        let out = h.run(["status"]).stdout
        #expect(out.contains("\ndef\twebsite\t1\t0\t0\t/Users/alex/Development/website\tnpm run dev\n"))
        #expect(out.contains("\ndef\tplain\t0\t1\t0\t/Users/alex\t\n"))
        #expect(out.contains("\ndef\tbare\t1\t0\t0\t/b\t\n"))
    }

    @Test func definitionsWithABadNameAreLeftOut() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let folder = h.home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "bad name\t0\t0\t/tmp\t\ngood\t0\t0\t/tmp\t\n"
            .write(to: folder.appendingPathComponent("desks.tsv"), atomically: true, encoding: .utf8)
        let out = h.run(["status"]).stdout
        #expect(out.contains("\ndef\tgood\t"))
        #expect(!out.contains("bad name"))
    }

    @Test func aLongLogIsCutBack() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let folder = h.home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let line = "2026-01-01T00:00:00+0000\tstatus\tok\n"
        try String(repeating: line, count: 40_000)
            .write(to: folder.appendingPathComponent("host.log"), atomically: true, encoding: .utf8)
        #expect(h.run(["version"]).exitCode == 0)
        let log = try String(contentsOf: folder.appendingPathComponent("host.log"), encoding: .utf8)
        #expect(log.split(separator: "\n").count <= 2001)
        #expect(log.contains("\tversion\t"))
    }

    @Test func toolsAreReported() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("brew", script: "exit 0")
        try h.stub("mosh-server", script: "echo 'mosh-server (mosh 1.4.0) [build mosh 1.4.0]' >&2")
        let out = h.run(["status"]).stdout
        let stubs = h.stubFolder.path
        #expect(out.contains("\ntool\tbrew\t\(stubs)/brew\t-\n"))
        #expect(out.contains("\ntool\tmosh-server\t\(stubs)/mosh-server\t1.4.0\n"))
        #expect(out.contains("\ntool\ttmux\t/"))
    }

    @Test func agentIsMissingUntilItsFileExists() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["status"]).stdout.contains("\nagent\tmissing\n"))
        let folder = h.home.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "x".write(to: folder.appendingPathComponent("io.github.shariqh.macmosh.host.plist"),
                      atomically: true, encoding: .utf8)
        #expect(h.run(["status"]).stdout.contains("\nagent\tinstalled\n"))
    }

    @Test func versionAndUsage() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let version = h.run(["version"])
        #expect(version.exitCode == 0)
        #expect(version.stdout == h.scriptVersion + "\n")
        #expect(version.stdout == "0.18.0\n")
        let usage = h.run([])
        #expect(usage.exitCode == 2)
        #expect(usage.stderr.contains("attach [--cc] [--window @<id> | --new-window] [--label <word>] [--dry-run] <desk>"))
        #expect(usage.stderr.contains("window-name <desk> <window id> <name> | --auto"))
        #expect(usage.stderr.contains("Without --cc, the tab's title is the"))
        #expect(usage.stderr.contains("name of the window it shows, or the desk's name when the window has no name"))
        #expect(usage.stderr.contains("[--window-name <name>]"))
        #expect(usage.stderr.contains("desk-new <name> <folder> --clone <address> [--no-reopen] [--permanent] [--window-name <name>]"))
        #expect(h.run(["nonsense"]).exitCode == 2)
    }

    /// The forms in which the script may name tmux. Since 0.17.0 it runs the tmux in use, "$MM_TMUX" (issue #261),
    /// and looks tmux up only to find it.
    private static let allowedTmuxForms = [
        #"command "${MM_TMUX:-tmux}" -u -L "$MACMOSH_SOCKET""#,
        #"exec "${MM_TMUX:-tmux}" -L "$MACMOSH_SOCKET""#,
        "command -v tmux",
        "mm_tool_record tmux ",       // the name of a report line, not a command
        "Your own tmux settings",     // the comment line written into tmux.conf
        // The two below are exact pieces, each everything on its line but the indent: the check cuts an allowed piece
        // out of the line and scans what is left, so a tmux call added elsewhere on that line is still caught.
        // Uninstall's file names for the tmux MacMosh got (issue #261).
        #""$MACMOSH_HOME/tools/bin/tmux" "$MACMOSH_HOME/tools/bin/tmux.next" "$MACMOSH_HOME"/tools/bin/tmux.new-* \"#,
        // start's move of a newer tmux into place (issue #261, "Later: new pins").
        #"if ! mv -f "$next" "$MACMOSH_HOME/tools/bin/tmux" 2>/dev/null; then"#,
        // A server's start through systemd-run when lingering is on (issue #225): mm_tmux is a shell function, so
        // systemd-run is given the tmux in use itself, with the same -u and socket as mm_tmux.
        #"systemd-run --user --scope --quiet -- "$MM_TMUX" -u -L "$MACMOSH_SOCKET""#,
    ]

    /// The lines of a script that run tmux outside the allowed forms, so outside `mm_tmux`.
    private static func tmuxCallsOutsideTheSocket(in text: String) throws -> [String] {
        let allowed = allowedTmuxForms
        // A `/` before tmux ends a path, as in /opt/homebrew/bin/tmux, so it counts as a boundary.
        // A `/` after it does not: `.../.config}/tmux/tmux.conf` names a folder, not a call.
        let word = try Regex(#"(^|[^A-Za-z0-9_.-])tmux($|[^A-Za-z0-9_./-])"#)
        var offenders: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            var rest = String(line)
            for pattern in allowed { rest = rest.replacingOccurrences(of: pattern, with: "") }
            if rest.contains(word) { offenders.append(String(line)) }
        }
        return offenders
    }

    @Test func everyTmuxCallNamesTheSocket() throws {
        let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        let offenders = try Self.tmuxCallsOutsideTheSocket(in: text)
        #expect(offenders.isEmpty, "tmux run outside the allowed forms: \(offenders)")
        // A run of "$MM_TMUX" has no word tmux in it, so it is checked on its own.
        let usesOfTheTmuxInUse = try Self.usesOfTheTmuxInUse(in: text, apartFrom: Self.allowedTmuxForms)
        #expect(usesOfTheTmuxInUse.isEmpty, "MM_TMUX used outside the allowed forms: \(usesOfTheTmuxInUse)")
        #expect(text.contains("mm_tmux() { command \"${MM_TMUX:-tmux}\" -u -L \"$MACMOSH_SOCKET\" \"$@\"; }"))
        // The two lines that hand the terminal over are the only `exec` of tmux in the script.
        #expect(text.components(separatedBy: #"exec "${MM_TMUX:-tmux}" -L "$MACMOSH_SOCKET""#).count - 1 == 2)
        #expect(!text.contains("exec tmux"))
        // Only `cmd_start` starts the desk server: the `start` subcommand, and on Linux also any desk command that
        // finds the server down, through mm_require_server. tmux's start-server appears on two lines: the plain start,
        // through mm_tmux, which names the socket, and a server's start through systemd-run (issue #225), which names
        // it itself. Both are in the two functions that start the server's process; mm_start_server_process has one
        // caller, inside `cmd_start`, and mm_linux_start_server one, inside mm_start_server_process.
        // (The subcommand `restart-server` ends in the same letters, so it is not counted.)
        let startServer = try Regex(#"(^|[^A-Za-z0-9_-])start-server"#)
        #expect(text.matches(of: startServer).count == 2)
        let code = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("#") }
        let startLines = code.filter { $0.contains(startServer) }
        #expect(startLines.count == 2)
        for line in startLines {
            #expect(line.hasPrefix("mm_tmux ") || line.contains(#" -u -L "$MACMOSH_SOCKET" "#), "\(line)")
        }
        let starters = try HostHarness.scriptFunctions(["mm_start_server_process", "mm_linux_start_server"])
        #expect(starters.matches(of: startServer).count == 2)
        func callers(_ name: String) -> [String] { code.filter { $0.contains(name) && !$0.hasPrefix("\(name)() {") } }
        #expect(callers("mm_start_server_process") == ["mm_start_server_process"])
        let startBody = try #require(text.components(separatedBy: "cmd_start() {\n").last?
            .components(separatedBy: "\n}\n").first)
        #expect(startBody.contains("\n    mm_start_server_process\n"))
        #expect(callers("mm_linux_start_server").count == 1)
        #expect(try HostHarness.scriptFunctions(["mm_start_server_process"]).contains("mm_linux_start_server"))
    }

    /// The lines that set or test MM_TMUX, the tmux in use (issue #261), in `mm_find_tmux`, `mm_record_tmux` and the
    /// tool record, which takes it as `path` and runs only `"$path" -V`. Any other line that names the variable runs it.
    private static let linesThatSetOrTestTheTmuxInUse: Set<String> = [
        #"MM_TMUX="""#,
        #"IFS= read -r MM_TMUX 2>/dev/null < "$MM_TMUX_RECORD""#,
        #"case "$MM_TMUX" in"#,
        #"/*) if [ ! -f "$MM_TMUX" ] || [ ! -x "$MM_TMUX" ]; then MM_TMUX=""; fi ;;"#,
        #"*) MM_TMUX="" ;;"#,
        #"[ -n "$MM_TMUX" ] || MM_TMUX=$(command -v tmux 2>/dev/null)"#,
        #"MM_TMUX=$(command -v tmux 2>/dev/null)"#,
        #"if printf '%s\n' "$MM_TMUX" > "$tmp" 2>/dev/null && mv -f "$tmp" "$MM_TMUX_RECORD" 2>/dev/null; then"#,
        #"path="$MM_TMUX""#,
    ]

    /// The non-comment lines of `text` that name MM_TMUX (not MM_TMUX_RECORD) once the `allowed` forms are taken out,
    /// other than the lines that set or test it.
    private static func usesOfTheTmuxInUse(in text: String, apartFrom allowed: [String]) throws -> [String] {
        let variable = try Regex(#"MM_TMUX($|[^A-Za-z0-9_])"#)
        var offenders: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") || linesThatSetOrTestTheTmuxInUse.contains(trimmed) { continue }
            var rest = String(line)
            for pattern in allowed { rest = rest.replacingOccurrences(of: pattern, with: "") }
            if rest.contains(variable) { offenders.append(String(line)) }
        }
        return offenders
    }

    @Test func aRunOfTheTmuxInUseWithoutTheSocketIsCaught() throws {
        let allowed = [#"command "${MM_TMUX:-tmux}" -u -L "$MACMOSH_SOCKET""#]
        let planted = [
            #"    "$MM_TMUX" kill-server"#,
            #"    "${MM_TMUX}" list-sessions"#,
            #"    exec "${MM_TMUX:-tmux}" attach-session"#,
            #"    "${MM_TMUX:-tmux}" -u -L other list-sessions"#,
        ]
        let fine = [
            #"mm_tmux() { command "${MM_TMUX:-tmux}" -u -L "$MACMOSH_SOCKET" "$@"; }"#,
            #"    case "$MM_TMUX" in"#,
            #"    rm -f "$tmp" "$MM_TMUX_RECORD" 2>/dev/null"#,
            #"    # "$MM_TMUX" kill-server, in a comment"#,
        ]
        let found = try Self.usesOfTheTmuxInUse(in: (fine + planted).joined(separator: "\n"), apartFrom: allowed)
        #expect(found == planted)
    }

    /// A tmux called by its full path skips `mm_tmux` just the same, so the rule reports it.
    @Test func socketRuleCatchesTmuxCalledByItsFullPath() throws {
        let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        let planted = [
            "    /opt/homebrew/bin/tmux list-sessions",
            #"    "$HOMEBREW_PREFIX/bin/tmux" ls"#,
        ]
        let copy = text + "\n" + planted.joined(separator: "\n") + "\n"
        let offenders = try Self.tmuxCallsOutsideTheSocket(in: copy)
        #expect(offenders == planted)
    }

    /// The script names a session to tmux by its id, never by "=name": when no session has the name,
    /// tmux matches "=name" against an attached client's tty and acts on the desk that client shows.
    @Test func noTmuxTargetIsASessionName() throws {
        let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        let target = try Regex(#"(^|\s)-t\s*["']?="#)
        var offenders: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
            if line.contains(target) { offenders.append(String(line)) }
        }
        #expect(offenders.isEmpty, "a tmux target by name: \(offenders)")
    }

    @Test func startWritesALogLine() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.run(["start"]).exitCode == 0)
        let log = try String(contentsOf: h.home.appendingPathComponent(".macmosh/host.log"), encoding: .utf8)
        #expect(log.contains("start"))
    }

    @Test func theHarnessKeepsTheRealTmuxOut() throws {
        // The harness builds its own socket name and drops the tmux variables; this checks both.
        let h = try HostHarness(); defer { h.cleanUp() }
        #expect(h.socket.hasPrefix("macmosh-test-"))
        #expect(h.socket != "macmosh")
        #expect(h.shell("echo \"${TMUX-unset}${TMUX_PANE-unset}\"").stdout == "unsetunset\n")
    }
}
}
