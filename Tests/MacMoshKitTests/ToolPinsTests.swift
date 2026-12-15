import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, "How it is tested", Pins: every pinned file is an https address on github.com, every SHA-256 is 64
/// lower-case hex characters, every size is positive, the version has tmux's shape, and the members' paths have no `/`.
struct ToolPinsTests {
    static let hex = Set("0123456789abcdef")

    func files(_ pin: ToolPin) -> [PinnedFile] { [pin.archive, pin.licences] }

    @Test func thereIsAPinForTmux() {
        #expect(ToolPins.all.map(\.name) == ["tmux"])
        #expect(ToolPins.tmux.version == "3.8a")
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

    @Test(arguments: ToolPins.all) func theVersionHasTmuxsShape(_ pin: ToolPin) {
        #expect(pin.version.wholeMatch(of: /[0-9]+\.[0-9]+[a-z]?/) != nil)
        #expect(pin.versionLine == "\(pin.name) \(pin.version)")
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
}
