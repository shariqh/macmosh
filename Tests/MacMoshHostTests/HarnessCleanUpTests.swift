import Foundation
import Testing

extension HostScriptTests {
/// What a test's throwaway tmux server may leave running when the test ends (issue 223).
@Suite struct HarnessCleanUpTests {
    /// A process that takes no notice of a hang-up outlives its server and keeps its terminal device.
    /// A Mac has a fixed number of those, and one that ran these tests all day ran out of them.
    @Test func cleanUpEndsAProcessThatOutlivesItsServer() throws {
        let h = try HostHarness()
        var cleaned = false
        defer { if !cleaned { h.cleanUp() } }
        #expect(h.tmux(["new-session", "-d", "-s", "stubborn", "trap '' HUP; exec sleep 60"]).exitCode == 0)
        let text = h.tmux(["list-panes", "-a", "-F", "#{pane_pid}"]).stdout
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try #require(pid_t(text), "no pane: \(text)")
        // Only once the shell has become the sleep is the hang-up ignored.
        try waitFor(seconds: 10) { h.shell("ps -o command= -p \(pid)").stdout.hasPrefix("sleep 60") }
        #expect(h.serverPid() != nil)

        h.cleanUp()
        cleaned = true
        #expect(kill(pid, 0) != 0, "process \(pid) outlived the test's tmux server")
        #expect(h.serverPid() == nil)
    }

    /// With no server there is nothing to end, and `cleanUp` says nothing about it.
    @Test func cleanUpWithNoServerRemovesTheFolder() throws {
        let h = try HostHarness()
        #expect(h.serverPid() == nil)
        #expect(h.shellsWithoutAPane() == [])
        h.cleanUp()
        #expect(!FileManager.default.fileExists(atPath: h.home.path))
    }

    /// A server whose test process is gone is ended with its socket and folder; a live test's server and a server
    /// with no owner file are left alone (issue #429).
    @Test func aServerWhoseTestIsGoneIsEndedByTheNextRun() throws {
        let gone = try HostHarness(), live = try HostHarness(), unowned = try HostHarness()
        defer { gone.cleanUp(); live.cleanUp(); unowned.cleanUp() }
        for h in [gone, live, unowned] { #expect(h.tmux(["new-session", "-d", "-s", "left"]).exitCode == 0) }
        // A process ID that no longer exists: one that has ended and been waited for.
        let ended = Process()
        ended.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try ended.run()
        ended.waitUntilExit()
        try String(ended.processIdentifier).write(to: gone.home.appendingPathComponent(HostHarness.ownerFile),
                                                  atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: unowned.home.appendingPathComponent(HostHarness.ownerFile))

        let names = HostHarness.endStaleServers()
        #expect(names.contains(gone.socket))
        #expect(!names.contains(live.socket) && !names.contains(unowned.socket))
        #expect(gone.serverPid() == nil)
        #expect(!FileManager.default.fileExists(atPath: gone.home.path))
        #expect(!FileManager.default.fileExists(atPath: "/private/tmp/tmux-\(getuid())/\(gone.socket)"))
        #expect(live.serverPid() != nil && unowned.serverPid() != nil)
    }

    /// Each harness folder names the test process that made it.
    @Test func theHarnessFolderNamesItsTestProcess() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let text = try String(contentsOf: h.home.appendingPathComponent(HostHarness.ownerFile), encoding: .utf8)
        #expect(text == String(getpid()))
    }
}
}
