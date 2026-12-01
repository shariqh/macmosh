import Foundation

/// The address rule of a new desk from a repository (issue #218, design section 8), with the sentences the form and
/// the `macmosh` command show. The workhorse script has the same rule again in bash (`mm_valid_clone_address`), because
/// it never trusts its caller.
///
/// The shapes taken are a subset of `man git-clone`'s GIT URLS (Git 2.54.0): "ssh://[<user>@]<host>[:<port>]/<path-to-git-repo>",
/// "http[s]://<host>[:<port>]/<path-to-git-repo>", "[<user>@]<host>:/<path-to-git-repo>" ("This syntax is only recognized
/// if there are no slashes before the first colon.") and "file:///path/to/repo.git/". Its "<transport>::<address>" form runs
/// a helper program, so `::` is refused anywhere. The design's table in section 8 is the source of every row.
public enum RepositoryAddress {
    public enum Words {
        public static let pasteFirst = "Paste the repository's address first."
        public static let invisible = "An address can't contain a space, a tab, a new line or another control character."
        public static let leadingDash = "An address can't start with -."
        public static let dashedPart = "An address's user and host can't start with -."
        public static let shape = "MacMosh takes an address that starts with https://, ssh:// or file://, or one like git@example.com:alex/garden.git."
        public static let userInHTTPS = "Take the user name and any password or token out of the address. The remote Mac signs in with its own saved sign-in, and MacMosh never holds one."
        public static let passwordInSSH = "Take the password out of the address. The remote Mac signs in with its own saved sign-in, and MacMosh never holds one."
    }

    /// git's transports the clone may use (GIT_ALLOW_PROTOCOL's value).
    public static let allowedProtocols = "https:ssh:file"

    /// A scalar the rule refuses anywhere: the space, everything below it, and U+007F.
    static func isRefusedScalar(_ s: Unicode.Scalar) -> Bool { s.value <= 0x20 || s.value == 0x7F }

    /// `text` without the scalars at or below U+0020, and U+007F, at either end (the same set `problem` refuses
    /// inside). Used by the form's `sentAddress` and by DeskFlow for the command's --clone. Planner's choice
    /// (design section 8): no Unicode tables, so it matches the script's LC_ALL=C test.
    public static func trimmed(_ text: String) -> String {
        var scalars = Substring(text).unicodeScalars
        while let first = scalars.first, isRefusedScalar(first) { scalars.removeFirst() }
        while let last = scalars.last, isRefusedScalar(last) { scalars.removeLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    /// Why `address` (exactly as given, no trimming) can't be cloned, or nil when it can.
    ///
    /// The rule reads code points (Unicode scalars), never Swift's Characters, because the script's rule does: a
    /// Character joins a combining mark to the ':', '@', '-' or '/' before it, so "https://alex:\u{301}token@\u{301}…"
    /// would hold no ':' or '@' here while the script still sees a user and a token. Every test below is on
    /// scalars: the prefixes, "::", "://", the '@', ':' and '/' splits, the port's digits and the file:/// length.
    public static func problem(_ address: String) -> String? {
        let a = Substring(address).unicodeScalars
        if a.isEmpty { return Words.pasteFirst }
        // A leading dash is named before a space inside: the design's table gives `--upload-pack=touch x` the dash's
        // sentence, which says the more dangerous thing.
        if a.first == "-" { return Words.leadingDash }
        if a.contains(where: isRefusedScalar) { return Words.invisible }
        if a.holds("::") { return Words.shape }
        if a.starts(with: "https://".unicodeScalars) { return https(a.dropFirst("https://".unicodeScalars.count)) }
        if a.starts(with: "ssh://".unicodeScalars) { return ssh(a.dropFirst("ssh://".unicodeScalars.count)) }
        if a.starts(with: "file://".unicodeScalars) {
            let prefix = "file:///".unicodeScalars
            return a.starts(with: prefix) && a.count > prefix.count ? nil : Words.shape
        }
        if a.holds("://") { return Words.shape }
        return scp(a)
    }

    private typealias Scalars = Substring.UnicodeScalarView

    /// `<host>[:<port>]/<path>`, after `https://`. An escaped '@' or ':' (%40, %3A) in the host is a user name or a
    /// token kept out of sight, so it is refused as the plain one is.
    private static func https(_ rest: Scalars) -> String? {
        guard let slash = rest.firstIndex(of: "/") else { return Words.shape }
        let authority = rest[..<slash]
        if authority.contains("@") || authority.holds("%40") || holdsEscapedColon(authority) { return Words.userInHTTPS }
        return hostPortAndPath(authority, path: rest[rest.index(after: slash)...])
    }

    /// `[<user>@]<host>[:<port>]/<path>`, after `ssh://`. git decodes %XX in an ssh:// address, so an escaped ':'
    /// (%3A) anywhere before the path is a password.
    private static func ssh(_ rest: Scalars) -> String? {
        guard let slash = rest.firstIndex(of: "/") else { return Words.shape }
        var authority = rest[..<slash]
        if holdsEscapedColon(authority) { return Words.passwordInSSH }
        if escapedAtThenDash(authority) { return Words.dashedPart }
        if let at = authority.firstIndex(of: "@") {
            let user = authority[..<at]
            if user.contains(":") { return Words.passwordInSSH }
            if user.isEmpty { return Words.shape }
            if startsWithDash(user) { return Words.dashedPart }
            authority = authority[authority.index(after: at)...]
            if authority.contains("@") { return Words.shape }
        }
        return hostPortAndPath(authority, path: rest[rest.index(after: slash)...])
    }

    private static func holdsEscapedColon(_ part: Scalars) -> Bool { part.holds("%3A") || part.holds("%3a") }

    /// Whether a user or host starts with '-', also written %2D, or after a '[': git decodes %XX in an ssh://
    /// address and drops the brackets around a host, so ssh would be given a part that starts with '-'.
    private static func startsWithDash(_ part: Scalars) -> Bool {
        let p = part.first == "[" ? part.dropFirst() : part
        return p.first == "-" || p.starts(with: "%2D".unicodeScalars) || p.starts(with: "%2d".unicodeScalars)
    }

    /// Whether an escaped '@' (%40) is followed by a part that starts with '-', as `startsWithDash` reads it.
    private static func escapedAtThenDash(_ authority: Scalars) -> Bool {
        let needle = "%40".unicodeScalars
        var rest = authority[...]
        while !rest.isEmpty {
            if rest.starts(with: needle), startsWithDash(rest.dropFirst(needle.count)) { return true }
            rest = rest.dropFirst()
        }
        return false
    }

    private static func hostPortAndPath(_ authority: Scalars, path: Scalars) -> String? {
        let colon = authority.firstIndex(of: ":")
        let host = authority[..<(colon ?? authority.endIndex)]
        if host.isEmpty { return Words.shape }
        if startsWithDash(host) { return Words.dashedPart }
        if let colon {
            let port = authority[authority.index(after: colon)...]
            if port.isEmpty || !port.allSatisfy({ ("0"..."9").contains($0) }) { return Words.shape }
        }
        return path.isEmpty ? Words.shape : nil
    }

    /// `<user>@<host>:<path>`: user and host non-empty and free of `/`, `@` and `:`; a non-empty path.
    private static func scp(_ address: Scalars) -> String? {
        guard let colon = address.firstIndex(of: ":") else { return Words.shape }
        let left = address[..<colon]
        let path = address[address.index(after: colon)...]
        let sides = left.split(separator: "@", omittingEmptySubsequences: false)
        guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty, !left.contains("/"), !path.isEmpty else {
            return Words.shape
        }
        if holdsEscapedColon(left) { return Words.passwordInSSH }
        if startsWithDash(sides[0]) || startsWithDash(sides[1]) { return Words.dashedPart }
        return nil
    }

    /// The repository's name as a desk name, in this order: trailing slashes dropped from the whole address; the last
    /// part taken (after the last "/", or after the scp form's colon when its path then has no "/"); one ".git"
    /// taken off; through NewDeskForm.name(fromFolder:). Empty when nothing is left. Meaningful only when `problem` is nil.
    public static func deskName(of address: String) -> String {
        var whole = Substring(address)
        while whole.hasSuffix("/") { whole = whole.dropLast() }
        var last: Substring
        if let slash = whole.lastIndex(of: "/") {
            last = whole[whole.index(after: slash)...]
        } else if !whole.contains("://"), let colon = whole.firstIndex(of: ":") {
            last = whole[whole.index(after: colon)...]
        } else {
            last = whole
        }
        if last.hasSuffix(".git") { last = last.dropLast(4) }
        return NewDeskForm.name(fromFolder: String(last))
    }
}

private extension Substring.UnicodeScalarView {
    /// Whether `needle`'s scalars appear side by side anywhere in these scalars.
    func holds(_ needle: String) -> Bool {
        let n = Array(needle.unicodeScalars)
        let hay = Array(self)
        guard hay.count >= n.count else { return false }
        return (0...(hay.count - n.count)).contains { Array(hay[$0..<($0 + n.count)]) == n }
    }
}
