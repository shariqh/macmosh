import Foundation
import Testing

extension HostScriptTests {
/// Issue 110: a tab opened the way the menu's Open does is a view, and a view ends once tmux stops
/// counting its tab as attached. tmux stops counting a client that is locked or suspended, so locking
/// or suspending tmux in that tab ends the view and the tab's client exits: the tab closes. The desk,
/// its window and its definition stay. These tests are the evidence for the README's line about it.
@Suite struct ViewLockTests {
    /// Opens a tab on a new desk as the menu's Open does (a label and no window), does `act` to the tab's
    /// client, and checks that the view ends, the client exits and the desk stays.
    private func tabCloses(_ act: (HostHarness, _ tty: String) -> Void, wake: Bool = false) throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "website", h.home.path]).exitCode == 0)
        let desk = try #require(h.tmux(["list-sessions", "-F", "#{session_id}|#{session_name}"]).stdout
            .split(separator: "\n").first { $0.hasSuffix("|website") }.map { String($0.split(separator: "|")[0]) })
        try h.startClient("tab", ["/bin/bash", h.scriptURL.path, "attach", "--label", "abcd1234", "website"])
        var view = ""
        try waitFor(seconds: 30) {
            let found = h.tmux(["list-sessions", "-F", "#{session_id}|#{destroy-unattached}|#{@macmosh-view}"]).stdout
                .split(separator: "\n").filter { $0.hasSuffix("|on|" + desk) }
            view = found.count == 1 ? String(found[0].split(separator: "|")[0]) : ""
            return !view.isEmpty && h.clientPid(of: view) != nil
        }
        let line = try #require(h.clients().first { $0.hasPrefix(view + "|") })
        let fields = line.split(separator: "|").map(String.init)
        let pid = try #require(pid_t(fields[2]))

        act(h, fields[3])
        try waitFor(seconds: 30) { h.sessionFormat(view, "#{session_id}") == nil }
        #expect(h.sessionFormat(desk, "#{session_id}") != nil)
        #expect(h.tmux(["list-windows", "-t", desk + ":", "-F", "#{window_id}"]).stdout.split(separator: "\n").count == 1)
        if wake, kill(pid, 0) == 0 {
            // A suspended client that did stop goes on when woken, as `fg` wakes it in a shell.
            let command = h.shell("ps -o command= -p \(pid)").stdout
            try #require(command.contains("tmux") && command.contains(h.socket), "not this test's client: \(command)")
            kill(pid, SIGCONT)
        }
        try waitFor(seconds: 30) { kill(pid, 0) != 0 }
        #expect(h.clients().isEmpty, "\(h.clients())")
        let desks = (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
        #expect(desks.split(separator: "\n").contains { $0.hasPrefix("website\t") })
    }

    /// lock-client: tmux runs lock-command in the tab. Its default, lock(1), waits for a password; a
    /// short sleep stands in for it, its end standing in for the person unlocking.
    @Test func lockingTmuxInATabClosesTheTab() throws {
        try tabCloses { h, tty in
            _ = h.tmux(["set-option", "-g", "lock-command", "sleep 1"])
            #expect(h.tmux(["lock-client", "-t", tty]).exitCode == 0)
        }
    }

    /// suspend-client, the command tmux binds to Ctrl-b then Ctrl-z.
    @Test func suspendingTmuxInATabClosesTheTab() throws {
        try tabCloses({ h, tty in
            #expect(h.tmux(["suspend-client", "-t", tty]).exitCode == 0)
        }, wake: true)
    }
}
}
