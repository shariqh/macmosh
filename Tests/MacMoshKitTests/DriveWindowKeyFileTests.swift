import Foundation
import Testing

/// window-settings' check "a key file refused as the page was left is still explained there" in
/// `scripts/ci/drive-window.sh` (issue #272). Once, in `window-dark (macos-15)`, the app sent nothing as the page was
/// left, and the run could not say whether the typed key file had reached the field. The driver now reads the field
/// after the typing and before the click that leaves the page, and the check's FAIL row says what it held. The script
/// drives the real screen, so it is never run here: the test takes only the check's lines, with the real `val`, and
/// gives them stand-ins for `wax` and for the steps that click, type, wait and take pictures.
@Suite struct DriveWindowKeyFileTests {
    func driver() throws -> String {
        try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/drive-window.sh"), encoding: .utf8) }

    static let check = "a key file refused as the page was left is still explained there"

    /// The text of the driver's function `name`: its one line, or from its first line to the closing brace at the
    /// start of a line.
    func function(_ name: String) throws -> String {
        let lines = try driver().components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("\(name)() {") }, "no \(name) in drive-window.sh")
        if lines[start].hasSuffix("}") { return lines[start] }
        let end = try #require(lines[start...].firstIndex(of: "}"))
        return lines[start...end].joined(separator: "\n")
    }

    /// The check's lines in window-settings: from its comment to the comment of the step after it.
    func block() throws -> String {
        let lines = try driver().components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.contains("# A key file typed and not sent, then another sidebar") })
        let end = try #require(lines[start...].firstIndex { $0.contains("# Again, for the steps after the first count") })
        return lines[start..<end].joined(separator: "\n")
    }

    struct Run { let status: Int32; let rows: String; let steps: [String] }

    /// The check's lines, run as one function, when `wax value` answers `answer` (an empty answer prints nothing, as
    /// `wax` does when windowtool is stopped at its time limit). `advanced` is whether Advanced opens, `line` whether
    /// the key file's line shows when Settings is chosen again. `rows` is what the stand-in `result` was given, one a
    /// line, tab-separated; `steps` the stand-ins' calls in order.
    func run(answer: String, advanced: Bool = true, line: Bool = false) async throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let answerFile = folder.appendingPathComponent("answer")
        try Data(answer.utf8).write(to: answerFile)
        let rows = folder.appendingPathComponent("rows")
        let steps = folder.appendingPathComponent("steps")
        try Data().write(to: rows)
        try Data().write(to: steps)
        let script = """
            set -uo pipefail
            step() { printf '%s\\n' "$*" >> \(steps.path); }
            wax() { step "wax $*"; if [ -s \(answerFile.path) ]; then cat \(answerFile.path); echo; fi; }
            result() { printf '%s\\t%s\\t%s\\n' "$1" "$2" "$3" >> \(rows.path); }
            into_view() { step "into_view $1"; }
            click_id() { step "click $1"; [ "$1" != settings.attic.advanced ] || \(advanced ? "true" : "false"); }
            wait_id() { step "wait $1"; [ "$1" != settings.attic.keyFile.line ] || \(line ? "true" : "false"); }
            clear_field() { step "clear $1"; }
            tool() { step "tool $*"; }
            sleep() { :; }
            moment() { echo "2026-01-01 00:00:00"; }
            setting_lines() { :; }
            snap() { step "snap $1"; }
            expect_value() { step "expect_value $2"; result PASS "$1" "$2 reads: $3"; }
            empty_id() { empty_read=""; return 0; }
            app_down() { printf '%s' "${1:-}"; }
            \(try function("val"))
            keyfile() {
            \(try block())
            }
            keyfile
            """
        let file = folder.appendingPathComponent("keyfile.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        let status = try await runToExit(process)
        return Run(status: status, rows: try String(contentsOf: rows, encoding: .utf8),
            steps: try String(contentsOf: steps, encoding: .utf8).split(separator: "\n").map(String.init))
    }

    /// The line never showed and the field held the typed text: the FAIL row says so, the text and all.
    @Test func theFailRowSaysWhatTheFieldHeld() async throws {
        let run = try await run(answer: "value ~/.ssh/still_no_key")
        #expect(run.rows == "FAIL\t\(Self.check)\tno settings.attic.keyFile.line; "
            + "field held: \"~/.ssh/still_no_key\"; log: \n")
    }

    /// The typed text never reached the field: it held nothing.
    @Test func theFailRowSaysTheFieldHeldNothing() async throws {
        let run = try await run(answer: "value ")
        #expect(run.rows == "FAIL\t\(Self.check)\tno settings.attic.keyFile.line; field held: \"\"; log: \n")
    }

    /// A read that got no value (no such element, no window, no app, or windowtool stopped) is no failure of its own
    /// and changes nothing after it: the check's one FAIL row comes as before. Its answer is in driver.log, where wax
    /// writes every answer's first line.
    @Test(arguments: ["notfound", "nowindow", "noapp", ""])
    func aReadThatGotNoValueStillGivesTheOneFailRow(_ answer: String) async throws {
        let run = try await run(answer: answer)
        #expect(run.status == 0)
        #expect(run.rows == "FAIL\t\(Self.check)\tno settings.attic.keyFile.line; field held: \"\"; log: \n")
        #expect(run.steps.last == "snap refusal-lost")
    }

    /// The field is read once, after the typing and before the click on another sidebar line that leaves the page.
    @Test func theFieldIsReadBetweenTheTypingAndTheLeaving() async throws {
        let run = try await run(answer: "value ~/.ssh/still_no_key")
        let typed = try #require(run.steps.firstIndex { $0.hasPrefix("tool type ") })
        let read = try #require(run.steps.firstIndex(of: "wax value settings.attic.keyFile"))
        let left = try #require(run.steps.firstIndex(of: "click sidebar.attic"))
        #expect(typed < read && read < left, "\(run.steps)")
        #expect(run.steps.filter { $0.hasPrefix("wax ") } == ["wax value settings.attic.keyFile"])
    }

    /// When the line shows, the rows are the same as before: the expected words, then the field's stored value.
    @Test func aPassIsAsItWas() async throws {
        let run = try await run(answer: "value ~/.ssh/still_no_key", line: true)
        #expect(run.rows == "PASS\t\(Self.check)\tsettings.attic.keyFile.line reads: "
            + "There is no file at ~/.ssh/still_no_key on this Mac, so it was not saved.\n"
            + "PASS\tthe refused key file's field shows what is stored\tit reads: nothing; log: \n")
    }

    /// When Advanced does not open, nothing is typed or read, and the one FAIL row is as before.
    @Test func advancedNotOpeningIsAsItWas() async throws {
        let run = try await run(answer: "value ~/.ssh/still_no_key", advanced: false)
        #expect(run.rows == "FAIL\t\(Self.check)\tAdvanced did not open\n")
        #expect(!run.steps.contains { $0.hasPrefix("wax ") })
    }
}
