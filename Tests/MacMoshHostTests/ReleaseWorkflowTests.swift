import CryptoKit
import Foundation
import Testing

/// The two release workflows, read from the checkout (issue #36; plan Tasks 12 to 14). Nobody may run them, so these
/// tests read them: the reader is `WorkflowFile`.
enum ReleaseWorkflows {
    static let producerPath = ".github/workflows/macos-release.yml"
    static let protectedPath = ".github/workflows/macos-release-protected.yml"

    /// The three actions and the commits they are pinned to (plan Global Constraints, read again 2026-11-29 with
    /// `gh api repos/<action>/commits/<tag> --jq .sha`; each tag is its action's latest release).
    static let pins: [String: (sha: String, tag: String)] = [
        "actions/checkout": ("3d3c42e5aac5ba805825da76410c181273ba90b1", "v7.0.1"),
        "actions/upload-artifact": ("cf430e030ddbb5b0abf93d22962f4752f3646cd9", "v7.0.2"),
        "actions/download-artifact": ("9000827ccba6bdab643e8b6fd33ac0654aef8333", "v8.0.2"),
    ]

    static func load(_ path: String) throws -> WorkflowFile {
        try WorkflowFile(HostHarness.repoRoot().appendingPathComponent(path))
    }

    static func producer() throws -> WorkflowFile { try load(producerPath) }
    static func protected() throws -> WorkflowFile { try load(protectedPath) }
    static func both() throws -> [(path: String, file: WorkflowFile)] {
        [(producerPath, try producer()), (protectedPath, try protected())]
    }

    /// A step's name, or `uses:<action>` for an unnamed step that uses an action.
    static func label(_ step: Step) -> String {
        if let name = step.name { return name }
        if let uses = step.uses { return "uses:" + (uses.split(separator: "@").first.map(String.init) ?? uses) }
        return "?"
    }

    /// The step of a job with that name.
    static func step(_ file: WorkflowFile, job: String, named name: String) -> Step? {
        file.jobs.first { $0.id == job }?.steps.first { $0.name == name }
    }

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// A folder of its own for files a test writes, moved away by `cleanUp`.
    static func scratch() throws -> URL {
        let hex = (0..<4).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-workflow-test-" + hex)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private let sample = """
name: Sample
on:
  push:
    tags:
      - "v*.*.*"
  # a comment at the second level
  workflow_dispatch:

permissions:
  contents: read
# a comment at the top
jobs:
  one:
    name: First job
    needs: zero
    if: >-
      a == 'b' &&
      c
    steps:
      - uses: actions/checkout@abc # v1.2.3
        with:
          fetch-depth: 0
          persist-credentials: false
      - name: Say it
        id: say
        env:
          WHO: ${{ github.actor }}
          QUOTED: "0081"
        run: |
          set -euo pipefail
          # a comment inside the script
          echo "hi: $WHO"

            echo indented
  two:
    needs:
      - one
      - zero
    outputs:
      kind: ${{ steps.say.outputs.kind }}
    steps:
      - name: Plain
        run: echo plain

"""

extension HostScriptTests {
    @Suite struct ReleaseWorkflowTests {
        // MARK: Task 12: the reader, and the rules every step keeps

        @Test func theReaderReadsTheSubset() throws {
            let file = try WorkflowFile(text: sample)
            #expect(file.scalar("name") == "Sample")
            #expect(file.list("on.push.tags") == ["v*.*.*"])
            #expect(file.scalar("on.push.tags") == nil)
            #expect(file.keys("on") == ["push", "workflow_dispatch"])
            #expect(file.keys("on.workflow_dispatch").isEmpty && file.scalar("on.workflow_dispatch") == nil)
            #expect(file.scalar("permissions.contents") == "read")
            #expect(file.keys("") == ["name", "on", "permissions", "jobs"])
            #expect(file.keys("jobs") == ["one", "two"])
            let jobs = file.jobs
            #expect(jobs.map(\.id) == ["one", "two"])
            #expect(jobs[0].name == "First job" && jobs[0].needs == ["zero"] && jobs[0].condition == "a == 'b' && c")
            #expect(jobs[1].needs == ["one", "zero"] && jobs[1].outputs == ["kind": "${{ steps.say.outputs.kind }}"])
            let checkout = jobs[0].steps[0]
            #expect(checkout.uses == "actions/checkout@abc" && checkout.usesComment == "v1.2.3" && checkout.name == nil)
            #expect(checkout.with == ["fetch-depth": "0", "persist-credentials": "false"] && checkout.firstLine == 20)
            let say = jobs[0].steps[1]
            #expect(say.name == "Say it" && say.id == "say" && say.firstLine == 24)
            #expect(say.env == ["WHO": "${{ github.actor }}", "QUOTED": "0081"])
            #expect(say.run == "set -euo pipefail\n# a comment inside the script\necho \"hi: $WHO\"\n\n  echo indented\n")
            #expect(jobs[1].steps[0].run == "echo plain\n")
            #expect(file.stepEnvValueLines == [27, 28])

            let unsupported: [(String, Int)] = [
                ("a: b\n\tc: d\n", 2), ("a: &x b\n", 1), ("a: *x\n", 1), ("a: {b: c}\n", 1), ("a: [b, c]\n", 1),
                ("? a\n: b\n", 1), ("a:\n   b: c\n", 2), ("a:\n  - *x\n", 2), ("a:\n  b: c\n    d: e\n", 3),
                // A plain scalar may not hold ": " (YAML reads it as a second key); Ruby's YAML reader refuses it too.
                ("a:\n  run: echo \"x: y\"\n", 2), ("a:\n  - \"b\" c\n", 2)]
            for (text, line) in unsupported {
                #expect(throws: WorkflowFileError.unsupported(line: line), "\(text)") { _ = try WorkflowFile(text: text) } } }

        @Test func bothWorkflowsAreInTheSubset() throws {
            for path in [ReleaseWorkflows.producerPath, ReleaseWorkflows.protectedPath] {
                #expect(throws: Never.self, "\(path)") { _ = try ReleaseWorkflows.load(path) } } }

        @Test func everyActionIsPinnedToAFullCommit() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                #expect(!file.text.contains("actions/cache"), "\(path)")
                #expect(!file.text.split(separator: "\n").contains { $0.hasPrefix("    uses:") }, "\(path): a job uses a workflow")
                for job in file.jobs {
                    for step in job.steps {
                        guard let uses = step.uses else { continue }
                        #expect(ReleaseWorkflows.matches(uses, #"^actions/(checkout|upload-artifact|download-artifact)@[0-9a-f]{40}$"#),
                                "\(path) \(job.id): \(uses)")
                        let action = String(uses.split(separator: "@")[0])
                        let pin = ReleaseWorkflows.pins[action]
                        #expect(pin != nil && uses == "\(action)@\(pin!.sha)" && step.usesComment == pin!.tag, "\(path) \(job.id): \(uses)")
                        #expect(ReleaseWorkflows.matches(step.usesComment ?? "", #"^v[0-9]+\.[0-9]+\.[0-9]+$"#)) } } } }

        @Test func everyCheckoutKeepsNoCredentials() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps where step.uses?.hasPrefix("actions/checkout@") == true {
                        #expect(step.with["persist-credentials"] == "false", "\(path) \(job.id)") } } } }

        @Test func noSecretOutsideAStepsEnv() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                let envLines = file.stepEnvValueLines
                for (n, line) in file.text.components(separatedBy: "\n").enumerated() where line.contains("${{ secrets.") {
                    #expect(envLines.contains(n + 1), "\(path):\(n + 1): \(line)") }
                #expect(!file.text.contains("secrets: inherit"), "\(path)")
                #expect(file.keys("env").isEmpty && file.scalar("env") == nil, "\(path): a workflow-level env")
                for job in file.jobs {
                    for value in job.env.values { #expect(!value.contains("secrets.") && !value.contains("vars."), "\(path) \(job.id)") } } } }

        /// Stricter than design section 6 (plan Contradictions 3): no expression at all inside a run.
        @Test func noExpressionInsideARun() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps {
                        #expect(!(step.run ?? "").contains("${{"), "\(path) \(job.id): \(ReleaseWorkflows.label(step))") } } } }

        @Test func everyRunIsBashThatParses() throws {
            let folder = try ReleaseWorkflows.scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for (n, step) in job.steps.enumerated() {
                        guard let run = step.run else { continue }
                        let script = folder.appendingPathComponent("run-\(job.id)-\(n).sh")
                        try run.write(to: script, atomically: true, encoding: .utf8)
                        let bash = Process()
                        bash.executableURL = URL(fileURLWithPath: "/bin/bash")
                        bash.arguments = ["-n", script.path]
                        bash.standardError = FileHandle.nullDevice
                        try bash.run()
                        bash.waitUntilExit()
                        #expect(bash.terminationStatus == 0, "\(path) \(job.id): \(ReleaseWorkflows.label(step))") } } } }

        @Test func noRunTracesOrUsesALinuxOnlyTool() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps {
                        let run = step.run ?? ""
                        let where_ = "\(path) \(job.id): \(ReleaseWorkflows.label(step))"
                        for banned in ["set -x", "bash -x", "set -o xtrace", "sed -i", "date -d", "readlink -f", "mapfile"] {
                            #expect(!run.contains(banned), "\(where_): \(banned)") }
                        for line in run.split(separator: "\n").map(String.init) {
                            #expect(!ReleaseWorkflows.matches(line, #"(^\s*|[;|&(]\s*|\b(then|do|else|if|!)\s+)jq(\s|$)"#), "\(where_): \(line)") } } } } }

        // MARK: Task 13: the producer, "Release inputs"

        /// Until the first real release (the coordinator's step 14 flips this test to forbid any hand start).
        @Test func theProducerStartsFromATagOrAHandStartOnly() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.scalar("name") == "Release inputs")
            #expect(file.keys("on") == ["push", "workflow_dispatch"])
            #expect(file.keys("on.push") == ["tags"] && file.list("on.push.tags") == ["v*.*.*"])
            #expect(file.keys("on.workflow_dispatch").isEmpty && file.scalar("on.workflow_dispatch") == nil)
            for banned in ["branches", "pull_request", "pull_request_target", "workflow_run", "schedule", "inputs"] {
                #expect(!file.text.contains(banned + ":"), "\(banned)") } }

        @Test func theProducerHasNoSecretsAndReadsOnly() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.keys("permissions") == ["contents"] && file.scalar("permissions.contents") == "read")
            for job in file.jobs { #expect(job.permissions.isEmpty && job.environment == nil, "\(job.id)") }
            for banned in ["secrets.", "vars.", "github.token", "environment:"] { #expect(!file.text.contains(banned), "\(banned)") } }

        @Test func theProducerRunsOneRefAtATime() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.scalar("concurrency.group") == "release-inputs-${{ github.ref }}")
            #expect(file.scalar("concurrency.cancel-in-progress") == "false") }

        /// Decisions 11 and 13: only the build runs on macos-26, and its check accepts any 26.x the runner records.
        @Test func theBuildIsCheckedAgainstTheRunnersSdk() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.jobs.map(\.id) == ["validate-tag", "build"])
            let build = file.jobs.first { $0.id == "build" }
            #expect(build?.runsOn == "macos-26" && build?.needs == ["validate-tag"] && build?.name == "Build")
            #expect(file.jobs.first { $0.id == "validate-tag" }?.runsOn == "ubuntu-latest")
            let check = ReleaseWorkflows.step(file, job: "build", named: "Check the built app")?.run ?? ""
            #expect(check.split(separator: "\n").contains { $0.hasSuffix("--sdk 26") }, "\(check)")
            #expect(check.contains("scripts/release-checks.sh built --app \"dist/release/$version/MacMosh.app\" --version \"$version\" --sdk 26"))
            let protectedURL = HostHarness.repoRoot().appendingPathComponent(ReleaseWorkflows.protectedPath)
            if FileManager.default.fileExists(atPath: protectedURL.path) {
                for job in try ReleaseWorkflows.protected().jobs { #expect(job.runsOn != "macos-26", "\(job.id)") } } }

        @Test func theBuildStepsComeInOrder() throws {
            let file = try ReleaseWorkflows.producer()
            let validate = try #require(file.jobs.first { $0.id == "validate-tag" })
            #expect(validate.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "Require a release tag or main"])
            let gate = "scripts/release-tag-gate.sh context --ref \"$GITHUB_REF\" --sha \"$GITHUB_SHA\" --output \"$RUNNER_TEMP/release-context.json\"\n"
            #expect(validate.steps[1].run == gate)
            let build = try #require(file.jobs.first { $0.id == "build" })
            #expect(build.steps.map(ReleaseWorkflows.label) == [
                "uses:actions/checkout", "Require a release tag or main", "Use only the versions in Package.resolved",
                "Run the release scripts' tests", "Build the app ad hoc", "Check the built app",
                "Zip the app and bind it to the context", "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            for job in [validate, build] {
                #expect(job.steps[0].with == ["fetch-depth": "0", "persist-credentials": "false", "ref": "${{ github.ref }}"], "\(job.id)") }
            #expect(build.steps[1].run == gate)
            #expect(build.steps[2].run == "swift package --force-resolved-versions resolve\n")
            #expect(build.steps[3].run == "swift test --filter Release\n")
            #expect(build.steps[4].run?.contains("scripts/build-app.sh --adhoc --into \"dist/release/$version\"\n") == true)
            let zip = build.steps[6].run ?? ""
            #expect(zip.contains("ditto -c -k --norsrc --noextattr --noacl --keepParent \"dist/release/$version/MacMosh.app\" dist/release-unsigned/MacMosh-unsigned.zip"))
            #expect(zip.contains("--zip dist/release-unsigned/MacMosh-unsigned.zip --output dist/release-context/release-context.json"))
            for (step, name, path) in [(build.steps[7], "release-context", "dist/release-context/release-context.json"),
                                       (build.steps[8], "release-unsigned", "dist/release-unsigned/MacMosh-unsigned.zip")] {
                #expect(step.with == ["name": name, "path": path, "if-no-files-found": "error", "retention-days": "7"], "\(name)") }
            for step in build.steps where step.run != nil {
                for line in (step.run ?? "").split(separator: "\n") where line.contains("version=$(") {
                    #expect(line == #"version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")"#, "\(line)") } } }

        // MARK: Task 14: the protected workflow, "Notarized release"

        @Test func theProtectedWorkflowFollowsTheProducerOnly() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.scalar("name") == "Notarized release")
            #expect(file.scalar("run-name") == "release run ${{ github.event.workflow_run.id }}.${{ github.event.workflow_run.run_attempt }}")
            #expect(file.keys("on") == ["workflow_run"])
            #expect(file.keys("on.workflow_run") == ["workflows", "types"])
            #expect(file.list("on.workflow_run.workflows") == ["Release inputs"] && file.list("on.workflow_run.types") == ["completed"])
            let condition = file.jobs.first?.condition ?? ""
            for part in ["github.event.workflow_run.conclusion == 'success'",
                         "github.event.workflow_run.head_repository.full_name == github.repository",
                         "(github.event.workflow_run.event == 'push' || github.event.workflow_run.event == 'workflow_dispatch')"] {
                #expect(condition.contains(part), "\(part)") }
            for banned in ["workflow_dispatch:", "pull_request", "pull_request_target", "push:"] { #expect(!file.text.contains(banned), "\(banned)") } }

        @Test func theDefaultsReadOnly() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.keys("permissions") == ["actions", "contents"])
            #expect(file.scalar("permissions.actions") == "read" && file.scalar("permissions.contents") == "read")
            #expect(file.jobs.filter { !$0.permissions.isEmpty }.map(\.id) == ["publish"])
            #expect(file.jobs.first { $0.id == "publish" }?.permissions == ["actions": "read", "contents": "write"]) }

        @Test func theRunsWaitInTurn() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.scalar("concurrency.group") == "macos-release-protected")
            #expect(file.scalar("concurrency.queue") == "max" && file.scalar("concurrency.cancel-in-progress") == "false") }

        @Test func theJobsAndTheirNames() throws {
            let jobs = try ReleaseWorkflows.protected().jobs
            let ids = ["authorize", "verify-handoff", "sign", "notarize", "verify-publication", "publish", "check-download"]
            #expect(jobs.map(\.id) == ids)
            #expect(jobs.map(\.name) == ["Authorize trusted release source", "Verify handoff", "Sign", "Notarize", "Verify publication",
                                         "Publish", "Check the download"])
            for (n, job) in jobs.enumerated() { #expect(job.needs == Array(ids.prefix(n)), "\(job.id)") }
            let runners = ["authorize": "ubuntu-latest", "verify-handoff": "ubuntu-latest", "sign": "macos-15", "notarize": "macos-15",
                           "verify-publication": "ubuntu-latest", "publish": "ubuntu-latest", "check-download": "macos-15"]
            for job in jobs { #expect(job.runsOn == runners[job.id], "\(job.id)") } }

        @Test func exactlyThreeJobsNameTheEnvironment() throws {
            let jobs = try ReleaseWorkflows.protected().jobs
            #expect(jobs.filter { $0.environment != nil }.map(\.id) == ["sign", "notarize", "publish"])
            #expect(jobs.allSatisfy { $0.environment == nil || $0.environment == "macos-release" }) }

        /// Design section 5's map: each value only in the steps that need it, a secret as a secret and a setting as a
        /// variable.
        @Test func eachValueOnlyWhereTheDesignSays() throws {
            let file = try ReleaseWorkflows.protected()
            let importStep = "sign/Import the signing certificate", notarizeStep = "notarize/Notarize and staple"
            let expected: [String: (kind: String, steps: Set<String>)] = [
                "APPLE_DEVELOPER_ID_P12_BASE64": ("secrets", [importStep]),
                "APPLE_DEVELOPER_ID_P12_PASSWORD": ("secrets", [importStep]),
                "APPLE_DEVELOPER_IDENTITY": ("vars", [importStep]),
                "APPLE_TEAM_ID": ("vars", [importStep, "sign/Check team", "notarize/Check the signed app again"]),
                "APPLE_NOTARY_PRIVATE_KEY_BASE64": ("secrets", [notarizeStep]),
                "APPLE_NOTARY_KEY_ID": ("vars", [notarizeStep]),
                "APPLE_NOTARY_ISSUER_ID": ("vars", [notarizeStep])]
            var seen: [String: Set<String>] = [:]
            for job in file.jobs {
                for step in job.steps {
                    for (name, value) in step.env where name.hasPrefix("APPLE_") {
                        seen[name, default: []].insert("\(job.id)/\(ReleaseWorkflows.label(step))")
                        #expect(value == "${{ \(expected[name]?.kind ?? "?").\(name) }}", "\(job.id): \(name)") } } }
            #expect(seen == expected.mapValues(\.steps))
            let envLines = file.stepEnvValueLines
            for (n, line) in file.text.components(separatedBy: "\n").enumerated() where line.contains("APPLE_") || line.contains("${{ vars.") {
                #expect(envLines.contains(n + 1), "\(n + 1): \(line)") } }

        @Test func signsInTheDesignsOrder() throws {
            let file = try ReleaseWorkflows.protected()
            let sign = try #require(file.jobs.first { $0.id == "sign" })
            let checks = ["signature", "entitlements", "runtime", "timestamp", "arm64", "build-paths", "sample-menu", "version", "identity", "team"]
            let names = ["Check signature", "Check entitlements", "Check hardened runtime", "Check timestamp", "Check arm64 only",
                         "Check no build paths", "Check no sample menu", "Check version", "Check identity", "Check team"]
            #expect(sign.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "uses:actions/download-artifact", "Check the handoff",
                "Import the signing certificate", "Sign the helper, then the app", "Remove the signing keychain"] + names
                + ["Zip the signed app", "Write the evidence", "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            guard sign.steps.count == 20 else { return }
            #expect(sign.steps[1].with == ["name": "protected-handoff", "path": "dist/handoff"])
            let handoff = sign.steps[2].run ?? ""
            for part in ["--zip dist/handoff/MacMosh-unsigned.zip --output \"$RUNNER_TEMP/context.json\"",
                         "cmp dist/handoff/release-context.json \"$RUNNER_TEMP/context.json\"",
                         "ditto -x -k dist/handoff/MacMosh-unsigned.zip dist/app"] { #expect(handoff.contains(part), "\(part)") }
            #expect(sign.steps[3].run == "scripts/import-signing.sh import\n")
            #expect(sign.steps[4].run == "scripts/sign-app.sh --app dist/app/MacMosh.app --entitlements App/MacMosh.entitlements --identity \"$(cat \"$RUNNER_TEMP/macmosh-identity.sha1\")\" --keychain \"$RUNNER_TEMP/macmosh-signing/signing.keychain-db\"\n")
            #expect(sign.steps[5].run == "scripts/import-signing.sh cleanup\n" && sign.steps[5].condition == "always()")
            for (n, check) in checks.enumerated() {
                let step = sign.steps[6 + n]
                var expected = "scripts/release-checks.sh signed --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --check \(check)"
                if check == "identity" { expected += " --identity-sha1-file \"$RUNNER_TEMP/macmosh-identity.sha1\"" }
                if check == "team" { expected += " --team" }
                #expect(step.run == expected + "\n", "\(check)")
                #expect(step.env["RELEASE_VERSION"] == "${{ needs.authorize.outputs.version }}", "\(check)") }
            #expect(sign.steps[16].run?.contains("cp dist/handoff/release-context.json dist/signed/") == true)
            #expect(sign.steps[18].with["name"] == "developer-id-app" && sign.steps[18].with["path"] == "dist/signed")
            #expect(sign.steps[19].with["name"] == "evidence-sign" && sign.steps[19].with["path"] == "dist/evidence/evidence-sign.json") }

        /// No program of the built app runs before check-download: a command word that is one of the two programs.
        @Test func noBuiltProgramRunsBeforeTheDownloadCheck() throws {
            let file = try ReleaseWorkflows.protected()
            func runsAProgram(_ run: String) -> Bool {
                for line in run.split(separator: "\n").map(String.init) {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("#") || code.hasPrefix("echo ") || code.hasPrefix("printf ") { continue }
                    for command in code.replacingOccurrences(of: "$(", with: ";").components(separatedBy: CharacterSet(charactersIn: ";|&")) {
                        var words = command.split(separator: " ").map(String.init)
                        while let first = words.first, ["if", "elif", "then", "else", "while", "until", "do", "!", "{", "("].contains(first) || first.contains("=") {
                            words.removeFirst() }
                        guard let word = words.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) else { continue }
                        if word.hasSuffix("MacOS/MacMosh") || word.hasSuffix("Helpers/macmosh") { return true } } }
                return false }
            for job in file.jobs where job.id != "check-download" {
                for step in job.steps { #expect(!runsAProgram(step.run ?? ""), "\(job.id): \(ReleaseWorkflows.label(step))") } }
            let version = ReleaseWorkflows.step(file, job: "check-download", named: "Run macmosh --version")?.run ?? ""
            #expect(runsAProgram(version) && version.contains("dist/download/unpacked/MacMosh.app/Contents/Helpers/macmosh --version")) }

        @Test func notarizeRunsInTheDesignsOrder() throws {
            let file = try ReleaseWorkflows.protected()
            let notarize = try #require(file.jobs.first { $0.id == "notarize" })
            #expect(notarize.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "uses:actions/download-artifact",
                "Unpack the signed app", "Check the signed app again", "Zip the app for Apple", "Notarize and staple", "Check Gatekeeper",
                "Make and check the download zip", "Write the notes and the cask", "Write the evidence",
                "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            guard notarize.steps.count == 12 else { return }
            #expect(notarize.steps[1].with == ["name": "developer-id-app", "path": "dist/signed"])
            #expect(notarize.steps[2].run?.contains("ditto -x -k dist/signed/MacMosh-signed.zip dist/app") == true)
            #expect(notarize.steps[3].run == "scripts/release-checks.sh signed --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --team\n")
            #expect(notarize.steps[4].run?.contains("ditto -c -k --keepParent dist/app/MacMosh.app dist/for-notary.zip") == true)
            #expect(notarize.steps[5].run == "scripts/notarize.sh --zip dist/for-notary.zip --app dist/app/MacMosh.app --out dist/notary\n")
            #expect(notarize.steps[6].run == "scripts/release-checks.sh notarized --app dist/app/MacMosh.app --out dist/checks\n")
            // release-checks.sh download writes Gatekeeper's answer, which names the certificate's owner, into its --out
            // folder, so only the zip and its checksum go on to dist/final, the folder that is uploaded.
            let download = notarize.steps[7].run ?? ""
            #expect(download.contains("scripts/release-checks.sh download --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/download"))
            #expect(download.contains("cp \"dist/download/MacMosh-$RELEASE_VERSION.zip\" \"dist/download/MacMosh-$RELEASE_VERSION.zip.sha256\" dist/final/"))
            #expect(notarize.steps[10].with["name"] == "final-notarized-release" && notarize.steps[10].with["path"] == "dist/final")
            #expect(notarize.steps[11].with["name"] == "evidence-notarize" && notarize.steps[11].with["path"] == "dist/evidence/evidence-notarize.json")
            for name in ["dist/notary", "dist/checks", "dist/download"] {
                #expect(!notarize.steps.contains { $0.with["path"]?.hasPrefix(name) == true }, "\(name) is uploaded") } }

        /// The notes' fixed opening and the cask, written by running the step as the job would (open point 5's words).
        @Test func theNotesAndTheCaskAreWritten() throws {
            let file = try ReleaseWorkflows.protected()
            let step = try #require(ReleaseWorkflows.step(file, job: "notarize", named: "Write the notes and the cask"))
            #expect(Set(step.env.keys) == ["RELEASE_VERSION", "GH_REPO"])
            let h = try ReleaseHarness(scripts: [], standInBuild: false); defer { h.cleanUp() }
            let hex = String(repeating: "ab", count: 32)
            let files = FileManager.default
            try files.createDirectory(at: h.repo.appendingPathComponent("dist/final"), withIntermediateDirectories: true)
            try files.createDirectory(at: h.repo.appendingPathComponent("dist/signed"), withIntermediateDirectories: true)
            try "\(hex)  MacMosh-0.1.0.zip\n".write(to: h.repo.appendingPathComponent("dist/final/MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            try "{\n  \"schema\": 1\n}\n".write(to: h.repo.appendingPathComponent("dist/signed/release-context.json"), atomically: true, encoding: .utf8)
            let script = h.runnerTemp.appendingPathComponent("notes.sh")
            try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)
            let out = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0", "GH_REPO": "sample/macmosh"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            let cask = """
                cask "macmosh" do
                  version "0.1.0"
                  sha256 "\(hex)"
                  url "https://github.com/sample/macmosh/releases/download/v#{version}/MacMosh-#{version}.zip"
                  name "MacMosh"
                  desc "Menu bar app for mosh and tmux sessions on another Mac"
                  homepage "https://github.com/sample/macmosh"
                  depends_on arch: :arm64
                  depends_on macos: :sequoia
                  depends_on formula: "mosh"
                  app "MacMosh.app"
                  binary "#{appdir}/MacMosh.app/Contents/Helpers/macmosh"
                end

                """
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/final/macmosh.rb"), encoding: .utf8) == cask)
            let notes = """
                MacMosh 0.1.0 for Macs with Apple silicon and macOS 15 or later.

                Download MacMosh-0.1.0.zip, open it, and move MacMosh.app to Applications. To check the download first, put MacMosh-0.1.0.zip.sha256 beside it and run: shasum -a 256 -c MacMosh-0.1.0.zip.sha256

                """
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/final/RELEASE_NOTES.md"), encoding: .utf8) == notes)
            #expect(files.contentsEqual(atPath: h.repo.appendingPathComponent("dist/final/release-context.json").path,
                                        andPath: h.repo.appendingPathComponent("dist/signed/release-context.json").path))
            // A checksum file that holds no SHA-256 writes no cask.
            try "not a checksum\n".write(to: h.repo.appendingPathComponent("dist/final/MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            let bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0", "GH_REPO": "sample/macmosh"])
            #expect(bad.exitCode == 1 && bad.stderr.hasPrefix("notarize: FAILED: "), "\(bad.stderr)") }

        @Test func authorizeKeepsItsRecord() throws {
            let file = try ReleaseWorkflows.protected()
            let authorize = try #require(file.jobs.first { $0.id == "authorize" })
            #expect(authorize.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "Require the producer workflow of this repository",
                "uses:actions/download-artifact", "Require the tag on main's first-parent history", "uses:actions/upload-artifact"])
            guard authorize.steps.count == 5 else { return }
            #expect(authorize.steps[0].with["ref"] == "${{ github.workflow_sha }}")
            #expect(authorize.steps[2].with == ["name": "release-context", "path": "dist/untrusted-context",
                                                "run-id": "${{ github.event.workflow_run.id }}", "github-token": "${{ github.token }}"])
            let gate = authorize.steps[3]
            #expect(gate.id == "authorize" && gate.env["WORKFLOW_SHA"] == "${{ github.workflow_sha }}")
            #expect(gate.run == "scripts/release-tag-gate.sh authorize --context dist/untrusted-context/release-context.json --event \"$PRODUCER_EVENT\" --head-branch \"$PRODUCER_BRANCH\" --head-sha \"$PRODUCER_SHA\" --main HEAD --workflow-sha \"$WORKFLOW_SHA\" --evidence dist/evidence/evidence-authorize.json >> \"$GITHUB_OUTPUT\"\n")
            #expect(authorize.steps[4].with == ["name": "evidence-authorize", "path": "dist/evidence/evidence-authorize.json",
                                                "if-no-files-found": "error", "retention-days": "7"])
            #expect(Set(authorize.outputs.keys) == ["kind", "tag", "version", "commit", "ref", "workflow_sha"])
            for (key, value) in authorize.outputs { #expect(value == "${{ steps.authorize.outputs.\(key) }}") }
            // Every later job checks out the authorized commit and reads its values from authorize's outputs.
            for job in file.jobs where job.id != "authorize" {
                for step in job.steps where step.uses?.hasPrefix("actions/checkout@") == true {
                    #expect(step.with == ["fetch-depth": "0", "persist-credentials": "false", "ref": "${{ needs.authorize.outputs.commit }}"], "\(job.id)") }
                for step in job.steps {
                    for (name, value) in step.env where name.hasPrefix("RELEASE_") {
                        let key = ["RELEASE_REF": "ref", "RELEASE_COMMIT": "commit", "RELEASE_VERSION": "version", "RELEASE_TAG": "tag"][name]
                        #expect(value == "${{ needs.authorize.outputs.\(key ?? "?") }}", "\(job.id): \(name)") } } } }

        @Test func signedArtifactsLastOneDay() throws {
            let file = try ReleaseWorkflows.protected()
            let names: Set<String> = ["release-context", "release-unsigned", "evidence-authorize", "protected-handoff", "developer-id-app",
                                      "evidence-sign", "final-notarized-release", "evidence-notarize", "verified-publish-handoff"]
            for job in file.jobs {
                for step in job.steps {
                    guard let uses = step.uses, !uses.hasPrefix("actions/checkout@") else { continue }
                    #expect(names.contains(step.with["name"] ?? ""), "\(job.id): \(step.with)")
                    guard uses.hasPrefix("actions/upload-artifact@") else { continue }
                    #expect(step.with["if-no-files-found"] == "error", "\(job.id)")
                    let days = ["authorize": "7", "verify-handoff": "7", "sign": "1", "notarize": "1", "verify-publication": "1"][job.id]
                    #expect(days != nil && step.with["retention-days"] == days, "\(job.id): \(step.with)") } }
            let zip = ReleaseWorkflows.step(file, job: "sign", named: "Zip the signed app")?.run ?? ""
            #expect(zip.contains("ditto -c -k --norsrc --noextattr --noacl --keepParent dist/app/MacMosh.app dist/signed/MacMosh-signed.zip")) }

        @Test func publishOnlyForARelease() throws {
            let jobs = try ReleaseWorkflows.protected().jobs
            #expect(jobs.first { $0.id == "publish" }?.condition == "needs.authorize.outputs.kind == 'release'")
            #expect(jobs.first { $0.id == "check-download" }?.condition == "always() && needs.verify-publication.result == 'success' && (needs.publish.result == 'success' || (needs.authorize.outputs.kind == 'trial' && needs.publish.result == 'skipped'))")
            for id in ["verify-handoff", "sign", "notarize", "verify-publication"] {
                #expect(jobs.first { $0.id == id }?.condition == nil, "\(id)") } }

        /// The seven fixed lines release-approve.sh reads from a job's log. Lines 1 to 6 are printed by the scripts, and
        /// their own tests run them (ReleaseTagGateTests, ReleaseNotarizeTests, ReleaseChecksTests); this test pins the
        /// step and job that run each script, and runs verify-publication's step for line 7.
        @Test func everyLogLineTheApprovalReadsIsPrinted() throws {
            let file = try ReleaseWorkflows.protected()
            let names = Dictionary(uniqueKeysWithValues: file.jobs.map { ($0.id, $0.name ?? "") })
            #expect(names["authorize"] == "Authorize trusted release source" && names["verify-handoff"] == "Verify handoff")
            #expect(names["notarize"] == "Notarize" && names["verify-publication"] == "Verify publication")
            let runs: [(String, String, String)] = [
                ("authorize", "Require the tag on main's first-parent history", "scripts/release-tag-gate.sh authorize "),
                ("verify-handoff", "Check the handoff", "scripts/release-tag-gate.sh context "),
                ("verify-handoff", "Check the handoff", "--zip dist/upstream/MacMosh-unsigned.zip"),
                ("notarize", "Notarize and staple", "scripts/notarize.sh "),
                ("notarize", "Check Gatekeeper", "scripts/release-checks.sh notarized "),
                ("notarize", "Make and check the download zip", "scripts/release-checks.sh download ")]
            for (job, step, text) in runs {
                #expect(ReleaseWorkflows.step(file, job: job, named: step)?.run?.contains(text) == true, "\(job): \(step)") }

            let step = try #require(ReleaseWorkflows.step(file, job: "verify-publication", named: "Check the files for publication"))
            #expect(step.env == ["RELEASE_VERSION": "${{ needs.authorize.outputs.version }}"])
            let h = try ReleaseHarness(scripts: [], standInBuild: false); defer { h.cleanUp() }
            let final = h.repo.appendingPathComponent("dist/final"), handoff = h.repo.appendingPathComponent("dist/handoff")
            try FileManager.default.createDirectory(at: final, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: handoff, withIntermediateDirectories: true)
            let zip = Data("stand-in zip".utf8)
            try zip.write(to: final.appendingPathComponent("MacMosh-0.1.0.zip"))
            let hex = SHA256Hex.of(zip)
            try "\(hex)  MacMosh-0.1.0.zip\n".write(to: final.appendingPathComponent("MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            for (name, text) in [("RELEASE_NOTES.md", "MacMosh 0.1.0\n"), ("macmosh.rb", "cask \"macmosh\" do\nend\n"), ("release-context.json", "{\n}\n")] {
                try text.write(to: final.appendingPathComponent(name), atomically: true, encoding: .utf8) }
            try "{\n}\n".write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8)
            let script = h.runnerTemp.appendingPathComponent("verify-publication.sh")
            try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)
            let out = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.hasSuffix("verify-publication: two assets, SHA-256 \(hex)\n"), "\(out.stdout)")
            let verified = try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent("dist/verified-publish-handoff").path)
            #expect(Set(verified) == ["MacMosh-0.1.0.zip", "MacMosh-0.1.0.zip.sha256", "RELEASE_NOTES.md", "release-context.json"])

            // A fifth file beside them, a changed context or a zip that is not its checksum's stops the step.
            try "x\n".write(to: final.appendingPathComponent("extra.txt"), atomically: true, encoding: .utf8)
            var bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
            #expect(bad.exitCode == 1 && bad.stderr.hasPrefix("verify-publication: FAILED: "), "\(bad.stderr)")
            try FileManager.default.removeItem(at: final.appendingPathComponent("extra.txt"))
            try "{\n  \"other\": 1\n}\n".write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8)
            bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
            #expect(bad.exitCode == 1 && bad.stderr == "verify-publication: FAILED: the context is not the one verify-handoff checked.\n", "\(bad.stderr)")
            try "{\n}\n".write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8)
            try Data("another zip".utf8).write(to: final.appendingPathComponent("MacMosh-0.1.0.zip"))
            bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
            #expect(bad.exitCode == 1 && bad.stderr.hasSuffix("verify-publication: FAILED: MacMosh-0.1.0.zip is not the file its checksum names.\n"), "\(bad.stderr)") }
    }
}

/// A file's SHA-256 in lower-case hex.
enum SHA256Hex {
    static func of(_ data: Data) -> String {
        CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
