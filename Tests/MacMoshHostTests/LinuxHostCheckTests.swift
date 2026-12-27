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

    /// On a Mac the script's uninstall step would reach the real launchctl and the person's own login agent (the
    /// temporary HOME moves only the agent's file), and on a person's own Linux server it would change their
    /// lingering. So the lines before its first piece of work stop it anywhere but on a GitHub Linux runner. Only
    /// those lines run here, cut from the file, never the script itself.
    @Test func theCheckScriptStopsAnywhereButOnALinuxRunner() throws {
        let text = try read("scripts/ci/linux-host-check.sh")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let firstWork = try #require(lines.firstIndex { $0.hasPrefix("here=") })
        let guardLines = lines[..<firstWork].joined(separator: "\n") + "\nexit 0\n"
        let code = lines[..<firstWork].filter { !$0.hasPrefix("#") }.joined(separator: "\n")
        #expect(code.contains("GITHUB_ACTIONS")); #expect(code.contains("RUNNER_ENVIRONMENT")); #expect(code.contains("uname -s"))
        for work in ["mktemp", "loginctl", "uninstall", "tmux", "launchctl", "run "] {
            #expect(!code.contains(work), "\(work)") }

        let harness = try HostHarness()
        defer { harness.cleanUp() }
        let cut = harness.home.appendingPathComponent("guard.sh")
        try guardLines.write(to: cut, atomically: true, encoding: .utf8)
        func runGuard() -> HostHarness.Output { harness.execute("/bin/bash", [cut.path], stdin: nil) }

        // This Mac, outside GitHub Actions, then as a job on GitHub's macOS runner.
        harness.removeEnvironment(prefix: "GITHUB_ACTIONS")
        harness.removeEnvironment(prefix: "RUNNER_ENVIRONMENT")
        var out = runGuard()
        #expect(out.exitCode == 1); #expect(out.stdout.isEmpty); #expect(!out.stderr.isEmpty)
        harness.setEnvironment("GITHUB_ACTIONS", "true")
        harness.setEnvironment("RUNNER_ENVIRONMENT", "github-hosted")
        #expect(runGuard().exitCode == 1)

        // A Linux machine: GitHub's runner goes on; a person's own server, or their self-hosted runner, does not.
        try harness.stub("uname", script: """
            if [ "$1" = "-s" ]; then echo Linux; exit 0; fi
            exec /usr/bin/uname "$@"
            """)
        out = runGuard()
        #expect(out.exitCode == 0, "\(out.stderr)")
        harness.setEnvironment("RUNNER_ENVIRONMENT", "self-hosted")
        #expect(runGuard().exitCode == 1)
        harness.removeEnvironment(prefix: "GITHUB_ACTIONS")
        harness.removeEnvironment(prefix: "RUNNER_ENVIRONMENT")
        #expect(runGuard().exitCode == 1)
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
