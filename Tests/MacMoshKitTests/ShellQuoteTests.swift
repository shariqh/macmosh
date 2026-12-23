import Foundation
import Testing
@testable import MacMoshKit

@Suite struct ShellQuoteTests {
    @Test func plainTextIsLeftBare() {
        #expect(ShellQuote.posix("plain") == "plain")
        #expect(ShellQuote.posix("a/b-c.d:e,f=g+h%i@j") == "a/b-c.d:e,f=g+h%i@j")
    }

    @Test func emptyTextBecomesTwoQuotes() {
        #expect(ShellQuote.posix("") == "''")
    }

    @Test func singleQuoteIsClosedEscapedAndReopened() {
        #expect(ShellQuote.posix("it's") == #"'it'\''s'"#)
    }

    @Test func spacesAndShellCharactersAreQuoted() {
        #expect(ShellQuote.posix("a b") == "'a b'")
        #expect(ShellQuote.posix("$HOME") == "'$HOME'")
        #expect(ShellQuote.posix("é") == "'é'")
        #expect(ShellQuote.posix("~") == "'~'")
    }

    // Issue #148: a backslash is written outside the quotes, the way a single quote already is, because the
    // issue says fish reads one inside single quotes as the start of an escape (unverified).
    @Test func backslashIsClosedEscapedAndReopened() {
        #expect(ShellQuote.posix(#"a\b"#) == #"'a'\\'b'"#)
        #expect(ShellQuote.posix(#"a\"#) == #"'a'\\''"#)
        #expect(ShellQuote.posix(#"\'"#) == #"''\\''\'''"#)
        #expect(ShellQuote.posix(#"a\'b"#) == #"'a'\\''\''b'"#)
    }

    /// Texts with backslashes and single quotes in every position, and the shell's other special characters.
    static let awkwardTexts: [String] = [
        "", "plain", "a b", "it's", "'", "''", #"\"#, #"\\"#, #"a\b"#, #"a\"#, #"\a"#, #"\'"#, #"'\"#,
        #"a\'b"#, #"a\\'b"#, #"echo '\' \\ done"#, "say \"hi\"", #"say \"hi\""#, "$HOME", #"\$HOME"#,
        "`id`", "a;b|c&d", "é ☕", #"C:\Users\alex"#, "-n", "\\\u{301}",
    ]

    @Test(arguments: awkwardTexts)
    func shComesBackWithTheSameText(_ s: String) async {
        let r = await ProcessRunner().run("/bin/sh", ["-c", "printf %s " + ShellQuote.posix(s)],
                                          environment: [:], stdin: nil, timeout: .seconds(5))
        // An exit code of -1 is a child the runner stopped: its end was not collected within the 5 s (issue #441).
        #expect(r.exitCode == 0 && r.stdout == s, "exit \(r.exitCode), timedOut \(r.timedOut), stderr: \(r.stderr)")
    }

    /// The issue's description of fish is that inside single quotes only a backslash or a quote reads
    /// differently from a POSIX shell (unverified), so no single-quoted part of the result holds a backslash.
    @Test(arguments: awkwardTexts)
    func noSingleQuotedPartHoldsABackslash(_ s: String) {
        #expect(!Self.singleQuotedParts(of: ShellQuote.posix(s)).contains { $0.unicodeScalars.contains("\\") })
    }

    /// The board's debug stand-in for ssh splits the remote string back into the same words, a combining mark
    /// after a backslash included.
    @Test(arguments: awkwardTexts)
    func theSampleStandInSplitsItBack(_ s: String) {
        #expect(SampleSSH.split(ShellQuote.join([s, "x"])) == [s, "x"])
    }

    /// The parts of `quoted` between single quotes, read the POSIX way: outside quotes a backslash takes the next
    /// character as it is.
    static func singleQuotedParts(of quoted: String) -> [String] {
        var parts: [String] = []
        var part = ""
        var inQuotes = false
        var escaped = false
        for c in quoted.unicodeScalars {
            if escaped { escaped = false }
            else if inQuotes {
                if c == "'" { parts.append(part); part = ""; inQuotes = false } else { part.unicodeScalars.append(c) }
            } else if c == "'" { inQuotes = true }
            else if c == "\\" { escaped = true }
        }
        return parts
    }

    @Test func joinQuotesEachArgument() {
        #expect(ShellQuote.join(["a b", "c"]) == "'a b' c")
        #expect(ShellQuote.join([]) == "")
    }
}
