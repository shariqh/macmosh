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
    /// Every program taken out of the archive, each by its exact stored path: `tmux` alone for tmux; for mosh,
    /// once its build is published (design #261, step 1), `mosh-server`, `mosh-client` and `mosh`.
    public var members: [PinnedMember]
    /// What `<name> -V` should print.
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

    /// tmux's pins only: mosh's come from MacMosh's own build once it is published (design #261, tasks 9 and 10).
    public static let all: [ToolPin] = [tmux]
}
