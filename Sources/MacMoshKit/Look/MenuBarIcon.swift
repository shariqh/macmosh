import CoreGraphics
import Foundation

/// The picture in the menu bar, as the menu decides it (look step 7 after the owner's look, 30 November 2026, issue
/// 200): today's mark for the menu's symbol (`MenuBarMark`) until at least one Mac's line carries the yellow
/// triangle; then the M, solid, with that triangle at its bottom right, in colour. The log keeps naming the state by
/// its symbol (`MenuLines.symbol`).
public struct MenuBarIcon: Sendable, Equatable, Hashable {
    /// The menu's symbol, `MenuModel.symbol(forAll:)`'s.
    public let symbol: String
    /// How many of the menu's lines carry the triangle (`MenuMark.attention`).
    public let attention: Int

    public init(symbol: String, attention: Int) {
        self.symbol = symbol
        self.attention = attention
    }

    public var showsTriangle: Bool { attention > 0 }

    /// Where the triangle goes: the box's bottom right corner, in the room the M's right leg's two lower cells leave
    /// (`MenuBarMark.badgeHole`), half a point clear of every cell drawn.
    public static let triangleRect = CGRect(x: 9, y: 9.5, width: 7, height: 6.5)

    /// The M's cells. With the triangle: the M without its right leg's two lower cells, every cell solid, no badge.
    /// Without it: today's mark for the symbol.
    public var mark: MenuBarMark {
        guard showsTriangle else { return MenuBarMark.of(symbol: symbol) }
        let cells = Set(IconArt.mCells).subtracting(MenuBarMark.badgeHole)
        return MenuBarMark(cells: Dictionary(uniqueKeysWithValues: cells.map { ($0, MarkCell.solid) }), badge: nil)
    }

    /// What the menu-bar item says to VoiceOver: that a Mac needs attention, or how many do; without the triangle
    /// today's words (`MenuBarMark.spokenName`).
    public var spokenName: String? {
        switch attention {
        case ..<1: return MenuBarMark.spokenName(for: symbol)
        case 1: return "A Mac needs attention"
        default: return "\(attention) Macs need attention"
        }
    }
}

extension MenuLines {
    /// The picture in the menu bar for this menu: its symbol, and how many top-level lines carry the triangle.
    public var icon: MenuBarIcon {
        MenuBarIcon(symbol: symbol, attention: entries.filter { $0.mark == .attention }.count)
    }
}
