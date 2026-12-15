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

        /// Runs the waiter as `ProcessWaiterLauncher` starts it: `/bin/sh` with exactly `UpdateWaiter.environment`,
        /// the folder `/` and no terminal, and returns its exit code. Not through `ProcessRunner`, which merges in the
        /// environment of the process that runs the tests: a script that needed `HOME` would pass there and fail
        /// for a user. Its end comes through the end handler (see `Sleeper`); after 30 seconds it is ended.
        func run(_ args: [String], exitPolls: Int = 4, markerPolls: Int = 4) async throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", UpdateWaiter.script(open: open, exitPolls: exitPolls, markerPolls: markerPolls),
                                 "macmosh-update-waiter"] + args
            process.environment = UpdateWaiter.environment
            process.currentDirectoryURL = URL(fileURLWithPath: "/")
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            return try await withCheckedThrowingContinuation { done in
                process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
                do { try process.run() } catch { done.resume(throwing: error); return }
                nonisolated(unsafe) let started = process
                DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if started.isRunning { started.terminate() } }
            }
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

    /// A `/bin/sleep 30` that a test ends itself. Its end is waited for through the process's end handler, for at
    /// most a minute, and not with `waitUntilExit()`: these tests await between starting it and ending it, so the
    /// wait can run in another thread than the one that called `run()`. There `waitUntilExit()` returned late or
    /// never (issue #273): one CI test run on macOS 15 never ended, and in a scratch program on macOS 27.3, 1,902
    /// of 1,958 such waits took over a tenth of a second and six more never returned.
    ///
    /// Apple, Process.waitUntilExit() (macOS 10.0,
    /// https://developer.apple.com/documentation/foundation/process/waituntilexit()): "Then it polls the current run
    /// loop using NSDefaultRunLoopMode until the task completes." Apple, Process.terminationHandler (macOS 10.7,
    /// https://developer.apple.com/documentation/foundation/process/terminationhandler): "A completion block the
    /// system invokes when the task completes." Apple, Process.terminate() (macOS 10.0,
    /// https://developer.apple.com/documentation/foundation/process/terminate()): "This method has no effect if the
    /// receiver was already launched and has already finished executing."
    final class Sleeper: @unchecked Sendable {
        private let process = Process()
        private let ended = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var gone = false

        init() throws {
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["30"]
            process.terminationHandler = { [ended] _ in ended.signal() }
            try process.run()
        }

        var pid: Int32 { process.processIdentifier }

        /// Ends the process and waits for its end handler. False when the handler has not run within a minute.
        @discardableResult func end() -> Bool {
            lock.withLock {
                if gone { return true }
                process.terminate()
                gone = ended.wait(timeout: .now() + 60) == .success
                return gone
            }
        }
    }

    /// The pid of a `/usr/bin/true` that has already ended and been waited on. No `await` stands between `run()`
    /// and the wait, so both run in one thread (see `Sleeper`).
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
        let sleeper = try Sleeper()
        defer { #expect(sleeper.end()) }
        let code = try await box.run([String(sleeper.pid), box.installed, "-", "-"], exitPolls: 4)
        #expect(code == 75)
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))
    }

    @Test func aMarkerAlreadyGoneOpensOnlyTheNewApp() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let code = try await box.run([try endedPid(), box.installed, box.marker.path, box.old])
        #expect(code == 0)
        #expect(try String(contentsOf: box.opened, encoding: .utf8) == "\(box.installed)\n")
    }

    @Test func theMarkerThatGoesDuringTheWait() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let pid = try endedPid()
        let running = Task { try await box.run([pid, box.installed, box.marker.path, box.old], markerPolls: 40) }
        let opened = await box.waitForLines(1)
        try? FileManager.default.removeItem(at: box.marker)
        let code = try await running.value
        #expect(opened)
        #expect(code == 0)
        #expect(box.lines == [box.installed])
    }

    @Test func theMarkerThatStaysOpensTheOldAppToo() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let code = try await box.run([try endedPid(), box.installed, box.marker.path, box.old], markerPolls: 4)
        #expect(code == 0)
        #expect(try String(contentsOf: box.opened, encoding: .utf8) == "\(box.installed)\n\(box.old)\n")
    }

    @Test func noMarkerStepWithADash() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let code = try await box.run([try endedPid(), box.installed, "-", "-"])
        #expect(code == 0)
        #expect(box.lines == [box.installed])
    }

    @Test(arguments: [["x", "/a", "-", "-"], ["1", "/a", "-"]])
    func badArgumentsChangeNothing(_ args: [String]) async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let code = try await box.run(args)
        #expect(code == 64)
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
        let sleeper = try Sleeper()
        defer { sleeper.end() }
        let script = UpdateWaiter.script(open: open, exitPolls: 20, markerPolls: 4)

        let started = Date()
        try ProcessWaiterLauncher().launch(script, arguments: [String(sleeper.pid), box.installed, "-", "-"])
        #expect(Date().timeIntervalSince(started) < 2)

        // Two polls of the waiter pass with the process still alive: nothing is opened.
        try await Task.sleep(for: .milliseconds(1200))
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))

        // `kill -0` still succeeds on a process that has ended and has not been collected. Foundation started this
        // one: the waiter's line below does not come unless the process was collected after its end.
        #expect(sleeper.end())
        #expect(await box.waitForLines(1))
        #expect(box.lines == [box.installed])

        let seen = try String(contentsOf: box.root.appendingPathComponent("seen.txt"), encoding: .utf8)
        #expect(seen.contains("cwd=/\n"))
        #expect(seen.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin\n"))
        #expect(seen.contains("leak=unset\n"))
    }
}
