import Foundation
import Testing

extension HostScriptTests {
/// What tmux 3.8 runs when the window that a session of a group shows closes, which the rule that ends
/// a view with its window relies on (issue 139). The sessions and the hooks are made by hand on the
/// throwaway socket, as `SessionGroupTests` does, so these tests pin tmux itself, not the script.
///
/// man tmux (3.8), HOOKS, says what each hook is for and nothing about when one runs for which session:
/// - "session-window-changed  Run when a session changes its active window."
/// - "window-unlinked  Run when a window is unlinked from a session."
/// - "window-linked  Run when a window is linked into a session."
/// - "pane-exited  Run when the program running in a pane exits."
/// - "window-closed  Run when a window is closed."
/// - "Hooks are stored as array options ... Like options different hooks may be global or belong to a
///   session, window or pane."
/// and FORMATS: "hook_session  ID of session where hook was run, if any", "hook_window  ID of window
/// where hook was run, if any". Everything else here is what tmux 3.8 was seen to do.
///
/// Every wait ends as soon as its condition holds. The limits are long because CI runners are slow.
@Suite struct WindowCloseHookTests {
    /// A desk's session as the script makes one, in a group of its own, showing its first window.
    private func makeDesk(_ h: HostHarness, _ name: String, windows: Int) throws -> String {
        let next = h.tmux(["display-message", "-p", "#{next_session_id}"]).stdout
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let made = h.tmux(["new-session", "-d", "-P", "-F", "#{session_id}", "-s", name,
                           "-t", "macmosh+g" + next.dropFirst(), "-c", h.home.path])
        let sid = made.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(made.exitCode == 0 && sid.hasPrefix("$"), "no desk \(name): \(made)")
        for _ in 1..<max(windows, 1) { _ = h.tmux(["new-window", "-d", "-t", sid + ":"]) }
        _ = h.tmux(["select-window", "-t", sid + ":0"])
        return sid
    }

    /// A view joined through the desk's session id, showing one window.
    private func makeView(_ h: HostHarness, desk sid: String, _ name: String, on window: String) throws -> String {
        let made = h.tmux(["new-session", "-d", "-t", sid, "-s", name, "-P", "-F", "#{session_id}"])
        let vid = made.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(made.exitCode == 0 && vid.hasPrefix("$"), "no view \(name): \(made)")
        #expect(h.tmux(["select-window", "-t", vid + ":" + window]).exitCode == 0)
        return vid
    }

    private func windowIDs(_ h: HostHarness, _ sid: String) -> [String] {
        h.tmux(["list-windows", "-t", sid + ":", "-F", "#{window_id}"]).stdout.split(separator: "\n").map(String.init)
    }

    private var logName: String { "hooks.log" }

    // A window loop (#{W:#{window_id} }) leaves a space after each window, the last one too.

    private func log(_ h: HostHarness) -> [String] {
        ((try? String(contentsOf: h.home.appendingPathComponent(logName), encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    private func clearLog(_ h: HostHarness) {
        try? "".write(to: h.home.appendingPathComponent(logName), atomically: true, encoding: .utf8)
    }

    /// pane-exited and window-closed belong to no session (hook_session is empty for them), so they are
    /// set globally. The others are set on each session given, and run-shell -t names that session, so
    /// each line reads the session's own state: `<hook> hs=<hook_session> sid=<session the formats read>
    /// hw=<hook_window> cur=<its current window> wins=<its windows>`.
    private func logHooks(_ h: HostHarness, sessions: [String]) {
        let path = h.home.appendingPathComponent(logName).path
        for hook in ["pane-exited", "window-closed"] {
            _ = h.tmux(["set-hook", "-g", hook + "[5]", "run-shell \"echo '\(hook) hw=#{hook_window}' >> '\(path)'\""])
        }
        for sid in sessions {
            for hook in ["session-window-changed", "window-unlinked", "window-linked"] {
                let line = "\(hook) hs=#{hook_session} sid=#{session_id} hw=#{hook_window} cur=#{window_id} wins=#{W:#{window_id} }"
                _ = h.tmux(["set-hook", "-t", sid, hook + "[5]", "run-shell -t '\(sid)' \"echo '\(line)' >> '\(path)'\""])
            }
        }
    }

    /// The lines of one hook for one session.
    private func lines(_ all: [String], _ hook: String, _ sid: String) -> [String] {
        all.filter { $0.hasPrefix(hook + " hs=" + sid + " ") }
    }

    private func field(_ line: String, _ name: String) -> String {
        guard let range = line.range(of: " " + name + "=") else { return "" }
        let rest = line[range.upperBound...]
        if name == "wins" { return rest.trimmingCharacters(in: .whitespaces) }
        return String(rest.prefix { $0 != " " })
    }

    // MARK: 1. A window closes

    /// The window two views show closes, by its shell exiting and then by kill-window. Each session
    /// that showed it gets one session-window-changed, read from that session: the hook's window is its
    /// new current window, and the closed one is already gone from its windows. A session that showed
    /// another window gets none. Every session gets window-unlinked for the closed window.
    @Test func eachSessionThatShowedAClosedWindowGetsSessionWindowChanged() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 4)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[1])
        let two = try makeView(h, desk: desk, "website+2", on: ids[1])
        let three = try makeView(h, desk: desk, "website+3", on: ids[2])
        let all = [desk, one, two, three]
        logHooks(h, sessions: all)
        clearLog(h)

        // The shell in ids[1] exits.
        _ = h.tmux(["send-keys", "-t", ids[1], "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", ids[1], "Enter"])
        try waitFor(seconds: 30) { log(h).contains { $0.hasPrefix("window-closed") } }
        var seen = log(h)
        #expect(seen.first == "pane-exited hw=\(ids[1])", "\(seen)")
        #expect(seen.last == "window-closed hw=\(ids[1])", "\(seen)")
        for line in seen where line.contains(" hs=") {
            #expect(field(line, "hs") == field(line, "sid"), "the formats read another session: \(line)")
        }
        for vid in [one, two] {
            let changed = lines(seen, "session-window-changed", vid)
            #expect(changed.count == 1, "\(vid): \(seen)")
            let line = try #require(changed.first)
            #expect(field(line, "hw") == field(line, "cur"))
            #expect(field(line, "hw") != ids[1])
            #expect(field(line, "wins") == [ids[0], ids[2], ids[3]].joined(separator: " "))
            // Its window-unlinked comes after it.
            let unlinked = try #require(seen.firstIndex { $0.hasPrefix("window-unlinked hs=\(vid) ") && $0.contains(" hw=\(ids[1]) ") })
            #expect(try #require(seen.firstIndex(of: line)) < unlinked)
        }
        for sid in [desk, three] {
            #expect(lines(seen, "session-window-changed", sid).isEmpty, "\(sid): \(seen)")
        }
        for sid in all {
            let unlinked = lines(seen, "window-unlinked", sid).filter { field($0, "hw") == ids[1] }
            #expect(unlinked.count == 1, "\(sid): \(seen)")
            #expect(!field(unlinked.first ?? "", "wins").contains(ids[1]))
        }
        #expect(h.currentWindow(three) == ids[2])
        #expect(h.currentWindow(desk) == ids[0])

        // kill-window on the window the third view shows: no pane-exited, and the same for that view.
        clearLog(h)
        #expect(h.tmux(["kill-window", "-t", ids[2]]).exitCode == 0)
        try waitFor(seconds: 30) { log(h).contains { $0.hasPrefix("window-closed") } }
        seen = log(h)
        #expect(!seen.contains { $0.hasPrefix("pane-exited") }, "\(seen)")
        #expect(seen.last == "window-closed hw=\(ids[2])", "\(seen)")
        let changed = lines(seen, "session-window-changed", three)
        #expect(changed.count == 1, "\(seen)")
        #expect(field(changed.first ?? "", "hw") == field(changed.first ?? "", "cur"))
        #expect(field(changed.first ?? "", "wins") == [ids[0], ids[3]].joined(separator: " "))
        for sid in [desk, one, two] {
            #expect(lines(seen, "session-window-changed", sid).isEmpty, "\(sid): \(seen)")
        }
    }

    // MARK: 2. The person switches windows

    /// select-window and next-window in one session run session-window-changed for that session only;
    /// the window it left is still one of its windows, and nothing is unlinked.
    @Test func switchingWindowsRunsSessionWindowChangedForThatSessionOnly() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 3)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[0])
        let two = try makeView(h, desk: desk, "website+2", on: ids[0])
        logHooks(h, sessions: [desk, one, two])
        clearLog(h)

        #expect(h.tmux(["select-window", "-t", one + ":" + ids[2]]).exitCode == 0)
        try waitFor(seconds: 30) { !log(h).isEmpty }
        Thread.sleep(forTimeInterval: 0.5)
        var seen = log(h)
        #expect(seen.count == 1, "\(seen)")
        #expect(seen.first == "session-window-changed hs=\(one) sid=\(one) hw=\(ids[2]) cur=\(ids[2]) wins=\(ids.joined(separator: " ")) ", "\(seen)")

        clearLog(h)
        #expect(h.tmux(["next-window", "-t", one]).exitCode == 0)
        try waitFor(seconds: 30) { !log(h).isEmpty }
        Thread.sleep(forTimeInterval: 0.5)
        seen = log(h)
        #expect(seen == ["session-window-changed hs=\(one) sid=\(one) hw=\(ids[0]) cur=\(ids[0]) wins=\(ids.joined(separator: " ")) "], "\(seen)")
        #expect(h.currentWindow(two) == ids[0])
        #expect(h.currentWindow(desk) == ids[0])
    }

    /// swap-window changes the window two sessions of a group show without running
    /// session-window-changed for either: each session keeps its place (index), and the windows at
    /// those places trade. man tmux (3.8), swap-window: "This is similar to link-window, except the
    /// source and destination windows are swapped." So a view's remembered window can fall behind the
    /// window it shows, and only window-unlinked (pinned above for every session of the group) tells
    /// it when the remembered one goes.
    @Test func swapWindowRunsNoSessionWindowChangedForGroupedSessions() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 4)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[1])
        let two = try makeView(h, desk: desk, "website+2", on: ids[2])
        logHooks(h, sessions: [desk, one, two])
        clearLog(h)
        let index = { (w: String) in
            h.tmux(["display-message", "-p", "-t", w, "#{window_index}"]).stdout.trimmingCharacters(in: .newlines)
        }
        #expect(h.tmux(["swap-window", "-d", "-s", desk + ":" + index(ids[1]), "-t", desk + ":" + index(ids[2])]).exitCode == 0)
        #expect(h.currentWindow(one) == ids[2])
        #expect(h.currentWindow(two) == ids[1])
        // A marker: the desk switching windows runs the hook for the desk, after anything the swap ran.
        #expect(h.tmux(["select-window", "-t", desk + ":" + ids[3]]).exitCode == 0)
        try waitFor(seconds: 30) { !lines(log(h), "session-window-changed", desk).isEmpty }
        let seen = log(h)
        for sid in [one, two] {
            #expect(lines(seen, "session-window-changed", sid).isEmpty, "\(sid): \(seen)")
        }
    }

    /// After a kill-window, a session's own window-unlinked hook was seen to run also for other
    /// sessions of the group (hook_session names the other one), and before that session's own
    /// session-window-changed. Run for the session itself, it comes after its session-window-changed,
    /// as it does when the shell exits (pinned above). So a view's window-unlinked hook must check
    /// hook_session. Each hook adds a word to a server option (no process): `<hook>:<owner>:<hook_session>`.
    @Test func afterKillWindowASessionsWindowUnlinkedHookAlsoRunsForOthers() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 4)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[1])
        let two = try makeView(h, desk: desk, "website+2", on: ids[2])
        for vid in [one, two] {
            _ = h.tmux(["set-hook", "-t", vid, "session-window-changed[5]", "set-option -s -F -a @trace 'SWC:\(vid):#{hook_session} '"])
            _ = h.tmux(["set-hook", "-t", vid, "window-unlinked[5]", "set-option -s -F -a @trace 'WU:\(vid):#{hook_session} '"])
        }
        let trace = { h.tmux(["show-options", "-sv", "@trace"]).stdout.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init) }
        #expect(h.tmux(["kill-window", "-t", ids[2]]).exitCode == 0)
        try waitFor(seconds: 30) { trace().contains("WU:\(two):\(two)") }
        Thread.sleep(forTimeInterval: 0.5)
        let seen = trace()
        #expect(seen.filter { $0.hasPrefix("SWC:") } == ["SWC:\(two):\(two)"], "\(seen)")
        let changed = try #require(seen.firstIndex(of: "SWC:\(two):\(two)"))
        let own = try #require(seen.firstIndex(of: "WU:\(two):\(two)"))
        #expect(changed < own, "\(seen)")
        #expect(seen.prefix(changed).contains { $0.hasPrefix("WU:\(two):") && $0 != "WU:\(two):\(two)" }, "\(seen)")
    }

    /// session-window-changed carries the window the session showed just before the change, as the format
    /// hook_old_window: for a switch, a window closed by its shell, by kill-window and by kill-pane, and a
    /// window that a swap moved the session onto. The format is not in man tmux (3.8); tmux 3.8's source
    /// has it (session.c, session_fire_window_changed). It expands inside a window loop too: the last
    /// field says whether the old window is still one of the session's windows. A window the session
    /// doesn't show runs no hook for it. Each hook adds a word to an option of the session (no process),
    /// set with -F -t naming it, so the formats are read for that session as the view's if-shell -F -t
    /// reads them: `SWC:<hook_old_window>:<window_id>:<1 if the old window is still there>`. (A server
    /// option set with -F and no -t was seen to read #{window_id} of another session of the group when a
    /// window closed; hook_old_window was the same either way.)
    @Test func sessionWindowChangedNamesTheWindowShownBefore() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 6)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[0])
        let two = try makeView(h, desk: desk, "website+2", on: ids[4])
        _ = h.tmux(["set-hook", "-t", one, "session-window-changed[5]",
                    "set-option -t '\(one)' -F -a @trace 'SWC:#{hook_old_window}:#{window_id}:#{W:#{?#{==:#{window_id},#{hook_old_window}},1,}} '"])
        let trace = { h.tmux(["show-options", "-t", one, "-v", "@trace"]).stdout.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init) }
        let clear = { _ = h.tmux(["set-option", "-t", one, "@trace", ""]) }
        func word(_ step: String) throws -> String {
            try waitFor(seconds: 30) { !trace().isEmpty }
            Thread.sleep(forTimeInterval: 0.5)
            let seen = trace()
            #expect(seen.count == 1, "\(step): \(seen)")
            return seen.first ?? ""
        }
        var seen = ""
        let index = { (w: String) in
            h.tmux(["display-message", "-p", "-t", w, "#{window_index}"]).stdout.trimmingCharacters(in: .newlines)
        }

        // 1. A switch by select-window.
        clear()
        #expect(h.tmux(["select-window", "-t", one + ":" + ids[1]]).exitCode == 0)
        seen = try word("select-window")
        #expect(seen == "SWC:\(ids[0]):\(ids[1]):1")

        // 2. A switch by next-window.
        clear()
        #expect(h.tmux(["next-window", "-t", one]).exitCode == 0)
        seen = try word("next-window")
        #expect(seen == "SWC:\(ids[1]):\(ids[2]):1")

        // 3. The shell of the window it shows exits.
        clear()
        _ = h.tmux(["send-keys", "-t", ids[2], "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", ids[2], "Enter"])
        seen = try word("exit")
        var now = try #require(h.currentWindow(one))
        #expect(now != ids[2])
        #expect(seen == "SWC:\(ids[2]):\(now):")

        // 4. kill-window on the window it shows.
        var shown = now
        clear()
        #expect(h.tmux(["kill-window", "-t", shown]).exitCode == 0)
        seen = try word("kill-window")
        now = try #require(h.currentWindow(one))
        #expect(now != shown)
        #expect(seen == "SWC:\(shown):\(now):")

        // 5. kill-pane on the only pane of the window it shows.
        shown = now
        let panes = h.tmux(["list-panes", "-t", shown, "-F", "#{pane_id}"]).stdout.split(separator: "\n").map(String.init)
        try #require(panes.count == 1, "\(panes)")
        clear()
        #expect(h.tmux(["kill-pane", "-t", panes[0]]).exitCode == 0)
        seen = try word("kill-pane")
        now = try #require(h.currentWindow(one))
        #expect(now != shown)
        #expect(seen == "SWC:\(shown):\(now):")

        // 6. A swap moves it onto the window two shows (no word, pinned above), which then closes: the
        // old window is the one the swap moved it onto.
        try #require(now != ids[4], "one shows \(now)")
        clear()
        #expect(h.tmux(["swap-window", "-d", "-s", desk + ":" + index(now), "-t", desk + ":" + index(ids[4])]).exitCode == 0)
        #expect(h.currentWindow(one) == ids[4])
        #expect(h.currentWindow(two) == now)
        #expect(h.tmux(["kill-window", "-t", ids[4]]).exitCode == 0)
        seen = try word("swap, then kill-window")
        now = try #require(h.currentWindow(one))
        #expect(seen == "SWC:\(ids[4]):\(now):")

        // 7. kill-window on a window it doesn't show: no word.
        let other = try #require(windowIDs(h, desk).first { $0 != now }, "\(windowIDs(h, desk))")
        clear()
        #expect(h.tmux(["kill-window", "-t", other]).exitCode == 0)
        Thread.sleep(forTimeInterval: 1)
        #expect(trace().isEmpty, "\(trace())")
        #expect(h.currentWindow(one) == now)
    }

    /// set-hook -R runs a session's own session-window-changed hook at once, as a tmux whose hooks carry
    /// no old window runs it: hook_old_window is empty. man tmux (3.8), set-hook: "With -R, run
    /// hook-name immediately." What the formats read is what tmux 3.8 was seen to do.
    @Test func aHookRunWithSetHookRHasNoOldWindow() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 2)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[1])
        _ = h.tmux(["set-hook", "-t", one, "session-window-changed[1089]",
                    "set-option -s -F -a @trace 'SWC:#{session_id}:#{window_id}:old=#{hook_old_window} '"])
        let trace = { h.tmux(["show-options", "-sv", "@trace"]).stdout.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init) }
        let ran = h.tmux(["set-hook", "-R", "-t", one, "session-window-changed"])
        #expect(ran.exitCode == 0, "\(ran)")
        try waitFor(seconds: 30) { !trace().isEmpty }
        Thread.sleep(forTimeInterval: 0.5)
        #expect(trace() == ["SWC:\(one):\(ids[1]):old="], "\(trace())")
    }

    // MARK: 3. The last window

    /// When the group's last window closes, every session closes and none gets session-window-changed.
    @Test func whenTheLastWindowClosesNoSessionGetsSessionWindowChanged() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 1)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[0])
        let two = try makeView(h, desk: desk, "website+2", on: ids[0])
        logHooks(h, sessions: [desk, one, two])
        clearLog(h)
        _ = h.tmux(["send-keys", "-t", ids[0], "-l", "--", "exit"])
        _ = h.tmux(["send-keys", "-t", ids[0], "Enter"])
        try waitFor(seconds: 30) { h.sessionNames().isEmpty }
        Thread.sleep(forTimeInterval: 0.5)
        #expect(!log(h).contains { $0.hasPrefix("session-window-changed") }, "\(log(h))")
    }

    // MARK: 4. A session's own hook

    /// A hook set on one session takes the place of the global hook of the same name for that session:
    /// tmux reads the session's own array and doesn't add the global one's members. Other sessions
    /// still run the global one.
    @Test func aSessionsOwnHookTakesThePlaceOfTheGlobalOne() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 2)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[0])
        let two = try makeView(h, desk: desk, "website+2", on: ids[0])
        let path = h.home.appendingPathComponent(logName).path
        _ = h.tmux(["set-hook", "-g", "session-window-changed[0]", "run-shell \"echo 'global #{hook_session}' >> '\(path)'\""])
        _ = h.tmux(["set-hook", "-t", one, "session-window-changed[1089]", "run-shell \"echo 'own #{hook_session}' >> '\(path)'\""])
        clearLog(h)
        _ = h.tmux(["select-window", "-t", one + ":" + ids[1]])
        _ = h.tmux(["select-window", "-t", two + ":" + ids[1]])
        try waitFor(seconds: 30) { log(h).count >= 2 }
        Thread.sleep(forTimeInterval: 0.5)
        #expect(log(h).sorted() == ["global \(two)", "own \(one)"], "\(log(h))")
    }

    // MARK: 5. Ending a session from a hook

    /// A session ended by a command that a hook runs (kill-session, or kill-session through run-shell -C
    /// -d) runs no session-closed hook, so the exit path would never see it. A view whose client is
    /// detached from a hook, with destroy-unattached on as a tab's view has, is ended by tmux itself
    /// after the hook, and session-closed runs for it. Every client of the three views exits.
    @Test func onlyAViewEndedThroughItsDetachedClientRunsSessionClosed() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 4)
        let ids = windowIDs(h, desk)
        let path = h.home.appendingPathComponent(logName).path
        _ = h.tmux(["set-hook", "-g", "session-closed[7]", "run-shell \"echo 'closed #{hook_session}' >> '\(path)'\""])
        var made: [String] = []
        for (n, end) in ["kill-session -t 'V'", "run-shell -C -d 0 \"kill-session -t 'V'\"", "detach-client -s 'V'"].enumerated() {
            let vid = try makeView(h, desk: desk, "website+\(n)", on: ids[n + 1])
            try h.startClient("c\(n)", ["tmux", "-L", h.socket, "attach-session", "-t", vid,
                                        ";", "set-option", "-t", vid, "destroy-unattached", "on"])
            try waitFor(seconds: 30) { h.sessionFormat(vid, "#{session_attached}|#{destroy-unattached}") == "1|on" }
            _ = h.tmux(["set-hook", "-t", vid, "session-window-changed[1089]", end.replacingOccurrences(of: "V", with: vid)])
            made.append(vid)
        }
        clearLog(h)
        for n in 0..<3 { #expect(h.tmux(["kill-window", "-t", ids[n + 1]]).exitCode == 0) }
        try waitFor(seconds: 30) { h.sessionNames() == ["website"] && h.clients().isEmpty }
        try waitFor(seconds: 30) { log(h).contains("closed \(made[2])") }
        Thread.sleep(forTimeInterval: 1)
        #expect(log(h) == ["closed \(made[2])"], "\(log(h))")
    }

    // MARK: 6. Formats

    /// The formats a hook can decide with, read for a session named by its id (as if-shell -F -t and
    /// set-option -F -t read them): a user option of the session inside a window loop, a session loop
    /// that finds one session by its id, the group's size, and the operators !, && and e|>.
    @Test func theFormatsAViewsHookCanDecideWith() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let desk = try makeDesk(h, "website", windows: 2)
        let ids = windowIDs(h, desk)
        let one = try makeView(h, desk: desk, "website+1", on: ids[1])
        let read = { (sid: String, format: String) in
            h.tmux(["display-message", "-p", "-t", sid, format]).stdout.trimmingCharacters(in: .newlines)
        }
        let has = "#{W:#{?#{==:#{window_id},#{@w}},1,}}"
        _ = h.tmux(["set-option", "-t", one, "@w", ids[1]])
        #expect(read(one, has) == "1")
        #expect(read(one, "#{!:\(has)}") == "0")
        _ = h.tmux(["set-option", "-t", one, "@w", "@999"])
        #expect(read(one, has) == "")
        #expect(read(one, "#{!:\(has)}") == "1")
        // The option is the session's own: the desk has none.
        #expect(read(desk, "#{@w}") == "")
        #expect(read(one, "#{e|>:#{session_group_size},1}") == "1")
        #expect(read(one, "#{&&:#{@w},#{e|>:#{session_group_size},1}}") == "1")
        #expect(read(one, "#{&&:#{@none},1}") == "0")
        // -F on set-option expands for the session it names.
        _ = h.tmux(["set-option", "-F", "-t", one, "@w", "#{window_id}"])
        #expect(read(one, "#{@w}") == ids[1])
        // A session loop (#{S:...}) over the server's sessions is not empty while the desk's session,
        // named by its id, is there.
        let deskThere = "#{S:#{?#{==:#{session_id},\(desk)},1,}}"
        #expect(read(one, deskThere) == "1")
        #expect(read(one, "#{&&:#{@w},\(deskThere)}") == "1")
        #expect(h.tmux(["kill-session", "-t", desk]).exitCode == 0)
        #expect(read(one, "#{e|>:#{session_group_size},1}") == "0")
        #expect(read(one, deskThere) == "")
        #expect(read(one, "#{&&:#{@w},\(deskThere)}") == "0")
    }
}
}
