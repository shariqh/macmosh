import Foundation
import Testing

/// Issue #91: the `heat` record of the status report (script 0.16.0). It carries the thermal pressure level as a plain
/// number, read once per check with `notifyutil -g`. The script judges nothing; the app decides what counts as hot.
/// The stand-in text comes from Fixtures/heat, whose README says how each file was built.
extension HostScriptTests.StatusReportTests {
    private static var heatFixtures: URL {
        HostHarness.repoRoot().appendingPathComponent("Tests/MacMoshHostTests/Fixtures/heat")
    }

    /// The one key the script reads: `OSThermalPressureLevelName` in Apple's Libc source.
    private static let pressureKey = "com.apple.system.thermalpressurelevel"

    /// A stand-in `notifyutil` that prints the fixture `name`, and only for `-g <the key>`: `-w` and `-#` would wait.
    /// With `onlyInTheCLocale`, it prints nothing and fails unless it is called with LC_ALL=C.
    private func stubNotifyutil(_ h: HostHarness, _ name: String, onlyInTheCLocale: Bool = false) throws {
        try FileManager.default.copyItem(at: Self.heatFixtures.appendingPathComponent(name),
                                        to: h.home.appendingPathComponent("fixture-" + name))
        let locale = onlyInTheCLocale ? "[ \"${LC_ALL-}\" = C ] || exit 1\n" : ""
        try h.stub("notifyutil", script: locale + """
            [ "$*" = "-g \(Self.pressureKey)" ] || exit 1
            cat "$HOME/fixture-\(name)"
            """)
    }

    private func heatLines(_ report: String) -> [String] {
        report.split(separator: "\n").map(String.init).filter { $0.hasPrefix("heat\t") }
    }

    @Test func theHeatComesFromTheToolsOutput() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubNotifyutil(h, "notifyutil-g-level-0-built.txt")
        let out = h.run(["status"]).stdout
        #expect(heatLines(out) == ["heat\tpressure=0"])
        #expect(out.hasSuffix("\nend\n"))
    }

    /// A hot level, and a value of the header's other numbering, reach the report as they are: the app judges them.
    @Test func everyWholeNumberIsPassedThrough() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubNotifyutil(h, "notifyutil-g-level-2-built.txt")
        #expect(heatLines(h.run(["status"]).stdout) == ["heat\tpressure=2"])
        try stubNotifyutil(h, "notifyutil-g-level-20-built.txt")
        #expect(heatLines(h.run(["status"]).stdout) == ["heat\tpressure=20"])
    }

    /// The heat record comes after the power record and before `end`, once.
    @Test func theHeatRecordComesOnceBeforeTheEnd() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try stubNotifyutil(h, "notifyutil-g-level-0-built.txt")
        let lines = h.run(["status"]).stdout.split(separator: "\n").map(String.init)
        let heat = try #require(lines.firstIndex(of: "heat\tpressure=0"))
        let power = try #require(lines.firstIndex { $0.hasPrefix("power\t") })
        #expect(power < heat)
        #expect(heat < lines.count - 1)
        #expect(lines.last == "end")
        #expect(heatLines(lines.joined(separator: "\n")).count == 1)
    }

    /// A tool that is not there must not stop the script: under `set -u` a stop before `end` would make the whole
    /// report unreadable, not one field. With all five new tools missing, every glance and heat field is "-".
    @Test func notifyutilMissingGivesADashAndTheReportStillEnds() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.stub("notifyutil", script: "exit 127")
        var result = h.run(["status"])
        #expect(result.exitCode == 0)
        #expect(heatLines(result.stdout) == ["heat\tpressure=-"])
        #expect(result.stdout.hasSuffix("\nend\n"))

        for tool in ["uptime", "sysctl", "vm_stat", "df"] {
            try h.stub(tool, script: "exit 127")
        }
        result = h.run(["status"])
        #expect(result.exitCode == 0)
        #expect(heatLines(result.stdout) == ["heat\tpressure=-"])
        let glance = result.stdout.split(separator: "\n").map(String.init).filter { $0.hasPrefix("glance\t") }
        #expect(glance == ["glance\tload=-\tcpus=-\tmemsize=-\tpagesize=-\tactive=-\twired=-\tcompressed=-"
            + "\tdiskfree=-\tdisksize=-"])
        #expect(result.stdout.hasSuffix("\nend\n"))
    }

    /// Empty output, output that fails, and output with tabs, newlines, words, signs, a dot at either end or another
    /// key, never reach the report: each gives "-", and the report still ends.
    @Test func emptyOrJunkNotifyutilOutputGivesADash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let key = Self.pressureKey
        let cases = [
            "true",
            "printf '\(key) 2\\n'; exit 1",
            "printf '\\n'",
            "printf '\(key)\\n'",
            "printf '\(key) \\n'",
            "printf '\(key)\\t2\\n'",
            "printf '\(key) 2\\textra\\n'",
            "printf '\(key) 2 3\\n'",
            "printf '\(key)  2\\n'",
            "printf '\(key) 2\\n\(key) 3\\n'",
            "printf '\(key)\\n2\\n'",
            "printf '\(key) -1\\n'",
            "printf '\(key) 2.\\n'",
            "printf '\(key) .5\\n'",
            "printf '\(key) 1.2.3\\n'",
            "printf '\(key) 0x10\\n'",
            "printf '\(key) nan\\n'",
            "printf '\(key) 1e9\\n'",
            "printf '\(key) hot\\n'",
            "printf 'com.apple.system.thermallevel 2\\n'",
            "printf 'x\(key) 2\\n'",
            "printf '2\\n'",
            "printf 'heat\\tpressure=4\\n'",
        ]
        for script in cases {
            try h.stub("notifyutil", script: script)
            let out = h.run(["status"]).stdout
            #expect(heatLines(out) == ["heat\tpressure=-"], "\(script)")
            #expect(out.hasSuffix("\nend\n"), "\(script)")
        }
    }

    /// A Terminal may pass on a locale; the script runs the tool in the C locale, so a stand-in that answers only
    /// there still gives the level. The stand-in reads only the variable LC_ALL, so whether the test Mac has a
    /// de_DE.UTF-8 locale makes no difference.
    @Test func aCommaDecimalLocaleStillGivesTheLevel() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        h.setEnvironment("LANG", "de_DE.UTF-8")
        h.setEnvironment("LC_ALL", "de_DE.UTF-8")
        try stubNotifyutil(h, "notifyutil-g-level-2-built.txt", onlyInTheCLocale: true)
        #expect(heatLines(h.run(["status"]).stdout) == ["heat\tpressure=2"])
    }

    /// The functions that make the glance and heat records, cut from the script as they are, and a line that calls
    /// both records, so the new reads can be timed together with the very command lines the script runs.
    private func newReadsScript() throws -> String {
        let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        var script = "set -u\n"
        for name in ["mm_number", "mm_vm_pages", "mm_glance_record", "mm_heat_record"] {
            let body = try #require(text.components(separatedBy: "\n\(name)() {\n").dropFirst().first?
                .components(separatedBy: "\n}\n").first, "\(name) is not in the script")
            script += "\(name)() {\n\(body)\n}\n"
        }
        return script + "mm_glance_record\nmm_heat_record\n"
    }

    /// The real tool of the Mac running the test (the CI runner, or the local gate's Mac). Shape only: a runner's level
    /// says nothing about a remote Mac, and `notifyutil -g` prints 0 for a key nobody serves (notifyutil(1)), so the
    /// level is not printed here. The reads also have a budget: every check has 15 seconds for the whole report
    /// (StatusChecker.sshTimeLimit), and the glance and heat reads together may take at most 2 of them.
    @Test func theHeatHasItsShapeWithTheRealToolWithinTheTimeBudget() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let out = h.run(["status"]).stdout
        let lines = heatLines(out)
        #expect(lines.count == 1, "the report has \(lines.count) heat records")
        let shape = try Regex(#"^heat\tpressure=([0-9]+|-)$"#)
        #expect(lines.allSatisfy { $0.wholeMatch(of: shape) != nil }, "the heat record has another shape")
        #expect(out.hasSuffix("\nend\n"))

        let reads = h.home.appendingPathComponent("new-reads.sh")
        try newReadsScript().write(to: reads, atomically: true, encoding: .utf8)
        let readsStart = Date()
        let alone = h.shell("/bin/bash \"$HOME/new-reads.sh\"")
        let readsSeconds = Date().timeIntervalSince(readsStart)
        #expect(alone.exitCode == 0, "\(alone.stderr)")
        #expect(heatLines(alone.stdout).count == 1, "the reads alone gave no single heat record")
        #expect(alone.stderr.isEmpty, "\(alone.stderr)")
        // Kept in the test log, so the budget can be checked against real numbers on each runner.
        print(String(format: "glance and heat timing: the reads alone %.3f s", readsSeconds))
        #expect(readsSeconds < 2, "the glance and heat reads took \(readsSeconds) s")
    }
}
