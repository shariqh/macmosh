import ArgumentParser
import Dispatch
import Foundation
import MacMoshKit

/// `macmosh mcp`: the MCP server an AI agent starts on the Mac you sit at. It reads requests on standard input and
/// writes one reply per line on standard output (issue #99 part 2, design 4). A person who runs it in a terminal gets
/// the hint that says how to connect Claude Code instead.
struct McpCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mcp",
        abstract: "Start the MCP server an AI agent uses to manage desks. Run by hand, it prints how to connect Claude Code."
    )

    func run() async throws {
        if isatty(STDIN_FILENO) == 1 {
            let path = McpHint.ownPath(argv0: CommandLine.arguments[0],
                                       findOnPath: { ToolFinder.find($0) },
                                       executablePath: { Bundle.main.executablePath })
            printError(McpHint.text(path: path))
            throw ExitCode(1)
        }

        // Protocol lines go to a private copy of standard output; descriptor 1 now points at standard error, so a
        // stray write can't break the stream. A write after the client has gone fails with EPIPE, and `serve` returns.
        let fd = ProtocolOutput.takeOverStandardOutput()
        signal(SIGPIPE, SIG_IGN)

        // Claude Code stops a stdio server with SIGINT, then SIGTERM, then SIGKILL (design S8). Both are ignored and
        // caught by a Dispatch signal source each, which cancels the serve task: the running call's ssh is stopped,
        // nothing more is written, and the command exits 0 (Ruling R12). How a signal source behaves is unverified.
        // `ProcessRunner` sets both back to their defaults in every child, so its SIGTERM still stops an ssh.
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let server = MCPServer(agent: agentActions())
        let serving = Task {
            await server.serve(LineReader.lines(from: STDIN_FILENO), write: { ProtocolOutput.write($0, to: fd) })
        }
        let sources = [SIGINT, SIGTERM].map { number in
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { serving.cancel() }
            source.resume()
            return source
        }
        await serving.value
        for source in sources { source.cancel() }
    }
}
