import Foundation
import Testing
@testable import MacMoshKit

/// Issue #243: the window's New desk form and the menu's New desk… questions, given the same choices, send the
/// remote Mac the same `desk-new` call. A folder picked from the projects folder's list, the desk named after it,
/// the first window named after the desk, no command, comes back after a restart; a script of 0.13.1, which can
/// name the first window.
@Suite struct NewDeskBothWaysTests {
    private static let attic = Workhorse.sample(id: "attic", name: "Attic", user: "alex", projectsFolder: "~/Development")

    private static func checked() -> CheckResult {
        var status = HostStatus.sampleReady
        status.scriptVersion = "0.13.1"
        return .sample(.ready(signIns: true), workhorse: attic, status: status, answeredAt: "192.168.1.20")
    }

    /// Lists one folder, Den, and makes any desk.
    private static func runner() -> FakeRunner {
        FakeRunner { argv in
            argv.last?.hasSuffix("macmosh-host folders '~/Development'") == true ? FakeRunner.ok("Den\n") : FakeRunner.ok()
        }
    }

    private static func deskNew(_ runner: FakeRunner) -> [String] {
        runner.calls.compactMap(\.argv.last).filter { $0.contains(" desk-new ") }
    }

    @Test func theWindowAndTheTabSendTheSameCall() async throws {
        var form = NewDeskForm(check: Self.checked(), saved: Self.attic)
        form.folders = .listed(["Den"])
        form.choose("Den")
        #expect(form.name == "Den" && form.windowSameAsDesk && form.comesBack && form.command.isEmpty)
        let request = try #require(form.request)
        let window = Self.runner()
        let made = await DeskFlow(commands: HostCommands(runner: window, paths: .test), wording: .window)
            .newDesk(Self.checked(), request: request, ui: QuietInteraction())
        #expect(made.code == 0)

        // `macmosh desk new attic`: the name typed, Enter for the first window, 1 for Den, Enter for no command.
        let asked = try NewDeskRequest.fromFlags(name: nil, folder: nil, reopen: false, noReopen: false, keep: false,
                                                 permanent: false, command: nil)
        let tab = Self.runner()
        let ui = ScriptedInteraction(answers: ["Den", "", "1", ""])
        let typed = await DeskFlow(commands: HostCommands(runner: tab, paths: .test))
            .newDesk(Self.checked(), request: asked, ui: ui)
        #expect(typed.code == 0, "\(ui.said)")

        let expected = "~/.macmosh/macmosh-host desk-new Den '~/Development/Den' --reopen --window-name Den"
        #expect(Self.deskNew(window) == [expected])
        #expect(Self.deskNew(tab) == [expected])
    }
}
