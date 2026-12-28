import Foundation
import Testing
@testable import MacMoshKit

/// `macmosh mcp`'s words when a person runs it by hand, the path they name, and the protocol lines it writes
/// (issue #99 part 2, design 4).
@Suite struct McpHintTests {
    @Test func theHintSaysHowToConnectClaudeCode() {
        #expect(McpHint.text(path: "/Applications/MacMosh.app/Contents/Helpers/macmosh") ==
            "An AI agent starts this command. To connect Claude Code, run:\n  claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp")
    }

    @Test func aPathWithASpaceIsInSingleQuotes() {
        #expect(McpHint.text(path: "/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh")
            .hasSuffix("-- '/Users/alex/Apps/Mac Mosh.app/Contents/Helpers/macmosh' mcp"))
    }

    @Test func theHintNamesThePathItWasStartedBy() {
        let app = "/Applications/MacMosh.app/Contents/Helpers/macmosh"
        #expect(McpHint.ownPath(argv0: "/opt/homebrew/bin/macmosh", findOnPath: { _ in nil }, executablePath: { app }) == "/opt/homebrew/bin/macmosh")
        #expect(McpHint.ownPath(argv0: "macmosh", findOnPath: { _ in "/opt/homebrew/bin/macmosh" }, executablePath: { app }) == "/opt/homebrew/bin/macmosh")
        #expect(McpHint.ownPath(argv0: "macmosh", findOnPath: { _ in nil }, executablePath: { app }) == app)
        #expect(McpHint.ownPath(argv0: "./macmosh", findOnPath: { _ in nil }, executablePath: { app }) == app)
    }

    @Test func aLineIsWrittenWithItsNewline() async throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        let reader = pipe.fileHandleForReading
        let wrote = try await runOnOwnThread {
            let ok = ProtocolOutput.write("{}", to: writer.fileDescriptor)
            try writer.close()
            return ok
        }
        let read = try await runOnOwnThread { try reader.readToEnd() ?? Data() }
        withExtendedLifetime(pipe) {}
        #expect(wrote)
        #expect(String(decoding: read, as: UTF8.self) == "{}\n")
    }

    @Test func aWriteToAClosedPipeIsFalse() async throws {
        // With F_SETNOSIGPIPE on the write end, a write with no reader fails with EPIPE instead of raising SIGPIPE,
        // as `takeOverStandardOutput` sets it on the protocol descriptor (ProcessRunner.swift's feed does the same).
        let pipe = Pipe()
        try pipe.fileHandleForReading.close()
        let fd = pipe.fileHandleForWriting.fileDescriptor
        #expect(fcntl(fd, F_SETNOSIGPIPE, 1) == 0)
        let wrote = try await runOnOwnThread { ProtocolOutput.write("{}", to: fd) }
        withExtendedLifetime(pipe) {}
        #expect(!wrote)
    }
}
