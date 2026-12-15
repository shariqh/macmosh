#if DEBUG
import Foundation
import Testing
@testable import MacMoshKit

/// The sample menus CI takes pictures of (issue #113). They are built by the real model, so these
/// tests only check that each sample is the menu its name promises.
@Suite struct SampleMenuTests {
    private func menu(_ sample: SampleMenu, change: Int = 0) -> MenuLines {
        MenuModel.build(sample.gathered(change: change))
    }

    @Test func theSixDeskSampleHasSixDeskRowsOneClosedAndOneWithThreeWindows() {
        let rows = menu(.sixDesks).rows
        #expect(headlines(menu(.sixDesks)).first == "Workhorse · Ready")
        let desks = rows.filter { $0.id.hasPrefix("desk:workhorse:") }
        #expect(desks.map(\.id) == ["website", "api", "notes", "blog", "shop", "garden"].map { "desk:workhorse:\($0)" })
        // Changed on purpose after the owner's look (look step 7, issue 200): a desk's row is its name; what its
        // brackets said is its submenu's first line.
        #expect(desks[0].title == "website" && desks[5].title == "garden" && desks[5].isDimmed)
        guard case .submenu(let website, _) = desks[0].kind else { Issue.record("website opens a submenu"); return }
        #expect(website.first?.title == "3 windows: claude, zsh, vim, kept running, permanent, open in 2 tabs")
        // Every desk's row opens a submenu and opens the desk when clicked.
        for desk in desks {
            guard case .submenu(let lines, let primary) = desk.kind else {
                Issue.record("\(desk.id) should open a submenu"); continue
            }
            #expect(primary != nil)
            #expect(lines.contains { $0.id == "\(desk.id):open" })
        }
        // The rows the CI job clicks.
        guard case .submenu(let api, _) = desks[1].kind else { return }
        #expect(api.map(\.id).contains("desk:workhorse:api:window"))
        #expect(menu(.sixDesks).symbol == "checkmark.circle")
    }

    @Test func eachOtherSampleIsTheStateItsNameSays() {
        #expect(menu(.signInsOff).symbol == "exclamationmark.circle")
        // Changed on purpose after the owner's look (look step 7, issue 200): Fix… is on the Mac's page, not here.
        #expect(macLines(menu(.signInsOff)) == ["Workhorse · Sign-ins off"])
        #expect(!menu(.signInsOff).rows.contains { $0.id == "wh:workhorse:fix" })
        #expect(headlines(menu(.locked)).first == "Workhorse · Locked after a restart")
        #expect(!menu(.locked).hasSubmenu)
        #expect(headlines(menu(.waitingForLogin)).first == "Workhorse · Waiting for login")
        // Look step 7 (issue 200): the Mac that needs you comes first.
        #expect(headlines(menu(.twoWorkhorses)) == ["Spare · Locked after a restart", "Workhorse · Ready"])
        #expect(menu(.twoWorkhorses).hasSubmenu)
        #expect(menu(.noWorkhorses).items.count == 2)
        #expect(SampleMenu.noWorkhorses.workhorses.isEmpty)
    }

    /// Look step 6: the menu-bar mark of every state can be pictured.
    @Test func theMenuBarSamplesShowTheirStates() {
        #expect(menu(.cantReach).symbol == "wifi.slash" && headlines(menu(.cantReach)).first == "Workhorse · Can't reach it")
        #expect(menu(.notSetUp).symbol == "wrench.and.screwdriver")
        #expect(headlines(menu(.notSetUp)).first == "Workhorse · Needs setting up")
        #expect(menu(.stillChecking).symbol == "ellipsis.circle")
        #expect(headlines(menu(.stillChecking)).first == "Workhorse · Still checking…")
        for s in [SampleMenu.cantReach, .notSetUp, .stillChecking] { #expect(s.workhorses.map(\.id) == ["workhorse"]) }
    }

    @Test func theChangingSampleDiffersAtEveryChangeAndAddsAndRemovesADeskInTurn() {
        let menus = (0..<4).map { menu(.changing, change: $0) }
        for i in 1..<menus.count { #expect(menus[i] != menus[i - 1]) }
        let scratch = menus.map { $0.rows.contains { $0.id == "desk:workhorse:scratch" } }
        #expect(scratch == [false, true, false, true])
        // The row CI rests on stays the same, so the pointer stays on it.
        for m in menus {
            #expect(m.rows.first { $0.id == "desk:workhorse:website" }?.title
                    == menu(.sixDesks).rows.first { $0.id == "desk:workhorse:website" }?.title)
        }
    }

    /// The sample CI takes pictures of for issue #124: a script report with window details and labels, and
    /// stand-in records for its tabs, so website has a window in a tab, one open in another tab and one with no
    /// tab. Its script is 0.11.0 (issue 144), so each open desk also has Name a window….
    @Test func theWindowsSampleHasEveryKindOfWindowLine() {
        let menu = MenuModel.build(SampleMenu.windows.gathered(change: 0),
                                   tabs: TabsOnThisMac(records: SampleMenu.windowRecords(openedAt: Date()), terminal: .iterm2))
        // Changed on purpose after the owner's look (look step 7, issue 200): the Mac's line is its name, a desk's
        // its name; what a desk's row said after the name is its submenu's first line, then a separator.
        let block = menu.entries[0]
        #expect(([block] + block.children).map(\.title) == [
            "Workhorse", "website", "api", "notes", "blog", "shop", "garden", "New desk…",
        ])
        let website = entry(menu.entries, "desk:workhorse:website")?.submenu ?? []
        #expect(website.map(\.title) == [
            "3 windows, 2 in tabs", "", "Open the 1 window not in a tab", "", "claude (in a tab)", "zsh (open in another tab)", "vim", "",
            "New window", "Name a window…", "", "Rename website…", "Remove website…", "kept running, permanent",
        ])
        #expect(entry(menu.entries, "desk:workhorse:website:nameWindow")?.action == .tab(["desk", "name-window", "workhorse", "website"]))
        // The rows the CI job clicks: a window with no tab, and one in a tab.
        #expect(entry(menu.entries, "desk:workhorse:website:win:@3")?.action
                == .tab(["connect", "workhorse", "website", "--window", "@3"]))
        guard case .focus(let label, _)? = entry(menu.entries, "desk:workhorse:website:win:@1")?.action else {
            Issue.record("claude's line should bring its tab forward"); return
        }
        #expect(SampleMenu.windowRecords(openedAt: Date()).contains { $0.label == label })
        #expect(entry(menu.entries, "desk:workhorse:shop")?.submenu.map(\.title).prefix(6)
                == ["2 windows, 1 in a tab", "", "Open the 1 window not in a tab", "", "web (in 2 tabs)", "web (window 1)"])
        // The workhorse's submenu: the summary one fact per line.
        #expect(block.submenu.filter { $0.id.contains(":summary:") }.map(\.title)
                == ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"])
    }

    /// The stand-in records are live by the sample's own stand-in, never by this Mac's processes.
    @Test func theWindowsSamplesRecordsAreLiveByTheStandIn() {
        let probe = SampleAlive()
        for record in SampleMenu.windowRecords(openedAt: Date()) {
            #expect(probe.exists(record.pid) && probe.startTime(of: record.pid) == record.started)
            #expect(TabLabel.isValid(record.label) && TabRecord.isTerminalDevice(record.tty))
        }
    }

    @Test func aSampleRunsNothingReal() async {
        let outcome = await SampleMenu.actions.outcome(of: .tab(["connect", "workhorse", "website"]), title: "website")
        #expect(outcome == ActionOutcome(summary: "tab opened", notice: nil))
        let ran = await SampleMenu.actions.outcome(of: .run(["desk", "window", "workhorse", "api"]), title: "New window")
        #expect(ran == ActionOutcome(summary: "ran", notice: nil))
    }
}
#endif
