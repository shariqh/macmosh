import Foundation

/// What the Mac's script refused after Clone was pressed, when one field of the form can say it: the folder to clone
/// into is already there (exit 8), or git isn't installed (exit 9). `DeskFlow` sets it on its result.
public enum CloneRefusal: Sendable, Equatable {
    case folderExists, gitMissing
}

/// The window's Clone Repository form (issue #218, design section 5): every rule and every word of it, with no view.
/// It is a snapshot of the saved remote Macs' last checks, made when the form opens; Clone reads the chosen Mac's check
/// again and `DeskFlow` checks the gate and the script's version before any ssh.
///
/// The owner's rule of 1 December 2026, "far fewer words": a short label per field, example text in the empty
/// fields, a pop-up for the Mac, and a message only when something is wrong, one short red line under the field it is
/// about. The sentences the terminal prints (`RepositoryAddress.Words`, `DeskFormat`, `folderRule`) are unchanged.
public struct RepositoryDeskForm: Sendable, Equatable, Identifiable {
    public enum Words {
        public static let title = "Clone Repository"
        public static let button = "Clone Repository…"
        public static let repository = "Repository"
        public static let mac = "Mac"
        public static let folder = "Folder"
        public static let name = "Name"
        public static let openInATab = "Open in a tab"
        public static let cancel = "Cancel"
        public static let clone = "Clone"
        /// What the Clone button reads while the desk is made.
        public static let cloning = "Cloning…"
        /// The grey example text inside the empty fields.
        public static let repositoryExample = "https://github.com/owner/repo.git"
        public static let folderExample = "~/Development/repo"
        public static let nameExample = "repo"
        /// Every word the form shows while nothing is wrong, in the order it shows them.
        public static let shown = [title, repository, mac, folder, name, openInATab, cancel, clone]
        public static let examples = [repositoryExample, folderExample, nameExample]

        public static let chooseAMacFirst = "Choose a remote Mac first."
        public static let typeTheFolder = "Type the folder to clone into."
        public static let notTheHomeFolder = "Clone into needs a new folder, not the home folder or /."
        public static let tabOrNewLine = "A path can't contain a tab or a new line."
        public static let dotParts = "A folder can't have . or .. as one of its parts."
        public static let giveAName = "Give the desk a name."

        // Why a Mac can't be chosen: two or three plain words after its name in the pop-up.
        public static let needsUpdate = "needs update"
        public static let locked = "locked"
        public static let checking = "checking"
        public static let waitingForLogin = "waiting for login"
        public static let cantVerify = "can't verify"
        public static let cantReach = "can't reach"
        public static let notPaired = "not paired"
        public static let keyUnusable = "key unusable"
        public static let needsSetup = "needs setup"
        public static let cantReadStatus = "can't read status"
        public static let deskServerOff = "desk server off"
        public static let needsTmux = "needs tmux"
    }

    /// The messages: one short red line under the field it is about, and only while something is wrong. The long
    /// sentences the terminal prints for the same things are `Words`, `RepositoryAddress.Words` and `DeskFormat`.
    public enum Message {
        public static let removeThePassword = "Remove the password from the address."
        public static let notAnAddress = "Not a repository address."
        public static let removeTheSpaces = "Remove the spaces from the address."
        public static let addressDash = "An address can't start with -."
        public static let userAndHostDash = "The user and host can't start with -."
        public static let folderExists = "That folder already exists."
        public static let typeAFolder = "Type a folder."
        public static let notTheHomeFolder = "Use a new folder, not ~ or /."
        public static let startThePath = "Start the path with / or ~."
        public static let noTabInAPath = "Remove the tab or new line."
        public static let removeDots = "Remove . or .. from the path."
        public static let typeAName = "Type a name."
        public static let nameCharacters = "Use letters, digits, - and _ only."
        public static let nameDash = "A name can't start with -."
        /// "Git isn't installed on Attic."
        public static func gitMissing(_ mac: String) -> String { "Git isn't installed on \(mac)." }

        /// The short sentence for an address the rule refuses (`RepositoryAddress.problem`), found by the rule's own
        /// sentence; one this lacks is shown as the rule says it.
        static func address(_ problem: String) -> String {
            switch problem {
            case RepositoryAddress.Words.userInHTTPS, RepositoryAddress.Words.passwordInSSH: return removeThePassword
            case RepositoryAddress.Words.shape: return notAnAddress
            case RepositoryAddress.Words.invisible: return removeTheSpaces
            case RepositoryAddress.Words.leadingDash: return addressDash
            case RepositoryAddress.Words.dashedPart: return userAndHostDash
            default: return problem
            }
        }

        /// The short sentence for a folder `folderRule` refuses.
        static func folder(_ problem: String) -> String {
            switch problem {
            case Words.typeTheFolder: return typeAFolder
            case Words.notTheHomeFolder: return Message.notTheHomeFolder
            case NewDeskForm.Words.typeAFullPath: return startThePath
            case Words.tabOrNewLine: return noTabInAPath
            case Words.dotParts: return removeDots
            default: return problem
            }
        }

        /// The short sentence for a name `DeskNameRule.problem` refuses; "<Mac> already has a desk called <name>." is
        /// short already and stays.
        static func name(_ problem: String) -> String {
            switch problem {
            case Words.giveAName: return typeAName
            case DeskFormat.nameRule: return nameCharacters
            case DeskFormat.noLeadingDash: return nameDash
            default: return problem
            }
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
        /// nil when it can be chosen; else two or three plain words, shown after its name in the pop-up.
        public let whyNot: String?

        public init(check: CheckResult?, saved: Workhorse) {
            id = saved.id
            name = saved.name
            projectsFolder = saved.projectsFolder.flatMap { $0.isEmpty ? nil : $0 }
            takenNames = check.map(DeskNameRule.taken) ?? []
            guard let check else { whyNot = Words.checking; return }
            switch check.state {
            case .ready:
                let version = check.status?.scriptVersion ?? ""
                whyNot = HostInstaller.isAtLeast(version, DeskFlow.cloneNeeds) ? nil : Words.needsUpdate
            case .waitingForLogin: whyNot = Words.waitingForLogin
            case .locked: whyNot = Words.locked
            case .cantVerify: whyNot = Words.cantVerify
            case .cantReach: whyNot = Words.cantReach
            case .notSetUp(let problem):
                switch problem {
                case .notPaired: whyNot = Words.notPaired
                case .identityUnusable: whyNot = Words.keyUnusable
                case .hostScriptMissing: whyNot = Words.needsSetup
                case .hostScriptOutdated, .newerScript: whyNot = Words.needsUpdate
                case .unreadableReport: whyNot = Words.cantReadStatus
                case .deskServerDown: whyNot = Words.deskServerOff
                case .tmuxMissing: whyNot = Words.needsTmux
                }
            }
        }

        /// What the pop-up's line reads: the name, and after it why it can't be chosen.
        public var menuTitle: String { whyNot.map { "\(name) · \($0)" } ?? name }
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
    /// What the Mac's script refused after Clone, shown under the field it is about until that field changes.
    public private(set) var refusal: CloneRefusal?
    /// Folder and Name follow the address and the chosen Mac until the person edits them; cleared, they follow again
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
        if refusal == .folderExists { refusal = nil }
        follow()
    }

    /// Ignored for a Mac that can't be chosen.
    public mutating func choose(_ id: String) {
        guard choosable.contains(where: { $0.id == id }) else { return }
        chosen = id
        refusal = nil
        follow()
    }

    public mutating func setFolder(_ text: String) {
        if refusal == .folderExists { refusal = nil }
        folderFollows = text.isEmpty || text == followedFolder
        folder = text
    }

    public mutating func setName(_ text: String) {
        nameFollows = text.isEmpty || text == followedName
        name = text
    }

    /// The Mac's script refused Clone; its words show under the field they are about.
    public mutating func refuse(_ why: CloneRefusal) { refusal = why }

    /// Clone is pressed again: the last refusal no longer stands.
    public mutating func clearRefusal() { refusal = nil }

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
    /// Nothing while the field is empty; else why the address is refused, in the short words.
    public var addressMessage: String? {
        guard !sentAddress.isEmpty, let problem = addressProblem else { return nil }
        return Message.address(problem)
    }

    /// Only what the Mac's script said after Clone: no git. A Mac not chosen yet has no message, as the pop-up is
    /// the one thing the person has not touched.
    public var macMessage: String? {
        guard refusal == .gitMissing, let mac = chosenMac else { return nil }
        return Message.gitMissing(mac.name)
    }

    public var folderProblem: String? { Self.folderRule(sentFolder) }
    /// The folder that is there (the Mac's answer), else what is wrong with a folder that is typed. An empty folder
    /// says so only once the address is accepted: until then nobody has left it empty.
    public var folderMessage: String? {
        if refusal == .folderExists { return Message.folderExists }
        guard let problem = folderProblem else { return nil }
        if sentFolder.isEmpty && !(!sentAddress.isEmpty && addressProblem == nil) { return nil }
        return Message.folder(problem)
    }

    /// Checked against the chosen Mac's desks; with none chosen, against none.
    public var nameProblem: String? {
        DeskNameRule.problem(name, taken: chosenMac?.takenNames ?? [], workhorse: chosenMac?.name ?? "")
    }

    /// An empty name says `typeAName` only while the address is accepted but gives no name: then Clone is off, and
    /// this says why (Planner's choice). Any other empty name is one nobody has touched.
    public var nameMessage: String? {
        if name.isEmpty { return !sentAddress.isEmpty && addressProblem == nil ? Message.typeAName : nil }
        return nameProblem.map(Message.name)
    }

    /// Every message the form shows now, top to bottom.
    public var messages: [String] { [addressMessage, macMessage, folderMessage, nameMessage].compactMap { $0 } }

    /// Why Clone is off: the address, the Mac, the folder and the name, in that order.
    public var problems: [String] {
        [addressProblem, chosen == nil ? Words.chooseAMacFirst : nil, folderProblem, nameProblem].compactMap { $0 }
    }

    public var canMake: Bool { problems.isEmpty }

    /// Why Clone is off while the address is empty or no Mac is chosen. The window shows no line for it; the runner
    /// uses it if a Clone is sent anyway.
    public var makeReason: String? {
        if sentAddress.isEmpty { return RepositoryAddress.Words.pasteFirst }
        if chosen == nil { return Words.chooseAMacFirst }
        return nil
    }

    /// What Clone sends, or nil while it is off: the first window named after the desk, no command, the desk
    /// comes back after a restart and is removed when its last shell exits.
    public var request: NewDeskRequest? {
        guard canMake else { return nil }
        return NewDeskRequest(name: name, folder: sentFolder, reopen: true, keep: false, permanent: false, command: nil,
                              firstWindow: .deskName, firstWindowAfterDesk: false, clone: sentAddress)
    }
}
