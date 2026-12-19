import Foundation

/// Quotes text so a POSIX shell reads it back exactly as written.
public enum ShellQuote {
    /// Text made only of letters, digits and `@%+=:,./-` stays bare; anything else goes
    /// in single quotes, with each `'` written as `'\''` and each `\` as `'\\'`. Empty text becomes `''`.
    ///
    /// A backslash goes outside the quotes because the remote Mac's login shell reads this text, and fish
    /// reads a backslash inside single quotes as the start of an escape (issue #148). With no backslash and no
    /// quote inside them, fish's single quotes should read like a POSIX shell's. Both claims about fish are
    /// unverified: no run on fish, and not checked against its documentation. `\\` outside the quotes is one
    /// backslash to sh, bash, zsh and csh (RemoteStringTests) and to Perl's `shellwords` (SSHInvocationTests).
    public static func posix(_ s: String) -> String {
        if s.isEmpty { return "''" }
        if s.unicodeScalars.allSatisfy(isBare) { return s }
        var quoted = "'"
        for c in s.unicodeScalars {
            switch c {
            case "'": quoted += #"'\''"#
            case "\\": quoted += #"'\\'"#
            default: quoted.unicodeScalars.append(c)
            }
        }
        return quoted + "'"
    }

    /// Each argument quoted by `posix`, separated by single spaces.
    public static func join(_ argv: [String]) -> String {
        argv.map(posix).joined(separator: " ")
    }

    private static func isBare(_ c: Unicode.Scalar) -> Bool {
        switch c {
        case "a"..."z", "A"..."Z", "0"..."9": true
        case "@", "%", "+", "=", ":", ",", ".", "/", "-": true
        default: false
        }
    }
}
