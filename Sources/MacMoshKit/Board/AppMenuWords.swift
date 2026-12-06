import Foundation

/// The words of the app menu and of the M's quit line (regular-app design, section 1.9). Each is defined once, here,
/// and pinned by `AppMenuWordsTests`. `…` is U+2026.
public enum AppMenuWords {
    public static let about = "About MacMosh"
    public static let settings = "Settings…"
    /// The app menu's item and the M's line.
    public static let quit = "Quit MacMosh"
    public static let close = "Close"
}

/// The app's activation policy, in fixed words (regular-app design [S38]). `regular` is what the app asks for;
/// the others are what is logged when the value found is not that.
public enum AppPolicy: String, Sendable, CaseIterable {
    case regular, accessory, prohibited, unknown
}
