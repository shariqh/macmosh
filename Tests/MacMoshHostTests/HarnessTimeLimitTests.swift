import Foundation
import Testing

extension HostScriptTests {
/// A call that never ends must not hold up the whole run (issue 304).
@Suite struct HarnessTimeLimitTests {
    /// The script ignores SIGTERM while it makes a view, and a tmux client it waits on may never return. The
    /// stand-in ignores SIGTERM too, and so do its children: man bash, COMMAND EXECUTION ENVIRONMENT, "traps
    /// ignored by the shell are ignored". It gives up by itself after 45 seconds, so nothing is left running
    /// for long if the harness fails to end it.
    @Test func aCallThatIgnoresSigtermIsEndedAfterItsLimit() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let script = h.home.appendingPathComponent("stuck")
        try """
            #!/bin/bash
            trap '' TERM
            sleep 60 &
            echo $! > "$HOME/stuck-child.pid"
            for i in $(seq 1 45); do sleep 1; done
            """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let started = Date()
        withKnownIssue {
            _ = h.execute(script.path, ["attach", "Den"], stdin: nil, limit: 2)
        } matching: { issue in
            issue.comments.contains { $0.rawValue == "stuck attach ran past 2 seconds" }
        }
        let took = Date().timeIntervalSince(started)
        #expect(took < 20, "the call took \(took) seconds")

        let text = try String(contentsOf: h.home.appendingPathComponent("stuck-child.pid"), encoding: .utf8)
        let child = try #require(pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), "no child: \(text)")
        // A killed child is gone once launchd has collected it, which may take a moment.
        #expect((try? waitFor(seconds: 5) { kill(child, 0) != 0 }) != nil, "the stand-in's child \(child) is still running")
    }
}
}
