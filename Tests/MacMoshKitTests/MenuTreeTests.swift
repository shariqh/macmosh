import Foundation
import Testing
@testable import MacMoshKit

/// Every id in a tree, depth first: an entry, its submenu, then the lines under it.
func allIDs(_ entries: [MenuEntry]) -> [String] {
    entries.flatMap { [$0.id] + allIDs($0.submenu) + allIDs($0.children) }
}

/// Every entry in a tree, depth first.
func allEntries(_ entries: [MenuEntry]) -> [MenuEntry] {
    entries.flatMap { [$0] + allEntries($0.submenu) + allEntries($0.children) }
}

func entry(_ entries: [MenuEntry], _ id: String) -> MenuEntry? {
    for e in entries {
        if e.id == id { return e }
        if let found = entry(e.submenu, id) ?? entry(e.children, id) { return found }
    }
    return nil
}

/// Two workhorses that each have a desk called `website`, a closed permanent desk, one still being
/// checked and one waiting for its desk server.
private func twoWithTheSameDesk() -> MenuLines {
    var status = HostStatus.sampleWithDesk
    status.definitions = [
        .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
              permanent: true),
    ]
    return MenuModel.build([
        .checked(.sample(.ready(signIns: true), workhorse: .sample(id: "workhorse", name: "Workhorse"), status: status,
                         homeReachable: true)),
        .checked(.sampleReady(id: "daily-mac", name: "Daily Mac")),
        .stillChecking(.sample(id: "attic", name: "Attic")),
        .checked(.sample(.notSetUp(.deskServerDown), workhorse: .sample(id: "spare", name: "Spare"), status: .sampleReady)),
    ], waitingForDeskServer: ["spare"])
}

/// A locked Mac that can be unlocked over ssh, for look step 7's tests.
private let lockedSpare = CheckResult.sample(.locked, workhorse: .sample(id: "spare", name: "Spare", osVersion: "27.3", arch: "arm64"))

@Suite struct MenuTreeTests {
    // MARK: Look step 7 (issue 200), after the owner's look: one line per Mac

    /// Changed on purpose after the owner's look (30 November 2026), from 7a's
    /// `eachMacHasItsNameAsATitleThenItsStateAsALineThatShowsItsPage`: no title line; a Ready Mac's line is its name,
    /// a locked Mac's "<name> · Locked after a restart" with nothing under it, and each shows its Mac's page.
    @Test func eachMacIsOneLineThatShowsItsPage() {
        let m = MenuModel.build([.checked(.sampleReady(id: "workhorse", name: "Workhorse")), .checked(lockedSpare)])
        #expect(m.entries.map(\.id) == ["wh:spare", "wh:workhorse", "top:sep1", "top:add", "top:check"])
        let locked = m.entries[0], ready = m.entries[1]
        #expect(locked.title == "Spare · Locked after a restart" && locked.action == .showPage(workhorse: "spare"))
        #expect(!locked.opensSubmenu && locked.children.isEmpty)
        #expect(ready.title == "Workhorse" && ready.action == .showPage(workhorse: "workhorse") && ready.opensSubmenu)
        #expect(headlines(m) == ["Spare · Locked after a restart", "Workhorse · Ready"])
    }

    /// Review Focus 4: the line holds the whole name; it is still the window's headline.
    @Test func aNameWithTheSeparatorInItStaysWholeInItsLine() {
        let r = CheckResult.sample(.locked, workhorse: .sample(id: "attic", name: "Attic · old"))
        let m = MenuModel.build([.checked(r)])
        #expect(m.items[0].title == "Attic · old · Locked after a restart")
        #expect(headlines(m) == [StatusFormat.headline(r)])
    }

    // MARK: flattening

    @Test func flatteningPutsEachEntryAtItsDepthAndItsChildrenOneDeeper() {
        let tree = [
            MenuEntry(id: "a", title: "A", action: .refresh, children: [
                MenuEntry(id: "a:b", title: "B", children: [
                    MenuEntry(id: "a:b:c", title: "C", action: .tab(["x"])),
                ]),
                MenuEntry(id: "a:d", title: "D"),
            ]),
            .separator(id: "top:sep1"),
            MenuEntry(id: "e", title: "E"),
        ]
        #expect(MenuEntry.flatten(tree) == [
            MenuItem(title: "A", action: .refresh, indent: 0, isSeparator: false),
            MenuItem(title: "B", action: .none, indent: 1, isSeparator: false),
            MenuItem(title: "C", action: .tab(["x"]), indent: 2, isSeparator: false),
            MenuItem(title: "D", action: .none, indent: 1, isSeparator: false),
            MenuItem(title: "", action: .none, indent: 0, isSeparator: true),
            MenuItem(title: "E", action: .none, indent: 0, isSeparator: false),
        ])
    }

    /// A line that opens a submenu is one line, its submenu's lines come right after it one level in and
    /// marked as inside a submenu, then the lines drawn under it in the same menu.
    @Test func flatteningASubmenuMarksTheLineThatOpensItAndTheLinesInIt() {
        let tree = [
            MenuEntry(id: "h", title: "Head", submenu: [
                MenuEntry(id: "h:a", title: "A", action: .refresh),
                .separator(id: "h:sep1"),
                MenuEntry(id: "h:t", title: "T"),
            ], children: [
                MenuEntry(id: "d", title: "Desk", action: .tab(["x"]), submenu: [
                    MenuEntry(id: "d:o", title: "Open", action: .tab(["x"])),
                ]),
                MenuEntry(id: "n", title: "New", action: .tab(["n"])),
            ]),
        ]
        #expect(MenuEntry.flatten(tree) == [
            MenuItem(title: "Head", action: .none, indent: 0, isSeparator: false, opensSubmenu: true),
            MenuItem(title: "A", action: .refresh, indent: 1, isSeparator: false, inSubmenu: true),
            MenuItem(title: "", action: .none, indent: 1, isSeparator: true, inSubmenu: true),
            MenuItem(title: "T", action: .none, indent: 1, isSeparator: false, inSubmenu: true),
            MenuItem(title: "Desk", action: .tab(["x"]), indent: 1, isSeparator: false, opensSubmenu: true),
            MenuItem(title: "Open", action: .tab(["x"]), indent: 2, isSeparator: false, inSubmenu: true),
            MenuItem(title: "New", action: .tab(["n"]), indent: 1, isSeparator: false),
        ])
    }

    @Test func aMenuSaysWhetherAnyLineOpensASubmenu() {
        let flat = MenuLines(symbol: "x", entries: [
            MenuEntry(id: "a", title: "A", children: [MenuEntry(id: "b", title: "B")]),
        ])
        #expect(!flat.hasSubmenu)
        let deep = MenuLines(symbol: "x", entries: [
            MenuEntry(id: "a", title: "A", children: [
                MenuEntry(id: "b", title: "B", submenu: [MenuEntry(id: "c", title: "C")]),
            ]),
        ])
        #expect(deep.hasSubmenu)
        #expect(MenuEntry(id: "s", title: "S", submenu: [MenuEntry(id: "c", title: "C")]).opensSubmenu)
        #expect(!MenuEntry(id: "s", title: "S", children: [MenuEntry(id: "c", title: "C")]).opensSubmenu)
    }

    @Test func idsInsideASubmenuAreNumberedToo() {
        let lines = MenuLines(symbol: "x", entries: [
            MenuEntry(id: "a", title: "A", submenu: [MenuEntry(id: "a", title: "B")], children: [MenuEntry(id: "a", title: "C")]),
        ])
        #expect(allIDs(lines.entries) == ["a", "a#2", "a#3"])
    }

    @Test func theLinesAreTheFlattenedTree() {
        for menu in everySampleMenu() + moreSampleMenus() + [twoWithTheSameDesk()] {
            #expect(menu.items == MenuEntry.flatten(menu.entries))
        }
    }

    // MARK: the shape

    /// Changed on purpose for issue #107: the rare lines are in the headline's submenu; the desks and
    /// New desk… are under it at the top level.
    @Test func aReadyWorkhorseIsOneEntryWithItsSubmenuAndItsDesksUnderIt() {
        let m = MenuModel.build([.checked(.sampleReady(id: "mbp", name: "MacBook Pro"))])
        // Changed on purpose for look step 7 (issue 200): the line's row shows the Mac's page; after the owner's look the
        // line is the Mac's name and there is no title line.
        #expect(m.entries.map(\.id) == ["wh:mbp", "top:sep1", "top:add", "top:check"])
        let block = m.entries[0]
        #expect(headlines(m).first == "MacBook Pro · Ready")
        #expect(block.action == .showPage(workhorse: "mbp"))   // the state line's row shows the Mac's page
        #expect(block.submenu.map(\.id) == [
            "wh:mbp:share", "wh:mbp:lid", "wh:mbp:restart", "wh:mbp:sep1", "wh:mbp:summary:1", "wh:mbp:summary:2",
            "wh:mbp:summary:3", "wh:mbp:summary:4", "wh:mbp:home", "wh:mbp:sep2", "wh:mbp:checklist",
        ])
        // Changed on purpose for issue #124: the summary is drawn one fact per line, as grey text.
        #expect(block.submenu.filter { $0.id.contains(":summary:") }.map(\.title)
                == ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"])
        #expect(block.submenu.filter { $0.id.contains(":summary:") }.allSatisfy { $0.action == .none && $0.submenu.isEmpty })
        #expect(block.children.map(\.id) == ["desk:mbp:website", "wh:mbp:newDesk"])
        #expect(m.entries[1].isSeparator)
        #expect(m.entries[2].title == "Add a Mac…" && m.entries[3].title == "Check now")
    }

    /// Issue #135: one grey line per glance part, `<id>:glance:1` to `:3`, after the summary lines and before the home
    /// line. The summary's ids and words stay as they are.
    @Test func aReadyMacsSubmenuHasOneGlanceLinePerPartAfterTheSummary() {
        var status = HostStatus.sampleWithDesk
        status.glance = .sample
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                   status: status, homeReachable: true)
        let block = MenuModel.build([.checked(r)]).entries[0]
        #expect(block.submenu.map(\.id) == [
            "wh:mbp:share", "wh:mbp:lid", "wh:mbp:restart", "wh:mbp:sep1", "wh:mbp:summary:1", "wh:mbp:summary:2",
            "wh:mbp:summary:3", "wh:mbp:summary:4", "wh:mbp:glance:1", "wh:mbp:glance:2", "wh:mbp:glance:3",
            "wh:mbp:home", "wh:mbp:sep2", "wh:mbp:checklist",
        ])
        let glance = block.submenu.filter { $0.id.contains(":glance:") }
        #expect(glance.map(\.title) == ["Load 12.8 on 8 cores", "Memory 10 of 16 GB", "739 GB free"])
        #expect(glance.allSatisfy { $0.action == .none && $0.submenu.isEmpty })
        #expect(block.submenu.filter { $0.id.contains(":summary:") }.map(\.title)
                == ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"])
    }

    /// A part that can't be read leaves no line, the others are numbered from 1, and the summary's ids don't move.
    @Test func aGlancePartThatIsMissingLeavesNoLine() {
        var status = HostStatus.sampleWithDesk
        status.glance = .sample
        status.glance?.load = nil
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                   status: status, homeReachable: true)
        let with = MenuModel.build([.checked(r)]).entries[0]
        let without = MenuModel.build([.checked(.sampleReady(id: "mbp", name: "MacBook Pro"))]).entries[0]
        #expect(with.submenu.filter { $0.id.contains(":glance:") }.map(\.id) == ["wh:mbp:glance:1", "wh:mbp:glance:2"])
        #expect(with.submenu.filter { $0.id.contains(":glance:") }.map(\.title) == ["Memory 10 of 16 GB", "739 GB free"])
        #expect(with.submenu.filter { $0.id.contains(":summary:") } == without.submenu.filter { $0.id.contains(":summary:") })
        #expect(!allIDs(without.submenu).contains { $0.contains(":glance:") })
    }

    /// A Mac that is not Ready has no submenu, so its glance shows nowhere in the menu.
    @Test func aMacThatIsNotReadyShowsNoGlance() {
        var status = HostStatus.sampleWithDesk
        status.glance = .sample
        let locked = CheckResult.sample(.locked, workhorse: .sample(id: "spare", name: "Spare", osVersion: "27.3", arch: "arm64"),
                                        status: status, homeReachable: true)
        let m = MenuModel.build([.checked(locked)])
        #expect(!allIDs(m.entries).contains { $0.contains(":glance:") })
    }

    /// Issue #91: when hot, "Running hot" is the first text line, with the fixed id `<id>:hot`, so the summary's ids
    /// and words are the same with heat and without.
    @Test func aHotMacsSubmenuSaysRunningHotFirstWithAFixedID() {
        var status = HostStatus.sampleWithDesk
        status.glance = .sample
        let cool = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                      status: status, homeReachable: true)
        status.heat = HostStatus.Heat(pressure: 2)
        let hot = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                     status: status, homeReachable: true)
        let withHeat = MenuModel.build([.checked(hot)]).entries[0]
        let without = MenuModel.build([.checked(cool)]).entries[0]
        #expect(withHeat.submenu.map(\.id) == [
            "wh:mbp:share", "wh:mbp:lid", "wh:mbp:restart", "wh:mbp:sep1", "wh:mbp:hot", "wh:mbp:summary:1",
            "wh:mbp:summary:2", "wh:mbp:summary:3", "wh:mbp:summary:4", "wh:mbp:glance:1", "wh:mbp:glance:2",
            "wh:mbp:glance:3", "wh:mbp:home", "wh:mbp:sep2", "wh:mbp:checklist",
        ])
        let line = withHeat.submenu.first { $0.id == "wh:mbp:hot" }
        #expect(line?.title == "Running hot")
        #expect(line?.action == MenuAction.none && line?.submenu.isEmpty == true)
        #expect(withHeat.submenu.filter { $0.id != "wh:mbp:hot" } == without.submenu)
        #expect(!allIDs(without.submenu).contains { $0.hasSuffix(":hot") })
    }

    /// A heat record that is not hot (Nominal, no value, or a value above 4) adds no line.
    @Test func aMacThatIsNotHotHasNoHotLine() {
        for pressure in [nil, 0, 5, 20] as [Int?] {
            var status = HostStatus.sampleWithDesk
            status.heat = HostStatus.Heat(pressure: pressure)
            let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                       status: status, homeReachable: true)
            let m = MenuModel.build([.checked(r)])
            #expect(!allIDs(m.entries).contains { $0.hasSuffix(":hot") }, "\(String(describing: pressure))")
            #expect(!m.entries.flatMap(\.submenu).contains { $0.title == "Running hot" })
        }
    }

    /// A Mac that is not Ready has no submenu, so its heat shows nowhere in the menu, and its line is the same.
    @Test func aMacThatIsNotReadyShowsNoHeat() {
        var status = HostStatus.sampleWithDesk
        let spare = Workhorse.sample(id: "spare", name: "Spare", osVersion: "27.3", arch: "arm64")
        let cool = MenuModel.build([.checked(.sample(.locked, workhorse: spare, status: status, homeReachable: true))])
        status.heat = HostStatus.Heat(pressure: 2)
        let hot = MenuModel.build([.checked(.sample(.locked, workhorse: spare, status: status, homeReachable: true))])
        #expect(!allIDs(hot.entries).contains { $0.hasSuffix(":hot") })
        #expect(hot == cool)
    }

    /// Changed on purpose for issue #107: a desk's actions are in its submenu, which starts with Open.
    @Test func aDeskIsOneRowThatOpensItWithItsActionsInItsSubmenu() {
        let m = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        let desk = entry(m.entries, "desk:mbp:website")
        // Changed on purpose after the owner's look (look step 7, issue 200): the row says the name alone; its
        // brackets' words are the submenu's first line, which does nothing, then a separator.
        #expect(desk?.title == "website")
        #expect(desk?.action == .tab(["connect", "mbp", "website"]))
        #expect(desk?.submenu.map(\.id) == ["desk:mbp:website:about", "desk:mbp:website:sep1", "desk:mbp:website:open",
                                            "desk:mbp:website:window", "desk:mbp:website:sep2",
                                            "desk:mbp:website:rename", "desk:mbp:website:remove"])
        #expect(desk?.submenu.map(\.title) == ["2 windows: zsh, vim, open in 1 tab", "", "Open website", "New window", "",
                                               "Rename website…", "Remove website…"])
        #expect(desk?.submenu[2].action == desk?.action && desk?.submenu.first?.action == MenuAction.none)
        #expect(desk?.submenu.allSatisfy { $0.submenu.isEmpty && $0.children.isEmpty } == true)
        #expect(desk?.children.isEmpty == true)
    }

    /// Changed on purpose for issue #107: Open is in the submenu too, then a separator.
    @Test func aClosedPermanentDeskHasOpenRenameAndRemoveInItsSubmenu() {
        let notes = entry(twoWithTheSameDesk().entries, "desk:workhorse:notes")
        // Changed on purpose after the owner's look (look step 7): the name alone, grey; "closed" first in the submenu.
        #expect(notes?.title == "notes" && notes?.isDimmed == true)
        #expect(notes?.action == .tab(["connect", "workhorse", "notes"]))
        #expect(notes?.submenu.map(\.id) == ["desk:workhorse:notes:about", "desk:workhorse:notes:sep1",
                                             "desk:workhorse:notes:open", "desk:workhorse:notes:sep2",
                                             "desk:workhorse:notes:rename", "desk:workhorse:notes:remove"])
        #expect(notes?.submenu.map(\.title).prefix(3) == ["closed", "", "Open notes"])
    }

    // MARK: the shape with submenus (issue #107)

    /// The owner's example: a laptop workhorse with six desks, five open and one closed.
    private func sixDesks(signIns: Bool = true) -> MenuLines {
        var status = HostStatus.sampleWithDesk
        func desk(_ name: String, _ windows: [String], tabs: Int) -> HostStatus.Desk {
            .init(name: DeskName(name)!, windows: windows.enumerated().map { .init(index: $0.offset, name: $0.element) },
                  windowCount: windows.count, attached: tabs)
        }
        status.desks = [
            desk("website", ["claude", "zsh", "vim"], tabs: 1), desk("api", ["server", "tests"], tabs: 0),
            desk("notes", ["zsh"], tabs: 1), desk("blog", ["zsh"], tabs: 0), desk("shop", ["web", "db"], tabs: 1),
        ]
        status.definitions = [
            .init(name: DeskName("garden")!, reopen: false, keep: false, folder: "/Users/alex/garden", command: "",
                  permanent: true),
        ]
        return MenuModel.build([.checked(.sample(.ready(signIns: signIns), workhorse: .sample(id: "workhorse", name: "workhorse"),
                                                 status: status, homeReachable: true))])
    }

    /// The rows drawn at the top level: each top-level entry and the lines under it, not what a submenu holds.
    private func topLevel(_ entries: [MenuEntry]) -> [MenuEntry] {
        entries.flatMap { [$0] + topLevel($0.children) }
    }

    @Test func withSixDesksTheTopLevelIsTheHeadlineTheDesksAndNewDesk() {
        let top = topLevel(sixDesks().entries)
        // Changed on purpose after the owner's look (look step 7, issue 200): the Mac's name alone, and each desk's.
        #expect(top.map(\.title) == [
            "workhorse", "website", "api", "notes", "blog", "shop", "garden", "New desk…", "", "Add a Mac…", "Check now",
        ])
        #expect(top.count == 11)   // 35 lines before issue #107, 11 before look step 7, 12 in 7a
        let opens = top.map(\.opensSubmenu)
        #expect(opens == Array(repeating: true, count: 7) + Array(repeating: false, count: 4))
    }

    /// Changed on purpose after the owner's look (look step 7, issue 200), from
    /// `withSignInsOffTheHintAndFixAreAtTheTopAboveTheDesks`: the line says "Sign-ins off" with the triangle, and the
    /// hint and Fix… are on the Mac's page, not in the menu; the desks follow as for a Ready Mac.
    @Test func withSignInsOffTheLineSaysSoAndTheDesksFollow() {
        let top = topLevel(sixDesks(signIns: false).entries)
        #expect(Array(top.prefix(3).map(\.title)) == ["workhorse · Sign-ins off", "website", "api"])
        #expect(top.count == 11 && top[0].mark == .attention)
        // A problem is never inside a submenu.
        let headline = sixDesks(signIns: false).entries[0]
        #expect(!headline.submenu.contains { $0.title == "Fix…" || $0.id.hasSuffix(":hint") })
        #expect(!allIDs(sixDesks(signIns: false).entries).contains { $0.hasSuffix(":hint") || $0.hasSuffix(":fix") })
    }

    /// Every case: no submenu inside a submenu, and nothing drawn under a line inside a submenu.
    @Test func submenusGoOneLevelDeepOnly() {
        func check(_ entries: [MenuEntry], inSubmenu: Bool) {
            for e in entries {
                if inSubmenu { #expect(e.submenu.isEmpty && e.children.isEmpty, "\(e.id)") }
                check(e.submenu, inSubmenu: true)
                check(e.children, inSubmenu: inSubmenu)
            }
        }
        for menu in everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu)
            + [twoWithTheSameDesk(), sixDesks(), sixDesks(signIns: false)] {
            check(menu.entries, inSubmenu: false)
        }
    }

    /// A desk's row does what its first line, Open <desk>, does. Changed on purpose for look step 7 (issue 200): the
    /// state line's row, which did nothing of its own, shows its Mac's page.
    @Test func aRowWithAPrimaryActionDoesWhatItsOpenLineDoes() {
        var seen = 0
        for menu in everySampleMenu() + moreSampleMenus() + [twoWithTheSameDesk(), sixDesks()] {
            for e in allEntries(menu.entries) where e.opensSubmenu {
                if e.id.hasPrefix("wh:") {
                    let id = String(e.id.dropFirst(3).split(separator: "#").first ?? "")
                    #expect(e.action == .showPage(workhorse: id), "\(e.id)")
                } else {
                    seen += 1
                    guard case .tab(let args) = e.action, args.count == 3, args[0] == "connect" else {
                        Issue.record("\(e.id) has \(e.action)"); continue
                    }
                    // Changed on purpose after the owner's look (look step 7, issue 200): the submenu's first line says
                    // what the row said after the name and does nothing; Open <desk> comes after it and a separator.
                    #expect(e.submenu.first?.action == MenuAction.none && e.submenu.dropFirst().first?.isSeparator == true)
                    #expect(e.submenu.dropFirst(2).first?.action == e.action, "\(e.id)")
                    #expect(e.submenu.dropFirst(2).first?.title == "Open \(args[2])", "\(e.id)")
                }
            }
        }
        #expect(seen > 10)
    }

    /// Every state that is not Ready, "Still checking…", "Waiting for the desk server" and "No
    /// workhorses yet" are drawn flat, as before: a menu without a submenu updates at once.
    @Test func onlyAReadyWorkhorseOpensASubmenu() {
        let menus = everySampleMenu() + moreSampleMenus()
        for (i, menu) in menus.enumerated() {
            let ready = headlines(menu).contains { $0.contains(" · Ready") }
            #expect(menu.hasSubmenu == ready, "menu \(i)")
        }
        #expect(!MenuModel.build([]).hasSubmenu)
    }

    /// No word on screen says view, session, pane or tmux.
    @Test func noTitleNamesTheMachinery() {
        for menu in everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu)
            + [twoWithTheSameDesk(), sixDesks(), sixDesks(signIns: false)] {
            for e in allEntries(menu.entries) {
                let words = e.title.lowercased()
                for bad in ["view", "session", "pane", "tmux"] { #expect(!words.contains(bad), "\(e.title)") }
            }
        }
    }

    /// Every argument of every action in the tree, a row's primary action included, is a plain word.
    @Test func everyActionInTheTreeUsesOnlyPlainWords() {
        var seen = 0
        for menu in everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu) + [twoWithTheSameDesk(), sixDesks()] {
            for action in allActions(menu.entries) {
                switch action {
                case .tab(let args), .run(let args):
                    seen += 1
                    #expect(!args.isEmpty)
                    for word in args { #expect(PlainWords.isPlain(word), "\(word)") }
                case .tabs(let list):
                    seen += 1
                    #expect(!list.isEmpty)
                    for args in list {
                        #expect(!args.isEmpty)
                        for word in args { #expect(PlainWords.isPlain(word), "\(word)") }
                    }
                case .focus(let label, let orOpen):
                    seen += 1
                    #expect(!orOpen.isEmpty)
                    #expect(PlainWords.isPlain(label), "\(label)")
                    for word in orOpen { #expect(PlainWords.isPlain(word), "\(word)") }
                case .showPage(let id):
                    seen += 1
                    #expect(PlainWords.isPlain(id))
                case .refresh, .none:
                    break
                }
                for word in action.words { #expect(PlainWords.isPlain(word), "\(word)") }
            }
        }
        #expect(seen > 20)
    }

    /// Changed on purpose after the owner's look (look step 7, issue 200), from
    /// `theHintAndTheStatesButtonAreUnderTheHeadline`: nothing is under a line that is not Ready; the hint, the state's
    /// button and the checklist are on the Mac's page (`MenuMarkTests.everyLineTheMenuNoLongerShowsIsOnTheMacsPage`).
    @Test func nothingIsUnderALineThatIsNotReady() {
        let m = MenuModel.build([.checked(.sample(.waitingForLogin))])
        #expect(m.entries[0].id == "wh:mbp" && m.entries[0].children.isEmpty)
        let wait = MenuModel.build([.checked(.sample(.notSetUp(.deskServerDown), status: .sampleReady))],
                                   waitingForDeskServer: ["mbp"])
        #expect(wait.entries[0].children.isEmpty)
        let still = MenuModel.build([.stillChecking(.sample())])
        #expect(still.entries[0].id == "wh:mbp" && still.entries[0].children.isEmpty)
    }

    @Test func separatorsAreTopLevelAndNumberedInOrder() {
        let m = twoWithTheSameDesk()
        // Changed on purpose after the owner's look (look step 7, issue 200): no separator between two Macs, as the
        // sketch he approved has none, and no title lines.
        #expect(m.entries.filter(\.isSeparator).map(\.id) == ["top:sep1"])
        #expect(m.entries.filter { !$0.isSeparator }.map(\.id)
                == ["wh:workhorse", "wh:daily-mac", "wh:attic", "wh:spare", "top:add", "top:check"])
        #expect(m.entries.allSatisfy { e in e.children.allSatisfy { !$0.isSeparator } })
    }

    @Test func noWorkhorsesIsTwoTopLevelLines() {
        #expect(MenuModel.build([]).entries.map(\.id) == ["top:none", "top:add"])
    }

    // MARK: the ids

    /// Every state at once, each workhorse with an id of its own.
    private func everyStateWithItsOwnID() -> MenuLines {
        let able = Workhorse.sample(id: "w3", osVersion: "27.3", arch: "arm64")
        return MenuModel.build([
            .checked(.sampleReady(id: "w0")),
            .checked(.sample(.ready(signIns: false), workhorse: .sample(id: "w1"), status: .sampleWithDesk, homeReachable: false)),
            .checked(.sample(.waitingForLogin, workhorse: .sample(id: "w2"))),
            .checked(.sample(.locked, workhorse: able)),
            .checked(.sample(.cantVerify, workhorse: .sample(id: "w4"))),
            .checked(.sample(.cantReach(.tailscaleOff), workhorse: .sample(id: "w5"))),
            .checked(.sample(.notSetUp(.notPaired), workhorse: .sample(id: "w6"))),
            .checked(.sample(.notSetUp(.hostScriptMissing), workhorse: .sample(id: "w7"))),
            .stillChecking(.sample(id: "w8")),
        ])
    }

    @Test func idsAreUniqueAcrossTheWholeTree() {
        // The last case of `everySampleMenu()` gives all eight workhorses the id `mbp`; it is in too.
        for menu in everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu)
            + [twoWithTheSameDesk(), everyStateWithItsOwnID()] {
            let ids = allIDs(menu.entries)
            #expect(Set(ids).count == ids.count, "\(ids)")
        }
    }

    // MARK: ids unique for any input (issue #107)

    /// A saved list edited by hand can hold one workhorse id twice; nothing checks that when it is loaded.
    @Test func aRepeatedWorkhorseIDStillGivesUniqueIDs() {
        let build = {
            MenuModel.build([
                .checked(.sampleReady(id: "mbp")),
                .checked(.sampleReady(id: "mbp")),
                .checked(.sample(.locked, workhorse: .sample(id: "mbp"))),
                .stillChecking(.sample(id: "mbp")),
            ])
        }
        let ids = allIDs(build().entries)
        #expect(Set(ids).count == ids.count, "\(ids)")
        #expect(ids == allIDs(build().entries))
        // The first of each keeps its id; a repeat gets a number. Changed for look step 7 (issue 200): the locked one
        // is first in the menu; after the owner's look there is no title line.
        #expect(ids.first == "wh:mbp")
        #expect(ids.contains("wh:mbp#2") && ids.contains("wh:mbp#3") && ids.contains("wh:mbp#4"))
    }

    /// A report that lists one desk twice.
    @Test func aDeskListedTwiceStillGivesUniqueIDs() {
        var status = HostStatus.sampleWithDesk
        status.desks += status.desks
        let build = {
            MenuModel.build([.checked(.sample(.ready(signIns: true), status: status, homeReachable: true))])
        }
        let ids = allIDs(build().entries)
        #expect(Set(ids).count == ids.count, "\(ids)")
        #expect(ids == allIDs(build().entries))
        #expect(ids.contains("desk:mbp:website") && ids.contains("desk:mbp:website#2"))
    }

    /// An id made with a number can't meet one that already looks like that.
    @Test func aNumberedIDNeverMeetsANaturalOne() {
        let lines = MenuLines(symbol: "x", entries: [
            MenuEntry(id: "a", title: "A"), MenuEntry(id: "a", title: "A"), MenuEntry(id: "a#2", title: "B"),
            MenuEntry(id: "c", title: "C", children: [MenuEntry(id: "a", title: "D")]),
        ])
        let ids = allIDs(lines.entries)
        #expect(ids == ["a", "a#2", "a#2#2", "c", "a#3"])
    }

    @Test func twoWorkhorsesWithADeskOfTheSameNameGiveTwoIDs() {
        let ids = allIDs(twoWithTheSameDesk().entries)
        for id in ["desk:workhorse:website", "desk:daily-mac:website",
                   "desk:workhorse:website:rename", "desk:daily-mac:website:rename"] {
            #expect(ids.contains(id), "\(id)")
        }
        // Changed on purpose after the owner's look (look step 7, issue 200): no hint in the menu.
        #expect(!ids.contains("wh:spare:hint"))
        #expect(!ids.contains("wh:workhorse:hint"))   // Ready with sign-ins working has no hint
        #expect(Set(ids).count == ids.count)
    }

    @Test func idsAreTheSameAcrossTwoBuildsFromTheSameInput() {
        #expect(allIDs(twoWithTheSameDesk().entries) == allIDs(twoWithTheSameDesk().entries))
        for (a, b) in zip(everySampleMenu() + moreSampleMenus(), everySampleMenu() + moreSampleMenus()) {
            #expect(allIDs(a.entries) == allIDs(b.entries))
            #expect(a == b)
        }
    }
}
