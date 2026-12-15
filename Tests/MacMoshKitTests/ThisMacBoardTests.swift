import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): This Mac's block in the menu and the window has its desks and New desk…,
/// and none of the buttons that would run `prepare`, `pair`, `screen`, `power` or `restart` for it (design part 10).
@Suite struct ThisMacBoardTests {
    // MARK: Samples

    /// This Mac in `state`, with a report that has the desk Den and a battery, so a remote Mac would get the lid switch.
    private static func result(_ state: WorkhorseState) -> CheckResult {
        var report = HostStatus.recoveryReady(desks: ["Den"])
        report.battery = HostStatus.Battery(present: true, onAC: true, percent: 82)
        report.power = HostStatus.Power(sleepOnPower: 0, wakeForNetwork: 1, autoRestart: nil, disableSleep: nil)
        return .sample(state, workhorse: .thisMac, status: report)
    }

    /// Every state a check can give This Mac, and some it can't.
    static let states: [WorkhorseState] = [
        .ready(signIns: true), .ready(signIns: false), .waitingForLogin, .locked, .cantVerify,
        .cantReach(.nothingAnswers),
        .notSetUp(.tmuxMissing), .notSetUp(.hostScriptMissing), .notSetUp(.hostScriptOutdated),
        .notSetUp(.unreadableReport), .notSetUp(.deskServerDown), .notSetUp(.notPaired), .notSetUp(.identityUnusable),
    ]

    static let notReady: [WorkhorseState] = states.filter { if case .ready = $0 { false } else { true } }

    private static func board(_ r: CheckResult?, checking: Set<String> = [], scripts: ScriptsSeen = ScriptsSeen(),
                              thisMacProblem: String? = nil, order: [Workhorse] = [.thisMac]) -> Board {
        BoardModel.build(latest: r.map { [$0.workhorse.id: $0] } ?? [:], lastReady: [:], checking: checking,
                         order: order, waitingForDeskServer: [], scripts: scripts, thisMacProblem: thisMacProblem,
                         now: formatNow, timeZone: formatZone)
    }

    private static func page(_ r: CheckResult?, scripts: ScriptsSeen = ScriptsSeen(),
                             thisMacProblem: String? = nil) throws -> WorkhorsePage {
        let b = board(r, scripts: scripts, thisMacProblem: thisMacProblem)
        return WorkhorsePage(try #require(b.workhorses.first), now: formatNow, timeZone: formatZone)
    }

    private static func titles(_ buttons: [BoardButton]) -> [String] { buttons.map(\.title) }

    // MARK: ButtonRules

    @Test(arguments: ThisMacBoardTests.states)
    func noStateButtonForThisMac(state: WorkhorseState) {
        #expect(ButtonRules.forState(Self.result(state)).isEmpty)
    }

    @Test func aReadyThisMacHasNewDeskOnly() {
        for signIns in [true, false] {
            let r = Self.result(.ready(signIns: signIns))
            #expect(ButtonRules.forHeadline(r).isEmpty)
            #expect(ButtonRules.forReady(r) == [ButtonRules.newDesk(ThisMac.id)])
        }
        #expect(ButtonRules.newDesk(ThisMac.id).action == .tab(["desk", "new", ThisMac.id]))
    }

    @Test func itsDesksKeepTheirOwnButtons() {
        let desks = ButtonRules.desks(Self.result(.ready(signIns: true)))
        #expect(desks.map(\.name) == ["Den"])
        #expect(desks.first?.buttons == ButtonRules.forDesk(workhorse: ThisMac.id, desk: "Den", isOpen: true))
    }

    /// A remote Mac in the same states keeps every button it had.
    @Test func aRemoteMacKeepsItsButtons() {
        var r = Self.result(.ready(signIns: false))
        r.workhorse = .sample(id: "attic", name: "Attic")
        #expect(ButtonRules.forState(r).map(\.title) == ["Fix…"])
        r.state = .ready(signIns: true)
        #expect(ButtonRules.forHeadline(r).map(\.key) == ["share", "lid", "restart"])
    }

    // MARK: WorkhorseBlock

    @Test(arguments: ThisMacBoardTests.states)
    func thisMacsBlockHasNoChecklist(state: WorkhorseState) {
        let block = WorkhorseBlock.of(Self.result(state), waitingForDeskServer: [], now: formatNow, timeZone: formatZone)
        #expect(block.checklist == nil)
        #expect(block.buttons == (block.kind == .ready ? [ButtonRules.newDesk(ThisMac.id)] : []))
    }

    /// This Mac's page shows its desks only (design part 10): none of a remote Mac's summary facts (sign-ins, power,
    /// the lid-closed mode, the battery), which a remote Mac in the same report would get.
    @Test func aReadyThisMacHasNoSummary() throws {
        let block = WorkhorseBlock.of(Self.result(.ready(signIns: true)), waitingForDeskServer: [], now: formatNow,
                                      timeZone: formatZone)
        #expect(block.summaryFacts.isEmpty)
        #expect(block.summary == nil)
        #expect(try Self.page(Self.result(.ready(signIns: true))).summary == nil)
        var remote = Self.result(.ready(signIns: true))
        remote.workhorse = .sample(id: "attic", name: "Attic")
        #expect(!WorkhorseBlock.of(remote, waitingForDeskServer: [], now: formatNow, timeZone: formatZone)
            .summaryFacts.isEmpty)
    }

    @Test func waitingAndStillCheckingHaveNoChecklistEither() {
        let waiting = WorkhorseBlock.of(Self.result(.notSetUp(.deskServerDown)), waitingForDeskServer: [ThisMac.id],
                                        now: formatNow, timeZone: formatZone)
        #expect(waiting.kind == .waitingForDeskServer)
        #expect(waiting.buttons.isEmpty)
        let checking = WorkhorseBlock.stillChecking(.thisMac)
        #expect(checking.checklist == nil)
        #expect(checking.buttons.isEmpty)
    }

    @Test func aRemoteMacsBlockEndsWithTheChecklist() {
        let r = CheckResult.sample(.notSetUp(.hostScriptMissing), workhorse: .sample(id: "attic", name: "Attic"))
        let block = WorkhorseBlock.of(r, waitingForDeskServer: [], now: formatNow, timeZone: formatZone)
        #expect(block.checklist == ButtonRules.checklist("attic"))
        #expect(block.buttons.last == ButtonRules.checklist("attic"))
        #expect(WorkhorseBlock.stillChecking(.sample(id: "attic")).buttons == [ButtonRules.checklist("attic")])
    }

    // MARK: The menu

    /// A Ready This Mac's line opens a submenu of its rarer lines: no Share screen, lid switch, Restart or checklist.
    @Test func theMenuOffersNothingButDesksAndNewDesk() throws {
        let menu = MenuModel.build([.checked(Self.result(.ready(signIns: true)))], now: formatNow, timeZone: formatZone)
        let line = try #require(menu.entries.first { $0.id == "wh:\(ThisMac.id)" })
        let all = line.submenu + line.children
        #expect(!all.contains { $0.title == ButtonRules.checklist(ThisMac.id).title })
        for word in ["Share screen", "lid-closed", "Restart", "Sign-ins", "on power", "on battery", "%"] {
            #expect(!all.contains { $0.title.localizedCaseInsensitiveContains(word) }, "\(word)")
        }
        #expect(line.children.map(\.title).contains("New desk…"))
    }

    // MARK: The board and the page

    @Test func aReadyPageHasItsDesksAndNewDeskOnly() throws {
        let p = try Self.page(Self.result(.ready(signIns: true)))
        #expect(p.underHint.isEmpty)
        // Den has no tab attached, so the window offers to open it, as for a remote Mac.
        #expect(Self.titles(p.deskButtons) == ["Open the 1 not in a tab", "New desk…", RepositoryDeskForm.Words.button])
        #expect(p.foot.isEmpty)
        #expect(p.desks.map(\.name) == ["Den"])
        #expect(p.desksHeading == WindowWords.desks)
    }

    @Test(arguments: ThisMacBoardTests.notReady)
    func aPageNotReadyHasNoButtons(state: WorkhorseState) throws {
        let p = try Self.page(Self.result(state))
        #expect(p.underHint.isEmpty)
        #expect(p.deskButtons.isEmpty)
        #expect(p.foot.isEmpty)
    }

    @Test func aPageStillCheckingHasNoButtons() throws {
        let p = try Self.page(nil)
        #expect(p.underHint.isEmpty && p.deskButtons.isEmpty && p.foot.isEmpty)
    }

    /// The update line reads right for This Mac as it stands; Finish setting up… under it runs `prepare`, so it is
    /// left out.
    @Test func aFailedUpdateIsSaidWithNoFinishSettingUp() throws {
        let p = try Self.page(Self.result(.ready(signIns: true)), scripts: ScriptsSeen(failed: [ThisMac.id]))
        #expect(p.updateLine == "Couldn't update MacMosh's script on This Mac.")
        #expect(p.updateButton == nil)
    }

    @Test func theInstallersSentenceShowsOnThisMacsPageOnly() throws {
        let sentence = LocalInstaller.setUpFailed
        let p = try Self.page(Self.result(.notSetUp(.hostScriptMissing)), thisMacProblem: sentence)
        #expect(p.thisMacProblem == "Couldn't set up MacMosh's script on This Mac.")
        #expect(try Self.page(Self.result(.notSetUp(.hostScriptMissing))).thisMacProblem == nil)
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        let remote = CheckResult.sample(.notSetUp(.hostScriptMissing), workhorse: attic)
        let b = Self.board(remote, thisMacProblem: sentence, order: [attic, .thisMac])
        #expect(b.workhorses.map(\.thisMacProblem) == [nil, sentence])
    }

    @Test func theSidebarSelectsThisMac() {
        let b = Self.board(Self.result(.ready(signIns: true)), order: [.sample(id: "attic", name: "Attic"), .thisMac])
        #expect(b.workhorses.map(\.id) == ["attic", ThisMac.id])
        #expect(WindowSelection.resolve(.workhorse(ThisMac.id), board: b) == .workhorse(ThisMac.id))
        #expect(SidebarItem.list(b).map(\.title).contains("This Mac"))
    }
}
