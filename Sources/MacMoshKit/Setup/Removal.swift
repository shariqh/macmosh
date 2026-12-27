import Foundation

/// `remove` stopped before the workhorse left the list. The reason has already been said to the
/// person (and `ui.finish` has run); the command only needs to exit with a failure.
public enum RemovalError: Error, Equatable {
    case stopped(String)
}

/// `macmosh remove` (design 7.11): takes MacMosh off a workhorse, then off this Mac's list.
///
/// Over ssh it runs the workhorse script's `uninstall` with this Mac's public key, and nothing else:
/// the script deletes one line of `authorized_keys`, never the file, and refuses an empty key.
/// The key is sent only when it is MacMosh's own; with any other key file it asks `--keep-key`,
/// and `authorized_keys` is not touched (issue #286). A script older than 0.14.4 refuses `--keep-key`
/// as a usage error, so the removal stops there with nothing touched.
public struct Removal: Sendable {
    /// The six things design 7.11 says MacMosh puts on a workhorse, in plain words.
    public static let whatIsRemoved: [String] = [
        "The MacMosh script: ~/.macmosh/macmosh-host",
        "Its tmux settings: ~/.macmosh/tmux.conf",
        "Your desk definitions: ~/.macmosh/desks.tsv",
        "Its log: ~/.macmosh/host.log",
        "The login agent that starts the desk server: ~/Library/LaunchAgents/io.github.shariqh.macmosh.host.plist",
        "The one line in ~/.ssh/authorized_keys that holds this Mac's MacMosh key. The rest of that file stays as it is.",
    ]

    /// The six things, and a seventh, MacMosh's own programs, when the remote Mac's report has a tool in
    /// `~/.macmosh/tools/bin` (#261, design step 8).
    public static func whatIsRemoved(from w: Workhorse, report: HostStatus?) -> [String] {
        let fetched = report?.tools.contains { tool in
            tool.path.map { ($0 as NSString).deletingLastPathComponent.hasSuffix("/.macmosh/tools/bin") } ?? false
        } ?? false
        return fetched ? whatIsRemoved + ["Programs MacMosh got for \(w.name): ~/.macmosh/tools"] : whatIsRemoved
    }

    static let question = "Type remove to go ahead: "
    static let word = "remove"
    static let openDesksKeepRunning = "Desks that are open keep running until you close them."
    static let powerChangesSentence = "Power settings changed through MacMosh, in case you want to put them back:"
    /// Said in place of the list's last item when the ssh key file setting names a key that isn't
    /// MacMosh's own: that key may be the person's everyday key, so its line is never removed.
    static func keyLineStays(name: String) -> String {
        "~/.ssh/authorized_keys stays as it is: this Mac signs in to \(name) with a key that isn't MacMosh's own."
    }
    static let keyLineLeft = "~/.ssh/authorized_keys was left as it is."
    /// Said in place of the usual last line when the script found no line holding the key.
    static func noKeyLine(name: String) -> String {
        "No line in ~/.ssh/authorized_keys on \(name) held this Mac's MacMosh key, so none was removed. The rest of MacMosh is off \(name)."
    }
    /// The uninstall is one short ssh call.
    static let uninstallTimeLimit: Duration = .seconds(30)

    private let store: WorkhorseStore
    private let paths: Paths
    private let runner: CommandRunner
    private let keys: KeyManager
    private let checker: WorkhorseChecking

    public init(store: WorkhorseStore, paths: Paths, runner: CommandRunner, keys: KeyManager,
                checker: WorkhorseChecking) {
        self.store = store
        self.paths = paths
        self.runner = runner
        self.keys = keys
        self.checker = checker
    }

    /// Lists what goes, asks for the word `remove`, runs the uninstall on the workhorse (unless
    /// `forgetOnly`), prints the power changes and deletes the workhorse from the list. Any stop
    /// along the way leaves it in the list, says why, and throws `RemovalError.stopped`. A removal
    /// that asked ends by waiting for a key, as a stop does.
    /// `ui` is asked nothing when `skipQuestion` is true (a program started the command).
    /// The one status check runs before the list, so the list can name MacMosh's own programs when the report
    /// has them, and its answer is reused after the question for the uninstall.
    public func remove(_ w: Workhorse, forgetOnly: Bool, skipQuestion: Bool = false, ui: Interaction) async throws {
        // This Mac is never in the saved list and has no remote script to take off (#136).
        guard !w.isThisMac else { throw ThisMacError.notOnThisMac }
        // nil: the key step is skipped, because the key isn't MacMosh's own.
        var blob: String?
        let ownKey = keys.isMacMoshsOwnKey(for: w)
        if !forgetOnly {
            // Key first: with a missing `-i` file ssh would quietly try the user's own keys.
            guard keys.identityState(for: w) == .usable else {
                let r = CheckResult(workhorse: w, state: .notSetUp(.identityUnusable), status: nil, probes: ProbeSet(),
                                    answeredAt: nil, homeReachable: nil, checkedAt: Date())
                ui.say(StatusFormat.headline(r))
                throw stop(ui, StatusFormat.hint(r))
            }
            if ownKey {
                do {
                    blob = try keys.publicKeyBlob(for: w)
                } catch IdentityError.noPublicKey(let path) {
                    throw stop(ui, "MacMosh can't read this Mac's public key at \(path), so it can't tell \(w.name) which key line to remove. To remove it from this Mac's list alone, run: macmosh remove \(w.id) --forget-only")
                }
            }
        }

        // nil when forgetOnly: no ssh call is made.
        let checked: CheckResult? = if forgetOnly { nil } else { await checker.check(w) }

        if forgetOnly {
            ui.say("This removes \(w.name) from this Mac's list. Nothing on \(w.name) changes: what MacMosh put there stays.")
        } else {
            ui.say("Removing MacMosh from \(w.name) takes off:")
            var items = Self.whatIsRemoved(from: w, report: checked?.status)
            if !ownKey { items.remove(at: Self.whatIsRemoved.count - 1) }
            for item in items { ui.say("  - " + item) }
            if !ownKey { ui.say(Self.keyLineStays(name: w.name)) }
            ui.say(Self.openDesksKeepRunning)
        }
        if !skipQuestion {
            let answer = ui.ask(Self.question).trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer == Self.word else { throw stop(ui, "Nothing was removed.") }
        }

        if let r = checked {
            guard Self.canUninstall(r.state), let address = r.answeredAt, !address.isEmpty else {
                ui.say(StatusFormat.headline(r))
                var reason = StatusFormat.hint(r).map { $0 + " " } ?? ""
                reason += "MacMosh can't reach \(w.name) to remove itself, so nothing was removed. "
                reason += "To remove it from this Mac's list alone, run: macmosh remove \(w.id) --forget-only"
                throw stop(ui, reason)
            }
            let uninstall = blob.map { ["uninstall", "--key", $0] } ?? ["uninstall", "--keep-key"]
            let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false,
                                          remote: SSHInvocation.hostCommand(uninstall))
            let result = await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: nil,
                                          timeout: Self.uninstallTimeLimit)
            guard result.exitCode == 0, !result.timedOut else {
                let said = result.stderr.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
                var reason = result.timedOut ? "\(w.name) didn't answer in time." : "The uninstall on \(w.name) failed (exit code \(result.exitCode))."
                if !said.isEmpty { reason += " " + said }
                reason += " \(w.name) is still in your list. To remove it from this Mac's list alone, run: macmosh remove \(w.id) --forget-only"
                throw stop(ui, reason)
            }
            if blob == nil {
                ui.say("MacMosh is off \(w.name). " + Self.keyLineLeft)
            } else if Self.keyLinesRemoved(result.stdout) == 0 {
                ui.say(Self.noKeyLine(name: w.name))
            } else {
                ui.say("MacMosh is off \(w.name).")
            }
        }

        if !w.powerChanges.isEmpty {
            ui.say(Self.powerChangesSentence)
            for command in w.powerChanges { ui.say("  " + command) }
        }
        do {
            try store.remove(id: w.id)
        } catch StoreError.notFound {
            // Already gone from the list: nothing left to do.
        } catch {
            throw stop(ui, "MacMosh is off the remote Mac, but couldn't change its list: \(StatusFormat.storeMessage(error))")
        }
        // MacMosh's own mosh on this Mac serves every remote Mac, so it goes with the last one (design #261, step 11).
        // A list that can't be read removes nothing. No test covers that branch: the list would have to become
        // unreadable between `store.remove` and this read.
        if (try? store.load())?.isEmpty == true { LocalTools.removeAll(paths) }
        ui.say("\(w.name) is no longer in your list.")
        // The app runs this in a tab, and the list of power changes printed above is gone from this
        // Mac once the record is deleted: the tab waits for a key so it can be read (issue 292).
        if !skipQuestion { _ = ui.finishTab(0, reason: nil) }
    }

    /// How many `authorized_keys` lines the script's uninstall removed, from its line
    /// `key-lines-removed<TAB><n>`. nil when there is no such line: a script older than 0.14.4 says nothing.
    static func keyLinesRemoved(_ stdout: String) -> Int? {
        for line in stdout.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            if fields.count == 2, fields[0] == "key-lines-removed", let n = Int(fields[1]) { return n }
        }
        return nil
    }

    /// The states in which the key works and the script can be run. Without a script on it
    /// (`hostScriptMissing`) there is nothing to run.
    static func canUninstall(_ state: WorkhorseState) -> Bool {
        switch state {
        case .ready, .waitingForLogin: return true
        case .notSetUp(let problem):
            switch problem {
            case .hostScriptOutdated, .unreadableReport, .deskServerDown: return true
            case .notPaired, .identityUnusable, .hostScriptMissing, .tmuxMissing, .newerScript: return false
            }
        case .locked, .cantVerify, .cantReach: return false
        }
    }

    private func stop(_ ui: Interaction, _ reason: String?) -> RemovalError {
        _ = ui.finish(1, reason: reason)
        return .stopped(reason ?? "")
    }
}
