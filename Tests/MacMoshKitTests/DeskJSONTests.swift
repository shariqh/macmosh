import Foundation
import Testing
@testable import MacMoshKit

/// The one JSON object a desk action gives a program (issue #99, design 2), the rows of the `--json` table (design 5)
/// and the exit-code table (design 1), all built by the library. The desk actions run through `DeskFlow` in the
/// object's own wording, with a `QuietInteraction`, as the command line and the agent's tools will.
private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// Attic Ready, from today's script, with the given desks.
private func ready(_ desks: [HostStatus.Desk] = []) -> CheckResult {
    var status = HostStatus.sampleReady
    status.scriptVersion = HostScript.version
    status.desks = desks
    return .sample(.ready(signIns: true), workhorse: attic, status: status, answeredAt: "192.168.1.20")
}

private func loft(windows: Int = 1, attached: Int = 0) -> HostStatus.Desk {
    HostStatus.Desk(name: DeskName("Loft")!, windows: [], windowCount: windows, attached: attached)
}

private func flow(_ runner: CommandRunner) -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: runner, paths: .test), wording: DeskJSON.wording)
}

private func ok() -> FakeRunner { FakeRunner { _ in FakeRunner.ok() } }

private func ends(_ code: Int32) -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: code, stdout: "", stderr: "", timedOut: false) }
}

private func newLoft() throws -> NewDeskRequest {
    try NewDeskRequest.fromFlags(name: "Loft", folder: "~/code/Loft", reopen: false, noReopen: false, keep: false,
                                 permanent: false, command: nil)
}

@Suite struct DeskJSONTests {
    // MARK: the exit-code table (design 1)

    @Test func eachCauseHasItsExitCode() {
        let expected: [DeskFailure: Int32] = [
            .unknownMac: 12, .ambiguousMac: 14, .settingsUnreadable: 15, .notReady: 10, .badName: 13, .badInput: 6,
            .needsNewerScript: 16, .nobodyLoggedIn: 3, .noSuchDesk: 4, .serverDidNotStart: 5, .alreadyExists: 7,
            .folderExists: 8, .gitMissing: 9, .noAnswer: 11, .failed: 1,
        ]
        #expect(expected.count == DeskFailure.allCases.count)
        for cause in DeskFailure.allCases {
            #expect(cause.exitCode == expected[cause], "\(cause)")
        }
    }

    @Test func noTwoCausesShareACodeAndNoneTakesZeroTwoOrTheParsersCode() {
        let codes = DeskFailure.allCases.map(\.exitCode)
        #expect(Set(codes).count == codes.count)
        #expect(!codes.contains(0))
        #expect(!codes.contains(2))
        #expect(!codes.contains(64))
    }

    @Test func successExitsZeroAndAFailureWithItsCause() {
        #expect(DeskJSON.done(message: "Added a window to Loft.", desk: "Loft", mac: "attic").exitCode == 0)
        #expect(DeskJSON.failure(.failure("Attic already has a desk with that name.", cause: .alreadyExists)).exitCode == 7)
    }

    @Test func theObjectIsInTheWindowsWords() {
        #expect(DeskJSON.wording == .window)
    }

    // MARK: the --json table (design 5): success

    @Test func newDeskPrintsTheDeskTheMacAndOneSentence() async throws {
        let ui = QuietInteraction()
        let check = ready()
        let result = await flow(ok()).newDesk(check, request: try newLoft(), ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Loft")
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        #expect(object.exitCode == 0)
    }

    @Test func renameDeskPrintsTheNewNameAndWhereItCameFrom() async throws {
        let ui = QuietInteraction()
        let check = ready([loft()])
        let result = await flow(ok()).renameDesk(check, from: "Loft", to: "Den", ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Den", renamedFrom: "Loft")
        #expect(try object.line() == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den. Tabs that are open on it keep working; their titles may still say Loft.","ok":true,"renamedFrom":"Loft"}"#)
        #expect(object.exitCode == 0)
    }

    @Test func removeDeskWithKillSaysItsWindowsClosed() async throws {
        let ui = QuietInteraction()
        let check = ready()
        let result = await flow(ok()).removeDesk(check, name: "Den", kill: true, ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Den")
        #expect(try object.line() == #"{"desk":"Den","mac":"attic","message":"Removed the desk Den and closed its windows.","ok":true}"#)
        #expect(object.exitCode == 0)
    }

    @Test func removeDeskWithoutKillSaysWhatKeepsRunning() async throws {
        let ui = QuietInteraction()
        let check = ready()
        let result = await flow(ok()).removeDesk(check, name: "Den", kill: false, ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Den")
        #expect(try object.line() == #"{"desk":"Den","mac":"attic","message":"Removed the desk Den. Anything running in it keeps running.","ok":true}"#)
        #expect(object.exitCode == 0)
    }

    @Test func addWindowSaysWhichDesk() async throws {
        let ui = QuietInteraction()
        let check = ready([loft()])
        let result = await flow(ok()).newWindow(check, desk: "Loft", ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Loft")
        #expect(try object.line() == #"{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}"#)
        #expect(object.exitCode == 0)
    }

    @Test func aSuccessMessageInTheTerminalsWordsKeepsItsCommand() {
        // The other answer to the owner's question 4: the words stay as the terminal says them.
        let said = ["Created the desk Loft on Attic.", "Open it from the menu, or run: macmosh connect attic Loft"]
        #expect(DeskJSON.message(said, for: .terminal)
                == "Created the desk Loft on Attic. Open it from the menu, or run: macmosh connect attic Loft")
        #expect(DeskJSON.message(said, for: .window) == "Created the desk Loft on Attic.")
    }

    // MARK: the --json table (design 5): failure

    @Test func aMissingArgumentIsBadInputWithExitSix() throws {
        #expect(try DeskJSON.newNeedsDesk.line() == #"{"cause":"bad-input","message":"desk new needs a desk name.","ok":false}"#)
        #expect(try DeskJSON.newNeedsFolder.line() == #"{"cause":"bad-input","message":"desk new needs a folder.","ok":false}"#)
        #expect(try DeskJSON.renameNeedsNewName.line() == #"{"cause":"bad-input","message":"desk rename needs a new name.","ok":false}"#)
        for object in [DeskJSON.newNeedsDesk, .newNeedsFolder, .renameNeedsNewName] {
            #expect(object.exitCode == 6)
        }
        #expect(DeskJSON.needs("a folder", for: "new_desk").message == "new_desk needs a folder.")
    }

    @Test func aHostFailureCarriesItsCauseAndTheWindowsWords() async throws {
        let ui = QuietInteraction()
        let check = ready()
        let result = await flow(ends(7)).newDesk(check, request: try newLoft(), ui: ui)
        let object = DeskJSON.outcome(result, said: ui.said, check: check, desk: "Loft")
        #expect(try object.line() == #"{"cause":"already-exists","message":"Attic already has a desk with that name. Pick another name.","ok":false}"#)
        #expect(object.exitCode == 7)
    }

    @Test func noSuchDeskAndBadInputFromTheRemoteMac() async throws {
        let check = ready()
        let gone = await flow(ends(4)).newWindow(check, desk: "Loft", ui: QuietInteraction())
        #expect(DeskJSON.outcome(gone, said: [], check: check, desk: "Loft").cause == .noSuchDesk)
        #expect(DeskJSON.outcome(gone, said: [], check: check, desk: "Loft").exitCode == 4)
        let refused = await flow(ends(6)).newDesk(check, request: try newLoft(), ui: QuietInteraction())
        #expect(DeskJSON.outcome(refused, said: [], check: check, desk: "Loft").cause == .badInput)
        #expect(DeskJSON.outcome(refused, said: [], check: check, desk: "Loft").exitCode == 6)
    }

    @Test func notReadyCarriesTheStateAndTheReason() async throws {
        // Below `OSSupport.firstMacOSWithSSHUnlock` the words end with "Unlock it at the Mac.", as in the design's example.
        let check = CheckResult.sample(.locked, workhorse: .sample(id: "attic", name: "Attic", osVersion: "15.7"))
        let runner = ok()
        let result = await flow(runner).newDesk(check, request: try newLoft(), ui: QuietInteraction())
        let object = DeskJSON.outcome(result, said: [], check: check, desk: "Loft")
        let line = try object.line()
        #expect(line == #"{"cause":"not-ready","message":"Attic · Locked after a restart. The disk is locked until someone types the Mac's password. Unlock it at the Mac.","ok":false,"reason":null,"state":"locked"}"#)
        #expect(object.exitCode == 10)
        #expect(runner.calls.isEmpty)
    }

    @Test func notReadyNamesTheFinerReasonWhenThereIsOne() async throws {
        let check = CheckResult.sample(.cantReach(.nothingAnswers), workhorse: attic)
        let result = await flow(ok()).newWindow(check, desk: "Loft", ui: QuietInteraction())
        let object = DeskJSON.outcome(result, said: [], check: check, desk: "Loft")
        #expect(object.state == "cant-reach")
        #expect(object.reason == "nothingAnswers")
        #expect(try object.line().hasSuffix(#""ok":false,"reason":"nothingAnswers","state":"cant-reach"}"#))
    }

    @Test func onlyNotReadyCarriesStateAndReason() throws {
        let object = DeskJSON.failure(.failure("Attic has no desk with that name now.", cause: .noSuchDesk), check: ready())
        let line = try object.line()
        #expect(!line.contains(#""state""#))
        #expect(!line.contains(#""reason""#))
    }

    @Test func aFailureFromTheSavedListHasItsCause() throws {
        let error = StoreError.notFound("Attic")
        let object = DeskJSON.failure(.failure("No remote Mac called \"Attic\".", cause: DeskFailure(error)))
        #expect(try object.line() == #"{"cause":"unknown-mac","message":"No remote Mac called \"Attic\".","ok":false}"#)
        #expect(object.exitCode == 12)
    }

    @Test func aTimeoutIsNoAnswerWithExitEleven() async throws {
        let check = ready([loft()])
        let runner = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
        let result = await flow(runner).newWindow(check, desk: "Loft", ui: QuietInteraction())
        let object = DeskJSON.outcome(result, said: [], check: check, desk: "Loft")
        #expect(object.cause == .noAnswer)
        #expect(object.message == HostCommands.noAnswer)
        #expect(object.exitCode == 11)
    }

    @Test func aBadNameIsCheckedHereWithExitThirteen() async throws {
        let check = ready([loft()])
        let runner = ok()
        let result = await flow(runner).renameDesk(check, from: "Loft", to: "no spaces", ui: QuietInteraction())
        let object = DeskJSON.outcome(result, said: [], check: check, desk: "no spaces", renamedFrom: "Loft")
        #expect(object.cause == .badName)
        #expect(object.exitCode == 13)
        #expect(object.desk == nil)
        #expect(object.renamedFrom == nil)
        #expect(runner.calls.isEmpty)
    }

    // MARK: the line itself

    @Test func theLineHasNoNewlineEvenWhenTheMessageHasOne() throws {
        let object = DeskJSON.failure(.failure("Attic · Locked after a restart\nUnlock it at the Mac.", cause: .notReady),
                                      check: CheckResult.sample(.locked, workhorse: attic))
        let line = try object.line()
        #expect(!line.contains("\n"))
        #expect(line.contains(#"restart\nUnlock"#))
    }

    @Test func aPathKeepsItsSlashesAndUnicodeSurvives() throws {
        let line = try DeskJSON.done(message: "Café ~/code/Loft", desk: "Loft", mac: "attic").line()
        #expect(line == #"{"desk":"Loft","mac":"attic","message":"Café ~/code/Loft","ok":true}"#)
    }

    // MARK: the two lists' data (design 2)

    @Test func theDesksOfAReadyMacComeWithItsState() throws {
        let object = DeskJSON.desks(of: ready([loft()]))
        #expect(try object.line() == #"{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
        #expect(object.exitCode == 0)
    }

    @Test func theMacsAreTheRowsOfStatusJSON() throws {
        let results = [ready([loft()]), CheckResult.sample(.locked, workhorse: .sample(id: "den", name: "Den"))]
        let rows = try StatusFormat.json(results, now: formatNow, timeZone: formatZone)
        let object = DeskJSON.macs(results, now: formatNow, timeZone: formatZone)
        #expect(try object.line() == #"{"data":"# + rows + #","ok":true}"#)
        #expect(object.exitCode == 0)
    }
}
