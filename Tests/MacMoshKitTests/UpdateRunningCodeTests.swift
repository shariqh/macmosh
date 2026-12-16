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
    @Test func theValidityCheckOnlyAddsARefusal() throws {
        var me: SecCode?
        try #require(SecCodeCopySelf([], &me) == errSecSuccess)
        let runningCodeIsValid = SecCodeCheckValidity(try #require(me), [], nil) == errSecSuccess
        let file = try runningCodeOnDisk()
        let withoutTheValidityCheck = CodeSignatureChecker(requirement: .runningApp, runningCodeIsValid: { _ in true })
        #expect(CodeSignatureChecker().satisfiesRunningApp(file)
            == (runningCodeIsValid && withoutTheValidityCheck.satisfiesRunningApp(file)))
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
