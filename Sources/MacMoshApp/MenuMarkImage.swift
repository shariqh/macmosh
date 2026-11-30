import AppKit
import MacMoshKit

/// The menu's marks (look step 7 after the owner's look, issue 200), drawn once each and then kept. Every number and
/// colour is `MenuMarkArt`'s; this only draws. They are not template images, so macOS draws their own colours: a
/// template image "should consist of only black and clear colors" and is "always mixed with other content and
/// processed to create the desired appearance" (Apple, NSImage isTemplate,
/// https://developer.apple.com/documentation/appkit/nsimage/istemplate), which would turn the green and the yellow
/// into the words' colour, as the trial's template marks were.
///
/// The dot's green depends on the appearance AppKit draws the menu with. An image drawn from a block keeps what it
/// drew while "the configuration of the destination graphics context does not change in a significant way" (Apple,
/// below), and an appearance is not named among those changes, so these images are never cached: Apple, NSImage
/// cacheMode (https://developer.apple.com/documentation/appkit/nsimage/cachemode-swift.property), `.never`: "Never
/// cache; always draw direct." The first run picked the green by SwiftUI's colour scheme, and the dark menu on the
/// macOS 15 runner drew the light menu's green (Menu pictures run 46490171119).
@MainActor enum MenuMarkImage {
    private struct Key: Hashable {
        let mark: MenuMark
        let words: String?
    }

    private static var drawn: [Key: NSImage] = [:]

    /// The mark's picture, carrying `words` (`MenuRow.markWords`) as its accessibility description.
    static func image(for mark: MenuMark, words: String?) -> NSImage {
        let key = Key(mark: mark, words: words)
        if let image = drawn[key] { return image }
        // "Use this method to generate an image that is correct at any resolution." and "As long as the configuration
        // of the destination graphics context does not change in a significant way, subsequent attempts to draw the
        // image reuse the cached results whenever possible. If the pixel density or color space of the destination
        // graphics context changes, though, the image representation throws away any caches and executes the block
        // again" (https://developer.apple.com/documentation/appkit/nsimage/init(size:flipped:drawinghandler:)).
        let image = NSImage(size: NSSize(width: MenuMarkArt.box, height: MenuMarkArt.box), flipped: true) { _ in
            MarkPainter.draw(mark, dark: MarkPainter.isDark())
            return true
        }
        image.cacheMode = .never
        image.isTemplate = false
        // "This description is used automatically by interface elements that display images."
        // (https://developer.apple.com/documentation/appkit/nsimage/accessibilitydescription). The menu-bar item's
        // picture gives the item its words this way (look step 6); whether a menu line's picture does is what CI's
        // accessibility readings show.
        image.accessibilityDescription = words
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
