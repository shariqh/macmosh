import Foundation
import Testing

/// `empty_id` in `scripts/ci/drive-window.sh` (issue #445): an element counts as empty only when windowtool found it and
/// its text is empty, the exact answer `value ` (`scripts/ci/windowtool.swift` prints "value " and the element's text).
/// `val` reads `notfound`, `nowindow` and `noapp` as empty text too, and a closed window or an app that quit answers one
/// of them, so none of them may read as "empty". Nor may a `value ` after which the app's process has ended or it no
/// longer has its one window: `app_down` says which, as for `absent_id` (DriveWindowGoneTests). The script drives the
/// real screen, so it is never run here: the test takes only the functions' text and gives them a stand-in for `wax`.
///
/// Serialized (issue #441): a case can wait out app_down's 0.5 s recheck, and its script's end is awaited without
/// holding a thread.
@Suite(.serialized) struct DriveWindowEmptyTests {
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

    enum App { case running, ended }

    struct Run { let status: Int32; let left: String; let why: String; let read: String; let rows: String }

    /// `call` (by default `empty_id settings.attic.keyFile`) when every `wax` read but `windows` gives these answers in
    /// turn, the last one again and again, and `wax windows` gives `windows` the same way. An empty answer prints
    /// nothing, as `wax` does when windowtool is stopped at its time limit. `left` is the answers not given yet, `why`
    /// what `app_down "the field reads text"` printed after it, `read` is `$empty_read`, and `rows` the rows the stand-in
    /// `result` was given, one a line, tab-separated.
    func run(_ answers: [String], windows: [String] = ["windows 1"], app: App = .running,
             call: String = "empty_id settings.attic.keyFile") async throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("answers")
        try Data(answers.map { $0 + "\n" }.joined().utf8).write(to: list)
        let counts = folder.appendingPathComponent("windows")
        try Data(windows.map { $0 + "\n" }.joined().utf8).write(to: counts)
        let why = folder.appendingPathComponent("why")
        let readOut = folder.appendingPathComponent("read")
        let rows = folder.appendingPathComponent("rows")
        try Data().write(to: rows)
        let start = app == .running ? "sleep 30 &\napp_pid=$!" : "/usr/bin/true &\napp_pid=$!\nsleep 0.5"
        // The running stand-in is stopped by the pid the script recorded, so no sleep is left behind.
        let stop = app == .running ? "kill \"$app_pid\" 2>/dev/null" : ""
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
                if [ "$1" = windows ]; then pop \(counts.path); else pop \(list.path); fi
            }
            result() { printf '%s\\t%s\\t%s\\n' "$1" "$2" "$3" >> \(rows.path); }
            \(start)
            \(try function("windows"))
            \(try function("app_down"))
            \(try function("val"))
            \(try function("absent_id"))
            \(try function("empty_id"))
            \(try function("no_messages"))
            \(try function("expect_value"))
            \(call)
            status=$?
            printf '%s' "${empty_read:-}" > \(readOut.path)
            app_down "the field reads text" > \(why.path)
            \(stop)
            exit "$status"
            """
        let file = folder.appendingPathComponent("empty.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        let status = try await runToExit(process)
        return Run(status: status, left: try String(contentsOf: list, encoding: .utf8),
            why: (try? String(contentsOf: why, encoding: .utf8)) ?? "",
            read: (try? String(contentsOf: readOut, encoding: .utf8)) ?? "",
            rows: (try? String(contentsOf: rows, encoding: .utf8)) ?? "")
    }

    /// Found, with no text, in an app that is up with its one window.
    @Test func aFoundEmptyElementIsEmpty() async throws {
        let run = try await run(["value "])
        #expect(run.status == 0)
        #expect(run.read == "")
    }

    /// Found with text: not empty, and empty_read holds the text for the FAIL row.
    @Test func aValueWithTextIsNotEmpty() async throws {
        let run = try await run(["value ~/.ssh/still_no_key"])
        #expect(run.status == 1)
        #expect(run.read == "~/.ssh/still_no_key")
        #expect(run.why == "the field reads text")
    }

    /// Not read: no such element, a closed window, no app, or a stopped windowtool. val reads each as empty text.
    /// empty_read holds the answer, or "no answer" when there was none, for the FAIL row.
    @Test(arguments: ["notfound", "nowindow", "noapp", ""])
    func anAnswerThatIsNotAValueIsNotEmpty(_ answer: String) async throws {
        let run = try await run([answer])
        #expect(run.status == 1)
        #expect(run.read == (answer.isEmpty ? "no answer" : answer))
    }

    /// An expected empty value that was not read fails with app_down's words: here the window is closed.
    @Test func anExpectedEmptyValueFailsWithAppDownsWords() async throws {
        let run = try await run(["nowindow"], windows: ["windows 0"],
            call: "expect_value \"Folder stays empty\" form.repository.folder \"\" 1")
        #expect(run.status == 1)
        #expect(run.rows == "FAIL\tFolder stays empty\tthe app has no window (windows=0)\n")
    }

    /// Found and empty, and then the app had no window (or a second one): app_down says which.
    @Test(arguments: [("windows 0", "the app has no window (windows=0)\n"),
        ("windows 2", "the app has 2 windows, not 1\n")])
    func aFoundEmptyElementWithoutTheOneWindowIsNotEmpty(_ windows: String, _ why: String) async throws {
        let run = try await run(["value "], windows: [windows])
        #expect(run.status == 1)
        #expect(run.why == why)
    }

    /// Found and empty, and then the app's process had ended: a clean quit, which leaves no crash report.
    @Test func aFoundEmptyElementFromAnAppThatEndedIsNotEmpty() async throws {
        let run = try await run(["value "], app: .ended)
        #expect(run.status == 1)
        #expect(run.why.hasPrefix("the app ended (pid "))
    }

    /// One windows read that fails or reads 0 is no FAIL: app_down is asked again 0.5 s on, and that answer counts, as
    /// in absent_id. The value is read once: a second value answer is left unasked.
    @Test(arguments: ["", "windows 0"])
    func oneFailedWindowsReadIsNoFail(_ first: String) async throws {
        let run = try await run(["value ", "value text"], windows: [first, "windows 1"])
        #expect(run.status == 0)
        #expect(run.left == "value text\n")
    }

    /// The form's message lines are not on the sheet while nothing is wrong (RepositoryDeskSheet's messageLine draws
    /// one only for a message), so a line counts as clear when absent_id finds it absent, or empty_id finds it empty.
    @Test(arguments: [["notfound"], ["found 640 400 AXStaticText", "value ", "notfound"]])
    func noMessagesPassesOnLinesThatAreAbsentOrEmpty(_ answers: [String]) async throws {
        let run = try await run(answers, call: "no_messages \"an empty form shows no message\"")
        #expect(run.rows == "PASS\tan empty form shows no message\tthe message lines read: nothing\n")
    }

    /// A closed window, no app, or a stopped windowtool is no pass: the detail says the app has no window.
    @Test(arguments: ["nowindow", "noapp", ""])
    func noMessagesFailsOnLinesThatWereNotRead(_ answer: String) async throws {
        let run = try await run([answer], windows: ["windows 0"],
            call: "no_messages \"an empty form shows no message\"")
        #expect(run.rows == "FAIL\tan empty form shows no message\tthe app has no window (windows=0)\n")
    }

    /// A line that is there with words fails, naming it and its words.
    @Test func noMessagesFailsOnAMessage() async throws {
        let run = try await run(["found 640 400 AXStaticText", "value Remove the password from the address.",
            "notfound"], call: "no_messages \"an empty form shows no message\"")
        #expect(run.rows == "FAIL\tan empty form shows no message\tthe message lines read: "
            + "[form.repository.address.message: Remove the password from the address.]\n")
    }

    /// With ids, it reads only those lines: two finds, and the third answer is left unasked.
    @Test func noMessagesReadsOnlyTheLinesItIsGiven() async throws {
        let run = try await run(["notfound", "notfound", "value left"],
            call: "no_messages \"two lines\" form.repository.folder.message form.repository.name.message")
        #expect(run.rows == "PASS\ttwo lines\tthe message lines read: nothing\n")
        #expect(run.left == "value left\n")
    }

    /// The checks whose PASS is an empty value ask empty_id (through no_messages for the message lines), not a bare
    /// `[ -z "$v" ]` on a val read (issue #445): each of their PASS and FAIL rows has empty_id on its line or in the four
    /// lines above it, where its `if` is.
    @Test func theEmptyChecksUseEmptyID() throws {
        let text = try driver()
        let lines = text.components(separatedBy: "\n")
        let rows = ["an empty form shows no message", "a form that can be sent shows no message",
                    "a refused address leaves the folder and the name without a message",
                    "Command-X cuts the field's text", "Shift-Command-Z redoes the cut",
                    "the key file is empty for MacMosh's own key", "the refused key file's field shows what is stored",
                    "text not left before the window closed shows as saved or not at all"]
        for row in rows {
            let at = lines.indices.filter { lines[$0].contains("\"\(row)\"") && !lines[$0].contains("NOT-SHOWN") }
            #expect(!at.isEmpty, "\(row)")
            for i in at {
                let near = lines[max(0, i - 4)...i].joined(separator: "\n")
                #expect(lines[i].contains("no_messages \"") || near.contains("empty_id "), "\(row): \(lines[i])")
                #expect(!lines[i].contains("[ -z \"$v\" ]"), "\(row): \(lines[i])")
            }
        }
        #expect(text.contains("    no_messages \"a refused address leaves the folder and the name without a message\" "
            + "form.repository.folder.message form.repository.name.message\n"))
        let messages = try function("no_messages")
        #expect(messages.contains("absent_id \"$id\" || empty_id \"$id\""))
        #expect(!messages.contains("val "))
        #expect(try function("expect_value").contains("empty_id \"$2\""), "an expected empty value asks empty_id")
        let folder = try #require(lines.firstIndex { $0.contains("result FAIL \"text not left before the window closed") })
        #expect(lines[folder + 1].contains("$(app_down \""), "a saved empty folder's FAIL says why")
    }
}
