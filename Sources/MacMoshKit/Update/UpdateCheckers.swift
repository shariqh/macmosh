import Foundation
import Security

// Design section 5, rules 2 to 4: the update is trusted because Apple's signature says so, never because of where
// it came from.
// - Rule 2: the running app must itself be a Developer ID build (`SecCodeCopySelf`, `SecCodeCheckValidity`) [S4][S5];
//   an ad hoc or unsigned build from source never offers to update itself (section 6).
// - Rule 3: the staged app must satisfy the running app's own designated requirement, read from the running app's
//   signature (`SecCodeCopyDesignatedRequirement`), so no certificate name or team identifier is written here
//   [S4][S5]; checked with all architectures, nested code and strict validation [S6], and with its resources
//   validated on the calling thread (`kSecCSSingleThreaded`, issue #458) [S6][S20].
// - Rule 4: Gatekeeper must accept the staged app, `spctl --assess --type execute` exiting 0 [S7]; its output is
//   kept for the log and never parsed.
// Every check fails closed: an error status, a nil result or a requirement that does not compile is a "no".
// Sources: [S4] Security framework (SecCode.h, SecStaticCode.h, SecRequirement.h), [S5] TN3127, [S6] SecStaticCode.h
// flags in the macOS SDK, [S7] `man spctl`, [S20] Apple's published Security source,
// https://github.com/apple-oss-distributions/Security at commit db15acbe6a7f257a859ad9a3bb86097bfe0679d9,
// `OSX/libsecurity_codesigning/lib/` (`SecStaticCode::validateResources` in StaticCode.cpp, `LimitedAsync` in
// csutilities.cpp), read on 25 December 2026; design section 12.

public protocol SignatureChecker: Sendable {
    /// Rule 2: SecCodeCopySelf, then SecCodeCheckValidity against `developerIDRequirement`.
    func runningIsDeveloperID() -> Bool
    /// Rule 3: SecStaticCodeCreateWithPath(app), then SecStaticCodeCheckValidityWithErrors(flags, requirement), the
    /// requirement being the running app's designated one (SecCodeCopyDesignatedRequirement on SecCodeCopySelf).
    func satisfiesRunningApp(_ app: URL) -> Bool
}

public struct CodeSignatureChecker: SignatureChecker {
    /// Issued by Apple through a Developer ID Application certificate; it names no team [S5].
    public static let developerIDRequirement = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    /// The validation flags of rule 3 [S6]. `kSecCSSingleThreaded` makes Security "Perform all resource validation
    /// serially on a single thread instead of dispatching work in parallel" [S6]. Without it, Security's published
    /// source may hand resources to Dispatch's default global queue and wait for them; with it, every resource is
    /// validated on the calling thread, and the same resources are validated either way [S20]. So resource validation
    /// no longer waits on a queue that might never start that work (issue #458). The flag gives the check no time
    /// limit: by the same source, other steps still wait for an answer with none, among them the certificates' trust
    /// evaluation (`SecTrustEvaluate`) and, for an app with a stapled ticket, a synchronous message that registers
    /// the ticket with the system's policy service [S20]. The published source may be older than the Security
    /// framework a user's macOS runs.
    public static let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate
                                         | kSecCSSingleThreaded)

    /// What a staged app must satisfy: the running app's designated requirement, or, in tests only, a written one.
    /// Internal, so no caller outside this module can relax rule 3 with a requirement of its own.
    enum Requirement: Sendable { case runningApp; case text(String) }

    private let requirement: Requirement
    /// Whether the running code passes dynamic validation. Handed in only so a test can see rule 3 refuse running
    /// code that fails it: a test process cannot make its own signature invalid.
    private let runningCodeIsValid: @Sendable (SecCode) -> Bool

    /// Rule 3 against the running app's own designated requirement, always.
    public init() {
        self.init(requirement: .runningApp)
    }

    /// For tests (`@testable import`): a written requirement in place of the running app's, or another validity check.
    init(requirement: Requirement,
         runningCodeIsValid: @escaping @Sendable (SecCode) -> Bool = { SecCodeCheckValidity($0, [], nil) == errSecSuccess }) {
        self.requirement = requirement
        self.runningCodeIsValid = runningCodeIsValid
    }

    public func runningIsDeveloperID() -> Bool {
        guard let me = Self.runningCode(), let developerID = Self.compile(Self.developerIDRequirement) else { return false }
        return SecCodeCheckValidity(me, [], developerID) == errSecSuccess
    }

    public func satisfiesRunningApp(_ app: URL) -> Bool {
        guard app.isFileURL, let wanted = wantedRequirement() else { return false }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else { return false }
        return SecStaticCodeCheckValidityWithErrors(staticCode, Self.flags, wanted, nil) == errSecSuccess
    }

    /// Nil when the requirement cannot be had; the caller then refuses.
    private func wantedRequirement() -> SecRequirement? {
        switch requirement {
        case .text(let text):
            return Self.compile(text)
        case .runningApp:
            // SecCodeCopyDesignatedRequirement takes a static code; a running code is passed through its static
            // code, as SecCode.h describes. Unsigned code has no designated requirement, so this returns nil.
            // The running code is validated here too, so this call refuses by itself and does not lean on rule 2 having
            // been checked moments earlier [S4].
            guard let me = Self.runningCode(), runningCodeIsValid(me) else { return nil }
            var staticCode: SecStaticCode?
            guard SecCodeCopyStaticCode(me, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
            var designated: SecRequirement?
            guard SecCodeCopyDesignatedRequirement(staticCode, [], &designated) == errSecSuccess else { return nil }
            return designated
        }
    }

    private static func runningCode() -> SecCode? {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess else { return nil }
        return me
    }

    private static func compile(_ text: String) -> SecRequirement? {
        var compiled: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &compiled) == errSecSuccess else { return nil }
        return compiled
    }
}

/// What Gatekeeper said about one app. `output` is spctl's stdout then stderr, for the log only.
public struct GatekeeperAnswer: Sendable, Equatable {
    public var accepted: Bool
    public var exitCode: Int32
    public var output: String

    public init(accepted: Bool, exitCode: Int32, output: String) {
        self.accepted = accepted
        self.exitCode = exitCode
        self.output = output
    }
}

public protocol GatekeeperChecker: Sendable {
    func assess(_ app: URL) async -> GatekeeperAnswer
}

/// Rule 4 through `/usr/sbin/spctl`. Only exit 0 within the time limit accepts; 3 is a denial [S7], and every other
/// status, or running out of time, is a "no" as well.
public struct SpctlChecker: GatekeeperChecker {
    public static let timeout: Duration = .seconds(60)

    private let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    public func assess(_ app: URL) async -> GatekeeperAnswer {
        let result = await runner.run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path],
                                      environment: [:], stdin: nil, timeout: Self.timeout)
        return GatekeeperAnswer(accepted: result.exitCode == 0 && !result.timedOut, exitCode: result.exitCode,
                                output: result.stdout + result.stderr)
    }
}
