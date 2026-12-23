import Darwin
import Foundation

// Design 4.3, and section 5 rules 3 to 5: the verified zip is unpacked into a folder beside the installed app, on its
// volume so the install can be a rename, at mode 0700 so nothing else can change the copy while it is checked (rule
// 5). The checks run on that copy, never the zip, in this order, and the first refusal decides the outcome:
//   1. the folder can be made at 0700                                         else .swapFailed
//   2. `/usr/bin/ditto -x -k --norsrc --noextattr --noacl --noqtn <zip> <folder>` exits 0, and the folder is still
//      as made (a zip can set its mode)                                        else .mismatch
//   3. the folder holds exactly one item, a real directory `MacMosh.app`      else .mismatch
//      in which no item is another user's, carries an access list, can be written by the group or others, or has
//      the setuid, setgid or sticky bit                                        else .mismatch
//   4. its Info.plist names the running app's identifier and the offered version   else .mismatch
//   5. its signature satisfies the running app's designated requirement (rule 3)   else .notSigned
//   6. Gatekeeper accepts it (rule 4)                                          else .gatekeeper
//   7. it carries no quarantine mark                                           else .gatekeeper
// The outcomes are grouped as section 1's lines are. Every refusal removes the staged folder and the download folder;
// success removes the download folder only. Both are removed only when their names are the ones this code gives them
// and `lstat` shows a real directory owned by this user, so a link is never followed to something else.

/// An app unpacked and checked, ready to be swapped in (design 4.4).
public struct StagedUpdate: Sendable, Equatable {
    /// `<folder of the app>/.MacMosh-update-<16 hex>`, mode 0700.
    public var folder: URL
    public var app: URL { folder.appendingPathComponent("MacMosh.app", isDirectory: true) }

    public init(folder: URL) {
        self.folder = folder
    }
}

public protocol UpdateStaging: Sendable {
    /// Unpacks and checks. Success removes the zip's download folder (only when its name matches
    /// ^download-[0-9a-f]{16}$) and returns the staged app; any failure removes the staged folder and that download
    /// folder and throws `.mismatch`, `.notSigned`, `.gatekeeper` or `.swapFailed`.
    func stage(zip: URL, offer: UpdateOffer) async throws -> StagedUpdate
    /// Removes a staged copy that will not be installed (a cancel that came too late, or an install that failed and
    /// left the old app in place), so it does not wait for a start-up clean-up an hour later. Only a folder with the
    /// stager's name that `lstat` shows to be a real directory owned by this user is removed.
    func discard(_ staged: StagedUpdate)
}

public struct UpdateStager: UpdateStaging {
    public static let folderPrefix = ".MacMosh-update-"
    public static let dittoTimeout: Duration = .seconds(120)

    private static let downloadPrefix = "download-"

    private let installedApp: URL
    private let bundleID: String
    private let runner: CommandRunner
    private let signature: SignatureChecker
    private let gatekeeper: GatekeeperChecker
    private let log: @Sendable (String) -> Void

    public init(installedApp: URL, bundleID: String, runner: CommandRunner, signature: SignatureChecker,
                gatekeeper: GatekeeperChecker, log: @escaping @Sendable (String) -> Void = { MenuLog.write($0) }) {
        self.installedApp = installedApp
        self.bundleID = bundleID
        self.runner = runner
        self.signature = signature
        self.gatekeeper = gatekeeper
        self.log = log
    }

    public func stage(zip: URL, offer: UpdateOffer) async throws -> StagedUpdate {
        let download = zip.deletingLastPathComponent()
        var made: StagedUpdate?
        do throws(UpdateFailure) {
            let staged = try makeFolder()
            made = staged
            try await check(staged, zip: zip, offer: offer)
            Self.removeOwnedFolder(download, isOurs: Self.isDownloadName)
            log(UpdateLog.staged(nil))
            return staged
        } catch {
            if let made { Self.removeOwnedFolder(made.folder, isOurs: Self.isStagedName) }
            Self.removeOwnedFolder(download, isOurs: Self.isDownloadName)
            log(UpdateLog.staged(error))
            throw error
        }
    }

    public func discard(_ staged: StagedUpdate) {
        Self.removeOwnedFolder(staged.folder, isOurs: Self.isStagedName)
    }

    /// Steps 2 to 7 of the order above, on the copy in `staged`.
    private func check(_ staged: StagedUpdate, zip: URL, offer: UpdateOffer) async throws(UpdateFailure) {
        // Only the files: `ditto` otherwise puts back the resource forks, extended attributes, access lists and
        // quarantine marks a zip carries (`man ditto`, macOS 27.3: `--acl`, `--extattr` and `--qtn` are the
        // defaults; seen restoring an access list in `UpdateStagerTests`), and an access list could let other users
        // change the app once it is installed (issue #233). A release zip is made with
        // `--norsrc --noextattr --noacl`, so a genuine one loses nothing.
        let unpacked = await runner.run("/usr/bin/ditto",
                                        ["-x", "-k", "--norsrc", "--noextattr", "--noacl", "--noqtn",
                                         zip.path, staged.folder.path],
                                        environment: [:], stdin: nil, timeout: Self.dittoTimeout)
        // Rule 5 again, before anything reads the copy: a zip entry `./` sets the folder's own mode (`ditto` on
        // macOS 27.3 makes it 0777), so the folder must still be as `makeFolder` made it. One that changed is set back
        // to 0700, so the removal that follows can empty it, and refused. This comes before `ditto`'s exit decides,
        // because an unpack that fails or runs out of time may already have changed it.
        guard Self.isPrivateFolder(staged.folder) else {
            Self.closeAgain(staged.folder)
            throw UpdateFailure.mismatch
        }
        guard unpacked.exitCode == 0, !unpacked.timedOut else { throw UpdateFailure.mismatch }

        // On a thread of its own: the signature check waits for work it hands to Dispatch, and must not hold one of
        // Swift's shared threads while it does (#451). This step still ends before the next starts.
        try await awaitOnOwnThread { () throws(UpdateFailure) in
            try StagedCopy.check(folder: staged.folder, bundleID: bundleID, version: offer.version,
                                 signature: signature)
        }

        let app = staged.app
        let answer = await gatekeeper.assess(app)
        guard answer.accepted else {
            log(UpdateLog.gatekeeper(exit: answer.exitCode, output: answer.output, app: app.path))
            throw UpdateFailure.gatekeeper
        }

        // Nothing in this flow should set a quarantine mark, so a copy carrying one is refused. It is read through
        // the URL's quarantine properties, not the extended attribute (design 4.3 step 6, [S15]); properties that
        // cannot be read count as a mark.
        guard let values = try? app.resourceValues(forKeys: [.quarantinePropertiesKey]),
              values.quarantineProperties == nil else { throw UpdateFailure.gatekeeper }
    }

    /// A new `.MacMosh-update-<16 hex>` beside the installed app, at 0700, set and proved through a descriptor
    /// (`PrivateFolder.claim`); `.swapFailed` when it cannot be made so, having removed what was made. A umask that
    /// takes away the owner's own read bit ends there too, because `claim` cannot open such a folder.
    private func makeFolder() throws(UpdateFailure) -> StagedUpdate {
        let hex = (0..<8).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        let folder = installedApp.deletingLastPathComponent()
            .appendingPathComponent(Self.folderPrefix + hex, isDirectory: true)
        guard mkdir(folder.path, 0o700) == 0 else { throw UpdateFailure.swapFailed }
        guard PrivateFolder.claim(folder), !StagedCopy.hasAccessList(folder.path) else {
            Self.removeOwnedFolder(folder, isOurs: Self.isStagedName)
            throw UpdateFailure.swapFailed
        }
        return StagedUpdate(folder: folder)
    }

    /// `lstat` shows a real directory owned by this user at mode exactly 0700, with no access list (rule 5).
    private static func isPrivateFolder(_ folder: URL) -> Bool {
        var info = stat()
        return lstat(folder.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
            && info.st_mode & 0o7777 == 0o700 && info.st_uid == getuid() && !StagedCopy.hasAccessList(folder.path)
    }

    /// Sets `folder` back to 0700 when `lstat` shows a real directory owned by this user; `lchmod` never follows a link.
    private static func closeAgain(_ folder: URL) {
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { return }
        lchmod(folder.path, 0o700)
    }

    /// Removes `folder` only when `isOurs` accepts its name and `lstat` shows a real directory owned by this user.
    private static func removeOwnedFolder(_ folder: URL, isOurs: (String) -> Bool) {
        var info = stat()
        guard isOurs(folder.lastPathComponent), lstat(folder.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// `.MacMosh-update-` and 16 lower-case hex characters. Also the start-up clean-up's test (design 4.5).
    static func isStagedName(_ name: String) -> Bool { isPrefixAndHex16(name, folderPrefix) }

    /// `download-` and 16 lower-case hex characters, as the downloader names its folders (design 4.2). Also the
    /// start-up clean-up's test (design 4.5).
    static func isDownloadName(_ name: String) -> Bool { isPrefixAndHex16(name, downloadPrefix) }

    private static func isPrefixAndHex16(_ name: String, _ prefix: String) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let rest = name.dropFirst(prefix.count).unicodeScalars
        return rest.count == 16 && rest.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }
}

/// Steps 3 to 5 of the stager's order, on a staged folder. The stager runs them once after the unpack; the installer
/// runs them again just before it records the attempt, because `.ready` can stand for days and rule 3 must hold for
/// the copy that is swapped in, not only for the one that was checked (design 4.4 step 1, section 5 rules 3 and 5).
enum StagedCopy {
    /// Throws `.mismatch` unless `folder` holds exactly one item, a real directory `MacMosh.app` that only this user
    /// can change (`onlyThisUserCanChange`) and whose Info.plist names `bundleID` and `version`; then `.notSigned`
    /// unless `signature` says it satisfies the running app's designated requirement.
    static func check(folder: URL, bundleID: String, version: UpdateVersion,
                      signature: SignatureChecker) throws(UpdateFailure) {
        let app = StagedUpdate(folder: folder).app
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["MacMosh.app"],
              kind(app) == S_IFDIR, onlyThisUserCanChange(app) else { throw .mismatch }
        let info = infoPlist(app)
        guard info?["CFBundleIdentifier"] as? String == bundleID,
              info?["CFBundleShortVersionString"] as? String == version.description else { throw .mismatch }
        guard signature.satisfiesRunningApp(app) else { throw .notSigned }
    }

    /// `app`'s `Contents/Info.plist`, read only when `Contents` is a real directory and the plist a real file (`lstat`,
    /// so a link is never followed); nil otherwise.
    static func infoPlist(_ app: URL) -> [String: Any]? {
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let plist = contents.appendingPathComponent("Info.plist")
        guard kind(contents) == S_IFDIR, kind(plist) == S_IFREG, let data = try? Data(contentsOf: plist) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    /// The swap moves the app into place with the modes and access lists it has here, so an app another user could
    /// write to would stay so once installed (issue #233). True when `url` and everything under it is this user's
    /// and carries no access list, and, links aside, has no write bit for the group or others and no setuid, setgid
    /// or sticky bit. Read with `lstat`, so a link is never followed or entered. A link's own mode is not looked at:
    /// "the access permissions are ignored" (`man 7 symlink`, macOS 27.3, read 14 December 2026).
    static func onlyThisUserCanChange(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_uid == getuid(), !hasAccessList(url.path) else { return false }
        let type = info.st_mode & S_IFMT
        if type != S_IFLNK, info.st_mode & (S_IWGRP | S_IWOTH | S_ISUID | S_ISGID | S_ISVTX) != 0 { return false }
        guard type == S_IFDIR else { return true }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return false }
        return names.allSatisfy { onlyThisUserCanChange(url.appendingPathComponent($0)) }
    }

    /// Whether `path` itself, a link not followed, carries an access list with at least one entry. A list that cannot
    /// be read counts as one. `man acl_get_file` (macOS 27.3) lists the errors but not which one means "no list";
    /// ENOENT is the one seen for items with none, in `UpdateStagerTests` on macOS 27.3 (every caller has just read
    /// the item with `lstat`, so ENOENT cannot mean it is missing there).
    static func hasAccessList(_ path: String) -> Bool {
        guard let acl = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return errno != ENOENT }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        return acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry) == 0
    }

    /// The file type bits of `url` as `lstat` reports them, a link being a link; nil when it cannot be read.
    static func kind(_ url: URL) -> mode_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT
    }
}
