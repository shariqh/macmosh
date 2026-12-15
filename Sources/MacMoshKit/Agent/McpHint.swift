import Foundation

/// What `macmosh mcp` prints when a person starts it in a terminal (issue #99, design 4). An agent client starts the
/// command and talks to it over standard input and output; a person would only see it wait. So it names who starts it
/// and gives the line that connects Claude Code to this very copy. `--scope user` registers it for every project, and
/// what follows `--` reaches the server untouched (S9, https://code.claude.com/docs/en/mcp.md, read on 14 December 2026).
public enum McpHint {
    public static func text(path: String) -> String {
        "An AI agent starts this command. To connect Claude Code, run:\n"
            + "  claude mcp add --transport stdio --scope user macmosh -- \(ShellQuote.posix(path)) mcp"
    }

    /// The path the command was started by, for the hint. A full path is kept as given, a link included, so a person
    /// who started it through a link registers the link. A bare name is looked up as the shell found it, with `find`.
    /// Anything else, or a name `find` can't place, is the program's own path, which `executablePath` gives.
    public static func ownPath(argument0: String, executablePath: String?, find: (String) -> String?) -> String {
        if argument0.hasPrefix("/") { return argument0 }
        if !argument0.contains("/"), let found = find(argument0) { return found }
        return executablePath ?? argument0
    }
}
