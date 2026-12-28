import Foundation

/// Works out This Mac's state from one local run of the script (desks on this Mac, #136, design part 5). A pure
/// function, like `StateResolver`, but it reads no ssh outcome: no ssh ran, so there is no host key, no refused key
/// and no address to reach.
public enum LocalStateResolver {
    /// The rules in order; the first that matches wins. `StatusChecker` passes as `scriptExists` whether the run
    /// happened (`outcome` not nil), and as `tmuxFound` the app's own look for tmux, which it takes only when nothing
    /// ran (true otherwise); `outcome` is the run read by `LocalProbe` (nil: nothing ran); `report` is
    /// `HostStatus.parse` of an `.ok` answer (nil: no `.ok` answer to read).
    public static func resolve(scriptExists: Bool, tmuxFound: Bool, outcome: ProbeOutcome?,
                               report: Result<HostStatus, HostStatusError>?) -> WorkhorseState {
        // Rules 1 and 2: no script yet. Only the app's look can say whether tmux is there.
        if !scriptExists { return .notSetUp(tmuxFound ? .hostScriptMissing : .tmuxMissing) }

        // Rule 3: the run took too long. Never "Can't reach it", whose hints are about networks.
        if outcome == .timedOut { return .notSetUp(.unreadableReport) }

        // Rule 4: bash could not find or run the script.
        if case .remoteFailed(let code, _)? = outcome, code == 126 || code == 127 {
            return .notSetUp(.hostScriptMissing)
        }

        // Rule 5: another protocol. A newer one means this MacMosh is the older side, so its script is not put over it.
        if case .failure(.unsupportedProtocol(let n))? = report {
            return .notSetUp(n > HostStatus.supportedProtocol ? .newerScript : .hostScriptOutdated)
        }

        // Rule 6: any other failure, or no report to read. Never guess a state.
        guard case .ok? = outcome, case .success(let status)? = report else { return .notSetUp(.unreadableReport) }

        // Rule 7: once the script is there its report decides, because the script is what runs tmux. It comes before
        // rules 8 and 9: with no tmux the server is down too, and rule 9 would say the desk server is off.
        if !status.tools.contains(where: { $0.name == "tmux" && $0.path != nil }) { return .notSetUp(.tmuxMissing) }

        // Rule 8: nobody logged in at the screen.
        if status.consoleUser == nil { return .waitingForLogin }
        // Rule 8a: another account at the screen and no desk server, as `StateResolver`'s rule 5a (issue 294).
        if status.consoleIsAnotherAccount && !status.serverUp { return .waitingForLogin }
        // Rule 9: somebody logged in, desk server down.
        if !status.serverUp { return .notSetUp(.deskServerDown) }
        // Rule 10: only a sign-in check that said "ok" counts as working.
        return .ready(signIns: status.signIns == .yes)
    }
}
