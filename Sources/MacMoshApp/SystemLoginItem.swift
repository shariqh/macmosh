import MacMoshKit
import ServiceManagement

/// MacMosh's login item as macOS keeps it: `SMAppService.mainApp`, "Use this SMAppService to configure the main app to
/// launch at login." (regular-app design [S19]). The one file that imports `ServiceManagement`; MacMoshKit sees it only
/// through `LoginItemService`. Nothing here runs in a test or a sample (design rule 14): they use stand-ins.
///
/// A failed `register()` or `unregister()` throws. The SDK's header names the errors by constants: for `register`,
/// "If the service is already registered, this API will return error kSMErrorAlreadyRegistered" and "If the service is
/// not approved by the user, this API will return error kSMErrorLaunchDeniedByUser"; for `unregister`, "If the service
/// is already unregistered, this API will return error kSMErrorJobNotFound" (`SMAppService.h`, as [S19] has them).
/// The header lists those constants as plain integers of `SMErrors.h`'s enum, so the thrown error's `code` is compared
/// with them; the header does not say which error domain carries them, so the domain is not checked. Any other error,
/// and any other code, is `.failed`.
struct SystemLoginItem: LoginItemService {
    func status() -> LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notRegistered
        case .notFound: return .notFound
        @unknown default: return .notFound
        }
    }

    func register() -> LoginItemChange {
        do {
            try SMAppService.mainApp.register()
            return .done
        } catch {
            return Self.change(for: error)
        }
    }

    func unregister() -> LoginItemChange {
        do {
            try SMAppService.mainApp.unregister()
            return .done
        } catch {
            return Self.change(for: error)
        }
    }

    /// Opens System Settings at Login Items (regular-app design [S19]: "Opens System Settings to the Login Items
    /// control panel.").
    func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func change(for error: Error) -> LoginItemChange {
        switch (error as NSError).code {
        case kSMErrorAlreadyRegistered: return .alreadyRegistered
        case kSMErrorLaunchDeniedByUser: return .launchDeniedByUser
        case kSMErrorJobNotFound: return .jobNotFound
        default: return .failed
        }
    }
}
