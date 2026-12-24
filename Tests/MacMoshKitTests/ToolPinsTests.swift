import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, "How it is tested", Pins: every pinned file is an https address on github.com, every SHA-256 is 64
/// lower-case hex characters, every size is positive, the version has a plain shape, and the members' paths have no
/// `/`.
struct ToolPinsTests {
    static let hex = Set("0123456789abcdef")

    func files(_ pin: ToolPin) -> [PinnedFile] { [pin.archive, pin.licences] }

    @Test func thereArePinsForTmuxAndMosh() {
        #expect(ToolPins.all.map(\.name) == ["tmux", "mosh"])
        #expect(ToolPins.tmux.version == "3.8a")
        #expect(ToolPins.mosh.version == "1.4.0")
    }

    @Test(arguments: ToolPins.all) func everyFileIsAnHttpsAddressOnGitHub(_ pin: ToolPin) throws {
        for file in files(pin) {
            let parts = try #require(URLComponents(url: file.address, resolvingAgainstBaseURL: false))
            #expect(parts.scheme == "https")
            #expect(parts.host == "github.com")
            #expect(parts.port == nil && parts.user == nil && parts.password == nil)
            #expect(parts.query == nil && parts.fragment == nil)
        }
    }

    @Test(arguments: ToolPins.all) func everyDigestIs64LowerCaseHexCharacters(_ pin: ToolPin) {
        for digest in files(pin).map(\.sha256) + pin.members.map(\.sha256) {
            #expect(digest.count == 64 && digest.allSatisfy { Self.hex.contains($0) }, "\(digest)")
        }
    }

    @Test(arguments: ToolPins.all) func everySizeIsPositive(_ pin: ToolPin) {
        #expect(files(pin).allSatisfy { $0.size > 0 })
        #expect(!pin.members.isEmpty && pin.members.allSatisfy { $0.size > 0 })
    }

    @Test(arguments: ToolPins.all) func theVersionHasAPlainShape(_ pin: ToolPin) {
        #expect(pin.version.wholeMatch(of: /[0-9]+(\.[0-9]+)+[a-z]?/) != nil)
        #expect(pin.versionLine.contains(pin.version))
    }

    @Test(arguments: ToolPins.all) func theMembersPathsHaveNoSlash(_ pin: ToolPin) {
        #expect(pin.members.allSatisfy { !$0.path.isEmpty && !$0.path.contains("/") })
        #expect(Set(pin.members.map(\.path)).count == pin.members.count)
    }

    /// The values of design #261, step 1 (its Sources 5 and 8), so a changed pin is a deliberate change here too.
    @Test func theTmuxPinIsTheDesignsOwn() {
        let pin = ToolPins.tmux
        #expect(pin.archive.address.absoluteString
            == "https://github.com/tmux/tmux-builds/releases/download/v3.8a/tmux-3.8a-macos-arm64.tar.gz")
        #expect(pin.archive.size == 727_056)
        #expect(pin.archive.sha256 == "548ea629c0439c44d8fdae413af509aa26e1ede9fc579fd9bdd731ef7d918aa9")
        #expect(pin.members == [PinnedMember(path: "tmux", size: 1_877_800,
                                             sha256: "95d513eecf35282abe3bb32b13d2b4f53f3848f82252c7dfe680ce23f7a74c47")])
        #expect(pin.versionLine == "tmux 3.8a")
        #expect(pin.licences.address.absoluteString
            == "https://github.com/tmux/tmux-builds/releases/download/v3.8a/LICENSES.tar.gz")
        #expect(pin.licences.size == 5_923)
        #expect(pin.licences.sha256 == "8ca7257508bc598d9688cc1fe86fe50bf22666ebf700eff09bf9ddb293155753")
    }

    /// The values of the `SHA256SUMS` file of release `mosh-1.4.0-macmosh.1`, so a changed pin is a deliberate change
    /// here too.
    @Test func theMoshPinIsTheBuildsOwn() {
        let pin = ToolPins.mosh
        #expect(pin.archive.address.absoluteString
            == "https://github.com/shariqh/macmosh/releases/download/mosh-1.4.0-macmosh.1/mosh-1.4.0-macmosh.1-macos-arm64.tar.gz")
        #expect(pin.archive.size == 1_196_923)
        #expect(pin.archive.sha256 == "7eb9262bd45eb2aa0be506386ee050129c9c443957086d4c6087b297ea49ed05")
        #expect(pin.members == [
            PinnedMember(path: "mosh-server", size: 1_688_216,
                         sha256: "5b0ef7f6af14bafa5a8527275a97789de00330e924bfeaa09248e143308d28d2"),
            PinnedMember(path: "mosh-client", size: 1_709_512,
                         sha256: "09698d8025237f25c16d78b14e7c40fda46ab6dabec816642d470c1eaa661afc"),
            PinnedMember(path: "mosh", size: 16_440,
                         sha256: "9ced23210277b24c8de3975b77b8e2ab1c790563bd9d2ccd6d511670f3b0e6b4"),
        ])
        #expect(pin.versionLine == "mosh-server (mosh 1.4.0) [build mosh 1.4.0]")
        #expect(pin.licences.address.absoluteString
            == "https://github.com/shariqh/macmosh/releases/download/mosh-1.4.0-macmosh.1/mosh-1.4.0-macmosh.1-LICENSES.tar.gz")
        #expect(pin.licences.size == 16_469)
        #expect(pin.licences.sha256 == "c3859da2f0dd2e49b2def0f4f36fa9c371d040bde260270d506c370f071a38a1")
    }

    /// Design #261, "How it is tested": mosh's files are on the MacMosh repository's releases, under a tag of its own
    /// that does not start with `v`, so the app's update feed and its release ignore it.
    @Test func theMoshPinsNameTheMacMoshRepositoryAndAMacMoshTag() throws {
        for file in files(ToolPins.mosh) {
            let address = file.address.absoluteString
            #expect(address.hasPrefix(ReleaseFeed.downloadBase), "\(address)")
            let parts = file.address.pathComponents
            let download = try #require(parts.firstIndex(of: "download"))
            try #require(parts.count == download + 3, "\(parts)")
            let tag = parts[download + 1]
            #expect(tag.wholeMatch(of: /mosh-[0-9.]+-macmosh\.[0-9]+/) != nil, "\(tag)")
            #expect(!tag.hasPrefix("v"))
            #expect(parts[download + 2].hasPrefix(tag), "\(parts[download + 2])")
        }
    }

    /// The copy's run (`Checklist.versionTest`) looks for `(mosh 1.4.0)` in what `mosh-server --version` prints.
    @Test func theMoshVersionLinePassesTheCopysTest() {
        #expect(ToolPins.mosh.versionLine.contains("(mosh 1.4.0)"))
        #expect(Checklist.versionTest(program: "mosh-server", version: ToolPins.mosh.version)
            == "--version | grep -q '(mosh 1.4.0)'")
    }
}
