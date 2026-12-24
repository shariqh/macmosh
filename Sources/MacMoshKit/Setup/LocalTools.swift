import Foundation

/// mosh-client and mosh in MacMosh's support folder, for a Mac without Homebrew (design #261, step 11).
/// `install` has no caller until task 11; `searchFolders` and `removeAll` run today, from `prepare`, `connect` and
/// `macmosh remove`.
public struct LocalTools: Sendable {
    /// Homebrew's folders, then `<support>/Tools/bin`, so Homebrew's mosh comes first.
    public static func searchFolders(_ paths: Paths) -> [String] {
        ToolFinder.extraFolders + [paths.toolsBinDir.path]
    }

    private let paths: Paths
    private let runner: CommandRunner
    private let token: @Sendable () -> String
    private let quarantined: @Sendable (URL) -> Bool

    public init(paths: Paths, runner: CommandRunner, token: @escaping @Sendable () -> String = HostInstaller.newToken,
                quarantined: @escaping @Sendable (URL) -> Bool = LocalTools.carriesQuarantine) {
        self.paths = paths
        self.runner = runner
        self.token = token
        self.quarantined = quarantined
    }
}

/// Why `LocalTools.install` stopped. It carries no words for a person; the caller words it.
public enum LocalToolsProblem: Error, Sendable, Equatable {
    /// The fetch has no `mosh-client` or no `mosh`.
    case missingProgram(String)
    /// A file-system error's description.
    case couldNotWrite(String)
    /// The name of the file that carries a quarantine mark.
    case quarantined(String)
    case didNotRun(exitCode: Int32, lastLine: String)
    case timedOut
}

extension LocalTools {
    /// Moved into place in this order.
    public static let programs = ["mosh-client", "mosh"]
    public static let licenceName = "mosh-LICENSES.tar.gz"
    static let runTimeLimit: Duration = .seconds(30)
    /// As `scripts/build-mosh.sh` runs `mosh-client -c`; the app may start `macmosh` with no terminal.
    static let runEnvironment = ["TERM": "xterm-256color"]

    /// Design #261, step 11: the licence file first; both programs at `<name>.new-<token>`; `mosh-client -c` once;
    /// then `mosh-client` and, last, `mosh` moved into place, so a `mosh` ToolFinder finds always has its client.
    /// A failure removes only this call's `.new-<token>` files; a licence already in place stays (design :834).
    /// The caller runs it only when no connection is starting (design :816).
    ///
    /// The files are at most about 1.7 MB and nothing here calls Security, so the writes are short and stay on the
    /// caller's thread; `awaitOnOwnThread` is not needed.
    public func install(_ fetched: FetchedTool) async throws(LocalToolsProblem) {
        for name in Self.programs where fetched.programs[name] == nil { throw .missingProgram(name) }

        let suffix = ".new-" + token()
        var written: [URL] = []
        do throws(LocalToolsProblem) {
            // From the top down, each checked before the next is made, so nothing is made through a link.
            for folder in [paths.toolsDir, paths.toolsBinDir, paths.toolsLicensesDir] {
                if !Self.exists(folder) { try Self.makeFolder(folder) }
                guard Self.isRealFolder(folder) else { throw .couldNotWrite(String(cString: strerror(ENOTDIR))) }
            }

            let licence = paths.toolsLicensesDir.appendingPathComponent(Self.licenceName)
            let newLicence = paths.toolsLicensesDir.appendingPathComponent(Self.licenceName + suffix)
            try Self.write(fetched.licences, to: newLicence, mode: 0o644, into: &written)
            try Self.move(newLicence, to: licence, written: &written)

            let staged = Self.programs.map { name in
                (new: paths.toolsBinDir.appendingPathComponent(name + suffix),
                 final: paths.toolsBinDir.appendingPathComponent(name))
            }
            for (name, file) in zip(Self.programs, staged) {
                try Self.write(fetched.programs[name] ?? Data(), to: file.new, mode: 0o755, into: &written)
            }
            if let marked = staged.first(where: { quarantined($0.new) }) {
                throw .quarantined(marked.new.lastPathComponent)
            }

            let result = await runner.run(staged[0].new.path, ["-c"], environment: Self.runEnvironment, stdin: nil,
                                          timeout: Self.runTimeLimit)
            if result.timedOut { throw .timedOut }
            guard result.exitCode == 0 else {
                throw .didNotRun(exitCode: result.exitCode, lastLine: Self.lastLine(result.stderr))
            }

            for file in staged { try Self.move(file.new, to: file.final, written: &written) }
        } catch {
            for file in written { unlink(file.path) }
            throw error
        }
    }

    /// The URL's quarantine properties, read as `UpdateStager` reads them (design :678-681); properties that cannot be
    /// read count as a mark.
    public static func carriesQuarantine(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.quarantinePropertiesKey]) else { return true }
        return values.quarantineProperties != nil
    }

    private static func makeFolder(_ folder: URL) throws(LocalToolsProblem) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw .couldNotWrite(error.localizedDescription)
        }
    }

    /// A new file only: an existing one with this name is not this call's and is left as it is.
    private static func write(_ data: Data, to file: URL, mode: mode_t,
                              into written: inout [URL]) throws(LocalToolsProblem) {
        do {
            try data.write(to: file, options: .withoutOverwriting)
        } catch {
            // Any other failure may have left a part-written file, and that one is this call's.
            if (error as? CocoaError)?.code != .fileWriteFileExists { unlink(file.path) }
            throw .couldNotWrite(error.localizedDescription)
        }
        written.append(file)
        // The mode a new file gets is narrowed by the umask; set it exactly.
        guard chmod(file.path, mode) == 0 else { throw .couldNotWrite(String(cString: strerror(errno))) }
    }

    /// `rename(2)` replaces a file already at `final`: "If new exists, it is first removed." (rename(2), this Mac's
    /// manual, read 23 December 2026). `FileManager.moveItem` refuses an existing destination.
    private static func move(_ new: URL, to final: URL, written: inout [URL]) throws(LocalToolsProblem) {
        guard rename(new.path, final.path) == 0 else { throw .couldNotWrite(String(cString: strerror(errno))) }
        written.removeAll { $0 == new }
    }

    /// A folder and not a link to one. Each path below `Tools` is resolved through the folders above it, so a link at
    /// `Tools` or `Tools/bin` would send a write or an unlink into another folder. For a link, "lstat() returns
    /// information about the link" (stat(2), this Mac's manual, read 23 December 2026); `URL.path` has no trailing
    /// slash, which would make it follow the link.
    static func isRealFolder(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
    }

    /// Anything at that path, a link that points nowhere included.
    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private static func lastLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
    }
}

extension LocalTools {
    /// Design #261, step 11: removes by name `Tools/bin/mosh-client`, `Tools/bin/mosh`, every `mosh-client.new-*` and
    /// `mosh.new-*` there, `Tools/licenses/mosh-LICENSES.tar.gz` and its `.new-*`; then `Tools/licenses`, `Tools/bin`
    /// and `Tools`, each only when empty. Never a whole folder, and nothing through a link at `Tools`, `Tools/bin` or
    /// `Tools/licenses`. Errors are ignored and nothing is said.
    public static func removeAll(_ paths: Paths) {
        guard isRealFolder(paths.toolsDir) else { return }
        for (folder, names) in [(paths.toolsBinDir, programs), (paths.toolsLicensesDir, [licenceName])]
        where isRealFolder(folder) {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for entry in entries where names.contains(where: { entry == $0 || entry.hasPrefix($0 + ".new-") }) {
                // A folder by one of these names stays: unlink(2) fails with EPERM when "The named file is a
                // directory" (this Mac's manual, read 23 December 2026).
                unlink(folder.appendingPathComponent(entry).path)
            }
        }
        // rmdir(2): "The directory must not have any entries other than '.' and '..'" (this Mac's manual).
        for folder in [paths.toolsLicensesDir, paths.toolsBinDir, paths.toolsDir] { rmdir(folder.path) }
    }
}
