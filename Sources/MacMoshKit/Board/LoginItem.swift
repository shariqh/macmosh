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
/// parameter, so both are accepted. Which one macOS sends is settled by step 9 of the owner's sitting: its
/// `login check:` line names the keys the event held (issue #325); `started at login` says only that one was found.
public enum LoginStart {
    /// keyAELaunchedAsLogInItem, 'lgit' (regular-app design [S16]).
    public static let launchedAsLogInItem: UInt32 = 0x6C67_6974

    /// 'prdt', the SDK header's `keyAEPropData`: one of the two places 'lgit' is looked for. Where macOS puts 'lgit' is
    /// not settled; step 9 of the owner's sitting settles it.
    private static let propertyData: UInt32 = 0x7072_6474

    /// 'enum', the SDK header's `typeEnumerated`: the type of a descriptor that holds an enum code.
    private static let enumerated: UInt32 = 0x656E_756D

    /// Whether the open-application event being handled says it was a start at login [S13][S16]: true when the
    /// event has a parameter with the keyword 'lgit', or when its keyAEPropData ('prdt') parameter's enum code is 'lgit'.
    /// It does not check the event's class or ID: the caller passes the open-application event it is handling.
    public static func wasLoginStart(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event else { return false }
        if event.paramDescriptor(forKeyword: launchedAsLogInItem) != nil { return true }
        if let data = event.paramDescriptor(forKeyword: propertyData), data.enumCodeValue == launchedAsLogInItem { return true }
        return false
    }

    /// The log line for every check, a start at login or not (issue #325). It tells no event from an event, says
    /// whether the event is a start at login, and names its class, ID and parameter keywords in the order of their
    /// codes. prdt's value is given by its type, and by its enum code when it is one, so a sitting's log says where
    /// 'lgit' sat, or what prdt held instead. How `NSAppleEventDescriptor` lists the keys, which type codes it gives, and
    /// that a descriptor that is not an Apple event has class and ID 0 are unverified in Apple's documentation; the test
    /// LoginRuleTests.everyCheckIsToldByItsLine pins them.
    public static func checkLine(_ event: NSAppleEventDescriptor?) -> String {
        guard let event else { return MenuLog.loginCheckNoEvent }
        let keys = event.numberOfItems > 0 ? (1...event.numberOfItems).map { event.keywordForDescriptor(at: $0) } : []
        return MenuLog.loginCheck(atLogin: wasLoginStart(event), eventClass: event.eventClass, eventID: event.eventID,
                                  keys: keys.sorted().map { key in
            guard key == propertyData, let data = event.paramDescriptor(forKeyword: key) else { return (key, []) }
            return (key, data.descriptorType == enumerated ? [data.descriptorType, data.enumCodeValue] : [data.descriptorType])
        })
    }
}
