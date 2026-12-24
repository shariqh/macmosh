import Foundation
import Testing
@testable import MacMoshKit

struct ToolFinderTests {
    static let support = "/Users/alex/Library/Application Support/MacMosh/Tools/bin"
    static let folders = ["/opt/homebrew/bin", "/usr/local/bin", support]

    @Test func findsAToolInHomebrewsFolderWhenPathLacksIt() {
        let found = ToolFinder.find("tmux", path: "/usr/bin:/bin",
                                    isExecutable: { $0 == "/opt/homebrew/bin/tmux" })
        #expect(found == "/opt/homebrew/bin/tmux")
    }

    @Test func pathComesBeforeHomebrewsFolders() {
        let found = ToolFinder.find("tmux", path: "/usr/bin:/bin",
                                    isExecutable: { $0 == "/usr/bin/tmux" || $0 == "/opt/homebrew/bin/tmux" })
        #expect(found == "/usr/bin/tmux")
    }

    @Test func aToolThatIsNowhereIsNil() {
        #expect(ToolFinder.find("tmux", path: nil, isExecutable: { _ in false }) == nil)
    }

    @Test func theFoldersGivenAreSearchedInOrder() {
        let found = ToolFinder.find("mosh", path: "/usr/bin:/bin", folders: Self.folders,
                                    isExecutable: { $0 == Self.support + "/mosh" })
        #expect(found == Self.support + "/mosh")
    }

    @Test func homebrewsMoshComesBeforeMacMoshsOwn() {
        let present: Set = ["/opt/homebrew/bin/mosh", Self.support + "/mosh"]
        let found = ToolFinder.find("mosh", path: "/usr/bin:/bin", folders: Self.folders,
                                    isExecutable: { present.contains($0) })
        #expect(found == "/opt/homebrew/bin/mosh")
    }

    @Test func pathComesBeforeEveryFolder() {
        let present: Set = ["/usr/bin/mosh", "/opt/homebrew/bin/mosh", Self.support + "/mosh"]
        let found = ToolFinder.find("mosh", path: "/usr/bin:/bin", folders: Self.folders,
                                    isExecutable: { present.contains($0) })
        #expect(found == "/usr/bin/mosh")
    }

    @Test func withoutFoldersOnlyHomebrewsAreAdded() {
        #expect(ToolFinder.extraFolders == ["/opt/homebrew/bin", "/usr/local/bin"])
        let found = ToolFinder.find("mosh", path: "/usr/bin:/bin",
                                    isExecutable: { $0 == Self.support + "/mosh" })
        #expect(found == nil)
    }
}
