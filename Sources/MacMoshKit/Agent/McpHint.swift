import Foundation

/// What `macmosh mcp` prints when a person runs it in a terminal: an AI agent starts it, and this is how to connect
/// Claude Code (issue #99 part 2, design 4).
public enum McpHint {
    /// The hint, with `path` quoted for a POSIX shell so a path with a space can be pasted as it stands.
    public static func text(path: String) -> String {
        "An AI agent starts this command. To connect Claude Code, run:\n"
            + "  claude mcp add --transport stdio --scope user macmosh -- \(ShellQuote.posix(path)) mcp"
    }

    /// The path the command was started by: `argv0` as given when it starts with `/`; a bare name through
    /// `findOnPath`, then `executablePath`; anything else through `executablePath`; `argv0` itself when both give
    /// nil. `ownPath` resolves no links itself, so a command started by a path or a bare name through Homebrew's link
    /// names the link; whether `Bundle.main.executablePath`, which `executablePath` gives, resolves links is
    /// unverified (design 4).
    public static func ownPath(argv0: String, findOnPath: (String) -> String?, executablePath: () -> String?) -> String {
        if argv0.hasPrefix("/") { return argv0 }
        if !argv0.contains("/"), let found = findOnPath(argv0) { return found }
        return executablePath() ?? argv0
    }
}
