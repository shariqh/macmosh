import Foundation

/// The fixed lines the update code writes to the log (`MenuLog.write`). They hold versions and fixed words only,
/// never an address, a digest or a path, so the log can be shared.
public enum UpdateLog {
    public static func checkStarted(manual: Bool) -> String { "update: check (\(manual ? "manual" : "automatic"))" }

    public static func answered(_ offer: UpdateVersion?) -> String {
        offer.map { "update: answered, offer \($0)" } ?? "update: answered, no offer"
    }

    public static let checkFailed = "update: check failed"

    public static func cannotUpdateHere(_ why: Infeasible) -> String {
        "update: this copy can't update itself (\(why.rawValue))"
    }

    public static let downloadStarted = "update: download started"

    public static func downloadEnded(_ failure: UpdateFailure?) -> String {
        failure.map { "update: download failed (\($0.logWord))" } ?? "update: download ok"
    }

    public static let downloadCancelled = "update: download cancelled"

    public static func staged(_ failure: UpdateFailure?) -> String {
        failure.map { "update: staged failed (\($0.logWord))" } ?? "update: staged ok"
    }

    /// What Gatekeeper's check said, kept to one short line: `app`'s path becomes "MacMosh.app" (a folder path
    /// holds the person's name), line breaks become " | ", and the text is cut at 200 characters (design open point 2).
    /// spctl may name the app by another spelling of the same path, such as its `/private` form or where a link
    /// leads (unverified, #232), so on each line everything from the first "/" to the last "MacMosh.app" goes too.
    public static func gatekeeper(exit: Int32, output: String, app: String) -> String {
        var text = app.isEmpty ? output : output.replacingOccurrences(of: app, with: "MacMosh.app")
        text = text
            .split(whereSeparator: \.isNewline)
            .map { $0.replacing(#/\/.*MacMosh\.app/#.ignoresCase(), with: "MacMosh.app") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " | ")
        var short = String(text.prefix(200))
        while short.last == " " { short.removeLast() }
        return "update: gatekeeper exit \(exit): \(short)"
    }

    public static func installing(from: UpdateVersion, to: UpdateVersion) -> String { "update: installing \(from) to \(to)" }

    public static let swapped = "update: swapped"

    public static let stagedChanged = "update: the staged copy changed; not installing"
    public static let installedChanged = "update: the installed app is not the running one; not installing"
    public static let notRecorded = "update: the attempt could not be recorded; not installing"
    public static let swapFailed = "update: swap failed"
    public static let waiterFailed = "update: the waiter did not start; swapped back"
    public static let waiterFailedSwapBackFailed = "update: the waiter did not start and the swap back failed; quitting"

    public static func startedAsNew(_ v: UpdateVersion) -> String { "update: \(v) started" }

    public static let wayBack = "update: the new version did not start; swapping back"
    public static let installedRunning = "update: the installed app is running; quitting"
    public static let staleRecordCleared = "update: a record that matches no running copy was cleared"
    public static let wayBackWaiterFailed = "update: swapped back; the waiter did not start"
    public static let stateNotWritten = "update: the state file could not be written"

    public static func notInstalled(_ v: UpdateVersion) -> String { "update: \(v) was not installed" }

    public static func cleaned(_ count: Int) -> String { "update: cleaned \(count) folders" }
}
