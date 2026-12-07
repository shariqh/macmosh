import Foundation
@testable import MacMoshKit

/// A stand-in for macOS's login-item service (regular-app design rule 14: no test touches a person's login items).
/// It records every call, in order, and answers from what it was given; a register sets the status to `registered`
/// and an unregister to `unregistered`, whatever change they give. The runner calls it from detached work, so a lock
/// guards the calls and the status.
final class FakeLoginItem: LoginItemService, @unchecked Sendable {
    private let lock = NSLock()
    private var current: LoginItemStatus
    private var recorded: [String] = []
    private let registerChange: LoginItemChange
    private let registered: LoginItemStatus
    private let unregisterChange: LoginItemChange
    private let unregistered: LoginItemStatus

    init(status: LoginItemStatus, register: LoginItemChange = .done, registered: LoginItemStatus = .enabled,
         unregister: LoginItemChange = .done, unregistered: LoginItemStatus = .notRegistered) {
        current = status
        registerChange = register
        self.registered = registered
        unregisterChange = unregister
        self.unregistered = unregistered
    }

    /// `"status"`, `"register"`, `"unregister"` and `"open"`, one per call.
    var calls: [String] { lock.withLock { recorded } }

    func status() -> LoginItemStatus {
        lock.withLock {
            recorded.append("status")
            return current
        }
    }

    func register() -> LoginItemChange {
        lock.withLock {
            recorded.append("register")
            current = registered
            return registerChange
        }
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
}
