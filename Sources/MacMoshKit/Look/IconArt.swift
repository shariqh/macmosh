// The app icon's art: the M's thirteen cells on a 5 by 5 grid, where each cell sits, and the icon's colours,
// light and dark. The frame: the system's own icon shape filled with a two-stop field, top left to bottom right,
// and one white M, alone, inside the centre 52 percent of the tile. The field is the icon document's own fill
// (App/AppIcon.icon/icon.json, which IconArtTests holds to `field`); the layer pictures carry the M only.
//
// scripts/draw-icon/main.swift compiles this file alone, together with itself, to draw the icon's
// layer pictures. So this file imports nothing and uses no other MacMoshKit type: the standard
// library only (IconArtTests checks that it has no import line). `MenuBarMark` and the Add a Mac page's tile read
// `mCells`; there is no other table of the M.

/// One cell of the 5 by 5 grid, counted from 0 at the top left.
public struct IconCell: Hashable, Sendable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }
}

public enum IconAppearance: Sendable, CaseIterable {
    case light, dark
}

/// A gradient stop: a location from 0 (where the gradient starts) to 1 (where it ends), and a colour as 0xRRGGBB
/// in sRGB.
public struct IconStop: Equatable, Sendable {
    public let location: Double
    public let rgb: UInt32

    public init(_ location: Double, _ rgb: UInt32) {
        self.location = location
        self.rgb = rgb
    }
}

public enum IconArt {
    public static let gridSize = 5

    /// The M: column 0 and column 4 in full, plus row 1 column 1, row 1 column 3 and row 2 column 2.
    /// Row by row, left to right.
    public static let mCells: [IconCell] = {
        var cells: [IconCell] = []
        for row in 0..<gridSize {
            for column in 0..<gridSize where litInRow(row, column) {
                cells.append(IconCell(row: row, column: column))
            }
        }
        return cells
    }()

    private static func litInRow(_ row: Int, _ column: Int) -> Bool {
        if column == 0 || column == gridSize - 1 { return true }
        return (row == 1 && (column == 1 || column == 3)) || (row == 2 && column == 2)
    }

    public static func isLit(_ cell: IconCell) -> Bool {
        mCells.contains(cell)
    }

    // The layer pictures, 1024 pixels square. The M's cells sit in the centre 52 percent of the side
    // (532 of 1024 pixels): 2 * 246 + 5 * 88 + 4 * 23 = 1024.
    public static let canvas = 1024
    public static let inset = 246
    public static let tile = 88
    public static let gap = 23
    public static let tileRadius = 20

    /// The cell's top-left corner, with y counted downward from the top.
    public static func tileOrigin(_ cell: IconCell) -> (x: Int, y: Int) {
        (inset + cell.column * (tile + gap), inset + cell.row * (tile + gap))
    }

    /// The field behind the M: two stops, from the top left corner of the tile (0) to its bottom right corner (1).
    /// The icon document fills the system's shape with it; App/AppIcon.icon/icon.json writes the same colours.
    public static func field(_ appearance: IconAppearance) -> [IconStop] {
        switch appearance {
        case .light: [IconStop(0, 0x8A70E8), IconStop(1, 0x5438B8)]
        case .dark: [IconStop(0, 0x2A2A2A), IconStop(1, 0x111111)]
        }
    }

    /// The M's one colour: white on the violet field, a light violet on the near-black one.
    public static func mColor(_ appearance: IconAppearance) -> UInt32 {
        switch appearance {
        case .light: 0xFFFFFF
        case .dark: 0xA994FF
        }
    }

    // At 16 pixels, cells would blur, so the M is solid: a rounded body 14 pixels square at (1, 1), filled with
    // the field, and the M's cells as 2 by 2 squares that fill 10 by 10 pixels at (3, 3), with no gaps.
    public static let small = 16
    public static let smallBodyOrigin = 1
    public static let smallBodySize = 14
    public static let smallBodyRadius = 3
    public static let smallMOrigin = 3
    public static let smallCell = 2

    /// The top-left pixel of a cell's 2 by 2 square, with y counted downward from the top.
    public static func smallCellOrigin(_ cell: IconCell) -> (x: Int, y: Int) {
        (smallMOrigin + cell.column * smallCell, smallMOrigin + cell.row * smallCell)
    }
}
