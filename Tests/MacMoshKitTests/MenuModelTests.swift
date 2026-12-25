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

/// The block a Mac's page draws for a state (look step 7 after the owner's look, issue 200): its hint and its buttons
/// left the menu for the page, so the tests of each state's hint and button read them here.
private func page(_ state: WorkhorseState, workhorse: Workhorse = .sample(), status: HostStatus? = nil) -> WorkhorseBlock {
    .of(.sample(state, workhorse: workhorse, status: status), waitingForDeskServer: [], now: Date(), timeZone: .current)
}

private func button(_ block: WorkhorseBlock, _ title: String) -> ActionButton? { block.buttons.first { $0.title == title } }

/// A desk's submenu's first line (look step 7 after the owner's look): what its row said after its name.
private func about(_ menu: MenuLines, _ desk: String) -> String? {
    allEntries(menu.entries).first { $0.id.hasSuffix(":\(desk):about") }?.title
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
    /// Changed on purpose for look step 7 (issue 200), after the owner's look: the Mac's name alone, a desk's name
    /// alone, and what its row said after the name as its submenu's first line.
    @Test func theReadyMenuMatchesTheDesign() {
        let menu = MenuModel.build([.checked(.sampleReady(id: "mbp", name: "MacBook Pro"))])
        let expected: [String] = [
            "MacBook Pro", "Share screen", "Turn on lid-closed mode…", "Restart…", "",
            "Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%",
            "Home address reachable from here: yes", "", "Run the checklist…",
            "website", "2 windows: zsh, vim, open in 1 tab", "", "Open website", "New window", "",
            "Rename website…", "Remove website…", "New desk…",
        ]
        #expect(Array(titles(menu).prefix(expected.count)) == expected)
        #expect(menu.symbol == "checkmark.circle")
        #expect(menu.items[12].action == .tab(["connect", "mbp", "website"]))
        #expect(menu.items[15].action == .tab(["connect", "mbp", "website"]))
    }

    /// Changed on purpose for issue #107: the positions are the new ones, and each line says whether it
    /// opens a submenu or is inside one. Changed for issue #124: the summary's three more lines move them.
    @Test func theReadyMenuHasTheDesignsActionsAndIndents() {
        let menu = MenuModel.build([.checked(.sampleReady(id: "mbp"))])
        // Changed for look step 7 (issue 200): the Mac's line's row shows the Mac's page. After the owner's look the
        // desk's submenu starts with what its row said after the name, then a separator, so its lines move by two.
        #expect(menu.items[0].indent == 0 && menu.items[0].opensSubmenu && menu.items[0].action == .showPage(workhorse: "mbp"))
        #expect(menu.items[12].indent == 1 && menu.items[12].opensSubmenu && !menu.items[12].inSubmenu)
        #expect(menu.items[16].indent == 2 && menu.items[16].inSubmenu)
        #expect(menu.items[16].action == .run(["desk", "window", "mbp", "website"]))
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
        // Changed on purpose after the owner's look (look step 7, issue 200): the words are the submenu's first line.
        #expect(about(m, "notes") == "1 window: zsh")
        #expect(about(m, "api") == "2 windows: a, b, open in 2 tabs")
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
        // Changed on purpose after the owner's look (look step 7, issue 200): the words are the submenu's first line.
        #expect(about(m, "website") == "2 windows: zsh, vim, kept running, open in 1 tab")
        #expect(about(m, "notes") == "1 window: zsh")
    }

    @Test func aClosedPermanentDeskHasALineThatOpensIt() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
                  permanent: true),
        ]
        let m = menu(.ready(signIns: true), status: status)
        // Changed on purpose after the owner's look (look step 7, issue 200): the row says "notes", grey; its submenu
        // starts with "closed" and a separator.
        let closed = item(m, "notes")
        #expect(closed?.action == .tab(["connect", "mbp", "notes"]) && closed?.isDimmed == true)
        #expect(closed?.indent == 1)
        // After the open desks and before New desk…, with no New window line: there is no desk to add one to.
        // Changed on purpose for issue #107: its submenu starts with Open notes, then a separator.
        let at = titles(m).firstIndex(of: "notes")
        #expect(at.map { Array(titles(m)[($0 + 1)...($0 + 6)]) } == ["closed", "", "Open notes", "", "Rename notes…",
                                                                    "Remove notes…"])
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
        // Changed on purpose after the owner's look (look step 7, issue 200): each desk's row is its name, and its
        // submenu starts with what the row said after the name, then a separator.
        let from = titles(m).firstIndex(of: "website")
        let lines = from.map { Array(titles(m)[$0..<($0 + 15)]) }
        #expect(lines == [
            "website", "2 windows: zsh, vim, open in 1 tab", "", "Open website", "New window", "", "Rename website…",
            "Remove website…", "notes", "closed", "", "Open notes", "", "Rename notes…", "Remove notes…",
        ])
        #expect(from.map { titles(m)[$0 + 15] } == "New desk…")
        #expect(from.map { m.items[$0..<($0 + 15)].map(\.indent) } == [1, 2, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2])
        #expect(from.map { m.items[$0..<($0 + 15)].map(\.inSubmenu) }
                == [false, true, true, true, true, true, true, true, false, true, true, true, true, true, true])
        #expect(item(m, "Remove notes…")?.action == .tab(["desk", "remove", "mbp", "notes", "--ask"]))
    }

    @Test func aClosedPermanentDeskHasARenameLine() {
        var status = HostStatus.sampleWithDesk
        status.definitions = [
            .init(name: DeskName("notes")!, reopen: false, keep: false, folder: "/Users/alex/notes", command: "",
                  permanent: true),
        ]
        let m = menu(.ready(signIns: true), workhorse: .sample(id: "mbp"), status: status)
        // Changed on purpose for issue #107: Open notes and a separator come first. Changed on purpose after the
        // owner's look (look step 7, issue 200): the row is "notes", and "closed" and a separator come before them.
        let at = titles(m).firstIndex(of: "notes")
        #expect(at.map { titles(m)[$0 + 5] } == "Rename notes…")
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
        // Changed on purpose after the owner's look (look step 7, issue 200): the words are the submenu's first line.
        #expect(about(m, "website") == "2 windows: zsh, vim, kept running, permanent, open in 1 tab")
        #expect(item(m, "website")?.isDimmed == false && !titles(m).contains("closed"))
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
    //
    // Changed on purpose after the owner's look (look step 7, issue 200): a Mac that is not plainly Ready is one line in
    // the menu; its hint and its buttons are on its page in the window, drawn from `WorkhorseBlock`, so these tests
    // read the block (`page`) for them, and the menu for its one line.

    @Test func readyWithSignInsOffAddsTheHintAndFix() {
        let m = menu(.ready(signIns: false), status: .sampleWithDesk)
        #expect(m.symbol == "exclamationmark.circle")
        #expect(headlines(m).first == "MacBook Pro · Ready, sign-ins off")
        #expect(macLines(m) == ["MacBook Pro · Sign-ins off"] && m.entries[0].mark == .attention)
        let b = page(.ready(signIns: false), status: .sampleWithDesk)
        #expect(b.hint == "Tools that keep logins in the keychain look signed out here.")
        #expect(b.stateButtons.map(\.title) == ["Fix…"])
        #expect(button(b, "Fix…")?.action == .tab(["prepare", "mbp", "--restart-desk-server", "--pause"]))
        #expect(item(m, "Share screen") != nil && item(m, "Fix…") == nil)
    }

    @Test func waitingForLoginOffersLogIn() {
        let m = menu(.waitingForLogin)
        #expect(titles(m) == ["MacBook Pro · Waiting for login", "", "Add a Mac…", "Check now"])
        let b = page(.waitingForLogin)
        #expect(b.hint == "It is on and unlocked, but nobody has logged in.")
        #expect(button(b, "Log in…  (opens Screen Sharing)")?.action == .run(["screen", "mbp"]))
        #expect(m.symbol == "person.crop.circle.badge.questionmark")
    }

    @Test func lockedOffersUnlock() {
        let able = Workhorse.sample(osVersion: "27.3", arch: "arm64")
        let m = menu(.locked, workhorse: able)
        #expect(titles(m).first == "MacBook Pro · Locked after a restart" && m.items.count == 4)
        let b = page(.locked, workhorse: able)
        #expect(b.hint?.hasPrefix("The disk is locked") == true)
        #expect(button(b, "Unlock disk…  (you type the Mac's password)")?.action == .tab(["unlock", "mbp"]))
        #expect(m.symbol == "lock.circle")
    }

    @Test func lockedOnAnOlderMacOffersNoUnlock() {
        let old = Workhorse.sample(osVersion: "15.6", arch: "arm64")
        let b = page(.locked, workhorse: old)
        #expect(b.hint?.hasSuffix("Unlock it at the Mac.") == true)
        #expect(!b.buttons.contains { $0.title.hasPrefix("Unlock disk") })
        let intel = Workhorse.sample(osVersion: "27.3", arch: "x86_64")
        #expect(!page(.locked, workhorse: intel).buttons.contains { $0.title.hasPrefix("Unlock disk") })
    }

    @Test func cantVerifyOffersOnlyTheHint() {
        let m = menu(.cantVerify)
        // The Mac's line, a separator, Add a Mac and Check now. Changed for look step 7 (issue 200): the state line
        // shows the page; after the owner's look the hint and the checklist are on the page.
        #expect(titles(m) == ["MacBook Pro · Can't verify it", "", "Add a Mac…", "Check now"])
        #expect(m.symbol == "exclamationmark.triangle")
        let b = page(.cantVerify)
        #expect(b.hint?.hasPrefix("Something answers at its address with a different key.") == true)
        #expect(b.stateButtons.isEmpty && b.buttons.map(\.title) == ["Run the checklist…"])
    }

    @Test func cantReachOffersOnlyTheHint() {
        let m = menu(.cantReach(.tailscaleOff))
        #expect(titles(m).first == "MacBook Pro · Can't reach it")
        let b = page(.cantReach(.tailscaleOff))
        #expect(b.hint == "Tailscale is off on this Mac." && b.buttons.map(\.title) == ["Run the checklist…"])
        #expect(m.symbol == "wifi.slash")
    }

    @Test func cantReachShowsWhenItWasLastSeen() {
        let seen = utcDate(2027, 1, 15, 14, 2)
        let w = Workhorse.sample(lastSeen: seen)
        let r = CheckResult.sample(.cantReach(.tailscaleOff), workhorse: w)
        let b = WorkhorseBlock.of(r, waitingForDeskServer: [], now: formatNow, timeZone: formatZone)
        #expect(b.hint == "Last seen \(shortClock(seen)). Tailscale is off on this Mac.")
    }

    @Test func notSetUpOffersToFinish() {
        let b = page(.notSetUp(.hostScriptMissing))
        #expect(b.hint == "Run: macmosh prepare mbp --fix")
        #expect(button(b, "Finish setting up…")?.action == .tab(["prepare", "mbp", "--fix", "--pause"]))
        #expect(menu(.notSetUp(.hostScriptMissing)).symbol == "wrench.and.screwdriver")
    }

    @Test func notPairedOffersPair() {
        let b = page(.notSetUp(.notPaired))
        #expect(button(b, "Pair…")?.action == .tab(["pair", "mbp"]))
        #expect(button(b, "Finish setting up…") == nil)
    }

    @Test func stillCheckingIsOneLine() {
        let m = MenuModel.build([.stillChecking(.sample(name: "MacBook Pro"))])
        // Changed for look step 7 (issue 200): the line shows the Mac's page. Changed on purpose after the owner's
        // look: it is the whole of the Mac's lines; the checklist is on its page.
        #expect(titles(m) == ["MacBook Pro · Still checking…", "", "Add a Mac…", "Check now"])
        #expect(m.items[0].indent == 0)
        #expect(m.items[0].action == .showPage(workhorse: "mbp"))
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
            #expect(button(page(state, workhorse: w, status: .sampleWithDesk), title)?.action == action, "\(state)")
        }
        // In the menu only a Ready Mac keeps buttons of its own: Restart… in its submenu.
        #expect(item(menu(.ready(signIns: true), status: .sampleWithDesk), "Restart…")?.action == .tab(["restart", "mbp"]))
    }

    // MARK: the wait after a login (issue #88)

    @Test func aWorkhorseWaitingForItsDeskServerShowsNoFix() {
        let r = CheckResult.sample(.notSetUp(.deskServerDown), status: .sampleReady)
        let m = MenuModel.build([.checked(r)], waitingForDeskServer: ["mbp"])
        // Changed for look step 7 (issue 200): the line shows the Mac's page. Changed on purpose after the owner's
        // look: one line, no triangle; the hint and the checklist are on the page.
        #expect(titles(m) == ["MacBook Pro · Waiting for the desk server", "", "Add a Mac…", "Check now"])
        #expect(headlines(m) == ["MacBook Pro · Waiting for the desk server"] && m.items[0].mark == nil)
        #expect(m.items[0].indent == 0)
        #expect(m.items[0].action == .showPage(workhorse: "mbp"))
        let b = WorkhorseBlock.of(r, waitingForDeskServer: ["mbp"], now: Date(), timeZone: .current)
        #expect(b.hint == MenuModel.waitingForDeskServerHint && b.buttons.map(\.title) == ["Run the checklist…"])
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
        // Changed on purpose after the owner's look (look step 7, issue 200): one line per Mac; only the Ready one
        // keeps the checklist, in its submenu.
        let heads = m.items.filter { $0.indent == 0 && !$0.isSeparator }.map(\.title)
        #expect(heads == ["Alpha", "Beta · Still checking…", "Add a Mac…", "Check now"])
        #expect(headlines(m) == ["Alpha · Ready", "Beta · Still checking…"])
        #expect(m.items.filter { $0.title == "Run the checklist…" }.count == 1)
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

/// A remote Mac whose script update failed (issue #253): only a plainly Ready Mac's line says so (Ruling 9).
extension MenuModelTests {
    private func readyMenuEntry(_ m: MenuLines) -> MenuEntry? { m.entries.first { $0.id.hasPrefix("wh:") } }

    @Test func aReadyMacWhoseUpdateFailedSaysNeedsAnUpdate() throws {
        let gathered: [Gathered] = [.checked(.sampleReady(id: "attic", name: "Attic"))]
        let m = MenuModel.build(gathered, updateFailed: ["attic"])
        let line = try #require(m.entries.first { $0.id.hasPrefix("wh:") })
        #expect(macLines(m) == ["Attic · Needs an update"] && line.mark == .attention)
        #expect(line.spoken == "Attic, Needs an update, needs attention")
        let before = MenuModel.build(gathered)   // still Ready: the same menu-bar picture, the same submenu and desks
        #expect(m.symbol == before.symbol && line.submenu == before.entries.first { $0.id.hasPrefix("wh:") }?.submenu)
        #expect(line.children == before.entries.first { $0.id.hasPrefix("wh:") }?.children)
    }

    @Test func otherLinesKeepTheirWords() throws {
        let off: [Gathered] = [.checked(.sample(.ready(signIns: false), workhorse: .sample(id: "attic", name: "Attic"),
                                                status: .sampleWithDesk, homeReachable: true))]
        let locked: [Gathered] = [.checked(.sample(.locked, workhorse: .sample(id: "attic", name: "Attic"),
                                                   status: .sampleWithDesk, homeReachable: true))]
        for gathered in [off, locked] {
            let plain = MenuModel.build(gathered), failed = MenuModel.build(gathered, updateFailed: ["attic"])
            #expect(failed == plain)
        }
        #expect(macLines(MenuModel.build(off, updateFailed: ["attic"])) == ["Attic · Sign-ins off"])
        let ready: [Gathered] = [.checked(.sampleReady(id: "attic", name: "Attic"))]
        #expect(MenuModel.build(ready, updateFailed: ["gone"]) == MenuModel.build(ready))
        let line = try #require(readyMenuEntry(MenuModel.build(ready, updateFailed: ["gone"])))
        #expect(line.title == "Attic" && line.mark == nil && line.spoken == "Attic")
    }

    @Test func theOrderDoesNotChange() {
        let gathered: [Gathered] = [.checked(.sampleReady(id: "attic", name: "Attic")),
                                    .checked(.sampleReady(id: "den", name: "Den"))]
        #expect(MenuModel.menuOrder(gathered) == [0, 1])
        let m = MenuModel.build(gathered, updateFailed: ["attic"])
        #expect(macLines(m) == ["Attic · Needs an update", "Den"])
        #expect(macLines(MenuModel.build(gathered)) == ["Attic", "Den"])
        let flipped = MenuModel.build(gathered, updateFailed: ["den"])
        #expect(macLines(flipped) == ["Attic", "Den · Needs an update"])
    }
}

/// Runs `work` in a task of high priority and returns how long it took, timed inside that task (issue #463).
///
/// Why: the CI job "kit tests, one shared thread" gives Swift's shared pool one thread for each priority (see the job
/// in `.github/workflows/ci.yml`), and the tests of this target run at medium priority. There, every step of a gather
/// timed on the test's own task waited its turn behind the other tests' work on that one thread, and an exit test's
/// parent holds it while its child process runs (`ProcessRunnerTests.BusyThreads`): in a local run with the job's
/// setting (25 December 2026), the first exit test held it for 3 seconds after about 5 seconds of other tests' work,
/// and both timed tests below took 8.3 seconds. Nothing else in MacMoshKit or its tests asks for high priority (only an
/// exit test's child process, which has a pool of its own), so the gather, its checks and its timer run on a thread the
/// other tests do not hold. In another local run with the same setting, four holds of the medium thread of 20 seconds
/// each stretched a gather timed the old way past 80 seconds, while a gather timed here during a hold took 1.0 seconds.
/// A gather that ignores its budget still fails the bounds below: one that waited 20 times its budget took 21 seconds
/// here, and one that waited for every check took 32.
///
/// It also prints the time it measured, so a passing run's log shows how far under its bound each test stayed. Swift
/// Testing's own "passed after" time for the test does not show that: it still counts the test's wait for the medium
/// thread after the gather has ended: in a local run with the job's setting (25 December 2026), it printed 7.1 seconds
/// for the first test below, against 1.0 seconds measured here.
private func timedAtHighPriority<T: Sendable>(
    caller: String = #function,
    _ work: @escaping @Sendable () async -> T
) async -> (elapsed: Duration, value: T) {
    let (elapsed, value) = await Task(priority: .high) {
        let clock = ContinuousClock()
        let start = clock.now
        let value = await work()
        return (clock.now - start, value)
    }.value
    print("MenuDataTests.\(caller): measured \(elapsed) at high priority (issue #463)")
    return (elapsed, value)
}

@Suite struct MenuDataTests {
    @Test func rendersWithinTheBudgetWhenNothingAnswers() async {
        let slow = FakeRunner.sleeping(.seconds(30))
        let (elapsed, gathered) = await timedAtHighPriority {
            await MenuData.gather([.sample(id: "a"), .sample(id: "b")],
                                  checker: StatusChecker(runner: slow, paths: .test, hints: FixedHints(.allFine)),
                                  budget: .seconds(1))
        }
        // The runner would take 30 seconds; the budget is 1. The bound sits well between the two, because
        // a busy CI machine has started this test seconds late (3.4 s seen with a 3 s bound, issue #137).
        // It still fails if the budget is ignored and the gather waits for the runner.
        #expect(elapsed < .seconds(15))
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
        let (elapsed, gathered) = await timedAtHighPriority {
            await MenuData.gather([.sample(id: "a"), .sample(id: "b")],
                                  checker: StatusChecker(runner: quick, paths: .test, hints: FixedHints(.allFine)),
                                  budget: .seconds(30))
        }
        // Well under the 30-second budget, with room for a busy machine (issue #137).
        #expect(elapsed < .seconds(15))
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
