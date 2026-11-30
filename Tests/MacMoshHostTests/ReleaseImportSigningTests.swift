import Foundation
import Testing

private let script = "import-signing.sh"
private let signingNames = ["APPLE_DEVELOPER_ID_P12_BASE64", "APPLE_DEVELOPER_ID_P12_PASSWORD", "APPLE_DEVELOPER_IDENTITY", "APPLE_TEAM_ID"]
private let hash = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"
/// The stand-in openssl's `rand -hex 32`, the throwaway keychain's password.
private let password = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

private func harness() throws -> ReleaseHarness { try ReleaseHarness(scripts: [script], standInBuild: false) }

/// The four values of the Sign job's import step, made up, with `changes` on top.
private func values(_ changes: [String: String?] = [:]) -> [String: String?] {
    var env: [String: String?] = [:]
    for name in signingNames { env[name] = ReleaseHarness.standInValues[name] }
    for (name, value) in changes { env[name] = value }
    return env
}

private func lastLine(_ text: String) -> String? { text.split(separator: "\n").last.map(String.init) }

/// Each refusal: its fault and environment, its sentence, and whether a keychain was made before it.
private let refusals: [(fault: String?, environment: [String: String?], sentence: String, keychain: Bool, decoded: Bool)] = [
    (nil, ["RUNNER_TEMP": nil], "RUNNER_TEMP is empty; this runs only in a GitHub Actions job.", false, false),
    (nil, ["APPLE_DEVELOPER_ID_P12_BASE64": ""], "APPLE_DEVELOPER_ID_P12_BASE64 is empty; set it in the macos-release environment.", false, false),
    (nil, ["APPLE_DEVELOPER_ID_P12_PASSWORD": ""], "APPLE_DEVELOPER_ID_P12_PASSWORD is empty; set it in the macos-release environment.", false, false),
    (nil, ["APPLE_DEVELOPER_IDENTITY": ""], "APPLE_DEVELOPER_IDENTITY is empty; set it in the macos-release environment.", false, false),
    (nil, ["APPLE_TEAM_ID": ""], "APPLE_TEAM_ID is empty; set it in the macos-release environment.", false, false),
    (nil, ["APPLE_DEVELOPER_ID_P12_BASE64": "c3RhbmQt\naW4gcDEy"],
     "APPLE_DEVELOPER_ID_P12_BASE64 is not one unbroken base64 text, so it was not decoded.", false, true),
    ("p12-wrong-password", [:], "the certificate file did not import; APPLE_DEVELOPER_ID_P12_PASSWORD may be wrong, or APPLE_DEVELOPER_ID_P12_BASE64 is not the .p12 file.", true, true),
    ("two-identities", [:], "the keychain holds 2 identities named in APPLE_DEVELOPER_IDENTITY, not exactly one.", true, true),
    ("no-identity", [:], "the keychain holds 0 identities named in APPLE_DEVELOPER_IDENTITY, not exactly one.", true, true),
    ("other-team-certificate", [:], "the certificate is not from the team in APPLE_TEAM_ID.", true, true),
    ("fingerprint-unreadable", [:], "could not read the certificate's SHA-1.", true, true),
    ("identity-other-hash", [:], "the certificate's SHA-1 is not the identity the keychain lists.", true, true),
]

extension HostScriptTests {
    /// scripts/import-signing.sh (issue #36): the certificate in a throwaway keychain, exactly one identity of the
    /// team, recorded by its SHA-1, and nothing secret on the terminal.
    @Suite struct ReleaseImportSigningTests {
        @Test func importsOneIdentityAndRecordsItsHash() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["import"], script: script, environment: values())
            #expect(out.exitCode == 0, "\(out.stderr)")
            let state = h.runnerTemp.appendingPathComponent("macmosh-signing").path
            let k = "\(state)/signing.keychain-db"
            #expect(h.calls.filter { $0.hasPrefix("security ") } == [
                "security list-keychains -d user",
                "security create-keychain -p \(password) \(k)",
                "security set-keychain-settings -lut 21600 \(k)",
                "security unlock-keychain -p \(password) \(k)",
                "security import \(state)/developer-id.p12 -k \(k) -P stand-in-password -T /usr/bin/codesign",
                "security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k \(password) \(k)",
                "security list-keychains -d user -s \(k) /Users/sample/Library/Keychains/login.keychain-db",
                "security find-identity -v -p codesigning \(k)",
                "security find-certificate -c Stand-in Signer (TEAM000000) -p \(k)"])
            #expect(h.calls.contains("p12-mode 600"))
            #expect(try String(contentsOf: h.runnerTemp.appendingPathComponent("macmosh-identity.sha1"), encoding: .utf8) == hash + "\n")
            #expect(!FileManager.default.fileExists(atPath: "\(state)/developer-id.p12"))
            #expect(lastLine(out.stdout) == "import-signing.sh: imported one Developer ID identity into a throwaway keychain; its SHA-1 is in $RUNNER_TEMP/macmosh-identity.sha1") }

        /// Review Focus 2: the hash and the team read the same from OpenSSL 4.1.0's, LibreSSL's and a spaced shape.
        @Test(arguments: [nil, "old-openssl", "spaced-openssl"] as [String?])
        func theHashAndTheTeamAreReadFromEveryOpensslShape(_ fault: String?) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["import"], script: script, fault: fault, environment: values())
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(try String(contentsOf: h.runnerTemp.appendingPathComponent("macmosh-identity.sha1"), encoding: .utf8) == hash + "\n")
            #expect(out.stdout.hasPrefix("import-signing.sh: openssl answers as OpenSSL 4.1.0 (stand-in)\n")) }

        @Test(arguments: refusals.indices)
        func refusesEachCheck(_ index: Int) throws {
            let refusal = refusals[index]
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["import"], script: script, fault: refusal.fault, environment: values(refusal.environment))
            #expect(out.exitCode == 1 && lastLine(out.stderr) == "import-signing.sh: FAILED: " + refusal.sentence, "\(out.stderr)")
            #expect(!FileManager.default.fileExists(atPath: h.runnerTemp.appendingPathComponent("macmosh-identity.sha1").path)) }

        @Test func theKeyFileIsGoneAfterAnyFailure() throws {
            for refusal in refusals where refusal.decoded {
                let h = try harness(); defer { h.cleanUp() }
                let out = h.run(["import"], script: script, fault: refusal.fault, environment: values(refusal.environment))
                #expect(out.exitCode == 1)
                let state = h.runnerTemp.appendingPathComponent("macmosh-signing")
                #expect(!FileManager.default.fileExists(atPath: state.appendingPathComponent("developer-id.p12").path), "\(refusal.sentence)")
                #expect(!FileManager.default.fileExists(atPath: state.path), "\(refusal.sentence)")
                if refusal.keychain {
                    #expect(h.calls.contains("security delete-keychain \(state.path)/signing.keychain-db"), "\(refusal.sentence)")
                    #expect(h.calls.contains("security list-keychains -d user -s /Users/sample/Library/Keychains/login.keychain-db"), "\(refusal.sentence)") } } }

        /// Review Focus 4: no value of the seven, on any path.
        @Test func noValueIsPrintedOnAnyPath() throws {
            let secrets = ["Stand-in Signer", "TEAM000000", "stand-in-password", ReleaseHarness.standInValues["APPLE_DEVELOPER_ID_P12_BASE64"]!,
                           ReleaseHarness.standInValues["APPLE_NOTARY_PRIVATE_KEY_BASE64"]!, "STANDINKEY", "00000000-0000-4000-8000-0000000000aa"]
            var runs: [(fault: String?, environment: [String: String?])] = [(nil, [:]), ("old-openssl", [:]), ("spaced-openssl", [:])]
            runs += refusals.map { ($0.fault, $0.environment) }
            for run in runs {
                let h = try harness(); defer { h.cleanUp() }
                var env = values(run.environment)
                for name in ["APPLE_NOTARY_PRIVATE_KEY_BASE64", "APPLE_NOTARY_KEY_ID", "APPLE_NOTARY_ISSUER_ID"] { env[name] = ReleaseHarness.standInValues[name] }
                let out = h.run(["import"], script: script, fault: run.fault, environment: env)
                let cleanup = h.run(["cleanup"], script: script, environment: env)
                for text in [out.stdout, out.stderr, cleanup.stdout, cleanup.stderr] {
                    for secret in secrets { #expect(!text.contains(secret), "\(secret) in \(text)") } } } }

        /// Any process on the runner can read a command line while it runs, so the certificate's name and the team ID
        /// are matched by case patterns (a builtin); the plan's `security find-certificate -c` is the one command line
        /// that holds the name.
        @Test func theNameAndTheTeamStayOffCommandLines() throws {
            let text = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent("scripts/\(script)"), encoding: .utf8)
            for line in text.split(separator: "\n").map(String.init) {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("#"), code.contains("$APPLE_DEVELOPER_IDENTITY") || code.contains("$APPLE_TEAM_ID") else { continue }
                let allowed = code.hasPrefix("*\"") || code.hasPrefix("*\", OU=")
                    || code == "pem=$(security find-certificate -c \"$APPLE_DEVELOPER_IDENTITY\" -p \"$keychain\" 2> /dev/null || true)"
                #expect(allowed, "\(line)") } }

        /// An xtrace the step inherits (SHELLOPTS, BASH_ENV, bash -x) is switched off before any value is read.
        @Test func anInheritedTraceShowsNoValue() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["import"], script: script, environment: values(["SHELLOPTS": "xtrace"]))
            #expect(out.exitCode == 0, "\(out.stderr)")
            for secret in ["Stand-in Signer", "TEAM000000", "stand-in-password", ReleaseHarness.standInValues["APPLE_DEVELOPER_ID_P12_BASE64"]!] {
                #expect(!(out.stdout + out.stderr).contains(secret), "\(secret)") } }

        @Test func cleanupRemovesTheKeychainAndKeepsTheHash() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.run(["import"], script: script, environment: values()).exitCode == 0)
            let out = h.run(["cleanup"], script: script)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == "import-signing.sh: removed the signing keychain\n")
            #expect(FileManager.default.fileExists(atPath: h.root.appendingPathComponent("trash/signing.keychain-db").path))
            #expect(!FileManager.default.fileExists(atPath: h.runnerTemp.appendingPathComponent("macmosh-signing").path))
            #expect(FileManager.default.fileExists(atPath: h.runnerTemp.appendingPathComponent("macmosh-identity.sha1").path))
            #expect(h.calls.last == "security list-keychains -d user -s /Users/sample/Library/Keychains/login.keychain-db"
                    || h.calls.contains("security list-keychains -d user -s /Users/sample/Library/Keychains/login.keychain-db"))

            let fresh = try harness(); defer { fresh.cleanUp() }
            let nothing = fresh.run(["cleanup"], script: script)
            #expect(nothing.exitCode == 0 && nothing.stdout.isEmpty && nothing.stderr.isEmpty, "\(nothing.stderr)")
            #expect(!fresh.calls.contains { $0.hasPrefix("security delete-keychain") }) }

        /// A keychain that cannot be removed is a failure of the job's last step, in one line.
        @Test func cleanupSaysWhenTheKeychainCannotBeRemoved() throws {
            let h = try harness(); defer { h.cleanUp() }
            #expect(h.run(["import"], script: script, environment: values()).exitCode == 0)
            let out = h.run(["cleanup"], script: script, fault: "delete-keychain-fails")
            let k = h.runnerTemp.appendingPathComponent("macmosh-signing/signing.keychain-db").path
            #expect(out.exitCode == 1 && out.stderr == "import-signing.sh: FAILED: could not remove the signing keychain \(k).\n", "\(out.stderr)")
            #expect(out.stdout.isEmpty) }

        @Test func refusesAWrongShape() throws {
            let h = try harness(); defer { h.cleanUp() }
            for arguments in [[], ["imports"], ["import", "now"]] {
                let out = h.run(arguments, script: script, environment: values())
                #expect(out.exitCode == 2 && out.stderr == "usage: scripts/import-signing.sh import|cleanup\n", "\(arguments)") } }
    }
}
