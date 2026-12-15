import Foundation

/// The saved remote Macs, plus This Mac when desks on the Mac you sit at are on (issue #136). This Mac is
/// never included when `paths.hostHome` is nil, which is how `MACMOSH_SUPPORT_DIR` keeps a trial of the
/// command away from the real script and socket.
public enum WorkhorseList {
    /// The saved list in its order, then This Mac last.
    public static func load(_ store: WorkhorseStore, includeThisMac: Bool) throws -> [Workhorse] {
        let saved = try store.load()
        return shows(store, includeThisMac) ? saved + [.thisMac] : saved
    }

    /// This Mac's reserved id first, then the store's own look-up, then the name "This Mac". So a remote Mac
    /// saved under that name is still found by it.
    public static func find(_ store: WorkhorseStore, includeThisMac: Bool, _ idOrName: String) throws -> Workhorse {
        let shown = shows(store, includeThisMac)
        if shown, Workhorse.isThisMac(idOrName) { return .thisMac }
        do {
            return try store.find(idOrName)
        } catch StoreError.notFound where shown && idOrName.caseInsensitiveCompare(ThisMac.name) == .orderedSame {
            return .thisMac
        }
    }

    private static func shows(_ store: WorkhorseStore, _ includeThisMac: Bool) -> Bool {
        includeThisMac && store.paths.hostHome != nil
    }
}
