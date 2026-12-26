import Foundation
import Testing
@testable import MacMoshKit

/// `macmosh connect`: the three command lines, the retry loop and the checks before anything runs.
/// Nothing here starts ssh or mosh: the terminal hand-over is `FakeInteractive`.
@Suite struct ConnectTests {
    // MARK: Samples

    private func plan(mode: ConnectionMode, prediction: Prediction = .adaptive,
                      moshPath: String = "/opt/homebrew/bin/mosh",
                      locale: [String: String] = ["LANG": "en_GB.UTF-8"],
                      path: String? = "/opt/homebrew/bin:/usr/bin:/bin") -> ConnectPlan {
        ConnectPlanner.plan(workhorse: .sample(id: "mbp", name: "MacBook Pro", user: "alex", prediction: prediction),
                            desk: DeskName("website")!, mode: mode, address: "workhorse", paths: .test,
                            moshPath: moshPath, localeEnvironment: locale, path: path)
    }

    private func check(_ state: WorkhorseState, answeredAt: String? = "workhorse") -> CheckResult {
        CheckResult(workhorse: .recoverySample(), state: state, status: nil, probes: ProbeSet(),
                    answeredAt: answeredAt, homeReachable: nil, checkedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func runner(_ interactive: FakeInteractive, state: WorkhorseState = .ready(signIns: true),
                        sleeps: Recorder<Duration> = Recorder()) -> ConnectRunner {
        ConnectRunner(interactive: interactive, sleep: { await sleeps.add($0) }, stateNow: { state })
    }

    // MARK: The command lines

    @Test func theMoshLineIsSittingOnesWithMacMoshsFolderLast() {
        let p = ConnectPlanner.plan(workhorse: .sample(id: "mbp", user: "alex"), desk: DeskName("website")!, mode: .mosh,
                                    address: "workhorse", paths: .test, moshPath: "/opt/homebrew/bin/mosh",
                                    localeEnvironment: ["LANG": "en_GB.UTF-8"])
        #expect(p.argv.first == "/opt/homebrew/bin/mosh")
        #expect(p.argv.contains("--predict=adaptive"))
        #expect(p.argv.contains("--server=MOSH_SERVER_NETWORK_TMOUT=604800 PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.macmosh/tools/bin\" mosh-server"))
        #expect(Array(p.argv.suffix(7)) == ["alex@workhorse", "--", "/bin/sh", "-c",
                                            "exec \"$HOME/.macmosh/macmosh-host\" attach \"$1\"", "macmosh-host", "website"])
        #expect(p.retryOnDrop == false && p.environment["LANG"] == nil)
    }

    @Test func theServerArgumentIsTheServerCommand() {
        #expect(ConnectPlanner.serverCommand(timeout: "20")
            == "MOSH_SERVER_NETWORK_TMOUT=20 PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.macmosh/tools/bin\" mosh-server")
        #expect(plan(mode: .mosh).argv.contains("--server=" + ConnectPlanner.serverCommand()))
    }

    @Test func theMoshSshStringPinsTheKey() throws {
        let p = plan(mode: .mosh)
        let ssh = try #require(p.argv.first { $0.hasPrefix("--ssh=") })
        #expect(ssh.hasPrefix("--ssh=ssh "))
        #expect(ssh.contains("HostKeyAlias=macmosh-mbp") && ssh.contains("StrictHostKeyChecking=yes"))
    }

    @Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
    func noModeCanAskForAPassword(_ mode: ConnectionMode) throws {
        let p = plan(mode: mode)
        if mode == .mosh {
            let ssh = try #require(p.argv.first { $0.hasPrefix("--ssh=") })
            #expect(ssh.contains("PasswordAuthentication=no") && ssh.contains("KbdInteractiveAuthentication=no"))
        } else {
            #expect(p.argv.contains("PasswordAuthentication=no") && p.argv.contains("KbdInteractiveAuthentication=no"))
        }
        #expect(!p.argv.contains("PasswordAuthentication=yes") && !p.argv.contains("BatchMode=no"))
    }

    /// Issue 287: a shared connection from the user's ssh settings would carry the tab without the
    /// pinned key or the keepalive options. Sitting 1 ran these lines with `ControlPath=none`.
    @Test(arguments: [ConnectionMode.mosh, .tabs, .ssh])
    func noModeRidesASharedConnection(_ mode: ConnectionMode) throws {
        let p = plan(mode: mode)
        if mode == .mosh {
            let ssh = try #require(p.argv.first { $0.hasPrefix("--ssh=") })
            #expect(ssh.contains(" -o ControlPath=none "))
        } else {
            let dashes = try #require(p.argv.firstIndex(of: "--"))
            let options: [String] = Array(p.argv[..<dashes])
            #expect(options.indices.dropLast().contains { options[$0] == "-o" && options[$0 + 1] == "ControlPath=none" })
        }
    }

    @Test func moshsFolderIsPutOnPathWhenMissing() {
        let missing = plan(mode: .mosh, moshPath: "/opt/homebrew/bin/mosh", path: "/usr/bin:/bin")
        #expect(missing.environment["PATH"] == "/opt/homebrew/bin:/usr/bin:/bin")
        let present = plan(mode: .mosh, moshPath: "/opt/homebrew/bin/mosh", path: "/usr/bin:/opt/homebrew/bin")
        #expect(present.environment["PATH"] == nil)
        let empty = plan(mode: .mosh, moshPath: "/usr/local/bin/mosh", path: nil)
        #expect(empty.environment["PATH"]?.hasPrefix("/usr/local/bin") == true)
    }

    @Test func theMoshFolderGoesFirstOnPathEvenWithASpace() {
        let mosh = "/Users/alex/Library/Application Support/MacMosh/Tools/bin/mosh"
        let expected = "/Users/alex/Library/Application Support/MacMosh/Tools/bin:/usr/bin:/bin"
        #expect(ConnectPlanner.pathWithFolderOf(mosh, in: "/usr/bin:/bin") == expected)
        #expect(plan(mode: .mosh, moshPath: mosh, path: "/usr/bin:/bin").environment["PATH"] == expected)
    }

    @Test func tabsAndPlainSSHNoticeADeadNetwork() {
        for mode in [ConnectionMode.tabs, .ssh] {
            let p = plan(mode: mode)
            #expect(p.argv.contains("ServerAliveInterval=5") && p.argv.contains("ServerAliveCountMax=2"))
        }
        let mosh = plan(mode: .mosh)
        #expect(!mosh.argv.joined(separator: " ").contains("ServerAlive"))
    }

    @Test func tabsModeUsesControlModeAndRetries() {
        let p = plan(mode: .tabs)
        #expect(p.argv.first == "ssh" && p.argv.contains("-t"))
        #expect(Array(p.argv.suffix(3)) == ["--", "alex@workhorse", "~/.macmosh/macmosh-host attach --cc website"])
        #expect(p.retryOnDrop == true)
        #expect(p.argv.contains("BatchMode=yes") == false)
    }

    @Test func plainSSHDoesNotRetry() {
        let p = plan(mode: .ssh)
        #expect(p.retryOnDrop == false)
        #expect(Array(p.argv.suffix(3)) == ["--", "alex@workhorse", "~/.macmosh/macmosh-host attach website"])
        #expect(!p.argv.joined(separator: " ").contains("--cc"))
    }

    @Test func theIntroSaysWhatWillHappen() {
        #expect(plan(mode: .mosh).intro ==
            "Opening \"website\" on MacBook Pro over mosh. If the network drops, this tab picks up by itself.")
        #expect(plan(mode: .tabs).intro ==
            "Opening \"website\" on MacBook Pro as iTerm2 tabs. If the connection drops, the tabs close and this tab keeps trying.")
        #expect(plan(mode: .ssh).intro ==
            "Opening \"website\" on MacBook Pro over plain ssh. If the connection drops, this tab ends; your work keeps running.")
    }

    /// mosh keeps the server address it started with: "At session start, it will select a single IPv4 or IPv6
    /// server address to connect to for the lifetime of the session." (man mosh, DESCRIPTION; the page on this
    /// Mac, dated April 2013, read 14 December 2026). A mosh tab started at the home address or the local name,
    /// because the main address didn't answer (Tailscale not back yet after a wake), can't follow this Mac away
    /// from home, so its intro doesn't promise that it can (issue 300).
    @Test func aMoshTabAwayFromTheMainAddressSaysItStaysOnTheHomeNetwork() {
        let w = Workhorse.recoverySample()
        let atHome = "Opening \"website\" on MacBook Pro over mosh on the home network. If the network drops, this tab picks up by itself only there."
        for address in ["192.168.1.20", "workhorse.local"] {
            let p = ConnectPlanner.plan(workhorse: w, desk: DeskName("website")!, mode: .mosh, address: address,
                                        paths: .test, moshPath: "/opt/homebrew/bin/mosh",
                                        localeEnvironment: ["LANG": "en_GB.UTF-8"])
            #expect(p.intro == atHome, "\(address)")
            #expect(p.argv.contains("alex@\(address)"), "\(address)")
        }
        // At the main address the intro is the usual one.
        let main = ConnectPlanner.plan(workhorse: w, desk: DeskName("website")!, mode: .mosh, address: "workhorse",
                                       paths: .test, moshPath: "/opt/homebrew/bin/mosh",
                                       localeEnvironment: ["LANG": "en_GB.UTF-8"])
        #expect(main.intro == "Opening \"website\" on MacBook Pro over mosh. If the network drops, this tab picks up by itself.")
    }

    @Test func aUTF8LocaleIsSuppliedOnlyWhenMissing() {
        #expect(plan(mode: .mosh, locale: [:]).environment["LANG"] == "en_US.UTF-8")
        #expect(plan(mode: .mosh, locale: ["LANG": "C"]).environment["LANG"] == "en_US.UTF-8")
        #expect(plan(mode: .mosh, locale: ["LANG": "en_GB.UTF-8"]).environment["LANG"] == nil)
        #expect(plan(mode: .mosh, locale: ["LC_ALL": "de_DE.utf8"]).environment["LANG"] == nil)
        #expect(plan(mode: .mosh, locale: ["LC_CTYPE": "UTF-8"]).environment["LANG"] == nil)
        // Tabs and plain ssh don't run mosh, so they need no locale of their own.
        #expect(plan(mode: .tabs, locale: [:]).environment["LANG"] == nil)
    }

    /// mosh puts "[mosh] " in front of the title a program on the workhorse sets, unless MOSH_TITLE_NOPREFIX
    /// is set where mosh runs (man mosh 1.4.0: "When set, inhibits prepending \"[mosh]\" to window title.";
    /// the client adds it, src/frontend/stmclient.cc). The workhorse script's title (issue 162) is the
    /// window's or the desk's name alone, so the Mosh connection sets it, in its environment and nowhere
    /// in its command line. Tabs and plain ssh don't run mosh.
    @Test func theMoshConnectionTurnsOffMoshsTitlePrefix() {
        for p in [plan(mode: .mosh), plan(mode: .mosh, locale: [:], path: "/usr/bin")] {
            #expect(p.environment["MOSH_TITLE_NOPREFIX"] == "1")
            #expect(!p.argv.joined(separator: " ").contains("MOSH_TITLE_NOPREFIX"))
        }
        #expect(plan(mode: .mosh).environment == ["MOSH_TITLE_NOPREFIX": "1"])
        for mode in [ConnectionMode.tabs, .ssh] {
            #expect(plan(mode: mode).environment.isEmpty, "\(mode)")
            #expect(plan(mode: mode, locale: [:]).environment.isEmpty, "\(mode)")
        }
    }

    /// `LC_ALL` beats `LC_CTYPE`, which beats `LANG`; one that is empty counts as not set.
    @Test(arguments: [
        // The variable that decides isn't UTF-8, so that one is set, and only that one.
        (["LC_ALL": "C", "LANG": "en_US.UTF-8"], "LC_ALL"),
        (["LC_ALL": "de_DE.ISO8859-1", "LC_CTYPE": "en_US.UTF-8", "LANG": "en_US.UTF-8"], "LC_ALL"),
        (["LC_CTYPE": "C", "LANG": "en_US.UTF-8"], "LC_CTYPE"),
        (["LC_ALL": "", "LC_CTYPE": "C", "LANG": "en_US.UTF-8"], "LC_CTYPE"),
        (["LC_ALL": "", "LC_CTYPE": "", "LANG": ""], "LANG"),
        (["LC_ALL": "", "LANG": "C"], "LANG"),
        // The variable that decides is UTF-8, so nothing is set, whatever the ones below it say.
        (["LC_ALL": "en_US.UTF-8", "LC_CTYPE": "C", "LANG": "C"], nil),
        (["LC_CTYPE": "en_US.UTF-8", "LANG": "C"], nil),
        (["LC_ALL": "", "LANG": "en_US.UTF-8"], nil),
    ] as [([String: String], String?)])
    func theLocaleVariableThatDecidesIsTheOneSet(_ locale: [String: String], _ expected: String?) {
        let environment = plan(mode: .mosh, locale: locale).environment
        for name in ["LC_ALL", "LC_CTYPE", "LANG"] {
            #expect(environment[name] == (name == expected ? "en_US.UTF-8" : nil), "\(name) for \(locale)")
        }
    }

    @Test(arguments: Prediction.allCases)
    func thePredictionSettingIsUsed(_ prediction: Prediction) {
        #expect(plan(mode: .mosh, prediction: prediction).argv.contains("--predict=\(prediction.rawValue)"))
    }

    @Test func titleEscapeIsOSC1() {
        #expect(TabTitle.escape("website") == "\u{1B}]1;website\u{07}")
        // A title can't end the escape early or start another one.
        #expect(TabTitle.escape("a\u{07}b\u{1B}c") == "\u{1B}]1;abc\u{07}")
    }

    // MARK: Running

    @Test func retriesOnlyWhileTheConnectionDrops() async {
        let interactive = FakeInteractive(exitCodes: [255, 255, 0]); let sleeps = Recorder<Duration>()
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        let code = await ConnectRunner(interactive: interactive, sleep: { await sleeps.add($0) }, stateNow: { .cantReach(.nothingAnswers) })
            .run(plan, title: "website", ui: ScriptedInteraction())
        #expect(code == 0 && interactive.calls.count == 3)
        #expect(await sleeps.values == [.seconds(3), .seconds(3)])
    }

    @Test func aChangedKeyEndsTheRetries() async {
        let interactive = FakeInteractive(exitCodes: [255, 255, 0]); let ui = ScriptedInteraction()
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        let code = await runner(interactive, state: .cantVerify).run(plan, title: "website", ui: ui)
        #expect(code != 0 && interactive.calls.count == 1)
        #expect(ui.said.contains { $0.contains("Don't type a password") })
        #expect(ui.said.contains("Connection lost. Trying again in 3 seconds…"))
        #expect(ui.waits == 1)
    }

    @Test(arguments: [WorkhorseState.locked, .waitingForLogin, .notSetUp(.notPaired)])
    func anyOtherStateEndsTheRetriesToo(_ state: WorkhorseState) async {
        let interactive = FakeInteractive(exitCodes: [255, 0])
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        _ = await runner(interactive, state: state).run(plan, title: "website", ui: ScriptedInteraction())
        #expect(interactive.calls.count == 1)
    }

    @Test func aReadyWorkhorseIsTriedAgain() async {
        let interactive = FakeInteractive(exitCodes: [255, 0])
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        let code = await runner(interactive, state: .ready(signIns: true)).run(plan, title: "website", ui: ScriptedInteraction())
        #expect(code == 0 && interactive.calls.count == 2)
    }

    @Test func plainSSHEndsAtOnceWhenTheConnectionDrops() async {
        let interactive = FakeInteractive(exitCodes: [255, 0]); let sleeps = Recorder<Duration>()
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: false, intro: "x")
        let ui = ScriptedInteraction()
        let code = await runner(interactive, sleeps: sleeps).run(plan, title: "website", ui: ui)
        #expect(code == 255 && interactive.calls.count == 1)
        #expect(await sleeps.values.isEmpty)
        #expect(ui.waits == 1)
    }

    @Test func aNormalExitEndsTheLoop() async {
        let interactive = FakeInteractive(exitCodes: [0]); let sleeps = Recorder<Duration>(); let ui = ScriptedInteraction()
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "Opening it.")
        let code = await runner(interactive, sleeps: sleeps).run(plan, title: "website", ui: ui)
        #expect(code == 0 && interactive.calls.count == 1)
        #expect(await sleeps.values.isEmpty && ui.waits == 0)
        #expect(ui.said.first == "Opening it.")
        #expect(ui.said.contains(TabTitle.escape("website")))
    }

    @Test func anotherExitCodeEndsTheLoopWithoutRetrying() async {
        let interactive = FakeInteractive(exitCodes: [1, 0])
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        let code = await runner(interactive).run(plan, title: "website", ui: ScriptedInteraction())
        #expect(code == 1 && interactive.calls.count == 1)
    }

    @Test func aFailureSaysWhyAndWaitsForAKey() async {
        let interactive = FakeInteractive(exitCodes: [4]); let ui = ScriptedInteraction()
        let plan = ConnectPlan(argv: ["/opt/homebrew/bin/mosh"], environment: [:], retryOnDrop: false, intro: "x")
        let code = await runner(interactive).run(plan, title: "website", ui: ui)
        #expect(code == 4)
        #expect(ui.said.contains { $0.contains("mosh ended with exit code 4") })
        #expect(ui.waits == 1)
    }

    /// A Tabs-mode tab tries the desk's name again after a drop; after a rename that name is gone,
    /// and the script's `attach` ends with 4.
    @Test func aDeskThatIsGoneSaysItMayHaveBeenRenamed() async {
        let interactive = FakeInteractive(exitCodes: [255, 4]); let ui = ScriptedInteraction()
        let plan = ConnectPlan(argv: ["ssh"], environment: [:], retryOnDrop: true, intro: "x")
        let code = await runner(interactive, state: .ready(signIns: true)).run(plan, title: "website", ui: ui)
        #expect(code == 4)
        #expect(ui.said.last == "ssh ended with exit code 4. The remote Mac has no desk named website now. If it was renamed or removed, open it again from the menu.")
        #expect(ui.waits == 1)
    }

    @Test func theTerminalIsHandedOverWithThePlansCommandAndEnvironment() async {
        let seen = Box<[[String]]>([])
        let interactive = FakeInteractive(onRun: { seen.value.append($0) })
        let plan = ConnectPlan(argv: ["ssh", "a"], environment: ["LANG": "en_US.UTF-8"], retryOnDrop: false, intro: "x")
        _ = await runner(interactive).run(plan, title: "website", ui: ScriptedInteraction())
        #expect(seen.value == [["ssh", "a"]])
    }

    // MARK: Before anything runs

    private func connect(_ result: CheckResult, mode: ConnectionMode? = nil, environment: [String: String] = [:],
                         mosh: String? = "/opt/homebrew/bin/mosh", interactive: FakeInteractive = FakeInteractive(),
                         ui: ScriptedInteraction = ScriptedInteraction()) async -> Int32 {
        await runner(interactive).connect(result, desk: DeskName("website")!, requestedMode: mode, paths: .test,
                                          environment: environment, findMosh: { mosh }, ui: ui)
    }

    @Test func connectRefusesWhenTheKeyDiffers() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await connect(check(.cantVerify), interactive: interactive, ui: ui)
        #expect(code == 1 && interactive.calls.isEmpty)
        #expect(ui.said.contains { $0.contains("Don't type a password") })
        #expect(ui.waits == 1)
    }

    @Test(arguments: [WorkhorseState.locked, .waitingForLogin, .cantReach(.nothingAnswers),
                      .notSetUp(.notPaired), .notSetUp(.identityUnusable), .notSetUp(.hostScriptMissing)])
    func connectGoesNowhereUnlessTheWorkhorseIsReady(_ state: WorkhorseState) async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await connect(check(state), interactive: interactive, ui: ui)
        #expect(code == 1 && interactive.calls.isEmpty)
        #expect(ui.said.first?.contains("MacBook Pro") == true)
        #expect(ui.waits == 1)
    }

    @Test(arguments: [WorkhorseState.ready(signIns: true), .ready(signIns: false), .notSetUp(.deskServerDown)])
    func connectGoesAheadWhenTheDeskServerCanBeStarted(_ state: WorkhorseState) async {
        let interactive = FakeInteractive()
        let code = await connect(check(state), interactive: interactive)
        #expect(code == 0 && interactive.calls.count == 1)
    }

    @Test func connectUsesTheAddressThatAnswered() async {
        let interactive = FakeInteractive()
        _ = await connect(check(.ready(signIns: true), answeredAt: "192.168.1.20"), mode: .ssh, interactive: interactive)
        #expect(interactive.calls.first?.contains("alex@192.168.1.20") == true)
    }

    /// Just after a wake the main address may not answer yet and the home address does: the mosh tab starts
    /// there and says so first (issue 300).
    @Test func aMoshTabOpenedAtTheHomeAddressSaysSo() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(check(.ready(signIns: true), answeredAt: "192.168.1.20"), mode: .mosh,
                          interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.contains("alex@192.168.1.20") == true)
        #expect(ui.said.first == "Opening \"website\" on MacBook Pro over mosh on the home network. If the network drops, this tab picks up by itself only there.")
    }

    @Test func connectUsesTheWorkhorsesModeUnlessAskedOtherwise() async {
        var w = Workhorse.recoverySample(); w.mode = .ssh
        let result = CheckResult(workhorse: w, state: .ready(signIns: true), status: nil, probes: ProbeSet(),
                                 answeredAt: "workhorse", homeReachable: nil, checkedAt: Date())
        let saved = FakeInteractive()
        _ = await connect(result, interactive: saved)
        #expect(saved.calls.first?.first == "ssh")
        let asked = FakeInteractive()
        _ = await connect(result, mode: .mosh, interactive: asked)
        #expect(asked.calls.first?.first == "/opt/homebrew/bin/mosh")
    }

    @Test func tabsOutsideITermFallBackToMosh() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(check(.ready(signIns: true)), mode: .tabs, environment: ["TERM_PROGRAM": "Apple_Terminal"],
                          interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
        #expect(ui.said.contains { $0.contains("iTerm2") && $0.contains("mosh") })
    }

    @Test func tabsInsideITermStayTabs() async {
        let interactive = FakeInteractive()
        _ = await connect(check(.ready(signIns: true)), mode: .tabs, environment: ["TERM_PROGRAM": "iTerm.app"],
                          interactive: interactive)
        #expect(interactive.calls.first?.first == "ssh" && interactive.calls.first?.contains("--cc") == false)
        #expect(interactive.calls.first?.last == "~/.macmosh/macmosh-host attach --cc website")
    }

    /// Issue 290: a fresh check is Ready at the first address that gets through, so after a drop the next try
    /// goes to that address, not to the one the tab was opened at.
    @Test func aRetryDialsTheAddressTheFreshCheckReached() async {
        let interactive = FakeInteractive(exitCodes: [255, 0])
        let fresh = check(.ready(signIns: true), answeredAt: "192.168.1.20")
        let code = await ConnectRunner(interactive: interactive, sleep: { _ in }, checkNow: { fresh })
            .connect(check(.ready(signIns: true), answeredAt: "workhorse"), desk: DeskName("website")!,
                     requestedMode: .tabs, paths: .test, environment: ["TERM_PROGRAM": "iTerm.app"],
                     findMosh: { nil }, ui: ScriptedInteraction())
        #expect(code == 0 && interactive.calls.count == 2)
        #expect(interactive.calls.first?.contains("alex@workhorse") == true)
        #expect(interactive.calls.last?.contains("alex@192.168.1.20") == true)
        #expect(interactive.calls.last?.last == "~/.macmosh/macmosh-host attach --cc website")
    }

    /// The rule `connect` follows, which the menu's gate asks too (menu design 8.3): Tabs mode needs iTerm2.
    @Test func theModeUsedIsTabsOnlyInITerm2() {
        #expect(ConnectionMode.tabs.used(inITerm2: true) == .tabs)
        #expect(ConnectionMode.tabs.used(inITerm2: false) == .mosh)
        for mode in [ConnectionMode.mosh, .ssh] {
            #expect(mode.used(inITerm2: true) == mode && mode.used(inITerm2: false) == mode)
        }
    }

    @Test func plainSSHNeedsNoMosh() async {
        let interactive = FakeInteractive()
        let code = await connect(check(.ready(signIns: true)), mode: .ssh, mosh: nil, interactive: interactive)
        #expect(code == 0 && interactive.calls.count == 1)
    }

    // MARK: When mosh is missing (#261, design step 7)

    /// Attic, set to Mosh, with a report whose `mosh-server` line has a path or not (`nil` means no report).
    private func attic(moshServer: String?, report: Bool = true) -> CheckResult {
        var s = HostStatus()
        s.tools = [HostStatus.Tool(name: "brew", path: nil, version: nil),
                   HostStatus.Tool(name: "mosh-server", path: moshServer, version: moshServer == nil ? nil : "1.4.0"),
                   HostStatus.Tool(name: "tmux", path: "/opt/homebrew/bin/tmux", version: "3.8a")]
        return CheckResult(workhorse: .sample(id: "attic", name: "Attic", user: "alex", mode: .mosh),
                           state: .ready(signIns: true), status: report ? s : nil, probes: ProbeSet(),
                           answeredAt: "192.168.1.20", homeReachable: nil, checkedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func openingLines(_ ui: ScriptedInteraction) -> [String] {
        ui.said.filter { $0.contains("Opening over") }
    }

    @Test func aRemoteMacWithoutMoshServerOpensOverSSH() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await connect(attic(moshServer: nil), interactive: interactive, ui: ui)
        #expect(code == 0 && interactive.calls.count == 1)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["mosh-server isn't installed on Attic. Opening over ssh instead."])
        #expect(ui.waits == 0)
    }

    @Test func thisMacWithoutMoshOpensOverSSH() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        let code = await connect(attic(moshServer: "/opt/homebrew/bin/mosh-server"), mosh: nil,
                                 interactive: interactive, ui: ui)
        #expect(code == 0 && interactive.calls.count == 1)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["mosh isn't installed on this Mac. Opening over ssh instead."])
        #expect(ui.waits == 0)
    }

    @Test func missingOnBothMacsSaysOneLine() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(attic(moshServer: nil), mosh: nil, interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["mosh-server isn't installed on Attic. Opening over ssh instead."])
    }

    @Test func tabsOutsideITermWithoutMoshServerSaysOneLine() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(attic(moshServer: nil), mode: .tabs, environment: ["TERM_PROGRAM": "Apple_Terminal"],
                          interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["Tabs mode needs iTerm2, and mosh-server isn't installed on Attic. Opening over ssh instead."])
    }

    @Test func tabsOutsideITermWithoutLocalMoshSaysOneLine() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(attic(moshServer: "/opt/homebrew/bin/mosh-server"), mode: .tabs,
                          environment: ["TERM_PROGRAM": "Apple_Terminal"], mosh: nil, interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["Tabs mode needs iTerm2, and mosh isn't installed on this Mac. Opening over ssh instead."])
    }

    @Test func noReportMeansNoChangeForTheRemoteMac() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(attic(moshServer: nil, report: false), interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
        #expect(openingLines(ui).isEmpty)
    }

    @Test func aReportWithoutAMoshServerLineMeansNoChange() async {
        var result = attic(moshServer: nil)
        result.status?.tools.removeAll { $0.name == "mosh-server" }
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(result, interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
        #expect(openingLines(ui).isEmpty)
    }

    @Test func aReportedMoshServerKeepsMosh() async {
        let interactive = FakeInteractive(); let ui = ScriptedInteraction()
        _ = await connect(attic(moshServer: "/opt/homebrew/bin/mosh-server"), interactive: interactive, ui: ui)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
        #expect(openingLines(ui).isEmpty)
    }

    @Test func plainSSHAndTabsInITermSayNothingAboutMosh() async {
        for (mode, terminal) in [(ConnectionMode.ssh, "Apple_Terminal"), (.tabs, "iTerm.app")] {
            let interactive = FakeInteractive(); let ui = ScriptedInteraction()
            _ = await connect(attic(moshServer: nil), mode: mode, environment: ["TERM_PROGRAM": terminal], mosh: nil,
                              interactive: interactive, ui: ui)
            #expect(interactive.calls.first?.first == "ssh")
            #expect(openingLines(ui).isEmpty)
        }
    }

    // MARK: Asking to install mosh (#261)

    /// A person at the tab: standard input is a terminal. `installs` counts the install's runs; `fixes` is what
    /// the install leaves behind (true: the checks pass afterwards) and, when it does, where mosh is found.
    private func ask(_ result: CheckResult, mode: ConnectionMode? = nil, environment: [String: String] = [:],
                     mosh: String? = "/opt/homebrew/bin/mosh", terminal: Bool = true, fixes: Bool = true,
                     installs: Box<Int> = Box(0), tab: TabTarget? = nil, noting: TabNoting? = nil, paths: Paths = .test,
                     interactive: FakeInteractive, ui: ScriptedInteraction) async -> Int32 {
        let found = Box<String?>(mosh)
        return await runner(interactive).connect(
            result, desk: DeskName("website")!, requestedMode: mode, paths: paths,
            environment: environment, findMosh: { found.value }, ui: ui, tab: tab, noting: noting,
            standardInputIsTerminal: terminal,
            installMosh: {
                installs.value += 1
                if fixes { found.value = "/opt/homebrew/bin/mosh" }
                return fixes
            })
    }

    @Test func theQuestionNamesWhatIsMissing() async {
        let cases: [(CheckResult, ConnectionMode?, [String: String], String?, String)] = [
            (attic(moshServer: nil), nil, [:], "/opt/homebrew/bin/mosh",
             "mosh-server isn't installed on Attic. Install mosh now? [y/N] "),
            (attic(moshServer: "/opt/homebrew/bin/mosh-server"), nil, [:], nil,
             "mosh isn't installed on this Mac. Install mosh now? [y/N] "),
            (attic(moshServer: nil), .tabs, ["TERM_PROGRAM": "Apple_Terminal"], "/opt/homebrew/bin/mosh",
             "Tabs mode needs iTerm2, and mosh-server isn't installed on Attic. Install mosh now? [y/N] "),
            (attic(moshServer: "/opt/homebrew/bin/mosh-server"), .tabs, ["TERM_PROGRAM": "Apple_Terminal"], nil,
             "Tabs mode needs iTerm2, and mosh isn't installed on this Mac. Install mosh now? [y/N] "),
        ]
        for (result, mode, environment, mosh, question) in cases {
            let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: [""])
            _ = await ask(result, mode: mode, environment: environment, mosh: mosh, interactive: interactive, ui: ui)
            #expect(ui.asked == [question])
        }
    }

    @Test(arguments: [[""], ["n"], ["no"], ["maybe"], []])
    func anythingButYesOpensOverSSH(_ answers: [String]) async {
        let installs = Box(0)
        let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: answers)
        let code = await ask(attic(moshServer: nil), installs: installs, interactive: interactive, ui: ui)
        #expect(code == 0 && installs.value == 0)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["Opening over ssh instead."])
    }

    @Test(arguments: ["y", "yes", " Y ", "YES", "Yes"])
    func yesInstallsOnceThenOpensOverMosh(_ answer: String) async {
        let installs = Box(0)
        let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: [answer])
        let code = await ask(attic(moshServer: nil), mosh: nil, installs: installs, interactive: interactive, ui: ui)
        #expect(code == 0 && installs.value == 1)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
        #expect(openingLines(ui).isEmpty)
        #expect(ui.asked.count == 1)
    }

    @Test func yesThatDoesNotFixItOpensOverSSH() async {
        for mosh in [nil, "/opt/homebrew/bin/mosh"] {
            let installs = Box(0)
            let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: ["y", "y"])
            let code = await ask(attic(moshServer: nil), mosh: mosh, fixes: false, installs: installs,
                                 interactive: interactive, ui: ui)
            #expect(code == 0 && installs.value == 1)
            #expect(interactive.calls.first?.first == "ssh")
            #expect(openingLines(ui) == ["mosh still isn't installed. Opening over ssh instead."])
            #expect(ui.asked.count == 1)
        }
    }

    @Test func withoutAPersonAtTheTabItNeverAsks() async {
        let installs = Box(0)
        let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: ["y"])
        _ = await ask(attic(moshServer: nil), terminal: false, installs: installs, interactive: interactive, ui: ui)
        #expect(ui.asked.isEmpty && installs.value == 0)
        #expect(interactive.calls.first?.first == "ssh")
        #expect(openingLines(ui) == ["mosh-server isn't installed on Attic. Opening over ssh instead."])
    }

    @Test func aTabNeverAsks() async throws {
        let paths = try temporaryPaths()
        let noting = TabNoting(store: TabRecordStore(paths: paths, probe: FakeProcessProbe(running: [777: 1_800_000_000_000_001])),
                               makeLabel: { "0123456789abcdef" }, pid: 777, started: 1_800_000_000_000_001,
                               tty: "/dev/ttys009", now: { Date(timeIntervalSince1970: 1_800_000_100) })
        for target in [TabTarget.window("@3"), .newWindow, .view] {
            let installs = Box(0)
            let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: ["y"])
            _ = await ask(attic(moshServer: nil), installs: installs, tab: target, noting: noting, paths: paths,
                          interactive: interactive, ui: ui)
            #expect(ui.asked.isEmpty && installs.value == 0)
            #expect(interactive.calls.first?.first == "ssh")
            #expect(openingLines(ui) == ["mosh-server isn't installed on Attic. Opening over ssh instead."])
        }
    }

    @Test func nothingMissingAsksNothing() async {
        let installs = Box(0)
        let interactive = FakeInteractive(); let ui = ScriptedInteraction(answers: ["y"])
        _ = await ask(attic(moshServer: "/opt/homebrew/bin/mosh-server"), installs: installs,
                      interactive: interactive, ui: ui)
        #expect(ui.asked.isEmpty && installs.value == 0)
        #expect(interactive.calls.first?.first == "/opt/homebrew/bin/mosh")
    }
}
