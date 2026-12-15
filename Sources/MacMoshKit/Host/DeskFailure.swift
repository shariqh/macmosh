import Foundation

/// Why a desk command failed, as a name a program can read (issue #99): the same failure as `DeskResult.reason`,
/// without the words. The names are lower case with hyphens, like the state names of `macmosh status --json`.
public enum DeskFailure: String, Sendable, Equatable, CaseIterable {
    /// No saved remote Mac has that id or name.
    case unknownMac = "unknown-mac"
    /// More than one saved remote Mac has that name.
    case ambiguousMac = "ambiguous-mac"
    /// The saved list of remote Macs can't be read, or is from a newer version.
    case settingsUnreadable = "settings-unreadable"
    /// The remote Mac isn't Ready, so nothing was sent (`DeskFlow.gate`).
    case notReady = "not-ready"
    /// A desk name that breaks the rule, checked here before anything is sent.
    case badName = "bad-name"
    /// The script's exit code 6: the remote Mac didn't accept the name, the folder or the command.
    case badInput = "bad-input"
    /// The script on the remote Mac is too old for what was asked.
    case needsNewerScript = "needs-newer-script"
    /// The script's exit code 3.
    case nobodyLoggedIn = "nobody-logged-in"
    /// The script's exit code 4.
    case noSuchDesk = "no-such-desk"
    /// The script's exit code 5.
    case serverDidNotStart = "server-did-not-start"
    /// The script's exit code 7.
    case alreadyExists = "already-exists"
    /// The script's exit code 8 (clone only).
    case folderExists = "folder-exists"
    /// The script's exit code 9 (clone only).
    case gitMissing = "git-missing"
    /// No answer within the time limit. The remote Mac may still have done it, or nothing reached it.
    case noAnswer = "no-answer"
    /// Anything else.
    case failed

    /// The cause of a thrown error: each `HostCommandError` and `StoreError` has its own, anything else is `failed`.
    public init(_ error: Error) {
        switch error {
        case let known as HostCommandError:
            switch known {
            case .badInput: self = .badInput
            case .alreadyExists: self = .alreadyExists
            case .noSuchDesk: self = .noSuchDesk
            case .nobodyLoggedIn: self = .nobodyLoggedIn
            case .serverDidNotStart: self = .serverDidNotStart
            case .folderExists: self = .folderExists
            case .gitMissing: self = .gitMissing
            case .noAnswer: self = .noAnswer
            // Only `folders` meets a missing projects folder, and it has no cause of its own.
            case .noProjectsFolder, .failed: self = .failed
            }
        case StoreError.notFound(_): self = .unknownMac
        case StoreError.ambiguous(_): self = .ambiguousMac
        case StoreError.unreadable(_), StoreError.newerVersion(_): self = .settingsUnreadable
        default: self = .failed
        }
    }
}
