import Foundation
import Testing

/// `full_screen_bars` in `scripts/ci/drive-window.sh`: window-forms' check "the full-screen picture shows MacMosh's
/// Dock icon and menu bar" (issue #469). It passes only when app_state says policy=regular and active=true and
/// menu-ax.applescript's `bars` lists two menu bars, one with one item. Once, in `window-dark (macos-26)` on pull
/// request #464, System Events answered the one read with "Can't get menu bar 1 of process "MacMosh". Invalid index.
/// (-1719)" while the same read gave `bars 5 1` earlier and later in that job, and the check failed. An answer with no
/// bars line in it is read again, a counted number of times; a bars line is the answer and is judged as it stands. The
/// script drives the real screen, so it is never run here: the test takes only the functions' text and gives them
/// stand-ins for `max` (osascript), `wait_state` and `snap_screen`.
///
/// Serialized, as DriveWindowGoneTests is (issue #441): a case waits out the driver's pauses between reads.
@Suite(.serialized) struct DriveWindowBarsTests {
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

    /// What System Events answered on the 24 December run (issue #469), as osascript prints an execution error.
    static let invalidIndex = "/tmp/menu-ax.applescript:7377:7414: execution error: System Events got an error: "
        + "Can’t get menu bar 1 of process \"MacMosh\". Invalid index. (-1719)"

    static let inFront = "app policy=regular hidden=false active=true"

    struct Run { let status: Int32; let rows: String; let left: String; let asked: Int }

    /// `full_screen_bars` when app_state's line is `state` and `max bars` gives these answers in turn, the last one
    /// again and again. An answer that is not a bars line is printed as osascript's own answer, followed by the line
    /// the real `max` writes through `say` when osascript exits 1. `rows` is results.tsv, `left` the answers not given
    /// yet when the check was done, `asked` how many times `max` was called.
    func run(_ answers: [String], state: String = inFront) async throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("answers")
        try Data(answers.map { $0 + "\n" }.joined().utf8).write(to: list)
        let asked = folder.appendingPathComponent("asked")
        try Data().write(to: asked)
        let out = folder.appendingPathComponent("out")
        let script = """
            set -uo pipefail
            OUT=\(out.path)
            mkdir -p "$OUT"
            LOG="$OUT/driver.log"
            RESULTS="$OUT/results.tsv"
            : > "$RESULTS"
            os=macos99
            sample=window-forms
            failures=0
            pop() {
                local a
                a=$(head -n 1 "$1")
                if [ "$(wc -l < "$1")" -gt 1 ]; then
                    tail -n +2 "$1" > "$1.next" && mv "$1.next" "$1"
                fi
                if [ -n "$a" ]; then printf '%s\\n' "$a"; fi
            }
            max() {
                local a
                echo "$1" >> \(asked.path)
                a=$(pop \(list.path))
                printf '%s\\n' "$a"
                case "$a" in "bars"*) ;; *) echo "1.000 drv max[$1] exit=1" ;; esac
            }
            wait_state() { echo '\(state)'; }
            snap_screen() { :; }
            \(try function("now"))
            \(try function("say"))
            \(try function("result"))
            \(try function("has"))
            \(try function("bars_now"))
            \(try function("two_bars"))
            \(try function("bars_read"))
            \(try function("full_screen_bars"))
            full_screen_bars
            exit "$failures"
            """
        let file = folder.appendingPathComponent("bars.sh")
        try Data(script.utf8).write(to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        let status = try await runToExit(process)
        let rows = (try? String(contentsOf: out.appendingPathComponent("results.tsv"), encoding: .utf8)) ?? ""
        let calls = (try? String(contentsOf: asked, encoding: .utf8)) ?? ""
        return Run(status: status, rows: rows, left: try String(contentsOf: list, encoding: .utf8),
            asked: calls.split(separator: "\n").count)
    }

    func row(_ result: String, _ detail: String) -> String {
        "\(result)\tmacos99\twindow-forms\tthe full-screen picture shows MacMosh's Dock icon and menu bar\t\(detail)\n"
    }

    @Test func twoBarsOneWithOneItemPassesAtTheFirstRead() async throws {
        let run = try await run(["bars 5 1"])
        #expect(run.status == 0)
        #expect(run.rows == row("PASS", "\(Self.inFront); bars 5 1; max bars asked 1 time(s), at most 3"))
        #expect(run.asked == 1)
    }

    /// The run of issue #469: System Events cannot get menu bar 1 once, then lists the two bars. The second read
    /// counts, and the detail says it took two.
    @Test func oneReadWithNoBarsLineIsReadAgain() async throws {
        let run = try await run([Self.invalidIndex, "bars 5 1"])
        #expect(run.status == 0)
        #expect(run.rows == row("PASS", "\(Self.inFront); bars 5 1; max bars asked 2 time(s), at most 3"))
        #expect(run.asked == 2)
    }

    /// A bars line with no count in it (System Events listed no menu bar at all) says nothing more than the error
    /// does, as wait_m_bar takes it: it is read again too.
    @Test func aBarsLineWithNoCountIsReadAgain() async throws {
        let run = try await run(["bars", "bars 1 5"])
        #expect(run.status == 0)
        #expect(run.asked == 2)
    }

    /// When every read fails, the check fails after three, and its detail still says what osascript answered the last
    /// time, with its exit status, as before. The fourth answer is never asked for.
    @Test func noBarsLineInThreeReadsFailsWithTheLastAnswer() async throws {
        let run = try await run([Self.invalidIndex, Self.invalidIndex, Self.invalidIndex, "bars 5 1"])
        #expect(run.status == 1)
        #expect(run.rows == row("FAIL", "wanted policy=regular, active=true and two bars, one with one item: "
            + "\(Self.inFront); max bars gave no bars line: osascript said: \(Self.invalidIndex) (exit 1); "
            + "max bars asked 3 time(s), at most 3"))
        #expect(run.asked == 3)
        #expect(run.left == "bars 5 1\n")
    }

    /// A bars line is System Events' answer and is judged as it stands: one bar, or two with no bar of one item, fails
    /// at once and is not read again, so a later read cannot turn it into a pass.
    @Test(arguments: ["bars 5", "bars 5 2", "bars 5 1 1"])
    func aBarsLineThatIsNotTwoBarsFailsWithoutAnotherRead(_ answer: String) async throws {
        let run = try await run([answer, "bars 5 1"])
        #expect(run.status == 1)
        #expect(run.rows == row("FAIL", "wanted policy=regular, active=true and two bars, one with one item: "
            + "\(Self.inFront); \(answer); max bars asked 1 time(s), at most 3"))
        #expect(run.asked == 1)
    }

    /// Not in front: the bars are not read at all. Not a regular app: two bars do not make it pass.
    @Test func notInFrontIsNotRead() async throws {
        let state = "app policy=regular hidden=false active=false"
        let run = try await run(["bars 5 1"], state: state)
        #expect(run.status == 1)
        #expect(run.rows == row("FAIL", "wanted policy=regular, active=true and two bars, one with one item: "
            + "\(state); menu bars not read: MacMosh was not in front"))
        #expect(run.asked == 0)
    }

    @Test func notARegularAppFails() async throws {
        let state = "app policy=accessory hidden=false active=true"
        let run = try await run(["bars 5 1"], state: state)
        #expect(run.status == 1)
        #expect(run.rows.hasPrefix("FAIL\t"))
    }

    /// window-forms makes the check through full_screen_bars, once, and the check is nowhere else.
    @Test func windowFormsCallsIt() throws {
        let text = try driver()
        #expect(text.components(separatedBy: "\n    full_screen_bars\n").count == 2)
        #expect(text.components(separatedBy: "ks=\"the full-screen picture shows MacMosh's Dock icon and menu bar\"")
            .count == 2)
    }
}
