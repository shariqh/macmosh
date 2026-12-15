import Darwin
import Foundation

/// The updater's own folders, `Updates`, a download's folder and the staged folder, are kept at mode 0700 so nothing
/// else can change what is in them (design 4.2 and 4.3, section 5 rule 5). The mode is set and then read back through
/// one descriptor, so what is proved is the folder that was set, not whatever stands at the same path a moment later
/// (issue #232).
enum PrivateFolder {
    /// Sets the folder `url` to 0700 and proves it: true only when `url` itself is a directory, not a link to one,
    /// owned by this user, and `fstat` then shows mode exactly 0700. `open` fails with `O_NOFOLLOW` when the target is
    /// a link and with `O_DIRECTORY` when it is not a directory (`man 2 open`, macOS 27.3, read 15 December 2026);
    /// both are shown in `UpdateStagerFolderModeTests`. A folder whose owner cannot read it cannot be opened, so it is
    /// refused.
    static func claim(_ url: URL) -> Bool {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        return fchmod(fd, 0o700) == 0 && fstat(fd, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
            && info.st_mode & 0o7777 == 0o700 && info.st_uid == getuid()
    }
}
