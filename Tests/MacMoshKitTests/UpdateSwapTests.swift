import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateSwapTests {
    /// `<tmp>/Applications/MacMosh.app` installed at 1.0.0, and the staged 1.1.0 in
    /// `<tmp>/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app`, both real bundles.
    struct Layout {
        var root: URL
        var installed: URL { root.appendingPathComponent("Applications/MacMosh.app") }
        var staged: URL {
            root.appendingPathComponent("Applications/.MacMosh-update-0123456789abcdef/MacMosh.app")
        }
    }

    func layout(staged: Bool = true) async throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let layout = Layout(root: root)
        try await TestApps.make(at: layout.installed, version: "1.0.0")
        if staged {
            try await TestApps.make(at: layout.staged, version: "1.1.0")
        } else {
            try FileManager.default.createDirectory(at: layout.staged.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        }
        return layout
    }

    @Test func theSwapExchangesTheTwoApps() async throws {
        let l = try await layout()
        try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: SystemRenamer())
        #expect(TestApps.version(of: l.installed) == "1.1.0" && TestApps.version(of: l.staged) == "1.0.0")
    }

    @Test func aVolumeThatCantSwapIsAFailureWithNothingMoved() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .unsupported)
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer)
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
        #expect(renamer.swapCount == 1)
    }

    @Test func anotherSwapErrorIsAFailureWithNothingMoved() async throws {
        let l = try await layout()
        let renamer = FailingRenamer(wrapping: SystemRenamer(), swap: .failed(EACCES))
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: renamer)
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0" && TestApps.version(of: l.staged) == "1.1.0")
        #expect(renamer.swapCount == 1)
    }

    @Test func aMissingStagedAppIsAFailure() async throws {
        let l = try await layout(staged: false)
        #expect(throws: UpdateFailure.swapFailed) {
            try UpdateSwap.swap(staged: l.staged, installed: l.installed, renamer: SystemRenamer())
        }
        #expect(TestApps.version(of: l.installed) == "1.0.0")
        #expect(!FileManager.default.fileExists(atPath: l.staged.path))
    }
}
