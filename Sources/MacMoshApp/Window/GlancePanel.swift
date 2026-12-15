import MacMoshKit
import SwiftUI

/// The glance panel on a Ready remote Mac's page (issues #135 and #91), under the summary: one cell per part, each a
/// picture and its number on one line with a one-word label under them, on the details panel's look (`lookPanel`).
/// The cells are spaced evenly across the panel; when the page is too narrow for one row of them (a larger text size
/// or the smallest window), they go in rows of two. Apple, ViewThatFits (macOS 13.0,
/// https://developer.apple.com/documentation/swiftui/viewthatfits): "A view that adapts to the available space by
/// providing the first child view that fits."
///
/// The cells come whole from `StatusFormat.glanceCells`; this draws them and decides nothing. Numbers are ink and
/// labels the faintest grey, the pairs "a fact's value" and "a fact's label" on surface-2; pictures take the cell's
/// mark, which is amber or red only for heat. Heat's cell has no number and changes only its picture, so the panel
/// keeps its size.
struct GlancePanel: View {
    let cells: [GlanceCell]

    /// Between cells, as between the details' fact labels and values; between the two rows, as between the details'
    /// parts.
    private static let cellGap: CGFloat = 14
    private static let rowGap: CGFloat = 10

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Self.cellGap) {
                ForEach(cells) { GlanceCellView(cell: $0) }
            }
            Grid(alignment: .topLeading, horizontalSpacing: Self.cellGap, verticalSpacing: Self.rowGap) {
                ForEach(Array(stride(from: 0, to: cells.count, by: 2)), id: \.self) { i in
                    GridRow {
                        ForEach(cells[i..<min(i + 2, cells.count)]) { GlanceCellView(cell: $0) }
                    }
                }
            }
        }
        .padding(LookSize.panelPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookPanel()
        // One group whose cells are its children, so VoiceOver and the picture run find each one. Apple,
        // accessibilityElement(children:) (macOS 10.15,
        // https://developer.apple.com/documentation/swiftui/view/accessibilityelement(children:)): `contain`, "Any
        // child accessibility elements become children of the new accessibility element."
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(WindowMarks.glance)
    }
}

/// One cell: the picture and the number, 6 points apart as the result's mark and its words, the label 2 points under
/// them as a window line under the one above. The number is semibold body text with fixed-width digits, so a changing
/// value does not shift the cells. Apple, monospacedDigit() (macOS 12.0,
/// https://developer.apple.com/documentation/swiftui/view/monospaceddigit()): "Modifies the fonts of all child views to
/// use fixed-width digits, if possible, while leaving other characters proportionally spaced."
///
/// VoiceOver reads one element, its label and then its spoken value ("Load, 2.3 on 10 cores"); the picture and the
/// words inside are not read as pieces. Apple, accessibilityLabel(_:) and accessibilityValue(_:)
/// (https://developer.apple.com/documentation/swiftui/view-accessibility): "Adds a label to the view that describes its
/// contents." and "Adds a textual description of the value that the view contains."
private struct GlanceCellView: View {
    let cell: GlanceCell

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 6) {
                // The picture over a hidden semibold digit of the number's size, so the first line is a text line
                // high in every cell, the heat cell's with no number too, and the four labels share one line. Apple,
                // Image(systemName:) (macOS 11.0,
                // https://developer.apple.com/documentation/swiftui/image/init(systemname:)): "Creates a system symbol
                // image."
                ZStack(alignment: .leading) {
                    Text(verbatim: "0")
                        .fontWeight(.semibold)
                        .hidden()
                    Image(systemName: cell.symbol)
                        .foregroundStyle(LookColor.mark(cell.mark))
                }
                if let number = cell.number {
                    Text(verbatim: number)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(LookColor.text(.primary, on: .surface2))
                        .lineLimit(1)
                }
            }
            .font(.system(size: LookSize.bodyFont))
            Text(verbatim: cell.label)
                .font(.system(size: LookSize.tagFont))
                .foregroundStyle(LookColor.text(.tertiary, on: .surface2))
                .lineLimit(1)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: cell.label))
        .accessibilityValue(Text(verbatim: cell.spoken))
    }
}
