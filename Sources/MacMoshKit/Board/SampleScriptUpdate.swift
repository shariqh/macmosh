// Debug builds only, like `SampleMenu`, `SampleWindow` and `SampleForms`. A release build has none of this, and
// `scripts/build-app.sh` checks that the release app does not even contain the sample variable's name.
#if DEBUG
import Foundation

/// The `window-script-update` sample (issue #253): two remote Macs, both Ready at every check. Attic's script is the
/// app's own version; Spare's is 0.13.1, so the first check orders a copy to Spare, which the stand-in copier fails at
/// once. From the round after it the menu, Spare's page and Settings > About show the failure, for CI's pictures.
/// The stand-in sends nothing anywhere: it starts no process, makes no ssh call and writes no file. It writes one fixed
/// log line per copy, with no remote Mac's name, id or address in it, and answers exit 1. Every name in here is made up.
public enum SampleScriptUpdate {
    static let remoteMacs = [SampleSettings.attic, SampleSettings.spare]
    /// Attic's desks, from a script of the app's own version.
    static let current = SampleDesks(version: HostScript.version)
    /// Spare's desks, from an older script.
    static let older = SampleDesks(version: "0.13.1")
    /// The stand-in copier's log line, the same for every remote Mac.
    static let copyLine = "sample script copy"

    /// The real refresher, with checks that find Attic and Spare Ready with their own script versions, and a copier
    /// that fails every copy. `appScriptVersion` is the default, the app's own.
    @MainActor static func refresher() -> MenuRefresher {
        MenuRefresher(
            load: { remoteMacs },
            gather: { list in list.map { .checked(SampleForms.result($0, desks: $0.id == "spare" ? older : current)) } },
            save: { _ in },
            copyScript: { _, _ in
                MenuLog.write(copyLine)
                return .failed(exitCode: 1)
            })
    }
}
#endif
