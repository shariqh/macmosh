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
