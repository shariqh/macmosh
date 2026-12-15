import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 4: the tools row on the remote Mac, one test per row of its table, each with the exact title,
/// detail, kind of fix and action, and what `--fix` then does (`WorkhorseChecks.toolsFix`). Pure functions.
struct ToolsCheckTests {
    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")

    static let homebrew = HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil)
    static let brewMosh = HostStatus.Tool(name: "mosh-server", path: "/opt/homebrew/bin/mosh-server", version: "1.4.0")
    static let brewTmux = HostStatus.Tool(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8")
    static let ourTmux = HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: "3.8a")
    static let noMosh = HostStatus.Tool(name: "mosh-server", path: nil, version: nil)
    static let noTmux = HostStatus.Tool(name: "tmux", path: nil, version: nil)
    static let noBrew = HostStatus.Tool(name: "brew", path: nil, version: nil)

    /// A report from a remote Mac that fits (Apple silicon, macOS 27.3) with the built-in script, with these tools.
    static func report(_ tools: [HostStatus.Tool], script: String = HostScript.version, os: String = "27.3",
                       arch: String = "arm64") -> HostStatus {
        var s = HostStatus.everythingRight
        s.tools = tools
        s.scriptVersion = script
        s.osVersion = os
        s.arch = arch
        return s
    }

    /// Stops only the calling test when the row is missing, not the whole test process.
    static func row(_ s: HostStatus) throws -> CheckOutcome {
        let all = WorkhorseChecks.outcomes(answered(s, workhorse: attic), saved: attic,
                                           installed: .version(s.scriptVersion), builtIn: HostScript.version)
        return try #require(outcome(.toolsInstalled, in: all))
    }

    static let title = "mosh and tmux are installed"

    // MARK: Row 0: no report

    @Test func withoutAReportItCouldNotCheck() {
        let r = CheckResult.sample(.cantReach(.nothingAnswers), workhorse: Self.attic, probes: ProbeSet(main: .timedOut))
        let all = WorkhorseChecks.outcomes(r, saved: Self.attic, installed: .unreadable, builtIn: HostScript.version)
        let o = outcome(.toolsInstalled, in: all)
        #expect(o?.passed == nil)
        #expect(o?.fix == .info)
        #expect(o?.title == Self.title)
        #expect(o?.detail.hasPrefix("MacMosh couldn't check this: ") == true)
        #expect(o?.action == nil)
    }

    // MARK: Row 1: both there

    @Test func homebrewsToolsPassAndPrintOnlyTheTitle() throws {
        let s = Self.report([Self.homebrew, Self.brewMosh, Self.brewTmux])
        let o = try Self.row(s)
        #expect(o == CheckOutcome(id: .toolsInstalled, side: .workhorse, passed: true, fix: .auto, title: Self.title,
                                  detail: "mosh-server 1.4.0 and tmux 3.8.", action: nil))
        #expect(ChecklistFormat.text([o]).contains("✓ mosh and tmux are installed\n"))
        #expect(WorkhorseChecks.toolsFix(s) == nil)
    }

    @Test func macMoshsTmuxAtThePinnedVersionPasses() throws {
        for tools in [[Self.noBrew, Self.brewMosh, Self.ourTmux], [Self.homebrew, Self.brewMosh, Self.ourTmux]] {
            let s = Self.report(tools)
            let o = try Self.row(s)
            #expect(o.passed == true)
            #expect(o.detail == "mosh-server 1.4.0 and tmux 3.8a.")
            #expect(o.action == nil)
            #expect(WorkhorseChecks.toolsFix(s) == nil)
        }
    }

    /// Any tmux that is not MacMosh's works when it has a path, as before, even with no version.
    @Test func anotherTmuxWithNoVersionStillPasses() throws {
        let tmux = HostStatus.Tool(name: "tmux", path: "/usr/local/bin/tmux", version: nil)
        let o = try Self.row(Self.report([Self.noBrew, Self.brewMosh, tmux]))
        #expect(o.passed == true)
        #expect(o.detail == "mosh-server 1.4.0 and tmux.")
    }

    // MARK: Row 2: MacMosh's tmux doesn't run

    @Test func macMoshsTmuxThatDoesntRunIsFetchedAgain() throws {
        let broken = HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: nil)
        for tools in [[Self.noBrew, Self.brewMosh, broken], [Self.homebrew, Self.brewMosh, broken],
                      [Self.noBrew, Self.noMosh, broken]] {
            let s = Self.report(tools)
            #expect(try Self.row(s) == CheckOutcome(
                id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
                detail: "tmux in ~/.macmosh/tools/bin doesn't run on Attic. MacMosh gets it again.", action: .automatic))
            #expect(WorkhorseChecks.toolsFix(s) == .fetchTmux)
        }
    }

    // MARK: Rows 3 and 4: Homebrew is there

    @Test func withHomebrewTheMissingToolsAreInstalledWithItAsBefore() throws {
        let both = Self.report([Self.homebrew, Self.noMosh, Self.noTmux])
        #expect(try Self.row(both) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
            detail: "mosh-server and tmux aren't installed on Attic. MacMosh installs them with its Homebrew.",
            action: .automatic))
        #expect(WorkhorseChecks.toolsFix(both) == .homebrew(["mosh", "tmux"]))

        let tmuxOnly = Self.report([Self.homebrew, Self.brewMosh, Self.noTmux])
        #expect(try Self.row(tmuxOnly).detail == "tmux isn't installed on Attic. MacMosh installs them with its Homebrew.")
        #expect(try Self.row(tmuxOnly).action == .automatic)
        #expect(WorkhorseChecks.toolsFix(tmuxOnly) == .homebrew(["tmux"]))
    }

    /// Homebrew installs only mosh, so MacMosh's tmux is not replaced under a running desk server (row 4).
    @Test func withHomebrewAndAWorkingTmuxOnlyMoshIsInstalled() throws {
        for tmux in [Self.brewTmux, Self.ourTmux] {
            let s = Self.report([Self.homebrew, Self.noMosh, tmux])
            #expect(try Self.row(s) == CheckOutcome(
                id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
                detail: "mosh-server isn't installed on Attic. MacMosh installs them with its Homebrew.",
                action: .automatic))
            #expect(WorkhorseChecks.toolsFix(s) == .homebrew(["mosh"]))
        }
    }

    /// Homebrew wins wherever it is installed: a Mac that fits, with the new script, still gets `brew install`.
    @Test func homebrewComesFirstOnAMacThatFits() {
        #expect(WorkhorseChecks.toolsFix(Self.report([Self.homebrew, Self.brewMosh, Self.noTmux])) == .homebrew(["tmux"]))
    }

    // MARK: Rows 5 and 6: no Homebrew, a Mac that fits

    @Test func withoutHomebrewMacMoshGetsTmuxFromGitHub() throws {
        let tmuxOnly = Self.report([Self.noBrew, Self.brewMosh, Self.noTmux])
        #expect(try Self.row(tmuxOnly) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
            detail: "tmux isn't installed on Attic. MacMosh gets it from GitHub.", action: .automatic))
        #expect(WorkhorseChecks.toolsFix(tmuxOnly) == .fetchTmux)

        let both = Self.report([Self.noMosh, Self.noTmux])
        #expect(try Self.row(both) == CheckOutcome(
            id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
            detail: "mosh-server and tmux aren't installed on Attic. MacMosh gets tmux from GitHub.", action: .automatic))
        #expect(WorkhorseChecks.toolsFix(both) == .fetchTmux)
    }

    /// The design's own sketch of the prepare tab, before the fix.
    @Test func thePrepareTabSaysSo() throws {
        let text = try ChecklistFormat.text([Self.row(Self.report([Self.noMosh, Self.noTmux]))])
        #expect(text == """
            On the remote Mac:
            ✗ mosh and tmux are installed: mosh-server and tmux aren't installed on Attic. MacMosh gets tmux from GitHub.
               Fix: macmosh prepare --fix does this.

            """)
    }

    @Test func theFirstScriptThatKnowsTheToolsFolderIsEnough() {
        #expect(WorkhorseChecks.toolsScriptVersion == "0.15.0")
        #expect(HostInstaller.isAtLeast(HostScript.version, WorkhorseChecks.toolsScriptVersion))
        #expect(HostScript.source.contains("$MACMOSH_HOME/tools/bin"))
        // The script marks the version that put the tools folder on its PATH. If that version is renumbered, this
        // fails until the constant moves with it, so tmux is never copied for a script that cannot find it.
        #expect(HostScript.source.contains(
            "folder comes after them (issue #261, \(WorkhorseChecks.toolsScriptVersion)): Homebrew's tmux is used"))
        for script in ["0.15.0", "0.15.1", "0.16.0", "1.0.0"] {
            #expect(WorkhorseChecks.toolsFix(Self.report([Self.noMosh, Self.noTmux], script: script)) == .fetchTmux)
        }
    }

    /// An older script does not know MacMosh's tools folder, so nothing is copied before the script fix has run.
    @Test func withAnOlderScriptTheScriptGoesFirst() throws {
        for script in ["0.14.3", "0.9.0", ""] {
            let s = Self.report([Self.noMosh, Self.noTmux], script: script)
            #expect(try Self.row(s) == CheckOutcome(
                id: .toolsInstalled, side: .workhorse, passed: false, fix: .auto, title: Self.title,
                detail: "mosh-server and tmux aren't installed on Attic. MacMosh gets tmux from GitHub.", action: nil))
            #expect(WorkhorseChecks.toolsFix(s) == nil)
        }
        let tmuxOnly = Self.report([Self.brewMosh, Self.noTmux], script: "0.14.3")
        #expect(try Self.row(tmuxOnly).detail == "tmux isn't installed on Attic. MacMosh gets it from GitHub.")
        #expect(try Self.row(tmuxOnly).action == nil)
    }

    // MARK: Row 7: no Homebrew, a Mac that does not fit

    @Test func aMacThatDoesntFitGetsTheHomebrewTabAsBefore() throws {
        let reports = [Self.report([Self.noMosh, Self.noTmux], os: "14.7"),
                       Self.report([Self.noMosh, Self.noTmux], arch: "x86_64"),
                       Self.report([Self.noMosh, Self.noTmux], os: ""),
                       Self.report([Self.noMosh, Self.noTmux], arch: "")]
        for s in reports {
            #expect(try Self.row(s) == CheckOutcome(
                id: .toolsInstalled, side: .workhorse, passed: false, fix: .passwordTab, title: Self.title,
                detail: "mosh-server and tmux aren't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
                action: .tab(["prepare", "attic", "--install-homebrew"])))
            #expect(WorkhorseChecks.toolsFix(s) == nil)
        }
        let tmuxOnly = Self.report([Self.brewMosh], os: "14.7")
        #expect(try Self.row(tmuxOnly).detail.hasPrefix("tmux isn't installed on Attic, and neither is Homebrew."))
    }

    @Test func macOS15IsTheFloor() {
        #expect(WorkhorseChecks.toolsFix(Self.report([Self.noMosh, Self.noTmux], os: "15.0")) == .fetchTmux)
        #expect(WorkhorseChecks.toolsFix(Self.report([Self.noMosh, Self.noTmux], os: "15")) == .fetchTmux)
        #expect(WorkhorseChecks.toolsFix(Self.report([Self.noMosh, Self.noTmux], os: "14.8.1")) == nil)
    }

    // MARK: Row 8: no Homebrew, tmux works, no mosh-server

    @Test func withATmuxButNoMoshServerTheHomebrewTabStays() throws {
        for tmux in [Self.ourTmux, Self.brewTmux] {
            let s = Self.report([Self.noBrew, Self.noMosh, tmux])
            #expect(try Self.row(s) == CheckOutcome(
                id: .toolsInstalled, side: .workhorse, passed: false, fix: .passwordTab, title: Self.title,
                detail: "mosh-server isn't installed on Attic, and neither is Homebrew. Homebrew's installer runs in a tab and asks for the Mac's password; then --fix installs the rest.",
                action: .tab(["prepare", "attic", "--install-homebrew"])))
            #expect(WorkhorseChecks.toolsFix(s) == nil)
        }
    }

    // MARK: Cases the table leaves to later tasks

    /// MacMosh's tmux at another version than this MacMosh's pin (a newer MacMosh on another Mac put it there) is left
    /// as it is, like any other tmux: an older MacMosh never puts an older tmux back. Task 9 adds the move to a newer pin.
    /// Provisional: design step 4 says MacMosh's tmux works only at the pin's version; the owner or task 9 decides.
    @Test func macMoshsTmuxAtAnotherVersionIsLeftAlone() throws {
        let other = HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: "3.9")
        let s = Self.report([Self.noBrew, Self.brewMosh, other])
        #expect(try Self.row(s).passed == true)
        #expect(WorkhorseChecks.toolsFix(s) == nil)
    }
}
