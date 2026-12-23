import Foundation
import Testing
@testable import MacMoshKit

/// Work that is held until `release`, like a slow check: each `hold` counts itself, then waits until the gate opens or
/// a minute has passed.
private final class HeldWork: @unchecked Sendable {
    private let condition = NSCondition()
    private var held = 0
    private var released = false
    private var heldWhenReleased = 0

    func hold() {
        condition.lock()
        defer { condition.unlock() }
        held += 1
        let limit = Date().addingTimeInterval(60)
        while !released, condition.wait(until: limit) {}
    }

    func release() {
        condition.withLock {
            if !released { heldWhenReleased = held }
            released = true
            condition.broadcast()
        }
    }

    var isReleased: Bool { condition.withLock { released } }
    /// How many calls were held when the first `release` let them go.
    var heldAtRelease: Int { condition.withLock { heldWhenReleased } }

    /// Returns once `count` calls are held, or records an issue after `tries` checks ten milliseconds apart.
    func waitUntilHeld(_ count: Int, tries: Int) async throws {
        for _ in 0..<tries {
            if condition.withLock({ held >= count }) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("only \(condition.withLock { held }) of \(count) calls were held")
    }
}

@Suite struct OwnThreadTests {
    private enum Refusal: Error, Equatable { case refused }

    /// More held calls than this Mac has processors, and so than Swift has shared threads, are all held at once, and
    /// a detached task still runs while they are (#451). If they never are, a thread of the test's own lets them go
    /// after twenty seconds and the test fails instead of hanging (as `slowReadsDoNotHoldSwiftsThreads` does).
    @Test func heldWorkLeavesSwiftsSharedThreadsFree() async throws {
        let work = HeldWork()
        let count = ProcessInfo.processInfo.activeProcessorCount + 2
        Thread {
            Thread.sleep(forTimeInterval: 20)
            work.release()
        }.start()
        let calls = (0..<count).map { _ in Task { await awaitOnOwnThread { work.hold() } } }
        try await work.waitUntilHeld(count, tries: 3000)
        let canaryRanWhileHeld = await Task.detached { !work.isReleased }.value
        work.release()
        for call in calls { await call.value }
        #expect(work.heldAtRelease >= count)
        #expect(canaryRanWhileHeld)
    }

    /// The work's error reaches the caller as it was thrown, with its type.
    @Test func aTypedErrorReachesTheCaller() async {
        do throws(Refusal) {
            _ = try await awaitOnOwnThread { () throws(Refusal) -> Int in throw .refused }
            Issue.record("nothing was thrown")
        } catch {
            #expect(error == .refused)
        }
    }

    /// The work's value is returned, and the work ran on the helper's thread.
    @Test func theValueIsReturned() async {
        #expect(await awaitOnOwnThread { 42 } == 42)
        #expect(await awaitOnOwnThread { Thread.current.name } == "MacMoshKit.awaitOnOwnThread")
    }
}
