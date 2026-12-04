import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateWaiterTests {
    /// A temporary folder with a stand-in `open` that appends its first argument and a new line to `opened.txt`.
    struct Sandbox {
        let root: URL
        var open: String { root.appendingPathComponent("open").path }
        var opened: URL { root.appendingPathComponent("opened.txt") }
        var installed: String { root.appendingPathComponent("Applications/MacMosh.app").path }
        var old: String { root.appendingPathComponent("Applications/.stage/MacMosh.app").path }
        var marker: URL { root.appendingPathComponent("installing") }

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let text = "#!/bin/sh\nprintf '%s\\n' \"$1\" >> \(ShellQuote.posix(root.appendingPathComponent("opened.txt").path))\n"
            try Data(text.utf8).write(to: URL(fileURLWithPath: open))
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        var lines: [String] {
            guard let text = try? String(contentsOf: opened, encoding: .utf8) else { return [] }
            return text.split(separator: "\n").map(String.init)
        }

        func run(_ args: [String], exitPolls: Int = 4, markerPolls: Int = 4) async -> CommandResult {
            let script = UpdateWaiter.script(open: open, exitPolls: exitPolls, markerPolls: markerPolls)
            return await ProcessRunner().run("/bin/sh", ["-c", script, "waiter"] + args,
                                             environment: UpdateWaiter.environment, stdin: nil, timeout: .seconds(30))
        }

        /// Waits up to `seconds` for `opened.txt` to have `count` lines.
        func waitForLines(_ count: Int, seconds: Double = 5) async -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline {
                if lines.count >= count { return true }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return lines.count >= count
        }
    }

    /// The pid of a `/usr/bin/true` that has already ended and been waited on.
    func endedPid() throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try p.run()
        p.waitUntilExit()
        return String(p.processIdentifier)
    }

    @Test func theWaitsAndThePathAreTheDesigns() {
        #expect(UpdateWaiter.exitPolls == 120 && UpdateWaiter.markerPolls == 60)
        #expect(UpdateWaiter.script().contains("/usr/bin/open \"$app\"") && UpdateWaiter.script().contains("sleep 0.5"))
        #expect(UpdateWaiter.environment == ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
        #expect(UpdateWaiter.arguments(pid: 42, installed: URL(fileURLWithPath: "/A/MacMosh.app"), marker: nil, old: nil)
                == ["42", "/A/MacMosh.app", "-", "-"])
    }

    @Test func aProcessThatNeverEndsOpensNothing() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer {
            sleeper.terminate()
            sleeper.waitUntilExit()
        }
        let result = await box.run([String(sleeper.processIdentifier), box.installed, "-", "-"], exitPolls: 4)
        #expect(result.exitCode == 75)
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))
    }

    @Test func aMarkerAlreadyGoneOpensOnlyTheNewApp() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let result = await box.run([try endedPid(), box.installed, box.marker.path, box.old])
        #expect(result.exitCode == 0)
        #expect(try String(contentsOf: box.opened, encoding: .utf8) == "\(box.installed)\n")
    }

    @Test func theMarkerThatGoesDuringTheWait() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let pid = try endedPid()
        let running = Task { await box.run([pid, box.installed, box.marker.path, box.old], markerPolls: 40) }
        let opened = await box.waitForLines(1)
        try? FileManager.default.removeItem(at: box.marker)
        let result = await running.value
        #expect(opened)
        #expect(result.exitCode == 0)
        #expect(box.lines == [box.installed])
    }

    @Test func theMarkerThatStaysOpensTheOldAppToo() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let result = await box.run([try endedPid(), box.installed, box.marker.path, box.old], markerPolls: 4)
        #expect(result.exitCode == 0)
        #expect(try String(contentsOf: box.opened, encoding: .utf8) == "\(box.installed)\n\(box.old)\n")
    }

    @Test func noMarkerStepWithADash() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let result = await box.run([try endedPid(), box.installed, "-", "-"])
        #expect(result.exitCode == 0)
        #expect(box.lines == [box.installed])
    }

    @Test(arguments: [["x", "/a", "-", "-"], ["1", "/a", "-"]])
    func badArgumentsChangeNothing(_ args: [String]) async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let result = await box.run(args)
        #expect(result.exitCode == 64)
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))
    }

    /// A stand-in `open` that records what the waiter handed it: its working folder, `PATH` and the marker
    /// variable, in `seen.txt` (written first), then its argument in `opened.txt`.
    func writeRecordingOpen(in box: Sandbox) throws -> String {
        let path = box.root.appendingPathComponent("recording-open").path
        let seen = ShellQuote.posix(box.root.appendingPathComponent("seen.txt").path)
        let text = """
        #!/bin/sh
        { printf 'cwd=%s\\n' "$(pwd)"; printf 'PATH=%s\\n' "$PATH"; printf 'leak=%s\\n' "${MACMOSH_TEST_LEAK-unset}"; } > \(seen)
        printf '%s\\n' "$1" >> \(ShellQuote.posix(box.opened.path))

        """
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    /// `launch` returns while the waiter is still waiting, the waiter opens nothing while the process lives,
    /// opens the installed app once it ends, and runs in `/` with only the waiter's own `PATH`.
    @Test func theLauncherStartsItDetached() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let open = try writeRecordingOpen(in: box)
        setenv("MACMOSH_TEST_LEAK", "1", 1)
        defer { unsetenv("MACMOSH_TEST_LEAK") }
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer {
            if sleeper.isRunning { sleeper.terminate() }
            sleeper.waitUntilExit()
        }
        let script = UpdateWaiter.script(open: open, exitPolls: 20, markerPolls: 4)

        let started = Date()
        try ProcessWaiterLauncher().launch(script, arguments: [String(sleeper.processIdentifier), box.installed, "-", "-"])
        #expect(Date().timeIntervalSince(started) < 2)

        // Two polls of the waiter pass with the process still alive: nothing is opened.
        try await Task.sleep(for: .milliseconds(1200))
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))

        // `kill -0` still succeeds on a process that has not been reaped, so the test reaps it.
        sleeper.terminate()
        sleeper.waitUntilExit()
        #expect(await box.waitForLines(1))
        #expect(box.lines == [box.installed])

        let seen = try String(contentsOf: box.root.appendingPathComponent("seen.txt"), encoding: .utf8)
        #expect(seen.contains("cwd=/\n"))
        #expect(seen.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin\n"))
        #expect(seen.contains("leak=unset\n"))
    }
}
