import Foundation
import Testing

extension HostScriptTests {
/// Reading one window's history (issue 184, 0.15.0): `history <desk> <window id> [--lines N | --all]` prints the
/// text of the window's active pane, from N lines of history back (2000 unless given, or all of it with --all) to
/// the bottom of the visible pane, and changes nothing on the desk server.
///
/// man tmux (3.8), capture-pane: "-S and -E specify the starting and ending line numbers, zero is the first line
/// of the visible pane and negative numbers are lines in the history. '-' to -S is the start of the history and to
/// -E the end of the visible pane." The manual does not say where a capture with -S -N and no -E ends, whether -S
/// counts screen rows or joined lines under -J, or what is left to read while a full-screen program runs: each of
/// those is pinned here on real tmux, and `whereADefaultFetchStartsAndEnds` prints the version the run used.
///
/// Each window under test runs its command and then `exec sleep`, so what the command printed stays on the pane
/// with no prompt after it. Every wait ends as soon as its condition holds; the limits are long because CI runners
/// are slow.
@Suite struct HistoryTests {
    private static let fullScreen = "That window shows a full-screen program and has no earlier history.\n"
    private static let closed = "That window has closed.\n"
    private static let couldNotRead = "The remote Mac couldn't read that window's history.\n"
    private static let tooLarge = "That window's history is too large to fetch at once. Fetch fewer lines with --lines.\n"

    private func hostLog(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/host.log"), encoding: .utf8)) ?? ""
    }

    private func wait(_ h: HostHarness, seconds: Double = 30, line: UInt = #line, _ condition: () -> Bool) throws {
        do {
            try waitFor(seconds: seconds, condition)
        } catch {
            let log = hostLog(h).split(separator: "\n").suffix(20).joined(separator: "\n")
            Issue.record(Comment(rawValue: "timed out after \(Int(seconds)) s (HistoryTests.swift:\(line))\n"
                + "[host.log]\n\(log)\n[sessions]\n\(h.sessionNames())"))
            throw error
        }
    }

    /// The id of the session with exactly this name, or nil.
    private func lookup(_ h: HostHarness, _ name: String) -> String? {
        let text = h.tmux(["list-sessions", "-F", "#{session_id}|#{session_name}"]).stdout
        let line = text.split(separator: "\n").first { $0.hasSuffix("|" + name) }
        return line.map { String($0.split(separator: "|")[0]) }
    }

    /// One format of a pane, a window or a session.
    private func format(_ h: HostHarness, _ target: String, _ format: String) -> String {
        h.tmux(["display-message", "-p", "-t", target, format]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A new window in the desk (made first when it does not exist yet) that runs `command` and then sleeps.
    /// Returns the desk's session id, the window's id and its pane's id, once the sleep has started.
    private func window(_ h: HostHarness, desk: String, running command: String,
                        line: UInt = #line) throws -> (sid: String, window: String, pane: String) {
        if lookup(h, desk) == nil { #expect(h.run(["desk-new", desk, h.home.path]).exitCode == 0) }
        let sid = try #require(lookup(h, desk), "no session \(desk): \(h.sessionNames())")
        let made = h.tmux(["new-window", "-d", "-P", "-F", "#{window_id}|#{pane_id}", "-t", sid + ":",
                           command + "; exec sleep 99999"])
        let ids = made.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|").map(String.init)
        try #require(made.exitCode == 0 && ids.count == 2, "new-window: \(made.stdout)")
        try wait(h, line: line) { format(h, ids[1], "#{pane_current_command}") == "sleep" }
        return (sid, ids[0], ids[1])
    }

    /// The visible rows of a pane, as tmux captures them with no -S, without the blank rows at the bottom.
    private func visible(_ h: HostHarness, _ pane: String) -> [String] {
        var rows = h.tmux(["capture-pane", "-p", "-t", pane]).stdout
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while rows.last == "" { rows.removeLast() }
        return rows
    }

    /// The lines of what the script printed: it ends its text with one newline.
    private func lines(_ text: String) -> [String] {
        var all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if all.last == "" { all.removeLast() }
        return all
    }

    private func numbers(_ range: ClosedRange<Int>) -> String {
        range.map(String.init).joined(separator: "\n") + "\n"
    }

    /// The real tmux's path, read before any stand-in is put first on PATH.
    private func realTmux(_ h: HostHarness) throws -> String {
        let real = h.shell("command -v tmux").stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(real.hasPrefix("/") && !real.hasPrefix(h.stubFolder.path), "tmux: \(real)")
        return real
    }

    /// A stand-in for tmux, first on PATH: for the tmux subcommands `cases` names it does what the case says, and
    /// for every other call it runs the real tmux at `real`. `cases` gets that path and returns `case` branches.
    private func standIn(_ h: HostHarness, _ real: String, _ cases: (String) -> String) throws {
        try h.stub("tmux", script: """
            for a in "$@"; do
                case "$a" in
            \(cases(real))
                esac
            done
            exec '\(real)' "$@"
            """)
    }

    // MARK: - How much comes back

    /// -S -N with no -E ends at the bottom of the visible pane, so a fetch is N lines of history and then the
    /// screen. The inference in the design (#184) is proven here with the line numbers seq printed.
    @Test func whereADefaultFetchStartsAndEnds() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        print("HistoryTests: \(h.shell("tmux -V").stdout.trimmingCharacters(in: .whitespacesAndNewlines))")
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "seq 1 3000")
        try wait(h) { visible(h, w.pane).last == "3000" }
        let first = try #require(Int(visible(h, w.pane).first ?? ""), "screen: \(visible(h, w.pane))")
        #expect(first > 2001)

        let all = h.run(["history", "Den", w.window, "--all"])
        #expect(all.exitCode == 0)
        #expect(all.stderr == "")
        #expect(all.stdout == numbers(1...3000))

        let usual = h.run(["history", "Den", w.window])
        #expect(usual.exitCode == 0)
        #expect(usual.stdout == numbers((first - 2000)...3000))
        #expect(!lines(usual.stdout).contains("1"))
        #expect(lines(usual.stdout).contains("3000"))

        let ten = h.run(["history", "Den", w.window, "--lines", "10"])
        #expect(ten.exitCode == 0)
        #expect(ten.stdout == numbers((first - 10)...3000))

        let more = h.run(["history", "Den", w.window, "--lines", "9999999"])
        #expect(more.exitCode == 0)
        #expect(more.stdout == numbers(1...3000))
    }

    /// -S counts screen rows, not the lines -J joins: one row back from the screen is the last row of a line that
    /// wrapped, and that row comes back alone. So "--lines N" can print fewer than N lines.
    @Test func aWrappedLineCountsAsTheRowsItTakes() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "Den", h.home.path]).exitCode == 0)
        let sid = try #require(lookup(h, "Den"))
        let size = format(h, sid + ":", "#{pane_width} #{pane_height}").split(separator: " ").compactMap { Int($0) }
        try #require(size.count == 2 && size[0] > 20 && size[1] > 3, "size: \(size)")
        let (width, height) = (size[0], size[1])
        // Three rows: two full ones and 17 characters on the third. Then the screen is filled by seq, with the
        // cursor on the last row, so the wide line is all the history there is.
        let wide = 2 * width + 17
        let w = try window(h, desk: "Den", running: "printf '%0\(wide)d\\n' 0 | tr 0 x; seq 1 \(height - 1)")
        try wait(h) { visible(h, w.pane).last == String(height - 1) }
        #expect(format(h, w.pane, "#{history_size}") == "3")

        let one = h.run(["history", "Den", w.window, "--lines", "1"])
        #expect(one.exitCode == 0)
        #expect(lines(one.stdout) == [String(repeating: "x", count: 17)] + (1...(height - 1)).map(String.init))

        let three = h.run(["history", "Den", w.window, "--lines", "3"])
        #expect(three.exitCode == 0)
        #expect(lines(three.stdout) == [String(repeating: "x", count: wide)] + (1...(height - 1)).map(String.init))
    }

    /// A pane that printed nothing gives nothing, and exit 0: the Mac side trims what comes back.
    @Test func aFreshPaneGivesNothing() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: ":")
        let out = h.run(["history", "Den", w.window])
        #expect(out.exitCode == 0)
        #expect(out.stderr == "")
        #expect(out.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "")
    }

    /// A window with two panes gives its active pane only.
    @Test func aWindowWithTwoPanesGivesItsActivePane() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "echo LEFT-MARKER")
        let split = h.tmux(["split-window", "-P", "-F", "#{pane_id}", "-t", w.pane, "echo RIGHT-MARKER; exec sleep 99999"])
        let right = split.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(split.exitCode == 0 && right.hasPrefix("%"), "split-window: \(split.stdout)")
        try wait(h) { visible(h, right).contains("RIGHT-MARKER") && visible(h, w.pane).contains("LEFT-MARKER") }
        #expect(format(h, right, "#{pane_active}") == "1")

        let first = h.run(["history", "Den", w.window])
        #expect(first.exitCode == 0)
        #expect(first.stdout.contains("RIGHT-MARKER"))
        #expect(!first.stdout.contains("LEFT-MARKER"))

        #expect(h.tmux(["select-pane", "-t", w.pane]).exitCode == 0)
        let second = h.run(["history", "Den", w.window])
        #expect(second.exitCode == 0)
        #expect(second.stdout.contains("LEFT-MARKER"))
        #expect(!second.stdout.contains("RIGHT-MARKER"))

        // The log has the command and its result, never the pane's text.
        #expect(hostLog(h).contains("\thistory\t"))
        #expect(!hostLog(h).contains("MARKER"))
    }

    // MARK: - A full-screen program

    /// A program on the alternate screen with no history before it: exit 10 and one line. This shows tmux's
    /// alternate_on flag in practice, with a pane that only asks for the alternate screen.
    @Test func aFullScreenProgramWithNoHistoryIsRefused() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "printf '\\033[?1049h'; echo ALT-MARKER")
        try wait(h) { format(h, w.pane, "#{alternate_on}") == "1" && visible(h, w.pane).contains("ALT-MARKER") }
        #expect(format(h, w.pane, "#{history_size}") == "0")

        let out = h.run(["history", "Den", w.window])
        #expect(out.exitCode == 10)
        #expect(out.stderr == Self.fullScreen)
        #expect(out.stdout == "")
    }

    /// A program on the alternate screen after earlier output: the history from before it is still there to read,
    /// and the program's own screen is left out. So is the screen that showed when the program started: tmux keeps
    /// it aside for when the program ends, not in the history (seen with tmux 3.8 here: seq's last screenful, up to
    /// 3000, does not come back). The design for #184 expected line 3000; this test settled it.
    @Test func aFullScreenProgramLeavesTheEarlierHistory() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "seq 1 3000; printf '\\033[?1049h'; echo ALT-MARKER")
        try wait(h) { format(h, w.pane, "#{alternate_on}") == "1" && visible(h, w.pane).contains("ALT-MARKER") }
        let size = Int(format(h, w.pane, "#{history_size}")) ?? 0
        try #require(size > 2000 && size < 3000, "history_size: \(size)")

        let all = h.run(["history", "Den", w.window, "--all"])
        #expect(all.exitCode == 0)
        #expect(!all.stdout.contains("ALT-MARKER"))
        #expect(all.stdout == numbers(1...size))

        let usual = h.run(["history", "Den", w.window])
        #expect(usual.exitCode == 0)
        #expect(!usual.stdout.contains("ALT-MARKER"))
        #expect(usual.stdout == numbers((size - 1999)...size))
    }

    // MARK: - What the text can hold

    /// What capture-pane -p -J gives back for a pane that printed raw escape sequences, a bell and a title: the
    /// test prints it, and pins that no control character comes through. The Mac side cleans the text either way.
    @Test func rawEscapesInAPaneDoNotComeBack() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "printf 'A\\033[31mRED\\033[0mB\\007C\\033]0;T\\007D\\n'; seq 1 60")
        try wait(h) { visible(h, w.pane).last == "60" }

        let out = h.run(["history", "Den", w.window, "--all"])
        #expect(out.exitCode == 0)
        let first = lines(out.stdout).first ?? ""
        print("HistoryTests: the first line came back as \(first.unicodeScalars.map { $0.escaped(asASCII: true) }.joined())")
        #expect(first == "AREDBCD")
        #expect(!out.stdout.unicodeScalars.contains { ($0.value < 0x20 && $0 != "\n") || (0x7F...0x9F).contains($0.value) })
    }

    /// A capture larger than the cap is refused whole: nothing on stdout. The size is counted in bytes, not
    /// characters, though the locale is UTF-8: ten é are twenty bytes. MACMOSH_HISTORY_CAP sets a small cap for
    /// the test.
    @Test func aCaptureOverTheCapIsRefusedAndTheCapCountsBytes() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        h.setEnvironment("LC_ALL", "en_US.UTF-8")
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "printf '\\303\\251%.0s' 1 2 3 4 5 6 7 8 9 10; printf '\\n'")
        let ten = String(repeating: "\u{E9}", count: 10)
        try wait(h) { visible(h, w.pane).first == ten }

        h.setEnvironment("MACMOSH_HISTORY_CAP", "19")
        let over = h.run(["history", "Den", w.window])
        #expect(over.exitCode == 1)
        #expect(over.stderr == Self.tooLarge)
        #expect(over.stdout == "")

        h.setEnvironment("MACMOSH_HISTORY_CAP", "20")
        let at = h.run(["history", "Den", w.window])
        #expect(at.exitCode == 0)
        #expect(at.stdout == ten + "\n")
    }

    // MARK: - Desks, windows and refusals

    @Test func aMissingDeskOrAClosedWindowIsExit4() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        // With no desk server there is no window, and none is started.
        let none = h.run(["history", "Loft", "@1"])
        #expect(none.exitCode == 4)
        #expect(none.stderr == "macmosh-host: no such desk: Loft\n")
        #expect(none.stdout == "")
        #expect(h.tmux(["list-sessions"]).exitCode != 0)

        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "echo DEN-MARKER")
        let attic = try window(h, desk: "Attic", running: "echo ATTIC-MARKER")

        let missing = h.run(["history", "Loft", w.window])
        #expect(missing.exitCode == 4)
        #expect(missing.stderr == "macmosh-host: no such desk: Loft\n")

        let gone = h.run(["history", "Den", "@999"])
        #expect(gone.exitCode == 4)
        #expect(gone.stderr == Self.closed)
        #expect(gone.stdout == "")

        // Another desk's window is not this desk's.
        let other = h.run(["history", "Den", attic.window])
        #expect(other.exitCode == 4)
        #expect(other.stderr == Self.closed)
        #expect(!other.stdout.contains("ATTIC-MARKER"))
    }

    /// When list-panes gives no active pane, the window counts as closed and capture-pane is never run.
    @Test func noActivePaneCountsAsClosedAndNothingIsCaptured() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "echo DEN-MARKER")
        try standIn(h, try realTmux(h)) { real in """
                    list-panes) exit 0 ;;
                    capture-pane) echo ran >> "$HOME/capture.log"; exec '\(real)' "$@" ;;
            """ }
        let out = h.run(["history", "Den", w.window])
        #expect(out.exitCode == 4)
        #expect(out.stderr == Self.closed)
        #expect(out.stdout == "")
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent("capture.log").path))
    }

    /// A pane id or a history size that is not what tmux writes counts as closed too.
    @Test func aStrangePaneLineCountsAsClosed() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "echo DEN-MARKER")
        let real = try realTmux(h)
        for line in ["x1|1|0|5", "%1|1|0|x", "%|1|0|5", "%1|0|0|5"] {
            try standIn(h, real) { real in """
                        list-panes) echo '\(line)'; exit 0 ;;
                        capture-pane) echo ran >> "$HOME/capture.log"; exec '\(real)' "$@" ;;
                """ }
            let out = h.run(["history", "Den", w.window])
            #expect(out.exitCode == 4, "\(line)")
            #expect(out.stderr == Self.closed, "\(line)")
        }
        #expect(!FileManager.default.fileExists(atPath: h.home.appendingPathComponent("capture.log").path))
    }

    /// A capture that fails: one fixed sentence and exit 1, and nothing of tmux's own words. When the window closed
    /// meanwhile, it says so instead.
    @Test func aFailedCaptureGivesOneSentenceAndNoTmuxText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "echo DEN-MARKER")
        let real = try realTmux(h)
        try standIn(h, real) { _ in """
                    capture-pane) echo 'tmux says: something went wrong' >&2; echo DEN-MARKER; exit 1 ;;
            """ }
        let failed = h.run(["history", "Den", w.window])
        #expect(failed.exitCode == 1)
        #expect(failed.stderr == Self.couldNotRead)
        #expect(failed.stdout == "")
        #expect(hostLog(h).contains("Den: capture failed"))

        try standIn(h, real) { real in """
                    capture-pane) '\(real)' -L "$MACMOSH_SOCKET" kill-window -t '\(w.window)'; echo 'tmux says: no such pane' >&2; exit 1 ;;
            """ }
        let closed = h.run(["history", "Den", w.window])
        #expect(closed.exitCode == 4)
        #expect(closed.stderr == Self.closed)
        #expect(closed.stdout == "")
    }

    /// The arguments come in one order: the desk, the window id, then nothing, --all or --lines N. Anything else is
    /// exit 2 with one line, before anything is looked up.
    @Test func badArgumentsAreUsageErrors() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let shape = "macmosh-host: usage: history <desk> <window id> [--lines N | --all]\n"
        let id = "macmosh-host: the window must be given by its id, such as @3\n"
        let count = "macmosh-host: --lines takes a whole number from 1 to 9999999\n"
        let cases: [([String], String)] = [
            (["Den"], shape),
            ([], shape),
            (["Den", "@1", "--all", "--all"], shape),
            (["Den", "@1", "--lines", "5", "--all"], shape),
            (["Den", "@1", "--all", "--lines", "5"], shape),
            (["Den", "@1", "--lines"], shape),
            (["Den", "@1", "--bogus"], shape),
            (["Den", "@1", "--lines", "5", "--lines", "6"], shape),
            (["--all", "Den", "@1"], shape),
            (["--lines", "5", "Den", "@1"], shape),
            (["Den", "@03"], id),
            (["Den", "x"], id),
            (["Den", "@"], id),
            (["Den", "@1x"], id),
            (["Den", "@1", "--lines", "0"], count),
            (["Den", "@1", "--lines", "010"], count),
            (["Den", "@1", "--lines", "x"], count),
            (["Den", "@1", "--lines", ""], count),
            (["Den", "@1", "--lines", "-5"], count),
            (["Den", "@1", "--lines", "12345678"], count),
        ]
        for (arguments, line) in cases {
            let out = h.run(["history"] + arguments)
            #expect(out.exitCode == 2, "\(arguments)")
            #expect(out.stderr == line, "\(arguments)")
            #expect(out.stdout == "", "\(arguments)")
        }
        // The largest count and a plain shape pass the checks; with no desk server they end at the desk.
        for arguments in [["Den", "@1", "--lines", "9999999"], ["Den", "@1", "--lines", "1"], ["Den", "@0", "--all"]] {
            #expect(h.run(["history"] + arguments).exitCode == 4, "\(arguments)")
        }
    }

    /// Nothing changes on the desk server: no window, no buffer, no mode, no history.
    @Test func aFetchChangesNothing() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let w = try window(h, desk: "Den", running: "seq 1 3000")
        try wait(h) { visible(h, w.pane).last == "3000" }
        func snapshot() -> [String] {
            [
                h.tmux(["list-sessions", "-F", "#{session_id} #{session_windows} #{session_attached}"]).stdout,
                h.tmux(["list-windows", "-a", "-F", "#{session_id} #{window_id} #{window_index} #{window_active} #{window_panes}"]).stdout,
                h.tmux(["list-panes", "-a", "-F", "#{pane_id} #{pane_active} #{pane_in_mode} #{history_size} #{alternate_on}"]).stdout,
                h.tmux(["list-buffers"]).stdout,
            ]
        }
        let before = snapshot()
        #expect(h.run(["history", "Den", w.window]).exitCode == 0)
        #expect(h.run(["history", "Den", w.window, "--all"]).exitCode == 0)
        #expect(h.run(["history", "Den", w.window, "--lines", "5"]).exitCode == 0)
        #expect(snapshot() == before)
        #expect(format(h, w.pane, "#{pane_in_mode}") == "0")
    }
}
}
