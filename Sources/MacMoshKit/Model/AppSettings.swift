import Foundation

public enum TerminalApp: String, Codable, Sendable, CaseIterable { case iterm2, appleTerminal }

public struct AppSettings: Codable, Sendable, Equatable {
    public var terminal: TerminalApp?     // nil: pick automatically
    /// Absent means on (in-app updates design, section 7), so a file an older version wrote still checks. A click
    /// stores true or false.
    public var checksForUpdates: Bool?

    public init(terminal: TerminalApp? = nil, checksForUpdates: Bool? = nil) {
        self.terminal = terminal
        self.checksForUpdates = checksForUpdates
    }

    /// Whether the app looks for updates by itself.
    public var checksAutomatically: Bool { checksForUpdates ?? true }

    /// The box as saved; a missing or unreadable settings.json is on, so a damaged file never turns checking off.
    public static func checksAutomatically(in store: WorkhorseStore) -> Bool {
        ((try? store.loadSettings()) ?? AppSettings()).checksAutomatically
    }
}
