import Darwin
import Foundation

// Design 4.4 step 3: the staged app and the installed app change places in one `renamex_np(staged, installed,
// RENAME_SWAP)`, which `man 2 rename` (macOS 27.3, design S11) says "will cause the source and target to be
// atomically swapped", "on file systems that support it". It is one atomic step or nothing: a call that fails has
// moved nothing, and there is no second way of replacing the app. A volume that cannot swap is refused before any
// download, by the feasibility check (design section 6).

/// Why the swap did not happen.
public enum RenameFailure: Error, Sendable, Equatable {
    /// ENOTSUP: "flags has a value that is not supported by the file system" (`man 2 rename`).
    case unsupported
    /// Any other error, with its errno.
    case failed(Int32)
}

/// The swap, behind a protocol so tests can make it fail (design 4.4 step 3).
public protocol BundleRenamer: Sendable {
    /// renamex_np(a, b, RENAME_SWAP). ENOTSUP is `.unsupported`; any other error `.failed(errno)`. A call that
    /// throws has moved nothing.
    func swap(_ a: URL, _ b: URL) throws
}

/// The swap done with the system call.
public struct SystemRenamer: BundleRenamer {
    public init() {}

    public func swap(_ a: URL, _ b: URL) throws {
        let failure: Int32? = a.withUnsafeFileSystemRepresentation { a in
            b.withUnsafeFileSystemRepresentation { b in
                guard let a, let b else { return EINVAL }
                return renamex_np(a, b, UInt32(RENAME_SWAP)) == 0 ? nil : errno
            }
        }
        guard let failure else { return }
        throw failure == ENOTSUP ? RenameFailure.unsupported : RenameFailure.failed(failure)
    }
}

public enum UpdateSwap {
    /// Afterwards the new app is at `installed` and the old one at `staged`. Throws `UpdateFailure.swapFailed`
    /// with both apps where they were. There is no other way of replacing the app (design 4.4 step 3).
    public static func swap(staged: URL, installed: URL, renamer: BundleRenamer) throws {
        do {
            try renamer.swap(staged, installed)
        } catch {
            throw UpdateFailure.swapFailed
        }
    }
}
