import CoreServices
import Foundation
import Testing
@testable import MacMoshKit

/// The six files `LocalTools.removeAll` takes by name: both programs, the licence, and a `.new-` file of each.
func localMoshFiles(_ paths: Paths) -> [URL] {
    let bin = paths.toolsBinDir
    let licenses = paths.toolsLicensesDir
    return [bin.appendingPathComponent("mosh-client"), bin.appendingPathComponent("mosh"),
            bin.appendingPathComponent("mosh-client.new-aaaaaaaaaaaaaaaa"),
            bin.appendingPathComponent("mosh.new-bbbbbbbbbbbbbbbb"),
            licenses.appendingPathComponent("mosh-LICENSES.tar.gz"),
            licenses.appendingPathComponent("mosh-LICENSES.tar.gz.new-cccccccccccccccc")]
}

func putLocalMosh(_ paths: Paths) throws {
    for folder in [paths.toolsBinDir, paths.toolsLicensesDir] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    for file in localMoshFiles(paths) { try Data("stand-in".utf8).write(to: file) }
}

struct LocalToolsTests {
    @Test func searchFoldersAreHomebrewsThenTheSupportFolder() {
        let paths = Paths(supportDir: URL(fileURLWithPath: "/Users/alex/Library/Application Support/MacMosh"),
                          sshDir: URL(fileURLWithPath: "/Users/alex/.ssh"))
        #expect(LocalTools.searchFolders(paths) == ["/opt/homebrew/bin", "/usr/local/bin",
                                                    "/Users/alex/Library/Application Support/MacMosh/Tools/bin"])
    }

    static let token = "0123456789abcdef"
    static let licence = Data("GPL version 3 and the rest, as a stand-in".utf8)

    static func fetched(client: UInt8 = 31, mosh: UInt8 = 32) -> FetchedTool {
        FetchedTool(programs: ["mosh-client": ToolArchives.program(client, count: 2_400),
                               "mosh": ToolArchives.program(mosh, count: 700),
                               "mosh-server": ToolArchives.program(33, count: 2_500)],
                    licences: licence)
    }

    static func tools(_ paths: Paths, runner: FakeRunner, token: String = token,
                      quarantined: @escaping @Sendable (URL) -> Bool = { _ in false }) -> LocalTools {
        LocalTools(paths: paths, runner: runner, token: { token }, quarantined: quarantined)
    }

    static func install(_ tools: LocalTools, _ fetched: FetchedTool = fetched()) async -> LocalToolsProblem? {
        do {
            try await tools.install(fetched)
            return nil
        } catch {
            return error
        }
    }

    static func listing(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    static func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    static func bytes(_ url: URL) -> Data? {
        FileManager.default.contents(atPath: url.path)
    }

    static func licenceFile(_ paths: Paths) -> URL {
        paths.toolsLicensesDir.appendingPathComponent("mosh-LICENSES.tar.gz")
    }

    @Test func theProgramsAndTheLicenceGoIntoTools() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let problem = await Self.install(Self.tools(paths, runner: FakeRunner { _ in FakeRunner.ok("256\n") }))
        #expect(problem == nil)

        let bin = paths.toolsBinDir
        #expect(Self.bytes(bin.appendingPathComponent("mosh-client")) == ToolArchives.program(31, count: 2_400))
        #expect(Self.bytes(bin.appendingPathComponent("mosh")) == ToolArchives.program(32, count: 700))
        #expect(try Self.mode(bin.appendingPathComponent("mosh-client")) == 0o755)
        #expect(try Self.mode(bin.appendingPathComponent("mosh")) == 0o755)
        #expect(Self.bytes(Self.licenceFile(paths)) == Self.licence)
        #expect(try Self.mode(Self.licenceFile(paths)) == 0o644)
        #expect(Self.listing(bin) == ["mosh", "mosh-client"])
    }

    @Test func moshClientRunsOnceWithDashCBeforeItGoesIntoPlace() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let bin = paths.toolsBinDir
        let newClient = bin.appendingPathComponent("mosh-client.new-0123456789abcdef")
        let seen = Box<[Bool]>([])
        let runner = FakeRunner { _ in
            let fm = FileManager.default
            seen.value = [fm.fileExists(atPath: bin.appendingPathComponent("mosh-client").path),
                          fm.fileExists(atPath: bin.appendingPathComponent("mosh").path),
                          fm.contents(atPath: newClient.path) == ToolArchives.program(31, count: 2_400)]
            return FakeRunner.ok("256\n")
        }
        #expect(await Self.install(Self.tools(paths, runner: runner)) == nil)
        #expect(runner.calls == [FakeRunner.Call(argv: [newClient.path, "-c"], environment: ["TERM": "xterm-256color"],
                                                 stdin: nil, timeout: .seconds(30))])
        #expect(seen.value == [false, false, true])
    }

    /// Nothing in place and no `.new-` file in `Tools/bin`; the licence stays, as design #261 step 11 allows.
    static func expectNothingInPlace(_ paths: Paths) {
        #expect(Self.listing(paths.toolsBinDir) == [])
        #expect(Self.bytes(Self.licenceFile(paths)) == Self.licence)
        #expect(Self.listing(paths.toolsLicensesDir) == ["mosh-LICENSES.tar.gz"])
    }

    @Test func aClientThatFailsItsRunPutsNothingInPlace() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let runner = FakeRunner { _ in FakeRunner.failed(1, stderr: "dyld: Library not loaded\n") }
        #expect(await Self.install(Self.tools(paths, runner: runner))
                == .didNotRun(exitCode: 1, lastLine: "dyld: Library not loaded"))
        Self.expectNothingInPlace(paths)
    }

    @Test func aRunThatTimesOutPutsNothingInPlace() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let runner = FakeRunner { _ in CommandResult(exitCode: 15, stdout: "", stderr: "", timedOut: true) }
        #expect(await Self.install(Self.tools(paths, runner: runner)) == .timedOut)
        Self.expectNothingInPlace(paths)
    }

    @Test func aQuarantinedFileIsRefusedBeforeItRuns() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        let tools = Self.tools(paths, runner: runner,
                               quarantined: { $0.lastPathComponent.hasPrefix("mosh-client.new-") })
        #expect(await Self.install(tools) == .quarantined("mosh-client.new-0123456789abcdef"))
        #expect(runner.calls.isEmpty)
        #expect(Self.listing(paths.toolsBinDir) == [])
    }

    @Test func aSecondInstallReplacesThePrograms() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        #expect(await Self.install(Self.tools(paths, runner: runner)) == nil)
        #expect(await Self.install(Self.tools(paths, runner: runner, token: "fedcba9876543210"),
                                   Self.fetched(client: 41, mosh: 42)) == nil)

        let bin = paths.toolsBinDir
        #expect(Self.bytes(bin.appendingPathComponent("mosh-client")) == ToolArchives.program(41, count: 2_400))
        #expect(Self.bytes(bin.appendingPathComponent("mosh")) == ToolArchives.program(42, count: 700))
        #expect(Self.listing(bin) == ["mosh", "mosh-client"])
    }

    @Test func aFetchWithoutMoshClientIsRefused() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        var fetched = Self.fetched()
        fetched.programs["mosh-client"] = nil
        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        #expect(await Self.install(Self.tools(paths, runner: runner), fetched) == .missingProgram("mosh-client"))
        #expect(!FileManager.default.fileExists(atPath: paths.toolsDir.path))
        #expect(runner.calls.isEmpty)
    }

    @Test func aLeftoverFromACrashIsLeftAlone() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let bin = paths.toolsBinDir
        let leftover = bin.appendingPathComponent("mosh-client.new-deadbeefdeadbeef")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("half".utf8).write(to: leftover)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: leftover.path)

        #expect(await Self.install(Self.tools(paths, runner: FakeRunner { _ in FakeRunner.ok("256\n") })) == nil)
        #expect(Self.bytes(leftover) == Data("half".utf8))
        #expect(ToolFinder.find("mosh-client", path: "", folders: [bin.path])
                == bin.appendingPathComponent("mosh-client").path)
    }

    @Test func moshGoesInLastSoAFoundMoshHasItsClient() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let bin = paths.toolsBinDir
        let blocker = bin.appendingPathComponent("mosh", isDirectory: true)
        try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: blocker.appendingPathComponent("notes.txt"))

        let problem = await Self.install(Self.tools(paths, runner: FakeRunner { _ in FakeRunner.ok("256\n") }))
        guard case .couldNotWrite = problem else {
            Issue.record("expected couldNotWrite, got \(String(describing: problem))")
            return
        }
        #expect(Self.bytes(bin.appendingPathComponent("mosh-client")) == ToolArchives.program(31, count: 2_400))
        #expect(Self.listing(bin) == ["mosh", "mosh-client"])
    }

    @Test func theLocalProgramsAreMembersOfMoshsPin() {
        #expect(Set(LocalTools.programs).isSubset(of: Set(ToolPins.mosh.members.map(\.path))))
        #expect(!LocalTools.programs.contains("mosh-server"))
    }

    @Test func theRealQuarantineCheckPassesAFileThisTestWrote() throws {
        let file = try temporaryFolder().appendingPathComponent("written-here")
        try Data("plain".utf8).write(to: file)
        #expect(LocalTools.carriesQuarantine(file) == false)
    }

    @Test func theRealQuarantineCheckSeesAMark() throws {
        var file = try temporaryFolder().appendingPathComponent("downloaded")
        try Data("plain".utf8).write(to: file)
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
        try file.setResourceValues(values)
        #expect(LocalTools.carriesQuarantine(file) == true)
    }

    @Test func aLeftoverWithThisCallsOwnTokenIsLeftAlone() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let bin = paths.toolsBinDir
        let leftover = bin.appendingPathComponent("mosh-client.new-0123456789abcdef")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("half".utf8).write(to: leftover)

        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        let problem = await Self.install(Self.tools(paths, runner: runner))
        guard case .couldNotWrite = problem else {
            Issue.record("expected couldNotWrite, got \(String(describing: problem))")
            return
        }
        #expect(Self.bytes(leftover) == Data("half".utf8))
        #expect(Self.listing(bin) == ["mosh-client.new-0123456789abcdef"])
        #expect(runner.calls.isEmpty)
    }

    @Test func aLinkInPlaceOfTheBinFolderIsRefused() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let elsewhere = try temporaryFolder()
        try FileManager.default.createDirectory(at: paths.toolsDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: paths.toolsBinDir, withDestinationURL: elsewhere)

        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        let problem = await Self.install(Self.tools(paths, runner: runner))
        guard case .couldNotWrite = problem else {
            Issue.record("expected couldNotWrite, got \(String(describing: problem))")
            return
        }
        #expect(Self.listing(elsewhere) == [])
        #expect(runner.calls.isEmpty)
    }

    @Test func aLinkInPlaceOfTheToolsFolderIsRefusedBeforeAnyFolderIsMade() async throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let elsewhere = try temporaryFolder()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: paths.toolsDir, withDestinationURL: elsewhere)

        let runner = FakeRunner { _ in FakeRunner.ok("256\n") }
        let problem = await Self.install(Self.tools(paths, runner: runner))
        guard case .couldNotWrite = problem else {
            Issue.record("expected couldNotWrite, got \(String(describing: problem))")
            return
        }
        #expect(Self.listing(elsewhere) == [])
        #expect(runner.calls.isEmpty)
    }

    @Test func removeAllTakesItsNamedFilesAndTheEmptyFolders() throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        try putLocalMosh(paths)
        LocalTools.removeAll(paths)
        #expect(!FileManager.default.fileExists(atPath: paths.toolsDir.path))
        #expect(FileManager.default.fileExists(atPath: paths.supportDir.path))
    }

    @Test func aFileMacMoshDidNotPutThereStays() throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        try putLocalMosh(paths)
        try Data("kept".utf8).write(to: paths.toolsBinDir.appendingPathComponent("notes.txt"))
        LocalTools.removeAll(paths)
        #expect(Self.listing(paths.toolsBinDir) == ["notes.txt"])
        #expect(!FileManager.default.fileExists(atPath: paths.toolsLicensesDir.path))
        #expect(FileManager.default.fileExists(atPath: paths.toolsDir.path))
    }

    /// `mosh` and `mosh-client` that are not MacMosh's, in a new folder.
    static func putOtherMosh(in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["mosh", "mosh-client"] {
            try Data("not MacMosh's".utf8).write(to: folder.appendingPathComponent(name))
        }
    }

    @Test func removeAllLeavesWhatALinkedBinFolderPointsTo() throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let elsewhere = try temporaryFolder()
        try Self.putOtherMosh(in: elsewhere)
        try FileManager.default.createDirectory(at: paths.toolsDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: paths.toolsBinDir, withDestinationURL: elsewhere)
        LocalTools.removeAll(paths)
        #expect(Self.listing(elsewhere) == ["mosh", "mosh-client"])
    }

    @Test func removeAllLeavesWhatALinkedToolsFolderPointsTo() throws {
        let paths = try temporaryPaths(withSpaceInPath: true)
        let elsewhere = try temporaryFolder()
        let otherBin = elsewhere.appendingPathComponent("bin", isDirectory: true)
        try Self.putOtherMosh(in: otherBin)
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: paths.toolsDir, withDestinationURL: elsewhere)
        LocalTools.removeAll(paths)
        #expect(Self.listing(otherBin) == ["mosh", "mosh-client"])
    }

    @Test func removeAllWithNothingThereChangesNothing() throws {
        let paths = try temporaryPaths()
        LocalTools.removeAll(paths)
        #expect(!FileManager.default.fileExists(atPath: paths.toolsDir.path))
    }
}
