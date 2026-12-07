import Foundation

/// The words a person reads about the remote Mac's script being replaced by the app (issue #253, design section 2
/// and rule 9), defined once. The app says nothing when the copy works; these are for when it fails, for Settings >
/// About, and for the README. A straight apostrophe, and "remote Mac" throughout.
public enum ScriptUpdateWords {
    /// After a Mac's name in the menu: "<name> · Needs an update".
    public static let needsUpdate = "Needs an update"

    /// On the Mac's page when the copy failed.
    public static func couldntUpdate(_ name: String) -> String {
        "Couldn't update MacMosh's script on \(name)."
    }

    /// One line per remote Mac in Settings > About.
    public static func aboutLine(_ name: String, version: String) -> String {
        "\(name): script \(version)"
    }

    /// The README's sentence under "First use".
    public static let readme = "MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date."
}

/// One line of Settings > About: a remote Mac and the script version a check read from it (issue #253, Ruling 11).
public struct ScriptLine: Sendable, Equatable, Identifiable {
    public var id: String
    /// `ScriptUpdateWords.aboutLine`.
    public var words: String
    /// The update failed: the line carries the menu's triangle.
    public var needsUpdate: Bool

    public init(id: String, words: String, needsUpdate: Bool) {
        self.id = id
        self.words = words
        self.needsUpdate = needsUpdate
    }

    /// One per remote Mac on the board, in its order, that has a `lastScriptVersion`.
    public static func list(_ board: Board) -> [ScriptLine] {
        board.workhorses.compactMap { w in
            w.lastScriptVersion.map {
                ScriptLine(id: w.id, words: ScriptUpdateWords.aboutLine(w.name, version: $0), needsUpdate: w.updateFailed)
            }
        }
    }
}
