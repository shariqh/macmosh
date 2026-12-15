import CoreGraphics
import Foundation

/// A small picture in front of a menu line's words (look step 7, after the owner's look on 30 November 2026, issue
/// 200): "pictures and less words". The view draws it; this says which line has which, and how it looks.
public enum MenuMark: String, Sendable, Equatable, CaseIterable {
    /// A green dot: the desk is open in at least one tab on this Mac.
    case openInTab = "dot"
    /// Nothing drawn, but the dot's room, so the line's words line up with the desks that have a dot.
    case room
    /// A yellow warning triangle: the Mac needs the person.
    case attention = "triangle"
}

/// The marks' shapes and colours, in points with y counted down from the top, as `MenuBarMark` counts them. One
/// box for each mark, the menu bar's 16 points, so the menu's pictures are the size of the menu bar's.
public enum MenuMarkArt {
    public static let box = MenuBarMark.box
    /// The green dot: 6 points across, in the middle of the box.
    public static let dotRect = CGRect(x: 5, y: 5, width: 6, height: 6)
    /// The triangle in front of a Mac's line: nearly the box, a little lower than it is wide.
    public static let triangleRect = CGRect(x: 1, y: 2, width: 14, height: 12.5)

    /// A triangle in `rect`: the apex at the top middle, then the bottom right and the bottom left corner.
    public static func triangle(in rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }

    /// The exclamation mark inside a triangle drawn in `rect`: its bar, then its dot, both as wide as an eighth of the
    /// triangle (at least 1 point), centred across.
    public static func exclamation(in rect: CGRect) -> (bar: CGRect, dot: CGRect) {
        let width = max(1, (rect.width / 8).rounded(.toNearestOrAwayFromZero))
        let x = rect.midX - width / 2
        let bar = CGRect(x: x, y: rect.minY + rect.height * 0.36, width: width, height: rect.height * 0.32)
        let dot = CGRect(x: x, y: rect.minY + rect.height * 0.76, width: width, height: width)
        return (bar, dot)
    }

    /// The dot's green: a darker one on the light menu, a lighter one on the dark menu.
    public static func dot(dark: Bool) -> LookRGB { dark ? LookRGB(0x3DD162) : LookRGB(0x24963F) }
    /// The triangle's yellow, the same in light and dark: it sits on a light or a dark ground and is filled.
    public static let triangleFill = LookRGB(0xF5B700)
    /// The exclamation mark inside the triangle.
    public static let exclamationInk = LookRGB(0x1C1C1E)

    /// The menu's ground as the contrast test assumes it: about the grey macOS draws behind a menu's lines.
    public static func menuGround(dark: Bool) -> LookRGB { dark ? LookRGB(0x2B2B2B) : LookRGB(0xF0F0F0) }
}

extension MenuModel {
    /// The words after a Ready Mac's name when sign-ins are off: the window's pill keeps "Ready, sign-ins off".
    static let signInsOffWords = "Sign-ins off"
    /// What the triangle says in words (`MenuRow.spoken`); public so the About line's triangle can say the same.
    public static let attentionWords = "needs attention"
    /// What the dot and a closed desk's grey say in words (`MenuRow.spoken`).
    static let inATabWords = "open in a tab", closedWords = "closed"

    /// One Mac's line in the menu: its title, its mark and what VoiceOver says for it.
    /// - plainly Ready: the name alone, no mark;
    /// - Ready with sign-ins off, and any other state a check found: "<name> · <state>" and the triangle;
    /// - still checking, or waiting for its desk server: "<name> · <words>", no mark (neither needs the person).
    /// `needsUpdate` (the script update on this remote Mac failed, issue #253) changes only a plainly Ready line, to
    /// "<name> · Needs an update" with the triangle; every other line keeps its own words.
    static func macLine(name: String, block: WorkhorseBlock, state: WorkhorseState?, needsUpdate: Bool = false)
        -> (title: String, mark: MenuMark?, spoken: String) {
        if block.kind == .ready && state == .ready(signIns: true) {
            guard needsUpdate else { return (name, nil, name) }
            let words = ScriptUpdateWords.needsUpdate
            return ("\(name) · \(words)", .attention, "\(name), \(words), \(attentionWords)")
        }
        let words = block.kind == .ready ? signInsOffWords : StatePill.of(block, state: state).word
        let attention = block.kind == .ready || block.kind == .other
        return ("\(name) · \(words)", attention ? .attention : nil,
                "\(name), \(words)" + (attention ? ", \(attentionWords)" : ""))
    }

    /// What VoiceOver says for a desk's line: its name, and that it is open in a tab, or closed.
    static func deskSpoken(_ name: String, mark: MenuMark, closed: Bool) -> String {
        if mark == .openInTab { return "\(name), \(inATabWords)" }
        return closed ? "\(name), \(closedWords)" : name
    }
}
