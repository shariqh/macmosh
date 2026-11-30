import AppKit
import MacMoshKit

/// The menu's marks (look step 7 after the owner's look, issue 200), drawn once each and then kept. Every number and
/// colour is `MenuMarkArt`'s; this only draws. They are not template images, so macOS draws their own colours: a
/// template image "should consist of only black and clear colors" and is "always mixed with other content and
/// processed to create the desired appearance" (Apple, NSImage isTemplate,
/// https://developer.apple.com/documentation/appkit/nsimage/istemplate), which would turn the green and the yellow
/// into the words' colour, as the trial's template marks were.
///
/// One image for each mark and appearance, because an image drawn from a block keeps what it drew while "the
/// configuration of the destination graphics context does not change in a significant way" (Apple, below), and an
/// appearance is not named among those changes; the menu's colour scheme picks the image.
@MainActor enum MenuMarkImage {
    private struct Key: Hashable {
        let mark: MenuMark
        let dark: Bool
    }

    private static var drawn: [Key: NSImage] = [:]

    static func image(for mark: MenuMark, dark: Bool) -> NSImage {
        let key = Key(mark: mark, dark: dark)
        if let image = drawn[key] { return image }
        // "Use this method to generate an image that is correct at any resolution." and "As long as the configuration
        // of the destination graphics context does not change in a significant way, subsequent attempts to draw the
        // image reuse the cached results whenever possible. If the pixel density or color space of the destination
        // graphics context changes, though, the image representation throws away any caches and executes the block
        // again" (https://developer.apple.com/documentation/appkit/nsimage/init(size:flipped:drawinghandler:)).
        let image = NSImage(size: NSSize(width: MenuMarkArt.box, height: MenuMarkArt.box), flipped: true) { _ in
            MarkPainter.draw(mark, dark: dark)
            return true
        }
        image.isTemplate = false
        // The line's words say what the mark means (`MenuRow.spoken`); the picture adds none of its own.
        image.accessibilityDescription = nil
        drawn[key] = image
        return image
    }
}

/// Draws the marks into the current graphics context, y running down. Shared by the menu's marks and the menu-bar
/// picture's triangle.
enum MarkPainter {
    /// True when the appearance AppKit draws with now is dark. Apple, NSAppearance currentDrawing() (macOS 11.0,
    /// https://developer.apple.com/documentation/appkit/nsappearance/currentdrawing()): "The appearance that the
    /// system uses for color and asset resolution, and that's active for drawing, usually from locking focus on a
    /// view." Apple, bestMatch(from:) (macOS 10.14, https://developer.apple.com/documentation/appkit/nsappearance/bestmatch(from:)):
    /// "This method returns the name from the appearances array that comes closest to matching the current
    /// appearance object's attributes."
    static func isDark() -> Bool {
        NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    static func color(_ rgb: LookRGB) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255, alpha: 1)
    }

    static func draw(_ mark: MenuMark, dark: Bool) {
        switch mark {
        case .openInTab:
            color(MenuMarkArt.dot(dark: dark)).setFill()
            NSBezierPath(ovalIn: MenuMarkArt.dotRect).fill()
        case .room:
            break
        case .attention:
            triangle(in: MenuMarkArt.triangleRect)
        }
    }

    /// The yellow triangle with its exclamation mark, in `rect`.
    static func triangle(in rect: CGRect) {
        let points = MenuMarkArt.triangle(in: rect)
        let path = NSBezierPath()
        path.move(to: points[0])
        for p in points.dropFirst() { path.line(to: p) }
        path.close()
        color(MenuMarkArt.triangleFill).setFill()
        path.fill()
        let (bar, dot) = MenuMarkArt.exclamation(in: rect)
        color(MenuMarkArt.exclamationInk).setFill()
        NSBezierPath(roundedRect: bar, xRadius: bar.width / 2, yRadius: bar.width / 2).fill()
        NSBezierPath(ovalIn: dot).fill()
    }
}
