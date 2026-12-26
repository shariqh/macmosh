import Foundation

// Blocking work that must not run on a thread of Swift's shared pool (issue #441). The pool has about as many threads
// as the Mac has CPUs, three on a CI runner. Security's code-signature checks (`SecStaticCodeCheckValidityWithErrors`
// and the checker calls built on it) can hand part of their work to Dispatch and wait for it. On CI, three tests waiting
// so held all three shared threads, the handed-off work never started, and no other test could run either.
// `SharedThreadRulesTests` keeps every such call in the tests inside `runOnOwnThread`.

/// Runs `work` on a new thread of its own, not one of Swift's shared threads, and suspends the caller until it is
/// done. Returns what `work` returns and rethrows what it throws. A `#require` or `#expect` belongs outside `work`: the
/// new thread is not in the test's task, so a failure recorded there may not be tied to the test.
func runOnOwnThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { done in
        let thread = Thread {
            do { done.resume(returning: try work()) } catch { done.resume(throwing: error) }
        }
        thread.name = "runOnOwnThread"
        thread.start()
    }
}
