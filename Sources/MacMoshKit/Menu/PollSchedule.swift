import Foundation

/// How often the app checks in the background (design 7.4): every 30 seconds while every workhorse
/// answers, and less often while one can't be reached.
public enum PollSchedule {
    /// How long to wait before the next background check.
    /// `missesInARow` counts the checks in a row in which some workhorse was Can't reach it.
    public static func delay(missesInARow: Int) -> Duration {
        switch missesInARow {
        case ...1: return .seconds(30)
        case 2: return .seconds(60)
        case 3: return .seconds(120)
        default: return .seconds(300)
        }
    }

    /// True when some workhorse that has answered (or failed to) is Can't reach it.
    /// A workhorse that is still being checked is not a miss yet.
    public static func isMiss(_ gathered: [Gathered]) -> Bool {
        gathered.contains { item in
            if case .checked(let result) = item, case .cantReach = result.state { return true }
            return false
        }
    }

    /// Each workhorse's count of checks in a row that found it Can't reach it, after one more check (issue #299).
    /// Only the workhorses in `gathered` are kept. One still being checked is not a miss, as in `isMiss`.
    static func missesInARow(after gathered: [Gathered], before: [String: Int]) -> [String: Int] {
        var after: [String: Int] = [:]
        for item in gathered {
            switch item {
            case .checked(let result):
                let id = result.workhorse.id
                if case .cantReach = result.state { after[id] = before[id, default: 0] + 1 } else { after[id] = 0 }
            case .stillChecking(let workhorse):
                after[workhorse.id] = 0
            }
        }
        return after
    }

    /// The wait for `delay` from each workhorse's count: that of the one that stopped answering last, so one that has
    /// just stopped is looked at again as soon as it would be on its own, while one that stays off still waits longer
    /// (issue #299). 0 while every one answers.
    static func newestMisses(_ missesInARow: [String: Int]) -> Int {
        missesInARow.values.filter { $0 > 0 }.min() ?? 0
    }

    /// True when some workhorse is Can't reach it in `gathered` and was not at the check before (issue #299).
    static func hasNewMiss(_ gathered: [Gathered], before: [String: Int]) -> Bool {
        missesInARow(after: gathered, before: before).contains { $0.value == 1 }
    }
}
