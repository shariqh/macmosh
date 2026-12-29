import Foundation

/// Everything one check of one workhorse found.
public struct CheckResult: Sendable, Equatable {
    /// With its addresses, versions and times updated from the report. Without a report, as it was given.
    public var workhorse: Workhorse
    public var state: WorkhorseState
    /// nil: no report was read (nobody answered, or the answer wasn't a readable report).
    public var status: HostStatus?
    public var probes: ProbeSet
    /// The address that gave the report or, when Locked, the one that refused the key.
    public var answeredAt: String?
    /// Whether this Mac can reach the workhorse's home address. nil: no home address is known.
    public var homeReachable: Bool?
    public var checkedAt: Date
    /// The script's version as the report's first line gave it, also when the rest could not be read; nil without a
    /// header. Given nil, it is `status?.scriptVersion` when that passes `HostStatus.isPlainVersion`.
    public var reportedScriptVersion: String?

    public init(workhorse: Workhorse, state: WorkhorseState, status: HostStatus?, probes: ProbeSet,
                answeredAt: String?, homeReachable: Bool?, checkedAt: Date, reportedScriptVersion: String? = nil) {
        self.workhorse = workhorse
        self.state = state
        self.status = status
        self.probes = probes
        self.answeredAt = answeredAt
        self.homeReachable = homeReachable
        self.checkedAt = checkedAt
        self.reportedScriptVersion = reportedScriptVersion
            ?? status.map(\.scriptVersion).flatMap { HostStatus.isPlainVersion($0) ? $0 : nil }
    }

    /// A Linux server: the report's kind, else the one saved (issue #225, design section 1).
    public var isLinux: Bool { MachineSystem.isLinux(status?.system ?? workhorse.system) }
}

/// Checks workhorses: the ssh status call at each address, then the state worked out from the answers.
public struct StatusChecker: Sendable {
    /// Every ssh call gets this long. ssh's own connect limit is 5 seconds (`SSHInvocation`).
    static let sshTimeLimit: Duration = .seconds(15)

    private let runner: CommandRunner
    private let paths: Paths
    private let hints: HintsProvider
    private let now: @Sendable () -> Date
    /// What the app looks at on this Mac before This Mac's script runs (#136).
    private let look: LocalLook

    public init(runner: CommandRunner, paths: Paths, hints: HintsProvider,
                now: @escaping @Sendable () -> Date = Date.init, look: LocalLook = .standard) {
        self.runner = runner
        self.paths = paths
        self.hints = hints
        self.now = now
        self.look = look
    }

    /// Which address a call went to, for telling the report's source apart.
    private enum Slot { case main, home, local }

    /// The key first: when the key can't be used, no ssh call is made at all (ssh would only warn,
    /// then quietly try the user's own keys). Then the main address, the home address and the local
    /// name, in that order. The check stops at the first address where ssh got through to the
    /// workhorse's shell (`.ok` or `.remoteFailed`), and goes on after any other outcome.
    public func check(_ w: Workhorse) async -> CheckResult {
        let checkedAt = now()
        if w.isThisMac { return await checkThisMac(w, at: checkedAt) }
        guard KeyManager(paths: paths, runner: runner).identityState(for: w) == .usable else {
            return CheckResult(workhorse: w, state: .notSetUp(.identityUnusable), status: nil, probes: ProbeSet(),
                               answeredAt: nil, homeReachable: nil, checkedAt: checkedAt)
        }

        var probes = ProbeSet()
        var stoppedAt: (slot: Slot, address: String)?
        var tried: [String] = []
        for (slot, address) in addresses(of: w) {
            if tried.contains(address) { continue }          // the same address twice is one question
            tried.append(address)
            let outcome = await probe(w, address: address, remote: SSHInvocation.hostCommand(["status"]))
            switch slot {
            case .main: probes.main = outcome
            case .home: probes.home = outcome
            case .local: probes.local = outcome
            }
            if Self.gotThrough(outcome) {
                stoppedAt = (slot, address)
                break
            }
        }

        // A report is read only from an `.ok` answer; the parse result goes on whether or not it worked.
        var okText: String?
        if let stop = stoppedAt, let outcome = outcome(of: probes, slot: stop.slot), case .ok(let text) = outcome {
            okText = text
        }
        var parsed: Result<HostStatus, HostStatusError>?
        if let text = okText {
            parsed = Result { try HostStatus.parse(text) }.mapError { $0 as? HostStatusError ?? .noHeader }
        }
        var report: HostStatus?
        if case .success(let s)? = parsed { report = s }
        // The version on the first line is kept whether or not the rest could be read.
        let reportedScriptVersion = okText.flatMap(HostStatus.headerVersion)

        // The hints only matter when nothing gave a report (the reason for "Can't reach it", and
        // whether a refusal at a Tailscale address can be the locked screen), so they are asked only then.
        let found = parsed == nil
            ? await hints.hints(for: w)
            : Hints(tailscaleRunning: nil, peerOnline: nil, hasNetwork: true, otherVPN: false, atHome: nil)

        var updated = w
        if let report {
            Self.copy(report, into: &updated, at: checkedAt)
        }
        let state = StateResolver.resolve(workhorse: w, probes: probes, status: parsed, hints: found,
                                          identityUsable: true)
        let answeredAt = stoppedAt?.address ?? (state == .locked ? refusedAddress(probes, w) : nil)
        let homeReachable = await homeReachable(updated, probes: probes, hasReport: report != nil, stoppedAt: stoppedAt)
        return CheckResult(workhorse: updated, state: state, status: report, probes: probes,
                           answeredAt: answeredAt, homeReachable: homeReachable, checkedAt: checkedAt,
                           reportedScriptVersion: reportedScriptVersion)
    }

    /// All the workhorses at the same time. The results come back in the order given.
    public func checkAll(_ list: [Workhorse]) async -> [CheckResult] {
        await withTaskGroup(of: (Int, CheckResult).self) { group in
            for (i, w) in list.enumerated() {
                group.addTask { (i, await self.check(w)) }
            }
            var results: [(Int, CheckResult)] = []
            for await pair in group { results.append(pair) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// This Mac (#136): one run of the script's `status` on this Mac, before any key check, with no address, no
    /// probe and no hints. The record is given back as it was: what the report says about this Mac's network and
    /// system is not saved, since This Mac is never saved.
    private func checkThisMac(_ w: Workhorse, at checkedAt: Date) async -> CheckResult {
        var outcome: ProbeOutcome?
        // Both looks run on a thread of their own, not one of Swift's shared threads: the real `tmuxPath` searches every
        // `PATH` folder and more (`awaitOnOwnThread`).
        let look = self.look, paths = self.paths
        // nil when the script went in the meantime, or there is no `hostHome`: the script is missing then too.
        if await awaitOnOwnThread({ look.scriptExists(paths) }),
           let result = await LocalInvocation.run(paths, ["status"], runner: runner,
                                                  timeout: LocalInvocation.statusTimeLimit) {
            outcome = LocalProbe.classify(result)
        }
        // The app's look for tmux matters only while there is no script (design part 5), so it is taken only then.
        let tmuxFound = outcome == nil ? await awaitOnOwnThread({ look.tmuxPath(paths) != nil }) : true

        var okText: String?
        if case .ok(let text)? = outcome { okText = text }
        let parsed = okText.map { text in
            Result { try HostStatus.parse(text) }.mapError { $0 as? HostStatusError ?? .noHeader }
        }
        var report: HostStatus?
        if case .success(let s)? = parsed { report = s }
        let state = LocalStateResolver.resolve(scriptExists: outcome != nil, tmuxFound: tmuxFound,
                                               outcome: outcome, report: parsed)
        return CheckResult(workhorse: w, state: state, status: report, probes: ProbeSet(), answeredAt: nil,
                           homeReachable: nil, checkedAt: checkedAt,
                           reportedScriptVersion: okText.flatMap(HostStatus.headerVersion))
    }

    // MARK: - Pieces

    /// The addresses in the order they are tried. Empty ones are left out.
    private func addresses(of w: Workhorse) -> [(Slot, String)] {
        var list: [(Slot, String)] = [(.main, w.mainAddress)]
        if let home = w.homeAddress, !home.isEmpty { list.append((.home, home)) }
        if let local = w.localName, !local.isEmpty { list.append((.local, local)) }
        return list
    }

    /// One ssh call, read into an outcome.
    private func probe(_ w: Workhorse, address: String, remote: [String]) async -> ProbeOutcome {
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false, remote: remote)
        let result = await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil,
                                      timeout: Self.sshTimeLimit)
        return SSHProbe.classify(result)
    }

    /// ssh signed in and the remote command ran, well or badly.
    private static func gotThrough(_ outcome: ProbeOutcome) -> Bool {
        switch outcome {
        case .ok, .remoteFailed: return true
        default: return false
        }
    }

    private func outcome(of probes: ProbeSet, slot: Slot) -> ProbeOutcome? {
        switch slot {
        case .main: return probes.main
        case .home: return probes.home
        case .local: return probes.local
        }
    }

    /// For Locked: the address that turned the key down. One that offers no key sign-in at all comes first.
    private func refusedAddress(_ probes: ProbeSet, _ w: Workhorse) -> String? {
        let named: [(ProbeOutcome?, String?)] = [(probes.main, w.mainAddress), (probes.home, w.homeAddress),
                                                 (probes.local, w.localName)]
        var firstRefusal: String?
        for case (.authDenied(let methods)?, let address?) in named {
            if !methods.contains("publickey") { return address }
            if firstRefusal == nil { firstRefusal = address }
        }
        return firstRefusal
    }

    /// The home-address light. When the report came from the home address or the local name it is
    /// yes. When it came from the main address, one more ssh call to the home address (the remote
    /// command `true`) tests it. With no readable report, the home address's own probe is read, if
    /// it was tried: a workhorse that answers there, even to turn the key down, is reachable.
    private func homeReachable(_ w: Workhorse, probes: ProbeSet, hasReport: Bool,
                               stoppedAt: (slot: Slot, address: String)?) async -> Bool? {
        guard let home = w.homeAddress, !home.isEmpty else { return nil }
        guard hasReport, let stop = stoppedAt else {
            guard let outcome = probes.home else { return nil }
            switch outcome {
            case .ok, .remoteFailed, .authDenied: return true
            default: return false
            }
        }
        if stop.slot != .main || stop.address == home { return true }
        if case .ok = await probe(w, address: home, remote: ["true"]) { return true }
        return false
    }

    /// What a report teaches about the workhorse. Something the report doesn't say keeps its saved value.
    private static func copy(_ report: HostStatus, into w: inout Workhorse, at time: Date) {
        if let v = report.home.address, !v.isEmpty { w.homeAddress = v }
        if let v = report.home.prefix { w.homePrefix = v }
        if let v = report.home.localName, !v.isEmpty { w.localName = v }
        if !report.osVersion.isEmpty { w.osVersion = report.osVersion }
        if !report.arch.isEmpty { w.arch = report.arch }
        // A report from a script older than the record says nothing, so the kind learned at pairing stays.
        if let v = report.system { w.system = v }
        w.lastSeen = time
        w.lastKeyAccepted = time
    }
}

extension Workhorse {
    /// Whether the unlock over ssh can work (macOS 26 or later on Apple silicon), by the saved
    /// version, chip and kind. A workhorse not checked yet counts as able; a Linux server never can.
    public var canUnlockOverSSH: Bool {
        OSSupport.canUnlockOverSSH(osVersion: osVersion, arch: arch, system: system)
    }
}

extension WorkhorseStore {
    /// Saves what a check learned: the eight fields a report fills, and nothing else, through
    /// `update(id:)` so a change another process made in between survives. Nothing is saved when
    /// the check produced no report. A workhorse removed during the check is not brought back. When the Key
    /// file changed during the check, the date a key worked is not saved: it belongs to the old key (issue 289).
    public func absorb(_ result: CheckResult) throws {
        guard result.status != nil else { return }
        let learned = result.workhorse
        do {
            try update(id: learned.id) { saved in
                saved.homeAddress = learned.homeAddress
                saved.homePrefix = learned.homePrefix
                saved.localName = learned.localName
                saved.osVersion = learned.osVersion
                saved.arch = learned.arch
                saved.system = learned.system
                saved.lastSeen = learned.lastSeen
                if (saved.identityFile ?? "") == (learned.identityFile ?? "") {
                    saved.lastKeyAccepted = learned.lastKeyAccepted
                }
            }
        } catch StoreError.notFound {
            return
        }
    }
}
