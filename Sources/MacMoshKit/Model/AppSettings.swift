import Foundation

public enum TerminalApp: String, Codable, Sendable, CaseIterable { case iterm2, appleTerminal }

public struct AppSettings: Codable, Sendable, Equatable {
    public var terminal: TerminalApp?     // nil: pick automatically
    /// Absent means on (in-app updates design, section 7), so a file an older version wrote still checks. A click
    /// stores true or false.
    public var checksForUpdates: Bool?
    /// Whether the M is in the menu bar. Absent means on (regular-app design, section 3.5), so a file an older
    /// version wrote still shows it. A click or a drag out of the menu bar stores true or false.
    public var showsInMenuBar: Bool?

    public init(terminal: TerminalApp? = nil, checksForUpdates: Bool? = nil, showsInMenuBar: Bool? = nil) {
        self.terminal = terminal
        self.checksForUpdates = checksForUpdates
        self.showsInMenuBar = showsInMenuBar
    }

    /// Whether the app looks for updates by itself.
    public var checksAutomatically: Bool { checksForUpdates ?? true }

    /// The box as saved; a missing or unreadable settings.json is on, so a damaged file never turns checking off.
    public static func checksAutomatically(in store: WorkhorseStore) -> Bool {
        ((try? store.loadSettings()) ?? AppSettings()).checksAutomatically
    }

    /// Whether the M is in the menu bar.
    public var inMenuBar: Bool { showsInMenuBar ?? true }

    /// The box as saved; a missing or unreadable settings.json is on, so a damaged file never takes the M away
    /// (regular-app design, rule 15).
    public static func inMenuBar(in store: WorkhorseStore) -> Bool {
        ((try? store.loadSettings()) ?? AppSettings()).inMenuBar
    }
}
