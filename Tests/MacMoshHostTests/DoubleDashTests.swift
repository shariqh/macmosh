import Foundation
import Testing

extension HostScriptTests {
/// `--` before a desk's name (issue #155, script 0.15.0): a desk made before names that start with a dash
/// were refused, such as `--old` or `-x`, can still be removed, renamed, opened and given windows. After
/// `--` every argument is a name, and the commands without `--` work as they did.
@Suite struct DoubleDashTests {
    private func desksFile(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
    }

    private func writeDesksFile(_ h: HostHarness, _ text: String) throws {
        let folder = h.home.appendingPathComponent(".macmosh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: folder.appendingPathComponent("desks.tsv"), atomically: true, encoding: .utf8)
    }

    private func isOpen(_ h: HostHarness, _ name: String) -> Bool {
        h.tmux(["list-sessions", "-F", "#{session_name}"]).stdout.split(separator: "\n").contains { $0 == name }
    }

    private func windowCount(_ h: HostHarness, _ name: String) -> String {
        h.tmux(["display-message", "-p", "-t", "=\(name):", "#{session_windows}"]).stdout
    }

    @Test func deskRemoveTakesANameAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        try writeDesksFile(h, "--old\t1\t0\t1\t\(h.home.path)\t\n-x\t1\t0\t1\t\(h.home.path)\t\nDen\t1\t0\t1\t\(h.home.path)\t\n")

        // Without --, a name that starts with -- is still read as an option.
        #expect(h.run(["desk-remove", "--old"]).exitCode == 2)

        let r = h.run(["desk-remove", "--", "--old"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(h.run(["desk-remove", "--", "-x"]).exitCode == 0)
        #expect(desksFile(h) == "Den\t1\t0\t1\t\(h.home.path)\t\n")
        // After --, every argument is a name.
        #expect(h.run(["desk-remove", "--", "Den", "--kill"]).exitCode == 2)
        #expect(h.run(["desk-remove", "--"]).exitCode == 2)
        #expect(h.run(["desk-remove", "--", "nothing"]).exitCode == 4)
        #expect(h.run(["desk-remove", "Den"]).exitCode == 0)
        #expect(desksFile(h) == "")
    }

    @Test func deskRemoveKillsADeskNamedAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        _ = h.tmux(["new-session", "-d", "-s", "--old"])
        #expect(isOpen(h, "--old"))
        let r = h.run(["desk-remove", "--kill", "--", "--old"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(!isOpen(h, "--old"))
    }

    @Test func attachTakesANameAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        try writeDesksFile(h, "--old\t1\t0\t1\t\(h.home.path)\t\n")
        #expect(h.run(["attach", "--dry-run", "--old"]).exitCode == 2)

        let r = h.run(["attach", "--dry-run", "--", "--old"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(r.stdout == "ok\n")
        #expect(isOpen(h, "--old"))
        #expect(h.run(["attach", "--dry-run", "--", "--old", "Den"]).exitCode == 2)
        #expect(h.run(["attach", "--dry-run", "--"]).exitCode == 2)
        #expect(h.run(["attach", "--dry-run", "--", "nothing"]).exitCode == 4)
    }

    @Test func deskRenameTakesANameAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try writeDesksFile(h, "--old\t1\t0\t1\t/gone\t\n-x\t1\t0\t1\t/gone\t\n")
        let r = h.run(["desk-rename", "--", "--old", "Den"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(h.run(["desk-rename", "--", "-x", "Loft"]).exitCode == 0)
        #expect(desksFile(h) == "Den\t1\t0\t1\t/gone\t\nLoft\t1\t0\t1\t/gone\t\n")
        // Without --, both names are taken as they are, as before.
        #expect(h.run(["desk-rename", "Den", "-y"]).exitCode == 0)
        #expect(desksFile(h) == "-y\t1\t0\t1\t/gone\t\nLoft\t1\t0\t1\t/gone\t\n")
        // With two arguments, -- is the old name, as before: no desk has it.
        #expect(h.run(["desk-rename", "--", "Loft"]).exitCode == 4)
        #expect(h.run(["desk-rename", "--", "Loft", "Shed", "Attic"]).exitCode == 2)
    }

    @Test func windowNewTakesANameAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        _ = h.tmux(["new-session", "-d", "-s", "--old"])
        #expect(windowCount(h, "--old") == "1\n")
        let r = h.run(["window-new", "--", "--old"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(windowCount(h, "--old") == "2\n")
        #expect(h.run(["window-new", "--old"]).exitCode == 0)
        #expect(windowCount(h, "--old") == "3\n")
        #expect(h.run(["window-new", "--", "--old", "Den"]).exitCode == 2)
    }

    @Test func windowNameTakesANameAfterDoubleDash() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        _ = h.tmux(["new-session", "-d", "-s", "--old"])
        let wid = h.tmux(["display-message", "-p", "-t", "=--old:", "#{window_id}"]).stdout
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let r = h.run(["window-name", "--", "--old", wid, "notes"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(h.tmux(["display-message", "-p", "-t", "=--old:", "#{window_name}"]).stdout == "notes\n")
        #expect(h.run(["window-name", "--old", wid, "site"]).exitCode == 0)
        #expect(h.tmux(["display-message", "-p", "-t", "=--old:", "#{window_name}"]).stdout == "site\n")
    }

    /// A desk called `--` itself, made by an older app, keeps the meaning it had: a leading `--` is a
    /// name unless one more argument follows than the command takes.
    @Test func aDeskCalledDoubleDashKeepsWorking() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try writeDesksFile(h, "--\t1\t0\t1\t/gone\t\n")
        #expect(h.run(["desk-rename", "--", "Den"]).exitCode == 0)
        #expect(desksFile(h) == "Den\t1\t0\t1\t/gone\t\n")
        #expect(h.run(["desk-rename", "Den", "--"]).exitCode == 0)
        #expect(h.run(["desk-rename", "--", "--", "Loft"]).exitCode == 0)
        #expect(desksFile(h) == "Loft\t1\t0\t1\t/gone\t\n")
        #expect(h.run(["desk-rename", "Loft", "--"]).exitCode == 0)
        #expect(h.run(["desk-remove", "--", "--"]).exitCode == 0)
        #expect(desksFile(h) == "")
    }
}
}
