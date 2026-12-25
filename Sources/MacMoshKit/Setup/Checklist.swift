import Foundation

/// The four kinds of fix in design 7.5.
public enum FixKind: String, Sendable, Codable {
    /// MacMosh does it, after saying so (`prepare --fix`).
    case auto
    /// A terminal tab runs a `macmosh` command; the person types any password into ssh or `sudo` there.
    case passwordTab
    /// A switch only the person can flip, at the workhorse.
    case atWorkhorse
    /// Nothing to fix.
    case info
}

public enum CheckSide: String, Sendable, Codable { case dailyMac, workhorse }

/// Every check, in the design's order (7.5): the daily Mac's first, then the workhorse's.
public enum CheckID: String, Sendable, Codable, CaseIterable {
    case moshInstalled, terminalChosen, identityExists, opensTerminalTabs, reachesHomeNetwork, tailscaleConnected
    case remoteLoginOn, screenSharingOn, keyAccepted, osAndChip, toolsInstalled, hostScriptCurrent,
         deskServerAndSignIns, staysAwake, restartsAfterPowerCut, fileVaultStatus, homeAddressRecorded,
         firewall, protectedFolders
}

/// What to do about a check.
public enum FixAction: Sendable, Codable, Equatable {
    /// `prepare --fix` does it.
    case automatic
    /// `macmosh` arguments for a terminal tab.
    case tab([String])
    /// Numbered instructions.
    case steps([String])

    private enum CodingKeys: String, CodingKey { case kind, arguments, steps }

    /// `{"kind": "automatic"}`, `{"kind": "tab", "arguments": [...]}` or `{"kind": "steps", "steps": [...]}`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .automatic:
            try c.encode("automatic", forKey: .kind)
        case .tab(let arguments):
            try c.encode("tab", forKey: .kind)
            try c.encode(arguments, forKey: .arguments)
        case .steps(let steps):
            try c.encode("steps", forKey: .kind)
            try c.encode(steps, forKey: .steps)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "automatic": self = .automatic
        case "tab": self = .tab(try c.decode([String].self, forKey: .arguments))
        case "steps": self = .steps(try c.decode([String].self, forKey: .steps))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "unknown fix kind \(other)")
        }
    }
}

/// One line of the checklist.
public struct CheckOutcome: Sendable, Codable, Equatable {
    public var id: CheckID
    public var side: CheckSide
    /// nil: information only, or MacMosh couldn't tell.
    public var passed: Bool?
    public var fix: FixKind
    public var title: String
    public var detail: String
    public var action: FixAction?

    public init(id: CheckID, side: CheckSide, passed: Bool?, fix: FixKind, title: String, detail: String,
                action: FixAction?) {
        self.id = id
        self.side = side
        self.passed = passed
        self.fix = fix
        self.title = title
        self.detail = detail
        self.action = action
    }
}

/// What the daily Mac's checks look at besides MacMosh's own files: which programs exist, and
/// whether iTerm2 is installed. Tests pass a stand-in.
struct LocalMac: Sendable {
    var isExecutable: @Sendable (String) -> Bool
    var searchPath: String?
    var iTermInstalled: @Sendable () -> Bool

    static let iTermPath = "/Applications/iTerm.app"

    static var real: LocalMac {
        LocalMac(isExecutable: { FileManager.default.isExecutableFile(atPath: $0) },
                 searchPath: ProcessInfo.processInfo.environment["PATH"],
                 iTermInstalled: { FileManager.default.fileExists(atPath: LocalMac.iTermPath) })
    }
}

/// `macmosh prepare` (design 7.5): every check on the daily Mac and the workhorse, the automatic
/// fixes, and the two terminal-tab flows the checklist points to.
///
/// What `--fix` may do by itself is fixed here: install mosh on this Mac with Homebrew, or put mosh on this Mac
/// from MacMosh's own build when it has no Homebrew, create MacMosh's own key when none is there, install mosh and
/// tmux on the workhorse with its Homebrew, fetch tmux and mosh-server into MacMosh's folder on the remote Mac when it
/// has no Homebrew and, where Homebrew is installed, fetch again MacMosh's own tmux or mosh-server when it doesn't run,
/// put the script and its login agent there, ask the login agent to start a stopped desk server, and save the home
/// address. It never runs `sudo`, never changes a power, sharing or security setting, and never
/// restarts the desk server (that closes desks, so it waits for the person to type `restart`).
public struct Checklist: Sendable {
    /// Homebrew's own install command, copied from https://brew.sh on 2026-11-20 ("Install Homebrew").
    public static let homebrewInstallCommand =
        "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
    /// The workhorse's missing tools, by their Homebrew formulas, with Homebrew's folders added to the end of `PATH` as
    /// the script does. Only the missing ones (design #261, step 5), so a tmux in use is never replaced.
    static func workhorseBrewCommand(_ formulas: [String]) -> String {
        "PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; brew install " + formulas.joined(separator: " ")
    }
    /// Asks macOS to run the login agent now, in the login session. Without `-k`, so a running agent is left alone.
    static let kickstartCommand = "launchctl kickstart \"gui/$(id -u)/\(MacMoshInfo.agentLabel)\""
    /// The remote command that puts a program, checked on this Mac, into MacMosh's own folder on a remote Mac without
    /// Homebrew (design #261, step 3): `name` is its file name there, `tmux` or `mosh-server`. The program arrives on
    /// standard input; `token` names this call's one temporary file, `byteCount` is the program's size and
    /// `versionTest` what follows the program's path in its one run (`versionTest(program:version:)`).
    ///
    /// It is built like `HostInstaller.updateCommand`, whose comment gives the source for each step, and like it uses
    /// only `&&`, `||`, `|` and `<`, so `ToolCopyCommandTests` runs it alike through `/bin/sh`, `/bin/zsh`, `/bin/bash`
    /// and `/bin/csh`. One step more: the program runs once before it is moved into place, so a program the remote
    /// Mac will not run is never put there. The run counts by the line it prints, not by its exit code: `man bash`
    /// says "The return status of a pipeline is the exit status of the last command, unless the pipefail option is
    /// enabled.", and `man zshoptions` says of PIPE_FAIL "By default, … the exit status … reflects that of the
    /// rightmost element of a pipeline." A program macOS refuses at start is expected to print nothing on standard
    /// output (unverified; the tools probe and the sitting check it), so `grep` fails; one that prints the line and
    /// then fails would pass (no test covers a person's startup files that set pipefail).
    /// Every failure removes only this call's file, so the program already in place stays.
    ///
    /// With `asNext`, the program goes to `<name>.next` instead, never over the one in place, which may be running the
    /// desk server; the script's `start` moves it into place when the server is down (design #261, "Later: new pins").
    /// The temporary file keeps its name, which the script's uninstall removes. Without `asNext`, tmux straight into
    /// place also removes `tmux.next`, an older tmux still waiting there, so the next `start` cannot move it over the
    /// new one. Only that one path, and only for tmux.
    public static func toolCopyCommand(name: String, token: String, byteCount: Int, versionTest: String,
                                       asNext: Bool = false) -> String {
        let new = "~/.macmosh/tools/bin/\(name).new-\(token)"
        let target = "~/.macmosh/tools/bin/\(name)" + (asNext ? ".next" : "")
        let dropWaiting = name == "tmux" && !asNext ? " && rm -f ~/.macmosh/tools/bin/tmux.next" : ""
        return "mkdir -p ~/.macmosh/tools/bin && cat > \(new) && wc -c < \(new) | grep -qx ' *\(byteCount)' && chmod 755 \(new) && \(new) \(versionTest) && mv \(new) \(target)\(dropWaiting) || /bin/sh -c 'rm -f \(new); exit 1'"
    }

    /// The test run of `toolCopyCommand` (design #261, step 3): tmux's `-V` must print exactly `tmux <version>`, and
    /// `mosh-server --version` must print `(mosh <version>)` somewhere, as mosh prints "mosh-server (" PACKAGE_STRING
    /// ") [build " BUILD_VERSION "]" to standard output. Without `-F` (man grep: "Interpret pattern as a set of fixed
    /// strings"), `grep` reads the line as a pattern, so its dots match any character; the design's exact strings keep
    /// it so.
    public static func versionTest(program: String, version: String) -> String {
        program == "tmux" ? "-V | grep -qx 'tmux \(version)'" : "--version | grep -q '(mosh \(version))'"
    }

    /// The remote command that puts a tool's licence notices, `<name>-LICENSES.tar.gz` with `name` `tmux` or `mosh`,
    /// beside its program (design #261, step 3), before the program itself, so a program in place always has them.
    /// Built like `toolCopyCommand`, without the run.
    public static func licenceCopyCommand(name: String, token: String, byteCount: Int) -> String {
        let file = "~/.macmosh/tools/licenses/\(name)-LICENSES.tar.gz"
        let new = "\(file).new-\(token)"
        return "mkdir -p ~/.macmosh/tools/licenses && cat > \(new) && wc -c < \(new) | grep -qx ' *\(byteCount)' && chmod 644 \(new) && mv \(new) \(file) || /bin/sh -c 'rm -f \(new); exit 1'"
    }
    /// Homebrew can take minutes to build or download.
    static let brewTimeLimit: Duration = .seconds(600)
    /// The short ssh calls: the script's version, the kickstart, the desk server's restart.
    static let shortTimeLimit: Duration = .seconds(30)
    /// Each copy of a fetched program or its licences: about 1.9 MB for tmux, so more than the short calls get
    /// (design #261, step 3).
    static let toolCopyTimeLimit: Duration = .seconds(120)

    static let restartQuestion = "Type restart to go ahead: "
    static let restartWord = "restart"
    static let yesQuestion = "Type yes to run it: "
    static let yesWord = "yes"

    private let runner: CommandRunner
    private let paths: Paths
    private let store: WorkhorseStore
    private let checker: StatusChecker
    private let keys: KeyManager
    private let hints: HintsProvider
    /// Where a tool for a remote Mac without Homebrew is fetched from (design #261, step 2): the real network in
    /// `macmosh prepare`, a stand-in in tests.
    private let network: UpdateNetwork
    private let local: LocalMac
    /// What it fetches, tmux first: `ToolPins.all`, or stand-ins in tests.
    private let pins: [ToolPin]
    /// Names each copy's one temporary file on the remote Mac, and the install's temporary files on this Mac.
    private let token: @Sendable () -> String
    /// Whether a file written on this Mac carries a quarantine mark (`LocalTools`).
    private let quarantined: @Sendable (URL) -> Bool

    public init(runner: CommandRunner, paths: Paths, store: WorkhorseStore, checker: StatusChecker,
                keys: KeyManager, hints: HintsProvider, network: UpdateNetwork) {
        self.init(runner: runner, paths: paths, store: store, checker: checker, keys: keys, hints: hints,
                  network: network, local: .real)
    }

    init(runner: CommandRunner, paths: Paths, store: WorkhorseStore, checker: StatusChecker,
         keys: KeyManager, hints: HintsProvider, network: UpdateNetwork, local: LocalMac,
         pins: [ToolPin] = ToolPins.all, token: @escaping @Sendable () -> String = HostInstaller.newToken,
         quarantined: @escaping @Sendable (URL) -> Bool = LocalTools.carriesQuarantine) {
        self.runner = runner
        self.paths = paths
        self.store = store
        self.checker = checker
        self.keys = keys
        self.hints = hints
        self.network = network
        self.local = local
        self.pins = pins
        self.token = token
        self.quarantined = quarantined
    }

    // MARK: - Looking

    /// Everything one look found: the outcomes, and what the fixes need to act on them.
    private struct Look {
        var workhorse: Workhorse
        var outcomes: [CheckOutcome]
        var result: CheckResult
        var brewPath: String?
    }

    /// Runs every check and changes nothing. The outcomes come in `CheckID`'s order.
    public func run(for w: Workhorse) async -> [CheckOutcome] {
        await look(w).outcomes
    }

    /// iTerm2 when it is installed, otherwise Terminal, unless the setting names one.
    static func chosenTerminal(setting: TerminalApp?, iTermInstalled: Bool) -> TerminalApp {
        setting ?? (iTermInstalled ? .iterm2 : .appleTerminal)
    }

    private func look(_ given: Workhorse) async -> Look {
        // The saved copy, when there is one: a fix may just have saved something new about it.
        let w = (try? store.find(given.id)).flatMap { $0.id == given.id ? $0 : nil } ?? given
        let setting = (try? store.loadSettings())?.terminal
        let mosh = ToolFinder.find("mosh", path: local.searchPath, folders: LocalTools.searchFolders(paths),
                                   isExecutable: local.isExecutable)
        let brew = ToolFinder.find("brew", path: local.searchPath, isExecutable: local.isExecutable)
        async let found = hints.hints(for: w)
        async let checked = checker.check(w)
        let facts = DailyMacFacts(
            moshPath: mosh, brewPath: brew,
            terminal: Self.chosenTerminal(setting: setting, iTermInstalled: local.iTermInstalled()),
            terminalFromSetting: setting != nil,
            identity: keys.identityState(for: w),
            ownKey: w.identityFile?.isEmpty ?? true,
            identityPath: (w.identityFile?.isEmpty ?? true) ? "~/.ssh/macmosh_ed25519" : w.identityFile ?? "",
            tailscaleRunning: await found.tailscaleRunning)
        let result = await checked
        let installed = await installedScript(w, result)
        let outcomes = DailyMacChecks.outcomes(facts)
            + WorkhorseChecks.outcomes(result, saved: w, installed: installed, builtIn: HostScript.version)
        return Look(workhorse: w, outcomes: outcomes, result: result, brewPath: brew)
    }

    /// The script on the workhorse, as far as one check can tell. A report gives its version, and so does a
    /// report's header line when the rest couldn't be read. Without either, when ssh signed in, the script is
    /// asked for its version once, so a newer script is never mistaken for an old one. A shell start-up file
    /// may print before the version, so the last plain version in the answer counts.
    private func installedScript(_ w: Workhorse, _ r: CheckResult) async -> InstalledScript {
        if let report = r.status { return .version(report.scriptVersion) }
        guard let address = WorkhorseChecks.signedInAddress(r) else { return .unreadable }
        switch r.state {
        case .notSetUp(.hostScriptMissing):
            return .absent
        case .notSetUp(.hostScriptOutdated), .notSetUp(.unreadableReport):
            if let reported = r.reportedScriptVersion { return .version(reported) }
            let result = await ssh(w, address, SSHInvocation.hostCommand(["version"]), timeout: Self.shortTimeLimit)
            guard case .ok(let out) = SSHProbe.classify(result) else { return .unreadable }
            let pieces = out.split { $0.isNewline || $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
                .map { $0.trimmingCharacters(in: .whitespaces) }
            return pieces.last(where: HostStatus.isPlainVersion).map { .version($0) } ?? .unreadable
        default:
            return .unreadable
        }
    }

    // MARK: - Fixing

    /// Says each automatic fix through `progress`, then does it, in the checklist's order. Then looks
    /// again and returns the fresh outcomes. A fix that fails is said and the rest go on.
    ///
    /// One press is enough (design #261, task 7). A remote Mac with no report, or with an older script, can only
    /// show some of what it needs once the new script is there: with no report the tools and the desk server can't
    /// be checked, so they get no automatic fix, and the copies for a remote Mac without Homebrew wait for the new
    /// script (row 6). So after the script went in on such a remote Mac, the checklist looks once more and runs the
    /// automatic fixes that look finds and that weren't run yet. Never more than one extra look. The one fix that may
    /// run twice is starting the desk server: it fails without tmux, so when the extra pass ran the tools fix (even one
    /// that failed) and the extra look found the server down, it is asked again. That is safe: `kickstartCommand` has
    /// no `-k`, so a running agent is left alone. `toolsInstalled` comes before `deskServerAndSignIns` in `CheckID`'s
    /// order, so the tools go in first.
    public func applyAutomaticFixes(for w: Workhorse, progress: @Sendable (String) -> Void) async -> [CheckOutcome] {
        let before = await look(w)
        let fetched = FetchedThisPress()
        var ran: Set<CheckID> = []
        var scriptInstalled = false
        for outcome in before.outcomes where outcome.passed == false && outcome.action == .automatic {
            switch await fix(outcome.id, before, fetched: fetched, progress: progress) {
            case .notAutomatic: continue
            case .tried: break
            case .scriptInstalled: scriptInstalled = true
            }
            ran.insert(outcome.id)
        }
        let report = before.result.status
        // As the script row decides: a report with no version counts as no script.
        let olderScript = report.map {
            [.install, .replace].contains(HostInstaller.decide(installed: $0.scriptVersion, builtIn: HostScript.version))
        } ?? false
        if scriptInstalled && (report == nil || olderScript) {
            let again = await look(before.workhorse)
            var ranAgain = false
            var toolsRanAgain = false
            for outcome in again.outcomes
            where outcome.passed == false && outcome.action == .automatic
                && (!ran.contains(outcome.id) || (outcome.id == .deskServerAndSignIns && toolsRanAgain)) {
                guard await fix(outcome.id, again, fetched: fetched, progress: progress) != .notAutomatic else { continue }
                ranAgain = true
                if outcome.id == .toolsInstalled { toolsRanAgain = true }
            }
            // Nothing changed since the extra look, so it is the answer.
            if !ranAgain { return again.outcomes }
        }
        if ran.isEmpty { progress("Nothing to fix automatically.") }
        return await look(before.workhorse).outcomes
    }

    /// What `fix` did with one outcome.
    private enum FixRun: Equatable {
        /// The check has no automatic fix here.
        case notAutomatic
        /// The fix was said and tried, or found nothing to act on.
        case tried
        /// The script and its login agent went in.
        case scriptInstalled
    }

    /// Says the automatic fix for `id` through `progress`, then does it, from what `look` found. `fetched` holds the
    /// press's downloads, so this Mac and the remote Mac share one.
    private func fix(_ id: CheckID, _ look: Look, fetched: FetchedThisPress,
                     progress: @Sendable (String) -> Void) async -> FixRun {
        let name = look.workhorse.name
        switch id {
        case .moshInstalled:
            guard let brew = look.brewPath else {
                await putMoshOnThisMac(fetched: fetched, progress: progress)
                return .tried
            }
            progress("Installing mosh on this Mac with Homebrew: brew install mosh")
            let r = await runner.run(brew, ["install", "mosh"], environment: [:], stdin: nil, timeout: Self.brewTimeLimit)
            if r.exitCode != 0 || r.timedOut { progress(Self.failed(r)) }
        case .identityExists:
            progress("Creating MacMosh's own ssh key: ~/.ssh/macmosh_ed25519")
            do { try await keys.ensureIdentity() } catch { progress("That didn't work: \(error)") }
        case .toolsInstalled:
            guard let address = WorkhorseChecks.signedInAddress(look.result), let report = look.result.status,
                  let fix = WorkhorseChecks.toolsFix(report, pins: pins) else { return .tried }
            switch fix {
            case .homebrew(let formulas):
                progress("Installing \(formulas.joined(separator: " and ")) on \(name) with its Homebrew: brew install \(formulas.joined(separator: " ")). This can take a few minutes.")
                let r = await ssh(look.workhorse, address, [Self.workhorseBrewCommand(formulas)],
                                  timeout: Self.brewTimeLimit)
                if r.exitCode != 0 || r.timedOut { progress(Self.failed(r)) }
            case .fetch(let programs):
                await fetchTools(programs, for: look.workhorse, address: address,
                                 ownTmuxInPlace: WorkhorseChecks.ownTmuxInPlace(report),
                                 offerHomebrew: !report.tools.contains { $0.name == "brew" && $0.path != nil },
                                 fetched: fetched, progress: progress)
            }
        case .hostScriptCurrent:
            guard let address = WorkhorseChecks.signedInAddress(look.result) else { return .tried }
            progress("Installing macmosh-host \(HostScript.version) and its login agent on \(name).")
            do {
                try await HostInstaller(runner: runner, paths: paths).install(on: look.workhorse, address: address)
                return .scriptInstalled
            } catch let error as HostInstallerError {
                progress("That didn't work. " + error.message)
            } catch {
                progress("That didn't work: \(error)")
            }
        case .deskServerAndSignIns:
            guard let address = WorkhorseChecks.signedInAddress(look.result) else { return .tried }
            progress("Starting the desk server on \(name) through its login agent.")
            let r = await ssh(look.workhorse, address, [Self.kickstartCommand], timeout: Self.shortTimeLimit)
            if r.exitCode != 0 || r.timedOut { progress(Self.failed(r)) }
        case .homeAddressRecorded:
            progress("Saving \(name)'s home address.")
            do { try store.absorb(look.result) } catch {
                progress("That didn't work: \(StatusFormat.storeMessage(error))")
            }
        default:
            return .notAutomatic
        }
        return .tried
    }

    private static func failed(_ r: CommandResult) -> String {
        if r.timedOut { return "That didn't finish in time." }
        let last = r.stderr.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return "That didn't work (exit code \(r.exitCode))" + (last.isEmpty ? "." : ": \(last)")
    }

    private func ssh(_ w: Workhorse, _ address: String, _ remote: [String], stdin: Data? = nil,
                     timeout: Duration) async -> CommandResult {
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: true, tty: false, remote: remote)
        return await runner.run(argv[0], Array(argv.dropFirst()), environment: [:], stdin: stdin, timeout: timeout)
    }

    // MARK: - tmux and mosh-server for a remote Mac without Homebrew

    /// Design #261, steps 3 and 5: each pin that holds one of `programs` (`tmux`, `mosh-server`) is fetched and
    /// checked on this Mac, tmux's first, then each program is copied after its licences, so a program in place always
    /// has them beside it. A failed licence copy stops its program; a failure with one tool does not stop the other.
    /// Each failure says one line, then, with `offerHomebrew`, offers Homebrew's tab instead. The caller sets it only
    /// for a remote Mac without Homebrew: where Homebrew is installed, the fetch only replaces MacMosh's own programs
    /// that don't work (`WorkhorseChecks.toolsFix`), and no offer follows, as after a failed `brew install`. A program
    /// no pin holds is left alone.
    ///
    /// Where MacMosh's own tmux is in place (`ownTmuxInPlace`), it may be running the desk server, so the newer one
    /// waits at `tmux.next` for the server's next start (design #261, "Later: new pins"). mosh-server is replaced in
    /// place: a running one keeps the file it started from.
    ///
    /// A pin this press already downloaded for this Mac comes from `press`, and its `Getting` line is not said again.
    func fetchTools(_ programs: [String], for w: Workhorse, address: String, ownTmuxInPlace: Bool, offerHomebrew: Bool,
                    fetched press: FetchedThisPress = FetchedThisPress(),
                    progress: @Sendable (String) -> Void) async {
        func fail(_ line: String) {
            progress(line)
            if offerHomebrew {
                progress("Or install Homebrew instead: run macmosh " + ShellQuote.join(["prepare", w.id, "--install-homebrew"]))
            }
        }
        for pin in pins {
            let wanted = programs.filter { program in pin.members.contains { $0.path == program } }
            if wanted.isEmpty { continue }
            let fetched: FetchedTool
            switch await download(pin, press, progress: progress) {
            case .fetched(let tool): fetched = tool
            case .failed(let line):
                fail(line)
                continue
            }
            for program in wanted {
                guard let bytes = fetched.programs[program] else { continue }
                progress("Copying \(program) to \(w.name).")
                let licences = await ssh(w, address, [Self.licenceCopyCommand(name: pin.name, token: token(),
                                                                              byteCount: fetched.licences.count)],
                                         stdin: fetched.licences, timeout: Self.toolCopyTimeLimit)
                if let line = Self.copyFailed(licences, tool: program, on: w.name) {
                    fail(line)
                    continue
                }
                let test = Self.versionTest(program: program, version: pin.version)
                let copy = await ssh(w, address, [Self.toolCopyCommand(name: program, token: token(),
                                                                       byteCount: bytes.count, versionTest: test,
                                                                       asNext: program == "tmux" && ownTmuxInPlace)],
                                     stdin: bytes, timeout: Self.toolCopyTimeLimit)
                if let line = Self.copyFailed(copy, tool: program, on: w.name) { fail(line) }
            }
        }
    }

    /// Where the pin's files come from, as a person reads it (design #261, "What the person gets"): the host and the
    /// project, `github.com/tmux/tmux-builds`, or, for MacMosh's own build of mosh, "MacMosh's releases on GitHub".
    private static func source(of pin: ToolPin) -> String {
        let address = pin.archive.address
        if address.absoluteString.hasPrefix(ReleaseFeed.downloadBase) { return "MacMosh's releases on GitHub" }
        return ([address.host() ?? ""] + address.pathComponents.filter { $0 != "/" }.prefix(2)).joined(separator: "/")
    }

    /// One line for a fetch that went wrong (design #261, step 5). Nothing was written anywhere.
    private static func fetchFailed(_ problem: ToolFetchProblem, pin: ToolPin) -> String {
        switch problem {
        case .fetch(.transport):
            return "Couldn't reach \(pin.archive.address.host() ?? "github.com") from this Mac. Nothing changed."
        case .fetch(.status(let status)):
            return "GitHub answered \(status) for the \(pin.name) file. Nothing changed."
        case .fetch(.badRedirect), .fetch(.tooManyRedirects):
            return "GitHub sent the \(pin.name) file from a place MacMosh doesn't trust. Nothing changed."
        case .stoppedPartway:
            return "The \(pin.name) download stopped partway. Nothing changed."
        case .mismatch, .fetch(.tooLong):
            // tooLong comes only from a body stream with a byte limit, never from UpdateFetch.follow; the updater
            // reads it as a mismatch too (UpdateDownloader).
            return "The \(pin.name) file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."
        }
    }

    /// One line for a copy that went wrong, or nil when it worked (design #261, step 3). Like `failed`, it shows the
    /// last line on stderr; the copy's cleanup always exits 1, so the exit code says nothing and is left out.
    private static func copyFailed(_ r: CommandResult, tool: String, on name: String) -> String? {
        if r.timedOut {
            return "Copying \(tool) to \(name) didn't finish in \(toolCopyTimeLimit.components.seconds) seconds."
        }
        guard r.exitCode != 0 else { return nil }
        let last = r.stderr.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return "\(tool) didn't go into place on \(name), so MacMosh removed it" + (last.isEmpty ? "." : ": \(last)")
    }

    /// One press's downloads by pin name, so one mosh download serves both Macs (design #261, step 11). Only a
    /// download that worked is kept: after a failed one, the next Mac that needs the pin tries again and says its own
    /// lines.
    final class FetchedThisPress: @unchecked Sendable {
        private let lock = NSLock()
        private var tools: [String: FetchedTool] = [:]

        func tool(_ name: String) -> FetchedTool? { lock.withLock { tools[name] } }

        func keep(_ tool: FetchedTool, as name: String) { lock.withLock { tools[name] = tool } }
    }

    private enum Download {
        case fetched(FetchedTool)
        /// The one line that says what went wrong.
        case failed(String)
    }

    /// The pin's files from `press` when this press already has them; otherwise said, fetched and kept there.
    private func download(_ pin: ToolPin, _ press: FetchedThisPress,
                          progress: @Sendable (String) -> Void) async -> Download {
        if let kept = press.tool(pin.name) { return .fetched(kept) }
        progress("Getting \(pin.name) \(pin.version) from \(Self.source(of: pin)).")
        do {
            let fetched = try await ToolFetcher(network: network).fetch(pin)
            press.keep(fetched, as: pin.name)
            return .fetched(fetched)
        } catch let problem as ToolFetchProblem {
            return .failed(Self.fetchFailed(problem, pin: pin))
        } catch {
            return .failed("That didn't work: \(error)")
        }
    }

    // MARK: - mosh on this Mac without Homebrew

    // Words awaiting the maintainer's approval (#261).
    static let localHomebrewOffer = "Or install Homebrew on this Mac instead: follow the steps at https://brew.sh"

    /// Design #261, step 11. Runs only when no mosh was found, so no connection on this Mac is using one. The pin that
    /// holds `mosh-client` is fetched, or taken from this press, and `LocalTools` puts it in `<support>/Tools`. Without
    /// such a pin nothing is said.
    func putMoshOnThisMac(fetched press: FetchedThisPress, progress: @Sendable (String) -> Void) async {
        guard let pin = pins.first(where: { $0.members.contains { $0.path == "mosh-client" } }) else { return }
        let fetched: FetchedTool
        switch await download(pin, press, progress: progress) {
        case .fetched(let tool): fetched = tool
        case .failed(let line):
            progress(line)
            progress(Self.localHomebrewOffer)
            return
        }
        progress("Putting mosh on this Mac.")
        do {
            try await LocalTools(paths: paths, runner: runner, token: token, quarantined: quarantined).install(fetched)
        } catch {
            progress(Self.localInstallFailed(error))
            progress(Self.localHomebrewOffer)
        }
    }

    // Words awaiting the maintainer's approval (#261).
    /// One line for a `LocalTools.install` that stopped. A file is named by its program, never by its temporary name,
    /// in the quarantine line and in a failed write's reason.
    static func localInstallFailed(_ problem: LocalToolsProblem) -> String {
        let opening = "mosh didn't go into place on this Mac, so MacMosh removed it"
        func because(_ reason: String) -> String { opening + (reason.isEmpty ? "." : ": \(reason)") }
        switch problem {
        case .didNotRun(_, let lastLine):
            return because(lastLine.trimmingCharacters(in: .whitespaces))
        case .couldNotWrite(let reason):
            return because(reason.replacingOccurrences(of: #"\.new-[0-9a-f]+"#, with: "", options: .regularExpression))
        case .quarantined(let file):
            let program = file.range(of: ".new-").map { String(file[..<$0.lowerBound]) } ?? file
            return because("macOS marked \(program) as downloaded.")
        case .timedOut:
            return "Putting mosh on this Mac didn't finish in \(LocalTools.runTimeLimit.components.seconds) seconds."
        case .missingProgram:
            return "The mosh file on GitHub isn't the one this MacMosh expects, so it wasn't used. Nothing changed."
        }
    }

    // MARK: - Restarting the desk server

    /// For a desk server whose sign-ins don't work: lists the open desks, says they will close, asks
    /// for the word `restart`, and only then runs `macmosh-host restart-server --yes`. True when it ran.
    public func restartDeskServer(for w: Workhorse, ui: Interaction) async -> Bool {
        let r = await checker.check(w)
        let canRestart: Bool
        switch r.state {
        case .ready, .notSetUp(.deskServerDown): canRestart = true
        default: canRestart = false
        }
        guard canRestart, let address = WorkhorseChecks.signedInAddress(r) else {
            ui.say(StatusFormat.headline(r))
            if let hint = StatusFormat.hint(r) { ui.say(hint) }
            return false
        }
        let desks = r.status?.desks.map(\.name.value) ?? []
        ui.say(desks.isEmpty ? "No desks are open."
                             : "Restarting the desk server closes these desks: \(desks.joined(separator: ", ")).")
        let answer = ui.ask(Self.restartQuestion).trimmingCharacters(in: .whitespacesAndNewlines)
        guard answer == Self.restartWord else {
            ui.say("Nothing was restarted.")
            return false
        }
        let result = await ssh(w, address, SSHInvocation.hostCommand(["restart-server", "--yes"]),
                               timeout: Self.shortTimeLimit)
        guard case .ok = SSHProbe.classify(result) else {
            ui.say("The desk server didn't restart. " + Self.failed(result))
            return false
        }
        let after = await checker.check(w)
        ui.say(StatusFormat.headline(after))
        return true
    }

    // MARK: - Installing Homebrew

    /// The password tab for a workhorse with no Homebrew (design 7.5): shows Homebrew's own install
    /// command, says what it does, asks for `yes`, and hands the terminal to ssh with `-t`. The
    /// password `sudo` asks for is typed into ssh, never into MacMosh. Returns the exit code.
    public func installHomebrew(for w: Workhorse, interactive: InteractiveRunner, ui: Interaction) async -> Int32 {
        let r = await checker.check(w)
        guard r.state != .cantVerify, let address = WorkhorseChecks.signedInAddress(r) else {
            ui.say(StatusFormat.headline(r))
            return ui.finish(1, reason: StatusFormat.hint(r) ?? "MacMosh couldn't sign in to \(w.name).")
        }
        if r.status?.tools.contains(where: { $0.name == "brew" && $0.path != nil }) == true {
            ui.say("Homebrew is already installed on \(w.name).")
            return 0
        }
        ui.say("This runs on \(w.name):")
        ui.say(Self.homebrewInstallCommand)
        ui.say("It downloads Homebrew's installer from GitHub and runs it on \(w.name). The installer explains what it will do and pauses before it does it.")
        ui.say("sudo on \(w.name) will ask for the Mac's password. You are typing into ssh; MacMosh can't see it.")
        let answer = ui.ask(Self.yesQuestion).trimmingCharacters(in: .whitespacesAndNewlines)
        guard answer == Self.yesWord else {
            return ui.finish(1, reason: "Nothing was installed.")
        }
        let argv = SSHInvocation.argv(for: w, address: address, paths: paths, batch: false, tty: true,
                                      remote: [Self.homebrewInstallCommand])
        let code = await interactive.runAttached(argv, environment: [:])
        guard code == 0 else {
            return ui.finish(code, reason: "ssh ended with exit code \(code). Homebrew may not be installed; run this again to try once more.")
        }
        ui.say("Homebrew is installed. Next, install mosh and tmux with: macmosh prepare \(w.id) --fix")
        return 0
    }
}
