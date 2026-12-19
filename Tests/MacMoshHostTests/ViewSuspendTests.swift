import Foundation
import Testing

extension HostHarness {
/// Issue 110: Ctrl-b then Ctrl-z suspends tmux in a tab, and the tab stops answering. These tests type
/// those keys into a tab's own terminal, as a person does, and start no other tmux client. They are the
/// evidence for the README's line about it, which holds for every tab: close the tab, and the desk stays.
///
/// There are two kinds of tab. One opened with a label (as the menu's Open does on a desk that lists its
/// windows, `--view` in DeskWindows) is a view, and a view ends once tmux stops counting its tab as attached,
/// so the next status check closes that tab by itself. One opened with a plain `attach <desk>` (`ButtonRules.connect`:
/// the window's New desk form, Start again, and a desk's row that lists no windows) is on the desk's own session,
/// which nothing ends, so it stays frozen until the person closes it. The README's line must not promise the first.
@Suite struct ViewSuspendTests {
    @Test func suspendingTmuxInAViewTabClosesTheTabAtTheNextStatusCheck() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let desk = try newDesk(h)
        let tab = try openTab(h, ["attach", "--label", "abcd1234", "website"])

        var view = ""
        try waitFor(seconds: 30) {
            let found = h.tmux(["list-sessions", "-F", "#{session_id}|#{destroy-unattached}|#{@macmosh-view}"]).stdout
                .split(separator: "\n").filter { $0.hasSuffix("|on|" + desk) }
            view = found.count == 1 ? String(found[0].split(separator: "|")[0]) : ""
            return !view.isEmpty && h.clientPid(of: view) != nil
        }
        let pid = try clientOf(h, view)
        try suspend(h, tab, pid)

        // The app's next status check ends the view, and with it the tab's client.
        #expect(h.run(["status"]).exitCode == 0)
        try waitFor(seconds: 30) { kill(pid, 0) != 0 }
        #expect(h.sessionFormat(view, "#{session_id}") == nil)
        #expect(h.clients().isEmpty, "\(h.clients())")
        try deskIsKept(h, desk)
    }

    @Test func suspendingTmuxInAPlainTabFreezesItUntilTheTabIsClosed() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let desk = try newDesk(h)
        let tab = try openTab(h, ["attach", "website"])

        // A plain attach makes no view: the tab's client is on the desk's own session.
        try waitFor(seconds: 30) { h.clientPid(of: desk) != nil }
        #expect(h.tmux(["list-sessions", "-F", "#{session_id}"]).stdout.split(separator: "\n").count == 1)
        let pid = try clientOf(h, desk)
        try suspend(h, tab, pid)

        // The status check leaves the tab's client alone, so the tab stays frozen.
        #expect(h.run(["status"]).exitCode == 0)
        Thread.sleep(forTimeInterval: 3)
        #expect(kill(pid, 0) == 0)

        // Closing the tab hangs up its client (as `hangUp` does), and the desk stays.
        #expect(kill(pid, SIGHUP) == 0)
        try waitFor(seconds: 30) { kill(pid, 0) != 0 }
        #expect(h.clients().isEmpty, "\(h.clients())")
        try deskIsKept(h, desk)
    }

    /// A desk named website, and the id of its session.
    private func newDesk(_ h: HostHarness) throws -> String {
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "website", h.home.path]).exitCode == 0)
        return try #require(h.tmux(["list-sessions", "-F", "#{session_id}|#{session_name}"]).stdout
            .split(separator: "\n").first { $0.hasSuffix("|website") }.map { String($0.split(separator: "|")[0]) })
    }

    /// A tab running the script with `args`. The test types into its terminal through a named pipe that a
    /// sleep holds open; `cat` passes it on, because `script` refuses a named pipe as its input (seen on
    /// macOS 27) and takes a plain one, as `startClient` gives it. Everything the tab is sent is kept in `record`.
    private func openTab(_ h: HostHarness, _ args: [String]) throws -> (keys: URL, record: URL) {
        let file = h.home.appendingPathComponent("client-tab.sh")
        let keys = h.home.appendingPathComponent("keys-tab")
        let record = h.home.appendingPathComponent("typescript-tab")
        let quoted = (["/bin/bash", h.scriptURL.path] + args).map { "'" + $0 + "'" }.joined(separator: " ")
        try "stty cols 80 rows 24\nexec env TERM=xterm-256color \(quoted)\n"
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(h.shell("mkfifo '\(keys.path)'").exitCode == 0)
        _ = h.shell("(sleep 120 > '\(keys.path)' &)")
        _ = h.shell("(cat '\(keys.path)' | script -q -F '\(record.path)' /bin/sh '\(file.path)' >/dev/null 2>&1 &)")
        return (keys, record)
    }

    /// The pid of the client on this session, checked to be a client of this test's own server.
    private func clientOf(_ h: HostHarness, _ session: String) throws -> pid_t {
        let pid = try #require(h.clientPid(of: session))
        let command = h.shell("ps -o command= -p \(pid)").stdout
        try #require(command.contains("tmux") && command.contains(h.socket), "not this test's client: \(command)")
        return pid
    }

    /// Types Ctrl-b then Ctrl-z into the tab and waits until tmux has stopped using its terminal.
    private func suspend(_ h: HostHarness, _ tab: (keys: URL, record: URL), _ pid: pid_t) throws {
        // tmux turns the mouse off in the terminal each time it starts or stops using it (tty_start_tty and
        // tty_stop_tty in tmux 3.8's tty.c), so one more of these in the record means tmux has stopped using
        // the tab's terminal: the suspend happened.
        let mouseOff = "\u{1B}[?1006l\u{1B}[?1005l"
        let count = { (try? String(contentsOf: tab.record, encoding: .isoLatin1))?.components(separatedBy: mouseOff).count ?? 0 }
        try waitFor(seconds: 10) { count() > 1 }
        let before = count()
        #expect(h.shell("printf '\\002\\032' > '\(tab.keys.path)'").exitCode == 0)
        try waitFor(seconds: 10) { count() > before }

        // tmux then has its client send itself a stop signal (MSG_SUSPEND in tmux 3.8's client.c). Here, as
        // in a real tab, the client runs under no shell that could stop and wake it, and this test saw it
        // not stop. Its tab stays, its screen frozen.
        Thread.sleep(forTimeInterval: 2)
        let state = h.shell("ps -o stat= -p \(pid)").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if state.hasPrefix("T") { kill(pid, SIGCONT) }
        #expect(!state.isEmpty && !state.hasPrefix("T"), "client state: \(state)")
        #expect(kill(pid, 0) == 0)
    }

    /// The desk's session, its one window and its definition are all still there.
    private func deskIsKept(_ h: HostHarness, _ desk: String) throws {
        #expect(h.sessionFormat(desk, "#{session_id}") != nil)
        #expect(h.tmux(["list-windows", "-t", desk + ":", "-F", "#{window_id}"]).stdout.split(separator: "\n").count == 1)
        let desks = (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
        #expect(desks.split(separator: "\n").contains { $0.hasPrefix("website\t") })
    }
}
}
