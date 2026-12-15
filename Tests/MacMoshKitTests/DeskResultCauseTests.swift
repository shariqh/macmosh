import Foundation
import Testing
@testable import MacMoshKit

/// Why a desk command failed, as a name a program can read (issue #99, design 1): every `DeskResult` failure
/// carries a `DeskFailure`. One test per place in `DeskFlow` that builds a failure, so a new place without a cause
/// is noticed in review. The words a person reads are the ones they were.
private let attic = Workhorse.sample(id: "attic", name: "Attic")
private let atticWithProjects = Workhorse.sample(id: "attic", name: "Attic", projectsFolder: "~/Development")

/// Attic Ready, from a script of that version, with no desks.
private func ready(version: String = HostScript.version, _ w: Workhorse = attic) -> CheckResult {
    var status = HostStatus.sampleReady
    status.scriptVersion = version
    return .sample(.ready(signIns: true), workhorse: w, status: status, answeredAt: "192.168.1.20")
}

/// Attic Ready with the menu design's example report (website: claude @1, zsh @2, vim @3; blog: zsh @8).
private func withDesks(version: String = "0.11.0") -> CheckResult {
    .sample(.ready(signIns: true), workhorse: attic, status: windowsReport(version: version), answeredAt: "192.168.1.20")
}

private func flow(_ runner: CommandRunner, _ wording: DeskFormat.Wording = .terminal) -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: runner, paths: .test), wording: wording)
}

private func ok() -> FakeRunner { FakeRunner { _ in FakeRunner.ok() } }

private func ends(_ code: Int32, _ stderr: String = "") -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: code, stdout: "", stderr: stderr, timedOut: false) }
}

private func timesOut() -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }
}

private func clone(_ address: String = "git@example.com:alex/loft.git", name: String? = nil, folder: String? = nil,
                   windowName: String? = nil) throws -> NewDeskRequest {
    try NewDeskRequest.fromFlags(name: name, folder: folder, reopen: false, noReopen: false, keep: false,
                                 permanent: false, command: nil, windowName: windowName, clone: address)
}

@Suite struct DeskResultCauseTests {
    // MARK: the names

    @Test func theNamesAreLowerCaseWithHyphens() {
        let names = DeskFailure.allCases.map(\.rawValue)
        #expect(names == ["unknown-mac", "ambiguous-mac", "settings-unreadable", "not-ready", "bad-name", "bad-input",
                          "needs-newer-script", "nobody-logged-in", "no-such-desk", "server-did-not-start",
                          "already-exists", "folder-exists", "git-missing", "no-answer", "failed"])
    }

    @Test func eachHostCommandErrorHasItsCause() {
        let expected: [(HostCommandError, DeskFailure)] = [
            (.badInput, .badInput), (.alreadyExists, .alreadyExists), (.noSuchDesk, .noSuchDesk),
            (.noProjectsFolder, .failed), (.nobodyLoggedIn, .nobodyLoggedIn), (.serverDidNotStart, .serverDidNotStart),
            (.folderExists, .folderExists), (.gitMissing, .gitMissing), (.noAnswer, .noAnswer),
            (.failed(exitCode: 1, message: "It broke."), .failed), (.failed(exitCode: 255, message: HostCommands.noAnswer), .failed),
        ]
        for (error, cause) in expected {
            #expect(DeskFailure(error) == cause, "\(error)")
        }
    }

    @Test func eachStoreErrorHasItsCause() {
        #expect(DeskFailure(StoreError.notFound("Attic")) == .unknownMac)
        #expect(DeskFailure(StoreError.ambiguous("Attic")) == .ambiguousMac)
        #expect(DeskFailure(StoreError.unreadable("damaged")) == .settingsUnreadable)
        #expect(DeskFailure(StoreError.newerVersion(2)) == .settingsUnreadable)
    }

    @Test func anyOtherErrorIsFailed() {
        #expect(DeskFailure(WindowNameError.windowClosed) == .failed)
        #expect(DeskFailure(CocoaError(.fileReadUnknown)) == .failed)
    }

    // MARK: the result itself

    @Test func successHasNoCauseAndFailureIsFailedUnlessGiven() {
        #expect(DeskResult.success.cause == nil)
        #expect(DeskResult.failure("It broke.").cause == .failed)
        #expect(DeskResult.failure("It broke.", cause: .noSuchDesk).cause == .noSuchDesk)
    }

    /// `==` leaves the cause out, so the older assertions against `.failure("...")` keep passing.
    @Test func equalityLeavesTheCauseOut() {
        #expect(DeskResult.failure("It broke.", cause: .noAnswer) == .failure("It broke."))
        #expect(DeskResult.failure("It broke.", cause: .noAnswer) != .failure("It broke again."))
        var refused = DeskResult.failure("It broke.", cause: .folderExists)
        refused.refusal = .folderExists
        #expect(refused != .failure("It broke."))
        #expect(DeskResult(code: 0, reason: nil, output: ["a"]) != .success)
    }

    // MARK: gate (not Ready)

    @Test func everyCommandOnAMacThatIsNotReadyIsNotReady() async throws {
        let states: [WorkhorseState] = [.waitingForLogin, .locked, .cantVerify, .cantReach(.nothingAnswers),
                                        .notSetUp(.notPaired), .notSetUp(.hostScriptOutdated)]
        for state in states {
            let runner = ok()
            let f = flow(runner, .window)
            let check = CheckResult.sample(state, workhorse: attic)
            let ui = ScriptedInteraction()
            let results = [
                await f.newDesk(check, request: NewDeskRequest(name: "Loft", folder: "/x"), ui: ui),
                await f.newDesk(check, request: try clone(), ui: ui),
                await f.removeDesk(check, name: "Loft", kill: true, ui: ui),
                await f.removeDeskAsking(check, name: "Loft", ui: ui),
                await f.renameDesk(check, from: "Loft", to: "Den", ui: ui),
                await f.newWindow(check, desk: "Loft", ui: ui),
                await f.nameWindow(check, desk: "Loft", window: "@1", to: .name("api"), ui: ui),
                await f.folders(check),
            ]
            for result in results {
                #expect(result.cause == .notReady, "\(state)")
                #expect(result.reason == DeskFormat.notReady(check, for: .window), "\(state)")
            }
            #expect(runner.calls.isEmpty)
        }
    }

    // MARK: bad-name

    @Test func newDeskWithABadName() async {   // DeskFlow newDesk, the given name
        let result = await flow(ok()).newDesk(ready(), request: NewDeskRequest(name: "Loft Den", folder: "/x"), ui: ScriptedInteraction())
        #expect(result.cause == .badName)
        #expect(result.reason == DeskNameRule.newNameProblem("Loft Den") ?? DeskFormat.nameRule)
    }

    @Test func cloneWithABadName() async throws {   // DeskFlow clone, the name
        let runner = ok()
        let result = await flow(runner).newDesk(ready(), request: try clone(name: "-Loft"), ui: ScriptedInteraction())
        #expect(result.cause == .badName)
        #expect(result.reason == DeskFormat.noLeadingDash)
        #expect(runner.calls.isEmpty)
    }

    @Test func renameToABadName() async {   // DeskFlow renameDesk, the new name, thrown inside onDesk
        let runner = ok()
        let result = await flow(runner).renameDesk(ready(), from: "Loft", to: "Den Loft", ui: ScriptedInteraction())
        #expect(result.cause == .badName)
        #expect(result.reason == DeskNameRule.newNameProblem("Den Loft") ?? DeskFormat.nameRule)
        #expect(runner.calls.isEmpty)
    }

    @Test func aBadExistingDeskName() async {   // DeskFlow onDesk's own check
        let runner = ok()
        let f = flow(runner)
        let results = [
            await f.removeDesk(ready(), name: "Loft Den", kill: true, ui: ScriptedInteraction()),
            await f.newWindow(ready(), desk: "", ui: ScriptedInteraction()),
            await f.renameDesk(ready(), from: "Loft/Den", to: "Den", ui: ScriptedInteraction()),
        ]
        for result in results {
            #expect(result.cause == .badName)
            #expect(result.reason == DeskFormat.nameRule)
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: needs-newer-script

    @Test func aFirstWindowNameOnAnOlderScript() async {   // DeskFlow newDesk, the first window's name
        let runner = ok()
        let request = NewDeskRequest(name: "Loft", folder: "/x", firstWindow: .named("api"))
        let result = await flow(runner).newDesk(ready(version: "0.11.0"), request: request, ui: ScriptedInteraction())
        #expect(result.cause == .needsNewerScript)
        #expect(result.reason == DeskFormat.firstWindowNeedsNewerScript(attic, version: "0.11.0", for: .terminal))
        #expect(runner.calls.isEmpty)
    }

    @Test func aCloneOnAnOlderScript() async throws {   // DeskFlow clone, the version
        let runner = ok()
        let result = await flow(runner).newDesk(ready(version: "0.13.0"), request: try clone(), ui: ScriptedInteraction())
        #expect(result.cause == .needsNewerScript)
        #expect(runner.calls.isEmpty)
    }

    @Test func namingAWindowOnAnOlderScript() async {   // DeskFlow nameWindow, the version
        let runner = ok()
        let result = await flow(runner).nameWindow(withDesks(version: "0.10.0"), desk: "website", window: "@2",
                                                   to: .name("api"), ui: ScriptedInteraction())
        #expect(result.cause == .needsNewerScript)
        #expect(runner.calls.isEmpty)
    }

    // MARK: what the remote Mac said, through DeskFailure(error)

    @Test func newDeskTakesTheErrorsCause() async {   // DeskFlow newDesk's catch
        let codes: [(Int32, DeskFailure)] = [(3, .nobodyLoggedIn), (5, .serverDidNotStart), (6, .badInput),
                                             (7, .alreadyExists), (1, .failed)]
        for (code, cause) in codes {
            for wording in [DeskFormat.Wording.terminal, .window] {
                let result = await flow(ends(code, "macmosh-host: it broke\n"), wording)
                    .newDesk(ready(), request: NewDeskRequest(name: "Loft", folder: "/x"), ui: ScriptedInteraction())
                #expect(result.cause == cause, "exit \(code)")
            }
        }
        let window = await flow(ends(7), .window).newDesk(ready(), request: NewDeskRequest(name: "Loft", folder: "/x"),
                                                          ui: ScriptedInteraction())
        #expect(window.reason == "Attic already has a desk with that name. Pick another name.")
    }

    @Test func cloneTakesTheErrorsCause() async throws {   // DeskFlow clone's catch
        let codes: [(Int32, DeskFailure, CloneRefusal?)] = [(8, .folderExists, .folderExists), (9, .gitMissing, .gitMissing),
                                                            (6, .badInput, nil), (7, .alreadyExists, nil)]
        for (code, cause, refusal) in codes {
            let result = await flow(ends(code), .window).newDesk(ready(), request: try clone(), ui: QuietInteraction())
            #expect(result.cause == cause, "exit \(code)")
            #expect(result.refusal == refusal, "exit \(code)")
        }
        // An older script that doesn't know --clone: the words say so, and the cause is the plain one.
        let old = await flow(ends(2, "macmosh-host: unknown option --clone\n"), .window)
            .newDesk(ready(), request: try clone(), ui: QuietInteraction())
        #expect(old.cause == .failed)
    }

    @Test func foldersTakesTheErrorsCause() async {   // DeskFlow folders' catch
        let six = await flow(ends(6)).folders(ready(atticWithProjects))
        #expect(six.cause == .badInput)
        let none = await flow(ok()).folders(ready())
        #expect(none.cause == .failed)
        #expect(none.reason == DeskFormat.message(.noProjectsFolder, workhorse: attic))
    }

    @Test func onDeskTakesTheErrorsCause() async {   // DeskFlow onDesk's catch
        let f = flow(ends(4, "macmosh-host: no such desk: Loft\n"), .window)
        let results = [
            await f.removeDesk(ready(), name: "Loft", kill: true, ui: ScriptedInteraction()),
            await f.renameDesk(ready(), from: "Loft", to: "Den", ui: ScriptedInteraction()),
            await f.newWindow(ready(), desk: "Loft", ui: ScriptedInteraction()),
        ]
        for result in results {
            #expect(result.cause == .noSuchDesk)
            #expect(result.reason == "Attic has no desk with that name now.")
        }
        let seven = await flow(ends(7)).renameDesk(ready(), from: "Loft", to: "Den", ui: ScriptedInteraction())
        #expect(seven.cause == .alreadyExists)
    }

    /// A desk the report doesn't have is thrown as `noSuchDesk` inside `onDesk`, and comes out with its cause.
    @Test func aDeskTheReportDoesntHave() async {
        let runner = ok()
        let asking = await flow(runner).removeDeskAsking(withDesks(), name: "Loft", ui: ScriptedInteraction(answers: ["yes"]))
        #expect(asking.cause == .noSuchDesk)
        let naming = await flow(runner).nameWindow(withDesks(), desk: "Loft", window: nil, to: .name("api"), ui: ScriptedInteraction())
        #expect(naming.cause == .noSuchDesk)
        #expect(runner.calls.isEmpty)
    }

    // MARK: no-answer

    @Test func aTimeoutIsNoAnswerWithTheSameWords() async throws {
        for wording in [DeskFormat.Wording.terminal, .window] {
            let f = flow(timesOut(), wording)
            let results = [
                await f.newDesk(ready(), request: NewDeskRequest(name: "Loft", folder: "/x"), ui: ScriptedInteraction()),
                await f.removeDesk(ready(), name: "Loft", kill: true, ui: ScriptedInteraction()),
                await f.renameDesk(ready(), from: "Loft", to: "Den", ui: ScriptedInteraction()),
                await f.newWindow(ready(), desk: "Loft", ui: ScriptedInteraction()),
                await f.nameWindow(withDesks(), desk: "website", window: "@2", to: .name("api"), ui: ScriptedInteraction()),
            ]
            for result in results {
                #expect(result.cause == .noAnswer)
                #expect(result.reason == HostCommands.noAnswer)
            }
            let cloned = await f.newDesk(ready(), request: try clone(), ui: QuietInteraction())
            #expect(cloned.cause == .noAnswer)
            #expect(cloned.reason == HostCommands.noAnswer)
        }
    }

    // MARK: failed, everywhere else

    @Test func aBadFirstWindowName() async {   // DeskFlow newDesk, the first window's rule
        let request = NewDeskRequest(name: "Loft", folder: "/x", firstWindow: .named("a\tb"))
        let result = await flow(ok()).newDesk(ready(), request: request, ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == WindowName.problem("a\tb"))
    }

    @Test func noFolderChosen() async {   // DeskFlow newDesk, three empty answers for the folder
        let result = await flow(ok()).newDesk(ready(version: "0.11.0"), request: NewDeskRequest(name: "Loft"),
                                              ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == "No folder was chosen, so MacMosh stopped.")
    }

    @Test func cloneWithACommand() async {   // DeskFlow clone, the command or keep check
        let runner = ok()
        let request = NewDeskRequest(name: "Loft", command: "ls", clone: "git@example.com:alex/loft.git")
        let result = await flow(runner).newDesk(ready(), request: request, ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == DeskUsageError.cloneWithCommand.description)
        #expect(runner.calls.isEmpty)
    }

    @Test func cloneWithARefusedAddress() async throws {   // DeskFlow clone, the address
        let result = await flow(ok()).newDesk(ready(), request: try clone("-Loft"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == RepositoryAddress.problem("-Loft"))
    }

    @Test func cloneWithNoNameFromTheAddress() async throws {   // DeskFlow clone, no name from the address
        let result = await flow(ok()).newDesk(ready(), request: try clone("alex@example.com:.git"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == DeskFormat.noNameFromAddress(attic))
    }

    @Test func cloneWithARefusedFolder() async throws {   // DeskFlow clone, the folder's rule
        let result = await flow(ok()).newDesk(ready(), request: try clone(folder: "~/Development/../Loft"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == "A folder can't have . or .. as one of its parts.")
    }

    @Test func cloneWithABadFirstWindowName() async throws {   // DeskFlow clone, the first window's rule
        let result = await flow(ok()).newDesk(ready(), request: try clone(windowName: "a\tb"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == WindowName.problem("a\tb"))
    }

    @Test func namingAWindowNotByItsId() async {   // DeskFlow nameWindow, the window's id
        let result = await flow(ok()).nameWindow(withDesks(), desk: "website", window: "2", to: .name("api"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == DeskFormat.windowByID)
    }

    @Test func aBadWindowName() async {   // DeskFlow nameWindow, the name's rule
        let result = await flow(ok()).nameWindow(withDesks(), desk: "website", window: "@2", to: .name("a\tb"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == WindowName.problem("a\tb"))
    }

    @Test func aWindowThatClosed() async {   // DeskFlow nameWindow, the closed window
        let result = await flow(ends(4, "That window has closed.\n")).nameWindow(withDesks(), desk: "website", window: "@2",
                                                                                 to: .name("api"), ui: ScriptedInteraction())
        #expect(result.cause == .failed)
        #expect(result.reason == "That window has closed.")
    }

    /// The stops after a question that leave everything as it was.
    @Test func theStopsAfterAQuestion() async {
        let f = flow(ok())
        let results = [
            // Remove: anything but yes.
            await f.removeDeskAsking(withDesks(), name: "website", ui: ScriptedInteraction(answers: ["no"])),
            // Rename: an empty new name.
            await f.renameDesk(withDesks(), from: "website", to: nil, ui: ScriptedInteraction()),
            // Rename: three names that break the rule.
            await f.renameDesk(withDesks(), from: "website", to: nil, ui: ScriptedInteraction(answers: ["a b", "a b", "a b"])),
            // New desk: three names that break the rule.
            await f.newDesk(ready(), request: NewDeskRequest(folder: "/x"), ui: ScriptedInteraction(answers: ["a b", "a b", "a b"])),
            // New desk: end of input at the first window's name.
            await f.newDesk(ready(), request: NewDeskRequest(name: "Loft"), ui: ScriptedInteraction()),
            // Name a window: an empty answer for which window.
            await f.nameWindow(withDesks(), desk: "website", window: nil, to: .name("api"), ui: ScriptedInteraction()),
            // Name a window: end of input at the name.
            await f.nameWindow(withDesks(), desk: "website", window: "@2", to: nil, ui: ScriptedInteraction()),
        ]
        for result in results {
            #expect(result.code == 1)
            #expect(result.cause == .failed, "\(result.reason ?? "")")
        }
    }

    // MARK: success

    @Test func successHasNoCause() async {
        let f = flow(ok())
        let results = [
            await f.newDesk(ready(), request: NewDeskRequest(name: "Loft", folder: "/x"), ui: ScriptedInteraction()),
            await f.removeDesk(ready(), name: "Loft", kill: true, ui: ScriptedInteraction()),
            await f.renameDesk(ready(), from: "Loft", to: "Den", ui: ScriptedInteraction()),
            await f.newWindow(ready(), desk: "Loft", ui: ScriptedInteraction()),
            await f.folders(ready(atticWithProjects)),
        ]
        for result in results {
            #expect(result.code == 0)
            #expect(result.cause == nil)
        }
    }
}
