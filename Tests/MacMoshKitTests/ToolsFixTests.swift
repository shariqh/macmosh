import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 5 and "How it is tested", The fix: what `prepare --fix` does about the tools row. With Homebrew,
/// `brew install` of the missing tools; without it, tmux fetched on this Mac, checked, and copied with its licences
/// into `~/.macmosh/tools` on the remote Mac. The network is always a stand-in and ssh a `FakeRunner`.
struct ToolsFixTests {
    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
    static let token = "0123456789abcdef"

    let program = ToolArchives.program()
    let licences = Data("ISC licence text, as a stand-in".utf8)
    var archive: Data { ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: program)])) }

    /// tmux's real pin, at its real addresses, with the sizes and digests of this test's stand-in files.
    var pin: ToolPin {
        var pin = ToolPins.tmux
        pin.archive.size = archive.count
        pin.archive.sha256 = ToolArchives.sha256(archive)
        pin.member = ToolArchives.member(program)
        pin.licences.size = licences.count
        pin.licences.sha256 = ToolArchives.sha256(licences)
        return pin
    }

    static var archiveAddress: String { ToolPins.tmux.archive.address.absoluteString }
    static var licencesAddress: String { ToolPins.tmux.licences.address.absoluteString }

    func network(archive: FakeNetwork.Reply? = nil, licences: FakeNetwork.Reply? = nil) -> FakeNetwork {
        FakeNetwork([Self.archiveAddress: archive ?? .ok([self.archive]),
                     Self.licencesAddress: licences ?? .ok([self.licences])])
    }

    /// A remote Mac that fits, with the built-in script, no Homebrew and none of the tools.
    static func bare(serverUp: Bool = true, tools: [HostStatus.Tool]? = nil) -> HostStatus {
        var s = HostStatus.everythingRight
        s.tools = tools ?? [HostStatus.Tool(name: "mosh-server", path: nil, version: nil),
                            HostStatus.Tool(name: "tmux", path: nil, version: nil)]
        s.serverUp = serverUp
        s.signIns = serverUp ? .yes : .unknown
        return s
    }

    var licenceCommand: String { Checklist.licenceCopyCommand(token: Self.token, byteCount: licences.count) }
    var tmuxCommand: String { Checklist.toolCopyCommand(token: Self.token, byteCount: program.count, version: "tmux 3.8a") }

    func fixture(_ report: HostStatus, network: FakeNetwork, pin: ToolPin? = nil,
                 remote: (@Sendable ([String]) -> CommandResult?)? = nil) -> ChecklistFixture {
        ChecklistFixture(report: report, workhorse: Self.attic, network: network, pin: pin ?? self.pin,
                         token: { Self.token }, remote: remote)
    }

    func fix(_ f: ChecklistFixture) async -> [String] {
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        return said.all
    }

    static let offer = "Or install Homebrew instead: run macmosh prepare attic --install-homebrew"

    /// The copy calls, in the order they were made.
    func copies(_ f: ChecklistFixture) -> [FakeRunner.Call] {
        f.runner.calls.filter { sshRemote($0.argv).first?.contains("~/.macmosh/tools/") ?? false }
    }

    // MARK: The good case

    @Test func theLicenceThenTmuxGoToTheRemoteMacWithTheirBytes() async throws {
        let net = network()
        let f = fixture(Self.bare(), network: net)
        let said = await fix(f)
        let copies = copies(f)
        #expect(copies.map { sshRemote($0.argv) } == [[licenceCommand], [tmuxCommand]])
        #expect(copies.map(\.stdin) == [licences, program])
        #expect(copies.allSatisfy { $0.timeout == .seconds(120) })
        #expect(copies.allSatisfy { $0.argv.contains("BatchMode=yes") })
        #expect(net.requests.map(\.url) == [Self.archiveAddress, Self.licencesAddress])
        #expect(said.contains("Getting tmux 3.8a from github.com/tmux/tmux-builds."))
        #expect(said.contains("Copying tmux to Attic."))
        #expect(!said.contains { $0.hasPrefix("Or install Homebrew") })
        #expect(!f.allCalls.contains("brew install"))
    }

    @Test func eachCopyHasItsOwnToken() async throws {
        let counter = Counter()
        let f = ChecklistFixture(report: Self.bare(), workhorse: Self.attic, network: network(), pin: pin,
                                 token: { "000000000000000\(counter.next())" })
        _ = await fix(f)
        let remotes = copies(f).map { sshRemote($0.argv).joined() }
        // A #require, so too few copies stops this test before the indexes below, not the whole test process.
        try #require(remotes.count == 2)
        #expect(remotes[0].contains("tmux-LICENSES.tar.gz.new-0000000000000001"))
        #expect(remotes[1].contains("tmux.new-0000000000000002"))
    }

    /// The fix goes in the checklist's order: the tools, then the desk server's start, which then runs this tmux.
    @Test func tmuxIsCopiedBeforeTheDeskServerStarts() async {
        let f = fixture(Self.bare(serverUp: false), network: network())
        let said = await fix(f)
        let getting = said.firstIndex(of: "Getting tmux 3.8a from github.com/tmux/tmux-builds.")
        let copying = said.firstIndex(of: "Copying tmux to Attic.")
        let starting = said.firstIndex(of: "Starting the desk server on Attic through its login agent.")
        #expect(getting != nil && copying != nil && starting != nil)
        if let getting, let copying, let starting { #expect(getting < copying && copying < starting) }
        let order = f.runner.calls.compactMap { call -> String? in
            let remote = sshRemote(call.argv).joined()
            if remote == licenceCommand { return "licence" }
            if remote == tmuxCommand { return "tmux" }
            if remote.contains("launchctl kickstart") { return "kickstart" }
            return nil
        }
        #expect(order == ["licence", "tmux", "kickstart"])
    }

    /// The real pin is the one `prepare` uses: a file that is not tmux-builds' own is refused.
    @Test func theRealPinIsUsedByDefault() async {
        let net = network()
        let f = ChecklistFixture(report: Self.bare(), workhorse: Self.attic, network: net, token: { Self.token })
        let said = await fix(f)
        #expect(net.requests.map(\.url) == [Self.archiveAddress])
        #expect(said.contains("The tmux file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."))
        #expect(copies(f).isEmpty)
    }

    // MARK: A download that goes wrong

    @Test(arguments: [
        (FakeNetwork.Reply.transportError, "Couldn't reach github.com from this Mac. Nothing changed."),
        (.status(404), "GitHub answered 404 for the tmux file. Nothing changed."),
        (.redirect("https://example.com/tmux.tar.gz"),
         "GitHub sent the tmux file from a place MacMosh doesn't trust. Nothing changed."),
        (.redirect("http://objects.githubusercontent.com/tmux.tar.gz"),
         "GitHub sent the tmux file from a place MacMosh doesn't trust. Nothing changed."),
        (.breaksAfter([Data([0x1f, 0x8b])]), "The tmux download stopped partway. Nothing changed."),
        (.ok([Data("not the archive".utf8)]),
         "The tmux file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."),
    ])
    func eachDownloadProblemHasOneLineThenTheHomebrewOffer(reply: FakeNetwork.Reply, line: String) async {
        let f = fixture(Self.bare(), network: network(archive: reply))
        let said = await fix(f)
        let at = said.firstIndex(of: line)
        #expect(at != nil)
        if let at { #expect(said.dropFirst(at + 1).first == Self.offer) }
        #expect(!said.contains("Copying tmux to Attic."))
        #expect(copies(f).isEmpty)
        #expect(!f.runner.calls.contains { $0.stdin != nil })
    }

    @Test func tooManyRedirectsIsAPlaceMacMoshDoesntTrust() async {
        let loop = "https://objects.githubusercontent.com/loop"
        let net = FakeNetwork([Self.archiveAddress: .redirect(loop), loop: .redirect(loop)])
        let said = await fix(fixture(Self.bare(), network: net))
        #expect(said.contains("GitHub sent the tmux file from a place MacMosh doesn't trust. Nothing changed."))
    }

    @Test func oneChangedByteIsRefusedWithNoSSHCall() async {
        var changed = archive
        changed[changed.count / 2] ^= 0x01
        let f = fixture(Self.bare(), network: network(archive: .ok([changed])))
        let said = await fix(f)
        #expect(said.contains("The tmux file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."))
        #expect(said.contains(Self.offer))
        #expect(copies(f).isEmpty)
    }

    @Test func aLicenceFileThatFailsItsCheckStopsToo() async {
        let f = fixture(Self.bare(), network: network(licences: .status(503)))
        let said = await fix(f)
        #expect(said.contains("GitHub answered 503 for the tmux file. Nothing changed."))
        #expect(said.contains(Self.offer))
        #expect(copies(f).isEmpty)
    }

    // MARK: A copy that goes wrong

    @Test func aFailedLicenceCopyStopsBeforeTmux() async {
        let licenceCommand = licenceCommand
        let f = fixture(Self.bare(), network: network(), remote: { remote in
            remote == [licenceCommand] ? FakeRunner.failed(1, stderr: "mkdir: /Users/alex/.macmosh/tools: Permission denied\n") : nil
        })
        let said = await fix(f)
        #expect(copies(f).map { sshRemote($0.argv) } == [[licenceCommand]])
        let line = "tmux didn't go into place on Attic, so MacMosh removed it: mkdir: /Users/alex/.macmosh/tools: Permission denied"
        let at = said.firstIndex(of: line)
        #expect(at != nil)
        if let at { #expect(said.dropFirst(at + 1).first == Self.offer) }
    }

    @Test func aFailedTmuxCopySaysTheLastLine() async {
        let tmuxCommand = tmuxCommand
        let f = fixture(Self.bare(), network: network(), remote: { remote in
            remote == [tmuxCommand] ? FakeRunner.failed(1, stderr: "first line\nzsh: killed     ~/.macmosh/tools/bin/tmux.new-x -V\n") : nil
        })
        let said = await fix(f)
        #expect(copies(f).count == 2)
        let line = "tmux didn't go into place on Attic, so MacMosh removed it: zsh: killed     ~/.macmosh/tools/bin/tmux.new-x -V"
        let at = said.firstIndex(of: line)
        #expect(at != nil)
        if let at { #expect(said.dropFirst(at + 1).first == Self.offer) }
    }

    /// The cleanup always exits 1, so the exit code says nothing and is not shown.
    @Test func aFailedTmuxCopyWithNothingOnStderr() async {
        let tmuxCommand = tmuxCommand
        let f = fixture(Self.bare(), network: network(), remote: { remote in
            remote == [tmuxCommand] ? FakeRunner.failed(1) : nil
        })
        let said = await fix(f)
        #expect(said.contains("tmux didn't go into place on Attic, so MacMosh removed it."))
        #expect(!said.contains { $0.contains("exit code") })
        #expect(said.contains(Self.offer))
    }

    @Test func aCopyThatRunsOutOfTimeSaysSo() async {
        let tmuxCommand = tmuxCommand
        let f = fixture(Self.bare(), network: network(), remote: { remote in
            remote == [tmuxCommand] ? CommandResult(exitCode: 15, stdout: "", stderr: "", timedOut: true) : nil
        })
        let said = await fix(f)
        let at = said.firstIndex(of: "Copying tmux to Attic didn't finish in 120 seconds.")
        #expect(at != nil)
        if let at { #expect(said.dropFirst(at + 1).first == Self.offer) }
    }

    // MARK: Which path

    /// MacMosh's own tmux that no longer runs is fetched again, even where Homebrew is installed (row 2). The
    /// Homebrew offer is not made on a Mac that has Homebrew.
    @Test func macMoshsTmuxThatDoesntRunIsFetchedAgain() async {
        let tools = [HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil),
                     HostStatus.Tool(name: "mosh-server", path: "/opt/homebrew/bin/mosh-server", version: "1.4.0"),
                     HostStatus.Tool(name: "tmux", path: "/Users/alex/.macmosh/tools/bin/tmux", version: nil)]
        let good = fixture(Self.bare(tools: tools), network: network())
        _ = await fix(good)
        #expect(copies(good).map { sshRemote($0.argv) } == [[licenceCommand], [tmuxCommand]])
        #expect(!good.allCalls.contains("brew install"))

        let bad = fixture(Self.bare(tools: tools), network: network(archive: .status(404)))
        let said = await fix(bad)
        #expect(said.contains("GitHub answered 404 for the tmux file. Nothing changed."))
        #expect(!said.contains(Self.offer))
    }

    /// With an older script nothing is fetched: the script fix runs in this pass, and the next look gets tmux.
    @Test func withAnOlderScriptNothingIsFetched() async {
        var s = Self.bare()
        s.scriptVersion = "0.14.3"
        let net = network()
        let f = fixture(s, network: net)
        let said = await fix(f)
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
        #expect(!said.contains { $0.hasPrefix("Getting tmux") })
        #expect(said.contains("Installing macmosh-host \(HostScript.version) and its login agent on Attic."))
    }

    /// A Mac that doesn't fit keeps the Homebrew tab: --fix does nothing about its tools.
    @Test func aMacThatDoesntFitIsLeftToTheHomebrewTab() async {
        var s = Self.bare()
        s.osVersion = "14.7"
        let net = network()
        let f = fixture(s, network: net)
        _ = await fix(f)
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
        #expect(!f.allCalls.contains("brew install"))
    }

    // MARK: With Homebrew, as before

    @Test func withHomebrewBothMissingTheFixIsAsBefore() async {
        let net = network()
        let f = fixture(.everythingWrong, network: net)
        let said = await fix(f)
        let brew = f.runner.calls.filter { sshRemote($0.argv).first?.contains("brew install") ?? false }
        #expect(brew.map { sshRemote($0.argv) } == [["PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; brew install mosh tmux"]])
        #expect(brew.first?.timeout == .seconds(600))
        #expect(said.contains("Installing mosh and tmux on Attic with its Homebrew: brew install mosh tmux. This can take a few minutes."))
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
    }

    @Test(arguments: [
        (["mosh-server"], "mosh", "Installing mosh on Attic with its Homebrew: brew install mosh. This can take a few minutes."),
        (["tmux"], "tmux", "Installing tmux on Attic with its Homebrew: brew install tmux. This can take a few minutes."),
    ])
    func withHomebrewOnlyTheMissingToolIsInstalled(missing: [String], formula: String, line: String) async {
        var s = HostStatus.everythingWrong
        s.tools = [HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil),
                   HostStatus.Tool(name: "mosh-server", path: missing.contains("mosh-server") ? nil : "/opt/homebrew/bin/mosh-server",
                                   version: "1.4.0"),
                   HostStatus.Tool(name: "tmux", path: missing.contains("tmux") ? nil : "/Users/alex/.macmosh/tools/bin/tmux",
                                   version: "3.8a")]
        let net = network()
        let f = fixture(s, network: net)
        let said = await fix(f)
        let brew = f.runner.calls.filter { sshRemote($0.argv).first?.contains("brew install") ?? false }
        #expect(brew.map { sshRemote($0.argv) } == [["PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; brew install \(formula)"]])
        #expect(said.contains(line))
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
    }

    @Test func aFailedBrewInstallSaysWhatItDidBefore() async {
        let f = fixture(.everythingWrong, network: network(), remote: { remote in
            remote.first?.contains("brew install") == true ? FakeRunner.failed(1, stderr: "Error: No such formula\n") : nil
        })
        let said = await fix(f)
        #expect(said.contains("That didn't work (exit code 1): Error: No such formula"))
        #expect(!said.contains(Self.offer))
    }
}

/// Counts from 1, from any thread.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int { lock.withLock { value += 1; return value } }
}
