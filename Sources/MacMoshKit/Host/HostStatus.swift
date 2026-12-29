import Foundation

public enum HostStatusError: Error, Equatable {
    /// No line of the text is the report's header.
    case noHeader
    /// The header is there but the `end` line is not: the report was cut off.
    case truncated
    /// The report is from a script that speaks another protocol.
    case unsupportedProtocol(Int)
}

/// Whether a workhorse can be unlocked over ssh after a restart: Apple silicon and macOS 26 or later
/// (design 5.5, 7.12). A value that is missing or can't be read counts as able, so the button is not
/// hidden on a guess. A Linux server never can: the unlock is a Mac's FileVault (issue #225).
public enum OSSupport {
    public static let firstMacOSWithSSHUnlock = 26

    public static func canUnlockOverSSH(osVersion: String?, arch: String?, system: String? = nil) -> Bool {
        if MachineSystem.isLinux(system) { return false }
        if let arch, !arch.isEmpty, arch != "arm64" { return false }
        if let osVersion, let major = Int(osVersion.split(separator: ".").first ?? "") {
            return major >= firstMacOSWithSSHUnlock
        }
        return true
    }
}

/// The workhorse's status report (protocol 1, "Shared interfaces" in the plan), read into values.
///
/// The reader is strict where that protects the user and lenient where it helps later versions:
/// - lines before the header are skipped, and so is text in front of the header on its own line; a report with no
///   header is `.noHeader`;
/// - a header with another protocol number is `.unsupportedProtocol`, whatever follows it;
/// - a report with no `end` line is `.truncated`, and nothing after the `end` line is read;
/// - a record type this version doesn't know is ignored;
/// - a known record with too few fields, or a number that isn't one, gives that value as unknown
///   or nil. Where a value has no unknown (a desk's window count, a definition's reopen flag), the
///   whole desk or definition is left out. A desk or definition whose name is not a valid
///   `DeskName` is left out too.
/// - a `windowinfo` or `view` line (script 0.7.0 and later) with a window id that isn't `@` and digits, or
///   a count that isn't one, is left out; so is a `windowinfo` line for a window the report didn't list.
///   A report without them gives windows with no id and desks with no views.
/// - a `glance` value (script 0.15.0 and later) that is not plain digits, with at most one dot that has digits on
///   both sides, is nil, and so is a whole-number field too large for `Int`. A report without the record has no
///   glance.
/// - a `heat` pressure (script 0.16.0 and later) that is not plain digits, or is too large for `Int`, is nil. Any
///   other whole number is kept as it is, whatever its range. A report without the record has no heat.
/// - a `system` record (script 0.18.0 and later) whose kind is not `darwin` or `linux` is skipped, and a report
///   without one has no kind. A Linux server's os-release ID, and its version on the `os` line, count as missing when
///   they have a character other than 0-9, a-z, ".", "_" and "-"; a Mac's version is read as before. A `linger`
///   value other than `yes` or `no`, or no `linger` record, is unknown.
public struct HostStatus: Sendable, Equatable {
    public enum Tri: String, Sendable { case yes, no, unknown }
    public struct Power: Sendable, Equatable {
        public var sleepOnPower, wakeForNetwork, autoRestart, disableSleep: Int?
    }
    public struct Battery: Sendable, Equatable {
        public var present: Bool
        public var onAC: Bool?
        public var percent: Int?
    }
    public struct Home: Sendable, Equatable {
        public var address: String?
        public var prefix: Int?
        public var localName: String?
    }
    public struct Tool: Sendable, Equatable {
        public var name: String
        public var path: String?
        public var version: String?
    }
    public struct Window: Sendable, Equatable {
        public var index: Int
        public var name: String
        /// The rest comes from the window's `windowinfo` line (script 0.7.0 and later), and is nil
        /// without one. `id` is tmux's window id, `@` and digits.
        public var id: String? = nil
        /// Whether the desk's own session shows this window now.
        public var deskShows: Bool? = nil
        /// How many terminal tabs show this window, through the desk or any of its views.
        public var tabs: Int? = nil
    }
    /// A small session that one tab uses to show a window of its desk (script 0.7.0 and later).
    public struct View: Sendable, Equatable {
        public var name: String
        /// The window the view shows now: it follows the tab when the person switches windows in it.
        public var windowId: String
        public var tabs: Int
        /// The label MacMosh gave the tab (script 0.8.0 and later), or nil when it has none.
        public var label: String?

        public init(name: String, windowId: String, tabs: Int, label: String?) {
            self.name = name
            self.windowId = windowId
            self.tabs = tabs
            self.label = label
        }
    }
    public struct Desk: Sendable, Equatable {
        public var name: DeskName
        public var windows: [Window]
        public var windowCount: Int
        public var attached: Int
        public var views: [View] = []

        /// Whether the report gave any of this desk's windows a `windowinfo` line.
        public var hasWindowInfo: Bool { windows.contains { $0.id != nil } }
    }
    /// The `glance` record (script 0.15.0 and later, issue #135): what the script read from `uptime`, `sysctl`,
    /// `vm_stat` and `df` for the app to show. Each value is nil when the script sent `-`, or anything that is not
    /// a plain number.
    public struct Glance: Sendable, Equatable {
        /// The 1-minute load average.
        public var load: Double?
        /// The logical processors (`hw.logicalcpu`).
        public var cpus: Int?
        /// The memory, in bytes (`hw.memsize`).
        public var memsize: Int?
        /// The size of one page of memory, in bytes, and the pages active, wired down and occupied by the compressor.
        public var pagesize, active, wired, compressed: Int?
        /// The space free and the size of the home folder's volume, in 1024-byte blocks.
        public var diskfree, disksize: Int?

        public init(load: Double? = nil, cpus: Int? = nil, memsize: Int? = nil, pagesize: Int? = nil,
                    active: Int? = nil, wired: Int? = nil, compressed: Int? = nil,
                    diskfree: Int? = nil, disksize: Int? = nil) {
            self.load = load
            self.cpus = cpus
            self.memsize = memsize
            self.pagesize = pagesize
            self.active = active
            self.wired = wired
            self.compressed = compressed
            self.diskfree = diskfree
            self.disksize = disksize
        }
    }
    /// The `heat` record (script 0.16.0 and later, issue #91): the thermal pressure level the script read with
    /// `notifyutil`. Kept raw, whatever its range, so a value outside the macOS levels can still be read in the
    /// report; `StatusFormat.heatLevel` judges it.
    public struct Heat: Sendable, Equatable {
        /// nil when the script sent `-`, or anything that is not a plain whole number.
        public var pressure: Int?

        public init(pressure: Int? = nil) {
            self.pressure = pressure
        }
    }
    public struct Definition: Sendable, Equatable {
        public var name: DeskName
        public var reopen, keep: Bool
        public var folder, command: String
        /// A permanent desk stays after its last shell exits; any other desk is then removed.
        public var permanent: Bool = false
    }

    public static let supportedProtocol = 1

    public var protocolVersion: Int = HostStatus.supportedProtocol
    public var scriptVersion: String = ""
    public var osVersion: String = ""
    public var arch: String = ""
    /// nil: nobody is logged in at the screen.
    public var consoleUser: String?
    /// true: the user at the screen is another account than the one MacMosh signs in as, so this account may have
    /// no login session to start its desk server in (issue 294). A script before 0.14.4 never says so.
    public var consoleIsAnotherAccount: Bool = false
    public var serverUp: Bool = false
    public var signIns: Tri = .unknown
    public var fileVault: Tri = .unknown
    public var authRestart: Tri = .unknown
    public var firewall: Tri = .unknown
    public var screenSharing: Tri = .unknown
    public var agentInstalled: Bool = false
    public var power = Power()
    public var battery = Battery(present: false)
    public var home = Home()
    public var tools: [Tool] = []
    public var desks: [Desk] = []
    public var definitions: [Definition] = []
    /// nil: the script sent no `glance` record (older than 0.15.0).
    public var glance: Glance?
    /// nil: the script sent no `heat` record (older than 0.16.0).
    public var heat: Heat?
    /// The `system` record (script 0.18.0 and later, issue #225): `MachineSystem.darwin` or `.linux`. nil when the
    /// report has none, which an older script sends, or names a kind this version doesn't know.
    public var system: String?
    /// A Linux server's os-release `ID`, such as `ubuntu`. nil without one, or when it has a character os-release
    /// doesn't allow (`isOSReleaseValue`).
    public var systemID: String?
    /// The `linger` record (a Linux server's, script 0.18.0 and later): whether lingering is on for the user MacMosh
    /// signs in as. Unknown without the record, as on a Mac.
    public var linger: Tri = .unknown

    /// A workhorse with a battery is a laptop.
    public var isLaptop: Bool { battery.present }

    /// `OSSupport` with this report's macOS version, chip and kind.
    public var canUnlockOverSSH: Bool {
        OSSupport.canUnlockOverSSH(osVersion: osVersion.isEmpty ? nil : osVersion,
                                   arch: arch.isEmpty ? nil : arch, system: system)
    }

    /// The report's lines, each split at tabs. "\r\n" is one Character in Swift, so it is turned into "\n" first.
    private static func fields(of text: String) -> [[String]] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
    }

    /// The header: the first line whose first field ends with the header's name and whose second is a protocol number.
    /// A shell start-up file may print text with no newline at its end (a terminal title, a byte-order mark), and that
    /// text then sits in front of the header's name on the same line. Bytes are compared, so no such text can join
    /// the name into one Character.
    private static func findHeader(in lines: [[String]]) -> (index: Int, protocolNumber: Int)? {
        let name = Array("macmosh-host".utf8)
        for (i, f) in lines.enumerated() where f.count >= 2 && Array(f[0].utf8).suffix(name.count) == name[...] {
            if let n = Int(f[1]) { return (i, n) }
        }
        return nil
    }

    /// The version on the report's header line, found as `parse` finds the header (the first line whose first field
    /// ends with `macmosh-host` and whose second is a whole number), whatever the protocol and whether or not an `end` line
    /// follows (design rule 2). nil without a header, or when the third field is not whole numbers joined by single
    /// dots (`isPlainVersion`).
    public static func headerVersion(_ text: String) -> String? {
        let lines = fields(of: text)
        guard let header = findHeader(in: lines), lines[header.index].count > 2 else { return nil }
        let version = lines[header.index][2]
        return isPlainVersion(version) ? version : nil
    }

    /// One or more parts, each one or more ASCII digits that `Int` can hold, joined by single dots. A part too large
    /// for `Int` is not plain because `HostInstaller.decide` reads a part it cannot hold as 0.
    static func isPlainVersion(_ v: String) -> Bool {
        let parts = v.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        return !v.isEmpty && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
                && Int(Substring(part)) != nil
        }
    }

    public static func parse(_ text: String) throws -> HostStatus {
        let lines = fields(of: text)

        guard let header = findHeader(in: lines) else { throw HostStatusError.noHeader }
        let start = header.index
        let protocolNumber = header.protocolNumber
        guard protocolNumber == supportedProtocol else { throw HostStatusError.unsupportedProtocol(protocolNumber) }

        guard let end = lines[(start + 1)...].firstIndex(where: { $0 == ["end"] }) else {
            throw HostStatusError.truncated
        }

        var s = HostStatus()
        s.protocolVersion = protocolNumber
        s.scriptVersion = lines[start].count > 2 ? lines[start][2] : ""

        var windows: [String: [Window]] = [:]
        var windowInfo: [String: [Int: (id: String, deskShows: Bool, tabs: Int)]] = [:]
        var views: [String: [View]] = [:]
        for f in lines[(start + 1)..<end] {
            switch f[0] {
            case "os":
                s.osVersion = field(f, 1)
                s.arch = field(f, 2)
            case "console":
                let user = field(f, 1)
                s.consoleUser = user.isEmpty ? nil : user
                s.consoleIsAnotherAccount = !user.isEmpty && field(f, 2) == "other"
            case "server": s.serverUp = field(f, 1) == "up"
            case "signins": s.signIns = tri(field(f, 1), yes: "ok", no: "off")
            case "filevault": s.fileVault = tri(field(f, 1), yes: "on", no: "off")
            case "authrestart": s.authRestart = tri(field(f, 1), yes: "yes", no: "no")
            case "firewall": s.firewall = tri(field(f, 1), yes: "on", no: "off")
            case "screensharing": s.screenSharing = tri(field(f, 1), yes: "on", no: "off")
            case "agent": s.agentInstalled = field(f, 1) == "installed"
            case "power": s.power = power(f)
            case "battery":
                let percent = Int(field(f, 3))
                s.battery = Battery(present: field(f, 1) == "present",
                                    onAC: field(f, 2) == "ac" ? true : (field(f, 2) == "battery" ? false : nil),
                                    percent: percent.flatMap { (0...100).contains($0) ? $0 : nil })
            case "home":
                s.home = Home(address: nonEmpty(field(f, 1)), prefix: Int(field(f, 2)),
                              localName: nonEmpty(field(f, 3)))
            case "tool":
                let name = field(f, 1)
                if !name.isEmpty {
                    s.tools.append(Tool(name: name, path: dashIsNil(field(f, 2)), version: dashIsNil(field(f, 3))))
                }
            case "desk":
                if let name = DeskName(field(f, 1)), let count = Int(field(f, 2)), let attached = Int(field(f, 3)) {
                    s.desks.append(Desk(name: name, windows: [], windowCount: count, attached: attached))
                }
            case "window":
                if let index = Int(field(f, 2)) {
                    windows[field(f, 1), default: []].append(Window(index: index, name: field(f, 3)))
                }
            case "windowinfo":
                // desk, index, window id, 1 when the desk's own session shows it, tabs showing it.
                if let index = Int(field(f, 2)), isWindowId(field(f, 3)), let shows = flag(field(f, 4)),
                   let tabs = count(field(f, 5)) {
                    windowInfo[field(f, 1), default: [:]][index] = (field(f, 3), shows, tabs)
                }
            case "view":
                // desk, view name, the window it shows now, its tabs, and from 0.8.0 its label.
                if !field(f, 2).isEmpty, isWindowId(field(f, 3)), let tabs = count(field(f, 4)) {
                    let label = field(f, 5)
                    views[field(f, 1), default: []].append(
                        View(name: field(f, 2), windowId: field(f, 3), tabs: tabs,
                             label: TabLabel.isValid(label) ? label : nil))
                }
            case "def":
                if let definition = definition(f) { s.definitions.append(definition) }
            case "glance": s.glance = glance(f)
            case "heat": s.heat = heat(f)
            case "system":
                // `darwin`, or `linux` and the os-release ID. Any other kind is one this version doesn't know.
                switch field(f, 1) {
                case MachineSystem.darwin:
                    s.system = MachineSystem.darwin
                    s.systemID = nil
                case MachineSystem.linux:
                    s.system = MachineSystem.linux
                    s.systemID = isOSReleaseValue(field(f, 2)) ? field(f, 2) : nil
                default:
                    break
                }
            case "linger": s.linger = tri(field(f, 1), yes: "yes", no: "no")
            default:
                break   // a record type from a later version
            }
        }

        // A server's version is os-release's VERSION_ID, held to the characters that page allows. The `os` line may
        // come before or after the `system` line, so this waits until both are read. A Mac's version is read as before.
        if s.system == MachineSystem.linux, !isOSReleaseValue(s.osVersion) { s.osVersion = "" }

        // A window line may come before its desk's line, so windows are attached once all are read.
        s.desks = s.desks.map { desk in
            var desk = desk
            let info = windowInfo[desk.name.value] ?? [:]
            desk.windows = (windows[desk.name.value] ?? []).sorted { $0.index < $1.index }.map { window in
                var window = window
                if let found = info[window.index] {
                    window.id = found.id
                    window.deskShows = found.deskShows
                    window.tabs = found.tabs
                }
                return window
            }
            desk.views = views[desk.name.value] ?? []
            return desk
        }
        return s
    }

    // MARK: - Reading fields

    /// Field `i` of a record, or "" when the record is too short.
    private static func field(_ f: [String], _ i: Int) -> String { i < f.count ? f[i] : "" }

    private static func tri(_ value: String, yes: String, no: String) -> Tri {
        switch value {
        case yes: return .yes
        case no: return .no
        default: return .unknown
        }
    }

    /// An os-release `ID` or `VERSION_ID`: not empty, and "no spaces or other characters outside of 0–9, a–z, ".",
    /// "_" and "-"" (os-release(5), https://manpages.ubuntu.com/manpages/noble/en/man5/os-release.5.html, the
    /// design's source 12, re-read 26 December 2026).
    static func isOSReleaseValue(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { c in
            ("0"..."9").contains(c) || ("a"..."z").contains(c) || c == "." || c == "_" || c == "-"
        }
    }

    /// tmux's window id: `@` and one or more digits.
    static func isWindowId(_ value: String) -> Bool {
        value.count >= 2 && value.hasPrefix("@") && value.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// A count: digits only, so not below 0.
    private static func count(_ value: String) -> Int? {
        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(value)
    }

    private static func nonEmpty(_ value: String) -> String? { value.isEmpty ? nil : value }

    /// `-` and "" both mean the script found nothing.
    private static func dashIsNil(_ value: String) -> String? { value.isEmpty || value == "-" ? nil : value }

    private static func flag(_ value: String) -> Bool? {
        switch value {
        case "1": return true
        case "0": return false
        default: return nil
        }
    }

    /// `def`: name, reopen, keep, permanent, folder, startup command. A script older than 0.5.0 sends no
    /// permanent field; its line has the folder fourth, and a folder always starts with `/`, which tells
    /// the two apart. The startup command is the last field, and a line with no tab after the folder has
    /// none. nil when a flag isn't 0 or 1, or the line is too short.
    private static func definition(_ f: [String]) -> Definition? {
        guard let name = DeskName(field(f, 1)), let reopen = flag(field(f, 2)), let keep = flag(field(f, 3)),
              f.count >= 5 else { return nil }
        var permanent = false
        var folderAt = 4
        if !f[4].hasPrefix("/") {
            guard let given = flag(f[4]), f.count >= 6 else { return nil }
            permanent = given
            folderAt = 5
        }
        let command = f.count > folderAt + 1 ? f[(folderAt + 1)...].joined(separator: "\t") : ""
        return Definition(name: name, reopen: reopen, keep: keep, folder: f[folderAt], command: command,
                          permanent: permanent)
    }

    /// `power`: `key=value` fields. A key this version doesn't know is ignored; `-` or a non-number is nil.
    private static func power(_ f: [String]) -> Power {
        var p = Power()
        for item in f.dropFirst() {
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let value = Int(parts[1])
            switch parts[0] {
            case "sleep": p.sleepOnPower = value
            case "womp": p.wakeForNetwork = value
            case "autorestart": p.autoRestart = value
            case "disablesleep": p.disableSleep = value
            default: break
            }
        }
        return p
    }

    /// `glance`: `key=value` fields, like `power`. A key this version doesn't know is ignored.
    private static func glance(_ f: [String]) -> Glance {
        var g = Glance()
        for item in f.dropFirst() {
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let value = String(parts[1])
            switch parts[0] {
            case "load": g.load = decimal(value)
            case "cpus": g.cpus = whole(value)
            case "memsize": g.memsize = whole(value)
            case "pagesize": g.pagesize = whole(value)
            case "active": g.active = whole(value)
            case "wired": g.wired = whole(value)
            case "compressed": g.compressed = whole(value)
            case "diskfree": g.diskfree = whole(value)
            case "disksize": g.disksize = whole(value)
            default: break
            }
        }
        return g
    }

    /// `heat`: `key=value` fields, like `glance`. A key this version doesn't know is ignored.
    private static func heat(_ f: [String]) -> Heat {
        var h = Heat()
        for item in f.dropFirst() {
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == "pressure" else { continue }
            h.pressure = whole(String(parts[1]))
        }
        return h
    }

    /// The script's `mm_number` pattern, `^[0-9]+(\.[0-9]+)?$`: ASCII digits, and at most one dot with digits on
    /// both sides. It keeps out what Swift's own number parsing would also take, such as "nan", "inf", "1e3", hex
    /// and signs.
    static func isPlainNumber(_ value: String) -> Bool {
        let parts = value.utf8.split(separator: UInt8(ascii: "."), maxSplits: 1, omittingEmptySubsequences: false)
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        }
    }

    /// A plain whole number that fits in `Int`, or nil.
    private static func whole(_ value: String) -> Int? {
        isPlainNumber(value) ? Int(value) : nil
    }

    /// A plain number with or without a fraction, or nil. Digits too many for a `Double` would read as infinite,
    /// and are nil too.
    private static func decimal(_ value: String) -> Double? {
        guard isPlainNumber(value), let d = Double(value), d.isFinite else { return nil }
        return d
    }
}
