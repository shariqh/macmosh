import Foundation
import Testing

/// Issue #135: the `glance` record of the status report (script 0.15.0). It carries processor load, memory and free
/// disk as plain numbers, read once per check with tools macOS ships. The stand-in text comes from
/// Fixtures/glance, whose README says which file was recorded on which macOS and which was built.
extension HostScriptTests.StatusReportTests {
    private static var glanceFixtures: URL {
        HostHarness.repoRoot().appendingPathComponent("Tests/MacMoshHostTests/Fixtures/glance")
    }

    /// The record the recorded files give.
    private static let recordedGlance = "glance\tload=12.84\tcpus=8\tmemsize=17179869184\tpagesize=16384"
        + "\tactive=328182\twired=202874\tcompressed=136028\tdiskfree=775727182\tdisksize=2353602874"

    /// The record when no tool gave anything.
    private static let emptyGlance = "glance\tload=-\tcpus=-\tmemsize=-\tpagesize=-\tactive=-\twired=-\tcompressed=-"
        + "\tdiskfree=-\tdisksize=-"

    /// Copies every fixture into the harness's HOME, as `fixture-<name>`.
    private func copyFixtures(_ h: HostHarness) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.glanceFixtures.path)
        for name in names where name.hasSuffix(".txt") {
            try FileManager.default.copyItem(at: Self.glanceFixtures.appendingPathComponent(name),
                                            to: h.home.appendingPathComponent("fixture-" + name))
        }
    }

    /// A stand-in `uptime` that prints the fixture `name`, and only when called with no argument.
    private func stubUptime(_ h: HostHarness, _ name: String) throws {
        try h.stub("uptime", script: "[ $# -eq 0 ] || exit 1\ncat \"$HOME/fixture-\(name)\"")
    }

    /// Stand-ins for the four tools, each printing its recorded text and only for the command line the design names.
    /// With `onlyInTheCLocale`, each prints nothing and fails unless it is called with LC_ALL=C.
    private func recordedStandIns(_ h: HostHarness, onlyInTheCLocale: Bool = false) throws {
        let locale = onlyInTheCLocale ? "[ \"${LC_ALL-}\" = C ] || exit 1\n" : ""
        try copyFixtures(h)
        try h.stub("uptime", script: locale + "[ $# -eq 0 ] || exit 1\ncat \"$HOME/fixture-uptime-macos-27.3.txt\"")
        try h.stub("sysctl", script: locale + """
            case "$*" in
            "-n hw.logicalcpu") cat "$HOME/fixture-sysctl-hw.logicalcpu-macos-27.3.txt" ;;
            "-n hw.memsize") cat "$HOME/fixture-sysctl-hw.memsize-macos-27.3.txt" ;;
            *) exit 1 ;;
            esac
            """)
        try h.stub("vm_stat", script: locale + "[ $# -eq 0 ] || exit 1\ncat \"$HOME/fixture-vm_stat-macos-27.3.txt\"")
        try h.stub("df", script: locale + """
            [ "$*" = "-k -I $HOME" ] || exit 1
            cat "$HOME/fixture-df-k-I-macos-27.3.txt"
            """)
    }

    private func glanceLines(_ report: String) -> [String] {
        report.split(separator: "\n").map(String.init).filter { $0.hasPrefix("glance\t") }
    }

    /// The value of `key=` in the one glance line, or nil.
    private func glanceValue(_ key: String, in report: String) -> String? {
        let lines = glanceLines(report)
        guard lines.count == 1 else { return nil }
        for field in lines[0].split(separator: "\t", omittingEmptySubsequences: false) where field.hasPrefix(key + "=") {
            return String(field.dropFirst(key.count + 1))
        }
        return nil
    }

    @Test func theGlanceComesFromTheRecordedOutput() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try recordedStandIns(h)
        let out = h.run(["status"]).stdout
        #expect(glanceLines(out) == [Self.recordedGlance])
        #expect(out.hasSuffix("\nend\n"))
    }

    /// uptime(1)'s own example puts a comma after each load but the last; the recorded text has none. Both give the
    /// 1-minute load, and so does "load average:" with no commas.
    @Test func theLoadIsReadWithCommasAndWithout() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try recordedStandIns(h)
        try stubUptime(h, "uptime-manual-page.txt")
        #expect(glanceValue("load", in: h.run(["status"]).stdout) == "21.09")
        try stubUptime(h, "uptime-load-average-built.txt")
        #expect(glanceValue("load", in: h.run(["status"]).stdout) == "1.35")
        try stubUptime(h, "uptime-macos-27.3.txt")
        #expect(glanceValue("load", in: h.run(["status"]).stdout) == "12.84")
    }

    /// Two sysctl calls, so a key that fails cannot move the other key's value into its place.
    @Test func aFailingProcessorCountLeavesTheMemorySizeRight() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try recordedStandIns(h)
        try h.stub("sysctl", script: """
            case "$*" in
            "-n hw.memsize") cat "$HOME/fixture-sysctl-hw.memsize-macos-27.3.txt" ;;
            *) echo "sysctl: unknown oid" >&2; exit 1 ;;
            esac
            """)
        let out = h.run(["status"]).stdout
        #expect(glanceValue("cpus", in: out) == "-")
        #expect(glanceValue("memsize", in: out) == "17179869184")
    }

    /// A space in the file system's name moves df's columns, so the disk part drops instead of reading a wrong one.
    @Test func aFileSystemNameWithASpaceDropsTheDisk() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try recordedStandIns(h)
        for name in ["/dev/disk 3s5", "Spare 2", "Den Loft Attic"] {
            try h.stub("df", script: """
                printf 'Filesystem   1024-blocks       Used Available Capacity  Mounted on\\n'
                printf '\(name)  2353602874 1135266249 775727182    81%%    /System/Volumes/Data\\n'
                """)
            let out = h.run(["status"]).stdout
            #expect(glanceValue("diskfree", in: out) == "-", "\(name)")
            #expect(glanceValue("disksize", in: out) == "-", "\(name)")
            #expect(glanceValue("load", in: out) == "12.84", "\(name)")
        }
    }

    /// A tool that is not there must not stop the script: under `set -u` a stop before `end` would make the whole
    /// report unreadable, not one field.
    @Test func everyNewToolMissingGivesDashesAndTheReportStillEnds() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        for tool in ["uptime", "sysctl", "vm_stat", "df"] {
            try h.stub(tool, script: "exit 127")
        }
        let result = h.run(["status"])
        #expect(result.exitCode == 0)
        #expect(glanceLines(result.stdout) == [Self.emptyGlance])
        #expect(result.stdout.hasSuffix("\nend\n"))
    }

    /// Empty output, and output with tabs, newlines, words or a dot at either end, never reach the report.
    @Test func emptyOutputAndJunkGiveADash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let cases: [(uptime: String, sysctl: String, vmStat: String, df: String)] = [
            ("true", "true", "true", "true"),
            // Tabs inside a value.
            (#"printf 'load averages: 1.5x\tend\n'"#,
             #"printf '10\tend\n'"#,
             #"printf 'Mach Virtual Memory Statistics: (page size of 16384\tbytes)\nPages active: 12\t3.\nPages wired down: 4\tglance.\nPages occupied by compressor: 5\t6.\n'"#,
             #"printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 12\tx 1 2\ty 9%% /\n'"#),
            // Newlines: the value is on a line of its own, or there are two.
            (#"printf 'load averages:\n1.5\n'"#,
             #"printf '10\n11\n'"#,
             #"printf 'Mach Virtual Memory Statistics: (page size of\n16384 bytes)\nPages active:\n7.\nPages wired down:\n8.\nPages occupied by compressor:\n9.\n'"#,
             #"printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'"#),
            // A dot at either end, signs, words.
            (#"printf 'load averages: .5 1 2\n'"#,
             #"printf '2.\n'"#,
             #"printf 'Mach Virtual Memory Statistics: (page size of -16384 bytes)\nPages active: -12.\nPages wired down: 1e9.\nPages occupied by compressor: nan.\n'"#,
             #"printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 0x10 1 inf 9%% /\n'"#),
            // Two dots.
            (#"printf 'load averages: 1.2.3 1 2\n'"#,
             #"printf '1.2.3\n'"#,
             #"printf 'Mach Virtual Memory Statistics: (page size of 1.2.3 bytes)\nPages active: 1.2.3.\nPages wired down: 4..5.\nPages occupied by compressor: 6.7.8.\n'"#,
             #"printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 1.2.3 1 4.5.6 9%% /\n'"#),
        ]
        for c in cases {
            try h.stub("uptime", script: c.uptime)
            try h.stub("sysctl", script: c.sysctl)
            try h.stub("vm_stat", script: c.vmStat)
            try h.stub("df", script: c.df)
            let out = h.run(["status"]).stdout
            #expect(glanceLines(out) == [Self.emptyGlance], "\(c)")
            #expect(out.hasSuffix("\nend\n"))
        }
    }

    /// A Terminal may pass on a locale that writes a decimal comma (whether `uptime` then does is unverified; this
    /// stand-in does, unless it runs in the C locale). The script runs every tool in the C locale, so the load keeps
    /// its dot. The stand-ins read only the variable LC_ALL, so whether the test Mac has a de_DE.UTF-8 locale makes
    /// no difference; the other three print nothing unless LC_ALL is C.
    @Test func aCommaDecimalLocaleStillGivesTheLoad() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        h.setEnvironment("LANG", "de_DE.UTF-8")
        h.setEnvironment("LC_ALL", "de_DE.UTF-8")
        try recordedStandIns(h, onlyInTheCLocale: true)
        try h.stub("uptime", script: """
            if [ "${LC_ALL-}" = C ]; then
                cat "$HOME/fixture-uptime-macos-27.3.txt"
            else
                printf ' 1:11  up 22 days,  7:22, 1 user, load averages: 11,12 16,18 14,65\\n'
            fi
            """)
        #expect(glanceLines(h.run(["status"]).stdout) == [Self.recordedGlance])
    }

    /// The names of the script's functions that make the glance record, in the order they are defined.
    private static let glanceFunctions = ["mm_number", "mm_vm_pages", "mm_glance_record"]

    /// The glance functions cut from the script as they are, and a line that calls the record, so the reads can be
    /// timed alone with the very command lines the script runs.
    private func glanceReadsScript() throws -> String {
        let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        var script = "set -u\n"
        for name in Self.glanceFunctions {
            let body = try #require(text.components(separatedBy: "\n\(name)() {\n").dropFirst().first?
                .components(separatedBy: "\n}\n").first, "\(name) is not in the script")
            script += "\(name)() {\n\(body)\n}\n"
        }
        return script + "mm_glance_record\n"
    }

    /// The real tools of the Mac running the test (the CI runner, or the local gate's Mac). Shape only: a runner's
    /// numbers say nothing about a remote Mac. The reads also have a budget: every check has 15 seconds for the whole
    /// report (StatusChecker.sshTimeLimit), and the glance may take at most 2 of them.
    @Test func theGlanceHasItsShapeWithTheRealToolsWithinItsTimeBudget() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let statusStart = Date()
        let out = h.run(["status"]).stdout
        let statusSeconds = Date().timeIntervalSince(statusStart)
        let lines = glanceLines(out)
        #expect(lines.count == 1, "\(out)")
        // Kept in the test log, so each runner shows what its real tools gave.
        print("glance on this Mac: \(lines)")
        // Every Mac has each of these, so a "-" here means a read broke on this macOS, not a missing value.
        let number = try Regex(#"^[0-9]+(\.[0-9]+)?$"#)
        let keys = ["load", "cpus", "memsize", "pagesize", "active", "wired", "compressed", "diskfree", "disksize"]
        let fields = (lines.first ?? "").split(separator: "\t", omittingEmptySubsequences: false).dropFirst()
        #expect(fields.map { String($0.split(separator: "=", maxSplits: 1).first ?? "") } == keys, "\(lines)")
        for field in fields {
            let value = String(field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).last ?? "")
            #expect(value.wholeMatch(of: number) != nil, "\(field)")
        }

        let reads = h.home.appendingPathComponent("glance-reads.sh")
        try glanceReadsScript().write(to: reads, atomically: true, encoding: .utf8)
        let readsStart = Date()
        let alone = h.shell("/bin/bash \"$HOME/glance-reads.sh\"")
        let readsSeconds = Date().timeIntervalSince(readsStart)
        #expect(alone.exitCode == 0, "\(alone.stderr)")
        #expect(glanceLines(alone.stdout).count == 1, "\(alone.stdout)")
        #expect(alone.stderr.isEmpty, "\(alone.stderr)")
        // Kept in the test log, so the budget can be checked against real numbers on each runner.
        print(String(format: "glance timing: the reads alone %.3f s, the whole status %.3f s", readsSeconds, statusSeconds))
        #expect(readsSeconds < 2, "the glance reads took \(readsSeconds) s")
    }
}
