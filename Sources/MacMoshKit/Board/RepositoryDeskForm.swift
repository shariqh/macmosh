import Foundation

/// The window's New desk from a repository form (issue #218, design section 5): every rule and every word of it, with
/// no view. It is a snapshot of the saved remote Macs' last checks, made when the form opens; Make desk reads the chosen
/// Mac's check again and `DeskFlow` checks the gate and the script's version before any ssh.
public struct RepositoryDeskForm: Sendable, Equatable, Identifiable {
    public enum Words {
        public static let title = "New desk from a repository"
        public static let button = "New desk from a repository…"
        public static let repository = "Repository"
        public static let repositoryHelp = "The address you would give to \"git clone\"."
        public static let on = "On"
        public static let cloneInto = "Clone into"
        public static let name = "Name"
        public static let chooseAMacFirst = "Choose a remote Mac first."
        public static let typeTheFolder = "Type the folder to clone into."
        public static let notTheHomeFolder = "Clone into needs a new folder, not the home folder or /."
        public static let tabOrNewLine = "A path can't contain a tab or a new line."
        public static let dotParts = "A folder can't have . or .. as one of its parts."
        public static let giveAName = "Give the desk a name."
        /// "A new folder on Attic. It must not exist yet."
        public static func cloneIntoHelp(_ mac: String) -> String { "A new folder on \(mac). It must not exist yet." }
        /// "Loft · Still checking…"
        public static func stillChecking(_ mac: String) -> String { "\(mac) · Still checking…" }
        /// "Den · Needs a newer MacMosh script: it has 0.13.0, and this needs 0.14.0. Run the checklist… on its page to
        /// see how to update it.", with "an older one" when the version is unknown.
        public static func needsNewerScript(_ mac: String, has: String) -> String {
            let version = has.isEmpty ? "an older one" : has
            return "\(mac) · Needs a newer MacMosh script: it has \(version), and this needs \(DeskFlow.cloneNeeds). "
                + "Run the checklist… on its page to see how to update it."
        }
    }

    /// One saved remote Mac, as the form lists it.
    public struct Mac: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// The saved projects folder; nil when none or empty.
        public let projectsFolder: String?
        /// `DeskNameRule.taken(check)`; empty without a check.
        public let takenNames: Set<String>
        /// nil when it can be chosen; else its grey line.
        public let whyNot: String?

        public init(check: CheckResult?, saved: Workhorse) {
            id = saved.id
            name = saved.name
            projectsFolder = saved.projectsFolder.flatMap { $0.isEmpty ? nil : $0 }
            takenNames = check.map(DeskNameRule.taken) ?? []
            guard let check else { whyNot = Words.stillChecking(saved.name); return }
            guard case .ready = check.state else { whyNot = StatusFormat.headline(check); return }
            let version = check.status?.scriptVersion ?? ""
            whyNot = HostInstaller.isAtLeast(version, DeskFlow.cloneNeeds)
                ? nil : Words.needsNewerScript(check.workhorse.name, has: version)
        }
    }

    public var id: String { fromID }
    /// The Mac whose page the form was opened from.
    public let fromID: String
    /// The saved list's order.
    public let macs: [Mac]
    public var choosable: [Mac] { macs.filter { $0.whyNot == nil } }
    public var notChoosable: [Mac] { macs.filter { $0.whyNot != nil } }

    /// As typed.
    public private(set) var address = ""
    /// A choosable Mac's id.
    public private(set) var chosen: String?
    public private(set) var folder = ""
    public private(set) var name = ""
    public var openInTab = true
    /// Clone into and Name follow the address and the chosen Mac until the person edits them; cleared, they follow again
    /// at the next change of the address or the Mac, as NewDeskForm's name does, never under the person's keys.
    private var folderFollows = true
    private var nameFollows = true

    /// Chooses `id` when it can be chosen, else nothing.
    public init(macs: [Mac], from id: String) {
        self.macs = macs
        fromID = id
        chosen = macs.first { $0.id == id && $0.whyNot == nil }?.id
    }

    // MARK: Changes

    public mutating func setAddress(_ text: String) {
        address = text
        follow()
    }

    /// Ignored for a Mac that can't be chosen.
    public mutating func choose(_ id: String) {
        guard choosable.contains(where: { $0.id == id }) else { return }
        chosen = id
        follow()
    }

    public mutating func setFolder(_ text: String) {
        folderFollows = text.isEmpty || text == followedFolder
        folder = text
    }

    public mutating func setName(_ text: String) {
        nameFollows = text.isEmpty || text == followedName
        name = text
    }

    private mutating func follow() {
        if folderFollows { folder = followedFolder }
        if nameFollows { name = followedName }
    }

    /// The repository's name, while the address is one MacMosh takes.
    private var followedName: String {
        addressProblem == nil ? RepositoryAddress.deskName(of: sentAddress) : ""
    }

    /// The chosen Mac's projects folder (or the New desk form's default) and the repository's name; empty while the
    /// address gives no name.
    private var followedFolder: String {
        let derived = followedName
        guard !derived.isEmpty else { return "" }
        return DeskFlow.join(chosenMac?.projectsFolder ?? NewDeskForm.Words.projectsFolderDefault, derived)
    }

    // MARK: What is sent

    public var sentAddress: String { RepositoryAddress.trimmed(address) }
    public var sentFolder: String { Self.cleaned(folder: folder) }

    /// Spaces at either end dropped with `trimmingCharacters(in: .whitespaces)`, as NewDeskForm.folderPath does, then
    /// trailing "/" dropped while more than one character is left. Used by DeskFlow for --folder too.
    public static func cleaned(folder: String) -> String {
        var path = Substring(folder.trimmingCharacters(in: .whitespaces))
        while path.count > 1 && path.hasSuffix("/") { path = path.dropLast() }
        return String(path)
    }

    /// The folder rule on a cleaned folder; nil when it is fine. Used by DeskFlow too.
    public static func folderRule(_ cleaned: String) -> String? {
        if cleaned.isEmpty { return Words.typeTheFolder }
        if DeskNameRule.hasTabOrNewline(cleaned) { return Words.tabOrNewLine }
        if !(cleaned.hasPrefix("/") || cleaned == "~" || cleaned.hasPrefix("~/")) { return NewDeskForm.Words.typeAFullPath }
        if cleaned == "~" || cleaned == "/" { return Words.notTheHomeFolder }
        if cleaned.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) { return Words.dotParts }
        return nil
    }

    // MARK: What it shows

    public var chosenMac: Mac? { chosen.flatMap { id in macs.first { $0.id == id } } }

    public var addressProblem: String? { RepositoryAddress.problem(sentAddress) }
    /// The help line while the field is empty or the address is fine, else why it is refused.
    public var addressLine: String { addressLineIsProblem ? addressProblem ?? Words.repositoryHelp : Words.repositoryHelp }
    public var addressLineIsProblem: Bool { !sentAddress.isEmpty && addressProblem != nil }

    /// "A new folder on Attic. It must not exist yet.", and nothing while no Mac is chosen (Planner's choice).
    public var cloneIntoHelp: String { chosenMac.map { Words.cloneIntoHelp($0.name) } ?? "" }

    public var folderProblem: String? { Self.folderRule(sentFolder) }
    public var folderLine: String { folderLineIsProblem ? folderProblem ?? cloneIntoHelp : cloneIntoHelp }
    /// Not while the address is refused: then only the address is wrong, as with the name's line.
    public var folderLineIsProblem: Bool { !sentAddress.isEmpty && addressProblem == nil && folderProblem != nil }

    /// Checked against the chosen Mac's desks; with none chosen, against none.
    public var nameProblem: String? {
        DeskNameRule.problem(name, taken: chosenMac?.takenNames ?? [], workhorse: chosenMac?.name ?? "")
    }

    /// As NewDeskForm.nameLine, except that an empty name says `giveAName` while the address is accepted but gives no
    /// name: then Make desk is off, and this line says why (Planner's choice).
    public var nameLine: String { nameLineIsProblem ? nameProblem ?? NewDeskForm.Words.nameHelp : NewDeskForm.Words.nameHelp }
    public var nameLineIsProblem: Bool {
        if name.isEmpty { return !sentAddress.isEmpty && addressProblem == nil }
        return nameProblem != nil
    }

    /// Why Make desk is off: the address, the Mac, the folder and the name, in that order.
    public var problems: [String] {
        [addressProblem, chosen == nil ? Words.chooseAMacFirst : nil, folderProblem, nameProblem].compactMap { $0 }
    }

    public var canMake: Bool { problems.isEmpty }

    /// The line beside Make desk: paste first while the address is empty, else choose a Mac while none is chosen.
    public var makeReason: String? {
        if sentAddress.isEmpty { return RepositoryAddress.Words.pasteFirst }
        if chosen == nil { return Words.chooseAMacFirst }
        return nil
    }

    /// What Make desk sends, or nil while it is off: the first window named after the desk, no command, the desk
    /// comes back after a restart and is removed when its last shell exits.
    public var request: NewDeskRequest? {
        guard canMake else { return nil }
        return NewDeskRequest(name: name, folder: sentFolder, reopen: true, keep: false, permanent: false, command: nil,
                              firstWindow: .deskName, firstWindowAfterDesk: false, clone: sentAddress)
    }
}
