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
    /// Whether This Mac is listed with desks of its own (#136, design 5 (c)). Absent means off, so a file an older
    /// version wrote, or none, lists no This Mac. An older version drops this key and the two below when it saves
    /// the file.
    public var desksOnThisMac: Bool?
    /// This Mac's projects folder and last desk command (design 5 (e)). This Mac is never saved in workhorses.json,
    /// so the two fields a remote Mac keeps in its record live here.
    public var thisMacProjectsFolder: String?
    public var thisMacLastDeskCommand: String?

    public init(terminal: TerminalApp? = nil, checksForUpdates: Bool? = nil, showsInMenuBar: Bool? = nil,
                desksOnThisMac: Bool? = nil, thisMacProjectsFolder: String? = nil,
                thisMacLastDeskCommand: String? = nil) {
        self.terminal = terminal
        self.checksForUpdates = checksForUpdates
        self.showsInMenuBar = showsInMenuBar
        self.desksOnThisMac = desksOnThisMac
        self.thisMacProjectsFolder = thisMacProjectsFolder
        self.thisMacLastDeskCommand = thisMacLastDeskCommand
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

    /// The box as saved; a missing or unreadable settings.json is off, so a damaged file never lists This Mac.
    public static func desksOnThisMac(in store: WorkhorseStore) -> Bool {
        ((try? store.loadSettings()) ?? AppSettings()).desksOnThisMac ?? false
    }
}
