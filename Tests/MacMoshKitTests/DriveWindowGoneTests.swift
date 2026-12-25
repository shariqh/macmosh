import Foundation
import Testing

/// `gone_id` in `scripts/ci/drive-window.sh` (issue #303): an element counts as gone only when windowtool answers an
/// exact `notfound`, which it gives only when the app has its MacMosh window (`scripts/ci/windowtool.swift` prints
/// `nowindow` before any lookup). A closed window answers `nowindow`, a crashed app most likely `nowindow` too
/// (unverified, no run has shown it), no app `noapp`, and a stopped windowtool nothing. None of them may read as "the
/// sheet closed". Nor may a `notfound` after which the app's process has ended or it no longer has its one window:
/// `app_down` says which. The script drives the real screen, so it is never run here: the test takes only the
/// functions' text and gives them a stand-in for `wax`.
///
/// Serialized (issue #441): a case waits out `gone_id`'s deadline of a few seconds without holding a thread, so
/// without it all its cases would start their scripts at once, beside the timed tests.
@Suite(.serialized) struct DriveWindowGoneTests {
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
    /// itself), or ended (a `true` the test starts and then waits for, so it has surely ended however slowly the Mac
    /// runs, issue #466; half a second's sleep was no promise of that).
    enum App { case running, ended }

    struct Run { let status: Int32; let left: String; let why: String; let read: String; let vals: String }

    /// `gone_id form.newDesk <seconds>` when `wax find` gives these answers in turn, the last one again and again, and
    /// `wax windows` gives `windows` the same way. An empty answer prints nothing, as `wax` does when windowtool is
    /// stopped at its time limit. `left` is the find answers not given yet when `gone_id` returned; `why` is what
    /// `app_down "the sheet is still there"` printed after it. With `read`, the call is `gone_id form.newDesk <seconds>
    /// <read>`; the stand-in `val` answers "Updating…" until `wax windows` has been asked once (app_down's check) and
    /// "No tab" after, as the row does once the sample's 0.8-second check lands: only a read straight after the notfound,
    /// with nothing between, sees "Updating…".
    /// `read` in the result is `$gone_read` after gone_id, and `vals` the ids `val` was asked for, one a line. With
    /// `call`, the script runs that line in place of gone_id, with `absent_id` defined too. The script's end is awaited,
    /// so its seconds of waiting hold no thread of Swift's shared pool (issue #441).
    /// The script's clock counts looks, not time (issue #466, as #270 did for the gate's wait): `SECONDS`, unset and set
    /// again, is a plain variable (man bash, SECONDS: "If SECONDS is unset, it loses its special properties"), and the
    /// stand-in `sleep` moves it on by its half second, so `<seconds>` lets gone_id look twice a second however slowly
    /// the Mac runs. `slow` is the real seconds each find answer takes to come. Nothing else moves that clock, so the
    /// script is stopped after `limit` of real time, and that is a failure: a gone_id that stops calling sleep fails
    /// here instead of hanging the run.
    func run(_ answers: [String], windows: [String] = ["windows 1"], app: App = .running, seconds: Int = 2,
             read: String? = nil, call: String? = nil, slow: String? = nil,
             limit: Duration = .seconds(30)) async throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("answers")
        try Data(answers.map { $0 + "\n" }.joined().utf8).write(to: list)
        let counts = folder.appendingPathComponent("windows")
        try Data(windows.map { $0 + "\n" }.joined().utf8).write(to: counts)
        let why = folder.appendingPathComponent("why")
        let asked = folder.appendingPathComponent("asked")
        let vals = folder.appendingPathComponent("vals")
        let readOut = folder.appendingPathComponent("read")
        try Data().write(to: asked)
        try Data().write(to: vals)
        let start = app == .running ? "sleep 8 &\napp_pid=$!" : "/usr/bin/true &\napp_pid=$!\nwait \"$app_pid\""
        let script = """
            set -uo pipefail
            pop() {
                local a
                a=$(head -n 1 "$1")
                if [ "$(wc -l < "$1")" -gt 1 ]; then
                    tail -n +2 "$1" > "$1.next" && mv "$1.next" "$1"
                fi
                if [ -n "$a" ]; then printf '%s\\n' "$a"; fi
            }
            wax() {
                if [ "$1" = windows ]; then echo asked >> \(asked.path); pop \(counts.path); return; fi
                \(slow.map { "/bin/sleep " + $0 } ?? ":")
                pop \(list.path)
            }
            val() {
                echo "$1" >> \(vals.path)
                if [ "$(wc -l < \(asked.path))" -lt 1 ]; then echo "Updating…"; else echo "No tab"; fi
            }
            \(start)
            unset SECONDS
            SECONDS=0
            halves=0
            sleep() {
                if [ "$1" != 0.5 ]; then echo "sleep $1" >&2; exit 98; fi
                halves=$((halves + 1))
                SECONDS=$((halves / 2))
            }
            \(try function("windows"))
            \(try function("app_down"))
            \(try function("gone_id"))
            \(try call.map { _ in try function("absent_id") } ?? "")
            \(call ?? "gone_id form.newDesk \(seconds)\(read.map { " " + $0 } ?? "")")
            status=$?
            printf '%s' "${gone_read:-}" > \(readOut.path)
            app_down "the sheet is still there" > \(why.path)
            exit "$status"
            """
        let file = folder.appendingPathComponent("gone.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        let end = try await runToExit(process, limit: limit)
        #expect(!end.stopped, "the script ran past its limit of \(limit): did gone_id stop calling sleep?")
        return Run(status: end.status, left: try String(contentsOf: list, encoding: .utf8),
            why: (try? String(contentsOf: why, encoding: .utf8)) ?? "",
            read: (try? String(contentsOf: readOut, encoding: .utf8)) ?? "",
            vals: (try? String(contentsOf: vals, encoding: .utf8)) ?? "")
    }

    func gone(_ answers: [String], windows: [String] = ["windows 1"], app: App = .running) async throws -> Int32 {
        try await run(answers, windows: windows, app: app).status
    }

    @Test func anExactNotfoundIsGone() async throws {
        #expect(try await gone(["notfound"]) == 0)
    }

    /// Still there in an app that is up: the caller's own detail.
    @Test func anElementStillThereIsNotGone() async throws {
        let run = try await run(["found 640 400 AXSheet"])
        #expect(run.status == 1)
        #expect(run.why == "the sheet is still there")
    }

    /// A closed window (and, unverified, a crashed app): windowtool has no MacMosh window. No app started or it was
    /// stopped: the driver has no app. windowtool stopped at its time limit: no answer.
    @Test(arguments: ["nowindow", "noapp", ""])
    func noWindowNoAppOrNoAnswerIsNotGone(_ answer: String) async throws {
        #expect(try await gone([answer]) == 1)
    }

    /// It keeps asking past answers that say nothing about the sheet, and the sheet is gone once it says notfound. The
    /// answers left show it asked all three times: stopping at the first would leave `noapp` and `notfound` unasked.
    @Test func itKeepsWaitingPastNoWindow() async throws {
        let run = try await run(["nowindow", "noapp", "notfound"], seconds: 4)
        #expect(run.status == 0)
        #expect(run.left == "notfound\n")
    }

    /// A slow Mac (issue #466): each find answer takes 1.1 seconds of real time to come, so three of them take longer than
    /// the two seconds gone_id is given, and it still gets to the notfound. By the clock it would stop after the first.
    @Test func aSlowMacStillGetsEveryAnswer() async throws {
        let run = try await run(["nowindow", "noapp", "notfound"], slow: "1.1")
        #expect(run.status == 0)
        #expect(run.left == "notfound\n")
    }

    /// A gone_id that no longer calls `sleep` would never move the script's clock and would loop forever (issue #466):
    /// the script is stopped at its time limit and that is a failure, not a hang of the whole run. Here the loop waits
    /// real time with `/bin/sleep`, which moves nothing.
    @Test func aScriptWhoseClockNeverMovesFailsAtItsLimit() async throws {
        await withKnownIssue {
            _ = try? await run([], call: "while [ \"$SECONDS\" -lt 2 ]; do /bin/sleep 0.1; done", limit: .seconds(2))
        } matching: { issue in
            issue.comments.contains { $0.rawValue.contains("ran past its limit") }
        }
    }

    /// Here its deadline counts looks, two a second (issue #466): two seconds give four finds and no fifth, three give
    /// six. It also gives up when its time is up.
    @Test func twoSecondsAreFourLooks() async throws {
        let answers = ["nowindow", "nowindow", "nowindow", "nowindow", "notfound"]
        let two = try await run(answers)
        #expect(two.status == 1)
        #expect(two.left == "notfound\n")
        #expect(try await run(answers, seconds: 3).status == 0)
    }

    /// The sheet's element went, and then so did the app (Escape that crashes MacMosh, issue #303).
    @Test func aNotfoundFromAnAppThatEndedIsNotGone() async throws {
        let run = try await run(["notfound"], app: .ended)
        #expect(run.status == 1)
        #expect(run.why.hasPrefix("the app ended (pid "))
    }

    /// The sheet's element went, and then so did the window (Escape that closes the whole window), or a second window
    /// came: either way the app no longer has its one window.
    @Test(arguments: [("windows 0", "the app has no window (windows=0)\n"),
        ("windows 2", "the app has 2 windows, not 1\n"), ("", "the app has no window (windows=no answer)\n")])
    func aNotfoundWithoutTheOneWindowIsNotGone(_ windows: String, _ why: String) async throws {
        let run = try await run(["notfound"], windows: [windows])
        #expect(run.status == 1)
        #expect(run.why == why)
    }

    /// With an element's id, gone_id reads its value once, at the first exact notfound and before app_down's windows
    /// read and the 0.5 s recheck, as the checks read it before #436: a row that says "Updating…" for the sample's
    /// 0.8-second check is read while it still does (issue #303).
    @Test func itReadsTheRowStraightAfterTheNotfound() async throws {
        let run = try await run(["notfound"], read: "desk.garden-planner.status")
        #expect(run.status == 0)
        #expect(run.read == "Updating…")
        #expect(run.vals == "desk.garden-planner.status\n")
    }

    /// Without one it reads nothing.
    @Test func itReadsNothingWithoutAnID() async throws {
        let run = try await run(["notfound"])
        #expect(run.status == 0)
        #expect(run.read.isEmpty && run.vals.isEmpty)
    }

    /// The three "…row says Updating… until the check lands" checks take the row gone_id read.
    @Test func theUpdatingChecksUseTheReadRow() throws {
        let text = try driver()
        for call in ["gone_id \"form.newDesk\" 6 desk.garden-planner.status",
                     "gone_id \"form.repository\" 8 desk.garden.status",
                     "gone_id \"form.nameWindow\" 6 desk.website.status"] {
            #expect(text.contains("    if \(call); then\n"), "\(call)")
        }
        #expect(text.components(separatedBy: "\n    v=$gone_read\n").count == 4)
    }

    /// One windows read that fails just as the sheet closes is no FAIL: it asks again until the time is up.
    @Test func aFailedWindowsReadAsTheSheetClosesIsNoFail() async throws {
        #expect(try await run(["notfound"], windows: ["", "windows 1"], seconds: 3).status == 0)
    }

    /// The sheet's element goes and the window closes a moment later: the second read, 0.5 s on, catches it.
    @Test func aWindowThatClosesJustAfterTheSheetIsNotGone() async throws {
        let run = try await run(["notfound"], windows: ["windows 1", "windows 0"])
        #expect(run.status == 1)
        #expect(run.why == "the app has no window (windows=0)\n")
    }

    /// After the samples the run copies the app's reports (issue #303): every MacMosh report goes to `crashes/`, and
    /// each crash report (an `.ips` file with bug_type 309) newer than the run's start is one FAIL row naming it, which
    /// counts in the run's failures, so the job fails. An older crash (the menu's step before this run), a newer report
    /// of another type (288, a stackshot), a `.diag` report and other apps' reports fail nothing. The driver's own
    /// `result` writes the row: were the loop fed by `find | while`, its count would stay in a subshell and this fails.
    /// The reports are made up, with made-up times.
    @Test func aCrashReportFromTheRunFailsIt() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        let reports = folder.appendingPathComponent("DiagnosticReports")
        try FileManager.default.createDirectory(at: reports, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = [
            "MacMosh-2023-01-02-080000.ips": ("202301020800", #"{"app_name":"MacMosh","bug_type":"309"}"#),
            "MacMosh-2025-03-04-101500.ips": ("202503041015", #"{"app_name":"MacMosh","bug_type":"309"}"#),
            "MacMosh-2025-03-04-101600.ips": ("202503041016", #"{"app_name":"MacMosh","bug_type":"288"}"#),
            "MacMosh_2025-03-04-101700_Attic.cpu_resource.diag": ("202503041017", #"{"bug_type":"309"}"#),
            "Finder-2025-03-04-101500.ips": ("202503041015", #"{"app_name":"Finder","bug_type":"309"}"#),
        ]
        for (name, (_, text)) in files {
            try Data((text + "\n{\"pid\":4242}\n").utf8).write(to: reports.appendingPathComponent(name))
        }
        let out = folder.appendingPathComponent("out")
        let count = folder.appendingPathComponent("failures")
        let script = """
            set -uo pipefail
            OUT=\(out.path)
            mkdir -p "$OUT"
            LOG="$OUT/driver.log"
            RESULTS="$OUT/results.tsv"
            os=macos99
            sample=""
            failures=0
            run_since='2024-06-01 12:00:00'
            \(files.map { "touch -t \($0.value.0) \(reports.appendingPathComponent($0.key).path)" }.joined(separator: "\n"))
            \(try function("now"))
            \(try function("say"))
            \(try function("result"))
            \(try function("crash_reports"))
            crash_reports \(reports.path)
            echo "$failures" > \(count.path)
            """
        let file = folder.appendingPathComponent("crashes.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        #expect(try await runToExit(process) == 0)
        #expect((try? String(contentsOf: count, encoding: .utf8)) == "1\n")
        #expect((try? String(contentsOf: out.appendingPathComponent("results.tsv"), encoding: .utf8))
            == "FAIL\tmacos99\t\tMacMosh does not crash during the run\tcrash report MacMosh-2025-03-04-101500.ips\n")
        let copied = try FileManager.default.contentsOfDirectory(atPath: out.appendingPathComponent("crashes").path)
        #expect(copied.sorted() == files.keys.filter { $0.hasPrefix("MacMosh") }.sorted())
    }

    /// The run calls it on the Mac's own reports, once the samples are done.
    @Test func theRunChecksTheMacsCrashReports() throws {
        #expect(try driver().contains("\ncrash_reports \"$HOME/Library/Logs/DiagnosticReports\"\n"))
    }

    /// `absent_id form.newDesk`: the element is not there right now (issue #438). One find, no wait, and the same
    /// rule as gone_id: only an exact notfound counts, and only with the app up with its one window.
    func absent(_ answers: [String], windows: [String] = ["windows 1"], app: App = .running) async throws -> Run {
        try await run(answers, windows: windows, app: app, call: "absent_id form.newDesk")
    }

    @Test func anExactNotfoundIsAbsent() async throws {
        #expect(try await absent(["notfound"]).status == 0)
    }

    /// A closed window, no app, a stopped windowtool, or the element there: none is "absent".
    @Test(arguments: ["nowindow", "noapp", "", "found 640 400 AXSheet"])
    func anythingButNotfoundIsNotAbsent(_ answer: String) async throws {
        #expect(try await absent([answer]).status == 1)
    }

    /// A notfound from an app that ended, or with no window or two, is not "absent" either; app_down says which.
    @Test func aNotfoundFromAnAppThatEndedIsNotAbsent() async throws {
        let run = try await absent(["notfound"], app: .ended)
        #expect(run.status == 1)
        #expect(run.why.hasPrefix("the app ended (pid "))
    }

    @Test(arguments: [("windows 0", "the app has no window (windows=0)\n"),
        ("windows 2", "the app has 2 windows, not 1\n")])
    func aNotfoundWithoutTheOneWindowIsNotAbsent(_ windows: String, _ why: String) async throws {
        let run = try await absent(["notfound"], windows: [windows])
        #expect(run.status == 1)
        #expect(run.why == why)
    }

    /// One windows read that fails or reads 0 is no FAIL: app_down is asked again 0.5 s on, and that answer counts,
    /// as in gone_id (#436). Only the app check is asked again: find is asked once.
    @Test(arguments: ["", "windows 0"])
    func oneFailedWindowsReadIsNoFail(_ first: String) async throws {
        #expect(try await absent(["notfound"], windows: [first, "windows 1"]).status == 0)
    }

    /// It asks once and does not wait: a nowindow then a notfound is no pass, and the notfound is left unasked.
    @Test func itAsksOnce() async throws {
        let run = try await absent(["nowindow", "notfound"])
        #expect(run.status == 1)
        #expect(run.left == "notfound\n")
    }

    /// The checks whose PASS means an element is not there ask absent_id, not `! grep -q '^found'` or a notfound read
    /// of their own (issue #438).
    @Test func theAbsentChecksUseAbsentID() throws {
        let text = try driver()
        for id in ["page.addMac", "form.firstWindowName", "form.sameAsDesk", "ended.website",
                   "settings.about.update.progress", "form.make.reason", "desk.blog.name.@3", "ended.heading",
                   "ended.recipes", "settings.attic.connection.inTerminal", "settings.attic.keyFile"] {
            #expect(text.contains("absent_id \"\(id)\""), "\(id)")
        }
        #expect(!text.contains("! grep -q '^found'"))
        #expect(text.components(separatedBy: "= notfound ]").count == 3, "only gone_id and absent_id compare")
        #expect(!text.contains("= \"notfound\" ]"))
    }
}
