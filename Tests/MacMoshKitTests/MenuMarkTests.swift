import CoreGraphics
import Foundation
import Testing
@testable import MacMoshKit

/// Look step 7 after the owner's look at 7a (30 November 2026, issue 200): fewer words and fewer lines. A Mac that
/// is plainly Ready is its name alone; any other Mac is one line, "<name> · <state>", with a yellow warning triangle
/// when it needs the person; a desk is its name, with a green dot while it is open in a tab; the menu-bar picture
/// carries the triangle while any line does. Every choice is made here, in the model; the views only draw.
@Suite struct MenuMarkTests {
    private func mac(_ id: String, _ state: WorkhorseState) -> Gathered {
        .checked(.sample(state, workhorse: .sample(id: id, name: id.capitalized, osVersion: "27.3", arch: "arm64"),
                         status: .sampleWithDesk, homeReachable: true))
    }

    /// Every state a check can find but plain Ready, with the words its line says after the Mac's name.
    private static let statesThatNeedYou: [(WorkhorseState, String)] = [
        (.ready(signIns: false), "Sign-ins off"),
        (.waitingForLogin, "Waiting for login"),
        (.locked, "Locked after a restart"),
        (.cantVerify, "Can't verify it"),
        (.cantReach(.tailscaleOff), "Can't reach it"),
        (.cantReach(.noNetwork), "Can't reach it"),
        (.cantReach(.otherVPN), "Can't reach it"),
        (.cantReach(.awayAndOffline), "Can't reach it"),
        (.cantReach(.nothingAnswers), "Can't reach it"),
        (.notSetUp(.notPaired), "Not paired"),
        (.notSetUp(.identityUnusable), "Your ssh key is locked"),
        (.notSetUp(.hostScriptMissing), "Needs setting up"),
        (.notSetUp(.hostScriptOutdated), "Needs setting up"),
        (.notSetUp(.unreadableReport), "Couldn't read its status"),
        (.notSetUp(.deskServerDown), "Desk server is off"),
    ]

    @Test func aMacThatIsPlainlyReadyIsItsNameAlone() {
        let m = MenuModel.build([.checked(.sampleReady(id: "attic", name: "Attic"))])
        #expect(m.entries.map(\.id) == ["wh:attic", "top:sep1", "top:add", "top:check"])
        let line = m.entries[0]
        #expect(line.title == "Attic" && line.mark == nil && line.spoken == "Attic" && !line.isDimmed)
        // It keeps 7a's Ready line: its click shows the Mac's page, resting on it opens the rarely used lines.
        #expect(line.action == .showPage(workhorse: "attic") && line.opensSubmenu)
        #expect(line.submenu.last?.title == "Run the checklist…")
        #expect(line.children.map(\.id) == ["desk:attic:website", "wh:attic:newDesk"])
        #expect(m.icon == MenuBarIcon(symbol: "checkmark.circle", attention: 0) && !m.icon.showsTriangle)
    }

    /// Every other state is one line with the triangle; the explanation, its fix and the checklist are on the Mac's
    /// page, not in the menu. Ready with sign-ins off keeps its submenu and its desks.
    @Test func everyStateButPlainReadyIsOneLineWithTheTriangle() {
        for (state, words) in Self.statesThatNeedYou {
            let m = MenuModel.build([mac("spare", state)])
            let line = m.entries[0]
            #expect(line.id == "wh:spare" && line.title == "Spare · \(words)", "\(state)")
            #expect(line.mark == .attention && !line.isDimmed, "\(state)")
            #expect(line.spoken == "Spare, \(words), needs attention", "\(state)")
            #expect(line.action == .showPage(workhorse: "spare"), "\(state)")
            if state == .ready(signIns: false) {
                #expect(line.opensSubmenu && line.children.map(\.id) == ["desk:spare:website", "wh:spare:newDesk"])
            } else {
                #expect(!line.opensSubmenu && line.children.isEmpty, "\(state)")
                #expect(m.items.map(\.title) == ["Spare · \(words)", "", "Add a Mac…", "Check now"], "\(state)")
            }
            #expect(m.icon == MenuBarIcon(symbol: MenuModel.symbol(for: state), attention: 1), "\(state)")
            #expect(m.icon.showsTriangle && m.icon.spokenName == "A Mac needs attention", "\(state)")
        }
    }

    /// A Mac still being checked, and one waiting for its desk server, need nothing from the person: one line in
    /// the menu's words, no triangle, and the picture in the menu bar as it is today.
    @Test func checkingAndTheWaitAreOneLineWithNoTriangle() {
        let checking = MenuModel.build([.stillChecking(.sample(id: "den", name: "Den"))])
        let waiting = MenuModel.build([mac("den", .notSetUp(.deskServerDown))], waitingForDeskServer: ["den"])
        for (m, words) in [(checking, "Still checking…"), (waiting, "Waiting for the desk server")] {
            let line = m.entries[0]
            #expect(line.title == "Den · \(words)" && line.mark == nil && line.spoken == "Den, \(words)")
            #expect(line.action == .showPage(workhorse: "den") && line.children.isEmpty && !line.opensSubmenu)
            #expect(m.icon.attention == 0 && m.icon.mark == MenuBarMark.of(symbol: m.symbol))
        }
        #expect(checking.symbol == "ellipsis.circle")
    }

    /// Several Macs: 7a's order, one line each, and the icon counts the lines with the triangle.
    @Test func severalMacsAreALineEachInSevenAsOrder() {
        let g = [mac("attic", .ready(signIns: true)), mac("spare", .locked), mac("den", .ready(signIns: false)),
                 .stillChecking(.sample(id: "loft", name: "Loft"))]
        let m = MenuModel.build(g)
        let lines = m.entries.filter { $0.id.hasPrefix("wh:") }
        #expect(lines.map(\.title) == ["Spare · Locked after a restart", "Den · Sign-ins off", "Attic", "Loft · Still checking…"])
        #expect(lines.map(\.mark) == [.attention, .attention, nil, nil])
        // One after the other: the sketch the owner approved has no separator between two Macs.
        #expect(m.entries.filter(\.isSeparator).map(\.id) == ["top:sep1"])
        #expect(m.icon == MenuBarIcon(symbol: "lock.circle", attention: 2))
        #expect(m.icon.spokenName == "2 Macs need attention")
        // The same Mac saved twice counts each line it has.
        #expect(MenuModel.build([mac("s", .locked), mac("s", .locked)]).icon.attention == 2)
        #expect(MenuModel.build([]).icon == MenuBarIcon(symbol: "plus.circle", attention: 0))
    }

    /// A Mac whose name holds " · " keeps it whole, and its spoken words name it whole.
    @Test func aNameWithTheSeparatorInItStaysWhole() {
        let r = CheckResult.sample(.locked, workhorse: .sample(id: "attic", name: "Attic · old"))
        let line = MenuModel.build([.checked(r)]).entries[0]
        #expect(line.title == "Attic · old · Locked after a restart")
        #expect(line.spoken == "Attic · old, Locked after a restart, needs attention")
    }

    #if DEBUG
    /// A desk line is the desk's name. A green dot while it is open in a tab, room for the dot otherwise, so the
    /// names line up; a closed desk's name is grey. Its submenu says first, as a line that does nothing, what its
    /// bracket said, then a divider, then its lines as before.
    @Test func aDeskLineIsItsNameWithTheDotAndItsWordsMoveIntoItsSubmenu() {
        let m = MenuModel.build(SampleMenu.sixDesks.gathered(change: 0))
        let head = m.entries[0]
        let desks = head.children.filter { $0.id.hasPrefix("desk:") }
        #expect(desks.map(\.title) == ["website", "api", "notes", "blog", "shop", "garden"])
        #expect(desks.map(\.mark) == [.openInTab, .room, .openInTab, .room, .openInTab, .room])
        #expect(desks.map(\.isDimmed) == [false, false, false, false, false, true])
        #expect(desks.map(\.spoken) == ["website, open in a tab", "api", "notes, open in a tab", "blog",
                                        "shop, open in a tab", "garden, closed"])
        #expect(desks.map { $0.submenu.first?.title } == [
            "3 windows: claude, zsh, vim, kept running, permanent, open in 2 tabs", "2 windows: server, tests",
            "1 window: zsh, open in 1 tab", "1 window: zsh", "2 windows: web, db, open in 1 tab", "closed",
        ])
        for desk in desks {
            #expect(desk.submenu[0].action == .none && desk.submenu[0].mark == nil && !desk.submenu[0].opensSubmenu)
            #expect(desk.submenu[0].id == "\(desk.id):about" && desk.submenu[1].isSeparator)
            #expect(desk.submenu[2].id == "\(desk.id):open")
        }
        // New desk… has the dot's room, so its words line up with the desks' names.
        #expect(head.children.last?.title == "New desk…" && head.children.last?.mark == .room)
    }

    /// The same with a line per window (issue #124): the words after the name of `DeskWindows.title`.
    @Test func aDeskWithALinePerWindowSaysItsWindowsInItsSubmenu() {
        let menu = MenuModel.build(SampleMenu.windows.gathered(change: 0),
                                   tabs: TabsOnThisMac(records: SampleMenu.windowRecords(openedAt: Date()), terminal: .iterm2))
        let desks = menu.entries[0].children.filter { $0.id.hasPrefix("desk:") }
        #expect(desks.map(\.title) == ["website", "api", "notes", "blog", "shop", "garden"])
        #expect(desks.map(\.mark) == [.openInTab, .room, .openInTab, .room, .openInTab, .room])
        #expect(desks.map { $0.submenu.first?.title } == ["3 windows, 2 in tabs", "2 windows", "1 window, in a tab",
                                                         "1 window", "2 windows, 1 in a tab", "closed"])
        #expect(desks.map(\.isDimmed) == [false, false, false, false, false, true])
    }

    /// The rows the view draws carry the mark, the grey and the spoken words. A row with a mark has no spaces in
    /// front: the mark's room is its indent.
    @Test func theRowsCarryTheMarksAndTheSpokenWords() {
        let rows = MenuModel.build(SampleMenu.twoWorkhorses.gathered(change: 0)).rows
        #expect(rows.map(\.label) == ["Spare · Locked after a restart", "Workhorse", "website", "api", "notes",
                                      "blog", "shop", "garden", "New desk…", "", "Add a Mac…", "Check now"])
        #expect(rows.map(\.mark) == [.attention, nil, .openInTab, .room, .openInTab, .room, .openInTab, .room,
                                     .room, nil, nil, nil])
        #expect(rows.map(\.isDimmed) == [false, false, false, false, false, false, false, true, false, false,
                                         false, false])
        #expect(rows[0].spoken == "Spare, Locked after a restart, needs attention")
        #expect(rows[0].kind == .button(.showPage(workhorse: "spare")))
        #expect(rows[2].spoken == "website, open in a tab" && rows[7].spoken == "garden, closed")
        // What the mark's picture says by itself, for a reader that reads a line's picture after its words.
        #expect(rows.map(\.markWords) == ["needs attention", nil, "open in a tab", nil, "open in a tab", nil,
                                          "open in a tab", "closed", nil, nil, nil, nil])
        guard case .submenu(let lines, let primary) = rows[2].kind else { Issue.record("website opens a submenu"); return }
        #expect(primary == .tab(["connect", "workhorse", "website"]))
        #expect(lines.first?.kind == .text && lines.first?.label == "3 windows: claude, zsh, vim, kept running, permanent, open in 2 tabs")
        #expect(lines.dropFirst().first?.kind == .separator)
    }
    #endif

    #if DEBUG
    /// The words VoiceOver says reach the menu's items through AppKit: SwiftUI's accessibility label did not change
    /// what the runners read for a menu line (Menu pictures run 46490171119). Each row is matched, in order, to the
    /// next item with its label as title, so an item the view adds (the notice, a divider, Open MacMosh) is passed
    /// over and two desks of one name under two Macs each get their own words.
    @Test func theSpokenWordsGoToTheItemsInOrder() {
        let m = MenuModel.build(SampleMenu.twoWorkhorses.gathered(change: 0))
        let titles = ["a notice", "Spare · Locked after a restart", "Workhorse", "website", "api", "notes", "blog", "shop",
                      "garden", "New desk…", "", "Add a Mac…", "Check now", "", "Open MacMosh", "Quit MacMosh"]
        let words = m.spokenWords(forItemTitles: titles)
        #expect(words == [1: "Spare, Locked after a restart, needs attention", 2: "Workhorse", 3: "website, open in a tab",
                          4: "api", 5: "notes, open in a tab", 6: "blog", 7: "shop, open in a tab", 8: "garden, closed",
                          9: "New desk…", 11: "Add a Mac…", 12: "Check now"])
        // A row with no item of its title is passed over; the rows after it still find theirs.
        let missing = m.spokenWords(forItemTitles: ["Spare · Locked after a restart", "website", "garden"])
        #expect(missing == [0: "Spare, Locked after a restart, needs attention", 1: "website, open in a tab",
                            2: "garden, closed"])
        // Two desks called website, one open in a tab under Workhorse, one not under Daily Mac.
        var other = HostStatus.sampleWithDesk
        other.desks[0].attached = 0
        let two = MenuModel.build([.checked(.sampleReady(id: "workhorse", name: "Workhorse")),
                                   .checked(.sample(.ready(signIns: true), workhorse: .sample(id: "daily", name: "Daily"),
                                                    status: other))])
        #expect(two.spokenWords(forItemTitles: ["Workhorse", "website", "New desk…", "Daily", "website", "New desk…"])
                == [0: "Workhorse", 1: "website, open in a tab", 2: "New desk…", 3: "Daily", 4: "website", 5: "New desk…"])
    }
    #endif

    /// Everything 7a showed under a Mac that this menu no longer shows is on that Mac's page in the window: the
    /// explanation, the state's own buttons ("Unlock disk…", "Fix…", "Finish setting up…") and the checklist.
    @Test func everyLineTheMenuNoLongerShowsIsOnTheMacsPage() {
        var checked = 0
        for input in everySampleInput() + moreSampleInputs() + windowSampleInputs() {
            let board = boardFor(input)
            var seen: Set<String> = []
            for g in input.gathered where seen.insert(macID(g)).inserted {
                let block: WorkhorseBlock
                switch g {
                case .checked(let r):
                    block = .of(r, waitingForDeskServer: input.waitingForDeskServer, now: input.now,
                                timeZone: input.timeZone, tabs: input.tabs)
                case .stillChecking(let w): block = .stillChecking(w)
                }
                guard let w = board.workhorses.first(where: { $0.id == macID(g) }) else {
                    Issue.record("no page for \(macID(g))"); continue
                }
                let page = WorkhorsePage(w, now: input.now, timeZone: input.timeZone)
                #expect(page.hint == block.hint, "\(macID(g))")
                let onPage = (page.underHint + page.deskButtons + page.foot).map(\.title)
                for b in block.stateButtons + [block.checklist] { #expect(onPage.contains(b.title), "\(macID(g)): \(b.title)") }
                checked += 1
            }
        }
        #expect(checked > 20)
    }

    // MARK: The picture in the menu bar

    @Test func theIconIsTodaysUntilALineCarriesTheTriangle() {
        for symbol in MenuBarMark.symbols + ["exclamationmark.triangle"] {
            let icon = MenuBarIcon(symbol: symbol, attention: 0)
            #expect(icon.mark == MenuBarMark.of(symbol: symbol) && !icon.showsTriangle)
            #expect(icon.spokenName == MenuBarMark.spokenName(for: symbol))
        }
        let icon = MenuBarIcon(symbol: "lock.circle", attention: 1)
        // The M with its right leg's two lower cells left for the triangle, every cell solid, no black badge.
        #expect(icon.showsTriangle && icon.mark.badge == nil)
        #expect(icon.mark.drawn == Set(IconArt.mCells).subtracting(MenuBarMark.badgeHole))
        #expect(icon.mark.cells.values.allSatisfy { $0 == .solid })
        #expect(icon.mark == MenuBarIcon(symbol: "wifi.slash", attention: 3).mark)
        #expect(MenuBarIcon(symbol: "wifi.slash", attention: 3).spokenName == "3 Macs need attention")
    }

    /// The triangle sits at the M's bottom right, inside the 16 point box and at least half a point clear of every
    /// cell the M draws.
    @Test func theTriangleSitsAtTheBottomRightClearOfTheM() {
        let box = CGRect(x: 0, y: 0, width: MenuBarMark.box, height: MenuBarMark.box)
        let rect = MenuBarIcon.triangleRect
        #expect(box.contains(rect) && rect.maxX == box.maxX && rect.maxY == box.maxY)
        for cell in MenuBarIcon(symbol: "lock.circle", attention: 1).mark.drawn {
            #expect(!MenuBarMark.cellRect(cell).insetBy(dx: -0.5, dy: -0.5).intersects(rect), "\(cell)")
        }
        // At 1 pixel a point the triangle is at least 7 pixels wide.
        #expect(rect.width >= 7 && rect.height >= 6)
    }

    // MARK: The marks' art

    /// Each mark is drawn in a 16 point box, the menu bar's: the dot centred, the triangle across most of it, and
    /// the exclamation mark inside the triangle.
    @Test func theMarksFitTheirBoxes() {
        let box = CGRect(x: 0, y: 0, width: MenuMarkArt.box, height: MenuMarkArt.box)
        #expect(MenuMarkArt.box == MenuBarMark.box)
        #expect(MenuMarkArt.dotRect.midX == box.midX && MenuMarkArt.dotRect.midY == box.midY)
        #expect(MenuMarkArt.dotRect.width == MenuMarkArt.dotRect.height && MenuMarkArt.dotRect.width >= 6)
        #expect(box.contains(MenuMarkArt.triangleRect))
        for rect in [MenuMarkArt.triangleRect, MenuBarIcon.triangleRect] {
            let points = MenuMarkArt.triangle(in: rect)
            #expect(points.count == 3 && points.allSatisfy { rect.insetBy(dx: -0.01, dy: -0.01).contains($0) })
            // The apex at the top middle, the base along the bottom (y runs down).
            #expect(points[0] == CGPoint(x: rect.midX, y: rect.minY))
            #expect(points[1].y == rect.maxY && points[2].y == rect.maxY)
            let (bar, dot) = MenuMarkArt.exclamation(in: rect)
            #expect(bar.minY > rect.minY && dot.maxY < rect.maxY && bar.maxY < dot.minY)
            #expect(bar.midX == rect.midX && dot.midX == rect.midX && bar.width == dot.width)
        }
    }

    /// The colours: the dot stands out from the menu's ground in light and in dark (3:1, the bar WCAG sets for a
    /// picture that carries meaning), and the exclamation mark from the triangle (4.5:1). The triangle is the same
    /// yellow in light and in dark.
    @Test func theColoursStandOut() {
        #expect(Contrast.ratio(MenuMarkArt.dot(dark: false), MenuMarkArt.menuGround(dark: false)) >= 3)
        #expect(Contrast.ratio(MenuMarkArt.dot(dark: true), MenuMarkArt.menuGround(dark: true)) >= 3)
        #expect(Contrast.ratio(MenuMarkArt.triangleFill, MenuMarkArt.exclamationInk) >= 4.5)
        #expect(MenuMarkArt.triangleFill.red > 0xE0 && MenuMarkArt.triangleFill.green > 0xA0
                && MenuMarkArt.triangleFill.blue < 0x40)
    }

    /// The stored copy of the menu writes each line's mark and grey, and reads them back.
    @Test func theStoredFormatKeepsTheMarks() throws {
        let menus = everySampleMenu() + moreSampleMenus() + windowSampleInputs().map(\.menu)
        let back = try storedMenus(text: storedText(menus))
        #expect(back.map(\.items) == menus.map(\.items))
        let items = menus.flatMap(\.items)
        for mark in MenuMark.allCases { #expect(items.contains { $0.mark == mark }, "\(mark)") }
        #expect(items.contains { $0.isDimmed })
    }
}
