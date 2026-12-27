import Foundation
import Testing

/// Issue #225, script 0.17.1: every command whose form belongs to macOS goes through one helper, and on a Mac each
/// helper prints byte for byte what the line it replaced printed. A later version gives each helper another form.
extension HostScriptTests {
@Suite struct ScriptHelperTests {
    /// The helpers `names` cut from the script as they are, then `line`, run by /bin/bash in a throwaway home.
    private func run(_ h: HostHarness, _ names: [String], _ line: String) throws
        -> (exitCode: Int32, stdout: String, stderr: String) {
        let file = h.home.appendingPathComponent("helpers.sh")
        try (HostHarness.scriptFunctions(names) + line + "\n").write(to: file, atomically: true, encoding: .utf8)
        return h.shell("/bin/bash \"$HOME/helpers.sh\"")
    }

    @Test func eachHelperPrintsWhatItsOldLinePrinted() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let f = h.home.appendingPathComponent("some file")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: f.path)
        let quoted = "'\(f.path)'"
        // What the line the helper replaced prints for the same file.
        let expectedMtime = h.shell("/usr/bin/stat -f %m \(quoted)").stdout
        #expect(!expectedMtime.isEmpty)

        #expect(try run(h, ["mm_stat_mode"], "mm_stat_mode \(quoted)").stdout == "640\n")
        #expect(try run(h, ["mm_stat_mtime"], "mm_stat_mtime \(quoted)").stdout == expectedMtime)
        #expect(try run(h, ["mm_default_shell"], "mm_default_shell").stdout == "/bin/zsh\n")
        // launchd has no terminal; on a Mac ps prints "??" for that, which mm_end_spare_shells reads.
        #expect(try run(h, ["mm_ps_tty"], "mm_ps_tty 1").stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "??")
    }

    /// Each old line lives only inside its helper (R20 of the plan): comments are not call sites, and a later version
    /// may hold a line twice inside one helper.
    @Test func noCallSiteKeepsTheOldLine() throws {
        var text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("host/macmosh-host"),
                              encoding: .utf8)
        let helpers = ["mm_stat_mtime": "/usr/bin/stat -f %m", "mm_stat_mode": "/usr/bin/stat -f %Lp",
                       "mm_ps_all": "ps -axo pid=,ppid=", "mm_ps_tty": "ps -o tty= -p",
                       "mm_git_placeholder_ok": "xcode-select -p"]
        for (name, old) in helpers {
            // "name() {\n…\n}\n"
            let cut = try String(HostHarness.scriptFunctions([name]).dropFirst("set -u\n".count))
            #expect(cut.contains(old), "\(name) holds \(old)")
            text = text.replacingOccurrences(of: cut, with: "")
        }
        let code = text.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        for old in helpers.values { #expect(!code.contains(old), "\(old) is left outside its helper") }
    }
}
}
