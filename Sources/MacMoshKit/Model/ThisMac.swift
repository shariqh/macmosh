import Foundation

/// The Mac you sit at, for desks on it (issue #136). Its record is built in code and never saved: the
/// store leaves the reserved id out of `workhorses.json`, so an older app never sees it.
public enum ThisMac {
    /// `Workhorse.makeID` makes only a-z, 0-9 and "-", so no saved remote Mac can have this id, and
    /// `TabCommand` accepts its "@".
    public static let id = "@this-mac"
    public static let name = "This Mac"
    /// What every path that must never run on the Mac you sit at answers. No button leads there.
    public static let refusal = "MacMosh doesn't do that on This Mac."
}

/// Thrown by the flows that throw when they are asked to act on This Mac.
public enum ThisMacError: Error, Equatable, CustomStringConvertible {
    case notOnThisMac

    public var description: String { ThisMac.refusal }
}

extension Workhorse {
    /// This Mac's record. It has no address and no host key, and its mode is plain ssh so that no code that
    /// still reads the mode picks mosh or Tabs for it; nothing builds an ssh line from these fields.
    public static var thisMac: Workhorse {
        Workhorse(id: ThisMac.id, name: ThisMac.name, user: NSUserName(), mainAddress: "", hostKey: "", mode: .ssh)
    }

    public static func isThisMac(_ id: String) -> Bool { id == ThisMac.id }

    public var isThisMac: Bool { Self.isThisMac(id) }
}
