import Foundation

/// The words of the app menu and of the M's quit line (regular-app design, section 1.9). Each is defined once, here,
/// and pinned by `AppMenuWordsTests`. `…` is U+2026.
public enum AppMenuWords {
    public static let about = "About MacMosh"
    public static let settings = "Settings…"
    /// The app menu's item and the M's line.
    public static let quit = "Quit MacMosh"
    public static let close = "Close"
    /// The top-level menus the app hides from its menu bar (Gate A3, issue #241). These are the titles GitHub's run
    /// printed on macOS 15 and 26. The app ships one language; a menu under another title would stay in the bar, and
    /// the picture run's main-menu check would fail.
    public static let hiddenMenus = ["View", "Help"]

    /// The indexes of the top-level `titles` that are in `hiddenMenus`, and `helpIndex` (the item holding the app's
    /// Help menu) when it is inside `titles`' range: ascending, each once.
    public static func menusToHide(titles: [String], helpIndex: Int?) -> [Int] {
        var found = Set(titles.indices.filter { hiddenMenus.contains(titles[$0]) })
        if let helpIndex, titles.indices.contains(helpIndex) { found.insert(helpIndex) }
        return found.sorted()
    }
}

/// The app's activation policy, in fixed words (regular-app design [S38]). `regular` is what the app asks for;
/// the others are what is logged when the value found is not that.
public enum AppPolicy: String, Sendable, CaseIterable {
    case regular, accessory, prohibited, unknown
}
