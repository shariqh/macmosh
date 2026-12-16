import Foundation
import Testing
@testable import MacMoshKit

@Suite struct PollScheduleTests {
    @Test(arguments: [(0, 30), (1, 30), (2, 60), (3, 120), (4, 300), (9, 300)])
    func theWaitGrowsWhileAWorkhorseCantBeReached(misses: Int, seconds: Int) {
        #expect(PollSchedule.delay(missesInARow: misses) == .seconds(seconds))
    }

    @Test func aMissIsAnyWorkhorseThatCantBeReached() {
        let ready: Gathered = .checked(.sampleReady(id: "a", name: "A"))
        let away: Gathered = .checked(.sample(.cantReach(.tailscaleOff), workhorse: .sample(id: "b", name: "B")))
        let waiting: Gathered = .stillChecking(.sample(id: "c", name: "C"))
        #expect(PollSchedule.isMiss([ready, away]))
        #expect(!PollSchedule.isMiss([ready]))
        #expect(!PollSchedule.isMiss([]))
        // A check that has not answered yet is not a miss: only a finished "can't reach it" counts.
        #expect(!PollSchedule.isMiss([ready, waiting]))
        #expect(!PollSchedule.isMiss([.checked(.sample(.locked)), .checked(.sample(.cantVerify))]))
        #expect(!PollSchedule.isMiss([waiting, waiting]))
        #expect(PollSchedule.isMiss([.checked(.sample(.locked)), .checked(.sample(.cantReach(.noNetwork)))]))
    }

    /// Issue #299: each workhorse has its own count, and the wait follows the one that stopped answering last.
    @Test func eachWorkhorseCountsItsOwnMisses() {
        let away: Gathered = .checked(.sample(.cantReach(.noNetwork), workhorse: .sample(id: "attic", name: "Attic")))
        let ready: Gathered = .checked(.sampleReady(id: "den", name: "Den"))
        let waiting: Gathered = .stillChecking(.sample(id: "loft", name: "Loft"))
        let before = ["attic": 2, "den": 3, "loft": 4, "gone": 1]
        // A miss adds one; an answer or a check still running starts again at 0; one not checked is forgotten.
        #expect(PollSchedule.missesInARow(after: [away, ready, waiting], before: before)
                    == ["attic": 3, "den": 0, "loft": 0])
        #expect(!PollSchedule.hasNewMiss([away, ready], before: before))
        #expect(PollSchedule.hasNewMiss([away, ready], before: [:]))
        #expect(PollSchedule.newestMisses(["attic": 1, "den": 6, "loft": 0]) == 1)
        #expect(PollSchedule.newestMisses(["den": 0]) == 0)
        #expect(PollSchedule.newestMisses([:]) == 0)
    }
}
