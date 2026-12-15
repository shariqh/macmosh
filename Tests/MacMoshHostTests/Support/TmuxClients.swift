import Foundation
import Testing

/// Terminal clients for tests that need a real one: a tab over mosh or ssh is a tmux client with a
/// terminal of its own, and tmux treats it differently from a command run without one.
///
/// Each client runs under `script`, which gives it a pseudo terminal of the given size. Its input is a
/// `sleep`, so it stays attached until the test ends it; the test's own server goes away in `cleanUp`.
extension HostHarness {
    /// Starts `argv` in a terminal of `cols` x `rows` in the background. The environment is the
    /// harness's own (the throwaway socket, the temporary HOME).
    func startClient(_ label: String, cols: Int = 80, rows: Int = 24, _ argv: [String]) throws {
        let file = home.appendingPathComponent("client-\(label).sh")
        let quoted = argv.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ")
        try "stty cols \(cols) rows \(rows)\nexec env TERM=xterm-256color \(quoted)\n"
            .write(to: file, atomically: true, encoding: .utf8)
        _ = shell("(sleep 120 | script -q /dev/null /bin/sh '\(file.path)' >/dev/null 2>&1 &)")
    }

    /// As `startClient`, but everything the client writes to its terminal is kept, byte for byte, in the
    /// file this returns (`script -F` flushes after each write), so a test can read the titles tmux sends.
    @discardableResult
    func startRecordedClient(_ label: String, cols: Int = 80, rows: Int = 24, _ argv: [String]) throws -> URL {
        let file = home.appendingPathComponent("client-\(label).sh")
        let record = home.appendingPathComponent("typescript-\(label)")
        let quoted = argv.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ")
        try "stty cols \(cols) rows \(rows)\nexec env TERM=xterm-256color LC_ALL=en_US.UTF-8 \(quoted)\n"
            .write(to: file, atomically: true, encoding: .utf8)
        _ = shell("(sleep 120 | script -q -F '\(record.path)' /bin/sh '\(file.path)' >/dev/null 2>&1 &)")
        return record
    }

    /// The titles a recorded client was sent, in order: each `ESC ] <0, 1 or 2> ; <text>` ended by BEL or
    /// ESC \, as `<number>;<text>`. The text is read as UTF-8, so a C1 control character sent in it (such
    /// as U+009B, the bytes C2 9B) is still there to see.
    func titles(in record: URL) -> [String] {
        guard let data = try? Data(contentsOf: record) else { return [] }
        let bytes = [UInt8](data)
        var found: [String] = []
        var i = 0
        while i + 3 < bytes.count {
            if bytes[i] == 0x1B, bytes[i + 1] == 0x5D, [0x30, 0x31, 0x32].contains(bytes[i + 2]), bytes[i + 3] == 0x3B {
                var j = i + 4
                while j < bytes.count, bytes[j] != 0x07, !(bytes[j] == 0x1B && j + 1 < bytes.count && bytes[j + 1] == 0x5C) {
                    j += 1
                }
                guard j < bytes.count else { break }
                let text = String(decoding: bytes[(i + 4)..<j], as: UTF8.self)
                found.append("\(Character(Unicode.Scalar(bytes[i + 2])));\(text)")
                i = j
            }
            i += 1
        }
        return found
    }

    /// One line per attached client: `<session id>|<session name>|<client pid>|<tty>`.
    func clients() -> [String] {
        tmux(["list-clients", "-F", "#{session_id}|#{client_session}|#{client_pid}|#{client_tty}"]).stdout
            .split(separator: "\n").map(String.init).sorted()
    }

    /// The process id of the client attached to the session with this id, or nil.
    func clientPid(of sessionID: String) -> pid_t? {
        for line in clients() {
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if f.count >= 3, f[0] == sessionID { return pid_t(f[2]) }
        }
        return nil
    }

    /// Ends a client the way a closed terminal does, with a hangup, after checking that the process
    /// is a tmux client of this harness's own socket.
    func hangUp(clientOf sessionID: String) throws {
        let pid = try #require(clientPid(of: sessionID), "no client on \(sessionID): \(clients())")
        #expect(pid > 1)
        let command = shell("ps -o command= -p \(pid)").stdout
        try #require(command.contains("tmux") && command.contains(socket),
                     "process \(pid) is not a client of this test's server: \(command)")
        #expect(kill(pid, SIGHUP) == 0)
    }

    /// The process id of this harness's tmux server, or nil when none runs. tmux answers this with no
    /// session at all, and fails when there is no server (seen with tmux 3.8).
    func serverPid() -> pid_t? {
        let out = tmux(["display-message", "-p", "#{pid}"])
        guard out.exitCode == 0 else { return nil }
        return pid_t(out.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The server's children that have a terminal: the processes of its panes, and any process tmux
    /// started for a window it no longer has.
    func terminalChildren(of server: pid_t) -> [pid_t] {
        shell("ps -axo pid=,ppid=,tty=").stdout.split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", omittingEmptySubsequences: true)
            return f.count == 3 && pid_t(f[1]) == server && f[2] != "??" ? pid_t(f[0]) : nil
        }
    }

    /// The server's children that have a terminal and are no pane's process, sorted. Each is a shell
    /// tmux started for a window it then discarded, still holding that window's terminal (issue 223).
    func shellsWithoutAPane() -> [pid_t] {
        guard let server = serverPid() else { return [] }
        // The children are read first, so that a pane made meanwhile is either not among them or is a pane.
        let children = terminalChildren(of: server)
        let panes = Set(tmux(["list-panes", "-a", "-F", "#{pane_pid}"]).stdout
            .split(separator: "\n").compactMap { pid_t($0) })
        return children.filter { !panes.contains($0) }.sorted()
    }

    /// The name of every session, sorted.
    func sessionNames() -> [String] {
        tmux(["list-sessions", "-F", "#{session_name}"]).stdout.split(separator: "\n").map(String.init).sorted()
    }

    /// One format, read for one session found by id through list-sessions (display-message answers
    /// even for a session that does not exist, so it can't tell).
    func sessionFormat(_ sessionID: String, _ format: String) -> String? {
        let text = tmux(["list-sessions", "-F", "#{session_id}\t" + format]).stdout
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.first.map(String.init) == sessionID { return parts.count > 1 ? String(parts[1]) : "" }
        }
        return nil
    }

    /// The id of the window a session shows.
    func currentWindow(_ sessionID: String) -> String? { sessionFormat(sessionID, "#{window_id}") }
}
