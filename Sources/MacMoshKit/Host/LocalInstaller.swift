import Foundation

/// What the refresher does for This Mac's script and login agent in one round (design #136, part 9).
public enum LocalSetupStep: Sendable, Equatable {
    case nothing
    /// No script and no tmux: nothing is written until tmux is there.
    case waitForTmux
    case firstInstall
    case installAgent
}

/// Why the first install stopped. It carries no words for a person; the refresher shows `LocalInstaller.couldntSetUp`.
public enum LocalInstallProblem: Error, Equatable {
    /// There is no `hostHome` (`MACMOSH_SUPPORT_DIR` is set), so there is no folder of this Mac's to write to.
    case noHostHome
    /// Something other than a folder, a link to one included, is where the script's folder goes.
    case notAFolder
    /// A file-system error's description.
    case couldNotWrite(String)
    /// The new file does not hold every byte written.
    case sizeDiffers
}

/// Puts the built-in script and its login agent on the Mac you sit at, in Swift against `paths.hostHome`, never
/// through a shell string, so a test's paths keep every write in its own temporary folder (design #136, part 9).
/// It uses the remote side's rule, `HostInstaller.decide`, so it never puts an older script over a newer one.
public struct LocalInstaller: Sendable {
    /// The one sentence a failed first install leaves on This Mac's page.
    public static let couldntSetUp = "Couldn't set up MacMosh's script on This Mac."

    /// What the refresher looks at on this Mac to choose the step: the script file and tmux.
    public let look: LocalLook

    /// The paths `look` is given; the refresher reads them too.
    let paths: Paths
    private let runner: CommandRunner
    private let token: @Sendable () -> String
    private let writeFile: @Sendable (Data, URL) throws -> Void

    public init(paths: Paths, runner: CommandRunner, look: LocalLook = .standard,
                token: @escaping @Sendable () -> String = HostInstaller.newToken) {
        self.init(paths: paths, runner: runner, look: look, token: token,
                  writeFile: { data, file in try data.write(to: file, options: .withoutOverwriting) })
    }

    /// Tests pass a write that stops short or fails. The real one never writes over an existing file.
    init(paths: Paths, runner: CommandRunner, look: LocalLook = .standard,
         token: @escaping @Sendable () -> String = HostInstaller.newToken,
         writeFile: @escaping @Sendable (Data, URL) throws -> Void) {
        self.paths = paths
        self.runner = runner
        self.look = look
        self.token = token
        self.writeFile = writeFile
    }

    /// Design part 9's steps 1, 3 and 4 (Ruling 6 leaves step 2 to the update tracker): with no script, the first
    /// install once tmux is there, else wait for tmux; with a script whose last report says the agent is missing,
    /// `install-agent`; otherwise nothing. A round with no report (`status` nil) never runs `install-agent`.
    public static func step(scriptExists: Bool, tmuxFound: Bool, last: CheckResult?) -> LocalSetupStep {
        guard scriptExists else { return tmuxFound ? .firstInstall : .waitForTmux }
        if last?.status?.agentInstalled == false { return .installAgent }
        return .nothing
    }

    /// The first install (design part 9): makes `hostHome` when it is missing and refuses anything there that is not
    /// a real folder, so nothing is written through a link; then writes the built-in script beside the script's
    /// place and moves it there. On a failure only this call's own file is removed.
    public func firstInstall() throws(LocalInstallProblem) {
        guard let home = paths.hostHome else { throw .noHostHome }
        if !Self.exists(home) {
            do {
                try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            } catch {
                throw .couldNotWrite(error.localizedDescription)
            }
        }
        guard LocalTools.isRealFolder(home) else { throw .notAFolder }
        try place(in: home)
    }

    /// `install-agent` through the local line, with the remote call's 30 seconds. True only on exit 0; false also
    /// when the script is not there, since nothing runs then.
    public func installAgent() async -> Bool {
        guard let result = await LocalInvocation.run(paths, ["install-agent"], runner: runner,
                                                     timeout: LocalInvocation.installTimeLimit) else { return false }
        return result.exitCode == 0 && !result.timedOut
    }

    /// Remove MacMosh from this Mac (#494, Open point 2 (a)): the script's own `uninstall --keep-key` through the
    /// local line, with the install's 30 seconds. `--keep-key` leaves `~/.ssh/authorized_keys` alone; the script
    /// removes its own files under `hostHome` and the login agent, and leaves the desk server and open desks running
    /// (`cmd_uninstall`, `host/macmosh-host`). True only on exit 0; false also when the script is not there, since
    /// nothing runs then.
    public func uninstall() async -> Bool {
        guard let result = await LocalInvocation.run(paths, ["uninstall", "--keep-key"], runner: runner,
                                                     timeout: LocalInvocation.installTimeLimit) else { return false }
        return result.exitCode == 0 && !result.timedOut
    }

    /// The update the tracker orders for This Mac (Rulings 7 and 25). The installed version is read again here, just
    /// before anything is written, because another app may have written a newer script since the check: unless
    /// `HostInstaller.decide` says `.replace`, the file is kept and this is `.ok`. With the script gone or unreadable,
    /// or its folder not a real folder, nothing is written and this is `.failed(exitCode: 1)`. Only a script that is
    /// gone is put back by the next round's first install; an unreadable one, or a folder that is not a real one,
    /// stays as it is. The file work runs on a thread of its own
    /// (`awaitOnOwnThread`, Ruling 25), not on one of Swift's shared threads.
    public func update() async -> ScriptCopyOutcome {
        let installer = self
        return await awaitOnOwnThread { installer.updateNow() }
    }

    private func updateNow() -> ScriptCopyOutcome {
        guard let home = paths.hostHome, LocalTools.isRealFolder(home),
              let script = LocalInvocation.scriptFile(paths),
              let installed = FileManager.default.contents(atPath: script.path),
              let text = String(data: installed, encoding: .utf8) else { return .failed(exitCode: 1) }
        guard HostInstaller.decide(installed: HostScript.version(in: text), builtIn: HostScript.version) == .replace
        else { return .ok }

        // The old script keeps a second name before anything is written, as the remote update's `ln -f` does
        // (`HostInstaller.updateCommand`). `link(2)` fails when the new name exists ("[EEXIST] The link named by path2
        // already exists.") and when the script has gone ("[ENOENT] The file named by path1 does not exist"; link(2),
        // this Mac's manual, read 27 December 2026), so an old `.previous` is removed first, and a script gone since
        // the read stops the update here with nothing written.
        let previous = home.appendingPathComponent("macmosh-host.previous")
        unlink(previous.path)
        guard link(script.path, previous.path) == 0 else { return .failed(exitCode: 1) }
        do {
            try place(in: home)
        } catch {
            return .failed(exitCode: 1)
        }
        return .ok
    }

    /// The first install's steps 2 to 5, shared with the update: the built-in script to `macmosh-host.new-<token>`
    /// (never over an existing file, which is another call's), its size read back, mode 755, then `rename(2)` to
    /// `macmosh-host`. "The rename() system call guarantees that an instance of new will always exist, even if the
    /// system should crash in the middle of the operation." and "If new exists, it is first removed." (rename(2), this
    /// Mac's manual, read 27 December 2026). A failure after the write removes this call's own file only.
    private func place(in home: URL) throws(LocalInstallProblem) {
        let bytes = Data(HostScript.source.utf8)
        let new = home.appendingPathComponent("macmosh-host.new-" + token())
        let script = home.appendingPathComponent("macmosh-host")
        do {
            try writeFile(bytes, new)
        } catch {
            // A file already at that name is another call's and stays; any other failure may have left a
            // part-written file, and that one is this call's.
            if (error as? CocoaError)?.code != .fileWriteFileExists { unlink(new.path) }
            throw .couldNotWrite(error.localizedDescription)
        }
        var info = stat()
        guard lstat(new.path, &info) == 0 else {
            let why = String(cString: strerror(errno))
            unlink(new.path)
            throw .couldNotWrite(why)
        }
        guard info.st_size == bytes.count else {
            unlink(new.path)
            throw .sizeDiffers
        }
        // The mode a new file gets is narrowed by the umask; set it exactly.
        guard chmod(new.path, 0o755) == 0, rename(new.path, script.path) == 0 else {
            let why = String(cString: strerror(errno))
            unlink(new.path)
            throw .couldNotWrite(why)
        }
    }

    /// Anything at that path, a link that points nowhere included: `lstat` does not follow a link.
    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }
}

/// When a failed setup step is tried again (design part 9): on the next round once, then no sooner than
/// `ScriptUpdates.retryAfter` (10 minutes) after the last failure. A good run, or asking about the other step, starts
/// afresh; the refresher asks only about a step it will run. Pure: times are passed in.
public struct LocalSetupRetry: Sendable, Equatable {
    private struct Failure: Sendable, Equatable {
        var step: LocalSetupStep
        var count: Int
        var last: Date
    }

    private var failure: Failure?

    public init() {}

    /// Whether `step` may run now. A record of another step's failures is dropped, since that step is done or no
    /// longer needed; so ask only about a step that will run. A clock that moved back counts as time enough, as
    /// `ScriptUpdates` counts it.
    public mutating func mayTry(_ step: LocalSetupStep, now: Date) -> Bool {
        guard let failure, failure.step == step else {
            self.failure = nil
            return true
        }
        if failure.count < 2 { return true }
        return now.timeIntervalSince(failure.last) >= ScriptUpdates.retryAfter || now < failure.last
    }

    /// `step` ended at `now`; `ok` false counts one more failure of it.
    public mutating func ended(_ step: LocalSetupStep, ok: Bool, now: Date) {
        guard !ok else {
            failure = nil
            return
        }
        let count = failure?.step == step ? (failure?.count ?? 0) + 1 : 1
        failure = Failure(step: step, count: count, last: now)
    }
}
