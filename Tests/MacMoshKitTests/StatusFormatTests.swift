import Foundation
import Testing
@testable import MacMoshKit

/// 14:02 on the day before `formatNow`, and so on: the times the hints name.
private let seenToday = utcDate(2027, 1, 15, 14, 2)
private let seenYesterday = utcDate(2027, 1, 14, 14, 2)
private let seenThisYear = utcDate(2027, 1, 3, 9, 30)
private let seenLastYear = utcDate(2026, 12, 28, 9, 30)

private func seen(_ date: Date?, id: String = "mbp") -> Workhorse {
    .sample(id: id, name: "MacBook Pro", lastSeen: date)
}

private func headline(_ state: WorkhorseState, _ w: Workhorse = .sample(name: "MacBook Pro")) -> String {
    StatusFormat.headline(.sample(state, workhorse: w))
}

private func hint(_ state: WorkhorseState, _ w: Workhorse = .sample(name: "MacBook Pro")) -> String? {
    StatusFormat.hint(.sample(state, workhorse: w), now: formatNow, timeZone: formatZone)
}

private func report(replacing target: String? = nil, with new: String = "") throws -> HostStatus {
    var text = try fixture("status/full.txt")
    if let target { text = text.replacingOccurrences(of: target, with: new) }
    return try HostStatus.parse(text)
}

@Suite struct StatusFormatTests {
    // MARK: one test per row of the headline and hint table

    @Test func readyHasNoHint() {
        #expect(headline(.ready(signIns: true)) == "MacBook Pro · Ready")
        #expect(hint(.ready(signIns: true)) == nil)
    }

    @Test func readyWithSignInsOff() {
        #expect(headline(.ready(signIns: false)) == "MacBook Pro · Ready, sign-ins off")
        #expect(hint(.ready(signIns: false)) == "Tools that keep logins in the keychain look signed out here.")
    }

    @Test func waitingForLogin() {
        #expect(headline(.waitingForLogin) == "MacBook Pro · Waiting for login")
        #expect(hint(.waitingForLogin) == "It is on and unlocked, but nobody has logged in.")
    }

    @Test func lockedAfterARestart() {
        let able = Workhorse.sample(name: "MacBook Pro", osVersion: "27.3", arch: "arm64")
        #expect(headline(.locked, able) == "MacBook Pro · Locked after a restart")
        #expect(hint(.locked, able) == "The disk is locked until someone types the Mac's password.")
    }

    @Test func lockedOnAWorkhorseThatCannotUnlockOverSSHSaysToUnlockAtTheMac() {
        let old = Workhorse.sample(name: "MacBook Pro", osVersion: "15.6", arch: "arm64")
        #expect(hint(.locked, old) == "The disk is locked until someone types the Mac's password. Unlock it at the Mac.")
        let intel = Workhorse.sample(name: "MacBook Pro", osVersion: "27.3", arch: "x86_64")
        #expect(hint(.locked, intel)?.hasSuffix("Unlock it at the Mac.") == true)
    }

    @Test func cantVerifyIt() {
        #expect(headline(.cantVerify) == "MacBook Pro · Can't verify it")
        #expect(hint(.cantVerify) == "Something answers at its address with a different key. Stop. Don't type a password. Check or unlock at the Mac.")
    }

    @Test func cantReachBecauseTailscaleIsOff() {
        let w = seen(seenToday)
        #expect(headline(.cantReach(.tailscaleOff), w) == "MacBook Pro · Can't reach it")
        #expect(hint(.cantReach(.tailscaleOff), w) == "Last seen 14:02. Tailscale is off on this Mac.")
    }

    @Test func cantReachBecauseThereIsNoNetwork() {
        let w = seen(seenToday)
        #expect(headline(.cantReach(.noNetwork), w) == "MacBook Pro · Can't reach it")
        #expect(hint(.cantReach(.noNetwork), w) == "Last seen 14:02. This Mac has no network.")
    }

    @Test func cantReachBecauseAnotherVPNIsRunning() {
        let w = seen(seenToday)
        #expect(headline(.cantReach(.otherVPN), w) == "MacBook Pro · Can't reach it")
        #expect(hint(.cantReach(.otherVPN), w) == "Last seen 14:02. Another VPN is running on this Mac.")
    }

    @Test func cantReachBecauseAwayAndOffline() {
        let w = seen(seenToday)
        #expect(headline(.cantReach(.awayAndOffline), w) == "MacBook Pro · Can't reach it")
        #expect(hint(.cantReach(.awayAndOffline), w)
                == "Last seen 14:02. Tailscale says it is offline and you are away from home. It may have restarted: its home address is out of reach from here.")
    }

    @Test func cantReachBecauseNothingAnswers() {
        let w = seen(seenToday)
        #expect(headline(.cantReach(.nothingAnswers), w) == "MacBook Pro · Can't reach it")
        #expect(hint(.cantReach(.nothingAnswers), w)
                == "Last seen 14:02. Nothing answers at either address: it is off, asleep or disconnected. If it just restarted, its home address may have changed.")
    }

    @Test func notPaired() {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro")
        #expect(headline(.notSetUp(.notPaired), w) == "MacBook Pro · Not paired")
        #expect(hint(.notSetUp(.notPaired), w) == "Run: macmosh pair mbp")
    }

    @Test func yourSSHKeyIsLocked() {
        let own = Workhorse.sample(name: "MacBook Pro")
        #expect(headline(.notSetUp(.identityUnusable), own) == "MacBook Pro · Your ssh key is locked")
        #expect(hint(.notSetUp(.identityUnusable), own) == "MacMosh can't use ~/.ssh/macmosh_ed25519.")
        let named = Workhorse.sample(name: "MacBook Pro", identityFile: "/keys/work_ed25519")
        #expect(hint(.notSetUp(.identityUnusable), named) == "MacMosh can't use /keys/work_ed25519.")
    }

    @Test func needsSettingUpWhenTheScriptIsMissing() {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro")
        #expect(headline(.notSetUp(.hostScriptMissing), w) == "MacBook Pro · Needs setting up")
        #expect(hint(.notSetUp(.hostScriptMissing), w) == "Run: macmosh prepare mbp --fix")
    }

    @Test func needsSettingUpWhenTheScriptIsOutdated() {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro")
        #expect(headline(.notSetUp(.hostScriptOutdated), w) == "MacBook Pro · Needs setting up")
        #expect(hint(.notSetUp(.hostScriptOutdated), w) == "Run: macmosh prepare mbp --fix")
    }

    @Test func couldntReadItsStatus() {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro")
        #expect(headline(.notSetUp(.unreadableReport), w) == "MacBook Pro · Couldn't read its status")
        #expect(hint(.notSetUp(.unreadableReport), w)
                == "It answered, but its status report was incomplete. MacMosh will try again. If this stays, run: macmosh prepare mbp --fix")
    }

    @Test func deskServerIsOff() {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro")
        #expect(headline(.notSetUp(.deskServerDown), w) == "MacBook Pro · Desk server is off")
        #expect(hint(.notSetUp(.deskServerDown), w) == "Run: macmosh prepare mbp --fix")
    }

    @Test func stateNamesAreFixed() {
        let names: [String] = [
            StatusFormat.stateName(.ready(signIns: true)), StatusFormat.stateName(.ready(signIns: false)),
            StatusFormat.stateName(.waitingForLogin), StatusFormat.stateName(.locked),
            StatusFormat.stateName(.cantVerify), StatusFormat.stateName(.cantReach(.nothingAnswers)),
            StatusFormat.stateName(.notSetUp(.notPaired)),
        ]
        let expected: [String] = ["ready", "ready-signins-off", "waiting-for-login", "locked",
                                  "cant-verify", "cant-reach", "not-set-up"]
        #expect(names == expected)
    }

    // MARK: the time in a hint

    @Test func lastSeenYesterdayNamesTheDay() {
        #expect(hint(.cantReach(.noNetwork), seen(seenYesterday)) == "Last seen yesterday 14:02. This Mac has no network.")
    }

    @Test func lastSeenLongerAgoIsTheDate() {
        #expect(hint(.cantReach(.noNetwork), seen(seenThisYear)) == "Last seen 3 Jan. This Mac has no network.")
        #expect(hint(.cantReach(.noNetwork), seen(seenLastYear)) == "Last seen 28 Dec 2026. This Mac has no network.")
    }

    @Test func aWorkhorseNeverSeenLeavesTheSentenceOut() {
        #expect(hint(.cantReach(.tailscaleOff), seen(nil)) == "Tailscale is off on this Mac.")
        #expect(hint(.cantReach(.nothingAnswers), seen(nil))?.hasPrefix("Nothing answers at either address") == true)
    }

    @Test func theTimeFollowsTheTimeZone() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let r = CheckResult.sample(.cantReach(.noNetwork), workhorse: seen(seenToday))
        // 14:02 UTC is 23:02 on the 15th in Tokyo, where it is already 01:00 on the 16th.
        #expect(StatusFormat.hint(r, now: formatNow, timeZone: tokyo) == "Last seen yesterday 23:02. This Mac has no network.")
    }

    // MARK: the summary line

    @Test func summaryLineFollowsTheReport() throws {
        // The sample report is a laptop (a battery) and lists no lid value: the lid is off.
        let full = try report()
        #expect(StatusFormat.summaryLine(full) == "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
        let lidOff = try report(replacing: "disablesleep=-", with: "disablesleep=0")
        #expect(StatusFormat.summaryLine(lidOff) == "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
        let lidOn = try report(replacing: "disablesleep=-", with: "disablesleep=1")
        #expect(StatusFormat.summaryLine(lidOn) == "Sign-ins working · Awake on power · Lid-closed mode on · On power, 82%")
    }

    /// The menu draws the summary one fact per line (issue #124): the same words the line joins, split where it
    /// joins them. None of these reports has a heat record; a hot one adds "Running hot" in front of the facts.
    @Test func theSummarysFactsAreTheWordsItsLineJoins() throws {
        let full = try report()
        #expect(StatusFormat.summaryFacts(full) == ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"])
        var other = full
        other.signIns = .no
        other.power.sleepOnPower = 10
        other.battery = .init(present: true, onAC: false, percent: nil)
        var desktop = full
        desktop.battery = .init(present: false, onAC: nil, percent: nil)
        for s in [full, other, desktop] {
            #expect(StatusFormat.summaryLine(s) == StatusFormat.summaryFacts(s).joined(separator: " · "))
        }
        #expect(StatusFormat.summaryFacts(other) == ["Sign-ins off", "Sleeps on power", "Lid-closed mode off", "On battery"])
        #expect(StatusFormat.summaryFacts(desktop) == ["Sign-ins working", "Awake on power", "On power"])
    }

    @Test func aDesktopSaysNothingAboutTheLid() throws {
        var s = try report()
        s.battery = .init(present: false, onAC: nil, percent: nil)
        for lid in [nil, 0, 1] as [Int?] {
            s.power.disableSleep = lid
            #expect(StatusFormat.summaryLine(s) == "Sign-ins working · Awake on power · On power")
        }
    }

    @Test func summaryLineNamesSleepSignInsAndPowerSource() throws {
        var s = try report()
        s.signIns = .no
        s.power.sleepOnPower = 10
        s.battery = .init(present: true, onAC: false, percent: 40)
        #expect(StatusFormat.summaryLine(s) == "Sign-ins off · Sleeps on power · Lid-closed mode off · On battery, 40%")
        s.battery = .init(present: false, onAC: nil, percent: nil)
        #expect(StatusFormat.summaryLine(s) == "Sign-ins off · Sleeps on power · On power")
    }

    // MARK: the glance (issue #135)

    /// The record the script prints from the fixture files (the layout of macOS 27.3, made-up numbers): 16 GiB of memory, 16 KiB pages,
    /// (328182 + 202874 + 136028) pages in use, which is 10.18 GiB, and 775727182 KiB free, which is 739.8 GiB.
    private static let recorded = HostStatus.Glance(load: 12.84, cpus: 8, memsize: 17_179_869_184, pagesize: 16384,
                                                     active: 328_182, wired: 202_874, compressed: 136_028,
                                                     diskfree: 775_727_182, disksize: 2_353_602_874)

    private static func glance(_ change: (inout HostStatus.Glance) -> Void = { _ in }) throws -> HostStatus {
        var s = try report()
        var g = recorded
        change(&g)
        s.glance = g
        return s
    }

    private static let gib = 1_073_741_824
    private static let kibPerGib = 1_048_576

    @Test func theGlanceHasLoadMemoryAndDiskInThatOrder() throws {
        let s = try Self.glance()
        #expect(StatusFormat.glanceParts(s) == ["Load 12.8 on 8 cores", "Memory 10 of 16 GB", "739 GB free"])
        #expect(StatusFormat.glanceLine(s) == "Load 12.8 on 8 cores · Memory 10 of 16 GB · 739 GB free")
    }

    /// The glance is not one of the summary's facts, so nothing the summary says moves.
    @Test func theGlanceLeavesTheSummaryAsItWas() throws {
        let s = try Self.glance()
        #expect(StatusFormat.summaryFacts(s) == ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"])
        #expect(StatusFormat.summaryLine(s) == "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
    }

    @Test func noGlanceRecordGivesNoParts() throws {
        let s = try report()
        #expect(s.glance == nil)
        #expect(StatusFormat.glanceParts(s).isEmpty)
        #expect(StatusFormat.glanceLine(s) == nil)
        let empty = try Self.glance { $0 = HostStatus.Glance() }
        #expect(StatusFormat.glanceParts(empty).isEmpty)
        #expect(StatusFormat.glanceLine(empty) == nil)
    }

    @Test func theLoadHasOneDecimalPlaceAndNamesTheCoresWhenItKnowsThem() throws {
        let cases: [(Double, Int?, String)] = [
            (12.84, 8, "Load 12.8 on 8 cores"), (2.31, 10, "Load 2.3 on 10 cores"), (0, 8, "Load 0.0 on 8 cores"),
            (110.61, 10, "Load 110.6 on 10 cores"), (2, 1, "Load 2.0 on 1 core"),
            (2.31, nil, "Load 2.3"), (2.31, 0, "Load 2.3"),
        ]
        for (load, cpus, words) in cases {
            let s = try Self.glance { $0.load = load; $0.cpus = cpus }
            #expect(StatusFormat.glanceParts(s).first == words, "load \(load), cpus \(String(describing: cpus))")
        }
    }

    @Test func withoutALoadThereIsNoLoadPart() throws {
        let s = try Self.glance { $0.load = nil }
        #expect(StatusFormat.glanceParts(s) == ["Memory 10 of 16 GB", "739 GB free"])
    }

    /// Used is (active + wired + compressed) × page size, rounded to the nearest whole GB, as is the total.
    @Test func memoryRoundsToTheNearestGB() throws {
        let pages = Self.gib / 16384
        let cases: [(Int, Int, String)] = [
            (11 * pages + pages / 4, 16 * Self.gib, "Memory 11 of 16 GB"),
            (11 * pages + pages * 3 / 4, 16 * Self.gib, "Memory 12 of 16 GB"),
            (pages / 4, 8 * Self.gib, "Memory 0 of 8 GB"),
            (16 * pages, 16 * Self.gib, "Memory 16 of 16 GB"),
        ]
        for (used, memsize, words) in cases {
            let s = try Self.glance { $0.active = used; $0.wired = 0; $0.compressed = 0; $0.memsize = memsize }
            #expect(StatusFormat.glanceParts(s) == ["Load 12.8 on 8 cores", words, "739 GB free"], "\(words)")
        }
    }

    /// A memory part that would be wrong is left out, and so is one with a missing number.
    @Test(arguments: ["no memsize", "no pagesize", "no active", "no wired", "no compressed", "memsize 0",
                      "pagesize 0", "used more than memsize", "the sum overflows", "the product overflows"])
    func aMemoryPartThatCannotBeRightIsLeftOut(_ name: String) throws {
        let s = try Self.glance { g in
            switch name {
            case "no memsize": g.memsize = nil
            case "no pagesize": g.pagesize = nil
            case "no active": g.active = nil
            case "no wired": g.wired = nil
            case "no compressed": g.compressed = nil
            case "memsize 0": g.memsize = 0
            case "pagesize 0": g.pagesize = 0
            case "used more than memsize": g.memsize = 16 * Self.gib; g.active = 16 * Self.gib / 16384 + 1
                g.wired = 0; g.compressed = 0
            case "the sum overflows": g.active = Int.max; g.wired = 1
            case "the product overflows": g.active = Int.max / 2; g.wired = 0; g.compressed = 0; g.memsize = Int.max
            default: Issue.record("no case \(name)")
            }
        }
        #expect(StatusFormat.glanceParts(s) == ["Load 12.8 on 8 cores", "739 GB free"], "\(name)")
    }

    /// Free space is rounded down, so it is never more than there is, and under one GB says so.
    @Test func diskSaysWholeGBFreeRoundedDown() throws {
        let cases: [(Int, String)] = [
            (775_727_182, "739 GB free"), (Self.kibPerGib, "1 GB free"), (2 * Self.kibPerGib - 1, "1 GB free"),
            (Self.kibPerGib - 1, "Under 1 GB free"), (0, "Under 1 GB free"),
        ]
        for (free, words) in cases {
            let s = try Self.glance { $0.diskfree = free }
            #expect(StatusFormat.glanceParts(s).last == words, "\(free) KiB")
        }
    }

    @Test(arguments: ["no diskfree", "no disksize", "disksize 0", "free more than size"])
    func aDiskPartThatCannotBeRightIsLeftOut(_ name: String) throws {
        let s = try Self.glance { g in
            switch name {
            case "no diskfree": g.diskfree = nil
            case "no disksize": g.disksize = nil
            case "disksize 0": g.disksize = 0
            case "free more than size": g.diskfree = 100; g.disksize = 99
            default: Issue.record("no case \(name)")
            }
        }
        #expect(StatusFormat.glanceParts(s) == ["Load 12.8 on 8 cores", "Memory 10 of 16 GB"], "\(name)")
    }

    @Test func eachPartStandsAlone() throws {
        let onlyDisk = try Self.glance { $0.load = nil; $0.memsize = nil }
        #expect(StatusFormat.glanceLine(onlyDisk) == "739 GB free")
        let onlyMemory = try Self.glance { $0.load = nil; $0.diskfree = nil }
        #expect(StatusFormat.glanceLine(onlyMemory) == "Memory 10 of 16 GB")
        let onlyLoad = try Self.glance { $0.memsize = nil; $0.disksize = nil }
        #expect(StatusFormat.glanceLine(onlyLoad) == "Load 12.8 on 8 cores")
    }

    // MARK: heat (issue #91)

    /// The design's question 3, answer (a): Moderate (1) or more, up to Sleeping (4), the macOS levels in the SDK header
    /// libkern/OSThermalNotification.h. No record, no value, Nominal (0) and anything above 4 are "not hot". Above 4
    /// is the header's other numbering (0 to 50 in steps of 10) or a value nobody documents, and is not guessed at.
    @Test(arguments: [(nil, false), (0, false), (1, true), (2, true), (3, true), (4, true), (5, false), (10, false),
                      (20, false), (255, false)] as [(Int?, Bool)])
    func isHotIsModerateToSleepingOnly(_ pressure: Int?, _ hot: Bool) {
        #expect(StatusFormat.isHot(HostStatus.Heat(pressure: pressure)) == hot, "\(String(describing: pressure))")
    }

    @Test func noHeatRecordIsNotHot() {
        #expect(!StatusFormat.isHot(nil))
    }

    @Test func theHotFactIsRunningHotOnlyWhenHot() throws {
        var s = try report()
        #expect(StatusFormat.hotFact(s) == nil)
        for pressure in [1, 2, 3, 4] {
            s.heat = HostStatus.Heat(pressure: pressure)
            #expect(StatusFormat.hotFact(s) == "Running hot", "\(pressure)")
        }
        for pressure in [nil, 0, 5, 20] as [Int?] {
            s.heat = HostStatus.Heat(pressure: pressure)
            #expect(StatusFormat.hotFact(s) == nil, "\(String(describing: pressure))")
        }
    }

    /// Question 3, answer (a): any remote Mac, the same rule for a laptop and a desktop.
    @Test func aDesktopRunsHotByTheSameRule() throws {
        var s = try report()
        s.battery = .init(present: false, onAC: nil, percent: nil)
        #expect(!s.isLaptop)
        s.heat = HostStatus.Heat(pressure: 1)
        #expect(StatusFormat.hotFact(s) == "Running hot")
        #expect(StatusFormat.summaryLine(s) == "Running hot · Sign-ins working · Awake on power · On power")
    }

    /// "Running hot" comes first in the summary line when hot, and is not one of `summaryFacts`, so the facts the menu
    /// numbers stay as they are.
    @Test func theSummaryLineStartsWithRunningHotOnlyWhenHot() throws {
        var s = try report()
        let facts = ["Sign-ins working", "Awake on power", "Lid-closed mode off", "On power, 82%"]
        #expect(StatusFormat.summaryLine(s) == "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
        s.heat = HostStatus.Heat(pressure: 2)
        #expect(StatusFormat.summaryLine(s)
                == "Running hot · Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
        #expect(StatusFormat.summaryFacts(s) == facts)
        for pressure in [nil, 0, 20] as [Int?] {
            s.heat = HostStatus.Heat(pressure: pressure)
            #expect(StatusFormat.summaryLine(s) == "Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%")
            #expect(StatusFormat.summaryFacts(s) == facts)
        }
    }

    // MARK: the whole text

    /// Issue #91: "Running hot" first in the summary line of `macmosh status` when hot.
    @Test func readyAndHotPrintsRunningHotFirstInTheSummary() throws {
        var status = try report()
        status.heat = HostStatus.Heat(pressure: 1)
        status.glance = .sample
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Ready
          website  2 windows  1 tab attached
          Running hot · Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%
          Load 12.8 on 8 cores · Memory 10 of 16 GB · 739 GB free

        """)
    }

    /// A heat record that is not hot prints nothing new.
    @Test func readyAndNotHotPrintsTheSummaryAsBefore() throws {
        var status = try report()
        status.heat = HostStatus.Heat(pressure: 0)
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Ready
          website  2 windows  1 tab attached
          Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%

        """)
    }

    @Test func readyShowsItsDesksAndTheSummary() throws {
        let status = try report()
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Ready
          website  2 windows  1 tab attached
          Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%

        """)
    }

    /// Issue #135, the design's question 5, answer (a): the glance line under the summary line, indented the same way.
    @Test func readyWithAGlancePrintsItUnderTheSummary() throws {
        var status = try report()
        status.glance = .sample
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Ready
          website  2 windows  1 tab attached
          Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%
          Load 12.8 on 8 cores · Memory 10 of 16 GB · 739 GB free

        """)
    }

    /// A glance record with no part that can be read prints no line, not an empty one.
    @Test func aGlanceWithNoPartPrintsNoLine() throws {
        var status = try report()
        status.glance = HostStatus.Glance()
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Ready
          website  2 windows  1 tab attached
          Sign-ins working · Awake on power · Lid-closed mode off · On power, 82%

        """)
    }

    /// Only a Ready Mac shows its report, so a glance on any other state prints nothing.
    @Test func aMacThatIsNotReadyPrintsNoGlance() throws {
        var status = try report()
        status.glance = .sample
        let r = CheckResult.sample(.waitingForLogin, workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Waiting for login
          It is on and unlocked, but nobody has logged in.

        """)
    }

    @Test func readyWithNoDesksSaysSo() throws {
        var status = try report()
        status.desks = []
        let r = CheckResult.sample(.ready(signIns: true), workhorse: .sample(name: "MacBook Pro"), status: status)
        let text = StatusFormat.text([r], now: formatNow, timeZone: formatZone)
        #expect(text.contains("  No desks yet.\n"))
    }

    @Test func deskLinesAreAlignedAndCountTabs() throws {
        var status = try report()
        let notes = HostStatus.Desk(name: DeskName("notes")!, windows: [], windowCount: 1, attached: 0)
        let long = HostStatus.Desk(name: DeskName("a-long-name")!, windows: [], windowCount: 3, attached: 2)
        status.desks = [notes, long]
        #expect(StatusFormat.deskLines(status) == ["notes        1 window  0 tabs attached",
                                                   "a-long-name  3 windows  2 tabs attached"])
    }

    @Test func otherStatesShowTheHintAndNoDesks() {
        let results = [
            CheckResult.sample(.locked, workhorse: .sample(name: "MacBook Pro", osVersion: "27.3", arch: "arm64")),
            CheckResult.sample(.cantVerify, workhorse: .sample(id: "mini", name: "Mac mini")),
        ]
        let text = StatusFormat.text(results, now: formatNow, timeZone: formatZone)
        #expect(text == """
        MacBook Pro · Locked after a restart
          The disk is locked until someone types the Mac's password.

        Mac mini · Can't verify it
          Something answers at its address with a different key. Stop. Don't type a password. Check or unlock at the Mac.

        """)
    }

    @Test func noWorkhorsesSaysHowToStart() {
        #expect(StatusFormat.text([], now: formatNow, timeZone: formatZone) == "No remote Macs yet. Run: macmosh pair <user@address>\n")
        #expect(StatusFormat.listText([]) == "No remote Macs yet. Run: macmosh pair <user@address>\n")
    }

    // MARK: JSON

    @Test func jsonHasAStableShape() throws {
        let status = try report()
        let ready = CheckResult.sample(.ready(signIns: true), workhorse: .sample(id: "mbp", name: "MacBook Pro"),
                                       status: status, homeReachable: true)
        let down = CheckResult.sample(.cantReach(.noNetwork), workhorse: seen(seenToday, id: "mini"))
        let text = try StatusFormat.json([ready, down], now: formatNow, timeZone: formatZone)

        let rows = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        #expect(rows.count == 2)
        let keys = ["checkedAt", "desks", "hint", "homeReachable", "id", "name", "reason", "state"]
        #expect(rows.allSatisfy { $0.keys.sorted() == keys })

        #expect(rows[0]["id"] as? String == "mbp" && rows[0]["name"] as? String == "MacBook Pro")
        #expect(rows[0]["state"] as? String == "ready")
        #expect(rows[0]["reason"] is NSNull && rows[0]["hint"] is NSNull)
        #expect(rows[0]["homeReachable"] as? Bool == true)
        #expect(rows[0]["checkedAt"] as? String == "2027-01-15T08:00:00Z")
        let desks = try #require(rows[0]["desks"] as? [[String: Any]])
        #expect(desks.count == 1 && desks[0].keys.sorted() == ["attached", "name", "windows"])
        #expect(desks[0]["name"] as? String == "website" && desks[0]["windows"] as? Int == 2 && desks[0]["attached"] as? Int == 1)

        #expect(rows[1]["state"] as? String == "cant-reach" && rows[1]["reason"] as? String == "noNetwork")
        #expect(rows[1]["hint"] as? String == "Last seen 14:02. This Mac has no network.")
        #expect(rows[1]["homeReachable"] is NSNull)
        #expect((rows[1]["desks"] as? [Any])?.isEmpty == true)
    }

    @Test func jsonKeysAreSortedAndTheTextIsTheSameEachTime() throws {
        let r = CheckResult.sample(.notSetUp(.notPaired), workhorse: .sample(id: "mbp", name: "MacBook Pro"))
        let a = try StatusFormat.json([r], now: formatNow, timeZone: formatZone)
        let b = try StatusFormat.json([r], now: formatNow, timeZone: formatZone)
        #expect(a == b)
        #expect(a.contains(#""reason":"notPaired""#))
        #expect(a.hasPrefix(#"[{"checkedAt":"#))          // sorted: checkedAt, desks, hint, ...
        #expect(try StatusFormat.json([], now: formatNow, timeZone: formatZone) == "[]")
    }

    // MARK: list

    @Test func listShowsTheSavedWorkhorsesWithoutChecking() {
        let a = Workhorse.sample(id: "mbp", name: "MacBook Pro", user: "alex", mainAddress: "workhorse")
        var b = Workhorse.sample(id: "mini", name: "Mac mini", user: "alex", mainAddress: "mini.example")
        b.paired = false
        #expect(StatusFormat.listText([a, b]) == """
        MacBook Pro (mbp) · alex@workhorse · paired
        Mac mini (mini) · alex@mini.example · not paired

        """)
    }

    @Test func listJSONHasAStableShape() throws {
        let w = Workhorse.sample(id: "mbp", name: "MacBook Pro", mainAddress: "workhorse", homeAddress: "192.168.1.20",
                                 localName: "workhorse.local", lastSeen: seenToday)
        let text = try StatusFormat.listJSON([w])
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        let keys = ["homeAddress", "id", "lastSeen", "localName", "mainAddress", "mode", "name", "paired", "user"]
        #expect(rows[0].keys.sorted() == keys)
        #expect(rows[0]["lastSeen"] as? String == "2027-01-15T14:02:00Z")
        #expect(rows[0]["paired"] as? Bool == true)
    }

    // MARK: desks

    @Test func desksJSONIsOneObjectPerDesk() throws {
        let status = try report()
        let text = try StatusFormat.desksJSON(status)
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        #expect(rows.count == 1 && rows[0].keys.sorted() == ["attached", "name", "windows"])
    }
}
