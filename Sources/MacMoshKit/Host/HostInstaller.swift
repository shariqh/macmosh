import Foundation

/// How one automatic copy of the script ended (design rule 5).
public enum ScriptCopyOutcome: Sendable, Equatable { case ok, failed(exitCode: Int32), timedOut, noKey }

/// Why the script or its login agent didn't install. The text is plain words for a person.
public enum HostInstallerError: Error, Equatable {
    /// MacMosh's key can't be used, so no ssh call was made.
    case identityUnusable
    /// The copy of the script failed. `message` is ssh's or the shell's last line.
    case copyFailed(String)
    /// The script is there, but `install-agent` failed.
    case agentFailed(String)
}

/// Puts the built-in workhorse script on a workhorse and loads its login agent (design 7.5, 7.11).
///
/// Sitting 1, item 1 (2026-11-20) showed this works over ssh: `install-agent` loads the agent in the
/// login session, and the agent starts the desk server there with sign-ins working.
public struct HostInstaller: Sendable {
    public enum Decision: Equatable, Sendable { case install, replace, keep, tooNew }

    /// The remote command of the checklist's copy, the first call: the script arrives on standard input, goes to a
    /// new file, and replaces the old one only once it holds exactly `byteCount` bytes, the bytes the app sends
    /// (issue #254). When any step fails, the new file is removed and the command exits 1. `~` is left for the
    /// remote shell. The cut-off check, the `&&`/`||` grouping and the `/bin/sh -c '…'` cleanup are the automatic
    /// copy's, and the comment on `updateCommand` says why each is safe; `ScriptInstallCommandTests` runs this
    /// command through the same four shells. It keeps `mkdir -p` and has no `ln -f`, because the checklist also
    /// puts the script on a Mac that has none.
    public static func copyCommand(byteCount: Int) -> String {
        let new = "~/.macmosh/macmosh-host.new"
        return "mkdir -p ~/.macmosh && cat > \(new) && wc -c < \(new) | grep -qx ' *\(byteCount)' && chmod 755 \(new) && mv \(new) ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f \(new); exit 1'"
    }
    /// The remote command of the second call.
    static let agentCommand = SSHInvocation.remoteScript + " install-agent"
    /// Each call is short; ssh's own connect limit is 5 seconds.
    static let timeLimit: Duration = .seconds(30)

    private let runner: CommandRunner
    private let paths: Paths
    private let token: @Sendable () -> String

    public init(runner: CommandRunner, paths: Paths, token: @escaping @Sendable () -> String = HostInstaller.newToken) {
        self.runner = runner
        self.paths = paths
        self.token = token
    }

    /// 16 lower-case hexadecimal characters from `UInt64.random(in: .min ... .max)`, zero-padded.
    public static func newToken() -> String {
        let hex = String(UInt64.random(in: .min ... .max), radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    /// The remote command of the automatic update (design rules 3 and 7), with `token` in the name of its one
    /// temporary file and `byteCount` the bytes the app sends on standard input. The script arrives on standard
    /// input. The command is one line; `ScriptUpdateCommandTests` runs it through `/bin/sh`, `/bin/zsh`, `/bin/bash`
    /// and `/bin/csh`, and no page states that every login shell reads one line alike. `~` is left for the remote shell.
    ///
    /// Why each step is safe:
    /// - `ln -f` first gives the old script a second name, `macmosh-host.previous`, before anything is written:
    ///   `man 1 ln` says "-f If the target file already exists, then unlink it so that the link may occur."
    ///   `macmosh-host` itself is not touched until the last step. If the script has gone, `ln` fails and the
    ///   `&&` chain sends nothing further. There is no `mkdir -p`: a copy is only sent to a Mac that reported a script.
    /// - `cat > …new-T` writes this call's own file, so no two calls write one file and the checklist's
    ///   `macmosh-host.new` is never used here.
    /// - `wc -c < … | grep -qx ' *N'` is the cut-off check: `man wc` says "-c The number of bytes in each input file
    ///   is written to the standard output"; no page states that macOS `wc` pads the number with spaces, which is why
    ///   the pattern allows them. `man grep` says "-q … Quiet mode" and "-x … Only input lines selected against an
    ///   entire fixed string or regular expression are considered to be matching lines." So `grep` exits 0 only when
    ///   the file holds exactly `byteCount` bytes. A call cut off by the time limit leaves `cat` at the end of its
    ///   input with exit 0 (no page states it directly), so without this a partial file would be put in place.
    /// - `chmod 755`, then `mv … macmosh-host` in the same folder. `man 2 rename` says "The rename() system call
    ///   guarantees that an instance of new will always exist, even if the system should crash in the middle of the
    ///   operation." `man 1 mv` says "As the rename(2) call does not work across file systems, mv uses cp(1) and
    ///   rm(1) to accomplish the move."; no page states directly that `mv` within one file system calls rename(2).
    ///   Running desks and a kept desk's `macmosh-host keep` helper are not stopped or reloaded: this command stops
    ///   and reloads nothing. For a file a process has open when its name is replaced, `man 2 rename` says "If new
    ///   exists, it is first removed." and `man 2 unlink` says "If one or more process have the file open when the
    ///   last link is removed, the link is removed, but the removal of the file is delayed until all references to it
    ///   have been closed." Here the old file keeps a name besides: the command's own `ln -f` keeps it as
    ///   `macmosh-host.previous`. No page states whether a running desk or its helper holds the old file open.
    /// - `&&` and `||`: `man zshmisc` says "If two pipelines are separated by `&&', the second pipeline is executed
    ///   only if the first succeeds (returns a zero status)." and "Both operators have equal precedence and are left
    ///   associative." `man bash` says "command2 is executed if, and only if, command1 returns an exit status of zero."
    ///   and "Of these list operators, && and || have equal precedence". `man csh` says "Commands and pipelines can
    ///   also be joined into sequences with `||' or `&&', indicating, as in the C language, that the second is to be
    ///   executed only if the first fails or succeeds respectively."; in C `&&` binds tighter than `||`, and
    ///   `a && b && c || d` groups as `(a && b && c) || d` under either rule. So the part after `||` runs only when a
    ///   step before it failed. No page on this Mac states how fish groups `&&` and `||`; the checklist's command
    ///   already needs fish 3.0 or later for `&&`.
    /// - `~` at the start of a word, also after `<` and `>`, is expanded by the remote shell, as the checklist's
    ///   command relies on: `man bash` says "The word following the redirection operator in the following
    ///   descriptions, unless otherwise noted, is subjected to brace expansion, tilde expansion, parameter expansion,
    ///   …" and `man csh` says "< name Open file name (which is first variable, command and filename expanded) as the
    ///   standard input." and "The character `~' at the beginning of a filename refers to home directories." No page
    ///   read here states it for fish.
    /// - The failure part is `/bin/sh -c '…'` so that the cleanup and the exit 1 work alike in every login shell:
    ///   inside single quotes the remote shell passes `~` to `/bin/sh` unexpanded, and `/bin/sh` expands it. It
    ///   removes only this call's own file, so another call's file is never touched.
    /// - The command runs through the remote user's shell with `-c`: `man sshd` says "execution of a non-interactive
    ///   command, which sshd will execute via the user's shell using its -c option".
    public static func updateCommand(token: String, byteCount: Int) -> String {
        let new = "~/.macmosh/macmosh-host.new-\(token)"
        return "ln -f ~/.macmosh/macmosh-host ~/.macmosh/macmosh-host.previous && cat > \(new) && wc -c < \(new) | grep -qx ' *\(byteCount)' && chmod 755 \(new) && mv \(new) ~/.macmosh/macmosh-host || /bin/sh -c 'rm -f \(new); exit 1'"
    }

    /// Whether to put the built-in script on a workhorse that has `installed` (nil: none). Versions
    /// are compared number by number, so 0.10.0 is newer than 0.9.0. A newer script on the workhorse
    /// is never replaced by an older one: that is `.tooNew`. An empty version counts as none.
    public static func decide(installed: String?, builtIn: String) -> Decision {
        guard let installed, !installed.isEmpty else { return .install }
        let have = numbers(installed), want = numbers(builtIn)
        let count = max(have.count, want.count)
        for i in 0..<count {
            let a = i < have.count ? have[i] : 0
            let b = i < want.count ? want[i] : 0
            if a < b { return .replace }
            if a > b { return .tooNew }
        }
        return .keep
    }

    /// Whether `version` is `floor` or newer, compared number by number as `decide` compares them. An empty
    /// version is not (menu design 8.3: the menu's line per window needs script 0.8.0 or newer).
    public static func isAtLeast(_ version: String, _ floor: String) -> Bool {
        switch decide(installed: version, builtIn: floor) {
        case .keep, .tooNew: return true
        case .install, .replace: return false
        }
    }

    /// The numbers of a dotted version. A part that doesn't start with digits counts as 0.
    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".", omittingEmptySubsequences: false).map { part in
            Int(part.prefix { $0.isASCII && $0.isNumber }) ?? 0
        }
    }

    /// Two batch ssh calls to `address`: the script, then its login agent. Key first: with MacMosh's
    /// key unusable no ssh runs (ssh would only warn, then quietly try the user's own keys).
    public func install(on w: Workhorse, address: String) async throws {
        // This Mac's script goes in through its own local installer, never over ssh (#136).
        guard !w.isThisMac else { throw ThisMacError.notOnThisMac }
        guard KeyManager(paths: paths, runner: runner).identityState(for: w) == .usable else {
            throw HostInstallerError.identityUnusable
        }
        let copy = await ssh(w, address, Self.copyCommand(byteCount: HostScript.source.utf8.count),
                             stdin: Data(HostScript.source.utf8))
        guard copy.exitCode == 0, !copy.timedOut else {
            throw HostInstallerError.copyFailed(Self.reason(copy))
        }
        let agent = await ssh(w, address, Self.agentCommand, stdin: nil)
        guard agent.exitCode == 0, !agent.timedOut else {
            throw HostInstallerError.agentFailed(Self.reason(agent))
        }
    }

    /// The automatic update: key first (`.noKey`, no ssh), then one batch ssh call to `address` with the script on
    /// standard input. Never the agent's call, so nothing running is reloaded (design rule 3).
    public func replaceScript(on w: Workhorse, address: String) async -> ScriptCopyOutcome {
        guard !w.isThisMac else { return .failed(exitCode: 1) }
        guard KeyManager(paths: paths, runner: runner).identityState(for: w) == .usable else { return .noKey }
        let command = Self.updateCommand(token: token(), byteCount: HostScript.source.utf8.count)
        let result = await ssh(w, address, command, stdin: Data(HostScript.source.utf8))
        if result.timedOut { return .timedOut }
        return result.exitCode == 0 ? .ok : .failed(exitCode: result.exitCode)
    }

    private func ssh(_ w: Workhorse, _ address: String, _ remote: String, stdin: Data?) async -> CommandResult {
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false, remote: [remote])
        return await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: stdin, timeout: Self.timeLimit)
    }

    /// The last line ssh or the remote shell printed, or the exit code when it printed nothing.
    private static func reason(_ r: CommandResult) -> String {
        if r.timedOut { return "the remote Mac didn't answer within \(Int(timeLimit.components.seconds)) seconds" }
        let last = r.stderr.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return last.isEmpty ? "exit code \(r.exitCode)" : last
    }
}

extension HostInstallerError {
    /// The error in plain words.
    public var message: String {
        switch self {
        case .identityUnusable: return "MacMosh can't use its ssh key, so nothing was installed."
        case .copyFailed(let why): return "The script couldn't be copied: \(why)."
        case .agentFailed(let why): return "The script is there, but its login agent didn't load: \(why)."
        }
    }
}
