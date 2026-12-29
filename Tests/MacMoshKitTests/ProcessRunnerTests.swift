import Foundation
import Testing
@testable import MacMoshKit

/// The commands these tests stop would run for 30 seconds. A stop must land well before that; the
/// bound leaves room for a busy CI machine, which has started a timed test seconds late (issue #137).
private let timeLimitWithRoom: Duration = .seconds(15)

@Suite struct ProcessRunnerTests {
    let runner = ProcessRunner()

    @Test func capturesBothStreamsAndTheExitCode() async {
        let r = await runner.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"],
                                 environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r == CommandResult(exitCode: 3, stdout: "out\n", stderr: "err\n", timedOut: false))
    }

    @Test func killsAtTimeout() async {
        let clock = ContinuousClock(); let start = clock.now
        let r = await runner.run("/bin/sleep", ["30"], environment: [:], stdin: nil, timeout: .milliseconds(500))
        #expect(r.timedOut)
        #expect(r.exitCode == -1)
        #expect(clock.now - start < timeLimitWithRoom)
    }

    @Test func aStuckShellAndItsChildAreBothStoppedAtTimeout() async {
        // The shell waits for its child, so stopping only the shell would leave the child holding the pipes.
        let clock = ContinuousClock(); let start = clock.now
        let r = await runner.run("/bin/sh", ["-c", "/bin/sleep 30; echo after"],
                                 environment: [:], stdin: nil, timeout: .milliseconds(500))
        #expect(r.timedOut)
        #expect(r.stdout == "")
        #expect(clock.now - start < timeLimitWithRoom)
    }

    @Test func twoMegabytesOfOutputDoNotBlock() async {
        let r = await runner.run("/bin/sh", ["-c", "head -c 2000000 /dev/zero | tr '\\0' a"],
                                 environment: [:], stdin: nil, timeout: .seconds(20))
        #expect(r.stdout.count == 2_000_000)
    }

    @Test(arguments: ["", "plain", "a b", "it's", "say \"hi\"", "$HOME", "`id`", "a\nb", "é ☕", "-n", "a;b|c&d"])
    func quotedTextComesBackUnchanged(_ s: String) async {
        let r = await runner.run("/bin/sh", ["-c", "printf %s " + ShellQuote.posix(s)],
                                 environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r.stdout == s)
    }

    @Test func cancellingTheTaskStopsTheChild() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pidFile = dir.appendingPathComponent("pid").path

        let runner = self.runner
        let task = Task {
            await runner.run("/bin/sh", ["-c", "echo $$ > \(ShellQuote.posix(pidFile)); exec /bin/sleep 30"],
                             environment: [:], stdin: nil, timeout: .seconds(60))
        }
        // Cancel only once the shell has started, so the signal can't arrive before it is running.
        var pid: pid_t?
        for _ in 0..<500 where pid == nil {
            if let text = try? String(contentsOfFile: pidFile, encoding: .utf8),
               let n = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) { pid = n }
            else { try await Task.sleep(for: .milliseconds(10)) }
        }
        let started = try #require(pid)

        let clock = ContinuousClock(); let start = clock.now
        task.cancel()
        let r = await task.value
        #expect(clock.now - start < timeLimitWithRoom)
        #expect(!r.timedOut)
        #expect(kill(started, 0) == -1 && errno == ESRCH)
    }

    @Test func oneTimeoutDoesNotDisturbCommandsRunningAtTheSameTime() async {
        let runner = self.runner
        async let slow = runner.run("/bin/sleep", ["30"], environment: [:], stdin: nil, timeout: .milliseconds(300))
        async let a = runner.run("/bin/sh", ["-c", "/bin/sleep 1; echo a"], environment: [:], stdin: nil, timeout: .seconds(10))
        async let b = runner.run("/bin/sh", ["-c", "/bin/sleep 1; echo b"], environment: [:], stdin: nil, timeout: .seconds(10))
        let (s, ra, rb) = await (slow, a, b)
        #expect(s.timedOut)
        #expect(ra == CommandResult(exitCode: 0, stdout: "a\n", stderr: "", timedOut: false))
        #expect(rb == CommandResult(exitCode: 0, stdout: "b\n", stderr: "", timedOut: false))
    }

    @Test func passesStdin() async {
        let bytes = Data("héllo\n\u{0}\u{1}world".utf8)
        let r = await runner.run("/bin/cat", [], environment: [:], stdin: bytes, timeout: .seconds(5))
        #expect(r.exitCode == 0)
        #expect(Data(r.stdout.utf8) == bytes)
    }

    @Test func aLargeStdinThroughCatDoesNotDeadlock() async {
        let bytes = Data(repeating: UInt8(ascii: "x"), count: 3_000_000)
        let r = await runner.run("/bin/cat", [], environment: [:], stdin: bytes, timeout: .seconds(20))
        #expect(r.stdout.count == 3_000_000)
    }

    @Test func noStdinMeansTheChildSeesEndOfInput() async {
        let r = await runner.run("/bin/cat", [], environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r.exitCode == 0 && r.stdout.isEmpty && !r.timedOut)
    }

    @Test func addsToTheEnvironment() async {
        let r = await runner.run("/bin/sh", ["-c", "printf '%s|%s' \"$MM_X\" \"${PATH:+set}\""],
                                 environment: ["MM_X": "1"], stdin: nil, timeout: .seconds(5))
        #expect(r.stdout == "1|set")
    }

    @Test func findsBareNamesOnPath() async {
        let r = await runner.run("true", [], environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r.exitCode == 0)
    }

    @Test func missingProgramIsAFailureNotACrash() async {
        let r = await runner.run("macmosh-no-such-program", [], environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r.exitCode == 127)
        #expect(r.stderr.contains("macmosh-no-such-program"))
        let r2 = await runner.run("/nonexistent/dir/tool", [], environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r2.exitCode == 127)
        #expect(r2.stderr.contains("/nonexistent/dir/tool"))
    }

    @Test func aProgramKilledBySignalReportsOnePlusTheSignalNumber() async {
        let r = await runner.run("/bin/sh", ["-c", "kill -9 $$"], environment: [:], stdin: nil, timeout: .seconds(5))
        #expect(r.exitCode == 137 && !r.timedOut)
    }

    @Test func aCommandThatIgnoresSIGTERMIsKilledAfterTheGrace() async {
        // The shell's child inherits the ignored SIGTERM (execve(2), DESCRIPTION), so only SIGKILL stops either.
        // The limit leaves a slow machine time to start the shell; "up" shows the trap was set before it ran out.
        let clock = ContinuousClock(); let start = clock.now
        let r = await runner.run("/bin/sh", ["-c", "trap '' TERM; echo up; /bin/sleep 30"],
                                 environment: [:], stdin: nil, timeout: .seconds(2))
        let elapsed = clock.now - start
        #expect(r.stdout == "up\n", "the shell had not set its trap when the time limit ran out")
        #expect(r.timedOut)
        #expect(r.exitCode == -1)
        // The 2 s limit, then the 2 s grace before SIGKILL. The bound is a second short of that, because the
        // limit and the grace follow the wall clock, which a machine may correct while this runs.
        #expect(elapsed >= .seconds(3))
        #expect(elapsed < timeLimitWithRoom)
    }

    @Test func aGrandchildHoldingAPipeDoesNotHoldTheCallerUp() async {
        // The background sleep keeps the shell's stdout open after the shell has exited.
        let clock = ContinuousClock(); let start = clock.now
        let r = await runner.run("/bin/sh", ["-c", "echo $$; /bin/sleep 30 & echo done"],
                                 environment: [:], stdin: nil, timeout: .seconds(20))
        let elapsed = clock.now - start
        // The shell led its own process group, which the sleep is still in; stop it so it is not left behind.
        if let first = r.stdout.split(separator: "\n").first, let pgid = pid_t(first), pgid > 1 {
            kill(-pgid, SIGTERM)
        }
        #expect(r.exitCode == 0)
        #expect(!r.timedOut)
        #expect(r.stdout.contains("done"))
        #expect(elapsed < timeLimitWithRoom)
    }

    #if compiler(>=6.2)
    // Issue #446. These pin Swift's shared threads or Dispatch's global queue, so they run in a process of
    // their own that Swift Testing starts. While that process runs, Swift Testing keeps one of this process's
    // shared threads reading what it sends back, so the two run one at a time to hold no more than one.
    @Suite(.serialized) struct BusyThreads {
        @Test func aTimeoutStopsTheCommandWhileSwiftsSharedThreadsAreBusy() async {
            await #expect(processExitsWith: .success) { await timeoutWhileSwiftsSharedThreadsAreBusy() }
        }

        @Test func aStopAndItsSIGKILLLandWhileDispatchsGlobalThreadsAreBusy() async {
            await #expect(processExitsWith: .success) { await stopWhileDispatchsGlobalThreadsAreBusy() }
        }
    }
    #endif

    // MARK: runAttached, and a child of a process that ignores SIGTERM (serialized: they change the process's signal
    // handling)

    @Suite(.serialized) struct Attached {
        let runner = ProcessRunner()

        @Test func aChildGetsTheDefaultTerminateBackWhenMacMoshIgnoresIt() async {
            // `macmosh mcp` ignores SIGTERM (Ruling R12), and an ignored signal stays ignored in a child (execve(2),
            // DESCRIPTION) unless the spawn sets it back, so `Child.stop`'s SIGTERM would not stop the server's ssh.
            // The shell sends the signal to itself only. The handler before the test is put back when it ends.
            let previous = signal(SIGTERM, SIG_IGN)
            defer { signal(SIGTERM, previous) }
            let r = await runner.run("/bin/sh", ["-c", "kill -TERM $$; echo alive"],
                                     environment: [:], stdin: nil, timeout: .seconds(5))
            #expect(!r.stdout.contains("alive"))
        }

        @Test func runAttachedReturnsTheChildsExitCode() async {
            let code = await runner.runAttached(["/bin/sh", "-c", "exit 7"], environment: [:])
            #expect(code == 7)
        }

        @Test func runAttachedReturnsOnePlusTheSignalNumberForAKilledChild() async {
            let code = await runner.runAttached(["/bin/sh", "-c", "kill -9 $$"], environment: [:])
            #expect(code == 137)
        }

        @Test func aMissingProgramReturns127() async {
            let code = await runner.runAttached(["macmosh-no-such-program"], environment: [:])
            #expect(code == 127)
        }

        @Test func ctrlCDuringAnAttachedChildLeavesTheParentRunning() async throws {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("macmosh-test-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let release = dir.appendingPathComponent("release").path

            let before = sigintDisposition()
            let runner = self.runner
            // The child lives until this test lets it go, so the parent keeps ignoring Ctrl-C from the
            // moment the test sees that until after the signal is sent, however late a busy machine
            // runs the test (issue #305). A child that only slept could end in between, and the signal
            // would then stop the whole test run. It also ends once this test process is gone, so it is
            // never left behind. /bin/sh runs bash, dash or zsh (sh(1), DESCRIPTION), and each sets
            // $PPID to the shell's parent (bash(1), Shell Variables; dash(1), ENVIRONMENT; zshparam(1));
            // `kill -0` only checks that the process is there (kill(2), DESCRIPTION).
            let script = "while [ ! -e \(ShellQuote.posix(release)) ] && kill -0 $PPID 2>/dev/null; do /bin/sleep 0.05; done"
            let task = Task { await runner.runAttached(["/bin/sh", "-c", script], environment: [:]) }

            // Send the signal only once the parent is ignoring it. If that never happens the test
            // fails without sending anything, instead of killing the test process. Nothing between
            // here and the release can throw, so the child is always let go.
            var ignoring = false
            for _ in 0..<500 where !ignoring {
                if sigintDisposition() == Self.ignored { ignoring = true }
                else { try? await Task.sleep(for: .milliseconds(10)) }
            }
            #expect(ignoring, "the parent never started ignoring Ctrl-C")
            if ignoring { kill(getpid(), SIGINT) }
            #expect(FileManager.default.createFile(atPath: release, contents: nil), "the child could not be let go")

            let code = await task.value
            #expect(code == 0)
            #expect(sigintDisposition() == before, "Ctrl-C handling was not put back")
        }

        static let ignored = 1

        /// 0 for the default action, 1 for ignored, anything else is a handler's address.
        func sigintDisposition() -> Int {
            var old = sigaction()
            sigaction(SIGINT, nil, &old)
            return unsafeBitCast(old.__sigaction_u.__sa_handler, to: Int.self)
        }
    }
}

// MARK: - Exit-test bodies (issue #446)
//
// Each runs only in the process an exit test starts, and ends it with one of these codes:
// 0: the command was stopped in time (pass).
// 1: the command was not stopped in time, or its output was not read.
// 2: the shared threads were not really busy, so a pass would prove nothing.
// 3: the command never started.

/// Swift's shared threads are all parked when the time limit passes; the command must still be stopped.
private func timeoutWhileSwiftsSharedThreadsAreBusy() async -> Never {
    let dir = makeExitTestDirectory()
    let pidFile = dir.appendingPathComponent("pid").path
    Task(priority: .medium) {
        _ = await ProcessRunner().run("/bin/sh", ["-c", "echo $$ > \(ShellQuote.posix(pidFile)); exec /bin/sleep 30"],
                                      environment: [:], stdin: nil, timeout: .seconds(3))
    }
    guard let pid = await waitForPid(in: pidFile) else { endExitTest(3, dir: dir, leftover: nil) }

    // Park every shared thread at the run task's priority and above, which is what the timer needs.
    let gate = DispatchSemaphore(value: 0)
    for _ in 0..<(2 * ProcessInfo.processInfo.activeProcessorCount) {
        Task.detached(priority: .high) { park(gate) }
        Task.detached(priority: .medium) { park(gate) }
    }
    let canary = Flag()
    Task.detached(priority: .medium) { canary.set() }
    usleep(300_000)
    if canary.isSet { endExitTest(2, dir: dir, leftover: pid) }

    // A zombie still answers kill(pid, 0); only the reap makes it fail with ESRCH. The wait is bounded by the
    // clock, not a count of naps: in this process a 50 ms nap has been seen to take more than twice as long.
    let deadline = ContinuousClock.now + .seconds(12)
    while ContinuousClock.now < deadline {
        if kill(pid, 0) == -1 && errno == ESRCH { endExitTest(0, dir: dir, leftover: nil) }
        usleep(50_000)
    }
    endExitTest(1, dir: dir, leftover: pid)
}

/// Dispatch's global queue is full when the time limit passes, and the command ignores SIGTERM; the
/// SIGKILL that follows, the reap and the pipe readers must still run, and `run` must return.
private func stopWhileDispatchsGlobalThreadsAreBusy() async -> Never {
    var limit: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("kern.wq_max_constrained_threads", &limit, &size, nil, 0) != 0 || limit <= 0 { limit = 64 }
    let gate = DispatchSemaphore(value: 0)
    for _ in 0..<(Int(limit) + 8) { DispatchQueue.global().async { park(gate) } }
    let canary = Flag()
    DispatchQueue.global().async { canary.set() }
    usleep(300_000)
    let dir = makeExitTestDirectory()
    if canary.isSet { endExitTest(2, dir: dir, leftover: nil) }

    // Swift's shared threads are a separate pool and still free, so this side can await and sleep. The trap
    // comes first, so a pid file shows SIGTERM is already ignored; "up" is read only if the pipe readers run.
    let pidFile = dir.appendingPathComponent("pid").path
    let box = ResultBox()
    Task {
        box.set(await ProcessRunner().run(
            "/bin/sh", ["-c", "trap '' TERM; echo $$ > \(ShellQuote.posix(pidFile)); echo up; exec /bin/sleep 30"],
            environment: [:], stdin: nil, timeout: .seconds(3)))
    }
    guard let pid = await waitForPid(in: pidFile) else { endExitTest(3, dir: dir, leftover: nil) }
    let deadline = ContinuousClock.now + .seconds(12)
    while ContinuousClock.now < deadline {
        if let r = box.result {
            endExitTest(r.exitCode == -1 && r.timedOut && r.stdout == "up\n" ? 0 : 1, dir: dir, leftover: nil)
        }
        try? await Task.sleep(for: .milliseconds(100))
    }
    endExitTest(1, dir: dir, leftover: pid)
}

/// Waits on a semaphore. A plain function, because async code may not wait on a semaphore directly.
private func park(_ gate: DispatchSemaphore) { gate.wait() }

private func makeExitTestDirectory() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// The process number a test command wrote, once it is there (up to 5 seconds).
private func waitForPid(in path: String) async -> pid_t? {
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
        if let text = try? String(contentsOfFile: path, encoding: .utf8),
           let n = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) { return n }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return nil
}

/// Tidies up and ends the exit test's process. `leftover` is a command this test started that may still
/// be running; its group is killed so it is not left behind.
private func endExitTest(_ code: Int32, dir: URL, leftover: pid_t?) -> Never {
    if let leftover, leftover > 1 { kill(-leftover, SIGKILL) }
    try? FileManager.default.removeItem(at: dir)
    exit(code)
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

private final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: CommandResult?
    var result: CommandResult? { lock.withLock { value } }
    func set(_ r: CommandResult) { lock.withLock { value = r } }
}
