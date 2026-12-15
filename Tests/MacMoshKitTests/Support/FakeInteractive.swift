import Foundation
@testable import MacMoshKit

/// A stand-in `InteractiveRunner` for tests: records every `runAttached` call and returns exit
/// codes from the list given at creation (0 once the list runs out). Starts no program.
final class FakeInteractive: InteractiveRunner, @unchecked Sendable {
    /// What one hand-over was given besides its argv.
    struct Given: Equatable {
        var environment: [String: String]
        var removing: Set<String>
    }

    private let lock = NSLock()
    private var exitCodes: [Int32]
    private var recorded: [[String]] = []
    private var recordedGiven: [Given] = []
    private let onRun: (@Sendable ([String]) -> Void)?

    /// `onRun`, when given, is called with argv at the moment of each call, before it returns.
    init(exitCodes: [Int32] = [], onRun: (@Sendable ([String]) -> Void)? = nil) {
        self.exitCodes = exitCodes
        self.onRun = onRun
    }

    /// The argv of every call so far, oldest first.
    var calls: [[String]] { lock.withLock { recorded } }

    /// The environment and the names to take out of it, of every call so far, oldest first.
    var given: [Given] { lock.withLock { recordedGiven } }

    func runAttached(_ argv: [String], environment: [String: String]) async -> Int32 {
        await runAttached(argv, environment: environment, removing: [])
    }

    func runAttached(_ argv: [String], environment: [String: String], removing: Set<String>) async -> Int32 {
        onRun?(argv)
        return lock.withLock {
            recorded.append(argv)
            recordedGiven.append(Given(environment: environment, removing: removing))
            return exitCodes.isEmpty ? 0 : exitCodes.removeFirst()
        }
    }
}
