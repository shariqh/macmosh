import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import MacMoshKit

/// A colour written as "extended-srgb:r,g,b,a", channels 0 to 1, as 0xRRGGBB.
private func rgb(_ written: String) -> UInt32 {
    let parts = written.split(separator: ":").last?.split(separator: ",").compactMap { Double($0) } ?? []
    guard parts.count == 4, written.hasPrefix("extended-srgb:") else { return 0xFFFF_FFFF }
    return parts.prefix(3).reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
}

/// A repository picture's pixels, `side` square, as sRGB bytes with alpha not premultiplied, the top row first.
private func rgba(_ relativePath: String, side: Int) throws -> [UInt8] {
    let url = repoRoot().appendingPathComponent(relativePath)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "cannot read \(relativePath)")
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    try #require(image.width == side && image.height == side)
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return true
    }
    try #require(drawn)
    // Opaque and fully clear pixels need no unpremultiplying, and those are the only ones read.
    return pixels
}

@Suite struct IconArtTests {
    /// Design 8.1: column 0 and column 4 in full, plus row 1 column 1, row 1 column 3 and row 2 column 2.
    @Test func theMIsThirteenCells() {
        var m = Set((0..<5).flatMap { [IconCell(row: $0, column: 0), IconCell(row: $0, column: 4)] })
        m.formUnion([IconCell(row: 1, column: 1), IconCell(row: 1, column: 3), IconCell(row: 2, column: 2)])
        #expect(IconArt.mCells.count == 13 && Set(IconArt.mCells) == m && IconArt.gridSize == 5)
        #expect(IconArt.mCells == IconArt.mCells.sorted { ($0.row, $0.column) < ($1.row, $1.column) })
        for r in 0..<5 { for c in 0..<5 {
            #expect(IconArt.isLit(IconCell(row: r, column: c)) == m.contains(IconCell(row: r, column: c)), "\(r),\(c)") } }
        for cell in IconArt.mCells { #expect(m.contains(IconCell(row: cell.row, column: 4 - cell.column))) } }
    /// The M fits the centre 52 percent of the 1024-pixel canvas: 2 * 246 + 5 * 88 + 4 * 23 = 1024, and 532 of 1024 is 52 percent.
    @Test func theTilesSitOnTheGrid() {
        #expect(IconArt.canvas == 1024 && IconArt.inset == 246 && IconArt.tile == 88 && IconArt.gap == 23 && IconArt.tileRadius == 20)
        #expect(2 * IconArt.inset + 5 * IconArt.tile + 4 * IconArt.gap == IconArt.canvas)
        #expect(Double(IconArt.canvas - 2 * IconArt.inset) <= 0.52 * Double(IconArt.canvas))
        for (r, c, x, y) in [(0, 0, 246, 246), (1, 3, 579, 357), (4, 4, 690, 690)] {
            let o = IconArt.tileOrigin(IconCell(row: r, column: c))
            #expect(o.x == x && o.y == y, "\(r),\(c)") } }
    /// The suite's frame: a two-stop field, top left to bottom right, and one M in one colour.
    @Test func theColoursAreTheFrames() {
        #expect(IconArt.field(.light) == [IconStop(0, 0x8A70E8), IconStop(1, 0x5438B8)])
        #expect(IconArt.field(.dark) == [IconStop(0, 0x2A2A2A), IconStop(1, 0x111111)])
        #expect(IconArt.mColor(.light) == 0xFFFFFF && IconArt.mColor(.dark) == 0xA994FF) }
    /// The icon document fills the system's shape with IconArt's field: a linear gradient of the same two colours in
    /// each appearance, oriented from the top left (0, 0) to the bottom right (1, 1).
    @Test func theIconDocumentsFillIsTheField() throws {
        let url = repoRoot().appendingPathComponent("App/AppIcon.icon/icon.json")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let fills = try #require(json["fill-specializations"] as? [[String: Any]])
        #expect(json["fill"] == nil && fills.count == 2)
        for (appearance, name) in [(IconAppearance.light, nil), (.dark, "dark" as String?)] {
            let fill = try #require(fills.first { $0["appearance"] as? String == name }?["value"] as? [String: Any], "\(appearance)")
            let colours = try #require(fill["linear-gradient"] as? [String], "\(appearance)")
            #expect(colours.map(rgb) == IconArt.field(appearance).map(\.rgb), "\(appearance)")
            #expect(IconArt.field(appearance).map(\.location) == [0, 1])
            let orientation = try #require(fill["orientation"] as? [String: [String: Double]], "\(appearance)")
            #expect(orientation["start"] == ["x": 0, "y": 0] && orientation["stop"] == ["x": 1, "y": 1], "\(appearance)") } }
    /// The layers are the M alone: its colour at a cell's middle, nothing at the corners or in an unlit cell.
    @Test func theLayersAreTheMAlone() throws {
        for (appearance, name) in [(IconAppearance.light, "m-light"), (.dark, "m-dark")] {
            let pixels = try rgba("App/AppIcon.icon/Assets/\(name).png", side: IconArt.canvas)
            func at(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels[(y * IconArt.canvas + x) * 4..<(y * IconArt.canvas + x) * 4 + 4]) }
            let mid = IconArt.tile / 2
            let colour = IconArt.mColor(appearance)
            let want = [UInt8(colour >> 16 & 0xFF), UInt8(colour >> 8 & 0xFF), UInt8(colour & 0xFF), 255]
            for cell in IconArt.mCells {
                let o = IconArt.tileOrigin(cell)
                #expect(at(o.x + mid, o.y + mid) == want, "\(name) \(cell)") }
            let unlit = IconArt.tileOrigin(IconCell(row: 0, column: 2))
            for (x, y) in [(0, 0), (IconArt.canvas - 1, IconArt.canvas - 1), (unlit.x + mid, unlit.y + mid)] {
                #expect(at(x, y)[3] == 0, "\(name) \(x),\(y)") } } }
    /// At 16 pixels a solid M with no gaps, on whole pixels, on a rounded body in the field.
    @Test func theSmallMIsSolid() throws {
        #expect(IconArt.small == 16 && IconArt.smallCell == 2 && IconArt.smallMOrigin == 3)
        #expect(IconArt.smallBodyOrigin == 1 && IconArt.smallBodySize == 14 && IconArt.smallBodyRadius == 3)
        #expect(IconArt.smallMOrigin + 5 * IconArt.smallCell <= IconArt.smallBodyOrigin + IconArt.smallBodySize - 2)
        for (r, c, x, y) in [(0, 0, 3, 3), (1, 3, 9, 5), (4, 4, 11, 11)] {
            let o = IconArt.smallCellOrigin(IconCell(row: r, column: c))
            #expect(o.x == x && o.y == y, "\(r),\(c)") }
        // App/AppIcon-16.png, the light one: every pixel of the M white, the body's corners clear.
        let pixels = try rgba("App/AppIcon-16.png", side: IconArt.small)
        for cell in IconArt.mCells {
            let o = IconArt.smallCellOrigin(cell)
            for (x, y) in [(o.x, o.y), (o.x + 1, o.y + 1)] {
                #expect(Array(pixels[(y * 16 + x) * 4..<(y * 16 + x) * 4 + 4]) == [255, 255, 255, 255], "\(cell)") } }
        #expect(pixels[3] == 0) }
    /// scripts/draw-icon/main.swift is compiled with this one file, so it may use nothing else (Review Focus 3).
    @Test func theTableNeedsNothingButTheStandardLibrary() throws {
        let source = try String(contentsOf: repoRoot().appendingPathComponent("Sources/MacMoshKit/Look/IconArt.swift"), encoding: .utf8)
        #expect(!source.split(separator: "\n").contains { $0.hasPrefix("import ") }) }
    /// Issue 183: the M's cells are written once, here; the Add a Mac tile and the menu-bar mark read them.
    @Test func theMIsWrittenOnce() throws {
        let sources = repoRoot().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in files where url.pathExtension == "swift" && url.lastPathComponent != "IconArt.swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("LetterM") && !text.contains("(column == 1 || column == 3)"), "\(url.lastPathComponent)") }
        #expect(MenuBarMark.of(symbol: "checkmark.circle").drawn == Set(IconArt.mCells)) }
}
