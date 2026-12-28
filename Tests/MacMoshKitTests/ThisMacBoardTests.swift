import Foundation
import Testing
@testable import MacMoshKit

/// This Mac in the menu and on the window's board (#136): its desks and New desk…, and none of a remote Mac's buttons,
/// facts or checklist. A remote Mac's block and page stay as they are. Nothing here reads a file or runs a command.
@Suite struct ThisMacBoardTests {
    private let m = Workhorse.thisMac(user: "alex")
    private let attic = Workhorse.sample(id: "attic", name: "Attic")

    private static let everyState: [WorkhorseState] = [
        .ready(signIns: true), .ready(signIns: false), .waitingForLogin, .locked, .cantVerify,
        .cantReach(.tailscaleOff), .notSetUp(.notPaired), .notSetUp(.tmuxMissing), .notSetUp(.hostScriptMissing),
        .notSetUp(.hostScriptOutdated), .notSetUp(.newerScript), .notSetUp(.unreadableReport),
        .notSetUp(.deskServerDown),
    ]

    private func block(_ r: CheckResult, waiting: Set<String> = []) -> WorkhorseBlock {
        WorkhorseBlock.of(r, waitingForDeskServer: waiting, now: formatNow, timeZone: formatZone)
    }

    private func board(_ results: [CheckResult], order: [Workhorse], thisMacProblem: String? = nil,
                       scripts: ScriptsSeen = ScriptsSeen()) -> Board {
        BoardModel.build(latest: Dictionary(results.map { ($0.workhorse.id, $0) }, uniquingKeysWith: { a, _ in a }),
                         lastReady: [:], checking: [], order: order, waitingForDeskServer: [], scripts: scripts,
                         thisMacProblem: thisMacProblem, now: formatNow, timeZone: formatZone)
    }

    private func page(_ w: BoardWorkhorse) -> WorkhorsePage {
        WorkhorsePage(w, now: formatNow, timeZone: formatZone)
    }

    private func page(of id: String, in board: Board) throws -> WorkhorsePage {
        page(try #require(board.workhorses.first { $0.id == id }))
    }

    @Test func aReadyThisMacHasNewDeskOnly() {
        let b = block(.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk, homeReachable: true))
        #expect(b.buttons.map(\.title) == ["New desk…"] && b.checklist == nil && b.rareButtons.isEmpty)
        #expect(b.summaryFacts.isEmpty && b.glance.isEmpty && b.homeReachable == nil)
        // Its desks are there, as a remote Mac's are.
        #expect(b.desks.map(\.name) == ["website"])
        // The same report on Attic still gives the facts and the home line.
        let a = block(.sample(.ready(signIns: true), workhorse: attic, status: .sampleWithDesk, homeReachable: true))
        #expect(!a.summaryFacts.isEmpty && a.homeReachable == true && !a.rareButtons.isEmpty)
    }

    @Test(arguments: [WorkhorseState.ready(signIns: false), .waitingForLogin, .notSetUp(.tmuxMissing),
                      .notSetUp(.hostScriptMissing), .notSetUp(.hostScriptOutdated), .notSetUp(.newerScript),
                      .notSetUp(.unreadableReport), .notSetUp(.deskServerDown)])
    func noOtherStateGivesThisMacAButton(_ s: WorkhorseState) {
        let b = block(.sample(s, workhorse: m))
        #expect(b.stateButtons == [] && b.checklist == nil)
        #expect(ButtonRules.forState(.sample(s, workhorse: m)) == [])
        #expect(ButtonRules.forHeadline(.sample(s, workhorse: m)) == [])
    }

    /// The three builders: a check's result, the wait for the desk server, and Still checking….
    @Test func noBuilderGivesThisMacTheChecklist() {
        #expect(block(.sample(.notSetUp(.deskServerDown), workhorse: m), waiting: [m.id]).checklist == nil)
        #expect(WorkhorseBlock.stillChecking(m).checklist == nil)
        #expect(WorkhorseBlock.stillChecking(m).buttons.isEmpty)
        #expect(block(.sample(.notSetUp(.deskServerDown), workhorse: attic), waiting: [attic.id]).checklist
                == ButtonRules.checklist("attic"))
        #expect(WorkhorseBlock.stillChecking(attic).buttons == [ButtonRules.checklist("attic")])
    }

    @Test func aRemoteMacKeepsItsChecklistLast() {
        for s in Self.everyState {
            let b = block(.sample(s, workhorse: attic, status: .sampleWithDesk, homeReachable: true))
            #expect(b.checklist == ButtonRules.checklist("attic"), "\(s)")
            #expect(b.buttons.last?.title == "Run the checklist…", "\(s)")
        }
        #expect(WorkhorseBlock.stillChecking(attic).buttons.last?.title == "Run the checklist…")
    }

    @Test func perDeskButtonsAreUnchanged() {
        /// Each argument with This Mac's id in Attic's place.
        func asAttic(_ action: MenuAction) -> MenuAction {
            let swap: ([String]) -> [String] = { $0.map { $0 == Workhorse.thisMacID ? "attic" : $0 } }
            switch action {
            case .tab(let a): return .tab(swap(a))
            case .run(let a): return .run(swap(a))
            default: return action
            }
        }
        for (isOpen, canName) in [(true, true), (true, false), (false, false)] {
            let here = ButtonRules.forDesk(workhorse: m.id, desk: "Den", isOpen: isOpen, canNameWindows: canName)
            let there = ButtonRules.forDesk(workhorse: "attic", desk: "Den", isOpen: isOpen, canNameWindows: canName)
            #expect(here.map(\.key) == there.map(\.key) && here.map(\.title) == there.map(\.title))
            #expect(here.map { asAttic($0.action) } == there.map(\.action))
            #expect(here.allSatisfy { $0.action.words.contains(Workhorse.thisMacID) })
        }
        #expect(ButtonRules.newDesk(m.id).title == ButtonRules.newDesk("attic").title)
    }

    @Test func thisMacsLineReadsLikeAnyMacs() throws {
        let missing = MenuModel.build([.checked(.sample(.notSetUp(.tmuxMissing), workhorse: m))])
        let line = try #require(missing.entries.first { $0.id == "wh:\(Workhorse.thisMacID)" })
        #expect(line.title == "This Mac · Needs tmux" && line.mark == .attention)
        #expect(line.action == .showPage(workhorse: Workhorse.thisMacID))
        let ready = MenuModel.build([.checked(.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk))])
        let readyLine = try #require(ready.entries.first { $0.id == "wh:\(Workhorse.thisMacID)" })
        #expect(readyLine.title == "This Mac" && readyLine.mark == nil)
    }

    @Test func thisMacSitsLastUntilItNeedsYou() {
        func order(_ thisMacState: WorkhorseState) -> [String] {
            MenuModel.build([.checked(.sample(.ready(signIns: true), workhorse: attic, status: .sampleWithDesk)),
                             .checked(.sample(thisMacState, workhorse: m, status: .sampleWithDesk))])
                .entries.filter { $0.id.hasPrefix("wh:") }.map(\.id)
        }
        #expect(order(.ready(signIns: true)) == ["wh:attic", "wh:@this-mac"])
        #expect(order(.notSetUp(.tmuxMissing)) == ["wh:@this-mac", "wh:attic"])
    }

    @Test func withThisMacTheMenuIsNotEmpty() {
        let menu = MenuModel.build([.checked(.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk))])
        #expect(!menu.entries.contains { $0.title == "No remote Macs yet" || $0.id == "top:none" })
        #expect(menu.entries.map(\.title).suffix(2) == ["Add a Mac…", "Check now"])
    }

    @Test func aReadyThisMacsSubmenuHasNoChecklist() throws {
        let menu = MenuModel.build([.checked(.sample(.ready(signIns: true), workhorse: attic, status: .sampleWithDesk,
                                                     homeReachable: true)),
                                    .checked(.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk,
                                                     homeReachable: true))])
        let here = try #require(menu.entries.first { $0.id == "wh:\(Workhorse.thisMacID)" })
        #expect(!here.submenu.contains { $0.id.hasSuffix(":checklist") })
        #expect(here.submenu.isEmpty)
        #expect(here.children.map(\.title) == ["website", "New desk…"])
        // Attic's submenu keeps its checklist.
        let there = try #require(menu.entries.first { $0.id == "wh:attic" })
        #expect(there.submenu.last?.id == "wh:attic:checklist")
    }

    @Test func theNotReadyPageSplitsByTheChecklistNotByPlace() throws {
        // A remote Not-Ready page, from the board as today: the checklist at the foot, the rest under the hint.
        let remote = try page(of: "attic", in: board([.sample(.waitingForLogin, workhorse: attic)], order: [attic]))
        #expect(remote.foot == [BoardButton(ButtonRules.checklist("attic"))])
        #expect(remote.underHint.map(\.title) == ["Log in…  (opens Screen Sharing)"])
        // This Mac Not-Ready, from the board: no button at all.
        let local = try page(of: m.id, in: board([.sample(.notSetUp(.tmuxMissing), workhorse: m)], order: [m]))
        #expect(local.foot == [] && local.underHint == [] && local.deskButtons == [])
        // A Not-Ready This Mac with a state's button (as Task 10b's Install tmux… will be): it goes under the hint,
        // not to the foot, because the split looks for the checklist rather than taking the last button.
        var w = try #require(board([.sample(.notSetUp(.tmuxMissing), workhorse: m)], order: [m]).workhorses.first)
        let stateButton = BoardButton(ButtonRules.finish(m.id))
        w.buttons = [stateButton]
        let withButton = page(w)
        #expect(withButton.underHint == [stateButton] && withButton.foot == [])
    }

    @Test func thisMacsSetupProblemShowsUnderItsName() throws {
        let problem = LocalInstaller.couldntSetUp
        #expect(problem == "Couldn't set up MacMosh's script on This Mac.")
        for r: CheckResult? in [nil, .sample(.notSetUp(.hostScriptMissing), workhorse: m),
                                .sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk)] {
            let b = board(r.map { [$0] } ?? [], order: [attic, m], thisMacProblem: problem)
            let here = try page(of: m.id, in: b)
            #expect(here.updateLine == problem && here.updateButton == nil, "\(String(describing: r?.state))")
            // Attic's page never shows This Mac's sentence.
            let there = try page(of: "attic", in: b)
            #expect(there.updateLine == nil && there.updateButton == nil)
        }
        // Without the sentence, This Mac's page has no line.
        let none = try page(of: m.id, in: board([.sample(.notSetUp(.hostScriptMissing), workhorse: m)], order: [m]))
        #expect(none.updateLine == nil && none.updateButton == nil)
    }

    @Test func thisMacsFailedUpdateHasNoButton() throws {
        let failed = ScriptsSeen(versions: [m.id: "0.1.0"], failed: [m.id, "attic"])
        let b = board([.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk),
                       .sample(.ready(signIns: true), workhorse: attic, status: .sampleWithDesk)],
                      order: [attic, m], scripts: failed)
        let here = try page(of: m.id, in: b)
        #expect(here.updateLine == "Couldn't update MacMosh's script on This Mac.")
        #expect(here.updateButton == nil)
        // A remote Mac's failed update keeps its Finish setting up….
        let there = try page(of: "attic", in: b)
        #expect(there.updateLine == "Couldn't update MacMosh's script on Attic.")
        #expect(there.updateButton == BoardButton(ButtonRules.finish("attic")))
        // A setup problem wins over the failed update.
        let both = board([.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk)], order: [m],
                         thisMacProblem: LocalInstaller.couldntSetUp, scripts: failed)
        #expect(try page(of: m.id, in: both).updateLine == LocalInstaller.couldntSetUp)
        // Not Ready: no line, as for a remote Mac.
        let notReady = board([.sample(.notSetUp(.deskServerDown), workhorse: m)], order: [m], scripts: failed)
        #expect(try page(of: m.id, in: notReady).updateLine == nil)
    }

    @Test func theSelectionFindsThisMacsPage() throws {
        let b = board([.sample(.ready(signIns: true), workhorse: m, status: .sampleWithDesk)], order: [attic, m])
        #expect(WindowSelection.resolve(.workhorse(Workhorse.thisMacID), board: b) == .workhorse(Workhorse.thisMacID))
        let here = try page(of: Workhorse.thisMacID, in: b)
        #expect(here.name == "This Mac" && here.headline == "This Mac · Ready")
    }
}
