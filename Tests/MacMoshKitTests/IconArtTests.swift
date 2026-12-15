import Foundation
import Testing
@testable import MacMoshKit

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
    @Test func theTilesSitOnTheGrid() {
        #expect(IconArt.canvas == 1024 && IconArt.tile == 140 && IconArt.gap == 30 && IconArt.tileRadius == 32)
        #expect(2 * IconArt.inset + 5 * IconArt.tile + 4 * IconArt.gap == IconArt.canvas)
        for (r, c, x, y) in [(0, 0, 102, 102), (1, 3, 612, 272), (4, 4, 782, 782)] {
            let o = IconArt.tileOrigin(IconCell(row: r, column: c))
            #expect(o.x == x && o.y == y, "\(r),\(c)") }
        #expect(IconArt.litTop == IconArt.inset && IconArt.litBottom == IconArt.canvas - IconArt.inset && IconArt.litBottom == 922) }
    /// The design's colours (8.1, Borealis since 1 December 2026); lit runs over the whole grid, so each row of the M is a slice of one gradient.
    @Test func theColoursAreTheDesigns() {
        #expect(IconArt.ground(.light) == [IconStop(0, 0xFAF9FD), IconStop(1, 0xE7E5EF)])
        #expect(IconArt.lit(.light) == [IconStop(0, 0x9A84F2), IconStop(1, 0x5B3EC6)])
        #expect(IconArt.unlit(.light) == [IconStop(0, 0xFFFFFF), IconStop(1, 0xEFEDF6)])
        #expect(IconArt.ground(.dark) == [IconStop(0, 0x28272E), IconStop(1, 0x1A191F)])
        #expect(IconArt.unlit(.dark) == [IconStop(0, 0x37363F), IconStop(1, 0x2B2A32)]) }
    /// Design 8.1 gives the dark colours in order, the aurora from green down to violet. They sit where the picture
    /// the owner chose put the old ones: #86F3C4 at the top of the grid, then #55D6C2, #7A8DF7 and #8B5CF6 at the
    /// centres of rows 0, 2 and 4, so rows 1 and 3 fall half way between. Spaced evenly instead, every row of the built dark M came out about one row yellower.
    @Test func theDarkColoursSitWhereThePictureHasThem() {
        #expect(IconArt.rowCentre(0) == 70.0 / 820 && IconArt.rowCentre(2) == 0.5 && IconArt.rowCentre(4) == 750.0 / 820)
        #expect(IconArt.lit(.dark) == [
            IconStop(0, 0x86F3C4), IconStop(IconArt.rowCentre(0), 0x55D6C2), IconStop(IconArt.rowCentre(2), 0x7A8DF7),
            IconStop(IconArt.rowCentre(4), 0x8B5CF6), IconStop(1, 0x8B5CF6)]) }
    /// At 16 pixels a solid M with no gaps, on whole pixels: light #6B4DD5 on #F1F0F6; dark lit cells on #222127.
    @Test func theSmallMIsSolid() {
        #expect(IconArt.small == 16 && IconArt.smallCell == 2 && IconArt.smallMOrigin == 3)
        #expect(IconArt.smallBodyOrigin == 1 && IconArt.smallBodySize == 14 && IconArt.smallBodyRadius == 3)
        #expect(IconArt.smallMOrigin + 5 * IconArt.smallCell <= IconArt.smallBodyOrigin + IconArt.smallBodySize - 2)
        for (r, c, x, y) in [(0, 0, 3, 3), (1, 3, 9, 5), (4, 4, 11, 11)] {
            let o = IconArt.smallCellOrigin(IconCell(row: r, column: c))
            #expect(o.x == x && o.y == y, "\(r),\(c)") }
        #expect(IconArt.smallGround(.light) == 0xF1F0F6 && IconArt.smallM(.light) == [IconStop(0, 0x6B4DD5), IconStop(1, 0x6B4DD5)])
        #expect(IconArt.smallGround(.dark) == 0x222127 && IconArt.smallM(.dark) == IconArt.lit(.dark)) }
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
