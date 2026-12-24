import Foundation
import Testing
@testable import MacMoshKit

struct LocalToolsTests {
    @Test func searchFoldersAreHomebrewsThenTheSupportFolder() {
        let paths = Paths(supportDir: URL(fileURLWithPath: "/Users/alex/Library/Application Support/MacMosh"),
                          sshDir: URL(fileURLWithPath: "/Users/alex/.ssh"))
        #expect(LocalTools.searchFolders(paths) == ["/opt/homebrew/bin", "/usr/local/bin",
                                                    "/Users/alex/Library/Application Support/MacMosh/Tools/bin"])
    }
}
