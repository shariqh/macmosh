import Foundation
import Testing
@testable import MacMoshKit

/// The real terminal `Interaction`. `macmosh screen` also runs with no terminal, for the menu's and the
/// window's Share screen and Log in…, and then the app shows only the last line of standard error when it
/// fails (`MenuActionRunner`). So with no terminal its words, the reason for a failure among them, go
/// there (issue #293).
@Suite struct TerminalInteractionTests {
    @Test func withNoTerminalACommandTheAppRunsSaysItOnStandardError() {
        #expect(TerminalInteraction.forCommandTheAppRuns(standardInputIsTerminal: false).descriptor == STDERR_FILENO)
    }

    @Test func inATerminalNothingChanges() {
        #expect(TerminalInteraction.forCommandTheAppRuns(standardInputIsTerminal: true).descriptor == STDOUT_FILENO)
        #expect(TerminalInteraction().descriptor == STDOUT_FILENO)
    }

    /// `say` only, not `finish`: `finish` waits for a key whenever the test's own standard input is a terminal.
    @Test func whatIsSaidIsWrittenWhereItPoints() throws {
        let pipe = Pipe()
        let ui = TerminalInteraction(descriptor: pipe.fileHandleForWriting.fileDescriptor)
        ui.say("Screen Sharing didn't open.")
        try pipe.fileHandleForWriting.close()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(text == "Screen Sharing didn't open.\n")
    }
}
