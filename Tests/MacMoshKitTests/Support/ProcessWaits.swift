import Foundation

// Ways to wait for a child process that suspend the test instead of blocking a thread of Swift's shared pool (issue #441).
// The pool has about as many threads as the Mac has CPUs (three on a CI runner, issue #278). A synchronous test that
// sits in `waitUntilExit()`, a `Thread.sleep` loop or `readDataToEndOfFile()` holds one of them, and the timed tests
// running beside it can then miss their times.

/// Starts `process` and returns its exit status once its end handler has run. The handler is set before `run()`, so
/// the end cannot be missed, and Foundation has collected the process by the time it runs (see `UpdateWaiterTests`).
func runToExit(_ process: Process) async throws -> Int32 {
    try await withCheckedThrowingContinuation { done in
        process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
        do { try process.run() } catch { done.resume(throwing: error) }
    }
}

/// `runToExit`, with the process ended if it runs past `limit`: SIGTERM, then SIGKILL two seconds later if it is still
/// running. `stopped` is true when the limit was reached.
func runToExit(_ process: Process, limit: Duration) async throws -> (status: Int32, stopped: Bool) {
    let stopper = Task { () -> Bool in
        guard (try? await Task.sleep(for: limit)) != nil, process.isRunning else { return false }
        process.terminate()
        if (try? await Task.sleep(for: .seconds(2))) != nil, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        return true
    }
    defer { stopper.cancel() }
    let status = try await runToExit(process)
    stopper.cancel()
    return (status, await stopper.value)
}

/// `runToExit(_:limit:)` with the process's standard output and error going to temporary files, read once it has
/// ended: a pipe that nobody reads stops the child once it is full, and reading one to its end blocks a thread.
func runCapturing(_ process: Process, limit: Duration) async throws -> (status: Int32, stopped: Bool, stdout: String,
                                                                       stderr: String) {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("macmosh-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let outFile = folder.appendingPathComponent("stdout"), errFile = folder.appendingPathComponent("stderr")
    try Data().write(to: outFile)
    try Data().write(to: errFile)
    let out = try FileHandle(forWritingTo: outFile), err = try FileHandle(forWritingTo: errFile)
    defer { try? out.close(); try? err.close() }
    process.standardOutput = out
    process.standardError = err
    let end = try await runToExit(process, limit: limit)
    return (end.status, end.stopped, String(decoding: try Data(contentsOf: outFile), as: UTF8.self),
            String(decoding: try Data(contentsOf: errFile), as: UTF8.self))
}
