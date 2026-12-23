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

    /// Where the test process's own code lies on disk. The test process is the test runner, not MacMosh, so whether
    /// that file meets the runner's own designated requirement depends on the machine: on one CI image it does not.
    func runningCodeOnDisk() throws -> URL {
        var me: SecCode?
        try #require(SecCodeCopySelf([], &me) == errSecSuccess)
        var staticCode: SecStaticCode?
        try #require(SecCodeCopyStaticCode(try #require(me), [], &staticCode) == errSecSuccess)
        var path: CFURL?
        try #require(SecCodeCopyPath(try #require(staticCode), [], &path) == errSecSuccess)
        return (try #require(path)) as URL
    }

    /// The validity check only ever adds a "no": the answer is the old answer when the running code is valid, and "no"
    /// when it is not, on any machine.
    @Test func theValidityCheckOnlyAddsARefusal() async throws {
        // Security's checks run on a thread of their own, never on one of Swift's shared threads (issue #441).
        let validity = try await runOnOwnThread { () -> Bool? in
            var me: SecCode?
            guard SecCodeCopySelf([], &me) == errSecSuccess, let me else { return nil }
            return SecCodeCheckValidity(me, [], nil) == errSecSuccess
        }
        let runningCodeIsValid = try #require(validity, "SecCodeCopySelf failed")
        let file = try runningCodeOnDisk()
        let withoutTheValidityCheck = CodeSignatureChecker(requirement: .runningApp, runningCodeIsValid: { _ in true })
        let shipping = try await runOnOwnThread { CodeSignatureChecker().satisfiesRunningApp(file) }
        let without = try await runOnOwnThread { withoutTheValidityCheck.satisfiesRunningApp(file) }
        #expect(shipping == (runningCodeIsValid && without))
    }

    @Test func runningCodeThatFailsValidationRefusesEvenItsOwnFile() async throws {
        let asks = Asks()
        let checker = CodeSignatureChecker(requirement: .runningApp, runningCodeIsValid: { _ in
            asks.add()
            return false
        })
        let file = try runningCodeOnDisk()
        let satisfied = try await runOnOwnThread { checker.satisfiesRunningApp(file) }
        #expect(!satisfied)
        #expect(asks.count == 1)
    }
}
