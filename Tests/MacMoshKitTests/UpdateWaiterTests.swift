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
        /// `standIn` replaces the sandbox's own `open`.
        func run(_ args: [String], exitPolls: Int = 4, markerPolls: Int = 4,
                 standIn: String? = nil) async throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            let script = UpdateWaiter.script(open: standIn ?? open, exitPolls: exitPolls, markerPolls: markerPolls)
            process.arguments = ["-c", script, "macmosh-update-waiter"] + args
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

    /// A `/bin/sleep` of `Sleeper.seconds` that a test ends itself. Its end is waited for through the process's end
    /// handler, for at most a minute, and not with `waitUntilExit()`: these tests await between starting it and
    /// ending it, so the wait can run in another thread than the one that called `run()`. There `waitUntilExit()`
    /// returned late or never (issue #273): one CI test run on macOS 15 never ended, and in a scratch program on
    /// macOS 27.3, 1,902 of 1,958 such waits took over a tenth of a second and six more never returned. The waits
    /// in `end()` look every 10 ms and sleep between looks, so they hold no thread of Swift's shared pool (issue #441).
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
        private let lock = NSLock()
        private var handled = false
        private var gone: Bool?

        /// How long the sleep runs if no test ends it: longer than the waiter's looks in `theLauncherStartsItDetached`,
        /// so that test's cap is the waiter's and not the sleeper's. Every test that starts one ends it itself.
        static let seconds = 300

        init() throws {
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = [String(Sleeper.seconds)]
            process.terminationHandler = { [weak self] _ in self?.lock.withLock { self?.handled = true } }
            try process.run()
        }

        var pid: Int32 { process.processIdentifier }

        /// True while `kill -0` on the pid succeeds, as the waiter's own check does: `sh` counts any error as gone.
        var alive: Bool { kill(pid, 0) == 0 }

        /// Seconds the first `end()` took, for failure messages.
        var endSeconds: Double? { lock.withLock { took } }
        private var took: Double?

        /// Ends the process and waits for its end handler, then for `kill -0` on the pid to fail, as the waiter
        /// sees it. False when the handler has not run within a minute or the pid still answers five seconds later.
        /// Foundation collects the process before it calls the handler, so the second wait normally ends at once.
        /// The first answer stands: a later call returns it.
        @discardableResult func end() async -> Bool {
            if let gone = lock.withLock({ gone }) { return gone }
            let began = Date()
            process.terminate()
            var ok = await Self.within(60) { self.lock.withLock { self.handled } }
            if ok { ok = await Self.within(5) { !self.alive } }
            return lock.withLock {
                if gone == nil { took = Date().timeIntervalSince(began); gone = ok }
                return gone ?? ok
            }
        }

        /// Sends the end signal and waits for nothing, for a `defer`, which cannot await. A process that has ended
        /// is not touched (see `terminate()` above).
        func stop() { process.terminate() }

        /// True once `holds` is, looked at every 10 ms for up to `seconds`.
        private static func within(_ seconds: Double, _ holds: () -> Bool) async -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            while !holds() {
                if Date() >= deadline { return false }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return true
        }
    }

    /// The pid of a `/usr/bin/true` that has already ended and been collected: its end handler has run (see
    /// `Sleeper`).
    func endedPid() async throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        _ = try await runToExit(p)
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
        defer { sleeper.stop() }
        let code = try await box.run([String(sleeper.pid), box.installed, "-", "-"], exitPolls: 4)
        #expect(code == 75)
        #expect(!FileManager.default.fileExists(atPath: box.opened.path))
        #expect(await sleeper.end())
    }

    @Test func aMarkerAlreadyGoneOpensOnlyTheNewApp() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let code = try await box.run([try endedPid(), box.installed, box.marker.path, box.old])
        #expect(code == 0)
        #expect(try String(contentsOf: box.opened, encoding: .utf8) == "\(box.installed)\n")
    }

    /// The stand-in `open` moves the marker away a second after it opens the installed app, so the marker goes
    /// at a step of the waiter's own. The test once waited five seconds for that line and then removed the marker
    /// itself: on a busy Mac it once failed on that wait alone.
    @Test func theMarkerThatGoesDuringTheWait() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let open = try writeOpenThatMovesTheMarker(in: box, after: "1")
        let code = try await box.run([try endedPid(), box.installed, box.marker.path, box.old], markerPolls: 40,
                                     standIn: open)
        #expect(code == 0)
        #expect(box.lines == [box.installed])
        #expect(FileManager.default.fileExists(atPath: box.marker.path + ".gone"))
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
    ///
    /// The waiter gives up after `exitPolls` half-second looks, counted from its own start. This test once failed
    /// on CI (issue #437) after 16.8 seconds: the waiter had used its 20 looks (10 s) before the test ended the
    /// process, so the test reached `end()` about ten seconds late (its sleep resumed late, or `end()` was slow, on a
    /// busy runner). It now gives the waiter 120 s of looks, and the sleeper runs 300 s if not ended, so the test
    /// fails only if it reaches `end()` more than 120 s after launch. The waiter still opens the app within half a
    /// second of the end, and the end always comes, from the test or its `defer`.
    @Test func theLauncherStartsItDetached() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let open = try writeRecordingOpen(in: box)
        setenv("MACMOSH_TEST_LEAK", "1", 1)
        defer { unsetenv("MACMOSH_TEST_LEAK") }
        let sleeper = try Sleeper()
        defer { sleeper.stop() }
        let exitPolls = 240
        let cap = min(exitPolls / 2, Sleeper.seconds)
        let script = UpdateWaiter.script(open: open, exitPolls: exitPolls, markerPolls: 4)

        let started = Date()
        try ProcessWaiterLauncher().launch(script, arguments: [String(sleeper.pid), box.installed, "-", "-"])
        #expect(Date().timeIntervalSince(started) < 2)

        // Two polls of the waiter pass with the process still alive: nothing is opened.
        try await Task.sleep(for: .milliseconds(1200))
        let looked = String(format: "%.2f", Date().timeIntervalSince(started))
        #expect(!FileManager.default.fileExists(atPath: box.opened.path),
                "looked \(looked) s after launch; the test must end the sleeper within \(cap) s of launch")

        // `kill -0` still succeeds on a process that has ended and has not been collected. Foundation started this
        // one: the waiter's line below does not come unless the process was collected after its end. `end()` returns
        // only once `kill -0` fails.
        let endCalled = Date().timeIntervalSince(started)
        let ended = await sleeper.end()
        let report = { () -> Comment in
            let called = String(format: "%.2f", endCalled)
            let took = sleeper.endSeconds.map { String(format: "%.2f s", $0) } ?? "unknown"
            let state = sleeper.alive ? "still alive" : "gone"
            return Comment(rawValue: "end() called \(called) s after launch; it took \(took); the sleeper is \(state) "
                + "by kill -0 now; the test must end the sleeper within \(cap) s of launch")
        }
        #expect(ended, report())
        #expect(await box.waitForLines(1, seconds: 15), report())
        #expect(box.lines == [box.installed], report())

        let seen = try #require(try? String(contentsOf: box.root.appendingPathComponent("seen.txt"), encoding: .utf8),
                                report())
        #expect(seen.contains("cwd=/\n"))
        #expect(seen.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin\n"))
        #expect(seen.contains("leak=unset\n"))
    }

    /// Writes an executable `/bin/sh` script into the sandbox and returns its path.
    func writeScript(_ name: String, in box: Sandbox, _ body: String) throws -> String {
        let path = box.root.appendingPathComponent(name).path
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: URL(fileURLWithPath: path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    /// The pid of a `/bin/sleep` of `seconds` whose parent shell has already ended, so this test process never has
    /// to collect it: `kill -0` succeeds on a process that has ended and has not been collected (see
    /// `theLauncherStartsItDetached`).
    func orphanPid(sleeping seconds: String) async throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "/bin/sleep \(seconds) </dev/null >/dev/null 2>&1 & echo $!"]
        return try await runCapturing(p, limit: .seconds(60)).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// With `exitPolls` 1 the waiter finds the process alive once, waits half a second and looks again. A process
    /// that ends a third of a second after it started is alive at the first look and gone at the second, so the
    /// waiter opens the app. One look too few exits 75 at once. When the waiter starts late on a busy Mac, its
    /// first look finds the process gone already: the test then passes without trying the boundary.
    @Test func theProcessGoneAtTheLastPollOpensTheApp() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let code = try await box.run([try orphanPid(sleeping: "0.3"), box.installed, "-", "-"], exitPolls: 1)
        #expect(code == 0)
        #expect(box.lines == [box.installed])
    }

    /// A stand-in `open` like the sandbox's own that, when it opens the installed app, also moves the marker away
    /// `seconds` later, in the background.
    func writeOpenThatMovesTheMarker(in box: Sandbox, after seconds: String) throws -> String {
        let marker = ShellQuote.posix(box.marker.path), gone = ShellQuote.posix(box.marker.path + ".gone")
        return try writeScript("moving-open", in: box, """
            if [ "$1" = \(ShellQuote.posix(box.installed)) ]; then
                { /bin/sleep \(seconds); /bin/mv \(marker) \(gone); } </dev/null >/dev/null 2>&1 &
            fi
            printf '%s\\n' "$1" >> \(ShellQuote.posix(box.opened.path))
            """)
    }

    /// With `markerPolls` 1 the waiter finds the marker once, waits half a second and looks again. A stand-in
    /// `open` moves the marker away a tenth of a second after it opens the installed app, so the marker is there
    /// at the first look and gone at the second: the old app is not opened. One look too few opens it at once.
    @Test func theMarkerGoneAtTheLastPollOpensOnlyTheNewApp() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try Data().write(to: box.marker)
        let open = try writeOpenThatMovesTheMarker(in: box, after: "0.1")
        let code = try await box.run([try endedPid(), box.installed, box.marker.path, box.old], markerPolls: 1,
                                     standIn: open)
        #expect(code == 0)
        #expect(box.lines == [box.installed])
    }

    /// Installed, marker and old paths with a space, a single quote and a new line each reach `open` whole. The
    /// stand-in ends each argument with a NUL, since a new line is part of the paths.
    @Test func pathsWithASpaceAQuoteAndANewLine() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let folder = box.root.appendingPathComponent("Den Loft's\nApps")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let installed = folder.appendingPathComponent("Mac Mosh's\n.app").path
        let old = folder.appendingPathComponent(".stage 'x'\n/Mac Mosh's\n.app").path
        let marker = folder.appendingPathComponent("install ing'\n")
        try Data().write(to: marker)
        let record = box.root.appendingPathComponent("opened0")
        let open = try writeScript("nul-open", in: box, "printf '%s\\0' \"$1\" >> \(ShellQuote.posix(record.path))")

        let code = try await box.run([try endedPid(), installed, marker.path, old], markerPolls: 1, standIn: open)
        #expect(code == 0)
        let opened = try Data(contentsOf: record).split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        #expect(opened == [installed, old, ""])
    }
}
