import Foundation

// Blocking work that must not hold one of Swift's shared threads (issue #451). Security's code-signature checks hand
// part of their work to Dispatch and wait for it; in the tests, three such checks at once held every shared thread on a
// CI runner and the run stalled (pull request #450). The staged copy's signature checks (in staging and again in the
// install), and the work around them, run here instead; `runningIsDeveloperID` runs on the main thread. A workhorse
// field's save from the Settings page runs here too, as it can wait on the store's file lock (issue #279). So do the
// window's saves of a projects folder and of a New desk command, and the save of each check's result (issue #459). So
// does the save of what each check an agent's action makes learned, the four desk actions' and the two lists'
// (`AgentActions`, issue #99), and the MCP server's write of each reply, which can wait on a full pipe
// (`MCPServer.serve`).

/// Runs `work` on a new thread of its own, never one of Swift's shared threads, and suspends the caller until it is
/// done. Returns what `work` returns and throws what it throws, with its type. Unlike `Spawn.onOwnThread`, it waits.
/// Cancelling the caller does not stop `work`: the caller still waits for it to end.
func awaitOnOwnThread<T: Sendable, E: Error>(_ work: @escaping @Sendable () throws(E) -> T) async throws(E) -> T {
    let result = await withCheckedContinuation { (done: CheckedContinuation<Result<T, E>, Never>) in
        let thread = Thread { done.resume(returning: Result(catching: work)) }
        thread.name = "MacMoshKit.awaitOnOwnThread"
        thread.start()
    }
    return try result.get()
}
