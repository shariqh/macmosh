import ArgumentParser
import Darwin
import Foundation
import MacMoshKit

/// `macmosh mcp` (issue #99, design 4): the MCP server an AI agent client starts. It reads one JSON-RPC message per line
/// on standard input and writes each answer as one line on standard output, which carries nothing else (S4). At the end
/// of input it answers what it has read, then exits 0.
struct McpCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mcp",
        abstract: "Let an AI agent manage your desks. The agent starts this command."
    )

    func run() async throws {
        // A person in a terminal would only see it wait for input that never comes.
        if isatty(STDIN_FILENO) == 1 {
            printError(McpHint.text(path: McpHint.ownPath(argument0: CommandLine.arguments[0],
                                                          executablePath: Bundle.main.executablePath,
                                                          find: { ToolFinder.find($0) })))
            throw ExitCode(1)
        }
        let output = try ProtocolOutput()
        let server = MCPServer(tools: ToolCatalog(actions: agentActions()))
        let serving = Task {
            await server.serve(LineReader(fileDescriptor: STDIN_FILENO).items()) { output.write($0) }
        }
        // The running call is cancelled, which stops its ssh at once (ProcessRunner), and nothing more is written.
        let stops = [SIGINT, SIGTERM].map { number in
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { output.stop(); serving.cancel() }
            source.resume()
            return source
        }
        // SIGINT and SIGTERM are how a client stops the server (S8). An empty handler, not SIG_IGN, keeps their default
        // action away: a caught signal goes back to its default in a child (posix_spawn(2), DESCRIPTION), so ssh can
        // still be stopped with SIGTERM. The Dispatch source hears the signal as well: kqueue's EVFILT_SIGNAL "coexists
        // with the signal() and sigaction() facilities" (kqueue(2)); that Dispatch is built on it is unverified. The
        // sources are listening before the handlers go in, so a signal that comes first still ends the process.
        for number in [SIGINT, SIGTERM] { _ = signal(number) { _ in } }
        await serving.value
        withExtendedLifetime(stops) {}
    }
}

/// Where the protocol lines go: a private copy of standard output. Descriptor 1 itself then points at standard error,
/// so a stray write to standard output lands there and can't break the stream (S4).
private final class ProtocolOutput: @unchecked Sendable {
    private let descriptor: Int32
    private let lock = NSLock()
    private var stopped = false

    init() throws {
        descriptor = dup(STDOUT_FILENO)
        guard descriptor >= 0, dup2(STDERR_FILENO, STDOUT_FILENO) >= 0 else { throw ExitCode(1) }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        // A client that has gone makes a write fail with EPIPE rather than end the process with SIGPIPE, as
        // ProcessRunner does for the pipes it writes to. The children it starts get SIGPIPE's default back.
        _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        _ = signal(SIGPIPE, SIG_IGN)
    }

    /// Writes `text` whole. A client that has gone (EPIPE) ends the server with exit 0.
    func write(_ text: String) {
        lock.withLock {
            guard !stopped else { return }
            let bytes = Array(text.utf8)
            var offset = 0
            while offset < bytes.count {
                let count = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress! + offset, bytes.count - offset) }
                if count > 0 { offset += count; continue }
                if count < 0, errno == EINTR { continue }
                let failure = errno
                if failure == EPIPE { exit(0) }
                printError("macmosh mcp: could not write to the agent: \(String(cString: strerror(failure)))")
                exit(1)
            }
        }
    }

    /// Nothing more is written after this.
    func stop() {
        lock.withLock { stopped = true }
    }
}
