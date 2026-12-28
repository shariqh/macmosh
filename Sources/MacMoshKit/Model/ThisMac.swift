import Foundation

/// The Mac you sit at, listed like a remote Mac when desks on this Mac are on (#136). It is built in code and
/// never saved: the store drops its id on every read and write.
extension Workhorse {
    /// `makeID` can't make it, since it gives only a-z, 0-9 and "-"; the tab line accepts it as it stands.
    public static let thisMacID = "@this-mac"
    public static let thisMacName = "This Mac"

    /// The record for the Mac you sit at. It has no address and no pinned key, and its mode is `.ssh`, so no code
    /// that still reads the mode picks mosh or Tabs for it. Nothing builds an ssh line from these fields: each flow
    /// that could reach a remote Mac checks `isThisMac` first, then runs the script through `LocalInvocation` or does
    /// nothing remote (`ThisMac.refusal`, `ThisMacError.notOnThisMac`). `ThisMacSweepTests` checks it flow by flow.
    /// Its projects folder and last desk command come from `settings` (design 5 (e)), since the record is never saved.
    public static func thisMac(user: String = NSUserName(), settings: AppSettings = AppSettings()) -> Workhorse {
        Workhorse(id: thisMacID, name: thisMacName, user: user, mainAddress: "", hostKey: "", paired: false,
                  mode: .ssh, projectsFolder: settings.thisMacProjectsFolder,
                  lastDeskCommand: settings.thisMacLastDeskCommand)
    }

    public var isThisMac: Bool { id == Self.thisMacID }
}

public enum ThisMac {
    /// The one sentence every path that never runs on This Mac gives.
    public static let refusal = "MacMosh doesn't do that on This Mac."

    /// Said when a remote Mac would be given the name "This Mac", by `macmosh set`, the Settings page and
    /// `macmosh add` (design 5 (b)). A proposal that waits for the maintainer's approval (plan, Open point 3).
    public static let reservedNameRefusal = "\"This Mac\" is the name of the Mac you sit at. Choose another name."

    /// The name of the Mac you sit at, without regard to case or the spaces around it.
    public static func isReservedName(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(Workhorse.thisMacName) == .orderedSame
    }
}

public enum ThisMacError: Error, Equatable {
    /// A flow that only a remote Mac has was asked to run on This Mac.
    case notOnThisMac
    /// A remote Mac was to be given the name "This Mac".
    case reservedName
}
