import Foundation

/// Why a desk command failed, for programs (issue #99, design 1). The names are lower case with hyphens, like the
/// state names, and each has its own exit code for `--json`. Both are stable from the first release that has them,
/// so a case is never renamed and its number never changes.
public enum DeskFailure: String, Sendable, Equatable, CaseIterable {
    case unknownMac = "unknown-mac"
    case ambiguousMac = "ambiguous-mac"
    case settingsUnreadable = "settings-unreadable"
    case notReady = "not-ready"
    case badName = "bad-name"
    case badInput = "bad-input"
    case needsNewerScript = "needs-newer-script"
    case nobodyLoggedIn = "nobody-logged-in"
    case anotherAccountAtScreen = "another-account-at-screen"
    case noSuchDesk = "no-such-desk"
    case serverDidNotStart = "server-did-not-start"
    case alreadyExists = "already-exists"
    case folderExists = "folder-exists"
    case gitMissing = "git-missing"
    case noAnswer = "no-answer"
    case failed = "failed"

    /// Each `HostCommandError` and `StoreError` to its cause. `noProjectsFolder` (only `folders` reaches it) and any
    /// other error are `failed`.
    public init(_ error: Error) {
        switch error {
        case let host as HostCommandError:
            switch host {
            case .badInput: self = .badInput
            case .alreadyExists: self = .alreadyExists
            case .noSuchDesk: self = .noSuchDesk
            case .noProjectsFolder: self = .failed
            case .nobodyLoggedIn: self = .nobodyLoggedIn
            case .anotherAccountAtScreen: self = .anotherAccountAtScreen
            case .serverDidNotStart: self = .serverDidNotStart
            case .folderExists: self = .folderExists
            case .gitMissing: self = .gitMissing
            case .noAnswer: self = .noAnswer
            case .failed: self = .failed
            }
        case let store as StoreError:
            switch store {
            case .notFound: self = .unknownMac
            case .ambiguous: self = .ambiguousMac
            case .unreadable, .newerVersion: self = .settingsUnreadable
            }
        default:
            self = .failed
        }
    }

    /// The `--json` exit code. 3 to 9 are the host script's own, used only where the meaning is the same, so both
    /// "nobody logged in" and "another account at the screen" are 3, as the script exits. 2 stays unused, because the
    /// script means a usage error by it; 64 is the argument parser's own and never a JSON exit.
    public var exitCode: Int32 {
        switch self {
        case .unknownMac: return 12
        case .ambiguousMac: return 14
        case .settingsUnreadable: return 15
        case .notReady: return 10
        case .badName: return 13
        case .badInput: return 6
        case .needsNewerScript: return 16
        case .nobodyLoggedIn, .anotherAccountAtScreen: return 3
        case .noSuchDesk: return 4
        case .serverDidNotStart: return 5
        case .alreadyExists: return 7
        case .folderExists: return 8
        case .gitMissing: return 9
        case .noAnswer: return 11
        case .failed: return 1
        }
    }
}
