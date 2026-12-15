import Foundation
import Testing

/// `.github/workflows/ci.yml` in the layout of the CI speed design (issue #274;
/// docs/superpowers/specs/2026-12-14-ci-speed-design.md, stage 1): four lanes, two on each macOS version, and one gate a
/// version, which carries that version's required check name. Nobody runs the workflow here, so these tests read it.
enum CIWorkflow {
    static let path = ".github/workflows/ci.yml"
    static let versions = ["macos-15", "macos-26"]

    static func load() throws -> WorkflowFile { try ReleaseWorkflows.load(path) }

    /// The job ids of one version, by the number in its name: `tests-15`, `release-15` and `check-15`.
    static func number(_ os: String) -> String { String(os.dropFirst("macos-".count)) }

    /// The name of the artifact a lane uploads: its part, its version and the round's attempt.
    static func artifact(_ part: String, _ os: String) -> String { "host-tests-\(part)-\(os)-${{ github.run_attempt }}" }

    static func job(_ file: WorkflowFile, _ id: String) throws -> Job {
        try #require(file.jobs.first { $0.id == id }, "no job \(id)")
    }

    /// The steps of a job that run a command, each as its script with the trailing newline removed.
    static func runs(_ job: Job) -> [String] {
        job.steps.compactMap { $0.run?.trimmingCharacters(in: .newlines) }
    }
}

extension HostScriptTests {
    @Suite struct CIWorkflowTests {
        /// Six jobs: the four lanes and the two gates, each with the name a person sees.
        @Test func theSixJobsAndTheirNames() throws {
            let file = try CIWorkflow.load()
            var expected: [(String, String)] = []
            for os in CIWorkflow.versions {
                let n = CIWorkflow.number(os)
                expected += [("tests-\(n)", "tests and app (\(os))"), ("release-\(n)", "release tests (\(os))")] }
            for os in CIWorkflow.versions { expected.append(("check-\(CIWorkflow.number(os))", "check (\(os))")) }
            #expect(file.jobs.map(\.id) == expected.map(\.0))
            #expect(file.jobs.map { $0.name ?? "" } == expected.map(\.1)) }

        /// The two required check names stay, now on the gates (answer 1 (a)): each needs exactly its own version's two
        /// lanes, runs even when one of them failed or was cancelled, on ubuntu-latest, for at most five minutes.
        @Test func eachGateNeedsItsOwnTwoLanesAndAlwaysRuns() throws {
            let file = try CIWorkflow.load()
            for os in CIWorkflow.versions {
                let n = CIWorkflow.number(os)
                let gate = try CIWorkflow.job(file, "check-\(n)")
                #expect(gate.runsOn == "ubuntu-latest", "\(os)")
                #expect(Set(gate.needs) == ["tests-\(n)", "release-\(n)"] && gate.needs.count == 2, "\(os): \(gate.needs)")
                #expect(gate.condition == "always()", "\(os)")
                #expect(file.scalar("jobs.check-\(n).timeout-minutes") == "5", "\(os)")
                #expect(gate.env.isEmpty && gate.permissions.isEmpty, "\(os)") } }

        /// Each gate downloads its own two artifacts by name, each into a folder of its own under `gate`, and goes on when
        /// one is missing, so that `ci-gate.sh` always runs and says what is wrong. Then it runs the gate script with the
        /// lanes' results.
        @Test func eachGateDownloadsItsTwoArtifactsAndRunsTheGateScript() throws {
            let file = try CIWorkflow.load()
            for os in CIWorkflow.versions {
                let n = CIWorkflow.number(os)
                let gate = try CIWorkflow.job(file, "check-\(n)")
                let downloads = gate.steps.filter { ($0.uses ?? "").hasPrefix("actions/download-artifact@") }
                #expect(downloads.map { $0.with["name"] ?? "" } == ["other", "release"].map { CIWorkflow.artifact($0, os) }, "\(os)")
                for step in downloads {
                    #expect(step.with["path"] == "gate/" + (step.with["name"] ?? ""), "\(os)")
                    #expect(step.continueOnError == "true", "\(os): \(ReleaseWorkflows.label(step))")
                    #expect(step.condition == nil, "\(os): \(ReleaseWorkflows.label(step))") }
                let last = try #require(gate.steps.last)
                #expect(last.run == "scripts/ci-gate.sh \(os) \"$ATTEMPT\" \"tests and app\" \"$TESTS\" \"release tests\" \"$RELEASE\" gate\n",
                        "\(os)")
                #expect(last.env == ["ATTEMPT": "${{ github.run_attempt }}", "TESTS": "${{ needs.tests-\(n).result }}",
                                     "RELEASE": "${{ needs.release-\(n).result }}"], "\(os)")
                #expect(last.condition == nil && last.continueOnError == nil, "\(os)")
                #expect(gate.steps.count == 4, "\(os): \(gate.steps.map(ReleaseWorkflows.label))") } }

        /// The lanes: a time limit of 45 minutes each, on their own version, on every round (pull request and push).
        /// `tests and app` installs tmux and shellcheck, runs everything but the release suites and checks that the app
        /// starts; `release tests` installs nothing and runs the release suites.
        @Test func theLanesRunTheirStages() throws {
            let file = try CIWorkflow.load()
            for os in CIWorkflow.versions {
                let n = CIWorkflow.number(os)
                for id in ["tests-\(n)", "release-\(n)"] {
                    let lane = try CIWorkflow.job(file, id)
                    #expect(lane.runsOn == os, "\(id)")
                    #expect(file.scalar("jobs.\(id).timeout-minutes") == "45", "\(id)")
                    #expect(lane.condition == nil && lane.needs.isEmpty, "\(id)") }
                let tests = try CIWorkflow.job(file, "tests-\(n)")
                #expect(Array(CIWorkflow.runs(tests).prefix(3)) == ["brew install tmux shellcheck",
                                                                    "scripts/check.sh rules lint build kit host-other",
                                                                    "scripts/ci/app-starts.sh"], "\(os)")
                let release = try CIWorkflow.job(file, "release-\(n)")
                #expect(CIWorkflow.runs(release).first == "scripts/check.sh host-release", "\(os)")
                #expect(!CIWorkflow.runs(release).contains { $0.contains("brew") }, "\(os)") } }

        /// Each lane copies its part's name file and its list of every host test out of `.build` into a folder under the
        /// runner's temporary folder, and uploads that folder under a name that holds its part, its version and the
        /// attempt. Both steps run after a failed or timed-out test step too, but not after a cancel.
        @Test func eachLaneUploadsItsNameFiles() throws {
            let file = try CIWorkflow.load()
            for os in CIWorkflow.versions {
                let n = CIWorkflow.number(os)
                for (id, part) in [("tests-\(n)", "other"), ("release-\(n)", "release")] {
                    let lane = try CIWorkflow.job(file, id)
                    let uploads = lane.steps.filter { ($0.uses ?? "").hasPrefix("actions/upload-artifact@") }
                    #expect(uploads.count == 1, "\(id)")
                    let upload = try #require(uploads.first)
                    #expect(upload.with["name"] == CIWorkflow.artifact(part, os), "\(id)")
                    #expect(upload.with["path"] == "${{ runner.temp }}/host-tests-\(part)", "\(id)")
                    #expect(upload.with["if-no-files-found"] == "error", "\(id)")
                    #expect(upload.condition == "${{ !cancelled() }}", "\(id)")
                    #expect(lane.steps.last.map(ReleaseWorkflows.label) == upload.name, "\(id): the upload is the last step")
                    let copy = try #require(lane.steps.dropLast().last, "\(id)")
                    #expect(copy.condition == "${{ !cancelled() }}", "\(id)")
                    #expect(copy.run == """
                        set -euo pipefail
                        mkdir -p "$RUNNER_TEMP/host-tests-\(part)"
                        cp .build/host-tests-\(part).txt .build/host-tests-all.txt "$RUNNER_TEMP/host-tests-\(part)/"

                        """, "\(id)") } } }

        /// Every action is one of the three the project allows, at the commit it is pinned to, with its tag.
        @Test func theActionsArePinned() throws {
            let file = try CIWorkflow.load()
            for job in file.jobs {
                #expect(job.steps.first?.uses.map { $0.hasPrefix("actions/checkout@") } == true, "\(job.id)")
                for step in job.steps {
                    guard let uses = step.uses else { continue }
                    let action = String(uses.split(separator: "@").first ?? "")
                    let pin = try #require(ReleaseWorkflows.pins[action], "\(job.id): \(uses)")
                    #expect(uses == "\(action)@\(pin.sha)" && step.usesComment == pin.tag, "\(job.id): \(uses)") } } }

        /// The round starts on every pull request and on a push to main, with no path filter: a workflow skipped by one
        /// leaves its required checks pending. It reads the repository only and uses no secret.
        @Test func theTriggersPermissionsAndNoSecret() throws {
            let file = try CIWorkflow.load()
            #expect(file.keys("on") == ["pull_request", "push"])
            #expect(file.keys("on.pull_request").isEmpty)
            #expect(file.keys("on.push") == ["branches"])
            #expect(file.list("on.push.branches") == ["main"])
            #expect(file.keys("permissions") == ["contents"] && file.scalar("permissions.contents") == "read")
            #expect(!file.text.contains("paths"))
            #expect(!file.text.contains("secrets"))
            // The push round to main keeps every lane until the release checks are decided: release-approve.sh and
            // docs/releasing.md read the two check names on main's merge commit.
            #expect(file.text.contains("waits for a decision on the release checks")) }

        /// A pull request's newer commit cancels the round of the commit it replaces (answer 5 (a)); a push to main has a
        /// group of its own commit, so it is never cancelled.
        @Test func aNewerCommitCancelsAPullRequestsRound() throws {
            let file = try CIWorkflow.load()
            #expect(file.scalar("concurrency.group") == "ci-${{ github.event_name }}-${{ github.event.pull_request.number || github.sha }}")
            #expect(file.scalar("concurrency.cancel-in-progress") == "true") }

        /// #279's strict pool is never set by the workflow: the tests lane's one check.sh call runs the host tests too.
        @Test func noStepSetsTheStrictPool() throws {
            #expect(!(try CIWorkflow.load()).text.contains("LIBDISPATCH_COOPERATIVE_POOL_STRICT")) }

        /// Job names are unique across the workflows: no other workflow has a job named as a lane or a gate of CI.
        @Test func noOtherWorkflowUsesTheseNames() throws {
            let folder = HostHarness.repoRoot().appendingPathComponent(".github/workflows")
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".yml") && name != "ci.yml" {
                let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                for line in text.components(separatedBy: "\n") {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    guard code.hasPrefix("name:") else { continue }
                    for taken in ["check (", "tests and app (", "release tests ("] {
                        #expect(!code.contains(taken), "\(name): \(code)") } } } }

        /// The app step lives in scripts/ci/app-starts.sh, which both tests lanes call: one copy, not two in ci.yml.
        @Test func theAppStepIsAScriptThatCheckLints() throws {
            let root = HostHarness.repoRoot()
            let url = root.appendingPathComponent("scripts/ci/app-starts.sh")
            let script = try String(contentsOf: url, encoding: .utf8)
            #expect(FileManager.default.isExecutableFile(atPath: url.path))
            #expect(script.hasPrefix("#!/bin/bash\n"))
            #expect(script.split(separator: "\n").dropFirst().first { !$0.hasPrefix("#") } == "set -euo pipefail")
            #expect(script.contains("\nscripts/build-app.sh --adhoc\n"))
            #expect(script.contains("osascript scripts/ci-open-menu.applescript"))
            let check = try String(contentsOf: root.appendingPathComponent("scripts/check.sh"), encoding: .utf8)
            #expect(check.contains("\nshellcheck scripts/ci/app-starts.sh\n"))
            let workflow = try CIWorkflow.load().text
            #expect(!workflow.contains("build-app.sh") && !workflow.contains("osascript")) }
    }
}
