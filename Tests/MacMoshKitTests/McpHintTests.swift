import Foundation
import Testing
@testable import MacMoshKit

/// What `macmosh mcp` prints when a person starts it in a terminal instead of an agent (issue #99, design 4): the line
/// that connects Claude Code, with the path the command was started by.
@Suite struct McpHintTests {
    @Test func theHintSaysWhoStartsTheCommandAndHowToConnectClaudeCode() {
        #expect(McpHint.text(path: "/Applications/MacMosh.app/Contents/Helpers/macmosh") == """
            An AI agent starts this command. To connect Claude Code, run:
              claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp
            """)
    }

    @Test func aPathWithASpaceIsQuoted() {
        #expect(McpHint.text(path: "/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh").hasSuffix(
            "\n  claude mcp add --transport stdio --scope user macmosh -- '/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh' mcp"))
    }

    // MARK: the path

    @Test func aFullPathIsKeptAsGiven() {
        // A link, such as the one a cask makes, is not followed: the hint names the path the person typed.
        let path = McpHint.ownPath(argument0: "/opt/homebrew/bin/macmosh",
                                   executablePath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                   find: { _ in Issue.record("a full path is not looked up"); return nil })
        #expect(path == "/opt/homebrew/bin/macmosh")
    }

    @Test func aBareNameIsFoundOnThePath() {
        var looked: [String] = []
        let path = McpHint.ownPath(argument0: "macmosh", executablePath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                   find: { looked.append($0); return "/opt/homebrew/bin/macmosh" })
        #expect(path == "/opt/homebrew/bin/macmosh")
        #expect(looked == ["macmosh"])
    }

    @Test func aBareNameThatIsNotOnThePathFallsBackToTheProgramsOwnPath() {
        let path = McpHint.ownPath(argument0: "macmosh", executablePath: "/Applications/MacMosh.app/Contents/Helpers/macmosh",
                                   find: { _ in nil })
        #expect(path == "/Applications/MacMosh.app/Contents/Helpers/macmosh")
    }

    @Test func aRelativePathBecomesTheProgramsOwnPath() {
        let path = McpHint.ownPath(argument0: ".build/debug/macmosh", executablePath: "/Users/alex/macmosh/.build/debug/macmosh",
                                   find: { _ in Issue.record("a relative path is not looked up"); return nil })
        #expect(path == "/Users/alex/macmosh/.build/debug/macmosh")
    }

    @Test func withNothingBetterTheNameItWasStartedByIsKept() {
        #expect(McpHint.ownPath(argument0: "./macmosh", executablePath: nil, find: { _ in nil }) == "./macmosh")
    }
}
