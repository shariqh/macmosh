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
    public static func problem(_ address: String) -> String? {
        if address.isEmpty { return Words.pasteFirst }
        // A leading dash is named before a space inside: the design's table gives `--upload-pack=touch x` the dash's
        // sentence, which says the more dangerous thing.
        if address.hasPrefix("-") { return Words.leadingDash }
        if address.unicodeScalars.contains(where: isRefusedScalar) { return Words.invisible }
        if address.contains("::") { return Words.shape }
        if address.hasPrefix("https://") { return https(String(address.dropFirst("https://".count))) }
        if address.hasPrefix("ssh://") { return ssh(String(address.dropFirst("ssh://".count))) }
        if address.hasPrefix("file://") {
            return address.hasPrefix("file:///") && address.count > "file:///".count ? nil : Words.shape
        }
        if address.contains("://") { return Words.shape }
        return scp(address)
    }

    /// `<host>[:<port>]/<path>`, after `https://`.
    private static func https(_ rest: String) -> String? {
        guard let slash = rest.firstIndex(of: "/") else { return Words.shape }
        let authority = rest[..<slash]
        if authority.contains("@") { return Words.userInHTTPS }
        return hostPortAndPath(authority, path: rest[rest.index(after: slash)...])
    }

    /// `[<user>@]<host>[:<port>]/<path>`, after `ssh://`.
    private static func ssh(_ rest: String) -> String? {
        guard let slash = rest.firstIndex(of: "/") else { return Words.shape }
        var authority = rest[..<slash]
        if let at = authority.firstIndex(of: "@") {
            let user = authority[..<at]
            if user.contains(":") { return Words.passwordInSSH }
            if user.isEmpty { return Words.shape }
            if user.hasPrefix("-") { return Words.dashedPart }
            authority = authority[authority.index(after: at)...]
            if authority.contains("@") { return Words.shape }
        }
        return hostPortAndPath(authority, path: rest[rest.index(after: slash)...])
    }

    private static func hostPortAndPath(_ authority: Substring, path: Substring) -> String? {
        let parts = authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let host = parts[0]
        if host.isEmpty { return Words.shape }
        if host.hasPrefix("-") { return Words.dashedPart }
        if parts.count == 2 {
            let port = parts[1]
            if port.isEmpty || !port.allSatisfy({ $0.isASCII && $0.isNumber }) { return Words.shape }
        }
        return path.isEmpty ? Words.shape : nil
    }

    /// `<user>@<host>:<path>`: user and host non-empty and free of `/`, `@` and `:`; a non-empty path.
    private static func scp(_ address: String) -> String? {
        guard let colon = address.firstIndex(of: ":") else { return Words.shape }
        let left = address[..<colon]
        let path = address[address.index(after: colon)...]
        let sides = left.split(separator: "@", omittingEmptySubsequences: false)
        guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty, !left.contains("/"), !path.isEmpty else {
            return Words.shape
        }
        if sides[0].hasPrefix("-") || sides[1].hasPrefix("-") { return Words.dashedPart }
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
