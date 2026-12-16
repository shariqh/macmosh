import Foundation

public enum TabCommandError: Error, Equatable {
    /// An argument is empty or has a character outside `A-Z a-z 0-9 @ % + = : , . / _ -`; or MacMosh's own
    /// path is empty or has a control character, such as a line break.
    case unsafeArgument(String)
}

/// What a terminal tab runs: MacMosh's own path, then its arguments.
///
/// Every argument must match `^[A-Za-z0-9@%+=:,./_-]+$`. Workhorse ids, desk names and `user@address`
/// all fit, so an argument never needs quoting, whether the line goes into an AppleScript argument or a file.
/// The path is where the app is, which the person chose: `MacMosh 2.app`, or a folder with a space in its name
/// (issue #298). It may hold any character but a control character, and the line puts it in single quotes
/// when it isn't plain.
public struct TabCommand: Sendable, Equatable {
    public let argv: [String]

    public init(macmoshPath: String, arguments: [String]) throws {
        guard Self.isCarried(macmoshPath) else { throw TabCommandError.unsafeArgument(macmoshPath) }
        for element in arguments where !Self.isSafe(element) {
            throw TabCommandError.unsafeArgument(element)
        }
        self.argv = [macmoshPath] + arguments
    }

    /// `argv` joined with single spaces, each element that isn't plain quoted by `ShellQuote.posix`. The line
    /// goes to a shell: the command file's is `/bin/sh`; Terminal's dictionary says `do script` "Runs a UNIX
    /// shell script or command." (Terminal.sdef) and iTerm2's calls `command` "Shell command to run"
    /// (iTerm2.sdef, 3.7.9). How either terminal splits the line is unverified. Text in single quotes is read
    /// as it stands (bash(1), QUOTING), and zsh does no history expansion of a `!` in them (zshexpn(1),
    /// HISTORY EXPANSION).
    public var line: String {
        argv.map { Self.isSafe($0) ? $0 : ShellQuote.posix($0) }.joined(separator: " ")
    }

    /// Checked one scalar at a time, so a trailing newline can't slip through the way it does
    /// with a `$` in a pattern, and look-alike letters outside ASCII are refused.
    static func isSafe(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "A"..."Z", "a"..."z", "0"..."9": return true
            case "@", "%", "+", "=", ":", ",", ".", "/", "_", "-": return true
            default: return false
            }
        }
    }

    /// A path a tab's one line can carry once quoted: not empty, and no control character, which could end
    /// the line or be read by the terminal.
    static func isCarried(_ path: String) -> Bool {
        !path.isEmpty && !path.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }
}
