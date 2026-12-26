import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 5 and "How it is tested", The fix: what `prepare --fix` does about the tools row. With Homebrew,
/// `brew install` of the missing tools; without it, tmux and mosh-server fetched on this Mac, checked, and copied
/// with their licences into `~/.macmosh/tools` on the remote Mac. The network is always a stand-in and ssh a
/// `FakeRunner`.
struct ToolsFixTests {
    static let attic = Workhorse.sample(id: "attic", name: "Attic", homeAddress: "192.168.1.20")
    static let address = "192.168.1.20"
    static let token = "0123456789abcdef"

    let tmuxProgram = ToolArchives.program()
    let tmuxLicences = Data("ISC licence text, as a stand-in".utf8)
    var tmuxArchive: Data { ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: tmuxProgram)])) }

    /// The three programs of MacMosh's mosh build, made up.
    var moshPrograms: [String: Data] {
        ["mosh-server": ToolArchives.program(21, count: 2_500), "mosh-client": ToolArchives.program(22, count: 2_200),
         "mosh": ToolArchives.program(23, count: 900)]
    }
    let moshLicences = Data("GPL version 3 and the rest, as a stand-in".utf8)
    var moshArchive: Data {
        ToolArchives.gzip(ToolArchives.tar(["mosh-server", "mosh-client", "mosh"].map {
            ToolArchives.entry($0, body: moshPrograms[$0]!)
        }))
    }

    /// tmux's real pin, at its real addresses, with the sizes and digests of this test's stand-in files.
    var tmuxPin: ToolPin {
        var pin = ToolPins.tmux
        pin.archive.size = tmuxArchive.count
        pin.archive.sha256 = ToolArchives.sha256(tmuxArchive)
        pin.members = [ToolArchives.member(tmuxProgram)]
        pin.licences.size = tmuxLicences.count
        pin.licences.sha256 = ToolArchives.sha256(tmuxLicences)
        return pin
    }

    /// mosh's real pin, at its real addresses on the MacMosh repository's releases, with the sizes and digests of this
    /// test's stand-in files.
    var moshPin: ToolPin {
        var pin = ToolPins.mosh
        pin.archive.size = moshArchive.count
        pin.archive.sha256 = ToolArchives.sha256(moshArchive)
        pin.members = ["mosh-server", "mosh-client", "mosh"].map { ToolArchives.member(moshPrograms[$0]!, path: $0) }
        pin.licences.size = moshLicences.count
        pin.licences.sha256 = ToolArchives.sha256(moshLicences)
        return pin
    }

    static var tmuxArchiveAddress: String { ToolPins.tmux.archive.address.absoluteString }
    static var tmuxLicencesAddress: String { ToolPins.tmux.licences.address.absoluteString }
    static var moshArchiveAddress: String { ToolPins.mosh.archive.address.absoluteString }
    static var moshLicencesAddress: String { ToolPins.mosh.licences.address.absoluteString }

    func network(tmux: FakeNetwork.Reply? = nil, tmuxLicences: FakeNetwork.Reply? = nil,
                 mosh: FakeNetwork.Reply? = nil, moshLicences: FakeNetwork.Reply? = nil) -> FakeNetwork {
        FakeNetwork([Self.tmuxArchiveAddress: tmux ?? .ok([tmuxArchive]),
                     Self.tmuxLicencesAddress: tmuxLicences ?? .ok([self.tmuxLicences]),
                     Self.moshArchiveAddress: mosh ?? .ok([moshArchive]),
                     Self.moshLicencesAddress: moshLicences ?? .ok([self.moshLicences])])
    }

    var tmuxLicenceCommand: String {
        Checklist.licenceCopyCommand(name: "tmux", token: Self.token, byteCount: tmuxLicences.count)
    }
    var tmuxCommand: String {
        Checklist.toolCopyCommand(name: "tmux", token: Self.token, byteCount: tmuxProgram.count,
                                  versionTest: "-V | grep -qx 'tmux 3.8a'")
    }
    var moshLicenceCommand: String {
        Checklist.licenceCopyCommand(name: "mosh", token: Self.token, byteCount: moshLicences.count)
    }
    var moshServerCommand: String {
        Checklist.toolCopyCommand(name: "mosh-server", token: Self.token, byteCount: moshPrograms["mosh-server"]!.count,
                                  versionTest: "--version | grep -q '(mosh 1.4.0)'")
    }

    func fixture(_ report: HostStatus = .everythingRight, network: FakeNetwork, pins: [ToolPin]? = nil,
                 remote: (@Sendable ([String]) -> CommandResult?)? = nil) -> ChecklistFixture {
        ChecklistFixture(report: report, workhorse: Self.attic, network: network, pins: pins ?? [tmuxPin, moshPin],
                         token: { Self.token }, remote: remote)
    }

    /// The fetch and the copies for these programs, called directly, and the lines they said.
    func fetch(_ programs: [String], _ f: ChecklistFixture, ownTmuxInPlace: Bool = false) async -> [String] {
        let said = ProgressLines()
        await f.checklist.fetchTools(programs, for: Self.attic, address: Self.address, ownTmuxInPlace: ownTmuxInPlace,
                                     offerHomebrew: true, progress: { said.add($0) })
        return said.all
    }

    static let offer = "Or install Homebrew instead: run macmosh prepare attic --install-homebrew"

    /// The copy calls, in the order they were made.
    func copies(_ f: ChecklistFixture) -> [FakeRunner.Call] {
        f.runner.calls.filter { sshRemote($0.argv).first?.contains("~/.macmosh/tools/") ?? false }
    }

    // MARK: The good case

    @Test func eachLicenceThenItsProgramGoToTheRemoteMacTmuxFirst() async throws {
        let net = network()
        let f = fixture(network: net)
        let said = await fetch(["tmux", "mosh-server"], f)
        let copies = copies(f)
        #expect(copies.map { sshRemote($0.argv) }
            == [[tmuxLicenceCommand], [tmuxCommand], [moshLicenceCommand], [moshServerCommand]])
        #expect(copies.map(\.stdin) == [tmuxLicences, tmuxProgram, moshLicences, moshPrograms["mosh-server"]])
        #expect(copies.allSatisfy { $0.timeout == .seconds(120) })
        #expect(copies.allSatisfy { $0.argv.contains("BatchMode=yes") })
        #expect(net.requests.map(\.url)
            == [Self.tmuxArchiveAddress, Self.tmuxLicencesAddress, Self.moshArchiveAddress, Self.moshLicencesAddress])
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.",
                         "Copying tmux to Attic.",
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.",
                         "Copying mosh-server to Attic."])
    }

    @Test func onlyTheProgramsAskedForAreFetched() async {
        let net = network()
        let f = fixture(network: net)
        let said = await fetch(["mosh-server"], f)
        #expect(net.requests.map(\.url) == [Self.moshArchiveAddress, Self.moshLicencesAddress])
        #expect(copies(f).map { sshRemote($0.argv) } == [[moshLicenceCommand], [moshServerCommand]])
        #expect(said == ["Getting mosh 1.4.0 from MacMosh's releases on GitHub.", "Copying mosh-server to Attic."])
    }

    @Test func eachCopyHasItsOwnToken() async throws {
        let counter = Counter()
        let f = ChecklistFixture(report: .everythingRight, workhorse: Self.attic, network: network(),
                                 pins: [tmuxPin, moshPin], token: { "000000000000000\(counter.next())" })
        _ = await fetch(["tmux", "mosh-server"], f)
        let remotes = copies(f).map { sshRemote($0.argv).joined() }
        // A #require, so too few copies stops this test before the indexes below, not the whole test process.
        try #require(remotes.count == 4)
        #expect(remotes[0].contains("tmux-LICENSES.tar.gz.new-0000000000000001"))
        #expect(remotes[1].contains("tmux.new-0000000000000002"))
        #expect(remotes[2].contains("mosh-LICENSES.tar.gz.new-0000000000000003"))
        #expect(remotes[3].contains("mosh-server.new-0000000000000004"))
    }

    /// The real pins are the ones `prepare` uses: both archives are asked for, tmux's then mosh's, and each stand-in
    /// is refused because it is not the pinned file, so nothing is copied.
    @Test func theRealPinsAreUsedByDefault() async {
        let net = network()
        let f = ChecklistFixture(report: .everythingRight, workhorse: Self.attic, network: net, token: { Self.token })
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(net.requests.map(\.url) == [Self.tmuxArchiveAddress, Self.moshArchiveAddress])
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.",
                         "The tmux file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed.",
                         Self.offer,
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.",
                         "The mosh file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed.",
                         Self.offer])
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
    func eachTmuxDownloadProblemHasOneLineThenTheHomebrewOfferAndMoshStillComes(reply: FakeNetwork.Reply,
                                                                                line: String) async {
        let f = fixture(network: network(tmux: reply))
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.", line, Self.offer,
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.", "Copying mosh-server to Attic."])
        #expect(copies(f).map { sshRemote($0.argv) } == [[moshLicenceCommand], [moshServerCommand]])
    }

    @Test(arguments: [
        (FakeNetwork.Reply.transportError, "Couldn't reach github.com from this Mac. Nothing changed."),
        (.status(404), "GitHub answered 404 for the mosh file. Nothing changed."),
        (.redirect("https://example.com/mosh.tar.gz"),
         "GitHub sent the mosh file from a place MacMosh doesn't trust. Nothing changed."),
        (.breaksAfter([Data([0x1f, 0x8b])]), "The mosh download stopped partway. Nothing changed."),
        (.ok([Data("not the archive".utf8)]),
         "The mosh file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."),
    ])
    func eachMoshDownloadProblemHasOneLineThenTheHomebrewOffer(reply: FakeNetwork.Reply, line: String) async {
        let f = fixture(network: network(mosh: reply))
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.", "Copying tmux to Attic.",
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.", line, Self.offer])
        #expect(copies(f).map { sshRemote($0.argv) } == [[tmuxLicenceCommand], [tmuxCommand]])
    }

    @Test func tooManyRedirectsIsAPlaceMacMoshDoesntTrust() async {
        let loop = "https://objects.githubusercontent.com/loop"
        let net = FakeNetwork([Self.tmuxArchiveAddress: .redirect(loop), loop: .redirect(loop)])
        let said = await fetch(["tmux"], fixture(network: net))
        #expect(said.contains("GitHub sent the tmux file from a place MacMosh doesn't trust. Nothing changed."))
    }

    @Test func oneChangedByteIsRefusedWithNoSSHCall() async {
        var changed = moshArchive
        changed[changed.count / 2] ^= 0x01
        let f = fixture(network: network(mosh: .ok([changed])))
        let said = await fetch(["mosh-server"], f)
        #expect(said.contains("The mosh file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."))
        #expect(said.last == Self.offer)
        #expect(copies(f).isEmpty)
    }

    @Test func aLicenceFileThatFailsItsCheckStopsItsProgram() async {
        let f = fixture(network: network(tmuxLicences: .status(503)))
        let said = await fetch(["tmux"], f)
        #expect(said.contains("GitHub answered 503 for the tmux file. Nothing changed."))
        #expect(said.last == Self.offer)
        #expect(copies(f).isEmpty)
    }

    // MARK: A copy that goes wrong

    @Test func aFailedLicenceCopyStopsBeforeItsProgramButNotTheOther() async {
        let tmuxLicenceCommand = tmuxLicenceCommand
        let f = fixture(network: network(), remote: { remote in
            remote == [tmuxLicenceCommand]
                ? FakeRunner.failed(1, stderr: "mkdir: /Users/alex/.macmosh/tools: Permission denied\n") : nil
        })
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(copies(f).map { sshRemote($0.argv) } == [[tmuxLicenceCommand], [moshLicenceCommand], [moshServerCommand]])
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.", "Copying tmux to Attic.",
                         "tmux didn't go into place on Attic, so MacMosh removed it: mkdir: /Users/alex/.macmosh/tools: Permission denied",
                         Self.offer,
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.", "Copying mosh-server to Attic."])
    }

    @Test func aFailedTmuxCopySaysTheLastLineAndMoshServerStillGoes() async {
        let tmuxCommand = tmuxCommand
        let f = fixture(network: network(), remote: { remote in
            remote == [tmuxCommand]
                ? FakeRunner.failed(1, stderr: "first line\nzsh: killed     ~/.macmosh/tools/bin/tmux.new-x -V\n") : nil
        })
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(copies(f).count == 4)
        let line = "tmux didn't go into place on Attic, so MacMosh removed it: zsh: killed     ~/.macmosh/tools/bin/tmux.new-x -V"
        let at = said.firstIndex(of: line)
        #expect(at != nil)
        if let at { #expect(said.dropFirst(at + 1).first == Self.offer) }
        #expect(said.last == "Copying mosh-server to Attic.")
    }

    /// The cleanup always exits 1, so the exit code says nothing and is not shown.
    @Test func aFailedMoshServerCopyWithNothingOnStderr() async {
        let moshServerCommand = moshServerCommand
        let f = fixture(network: network(), remote: { remote in
            remote == [moshServerCommand] ? FakeRunner.failed(1) : nil
        })
        let said = await fetch(["tmux", "mosh-server"], f)
        #expect(Array(said.suffix(2)) == ["mosh-server didn't go into place on Attic, so MacMosh removed it.", Self.offer])
        #expect(!said.contains { $0.contains("exit code") })
    }

    @Test(arguments: ["tmux", "mosh-server"]) func aCopyThatRunsOutOfTimeSaysSo(program: String) async {
        let command = program == "tmux" ? tmuxCommand : moshServerCommand
        let f = fixture(network: network(), remote: { remote in
            remote == [command] ? CommandResult(exitCode: 15, stdout: "", stderr: "", timedOut: true) : nil
        })
        let said = await fetch([program], f)
        #expect(Array(said.suffix(2)) == ["Copying \(program) to Attic didn't finish in 120 seconds.", Self.offer])
    }

    // MARK: Which programs

    static let homebrew = HostStatus.Tool(name: "brew", path: "/opt/homebrew/bin/brew", version: nil)
    static let noBrew = HostStatus.Tool(name: "brew", path: nil, version: nil)
    static let noMosh = HostStatus.Tool(name: "mosh-server", path: nil, version: nil)
    static let noTmux = HostStatus.Tool(name: "tmux", path: nil, version: nil)

    static func report(_ tools: [HostStatus.Tool]) -> HostStatus {
        var s = HostStatus.everythingRight
        s.tools = tools
        return s
    }

    static func ours(_ name: String, _ version: String?) -> HostStatus.Tool {
        HostStatus.Tool(name: name, path: "/Users/alex/.macmosh/tools/bin/\(name)", version: version)
    }

    static func brews(_ name: String, _ version: String?) -> HostStatus.Tool {
        HostStatus.Tool(name: name, path: "/opt/homebrew/bin/\(name)", version: version)
    }

    func toolsFix(_ tools: [HostStatus.Tool]) -> WorkhorseChecks.ToolsFix? {
        WorkhorseChecks.toolsFix(Self.report(tools), pins: [tmuxPin, moshPin])
    }

    /// With Homebrew, `brew install` of the missing ones only, in today's order; nothing when none is missing.
    @Test func withHomebrewOnlyTheMissingFormulas() {
        #expect(toolsFix([Self.homebrew, Self.noMosh, Self.noTmux]) == .homebrew(["mosh", "tmux"]))
        #expect(toolsFix([Self.homebrew, Self.noMosh, Self.brews("tmux", "3.8")]) == .homebrew(["mosh"]))
        #expect(toolsFix([Self.homebrew, Self.brews("mosh-server", "1.4.0"), Self.noTmux]) == .homebrew(["tmux"]))
        #expect(toolsFix([Self.homebrew, Self.brews("mosh-server", "1.4.0"), Self.brews("tmux", "3.8")]) == nil)
        #expect(toolsFix([Self.homebrew, Self.ours("mosh-server", "1.4.0"), Self.ours("tmux", nil)]) == .fetch(["tmux"]))
    }

    /// Without Homebrew, the missing programs and MacMosh's own that don't report their pin's version, tmux first.
    /// A program that is not MacMosh's counts when it has a path, as today.
    @Test func withoutHomebrewTheMissingAndBrokenPrograms() {
        #expect(toolsFix([Self.noBrew, Self.noMosh, Self.noTmux]) == .fetch(["tmux", "mosh-server"]))
        #expect(toolsFix([Self.noMosh, Self.brews("tmux", nil)]) == .fetch(["mosh-server"]))
        #expect(toolsFix([Self.ours("mosh-server", "1.4.0"), Self.noTmux]) == .fetch(["tmux"]))
        #expect(toolsFix([Self.ours("mosh-server", nil), Self.ours("tmux", "3.8a")]) == .fetch(["mosh-server"]))
        #expect(toolsFix([Self.ours("mosh-server", "1.4.0"), Self.ours("tmux", "3.7")]) == .fetch(["tmux"]))
        #expect(toolsFix([Self.ours("mosh-server", nil), Self.ours("tmux", nil)]) == .fetch(["tmux", "mosh-server"]))
        #expect(toolsFix([Self.ours("mosh-server", "1.4.0"), Self.ours("tmux", "3.8a")]) == nil)
        #expect(toolsFix([Self.brews("mosh-server", nil), Self.brews("tmux", nil)]) == nil)
    }

    /// MacMosh's own mosh-server counts only when it reports the real pin's version; one that is not MacMosh's counts
    /// when it has a path, as today.
    @Test func aMacMoshMoshServerIsCheckedAgainstTheRealPin() {
        func works(_ path: String, _ version: String?) -> Bool {
            WorkhorseChecks.works(.init(name: "mosh-server", path: path, version: version), pins: ToolPins.all)
        }
        #expect(works("/Users/alex/.macmosh/tools/bin/mosh-server", "1.4.0"))
        #expect(!works("/Users/alex/.macmosh/tools/bin/mosh-server", "1.3.2"))
        #expect(!works("/Users/alex/.macmosh/tools/bin/mosh-server", nil))
        #expect(works("/opt/homebrew/bin/mosh-server", nil))
    }

    // MARK: A newer pin (design #261, "Later: new pins")

    static func oursNext(_ version: String?) -> HostStatus.Tool {
        HostStatus.Tool(name: "tmux-next", path: "/Users/alex/.macmosh/tools/bin/tmux.next", version: version)
    }

    /// A newer tmux waiting at `tmux.next` for the desk server's next start counts while it reports the pin's version,
    /// so the next press does not download it again. Only MacMosh's own tmux is compared with the pin (answer 4 (a)).
    @Test func aWaitingTmuxThatMatchesThePinCounts() {
        let mosh = Self.ours("mosh-server", "1.4.0")
        #expect(toolsFix([mosh, Self.ours("tmux", "3.7"), Self.oursNext("3.8a")]) == nil)
        #expect(toolsFix([mosh, Self.ours("tmux", nil), Self.oursNext("3.8a")]) == nil)
        #expect(toolsFix([mosh, Self.ours("tmux", "3.7"), Self.oursNext("3.7")]) == .fetch(["tmux"]))
        #expect(toolsFix([mosh, Self.ours("tmux", "3.7"), Self.oursNext(nil)]) == .fetch(["tmux"]))
        // A tmux-next line that is not MacMosh's file says nothing.
        let elsewhere = HostStatus.Tool(name: "tmux-next", path: "/usr/local/bin/tmux.next", version: "3.8a")
        #expect(toolsFix([mosh, Self.ours("tmux", "3.7"), elsewhere]) == .fetch(["tmux"]))
        // A waiting tmux does not stand in for a missing one.
        #expect(toolsFix([mosh, Self.noTmux, Self.oursNext("3.8a")]) == .fetch(["tmux"]))
    }

    /// The newer tmux waits at `tmux.next` only where MacMosh's own tmux is in place; a first copy goes to `tmux`.
    @Test func macMoshsOwnTmuxIsInPlaceOnlyWhenTheReportNamesIt() {
        #expect(WorkhorseChecks.ownTmuxInPlace(Self.report([Self.ours("tmux", "3.7")])))
        #expect(WorkhorseChecks.ownTmuxInPlace(Self.report([Self.ours("tmux", nil)])))
        #expect(!WorkhorseChecks.ownTmuxInPlace(Self.report([Self.noTmux])))
        #expect(!WorkhorseChecks.ownTmuxInPlace(Self.report([Self.brews("tmux", "3.8")])))
        #expect(!WorkhorseChecks.ownTmuxInPlace(Self.report([Self.noTmux, Self.oursNext("3.8a")])))
    }

    @Test func withMacMoshsTmuxInPlaceTheNewerOneWaitsAtTmuxNext() async {
        let f = fixture(network: network())
        let said = await fetch(["tmux", "mosh-server"], f, ownTmuxInPlace: true)
        let next = Checklist.toolCopyCommand(name: "tmux", token: Self.token, byteCount: tmuxProgram.count,
                                             versionTest: "-V | grep -qx 'tmux 3.8a'", asNext: true)
        #expect(next.hasSuffix("~/.macmosh/tools/bin/tmux.next || /bin/sh -c 'rm -f ~/.macmosh/tools/bin/tmux.new-\(Self.token); exit 1'"))
        // mosh-server is replaced in place: a running one keeps the file it started from.
        #expect(copies(f).map { sshRemote($0.argv) }
            == [[tmuxLicenceCommand], [next], [moshLicenceCommand], [moshServerCommand]])
        #expect(said == ["Getting tmux 3.8a from github.com/tmux/tmux-builds.", "Copying tmux to Attic.",
                         "Getting mosh 1.4.0 from MacMosh's releases on GitHub.", "Copying mosh-server to Attic."])
    }

    // MARK: With Homebrew, through the fix loop

    @Test func withHomebrewBothMissingTheFixIsAsBefore() async {
        let net = network()
        let f = fixture(.everythingWrong, network: net)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        let brew = f.runner.calls.filter { sshRemote($0.argv).first?.contains("brew install") ?? false }
        #expect(brew.map { sshRemote($0.argv) } == [["PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; brew install mosh tmux"]])
        #expect(brew.first?.timeout == .seconds(600))
        #expect(said.all.contains("Installing mosh and tmux on Attic with its Homebrew: brew install mosh tmux. This can take a few minutes."))
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
    }

    @Test(arguments: [
        (["mosh-server"], "mosh", "Installing mosh on Attic with its Homebrew: brew install mosh. This can take a few minutes."),
        (["tmux"], "tmux", "Installing tmux on Attic with its Homebrew: brew install tmux. This can take a few minutes."),
    ])
    func withHomebrewOnlyTheMissingToolIsInstalled(missing: [String], formula: String, line: String) async {
        var s = HostStatus.everythingWrong
        s.tools = [Self.homebrew,
                   HostStatus.Tool(name: "mosh-server", path: missing.contains("mosh-server") ? nil : "/opt/homebrew/bin/mosh-server",
                                   version: "1.4.0"),
                   HostStatus.Tool(name: "tmux", path: missing.contains("tmux") ? nil : "/opt/homebrew/bin/tmux",
                                   version: "3.8")]
        let net = network()
        let f = fixture(s, network: net)
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        let brew = f.runner.calls.filter { sshRemote($0.argv).first?.contains("brew install") ?? false }
        #expect(brew.map { sshRemote($0.argv) } == [["PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; brew install \(formula)"]])
        #expect(said.all.contains(line))
        #expect(net.requests.isEmpty)
        #expect(copies(f).isEmpty)
    }

    @Test func aFailedBrewInstallSaysWhatItDidBefore() async {
        let f = fixture(.everythingWrong, network: network(), remote: { remote in
            remote.first?.contains("brew install") == true ? FakeRunner.failed(1, stderr: "Error: No such formula\n") : nil
        })
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        #expect(said.all.contains("That didn't work (exit code 1): Error: No such formula"))
        #expect(!said.all.contains(Self.offer))
    }

    /// Where Homebrew is installed, the fetch only replaces MacMosh's own program that doesn't run, and a failure
    /// offers no Homebrew: the remote Mac has it already.
    @Test func aFailedFetchWithHomebrewOffersNoHomebrew() async {
        let report = Self.report([Self.homebrew, Self.brews("mosh-server", "1.4.0"), Self.ours("tmux", nil)])
        let f = fixture(report, network: network(tmux: .transportError))
        let said = ProgressLines()
        _ = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        #expect(said.all.contains("Getting tmux 3.8a from github.com/tmux/tmux-builds."))
        #expect(said.all.contains("Couldn't reach github.com from this Mac. Nothing changed."))
        #expect(!said.all.contains(Self.offer))
    }
}

/// Counts from 1, from any thread.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int { lock.withLock { value += 1; return value } }
}
