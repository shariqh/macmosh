import Foundation

/// Puts the app's script and its login agent on the Mac you sit at, for desks on This Mac (issue #136, design part 9).
/// It works in Swift against `paths.hostHome`, never through a shell string, so a test's `Paths` keeps it in a temporary
/// folder; the remote update command (`HostInstaller.updateCommand`) names `~/.macmosh` and would ignore that. Like the
/// remote side it never puts an older script over a newer one: it reads the version of the script that is there and
/// asks `HostInstaller.decide`.
public struct LocalInstaller: Sendable {
    /// The three things a round may have to do.
    public enum Step: Sendable, Equatable {
        /// No script: write it, then load the agent.
        case install
        /// The script there is older than the app's: replace it, keeping the old one as `macmosh-host.previous`.
        case update
        /// The script is there and the last report said the login agent is missing: load it.
        case agent
    }

    /// What one round's `ensure` did.
    public enum Outcome: Sendable, Equatable {
        /// Nothing was due.
        case nothing
        /// There is no script and no tmux, so nothing was written; the check says "Needs tmux".
        case needsTmux
        /// A step was due and failed lately; it is tried again later (`LocalSetupRetry`). Also the agent after a failed
        /// load while This Mac is neither Ready nor in the state that runs it (step 4 of `ensure`).
        case waiting(Step)
        case done(Step)
        /// The step failed; `problem` is the sentence for This Mac's page.
        case failed(Step, problem: String)

        /// The sentence a failure leaves on This Mac's page; nil for every other outcome.
        public var problem: String? {
            if case .failed(_, let problem) = self { return problem }
            return nil
        }
    }

    /// On This Mac's page when the first install or the agent failed.
    public static let setUpFailed = "Couldn't set up MacMosh's script on This Mac."

    static let scriptName = "macmosh-host"
    static let previousName = "macmosh-host.previous"

    private let runner: CommandRunner
    private let paths: Paths
    private let findTool: @Sendable (String) -> String?
    private let token: @Sendable () -> String
    private let files: ScriptFiles

    /// `findTool` looks through the app's own `PATH`, then Homebrew's folders (`ToolFinder`), as the status check does.
    public init(runner: CommandRunner, paths: Paths,
                findTool: @escaping @Sendable (String) -> String? = { ToolFinder.find($0) },
                token: @escaping @Sendable () -> String = HostInstaller.newToken) {
        self.init(runner: runner, paths: paths, findTool: findTool, token: token, files: .standard)
    }

    init(runner: CommandRunner, paths: Paths, findTool: @escaping @Sendable (String) -> String?,
         token: @escaping @Sendable () -> String, files: ScriptFiles) {
        self.runner = runner
        self.paths = paths
        self.findTool = findTool
        self.token = token
        self.files = files
    }

    /// One round's setup, before This Mac's check, from `last`, This Mac's result in the round before:
    /// 1. No script: with no tmux nothing is written; otherwise the first install, then `install-agent`.
    /// 2. The last check said the script speaks another protocol, and the script there is older than the app's: the
    ///    update. A routine update is ordered by `ScriptUpdates` instead.
    /// 3. The last report said the login agent is missing: `install-agent`. It never runs otherwise: it unloads a running
    ///    agent before loading it (`host/macmosh-host`, `cmd_install_agent`), and whether that ends running desks is
    ///    unverified.
    /// 4. The last load of the agent failed (`retry.agentFailed`). `install-agent` writes its plist before
    ///    `launchctl bootstrap`, and the report's agent record only checks that the file is there, so after a failed
    ///    load the report says "installed" and step 3 never comes. While the last check says the desk server is off,
    ///    `install-agent` again; a Ready check ends it; any other state leaves it waiting.
    /// A step that failed lately waits as `retry` says, and runs nothing.
    public func ensure(last: CheckResult?, retry: LocalSetupRetry = LocalSetupRetry(), now: Date = Date()) async -> Outcome {
        guard let home = paths.hostHome else { return .nothing }
        let script = home.appendingPathComponent(Self.scriptName)
        let step: Step
        if !files.exists(script) {
            guard findTool("tmux") != nil else { return .needsTmux }
            step = .install
        } else if last?.state == .notSetUp(.hostScriptOutdated), [.install, .replace].contains(decision(script)) {
            step = .update
        } else if let report = last?.status, !report.agentInstalled {
            step = .agent
        } else if retry.agentFailed {
            switch last?.state {
            case .ready?: return .nothing
            case .notSetUp(.deskServerDown)?: step = .agent
            default: return .waiting(.agent)
            }
        } else {
            return .nothing
        }
        guard retry.mayTry(step, now: now) else { return .waiting(step) }
        switch step {
        case .install:
            guard write(in: home, replacing: false) else { return .failed(.install, problem: Self.setUpFailed) }
            return await loadAgent() ? .done(.install) : .failed(.install, problem: Self.setUpFailed)
        case .update:
            return write(in: home, replacing: true)
                ? .done(.update) : .failed(.update, problem: ScriptUpdateWords.couldntUpdate(ThisMac.name))
        case .agent:
            return await loadAgent() ? .done(.agent) : .failed(.agent, problem: Self.setUpFailed)
        }
    }

    /// The tracker's copy for This Mac (`ScriptUpdates`, through `MenuRefresher.copier`): the update, when the script
    /// there is older. The same or a newer one is kept, and that counts as done. A script gone meanwhile is not put back
    /// here; the next round's `ensure` does the first install.
    public func update() async -> ScriptCopyOutcome {
        guard let home = paths.hostHome else { return .failed(exitCode: 1) }
        let script = home.appendingPathComponent(Self.scriptName)
        guard files.exists(script) else { return .failed(exitCode: 1) }
        switch decision(script) {
        case .keep, .tooNew: return .ok
        case .install, .replace: return write(in: home, replacing: true) ? .ok : .failed(exitCode: 1)
        }
    }

    /// `HostInstaller.decide` for the script at `script`, read from its `MACMOSH_HOST_VERSION=` line. A script with
    /// no such line counts as having no version, and `decide` gives `.install`; `ensure` and `update` replace it as
    /// they replace an older one.
    private func decision(_ script: URL) -> HostInstaller.Decision {
        HostInstaller.decide(installed: files.read(script).map(HostScript.version(in:)), builtIn: HostScript.version)
    }

    private func loadAgent() async -> Bool {
        let outcome = await LocalInvocation.run(paths, ["install-agent"], runner: runner,
                                                timeout: LocalInvocation.agentTimeLimit)
        if case .ok = outcome { return true }
        return false
    }

    /// The remote update's steps (`HostInstaller.updateCommand`), in Swift. With `replacing`, the script there first
    /// gets a second name, `macmosh-host.previous`, with link(2); without, the folder is made. Then the app's script
    /// goes to this call's own `macmosh-host.new-<token>`, its size is read back, its mode set to 755, and it is renamed
    /// over `macmosh-host`: `man 2 rename` says "The rename() system call guarantees that an instance of new will
    /// always exist, even if the system should crash in the middle of the operation." A failed step removes only this
    /// call's own file: a write refused because the file is already there leaves it, since it is another call's.
    private func write(in home: URL, replacing: Bool) -> Bool {
        let script = home.appendingPathComponent(Self.scriptName)
        if replacing {
            // `man 2 link`: "[EEXIST] The link named by path2 already exists.", so an old one goes first. A script gone
            // meanwhile makes the link fail, and nothing more is done.
            let previous = home.appendingPathComponent(Self.previousName)
            files.remove(previous)
            guard files.link(script, previous) else { return false }
        } else {
            do { try files.makeFolder(home) } catch { return false }
        }
        let new = home.appendingPathComponent("\(Self.scriptName).new-\(token())")
        let data = Data(HostScript.source.utf8)
        do { try files.writeNew(data, new) } catch {
            // Any other failure (a full disk, say) may have left this call's own partial file.
            if !Self.isAlreadyThere(error) { files.remove(new) }
            return false
        }
        guard files.size(new) == data.count, (try? files.makeExecutable(new)) != nil, files.rename(new, script) else {
            files.remove(new)
            return false
        }
        return true
    }

    /// Whether a write failed because its file was already there. The code `Data.write` with `.withoutOverwriting`
    /// gives for it is shown by `ThisMacInstallerTests.anotherCallsFileIsNeitherWrittenOverNorRemoved`; the POSIX
    /// code is checked too, directly and as the underlying error.
    static func isAlreadyThere(_ error: Error) -> Bool {
        if (error as? CocoaError)?.code == .fileWriteFileExists { return true }
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(EEXIST) { return true }
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            return under.domain == NSPOSIXErrorDomain && under.code == Int(EEXIST)
        }
        return false
    }
}

/// When a failed setup step is tried again (design part 9): on the next round, then no more often than every 10
/// minutes, as the remote update's retry (`ScriptUpdates.retryAfter`). A failure of another step counts afresh, and
/// anything but a failure or a wait starts the count again. In memory, in the refresher; pure: the time is passed in.
public struct LocalSetupRetry: Sendable, Equatable {
    private var step: LocalInstaller.Step?
    private var failures = 0
    private var since: Date?

    public init() {}

    /// Whether the last step that failed loaded the agent: `.agent`, or the first install, whose script is written
    /// before the agent is loaded. `ensure` asks only once the script is there, so a first install that failed then
    /// failed at the agent.
    public var agentFailed: Bool { step == .agent || step == .install }

    public func mayTry(_ step: LocalInstaller.Step, now: Date) -> Bool {
        guard step == self.step, failures >= 2, let since else { return true }
        // A clock set back does not hold it up.
        return now < since || now.timeIntervalSince(since) >= ScriptUpdates.retryAfter
    }

    public mutating func took(_ outcome: LocalInstaller.Outcome, now: Date) {
        switch outcome {
        case .failed(let failed, _):
            failures = failed == step ? failures + 1 : 1
            step = failed
            since = now
        case .waiting:
            break
        case .nothing, .needsTmux, .done:
            self = LocalSetupRetry()
        }
    }
}

/// The file steps `LocalInstaller` takes, one closure each, so a test can make one of them fail.
struct ScriptFiles: Sendable {
    var exists: @Sendable (URL) -> Bool
    var makeFolder: @Sendable (URL) throws -> Void
    var read: @Sendable (URL) -> String?
    /// Refuses a file that is already there: shown by `ThisMacInstallerTests`, which checks that another call's file
    /// under the same name is neither written over nor removed.
    var writeNew: @Sendable (Data, URL) throws -> Void
    var size: @Sendable (URL) -> Int?
    var makeExecutable: @Sendable (URL) throws -> Void
    var link: @Sendable (URL, URL) -> Bool
    var rename: @Sendable (URL, URL) -> Bool
    var remove: @Sendable (URL) -> Void

    static let standard = ScriptFiles(
        exists: { FileManager.default.fileExists(atPath: $0.path) },
        makeFolder: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) },
        read: { (try? Data(contentsOf: $0)).map { String(decoding: $0, as: UTF8.self) } },
        writeNew: { data, url in try data.write(to: url, options: .withoutOverwriting) },
        size: { url in
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
        },
        makeExecutable: { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: $0.path) },
        link: { Darwin.link($0.path, $1.path) == 0 },
        rename: { Darwin.rename($0.path, $1.path) == 0 },
        remove: { try? FileManager.default.removeItem(at: $0) })
}
