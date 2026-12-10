import AppKit
import MacMoshKit
import SwiftUI

/// The picture in the menu bar (look design, section 9; issue 183): the M mark of the state the model names by its
/// symbol (`MenuBarMark`), drawn as a template image so macOS colours it for a light or a dark bar and for the open
/// item. Apple, MenuBarExtra: "A scene that renders itself as a persistent control in the system menu bar."
/// (https://developer.apple.com/documentation/swiftui/menubarextra); the page says nothing of template images, so
/// CI's runners showed whether the flag carries through (pull request for issue 183, the trial's readings).
/// Since look step 7 after the owner's look (issue 200), while a Mac's line carries the yellow triangle the picture is
/// the M with that triangle at its bottom right (`MenuBarIcon`), in colour, so not a template image: the M is drawn
/// black on a light bar and white on a dark one, by the appearance AppKit draws it with. The colour scheme is part
/// of the image's key, so a change of appearance gives a new image.
/// One `Image`, never an `if`, so the label keeps its identity, and with it the two `.onReceive`s for the menu's
/// tracking notices that the app hangs on it.
struct MenuBarLabel: View {
    let icon: MenuBarIcon
    /// Apple, EnvironmentValues.colorScheme (https://developer.apple.com/documentation/swiftui/environmentvalues/colorscheme):
    /// "The color scheme of this environment."
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // "Creates a SwiftUI image from an AppKit image instance."
        // (https://developer.apple.com/documentation/swiftui/image/init(nsimage:))
        Image(nsImage: MenuBarMarkImage.image(for: icon, dark: scheme == .dark))
    }
}

/// Each picture, drawn once and then kept. Every number comes from `MenuBarMark` and `MenuBarIcon`; this only draws.
@MainActor enum MenuBarMarkImage {
    private struct Key: Hashable {
        let mark: MenuBarMark
        let triangle: Bool
        let spoken: String?
        /// Only for a picture with the triangle, which is not a template image.
        let dark: Bool
    }

    private static var drawn: [Key: NSImage] = [:]

    static func image(for icon: MenuBarIcon, dark: Bool) -> NSImage {
        let key = Key(mark: icon.mark, triangle: icon.showsTriangle, spoken: icon.spokenName,
                      dark: icon.showsTriangle && dark)
        if let image = drawn[key] { return image }
        let mark = key.mark, triangle = key.triangle
        // "Use this method to generate an image that is correct at any resolution."
        // (https://developer.apple.com/documentation/appkit/nsimage/init(size:flipped:drawinghandler:)). Flipped, so y
        // runs down from the top, as MenuBarMark counts it.
        let image = NSImage(size: NSSize(width: MenuBarMark.box, height: MenuBarMark.box), flipped: true) { _ in
            if triangle {
                draw(mark, ink: MarkPainter.isDark() ? .white : .black)
                MarkPainter.triangle(in: MenuBarIcon.triangleRect)
            } else {
                draw(mark, ink: .black)
            }
            return true
        }
        // "Images you mark as template images should consist of only black and clear colors."
        // (https://developer.apple.com/documentation/appkit/nsimage/istemplate)
        image.isTemplate = !triangle
        // The picture with the triangle picks the M's black or white each time it is drawn, so a cached drawing never
        // keeps an appearance the bar no longer has. Apple, NSImage cacheMode
        // (https://developer.apple.com/documentation/appkit/nsimage/cachemode-swift.property), `.never`: "Never cache;
        // always draw direct."
        if triangle { image.cacheMode = .never }
        // "This description is used automatically by interface elements that display images."
        // (https://developer.apple.com/documentation/appkit/nsimage/accessibilitydescription)
        image.accessibilityDescription = key.spoken
        drawn[key] = image
        return image
    }

    /// The cells in `ink`, at each cell's opacity; the badge a system symbol drawn plainly, so it keeps its cut-outs.
    nonisolated private static func draw(_ mark: MenuBarMark, ink: NSColor) {
        for (cell, look) in mark.cells {
            ink.withAlphaComponent(MenuBarMark.alpha(look)).set()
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
        // "Draws all or part of the image in the specified rectangle respecting the hints and the orientation of the
        // current coordinate system." (https://developer.apple.com/documentation/appkit/nsimage/draw(in:from:operation:fraction:respectflipped:hints:))
        symbol.draw(in: MenuBarMark.badgeFrame(natural: symbol.size), from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: nil)
    }
}
