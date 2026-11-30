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
                ("? a\n: b\n", 1), ("a:\n   b: c\n", 2), ("a:\n  - *x\n", 2), ("a:\n  b: c\n    d: e\n", 3)]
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
    }
}
