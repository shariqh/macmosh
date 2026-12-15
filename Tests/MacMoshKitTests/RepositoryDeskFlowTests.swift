import Foundation
import Testing
@testable import MacMoshKit

/// Attic, with ~/Development saved as its projects folder.
private let attic = Workhorse.sample(id: "attic", name: "Attic", user: "alex", projectsFolder: "~/Development")

/// Attic Ready, from a script of that version, with no desks.
private func ready(version: String = "0.14.0") -> CheckResult {
    var status = HostStatus.sampleReady
    status.scriptVersion = version
    return .sample(.ready(signIns: true), workhorse: attic, status: status, answeredAt: "192.168.1.20")
}

private func flow(_ runner: CommandRunner, wording: DeskFormat.Wording = .terminal) -> DeskFlow {
    DeskFlow(commands: HostCommands(runner: runner, paths: .test), wording: wording)
}

private func ends(_ code: Int32, _ stderr: String = "") -> FakeRunner {
    FakeRunner { _ in CommandResult(exitCode: code, stdout: "", stderr: stderr, timedOut: false) }
}

private func cloneRequest(_ address: String = "git@example.com:alex/garden.git", name: String? = nil,
                          folder: String? = nil) throws -> NewDeskRequest {
    try NewDeskRequest.fromFlags(name: name, folder: folder, reopen: false, noReopen: false, keep: false,
                                 permanent: false, command: nil, clone: address)
}

/// A new desk from a repository through DeskFlow (issue #218, design section 5): the command line's defaults, the
/// version gate, and the sentences of exit codes 8 and 9 in both wordings.
@Suite struct RepositoryDeskFlowTests {
    @Test func theCommandLinesDefaultsAreTheFormsDefaults() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let ui = ScriptedInteraction()
        let result = await flow(runner).newDesk(ready(), request: try cloneRequest(), ui: ui)
        #expect(result.code == 0 && runner.calls.count == 1)
        #expect(runner.calls[0].argv.last?.hasSuffix("desk-new garden '~/Development/garden' --reopen --window-name garden --clone git@example.com:alex/garden.git") == true,
                "\(runner.calls[0].argv.last ?? "")")
        #expect(ui.said == ["Created the desk garden on Attic. The clone is running in it.",
                            "Open it from the menu, or run: macmosh connect attic garden"])
        #expect(ui.asked.isEmpty)
    }

    @Test func anOlderScriptIsRefusedBeforeAnySSH() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let terminal = await flow(runner).newDesk(ready(version: "0.13.0"), request: try cloneRequest(), ui: ScriptedInteraction())
        #expect(terminal.reason == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has 0.13.0. Update it with: macmosh prepare attic --fix")
        let window = await flow(runner, wording: .window).newDesk(ready(version: "0.13.0"), request: try cloneRequest(), ui: QuietInteraction())
        #expect(window.reason == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has 0.13.0. Run the checklist… on its page to see how to update it.")
        #expect(runner.calls.isEmpty)
    }

    @Test func aRefusedAddressIsRefusedBeforeAnySSH() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let result = await flow(runner).newDesk(ready(), request: try cloneRequest("https://alex:token@example.com/alex/garden.git"),
                                                ui: ScriptedInteraction())
        #expect(result.reason == RepositoryAddress.Words.userInHTTPS && runner.calls.isEmpty)
    }

    @Test func noNameFromTheAddressAsksForOne() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        let result = await flow(runner).newDesk(ready(), request: try cloneRequest("alex@den.local:.git"), ui: ScriptedInteraction())
        #expect(result.reason == "MacMosh can't make a desk name from that address. Give one: macmosh desk new attic <name> --clone <address>")
        #expect(runner.calls.isEmpty)
    }

    @Test func theTwoNewFailuresInBothWordings() async throws {
        func reason(_ runner: FakeRunner, _ wording: DeskFormat.Wording) async throws -> String? {
            await flow(runner, wording: wording).newDesk(ready(), request: try cloneRequest(), ui: QuietInteraction()).reason
        }
        #expect(try await reason(ends(8), .window) == "~/Development/garden is already there on Attic, so nothing was made. Choose another folder, or use New desk… to make a desk in that folder.")
        #expect(try await reason(ends(8), .terminal) == "~/Development/garden is already there on Attic, so nothing was made. Give another folder with --folder, or make a desk in that folder with: macmosh desk new attic garden --folder '~/Development/garden'")
        let old = ends(2, "macmosh-host: unknown option --clone\n")
        #expect(try await reason(old, .window) == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has an older one. Run the checklist… on its page to see how to update it.")
        #expect(try await reason(old, .terminal) == "Making a desk from a repository needs the MacMosh script 0.14.0 or newer, and Attic has an older one. Update it with: macmosh prepare attic --fix")
        let parent = ends(1, "macmosh-host: could not make the folder /Users/alex/Development\n")
        #expect(try await reason(parent, .window) == "Could not make the folder /Users/alex/Development.")
        #expect(try await reason(parent, .terminal) == "Could not make the folder /Users/alex/Development.")
        let git = "git isn't installed on Attic, so nothing was made. At Attic, run xcode-select --install in Terminal to install Apple's command line developer tools, then try again."
        #expect(try await reason(ends(9), .window) == git)
        #expect(try await reason(ends(9), .terminal) == git)
        #expect(try await reason(ends(6), .window) == "Attic didn't accept the address, the name or the folder, so nothing was made.")
        #expect(try await reason(ends(6), .terminal) == "Attic didn't accept that, so nothing was made. A desk name uses letters, digits, - and _ only; the folder must be a full path or start with ~; the address must be one MacMosh takes.")
        #expect(try await reason(ends(7), .window) == "Attic already has a desk with that name. Pick another name.")
    }

    @Test func cloneWithACommandOrKeepIsAUsageError() {
        #expect(throws: DeskUsageError.cloneWithCommand) { try NewDeskRequest.fromFlags(name: nil, folder: nil, reopen: false,
            noReopen: false, keep: false, permanent: false, command: "ls", clone: "git@example.com:alex/garden.git") }
        #expect(throws: DeskUsageError.cloneWithCommand) { try NewDeskRequest.fromFlags(name: nil, folder: nil, reopen: false,
            noReopen: false, keep: true, permanent: false, command: nil, clone: "git@example.com:alex/garden.git") }
        #expect(DeskUsageError.cloneWithCommand.description
            == "--clone can't be used with --command or --keep: the clone runs in the desk's first window, and then it is a plain shell.")
    }

    @Test func anEmptyCloneIsAUsageError() {   // Planner's choice
        for empty in ["", " \n"] {
            #expect(throws: DeskUsageError.cloneEmpty) { try NewDeskRequest.fromFlags(name: nil, folder: nil, reopen: false,
                noReopen: false, keep: false, permanent: false, command: nil, clone: empty) }
        }
        #expect(DeskUsageError.cloneEmpty.description == "--clone needs an address.")
    }

    @Test func theCommandsAddressAndFolderAreCleanedAsTheFormsAre() async throws {
        let runner = FakeRunner { _ in FakeRunner.ok() }
        _ = await flow(runner).newDesk(ready(), request: try cloneRequest(" git@example.com:alex/garden.git\n", folder: "~/Development/plot/ "),
                                       ui: ScriptedInteraction())
        #expect(runner.calls.first?.argv.last?.hasSuffix("desk-new garden '~/Development/plot' --reopen --window-name garden --clone git@example.com:alex/garden.git") == true)
        let dots = FakeRunner { _ in FakeRunner.ok() }
        let refused = await flow(dots).newDesk(ready(), request: try cloneRequest(folder: "~/Development/../plot"), ui: ScriptedInteraction())
        #expect(refused.reason == "A folder can't have . or .. as one of its parts." && dots.calls.isEmpty)
    }

    @Test func theHelpNamesTheCloneOption() {
        #expect(NewDeskRequest.cloneHelp.contains("must not exist yet") && NewDeskRequest.cloneHelp.contains("Not with --command or --keep."))
    }

    @Test func aCloneRequestNeverAsks() throws {
        let r = try NewDeskRequest.fromFlags(name: nil, folder: nil, reopen: false, noReopen: false, keep: false,
                                             permanent: false, command: nil, clone: "git@example.com:alex/garden.git")
        #expect(!r.isInteractive)
    }
}
