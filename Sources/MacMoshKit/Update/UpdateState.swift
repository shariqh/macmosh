import Foundation

/// An install in flight (design 4.4 and 7): written before the swap, cleared once the new app has started.
public struct UpdateAttempt: Codable, Sendable, Equatable {
    public var from: UpdateVersion, to: UpdateVersion
    public var at: Date
    public var installed: String       // the installed app's path
    public var staged: String          // the staged folder's path; the old app is <staged>/MacMosh.app after the swap

    public init(from: UpdateVersion, to: UpdateVersion, at: Date, installed: String, staged: String) {
        self.from = from
        self.to = to
        self.at = at
        self.installed = installed
        self.staged = staged
    }
}

/// `Application Support/MacMosh/updates.json` (design 7).
public struct UpdateState: Codable, Sendable, Equatable {
    public static let currentSchema = 1

    public var schema = UpdateState.currentSchema
    public var highestVerified: UpdateVersion?
    public var lastCheck: Date?
    public var attempt: UpdateAttempt?
    public var notInstalled: UpdateVersion?

    public init() {}
}

/// Reads and writes `updates.json`. Unlike `WorkhorseStore`, a damaged file is not an error: the
/// state only remembers, so a file that can't be read counts as empty and the next save replaces it.
/// Dates are kept to the whole second (ISO 8601), so a loaded state equals one in memory only when its dates
/// carry no fraction of a second.
public struct UpdateStateStore: Sendable {
    public let paths: Paths

    public init(paths: Paths) {
        self.paths = paths
    }

    private struct Header: Decodable { var schema: Int }
    private struct Mark: Decodable { var highestVerified: UpdateVersion? }

    /// The file as read. Absent or unreadable: `UpdateState()`. A higher schema, or the current one with a field that
    /// does not read: only `highestVerified` (when readable), so one damaged field never lowers the mark (rule 6).
    public func load() -> UpdateState {
        guard let data = try? Data(contentsOf: paths.updatesStateFile) else { return UpdateState() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data),
              header.schema >= UpdateState.currentSchema else { return UpdateState() }
        if header.schema == UpdateState.currentSchema, let state = try? decoder.decode(UpdateState.self, from: data) {
            return state
        }
        var state = UpdateState()
        state.highestVerified = (try? decoder.decode(Mark.self, from: data))?.highestVerified
        return state
    }

    /// Writes a temporary file beside it at 0600 and renames it into place, making supportDir at 0700 as
    /// `WorkhorseStore` does. Does nothing, and returns, when the file on disk has a higher schema.
    public func save(_ state: UpdateState) throws {
        if let data = try? Data(contentsOf: paths.updatesStateFile),
           let header = try? JSONDecoder().decode(Header.self, from: data),
           header.schema > UpdateState.currentSchema {
            return
        }
        var written = state
        written.schema = UpdateState.currentSchema
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try write(try encoder.encode(written))
    }

    /// load, change, save.
    public func update(_ change: (inout UpdateState) -> Void) throws {
        var state = load()
        change(&state)
        try save(state)
    }

    private func write(_ data: Data) throws {
        let fm = FileManager.default
        // Created at 0700 from the start; the second call fixes a folder that already existed.
        try fm.createDirectory(at: paths.supportDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.supportDir.path)
        let file = paths.updatesStateFile
        let temporary = paths.supportDir.appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw StoreError.unreadable("could not write \(file.lastPathComponent)")
        }
        if rename(temporary.path, file.path) != 0 {
            let code = errno
            try? fm.removeItem(at: temporary)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}
