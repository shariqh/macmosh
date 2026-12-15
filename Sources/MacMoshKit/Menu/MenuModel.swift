import Foundation

/// What clicking a menu line does. The arguments are for the `macmosh` command.
public enum MenuAction: Sendable, Equatable {
    case tab([String])               // macmosh arguments to run in a new terminal tab
    /// Several lists of macmosh arguments, each run in a new terminal tab of its own, in order (menu design 6.2).
    case tabs([[String]])
    /// Bring the tab MacMosh labelled `label` to the front; when that tab has gone, run `orOpen` in a new
    /// terminal tab instead (menu design 6.2 and 8.4).
    case focus(label: String, orOpen: [String])
    case run([String])               // macmosh arguments to run in the background, then check again
    case refresh
    /// Look step 7 (issue 200): the MacMosh window shows that Mac's page. A state line does this.
    case showPage(workhorse: String)
    case none

    /// Every word the action hands on: each macmosh argument of every tab, and a focus action's label.
    /// The plain-words rule (`PlainWords`) holds for each of them.
    public var words: [String] {
        switch self {
        case .tab(let arguments), .run(let arguments): return arguments
        case .tabs(let list): return list.flatMap { $0 }
        case .focus(let label, let orOpen): return [label] + orOpen
        case .showPage(let id): return [id]
        case .refresh, .none: return []
        }
    }

    /// The id of the Mac whose page the action shows (`showPage`); nil for every other action.
    public var shownPage: String? {
        if case .showPage(let id) = self { return id }
        return nil
    }
}

/// One line of the menu flattened (`MenuEntry.flatten`).
public struct MenuItem: Sendable, Equatable {
    public var title: String
    public var action: MenuAction
    public var indent: Int
    public var isSeparator: Bool
    /// This line is drawn as a row that opens a submenu; its action, if any, is the row's primary action.
    public var opensSubmenu: Bool
    /// This line is inside a submenu, not at the menu's top level.
    public var inSubmenu: Bool
    /// The picture in front of the words (look step 7, issue 200).
    public var mark: MenuMark?
    /// Drawn in the secondary text colour (look step 7).
    public var isDimmed: Bool

    public init(title: String, action: MenuAction, indent: Int, isSeparator: Bool,
                opensSubmenu: Bool = false, inSubmenu: Bool = false, mark: MenuMark? = nil, isDimmed: Bool = false) {
        self.title = title
        self.action = action
        self.indent = indent
        self.isSeparator = isSeparator
        self.opensSubmenu = opensSubmenu
        self.inSubmenu = inSubmenu
        self.mark = mark
        self.isDimmed = isDimmed
    }

    static func line(_ title: String, _ action: MenuAction = .none, indent: Int = 1) -> MenuItem {
        MenuItem(title: title, action: action, indent: indent, isSeparator: false)
    }

}

/// One workhorse's answer, or the news that it hadn't answered when the time ran out.
public enum Gathered: Sendable, Equatable {
    case checked(CheckResult)
    case stillChecking(Workhorse)
}

/// Words that are safe as arguments of a menu action: letters, digits and `@%+=:,./_-`. A later
/// task's `macmosh open` refuses anything else, and the menu passes them on without quoting.
public enum PlainWords {
    private static let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@%+=:,./_-")

    public static func isPlain(_ word: String) -> Bool {
        !word.isEmpty && word.allSatisfy { allowed.contains($0) }
    }
}

/// The menu as a tree of entries, and the lines it flattens to, from what the checks found. Built
/// for the native menu-bar app. Wording that exists already comes from `StatusFormat`.
public enum MenuModel {
    /// The icon for one state. A different shape for each (design 5.1), so it reads in a monochrome menu bar.
    public static func symbol(for state: WorkhorseState) -> String {
        switch state {
        case .cantVerify: return "exclamationmark.triangle"
        case .locked: return "lock.circle"
        case .waitingForLogin: return "person.crop.circle.badge.questionmark"
        case .cantReach: return "wifi.slash"
        case .notSetUp: return "wrench.and.screwdriver"
        case .ready(let signIns): return signIns ? "checkmark.circle" : "exclamationmark.circle"
        }
    }

    /// No workhorses at all.
    static let noWorkhorsesSymbol = "plus.circle"
    /// Workhorses are listed but none has answered yet.
    static let stillCheckingSymbol = "ellipsis.circle"

    /// The state that most needs the person, in this order: Can't verify it, Locked, Waiting for
    /// login, Can't reach it, Not set up, Ready with sign-ins off, Ready. nil for no states.
    /// When two are equally urgent, the earlier one in the list wins.
    public static func mostUrgent(_ states: [WorkhorseState]) -> WorkhorseState? {
        var best: (rank: Int, state: WorkhorseState)?
        for state in states {
            let r = rank(state)
            if best == nil || r < best!.rank { best = (r, state) }
        }
        return best?.state
    }

    private static func rank(_ state: WorkhorseState) -> Int {
        switch state {
        case .cantVerify: return 0
        case .locked: return 1
        case .waitingForLogin: return 2
        case .cantReach: return 3
        case .notSetUp: return 4
        case .ready(let signIns): return signIns ? doesNotNeedYou : 5
        }
    }

    /// `waitingForDeskServer` names the workhorses that have just been logged in to: one of them
    /// whose desk server is down shows the wait instead of the fix, and adds nothing to the icon,
    /// as "Still checking…" adds nothing. `now` and `timeZone` shape the time in "Last seen 14:02"; a test fixes them.
    /// `tabs` are this Mac's live tab records and where its tabs open: with them, a desk past
    /// `WindowLinesGate` gets a line per window (issue #124), and `now` also dates the records.
    /// `updateFailed` names the remote Macs whose script update failed (issue #253): a plainly Ready one says
    /// "Needs an update" on its line (`macLine`); the order and the icon do not read it.
    public static func build(_ gathered: [Gathered], waitingForDeskServer: Set<String> = [],
                             tabs: TabsOnThisMac = TabsOnThisMac(), updateFailed: Set<String> = [],
                             now: Date = Date(), timeZone: TimeZone = .current) -> MenuLines {
        if gathered.isEmpty {
            return MenuLines(symbol: noWorkhorsesSymbol, entries: [
                MenuEntry(id: "top:none", title: "No remote Macs yet"),
                .button(ButtonRules.addAMac, under: "top"),
            ])
        }

        // One line per Mac, one after the other with no separator between them (look step 7, the sketch the owner
        // approved on 30 November 2026): a Mac's name has no mark's room in front, its desks have.
        var entries: [MenuEntry] = []
        var states: [WorkhorseState] = []
        for index in menuOrder(gathered, waitingForDeskServer: waitingForDeskServer) {
            switch gathered[index] {
            case .checked(let result):
                let block = WorkhorseBlock.of(result, waitingForDeskServer: waitingForDeskServer, now: now,
                                              timeZone: timeZone, tabs: tabs)
                if block.kind != .waitingForDeskServer { states.append(result.state) }
                entries.append(self.entry(for: block, state: result.state, workhorse: result.workhorse,
                                          needsUpdate: updateFailed.contains(result.workhorse.id)))
            case .stillChecking(let w):
                entries.append(self.entry(for: .stillChecking(w), state: nil, workhorse: w))
            }
        }
        entries.append(.separator(id: "top:sep1"))
        entries.append(.button(ButtonRules.addAMac, under: "top"))
        entries.append(.button(ButtonRules.checkNow, under: "top"))
        return MenuLines(symbol: symbol(forAll: states), entries: entries)
    }

    /// The menu's order of `gathered`, as indexes (look step 7, issue 200): by rank, then saved order. A Mac needs
    /// you when it answered in any state but plain Ready: Can't verify it 0, Locked 1, Waiting for login 2, Can't
    /// reach it 3, any "not set up" 4, Ready with sign-ins off 5 (`mostUrgent`'s order). Ready, Still checking… and
    /// Waiting for the desk server are 6. So when a Mac needs you, the first Mac in the menu is the one whose state
    /// the menu-bar picture shows (`symbol(forAll:)` picks the lowest rank, the earlier on a tie). The window's
    /// sidebar keeps the saved order.
    public static func menuOrder(_ gathered: [Gathered], waitingForDeskServer: Set<String> = []) -> [Int] {
        let ranks = gathered.map { entry -> Int in
            guard case .checked(let r) = entry, !WorkhorseBlock.isWaitingForDeskServer(r, waitingForDeskServer)
            else { return doesNotNeedYou }
            return rank(r.state)
        }
        return gathered.indices.sorted { (ranks[$0], $0) < (ranks[$1], $1) }
    }

    /// The rank of plain Ready, Still checking… and the wait for the desk server: none of them needs you.
    private static let doesNotNeedYou = 6

    /// The menu's icon for the states of the workhorses that answered (a workhorse still being checked,
    /// or waiting for its desk server, adds nothing): the most urgent one's, or "Still checking" for none.
    public static func symbol(forAll states: [WorkhorseState]) -> String {
        mostUrgent(states).map(symbol(for:)) ?? stillCheckingSymbol
    }

    // MARK: One workhorse

    /// Under "Waiting for the desk server". Every clause is true when it is shown (issue #88).
    static let waitingForDeskServerHint = WorkhorseBlock.waitingForDeskServerHint

    /// One Mac's line (look step 7 after the owner's look, 30 November 2026, issue 200): its words and mark are
    /// `macLine`'s, and a click on it shows that Mac's page in the window. A Ready Mac's line, sign-ins on or off,
    /// opens a submenu of the lines used rarely (issue #107) and has its desks and New desk… under it at the top
    /// level. Every other line is that one line: its explanation, its own buttons and the checklist are on the Mac's
    /// page (`WorkhorsePage`), not in the menu.
    private static func entry(for block: WorkhorseBlock, state: WorkhorseState?, workhorse: Workhorse,
                              needsUpdate: Bool = false) -> MenuEntry {
        let id = "wh:\(workhorse.id)", page = MenuAction.showPage(workhorse: workhorse.id)
        let line = macLine(name: workhorse.name, block: block, state: state, needsUpdate: needsUpdate)
        guard block.kind == .ready else {
            return MenuEntry(id: id, title: line.title, action: page, mark: line.mark, spoken: line.spoken)
        }
        var children = block.desks.map { deskEntry(workhorse: workhorse.id, $0) }
        if let newDesk = block.newDesk {
            var entry = MenuEntry.button(newDesk, under: id)
            entry.mark = .room
            children.append(entry)
        }
        return MenuEntry(id: id, title: line.title, action: page, submenu: headlineSubmenu(block, under: id),
                         children: children, mark: line.mark, spoken: line.spoken)
    }

    /// Share screen, a laptop's lid-closed switch, Restart…; then "Running hot" when hot (issue #91), the summary,
    /// one fact per line (issue #124: the single line was cut in the middle on a small screen), the glance, one part
    /// per line (issue #135), and the home-address light, as text; then the checklist. A separator between each group
    /// that has lines.
    private static func headlineSubmenu(_ block: WorkhorseBlock, under id: String) -> [MenuEntry] {
        // A fixed id, so the summary's ids stay the same whether heat comes or goes.
        var texts: [MenuEntry] = block.hotFact.map { [MenuEntry(id: "\(id):hot", title: $0)] } ?? []
        texts += block.summaryFacts.enumerated().map { i, fact in
            MenuEntry(id: "\(id):summary:\(i + 1)", title: fact)
        }
        // Numbered on their own, so the summary's ids stay the same whether a glance is there or not.
        texts += block.glanceParts.enumerated().map { i, part in
            MenuEntry(id: "\(id):glance:\(i + 1)", title: part)
        }
        if let reachable = block.homeReachable {
            texts.append(MenuEntry(id: "\(id):home", title: WorkhorseBlock.homeLine(reachable)))
        }
        let groups = [block.rareButtons.map { MenuEntry.button($0, under: id) }, texts,
                      [.button(block.checklist, under: id)]]
        return joined(groups.filter { !$0.isEmpty }, under: id)
    }

    /// The groups with a separator between each two, numbered `<id>:sep1`, `<id>:sep2`, ….
    private static func joined(_ groups: [[MenuEntry]], under id: String) -> [MenuEntry] {
        var lines: [MenuEntry] = []
        for (i, group) in groups.enumerated() {
            if i > 0 { lines.append(.separator(id: "\(id):sep\(i)")) }
            lines += group
        }
        return lines
    }

    /// A desk's row (`ButtonRules.desks` says which desks have one) opens it when clicked (its primary
    /// action), and opens its submenu when the pointer rests on it. Since look step 7 (issue 200) the row says the
    /// desk's name alone, with the green dot while it is open in a tab and its name grey while it is closed
    /// (`deskLine`); the words its row said after the name are its submenu's first line, which does nothing, then a
    /// separator; then Open <desk>, New window, and Rename… and Remove….
    private static func deskEntry(workhorse id: String, _ desk: DeskLine) -> MenuEntry {
        let deskID = "desk:\(id):\(desk.name)"
        if let windows = desk.windows { return deskEntry(deskID, desk, windows) }
        let about = desk.session.map { deskAbout($0, kept: desk.isKept, permanent: desk.isPermanent) } ?? "closed"
        let asksFirst: Set = ["rename", "remove"]
        let groups = [[MenuEntry(id: "\(deskID):about", title: about)],
                      desk.buttons.filter { !asksFirst.contains($0.key) }.map { .button($0, under: deskID) },
                      desk.buttons.filter { asksFirst.contains($0.key) }.map { .button($0, under: deskID) }]
        return deskLine(deskID, desk, open: (desk.session?.attached ?? 0) > 0,
                        action: ButtonRules.connect(workhorse: id, desk: desk.name), submenu: joined(groups, under: deskID))
    }

    /// A desk past `WindowLinesGate` (issue #124): its row does what its submenu's first line does, and the submenu is
    /// what its row said after the name (look step 7), that first line, the window lines, New window in a tab of its
    /// own and Name a window… when there is one (issue 144), Rename… and Remove…, then the flags as grey text. A
    /// separator between each group that has lines.
    private static func deskEntry(_ deskID: String, _ desk: DeskLine, _ windows: DeskWindows) -> MenuEntry {
        func lines(_ buttons: [ActionButton]) -> [MenuEntry] { buttons.map { .button($0, under: deskID) } }
        var last = lines(desk.buttons.filter { ["rename", "remove"].contains($0.key) })
        if let flags = windows.flags { last.append(MenuEntry(id: "\(deskID):flags", title: flags)) }
        let adding = (windows.newWindow.map { [$0] } ?? []) + desk.buttons.filter { $0.key == ButtonRules.nameWindowKey }
        let about = desk.isOpen ? String(windows.title.dropFirst(desk.name.count + 3)) : "closed"
        let groups = [[MenuEntry(id: "\(deskID):about", title: about)], lines([windows.first]), lines(windows.windows),
                      lines(adding), last]
        return deskLine(deskID, desk, open: windows.tabs > 0, action: windows.first.action,
                        submenu: joined(groups.filter { !$0.isEmpty }, under: deskID))
    }

    /// A desk's row: its name, the green dot while it is open in at least one tab (`open`) and the dot's room
    /// otherwise, its name grey while it is closed, and what VoiceOver says for it.
    private static func deskLine(_ deskID: String, _ desk: DeskLine, open: Bool, action: MenuAction,
                                 submenu: [MenuEntry]) -> MenuEntry {
        let mark: MenuMark = open ? .openInTab : .room
        return MenuEntry(id: deskID, title: desk.name, action: action, submenu: submenu, mark: mark,
                         isDimmed: !desk.isOpen, spoken: deskSpoken(desk.name, mark: mark, closed: !desk.isOpen))
    }

    /// What an open desk's row said in its brackets before look step 7, now its submenu's first line:
    /// `2 windows: zsh, vim, kept running, permanent, open in 1 tab`.
    private static func deskAbout(_ desk: HostStatus.Desk, kept: Bool, permanent: Bool) -> String {
        var inside = desk.windowCount == 1 ? "1 window" : "\(desk.windowCount) windows"
        let names = desk.windows.map(\.name).filter { !$0.isEmpty }
        if !names.isEmpty { inside += ": " + names.joined(separator: ", ") }
        if kept { inside += ", kept running" }
        if permanent { inside += ", permanent" }
        if desk.attached > 0 {
            inside += ", open in " + (desk.attached == 1 ? "1 tab" : "\(desk.attached) tabs")
        }
        return inside
    }
}
