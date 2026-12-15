import Foundation

/// A colour as plain numbers, 0 to 255 for red, green and blue, in sRGB: written as the design writes it,
/// `LookRGB(0xEFEFEF)`.
public struct LookRGB: Sendable, Equatable, CustomStringConvertible {
    public let red, green, blue: UInt8

    public init(_ hex: UInt32) {
        red = UInt8((hex >> 16) & 0xFF)
        green = UInt8((hex >> 8) & 0xFF)
        blue = UInt8(hex & 0xFF)
    }

    /// By channels: `LookRGB(red: 0x54, green: 0x38, blue: 0xB8)` is `LookRGB(0x5438B8)`.
    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// "#EFEFEF".
    public var description: String { String(format: "#%02X%02X%02X", red, green, blue) }
}

/// The four tables of the look (design 5.1): light, dark, and each with Increase Contrast on.
public enum LookAppearance: Sendable, CaseIterable {
    case light, dark, lightIncreased, darkIncreased

    public var isDark: Bool { self == .dark || self == .darkIncreased }
    public var isIncreased: Bool { self == .lightIncreased || self == .darkIncreased }

    /// The table for an AppKit appearance's name, as `NSAppearance.Name.rawValue` gives it: a name containing
    /// "Accessibility" is increased, one containing "Dark" is dark. AppKit's Increase Contrast names are
    /// `.accessibilityHighContrastAqua` and `.accessibilityHighContrastDarkAqua`, but their raw values are
    /// "NSAppearanceNameAccessibilityAqua" and "NSAppearanceNameAccessibilityDarkAqua", without "HighContrast".
    /// Kept here, on a plain string, so a test can check it; the app passes the name `bestMatch(from:)` picks.
    public static func of(appearanceName: String) -> LookAppearance {
        let dark = appearanceName.contains("Dark")
        if appearanceName.contains("Accessibility") { return dark ? .darkIncreased : .lightIncreased }
        return dark ? .dark : .light
    }
}

/// A named colour of the look (design 5.1). The views use these, never a raw value, so each appearance is one table.
/// The art's colour (`art`) came with the art in step 3.
public enum LookToken: String, Sendable, CaseIterable {
    /// Names, headings, body text; the primary button's fill.
    case ink
    /// Window names, the summary line, second-rank words.
    case ink2
    /// "Checked 19:49", second lines, chevrons.
    case ink3
    /// The page and the sidebar.
    case ground
    /// Tiles, secondary buttons.
    case surface
    /// Opened details, small sidebar tiles.
    case surface2
    /// Row lines, borders of tiles in dark, the set-apart outline.
    case hairline
    /// Lit cells and art; never small text.
    case accent
    /// Accent words, if any.
    case accentText
    /// The top of the dark icon's lit tiles; never text.
    case glow
    /// Unlit cells.
    case cell
    /// The outline of a closed desk's hollow cell.
    case cellOutline
    /// The dotted mountain on the Add a Mac page (design 6.10); decoration, never text.
    case art
    /// Ready, "In 1 tab".
    case green
    /// States that need the person.
    case amber
    /// Remove…, Forget, refusals, a failed result.
    case red
    /// The primary button's words.
    case onPrimary
}

public enum Look {
    /// The token's value in that appearance.
    public static func value(_ token: LookToken, in appearance: LookAppearance) -> LookRGB {
        let (light, dark, lightIncreased, darkIncreased) = table(token)
        switch appearance {
        case .light: return LookRGB(light)
        case .dark: return LookRGB(dark)
        case .lightIncreased: return LookRGB(lightIncreased)
        case .darkIncreased: return LookRGB(darkIncreased)
        }
    }

    /// Light, dark, light increased, dark increased. The light and dark columns are the design's (5.1), except that the
    /// greys (ink to surface-2, the hairline, the cells and onPrimary) are neutral since 14 December 2026, the Bundle
    /// suite's base, where the design's had a violet tint. design/look-tokens.json holds this table for the other
    /// Bundle apps, and `LookTests` fails when the two differ. Increased:
    /// ink-2 takes ink's value, ink-3 ink-2's, the hairline ink-3's, and every other token keeps its own, except
    /// where `LookTests` moved a value until its pairs reach 7:1 (toward black in light, toward white in dark, in
    /// 1 per cent steps): ink-3 in light; and the tokens the design leaves to the builder, accent-text, green, amber
    /// and red. Step 2 holds a pressed button's words to the same thresholds on its darkened fill, which moved red in
    /// light increased once more.
    private static func table(_ token: LookToken) -> (UInt32, UInt32, UInt32, UInt32) {
        switch token {
        case .ink: return (0x1B1B1B, 0xF1F1F1, 0x1B1B1B, 0xF1F1F1)
        case .ink2: return (0x525252, 0xB4B4B4, 0x1B1B1B, 0xF1F1F1)
        // Light increased: ink-2 (#525252) is 6.80:1 on the ground; moved 2 per cent toward black.
        case .ink3: return (0x676767, 0x989898, 0x505050, 0xB4B4B4)
        case .ground: return (0xEFEFEF, 0x181818, 0xEFEFEF, 0x181818)
        case .surface: return (0xFFFFFF, 0x282828, 0xFFFFFF, 0x282828)
        case .surface2: return (0xF6F6F6, 0x202020, 0xF6F6F6, 0x202020)
        case .hairline: return (0xDDDDDD, 0x383838, 0x676767, 0x989898)
        case .accent: return (0x6D4FD6, 0xA994FF, 0x6D4FD6, 0xA994FF)
        // Light increased: #5438B8 is 6.93:1 on the ground; moved 1 per cent toward black. Dark increased: #B7A6FF is
        // 6.96:1 on a tile; moved 1 per cent toward white.
        case .accentText: return (0x5438B8, 0xB7A6FF, 0x5337B6, 0xB8A7FF)
        case .glow: return (0x86F3C4, 0x86F3C4, 0x86F3C4, 0x86F3C4)
        case .cell: return (0xD2D2D2, 0x464646, 0xD2D2D2, 0x464646)
        case .cellOutline: return (0xA5A5A5, 0x888888, 0xA5A5A5, 0x888888)
        // Decoration, never text. The two starting values were tuned in small steps, #A99BE0 toward black and #5A4B91
        // toward white, until the art is as quiet on the ground as it was before Borealis: 2.49:1 in light, 2.76:1 in
        // dark. On the neutral grounds (14 December 2026) the same values read 2.49:1 and 2.77:1.
        case .art: return (0x9D90D1, 0x635597, 0x9D90D1, 0x635597)
        case .green: return (0x2A7230, 0x7BC67E, 0x225B26, 0x7BC67E)
        case .amber: return (0x8A5300, 0xF0B44C, 0x804D00, 0xF0B44C)
        // Light increased: #9A211A was 7.02:1 on the ground but 6.76:1 on a pressed tile (#EBEBEB, look step 2); moved
        // 3 per cent toward black, 7.05:1 there.
        case .red: return (0xB3261E, 0xFF8A7A, 0x952019, 0xFF998B)
        case .onPrimary: return (0xFFFFFF, 0x181818, 0xFFFFFF, 0x181818)
        }
    }

    /// The pair's contrast in that appearance.
    public static func ratio(_ pair: LookPair, in appearance: LookAppearance) -> Double {
        Contrast.ratio(value(pair.text.token, in: appearance), value(pair.background.token, in: appearance))
    }
}
