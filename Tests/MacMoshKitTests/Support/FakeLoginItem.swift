import Foundation
@testable import MacMoshKit

/// A stand-in for macOS's login-item service (regular-app design rule 14: no test touches a person's login items).
/// It records every call, in order, and answers from what it was given; a register sets the status to `registered`
/// and an unregister to `unregistered`, whatever change they give. The runner calls it from detached work, so a lock
/// guards the calls and the status.
///
/// `holdFirstRegister` and `holdFirstStatus` make the first call of that kind wait until the test lets it go
/// (`letRegisterGo()`, `letStatusGo()`): the call records itself and takes its answer when it begins, so a held
/// `status()` returns the status as it was then, and a held `register()` has already changed it. The test waits, with
/// a limit, until that call has begun (`registerBegan()`, `statusBegan()`).
///
/// Every wait here ends at its signal, so its limit costs a passing test nothing. The limits are a minute for a call to
/// begin and two minutes for a held call, because a test run can be held up for longer than ten seconds (issue #267):
/// a held call that gave up after ten would let the work its test is holding back go on.
final class FakeLoginItem: LoginItemService, @unchecked Sendable {
    private let lock = NSLock()
    private var current: LoginItemStatus
    private var recorded: [String] = []
    private let registerChange: LoginItemChange
    private let registered: LoginItemStatus
    private let unregisterChange: LoginItemChange
    private let unregistered: LoginItemStatus
    /// Whether the next `register()` or `status()` is still to be held; each holds once at most.
    private var holdsRegister: Bool
    private var holdsStatus: Bool
    private let registerBegun = DispatchSemaphore(value: 0)
    private let registerGo = DispatchSemaphore(value: 0)
    private let statusBegun = DispatchSemaphore(value: 0)
    private let statusGo = DispatchSemaphore(value: 0)

    init(status: LoginItemStatus, register: LoginItemChange = .done, registered: LoginItemStatus = .enabled,
         unregister: LoginItemChange = .done, unregistered: LoginItemStatus = .notRegistered,
         holdFirstRegister: Bool = false, holdFirstStatus: Bool = false) {
        current = status
        registerChange = register
        self.registered = registered
        unregisterChange = unregister
        self.unregistered = unregistered
        holdsRegister = holdFirstRegister
        holdsStatus = holdFirstStatus
    }

    /// `"status"`, `"register"`, `"unregister"` and `"open"`, one per call.
    var calls: [String] { lock.withLock { recorded } }

    /// macOS's record changed by something other than the runner (System Settings, say).
    func setStatus(_ status: LoginItemStatus) {
        lock.withLock { current = status }
    }

    func status() -> LoginItemStatus {
        let (answer, held) = lock.withLock { () -> (LoginItemStatus, Bool) in
            recorded.append("status")
            let held = holdsStatus
            holdsStatus = false
            return (current, held)
        }
        if held {
            statusBegun.signal()
            _ = statusGo.wait(timeout: .now() + 120)
        }
        return answer
    }

    func register() -> LoginItemChange {
        let held = lock.withLock { () -> Bool in
            recorded.append("register")
            current = registered
            let held = holdsRegister
            holdsRegister = false
            return held
        }
        if held {
            registerBegun.signal()
            _ = registerGo.wait(timeout: .now() + 120)
        }
        return registerChange
    }

    func unregister() -> LoginItemChange {
        lock.withLock {
            recorded.append("unregister")
            current = unregistered
            return unregisterChange
        }
    }

    func openSystemSettingsLoginItems() {
        lock.withLock { recorded.append("open") }
    }

    /// Whether the held `register()` has begun within a minute. The wait runs off the main actor, so the runner's
    /// main-actor work goes on meanwhile.
    func registerBegan() async -> Bool { await Self.began(registerBegun) }

    /// Whether the held `status()` has begun within a minute.
    func statusBegan() async -> Bool { await Self.began(statusBegun) }

    func letRegisterGo() { registerGo.signal() }
    func letStatusGo() { statusGo.signal() }

    /// The blocking wait runs on a Dispatch queue, not on a thread of Swift's shared pool: a wait there would take one of
    /// the pool's few threads (three on a CI runner) while the held call it waits for needs one to begin. The
    /// continuation is resumed once, with the wait's result.
    private static func began(_ semaphore: DispatchSemaphore) async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global().async { done.resume(returning: signalled(semaphore)) }
        }
    }

    /// A blocking wait of at most a minute, for a Dispatch queue only.
    private static func signalled(_ semaphore: DispatchSemaphore) -> Bool {
        semaphore.wait(timeout: .now() + 60) == .success
    }
}
