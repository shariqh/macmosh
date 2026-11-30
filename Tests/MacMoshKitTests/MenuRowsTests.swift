import Foundation
import Testing
@testable import MacMoshKit

/// A locked Mac that can be unlocked over ssh, for look step 7's tests.
private let lockedSpare = CheckResult.sample(.locked, workhorse: .sample(id: "spare", name: "Spare", osVersion: "27.3", arch: "arm64"))

/// The rows the menu's view draws, one for one (issue #107): every decision the view makes is here.
@Suite struct MenuRowsTests {
    /// Look step 7 (issue 200) after the owner's look: one row per Mac, no sections; the view draws `rows`.
    /// Changed on purpose from 7a's `eachMacsLinesAreGroupedUnderItsTitle` and `withNoMacEveryGroupIsARow`.
    @Test func eachMacIsOneRowAndTheMacThatNeedsYouComesFirst() {
        let m = MenuModel.build([.checked(.sampleReady(id: "workhorse", name: "Workhorse")), .checked(lockedSpare)])
        let rows = m.rows
        #expect(rows.map(\.id) == ["wh:spare", "wh:workhorse", "desk:workhorse:website", "wh:workhorse:newDesk",
                                   "top:sep1", "top:add", "top:check"])
        #expect(rows[0].label == "Spare · Locked after a restart" && rows[0].kind == .button(.showPage(workhorse: "spare")))
        #expect(rows[0].mark == .attention && rows[0].spoken == "Spare, Locked after a restart, needs attention")
        guard case .submenu(_, let primary) = rows[1].kind else { Issue.record("the Ready row opens a submenu"); return }
        #expect(rows[1].label == "Workhorse" && rows[1].mark == nil && primary == .showPage(workhorse: "workhorse"))
        #expect(m.rows.count == m.items.filter { !$0.inSubmenu }.count)
    }

    @Test func aReadyMenuIsTheMacsNameItsDesksNewDeskAndTheLastLines() {
        let m = MenuModel.build([.checked(.sampleReady(id: "mbp", name: "MacBook Pro"))])
        let rows = m.rows
        // Changed on purpose for look step 7 (issue 200): the Mac's line shows its page; after the owner's look it
        // is the Mac's name alone, and a desk's row its name, with the dot and no spaces in front.
        #expect(rows.map(\.id) == ["wh:mbp", "desk:mbp:website", "wh:mbp:newDesk", "top:sep1", "top:add", "top:check"])
        #expect(rows.map(\.label) == ["MacBook Pro", "website", "New desk…", "", "Add a Mac…", "Check now"])
        #expect(rows.map(\.mark) == [nil, .openInTab, .room, nil, nil, nil])
        guard case .submenu(let head, let primary) = rows[0].kind,
              case .submenu(let desk, let open) = rows[1].kind else {
            Issue.record("the Mac's line and the desk should open submenus"); return
        }
        #expect(primary == .showPage(workhorse: "mbp"))   // the Mac's row shows the Mac's page
        #expect(open == .tab(["connect", "mbp", "website"]))
        #expect(rows[1].title == "website")
        #expect(rows[2].kind == .button(.tab(["desk", "new", "mbp"])))
        #expect(rows[3].kind == .separator)
        #expect(rows[5].kind == .button(.refresh))

        // Inside a submenu nothing is indented.
        // Changed on purpose for issue #124: the summary is one fact per line, each grey text.
        #expect(head.map(\.label) == ["Share screen", "Turn on lid-closed mode…", "Restart…", "",
                                      "Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%",
                                      "Home address reachable from here: yes", "", "Run the checklist…"])
        #expect(head.map(\.kind) == [
            .button(.run(["screen", "mbp"])), .button(.tab(["power", "mbp", "lid", "on"])), .button(.tab(["restart", "mbp"])),
            .separator, .text, .text, .text, .text, .text, .separator, .button(.tab(["prepare", "mbp", "--pause"])),
        ])
        // Changed on purpose after the owner's look: what the desk's row said after its name comes first, as text.
        #expect(desk.map(\.label) == ["2 windows: zsh, vim, open in 1 tab", "", "Open website", "New window", "",
                                      "Rename website…", "Remove website…"])
        #expect(desk.first?.kind == .text && desk[2].kind == .button(.tab(["connect", "mbp", "website"])))
    }

    /// The two tab actions of issue #120 are drawn as any other action: a line that does one is a button, and a
    /// row that opens a submenu carries one as its primary action. Nothing builds them yet.
    @Test func theTabsAndFocusActionsAreButtonsAndPrimaryActions() {
        let open = ["connect", "mbp", "website", "--window", "@1"]
        let focus = MenuAction.focus(label: "9f3a1c2e", orOpen: open)
        let tabs = MenuAction.tabs([open, ["connect", "mbp", "website", "--window", "@2"]])
        let menu = MenuLines(symbol: "checkmark.circle", entries: [
            MenuEntry(id: "desk:mbp:website", title: "website", action: focus,
                      submenu: [MenuEntry(id: "desk:mbp:website:open", title: "Open website in 2 tabs", action: tabs)]),
        ])
        #expect(menu.rows.map(\.kind) == [.submenu([MenuRow(id: "desk:mbp:website:open", label: "Open website in 2 tabs",
                                                           title: "Open website in 2 tabs", kind: .button(tabs),
                                                           spoken: "Open website in 2 tabs")],
                                                   primaryAction: focus)])
        #expect(menu.items.map(\.action) == [focus, tabs])
    }

    /// A menu with no submenu is drawn as before: each line at its indent, three spaces a level, unless it has a mark
    /// (look step 7 after the owner's look: the mark's room is its indent); a line with no action is text, a separator
    /// a divider, anything else a button.
    @Test func aMenuWithNoSubmenuIsDrawnLineForLineAsBefore() {
        let flat = (everySampleMenu() + moreSampleMenus()).filter { !$0.hasSubmenu }
        #expect(flat.count >= 9)
        for menu in flat {
            let rows = menu.rows
            #expect(rows.map(\.label) == menu.items.map {
                ($0.mark == nil ? String(repeating: "   ", count: $0.indent) : "") + $0.title })
            #expect(rows.map(\.title) == menu.items.map(\.title))
            for (row, item) in zip(rows, menu.items) {
                let want: MenuRow.Kind = item.isSeparator ? .separator : item.action == .none ? .text : .button(item.action)
                #expect(row.kind == want, "\(item.title)")
            }
        }
    }

    @Test func theRowsCarryTheTreesIDs() {
        for menu in everySampleMenu() + moreSampleMenus() {
            func ids(_ rows: [MenuRow]) -> [String] {
                rows.flatMap { row -> [String] in
                    if case .submenu(let lines, _) = row.kind { return [row.id] + ids(lines) }
                    return [row.id]
                }
            }
            let rowIDs = ids(menu.rows)
            #expect(Set(rowIDs) == Set(allIDs(menu.entries)))
            #expect(Set(rowIDs).count == rowIDs.count)
        }
    }

    /// Sign-ins off: changed on purpose after the owner's look (look step 7, issue 200), from
    /// `withSignInsOffTheHintAndFixAreTopLevelRows`: the hint and Fix… are on the Mac's page; the Mac's row says
    /// "Sign-ins off" with the triangle, and its desks follow.
    @Test func withSignInsOffTheMacsRowSaysSoAndItsDesksFollow() {
        let m = MenuModel.build([.checked(.sample(.ready(signIns: false), status: .sampleWithDesk))])
        let rows = m.rows
        #expect(rows.map(\.label).prefix(3) == ["MacBook Pro · Sign-ins off", "website", "New desk…"])
        #expect(rows[0].mark == .attention && !rows.contains { $0.id.hasSuffix(":hint") || $0.id.hasSuffix(":fix") })
    }
}
