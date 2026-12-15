import Foundation
import Testing
@testable import MacMoshKit

/// Issue #33, part 1: the notices a round of checks makes due. Nothing is posted here.
@Suite struct StateChangeTests {
    private static let attic = Workhorse.sample(id: "attic", name: "Attic")
    private static let den = Workhorse.sample(id: "den", name: "Den")

    /// A finished check of `w` in `state`. A Ready one has a report, on power unless `onAC` says otherwise.
    private static func found(_ state: WorkhorseState, _ w: Workhorse = attic, onAC: Bool? = true,
                              battery: Bool = true) -> Gathered {
        var status: HostStatus?
        if case .ready = state {
            var s = HostStatus.sampleReady
            s.battery = HostStatus.Battery(present: battery, onAC: onAC, percent: 80)
            status = s
        }
        return .checked(.sample(state, workhorse: w, status: status))
    }

    private static let ready = WorkhorseState.ready(signIns: true)
    private static let onList: Set<String> = ["attic", "den"]

    private func kinds(_ notices: [StateNotice]) -> [StateNotice.Kind] { notices.map(\.kind) }

    @Test func theFirstRoundNotifiesNothing() {
        var changes = StateChanges()
        #expect(changes.take([Self.found(.locked)], onList: Self.onList).isEmpty)
        var other = StateChanges()
        #expect(other.take([Self.found(Self.ready, onAC: false)], onList: Self.onList).isEmpty)
    }

    @Test func readyToLockedNotifiesOnce() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        let notices = changes.take([Self.found(.locked)], onList: Self.onList)
        #expect(notices == [StateNotice(id: "attic", name: "Attic", kind: .locked)])
        #expect(changes.take([Self.found(.locked)], onList: Self.onList).isEmpty)
    }

    @Test func lockedThenWaitingForLoginThenReady() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        #expect(kinds(changes.take([Self.found(.locked)], onList: Self.onList)) == [.locked])
        #expect(kinds(changes.take([Self.found(.waitingForLogin)], onList: Self.onList)) == [.waitingForLogin])
        #expect(kinds(changes.take([Self.found(Self.ready)], onList: Self.onList)) == [.backToReady])
        #expect(changes.take([Self.found(Self.ready)], onList: Self.onList).isEmpty)
    }

    @Test func readyToReadyIsSilent() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        #expect(changes.take([Self.found(Self.ready)], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(.ready(signIns: false))], onList: Self.onList).isEmpty)
    }

    /// A Mac that could not be reached for a while and comes back Ready was never reported as anything else.
    @Test func backToReadyOnlyFollowsANoticeSent() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        #expect(changes.take([Self.found(.cantReach(.nothingAnswers))], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(Self.ready)], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(.notSetUp(.deskServerDown))], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(Self.ready)], onList: Self.onList).isEmpty)

        // Locked at launch was never reported, so Ready after it says nothing either.
        var atLaunch = StateChanges()
        _ = atLaunch.take([Self.found(.locked)], onList: Self.onList)
        #expect(atLaunch.take([Self.found(Self.ready)], onList: Self.onList).isEmpty)
    }

    @Test func aMissInBetweenDoesNotRepeatOrLoseANotice() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        #expect(kinds(changes.take([Self.found(.locked)], onList: Self.onList)) == [.locked])
        #expect(changes.take([Self.found(.cantReach(.nothingAnswers))], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(.locked)], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(.cantReach(.nothingAnswers))], onList: Self.onList).isEmpty)
        #expect(kinds(changes.take([Self.found(Self.ready)], onList: Self.onList)) == [.backToReady])
    }

    @Test func goingOnBatteryNotifiesOnce() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready, onAC: true)], onList: Self.onList)
        #expect(changes.take([Self.found(Self.ready, onAC: false)], onList: Self.onList)
                == [StateNotice(id: "attic", name: "Attic", kind: .onBattery)])
        #expect(changes.take([Self.found(Self.ready, onAC: false)], onList: Self.onList).isEmpty)
        // Back on power says nothing; off it again says it again.
        #expect(changes.take([Self.found(Self.ready, onAC: true)], onList: Self.onList).isEmpty)
        #expect(kinds(changes.take([Self.found(Self.ready, onAC: false)], onList: Self.onList)) == [.onBattery])
    }

    @Test func noReportOrNoSourceIsNoInformation() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready, onAC: true)], onList: Self.onList)
        // No report while it can't be reached, then one with no power source: the last known source stays.
        #expect(changes.take([Self.found(.cantReach(.nothingAnswers))], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(Self.ready, onAC: nil)], onList: Self.onList).isEmpty)
        #expect(kinds(changes.take([Self.found(Self.ready, onAC: false)], onList: Self.onList)) == [.onBattery])

        // A battery report with no earlier report on power says nothing.
        var never = StateChanges()
        _ = never.take([Self.found(.cantReach(.nothingAnswers))], onList: Self.onList)
        #expect(never.take([Self.found(Self.ready, onAC: false)], onList: Self.onList).isEmpty)

        // A Mac with no battery never goes onto it.
        var desktop = StateChanges()
        _ = desktop.take([Self.found(Self.ready, onAC: true, battery: false)], onList: Self.onList)
        #expect(desktop.take([Self.found(Self.ready, onAC: false, battery: false)], onList: Self.onList).isEmpty)
    }

    @Test func stillCheckingKeepsTheMemory() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        #expect(changes.take([.stillChecking(Self.attic)], onList: Self.onList).isEmpty)
        #expect(kinds(changes.take([Self.found(.locked)], onList: Self.onList)) == [.locked])
        #expect(changes.take([.stillChecking(Self.attic)], onList: Self.onList).isEmpty)
        #expect(changes.take([Self.found(.locked)], onList: Self.onList).isEmpty)

        // A Mac whose first check is still running has no first result yet.
        var first = StateChanges()
        _ = first.take([.stillChecking(Self.attic)], onList: Self.onList)
        #expect(first.take([Self.found(.locked)], onList: Self.onList).isEmpty)
    }

    @Test func aMacTakenOffTheListIsForgotten() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready)], onList: Self.onList)
        _ = changes.take([], onList: ["den"])
        // Back on the list, its next result is a first one again.
        #expect(changes.take([Self.found(.locked)], onList: Self.onList).isEmpty)
    }

    @Test func twoMacsAtOnce() {
        var changes = StateChanges()
        _ = changes.take([Self.found(Self.ready), Self.found(Self.ready, Self.den)], onList: Self.onList)
        let notices = changes.take([Self.found(.waitingForLogin), Self.found(Self.ready, Self.den, onAC: false)],
                                   onList: Self.onList)
        #expect(notices == [StateNotice(id: "attic", name: "Attic", kind: .waitingForLogin),
                            StateNotice(id: "den", name: "Den", kind: .onBattery)])
    }

    /// Drafts the owner approves before anything is posted; they name the Mac, never the old word.
    @Test func theWordsNameTheMac() {
        #expect(StateNotice(id: "attic", name: "Attic", kind: .locked).words == "Attic is locked after a restart")
        #expect(StateNotice(id: "attic", name: "Attic", kind: .waitingForLogin).words == "Attic is waiting for login")
        #expect(StateNotice(id: "attic", name: "Attic", kind: .backToReady).words == "Attic is ready again")
        #expect(StateNotice(id: "attic", name: "Attic", kind: .onBattery).words == "Attic is on battery")
    }
}
