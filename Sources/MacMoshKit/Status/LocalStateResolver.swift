import Foundation

/// Works out This Mac's state from one local run of the script (issue #136, design part 5). A pure function, like
/// `StateResolver`, but it reads no ssh outcome: there are no addresses, keys or networks on the Mac you sit at, so
/// nothing here can say Locked, Can't verify it or Can't reach it.
public enum LocalStateResolver {
    /// The rules in order; the first that matches wins. `status` is the parsed output of an `.ok` run, nil otherwise.
    /// `tmuxFound` is the app's own look for tmux. It is asked only while there is no script: once the script is
    /// there, its report decides, because the script is what runs tmux.
    public static func resolve(_ outcome: LocalOutcome, status: Result<HostStatus, HostStatusError>?,
                               tmuxFound: @autoclosure () -> Bool) -> WorkhorseState {
        switch outcome {
        case .scriptMissing:
            // Rule 1: no script and no tmux. Rule 2: no script.
            return tmuxFound() ? .notSetUp(.hostScriptMissing) : .notSetUp(.tmuxMissing)
        case .timedOut:
            // Rule 3: never "Can't reach it", whose hints are about networks.
            return .notSetUp(.unreadableReport)
        case .scriptFailed(let exitCode, _):
            // Rule 4: 127 and 126 are bash's "command not found" and "found but not executable" (bash(1), EXIT
            // STATUS, the bash 3.2 copy macOS ships, read 2026-12-15). That bash gives the same codes when the
            // script file itself can't be read is unverified; `LocalInvocation.run` checks the file is there
            // first, so a 127 may come from a command inside the script. Rule 6: it failed another way.
            return exitCode == 126 || exitCode == 127 ? .notSetUp(.hostScriptMissing) : .notSetUp(.unreadableReport)
        case .ok:
            switch status {
            case .failure(.unsupportedProtocol)?:
                // Rule 5: the script speaks another protocol.
                return .notSetUp(.hostScriptOutdated)
            case .failure?, nil:
                // Rule 6: cut off, no header, or nothing to read.
                return .notSetUp(.unreadableReport)
            case .success(let report)?:
                // Rule 7: the script prints `tool tmux - -` when it finds no tmux. With no tmux the server is down
                // too, so this comes before rules 8 and 9.
                if report.tools.contains(where: { $0.name == "tmux" && $0.path == nil }) {
                    return .notSetUp(.tmuxMissing)
                }
                // Rule 8: nobody logged in at the screen.
                if report.consoleUser == nil { return .waitingForLogin }
                // Rule 9: somebody logged in, desk server down.
                if !report.serverUp { return .notSetUp(.deskServerDown) }
                // Rule 10: only a sign-in check that said "ok" counts as working.
                return .ready(signIns: report.signIns == .yes)
            }
        }
    }
}
