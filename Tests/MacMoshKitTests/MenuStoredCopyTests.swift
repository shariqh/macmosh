import Foundation
import Testing
@testable import MacMoshKit

/// What the menu shows, kept in `Fixtures/menu/every-sample-menu.txt`. Every case of
/// `everySampleMenu()`, then every case of `moreSampleMenus()`, must give exactly those lines: the same
/// symbol, and for each line the same title, indent, action, separator, and place in or out of a submenu.
/// `Fixtures/menu/step-1-menu.txt` keeps the menu as it was before any line opened a submenu (issue
/// #108); issue #107 changed only the Ready blocks, and every action is still there.
@Suite struct MenuStoredCopyTests {
    @Test func everySampleMenuIsTheStoredCopy() throws {
        let stored = try storedMenus()
        let now = everySampleMenu() + moreSampleMenus()
        #expect(everySampleMenu().count == 11)
        #expect(stored.count == 11 + moreSampleMenus().count)
        #expect(now.count == stored.count)
        for (i, (want, got)) in zip(stored, now).enumerated() {
            #expect(got.symbol == want.symbol, "menu \(i)")
            #expect(got.items.count == want.items.count, "menu \(i)")
            for (j, (w, g)) in zip(want.items, got.items).enumerated() {
                #expect(g == w, "menu \(i), line \(j)")
            }
        }
    }

    /// The menus with a line per window (issue #124), kept in `Fixtures/menu/windows-menu.txt`.
    @Test func everyWindowSampleMenuIsTheStoredCopy() throws {
        let stored = try storedMenus("menu/windows-menu.txt")
        let now = windowSampleInputs().map(\.menu)
        #expect(stored.count == now.count)
        for (i, (want, got)) in zip(stored, now).enumerated() {
            #expect(got.symbol == want.symbol, "menu \(i)")
            #expect(got.items.count == want.items.count, "menu \(i)")
            for (j, (w, g)) in zip(want.items, got.items).enumerated() {
                #expect(g == w, "menu \(i), line \(j)")
            }
        }
    }

    /// Issue 144 changed the stored copy by one line only: with Attic's script at 0.10.0 the menus are the stored
    /// copy without its `Name a window…` lines, and there is one such line for each open desk of Attic's that
    /// passes `WindowNameGate`, right after its New window line.
    @Test func theWindowSampleMenusChangedOnlyByTheNameAWindowLine() throws {
        let stored = try storedMenus("menu/windows-menu.txt")
        let older = windowSampleInputs(version: "0.10.0").map(\.menu)
        #expect(stored.count == older.count)
        var added = 0
        for (i, (want, got)) in zip(stored, older).enumerated() {
            let kept = want.items.filter { $0.title != "Name a window…" }
            added += want.items.count - kept.count
            #expect(got.items == kept, "menu \(i)")
            for (j, item) in want.items.enumerated() where item.title == "Name a window…" {
                #expect(j > 0 && want.items[j - 1].title == "New window", "menu \(i), line \(j)")
                guard case .tab(let args) = item.action else { Issue.record("menu \(i), line \(j)"); continue }
                #expect(args.count == 4 && args[0] == "desk" && args[1] == "name-window" && args[2] == "attic")
            }
        }
        // Five open desks in each of cases 0, 1, 3, 4 and 5; none in case 2 (0.7.0) and none for Spare.
        #expect(added == 25)
    }

    /// The format reads back what it writes, for every kind of action.
    @Test func theStoredFormatReadsBackEveryAction() throws {
        let menus = everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu)
        let text = storedText(menus)
        let back = try storedMenus(text: text)
        #expect(back.map(\.items) == menus.map(\.items))
        #expect(back.map(\.symbol) == menus.map(\.symbol))
        #expect(try storedAction("tabs connect a b --window @1 | connect a b --window @2")
                == .tabs([["connect", "a", "b", "--window", "@1"], ["connect", "a", "b", "--window", "@2"]]))
        #expect(try storedAction("focus 0123abcd connect a b --window @1")
                == .focus(label: "0123abcd", orOpen: ["connect", "a", "b", "--window", "@1"]))
        #expect(try storedAction("page spare") == .showPage(workhorse: "spare")
                && storedWords(.showPage(workhorse: "spare")) == "page spare")
    }

    @Test func theStoredCopyCoversEveryKindOfLine() throws {
        let items = try (storedMenus() + storedMenus("menu/windows-menu.txt")).flatMap(\.items)
        #expect(items.contains { $0.isSeparator })
        #expect(items.contains { $0.action == .refresh })
        #expect(items.contains { if case .tab = $0.action { return true }; return false })
        #expect(items.contains { if case .run = $0.action { return true }; return false })
        #expect(items.contains { if case .tabs = $0.action { return true }; return false })
        #expect(items.contains { if case .focus = $0.action { return true }; return false })
        #expect(Set(items.map(\.indent)) == [0, 1, 2])
        // Changed for look step 7 (issue 200): no row that opens a submenu runs nothing any more; the Ready state
        // line's row shows its Mac's page, and a desk's row opens the desk.
        #expect(!items.contains { $0.opensSubmenu && $0.action == .none })
        #expect(items.contains { $0.opensSubmenu && $0.action.shownPage != nil })
        #expect(items.contains { $0.opensSubmenu && $0.action != .none && $0.action.shownPage == nil })
        #expect(items.contains { $0.inSubmenu && $0.isSeparator })
        #expect(items.contains { $0.inSubmenu && !$0.isSeparator })
        #expect(items.contains { $0.action.shownPage != nil })
        // Look step 7 after the owner's look: every mark, and a grey line.
        for mark in MenuMark.allCases { #expect(items.contains { $0.mark == mark }, "\(mark)") }
        #expect(items.contains { $0.isDimmed })
    }

    /// Main's copy before issue #124 (`Fixtures/menu/s1-menu.txt`, kept as it was) is every sample's menu from
    /// before look step 7 (`Fixtures/menu/before-step-7-menu.txt`), line for line, but for one change made on
    /// purpose: the summary line in a Ready workhorse's submenu is drawn one fact per line, the same words split
    /// where the line joined them with " · ". None of these samples passes the gate for a line per window (an
    /// older script, or no window details), so nothing else may differ. This test keeps the history up to look
    /// step 7; `everyMenuIsItsCopyBeforeStep7WithOnlyStep7sChanges` carries it on from there.
    @Test func everyGatedOffMenuIsMainsCopyWithTheSummaryOneFactPerLine() throws {
        let main = try storedMenus("menu/s1-menu.txt")
        let now = try storedMenus("menu/before-step-7-menu.txt")
        #expect(main.count == now.count)
        var split = 0
        for (i, (was, menu)) in zip(main, now).enumerated() {
            #expect(menu.symbol == was.symbol, "menu \(i)")
            var want: [MenuItem] = []
            for item in was.items {
                let isSummary = item.inSubmenu && !item.isSeparator && item.action == .none
                    && (item.title.hasPrefix("Sign-ins working · ") || item.title.hasPrefix("Sign-ins off · "))
                guard isSummary else { want.append(item); continue }
                split += 1
                for fact in item.title.components(separatedBy: " · ") {
                    var line = item
                    line.title = fact
                    want.append(line)
                }
            }
            #expect(menu.items == want, "menu \(i)")
        }
        #expect(split == 8)
    }

    /// Every block that is not Ready (every other state, "Still checking…", "Waiting for the desk
    /// server", "No remote Macs yet") is exactly step 1's, line for line, in the menu from before look step 7
    /// (`Fixtures/menu/before-step-7-menu.txt`). A Ready block keeps its headline. This test keeps the history
    /// up to look step 7; `everyMenuIsItsCopyBeforeStep7WithOnlyStep7sChanges` carries it on from there.
    @Test func onlyTheReadyBlocksChangedSinceStep1() throws {
        let before = try storedMenus("menu/step-1-menu.txt")
        let now = try storedMenus("menu/before-step-7-menu.txt")
        #expect(before.count == now.count)
        var ready = 0, other = 0
        for (i, (was, menu)) in zip(before, now).enumerated() {
            #expect(menu.symbol == was.symbol, "menu \(i)")
            let wasBlocks = blocks(was.items), nowBlocks = blocks(menu.items)
            #expect(wasBlocks.count == nowBlocks.count, "menu \(i)")
            for (j, (w, n)) in zip(wasBlocks, nowBlocks).enumerated() {
                if isReady(w) {
                    ready += 1
                    #expect(n.first?.title == w.first?.title, "menu \(i), block \(j)")
                    #expect(n.first?.opensSubmenu == true, "menu \(i), block \(j)")
                } else {
                    other += 1
                    #expect(n == w, "menu \(i), block \(j)")
                }
            }
        }
        #expect(ready == 8)   // cases 0, 1, 13 and 14, and two each in 10 and 17
        #expect(other > 20)
    }

    /// Look step 7 (issue 200): every menu is its copy from before step 7, changed only as `step7` says.
    @Test func everyMenuIsItsCopyBeforeStep7WithOnlyStep7sChanges() throws {
        for (file, inputs) in [("menu/before-step-7-menu.txt", everySampleInput() + moreSampleInputs()),
                               ("menu/before-step-7-windows-menu.txt", windowSampleInputs())] {
            let before = try storedMenus(file)
            #expect(before.count == inputs.count && before.count > 0, "\(file)")
            for (i, (was, input)) in zip(before, inputs).enumerated() {
                #expect(input.menu.symbol == was.symbol, "\(file), menu \(i)")
                #expect(input.menu.items == step7(was.items, input), "\(file), menu \(i)")
            }
        }
    }

    /// Writes each copy's cases as the menu is now into the folder MACMOSH_RECORD_MENU_COPIES names, with no
    /// notes; nothing without it. The notes are put back by hand, with one saying what changed and why.
    @Test func recordTheCopiesWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["MACMOSH_RECORD_MENU_COPIES"], !folder.isEmpty else {
            return
        }
        let into = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        try storedText(everySampleMenu() + moreSampleMenus())
            .write(to: into.appendingPathComponent("every-sample-menu.txt"), atomically: true, encoding: .utf8)
        try storedText(windowSampleInputs().map(\.menu))
            .write(to: into.appendingPathComponent("windows-menu.txt"), atomically: true, encoding: .utf8)
    }

    /// Nothing the menu could do is lost: each case offers the same actions, with the same arguments, as
    /// in step 1. The desk's row and its `Open` line share one action, so the set is the same. Changed on purpose
    /// for look step 7 (issue 200), from `everyCaseOffersTheSameActionsAsInStep1`: each Mac's state line adds one
    /// action that shows its page, one per Mac in the menu's order, and nothing else is new. Changed on purpose again
    /// after the owner's look (30 November 2026): an action the menu no longer offers (the state's own buttons, and
    /// the checklist of a Mac that is not Ready) is on that Mac's page in the window, the board's button for it.
    /// A list that repeats a Mac's id (case 10) has one page for that id, so there the rule is not checked.
    @Test func everyCaseOffersStep1sActionsAndEachMacsPage() throws {
        let before = try storedMenus("menu/step-1-menu.txt")
        let inputs = everySampleInput() + moreSampleInputs()
        #expect(before.count == inputs.count)
        var onThePage = 0
        for (i, (was, input)) in zip(before, inputs).enumerated() {
            let wasActions = was.items.map(\.action).filter { $0 != .none }, now = allActions(input.menu.entries)
            #expect(now.filter { $0.shownPage != nil } == MenuModel.menuOrder(input.gathered, waitingForDeskServer:
                input.waitingForDeskServer).map { .showPage(workhorse: macID(input.gathered[$0])) }, "menu \(i)")
            let pages = boardFor(input).workhorses.flatMap(\.buttons).map(\.action)
            let ids = input.gathered.map(macID)
            for a in wasActions where !now.contains(a) {
                guard Set(ids).count == ids.count else { continue }
                #expect(pages.contains(BoardAction(a)), "menu \(i): \(a) is gone")
                onThePage += 1
            }
            for a in now where a.shownPage == nil { #expect(wasActions.contains(a), "menu \(i): \(a) is new") }
        }
        #expect(onThePage > 10)
    }
}

/// The lines split at each top-level separator: one block per workhorse, then the last lines.
private func blocks(_ items: [MenuItem]) -> [[MenuItem]] {
    var out: [[MenuItem]] = [[]]
    for item in items {
        if item.isSeparator && item.indent == 0 { out.append([]) } else { out[out.count - 1].append(item) }
    }
    return out
}

/// What look step 7 (issue 200) does to a menu from before it, case by case, as built after the owner's look
/// (30 November 2026). The lines are split at each top-level separator: with Macs, the first `gathered.count` blocks
/// are theirs in saved order and the next is the last lines. The Macs' blocks come in the menu's order
/// (`MenuModel.menuOrder`), one after the other with no separator between them, then one separator and the last lines.
/// In each block:
/// - the first line, `<name> · <state>`, shows that Mac's page: "<name> · Ready" becomes the name alone;
///   "<name> · Ready, sign-ins off" becomes "<name> · Sign-ins off" with the triangle; "Still checking…" and "Waiting
///   for the desk server" keep their words with no mark; every other state keeps its words with the triangle;
/// - the lines of its submenu stay; of the lines under it only the desks' rows (with their submenus) and New desk…
///   stay: the hint, the state's buttons and the checklist go (they are on the Mac's page);
/// - a desk's row says its name alone, with the dot when its words said it was in a tab, the dot's room otherwise,
///   and grey when closed; its submenu starts with those words ("closed" for a closed desk) and a separator;
/// - New desk… has the dot's room.
func step7(_ items: [MenuItem], _ input: SampleMenuInput) -> [MenuItem] {
    let n = input.gathered.count
    guard n > 0 else { return items }
    let all = blocks(items)
    let saved = Array(all.prefix(n)), foot = Array(all.dropFirst(n))
    var out: [MenuItem] = []
    for index in MenuModel.menuOrder(input.gathered, waitingForDeskServer: input.waitingForDeskServer) {
        let g = input.gathered[index], name = macName(g)
        var block = saved[index]
        guard !block.isEmpty else { continue }
        var head = block.removeFirst()
        let words = String(head.title.dropFirst(name.count + 3))
        head.action = .showPage(workhorse: macID(g))
        switch words {
        case "Ready": head.title = name
        case "Ready, sign-ins off": head.title = "\(name) · Sign-ins off"; head.mark = .attention
        case "Still checking…", "Waiting for the desk server": break
        default: head.mark = .attention
        }
        out.append(head)
        var i = 0
        while i < block.count, block[i].inSubmenu, block[i].indent == 1 { out.append(block[i]); i += 1 }
        while i < block.count {
            var line = block[i]
            i += 1
            if line.indent == 1 && line.opensSubmenu {
                let isWindows = line.title.contains(" · ")
                let deskName = String(line.title.split(separator: isWindows ? "·" : "(").first ?? "")
                    .trimmingCharacters(in: .whitespaces)
                let closed = line.title.hasSuffix(" (closed)")
                let about = closed ? "closed"
                    : isWindows ? String(line.title.dropFirst(deskName.count + 3))
                    : String(line.title.dropFirst(deskName.count + 2).dropLast())
                let inATab = ["open in", "in a tab", "in tabs"].contains { about.contains($0) }
                line.title = deskName
                line.mark = inATab ? .openInTab : .room
                line.isDimmed = closed
                out.append(line)
                out.append(MenuItem(title: about, action: .none, indent: 2, isSeparator: false, inSubmenu: true))
                out.append(MenuItem(title: "", action: .none, indent: 2, isSeparator: true, inSubmenu: true))
                while i < block.count, block[i].indent == 2 { out.append(block[i]); i += 1 }
            } else if line.indent == 1 && line.title == "New desk…" {
                line.mark = .room
                out.append(line)
            }
        }
    }
    out.append(MenuItem(title: "", action: .none, indent: 0, isSeparator: true))
    for (i, block) in foot.enumerated() {
        if i > 0 { out.append(MenuItem(title: "", action: .none, indent: 0, isSeparator: true)) }
        out += block
    }
    return out
}

private func isReady(_ block: [MenuItem]) -> Bool {
    guard let head = block.first, head.indent == 0 else { return false }
    return head.title.hasSuffix(" · Ready") || head.title.hasSuffix(" · Ready, sign-ins off")
}

/// Every action in a tree other than `.none`: rows, primary actions, submenu lines and the lines under them.
func allActions(_ entries: [MenuEntry]) -> [MenuAction] {
    entries.flatMap { e in
        (e.action == .none ? [] : [e.action]) + allActions(e.submenu) + allActions(e.children)
    }
}

/// Menus `everySampleMenu()` doesn't reach: the wait for the desk server, open, kept, permanent,
/// closed and leftover desks, a laptop with lid-closed mode on, no home-address light, a time in a
/// hint, an older Mac that can't be unlocked over ssh, and two workhorses with a desk of the same name.
func moreSampleMenus() -> [MenuLines] { moreSampleInputs().map(\.menu) }

/// What `moreSampleMenus()` is built from, in its order.
func moreSampleInputs() -> [SampleMenuInput] {
    var desks = HostStatus.sampleWithDesk
    desks.power.disableSleep = 1
    desks.desks.append(.init(name: DeskName("notes")!, windows: [.init(index: 0, name: "zsh")],
                             windowCount: 1, attached: 0))
    desks.definitions = [
        .init(name: DeskName("website")!, reopen: true, keep: true, folder: "/Users/alex/site",
              command: "npm run dev", permanent: true),
        .init(name: DeskName("api")!, reopen: false, keep: false, folder: "/Users/alex/api", command: "",
              permanent: true),
        .init(name: DeskName("scratch")!, reopen: false, keep: false, folder: "/Users/alex/x", command: ""),
    ]
    var desktop = HostStatus.sampleWithDesk
    desktop.battery = .init(present: false, onAC: nil, percent: nil)
    let serverDown = CheckResult.sample(.notSetUp(.deskServerDown), status: .sampleReady)
    let seen = CheckResult.sample(.cantReach(.nothingAnswers), workhorse: .sample(lastSeen: utcDate(2027, 1, 15, 14, 2)))
    let old = Workhorse.sample(osVersion: "15.6", arch: "arm64")
    return [
        SampleMenuInput(gathered: [.checked(serverDown)], waitingForDeskServer: ["mbp"]),
        SampleMenuInput(gathered: [.checked(serverDown)]),
        SampleMenuInput(gathered: [.checked(.sample(.ready(signIns: true), status: desks, homeReachable: true))]),
        SampleMenuInput(gathered: [.checked(.sample(.ready(signIns: true), status: desktop))]),
        SampleMenuInput(gathered: [.checked(seen)], now: formatNow, timeZone: formatZone),
        SampleMenuInput(gathered: [.checked(.sample(.locked, workhorse: old))]),
        SampleMenuInput(gathered: [
            .checked(.sampleReady(id: "workhorse", name: "Workhorse")),
            .checked(.sampleReady(id: "daily-mac", name: "Daily Mac")),
            .stillChecking(.sample(id: "attic", name: "Attic")),
            .checked(.sample(.notSetUp(.deskServerDown), workhorse: .sample(id: "spare", name: "Spare"),
                             status: .sampleReady)),
        ], waitingForDeskServer: ["spare"]),
    ]
}

/// One stored case: its symbol and its lines.
struct StoredMenu {
    var symbol: String
    var items: [MenuItem]
}

/// Reads a stored copy. Lines starting with `#` are notes. `menu <n> symbol=<symbol>` starts a case;
/// each line after it is `<indent> TAB <kind> TAB <action> TAB <title>`, where the kind is `line`,
/// `separator`, `submenu` (a row that opens one), `sub-line` or `sub-separator`, then, since look step 7 after the
/// owner's look, an optional TAB and the line's looks: its mark (`dot`, `room` or `triangle`, `MenuMark`) and
/// `grey`, separated by a space; and the action is
/// `none`, `refresh`, `tab <arguments>`, `run <arguments>`, `tabs <arguments> | <arguments> …` (one list
/// of arguments per tab, in order) or `focus <label> <arguments>` (the tab to bring forward, then what to
/// open when it has gone) or `page <id>` (look step 7: the window shows that Mac's page). Arguments are plain words, which never hold a space or `|`, so a space separates
/// them and `|` separates two tabs.
func storedMenus(_ name: String = "menu/every-sample-menu.txt") throws -> [StoredMenu] {
    try storedMenus(text: fixture(name))
}

func storedMenus(text: String) throws -> [StoredMenu] {
    var menus: [StoredMenu] = []
    for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
        if line.hasPrefix("#") { continue }
        if line.hasPrefix("menu ") {
            guard let at = line.range(of: " symbol=") else { throw StoredCopyError.badLine(String(line)) }
            menus.append(StoredMenu(symbol: String(line[at.upperBound...]), items: []))
            continue
        }
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let kinds = ["line", "separator", "submenu", "sub-line", "sub-separator"]
        guard !menus.isEmpty, fields.count == 4 || fields.count == 5, let indent = Int(fields[0]),
              kinds.contains(fields[1]) else { throw StoredCopyError.badLine(String(line)) }
        // Look step 7 after the owner's look: an optional fifth field, the line's mark and "grey", space separated.
        let looks = fields.count == 5 ? fields[4].split(separator: " ").map(String.init) : []
        let marks = looks.compactMap(MenuMark.init(rawValue:))
        guard marks.count <= 1, looks.allSatisfy({ $0 == "grey" || MenuMark(rawValue: $0) != nil }) else {
            throw StoredCopyError.badLine(String(line))
        }
        menus[menus.count - 1].items.append(
            MenuItem(title: fields[3], action: try storedAction(fields[2]), indent: indent,
                     isSeparator: fields[1].hasSuffix("separator"), opensSubmenu: fields[1] == "submenu",
                     inSubmenu: fields[1].hasPrefix("sub-"), mark: marks.first, isDimmed: looks.contains("grey")))
    }
    return menus
}

func storedAction(_ text: String) throws -> MenuAction {
    let words = text.split(separator: " ").map(String.init)
    switch words.first {
    case "none": return .none
    case "refresh": return .refresh
    case "tab": return .tab(Array(words.dropFirst()))
    case "run": return .run(Array(words.dropFirst()))
    case "tabs": return .tabs(words.dropFirst().split(separator: "|").map(Array.init))
    case "focus" where words.count >= 3: return .focus(label: words[1], orOpen: Array(words.dropFirst(2)))
    case "page" where words.count == 2: return .showPage(workhorse: words[1])
    default: throw StoredCopyError.badLine(text)
    }
}

/// The words of an action as a stored copy writes them; `storedAction` reads them back.
func storedWords(_ action: MenuAction) -> String {
    switch action {
    case .none: return "none"
    case .refresh: return "refresh"
    case .tab(let a): return (["tab"] + a).joined(separator: " ")
    case .run(let a): return (["run"] + a).joined(separator: " ")
    case .tabs(let list): return "tabs " + list.map { $0.joined(separator: " ") }.joined(separator: " | ")
    case .focus(let label, let orOpen): return (["focus", label] + orOpen).joined(separator: " ")
    case .showPage(let id): return "page \(id)"
    }
}

/// Menus as a stored copy holds them, cases numbered from 0, with no notes.
func storedText(_ menus: [MenuLines]) -> String {
    menus.enumerated().map { i, menu in
        "menu \(i) symbol=\(menu.symbol)\n" + menu.items.map { item in
            let kind = item.isSeparator ? (item.inSubmenu ? "sub-separator" : "separator")
                : item.opensSubmenu ? "submenu" : item.inSubmenu ? "sub-line" : "line"
            let looks = ([item.mark?.rawValue] + [item.isDimmed ? "grey" : nil]).compactMap { $0 }
            return "\(item.indent)\t\(kind)\t\(storedWords(item.action))\t\(item.title)"
                + (looks.isEmpty ? "" : "\t" + looks.joined(separator: " ")) + "\n"
        }.joined()
    }.joined()
}

enum StoredCopyError: Error {
    case badLine(String)
}
