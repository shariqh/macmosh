import Foundation

/// The four answers macOS gives for MacMosh's login item, in the words of the regular-app design's [S19]
/// (Apple, `SMAppService.Status`):
///
/// - `enabled`: "The service has been successfully registered and is eligible to run."
/// - `requiresApproval`: "The Service Management framework successfully registered this service, but the user needs
///   to take action in System Settings before the service is eligible to run. The framework also returns this status
///   if the user revokes consent for the service to run in System Settings."
/// - `notRegistered`: "The service hasn’t registered with the Service Management framework, or the service attempted
///   to reregister after it was already registered."
/// - `notFound`: "An error occurred and the framework couldn’t find this service."
public enum LoginItemStatus: String, Sendable, Equatable, CaseIterable {
    case enabled, requiresApproval, notRegistered, notFound
}

/// How a `register()` or `unregister()` ended (regular-app design [S19]): `alreadyRegistered` is "If the service is
/// already registered, this method returns kSMErrorAlreadyRegistered."; `launchDeniedByUser` is "If the service isn’t
/// approved by the user, this method returns kSMErrorLaunchDeniedByUser."; `jobNotFound` is "If the service is already
/// unregistered, this method returns kSMErrorJobNotFound."; `failed` is any other error.
public enum LoginItemChange: Sendable, Equatable, CaseIterable {
    case done, alreadyRegistered, launchDeniedByUser, jobNotFound, failed

    /// Whether the change is what the person asked for: done, or rule 12's two "it is what he asked for" rows
    /// (already registered, already unregistered).
    public var isWhatWasAsked: Bool {
        self == .done || self == .alreadyRegistered || self == .jobNotFound
    }
}

/// MacMosh's login item as macOS keeps it, or a stand-in in tests and samples (regular-app design rule 14: no test
/// touches a person's login items). The app's one real implementation lives in `MacMoshApp`.
public protocol LoginItemService: Sendable {
    func status() -> LoginItemStatus
    func register() -> LoginItemChange
    func unregister() -> LoginItemChange
    func openSystemSettingsLoginItems()
}

/// The one line the Settings page can show under the Open at login box (regular-app design rule 12).
public enum LoginLine: Sendable, Equatable {
    case allow, failed

    public var words: String {
        switch self {
        case .allow: return SettingsWords.allowInLoginItems
        case .failed: return SettingsWords.loginFailed
        }
    }
}

/// The Open at login box and its line, from macOS's answers (regular-app design rule 12).
public enum LoginRule {
    /// Ticked for `enabled` and `requiresApproval`; clear for `notRegistered` and `notFound`.
    public static func isOn(_ status: LoginItemStatus) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    /// At most one line; the approval button wins over the refusal line (rule 12). `.allow` when the status is
    /// `.requiresApproval`, or when the change is `.launchDeniedByUser` and the status is not `.enabled`; else
    /// `.failed` when the change is `.failed`; else nil. Rule 12's row for `.enabled` says "ticked, none": once the
    /// person has allowed MacMosh in System Settings, a refusal for approval before it no longer shows the button.
    public static func line(status: LoginItemStatus, change: LoginItemChange?) -> LoginLine? {
        if status == .requiresApproval || (change == .launchDeniedByUser && status != .enabled) { return .allow }
        if change == .failed { return .failed }
        return nil
    }
}

/// Whether the app was started at login. The SDK header says of `keyAELaunchedAsLogInItem` ('lgit'): "If present in a
/// kAEOpenApplication event, application was launched as a login item and probably shouldn't open up untitled
/// documents, etc. Mac OS X 10.4 and later." (regular-app design [S16]). Apple documents the keyword but not where in
/// the event it sits: no Apple page says whether it is a parameter of its own or the value of the `keyAEPropData`
/// parameter, so both are accepted. Which one macOS sends is settled by step 9 of the owner's sitting (the
/// `started at login` line).
public enum LoginStart {
    /// keyAELaunchedAsLogInItem, 'lgit' (regular-app design [S16]).
    public static let launchedAsLogInItem: UInt32 = 0x6C67_6974

    /// 'prdt', the SDK header's `keyAEPropData`: one of the two places 'lgit' is looked for. Where macOS puts 'lgit' is
    /// not settled; step 9 of the owner's sitting settles it.
    private static let propertyData: UInt32 = 0x7072_6474

    /// Whether the open-application event being handled says it was a start at login [S13][S16]: true when the
    /// event has a parameter with the keyword 'lgit', or when its keyAEPropData ('prdt') parameter's enum code is 'lgit'.
    /// It does not check the event's class or ID: the caller passes the open-application event it is handling.
    public static func wasLoginStart(_ event: NSAppleEventDescriptor?) -> Bool {
        check(event).isLoginStart
    }

    /// The same check as `wasLoginStart`, with its reason (issue #325): no event; 'lgit' found, and in which of the two
    /// places; or neither, with the event's class, ID and parameter keywords for the log. Never a parameter's value.
    public static func check(_ event: NSAppleEventDescriptor?) -> LoginCheck {
        guard let event else { return .noEvent }
        if event.paramDescriptor(forKeyword: launchedAsLogInItem) != nil { return .atLogin(.parameter) }
        if let data = event.paramDescriptor(forKeyword: propertyData), data.enumCodeValue == launchedAsLogInItem {
            return .atLogin(.propertyData)
        }
        // Items are numbered from 1. A descriptor that is not an Apple event gives class, ID and count 0 (LoginRuleTests).
        let keys = event.numberOfItems > 0 ? (1...event.numberOfItems).map { event.keywordForDescriptor(at: $0) } : []
        return .notAtLogin(eventClass: event.eventClass, eventID: event.eventID, keys: keys)
    }
}

/// Where the check found 'lgit': as a parameter of its own, or as the enum code of keyAEPropData ('prdt').
public enum LoginKeywordPlace: Sendable, Equatable, CaseIterable {
    case parameter, propertyData
}

/// What the login check found (issue #325), so the log can say why a start was not taken as a start at login.
public enum LoginCheck: Sendable, Equatable {
    /// AppKit gave no current Apple event.
    case noEvent
    /// An event without 'lgit' in either place: its four-character class and ID, and its parameters' keywords.
    case notAtLogin(eventClass: UInt32, eventID: UInt32, keys: [UInt32])
    /// A start at login, and where 'lgit' was.
    case atLogin(LoginKeywordPlace)

    public var isLoginStart: Bool {
        if case .atLogin = self { return true }
        return false
    }
}
