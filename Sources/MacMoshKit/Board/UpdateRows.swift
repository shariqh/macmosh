import Foundation

/// Every word a person sees about updates, copied from design section 1 of the in-app updates design, with straight
/// apostrophes and `…` as U+2026. Nothing else in the app writes an update word: no help line, tooltip or VoiceOver
/// label beyond these.
public enum UpdateWords {
    public static let checkNow = "Check Now"
    public static let upToDate = "MacMosh is up to date."
    public static let automatic = "Check for updates automatically"
    public static let download = "Download"
    public static let releaseNotes = "Release Notes"
    public static let cancel = "Cancel"
    public static let installAndRestart = "Install and Restart"
    public static let installing = "Installing…"
    public static let readme = "MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings."

    public static func available(_ version: UpdateVersion) -> String { "Version \(version) is available." }
    public static func ready(_ version: UpdateVersion) -> String { "Version \(version) is ready." }
    /// The menu's one line, above Open MacMosh.
    public static func menuLine(_ version: UpdateVersion) -> String { "Update to \(version)…" }

    public static func failure(_ failure: UpdateFailure) -> String {
        switch failure {
        case .couldntCheck: "Couldn't check for updates."
        case .downloadStopped: "The download didn't finish."
        case .mismatch: "The download didn't match the release."
        case .notSigned: "This update isn't signed by MacMosh's developer."
        case .gatekeeper: "macOS didn't accept this update."
        case .swapFailed: "Couldn't replace MacMosh. The old version is still here."
        case .notInstalled(let version): "Version \(version) wasn't installed."
        }
    }

    public static func cannot(_ why: Infeasible) -> String {
        switch why {
        case .moveToApplications: "Move MacMosh to Applications to update from here."
        case .cannotReplace: "This copy can't replace itself."
        case .fromSource: "A build from source doesn't update itself."
        }
    }
}

extension UpdatePhase {
    /// True while the app is being replaced, from the click on Install and Restart until it quits a second or two later
    /// (in-app updates design 4.4): the window starts no action of its own meanwhile.
    public var isInstalling: Bool {
        if case .installing = self { true } else { false }
    }
}

/// What the About section of Settings shows for the updater's phase (design section 1): which button, which lines in
/// which tone, whether there is a progress value, and whether the checkbox is there. The view draws it and adds no
/// words of its own.
public struct UpdateRows: Sendable, Equatable {
    public enum Action: Sendable, Equatable { case checkNow, download, cancel, install, releaseNotes }
    /// Secondary ink, red, and tertiary ink, each on the surface.
    public enum Tone: Sendable, Equatable { case plain, problem, note }

    public struct Button: Sendable, Equatable {
        public var title: String
        public var action: Action
        public var isEnabled: Bool

        public init(title: String, action: Action, isEnabled: Bool = true) {
            self.title = title
            self.action = action
            self.isEnabled = isEnabled
        }
    }

    public struct Line: Sendable, Equatable {
        public var words: String
        public var tone: Tone
        /// "Release Notes" when the line ends in that link.
        public var link: String?

        public init(words: String, tone: Tone, link: String? = nil) {
            self.words = words
            self.tone = tone
            self.link = link
        }
    }

    public struct Box: Sendable, Equatable {
        public var title: String
        public var isOn: Bool

        public init(title: String, isOn: Bool) {
            self.title = title
            self.isOn = isOn
        }
    }

    /// Beside the version; nil while downloading.
    public var button: Button?
    /// While downloading, with `cancel`.
    public var progress: Double?
    public var cancel: Button?
    /// "MacMosh is up to date.", beside the button.
    public var beside: String?
    /// Under the version, in order.
    public var lines: [Line]
    /// Nil in ready and installing.
    public var box: Box?

    public init(button: Button? = nil, progress: Double? = nil, cancel: Button? = nil, beside: String? = nil,
                lines: [Line] = [], box: Box? = nil) {
        self.button = button
        self.progress = progress
        self.cancel = cancel
        self.beside = beside
        self.lines = lines
        self.box = box
    }

    public static func build(_ phase: UpdatePhase, automatic: Bool, windowBusy: Bool) -> UpdateRows {
        let box = Box(title: UpdateWords.automatic, isOn: automatic)
        let checkNow = Button(title: UpdateWords.checkNow, action: .checkNow)
        let download = Button(title: UpdateWords.download, action: .download)

        func available(_ offer: UpdateOffer) -> Line {
            Line(words: UpdateWords.available(offer.version), tone: .plain,
                 link: offer.showsReleaseNotes ? UpdateWords.releaseNotes : nil)
        }
        func ready(_ offer: UpdateOffer) -> Line {
            Line(words: UpdateWords.ready(offer.version), tone: .plain)
        }

        switch phase {
        case .idle:
            return UpdateRows(button: checkNow, box: box)
        case .checking:
            var off = checkNow
            off.isEnabled = false
            return UpdateRows(button: off, box: box)
        case .upToDate:
            return UpdateRows(button: checkNow, beside: UpdateWords.upToDate, box: box)
        case .available(let offer):
            return UpdateRows(button: download, lines: [available(offer)], box: box)
        case .downloading(let offer, let fraction):
            return UpdateRows(progress: fraction, cancel: Button(title: UpdateWords.cancel, action: .cancel),
                              lines: [available(offer)], box: box)
        case .ready(let offer, _):
            return UpdateRows(
                button: Button(title: UpdateWords.installAndRestart, action: .install, isEnabled: !windowBusy),
                lines: [ready(offer)])
        case .installing(let offer):
            return UpdateRows(
                button: Button(title: UpdateWords.installing, action: .install, isEnabled: false),
                lines: [ready(offer)])
        case .failed(let failure, let offer):
            return UpdateRows(button: offer == nil ? checkNow : download,
                              lines: [Line(words: UpdateWords.failure(failure), tone: .problem)], box: box)
        case .cannotUpdateHere(let offer, let why):
            return UpdateRows(button: download,
                              lines: [available(offer), Line(words: UpdateWords.cannot(why), tone: .note)], box: box)
        }
    }
}
