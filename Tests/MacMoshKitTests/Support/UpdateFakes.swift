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
/// `accepts` for every staged app, and records what it was asked.
final class StubSignature: SignatureChecker, @unchecked Sendable {
    private let accepts: Bool
    private let developerID: Bool
    private let lock = NSLock()
    private var apps: [URL] = []
    private var runningCount = 0

    init(accepts: Bool = true, developerID: Bool = true) {
        self.accepts = accepts
        self.developerID = developerID
    }

    /// The apps `satisfiesRunningApp` was asked about, oldest first.
    var asked: [URL] { lock.withLock { apps } }
    /// How many times `runningIsDeveloperID` was asked.
    var runningAsked: Int { lock.withLock { runningCount } }

    func runningIsDeveloperID() -> Bool {
        lock.withLock { runningCount += 1 }
        return developerID
    }

    func satisfiesRunningApp(_ app: URL) -> Bool {
        lock.withLock { apps.append(app) }
        return accepts
    }
}

/// A stand-in `GatekeeperChecker` (design section 5, rule 4) that records the apps it was asked about. Its answer
/// names the app's path, as `spctl` does, so a test can see the log hide it; a refusal exits 3, `spctl`'s denial.
final class StubGatekeeper: GatekeeperChecker, @unchecked Sendable {
    private let accepts: Bool
    private let lock = NSLock()
    private var apps: [URL] = []

    init(accepts: Bool = true) {
        self.accepts = accepts
    }

    /// The apps `assess` was asked about, oldest first.
    var asked: [URL] { lock.withLock { apps } }

    func assess(_ app: URL) async -> GatekeeperAnswer {
        lock.withLock { apps.append(app) }
        return accepts
            ? GatekeeperAnswer(accepted: true, exitCode: 0, output: "\(app.path): accepted\n")
            : GatekeeperAnswer(accepted: false, exitCode: 3, output: "\(app.path): rejected\n")
    }
}

/// A `BundleRenamer` (design 4.4 step 3) that passes every rename to `wrapping`, except that `swap` throws the given
/// failure instead when one is set, and the move numbered `failMoveNumber` (counting from 1, undo moves included)
/// throws `.failed(EIO)` without renaming anything. It records how many swaps and moves it was asked for.
final class FailingRenamer: BundleRenamer, @unchecked Sendable {
    private let wrapped: BundleRenamer
    private let swapFailure: RenameFailure?
    private let failMoveNumber: Int?
    private let lock = NSLock()
    private var swaps = 0
    private var moves = 0

    init(wrapping wrapped: BundleRenamer, swap: RenameFailure?, failMoveNumber: Int?) {
        self.wrapped = wrapped
        self.swapFailure = swap
        self.failMoveNumber = failMoveNumber
    }

    /// How many times `swap` was asked for.
    var swapCount: Int { lock.withLock { swaps } }
    /// How many times `move` was asked for, the failed one included.
    var moveCount: Int { lock.withLock { moves } }

    func swap(_ a: URL, _ b: URL) throws {
        lock.withLock { swaps += 1 }
        if let swapFailure { throw swapFailure }
        try wrapped.swap(a, b)
    }

    func move(_ from: URL, to: URL) throws {
        let number = lock.withLock { moves += 1; return moves }
        if number == failMoveNumber { throw RenameFailure.failed(EIO) }
        try wrapped.move(from, to: to)
    }
}
