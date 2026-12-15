import Foundation
import Testing

extension HostHarness {
/// Issue 110: a tab opened the way the menu's Open does is a view, and a view ends once tmux stops
/// counting its tab as attached. tmux stops counting a suspended client, so suspending tmux in that tab
/// with Ctrl-b then Ctrl-z ends the view. This test types those keys into the tab's own terminal, as a
/// person does, and starts no other tmux client until the status check the app runs. It is the evidence
/// for the README's line about it.
@Suite struct ViewSuspendTests {
    @Test func suspendingTmuxInATabClosesTheTabAtTheNextStatusCheck() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "website", h.home.path]).exitCode == 0)
        let desk = try #require(h.tmux(["list-sessions", "-F", "#{session_id}|#{session_name}"]).stdout
            .split(separator: "\n").first { $0.hasSuffix("|website") }.map { String($0.split(separator: "|")[0]) })

        // The tab, opened as the menu's Open does (a label and no window). The test types into its terminal
        // through a named pipe that a sleep holds open; `cat` passes it on, because `script` refuses a named
        // pipe as its input (seen on macOS 27) and takes a plain one, as `startClient` gives it.
        let file = h.home.appendingPathComponent("client-tab.sh")
        let keys = h.home.appendingPathComponent("keys-tab")
        let record = h.home.appendingPathComponent("typescript-tab")
        try "stty cols 80 rows 24\nexec env TERM=xterm-256color '/bin/bash' '\(h.scriptURL.path)' 'attach' '--label' 'abcd1234' 'website'\n"
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(h.shell("mkfifo '\(keys.path)'").exitCode == 0)
        _ = h.shell("(sleep 120 > '\(keys.path)' &)")
        _ = h.shell("(cat '\(keys.path)' | script -q -F '\(record.path)' /bin/sh '\(file.path)' >/dev/null 2>&1 &)")

        var view = ""
        try waitFor(seconds: 30) {
            let found = h.tmux(["list-sessions", "-F", "#{session_id}|#{destroy-unattached}|#{@macmosh-view}"]).stdout
                .split(separator: "\n").filter { $0.hasSuffix("|on|" + desk) }
            view = found.count == 1 ? String(found[0].split(separator: "|")[0]) : ""
            return !view.isEmpty && h.clientPid(of: view) != nil
        }
        let pid = try #require(h.clientPid(of: view))
        let command = h.shell("ps -o command= -p \(pid)").stdout
        try #require(command.contains("tmux") && command.contains(h.socket), "not this test's client: \(command)")

        // tmux turns the mouse off in the terminal each time it starts or stops using it (tty_start_tty and
        // tty_stop_tty in tmux 3.8's tty.c), so one more of these in the record means tmux has stopped using
        // the tab's terminal: the suspend happened.
        let mouseOff = "\u{1B}[?1006l\u{1B}[?1005l"
        let count = { (try? String(contentsOf: record, encoding: .isoLatin1))?.components(separatedBy: mouseOff).count ?? 0 }
        try waitFor(seconds: 10) { count() > 1 }
        let before = count()
        #expect(h.shell("printf '\\002\\032' > '\(keys.path)'").exitCode == 0)
        try waitFor(seconds: 10) { count() > before }

        // tmux then has its client send itself a stop signal (MSG_SUSPEND in tmux 3.8's client.c). Here, as
        // in a real tab, the client runs under no shell that could stop and wake it, and this test saw it
        // not stop. Its tab stays, its screen frozen, until another tmux client comes or goes.
        Thread.sleep(forTimeInterval: 2)
        let state = h.shell("ps -o stat= -p \(pid)").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if state.hasPrefix("T") { kill(pid, SIGCONT) }
        #expect(!state.isEmpty && !state.hasPrefix("T"), "client state: \(state)")
        #expect(kill(pid, 0) == 0)

        // The app's next status check ends the view, and with it the tab's client.
        #expect(h.run(["status"]).exitCode == 0)
        try waitFor(seconds: 30) { kill(pid, 0) != 0 }
        #expect(h.sessionFormat(view, "#{session_id}") == nil)
        #expect(h.sessionFormat(desk, "#{session_id}") != nil)
        #expect(h.tmux(["list-windows", "-t", desk + ":", "-F", "#{window_id}"]).stdout.split(separator: "\n").count == 1)
        #expect(h.clients().isEmpty, "\(h.clients())")
        let desks = (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
        #expect(desks.split(separator: "\n").contains { $0.hasPrefix("website\t") })
    }
}
}
