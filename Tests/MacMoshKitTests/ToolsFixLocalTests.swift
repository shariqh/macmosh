import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 11: without Homebrew on this Mac, `prepare --fix` puts MacMosh's own mosh into `<support>/Tools`,
/// from the same download as the remote Mac's mosh-server. The network is a stand-in, and `mosh-client -c` goes to the
/// `FakeRunner`.
extension ToolsFixTests {
    /// A remote Mac with Homebrew's tmux and no mosh-server or Homebrew: row 5 fetches mosh-server alone.
    static var remoteNeedsMoshServer: HostStatus { report([noBrew, noMosh, brews("tmux", "3.8")]) }

    static let getting = "Getting mosh 1.4.0 from MacMosh's releases on GitHub."
    static let putting = "Putting mosh on this Mac."
    static let unreachable = "Couldn't reach github.com from this Mac. Nothing changed."

    /// This Mac has no Homebrew and no mosh unless `programs` says so.
    func localFixture(_ report: HostStatus = ToolsFixTests.remoteNeedsMoshServer, network: FakeNetwork,
                      pins: [ToolPin]? = nil, programs: Set<String> = [],
                      quarantined: @escaping @Sendable (URL) -> Bool = { _ in false },
                      onThisMac: (@Sendable ([String]) -> CommandResult?)? = nil) -> ChecklistFixture {
        ChecklistFixture(report: report, programs: programs, workhorse: Self.attic, network: network,
                         pins: pins ?? [tmuxPin, moshPin], token: { Self.token }, quarantined: quarantined,
                         onThisMac: onThisMac)
    }

    /// One press of the fix: the lines it said and the outcomes it returned.
    func press(_ f: ChecklistFixture) async -> (said: [String], outcomes: [CheckOutcome]) {
        let said = ProgressLines()
        let outcomes = await f.checklist.applyAutomaticFixes(for: Self.attic, progress: { said.add($0) })
        return (said.all, outcomes)
    }

    /// The runs of a program in this Mac's `Tools/bin`, oldest first.
    func localRuns(_ f: ChecklistFixture) -> [[String]] {
        f.runner.calls.map(\.argv).filter { $0.first?.hasPrefix(f.paths.toolsBinDir.path) ?? false }
    }

    func contents(_ url: URL) -> Data? { FileManager.default.contents(atPath: url.path) }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    @Test func oneMoshDownloadServesBothMacs() async throws {
        let net = network()
        let f = localFixture(network: net)
        let (said, outcomes) = await press(f)
        #expect(net.requests.map(\.url) == [Self.moshArchiveAddress, Self.moshLicencesAddress])
        #expect(said == [Self.getting, Self.putting, "Copying mosh-server to Attic."])
        let bin = f.paths.toolsBinDir
        #expect(contents(bin.appendingPathComponent("mosh-client")) == moshPrograms["mosh-client"])
        #expect(contents(bin.appendingPathComponent("mosh")) == moshPrograms["mosh"])
        #expect(contents(f.paths.toolsLicensesDir.appendingPathComponent("mosh-LICENSES.tar.gz")) == moshLicences)
        #expect(localRuns(f) == [[bin.appendingPathComponent("mosh-client.new-\(Self.token)").path, "-c"]])
        #expect(copies(f).map { sshRemote($0.argv) } == [[moshLicenceCommand], [moshServerCommand]])
        let mosh = try #require(outcome(.moshInstalled, in: outcomes))
        #expect(mosh.passed == true)
        #expect(mosh.detail == bin.path + "/mosh")
    }

    @Test func onlyThisMacsMoshWhenTheRemoteMacHasItsTools() async {
        let net = network()
        let f = localFixture(.everythingRight, network: net)
        let (said, _) = await press(f)
        #expect(said == [Self.getting, Self.putting])
        #expect(net.requests.map(\.url) == [Self.moshArchiveAddress, Self.moshLicencesAddress])
        #expect(copies(f).isEmpty)
    }

    /// The remote Mac has its tools here, so every request would be this Mac's.
    @Test func withHomebrewOnThisMacMoshComesFromHomebrewAsToday() async {
        let net = network()
        let f = localFixture(.everythingRight, network: net, programs: ["/opt/homebrew/bin/brew"])
        let (said, _) = await press(f)
        #expect(f.runner.calls.map(\.argv).contains(["/opt/homebrew/bin/brew", "install", "mosh"]))
        #expect(said.contains { $0.hasPrefix("Installing mosh on this Mac with Homebrew") })
        #expect(!said.contains(Self.putting))
        #expect(net.requests.isEmpty)
        #expect(!exists(f.paths.toolsDir))
    }

    /// Only a download that worked is kept, so the remote Mac's row tries again and says its own lines.
    @Test func aFailedDownloadIsSaidForEachMacThatNeededIt() async {
        let f = localFixture(network: network(mosh: .transportError))
        let (said, _) = await press(f)
        #expect(said == [Self.getting, Self.unreachable, Checklist.localHomebrewOffer,
                         Self.getting, Self.unreachable, Self.offer])
        #expect(!exists(f.paths.toolsDir))
        #expect(copies(f).isEmpty)
    }

    @Test func aLocalInstallThatFailsStillLetsTheRemoteMacHaveMosh() async {
        let f = localFixture(network: network(), onThisMac: { argv in
            argv.last == "-c" ? FakeRunner.failed(1, stderr: "dyld: Library not loaded\n") : nil
        })
        let (said, _) = await press(f)
        #expect(said == [Self.getting, Self.putting,
                         "mosh didn't go into place on this Mac, so MacMosh removed it: dyld: Library not loaded",
                         Checklist.localHomebrewOffer, "Copying mosh-server to Attic."])
        let left = (try? FileManager.default.contentsOfDirectory(atPath: f.paths.toolsBinDir.path)) ?? []
        #expect(!left.contains("mosh"))
        #expect(!left.contains("mosh-client"))
        #expect(copies(f).map { sshRemote($0.argv) } == [[moshLicenceCommand], [moshServerCommand]])
    }

    @Test func localInstallFailedWords() {
        let opening = "mosh didn't go into place on this Mac, so MacMosh removed it"
        let cases: [(LocalToolsProblem, String)] = [
            (.didNotRun(exitCode: 1, lastLine: "dyld: Library not loaded"), opening + ": dyld: Library not loaded"),
            (.didNotRun(exitCode: 134, lastLine: ""), opening + "."),
            (.couldNotWrite("No space left on device"), opening + ": No space left on device"),
            (.couldNotWrite(""), opening + "."),
            // A made-up reason that names the temporary file, as a failed write's may (unverified).
            (.couldNotWrite("The file \"mosh-client.new-0123456789abcdef\" couldn't be saved."),
             opening + ": The file \"mosh-client\" couldn't be saved."),
            (.quarantined("mosh-client.new-0123456789abcdef"), opening + ": macOS marked mosh-client as downloaded."),
            (.quarantined("mosh.new-0123456789abcdef"), opening + ": macOS marked mosh as downloaded."),
            (.timedOut, "Putting mosh on this Mac didn't finish in 30 seconds."),
            (.missingProgram("mosh-client"),
             "The mosh file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."),
        ]
        for (problem, line) in cases {
            #expect(Checklist.localInstallFailed(problem) == line, "\(problem)")
        }
    }

    @Test func aQuarantinedFileIsSaidAndNothingRuns() async {
        let f = localFixture(network: network(), quarantined: { $0.lastPathComponent.hasPrefix("mosh-client.new-") })
        let (said, _) = await press(f)
        #expect(said.contains(
            "mosh didn't go into place on this Mac, so MacMosh removed it: macOS marked mosh-client as downloaded."))
        #expect(!said.contains { $0.contains(".new-") })
        #expect(localRuns(f).isEmpty)
    }

    @Test func noMoshPinMeansNothingIsSaid() async {
        let net = network()
        let f = localFixture(.everythingRight, network: net, pins: [tmuxPin])
        let (said, _) = await press(f)
        #expect(!said.contains { $0.hasPrefix("Getting") || $0.hasPrefix("Putting") })
        #expect(net.requests.isEmpty)
        #expect(!exists(f.paths.toolsDir))
    }
}
