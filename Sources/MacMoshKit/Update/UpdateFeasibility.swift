import Darwin
import Foundation

// Design section 6, "When a copy cannot update itself", checked without side effects, in the order of its table:
//   1. the app's path contains `/AppTranslocation/`, or its volume is read-only      .moveToApplications
//      Apple gives no supported way to detect a randomized path [S13], so the path is a hint and the write test in
//      the next row is what protects.
//   2. the app's folder is not a real directory (`lstat`: a directory, not a link) this user can write and search,
//      or the app is not owned by this user, or its volume does not say it supports `renamex_np`'s RENAME_SWAP
//      (`volumeSupportsSwapRenaming` [S16]; unknown counts as no), the one way the app is replaced (4.4 step 3)
//                                                                                   .cannotReplace
//      A non-admin user "will need to escalate privileges" to update in a folder only administrators write [S3];
//      this design does not escalate (section 2), so such a copy says so instead. A copy whose folder has the
//      stager's exact name runs from a staged folder (left by a failed swap back or a lost record) and is not the
//      installed app, so it says so too rather than stage and swap inside that hidden folder.
//   3. section 5 rule 2 fails (the running app is not Developer ID signed)          .fromSource

/// What the feasibility check reads from the file system, behind closures so a test can answer for it.
public struct FileFacts: Sendable {
    /// `URLResourceValues.volumeIsReadOnly`; false when it is unknown.
    public var volumeIsReadOnly: @Sendable (URL) -> Bool
    /// `URLResourceValues.volumeSupportsSwapRenaming`; false when it is unknown.
    public var volumeSupportsSwap: @Sendable (URL) -> Bool
    /// `lstat`'s `st_uid`, so a link is not followed; nil when it cannot be read.
    public var ownerOf: @Sendable (URL) -> uid_t?
    /// The user this app runs as: `getuid()`.
    public var me: uid_t

    public static let system = FileFacts(
        volumeIsReadOnly: { url in
            (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        },
        volumeSupportsSwap: { url in
            (try? url.resourceValues(forKeys: [.volumeSupportsSwapRenamingKey]))?.volumeSupportsSwapRenaming ?? false
        },
        ownerOf: { url in
            var info = stat()
            return lstat(url.path, &info) == 0 ? info.st_uid : nil
        },
        me: getuid())
}

public struct UpdateFeasibility: Sendable {
    private let installedApp: URL
    private let signature: SignatureChecker
    private let facts: FileFacts

    public init(installedApp: URL, signature: SignatureChecker, facts: FileFacts = .system) {
        self.installedApp = installedApp
        self.signature = signature
        self.facts = facts
    }

    /// nil when this copy can update itself. No side effects.
    public func check() -> Infeasible? {
        if installedApp.path.contains("/AppTranslocation/") || facts.volumeIsReadOnly(installedApp) {
            return .moveToApplications
        }
        let folder = installedApp.deletingLastPathComponent()
        if UpdateStager.isStagedName(folder.lastPathComponent)
            || !isRealDirectory(folder) || access(folder.path, W_OK | X_OK) != 0 || facts.ownerOf(installedApp) != facts.me
            || !facts.volumeSupportsSwap(installedApp) {
            return .cannotReplace
        }
        return signature.runningIsDeveloperID() ? nil : .fromSource
    }

    private func isRealDirectory(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
    }
}
