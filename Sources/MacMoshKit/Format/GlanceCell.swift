import Foundation

/// One cell of the glance panel on a Ready remote Mac's page (issue #135): a picture, a number and a one-word label.
/// `StatusFormat.glanceCells` builds them; the view draws what it is given and decides nothing.
public struct GlanceCell: Sendable, Equatable, Identifiable {
    /// What the cell shows. One cell per part, so the part is the cell's identity.
    public enum Part: String, Sendable {
        case load, memory, disk
    }

    public var part: Part
    /// The SF Symbol's name: "cpu", "memorychip", "internaldrive".
    public var symbol: String
    /// "2.3", "11/16 GB", "210 GB" or "<1 GB".
    public var number: String?
    /// One word: Load, Memory, Free.
    public var label: String
    /// The picture's colour, the faintest grey (ink-3).
    public var mark: LookToken
    /// What VoiceOver reads as the cell's value, after its label: "2.3 on 10 cores", "11 of 16 GB used", "210 GB".
    public var spoken: String

    public var id: Part { part }

    public init(part: Part, symbol: String, number: String?, label: String, mark: LookToken, spoken: String) {
        self.part = part
        self.symbol = symbol
        self.number = number
        self.label = label
        self.mark = mark
        self.spoken = spoken
    }
}
