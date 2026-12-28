import Foundation
import Testing

extension HostScriptTests {
/// The harness's argument-list entry point runs the script only on the harness's own tmux socket (#136): a list that
/// names another socket, or the script with no socket at all, would reach the person's real `macmosh` server.
@Suite struct HarnessSocketGuardTests {
    /// A stand-in named like the script that leaves a file behind when it runs, so a refused call can be seen not to.
    private func standIn(_ h: HostHarness) throws -> URL {
        let folder = h.home.appendingPathComponent("standin")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = folder.appendingPathComponent("macmosh-host")
        try "#!/bin/bash\ntouch \"$HOME/ran\"\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    private func ran(_ h: HostHarness) -> Bool {
        FileManager.default.fileExists(atPath: h.home.appendingPathComponent("ran").path)
    }

    @Test func aListWithAnotherSocketOrNoneIsRefusedBeforeAnythingRuns() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let script = try standIn(h).path
        let refused: [([String], [String: String])] = [
            (["/usr/bin/env", "MACMOSH_SOCKET=macmosh", "/bin/bash", script], [:]),
            (["/usr/bin/env", "-u", "TMUX", "/bin/bash", script], [:]),
            (["/usr/bin/env", "MACMOSH_SOCKET=" + h.socket, "/bin/bash", script], ["MACMOSH_SOCKET": "macmosh"]),
            // A home inside the harness's folder, so the stand-in writes nowhere else even if it ran.
            (["/usr/bin/env", "MACMOSH_SOCKET=" + h.socket, "/bin/bash", script],
             ["HOME": h.home.appendingPathComponent("other").path]),
        ]
        for (argv, environment) in refused {
            withKnownIssue {
                let out = h.execute(argv, environment: environment)
                #expect(out.exitCode == -1)
            } matching: { issue in
                issue.comments.contains { $0.rawValue.hasPrefix("the harness refused") }
            }
            #expect(!ran(h), "\(argv) \(environment.keys.sorted()) ran")
        }

        // The same stand-in on the harness's own socket runs, so the file above would have shown a refused call.
        #expect(h.execute(["/usr/bin/env", "MACMOSH_SOCKET=" + h.socket, "/bin/bash", script], environment: [:])
            .exitCode == 0)
        #expect(ran(h))
    }
}
}
