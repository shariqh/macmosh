import Foundation
import Testing
@testable import MacMoshKit

/// An example app version the tests pass in, not the script's own version.
private let app = "0.14.1"
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

/// One check's result for the remote Mac `id`, reading script version `v`, answered at `at`.
private func r(_ id: String, _ v: String?, at: String? = "192.168.1.20",
               state: WorkhorseState = .ready(signIns: true)) -> CheckResult {
    .sample(state, workhorse: .sample(id: id, name: id), answeredAt: at, reportedScriptVersion: v)
}

@Suite struct ScriptUpdatesTests {
    @Test func anOlderScriptIsOrderedOnceToTheAddressThatAnswered() {
        var u = ScriptUpdates()
        let first = u.take([r("attic", "0.13.1")], round: 1, onList: ["attic"], appVersion: app, copies: true, now: t0)
        #expect(first.orders.map(\.address) == ["192.168.1.20"] && first.orders[0].from == "0.13.1")
        #expect(first.lines == ["script update: copy 0.13.1 to 0.14.1"])
        #expect(u.take([r("attic", "0.13.1")], round: 2, onList: ["attic"], appVersion: app, copies: true, now: t0).orders.isEmpty)
    }

    @Test func nothingIsOrderedForNoAnswerNoScriptOrSameOrNewer() {
        var u = ScriptUpdates()
        let results = [
            r("a", nil, state: .cantReach(.nothingAnswers)),
            r("b", nil, state: .notSetUp(.hostScriptMissing)),
            r("c", "0.14.1"),
            r("d", "0.15.0"),
            r("e", "0.13.1", at: nil),
        ]
        for round in 1...5 {
            let now = t0.addingTimeInterval(30 * Double(round - 1))
            let out = u.take(results, round: round, onList: ["a", "b", "c", "d", "e"], appVersion: app,
                             copies: true, now: now)
            #expect(out.orders.isEmpty, "round \(round)")
            #expect(out.lines.isEmpty, "round \(round)")
            #expect(u.seen.failed.isEmpty, "round \(round)")
        }
        #expect(u.seen.versions == ["c": "0.14.1", "d": "0.15.0", "e": "0.13.1"])
    }

    @Test func anOlderReportFormatCountsToo() {
        var u = ScriptUpdates()
        let out = u.take([r("a", "0.13.1", state: .notSetUp(.hostScriptOutdated))], round: 1, onList: ["a"],
                         appVersion: app, copies: true, now: t0)
        #expect(out.orders.count == 1)
    }

    @Test func doneOnlyWhenALaterRoundReadsTheAppsVersion() {
        var u = ScriptUpdates()
        let order = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        #expect(u.copyEnded(id: "a", serial: order.serial, outcome: .ok, nextRound: 2, now: t0) == ["script update: copy ok"])
        let same = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0)
        #expect(same.orders.isEmpty && same.lines.isEmpty)
        #expect(u.seen.failed.isEmpty)
        let later = u.take([r("a", "0.14.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(30))
        #expect(later.lines == ["script update: 0.14.1 read, done"])
        #expect(u.seen.failed.isEmpty)
        let after = u.take([r("a", "0.14.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(60))
        #expect(after.lines.isEmpty)
    }

    @Test func aCopyThatTookButStillReadsTheOldVersionFails() {
        var u = ScriptUpdates()
        let order = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = u.copyEnded(id: "a", serial: order.serial, outcome: .ok, nextRound: 2, now: t0)
        let out = u.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                         now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == ["a"])
        #expect(out.lines == ["script update: 0.13.1 read after the copy, failed"])
    }

    @Test func aFailedCopyIsShownAndRetriedAfterTenMinutes() {
        var u = ScriptUpdates()
        let first = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        #expect(u.copyEnded(id: "a", serial: first.serial, outcome: .timedOut, nextRound: 2, now: t0)
                == ["script update: copy failed (timed out)"])
        #expect(u.seen.failed.isEmpty)

        let at30 = u.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                          now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == ["a"])
        #expect(at30.orders.isEmpty)
        let at599 = u.take([r("a", "0.13.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(599))
        #expect(at599.orders.isEmpty)
        let at600 = u.take([r("a", "0.13.1")], round: 4, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(600))
        #expect(at600.orders.count == 1)
        #expect(u.seen.failed == ["a"])
        _ = u.copyEnded(id: "a", serial: at600.orders[0].serial, outcome: .ok, nextRound: 5, now: t0.addingTimeInterval(600))
        _ = u.take([r("a", "0.14.1")], round: 5, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(630))
        #expect(u.seen.failed.isEmpty)

        // A fresh failure at t0, then a round with the clock set back a minute: the retry is due at once.
        var w = ScriptUpdates()
        let fresh = w.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = w.copyEnded(id: "a", serial: fresh.serial, outcome: .failed(exitCode: 1), nextRound: 2, now: t0)
        let setBack = w.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                             now: t0.addingTimeInterval(-60))
        #expect(setBack.orders.count == 1)
    }

    @Test func aFailureIsSeenOnlyAtTheNextRound() {
        var u = ScriptUpdates()
        let order = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        let before = u.seen
        _ = u.copyEnded(id: "a", serial: order.serial, outcome: .failed(exitCode: 1), nextRound: 2, now: t0)
        #expect(u.seen == before)
        _ = u.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == ["a"])
    }

    @Test func aNewerScriptClearsTheFailure() {
        var u = ScriptUpdates()
        let order = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = u.copyEnded(id: "a", serial: order.serial, outcome: .failed(exitCode: 1), nextRound: 2, now: t0)
        _ = u.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == ["a"])
        for round in 3...40 {
            let out = u.take([r("a", "0.15.0")], round: round, onList: ["a"], appVersion: app, copies: true,
                             now: t0.addingTimeInterval(30 * Double(round - 1)))
            #expect(u.seen.failed.isEmpty, "round \(round)")
            #expect(out.orders.isEmpty, "round \(round)")
        }
    }

    @Test func anotherOlderVersionAfterTheCopyIsSentAgainAtOnce() {
        var u = ScriptUpdates()
        let first = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = u.copyEnded(id: "a", serial: first.serial, outcome: .ok, nextRound: 2, now: t0)
        let other = u.take([r("a", "0.14.0")], round: 2, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(30))
        #expect(other.orders.count == 1 && other.orders[0].from == "0.14.0")
        #expect(u.seen.failed.isEmpty)
        _ = u.copyEnded(id: "a", serial: other.orders[0].serial, outcome: .ok, nextRound: 3, now: t0.addingTimeInterval(30))
        let back = u.take([r("a", "0.13.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                          now: t0.addingTimeInterval(60))
        #expect(back.orders.isEmpty)
        #expect(u.seen.failed == ["a"])
    }

    /// Only the read that ends an update sets the done time; a later read of the app's version does not move it.
    @Test func anOlderScriptBackLongAfterADoneIsCopiedAgain() {
        var u = ScriptUpdates()
        let first = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0)
        #expect(first.orders.count == 1)
        _ = u.copyEnded(id: "a", serial: first.orders[0].serial, outcome: .ok, nextRound: 2, now: t0)
        _ = u.take([r("a", "0.14.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed.isEmpty)
        let again = u.take([r("a", "0.14.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                           now: t0.addingTimeInterval(620))
        #expect(again.orders.isEmpty)
        #expect(u.seen.failed.isEmpty)
        let back = u.take([r("a", "0.13.1")], round: 4, onList: ["a"], appVersion: app, copies: true,
                          now: t0.addingTimeInterval(631))
        #expect(back.orders.count == 1)
        #expect(back.orders.map(\.address) == ["192.168.1.20"] && back.orders.map(\.from) == ["0.13.1"])
        #expect(u.seen.failed.isEmpty)
    }

    @Test func anOlderScriptBackWithinTenMinutesOfADoneIsAFailure() {
        var u = ScriptUpdates()
        let first = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0)
        #expect(first.orders.count == 1)
        _ = u.copyEnded(id: "a", serial: first.orders[0].serial, outcome: .ok, nextRound: 2, now: t0)
        _ = u.take([r("a", "0.14.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed.isEmpty)
        let back = u.take([r("a", "0.13.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                          now: t0.addingTimeInterval(630))
        #expect(back.orders.isEmpty)
        #expect(u.seen.failed == ["a"])
    }

    /// Something on the remote Mac puts "0.13.1" back after every read of the app's version.
    @Test func somethingThatKeepsPuttingAnOlderScriptBackIsBounded() {
        var u = ScriptUpdates()
        var remote = "0.13.1"
        var orderRounds: [Int] = []
        var roundsShowingTheFailure = 0
        for n in 1...61 {
            let now = t0.addingTimeInterval(30 * Double(n - 1))
            let read = remote
            let out = u.take([r("a", read)], round: n, onList: ["a"], appVersion: app, copies: true, now: now)
            if read == app { remote = "0.13.1" }
            for order in out.orders {
                orderRounds.append(n)
                _ = u.copyEnded(id: "a", serial: order.serial, outcome: .ok, nextRound: n + 1, now: now)
                remote = app
            }
            if u.seen.failed == ["a"] { roundsShowingTheFailure += 1 }
        }
        #expect(orderRounds == [1, 23, 45])
        #expect(u.seen.failed == ["a"])
        #expect(roundsShowingTheFailure >= 55)
    }

    /// Whatever is copied, odd rounds read "0.13.1" and even rounds "0.14.0".
    @Test func twoOlderScriptsInTurnAreBounded() {
        var u = ScriptUpdates()
        var orderRounds: [Int] = []
        for n in 1...61 {
            let now = t0.addingTimeInterval(30 * Double(n - 1))
            let read = n % 2 == 1 ? "0.13.1" : "0.14.0"
            let out = u.take([r("a", read)], round: n, onList: ["a"], appVersion: app, copies: true, now: now)
            for order in out.orders {
                orderRounds.append(n)
                _ = u.copyEnded(id: "a", serial: order.serial, outcome: .ok, nextRound: n + 1, now: now)
            }
            if n >= 3 { #expect(u.seen.failed == ["a"], "after round \(n)") }
        }
        #expect(orderRounds == [1, 2, 23, 44])
    }

    @Test func aMacOffTheListIsForgotten() {
        var u = ScriptUpdates()
        let order = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = u.copyEnded(id: "a", serial: order.serial, outcome: .failed(exitCode: 1), nextRound: 2, now: t0)
        _ = u.take([r("a", "0.13.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == ["a"])
        _ = u.take([r("a", "0.13.1")], round: 3, onList: [], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(60))
        #expect(u.seen == ScriptsSeen())
    }

    @Test func aLateCopyEndIsIgnored() {
        var u = ScriptUpdates()
        let s1 = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0].serial
        _ = u.take([r("a", "0.13.1")], round: 2, onList: [], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        let s2 = u.take([r("a", "0.13.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                        now: t0.addingTimeInterval(60)).orders[0].serial
        #expect(s2 != s1)
        #expect(u.copyEnded(id: "a", serial: s1, outcome: .failed(exitCode: 1), nextRound: 4,
                            now: t0.addingTimeInterval(60)).isEmpty)
        let next = u.take([r("a", "0.13.1")], round: 4, onList: ["a"], appVersion: app, copies: true,
                          now: t0.addingTimeInterval(90))
        #expect(u.seen.failed.isEmpty)
        #expect(next.orders.isEmpty)
        #expect(u.copyEnded(id: "a", serial: s2, outcome: .ok, nextRound: 5, now: t0.addingTimeInterval(90))
                == ["script update: copy ok"])

        // An order, then a round that reads the app's version (.keep) while its copy runs, then its late end.
        var w = ScriptUpdates()
        let running = w.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: true, now: t0).orders[0]
        _ = w.take([r("a", "0.14.1")], round: 2, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(w.copyEnded(id: "a", serial: running.serial, outcome: .timedOut, nextRound: 3,
                            now: t0.addingTimeInterval(30)).isEmpty)
        _ = w.take([r("a", "0.14.1")], round: 3, onList: ["a"], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(60))
        #expect(w.seen.failed.isEmpty)
    }

    @Test func withoutCopiesOnlyVersionsAreKept() {
        var u = ScriptUpdates()
        let out = u.take([r("a", "0.13.1")], round: 1, onList: ["a"], appVersion: app, copies: false, now: t0)
        #expect(out.orders.isEmpty)
        #expect(u.seen.versions == ["a": "0.13.1"])
    }

    @Test func theLogLinesHoldVersionsOnly() {
        #expect(ScriptUpdateLog.copying(from: "0.13.1", to: "0.14.1") == "script update: copy 0.13.1 to 0.14.1")
        #expect(ScriptUpdateLog.ended(.ok) == "script update: copy ok")
        #expect(ScriptUpdateLog.ended(.failed(exitCode: 1)) == "script update: copy failed (exit 1)")
        #expect(ScriptUpdateLog.ended(.timedOut) == "script update: copy failed (timed out)")
        #expect(ScriptUpdateLog.ended(.noKey) == "script update: copy failed (no key)")
        #expect(ScriptUpdateLog.done("0.14.1") == "script update: 0.14.1 read, done")
        #expect(ScriptUpdateLog.stillOld("0.13.1") == "script update: 0.13.1 read after the copy, failed")
    }

    // MARK: This Mac (#136, Task 7b)

    /// This Mac's check: it never answers at an address, and its report's first line gave `v`.
    private func thisMac(_ v: String?) -> CheckResult {
        .sample(.ready(signIns: true), workhorse: .thisMac(user: "alex"), answeredAt: nil, reportedScriptVersion: v)
    }

    @Test func thisMacsOlderScriptIsOrderedWithNoAddress() throws {
        var u = ScriptUpdates()
        let out = u.take([thisMac("0.1.0")], round: 1, onList: [Workhorse.thisMacID], appVersion: app, copies: true,
                         now: t0)
        #expect(out.orders.count == 1)
        let order = try #require(out.orders.first)
        #expect(order.address == "" && order.workhorse.isThisMac && order.from == "0.1.0")
        #expect(out.lines == ["script update: copy 0.1.0 to 0.14.1"])
    }

    @Test func aRemoteMacWithNoAddressStillOrdersNothing() {
        var u = ScriptUpdates()
        for round in 1...3 {
            let out = u.take([r("attic", "0.1.0", at: nil)], round: round, onList: ["attic"], appVersion: app,
                             copies: true, now: t0.addingTimeInterval(Double(round) * 700))
            #expect(out.orders.isEmpty && out.lines.isEmpty, "round \(round)")
        }
        #expect(u.seen.failed.isEmpty)
    }

    @Test func aFailedLocalCopyShows() throws {
        var u = ScriptUpdates()
        let order = try #require(u.take([thisMac("0.1.0")], round: 1, onList: [Workhorse.thisMacID], appVersion: app,
                                        copies: true, now: t0).orders.first)
        #expect(u.copyEnded(id: Workhorse.thisMacID, serial: order.serial, outcome: .failed(exitCode: 1), nextRound: 2,
                            now: t0) == ["script update: copy failed (exit 1)"])
        _ = u.take([thisMac("0.1.0")], round: 2, onList: [Workhorse.thisMacID], appVersion: app, copies: true,
                   now: t0.addingTimeInterval(30))
        #expect(u.seen.failed == [Workhorse.thisMacID])
    }
}
