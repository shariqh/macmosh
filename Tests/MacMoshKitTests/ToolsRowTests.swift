import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 4 and "How it is tested": the tools row on the remote Mac follows step 4's table for every
/// report, and `--fix` has work exactly when the row asks for it.
struct ToolsRowTests {
    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
    static let title = "mosh and tmux are installed"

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

    /// A newer tmux waiting at `tmux.next` (task 12): none, then one that matches tmux's pin, one that does not, and
    /// one that does not run.
    static let tmuxNexts: [HostStatus.Tool?] = [
        nil,
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: "3.8a"),
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: "3.7"),
        .init(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: nil),
    ]

    /// Where the remote Mac is and which script it runs.
    struct Place: Sendable, CustomTestStringConvertible {
        var arch: String
        var os: String
        var script: String
        var testDescription: String {
            "\(arch.isEmpty ? "no arch" : arch), macOS \(os.isEmpty ? "unknown" : os), script \(script.isEmpty ? "unknown" : script)"
        }
    }

    static let places: [Place] = [("arm64", "27.3"), ("arm64", "15.0"), ("arm64", "14.7"), ("x86_64", "15.0"),
                                  ("arm64", ""), ("", "")].flatMap { place in
        ["0.17.0", "0.16.9", "0.14.3", ""].map { Place(arch: place.0, os: place.1, script: $0) }
    }

    static func report(_ tools: [HostStatus.Tool], arch: String = "arm64", os: String = "27.3",
                       script: String = "0.17.0") -> HostStatus {
        var s = HostStatus.everythingRight
        s.tools = tools
        s.arch = arch
        s.osVersion = os
        s.scriptVersion = script
        return s
    }

    /// Every report of one place: each Homebrew, tmux and mosh-server above, together, without and with each
    /// `tmux-next` line.
    static func reports(_ place: Place) -> [HostStatus] {
        brews.flatMap { brew in
            tmuxes.flatMap { tmux in
                moshServers.flatMap { mosh in
                    tmuxNexts.map { next in
                        report([brew, mosh, tmux] + (next.map { [$0] } ?? []), arch: place.arch, os: place.os,
                               script: place.script)
                    }
                }
            }
        }
    }

    static func row(_ s: HostStatus) throws -> CheckOutcome {
        let all = WorkhorseChecks.outcomes(answered(s, workhorse: attic), saved: attic,
                                           installed: .version(s.scriptVersion), builtIn: HostScript.version)
        return try #require(outcome(.toolsInstalled, in: all))
    }

    /// Step 4's table, written out again (part 2 of the plan): its row's name and the whole outcome.
    static func expected(_ s: HostStatus) -> (row: String, outcome: CheckOutcome) {
        func tool(_ name: String) -> HostStatus.Tool? { s.tools.first { $0.name == name && $0.path != nil } }
        let newScript = HostInstaller.isAtLeast(s.scriptVersion, "0.17.0")
        let pinned = ["tmux": "3.8a", "mosh-server": "1.4.0"]
        func ours(_ name: String) -> Bool { tool(name)?.path?.hasSuffix("/.macmosh/tools/bin/\(name)") == true }
        func works(_ name: String) -> Bool {
            guard let t = tool(name) else { return false }
            guard newScript, ours(name) else { return true }
            if t.version == pinned[name] { return true }
            return name == "tmux" && s.tools.contains {
                $0.name == "tmux-next" && $0.path?.hasSuffix("/.macmosh/tools/bin/tmux.next") == true && $0.version == "3.8a"
            }
        }
        let fits = s.arch == "arm64" && (s.osVersion.split(separator: ".").first.flatMap { Int($0) } ?? 0) >= 15
        let missing = ["mosh-server", "tmux"].filter { tool($0) == nil }
        let names = missing.joined(separator: " and ") + (missing.count == 1 ? " isn't" : " aren't")
        let fromGitHub = "\(names) installed on Attic. MacMosh gets \(missing.count == 1 ? "it" : "them") from GitHub."
        func row(_ name: String, _ passed: Bool, _ fix: FixKind, _ detail: String, _ action: FixAction?)
            -> (row: String, outcome: CheckOutcome) {
            (name, CheckOutcome(id: .toolsInstalled, side: .workhorse, passed: passed, fix: fix, title: title,
                                detail: detail, action: action))
        }
        if works("tmux") && works("mosh-server") {
            let list = ["mosh-server", "tmux"].compactMap(tool).map { t in t.version.map { "\(t.name) \($0)" } ?? t.name }
            return row("1", true, .auto, list.joined(separator: " and ") + ".", nil)
        }
        if ours("tmux") && !works("tmux") {
            return row("2", false, .auto, "tmux in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.",
                       .automatic)
        }
        if works("tmux") && ours("mosh-server") && !works("mosh-server") {
            return row("2m", false, .auto,
                       "mosh-server in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.", .automatic)
        }
        if tool("brew") != nil {
            return row(tool("tmux") == nil ? "3" : "4", false, .auto,
                       "\(names) installed on Attic. MacMosh installs them with its Homebrew.", .automatic)
        }
        if !fits {
            return row("7", false, .passwordTab,
                       "\(names) installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
                       .tab(["prepare", "attic", "--install-homebrew"]))
        }
        if !newScript { return row("6", false, .auto, fromGitHub, nil) }
        return row("5", false, .auto, fromGitHub, .automatic)
    }

    @Test func theReportsReachEveryRow() {
        let rows = Set(Self.places.flatMap { Self.reports($0).map { Self.expected($0).row } })
        #expect(rows.sorted() == ["1", "2", "2m", "3", "4", "5", "6", "7"])
    }

    @Test(arguments: places) func theToolsRowIsStepFoursTable(_ place: Place) throws {
        for s in Self.reports(place) {
            #expect(try Self.row(s) == Self.expected(s).outcome, "\(s.tools)")
        }
    }

    @Test(arguments: places) func aRowIsAutomaticExactlyWhenTheFixHasWork(_ place: Place) throws {
        for s in Self.reports(place) {
            let fix = WorkhorseChecks.toolsFix(s)
            #expect((try Self.row(s).action == .automatic) == (fix != nil), "\(s.tools)")
            switch (Self.expected(s).row, fix) {
            case ("3", .homebrew?), ("4", .homebrew?), ("2", .fetch?), ("2m", .fetch?), ("5", .fetch?): break
            case ("1", nil), ("6", nil), ("7", nil): break
            case let (row, fix): Issue.record("row \(row) \(s.tools): the fix is \(String(describing: fix))")
            }
        }
    }

    // MARK: Each row spelled out

    typealias T = ToolsFixTests

    static func failing(_ detail: String, _ action: FixAction? = .automatic) -> CheckOutcome {
        CheckOutcome(id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: title, detail: detail,
                     action: action)
    }

    @Test func rowOne() throws {
        let o = try Self.row(Self.report([T.noBrew, T.ours("mosh-server", "1.4.0"), T.ours("tmux", "3.8a")]))
        #expect(o == CheckOutcome(id: .toolsInstalled, side: .workhorse, passed: true, fix: .auto, title: Self.title,
                                  detail: "mosh-server 1.4.0 and tmux 3.8a.", action: nil))
        #expect(ChecklistFormat.text([o]).contains("✓ mosh and tmux are installed\n"))
    }

    @Test func rowTwo() throws {
        for tools in [[T.noBrew, T.ours("mosh-server", "1.4.0"), T.ours("tmux", nil)],
                      [T.homebrew, T.brews("mosh-server", "1.4.0"), T.ours("tmux", "3.7")]] {
            let s = Self.report(tools)
            #expect(try Self.row(s)
                == Self.failing("tmux in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again."))
            #expect(WorkhorseChecks.toolsFix(s) == .fetch(["tmux"]))
        }
    }

    @Test func rowTwoM() throws {
        for brew in [T.noBrew, T.homebrew] {
            let s = Self.report([brew, T.ours("mosh-server", nil), T.brews("tmux", "3.8")])
            #expect(try Self.row(s)
                == Self.failing("mosh-server in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again."))
            #expect(WorkhorseChecks.toolsFix(s) == .fetch(["mosh-server"]))
        }
    }

    @Test func rowThree() throws {
        var s = Self.report([T.homebrew, T.noMosh, T.noTmux])
        #expect(try Self.row(s)
            == Self.failing("mosh-server and tmux aren't installed on Attic. MacMosh installs them with its Homebrew."))
        #expect(WorkhorseChecks.toolsFix(s) == .homebrew(["mosh", "tmux"]))
        s = Self.report([T.homebrew, T.ours("mosh-server", nil), T.noTmux])
        #expect(try Self.row(s) == Self.failing("tmux isn't installed on Attic. MacMosh installs them with its Homebrew."))
        #expect(WorkhorseChecks.toolsFix(s) == .homebrew(["tmux"]))
    }

    @Test func rowFour() throws {
        let s = Self.report([T.homebrew, T.noMosh, T.ours("tmux", "3.8a")])
        #expect(try Self.row(s)
            == Self.failing("mosh-server isn't installed on Attic. MacMosh installs them with its Homebrew."))
        #expect(WorkhorseChecks.toolsFix(s) == .homebrew(["mosh"]))
    }

    @Test func rowFive() throws {
        let cases: [([HostStatus.Tool], String, WorkhorseChecks.ToolsFix)] = [
            ([T.noBrew, T.noMosh, T.noTmux],
             "mosh-server and tmux aren't installed on Attic. MacMosh gets them from GitHub.", .fetch(["tmux", "mosh-server"])),
            ([T.noBrew, T.noMosh, T.brews("tmux", "3.8")],
             "mosh-server isn't installed on Attic. MacMosh gets it from GitHub.", .fetch(["mosh-server"])),
            ([T.noBrew, T.brews("mosh-server", "1.4.0"), T.noTmux],
             "tmux isn't installed on Attic. MacMosh gets it from GitHub.", .fetch(["tmux"])),
            ([T.noBrew, T.ours("mosh-server", nil), T.noTmux],
             "tmux isn't installed on Attic. MacMosh gets it from GitHub.", .fetch(["tmux", "mosh-server"])),
        ]
        for (tools, detail, fix) in cases {
            let s = Self.report(tools)
            #expect(try Self.row(s) == Self.failing(detail))
            #expect(WorkhorseChecks.toolsFix(s) == fix)
        }
        let o = try Self.row(Self.report([T.noBrew, T.noMosh, T.noTmux]))
        #expect(ChecklistFormat.text([o]) == """
            On the remote Mac:
            ✗ mosh and tmux are installed: mosh-server and tmux aren't installed on Attic. MacMosh gets them from GitHub.
               Fix: macmosh prepare --fix does this.

            """)
    }

    @Test func rowSix() throws {
        let s = Self.report([T.noBrew, T.noMosh, T.noTmux], script: "0.16.9")
        let o = try Self.row(s)
        #expect(o == Self.failing("mosh-server and tmux aren't installed on Attic. MacMosh gets them from GitHub.", nil))
        #expect(WorkhorseChecks.toolsFix(s) == nil)
        #expect(!ChecklistFormat.text([o]).contains("Fix:"))
    }

    @Test(arguments: [("arm64", "14.7"), ("x86_64", "15.0"), ("arm64", "")])
    func rowSeven(arch: String, os: String) throws {
        let s = Self.report([T.noBrew, T.noMosh, T.noTmux], arch: arch, os: os)
        #expect(try Self.row(s) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .passwordTab, title: Self.title,
            detail: "mosh-server and tmux aren't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
            action: .tab(["prepare", "attic", "--install-homebrew"])))
        #expect(WorkhorseChecks.toolsFix(s) == nil)
    }

    @Test func withoutAReportItCouldNotCheck() {
        let r = CheckResult.sample(.cantReach(.nothingAnswers), workhorse: Self.attic, probes: ProbeSet(main: .timedOut))
        let o = outcome(.toolsInstalled, in: WorkhorseChecks.outcomes(r, saved: Self.attic, installed: .unreadable,
                                                                      builtIn: HostScript.version))
        #expect(o?.title == Self.title)
        #expect(o?.passed == nil)
        #expect(o?.action == nil)
    }

    @Test func fitsIsAppleSiliconAndMacOS15OrLater() {
        func fits(_ arch: String, _ os: String) -> Bool {
            WorkhorseChecks.fits(Self.report([], arch: arch, os: os))
        }
        #expect(fits("arm64", "15.0"))
        #expect(fits("arm64", "27.3"))
        #expect(fits("arm64", "26.0.1"))
        #expect(!fits("arm64", "14.7"))
        #expect(!fits("x86_64", "15.0"))
        #expect(!fits("arm64", ""))
        #expect(!fits("", "15.0"))
    }

    @Test func theScriptFloorIsTask3s() {
        #expect(WorkhorseChecks.toolsScriptFloor == "0.17.0")
        #expect(HostInstaller.isAtLeast(HostScript.version, WorkhorseChecks.toolsScriptFloor))
    }

    // MARK: This Mac's mosh row

    @Test func theDailyMacsMoshRow() throws {
        func row(mosh: String?, brew: String?) throws -> CheckOutcome {
            let facts = DailyMacFacts(moshPath: mosh, brewPath: brew, terminal: .iterm2, terminalFromSetting: false,
                                      identity: .usable, ownKey: true, identityPath: "~/.ssh/macmosh_ed25519",
                                      tailscaleRunning: true)
            return try #require(outcome(.moshInstalled, in: DailyMacChecks.outcomes(facts)))
        }
        func expected(_ passed: Bool, _ detail: String, _ action: FixAction?) -> CheckOutcome {
            CheckOutcome(id: .moshInstalled, side: .dailyMac, passed: passed, fix: .auto, title: "mosh is installed",
                         detail: detail, action: action)
        }
        #expect(try row(mosh: "/opt/homebrew/bin/mosh", brew: nil) == expected(true, "/opt/homebrew/bin/mosh", nil))
        #expect(try row(mosh: nil, brew: "/opt/homebrew/bin/brew")
            == expected(false, "mosh isn't installed on this Mac. MacMosh installs it with Homebrew.", .automatic))
        #expect(try row(mosh: nil, brew: nil) == expected(false, DailyMacChecks.moshFromGitHub, .automatic))
        #expect(DailyMacChecks.moshFromGitHub == "mosh isn't installed on this Mac. MacMosh gets it from GitHub.")
    }
}
