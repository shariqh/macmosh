/// The ways an update can fail that a person is shown (design section 1).
public enum UpdateFailure: Error, Sendable, Equatable {
    case couldntCheck, downloadStopped, mismatch, notSigned, gatekeeper, swapFailed
    case notInstalled(UpdateVersion)

    /// The word the log uses: the case name, without a version.
    var logWord: String {
        switch self {
        case .couldntCheck: "couldntCheck"
        case .downloadStopped: "downloadStopped"
        case .mismatch: "mismatch"
        case .notSigned: "notSigned"
        case .gatekeeper: "gatekeeper"
        case .swapFailed: "swapFailed"
        case .notInstalled: "notInstalled"
        }
    }
}

/// Why this copy of MacMosh cannot update itself.
public enum Infeasible: String, Sendable, Equatable { case moveToApplications, cannotReplace, fromSource }
