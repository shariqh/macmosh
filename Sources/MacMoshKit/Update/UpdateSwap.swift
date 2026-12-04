import Darwin
import Foundation

// Design 4.4 step 3: the one moment the installed app is replaced. The staged app and the installed app change
// places in one atomic `renamex_np(staged, installed, RENAME_SWAP)`. `man 2 rename` (macOS 27.3, design S11) says
// RENAME_SWAP works only "on file systems that support it" and that ENOTSUP means "flags has a value that is not
// supported by the file system"; only then does the three-rename fallback run, each step with RENAME_EXCL so a rename
// never replaces what is already there. Whatever happens, a complete app is left at the installed path: the new one
// on success, the old one when this throws.

/// Why a rename did not happen.
public enum RenameFailure: Error, Sendable, Equatable {
    /// ENOTSUP: the file system does not support the flag.
    case unsupported
    /// Any other error, with its errno.
    case failed(Int32)
}

/// The renames of the swap, behind a protocol so tests can make one fail (design 4.4 step 3).
public protocol BundleRenamer: Sendable {
    /// renamex_np(a, b, RENAME_SWAP). ENOTSUP is `.unsupported`; any other error `.failed(errno)`.
    func swap(_ a: URL, _ b: URL) throws
    /// renamex_np(from, to, RENAME_EXCL), never replacing; on ENOTSUP, rename(2) after lstat finds nothing at `to`.
    func move(_ from: URL, to: URL) throws
}

/// The renames done with the system calls.
public struct SystemRenamer: BundleRenamer {
    public init() {}

    public func swap(_ a: URL, _ b: URL) throws {
        let failure = Self.paths(a, b) { renamex_np($0, $1, UInt32(RENAME_SWAP)) == 0 ? nil : errno }
        guard let failure else { return }
        throw failure == ENOTSUP ? RenameFailure.unsupported : RenameFailure.failed(failure)
    }

    public func move(_ from: URL, to: URL) throws {
        let failure = Self.paths(from, to) { from, to -> Int32? in
            if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return nil }
            guard errno == ENOTSUP else { return errno }
            // Without RENAME_EXCL, rename(2) would replace an empty folder or a file at `to`; look first.
            var info = stat()
            if lstat(to, &info) == 0 { return EEXIST }
            guard errno == ENOENT else { return errno }
            return rename(from, to) == 0 ? nil : errno
        }
        if let failure { throw RenameFailure.failed(failure) }
    }

    /// Runs `body` with both paths as C strings and returns its errno, or EINVAL when a path has none.
    private static func paths(_ a: URL, _ b: URL,
                              _ body: (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Int32?) -> Int32? {
        a.withUnsafeFileSystemRepresentation { a in
            b.withUnsafeFileSystemRepresentation { b in
                guard let a, let b else { return EINVAL }
                return body(a, b)
            }
        }
    }
}

public enum UpdateSwap {
    /// The old app's name in the staged folder during the fallback, before it takes the name `MacMosh.app` there.
    public static let previousName = "MacMosh-previous.app"

    /// Afterwards the new app is at `installed` and the old one at `staged`. Returns true for the atomic swap, false
    /// for the fallback. Throws `UpdateFailure.swapFailed` with everything renamed back.
    public static func swap(staged: URL, installed: URL, renamer: BundleRenamer) throws -> Bool {
        do {
            try renamer.swap(staged, installed)
            return true
        } catch RenameFailure.unsupported {
            try fallback(staged: staged, installed: installed, renamer: renamer)
            return false
        } catch {
            throw UpdateFailure.swapFailed
        }
    }

    /// The three renames, each undone in reverse order when a later one fails. A failed undo is left as it is: there
    /// is nothing safer to try, and the error already says the swap failed.
    private static func fallback(staged: URL, installed: URL, renamer: BundleRenamer) throws {
        let previous = staged.deletingLastPathComponent().appendingPathComponent(previousName, isDirectory: true)
        do {
            try renamer.move(installed, to: previous)
        } catch {
            throw UpdateFailure.swapFailed
        }
        do {
            try renamer.move(staged, to: installed)
        } catch {
            try? renamer.move(previous, to: installed)
            throw UpdateFailure.swapFailed
        }
        do {
            try renamer.move(previous, to: staged)
        } catch {
            try? renamer.move(installed, to: staged)
            try? renamer.move(previous, to: installed)
            throw UpdateFailure.swapFailed
        }
    }
}
