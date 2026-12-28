import Foundation

/// What the checks have read of each remote Mac's script, and whose update failed.
public struct ScriptsSeen: Sendable, Equatable {
    /// By the remote Mac's id, the script version the last check that read one found, in this run of the app.
    public var versions: [String: String]
    /// The remote Macs' ids whose update failed (rule 5), shown until a check reads the app's version or a newer one.
    public var failed: Set<String>

    public init(versions: [String: String] = [:], failed: Set<String> = []) {
        self.versions = versions
        self.failed = failed
    }
}

/// One copy to send. `serial` numbers every order this tracker gives, so a copy's end is matched to its own order.
struct ScriptCopyOrder: Sendable, Equatable {
    var workhorse: Workhorse
    var address: String
    var from: String
    var serial: Int
}

/// Which remote Macs get a copy of the app's script, and when an update counts as done or failed (design rules 1
/// and 4 to 7). In memory, per remote Mac, like `DeskServerWait`. Pure: rounds and times are passed in.
struct ScriptUpdates: Sendable, Equatable {
    /// How long after a failure the copy is tried again, and how soon after a "done" a new update counts as a
    /// failure (design rule 5, "every 10 minutes while the Mac answers"; Ruling 7).
    static let retryAfter: TimeInterval = 600

    private(set) var seen = ScriptsSeen()
    private var records: [String: Record] = [:]
    private var lastSerial = 0

    private enum Phase: Sendable, Equatable {
        case none
        case copying(from: String, serial: Int)
        /// The copy ended well; rounds numbered `judgedFrom` or later judge it (Ruling 6).
        case sent(from: String, judgedFrom: Int)
        case waiting(since: Date)
    }

    private struct Record: Sendable, Equatable {
        var phase: Phase = .none
        /// Whether this update's one immediate re-send of a different older version is used (Ruling 7).
        var resendUsed = false
        /// Set only by the read that ends an update, so an older script that comes back more than `retryAfter`
        /// later is copied again without a failure, and one that comes back sooner is a failure (Ruling 7).
        var lastDone: Date?
        /// Kept apart from the phase, so the failure stays shown through its retry (Ruling 8).
        var showFailure = false
    }

    init() {}

    /// One round's results. `round` numbers the refresher's rounds from 1; `copies` false keeps versions only.
    /// The only call that changes `seen` (Ruling 5).
    mutating func take(_ results: [CheckResult], round: Int, onList: Set<String>, appVersion: String,
                       copies: Bool, now: Date) -> (orders: [ScriptCopyOrder], lines: [String]) {
        records = records.filter { onList.contains($0.key) }
        seen.versions = seen.versions.filter { onList.contains($0.key) }
        var orders: [ScriptCopyOrder] = []
        var lines: [String] = []
        for result in results {
            let id = result.workhorse.id
            guard onList.contains(id), let v = result.reportedScriptVersion else { continue }
            seen.versions[id] = v
            guard copies else { continue }
            var record = records[id] ?? Record()

            func fail() {
                record.phase = .waiting(since: now)
                record.showFailure = true
                lines.append(ScriptUpdateLog.stillOld(v))
            }
            /// Orders a copy to the address that answered; without one, nothing, except for This Mac, which never
            /// answers at an address: its copy is ordered with none, since `LocalInstaller.update` needs none (design
            /// #136, part 9). Returns whether it ordered.
            func order() -> Bool {
                guard let address = result.answeredAt ?? (result.workhorse.isThisMac ? "" : nil) else { return false }
                lastSerial += 1
                orders.append(ScriptCopyOrder(workhorse: result.workhorse, address: address, from: v,
                                              serial: lastSerial))
                record.phase = .copying(from: v, serial: lastSerial)
                lines.append(ScriptUpdateLog.copying(from: v, to: appVersion))
                return true
            }

            switch HostInstaller.decide(installed: v, builtIn: appVersion) {
            case .keep, .tooNew:
                if record.phase != .none || record.showFailure {
                    lines.append(ScriptUpdateLog.done(v))
                    record.lastDone = now
                }
                record.phase = .none
                record.resendUsed = false
                record.showFailure = false
            case .install:
                // Cannot occur: the version read is plain and not empty (R-C12).
                break
            case .replace:
                switch record.phase {
                case .none:
                    if let done = record.lastDone, done <= now, now.timeIntervalSince(done) <= Self.retryAfter {
                        fail()
                    } else if order() {
                        record.resendUsed = false
                    }
                case .copying:
                    break
                case .sent(let from, let judgedFrom):
                    if round < judgedFrom {
                        break
                    } else if v == from {
                        fail()
                    } else if !record.resendUsed {
                        if order() { record.resendUsed = true }
                    } else {
                        fail()
                    }
                case .waiting(let since):
                    if now.timeIntervalSince(since) >= Self.retryAfter || now < since {
                        _ = order()
                    }
                }
            }
            records[id] = record
        }
        seen.failed = Set(records.filter { $0.value.showFailure }.keys)
        return (orders, lines)
    }

    /// A copy ended; `serial` is its order's; `nextRound` is the number the first round to start after it will have
    /// (Ruling 6). Changes the tracker's own record only, not `seen`.
    mutating func copyEnded(id: String, serial: Int, outcome: ScriptCopyOutcome, nextRound: Int, now: Date) -> [String] {
        guard var record = records[id], case .copying(let from, let current) = record.phase, current == serial else {
            return []
        }
        if outcome == .ok {
            record.phase = .sent(from: from, judgedFrom: nextRound)
        } else {
            record.phase = .waiting(since: now)
            record.showFailure = true
        }
        records[id] = record
        return [ScriptUpdateLog.ended(outcome)]
    }
}

/// The script update's log lines: fixed words and versions only, never a Mac's name, id or address.
enum ScriptUpdateLog {
    static func copying(from: String, to: String) -> String { "script update: copy \(from) to \(to)" }

    static func ended(_ o: ScriptCopyOutcome) -> String {
        switch o {
        case .ok: return "script update: copy ok"
        case .failed(let exitCode): return "script update: copy failed (exit \(exitCode))"
        case .timedOut: return "script update: copy failed (timed out)"
        case .noKey: return "script update: copy failed (no key)"
        }
    }

    static func done(_ read: String) -> String { "script update: \(read) read, done" }

    static func stillOld(_ read: String) -> String { "script update: \(read) read after the copy, failed" }
}
