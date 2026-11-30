import Foundation
import Testing
@testable import MacMoshKit

/// The address rule of a new desk from a repository (issue #218, design section 8): the table row by row.
@Suite struct RepositoryAddressTests {
    @Test(arguments: [
        ("https://example.com/alex/garden.git", "garden"), ("https://example.com:8443/alex/garden", "garden"),
        ("ssh://git@example.com/alex/garden.git", "garden"), ("ssh://example.com:2222/srv/garden.git/", "garden"),
        ("git@example.com:alex/garden.git", "garden"), ("alex@den.local:projects/My.Garden.git", "My-Garden"),
        ("alex@den.local:garden", "garden"), ("alex@den.local:garden/", "garden"),
        ("file:///Users/alex/src/garden.git", "garden"),
    ])
    func theDesignsAcceptedAddresses(_ address: String, _ name: String) {
        #expect(RepositoryAddress.problem(address) == nil)
        #expect(RepositoryAddress.deskName(of: address) == name)
    }

    @Test(arguments: [
        ("", RepositoryAddress.Words.pasteFirst),
        ("https://example.com/alex/my garden.git", RepositoryAddress.Words.invisible),
        ("https://example.com/alex/\tgarden.git", RepositoryAddress.Words.invisible),
        ("git@example.com:alex/garden.git\n", RepositoryAddress.Words.invisible),
        ("--upload-pack=touch x", RepositoryAddress.Words.leadingDash),
        ("ssh://-oProxyCommand=x/garden", RepositoryAddress.Words.dashedPart),
        ("alex@-x:garden", RepositoryAddress.Words.dashedPart),
        ("ext::sh -c x", RepositoryAddress.Words.invisible),   // the space is found first
        ("ext::sh", RepositoryAddress.Words.shape), ("fd::3", RepositoryAddress.Words.shape),
        ("alex@example.com::garden", RepositoryAddress.Words.shape),
        ("http://example.com/alex/garden.git", RepositoryAddress.Words.shape),
        ("git://example.com/alex/garden.git", RepositoryAddress.Words.shape),
        ("ftp://example.com/alex/garden.git", RepositoryAddress.Words.shape),
        ("HTTPS://example.com/alex/garden.git", RepositoryAddress.Words.shape),
        ("/Users/alex/src/garden.git", RepositoryAddress.Words.shape),
        ("example.com:alex/garden.git", RepositoryAddress.Words.shape),
        ("https://example.com", RepositoryAddress.Words.shape), ("https://example.com/", RepositoryAddress.Words.shape),
        ("file://example.com/srv/garden.git", RepositoryAddress.Words.shape),
        ("ssh://example.com:22x/garden", RepositoryAddress.Words.shape),
    ])
    func theDesignsRefusedAddresses(_ address: String, _ sentence: String) {
        #expect(RepositoryAddress.problem(address) == sentence)
    }

    @Test func userNamesPasswordsAndTokensAreRefused() {   // Review Focus 2
        #expect(RepositoryAddress.problem("https://alex@example.com/alex/garden.git") == RepositoryAddress.Words.userInHTTPS)
        #expect(RepositoryAddress.problem("https://alex:token@example.com/alex/garden.git") == RepositoryAddress.Words.userInHTTPS)
        #expect(RepositoryAddress.problem("https://x-access-token:abc123@example.com/alex/garden.git") == RepositoryAddress.Words.userInHTTPS)
        #expect(RepositoryAddress.problem("ssh://alex:secret@example.com/garden.git") == RepositoryAddress.Words.passwordInSSH)
        for sentence in [RepositoryAddress.Words.userInHTTPS, RepositoryAddress.Words.passwordInSSH] {
            #expect(!sentence.contains("token@") && !sentence.contains("secret"))
        }
    }

    @Test func aNameIsEmptyWhenNothingFits() {
        #expect(RepositoryAddress.deskName(of: "alex@den.local:.git") == "")
        #expect(RepositoryAddress.deskName(of: "https://example.com/alex/---.git") == "")
    }

    @Test func theAllowListIsGitsNames() { #expect(RepositoryAddress.allowedProtocols == "https:ssh:file") }

    @Test func trimmingDropsControlCharactersAtTheEndsOnly() {   // Review Focus 1
        #expect(RepositoryAddress.trimmed(" \t git@example.com:alex/garden.git\r\n") == "git@example.com:alex/garden.git")
        #expect(RepositoryAddress.trimmed("git@example.com:alex/my garden.git") == "git@example.com:alex/my garden.git")
        #expect(RepositoryAddress.trimmed("\u{00A0}git@example.com:alex/garden.git") == "\u{00A0}git@example.com:alex/garden.git")
    }
}
