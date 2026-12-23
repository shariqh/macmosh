import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, "Shipping in one release" and "How it is tested", Nothing reaches users early: until task 11 turns
/// MacMosh's programs on, the tools row on the remote Mac and the mosh row on the daily Mac give today's outcomes for
/// every report, and no outcome leads `--fix` to the fetch. Task 11 replaces this file with step 4's table.
struct ToolsStayAsTodayTests {
    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
    static let title = "Homebrew, mosh and tmux are installed"

    static let brews: [HostStatus.Tool] = [
        .init(name: "brew", path: nil, version: nil),
        .init(name: "brew", path: "/opt/homebrew/bin/brew", version: nil),
    ]
    static let tmuxes: [HostStatus.Tool] = [
        .init(name: "tmux", path: nil, version: nil),
        .init(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8"),
        .init(name: "tmux", path: "/opt/homebrew/bin/tmux", version: nil),
        .init(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: "3.8a"),
        .init(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: nil),
        .init(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: "3.7"),
    ]
    static let moshServers: [HostStatus.Tool] = [
        .init(name: "mosh-server", path: nil, version: nil),
        .init(name: "mosh-server", path: "/opt/homebrew/bin/mosh-server", version: "1.4.0"),
        .init(name: "mosh-server", path: "/Users/alex/.macmosh/tools/bin/mosh-server", version: "1.4.0"),
        .init(name: "mosh-server", path: "/Users/alex/.macmosh/tools/bin/mosh-server", version: nil),
    ]

    /// A newer tmux waiting at `tmux.next` (task 12): none, as in every report before it, then one that matches tmux's
    /// pin, one that does not, and one that does not run.
    static let tmuxNexts: [HostStatus.Tool?] = [
        nil,
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: "3.8a"),
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: "3.7"),
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: nil),
    ]

    /// Where the remote Mac is and which script it runs: one that fits MacMosh's programs and some that don't.
    struct Place: Sendable, CustomTestStringConvertible {
        var arch: String
        var os: String
        var script: String
        var testDescription: String { "\(arch.isEmpty ? "no arch" : arch), macOS \(os.isEmpty ? "unknown" : os), script \(script)" }
    }

    static let places: [Place] = [("arm64", "27.3"), ("arm64", "14.7"), ("x86_64", "15.0"), ("", "")].flatMap { place in
        [HostScript.version, "0.14.3"].map { Place(arch: place.0, os: place.1, script: $0) }
    }

    /// Every report of one place: each Homebrew, tmux and mosh-server above, together, without and with each
    /// `tmux-next` line.
    static func reports(_ place: Place) -> [HostStatus] {
        brews.flatMap { brew in
            tmuxes.flatMap { tmux in
                moshServers.flatMap { mosh in
                    tmuxNexts.map { next in
                        var s = HostStatus.everythingRight
                        s.tools = [brew, mosh, tmux] + (next.map { [$0] } ?? [])
                        s.arch = place.arch
                        s.osVersion = place.os
                        s.scriptVersion = place.script
                        return s
                    }
                }
            }
        }
    }

    /// The reports carry each `tmux-next` line, so the tests below cover it too.
    @Test func theReportsCarryTheTmuxNextLines() {
        let reports = Self.reports(Self.places[0])
        #expect(reports.count == Self.brews.count * Self.tmuxes.count * Self.moshServers.count * Self.tmuxNexts.count)
        for next in Self.tmuxNexts.compactMap({ $0 }) {
            #expect(reports.contains { $0.tools.contains(next) })
        }
        #expect(reports.contains { !$0.tools.contains { $0.name == "tmux-next" } })
    }

    /// Today's rule, written out (`WorkhorseChecks.tools` on main at f2d92b1): any tool with a path counts, Homebrew
    /// installs what is missing, and without Homebrew its tab is offered.
    static func today(_ s: HostStatus) -> CheckOutcome {
        func tool(_ name: String) -> HostStatus.Tool? { s.tools.first { $0.name == name && $0.path != nil } }
        let missing = ["mosh-server", "tmux"].filter { tool($0) == nil }
        func row(_ passed: Bool, _ fix: FixKind, _ detail: String, _ action: FixAction?) -> CheckOutcome {
            CheckOutcome(id: .toolsInstalled, side: .workhorse, passed: passed, fix: fix, title: title, detail: detail,
                         action: action)
        }
        if missing.isEmpty {
            let list = ["mosh-server", "tmux"].compactMap(tool).map { t in t.version.map { "\(t.name) \($0)" } ?? t.name }
            return row(true, .auto, list.joined(separator: " and ") + ".", nil)
        }
        let names = missing.joined(separator: " and ") + (missing.count == 1 ? " isn't" : " aren't")
        if tool("brew") != nil {
            return row(false, .auto, "\(names) installed on Attic. MacMosh installs them with its Homebrew.", .automatic)
        }
        return row(false, .passwordTab,
                   "\(names) installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
                   .tab(["prepare", "attic", "--install-homebrew"]))
    }

    static func row(_ s: HostStatus) throws -> CheckOutcome {
        let all = WorkhorseChecks.outcomes(answered(s, workhorse: attic), saved: attic,
                                           installed: .version(s.scriptVersion), builtIn: HostScript.version)
        return try #require(outcome(.toolsInstalled, in: all))
    }

    @Test(arguments: places) func theToolsRowIsTodays(_ place: Place) throws {
        for s in Self.reports(place) {
            #expect(try Self.row(s) == Self.today(s), "\(s.tools)")
        }
    }

    /// The door, row by row: before task 11, a row the fix acts on never fetches. Whenever the tools row is
    /// `.automatic`, `toolsFix` is `.homebrew(...)`. Without Homebrew `toolsFix` would fetch, but today's row never asks
    /// it to. Task 11 tightens this to "`.automatic` if and only if `toolsFix` is non-nil".
    @Test(arguments: places) func aRowTheFixActsOnNeverFetches(_ place: Place) throws {
        for s in Self.reports(place) where try Self.row(s).action == .automatic {
            let fix = WorkhorseChecks.toolsFix(s)
            guard case .homebrew? = fix else {
                Issue.record("\(place.testDescription) \(s.tools): the row is .automatic and the fix is \(String(describing: fix))")
                continue
            }
        }
    }

    /// Today's words, spelled out, so the rule above is not only checked against itself.
    @Test func todaysWordsSpelledOut() throws {
        var s = HostStatus.everythingRight
        s.tools = [Self.brews[0], Self.moshServers[0], Self.tmuxes[0]]
        #expect(try Self.row(s) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .passwordTab, title: Self.title,
            detail: "mosh-server and tmux aren't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
            action: .tab(["prepare", "attic", "--install-homebrew"])))
        s.tools = [Self.brews[1], Self.moshServers[1], Self.tmuxes[0]]
        #expect(try Self.row(s) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
            detail: "tmux isn't installed on Attic. MacMosh installs them with its Homebrew.", action: .automatic))
        s.tools = [Self.brews[0], Self.moshServers[3], Self.tmuxes[4]]
        #expect(try Self.row(s) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: true, fix: .auto, title: Self.title,
            detail: "mosh-server and tmux.", action: nil))
        #expect(ChecklistFormat.text([try Self.row(s)]).contains("✓ Homebrew, mosh and tmux are installed\n"))
    }

    @Test func withoutAReportItCouldNotCheckAsToday() {
        let r = CheckResult.sample(.cantReach(.nothingAnswers), workhorse: Self.attic, probes: ProbeSet(main: .timedOut))
        let o = outcome(.toolsInstalled, in: WorkhorseChecks.outcomes(r, saved: Self.attic, installed: .unreadable,
                                                                      builtIn: HostScript.version))
        #expect(o?.title == Self.title)
        #expect(o?.passed == nil)
        #expect(o?.action == nil)
    }

    /// A made-up pin for MacMosh's mosh build, which task 10 pins for real, so that a fix reaching for mosh-server
    /// alone would fetch something here too. Nothing at these addresses is ever served.
    static let moshStandIn = ToolPin(
        name: "mosh", version: "1.4.0",
        archive: PinnedFile(address: URL(string: "https://github.com/shariqh/macmosh/releases/download/mosh-1.4.0-macmosh.1/mosh-1.4.0-macmosh.1-macos-arm64.tar.gz")!,
                            size: 1_234_567, sha256: String(repeating: "ab", count: 32)),
        members: [PinnedMember(path: "mosh-server", size: 2_345_678, sha256: String(repeating: "cd", count: 32)),
                  PinnedMember(path: "mosh-client", size: 2_222_222, sha256: String(repeating: "ef", count: 32)),
                  PinnedMember(path: "mosh", size: 33_333, sha256: String(repeating: "01", count: 32))],
        versionLine: "mosh-server (mosh 1.4.0) [build mosh-1.4.0]",
        licences: PinnedFile(address: URL(string: "https://github.com/shariqh/macmosh/releases/download/mosh-1.4.0-macmosh.1/mosh-1.4.0-macmosh.1-LICENSES.tar.gz")!,
                             size: 45_678, sha256: String(repeating: "23", count: 32)))

    /// No report leads `--fix` to the fetch: it asks the network for nothing and copies nothing, whatever the tools,
    /// with tmux's pin and a stand-in for mosh's.
    @Test(arguments: places) func theFixNeverFetches(_ place: Place) async {
        for s in Self.reports(place) {
            let net = FakeNetwork([:])
            let f = ChecklistFixture(report: s, workhorse: Self.attic, network: net, pins: [ToolPins.tmux, Self.moshStandIn])
            let said = ProgressLines()
            _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
            #expect(net.requests.isEmpty, "\(s.tools)")
            #expect(!f.allCalls.contains(".macmosh/tools"), "\(s.tools)")
            #expect(!said.all.contains { $0.hasPrefix("Getting ") || $0.hasPrefix("Copying ") }, "\(said.all)")
        }
    }

    // MARK: The daily Mac

    static func dailyMosh(mosh: String?, brew: String?) throws -> CheckOutcome {
        let facts = DailyMacFacts(moshPath: mosh, brewPath: brew, terminal: .iterm2, terminalFromSetting: false,
                                  identity: .usable, ownKey: true, identityPath: "~/.ssh/macmosh_ed25519",
                                  tailscaleRunning: true)
        return try #require(outcome(.moshInstalled, in: DailyMacChecks.outcomes(facts)))
    }

    @Test func theDailyMacsMoshRowIsTodays() throws {
        func row(_ passed: Bool, _ detail: String, _ action: FixAction?) -> CheckOutcome {
            CheckOutcome(id: .moshInstalled, side: .dailyMac, passed: passed, fix: .auto, title: "mosh is installed",
                         detail: detail, action: action)
        }
        #expect(try Self.dailyMosh(mosh: "/opt/homebrew/bin/mosh", brew: nil)
            == row(true, "/opt/homebrew/bin/mosh", nil))
        #expect(try Self.dailyMosh(mosh: nil, brew: "/opt/homebrew/bin/brew")
            == row(false, "mosh isn't installed on this Mac. MacMosh installs it with Homebrew.", .automatic))
        #expect(try Self.dailyMosh(mosh: nil, brew: nil)
            == row(false, "mosh isn't installed on this Mac, and neither is Homebrew, which installs it.",
                   .steps(["Install Homebrew: follow the steps at https://brew.sh",
                           "Run this checklist again with --fix: it then installs mosh."])))
    }
}
