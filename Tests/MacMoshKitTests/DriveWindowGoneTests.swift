import Foundation
import Testing

/// `gone_id` in `scripts/ci/drive-window.sh` (issue #303): an element counts as gone only when windowtool answers an
/// exact `notfound`, which it gives only with the app running and its window there. A crashed app or a closed window
/// answers `nowindow`, `noapp` or nothing, and must not read as "the sheet closed". The script drives the real screen,
/// so it is never run here: the test takes only the function's text and gives it a stand-in for `wax`.
@Suite struct DriveWindowGoneTests {
    func driver() throws -> String {
        try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/drive-window.sh"), encoding: .utf8) }

    /// The text of `gone_id`, from its first line to the closing brace at the start of a line.
    func goneID() throws -> String {
        let lines = try driver().components(separatedBy: "\n")
        let start = try #require(lines.firstIndex(of: "gone_id() {"))
        let end = try #require(lines[start...].firstIndex(of: "}"))
        return lines[start...end].joined(separator: "\n")
    }

    /// The exit code of `gone_id form.newDesk <seconds>` when `wax` gives these answers in turn, the last one again
    /// and again. An empty answer prints nothing, as `wax` does when windowtool is stopped at its time limit.
    func gone(_ answers: [String], seconds: Int = 2) throws -> Int32 {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = folder.appendingPathComponent("answers")
        try Data(answers.map { $0 + "\n" }.joined().utf8).write(to: list)
        let script = """
            set -uo pipefail
            answers=\(list.path)
            wax() {
                local a
                a=$(head -n 1 "$answers")
                if [ "$(wc -l < "$answers")" -gt 1 ]; then
                    tail -n +2 "$answers" > "$answers.next" && mv "$answers.next" "$answers"
                fi
                if [ -n "$a" ]; then printf '%s\\n' "$a"; fi
            }
            \(try goneID())
            gone_id form.newDesk \(seconds)
            """
        let file = folder.appendingPathComponent("gone.sh")
        try Data(script.utf8).write(to: file)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = [file.path]
        try run.run()
        run.waitUntilExit()
        return run.terminationStatus
    }

    @Test func anExactNotfoundIsGone() throws {
        #expect(try gone(["notfound"]) == 0)
    }

    @Test func anElementStillThereIsNotGone() throws {
        #expect(try gone(["found 640 400 AXSheet"]) == 1)
    }

    /// A crashed app or a closed window: windowtool has no MacMosh window, or the driver has no app.
    @Test(arguments: ["nowindow", "noapp", ""])
    func noWindowNoAppOrNoAnswerIsNotGone(_ answer: String) throws {
        #expect(try gone([answer]) == 1)
    }

    /// It keeps asking past an answer that says nothing about the sheet, and the sheet is gone once it says notfound.
    @Test func itKeepsWaitingPastNoWindow() throws {
        #expect(try gone(["nowindow", "noapp", "notfound"], seconds: 4) == 0)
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
