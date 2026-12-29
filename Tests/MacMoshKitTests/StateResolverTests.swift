import Foundation
import Testing
@testable import MacMoshKit

/// A refusal that still offers keys, as a workhorse that is up and logged in answers.
private let keysOffered = ["publickey", "password", "keyboard-interactive"]

/// The time a key last worked. Only whether it is set matters to the resolver.
private let someTimeAgo = Date(timeIntervalSince1970: 1_800_000_000)

private func resolve(_ probes: ProbeSet,
                     status: Result<HostStatus, HostStatusError>? = nil,
                     workhorse: Workhorse = .sample(),
                     hints: Hints = .allFine,
                     identityUsable: Bool = true) -> WorkhorseState {
    StateResolver.resolve(workhorse: workhorse, probes: probes, status: status,
                          hints: hints, identityUsable: identityUsable)
}

/// Nothing answered at either address.
private let silence = ProbeSet(main: .timedOut, home: .timedOut, local: nil)

/// The key turned down at a main address on the home network, keys still offered.
private let refusedAtHome = ProbeSet(main: .authDenied(methods: keysOffered), home: nil, local: nil)

/// No Tailscale on this Mac, so the main address is not a Tailscale device.
private let noTailscale = Hints(tailscaleRunning: nil, peerOnline: nil, hasNetwork: true, otherVPN: false, atHome: true)

@Suite struct StateResolverTests {
    // MARK: the plan's named tests

    @Test func anyChangedKeyMeansCantVerify() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: .hostKeyChanged, local: nil)
        #expect(StateResolver.resolve(workhorse: .sample(), probes: probes, status: .success(.sampleReady),
                                      hints: .allFine, identityUsable: true) == .cantVerify)
    }

    @Test func passwordOnlyAtTheHomeAddressMeansLocked() {
        let probes = ProbeSet(main: .timedOut, home: .authDenied(methods: ["password", "keyboard-interactive"]), local: nil)
        #expect(StateResolver.resolve(workhorse: .sample(), probes: probes, status: nil,
                                      hints: .allFine, identityUsable: true) == .locked)
    }

    @Test func aMissingKeyIsNeverShownAsLocked() {
        let probes = ProbeSet(main: .timedOut, home: .authDenied(methods: ["password"]), local: nil)
        #expect(StateResolver.resolve(workhorse: .sample(), probes: probes, status: nil,
                                      hints: .allFine, identityUsable: false) == .notSetUp(.identityUnusable))
    }

    // MARK: rule 1: a different or unknown host key at any address

    @Test func anUnknownKeyMeansCantVerify() {
        let probes = ProbeSet(main: .hostKeyUnknown, home: nil, local: nil)
        #expect(resolve(probes, status: .success(.sampleReady)) == .cantVerify)
    }

    @Test func aChangedKeyAtTheLocalNameMeansCantVerify() {
        let probes = ProbeSet(main: .timedOut, home: .timedOut, local: .hostKeyChanged)
        #expect(resolve(probes) == .cantVerify)
    }

    @Test func aChangedKeyWinsOverAnUnusableKey() {
        let probes = ProbeSet(main: .identityUnusable(detail: "no such identity"), home: .hostKeyChanged, local: nil)
        #expect(resolve(probes, identityUsable: false) == .cantVerify)
    }

    @Test func aChangedKeyWinsOverAPasswordOnlyAnswer() {
        let probes = ProbeSet(main: .authDenied(methods: ["password"]), home: .hostKeyChanged, local: nil)
        #expect(resolve(probes, workhorse: .sample(lastKeyAccepted: someTimeAgo)) == .cantVerify)
    }

    // MARK: rule 2: the key on this Mac can't be used

    @Test func anUnusableKeySeenBySSHIsNotSetUp() {
        let probes = ProbeSet(main: .identityUnusable(detail: "bad permissions"), home: nil, local: nil)
        #expect(resolve(probes) == .notSetUp(.identityUnusable))
    }

    @Test func anUnusableKeyIsNotLockedEvenIfItWorkedBefore() {
        let probes = ProbeSet(main: .timedOut, home: .authDenied(methods: keysOffered), local: nil)
        let workhorse = Workhorse.sample(lastKeyAccepted: someTimeAgo)
        #expect(resolve(probes, workhorse: workhorse, identityUsable: false) == .notSetUp(.identityUnusable))
    }

    @Test func anUnusableKeyWinsOverAReport() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(.sampleReady), identityUsable: false) == .notSetUp(.identityUnusable))
    }

    // MARK: rule 3: the script isn't there

    @Test func scriptMissing() {
        let notFound = ProbeSet(main: .remoteFailed(exitCode: 127, stderr: "command not found"), home: nil, local: nil)
        let notRunnable = ProbeSet(main: .remoteFailed(exitCode: 126, stderr: "permission denied"), home: nil, local: nil)
        #expect(resolve(notFound) == .notSetUp(.hostScriptMissing))
        #expect(resolve(notRunnable) == .notSetUp(.hostScriptMissing))
    }

    @Test func scriptMissingAtTheHomeAddress() {
        let probes = ProbeSet(main: .timedOut, home: .remoteFailed(exitCode: 127, stderr: ""), local: nil)
        #expect(resolve(probes) == .notSetUp(.hostScriptMissing))
    }

    // MARK: rule 4: the script speaks another protocol

    @Test func scriptOutdated() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .failure(.unsupportedProtocol(2))) == .notSetUp(.hostScriptOutdated))
    }

    // MARK: rule 4a: a report that can't be read

    @Test func aCutOffReportIsNeverReady() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .failure(.truncated)) == .notSetUp(.unreadableReport))
    }

    @Test func noHeaderIsAnUnreadableReport() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .failure(.noHeader)) == .notSetUp(.unreadableReport))
    }

    @Test func anOddExitCodeIsAnUnreadableReport() {
        let probes = ProbeSet(main: .remoteFailed(exitCode: 1, stderr: ""), home: nil, local: nil)
        #expect(resolve(probes) == .notSetUp(.unreadableReport))
    }

    @Test func anAnswerWithoutAReportIsUnreadable() {
        // ssh got through, and the caller has no report to show for it: never guess a state.
        let probes = ProbeSet(main: .ok(stdout: "macmosh-host\t1\t0.1.0\n"), home: nil, local: nil)
        #expect(resolve(probes, status: nil) == .notSetUp(.unreadableReport))
    }

    // MARK: rules 5 to 7: a report

    @Test func nobodyAtTheConsoleIsWaitingForLogin() {
        var report = HostStatus.sampleReady
        report.consoleUser = nil
        report.serverUp = false
        let probes = ProbeSet(main: .timedOut, home: .ok(stdout: ""), local: nil)
        #expect(resolve(probes, status: .success(report)) == .waitingForLogin)
    }

    @Test func anotherAccountAtTheConsoleWithTheServerDownIsWaitingForLogin() {
        var report = HostStatus.sampleReady
        report.consoleUser = "alex"
        report.consoleIsAnotherAccount = true
        report.serverUp = false
        report.signIns = .unknown
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(report)) == .waitingForLogin)
    }

    @Test func anotherAccountAtTheConsoleWithTheServerUpIsReady() {
        // The desk server runs, so this account may be logged in behind the other one (unverified).
        var report = HostStatus.sampleReady
        report.consoleUser = "alex"
        report.consoleIsAnotherAccount = true
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(report)) == .ready(signIns: true))
    }

    @Test func serverDownWhileLoggedIn() {
        var report = HostStatus.sampleReady
        report.serverUp = false
        report.signIns = .unknown
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(report)) == .notSetUp(.deskServerDown))
    }

    @Test func aFullReportIsReady() {
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(.sampleReady)) == .ready(signIns: true))
    }

    @Test func keychainOffIsReadyWithSignInsOff() {
        var report = HostStatus.sampleReady
        report.signIns = .no
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(report)) == .ready(signIns: false))
    }

    @Test func anUnknownSignInCheckIsNotShownAsWorking() {
        var report = HostStatus.sampleReady
        report.signIns = .unknown
        let probes = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)
        #expect(resolve(probes, status: .success(report)) == .ready(signIns: false))
    }

    // MARK: rule 8: no keys offered at any address

    @Test func passwordOnlyAtAHomeNetworkMainAddressIsLocked() {
        let probes = ProbeSet(main: .authDenied(methods: ["password"]), home: nil, local: nil)
        var hints = Hints.allFine
        hints.peerOnline = nil
        #expect(resolve(probes, hints: hints) == .locked)
    }

    @Test func passwordOnlyIsLockedEvenForAKeyThatNeverWorked() {
        let probes = ProbeSet(main: .timedOut, home: nil, local: .authDenied(methods: ["password"]))
        #expect(resolve(probes, workhorse: .sample(lastKeyAccepted: nil)) == .locked)
    }

    // MARK: rule 9: a refusal at a Tailscale address

    @Test func aRefusalAtATailscaleAddressIsNotLocked() {
        let probes = ProbeSet(main: .authDenied(methods: keysOffered), home: nil, local: nil)
        let workhorse = Workhorse.sample(lastKeyAccepted: someTimeAgo)
        #expect(resolve(probes, workhorse: workhorse) == .notSetUp(.notPaired))
    }

    @Test func aRefusalAtATailscaleAddressThatIsOfflineIsNotLocked() {
        let probes = ProbeSet(main: .authDenied(methods: keysOffered), home: nil, local: nil)
        var hints = Hints.allFine
        hints.peerOnline = false
        #expect(resolve(probes, workhorse: .sample(lastKeyAccepted: someTimeAgo), hints: hints) == .notSetUp(.notPaired))
    }

    @Test func aRefusalAtATailscaleAddressOfANewWorkhorseIsNotPaired() {
        let probes = ProbeSet(main: .authDenied(methods: keysOffered), home: nil, local: nil)
        #expect(resolve(probes, workhorse: .sample(paired: false, lastKeyAccepted: nil)) == .notSetUp(.notPaired))
    }

    // MARK: rule 10: a key that worked before is refused

    @Test func aKeyThatWorkedBeforeAndIsRefusedAtHomeIsLocked() {
        let probes = ProbeSet(main: .timedOut, home: .authDenied(methods: keysOffered), local: nil)
        let workhorse = Workhorse.sample(lastKeyAccepted: someTimeAgo)
        #expect(resolve(probes, workhorse: workhorse) == .locked)
    }

    @Test func aKeyThatWorkedBeforeAndIsRefusedAtAHomeNetworkMainAddressIsLocked() {
        let probes = ProbeSet(main: .authDenied(methods: keysOffered), home: nil, local: nil)
        var hints = Hints.allFine
        hints.peerOnline = nil
        #expect(resolve(probes, workhorse: .sample(lastKeyAccepted: someTimeAgo), hints: hints) == .locked)
    }

    // MARK: rule 11: a key that never worked is refused

    @Test func neverPairedIsNotLocked() {
        let probes = ProbeSet(main: .timedOut, home: .authDenied(methods: keysOffered), local: nil)
        let workhorse = Workhorse.sample(paired: false, lastKeyAccepted: nil)
        #expect(resolve(probes, workhorse: workhorse) == .notSetUp(.notPaired))
    }

    // Issue 289: "worked before" is about the key in use now. A new Key file, or a new own key made where none
    // was, has never worked, so a refusal of it is Not paired, not Locked (v1 design 7.6).

    @Test func aRefusalAfterTheKeyFileChangedIsNotPaired() throws {
        let changes: [(String?, String)] = [(nil, "~/.ssh/id_ed25519"), ("~/.ssh/id_ed25519", "default"),
                                            ("~/.ssh/id_ed25519", "/Users/alex/.ssh/den")]
        for (from, to) in changes {
            var w = Workhorse.sample(mainAddress: "attic.local", identityFile: from, lastKeyAccepted: someTimeAgo)
            try WorkhorseSetting.apply(key: "identity", value: to, to: &w)
            #expect(resolve(refusedAtHome, workhorse: w, hints: noTailscale) == .notSetUp(.notPaired), "\(from ?? "default") to \(to)")
        }
    }

    @Test func aRefusalAfterMacMoshMadeANewOwnKeyIsNotPaired() async throws {
        let paths = try temporaryPathsWithoutKey()
        let store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", mainAddress: "attic.local", lastKeyAccepted: someTimeAgo),
                        .sample(id: "den", mainAddress: "den.local", identityFile: "~/.ssh/id_ed25519",
                                lastKeyAccepted: someTimeAgo),
                        .sample(id: "loft", mainAddress: "loft.local", identityFile: paths.defaultIdentity.path,
                                lastKeyAccepted: someTimeAgo)])
        let keys = KeyManager(paths: paths, runner: ProcessRunner())
        try await keys.ensureIdentity()
        #expect(resolve(refusedAtHome, workhorse: try store.find("attic"), hints: noTailscale) == .notSetUp(.notPaired))
        // A Key file that names MacMosh's own key by its path also signs in with the new key.
        #expect(resolve(refusedAtHome, workhorse: try store.find("loft"), hints: noTailscale) == .notSetUp(.notPaired))
        // A workhorse that names its own key file still uses the key that worked before.
        #expect(resolve(refusedAtHome, workhorse: try store.find("den"), hints: noTailscale) == .locked)

        // Once the key is there, asking for it again makes nothing, so every date stays.
        try store.update(id: "attic") { $0.lastKeyAccepted = someTimeAgo }
        try await keys.ensureIdentity()
        #expect(try store.find("attic").lastKeyAccepted == someTimeAgo)
        #expect(try store.find("den").lastKeyAccepted == someTimeAgo)
    }

    /// The key is made even when the list of remote Macs can't be read; pairing goes on and says so.
    @Test func aNewOwnKeyIsMadeWhenTheListCannotBeRead() async throws {
        let paths = try temporaryPathsWithoutKey()
        try FileManager.default.createDirectory(at: paths.workhorsesFile.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("not a list\n".utf8).write(to: paths.workhorsesFile)
        #expect(throws: (any Error).self) { try WorkhorseStore(paths: paths).load() }
        try await KeyManager(paths: paths, runner: ProcessRunner()).ensureIdentity()
        #expect(FileManager.default.fileExists(atPath: paths.defaultIdentity.path))
    }

    // MARK: rule 12: nothing answered, and the reason, first that applies

    @Test func tailscaleOffComesFirst() {
        let hints = Hints(tailscaleRunning: false, peerOnline: false, hasNetwork: false, otherVPN: true, atHome: false)
        #expect(resolve(silence, hints: hints) == .cantReach(.tailscaleOff))
    }

    @Test func thenNoNetwork() {
        let hints = Hints(tailscaleRunning: true, peerOnline: false, hasNetwork: false, otherVPN: true, atHome: false)
        #expect(resolve(silence, hints: hints) == .cantReach(.noNetwork))
    }

    @Test func thenAnotherVPN() {
        let hints = Hints(tailscaleRunning: true, peerOnline: false, hasNetwork: true, otherVPN: true, atHome: false)
        #expect(resolve(silence, hints: hints) == .cantReach(.otherVPN))
    }

    @Test func thenAwayAndOffline() {
        let hints = Hints(tailscaleRunning: true, peerOnline: false, hasNetwork: true, otherVPN: false, atHome: false)
        #expect(resolve(silence, hints: hints) == .cantReach(.awayAndOffline))
    }

    @Test func otherwiseNothingAnswers() {
        #expect(resolve(silence, hints: .allFine) == .cantReach(.nothingAnswers))
    }

    @Test func noTailscaleIsNotTailscaleOff() {
        let hints = Hints(tailscaleRunning: nil, peerOnline: nil, hasNetwork: true, otherVPN: false, atHome: false)
        #expect(resolve(silence, hints: hints) == .cantReach(.nothingAnswers))
    }

    @Test func anUnknownHomeNetworkIsNotAway() {
        let hints = Hints(tailscaleRunning: true, peerOnline: false, hasNetwork: true, otherVPN: false, atHome: nil)
        #expect(resolve(silence, hints: hints) == .cantReach(.nothingAnswers))
    }

    @Test func noAddressTriedIsCantReach() {
        #expect(resolve(ProbeSet(main: nil, home: nil, local: nil)) == .cantReach(.nothingAnswers))
    }

    @Test func otherFailuresAreCantReach() {
        let probes = ProbeSet(main: .unresolved, home: .refused, local: .unreachable(detail: "No route to host"))
        #expect(resolve(probes) == .cantReach(.nothingAnswers))
    }

    // MARK: a Linux server (issue #225): the kind decides rules 5, 5a, 7, 8 and 10

    /// The report answered at the main address.
    private static let answered = ProbeSet(main: .ok(stdout: ""), home: nil, local: nil)

    /// `sampleReady` as a server's script sends it, with the `system` record, then `change`.
    private static func serverReport(_ change: (inout HostStatus) -> Void = { _ in }) -> HostStatus {
        var report = HostStatus.sampleReady
        report.system = MachineSystem.linux
        change(&report)
        return report
    }

    @Test func aServerWithNobodyAtTheScreenIsReady() {
        let report = Self.serverReport { $0.consoleUser = nil }
        #expect(resolve(Self.answered, status: .success(report)) == .ready(signIns: true))
        // A report from a script older than the record: the kind saved at pairing decides.
        var older = HostStatus.sampleReady
        older.consoleUser = nil
        #expect(resolve(Self.answered, status: .success(older), workhorse: .sample(system: MachineSystem.linux))
                == .ready(signIns: true))
    }

    @Test func aServerWithAnotherAccountAtTheScreenIsNotWaiting() {
        let report = Self.serverReport { $0.consoleIsAnotherAccount = true; $0.serverUp = false }
        #expect(resolve(Self.answered, status: .success(report)) == .notSetUp(.deskServerDown))
    }

    @Test func aServerWithNobodyAtTheScreenAndNoDeskServerNeedsSettingUp() {
        // Rule 6, as on a Mac: opening a desk would fail, so it is not Ready.
        let report = Self.serverReport { $0.consoleUser = nil; $0.serverUp = false }
        #expect(resolve(Self.answered, status: .success(report)) == .notSetUp(.deskServerDown))
    }

    @Test func aServerIsNeverSignInsOff() {
        for signIns in [HostStatus.Tri.unknown, .no, .yes] {
            let report = Self.serverReport { $0.signIns = signIns }
            #expect(resolve(Self.answered, status: .success(report)) == .ready(signIns: true))
        }
    }

    @Test func aServerWhoseKeyIsRefusedIsNotPairedNotLocked() {
        let server = Workhorse.sample(lastKeyAccepted: someTimeAgo, system: MachineSystem.linux)
        // Rule 8: no address offers key sign-in.
        var homeNetwork = Hints.allFine
        homeNetwork.peerOnline = nil
        let passwordOnly = ProbeSet(main: .authDenied(methods: ["password"]), home: nil, local: nil)
        #expect(resolve(passwordOnly, workhorse: server, hints: homeNetwork) == .notSetUp(.notPaired))
        let passwordOnlyLocal = ProbeSet(main: .timedOut, home: nil, local: .authDenied(methods: ["password"]))
        #expect(resolve(passwordOnlyLocal, workhorse: server) == .notSetUp(.notPaired))
        // Rule 10: a key that worked before, refused.
        let refused = ProbeSet(main: .timedOut, home: .authDenied(methods: keysOffered), local: nil)
        #expect(resolve(refused, workhorse: server) == .notSetUp(.notPaired))
        #expect(resolve(refusedAtHome, workhorse: server, hints: homeNetwork) == .notSetUp(.notPaired))
    }

    /// The floor: every input of the server tests, and each rule they change, gives today's state for a Mac, whether
    /// the Mac's kind is unknown (an older script, a file saved before the field) or `darwin`.
    @Test func aMacIsUnchanged() {
        var homeNetwork = Hints.allFine
        homeNetwork.peerOnline = nil
        let passwordOnly = ProbeSet(main: .authDenied(methods: ["password"]), home: nil, local: nil)
        let passwordOnlyLocal = ProbeSet(main: .timedOut, home: nil, local: .authDenied(methods: ["password"]))
        let refused = ProbeSet(main: .timedOut, home: .authDenied(methods: keysOffered), local: nil)
        for kind in [nil, MachineSystem.darwin] {
            func report(_ change: (inout HostStatus) -> Void) -> Result<HostStatus, HostStatusError> {
                var r = HostStatus.sampleReady
                r.system = kind
                change(&r)
                return .success(r)
            }
            let mac = Workhorse.sample(lastKeyAccepted: someTimeAgo, system: kind)
            func state(_ status: Result<HostStatus, HostStatusError>) -> WorkhorseState {
                resolve(Self.answered, status: status, workhorse: mac)
            }
            // Rule 5.
            #expect(state(report { $0.consoleUser = nil }) == .waitingForLogin)
            #expect(state(report { $0.consoleUser = nil; $0.serverUp = false }) == .waitingForLogin)
            // Rule 5a.
            #expect(state(report { $0.consoleIsAnotherAccount = true; $0.serverUp = false }) == .waitingForLogin)
            #expect(state(report { $0.consoleIsAnotherAccount = true }) == .ready(signIns: true))
            // Rule 6.
            #expect(state(report { $0.serverUp = false }) == .notSetUp(.deskServerDown))
            // Rule 7.
            #expect(state(report { _ in }) == .ready(signIns: true))
            #expect(state(report { $0.signIns = .no }) == .ready(signIns: false))
            #expect(state(report { $0.signIns = .unknown }) == .ready(signIns: false))
            // Rule 8.
            #expect(resolve(passwordOnly, workhorse: mac, hints: homeNetwork) == .locked)
            #expect(resolve(passwordOnlyLocal, workhorse: mac) == .locked)
            // Rule 10.
            #expect(resolve(refused, workhorse: mac) == .locked)
            #expect(resolve(refusedAtHome, workhorse: mac, hints: homeNetwork) == .locked)
            // Rules 9 and 11 are the same for both kinds.
            #expect(resolve(refusedAtHome, workhorse: mac) == .notSetUp(.notPaired))
            #expect(resolve(refused, workhorse: .sample(paired: false, lastKeyAccepted: nil, system: kind))
                    == .notSetUp(.notPaired))
        }
    }

    @Test func theReportsKindWinsOverTheSavedOne() {
        // A report that says darwin is a Mac's, whatever was saved; rule 5 applies.
        var mac = HostStatus.sampleReady
        mac.system = MachineSystem.darwin
        mac.consoleUser = nil
        #expect(resolve(Self.answered, status: .success(mac), workhorse: .sample(system: MachineSystem.linux))
                == .waitingForLogin)
        // A server's report counts for a machine saved without a kind.
        let server = Self.serverReport { $0.consoleUser = nil }
        #expect(resolve(Self.answered, status: .success(server), workhorse: .sample()) == .ready(signIns: true))
    }
}
