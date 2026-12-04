import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateSwapTests {
    /// `<tmp>/Applications/MacMosh.app` installed at 1.0.0, and the staged 1.1.0 in
    /// `<tmp>/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app`, both real bundles.
    struct Layout {
        var root: URL
        var installed: URL { root.appendingPathComponent("Applications/MacMosh.app") }
        var folder: URL { root.appendingPathComponent("Applications/.MacMosh-update-0123456789abcdef") }
        var staged: URL { folder.appendingPathComponent("MacMosh.app") }
        var previous: URL { folder.appendingPathComponent(UpdateSwap.previousName) }

        var previousExists: Bool { FileManager.default.fileExists(atPath: previous.path) }
    }

    func layout() async throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let layout = Layout(root: root)
        try await TestApps.make(at: layout.installed, version: "1.0.0")
        try await TestApps.make(at: layout.staged, version: "1.1.0")
        return layout
    }

    @Test func theAtomicSwapExchangesTheTwoApps() async throws {
        let l = try await layout()
        #expect(try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: SystemRenamer()))
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged) == "1.0.0")
    }

    @Test func theFallbackGivesTheSameResult() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .unsupported, failMoveNumber: nil)
        #expect(try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer) == false)
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged) == "1.0.0")
        #expect(!l.previousExists)
        #expect(renamer.moveCount == 3)
    }

    @Test func aFailedSecondMoveIsRolledBack() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .unsupported, failMoveNumber: 2)
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer)
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
        #expect(!l.previousExists)
    }

    @Test func aFailedThirdMoveIsRolledBack() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .unsupported, failMoveNumber: 3)
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer)
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
        #expect(!l.previousExists)
    }

    @Test func anotherSwapErrorIsAFailureWithNoFallback() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .failed(EACCES), failMoveNumber: nil)
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer)
        }
        #expect(renamer.moveCount == 0)
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
    }

    @Test func aMoveNeverReplacesWhatIsThere() async throws {
        let l = try await layout()
        #expect(throws: RenameFailure.failed(EEXIST)) {
            try SystemRenamer().move(l.staged, to: l.installed)
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
    }
}
