// Debug builds only, like `SampleMenu`, `SampleWindow` and `SampleScriptUpdate`. A release build has none of this, and
// `scripts/build-app.sh` checks that the release app does not even contain the sample variable's name.
#if DEBUG
import Foundation

/// The samples' stand-in for macOS's login-item service (regular-app design rule 14, section 7.2): it answers from a
/// script and never imports `ServiceManagement` or touches `SMAppService`, so no sample or test changes a person's
/// login items. Each `register()` and `unregister()` takes the next pair of its list, answers the pair's change and
/// leaves the status at the pair's second value. When a list has run out, `register()` answers `(.done, .enabled)` and
/// `unregister()` answers `(.done, .notRegistered)`. `openSystemSettingsLoginItems()` opens nothing and writes one fixed
/// log line, with no name or path in it.
///
/// The status and the two lists change at each call, and the protocol's requirements are synchronous and may be called
/// from any thread, so a lock guards them.
public final class SampleLoginItem: LoginItemService, @unchecked Sendable {
    /// The stand-in's log line when the page's button asks for System Settings' Login Items.
    static let openedLine = "sample login item: opened Login Items"

    private let lock = NSLock()
    private var current: LoginItemStatus
    private var registers: [(LoginItemChange, LoginItemStatus)]
    private var unregisters: [(LoginItemChange, LoginItemStatus)]

    public init(status: LoginItemStatus = .notRegistered,
                registers: [(LoginItemChange, LoginItemStatus)] = [],
                unregisters: [(LoginItemChange, LoginItemStatus)] = []) {
        self.current = status
        self.registers = registers
        self.unregisters = unregisters
    }

    public func status() -> LoginItemStatus {
        lock.withLock { current }
    }

    public func register() -> LoginItemChange {
        lock.withLock {
            let next = registers.isEmpty ? (LoginItemChange.done, LoginItemStatus.enabled) : registers.removeFirst()
            current = next.1
            return next.0
        }
    }

    public func unregister() -> LoginItemChange {
        lock.withLock {
            let next = unregisters.isEmpty ? (LoginItemChange.done, LoginItemStatus.notRegistered) : unregisters.removeFirst()
            current = next.1
            return next.0
        }
    }

    public func openSystemSettingsLoginItems() {
        MenuLog.write(Self.openedLine)
    }

    /// The `window-login` sample's script, so that the drive's clicks reach every row of rule 12: starts not registered;
    /// the registers end enabled, already registered, refused for approval, failed and left not registered, and failed
    /// and not found; the unregisters end not registered, already gone and not registered.
    static func windowLogin() -> SampleLoginItem {
        SampleLoginItem(status: .notRegistered,
                        registers: [(.done, .enabled), (.alreadyRegistered, .enabled), (.launchDeniedByUser, .requiresApproval),
                                    (.failed, .notRegistered), (.failed, .notFound)],
                        unregisters: [(.done, .notRegistered), (.jobNotFound, .notRegistered), (.done, .notRegistered)])
    }
}
#endif
