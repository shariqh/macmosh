import Foundation
import Testing

/// The host-linux runner job (issue #225, plan Task 3.2): `scripts/ci/linux-host-check.sh` runs the host script on
/// GitHub's Ubuntu 24.04 runner, and `.github/workflows/host-linux.yml` starts it. Neither can run on a Mac, so these
/// tests read the two files as text and pin their limits.
@Suite struct LinuxHostCheckTests {
    private let script = HostHarness.repoRoot().appendingPathComponent("scripts/ci/linux-host-check.sh")

    private func read(_ path: String) throws -> String {
        try String(contentsOf: HostHarness.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    @Test func theCheckScriptKeepsItsLimits() throws {
        let text = try read("scripts/ci/linux-host-check.sh")
        let check = try read("scripts/check.sh")
        #expect(FileManager.default.isExecutableFile(atPath: script.path))
        #expect(text.hasPrefix("#!/bin/bash\n")); #expect(!text.contains("rm ")); #expect(!text.contains("set -x"))
        #expect(text.contains("macmosh-test-")); #expect(text.contains("Fixtures/status/linux.txt")); #expect(text.contains("Fixtures/host-install/commands.txt"))
        #expect(check.contains("\nshellcheck scripts/ci/linux-host-check.sh\n"))
        // It carries on after a failed step and reports every row, so it never stops at the first error.
        let firstCode = text.split(separator: "\n").dropFirst().first { !$0.hasPrefix("#") }
        #expect(firstCode == "set -uo pipefail")
        // The steps the review of pull request 2 added (briefs/225-3-runner-additions.md): a stale lock, the start
        // line in the host log, and uninstall with a plain and a linked authorized_keys.
        for part in ["touch -d '10 minutes ago'", "started through systemd-run", "key-lines-removed", "--disable-linger",
                     "ln -s ", "ps -A -o pid=,ppid="] {
            #expect(text.contains(part), "\(part)") }
    }

    @Test func theWorkflowRunsOnTheNamedRunnerWithALimit() throws {
        let yml = try read(".github/workflows/host-linux.yml")
        #expect(yml.contains("runs-on: ubuntu-24.04\n")); #expect(yml.contains("timeout-minutes: 20"))
        #expect(!yml.contains("paths:")); #expect(!yml.contains("secrets.")); #expect(!yml.contains("ubuntu-slim"))
        #expect(yml.contains("actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1"))
        #expect(!yml.contains("scripts/build-app.sh"))
        #expect(yml.contains("persist-credentials: false"))
        #expect(yml.contains("\npermissions:\n  contents: read\n"))
        #expect(yml.contains("  host-linux:\n"))
        #expect(yml.contains("run: scripts/ci/linux-host-check.sh\n"))
    }
}
