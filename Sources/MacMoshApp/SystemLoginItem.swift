import MacMoshKit
import ServiceManagement

/// MacMosh's login item as macOS keeps it: `SMAppService.mainApp`, "Use this SMAppService to configure the main app to
/// launch at login." (regular-app design [S19]). The one file that imports `ServiceManagement`; MacMoshKit sees it only
/// through `LoginItemService`. Nothing here runs in a test or a sample (design rule 14): they use stand-ins.
///
/// A failed `register()` or `unregister()` throws. The SDK's header names the errors by constants: for `register`,
/// "If the service is already registered, this API will return error kSMErrorAlreadyRegistered" and "If the service is
/// not approved by the user, this API will return error kSMErrorLaunchDeniedByUser"; for `unregister`, "If the service
/// is already unregistered, this API will return error kSMErrorJobNotFound" (`SMAppService.h`; [S19] says the same).
/// A code counts only for the call the header names it for, as rule 12 reads ("any other error from either" is the
/// refusal line): `register()`'s catch gives `.alreadyRegistered` for kSMErrorAlreadyRegistered and
/// `.launchDeniedByUser` for kSMErrorLaunchDeniedByUser; `unregister()`'s gives `.jobNotFound` for kSMErrorJobNotFound;
/// any other error, and any other code, from either is `.failed`. One of those is named in the same header for
/// `register`: "If the app bundle is not properly code signed, this API will return error kSMErrorInvalidSignature",
/// which is what an ad hoc build may get on GitHub's runner (regular-app design risk 8).
///
/// The header lists those constants as plain integers of `SMErrors.h`'s enum, so the thrown error's `code` is compared
/// with them. The error's domain is not checked. In Xcode 27.2's macOS SDK, `SMAppService.h` declares
/// `NSString * const SMAppServiceErrorDomain;` and `SMErrors.h` declares three more domains (`kSMErrorDomainIPC`,
/// `kSMErrorDomainFramework`, `kSMErrorDomainLaunchd`); no sentence of either header ties the `kSMError…` codes to one
/// of them (read on 7 December 2026).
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
            switch (error as NSError).code {
            case kSMErrorAlreadyRegistered: return .alreadyRegistered
            case kSMErrorLaunchDeniedByUser: return .launchDeniedByUser
            default: return .failed
            }
        }
    }

    func unregister() -> LoginItemChange {
        do {
            try SMAppService.mainApp.unregister()
            return .done
        } catch {
            switch (error as NSError).code {
            case kSMErrorJobNotFound: return .jobNotFound
            default: return .failed
            }
        }
    }

    /// Opens System Settings at Login Items (regular-app design [S19]: "Opens System Settings to the Login Items
    /// control panel.").
    func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
