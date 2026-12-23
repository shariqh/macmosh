import Foundation
@testable import MacMoshKit

/// GitHub's latest-release answer as the update suites write it (design 4.1). A suite that conforms gets
/// `answer()`, `zip()` and `sum()`, and the addresses of release 1.1.0 as `Self.base` and `Self.page`.
protocol FeedSamples {}

extension FeedSamples {
    static var base: String { "https://github.com/shariqh/macmosh/releases/download/v1.1.0/" }
    static var page: String { "https://github.com/shariqh/macmosh/releases/tag/v1.1.0" }
    static var digest: String { "sha256:" + String(repeating: "ab", count: 32) }

    /// An asset as GitHub writes it; `digest: nil` leaves the key out, `NSNull()` writes null.
    func zip(name: String = "MacMosh-1.1.0.zip", size: Any = 12_345_678,
             url: String = Self.base + "MacMosh-1.1.0.zip", digest: Any? = Self.digest) -> [String: Any] {
        var asset: [String: Any] = ["name": name, "size": size, "browser_download_url": url]
        if let digest { asset["digest"] = digest }
        return asset
    }

    func sum(url: String = Self.base + "MacMosh-1.1.0.zip.sha256") -> [String: Any] {
        ["name": "MacMosh-1.1.0.zip.sha256", "size": 100, "browser_download_url": url, "digest": NSNull()]
    }

    func answer(tag: Any = "v1.1.0", draft: Any = false, prerelease: Any = false, html: Any? = Self.page,
                assets: [[String: Any]]? = nil) -> Data {
        var root: [String: Any] = ["tag_name": tag, "draft": draft, "prerelease": prerelease,
                                   "assets": assets ?? [zip()]]
        if let html { root["html_url"] = html }
        return try! JSONSerialization.data(withJSONObject: root)
    }
}

/// A stand-in `SignatureChecker` (design section 5, rules 2 and 3) that answers `developerID` for the running app and
/// `accepts` for every staged app, and records what it was asked and the name of the thread each staged app was asked
/// on. `probe`, when given, is called with each staged app at the moment it is asked, so a test can look at the disk
/// then.
final class StubSignature: SignatureChecker, @unchecked Sendable {
    private let accepts: Bool
    private let developerID: Bool
    private let probe: (@Sendable (URL) -> Void)?
    private let lock = NSLock()
    private var apps: [URL] = []
    private var threadNames: [String?] = []
    private var runningCount = 0

    init(accepts: Bool = true, developerID: Bool = true, probe: (@Sendable (URL) -> Void)? = nil) {
        self.accepts = accepts
        self.developerID = developerID
        self.probe = probe
    }

    /// The apps `satisfiesRunningApp` was asked about, oldest first.
    var asked: [URL] { lock.withLock { apps } }
    /// The names of the threads the staged apps were asked about on, in the same order.
    var askedOn: [String?] { lock.withLock { threadNames } }
    /// How many times `runningIsDeveloperID` was asked.
    var runningAsked: Int { lock.withLock { runningCount } }

    func runningIsDeveloperID() -> Bool {
        lock.withLock { runningCount += 1 }
        return developerID
    }

    func satisfiesRunningApp(_ app: URL) -> Bool {
        let name = Thread.current.name
        lock.withLock { apps.append(app); threadNames.append(name) }
        probe?(app)
        return accepts
    }
}

/// A stand-in `GatekeeperChecker` (design section 5, rule 4) that records the apps it was asked about. Its answer
/// names the app's path, as `spctl` does, so a test can see the log hide it; a refusal exits 3, `spctl`'s denial.
/// `probe`, when given, is called with each app at the moment it is asked.
final class StubGatekeeper: GatekeeperChecker, @unchecked Sendable {
    private let accepts: Bool
    private let probe: (@Sendable (URL) -> Void)?
    private let lock = NSLock()
    private var apps: [URL] = []

    init(accepts: Bool = true, probe: (@Sendable (URL) -> Void)? = nil) {
        self.accepts = accepts
        self.probe = probe
    }

    /// The apps `assess` was asked about, oldest first.
    var asked: [URL] { lock.withLock { apps } }

    func assess(_ app: URL) async -> GatekeeperAnswer {
        lock.withLock { apps.append(app) }
        probe?(app)
        return accepts
            ? GatekeeperAnswer(accepted: true, exitCode: 0, output: "\(app.path): accepted\n")
            : GatekeeperAnswer(accepted: false, exitCode: 3, output: "\(app.path): rejected\n")
    }
}

/// A `BundleRenamer` (design 4.4 step 3) that passes the swap to `wrapping`, or throws the given failure instead
/// when one is set, without renaming anything, from call number `failingFrom` on (the first call by default). It
/// counts the swaps it was asked for.
final class FailingRenamer: BundleRenamer, @unchecked Sendable {
    private let wrapped: BundleRenamer
    private let swapFailure: RenameFailure?
    private let failingFrom: Int
    private let lock = NSLock()
    private var swaps = 0

    init(wrapping wrapped: BundleRenamer, swap: RenameFailure?, failingFrom: Int = 1) {
        self.wrapped = wrapped
        self.swapFailure = swap
        self.failingFrom = failingFrom
    }

    /// How many times `swap` was asked for, a failed one included.
    var swapCount: Int { lock.withLock { swaps } }

    func swap(_ a: URL, _ b: URL) throws {
        let call = lock.withLock { swaps += 1; return swaps }
        if let swapFailure, call >= failingFrom { throw swapFailure }
        try wrapped.swap(a, b)
    }
}

/// A `WaiterLauncher` (design 4.4 step 6) that starts nothing: it records each script and its arguments, and throws
/// instead when `fails`, having recorded the call.
final class RecordingLauncher: WaiterLauncher, @unchecked Sendable {
    struct Failure: Error {}

    struct Launch: Equatable {
        var script: String
        var arguments: [String]
    }

    private let fails: Bool
    private let lock = NSLock()
    private var recorded: [Launch] = []

    init(fails: Bool = false) {
        self.fails = fails
    }

    /// The launches asked for, oldest first, a failed one included.
    var launches: [Launch] { lock.withLock { recorded } }

    func launch(_ script: String, arguments: [String]) throws {
        lock.withLock { recorded.append(Launch(script: script, arguments: arguments)) }
        if fails { throw Failure() }
    }
}

// MARK: The controller's stand-ins (design 7)

/// A stand-in `UpdateChecking` that answers from a queue, the last outcome repeating (`.answered(nil)` when none is
/// given), and records each `(running, highestVerified)` it was asked with. With a `gate`, call number `gatedCall`
/// holds on it, recorded, until the test opens it.
final class FakeChecker: UpdateChecking, @unchecked Sendable {
    struct Call: Equatable {
        var running: UpdateVersion
        var highestVerified: UpdateVersion?
    }

    private let gate: Gate?
    private let gatedCall: Int
    private let lock = NSLock()
    private var outcomes: [UpdateCheckOutcome]
    private var recorded: [Call] = []

    init(_ outcomes: [UpdateCheckOutcome] = [], gate: Gate? = nil, gatedCall: Int = 1) {
        self.outcomes = outcomes
        self.gate = gate
        self.gatedCall = gatedCall
    }

    /// The checks asked for, oldest first.
    var calls: [Call] { lock.withLock { recorded } }

    func check(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome {
        let call = lock.withLock {
            recorded.append(Call(running: running, highestVerified: highestVerified))
            return recorded.count
        }
        if let gate, call == gatedCall { await gate.hold() }
        return lock.withLock { outcomes.count > 1 ? outcomes.removeFirst() : outcomes.first ?? .answered(nil) }
    }
}

/// A stand-in `UpdateDownloading` that sends `progress` values in order, then returns `result` (the same on every
/// call). With a `gate`, the first call holds on it after its progress, then throws `CancellationError` when its task
/// was cancelled meanwhile, as the real downloader does. It counts its calls.
final class FakeDownloader: UpdateDownloading, @unchecked Sendable {
    private let fractions: [Double]
    private let result: Result<URL, UpdateFailure>
    private let gate: Gate?
    private let lock = NSLock()
    private var count = 0

    init(progress: [Double] = [], result: Result<URL, UpdateFailure>, gate: Gate? = nil) {
        self.fractions = progress
        self.result = result
        self.gate = gate
    }

    var calls: Int { lock.withLock { count } }

    func download(_ offer: UpdateOffer, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let first = lock.withLock { count += 1; return count == 1 }
        fractions.forEach(progress)
        if first, let gate { await gate.hold() }
        try Task.checkCancellation()
        return try result.get()
    }
}

/// A stand-in `UpdateStaging` that returns `result` on every call and records the zips it was given. With a `gate`,
/// the first call holds on it and then returns `result` whether or not its task was cancelled (a stager whose last
/// step has run, or whose `ditto` was stopped, answers so). It records the staged copies it was asked to discard, and
/// the name of the thread each discard ran on.
final class FakeStager: UpdateStaging, @unchecked Sendable {
    private let result: Result<StagedUpdate, UpdateFailure>
    private let gate: Gate?
    private let lock = NSLock()
    private var recorded: [URL] = []
    private var discards: [StagedUpdate] = []
    private var discardThreadNames: [String?] = []

    init(_ result: Result<StagedUpdate, UpdateFailure>, gate: Gate? = nil) {
        self.result = result
        self.gate = gate
    }

    /// The zips `stage` was given, oldest first.
    var zips: [URL] { lock.withLock { recorded } }
    /// The staged copies `discard` was given, oldest first.
    var discarded: [StagedUpdate] { lock.withLock { discards } }
    /// The names of the threads the discards ran on, in the same order.
    var discardedOn: [String?] { lock.withLock { discardThreadNames } }

    func stage(zip: URL, offer: UpdateOffer) async throws -> StagedUpdate {
        let first = lock.withLock { recorded.append(zip); return recorded.count == 1 }
        if first, let gate { await gate.hold() }
        return try result.get()
    }

    func discard(_ staged: StagedUpdate) {
        let name = Thread.current.name
        lock.withLock { discards.append(staged); discardThreadNames.append(name) }
    }
}

/// A stand-in `UpdateInstalling` whose `feasibility()` gives `feasibility` in turn, the last one repeating, and whose
/// `install` records the call, whether it ran on the main thread and the name of its thread, and returns `result`.
final class FakeInstaller: UpdateInstalling, @unchecked Sendable {
    struct Install: Equatable {
        var staged: StagedUpdate
        var from: UpdateVersion
        var to: UpdateVersion
        var onMainThread: Bool
    }

    private let result: InstallResult
    private let lock = NSLock()
    private var answers: [Infeasible?]
    private var asked = 0
    private var recorded: [Install] = []
    private var threadNames: [String?] = []

    init(feasibility: [Infeasible?] = [nil], result: InstallResult = .installed) {
        self.answers = feasibility
        self.result = result
    }

    var feasibilityAsked: Int { lock.withLock { asked } }
    var installs: [Install] { lock.withLock { recorded } }
    /// The names of the threads the installs ran on, in the same order.
    var installedOn: [String?] { lock.withLock { threadNames } }

    func feasibility() -> Infeasible? {
        lock.withLock {
            asked += 1
            guard answers.count > 1 else { return answers.first ?? nil }
            return answers.removeFirst()
        }
    }

    func install(_ staged: StagedUpdate, from: UpdateVersion, to: UpdateVersion) -> InstallResult {
        let main = Thread.isMainThread, name = Thread.current.name
        lock.withLock {
            recorded.append(Install(staged: staged, from: from, to: to, onMainThread: main))
            threadNames.append(name)
        }
        return result
    }
}

/// A settable `now`. It starts on a whole second, as the state file keeps dates (`UpdateStateStore`).
final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        current = start
    }

    var now: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { current += seconds }
    }
}
