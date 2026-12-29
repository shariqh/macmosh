import Foundation

/// The words and the JSON `macmosh status`, `list` and `desks` print. The wording is the design's
/// (5.1, 5.2, 7.4). "Now" and the time zone are parameters, so a test fixes them.
public enum StatusFormat {
    public static let noWorkhorses = "No remote Macs yet. Run: macmosh pair <user@address>"

    // MARK: States

    /// A name for programs: stable, lower case, one per state.
    public static func stateName(_ s: WorkhorseState) -> String {
        switch s {
        case .ready(let signIns): return signIns ? "ready" : "ready-signins-off"
        case .waitingForLogin: return "waiting-for-login"
        case .locked: return "locked"
        case .cantVerify: return "cant-verify"
        case .cantReach: return "cant-reach"
        case .notSetUp: return "not-set-up"
        }
    }

    /// The finer reason, for programs: the unreachable reason or the setup problem. nil for the rest.
    static func reasonName(_ s: WorkhorseState) -> String? {
        switch s {
        case .cantReach(let reason): return reason.rawValue
        case .notSetUp(let problem): return problem.rawValue
        default: return nil
        }
    }

    /// What the state is called to a person. The window's state pill takes it too (`StatePill`).
    static func title(_ s: WorkhorseState) -> String {
        switch s {
        case .ready(let signIns): return signIns ? "Ready" : "Ready, sign-ins off"
        case .waitingForLogin: return "Waiting for login"
        case .locked: return "Locked after a restart"
        case .cantVerify: return "Can't verify it"
        case .cantReach: return "Can't reach it"
        case .notSetUp(let problem):
            switch problem {
            case .notPaired: return "Not paired"
            case .identityUnusable: return "Your ssh key is locked"
            case .hostScriptMissing, .hostScriptOutdated: return "Needs setting up"
            case .unreadableReport: return "Couldn't read its status"
            case .deskServerDown: return "Desk server is off"
            case .tmuxMissing: return "Needs tmux"
            case .newerScript: return "Needs a newer MacMosh"
            }
        }
    }

    /// "MacBook Pro · Ready"
    public static func headline(_ r: CheckResult) -> String {
        "\(r.workhorse.name) · \(title(r.state))"
    }

    /// "Attic · Tailscale is off on this Mac.": what is said about a remote Mac, after its name, in the headline's form.
    public static func named(_ name: String, _ words: String) -> String {
        "\(name) · \(words)"
    }

    /// The plain-words line under a state that needs one. `now` and `timeZone` shape the time in
    /// "Last seen 14:02": a short time today, "yesterday 14:02", or the date when older. A workhorse
    /// that was never seen leaves that sentence out.
    public static func hint(_ r: CheckResult, now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let w = r.workhorse
        let fix = "macmosh prepare \(w.id) --fix"
        switch r.state {
        case .ready(let signIns):
            return signIns ? nil : "Tools that keep logins in the keychain look signed out here."
        case .waitingForLogin:
            // The report says whose the screen is (script 0.14.4, issue #294); an older script never says another's.
            return r.status?.consoleIsAnotherAccount == true
                ? "It is on and unlocked, but another account is logged in."
                : "It is on and unlocked, but nobody has logged in."
        case .locked:
            let base = "The disk is locked until someone types the Mac's password."
            return w.canUnlockOverSSH ? base : base + " Unlock it at the Mac."
        case .cantVerify:
            return "Something answers at its address with a different key. Stop. Don't type a password. Check or unlock at the Mac."
        case .cantReach(let reason):
            let seen = w.lastSeen.map { "Last seen \(shortTime($0, now: now, timeZone: timeZone)). " } ?? ""
            switch reason {
            case .tailscaleOff: return seen + "Tailscale is off on this Mac."
            case .noNetwork: return seen + "This Mac has no network."
            case .otherVPN: return seen + "Another VPN is running on this Mac."
            case .awayAndOffline:
                return seen + "Tailscale says it is offline and you are away from home. It may have restarted: its home address is out of reach from here."
            case .nothingAnswers:
                return seen + "Nothing answers at either address: it is off, asleep or disconnected. If it just restarted, its home address may have changed."
            }
        case .notSetUp(let problem):
            // These hints are about the ssh key, pairing and `macmosh prepare`, which are for a remote Mac only (#136).
            if w.isThisMac { return nil }
            switch problem {
            case .notPaired: return "Run: macmosh pair \(w.id)"
            case .identityUnusable: return "MacMosh can't use \(identityPath(w))."
            case .hostScriptMissing, .hostScriptOutdated, .deskServerDown: return "Run: \(fix)"
            case .unreadableReport:
                return "It answered, but its status report was incomplete. MacMosh will try again. If this stays, run: \(fix)"
            case .tmuxMissing, .newerScript: return nil
            }
        }
    }

    /// The key file, as a person would write it: `~` for the home folder.
    private static func identityPath(_ w: Workhorse) -> String {
        if let file = w.identityFile, !file.isEmpty { return file }
        return "~/.ssh/macmosh_ed25519"
    }

    /// 14:02 today, "yesterday 14:02", or the date ("3 Jan", with the year when it isn't this one).
    static func shortTime(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = timeZone
            f.dateFormat = pattern
            return f.string(from: date)
        }
        if calendar.isDate(date, inSameDayAs: now) || date > now { return format("HH:mm") }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) {
            return "yesterday " + format("HH:mm")
        }
        return calendar.component(.year, from: date) == calendar.component(.year, from: now)
            ? format("d MMM") : format("d MMM yyyy")
    }

    // MARK: The summary line

    /// "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%". The lid-closed part is
    /// there for a laptop only: on when the report's value is 1, off when it is 0 or not listed (the
    /// workhorse lists the setting only once it was first turned on).
    public static func summaryLine(_ s: HostStatus) -> String {
        summaryFacts(s).joined(separator: " · ")
    }

    /// The facts `summaryLine` joins, one each, in its order: what the menu draws one per line (issue #124).
    /// A Linux server has one: its system and version, such as "Ubuntu 24.04", or the system alone with no version
    /// (issue #225). Sign-ins, power, the lid and the battery are a Mac's.
    public static func summaryFacts(_ s: HostStatus) -> [String] {
        if MachineSystem.isLinux(s.system) {
            let name = systemName(s.systemID)
            return [s.osVersion.isEmpty ? name : "\(name) \(s.osVersion)"]
        }
        var parts: [String] = [s.signIns == .yes ? "Sign-ins working" : "Sign-ins off"]
        parts.append(s.power.sleepOnPower == 0 ? "Awake on power" : "Sleeps on power")
        if s.isLaptop { parts.append(s.power.disableSleep == 1 ? "Lid-closed mode on" : "Lid-closed mode off") }
        if s.battery.present {
            let source = s.battery.onAC == false ? "On battery" : "On power"
            parts.append(s.battery.percent.map { "\(source), \($0)%" } ?? source)
        } else {
            parts.append("On power")
        }
        return parts
    }

    /// A Linux server's system as a person reads it, from its os-release ID: `ubuntu` by its name, any other accepted
    /// ID as it is, and "Linux" without one (os-release(5): "If not set, a default of "ID=linux" may be used",
    /// https://manpages.ubuntu.com/manpages/noble/en/man5/os-release.5.html, the design's source 12, re-read 26
    /// December 2026). The design (section 3) fixes these words.
    static func systemName(_ id: String?) -> String {
        switch id {
        case nil: return "Linux"
        case "ubuntu"?: return "Ubuntu"
        case let other?: return other
        }
    }

    // MARK: Heat (issue #91)

    /// The macOS thermal pressure levels in the SDK header libkern/OSThermalNotification.h, in order: Nominal 0,
    /// Moderate 1, Heavy 2, Trapping 3, Sleeping 4. The header sets no "hot" threshold.
    static let heatPressures = 0...4

    /// The level of the report's raw thermal pressure, the same on every remote Mac, laptop or not; nil with no value.
    /// Anything outside 0 to 4 is `.unknown`: the header's other numbering (0 to 50 in steps of 10) or a value it does
    /// not name, which is not guessed at. The raw value stays in `HostStatus.Heat`.
    public static func heatLevel(_ pressure: Int?) -> HeatLevel? {
        guard let pressure else { return nil }
        guard heatPressures.contains(pressure) else { return .unknown }
        return [HeatLevel.nominal, .moderate, .heavy, .trapping, .sleeping][pressure]
    }

    /// The heat cell: the level's thermometer in its colour and the label "Heat", with no number. VoiceOver reads the
    /// level's name, "Heat, nominal". No heat record, or no value: no cell.
    private static func heatCell(_ heat: HostStatus.Heat?) -> GlanceCell? {
        guard let level = heatLevel(heat?.pressure) else { return nil }
        return GlanceCell(part: .heat, symbol: level.symbol, number: nil, label: "Heat", mark: level.mark,
                          spoken: level.rawValue)
    }

    // MARK: The glance (issue #135)

    /// 1 GB here is 1,073,741,824 bytes, the unit df(1) calls "1 Gibibyte" for `-g`, for memory and disk alike.
    private static let bytesPerGB = 1_073_741_824
    private static let kibPerGB = 1_048_576

    /// The glance panel's cells, load, memory and free disk from the report's `glance` record, then heat from its
    /// `heat` record (issue #91), in that order. A part with a missing number, or numbers that cannot be right, is left
    /// out and the others stay. Heat joins only beside load, memory or free disk: alone, a grey thermometer would state
    /// the normal case, so with none of them there are no cells. None of them is one of `summaryFacts`, so the
    /// summary's words and the menu's summary ids stay as they are. Load, memory and disk pictures are the faintest
    /// grey, whatever the numbers; only heat's changes colour. A Linux server has no cells: its script sends neither
    /// record, and the numbers would come from macOS tools (issue #225).
    public static func glanceCells(_ s: HostStatus) -> [GlanceCell] {
        guard !MachineSystem.isLinux(s.system), let g = s.glance else { return [] }
        let parts = [loadCell(g), memoryCell(g), diskCell(g)].compactMap { $0 }
        guard !parts.isEmpty else { return [] }
        return parts + [heatCell(s.heat)].compactMap { $0 }
    }

    /// A load of this or more is left out, so a forged report cannot make the cell hundreds of characters wide.
    static let loadCeiling = 10_000.0

    /// The 1-minute load average with one decimal place, "2.3". It is a load, not a percentage; VoiceOver names the
    /// cores it is shared by when the report gives them, "2.3 on 10 cores".
    private static func loadCell(_ g: HostStatus.Glance) -> GlanceCell? {
        guard let load = g.load, load < loadCeiling else { return nil }
        let number = String(format: "%.1f", load)
        var spoken = number
        if let cpus = g.cpus, cpus > 0 { spoken += cpus == 1 ? " on 1 core" : " on \(cpus) cores" }
        return GlanceCell(part: .load, symbol: "cpu", number: number, label: "Load", mark: .ink3, spoken: spoken)
    }

    /// "11/16 GB", read "11 of 16 GB used". Used is (active + wired + compressed) × page size: our choice of formula;
    /// whether it matches Activity Monitor is unverified. Used and total are rounded to the nearest whole GB. Left out
    /// when a sum overflows, when the memory or the page size is 0, or when used is more than there is.
    private static func memoryCell(_ g: HostStatus.Glance) -> GlanceCell? {
        guard let memsize = g.memsize, let pagesize = g.pagesize, let active = g.active, let wired = g.wired,
              let compressed = g.compressed, memsize > 0, pagesize > 0 else { return nil }
        let (pages1, o1) = active.addingReportingOverflow(wired)
        let (pages, o2) = pages1.addingReportingOverflow(compressed)
        let (used, o3) = pages.multipliedReportingOverflow(by: pagesize)
        guard !o1, !o2, !o3, used <= memsize else { return nil }
        let (u, total) = (nearestGB(used), nearestGB(memsize))
        return GlanceCell(part: .memory, symbol: "memorychip", number: "\(u)/\(total) GB", label: "Memory",
                          mark: .ink3, spoken: "\(u) of \(total) GB used")
    }

    /// Free space rounded down, so it never shows more than there is: "210 GB", or "<1 GB", read "under 1 GB". Left
    /// out when the size is 0 or free is more than the size.
    private static func diskCell(_ g: HostStatus.Glance) -> GlanceCell? {
        guard let free = g.diskfree, let size = g.disksize, size > 0, free <= size else { return nil }
        let gb = free / kibPerGB
        return GlanceCell(part: .disk, symbol: "internaldrive", number: gb == 0 ? "<1 GB" : "\(gb) GB", label: "Free",
                          mark: .ink3, spoken: gb == 0 ? "under 1 GB" : "\(gb) GB")
    }

    /// Bytes to whole GB, half a GB and more rounding up. Not `(bytes + half) / bytesPerGB`, which could overflow.
    private static func nearestGB(_ bytes: Int) -> Int {
        bytes / bytesPerGB + (bytes % bytesPerGB >= bytesPerGB / 2 ? 1 : 0)
    }

    // MARK: Desks

    /// One line per desk, names lined up: "website  2 windows  1 tab attached".
    public static func deskLines(_ s: HostStatus) -> [String] {
        let width = s.desks.map(\.name.value.count).max() ?? 0
        return s.desks.map { desk in
            let name = desk.name.value.padding(toLength: width, withPad: " ", startingAt: 0)
            let windows = desk.windowCount == 1 ? "1 window" : "\(desk.windowCount) windows"
            let tabs = desk.attached == 1 ? "1 tab attached" : "\(desk.attached) tabs attached"
            return "\(name)  \(windows)  \(tabs)"
        }
    }

    /// For `macmosh desks --json`: `[{"attached":1,"name":"website","windows":2}]`.
    public static func desksJSON(_ s: HostStatus) throws -> String {
        try encode(s.desks.map(DeskRow.init))
    }

    // MARK: Text

    /// For a person: a headline per workhorse, the hint under it, and for a workhorse that is Ready
    /// its desks and the summary line. A blank line between workhorses.
    public static func text(_ results: [CheckResult], now: Date = Date(), timeZone: TimeZone = .current) -> String {
        if results.isEmpty { return noWorkhorses + "\n" }
        let blocks = results.map { r -> String in
            var lines = [headline(r)]
            if let hint = hint(r, now: now, timeZone: timeZone) { lines.append("  " + hint) }
            if case .ready = r.state, let status = r.status {
                let desks = deskLines(status)
                lines += desks.isEmpty ? ["  No desks yet."] : desks.map { "  " + $0 }
                lines.append("  " + summaryLine(status))
            }
            return lines.joined(separator: "\n") + "\n"
        }
        return blocks.joined(separator: "\n")
    }

    /// For `macmosh list`: what is saved, without a check.
    public static func listText(_ list: [Workhorse]) -> String {
        if list.isEmpty { return noWorkhorses + "\n" }
        return list.map { w in
            // This Mac has no address and is never paired, so its line is its name and id only.
            if w.isThisMac { return "\(w.name) (\(w.id))\n" }
            return "\(w.name) (\(w.id)) · \(w.user)@\(w.mainAddress) · \(w.paired ? "paired" : "not paired")\n"
        }.joined()
    }

    // MARK: JSON

    private struct DeskRow: Encodable {
        var name: String
        var windows: Int
        var attached: Int
        init(_ desk: HostStatus.Desk) {
            name = desk.name.value
            windows = desk.windowCount
            attached = desk.attached
        }
    }

    /// Every key is always there; a value that doesn't apply is `null`, not missing.
    private struct StatusRow: Encodable {
        var id: String
        var name: String
        var state: String
        var reason: String?
        var hint: String?
        var desks: [DeskRow]
        var homeReachable: Bool?
        var checkedAt: Date

        enum CodingKeys: String, CodingKey { case id, name, state, reason, hint, desks, homeReachable, checkedAt }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encode(state, forKey: .state)
            try c.encode(reason, forKey: .reason)
            try c.encode(hint, forKey: .hint)
            try c.encode(desks, forKey: .desks)
            try c.encode(homeReachable, forKey: .homeReachable)
            try c.encode(checkedAt, forKey: .checkedAt)
        }
    }

    private struct ListRow: Encodable {
        var id: String
        var name: String
        var user: String
        var mainAddress: String
        var homeAddress: String?
        var localName: String?
        var paired: Bool
        var mode: String
        var lastSeen: Date?

        enum CodingKeys: String, CodingKey {
            case id, name, user, mainAddress, homeAddress, localName, paired, mode, lastSeen
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encode(user, forKey: .user)
            try c.encode(mainAddress, forKey: .mainAddress)
            try c.encode(homeAddress, forKey: .homeAddress)
            try c.encode(localName, forKey: .localName)
            try c.encode(paired, forKey: .paired)
            try c.encode(mode, forKey: .mode)
            try c.encode(lastSeen, forKey: .lastSeen)
        }
    }

    /// For programs: an array with one object per workhorse, keys `id`, `name`, `state`, `reason`,
    /// `hint`, `desks` (each with `name`, `windows`, `attached`), `homeReachable` and `checkedAt`
    /// (ISO 8601, UTC). Keys are sorted, nothing is pretty-printed.
    public static func json(_ results: [CheckResult], now: Date = Date(), timeZone: TimeZone = .current) throws -> String {
        let rows = results.map { r in
            StatusRow(id: r.workhorse.id, name: r.workhorse.name, state: stateName(r.state),
                      reason: reasonName(r.state), hint: hint(r, now: now, timeZone: timeZone),
                      desks: (r.status?.desks ?? []).map(DeskRow.init), homeReachable: r.homeReachable,
                      checkedAt: r.checkedAt)
        }
        return try encode(rows)
    }

    /// For `macmosh list --json`.
    public static func listJSON(_ list: [Workhorse]) throws -> String {
        try encode(list.map { w in
            ListRow(id: w.id, name: w.name, user: w.user, mainAddress: w.mainAddress, homeAddress: w.homeAddress,
                    localName: w.localName, paired: w.paired, mode: w.mode.rawValue, lastSeen: w.lastSeen)
        })
    }

    private static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: Messages

    /// What to tell a person when the saved list can't be read or changed.
    public static func storeMessage(_ error: Error) -> String {
        switch error {
        case StoreError.unreadable(let why): return "Can't read MacMosh's saved settings: \(why)"
        case StoreError.newerVersion(let v): return "MacMosh's saved settings are from a newer version (\(v)). Update MacMosh."
        case StoreError.ambiguous(let x): return "More than one remote Mac is called \"\(x)\". Use its id: macmosh list"
        case StoreError.notFound(let x): return "No remote Mac called \"\(x)\". Run: macmosh list"
        case ThisMacError.reservedName: return ThisMac.reservedNameRefusal
        case ThisMacError.notOnThisMac: return ThisMac.refusal
        default: return "\(error)"
        }
    }
}
