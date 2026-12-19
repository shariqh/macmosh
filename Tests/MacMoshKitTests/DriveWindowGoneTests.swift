import Foundation
import Testing

/// `gone_id` in `scripts/ci/drive-window.sh` (issue #303): an element counts as gone only when windowtool answers an
/// exact `notfound`, which it gives only when the app has its MacMosh window (`scripts/ci/windowtool.swift` prints
/// `nowindow` before any lookup). A closed window answers `nowindow`, a crashed app most likely `nowindow` too
/// (unverified, no run has shown it), no app `noapp`, and a stopped windowtool nothing. None of them may read as "the
/// sheet closed". Nor may a `notfound` after which the app's process has ended or it no longer has its one window:
/// `app_down` says which. The script drives the real screen, so it is never run here: the test takes only the
/// functions' text and gives them a stand-in for `wax`.
@Suite struct DriveWindowGoneTests {
    func driver() throws -> String {
        try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/drive-window.sh"), encoding: .utf8) }

    /// The text of the driver's function `name`: its one line, or from its first line to the closing brace at the
    /// start of a line.
    func function(_ name: String) throws -> String {
        let lines = try driver().components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("\(name)() {") }, "no \(name) in drive-window.sh")
        if lines[start].hasSuffix("}") { return lines[start] }
        let end = try #require(lines[start...].firstIndex(of: "}"))
        return lines[start...end].joined(separator: "\n")
    }

    /// How the app's process stands while `gone_id` runs: still running (a `sleep` the test starts, which ends by
    /// itself), or ended (a `true` the test starts and does not wait for, as the driver does not wait for the app).
    enum App { case running, ended }

    struct Run { let status: Int32; let left: String; let why: String }

    /// `gone_id form.newDesk <seconds>` when `wax find` gives these answers in turn, the last one again and again, and
    /// `wax windows` answers `windows`. An empty answer prints nothing, as `wax` does when windowtool is stopped at its
    /// time limit. `left` is the find answers not given yet when `gone_id` returned; `why` is what
    /// `app_down "the sheet is still there"` printed after it.
    func run(_ answers: [String], windows: String = "windows 1", app: App = .running, seconds: Int = 2) throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("answers")
        try Data(answers.map { $0 + "\n" }.joined().utf8).write(to: list)
        let why = folder.appendingPathComponent("why")
        let start = app == .running ? "sleep 8 &\napp_pid=$!" : "/usr/bin/true &\napp_pid=$!\nsleep 0.5"
        let script = """
            set -uo pipefail
            answers=\(list.path)
            wax() {
                local a
                if [ "$1" = windows ]; then printf '%s\\n' '\(windows)'; return; fi
                a=$(head -n 1 "$answers")
                if [ "$(wc -l < "$answers")" -gt 1 ]; then
                    tail -n +2 "$answers" > "$answers.next" && mv "$answers.next" "$answers"
                fi
                if [ -n "$a" ]; then printf '%s\\n' "$a"; fi
            }
            \(start)
            \(try function("windows"))
            \(try function("app_down"))
            \(try function("gone_id"))
            gone_id form.newDesk \(seconds)
            status=$?
            app_down "the sheet is still there" > \(why.path)
            exit "$status"
            """
        let file = folder.appendingPathComponent("gone.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        try process.run()
        process.waitUntilExit()
        return Run(status: process.terminationStatus, left: try String(contentsOf: list, encoding: .utf8),
            why: (try? String(contentsOf: why, encoding: .utf8)) ?? "")
    }

    func gone(_ answers: [String], windows: String = "windows 1", app: App = .running) throws -> Int32 {
        try run(answers, windows: windows, app: app).status
    }

    @Test func anExactNotfoundIsGone() throws {
        #expect(try gone(["notfound"]) == 0)
    }

    /// Still there in an app that is up: the caller's own detail.
    @Test func anElementStillThereIsNotGone() throws {
        let run = try run(["found 640 400 AXSheet"])
        #expect(run.status == 1)
        #expect(run.why == "the sheet is still there")
    }

    /// A closed window (and, unverified, a crashed app): windowtool has no MacMosh window. No app started or it was
    /// stopped: the driver has no app. windowtool stopped at its time limit: no answer.
    @Test(arguments: ["nowindow", "noapp", ""])
    func noWindowNoAppOrNoAnswerIsNotGone(_ answer: String) throws {
        #expect(try gone([answer]) == 1)
    }

    /// It keeps asking past answers that say nothing about the sheet, and the sheet is gone once it says notfound. The
    /// answers left show it asked all three times: stopping at the first would leave `noapp` and `notfound` unasked.
    @Test func itKeepsWaitingPastNoWindow() throws {
        let run = try run(["nowindow", "noapp", "notfound"], seconds: 4)
        #expect(run.status == 0)
        #expect(run.left == "notfound\n")
    }

    /// The sheet's element went, and then so did the app (Escape that crashes MacMosh, issue #303).
    @Test func aNotfoundFromAnAppThatEndedIsNotGone() throws {
        let run = try run(["notfound"], app: .ended)
        #expect(run.status == 1)
        #expect(run.why.hasPrefix("the app ended (pid "))
    }

    /// The sheet's element went, and then so did the window (Escape that closes the whole window), or a second window
    /// came: either way the app no longer has its one window.
    @Test(arguments: [("windows 0", "the app has no window (windows=0)\n"),
        ("windows 2", "the app has 2 windows, not 1\n"), ("", "the app has no window (windows=no answer)\n")])
    func aNotfoundWithoutTheOneWindowIsNotGone(_ windows: String, _ why: String) throws {
        let run = try run(["notfound"], windows: windows)
        #expect(run.status == 1)
        #expect(run.why == why)
    }

    /// After the samples the run copies the app's crash reports (issue #303): every MacMosh report goes to
    /// `crashes/`, and each one newer than the run's start is one FAIL row naming it. Older ones (the menu's step
    /// before this run) and other apps' reports fail nothing. The reports here are made up, with made-up times.
    @Test func aCrashReportFromTheRunFailsIt() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        let reports = folder.appendingPathComponent("DiagnosticReports")
        try FileManager.default.createDirectory(at: reports, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rows = folder.appendingPathComponent("rows")
        let script = """
            set -uo pipefail
            OUT=\(folder.path)/out
            mkdir -p "$OUT"
            run_since='2024-06-01 12:00:00'
            result() { printf '%s|%s|%s\\n' "$1" "$2" "$3" >> \(rows.path); }
            cd \(reports.path)
            touch -t 202301020800 MacMosh-2023-01-02-080000.ips
            touch -t 202503041015 MacMosh-2025-03-04-101500.ips
            touch -t 202503041015 Finder-2025-03-04-101500.ips
            \(try function("crash_reports"))
            crash_reports \(reports.path)
            """
        let file = folder.appendingPathComponent("crashes.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect((try? String(contentsOf: rows, encoding: .utf8))
            == "FAIL|MacMosh does not crash during the run|crash report MacMosh-2025-03-04-101500.ips\n")
        let copied = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("out/crashes").path)
        #expect(copied.sorted() == ["MacMosh-2023-01-02-080000.ips", "MacMosh-2025-03-04-101500.ips"])
    }

    /// The run calls it on the Mac's own reports, once the samples are done.
    @Test func theRunChecksTheMacsCrashReports() throws {
        #expect(try driver().contains("\ncrash_reports \"$HOME/Library/Logs/DiagnosticReports\"\n"))
    }

    /// The check of Download outside Applications reads the same way: no progress bar is a PASS only on an exact
    /// notfound, so a crash after the click is a FAIL.
    @Test func downloadsNothingPassesOnlyOnNotfound() throws {
        let text = try driver()
        #expect(text.contains("""
                v=$(wax find "settings.about.update.progress" | grep -E '^(found|notfound)' | tail -n 1)
                if [ "$v" = notfound ]; then
            """))
        #expect(!text.contains("grep -q '^found' <<<\"$(wax find \"settings.about.update.progress\")\""))
    }
}
