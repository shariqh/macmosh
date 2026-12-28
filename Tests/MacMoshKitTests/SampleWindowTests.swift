#if DEBUG
import Foundation
import Testing
@testable import MacMoshKit

/// The samples CI opens the window on (main window design, section 8, step 3). Debug builds only.
@MainActor @Suite struct SampleWindowTests {
    /// Ready at the first check, Locked from the second on: the window then has a greyed list.
    @Test func readyThenLockedIsReadyFirstThenLocked() {
        let s = SampleWindow.readyThenLocked
        #expect(s.workhorses.map(\.id) == ["workhorse"])
        let first = s.gathered(check: 0), later = s.gathered(check: 1), much = s.gathered(check: 9)
        guard case .checked(let a)? = first.first, case .checked(let b)? = later.first,
              case .checked(let c)? = much.first else {
            Issue.record("every check answers"); return
        }
        #expect(a.state == .ready(signIns: true) && a.status?.desks.count == 5)
        #expect(b.state == .locked && c.state == .locked)
    }

    @Test func itsRefresherKeepsTheReadyCheckForTheGreyedList() async {
        let r = SampleWindow.readyThenLocked.refresher()
        await r.refresh()
        await r.refresh()
        #expect(r.latest["workhorse"]?.state == .locked)
        #expect(r.lastReady["workhorse"]?.state == .ready(signIns: true))
        let board = BoardModel.build(latest: r.latest, lastReady: r.lastReady, checking: r.checking,
                                     order: SampleWindow.readyThenLocked.workhorses, waitingForDeskServer: [],
                                     now: Date(), timeZone: .current)
        #expect(board.workhorses.first?.lastReadyDesks?.count == 6)
    }

    /// A desk with a long folder that is kept when it exits and doesn't come back after a restart, and a
    /// desk made by hand: CI's picture shows their second lines whole.
    @Test func longFolderHasADeskWithEveryUnusualFact() async {
        let s = SampleWindow.longFolder
        let r = s.refresher()
        await r.refresh()
        let board = BoardModel.build(latest: r.latest, lastReady: r.lastReady, checking: r.checking,
                                     order: s.workhorses, waitingForDeskServer: [], now: Date(), timeZone: .current)
        let rows = board.workhorses.first.map { WorkhorsePage($0, now: Date(), timeZone: .current).desks } ?? []
        let long = "garden-planner-for-the-allotment-by-the-river"
        #expect(rows.map(\.name) == [long, "notes", "website-redesign"])
        // A very long name with nine windows, two in a tab: five cells, the first two lit, and the plus.
        let garden = rows.first { $0.name == long }
        #expect(garden?.cells == DeskCells(cells: [.lit, .lit, .unlit, .unlit, .unlit], more: true))
        #expect(garden?.state.word == "In 2 tabs")
        #expect(rows.first { $0.name == "notes" }?.secondLine.help == WindowWords.notMadeWithMacMosh)
        #expect(rows.first { $0.name == "website-redesign" }?.secondLine.whole
                == "~/Development/clients/acme/website-redesign · Kept when it exits · Doesn't come back after a restart")
    }

    /// The saved list can't be read: the menu shows the store's sentence, and the window's selection
    /// is that sentence rather than Add a Mac.
    @Test func unreadableListCantBeRead() async {
        let r = SampleWindow.unreadableList.refresher()
        await r.refresh()
        #expect(r.latest.isEmpty)
        #expect(throws: StoreError.unreadable("workhorses.json: not JSON")) { try SampleWindow.unreadableList.load() }
    }

    /// Look step 3: the sidebar's second line in each kind of state, for CI's pictures.
    /// The first check's answers are read as the refresher keeps them, without running it: Den can't be reached, so the
    /// sample's refresher, the app's, would wait its real five seconds before a second look (tests pass a pause that
    /// doesn't wait). On one run on CI's macOS 26 runner (Xcode 26.6) the test process aborted with "freed pointer was
    /// not the last allocation" while this test ran the refresher (pull request 179). Other tests were running too, and
    /// the cause was not proven; the app running the same sample there did not abort. Issue 180 tracks it.
    @Test func theSidebarSampleHasAMacInEachKindOfState() {
        let s = SampleWindow.sidebar
        #expect(s.rawValue == "window-sidebar" && s.workhorses.map(\.id)
                == ["workhorse", "attic", "spare", "den", "loft", "annex", "shed"])
        var latest: [String: CheckResult] = [:]
        for case .checked(let result) in s.gathered(check: 0) { latest[result.workhorse.id] = result }
        #expect(latest["loft"] == nil)
        let board = BoardModel.build(latest: latest, lastReady: [:], checking: [], order: s.workhorses,
                                     waitingForDeskServer: [], now: Date(), timeZone: .current)
        #expect(SidebarItem.list(board).map(\.spokenLabel) == ["Workhorse, Ready · 6 desks", "Attic, Ready · 1 desk",
            "Spare, Locked after a restart", "Den, Can't reach it", "Loft, Checking…",
            "Workhorse-in-the-attic-by-the-window, Ready · 1 desk", "Shed, Ready, sign-ins off", "Add a Mac…", "Settings"])
    }

    /// Every sample name the app accepts, the menu's and the window's, and nothing else.
    @Test func everySampleNameStartsARun() {
        for name in SampleMenu.allCases.map(\.rawValue) + SampleWindow.allCases.map(\.rawValue) {
            let run = SampleRun.named(name)
            #expect(run?.startedLine == "sample menu: \(name)")
        }
        #expect(SampleRun.named("six-desks")?.workhorses.map(\.id) == ["workhorse"])
        #expect(SampleRun.named("two-workhorses")?.workhorses.map(\.id) == ["workhorse", "spare"])
        #expect(SampleRun.named("no-workhorses")?.workhorses.isEmpty == true)
        #expect(SampleRun.named("ready-then-locked")?.workhorses.map(\.id) == ["workhorse"])
        #expect(SampleRun.named("long-folder")?.workhorses.map(\.id) == ["workhorse"])
        #expect(SampleRun.named("unreadable-list")?.workhorses.isEmpty == true)
        #expect((try? SampleRun.named("six-desks")?.load())?.map(\.id) == ["workhorse"])
        #expect(throws: StoreError.unreadable("workhorses.json: not JSON")) { try SampleRun.named("unreadable-list")?.load() }
        #expect(SampleRun.named("window-forms")?.workhorses.map(\.id) == ["attic"])
        #expect(SampleRun.named("window-settings")?.workhorses.map(\.id) == ["attic", "spare"])
        // This Mac is never saved, so it is in the sample's load and checks only, never in its workhorses (#136).
        #expect(SampleRun.named("window-this-mac")?.workhorses.map(\.id) == ["attic"])
        #expect((try? SampleRun.named("window-this-mac")?.load())?.map(\.id) == ["attic", Workhorse.thisMacID])
        #expect(SampleRun.named("nope") == nil)
    }

    // MARK: the This Mac sample (#136)

    /// What drive-window.sh's This Mac sample relies on: This Mac, last, Ready with the desks Den and Loft, beside the
    /// remote Attic, with no address, as a local check gives it; the menu's lines, the sidebar rows and the page read as
    /// the drive expects.
    @Test func theThisMacSampleHasThisMacReadyBesideAttic() async throws {
        let s = try #require(SampleWindow(rawValue: "window-this-mac"))
        let order = try s.load()
        #expect(order.map(\.name) == ["Attic", "This Mac"])
        var latest: [String: CheckResult] = [:]
        for case .checked(let result) in s.gathered(check: 0) { latest[result.workhorse.id] = result }
        let thisMac = try #require(latest[Workhorse.thisMacID])
        #expect(thisMac.state == .ready(signIns: true) && thisMac.answeredAt == nil)
        #expect(thisMac.status?.desks.map(\.name.value) == ["Den", "Loft"])
        #expect(latest["attic"]?.state == .ready(signIns: true))
        let board = BoardModel.build(latest: latest, lastReady: [:], checking: [], order: order,
                                     waitingForDeskServer: [], now: Date(), timeZone: .current)
        #expect(SidebarItem.list(board).map(\.spokenLabel)
                == ["Attic, Ready · 4 desks", "This Mac, Ready · 2 desks", "Add a Mac…", "Settings"])
        let page = try #require(board.workhorses.last.map { WorkhorsePage($0, now: Date(), timeZone: .current) })
        #expect(page.headline == "This Mac · Ready")
        #expect(page.desks.map(\.name) == ["Den", "Loft"])
        let r = s.refresher()
        await r.refresh()
        #expect(macLines(r.menu) == ["Attic", "This Mac"])
        // The Settings page's stand-in holds Attic alone: This Mac is never saved.
        let standIn = WorkhorseStore(paths: try #require(SampleRun.named("window-this-mac")).settingsPaths)
        #expect(try standIn.load().map(\.id) == ["attic"])
        // Its settings tick Desks on this Mac, so the Settings page agrees with the This Mac it lists.
        #expect(AppSettings.desksOnThisMac(in: standIn))
    }

    // MARK: the settings sample (issue 157)

    /// The Settings page's sample writes a saved list of its own, in a temporary folder named after the app's
    /// process, never the person's: the Settings page and the board both read it, and CI reads the file.
    @Test func theSettingsSampleHasAStoreOfItsOwnInATemporaryFolder() throws {
        let paths = SampleSettings.paths
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.path
        #expect(paths.supportDir.standardizedFileURL.path.hasPrefix(temporary))
        #expect(paths.supportDir.path.contains("macmosh-sample-settings-\(ProcessInfo.processInfo.processIdentifier)"))
        #expect(paths.supportDir.path != Paths.forHome(FileManager.default.homeDirectoryForCurrentUser, environment: [:]).supportDir.path)
        let run = try #require(SampleRun.named("window-settings"))
        #expect(run.settingsPaths.supportDir == paths.supportDir)
        #expect(try run.load().map(\.id) == ["attic", "spare"])
        let saved = try WorkhorseStore(paths: paths).load()
        #expect(saved.map(\.name) == ["Attic", "Spare"])
        #expect(saved.last?.mode == .tabs)
    }

    /// Any other sample's Settings page reads a stand-in with that sample's workhorses, never the real folder: none
    /// for no-workhorses, and a list that can't be read for unreadable-list, as the sidebar shows them.
    @Test func everyOtherSampleHasAStandInForTheSettingsPage() throws {
        let real = Paths.forHome(FileManager.default.homeDirectoryForCurrentUser, environment: [:]).supportDir.path
        for name in SampleMenu.allCases.map(\.rawValue) + SampleWindow.allCases.map(\.rawValue) {
            let run = try #require(SampleRun.named(name))
            #expect(run.settingsPaths.supportDir.path != real)
            let store = WorkhorseStore(paths: run.settingsPaths)
            if name == "unreadable-list" {
                #expect(throws: StoreError.self) { try store.load() }
            } else {
                #expect(try store.load().map(\.id) == run.workhorses.map(\.id), "\(name)")
            }
        }
    }

    // MARK: the update samples (issue #231)

    /// What drive-window.sh's three update samples rely on: the offer is the running version's next minor, Check Now
    /// answers as each sample's drive expects, the not-installed sample starts with its line, and the elsewhere sample's
    /// Download opens the release's page (a log line in the app) and downloads nothing.
    @Test func theUpdateSamplesAnswerAsTheDrivesExpect() async throws {
        let running = try #require(UpdateVersion(MacMoshInfo.version))
        let offered = SampleUpdates.offered
        #expect(offered > running)
        #expect(offered == UpdateVersion(running.major, running.minor + 1, 0))

        let updates = try #require(SampleRun.named("window-updates"))
        #expect(updates.updateStartup == .carryOn && updates.updates.phase == .idle)
        await updates.updates.checkNow()
        guard case .available(let offer) = updates.updates.phase else {
            Issue.record("window-updates: \(updates.updates.phase)"); return
        }
        #expect(offer.version == offered && offer.showsReleaseNotes)

        let current = try #require(SampleRun.named("window-updates-current"))
        #expect(current.updateStartup == .showNotInstalled(offered))
        #expect(current.updates.phase == .failed(.notInstalled(offered), nil))
        await current.updates.checkNow()
        #expect(current.updates.phase == .upToDate)

        // The controller asks the installer whether this copy can update itself when the answer comes, so the offer
        // shows as one that can't be installed here, with the available line first.
        let elsewhere = try #require(SampleRun.named("window-updates-elsewhere"))
        await elsewhere.updates.checkNow()
        guard case .cannotUpdateHere(let there, .moveToApplications) = elsewhere.updates.phase else {
            Issue.record("window-updates-elsewhere: \(elsewhere.updates.phase)"); return
        }
        #expect(there.version == offered)
        #expect(UpdateRows.build(elsewhere.updates.phase, automatic: true, windowBusy: false).lines.map(\.words)
                == ["Version \(offered) is available.", "Move MacMosh to Applications to update from here."])

        let calls = StandInCalls()
        let paths = try temporaryPaths()
        let standIn = SampleUpdates.controller(.elsewhere, paths: paths, open: { calls.opened.append($0) })
        await standIn.checkNow()
        await standIn.download()
        #expect(calls.opened.map(\.absoluteString) == ["https://github.com/shariqh/macmosh/releases/tag/v\(offered)"])
        #expect(standIn.phase == .cannotUpdateHere(there, .moveToApplications))
        #expect(SampleUpdates.openedLine(ReleaseFeed.releasePage(offered)) == "sample update opened: v\(offered)")

        // Every other sample offers nothing, starts as usual and never checks by itself.
        let quiet = try #require(SampleRun.named("window-settings"))
        #expect(quiet.updateStartup == .carryOn && quiet.updates.phase == .idle)
        await quiet.updates.checkNow()
        #expect(quiet.updates.phase == .upToDate)
        #expect(SampleRun.named("six-desks")?.updateStartup == .carryOn)
    }

    /// The `window-updates` sample's walk, at a faster pace: the download's ten steps end ready, Install and Restart
    /// fails without a swap or a quit, and every file it writes is in the sample's own folder.
    @Test func theUpdatesSampleDownloadsThenFailsToInstallWithoutQuitting() async throws {
        let paths = try temporaryPaths()
        let calls = StandInCalls()
        let fast = SampleUpdates.Pace(step: .milliseconds(5), staging: .milliseconds(5), install: 0.01)
        let c = SampleUpdates.controller(.offers, paths: paths, pace: fast, open: { _ in },
                                         quit: { calls.quits += 1 })
        await c.checkNow()
        guard case .available(let offer) = c.phase else { Issue.record("\(c.phase)"); return }
        await c.download()
        guard case .ready(offer, let staged) = c.phase else { Issue.record("\(c.phase)"); return }
        #expect(staged.folder.path.hasPrefix(paths.supportDir.path))
        await c.install()
        #expect(c.phase == .failed(.swapFailed, offer))
        #expect(calls.quits == 0)
        #expect(!FileManager.default.fileExists(atPath: staged.folder.path))
        let written = try FileManager.default.contentsOfDirectory(atPath: paths.supportDir.path)
        #expect(written == ["updates.json"])
    }

    // MARK: the script update sample (issue #253)

    /// What drive-window.sh's script update sample relies on: Spare's copy fails in the stand-in, so from the round
    /// after it the menu says so on Spare's line, and Attic, whose script is the app's, stays its name alone.
    @Test func theScriptUpdateSampleShowsAFailedUpdateBesideACurrentOne() async throws {
        let run = try #require(SampleRun.named("window-script-update"))
        let r = run.refresher
        await r.refresh()
        await r.copiesEnded()
        await r.refresh()
        #expect(r.scripts.versions == ["attic": HostScript.version, "spare": "0.13.1"])
        #expect(r.scripts.failed == ["spare"])
        let lines = macLines(r.menu)
        #expect(lines.contains("Spare · Needs an update") && lines.contains("Attic"))
    }

    // MARK: the login and no-M samples (issue #241)

    /// What drive-window.sh will rely on for the Open at login box: the stand-in answers in Task 17's order, and each
    /// call leaves the status the pair's second value names, so every row of rule 12 is reached.
    @Test func theLoginSampleAnswersAsTheDriveExpects() throws {
        let item = try #require(SampleRun.named("window-login")).loginItem
        #expect(item.status() == .notRegistered)
        #expect(item.register() == .done)
        #expect(item.status() == .enabled)
        #expect(item.unregister() == .done)
        #expect(item.status() == .notRegistered)
        #expect(item.register() == .alreadyRegistered)
        #expect(item.status() == .enabled)
        #expect(item.unregister() == .jobNotFound)
        #expect(item.status() == .notRegistered)
        #expect(item.register() == .launchDeniedByUser)
        #expect(item.status() == .requiresApproval)
        #expect(item.unregister() == .done)
        #expect(item.status() == .notRegistered)
        #expect(item.register() == .failed)
        #expect(item.status() == .notRegistered)
        #expect(item.register() == .failed)
        #expect(item.status() == .notFound)
    }

    /// Every sample but window-login has a stand-in that starts not registered, so none reaches SMAppService.
    @Test func everyOtherSampleHasALoginStandIn() throws {
        for name in SampleMenu.allCases.map(\.rawValue) + SampleWindow.allCases.map(\.rawValue) where name != "window-login" {
            let run = try #require(SampleRun.named(name))
            #expect(run.loginItem is SampleLoginItem, "\(name)")
            #expect(run.loginItem.status() == .notRegistered, "\(name)")
        }
    }

    /// window-no-m starts with the box clear in its own settings file, and alternates Ready and Locked so each check
    /// changes the menu and writes a line (ruling 11).
    @Test func theNoMSampleStartsWithTheBoxClearAndChangesAtEachCheck() throws {
        let noM = try #require(SampleRun.named("window-no-m"))
        let settings = try #require(SampleRun.named("window-settings"))
        #expect(AppSettings.inMenuBar(in: WorkhorseStore(paths: noM.settingsPaths)) == false)
        #expect(AppSettings.inMenuBar(in: WorkhorseStore(paths: settings.settingsPaths)) == true)
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.path
        #expect(noM.settingsPaths.supportDir.standardizedFileURL.path.hasPrefix(temporary))
        // A check carries its time, so compare what the menu shows: the state.
        func state(_ check: Int) -> WorkhorseState? {
            if case .checked(let r)? = SampleWindow.noMenuBarIcon.gathered(check: check).first { return r.state }
            return nil
        }
        #expect([0, 1, 2, 3].map(state) == [.ready(signIns: true), .locked, .ready(signIns: true), .locked])
    }

    // MARK: the repository sample (issue #218)

    @Test func theRepositorySampleHasAReadyNewMacAnOldOneAndALockedOne() async throws {
        let run = try #require(SampleRun.named("window-repository"))
        #expect(run.workhorses.map(\.id) == ["attic", "den", "spare"])
        #expect(try run.load().map(\.id) == ["attic", "den", "spare"])
        #expect(run.paths.supportDir == SampleRepository.paths.supportDir)
        let checks = SampleWindow.repository.gathered(check: 0).compactMap { g -> CheckResult? in
            if case .checked(let r) = g { return r }
            return nil
        }
        #expect(checks.map(\.workhorse.id) == ["attic", "den", "spare"])
        #expect(checks[0].state == .ready(signIns: true) && checks[0].status?.scriptVersion == "0.14.0")
        #expect(checks[1].state == .ready(signIns: true) && checks[1].status?.scriptVersion == "0.13.0")
        #expect(checks[2].state == .locked)
        let form = RepositoryDeskForm(macs: zip(checks, SampleRepository.workhorses).map { .init(check: $0, saved: $1) }, from: "attic")
        #expect(form.choosable.map(\.id) == ["attic"] && form.notChoosable.map(\.id) == ["den", "spare"])

        let attic = SampleDesks(version: "0.14.0")
        #expect(attic.run(["desk-new", "garden", "~/Development/garden", "--reopen", "--window-name", "garden", "--clone", "git@example.com:alex/garden.git"]).0 == 0)
        let exists = attic.run(["desk-new", "plot", "~/Development/recipes", "--reopen", "--window-name", "plot", "--clone", "git@example.com:alex/recipes.git"])
        #expect(exists.0 == 8 && exists.1 == "macmosh-host: the folder /Users/alex/Development/recipes is already there; a clone needs a new folder\n")
        let den = SampleDesks(version: "0.13.0")
        let old = den.run(["desk-new", "garden", "~/Development/garden", "--reopen", "--clone", "git@example.com:alex/garden.git"])
        #expect(old.0 == 2 && old.1 == "macmosh-host: unknown option --clone\n")

        // A call to Den's address reaches Den's desks, not Attic's.
        let atticDesks = SampleDesks(version: "0.14.0"), denDesks = SampleDesks(version: "0.13.0")
        let ssh = SampleSSH(desks: atticDesks, byTarget: ["alex@192.168.1.21": denDesks])
        let toDen = await ssh.run("ssh", ["-o", "BatchMode=yes", "--", "alex@192.168.1.21",
                                          "~/.macmosh/macmosh-host desk-new garden '~/Development/garden' --reopen --clone x@y:z"],
                                  environment: [:], stdin: nil, timeout: .seconds(15))
        #expect(toDen.exitCode == 2)
    }

    // MARK: the forms sample (step 4)

    /// The stand-in reads the remote command back as the workhorse's shell would.
    @Test func theStandInSplitsWhatShellQuoteJoins() {
        let args = ["desk-new", "garden_planner", "~/Development/garden planner", "--command",
                    #"claude --continue "fix it" $HOME; echo 'done'"#, ""]
        #expect(SampleSSH.split(ShellQuote.join(args)) == args)
    }

    /// It answers as the script would: a taken name is refused with exit 7, and a desk made, renamed or removed
    /// shows in the next report.
    @Test func theStandInAnswersAsTheScriptWould() throws {
        let desks = SampleDesks()
        #expect(desks.run(["desk-new", "api", "~/Development/api", "--reopen"]).0 == 7)
        #expect(desks.run(["desk-new", "notes", "~/notes", "--reopen"]).0 == 7)
        #expect(desks.run(["desk-new", "garden-planner", "~/Development/garden-planner", "--reopen", "--command", "claude --continue"]).0 == 0)
        var status = try HostStatus.parse(desks.report())
        #expect(status.desks.map(\.name.value) == ["api", "blog", "website", "garden-planner"])
        #expect(status.definitions.first { $0.name.value == "garden-planner" }?.folder == "/Users/alex/Development/garden-planner")
        #expect(status.definitions.first { $0.name.value == "garden-planner" }?.command == "claude --continue")
        #expect(desks.run(["desk-rename", "api", "blog"]).0 == 7)
        #expect(desks.run(["desk-rename", "api", "api-v2"]).0 == 0)
        #expect(desks.run(["desk-remove", "website", "--kill"]).0 == 0)
        #expect(desks.run(["desk-remove", "website", "--kill"]).0 == 4)
        status = try HostStatus.parse(desks.report())
        #expect(status.desks.map(\.name.value) == ["api-v2", "blog", "garden-planner"])
    }

    /// window-name as the script 0.11.0 answers it (issue 144): the desk's window by its id takes the name; --auto
    /// gives back its program's name; a window that isn't the desk's is exit 4 with "That window has closed."; no
    /// such desk is exit 4; a name that breaks the rule is exit 2. The report gives every window's id.
    @Test func theStandInNamesWindowsAsTheScriptWould() throws {
        let desks = SampleDesks()
        var status = try HostStatus.parse(desks.report())
        #expect(status.scriptVersion == "0.12.0")
        let website = try #require(status.desks.first { $0.name.value == "website" })
        #expect(website.windows.map(\.name) == ["claude", "zsh", "vim"])
        let ids = website.windows.compactMap(\.id)
        #expect(ids.count == 3 && Set(ids).count == 3)
        #expect(status.desks.allSatisfy { $0.hasWindowInfo })
        #expect(desks.run(["window-name", "website", ids[2], "front end"]).0 == 0)
        status = try HostStatus.parse(desks.report())
        #expect(status.desks.first { $0.name.value == "website" }?.windows.map(\.name) == ["claude", "zsh", "front end"])
        #expect(desks.run(["window-name", "website", ids[2], "--auto"]).0 == 0)
        status = try HostStatus.parse(desks.report())
        #expect(status.desks.first { $0.name.value == "website" }?.windows.map(\.name) == ["claude", "zsh", "vim"])
        let closed = desks.run(["window-name", "website", "@99", "x"])
        #expect(closed.0 == 4 && closed.1 == "That window has closed.\n")
        let other = try #require(status.desks.first { $0.name.value == "blog" }?.windows.first?.id)
        #expect(desks.run(["window-name", "website", other, "x"]).0 == 4)
        #expect(desks.run(["window-name", "nowhere", ids[0], "x"]).0 == 4)
        #expect(desks.run(["window-name", "website", ids[0], "a#b"]).0 == 2)
        // A desk made later gets a window with an id of its own.
        #expect(desks.run(["desk-new", "garden-planner", "~/Development/garden-planner", "--reopen"]).0 == 0)
        status = try HostStatus.parse(desks.report())
        let made = try #require(status.desks.first { $0.name.value == "garden-planner" }?.windows.first?.id)
        #expect(!ids.contains(made) && made != other)
    }

    /// desk-new --window-name as the script 0.12.0 answers it (issue 163): the first window has the name; a name that
    /// is neither the desk's own nor keeps the rule is exit 6 and nothing is made; without it the window is named after
    /// its program.
    @Test func theStandInNamesTheFirstWindowAsTheScriptWould() throws {
        let desks = SampleDesks()
        #expect(desks.run(["desk-new", "garden-planner", "~/Development/garden-planner", "--reopen", "--window-name",
                           "garden-planner", "--command", "claude --continue"]).0 == 0)
        #expect(desks.run(["desk-new", "recipes", "~/Development/recipes", "--reopen", "--window-name", "build logs"]).0 == 0)
        #expect(desks.run(["desk-new", "shop", "~/Development/shop", "--reopen"]).0 == 0)
        let refused = desks.run(["desk-new", "garden", "~/Development/garden", "--reopen", "--window-name", "a#b"])
        #expect(refused.0 == 6)
        #expect(refused.1 == "macmosh-host: a window name is 1 to 32 characters, each a letter, a digit, a space, -, _ or a full stop, and it can't start or end with a space\n")
        let status = try HostStatus.parse(desks.report())
        #expect(status.desks.first { $0.name.value == "garden-planner" }?.windows.map(\.name) == ["garden-planner"])
        #expect(status.desks.first { $0.name.value == "recipes" }?.windows.map(\.name) == ["build logs"])
        #expect(status.desks.first { $0.name.value == "shop" }?.windows.map(\.name) == ["zsh"])
        #expect(!status.desks.contains { $0.name.value == "garden" })
    }

    /// The forms sample with an older script (issue 163): its report says 0.11.0, so the form has no first-window line.
    @Test func theOlderScriptFormsSampleShowsNoFirstWindowLine() throws {
        let run = try #require(SampleRun.named("window-forms-0.11"))
        #expect(run.startedLine == "sample menu: window-forms-0.11")
        #expect(run.workhorses.map(\.id) == ["attic"])
        let check = SampleForms.result(SampleForms.attic, desks: SampleForms.olderDesks)
        #expect(check.status?.scriptVersion == "0.11.0")
        let form = NewDeskForm(check: check, saved: SampleForms.attic)
        #expect(!form.canNameFirstWindow)
        #expect(NewDeskForm(check: SampleForms.result(SampleForms.attic), saved: SampleForms.attic).canNameFirstWindow)
        // Its stand-in refuses the option, as a 0.11.0 script does, so a form that sent it would fail in CI.
        let desks = SampleDesks(version: "0.11.0")
        let old = desks.run(["desk-new", "shop", "~/Development/shop", "--reopen", "--window-name", "shop"])
        #expect(old.0 == 2 && old.1 == "macmosh-host: unknown option --window-name\n")
        #expect(desks.run(["desk-new", "shop", "~/Development/shop", "--reopen"]).0 == 0)
    }

    @Test func theStandInsLineHasTheExactRemoteCommand() {
        let line = SampleSSH.line(argv: ["ssh", "-o", "BatchMode=yes", "--", "alex@192.168.1.20", "~/.macmosh/macmosh-host desk-remove website --kill"],
                                  to: "alex@192.168.1.20", stdin: nil, timeout: .seconds(15),
                                  remote: "~/.macmosh/macmosh-host desk-remove website --kill")
        #expect(line == "sample ssh: to=alex@192.168.1.20 batch=yes stdin=closed limit=15s run=~/.macmosh/macmosh-host desk-remove website --kill")
    }

    /// Attic has no projects folder saved, so the form starts with the line that saves one.
    @Test func theFormsSampleStartsWithNoProjectsFolder() {
        let check = SampleForms.result(SampleForms.attic)
        #expect(check.workhorse.projectsFolder == nil && check.answeredAt == "192.168.1.20")
        let form = NewDeskForm(check: check, saved: SampleForms.attic)
        #expect(form.folders == .noProjectsFolder && form.canKeepClosed)
    }

    /// The line CI reads to see which button of the window ran: the action's kind and its words.
    @Test func theRanLineNamesTheActionsWords() {
        #expect(SampleRun.ranLine(.tab(["connect", "workhorse", "api"])) == "sample window ran: tab connect workhorse api")
        #expect(SampleRun.ranLine(.tabs([["connect", "workhorse", "api"], ["connect", "workhorse", "blog"]]))
                == "sample window ran: tabs connect workhorse api connect workhorse blog")
        #expect(SampleRun.ranLine(.run(["screen", "workhorse"])) == "sample window ran: run screen workhorse")
        #expect(SampleRun.ranLine(.refresh) == "sample window ran: refresh")
    }
}

/// What a stand-in controller was asked to do: the pages it opened, in order, and how many times it quit.
@MainActor private final class StandInCalls {
    var opened: [URL] = []
    var quits = 0
}
#endif
