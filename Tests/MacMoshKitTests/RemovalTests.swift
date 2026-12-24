import Foundation
import Testing
@testable import MacMoshKit

private let uninstallRemote = "~/.macmosh/macmosh-host uninstall --key \(sampleKeyBlob)"

@Suite struct RemovalTests {
    @Test func removeSendsOnlyThisMacsKey() async throws {
        let f = try RemovalFixture(answers: ["remove"],
                                   publicKeyBlob: "AAAAC3NzaC1lZDI1NTE5AAAAIHk0aW5nZXhhbXBsZWtleWJsb2JleGFtcGxla2V5YmxvYg==")
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.runner.calls.last?.argv.last ==
            "~/.macmosh/macmosh-host uninstall --key AAAAC3NzaC1lZDI1NTE5AAAAIHk0aW5nZXhhbXBsZWtleWJsb2JleGFtcGxla2V5YmxvYg==")
        #expect(throws: StoreError.self) { try f.store.find("mbp") }
    }

    @Test func removeIsOneBatchSSHCallAtTheAddressThatAnswered() async throws {
        let f = try RemovalFixture(answers: ["remove"], check: .usual(.waitingForLogin))
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.runner.calls.count == 1)
        let argv = try #require(f.runner.calls.first?.argv)
        #expect(argv.first == "ssh")
        #expect(argv.contains("BatchMode=yes"))
        #expect(!argv.contains("-t"))
        #expect(sshTarget(argv) == "alex@192.168.1.20")
        #expect(sshRemote(argv) == [uninstallRemote])
        #expect(argv.contains("StrictHostKeyChecking=yes"))
    }

    @Test func removeListsTheSixThingsFirst() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(Removal.whatIsRemoved.count == 6)
        let question = try #require(f.ui.indexOfFirstQuestion)
        let run = try #require(f.ui.firstIndex { if case .said(let s) = $0 { return s.contains("is off MacBook Pro") } else { return false } })
        for item in Removal.whatIsRemoved {
            let at = try #require(f.ui.indexOfSaid(item))
            #expect(at < question)
        }
        #expect(question < run)
        #expect(f.ui.asked == ["Type remove to go ahead: "])
    }

    @Test func theSixThingsAreDesign711() {
        let text = Removal.whatIsRemoved.joined(separator: "\n")
        for part in ["macmosh-host", "tmux.conf", "desks.tsv", "host.log",
                     "io.github.shariqh.macmosh.host.plist", "authorized_keys"] {
            #expect(text.contains(part))
        }
    }

    // MARK: Programs MacMosh got (#261, design step 8)

    private static let seventh = "Programs MacMosh got for Attic: ~/.macmosh/tools"

    private static let homebrews = [HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil),
                                    HostStatus.Tool(name: "mosh-server", path: "/opt/homebrew/bin/mosh-server", version: "1.4.0"),
                                    HostStatus.Tool(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8a")]

    /// A Ready report whose tool lines are Homebrew's, with `name` replaced by MacMosh's own copy.
    private static func reportWithOwn(_ name: String, path: String) -> HostStatus {
        var s = HostStatus.recoveryReady()
        s.tools = homebrews.filter { $0.name != name } + [HostStatus.Tool(name: name, path: path, version: "3.8a")]
        return s
    }

    /// The lines said between the list's heading and the question.
    private static func listed(_ ui: RecoveryInteraction) throws -> [String] {
        let heading = try #require(ui.indexOfSaid("takes off:"))
        let question = try #require(ui.indexOfFirstQuestion)
        return ui.events[(heading + 1)..<question].compactMap { if case .said(let s) = $0 { return s } else { return nil } }
    }

    @Test func sixLinesWithNoMacMoshToolReported() {
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        #expect(Removal.whatIsRemoved(from: attic, report: nil) == Removal.whatIsRemoved)
        var s = HostStatus.recoveryReady()
        s.tools = Self.homebrews + [HostStatus.Tool(name: "tmux", path: nil, version: nil),
                                    HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tools/binx/tmux", version: "3.8a"),
                                    HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tmux", version: "3.8a"),
                                    HostStatus.Tool(name: "tmux", path: "/Users/alex/tools/bin/tmux", version: "3.8a")]
        #expect(Removal.whatIsRemoved(from: attic, report: s) == Removal.whatIsRemoved)
    }

    @Test(arguments: [("tmux", "tmux"), ("mosh-server", "mosh-server"), ("tmux-next", "tmux.next")])
    func sevenLinesWithOneMacMoshToolReported(_ name: String, _ file: String) {
        let s = Self.reportWithOwn(name, path: "/Users/alex/.macmosh/tools/bin/\(file)")
        let lines = Removal.whatIsRemoved(from: .sample(id: "attic", name: "Attic"), report: s)
        #expect(lines == Removal.whatIsRemoved + [Self.seventh])
    }

    /// A Ready check whose report has MacMosh's own copy of `name` at `~/.macmosh/tools/bin/<file>`.
    private static func checkWithOwn(_ name: String, file: String) -> ScriptedCheck {
        ScriptedCheck(.ready(signIns: true), status: reportWithOwn(name, path: "/Users/alex/.macmosh/tools/bin/\(file)"),
                      answeredAt: "workhorse")
    }

    // These call `remove` with the arguments `macmosh remove` passes, so the report can only come from the check.

    @Test func aReportWithNoMacMoshToolListsTheSixThings() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        var homebrew = HostStatus.recoveryReady()
        homebrew.tools = Self.homebrews
        let f = try RemovalFixture(answers: ["remove"], check: ScriptedCheck(.ready(signIns: true), status: homebrew,
                                                                             answeredAt: "workhorse"), workhorse: attic)
        try await f.removal.remove(attic, forgetOnly: false, skipQuestion: false, ui: f.ui)
        #expect(try Self.listed(f.ui) == Removal.whatIsRemoved.map { "  - " + $0 } + [Removal.openDesksKeepRunning])
        #expect(f.checker.checks == 1)
        #expect(!f.stillListed)
    }

    @Test func aReportedToolListsTheSeventhLineBeforeTheQuestion() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        let f = try RemovalFixture(answers: ["remove"], check: Self.checkWithOwn("tmux", file: "tmux"), workhorse: attic)
        try await f.removal.remove(attic, forgetOnly: false, skipQuestion: false, ui: f.ui)
        #expect(try Self.listed(f.ui) == (Removal.whatIsRemoved + [Self.seventh]).map { "  - " + $0 }
            + [Removal.openDesksKeepRunning])
        #expect(f.checker.checks == 1)
        #expect(f.runner.calls.count == 1)
        #expect(f.runner.calls.last?.argv.last == uninstallRemote)
        #expect(!f.stillListed)
    }

    @Test func theOneCheckComesBeforeTheQuestion() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        let f = try RemovalFixture(answers: ["no"], check: Self.checkWithOwn("mosh-server", file: "mosh-server"),
                                   workhorse: attic)
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(attic, forgetOnly: false, skipQuestion: false, ui: f.ui)
        }
        #expect(f.ui.indexOfSaid(Self.seventh) != nil)
        #expect(f.checker.checks == 1)
        #expect(f.runner.calls.isEmpty)
        #expect(f.stillListed)
    }

    @Test func yesListsTheSeventhLineToo() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        let f = try RemovalFixture(check: Self.checkWithOwn("tmux-next", file: "tmux.next"), workhorse: attic)
        try await f.removal.remove(attic, forgetOnly: false, skipQuestion: true, ui: f.ui)
        #expect(f.ui.indexOfSaid(Self.seventh) != nil)
        #expect(f.checker.checks == 1)
        #expect(!f.stillListed)
    }

    @Test func aMacThatDoesNotAnswerListsTheSixThingsAndStopsAsBefore() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        let f = try RemovalFixture(answers: ["remove"], check: .usual(.cantReach(.tailscaleOff)), workhorse: attic)
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(attic, forgetOnly: false, skipQuestion: false, ui: f.ui)
        }
        #expect(try Self.listed(f.ui) == Removal.whatIsRemoved.map { "  - " + $0 } + [Removal.openDesksKeepRunning])
        #expect(f.checker.checks == 1)
        #expect(f.runner.calls.isEmpty)
        #expect(f.stillListed)
    }

    @Test func aKeyThatIsNotMacMoshsOwnLeavesOutItsLineButNotTheSeventh() async throws {
        let paths = try temporaryPaths()
        let path = try writeOwnKey(in: paths, blob: "AAAAC3NzaC1lZDI1NTE5AAAAIGFsZXhzZXZlcnlkYXlrZXlleGFtcGxla2V5YmxvYmFsZXg=")
        let attic = Workhorse.sample(id: "mbp", name: "Attic", identityFile: path)
        let f = try RemovalFixture(answers: ["remove"], check: Self.checkWithOwn("tmux", file: "tmux"), workhorse: attic,
                                   paths: paths)
        try await f.removal.remove(attic, forgetOnly: false, skipQuestion: false, ui: f.ui)
        #expect(try Self.listed(f.ui) == (Removal.whatIsRemoved.dropLast() + [Self.seventh]).map { "  - " + $0 }
            + [Removal.keyLineStays(name: "Attic"), Removal.openDesksKeepRunning])
    }

    @Test func forgetOnlyMakesNoCheckAndListsNoProgramsLine() async throws {
        let attic = Workhorse.sample(id: "mbp", name: "Attic")
        let f = try RemovalFixture(answers: ["remove"], check: Self.checkWithOwn("tmux", file: "tmux"), workhorse: attic)
        try await f.removal.remove(attic, forgetOnly: true, skipQuestion: false, ui: f.ui)
        #expect(f.ui.indexOfSaid("Programs MacMosh got") == nil)
        #expect(f.checker.checks == 0)
        #expect(!f.stillListed)
    }

    @Test func removeNeedsTheWord() async throws {
        for answer in ["", "yes", "Remove", "remove it", "no"] {
            let f = try RemovalFixture(answers: [answer])
            await #expect(throws: RemovalError.self) {
                try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
            }
            #expect(f.runner.calls.isEmpty)
            #expect(f.stillListed)
            #expect(f.ui.waits == 1)
        }
    }

    @Test func theWordWithSpacesAroundItCounts() async throws {
        let f = try RemovalFixture(answers: [" remove \n"])
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(!f.stillListed)
    }

    @Test func yesSkipsTheQuestion() async throws {
        let f = try RemovalFixture()
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, skipQuestion: true, ui: f.ui)
        #expect(f.ui.asked.isEmpty)
        #expect(f.runner.calls.count == 1)
        #expect(!f.stillListed)
    }

    // The app runs remove in a tab, and the record of power changes is gone once it ends:
    // the tab stays open until a key is pressed, so the list can be read (issue 292).
    @Test func aRemovalThatAskedWaitsForAKeyAtTheEnd() async throws {
        let changes = ["sudo pmset -a disablesleep 1"]
        for forgetOnly in [false, true] {
            let f = try RemovalFixture(answers: ["remove"], workhorse: .sample(id: "mbp", powerChanges: changes))
            try await f.removal.remove(.sample(id: "mbp", powerChanges: changes), forgetOnly: forgetOnly, ui: f.ui)
            #expect(!f.stillListed)
            #expect(f.ui.waits == 1)
            #expect(f.ui.events.last == .waited)
            let listed = try #require(f.ui.indexOfSaid(changes[0]))
            let waited = try #require(f.ui.firstIndex { $0 == .waited })
            #expect(listed < waited)
        }
    }

    @Test func yesDoesNotWaitForAKey() async throws {
        let f = try RemovalFixture(workhorse: .sample(id: "mbp", powerChanges: ["sudo pmset -a disablesleep 1"]))
        try await f.removal.remove(.sample(id: "mbp", powerChanges: ["sudo pmset -a disablesleep 1"]),
                                   forgetOnly: false, skipQuestion: true, ui: f.ui)
        #expect(!f.stillListed)
        #expect(f.ui.waits == 0)
    }

    @Test func removeListsPowerChanges() async throws {
        let changes = ["sudo pmset -c sleep 0 womp 1", "sudo pmset -a autorestart 1"]
        let f = try RemovalFixture(answers: ["remove"], workhorse: .sample(id: "mbp", powerChanges: changes))
        try await f.removal.remove(.sample(id: "mbp", powerChanges: changes), forgetOnly: false, ui: f.ui)
        let sentence = try #require(f.ui.indexOfSaid("Power settings changed through MacMosh, in case you want to put them back:"))
        let first = try #require(f.ui.indexOfSaid(changes[0]))
        let second = try #require(f.ui.indexOfSaid(changes[1]))
        #expect(sentence < first && first < second)
        let uninstalled = try #require(f.ui.indexOfSaid("is off MacBook Pro"))
        #expect(uninstalled < sentence)
    }

    @Test func noPowerChangesMeansNoSentence() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.ui.indexOfSaid("Power settings changed") == nil)
    }

    // MARK: Forget only

    @Test func forgetOnlyRunsNoSSH() async throws {
        let changes = ["sudo pmset -a autorestart 1"]
        let f = try RemovalFixture(answers: ["remove"], workhorse: .sample(id: "mbp", powerChanges: changes))
        try await f.removal.remove(.sample(id: "mbp", powerChanges: changes), forgetOnly: true, ui: f.ui)
        #expect(f.runner.calls.isEmpty)
        #expect(f.checker.checks == 0)
        #expect(!f.stillListed)
        #expect(f.ui.indexOfSaid(changes[0]) != nil)
        // It says nothing on the workhorse changes, and doesn't list the six things as if they went.
        #expect(f.ui.indexOfSaid("Nothing on MacBook Pro changes") != nil)
        #expect(f.ui.indexOfSaid(Removal.whatIsRemoved[0]) == nil)
    }

    @Test func forgetOnlyStillAsksAndNeedsTheWord() async throws {
        let f = try RemovalFixture(answers: ["nope"])
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: true, ui: f.ui)
        }
        #expect(f.stillListed)
    }

    @Test func forgetOnlyNeedsNoKeyAtAll() async throws {
        let f = try RemovalFixture(answers: ["remove"], writePublicKeyFile: false, breakTheKey: true)
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: true, ui: f.ui)
        #expect(!f.stillListed)
    }

    // MARK: Stops

    @Test func aFailedUninstallKeepsTheWorkhorse() async throws {
        let f = try RemovalFixture(answers: ["remove"], ssh: FakeRunner.failed(2, stderr: "macmosh-host: the key is too short\n"))
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        }
        #expect(f.stillListed)
        #expect(f.ui.said.contains { $0.contains("still in your list") && $0.contains("--forget-only") })
        #expect(f.ui.waits == 1)
    }

    @Test func anUninstallThatTimesOutKeepsTheWorkhorse() async throws {
        let f = try RemovalFixture(answers: ["remove"],
                                   ssh: CommandResult(exitCode: 255, stdout: "", stderr: "", timedOut: true))
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        }
        #expect(f.stillListed)
    }

    @Test func anUnreachableWorkhorseIsKeptAndForgetOnlyIsOffered() async throws {
        let states: [WorkhorseState] = [.cantReach(.tailscaleOff), .cantVerify, .locked,
                                        .notSetUp(.notPaired), .notSetUp(.hostScriptMissing)]
        for state in states {
            let f = try RemovalFixture(answers: ["remove"], check: .usual(state))
            await #expect(throws: RemovalError.self) {
                try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
            }
            #expect(f.runner.calls.isEmpty)   // no ssh beyond the check, which is scripted
            #expect(f.stillListed)
            #expect(f.ui.said.contains { $0.contains("macmosh remove mbp --forget-only") })
            #expect(f.ui.waits == 1)
        }
    }

    @Test func removeStopsWhenTheKeyIsLockedAndMakesNoSSHCall() async throws {
        let f = try RemovalFixture(answers: ["remove"], breakTheKey: true)
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        }
        #expect(f.runner.calls.isEmpty)
        #expect(f.checker.checks == 0)
        #expect(f.ui.asked.isEmpty)
        #expect(f.ui.said.contains("MacBook Pro · Your ssh key is locked"))
        #expect(f.stillListed)
    }

    @Test func removeStopsWhenThereIsNoPublicKeyFile() async throws {
        let f = try RemovalFixture(answers: ["remove"], writePublicKeyFile: false)
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        }
        #expect(f.runner.calls.isEmpty)
        #expect(f.stillListed)
    }

    @Test func aWorkhorseThatAnsweredWithoutAScriptIsStillRemovable() async throws {
        // An old script, or a report that was cut off: the script is there, so try.
        for problem in [SetupProblem.hostScriptOutdated, .unreadableReport, .deskServerDown] {
            let f = try RemovalFixture(answers: ["remove"], check: .usual(.notSetUp(problem)))
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
            #expect(f.runner.calls.count == 1)
            #expect(!f.stillListed)
        }
    }

    // MARK: Only MacMosh's own key (issue #286)

    /// Writes a usable key `alex_ed25519` and its `.pub` next to MacMosh's own stand-in key:
    /// a key of the person's own that the ssh key file setting can name.
    private func writeOwnKey(in paths: Paths, blob: String) throws -> String {
        let key = paths.sshDir.appendingPathComponent("alex_ed25519")
        try Data("stand-in private key\n".utf8).write(to: key)
        chmod(key.path, 0o600)
        try Data("ssh-ed25519 \(blob) alex@example.com\n".utf8).write(to: key.appendingPathExtension("pub"))
        return key.path
    }

    @Test func aKeyFileThatIsNotMacMoshsOwnIsNeverSentForDeletion() async throws {
        let ownBlob = "AAAAC3NzaC1lZDI1NTE5AAAAIGFsZXhzZXZlcnlkYXlrZXlleGFtcGxla2V5YmxvYmFsZXg="
        let paths = try temporaryPaths()
        let path = try writeOwnKey(in: paths, blob: ownBlob)
        let w = Workhorse.sample(id: "mbp", identityFile: path)
        let f = try RemovalFixture(answers: ["remove"], workhorse: w, paths: paths)
        try await f.removal.remove(w, forgetOnly: false, ui: f.ui)
        let remote = try #require(f.runner.calls.last?.argv.last)
        #expect(!remote.contains(ownBlob))
        #expect(!remote.contains("--key"))
        #expect(remote == "~/.macmosh/macmosh-host uninstall --keep-key")
        #expect(f.ui.said.contains(Removal.keyLineStays(name: "MacBook Pro")))
        #expect(f.ui.indexOfSaid(Removal.whatIsRemoved[5]) == nil)
        for item in Removal.whatIsRemoved.dropLast() { #expect(f.ui.indexOfSaid(item) != nil) }
        #expect(f.ui.said.contains("MacMosh is off MacBook Pro. " + Removal.keyLineLeft))
        #expect(!f.stillListed)
    }

    @Test func aKeyFileThatNamesMacMoshsOwnKeyStillRemovesItsLine() async throws {
        let paths = try temporaryPaths()
        let w = Workhorse.sample(id: "mbp", identityFile: paths.defaultIdentity.path)
        let f = try RemovalFixture(answers: ["remove"], workhorse: w, paths: paths)
        try await f.removal.remove(w, forgetOnly: false, ui: f.ui)
        #expect(f.runner.calls.last?.argv.last == uninstallRemote)
    }

    @Test func noLineHoldingTheKeyIsSaidInsteadOfSuccess() async throws {
        let f = try RemovalFixture(answers: ["remove"], ssh: FakeRunner.ok("key-lines-removed\t0\n"))
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.ui.said.contains(Removal.noKeyLine(name: "MacBook Pro")))
        #expect(!f.ui.said.contains("MacMosh is off MacBook Pro."))
        #expect(!f.stillListed)
    }

    @Test func aRemovedLineIsTheUsualSuccess() async throws {
        let f = try RemovalFixture(answers: ["remove"], ssh: FakeRunner.ok("key-lines-removed\t1\n"))
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.ui.said.contains("MacMosh is off MacBook Pro."))
    }

    @Test func otherWorkhorsesStayInTheList() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try f.store.upsert(.sample(id: "air", name: "Air"))
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(try f.store.load().map(\.id) == ["air"])
    }

    @Test func removingTheLastRemoteMacTakesTheLocalMoshAway() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try putLocalMosh(f.paths)
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(!FileManager.default.fileExists(atPath: f.paths.toolsDir.path))
        #expect(!f.ui.said.contains { $0.contains("Tools") || $0.contains("mosh-client") })
    }

    @Test func forgetOnlyOfTheLastRemoteMacTakesItAwayToo() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try putLocalMosh(f.paths)
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: true, ui: f.ui)
        #expect(!FileManager.default.fileExists(atPath: f.paths.toolsDir.path))
        #expect(!f.ui.said.contains { $0.contains("Tools") || $0.contains("mosh-client") })
    }

    @Test func whileAnotherRemoteMacRemainsTheLocalMoshStays() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try f.store.upsert(.sample(id: "den", name: "Den"))
        try putLocalMosh(f.paths)
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        for file in localMoshFiles(f.paths) { #expect(FileManager.default.fileExists(atPath: file.path)) }
    }

    @Test func aStopBeforeTheListChangesLeavesTheLocalMosh() async throws {
        let f = try RemovalFixture(answers: ["no"])
        try putLocalMosh(f.paths)
        await #expect(throws: RemovalError.self) {
            try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        }
        for file in localMoshFiles(f.paths) { #expect(FileManager.default.fileExists(atPath: file.path)) }
    }

    @Test func withNoLocalMoshTheWordsAreTodays() async throws {
        let f = try RemovalFixture(answers: ["remove"])
        try await f.removal.remove(.sample(id: "mbp"), forgetOnly: false, ui: f.ui)
        #expect(f.ui.said == [
            "Removing MacMosh from MacBook Pro takes off:",
            "  - The MacMosh script: ~/.macmosh/macmosh-host",
            "  - Its tmux settings: ~/.macmosh/tmux.conf",
            "  - Your desk definitions: ~/.macmosh/desks.tsv",
            "  - Its log: ~/.macmosh/host.log",
            "  - The login agent that starts the desk server: ~/Library/LaunchAgents/io.github.shariqh.macmosh.host.plist",
            "  - The one line in ~/.ssh/authorized_keys that holds this Mac's MacMosh key. The rest of that file stays as it is.",
            "Desks that are open keep running until you close them.",
            "MacMosh is off MacBook Pro.",
            "MacBook Pro is no longer in your list.",
        ])
        #expect(!FileManager.default.fileExists(atPath: f.paths.toolsDir.path))
    }
}
