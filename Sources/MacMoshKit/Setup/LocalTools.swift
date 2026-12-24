import Foundation

/// mosh-client and mosh in MacMosh's support folder, for a Mac without Homebrew (design #261, step 11). Not wired.
public struct LocalTools: Sendable {
    /// Homebrew's folders, then `<support>/Tools/bin`, so Homebrew's mosh comes first.
    public static func searchFolders(_ paths: Paths) -> [String] {
        ToolFinder.extraFolders + [paths.toolsBinDir.path]
    }
}
