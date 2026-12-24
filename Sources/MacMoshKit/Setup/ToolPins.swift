import Foundation

// Design #261, step 1: the files MacMosh may fetch for a remote Mac without Homebrew, each pinned by its exact
// address, size and SHA-256. Every address is built here, the way `ReleaseFeed` builds the updater's, so nothing read
// from the network can point a download anywhere else. A file that differs from its pin is never used.
//
// The values for tmux 3.8a come from design #261's Sources, read on 14 December 2026:
// - The archive and the licence file: GitHub's release record for tmux-builds v3.8a, published 10 December 2026,
//   https://api.github.com/repos/tmux/tmux-builds/releases/latest (the archive's digest was also matched by
//   `shasum -a 256` on a download).
// - The program inside the archive: two `python3 -I` parses of that archive, which agree. tmux-builds does not
//   publish these, so task 1's probe (`LiveToolDownloadTests`) confirms them on GitHub's Macs, as it does the
//   version line: that `tmux -V` prints exactly `tmux 3.8a` is unverified.
//
// The values for mosh 1.4.0 come from MacMosh's own build, release `mosh-1.4.0-macmosh.1`, read on 23 December 2026:
// - Every size and SHA-256: the release's `SHA256SUMS` file. The archive's and the licence file's digests also
//   matched the digest GitHub records for each asset (design #261, Source 41). The programs inside the archive come
//   from `SHA256SUMS` alone.
// - The version line: the log of the workflow run that made the release,
//   https://github.com/shariqh/macmosh/actions/runs/51497020572, which prints `mosh-server --version`'s line. The
//   probe's later mosh half confirms it on a fresh download.

/// One file at an exact address.
public struct PinnedFile: Sendable, Equatable {
    public var address: URL
    public var size: Int
    /// 64 lower-case hex characters.
    public var sha256: String

    public init(address: URL, size: Int, sha256: String) {
        self.address = address
        self.size = size
        self.sha256 = sha256
    }
}

/// A program inside an archive.
public struct PinnedMember: Sendable, Equatable {
    /// The exact stored path, compared byte for byte (so `./tmux` is not `tmux`).
    public var path: String
    public var size: Int
    /// 64 lower-case hex characters.
    public var sha256: String

    public init(path: String, size: Int, sha256: String) {
        self.path = path
        self.size = size
        self.sha256 = sha256
    }
}

/// Everything MacMosh needs to fetch one tool and to know it is the right one.
public struct ToolPin: Sendable, Equatable {
    /// The tool's name. For tmux it is also the program's file name on the remote Mac.
    public var name: String
    public var version: String
    /// The `.tar.gz` that holds the programs.
    public var archive: PinnedFile
    /// Every program taken out of the archive, each by its exact stored path: `tmux` alone for tmux; `mosh-server`,
    /// `mosh-client` and `mosh` for mosh (design #261, step 1).
    public var members: [PinnedMember]
    /// The first line the program's version run prints: `tmux -V`, or `mosh-server --version` for mosh.
    public var versionLine: String
    /// The licence notices that go beside the programs.
    public var licences: PinnedFile

    public init(name: String, version: String, archive: PinnedFile, members: [PinnedMember], versionLine: String,
                licences: PinnedFile) {
        self.name = name
        self.version = version
        self.archive = archive
        self.members = members
        self.versionLine = versionLine
        self.licences = licences
    }
}

public enum ToolPins {
    private static let tmuxBuilds = "https://github.com/tmux/tmux-builds/releases/download/"
    private static let tmuxVersion = "3.8a"

    private static func tmuxAsset(_ name: String) -> URL {
        URL(string: "\(tmuxBuilds)v\(tmuxVersion)/\(name)")!
    }

    /// tmux-builds' program for Apple silicon (design #261, Sources 4, 5 and 8).
    public static let tmux = ToolPin(
        name: "tmux",
        version: tmuxVersion,
        archive: PinnedFile(address: tmuxAsset("tmux-\(tmuxVersion)-macos-arm64.tar.gz"), size: 727_056,
                            sha256: "548ea629c0439c44d8fdae413af509aa26e1ede9fc579fd9bdd731ef7d918aa9"),
        members: [PinnedMember(path: "tmux", size: 1_877_800,
                               sha256: "95d513eecf35282abe3bb32b13d2b4f53f3848f82252c7dfe680ce23f7a74c47")],
        versionLine: "tmux \(tmuxVersion)",
        licences: PinnedFile(address: tmuxAsset("LICENSES.tar.gz"), size: 5_923,
                             sha256: "8ca7257508bc598d9688cc1fe86fe50bf22666ebf700eff09bf9ddb293155753"))

    private static let moshVersion = "1.4.0"
    private static let moshTag = "mosh-\(moshVersion)-macmosh.1"

    /// On MacMosh's own releases, under a tag that does not start with `v`, so the app's update feed ignores it.
    private static func moshAsset(_ suffix: String) -> URL {
        URL(string: "\(ReleaseFeed.downloadBase)\(moshTag)/\(moshTag)-\(suffix)")!
    }

    /// MacMosh's build of mosh for Apple silicon (design #261, step 1).
    public static let mosh = ToolPin(
        name: "mosh",
        version: moshVersion,
        archive: PinnedFile(address: moshAsset("macos-arm64.tar.gz"), size: 1_196_923,
                            sha256: "7eb9262bd45eb2aa0be506386ee050129c9c443957086d4c6087b297ea49ed05"),
        members: [PinnedMember(path: "mosh-server", size: 1_688_216,
                               sha256: "5b0ef7f6af14bafa5a8527275a97789de00330e924bfeaa09248e143308d28d2"),
                  PinnedMember(path: "mosh-client", size: 1_709_512,
                               sha256: "09698d8025237f25c16d78b14e7c40fda46ab6dabec816642d470c1eaa661afc"),
                  PinnedMember(path: "mosh", size: 16_440,
                               sha256: "9ced23210277b24c8de3975b77b8e2ab1c790563bd9d2ccd6d511670f3b0e6b4")],
        versionLine: "mosh-server (mosh \(moshVersion)) [build mosh \(moshVersion)]",
        licences: PinnedFile(address: moshAsset("LICENSES.tar.gz"), size: 16_469,
                             sha256: "c3859da2f0dd2e49b2def0f4f36fa9c371d040bde260270d506c370f071a38a1"))

    /// tmux first: the fix fetches in this order.
    public static let all: [ToolPin] = [tmux, mosh]
}
