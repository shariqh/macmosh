import AppKit
import MacMoshKit

/// TRIAL ONLY (branch look/7-trial, never merged; look step 7, Task 1): small marks drawn in code for the menu's desk
/// lines and state lines, to see on CI's runners whether macOS shows a `Label`'s picture in this menu at all.
/// 16 by 16 points, flipped, black only, a template image with no accessibility description, so a line is read by
/// its words alone.
enum TrialMark: Hashable {
    /// A desk with a tab open: a filled dot.
    case dot
    /// A desk with no tab: a ring.
    case ring
    /// A closed desk: a dash.
    case dash
    /// A state line: the menu bar's mark for this symbol (`MenuBarMark.of(symbol:)`).
    case state(symbol: String)

    /// A desk line's mark, read from its words.
    static func desk(label: String) -> TrialMark {
        if label.contains("open in") || label.contains("in a tab") || label.contains(" in tabs") { return .dot }
        if label.hasSuffix("(closed)") { return .dash }
        return .ring
    }

    /// A state line's mark, read from its words (the words after " · ").
    static func state(words: String) -> TrialMark {
        switch words {
        case "Ready": return .state(symbol: "checkmark.circle")
        case "Locked after a restart": return .state(symbol: "lock.circle")
        default: return .state(symbol: "ellipsis.circle")
        }
    }
}

@MainActor enum TrialMarks {
    private static var drawn: [TrialMark: NSImage] = [:]

    static func image(_ mark: TrialMark) -> NSImage {
        if let image = drawn[mark] { return image }
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            draw(mark)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = nil
        drawn[mark] = image
        return image
    }

    nonisolated private static func draw(_ mark: TrialMark) {
        NSColor.black.set()
        switch mark {
        case .dot:
            NSBezierPath(ovalIn: NSRect(x: 5, y: 5, width: 6, height: 6)).fill()
        case .dash:
            NSBezierPath(rect: NSRect(x: 5, y: 7.25, width: 6, height: 1.5)).fill()
        case .ring:
            let path = NSBezierPath(ovalIn: NSRect(x: 5.5, y: 5.5, width: 5, height: 5))
            path.lineWidth = 1
            path.stroke()
        case .state(let symbol):
            drawMenuBarMark(MenuBarMark.of(symbol: symbol))
        }
    }

    /// A copy of `MenuBarMarkImage.draw` (MenuBarLabel.swift), which is private there.
    nonisolated private static func drawMenuBarMark(_ mark: MenuBarMark) {
        for (cell, look) in mark.cells {
            NSColor.black.withAlphaComponent(MenuBarMark.alpha(look)).set()
            if look == .hollow {
                let path = NSBezierPath(roundedRect: MenuBarMark.hollowRect(cell), xRadius: MenuBarMark.hollowCornerRadius,
                                        yRadius: MenuBarMark.hollowCornerRadius)
                path.lineWidth = MenuBarMark.hollowLine
                path.stroke()
            } else {
                NSBezierPath(roundedRect: MenuBarMark.cellRect(cell), xRadius: MenuBarMark.cornerRadius,
                             yRadius: MenuBarMark.cornerRadius).fill()
            }
        }
        guard let badge = mark.badge,
              let symbol = NSImage(systemSymbolName: badge.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: MenuBarMark.badgePointSize,
                                                                    weight: MenuBarMark.badgeWeight == .bold ? .bold : .regular))
        else { return }
        symbol.draw(in: MenuBarMark.badgeFrame(natural: symbol.size), from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: nil)
    }
}
