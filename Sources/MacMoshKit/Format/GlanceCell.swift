import Foundation

/// One cell of the glance panel on a Ready remote Mac's page (issues #135 and #91): a picture, a number and a one-word
/// label; heat has a picture and a label only.
/// `StatusFormat.glanceCells` builds them; the view draws what it is given and decides nothing.
public struct GlanceCell: Sendable, Equatable, Identifiable {
    /// What the cell shows. One cell per part, so the part is the cell's identity.
    public enum Part: String, Sendable {
        case load, memory, disk, heat
    }

    public var part: Part
    /// The SF Symbol's name: "cpu", "memorychip", "internaldrive", or heat's thermometer (`HeatLevel.symbol`).
    public var symbol: String
    /// "2.3", "11/16 GB", "210 GB" or "<1 GB"; nil for heat, which is a picture only.
    public var number: String?
    /// One word: Load, Memory, Free, Heat.
    public var label: String
    /// The picture's colour: the faintest grey (ink-3), or heat's amber or red (`HeatLevel.mark`).
    public var mark: LookToken
    /// What VoiceOver reads as the cell's value, after its label: "2.3 on 10 cores", "11 of 16 GB used", "210 GB",
    /// "nominal".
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

/// The heat cell's level (issue #91): the names the SDK header libkern/OSThermalNotification.h gives the macOS thermal
/// pressure levels, lower-cased, which VoiceOver reads; `unknown` for a value outside them.
public enum HeatLevel: String, Sendable, CaseIterable {
    case nominal, moderate, heavy, trapping, sleeping, unknown

    /// The thermometer fills higher as the level rises, so every colour step is also a different picture; an unknown
    /// level is the slashed one.
    public var symbol: String {
        switch self {
        case .nominal: return "thermometer.low"
        case .moderate: return "thermometer.medium"
        case .heavy, .trapping, .sleeping: return "thermometer.high"
        case .unknown: return "thermometer.medium.slash"
        }
    }

    /// Amber at Moderate, red at Heavy and above, the faintest grey at Nominal and for an unknown level.
    public var mark: LookToken {
        switch self {
        case .nominal, .unknown: return .ink3
        case .moderate: return .amber
        case .heavy, .trapping, .sleeping: return .red
        }
    }
}
