import Foundation
import Testing
import MacMoshKit

extension HostScriptTests {
/// The line the app uses to run the script on the Mac you sit at (`LocalInvocation.argv`, #136), run against
/// real tmux on the harness's own socket and in its temporary home. The harness's `launchctl` exits 1, so each
/// test starts the desk server with the script's own `start` first, which the app never does.
@Suite struct LocalInvocationHostTests {
    /// The harness's home stands in for the Mac you sit at: the script goes in `<home>/.macmosh`.
    private func paths(_ h: HostHarness) -> Paths {
        Paths(supportDir: h.home.appendingPathComponent("support"), sshDir: h.home.appendingPathComponent(".ssh"),
              hostHome: h.home.appendingPathComponent(".macmosh"))
    }

    /// The app's line for `args`, with `MACMOSH_HOOK_DELAY=1` put back right before `/bin/bash` (after the `-u`
    /// list, so it is set again): a desk server's closing hook waits a minute otherwise.
    private func line(_ h: HostHarness, _ args: [String]) throws -> [String] {
        var argv = try #require(LocalInvocation.argv(paths(h), args, socket: h.socket))
        let bash = try #require(argv.firstIndex(of: "/bin/bash"))
        argv.insert("MACMOSH_HOOK_DELAY=1", at: bash)
        return argv
    }

    @Test func theAppsLocalLineDrivesRealTmux() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.installScriptInHome()
        let folder = h.home.appendingPathComponent("Den folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        #expect(h.execute(try line(h, ["start"]), environment: [:]).exitCode == 0)

        let report = h.execute(try line(h, ["status"]), environment: [:])
        #expect(report.exitCode == 0)
        let status = try HostStatus.parse(report.stdout)
        #expect(status.serverUp)
        #expect(status.tools.first { $0.name == "tmux" }?.path != nil)

        let den = try #require(DeskName("Den"))
        let newDen = HostCommands.newDeskArguments(name: den, folder: folder.path, reopen: false, keep: false,
                                                   permanent: false, command: nil)
        #expect(h.execute(try line(h, newDen), environment: [:]).exitCode == 0)
        // The script has no list call; desks come from status.
        let withDen = try HostStatus.parse(h.execute(try line(h, ["status"]), environment: [:]).stdout)
        #expect(withDen.desks.map(\.name.value) == ["Den"])

        #expect(h.execute(try line(h, newDen), environment: [:]).exitCode == 7)
        #expect(h.execute(try line(h, ["desk-remove", "Den", "--kill"]), environment: [:]).exitCode == 0)
        let without = try HostStatus.parse(h.execute(try line(h, ["status"]), environment: [:]).stdout)
        #expect(!without.desks.map(\.name.value).contains("Den"))
    }

    @Test func theScriptSeesNoneOfTmuxsVariables() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        try h.installScriptInHome()
        let tmuxs = ["TMUX": "/tmp/tmux-501/default,1,0", "TMUX_PANE": "%1",
                     "TMUX_TMPDIR": h.home.appendingPathComponent("tmp").path,
                     "XDG_CONFIG_HOME": h.home.appendingPathComponent("config").path,
                     "MACMOSH_HOOK_DELAY": "60"]

        // Everything from "/bin/bash" on becomes "/usr/bin/env", so the child prints the environment it gets. That is
        // the environment of whoever ran the tests, tokens included, so only the lines of the names checked here are
        // kept, before any expectation could print them; `printed.stdout` itself is never read again.
        let full = try #require(LocalInvocation.argv(paths(h), [], socket: h.socket))
        let bash = try #require(full.firstIndex(of: "/bin/bash"))
        let printed = h.execute(Array(full[..<bash]) + ["/usr/bin/env"], environment: tmuxs)
        let checked = Set(LocalInvocation.removed + ["MACMOSH_SOCKET", "MACMOSH_HOME"])
        let lines = printed.stdout.split(separator: "\n").map(String.init)
            .filter { checked.contains(String($0.prefix { $0 != "=" })) }
        #expect(printed.exitCode == 0)
        for name in LocalInvocation.removed {
            #expect(!lines.contains { $0.hasPrefix(name + "=") }, "\(name) reached the script")
        }
        // The harness's own environment holds the same socket, so the child's line alone would pass without the word;
        // the line itself must set it (and the harness refuses a script line that does not).
        #expect(full.contains("MACMOSH_SOCKET=" + h.socket))
        #expect(lines.contains("MACMOSH_SOCKET=" + h.socket))
        #expect(lines.contains("MACMOSH_HOME=" + h.home.appendingPathComponent(".macmosh").path))

        #expect(h.run(["start"]).exitCode == 0)
        let status = try #require(LocalInvocation.argv(paths(h), ["status"], socket: h.socket))
        let report = h.execute(status, environment: tmuxs)
        #expect(report.exitCode == 0)
        #expect(try HostStatus.parse(report.stdout).serverUp)
    }
}
}
