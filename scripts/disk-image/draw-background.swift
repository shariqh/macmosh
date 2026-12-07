// draw-background: draws the disk image window's picture (issue #246; design sections 1 and 4.1). Run only by the layout
// job on a GitHub runner (scripts/ci/disk-image-layout.sh), never on a developer's Mac:
//
//   swift scripts/disk-image/draw-background.swift <out-folder>
//
// It writes:
//   <out-folder>/background.png      640 by 400 pixels
//   <out-folder>/background@2x.png   1280 by 800 pixels, the same drawing at twice the scale
// It draws in sRGB with no alpha channel and asks ImageIO for 72 dpi and 144 dpi. Those are what the program asks for:
// no source says what ImageIO writes. `tiffutil -cathidpicheck` "will generate warnings if the supplied images do not
// have the recommended size relationship" [S11], which says nothing of the dpi; the layout script passes only the one
// line tiffutil prints on success and stops on any other (scripts/ci/disk-image-layout.sh).
//
// What it draws, in points from the window's top left corner: the ground #EFEFF2; between the two icons, at the
// icons' height (y = 200), a short arrow of five dots in #9D90D1 (radius 4, centres x = 256, 276, 296, 316 and 336) and
// its head in #6D4FD6 (a triangle through (350,184), (350,216) and (388,200)). The icons' centres are the settings of
// scripts/disk-image/layout-settings.txt, app_position=160,200 and applications_position=480,200, and they are 128
// points wide, so the left icon ends at x = 224 and the right one starts at x = 416: the arrow, from x = 252 to
// x = 388, is 28 points clear of each, and the icons' names, under the icons from y = 264 down, are far below it.
// No words and no logo. If the settings' positions change, the numbers here change with them.
//
// It uses only Foundation, CoreGraphics and ImageIO: no package, no network. Exit 1 with one line on failure.
import CoreGraphics
import Foundation
import ImageIO

func fail(_ what: String) -> Never {
    FileHandle.standardError.write(Data("draw-background: FAILED: \(what)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: draw-background <out-folder>\n".utf8))
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
var isFolder: ObjCBool = false
guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
    fail("\(arguments[1]) is not a folder.")
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
}

let ground: UInt32 = 0xEFEFF2
let art: UInt32 = 0x9D90D1
let accent: UInt32 = 0x6D4FD6

let width = 640
let height = 400
let arrowY = 200.0
let dotCentres: [Double] = [256, 276, 296, 316, 336]
let dotRadius = 4.0
let head: [(Double, Double)] = [(350, 184), (350, 216), (388, 200)]

/// The drawing at `scale` pixels per point, saved as PNG at `name` with the dpi that says so.
func draw(scale: Int, name: String) {
    let pixelsWide = width * scale
    let pixelsHigh = height * scale
    guard let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fail("could not make a \(pixelsWide) by \(pixelsHigh) drawing.")
    }
    // Flipped once, so that y counts down from the top as Finder's positions do, then scaled to points.
    context.translateBy(x: 0, y: CGFloat(pixelsHigh))
    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))

    context.setFillColor(color(ground))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    context.setFillColor(color(art))
    for x in dotCentres {
        context.fillEllipse(in: CGRect(x: x - dotRadius, y: arrowY - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
    }

    context.setFillColor(color(accent))
    context.beginPath()
    context.move(to: CGPoint(x: head[0].0, y: head[0].1))
    context.addLine(to: CGPoint(x: head[1].0, y: head[1].1))
    context.addLine(to: CGPoint(x: head[2].0, y: head[2].1))
    context.closePath()
    context.fillPath()

    guard let image = context.makeImage() else { fail("could not make the picture \(name).") }
    let url = folder.appendingPathComponent(name)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fail("could not open \(url.path) for writing.")
    }
    let dpi = 72 * scale
    let properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { fail("could not write \(url.path).") }
}

draw(scale: 1, name: "background.png")
draw(scale: 2, name: "background@2x.png")
print("draw-background: wrote background.png (\(width) by \(height)) and background@2x.png (\(width * 2) by \(height * 2)) in \(arguments[1])")
