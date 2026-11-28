import AppKit
import Foundation
import Testing
@testable import MacMoshKit

private func titles(_ menu: MenuLines) -> [String] { menu.items.map(\.title) }

private func item(_ menu: MenuLines, _ title: String) -> MenuItem? { menu.items.first { $0.title == title } }

private func menu(_ state: WorkhorseState, workhorse: Workhorse = .sample(), status: HostStatus? = nil,
                  homeReachable: Bool? = nil) -> MenuLines {
    MenuModel.build([.checked(.sample(state, workhorse: workhorse, status: status, homeReachable: homeReachable))])
}

/// One Mac in a state, its id lower case and its name upper case, with a Ready report.
private func mac(_ id: String, _ state: WorkhorseState) -> Gathered {
    .checked(.sample(state, workhorse: .sample(id: id, name: id.uppercased()), status: .sampleReady))
}

@Suite struct MenuModelTests {
    // MARK: Look step 7 (issue 200): the Mac that needs you comes first

    @Test func theMacThatNeedsYouComesFirstInTheMenuBarsOrder() {
        let gathered: [Gathered] = [mac("a", .ready(signIns: true)), mac("b", .locked), mac("c", .notSetUp(.hostScriptMissing)),
            mac("d", .ready(signIns: false)), mac("e", .cantVerify), .stillChecking(.sample(id: "f", name: "F")),
            mac("g", .notSetUp(.deskServerDown)), mac("h", .notSetUp(.notPaired)), mac("i", .cantReach(.nothingAnswers)),
            mac("j", .waitingForLogin)]
        #expect(MenuModel.menuOrder(gathered, waitingForDeskServer: ["g"]) == [4, 1, 9, 8, 2, 7, 3, 0, 5, 6])
        let m = MenuModel.build(gathered, waitingForDeskServer: ["g"])
        #expect(headlines(m) == ["E · Can't verify it", "B · Locked after a restart", "J · Waiting for login",
            "I · Can't reach it", "C · Needs setting up", "H · Not paired", "D · Ready, sign-ins off", "A · Ready",
            "F · Still checking…", "G · Waiting for the desk server"])
        #expect(m.symbol == MenuModel.symbol(for: .cantVerify))
    }

    @Test func noMacThatNeedsYouKeepsTheSavedOrder() {
        let g = [mac("a", .ready(signIns: true)), .stillChecking(.sample(id: "b", name: "B")), mac("c", .ready(signIns: true))]
        #expect(MenuModel.menuOrder(g) == [0, 1, 2])
    }

    /// Review Focus 1: two Macs of equal rank keep their saved order, and a repeated id still numbers `#2` in tree order.
    @Test func equalRanksKeepTheSavedOrderEvenWithARepeatedID() {
        let g = [mac("a", .ready(signIns: true)), mac("s", .locked), mac("s", .locked)]
        #expect(MenuModel.menuOrder(g) == [1, 2, 0])
        #expect(MenuModel.build(g).entries.map(\.id).filter { $0.hasPrefix("wh:") } == ["wh:s", "wh:s#2", "wh:a"])
    }

    /// Review Focus 2: the wait for the desk server does not need you and keeps its place; a desk server really off does.
    @Test func theWaitForTheDeskServerIsNotAMacThatNeedsYou() {
        let g = [mac("a", .ready(signIns: true)), mac("b", .notSetUp(.deskServerDown)), mac("c", .notSetUp(.deskServerDown))]
        #expect(headlines(MenuModel.build(g, waitingForDeskServer: ["b"]))
                == ["C · Desk server is off", "A · Ready", "B · Waiting for the desk server"])
    }

    /// Changed on purpose for issue #107: the headline's submenu first, then the desk's row and its
    /// submenu, then New desk…. Changed on purpose for issue #124: the summary is one fact per line.
    /// Changed on purpose for look step 7 (issue 200): the Mac's name as a title, then the state's words.
    @Test func theReadyMenuMatchesTheDesign() {
        let menu = MenuModel.build([.checked(.sampleReady(id: "mbp", name: "MacBook Pro"))])
        let expected: [String] = [
            "MacBook Pro", "Ready", "Share screen", "Turn on lid-closed mode…", "Restart…", "",
            "Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%",
            "Home address reachable from here: yes", "", "Run the checklist…",
            "website (2 windows: zsh, vim, open in 1 tab)", "Open website", "New window", "",
            "Rename website…", "Remove website…", "New desk…",
        ]
        #expect(Array(titles(menu).prefix(expected.count)) == expected)
        #expect(menu.symbol == "checkmark.circle")
        #expect(menu.items[13].action == .tab(["connect", "mbp", "website"]))
        #expect(menu.items[14].action == .tab(["connect", "mbp", "website"]))
    }

    /// Changed on purpose for issue #107: the positions are the new ones, and each line says whether it
    /// opens a submenu or is inside one. Changed for issue #124: the summary's three more lines move them.
    @Test func theReadyMenuHasTheDesignsActionsAndIndents() {
        let menu = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        // Changed for look step 7 (issue 200): line 0 is the Mac's name, so each line moves by one, and the state
        // line's row shows the Mac's page.
        #expect(menu.items[0].isSectionTitle && menu.items[0].action == .none)
        #expect(menu.items[1].indent == 0 && menu.items[1].opensSubmenu && menu.items[1].action == .showPage(workhorse: "mbp"))
        #expect(menu.items[13].indent == 1 && menu.items[13].opensSubmenu && !menu.items[13].inSubmenu)
        #expect(menu.items[15].indent == 2 && menu.items[15].inSubmenu)
        #expect(menu.items[15].action == .run(["desk", "window", "mbp", "website"]))
        #expect(item(menu, "New desk…")?.action == .tab(["desk", "new", "mbp"]))
        #expect(item(menu, "New desk…")?.inSubmenu == false)
        #expect(item(menu, "Share screen")?.action == .run(["screen", "mbp"]))
        #expect(item(menu, "Restart…")?.action == .tab(["restart", "mbp"]))
        #expect(item(menu, "Restart…")?.indent == 1)
        #expect(item(menu, "Restart…")?.inSubmenu == true)
    }

    // MARK: the lid-closed switch

    private func lidMenu(lid: Int?, laptop: Bool = true) -> MenuLines {
        var status = HostStatus.sampleWithDesk
        status.power.disableSleep = lid
        if !laptop { status.battery = .init(present: false, onAC: nil, percent: nil) }
        return MenuModel.build([.checked(.sample(.ready(signIns: true), workhorse: .sample(id: "mbp"), status: status))])
    }

    @Test func aLaptopWithTheLidSettingOffOffersToTurnItOn() {
        for lid in [0, nil] as [Int?] {
            let m = lidMenu(lid: lid)
            #expect(item(m, "Turn on lid-closed mode…")?.action == .tab(["power", "mbp", "lid", "on"]))
            #expect(item(m, "Turn on lid-closed mode…")?.indent == 1)
            #expect(item(m, "Turn off lid-closed mode…") == nil)
        }
    }

    @Test func aLaptopWithTheLidSettingOnOffersToTurnItOff() {
        let m = lidMenu(lid: 1)
        #expect(item(m, "Turn off lid-closed mode…")?.action == .tab(["power", "mbp", "lid", "off"]))
        #expect(item(m, "Turn on lid-closed mode…") == nil)
    }

    /// Changed on purpose for issue #107: the headline's submenu reads Share screen, the lid line, Restart….
    @Test func theLidItemComesRightBeforeRestart() {
        let t = titles(lidMenu(lid: 1))
        let restart = t.firstIndex(of: "Restart…")
        #expect(restart != nil)
        #expect(restart.map { t[$0 - 1] } == "Turn off lid-closed mode…")
        #expect(restart.map { t[$0 - 2] } == "Share screen")
    }

    @Test func aMacWithNoBatteryHasNoLidItem() {
        for lid in [0, 1, nil] as [Int?] {
            let m = lidMenu(lid: lid, laptop: false)
            #expect(item(m, "Turn on lid-closed mode…") == nil)
            #expect(item(m, "Turn off lid-closed mode…") == nil)
            #expect(!titles(m).contains { $0.contains("Lid-closed") })
        }
    }

    @Test func noLidItemWhenTheWorkhorseIsNotReady() {
        let m = menu(.waitingForLogin, status: .sampleWithDesk)
        #expect(!titles(m).contains { $0.contains("lid-closed mode") })
    }

    /// Changed on purpose for issue #107: a Ready block ends with New desk…; its checklist is the last
    /// line of the headline's submenu.
    @Test func theMenuEndsWithNewDeskAndTheTwoButtons() {
        let menu = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        let last = Array(menu.items.suffix(4))
        #expect(last[0].title == "New desk…")
        #expect(last[0].action == .tab(["desk", "new", "mbp"]))
        #expect(item(menu, "Run the checklist…")?.action == .tab(["prepare", "mbp", "--pause"]))
        #expect(item(menu, "Run the checklist…")?.inSubmenu == true)
        #expect(last[1].isSeparator)
        #expect(last[2].title == "Add a Mac…")
        #expect(last[2].action == .tab(["pair"]))
        #expect(last[2].indent == 0)
        #expect(last[3].title == "Check now")
        #expect(last[3].action == .refresh)
    }

    @Test func singularWindowAndTabsAndNoTabs() {
        var status = HostStatus.sampleReady
        status.desks = [
            .init(name: DeskName("notes")!, windows: [.init(index: 0, name: "zsh")], windowCount: 1, attached: 0),
            .init(name: DeskName("api")!, windows: [.init(index: 0, name: "a"), .init(index: 1, name: "b")],
                  windowCount: 2, attached: 2),
        ]
        let m = menu(.ready(signIns: true), status: status)
        #expect(item(m, "notes (1 window: zsh)") != nil)
        #expect(item(m, "api (2 windows: a, b, open in 2 tabs)") != nil)
    }

    @Test func aKeptDeskSaysSo() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("website")!, reopen: true, keep: true, folder: "/Users/alex/site", command: "npm run dev"),
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: ""),
        ]
        status.desks.append(
            .init(name: DeskName("notes")!, windows: [.init(index: 0, name: "zsh")], windowCount: 1, attached: 0))
        let m = menu(.ready(signIns: true), status: status)
        #expect(item(m, "website (2 windows: zsh, vim, kept running, open in 1 tab)") != nil)
        #expect(item(m, "notes (1 window: zsh)") != nil)
    }

    @Test func aClosedPermanentDeskHasALineThatOpensIt() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
                  permanent: true),
        ]
        let m = menu(.ready(signIns: true), status: status)
        let closed = item(m, "notes (closed)")
        #expect(closed?.action == .tab(["connect", "mbp", "notes"]))
        #expect(closed?.indent == 1)
        // After the open desks and before New desk…, with no New window line: there is no desk to add one to.
        // Changed on purpose for issue #107: its submenu starts with Open notes, then a separator.
        let at = titles(m).firstIndex(of: "notes (closed)")
        #expect(at.map { Array(titles(m)[($0 + 1)...($0 + 4)]) } == ["Open notes", "", "Rename notes…", "Remove notes…"])
        #expect(at != nil && titles(m)[at! - 1] == "Remove website…")
        #expect(item(m, "Open notes")?.action == .tab(["connect", "mbp", "notes"]))
    }

    // MARK: rename and remove under each desk

    /// Changed on purpose for issue #107: the line reads New window, and a separator comes before Rename.
    @Test func anOpenDeskHasARenameLineAfterItsNewWindowLine() {
        let m = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        let at = titles(m).firstIndex(of: "New window")
        #expect(at.map { m.items[$0].action } == .run(["desk", "window", "mbp", "website"]))
        #expect(at.map { m.items[$0 + 1].isSeparator } == true)
        #expect(at.map { titles(m)[$0 + 2] } == "Rename website…")
        let rename = item(m, "Rename website…")
        #expect(rename?.action == .tab(["desk", "rename", "mbp", "website"]))
        #expect(rename?.indent == 2)
    }

    @Test func anOpenDeskHasARemoveLineAfterItsRenameLine() {
        let m = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        let at = titles(m).firstIndex(of: "Rename website…")
        #expect(at.map { titles(m)[$0 + 1] } == "Remove website…")
        #expect(at.map { titles(m)[$0 + 2] } == "New desk…")
        let remove = item(m, "Remove website…")
        #expect(remove?.action == .tab(["desk", "remove", "mbp", "website", "--ask"]))
        #expect(remove?.indent == 2)
    }

    /// The order the design draws: each desk, then its own lines, then New desk…. Changed on purpose for
    /// issue #107: each desk's lines are its submenu's, starting with Open.
    @Test func theLinesUnderEachDeskComeInTheDesignsOrder() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
                  permanent: true),
        ]
        let m = menu(.ready(signIns: true), workhorse: .sample(id: "mbp"), status: status)
        let from = titles(m).firstIndex { $0.hasPrefix("website (") }
        let lines = from.map { Array(titles(m)[$0..<($0 + 11)]) }
        #expect(lines == [
            "website (2 windows: zsh, vim, open in 1 tab)", "Open website", "New window", "", "Rename website…",
            "Remove website…", "notes (closed)", "Open notes", "", "Rename notes…", "Remove notes…",
        ])
        #expect(from.map { titles(m)[$0 + 11] } == "New desk…")
        #expect(from.map { m.items[$0..<($0 + 11)].map(\.indent) } == [1, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2])
        #expect(from.map { m.items[$0..<($0 + 11)].map(\.inSubmenu) }
                == [false, true, true, true, true, true, false, true, true, true, true])
        #expect(item(m, "Remove notes…")?.action == .tab(["desk", "remove", "mbp", "notes", "--ask"]))
    }

    @Test func aClosedPermanentDeskHasARenameLine() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
                  permanent: true),
        ]
        let m = menu(.ready(signIns: true), workhorse: .sample(id: "mbp"), status: status)
        // Changed on purpose for issue #107: Open notes and a separator come first.
        let at = titles(m).firstIndex(of: "notes (closed)")
        #expect(at.map { titles(m)[$0 + 3] } == "Rename notes…")
        #expect(item(m, "Rename notes…")?.action == .tab(["desk", "rename", "mbp", "notes"]))
        #expect(item(m, "Rename notes…")?.indent == 2)
    }

    @Test func anOpenPermanentDeskSaysSo() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("website")!, reopen: true, keep: true, folder: "/Users/alex/site",
                  command: "npm run dev", permanent: true),
        ]
        let m = menu(.ready(signIns: true), status: status)
        #expect(item(m, "website (2 windows: zsh, vim, kept running, permanent, open in 1 tab)") != nil)
        #expect(!titles(m).contains("website (closed)"))
    }

    @Test func aDeskThatIsNotPermanentAndHasNoSessionIsNotShown() {
        // A leftover line: the desk's last shell exited, or it ended with the server and won't come back.
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("scratch")!, reopen: false, keep: false, folder: "/Users/alex/x", command: ""),
            .init(name: DeskName("again")!, reopen: true, keep: false, folder: "/Users/alex/y", command: ""),
        ]
        let m = menu(.ready(signIns: true), status: status)
        #expect(!titles(m).contains { $0.hasPrefix("scratch") || $0.hasPrefix("again") })
        #expect(titles(m) == titles(menu(.ready(signIns: true), status: .sampleWithDesk)))
    }

    @Test func theHomeLightIsLeftOutWhenUnknownAndSaysNoWhenNo() {
        let unknown = menu(.ready(signIns: true), status: .sampleWithDesk, homeReachable: nil)
        #expect(!titles(unknown).contains { $0.hasPrefix("Home address") })
        let no = menu(.ready(signIns: true), status: .sampleWithDesk, homeReachable: false)
        #expect(titles(no).contains("Home address reachable from here: no"))
    }

    // MARK: one test per row of the state table

    /// Changed on purpose for issue #107: the hint is the first line at the top level under the headline,
    /// after the headline's submenu in the flat lines.
    @Test func readyWithSignInsOffAddsTheHintAndFix() {
        let m = menu(.ready(signIns: false), status: .sampleWithDesk)
        #expect(m.symbol == "exclamationmark.circle")
        // Changed for look step 7 (issue 200): the Mac's name is line 0, so each line moves by one.
        #expect(headlines(m).first == "MacBook Pro · Ready, sign-ins off")
        let top = m.items.filter { !$0.inSubmenu }.map(\.title)
        #expect(top[2] == "Tools that keep logins in the keychain look signed out here.")
        #expect(top[3] == "Fix…")
        #expect(item(m, "Fix…")?.action == .tab(["prepare", "mbp", "--restart-desk-server", "--pause"]))
        #expect(item(m, "Share screen") != nil)
    }

    @Test func waitingForLoginOffersLogIn() {
        let m = menu(.waitingForLogin)
        #expect(titles(m)[2] == "It is on and unlocked, but nobody has logged in.")
        #expect(item(m, "Log in…  (opens Screen Sharing)")?.action == .run(["screen", "mbp"]))
        #expect(m.symbol == "person.crop.circle.badge.questionmark")
    }

    @Test func lockedOffersUnlock() {
        let able = Workhorse.sample(osVersion: "27.3", arch: "arm64")
        let m = menu(.locked, workhorse: able)
        #expect(titles(m)[2].hasPrefix("The disk is locked"))
        #expect(item(m, "Unlock disk…  (you type the Mac's password)")?.action == .tab(["unlock", "mbp"]))
        #expect(m.symbol == "lock.circle")
    }

    @Test func lockedOnAnOlderMacOffersNoUnlock() {
        let old = Workhorse.sample(osVersion: "15.6", arch: "arm64")
        let m = menu(.locked, workhorse: old)
        #expect(titles(m)[2].hasSuffix("Unlock it at the Mac."))
        #expect(!titles(m).contains { $0.hasPrefix("Unlock disk") })
        let intel = Workhorse.sample(osVersion: "27.3", arch: "x86_64")
        #expect(!titles(menu(.locked, workhorse: intel)).contains { $0.hasPrefix("Unlock disk") })
    }

    @Test func cantVerifyOffersOnlyTheHint() {
        let m = menu(.cantVerify)
        // The name, the state line, the hint, the checklist, a separator, Add a Mac and Check now: no button of its
        // own. Changed for look step 7 (issue 200): the name is a line of its own, and the state line shows the page.
        #expect(titles(m).count == 7)
        #expect(titles(m)[2].hasPrefix("Something answers at its address with a different key."))
        #expect(m.symbol == "exclamationmark.triangle")
        #expect(m.items[2].action == .none)
        #expect(m.items[3].title == "Run the checklist…")
    }

    @Test func cantReachOffersOnlyTheHint() {
        let m = menu(.cantReach(.tailscaleOff))
        #expect(titles(m)[2] == "Tailscale is off on this Mac.")
        #expect(m.items[3].title == "Run the checklist…")
        #expect(m.symbol == "wifi.slash")
    }

    @Test func cantReachShowsWhenItWasLastSeen() {
        let seen = utcDate(2027, 1, 15, 14, 2)
        let w = Workhorse.sample(lastSeen: seen)
        let r = CheckResult.sample(.cantReach(.tailscaleOff), workhorse: w)
        let m = MenuModel.build([.checked(r)], now: formatNow, timeZone: formatZone)
        #expect(titles(m)[2] == "Last seen \(shortClock(seen)). Tailscale is off on this Mac.")
    }

    @Test func notSetUpOffersToFinish() {
        let m = menu(.notSetUp(.hostScriptMissing))
        #expect(titles(m)[2] == "Run: macmosh prepare mbp --fix")
        #expect(item(m, "Finish setting up…")?.action == .tab(["prepare", "mbp", "--fix", "--pause"]))
        #expect(m.symbol == "wrench.and.screwdriver")
    }

    @Test func notPairedOffersPair() {
        let m = menu(.notSetUp(.notPaired))
        #expect(item(m, "Pair…")?.action == .tab(["pair", "mbp"]))
        #expect(item(m, "Finish setting up…") == nil)
    }

    @Test func stillCheckingIsOneLine() {
        let m = MenuModel.build([.stillChecking(.sample(name: "MacBook Pro"))])
        // Changed for look step 7 (issue 200): the Mac's name is line 0, and the state line shows the Mac's page
        // (before: `items[0].action == .none`, which would now pass on the title and check nothing).
        #expect(headlines(m).first == "MacBook Pro · Still checking…")
        #expect(m.items[1].indent == 0)
        #expect(m.items[1].action == .showPage(workhorse: "mbp"))
        #expect(m.items[2].title == "Run the checklist…")
    }

    @Test func eachStateOffersItsButton() {
        let able = Workhorse.sample(osVersion: "27.3", arch: "arm64")
        let rows: [(WorkhorseState, Workhorse, String, MenuAction)] = [
            (.ready(signIns: true), .sample(), "Restart…", .tab(["restart", "mbp"])),
            (.ready(signIns: false), .sample(), "Fix…", .tab(["prepare", "mbp", "--restart-desk-server", "--pause"])),
            (.waitingForLogin, .sample(), "Log in…  (opens Screen Sharing)", .run(["screen", "mbp"])),
            (.locked, able, "Unlock disk…  (you type the Mac's password)", .tab(["unlock", "mbp"])),
            (.notSetUp(.deskServerDown), .sample(), "Finish setting up…", .tab(["prepare", "mbp", "--fix", "--pause"])),
            (.notSetUp(.notPaired), .sample(), "Pair…", .tab(["pair", "mbp"])),
            (.cantVerify, .sample(), "Run the checklist…", .tab(["prepare", "mbp", "--pause"])),
            (.cantReach(.nothingAnswers), .sample(), "Run the checklist…", .tab(["prepare", "mbp", "--pause"])),
        ]
        for (state, w, title, action) in rows {
            let m = menu(state, workhorse: w, status: .sampleWithDesk)
            #expect(item(m, title)?.action == action, "\(state)")
        }
    }

    // MARK: the wait after a login (issue #88)

    @Test func aWorkhorseWaitingForItsDeskServerShowsNoFix() {
        let r = CheckResult.sample(.notSetUp(.deskServerDown), status: .sampleReady)
        let m = MenuModel.build([.checked(r)], waitingForDeskServer: ["mbp"])
        // Changed for look step 7 (issue 200): the Mac's name, then the state's words, which show the Mac's page.
        #expect(titles(m) == ["MacBook Pro", "Waiting for the desk server", MenuModel.waitingForDeskServerHint,
                              "Run the checklist…", "", "Add a Mac…", "Check now"])
        #expect(headlines(m) == ["MacBook Pro · Waiting for the desk server"])
        #expect(m.items[1].indent == 0)
        #expect(m.items[1].action == .showPage(workhorse: "mbp"))
        #expect(item(m, "Finish setting up…") == nil)
        let actions = m.items.map(\.action).filter { if case .tab = $0 { return true }; if case .run = $0 { return true }; return false }
        #expect(actions == [.tab(["prepare", "mbp", "--pause"]), .tab(["pair"])])
        #expect(m.symbol == "ellipsis.circle")
    }

    @Test func theHintIsTheTwoTrueSentences() {
        #expect(MenuModel.waitingForDeskServerHint == "Someone has logged in and the desk server isn't running yet. MacMosh's login agent starts it after a login; if it still isn't running in a minute, this menu says so.")
    }

    @Test func theWaitOnlyChangesDeskServerDown() {
        let states: [WorkhorseState] = [.ready(signIns: true), .notSetUp(.notPaired), .waitingForLogin]
        for state in states {
            let r = CheckResult.sample(state, status: .sampleWithDesk, homeReachable: true)
            #expect(MenuModel.build([.checked(r)], waitingForDeskServer: ["mbp"]) == MenuModel.build([.checked(r)]), "\(state)")
        }
    }

    @Test func aWaitingWorkhorseDoesNotPickTheIcon() {
        let a = CheckResult.sampleReady(id: "a", name: "A")
        let b = CheckResult.sample(.notSetUp(.deskServerDown), workhorse: .sample(id: "b", name: "B"), status: .sampleReady)
        let m = MenuModel.build([.checked(a), .checked(b)], waitingForDeskServer: ["b"])
        #expect(m.symbol == "checkmark.circle")
        let t = headlines(m)
        let ready = t.firstIndex(of: "A · Ready")
        let waiting = t.firstIndex(of: "B · Waiting for the desk server")
        #expect(ready != nil && waiting != nil && ready! < waiting!)
    }

    // MARK: the whole menu

    @Test func noWorkhorsesOffersAddAMac() {
        let m = MenuModel.build([])
        #expect(titles(m) == ["No remote Macs yet", "Add a Mac…"])
        #expect(m.items[1].action == .tab(["pair"]))
        #expect(m.symbol == "plus.circle")
    }

    @Test func eachWorkhorseGetsItsOwnBlockInOrder() {
        let m = MenuModel.build([
            .checked(.sampleReady(id: "a", name: "Alpha")),
            .stillChecking(.sample(id: "b", name: "Beta")),
        ])
        // Changed for look step 7 (issue 200): each Mac's name as a title, then its state's words.
        let heads = m.items.filter { $0.indent == 0 && !$0.isSeparator }.map(\.title)
        #expect(heads == ["Alpha", "Ready", "Beta", "Still checking…", "Add a Mac…", "Check now"])
        #expect(headlines(m) == ["Alpha · Ready", "Beta · Still checking…"])
        #expect(m.items.filter { $0.title == "Run the checklist…" }.count == 2)
        #expect(m.symbol == "checkmark.circle")
    }

    @Test func theMostUrgentStatePicksTheIcon() {
        let order: [WorkhorseState] = [
            .cantVerify, .locked, .waitingForLogin, .cantReach(.nothingAnswers), .notSetUp(.notPaired),
            .ready(signIns: false), .ready(signIns: true),
        ]
        for i in order.indices {
            // Whatever comes after state i is less urgent, whatever the order they are given in.
            let rest = Array(order[i...])
            #expect(MenuModel.mostUrgent(rest) == order[i])
            #expect(MenuModel.mostUrgent(rest.reversed()) == order[i])
        }
        #expect(MenuModel.mostUrgent([]) == nil)

        let expectedSymbols: [String] = [
            "exclamationmark.triangle", "lock.circle", "person.crop.circle.badge.questionmark", "wifi.slash",
            "wrench.and.screwdriver", "exclamationmark.circle", "checkmark.circle",
        ]
        #expect(order.map(MenuModel.symbol(for:)) == expectedSymbols)

        let mixed = MenuModel.build([.checked(.sampleReady()), .checked(.sample(.locked))])
        #expect(mixed.symbol == "lock.circle")
    }

    @Test func everySymbolExists() {
        var names = Set(everySampleMenu().map(\.symbol))
        names.insert(MenuModel.noWorkhorsesSymbol)
        names.insert(MenuModel.stillCheckingSymbol)
        #expect(names.count >= 8)
        for name in names {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @Test func everyTabAndRunActionUsesOnlyPlainWords() {
        var seen = 0
        for menu in everySampleMenu() {
            for item in menu.items {
                switch item.action {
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
                for word in item.action.words { #expect(PlainWords.isPlain(word), "\(word)") }
            }
        }
        #expect(seen > 20)
    }

    /// Every word an action hands on: each argument of every tab, and a focus action's label (issue #120).
    @Test func anActionsWordsAreEveryArgumentAndTheLabel() {
        let one = ["connect", "workhorse", "website", "--window", "@1"]
        let two = ["connect", "workhorse", "website", "--window", "@2"]
        #expect(MenuAction.tab(one).words == one)
        #expect(MenuAction.run(["desk", "window", "workhorse", "website"]).words == ["desk", "window", "workhorse", "website"])
        #expect(MenuAction.tabs([one, two]).words == one + two)
        #expect(MenuAction.tabs([]).words.isEmpty)
        #expect(MenuAction.focus(label: "9f3a1c2e", orOpen: one).words == ["9f3a1c2e"] + one)
        #expect(MenuAction.refresh.words.isEmpty)
        #expect(MenuAction.none.words.isEmpty)
        for word in MenuAction.tabs([one, two]).words + MenuAction.focus(label: "9f3a1c2e", orOpen: one).words {
            #expect(PlainWords.isPlain(word), "\(word)")
        }
        #expect(!MenuAction.focus(label: "9f3a 1c2e", orOpen: one).words.allSatisfy(PlainWords.isPlain))
        #expect(!MenuAction.tabs([one, ["connect", "a b"]]).words.allSatisfy(PlainWords.isPlain))
    }

    @Test func plainWordsAreLettersDigitsAndTheListedMarks() {
        #expect(PlainWords.isPlain("a1@%+=:,./_-Z"))
        #expect(!PlainWords.isPlain(""))
        for bad in ["a b", "a'b", "a;b", "a$b", "a|b", "a\nb", "é", "a\"b", "a\\b", "a(b"] {
            #expect(!PlainWords.isPlain(bad), "\(bad)")
        }
    }
}

/// "14:02", in the test's time zone.
private func shortClock(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = formatZone
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

@Suite struct MenuDataTests {
    @Test func rendersWithinTheBudgetWhenNothingAnswers() async {
        let slow = FakeRunner.sleeping(.seconds(30))
        let clock = ContinuousClock()
        let start = clock.now
        let gathered = await MenuData.gather([.sample(id: "a"), .sample(id: "b")],
                                             checker: StatusChecker(runner: slow, paths: .test, hints: FixedHints(.allFine)),
                                             budget: .seconds(1))
        // The runner would take 30 seconds; the budget is 1. The bound sits well between the two, because
        // a busy CI machine has started this test seconds late (3.4 s seen with a 3 s bound, issue #137).
        // It still fails if the budget is ignored and the gather waits for the runner.
        #expect(clock.now - start < .seconds(15))
        #expect(MenuModel.build(gathered).items.contains { $0.title.hasSuffix("Still checking…") })
        #expect(gathered == [.stillChecking(.sample(id: "a")), .stillChecking(.sample(id: "b"))])
    }

    @Test func aFastWorkhorseIsCheckedAndASlowOneIsNot() async {
        let runner = FakeRunner { argv in
            guard sshTarget(argv) == "alex@fast" else { return sshTimedOut }
            return FakeRunner.ok("")
        }
        // The slow one's runner never answers in time: a runner that sleeps only for its address.
        let mixed = MixedRunner(fast: "alex@fast", fastAnswer: runner)
        let list = [Workhorse.sample(id: "slow", mainAddress: "slow"), Workhorse.sample(id: "fast", mainAddress: "fast")]
        let gathered = await MenuData.gather(list, checker: StatusChecker(runner: mixed, paths: .test, hints: FixedHints(.allFine)),
                                             budget: .seconds(2))
        #expect(gathered.count == 2)
        #expect(gathered[0] == .stillChecking(list[0]))
        if case .checked(let result) = gathered[1] { #expect(result.workhorse.id == "fast") } else { Issue.record("fast was not checked") }
    }

    @Test func noWorkhorsesGatherNothingAtOnce() async {
        let clock = ContinuousClock()
        let start = clock.now
        let gathered = await MenuData.gather([], checker: StatusChecker(runner: FakeRunner.sleeping(.seconds(30)), paths: .test,
                                                                       hints: FixedHints(.allFine)), budget: .seconds(20))
        #expect(gathered.isEmpty)
        // Well under the 20-second budget, with room for a busy machine (issue #137).
        #expect(clock.now - start < .seconds(10))
    }

    @Test func everythingAnsweringEndsTheCallBeforeTheBudget() async {
        let quick = FakeRunner { _ in sshTimedOut }
        let clock = ContinuousClock()
        let start = clock.now
        let gathered = await MenuData.gather([.sample(id: "a"), .sample(id: "b")],
                                             checker: StatusChecker(runner: quick, paths: .test, hints: FixedHints(.allFine)),
                                             budget: .seconds(30))
        // Well under the 30-second budget, with room for a busy machine (issue #137).
        #expect(clock.now - start < .seconds(15))
        #expect(gathered.count == 2)
        for entry in gathered { if case .stillChecking = entry { Issue.record("expected a checked result") } }
    }

    @Test func theResultsKeepTheOrderOfTheInput() async {
        let quick = FakeRunner { _ in sshTimedOut }
        let list = (0..<6).map { Workhorse.sample(id: "w\($0)", name: "W\($0)") }
        let gathered = await MenuData.gather(list, checker: StatusChecker(runner: quick, paths: .test, hints: FixedHints(.allFine)),
                                             budget: .seconds(30))
        let ids: [String] = gathered.map { entry in
            switch entry {
            case .checked(let r): return r.workhorse.id
            case .stillChecking(let w): return w.id
            }
        }
        #expect(ids == list.map(\.id))
    }
}

/// Answers quickly for one ssh target and hangs (until cancelled) for every other.
private struct MixedRunner: CommandRunner {
    let fast: String
    let fastAnswer: FakeRunner

    func run(_ executable: String, _ arguments: [String], environment: [String: String],
             stdin: Data?, timeout: Duration) async -> CommandResult {
        if (([executable] + arguments).contains(fast)) {
            return await fastAnswer.run(executable, arguments, environment: environment, stdin: stdin, timeout: timeout)
        }
        try? await Task.sleep(for: .seconds(30))
        return CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true)
    }
}
