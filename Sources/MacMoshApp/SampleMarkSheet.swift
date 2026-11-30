#if DEBUG
import AppKit
import MacMoshKit

/// CI only, debug builds only (look step 7 after the owner's look, issue 200): with MACMOSH_SAMPLE_MARKS naming a
/// folder, a sample run writes the menu-bar picture with the triangle and the menu's two coloured marks, drawn by the
/// app's own code, at 1 and 2 pixels a point, on a light and on a dark ground: `marks-<1x|2x>-<light|dark>.png`,
/// 72 by 24 points, the picture with the triangle at x 4, the menu's triangle at x 28 and the dot at x 52, each 16
/// points from y 4. The runners' screens are 1 pixel a point, so this is how a 2x screen is seen. The grounds are
/// near the menu bar's and the menu's greys, not read from macOS.
@MainActor enum SampleMarkSheet {
    static let variable = "MACMOSH_SAMPLE_MARKS"

    static func writeIfAsked() {
        guard let folder = ProcessInfo.processInfo.environment[variable], !folder.isEmpty else { return }
        let into = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        for dark in [false, true] {
            for scale in [1, 2] {
                write(dark: dark, scale: scale,
                      to: into.appendingPathComponent("marks-\(scale)x-\(dark ? "dark" : "light").png"))
            }
        }
    }

    private static func write(dark: Bool, scale: Int, to url: URL) {
        let size = NSSize(width: 72, height: 24)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 72 * scale, pixelsHigh: 24 * scale,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        // Apple, performAsCurrentDrawingAppearance(_:) (macOS 11.0,
        // https://developer.apple.com/documentation/appkit/nsappearance/performascurrentdrawingappearance(_:)):
        // "Sets the appearance to be the active drawing appearance and perform the specified block."
        appearance.performAsCurrentDrawingAppearance {
            MarkPainter.color(LookRGB(dark ? 0x2B2B2B : 0xF0F0F0)).setFill()
            NSRect(origin: .zero, size: size).fill()
            let icon = MenuBarIcon(symbol: "lock.circle", attention: 1)
            MenuBarMarkImage.image(for: icon, dark: dark).draw(in: NSRect(x: 4, y: 4, width: 16, height: 16))
            MenuMarkImage.image(for: .attention, dark: dark).draw(in: NSRect(x: 28, y: 4, width: 16, height: 16))
            MenuMarkImage.image(for: .openInTab, dark: dark).draw(in: NSRect(x: 52, y: 4, width: 16, height: 16))
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
