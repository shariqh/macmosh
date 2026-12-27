import Foundation
import Testing
@testable import MacMoshKit

/// The report from "Shared interfaces", with tabs between the fields.
private func fullReport() throws -> String { try fixture("status/full.txt") }

/// A report with the given record lines between the header and `end`. Fields are joined with tabs.
private func report(_ records: [[String]], protocolNumber: String = "1", end: Bool = true) -> String {
    var lines = ["macmosh-host\t\(protocolNumber)\t0.1.0"]
    for record in records { lines.append(record.joined(separator: "\t")) }
    if end { lines.append("end") }
    return lines.joined(separator: "\n") + "\n"
}

/// The `MACMOSH_HOST_VERSION=` line of the script, read here and not by the code under test.
private func versionLine(in text: String) -> String {
    for line in text.split(separator: "\n") where line.hasPrefix("MACMOSH_HOST_VERSION=") {
        return String(line.dropFirst("MACMOSH_HOST_VERSION=".count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
    return ""
}

@Suite struct HostStatusTests {
    // MARK: the plan's named tests

    @Test func parsesTheFullExample() throws {
        let s = try HostStatus.parse(fullReport())
        #expect(s.protocolVersion == 1)
        #expect(s.scriptVersion == "0.1.0")
        #expect(s.osVersion == "27.3")
        #expect(s.arch == "arm64")
        #expect(s.consoleUser == "alex")
        #expect(s.serverUp)
        #expect(s.signIns == .yes)
        #expect(s.fileVault == .yes)
        #expect(s.authRestart == .yes)
        #expect(s.firewall == .no)
        #expect(s.screenSharing == .yes)
        #expect(s.agentInstalled)
        #expect(s.power.sleepOnPower == 0)
        #expect(s.power.wakeForNetwork == 1)
        #expect(s.power.autoRestart == nil)
        #expect(s.power.disableSleep == nil)
        let battery: HostStatus.Battery = .init(present: true, onAC: true, percent: 82)
        #expect(s.battery == battery)
        let home: HostStatus.Home = .init(address: "192.168.1.20", prefix: 24, localName: "workhorse.local")
        #expect(s.home == home)
        let deskNames: [String] = s.desks.map(\.name.value)
        #expect(deskNames == ["website"])
        #expect(s.desks[0].windows.count == 2)
        #expect(s.desks[0].windowCount == 2)
        #expect(s.desks[0].attached == 1)
        let windowNames: [String] = s.desks[0].windows.map(\.name)
        #expect(windowNames == ["zsh", "vim"])
        #expect(s.definitions.count == 1)
        #expect(s.definitions[0].command == "npm run dev")
        #expect(s.definitions[0].folder == "/Users/alex/Development/website")
        #expect(s.definitions[0].reopen)
        #expect(!s.definitions[0].keep)
        #expect(s.canUnlockOverSSH)
        #expect(s.isLaptop)
    }

    /// A Linux server's report (issue #225), the file the runner job on Ubuntu also reads: its record types,
    /// in the order they first appear, are the ones the host script prints there. Only fields the app reads
    /// today are checked.
    @Test func parsesTheLinuxExample() throws {
        let s = try HostStatus.parse(fixture("status/linux.txt"))
        #expect(s.osVersion == "24.04")
        #expect(s.arch == "x86_64")
        #expect(s.consoleUser == "alex")
        #expect(s.serverUp)
        #expect(s.tools.map(\.name) == ["mosh-server", "tmux"])
        #expect(s.desks.map(\.name.value) == ["Den"])
    }

    @Test func parsesTheTools() throws {
        let s = try HostStatus.parse(fullReport())
        let names: [String] = s.tools.map(\.name)
        #expect(names == ["brew", "mosh-server", "tmux"])
        let brew: HostStatus.Tool = .init(name: "brew", path: "/opt/homebrew/bin/brew", version: nil)
        #expect(s.tools[0] == brew)
        #expect(s.tools[2].version == "3.8")
    }

    @Test func skipsNoiseBeforeTheHeader() throws {
        let s = try HostStatus.parse("Welcome back!\nLast login: today\n" + fullReport())
        #expect(s.serverUp)
    }

    /// A shell start-up file may print text with no newline at its end, a terminal-title escape sequence or a
    /// byte-order mark, which then sits in front of the header on the same line.
    @Test(arguments: ["Welcome back!", "\u{1B}]0;alex@Den\u{07}", "\u{FEFF}", "\u{1B}[?1034h",
                      "Welcome back!\nLast login: today\u{1B}]0;Den\u{07}"])
    func startupTextOnTheHeaderLineIsSkipped(_ noise: String) throws {
        let text = try noise + fullReport()
        let s = try HostStatus.parse(text)
        #expect(s.serverUp)
        #expect(s.scriptVersion == "0.1.0")
        #expect(HostStatus.headerVersion(text) == "0.1.0")
    }

    @Test func missingEndIsTruncated() throws {
        let cut = try fullReport().replacingOccurrences(of: "end\n", with: "")
        #expect(throws: HostStatusError.truncated) { try HostStatus.parse(cut) }
    }

    @Test func aReportCutOffInTheMiddleIsTruncated() throws {
        let full = try fullReport()
        let cut = String(full.prefix(full.count / 2))
        #expect(throws: HostStatusError.truncated) { try HostStatus.parse(cut) }
    }

    @Test func unsupportedProtocolIsReported() {
        #expect(throws: HostStatusError.unsupportedProtocol(2)) {
            try HostStatus.parse("macmosh-host\t2\t9.0.0\nend\n")
        }
    }

    @Test func anotherProtocolIsReportedEvenWithoutAnEndLine() {
        #expect(throws: HostStatusError.unsupportedProtocol(3)) {
            try HostStatus.parse("macmosh-host\t3\t9.0.0\nsomething new\n")
        }
    }

    @Test func theBuiltInScriptIsTheFileInTheRepo() throws {
        let onDisk = try String(contentsOf: repoRoot().appendingPathComponent("host/macmosh-host"), encoding: .utf8)
        #expect(HostScript.source == onDisk)
        #expect(HostScript.version == versionLine(in: HostScript.source))
        #expect(!HostScript.version.isEmpty)
    }

    // MARK: the plan's other named tests

    @Test func noHeaderIsReported() {
        #expect(throws: HostStatusError.noHeader) { try HostStatus.parse("") }
        #expect(throws: HostStatusError.noHeader) { try HostStatus.parse("Welcome back!\nLast login: today\n") }
        #expect(throws: HostStatusError.noHeader) { try HostStatus.parse("server\tup\nend\n") }
        #expect(throws: HostStatusError.noHeader) { try HostStatus.parse("macmosh-hosts\t1\t0.1.0\nend\n") }
    }

    @Test func theHeaderGivesTheVersionWhateverFollows() {
        #expect(HostStatus.headerVersion("macmosh-host\t1\t0.13.1\nos\t26.1\tarm64\nend\n") == "0.13.1")
        #expect(HostStatus.headerVersion("Welcome\nmacmosh-host\t2\t0.13.1\nnew-record\tx\n") == "0.13.1")
        #expect(HostStatus.headerVersion("macmosh-host\t1\t0.13.1\r\nos\t26.1\r\n") == "0.13.1")
    }

    @Test(arguments: ["", "not a report\n", "macmosh-host\tx\t0.13.1\n", "macmosh-host\t1\n", "macmosh-host\t1\t\n",
                      "macmosh-host\t1\tdev\n", "macmosh-host\t1\t0.13.1-beta\n", "macmosh-host\t1\t 0.13.1\n",
                      "macmosh-host\t1\t.\n", "macmosh-host\t1\t1.\n", "macmosh-host\t1\t.1\n", "macmosh-host\t1\t1..2\n",
                      "macmosh-host\t1\t99999999999999999999.0.0\n", "macmosh-host\t1\t0.13.1 \n",
                      "macmosh-host\t1\t0.13.1\r", "macmosh-host\t1\t\u{0663}.1\n",
                      "macmosh-host\t1\tdev\nmacmosh-host\t1\t0.13.1\n"])
    func noPlainVersionIsNil(_ text: String) { #expect(HostStatus.headerVersion(text) == nil) }

    @Test(arguments: [("0.13.1", true), ("1", true), ("10.0.12", true), (".", false), ("1.", false), (".1", false),
                      ("1..2", false), ("", false), ("dev", false), ("0.13.1-beta", false), ("\u{0663}.1", false),
                      ("99999999999999999999.0", false), ("0.99999999999999999999", false),
                      ("9223372036854775807", true), ("9223372036854775808", false)])
    func aPlainVersionIsWholeNumbersJoinedByDots(_ v: String, _ plain: Bool) {
        #expect(HostStatus.isPlainVersion(v) == plain)
    }

    @Test func unknownRecordsAreIgnored() throws {
        let text = report([["os", "27.3", "arm64"], ["futurething", "1", "2"], ["server", "up"], ["tool"]])
        let s = try HostStatus.parse(text)
        #expect(s.serverUp)
        #expect(s.osVersion == "27.3")
    }

    @Test func emptyConsoleMeansNobody() throws {
        let s = try HostStatus.parse(report([["console", ""]]))
        #expect(s.consoleUser == nil)
        let none = try HostStatus.parse(report([["console"]]))
        #expect(none.consoleUser == nil)
    }

    @Test func theConsoleLineSaysWhenTheScreenIsAnotherAccounts() throws {
        let other = try HostStatus.parse(report([["console", "alex", "other"]]))
        #expect(other.consoleUser == "alex")
        #expect(other.consoleIsAnotherAccount)
        #expect(try !HostStatus.parse(report([["console", "alex", "self"]])).consoleIsAnotherAccount)
        // A script before 0.14.4 gives no third field.
        #expect(try !HostStatus.parse(report([["console", "alex"]])).consoleIsAnotherAccount)
    }

    @Test func aStartupCommandMayContainSpacesButIsTheLastField() throws {
        let s = try HostStatus.parse(report([
            ["def", "a", "0", "1", "/Users/alex/My Project", "npm run dev -- --port 3000"],
            ["def", "b", "0", "0", "/Users/alex/b", ""],
        ]))
        #expect(s.definitions.count == 2)
        #expect(s.definitions[0].command == "npm run dev -- --port 3000")
        #expect(s.definitions[0].folder == "/Users/alex/My Project")
        #expect(s.definitions[0].keep)
        #expect(s.definitions[1].command == "")
        #expect(!s.definitions[1].reopen)
    }

    @Test func aDefinitionCarriesWhetherItIsPermanent() throws {
        let s = try HostStatus.parse(report([
            ["def", "kept", "1", "0", "1", "/Users/alex/My Project", "npm run dev"],
            ["def", "brief", "0", "1", "0", "/Users/alex/b", ""],
            ["def", "odd", "0", "0", "2", "/Users/alex/c", ""],
        ]))
        let names: [String] = s.definitions.map(\.name.value)
        #expect(names == ["kept", "brief"])
        #expect(s.definitions[0] == HostStatus.Definition(name: DeskName("kept")!, reopen: true, keep: false,
                                                           folder: "/Users/alex/My Project", command: "npm run dev",
                                                           permanent: true))
        #expect(!s.definitions[1].permanent)
        #expect(!s.definitions[1].reopen)
        #expect(s.definitions[1].keep)
        #expect(s.definitions[1].folder == "/Users/alex/b")
        #expect(s.definitions[1].command == "")
    }

    @Test func aDefinitionFromAnOlderScriptIsNotPermanent() throws {
        // Before script 0.5.0 a definition had five fields: no permanent field before the folder.
        let s = try HostStatus.parse(report([
            ["def", "a", "1", "0", "/Users/alex/a", "npm run dev"],
            ["def", "b", "0", "0", "/Users/alex/b", ""],
            ["def", "c", "0", "1", "/Users/alex/c"],
        ]))
        #expect(s.definitions.count == 3)
        #expect(s.definitions.allSatisfy { !$0.permanent })
        #expect(s.definitions[0].reopen)
        #expect(s.definitions[0].folder == "/Users/alex/a")
        #expect(s.definitions[0].command == "npm run dev")
        #expect(s.definitions[2].folder == "/Users/alex/c")
        #expect(s.definitions[2].keep)
        #expect(try HostStatus.parse(fullReport()).definitions[0].permanent == false)
    }

    @Test func extraFieldsAfterTheCommandStayInTheCommand() throws {
        // The script never writes a tab into a command, but a reader must not cut one off if it appears.
        let s = try HostStatus.parse(report([["def", "a", "0", "0", "/tmp", "echo", "hi"]]))
        #expect(s.definitions[0].folder == "/tmp")
        #expect(s.definitions[0].command == "echo\thi")
    }

    @Test func macOS15CannotUnlockOverSSH() {
        #expect(!OSSupport.canUnlockOverSSH(osVersion: "15.6", arch: "arm64"))
        #expect(!OSSupport.canUnlockOverSSH(osVersion: "25.9", arch: "arm64"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "26.0", arch: "arm64"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "26", arch: "arm64"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "27.3", arch: "arm64"))
    }

    @Test func intelCannotUnlockOverSSH() {
        #expect(!OSSupport.canUnlockOverSSH(osVersion: "27.3", arch: "x86_64"))
    }

    @Test func anUnknownVersionCountsAsAble() {
        #expect(OSSupport.canUnlockOverSSH(osVersion: nil, arch: nil))
        #expect(OSSupport.canUnlockOverSSH(osVersion: nil, arch: "arm64"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "27.3", arch: nil))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "", arch: "arm64"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "banana", arch: "arm64"))
        #expect(!OSSupport.canUnlockOverSSH(osVersion: "banana", arch: "x86_64"))
    }

    @Test func theReportsOwnVersionAndChipDecideCanUnlock() throws {
        let old = try HostStatus.parse(report([["os", "15.6", "arm64"]]))
        #expect(!old.canUnlockOverSSH)
        let intel = try HostStatus.parse(report([["os", "27.3", "x86_64"]]))
        #expect(!intel.canUnlockOverSSH)
        let silent = try HostStatus.parse(report([]))
        #expect(silent.canUnlockOverSSH)
    }

    @Test func aServerCanNeverUnlockOverSSH() throws {
        #expect(!OSSupport.canUnlockOverSSH(osVersion: "26.04", arch: "arm64", system: "linux"))
        #expect(!OSSupport.canUnlockOverSSH(osVersion: nil, arch: nil, system: "linux"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "27.3", arch: "arm64", system: "darwin"))
        #expect(OSSupport.canUnlockOverSSH(osVersion: "27.3", arch: "arm64", system: nil))
        // The report passes its own kind.
        let server = try HostStatus.parse(report([["os", "26.04", "arm64"], ["system", "linux", "ubuntu"]]))
        #expect(!server.canUnlockOverSSH)
        let mac = try HostStatus.parse(report([["os", "27.3", "arm64"], ["system", "darwin"]]))
        #expect(mac.canUnlockOverSSH)
    }

    @Test func aWindowLineBeforeItsDeskIsKept() throws {
        let s = try HostStatus.parse(report([
            ["window", "web", "1", "vim"],
            ["window", "web", "0", "zsh"],
            ["desk", "web", "2", "0"],
        ]))
        #expect(s.desks.count == 1)
        let names: [String] = s.desks[0].windows.map(\.name)
        #expect(names == ["zsh", "vim"])
        let indexes: [Int] = s.desks[0].windows.map(\.index)
        #expect(indexes == [0, 1])
    }

    /// A window named with `window-name` (script 0.11.0) can have spaces and full stops in its name;
    /// the name is the whole fourth field.
    @Test func aWindowNameWithSpacesAndFullStopsIsOneName() throws {
        let s = try HostStatus.parse(report([
            ["desk", "web", "3", "0"],
            ["window", "web", "0", "build logs"],
            ["window", "web", "1", "v1.2 api - draft_1"],
            ["window", "web", "2", "  two  spaces ."],
        ]))
        let names: [String] = s.desks[0].windows.map(\.name)
        #expect(names == ["build logs", "v1.2 api - draft_1", "  two  spaces ."])
    }

    // MARK: windowinfo and view (script 0.7.0 and later)

    private static let twoWindows: [[String]] = [
        ["desk", "website", "2", "2"],
        ["window", "website", "0", "zsh"],
        ["window", "website", "1", "claude"],
    ]

    /// A report without the new lines reads as before: no window ids, no tab counts, no views.
    @Test func aReportWithoutTheNewLinesHasNoNewValues() throws {
        let s = try HostStatus.parse(report(Self.twoWindows))
        let desk = s.desks[0]
        #expect(desk.windows.map(\.name) == ["zsh", "claude"])
        #expect(desk.windows.allSatisfy { $0.id == nil && $0.tabs == nil && $0.deskShows == nil })
        #expect(desk.views.isEmpty)
        #expect(!desk.hasWindowInfo)
    }

    /// `windowinfo`: desk, index, window id, 1 when the desk's own session shows it, the tabs showing it.
    @Test func aWindowInfoLineGivesTheWindowItsIdAndTabs() throws {
        let s = try HostStatus.parse(report(Self.twoWindows + [
            ["windowinfo", "website", "0", "@0", "1", "1"],
            ["windowinfo", "website", "1", "@7", "0", "2"],
        ]))
        let desk = s.desks[0]
        #expect(desk.hasWindowInfo)
        #expect(desk.windows.map(\.name) == ["zsh", "claude"])
        #expect(desk.windows.map(\.id) == ["@0", "@7"])
        #expect(desk.windows.map(\.deskShows) == [true, false])
        #expect(desk.windows.map(\.tabs) == [1, 2])
    }

    /// Script 0.8.0's `view` line: desk, view name, the window it shows now, its tabs, its label.
    @Test func aViewLineOfScript080GivesTheDeskAViewWithItsLabel() throws {
        let s = try HostStatus.parse(report(Self.twoWindows + [
            ["windowinfo", "website", "1", "@1", "0", "2"],
            ["view", "website", "website+4242", "@1", "1", "0a1b2c3d"],
            ["view", "website", "website+4243", "@1", "1", ""],
        ]))
        let views = s.desks[0].views
        #expect(views == [
            HostStatus.View(name: "website+4242", windowId: "@1", tabs: 1, label: "0a1b2c3d"),
            HostStatus.View(name: "website+4243", windowId: "@1", tabs: 1, label: nil),
        ])
    }

    /// Script 0.7.0 printed the view line without the label.
    @Test func aViewLineOfScript070HasNoLabel() throws {
        let s = try HostStatus.parse(report(Self.twoWindows + [
            ["windowinfo", "website", "0", "@0", "1", "1"],
            ["windowinfo", "website", "1", "@1", "0", "1"],
            ["view", "website", "website+4242", "@1", "1"],
        ]))
        #expect(s.desks[0].views == [HostStatus.View(name: "website+4242", windowId: "@1", tabs: 1, label: nil)])
        #expect(s.desks[0].windows.map(\.tabs) == [1, 1])
    }

    /// The new lines change nothing that an older reader had: the desks, their windows' names and
    /// indexes, and the lines after them.
    @Test func theNewLinesLeaveEverythingElseAsItWas() throws {
        let def: [[String]] = [["def", "website", "1", "0", "0", "/tmp", ""]]
        let before = try HostStatus.parse(report(Self.twoWindows + def))
        let after = try HostStatus.parse(report(Self.twoWindows + [
            ["windowinfo", "website", "0", "@0", "1", "1"],
            ["view", "website", "website+4242", "@0", "1", "0a1b2c3d"],
        ] + def))
        #expect(after.definitions == before.definitions)
        #expect(after.desks.map(\.name) == before.desks.map(\.name))
        #expect(after.desks[0].attached == 2 && after.desks[0].windowCount == 2)
        #expect(after.desks[0].windows.map(\.index) == [0, 1])
        #expect(after.desks[0].windows.map(\.name) == ["zsh", "claude"])
    }

    /// A line that breaks its shape is left out; a label that breaks the rule counts as none.
    @Test func aBrokenWindowInfoOrViewLineIsLeftOut() throws {
        let s = try HostStatus.parse(report(Self.twoWindows + [
            ["windowinfo", "website", "0", "0", "1", "1"],      // id without @
            ["windowinfo", "website", "1", "@1", "0", "many"],  // tabs not a number
            ["windowinfo", "website", "9", "@9", "0", "1"],     // no such window
            ["windowinfo", "website"],
            ["windowinfo", "ghost", "0", "@0", "1", "1"],       // no such desk
            ["view", "website", "v1", "@x", "1", ""],           // id not @ and digits
            ["view", "website", "v2", "@1", "-1", ""],          // tabs below 0
            ["view", "website", "v3", "@1", "1", "NOT-HEX"],    // label breaks the rule
            ["view", "website", "v6", "@1", "1", "1\u{301}2\u{301}3\u{301}4\u{301}"], // digits with combining marks
            ["view", "website", "v4"],
            ["view", "ghost", "v5", "@1", "1", "abcd"],
        ]))
        let desk = try #require(s.desks.first)
        #expect(desk.windows.map(\.id) == [nil, nil])
        #expect(!desk.hasWindowInfo)
        #expect(desk.views == [HostStatus.View(name: "v3", windowId: "@1", tabs: 1, label: nil),
                               HostStatus.View(name: "v6", windowId: "@1", tabs: 1, label: nil)])
    }

    /// A record type this version doesn't know is still skipped.
    @Test func anUnknownLineIsStillSkipped() throws {
        let s = try HostStatus.parse(report(Self.twoWindows + [["windowinfo2", "website", "0", "@0", "1", "1"],
                                                              ["viewer", "website", "x", "@0", "1", ""]]))
        #expect(s.desks[0].views.isEmpty && !s.desks[0].hasWindowInfo)
    }

    @Test func aWindowWithoutADeskIsLeftOut() throws {
        let s = try HostStatus.parse(report([["window", "ghost", "0", "zsh"]]))
        #expect(s.desks.isEmpty)
    }

    @Test func aShortRecordDoesNotCrash() throws {
        let records: [[String]] = [
            ["os"], ["console"], ["server"], ["signins"], ["filevault"], ["authrestart"], ["power"],
            ["battery"], ["home"], ["firewall"], ["screensharing"], ["agent"],
            ["tool"], ["desk"], ["desk", "web"], ["window"], ["window", "web"], ["window", "web", "0"],
            ["def"], ["def", "web"], ["def", "web", "1", "0"],
        ]
        let s = try HostStatus.parse(report(records))
        #expect(!s.serverUp)
        #expect(s.signIns == .unknown)
        #expect(s.fileVault == .unknown)
        #expect(s.authRestart == .unknown)
        #expect(s.firewall == .unknown)
        #expect(s.screenSharing == .unknown)
        #expect(!s.agentInstalled)
        #expect(s.consoleUser == nil)
        let power: HostStatus.Power = .init(sleepOnPower: nil, wakeForNetwork: nil, autoRestart: nil, disableSleep: nil)
        #expect(s.power == power)
        #expect(!s.battery.present)
        #expect(s.battery.onAC == nil)
        #expect(s.battery.percent == nil)
        #expect(s.home == HostStatus.Home(address: nil, prefix: nil, localName: nil))
        #expect(s.tools.isEmpty)
        #expect(s.desks.isEmpty)
        #expect(s.definitions.isEmpty)
    }

    @Test func theLidFieldIsTheNumberOrNilForADash() throws {
        for (field, expected) in [("1", 1), ("0", 0), ("-", nil)] as [(String, Int?)] {
            let s = try HostStatus.parse(report([
                ["power", "sleep=0", "womp=1", "autorestart=-", "disablesleep=\(field)"],
            ]))
            #expect(s.power.disableSleep == expected, "disablesleep=\(field)")
            #expect(s.power.sleepOnPower == 0)
            #expect(s.power.wakeForNetwork == 1)
            #expect(s.power.autoRestart == nil)
        }
    }

    @Test func aNonNumericFieldIsNil() throws {
        let s = try HostStatus.parse(report([
            ["power", "sleep=soon", "womp=", "autorestart=1x", "disablesleep=1"],
            ["battery", "present", "ac", "lots"],
            ["home", "192.168.1.20", "wide", "workhorse.local"],
            ["desk", "web", "many", "0"],
            ["desk", "api", "1", "some"],
            ["desk", "ok", "1", "0"],
            ["def", "web", "yes", "0", "/Users/alex/web", ""],
            ["def", "ok", "0", "0", "/Users/alex/ok", ""],
        ]))
        #expect(s.power.sleepOnPower == nil)
        #expect(s.power.wakeForNetwork == nil)
        #expect(s.power.autoRestart == nil)
        #expect(s.power.disableSleep == 1)
        #expect(s.battery.present)
        #expect(s.battery.onAC == true)
        #expect(s.battery.percent == nil)
        #expect(s.home.address == "192.168.1.20")
        #expect(s.home.prefix == nil)
        #expect(s.home.localName == "workhorse.local")
        let deskNames: [String] = s.desks.map(\.name.value)
        #expect(deskNames == ["ok"])
        let definitionNames: [String] = s.definitions.map(\.name.value)
        #expect(definitionNames == ["ok"])
    }

    // MARK: more of the strict and lenient rules

    @Test func aDeskOrDefinitionWithAnInvalidNameIsLeftOut() throws {
        let s = try HostStatus.parse(report([
            ["desk", "has space", "1", "0"],
            ["desk", "good_1", "1", "0"],
            ["desk", String(repeating: "a", count: 65), "1", "0"],
            ["def", "bad/name", "0", "0", "/tmp", ""],
            ["def", "good_1", "0", "0", "/tmp", ""],
            ["def", "", "0", "0", "/tmp", ""],
        ]))
        let deskNames: [String] = s.desks.map(\.name.value)
        #expect(deskNames == ["good_1"])
        let definitionNames: [String] = s.definitions.map(\.name.value)
        #expect(definitionNames == ["good_1"])
    }

    @Test func windowsLineEndingsAreTolerated() throws {
        let text = try fullReport().replacingOccurrences(of: "\n", with: "\r\n")
        let s = try HostStatus.parse(text)
        #expect(s.serverUp)
        #expect(s.consoleUser == "alex")
        #expect(s.definitions[0].command == "npm run dev")
        #expect(s.desks[0].windows.count == 2)
        let cut = text.replacingOccurrences(of: "end\r\n", with: "")
        #expect(throws: HostStatusError.truncated) { try HostStatus.parse(cut) }
    }

    @Test func nothingAfterTheEndLineIsRead() throws {
        let s = try HostStatus.parse(report([["server", "up"]]) + "server\tdown\nmacmosh-host\t1\t9\n")
        #expect(s.serverUp)
        #expect(s.scriptVersion == "0.1.0")
    }

    @Test func threeStateAnswersMapToTheTriValues() throws {
        let s = try HostStatus.parse(report([
            ["signins", "off"], ["filevault", "unknown"], ["authrestart", "no"],
            ["firewall", "on"], ["screensharing", "off"],
        ]))
        #expect(s.signIns == .no)
        #expect(s.fileVault == .unknown)
        #expect(s.authRestart == .no)
        #expect(s.firewall == .yes)
        #expect(s.screenSharing == .no)
        let odd = try HostStatus.parse(report([["signins", "maybe"], ["filevault", "ON"], ["firewall", "yes"]]))
        #expect(odd.signIns == .unknown)
        #expect(odd.fileVault == .unknown)
        #expect(odd.firewall == .unknown)
    }

    @Test func aMissingAgentOrServerIsNotAssumed() throws {
        let s = try HostStatus.parse(report([["agent", "missing"], ["server", "down"], ["battery", "absent", "ac", "-"]]))
        #expect(!s.agentInstalled)
        #expect(!s.serverUp)
        #expect(!s.isLaptop)
        #expect(s.battery.percent == nil)
    }

    // MARK: the glance record (script 0.15.0, issue #135)

    /// The record the script prints from the fixture files (the layout of macOS 27.3, made-up numbers)
    /// (`Tests/MacMoshHostTests/GlanceRecordTests.swift`).
    private static let recordedGlance = ["glance", "load=12.84", "cpus=8", "memsize=17179869184", "pagesize=16384",
                                         "active=328182", "wired=202874", "compressed=136028",
                                         "diskfree=775727182", "disksize=2353602874"]

    @Test func theGlanceRecordIsRead() throws {
        let s = try HostStatus.parse(report([Self.recordedGlance]))
        #expect(s.glance == HostStatus.Glance(load: 12.84, cpus: 8, memsize: 17_179_869_184, pagesize: 16384,
                                              active: 328_182, wired: 202_874, compressed: 136_028,
                                              diskfree: 775_727_182, disksize: 2_353_602_874))
    }

    /// An older script sends no glance record, and nothing new is made up.
    @Test func aReportWithoutTheGlanceRecordHasNoGlance() throws {
        #expect(try HostStatus.parse(fullReport()).glance == nil)
    }

    /// The new record leaves every other field as it was.
    @Test func theGlanceRecordChangesNoOtherField() throws {
        let text = try fullReport()
        let withGlance = text.replacingOccurrences(of: "\nend\n",
                                                   with: "\n" + Self.recordedGlance.joined(separator: "\t") + "\nend\n")
        #expect(withGlance != text)
        var s = try HostStatus.parse(withGlance)
        #expect(s.glance != nil)
        s.glance = nil
        #expect(s == (try HostStatus.parse(text)))
    }

    /// What the script prints when no tool gave anything: every field "-". The record is there, its values are not.
    @Test func dashesAndMissingFieldsAreNil() throws {
        let dashes = ["glance", "load=-", "cpus=-", "memsize=-", "pagesize=-", "active=-", "wired=-", "compressed=-",
                      "diskfree=-", "disksize=-"]
        for record in [dashes, ["glance"], ["glance", "load", "cpus=", "=10", "colour=blue"]] {
            let s = try HostStatus.parse(report([record]))
            #expect(s.glance == HostStatus.Glance(), "\(record)")
        }
    }

    /// Only plain digits, with at most one dot and digits on both sides of it, as the script's mm_number lets
    /// through. Whatever else Swift's own number parsing would take is nil.
    @Test(arguments: ["", "-", "2.", ".5", "-1", "+1", "-0", "nan", "NaN", "inf", "infinity", "1e999", "1e3", "0x10",
                      "1,5", " 1", "1 ", "1.2.3", "\u{0663}", "\u{FF11}", "1\u{0301}", "1_000", "two"])
    func aValueThatIsNotAPlainNumberIsNil(_ value: String) throws {
        let s = try HostStatus.parse(report([["glance", "load=\(value)", "cpus=\(value)", "memsize=\(value)",
                                              "pagesize=\(value)", "active=\(value)", "wired=\(value)",
                                              "compressed=\(value)", "diskfree=\(value)", "disksize=\(value)"]]))
        #expect(s.glance == HostStatus.Glance())
    }

    /// The load may have a fraction; every other field counts something and must be a whole number that fits in Int.
    @Test func wholeNumberFieldsTakeNoFractionAndMustFitInInt() throws {
        let s = try HostStatus.parse(report([["glance", "load=2", "cpus=10.0", "memsize=9223372036854775807",
                                              "pagesize=9223372036854775808", "active=99999999999999999999",
                                              "wired=007", "compressed=0", "diskfree=1.5", "disksize=0.0"]]))
        #expect(s.glance == HostStatus.Glance(load: 2, memsize: Int.max, wired: 7, compressed: 0))
    }

    /// A load too long for a Double is infinite, and is nil like "inf".
    @Test func aLoadTooLargeForADoubleIsNil() throws {
        let huge = "1" + String(repeating: "0", count: 400)
        let s = try HostStatus.parse(report([["glance", "load=\(huge)", "cpus=8"]]))
        #expect(s.glance == HostStatus.Glance(cpus: 8))
        let large = try HostStatus.parse(report([["glance", "load=110.61"]]))
        #expect(large.glance?.load == 110.61)
    }

    // MARK: the heat record (script 0.16.0, issue #91)

    /// The heat record leaves every other field as it was: the record is a new type, the protocol stays 1. That an
    /// older app skips it rests on `unknownRecordsAreIgnored`.
    @Test func theHeatRecordChangesNoOtherField() throws {
        let text = try fullReport()
        let before = try HostStatus.parse(text)
        for heat in ["heat\tpressure=0", "heat\tpressure=2", "heat\tpressure=20", "heat\tpressure=-", "heat"] {
            let withHeat = text.replacingOccurrences(of: "\nend\n", with: "\n" + heat + "\nend\n")
            #expect(withHeat != text)
            var s = try HostStatus.parse(withHeat)
            #expect(s.heat != nil, "\(heat)")
            s.heat = nil
            #expect(s == before, "\(heat)")
        }
    }

    /// A Mac's script from 0.18.0 (issue #225) adds `system<TAB>darwin` right after its `os` line; the report reads
    /// exactly as it did without it, but for the kind it names.
    @Test func aMacsSystemRecordChangesNoField() throws {
        let text = try fullReport()
        #expect(text.contains("\nos\t27.3\tarm64\n"))
        let withSystem = text.replacingOccurrences(of: "\nos\t27.3\tarm64\n", with: "\nos\t27.3\tarm64\nsystem\tdarwin\n")
        #expect(withSystem != text)
        var s = try HostStatus.parse(withSystem)
        #expect(s.system == MachineSystem.darwin)
        #expect(s.systemID == nil)
        s.system = nil
        #expect(try s == HostStatus.parse(text))
    }

    // MARK: the system and linger records (script 0.18.0, issue #225)

    @Test func theLinuxExampleSaysItsKind() throws {
        let s = try HostStatus.parse(fixture("status/linux.txt"))
        #expect(s.system == "linux")
        #expect(s.systemID == "ubuntu")
        #expect(s.linger == .yes)
        #expect(s.osVersion == "24.04")
    }

    @Test func aMacReportWithoutTheRecordHasNoKind() throws {
        let s = try HostStatus.parse(fullReport())
        #expect(s.system == nil)
        #expect(s.systemID == nil)
        #expect(s.linger == .unknown)
    }

    /// os-release allows an ID or a version only "0–9, a–z, ".", "_" and "-""; the app takes nothing else from a
    /// server. A Mac's version is read as before.
    @Test func anIDOrVersionWithOtherCharactersIsDropped() throws {
        let badID = try HostStatus.parse(report([["os", "24.04", "x86_64"], ["system", "linux", "Ubuntu Linux"]]))
        #expect(badID.system == "linux")
        #expect(badID.systemID == nil)
        #expect(badID.osVersion == "24.04")
        for id in ["", "Ubuntu", "ubuntu linux", "ubuntu\\", "ubuntu\"", "ubunt\u{00FC}", "ubuntu/24"] {
            let s = try HostStatus.parse(report([["system", "linux", id]]))
            #expect(s.systemID == nil, "\(id)")
        }
        for id in ["ubuntu", "debian", "opensuse-leap", "rhel_9", "pop.os", "0"] {
            let s = try HostStatus.parse(report([["system", "linux", id]]))
            #expect(s.systemID == id, "\(id)")
        }
        let badVersion = try HostStatus.parse(report([["os", "24.04 LTS", "x86_64"], ["system", "linux", "ubuntu"]]))
        #expect(badVersion.osVersion == "")
        #expect(badVersion.arch == "x86_64")
        #expect(badVersion.systemID == "ubuntu")
        for version in ["24.04\\", "\"24.04\"", "24,04", "24.04 "] {
            let s = try HostStatus.parse(report([["os", version, "x86_64"], ["system", "linux", "ubuntu"]]))
            #expect(s.osVersion == "", "\(version)")
        }
        let mac = try HostStatus.parse(report([["os", "27.3", "arm64"]]))
        #expect(mac.osVersion == "27.3")
        let macWithRecord = try HostStatus.parse(report([["os", "27.3 beta", "arm64"], ["system", "darwin"]]))
        #expect(macWithRecord.osVersion == "27.3 beta")
    }

    @Test func anUnknownKindIsSkipped() throws {
        for record in [["system", "bsd"], ["system", "bsd", "freebsd"], ["system", "Linux", "ubuntu"], ["system", ""],
                       ["system"]] {
            let s = try HostStatus.parse(report([["os", "24.04 LTS", "x86_64"], record]))
            #expect(s.system == nil, "\(record)")
            #expect(s.systemID == nil, "\(record)")
            #expect(s.osVersion == "24.04 LTS", "\(record)")
        }
    }

    @Test func theOSLineMayComeBeforeOrAfterTheSystemLine() throws {
        let os = ["os", "24.04 LTS", "x86_64"]
        let system = ["system", "linux", "ubuntu"]
        for records in [[os, system], [system, os]] {
            let s = try HostStatus.parse(report(records))
            #expect(s.osVersion == "", "\(records)")
            #expect(s.system == "linux", "\(records)")
        }
        let good = ["os", "24.04", "x86_64"]
        for records in [[good, system], [system, good]] {
            let s = try HostStatus.parse(report(records))
            #expect(s.osVersion == "24.04", "\(records)")
        }
    }

    @Test func theLingerRecordIsRead() throws {
        for (value, linger) in [("yes", HostStatus.Tri.yes), ("no", .no), ("unknown", .unknown), ("", .unknown),
                                ("on", .unknown)] {
            let s = try HostStatus.parse(report([["linger", value]]))
            #expect(s.linger == linger, "\(value)")
        }
    }

    /// The records the script prints from the built fixtures (`Tests/MacMoshHostTests/HeatRecordTests.swift`).
    @Test func theHeatRecordIsRead() throws {
        for (value, pressure) in [("0", 0), ("2", 2)] {
            let s = try HostStatus.parse(report([["heat", "pressure=\(value)"]]))
            #expect(s.heat == HostStatus.Heat(pressure: pressure), "\(value)")
        }
    }

    /// The raw number is kept whatever its range, so a value of the header's other numbering (0 to 50 in steps of 10)
    /// can still be read in the parsed report. Judging it is `StatusFormat.heatLevel`'s job.
    @Test func aPressureOutsideZeroToFourIsKeptAsItIs() throws {
        for pressure in [5, 10, 20, 50, 255] {
            let s = try HostStatus.parse(report([["heat", "pressure=\(pressure)"]]))
            #expect(s.heat?.pressure == pressure)
        }
    }

    /// An older script sends no heat record, and nothing new is made up.
    @Test func aReportWithoutTheHeatRecordHasNoHeat() throws {
        #expect(try HostStatus.parse(fullReport()).heat == nil)
    }

    /// What the script prints when notifyutil gave nothing usable: "-". The record is there, its value is not.
    @Test func aHeatDashOrMissingFieldIsNil() throws {
        for record in [["heat", "pressure=-"], ["heat"], ["heat", "pressure"], ["heat", "pressure="], ["heat", "=1"],
                       ["heat", "level=2"]] {
            let s = try HostStatus.parse(report([record]))
            #expect(s.heat == HostStatus.Heat(), "\(record)")
        }
    }

    /// A pressure is a whole number in the script's mm_number pattern; anything else is nil, a fraction included.
    @Test(arguments: ["", "-", "2.", ".5", "-1", "+1", "-0", "nan", "NaN", "inf", "infinity", "1e999", "1e3", "0x10",
                      "1,5", " 1", "1 ", "1.2.3", "\u{0663}", "\u{FF11}", "1\u{0301}", "1_000", "two", "1.0", "2.5",
                      "9223372036854775808", "99999999999999999999"])
    func aPressureThatIsNotAPlainWholeNumberIsNil(_ value: String) throws {
        let s = try HostStatus.parse(report([["heat", "pressure=\(value)"]]))
        #expect(s.heat == HostStatus.Heat())
    }
}
