import Foundation

/// The saved list of remote Macs, plus This Mac when asked (#136). This Mac is never listed when `Paths.hostHome` is
/// nil, as under `MACMOSH_SUPPORT_DIR`; whether that folder exists on disk is not looked at here.
public enum WorkhorseList {
    /// The saved list, then This Mac last when `includeThisMac` and `paths.hostHome` is not nil.
    public static func load(_ store: WorkhorseStore, includeThisMac: Bool) throws -> [Workhorse] {
        let saved = try store.load()
        guard includes(store, includeThisMac) else { return saved }
        return saved + [thisMac(store)]
    }

    /// `@this-mac` first (when included), then `store.find`, then the name "This Mac" (when included), so a saved
    /// remote Mac already called "This Mac" is still found by its name. The id needs no read of the saved list,
    /// so it still works when that list is damaged. Any store error but `.notFound` is thrown as it is.
    public static func find(_ store: WorkhorseStore, includeThisMac: Bool, _ idOrName: String) throws -> Workhorse {
        let included = includes(store, includeThisMac)
        if included, idOrName == Workhorse.thisMacID { return thisMac(store) }
        do {
            return try store.find(idOrName)
        } catch StoreError.notFound(let name) {
            if included, idOrName.caseInsensitiveCompare(Workhorse.thisMacName) == .orderedSame {
                return thisMac(store)
            }
            throw StoreError.notFound(name)
        }
    }

    private static func includes(_ store: WorkhorseStore, _ includeThisMac: Bool) -> Bool {
        includeThisMac && store.paths.hostHome != nil
    }

    /// A settings file that can't be read gives the record without its settings, never an error.
    private static func thisMac(_ store: WorkhorseStore) -> Workhorse {
        .thisMac(settings: (try? store.loadSettings()) ?? AppSettings())
    }
}
