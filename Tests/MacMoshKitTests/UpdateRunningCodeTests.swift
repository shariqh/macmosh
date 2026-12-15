import Foundation
import Security
import Testing
@testable import MacMoshKit

/// Rule 3 checks the running code itself in the same call that reads its designated requirement, so one
/// `satisfiesRunningApp` call refuses on its own when the running code fails validation (issue #232).
@Suite struct UpdateRunningCodeTests {
    /// Counts how often the running code's validity was asked.
    final class Asks: @unchecked Sendable {
        private let lock = NSLock()
        private var asked = 0
        var count: Int { lock.withLock { asked } }
        func add() { lock.withLock { asked += 1 } }
    }

    /// Where the test process's own code lies on disk: the one file sure to meet the running code's designated
    /// requirement, so a "no" from the checker below can only come from the validity check.
    func runningCodeOnDisk() throws -> URL {
        var me: SecCode?
        try #require(SecCodeCopySelf([], &me) == errSecSuccess)
        var staticCode: SecStaticCode?
        try #require(SecCodeCopyStaticCode(try #require(me), [], &staticCode) == errSecSuccess)
        var path: CFURL?
        try #require(SecCodeCopyPath(try #require(staticCode), [], &path) == errSecSuccess)
        return (try #require(path)) as URL
    }

    @Test func validRunningCodeAcceptsItsOwnFile() throws {
        #expect(CodeSignatureChecker().satisfiesRunningApp(try runningCodeOnDisk()))
    }

    @Test func runningCodeThatFailsValidationRefusesEvenItsOwnFile() throws {
        let asks = Asks()
        let checker = CodeSignatureChecker(requirement: .runningApp, runningCodeIsValid: { _ in
            asks.add()
            return false
        })
        #expect(!checker.satisfiesRunningApp(try runningCodeOnDisk()))
        #expect(asks.count == 1)
    }
}
