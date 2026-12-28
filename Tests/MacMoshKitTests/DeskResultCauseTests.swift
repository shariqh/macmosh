import Foundation
import Testing
@testable import MacMoshKit

/// Why a desk command failed, for programs (issue #99, design 1): each cause's exit code, each error's cause, and one
/// check per failure site of `DeskFlow`, so a new site without a cause is noticed in review.
private let attic = Workhorse.sample(id: "attic", name: "Attic")

/// Attic Ready, with the report of the menu design's example (website: three windows; blog: one) from a script of
/// that version.
private func ready(_ version: String = "0.14.0", workhorse: Workhorse = attic) -> CheckResult {
    .sample(.ready(signIns: true), workhorse: workhorse, status: windowsReport(version: version), answeredAt: "192.168.1.20")
}

private let locked = CheckResult.sample(.locked, workhorse: attic, status: windowsReport(version: "0.14.0"))

private func flow(_ runner: CommandRunner) -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: runner, paths: .test))
}

private func ends(_ code: Int32, _ stderr: String = "") -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: code, stdout: "", stderr: stderr, timedOut: false) }
}

private let timesOut = FakeRunner { _ in CommandResult(exitCode: -1, stdout: "", stderr: "", timedOut: true) }

private let address = "git@example.com:alex/garden.git"

private func given(_ name: String = "loft", folder: String? = "~/Development/loft",
                   firstWindow: FirstWindow? = nil, command: String? = nil, clone: String? = nil) -> NewDeskRequest {
    NewDeskRequest(name: name, folder: folder, command: command, firstWindow: firstWindow, clone: clone)
}

@Suite struct DeskResultCauseTests {
    @Test func everyCauseHasItsExitCode() {
        #expect(DeskFailure.allCases.map { "\($0.rawValue)=\($0.exitCode)" } == [
            "unknown-mac=12", "ambiguous-mac=14", "settings-unreadable=15", "not-ready=10", "bad-name=13",
            "bad-input=6", "needs-newer-script=16", "nobody-logged-in=3", "another-account-at-screen=3",
            "no-such-desk=4", "server-did-not-start=5", "already-exists=7", "folder-exists=8", "git-missing=9",
            "no-answer=11", "failed=1"])
    }

    @Test(arguments: [(HostCommandError.badInput, DeskFailure.badInput), (.alreadyExists, .alreadyExists),
                      (.noSuchDesk, .noSuchDesk), (.noProjectsFolder, .failed), (.nobodyLoggedIn, .nobodyLoggedIn),
                      (.anotherAccountAtScreen, .anotherAccountAtScreen), (.serverDidNotStart, .serverDidNotStart),
                      (.folderExists, .folderExists), (.gitMissing, .gitMissing), (.noAnswer, .noAnswer),
                      (.failed(exitCode: 255, message: "x"), .failed)])
    func eachHostErrorHasItsCause(error: HostCommandError, cause: DeskFailure) {
        #expect(DeskFailure(error) == cause)
    }

    @Test func eachStoreErrorHasItsCause() {
        #expect(DeskFailure(StoreError.notFound("Shed")) == .unknownMac)
        #expect(DeskFailure(StoreError.ambiguous("Attic")) == .ambiguousMac)
        #expect(DeskFailure(StoreError.unreadable("x")) == .settingsUnreadable)
        #expect(DeskFailure(StoreError.newerVersion(9)) == .settingsUnreadable)
        #expect(DeskFailure(WindowNameError.windowClosed) == .failed)
    }

    /// `gate` (DeskFlow.swift:137, :204, :395, :419): every desk command stops before any ssh.
    @Test func aMacThatIsNotReadyIsNotReady() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let f = flow(runner)
        let ui = ScriptedInteraction()
        let results: [(String, DeskResult)] = [
            ("newDesk", await f.newDesk(locked, request: given(), ui: ui)),
            ("clone", await f.newDesk(locked, request: given(clone: address), ui: ui)),
            ("renameDesk", await f.renameDesk(locked, from: "website", to: "den", ui: ui)),
            ("removeDesk", await f.removeDesk(locked, name: "website", kill: true, ui: ui)),
            ("removeDeskAsking", await f.removeDeskAsking(locked, name: "website", ui: ui)),
            ("newWindow", await f.newWindow(locked, desk: "website", ui: ui)),
            ("nameWindow", await f.nameWindow(locked, desk: "website", window: "@2", to: .name("api"), ui: ui)),
            ("folders", await f.folders(locked)),
        ]
        for (label, result) in results {
            #expect(result.code == 1 && result.cause == .notReady, "\(label)")
        }
        #expect(runner.calls.isEmpty)
        #expect(ui.asked.isEmpty)
    }

    /// The desk-name rule (:145 the new desk's name, :220 clone's, :291 rename's new name, :422 `onDesk`'s own check).
    @Test func aBadDeskNameIsBadName() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let f = flow(runner)
        let results: [(String, DeskResult)] = [
            ("newDesk", await f.newDesk(ready(), request: given("bad name"), ui: ScriptedInteraction())),
            ("clone", await f.newDesk(ready(), request: given("bad name", folder: nil, clone: address), ui: ScriptedInteraction())),
            ("rename", await f.renameDesk(ready(), from: "website", to: "bad name", ui: ScriptedInteraction())),
            ("removeDesk", await f.removeDesk(ready(), name: "bad name", kill: true, ui: ScriptedInteraction())),
        ]
        for (label, result) in results {
            #expect(result.cause == .badName && result.reason == DeskFormat.nameRule, "\(label)")
        }
        #expect(runner.calls.isEmpty)
    }

    /// The script-version guards (:159 the first window's name, :210 clone, :325 naming a window).
    @Test func anOlderScriptIsNeedsNewerScript() async {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let f = flow(runner)
        let window = await f.newDesk(ready("0.11.0"), request: given(firstWindow: .named("api")), ui: ScriptedInteraction())
        #expect(window.cause == .needsNewerScript)
        #expect(window.reason == DeskFormat.firstWindowNeedsNewerScript(attic, version: "0.11.0", for: .terminal))
        let clone = await f.newDesk(ready("0.13.0"), request: given(folder: nil, clone: address), ui: ScriptedInteraction())
        #expect(clone.cause == .needsNewerScript)
        #expect(clone.reason == DeskFormat.cloneNeedsNewerScript(attic, version: "0.13.0", for: .terminal))
        let named = await f.nameWindow(ready("0.10.0"), desk: "website", window: "@2", to: .name("api"), ui: ScriptedInteraction())
        #expect(named.cause == .needsNewerScript)
        #expect(named.reason == DeskFormat.nameWindowNeedsNewerScript(attic, version: "0.10.0", for: .terminal))
        #expect(runner.calls.isEmpty)
    }

    /// The catches that turn a thrown error into words (:192, :243, :402, :429) go through `DeskFailure(error)`.
    @Test func theCatchesGoThroughDeskFailure() async {
        let made = await flow(ends(7)).newDesk(ready(), request: given(), ui: ScriptedInteraction())
        #expect(made.cause == .alreadyExists)
        let cloned = await flow(ends(8)).newDesk(ready(), request: given(folder: nil, clone: address), ui: ScriptedInteraction())
        #expect(cloned.cause == .folderExists && cloned.refusal == .folderExists)
        let projects = Workhorse.sample(id: "attic", name: "Attic", projectsFolder: "~/Development")
        let listed = await flow(timesOut).folders(ready(workhorse: projects))
        #expect(listed.cause == .noAnswer && listed.reason == HostCommands.noAnswer)
        let added = await flow(ends(4)).newWindow(ready(), desk: "website", ui: ScriptedInteraction())
        #expect(added.cause == .noSuchDesk)
    }

    /// A window name the caller gave, refused before anything is sent (the first window's name, clone's first window,
    /// naming a window): the caller's own argument, so `bad-input`, in the same words, with the same plain exit 1.
    @Test func aRefusedWindowNameIsBadInput() async {
        let ok = FakeRunner { _ in FakeRunner.ok() }
        let f = flow(ok)
        let results: [(String, DeskResult)] = [
            ("newDesk", await f.newDesk(ready(), request: given(firstWindow: .named("a#b")), ui: ScriptedInteraction())),
            ("clone", await f.newDesk(ready(), request: given(folder: nil, firstWindow: .named("a#b"), clone: address),
                                      ui: ScriptedInteraction())),
            ("nameWindow", await f.nameWindow(ready(), desk: "website", window: "@2", to: .name("a#b"),
                                              ui: ScriptedInteraction())),
        ]
        for (site, result) in results {
            #expect(result.code == 1 && result.cause == .badInput, "\(site)")
            #expect(result.reason == WindowName.problem("a#b")!, "\(site)")
        }
        let empty = await f.newDesk(ready(), request: given(firstWindow: .named("")), ui: ScriptedInteraction())
        #expect(empty.code == 1 && empty.cause == .badInput && empty.reason == "Type a name.")
        #expect(ok.calls.isEmpty)
    }

    /// Every other site, each checked by its own words so the test is sure it reached that site.
    @Test func everythingElseIsFailed() async {
        let ok = FakeRunner { _ in FakeRunner.ok() }
        let f = flow(ok)
        var noIDs = windowsReport(version: "0.11.0")
        for i in noIDs.desks[0].windows.indices { noIDs.desks[0].windows[i].id = nil }
        let withoutIDs = CheckResult.sample(.ready(signIns: true), workhorse: attic, status: noIDs, answeredAt: "192.168.1.20")
        let threeTimes = "That wasn't a window name three times, so MacMosh stopped. \(WindowName.rule)"

        let results: [(String, DeskResult, String)] = [
            (":178", await f.newDesk(ready(), request: given(folder: nil), ui: ScriptedInteraction(answers: [""])),
             "No folder was chosen, so MacMosh stopped."),
            (":212", await f.newDesk(ready(), request: given(folder: nil, command: "ls", clone: address), ui: ScriptedInteraction()),
             DeskUsageError.cloneWithCommand.description),
            (":214", await f.newDesk(ready(), request: given(folder: nil, clone: "https://alex:token@example.com/alex/garden.git"),
                                     ui: ScriptedInteraction()),
             RepositoryAddress.Words.userInHTTPS),
            (":218", await f.newDesk(ready(), request: NewDeskRequest(clone: "alex@den.local:.git"), ui: ScriptedInteraction()),
             DeskFormat.noNameFromAddress(attic)),
            (":230", await f.newDesk(ready(), request: given(folder: "~/Development/../plot", clone: address), ui: ScriptedInteraction()),
             "A folder can't have . or .. as one of its parts."),
            (":278", await f.removeDeskAsking(ready(), name: "website", ui: ScriptedInteraction(answers: ["no"])),
             "Nothing was removed."),
            (":327", await f.nameWindow(ready(), desk: "website", window: "x", to: .name("api"), ui: ScriptedInteraction()),
             DeskFormat.windowByID),
            (":350", await flow(ends(4, "That window has closed.\n")).nameWindow(ready(), desk: "website", window: "@2",
                                                                               to: .name("api"), ui: ScriptedInteraction()),
             DeskFormat.windowClosed),
            (":360", await f.nameWindow(withoutIDs, desk: "website", window: nil, to: nil, ui: ScriptedInteraction()),
             DeskFormat.noWindowIDs(DeskName("website")!, on: attic)),
            (":366", await f.nameWindow(ready(), desk: "website", window: nil, to: nil, ui: ScriptedInteraction(answers: [""])),
             DeskFormat.nothingChanged),
            (":374", await f.nameWindow(ready(), desk: "website", window: nil, to: nil,
                                        ui: ScriptedInteraction(answers: ["7", "8", "x"])),
             "That wasn't a window's number three times, so MacMosh stopped."),
            (":383", await f.nameWindow(ready(), desk: "blog", window: nil, to: nil, ui: ScriptedInteraction()),
             DeskFormat.nothingChanged),
            (":388", await f.nameWindow(ready(), desk: "website", window: nil, to: nil,
                                        ui: ScriptedInteraction(answers: ["1", "a#b", " lead", "--auto"])),
             threeTimes),
            (":438", await f.renameDesk(ready(), from: "website", to: nil, ui: ScriptedInteraction(answers: [""])),
             "Nothing was changed."),
            (":443", await f.renameDesk(ready(), from: "website", to: nil, ui: ScriptedInteraction(answers: ["a b", "c d", "e f"])),
             "That wasn't a desk name three times, so MacMosh stopped. \(DeskFormat.nameRule)"),
            (":455", await f.newDesk(ready(), request: NewDeskRequest(), ui: ScriptedInteraction(answers: ["a b", "c d", "e f"])),
             "That wasn't a desk name three times, so MacMosh stopped. \(DeskFormat.nameRule)"),
            (":480", await f.newDesk(ready(), request: given(folder: nil), ui: ScriptedInteraction()),
             "No desk was made."),
            (":490", await f.newDesk(ready(), request: given(folder: nil), ui: ScriptedInteraction(answers: ["a#b", " lead", "-x"])),
             threeTimes),
        ]
        for (site, result, reason) in results {
            #expect(result.code == 1 && result.cause == .failed, "\(site)")
            #expect(result.reason == reason, "\(site)")
        }
        #expect(ok.calls.isEmpty)
    }

    @Test func theReasonWordsAreUnchanged() async {
        let result = await flow(ends(7)).newDesk(ready(), request: given(), ui: ScriptedInteraction())
        #expect(result == .failure(DeskFormat.message(HostCommandError.alreadyExists, workhorse: attic)))
        #expect(result.reason == DeskFormat.message(HostCommandError.alreadyExists, workhorse: attic))
    }

    @Test func equalityLeavesTheCauseOut() {
        #expect(DeskResult.failure("x", cause: .noAnswer) == .failure("x"))
        #expect(DeskResult.failure("x").cause == .failed)
        #expect(DeskResult.success.cause == nil)
    }
}
