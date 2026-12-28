import Foundation

/// Where MacMosh keeps its files on the daily Mac. Tests pass their own folders and never use `standard()`.
public struct Paths: Sendable {
    public var supportDir: URL            // ~/Library/Application Support/MacMosh
    public var sshDir: URL                // ~/.ssh
    /// ~/.macmosh, the script's folder on this Mac (desks on this Mac, #136). nil means nothing runs here locally.
    public var hostHome: URL?

    /// `hostHome` is the `.macmosh` folder beside `sshDir`, so a test that gives a temporary `sshDir` gets a
    /// temporary `hostHome` too.
    public init(supportDir: URL, sshDir: URL) {
        self.init(supportDir: supportDir, sshDir: sshDir,
                  hostHome: sshDir.deletingLastPathComponent().appendingPathComponent(".macmosh", isDirectory: true))
    }

    public init(supportDir: URL, sshDir: URL, hostHome: URL?) {
        self.supportDir = supportDir
        self.sshDir = sshDir
        self.hostHome = hostHome
    }

    /// The real folders. `MACMOSH_SUPPORT_DIR`, when set and not empty, names the support folder
    /// instead (for trying the command without touching real settings), and then there is no `hostHome`, so the
    /// real script and its desks on this Mac are never run; `~/.ssh` never moves.
    public static func standard() -> Paths {
        forHome(FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
    }

    /// `standard()` for a given home folder and environment, so a test can check it without the real ones.
    static func forHome(_ home: URL, environment: [String: String]) -> Paths {
        let support: URL
        let hostHome: URL?
        if let named = environment["MACMOSH_SUPPORT_DIR"], !named.isEmpty {
            support = URL(fileURLWithPath: named, isDirectory: true)
            hostHome = nil
        } else {
            support = home.appendingPathComponent("Library/Application Support/MacMosh", isDirectory: true)
            hostHome = home.appendingPathComponent(".macmosh", isDirectory: true)
        }
        return Paths(supportDir: support, sshDir: home.appendingPathComponent(".ssh", isDirectory: true),
                     hostHome: hostHome)
    }

    public var workhorsesFile: URL { supportDir.appendingPathComponent("workhorses.json") }
    public var settingsFile: URL { supportDir.appendingPathComponent("settings.json") }
    /// Downloads and the install marker live here (in-app updates design 7).
    public var updatesDir: URL { supportDir.appendingPathComponent("Updates", isDirectory: true) }
    public var updatesStateFile: URL { supportDir.appendingPathComponent("updates.json") }
    public var updatesMarker: URL { updatesDir.appendingPathComponent("installing") }
    public var knownHostsFile: URL { supportDir.appendingPathComponent("known_hosts") }
    /// One record per terminal tab opened with a window option (menu design 8.1).
    public var tabsDir: URL { supportDir.appendingPathComponent("tabs", isDirectory: true) }
    public var defaultIdentity: URL { sshDir.appendingPathComponent("macmosh_ed25519") }
    /// MacMosh's own mosh, for a Mac without Homebrew (design #261, step 11).
    public var toolsDir: URL { supportDir.appendingPathComponent("Tools", isDirectory: true) }
    public var toolsBinDir: URL { toolsDir.appendingPathComponent("bin", isDirectory: true) }
    public var toolsLicensesDir: URL { toolsDir.appendingPathComponent("licenses", isDirectory: true) }
}
