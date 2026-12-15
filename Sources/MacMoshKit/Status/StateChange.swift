import Foundation

/// One notice a round of checks made due (issue #33, design 7.4): a remote Mac locked after a restart, waiting for
/// login, ready again after one of those, or gone onto battery. Nothing posts it yet.
public struct StateNotice: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case locked, waitingForLogin, backToReady, onBattery
    }

    public var id: String
    public var name: String
    public var kind: Kind

    public init(id: String, name: String, kind: Kind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    /// Drafts, kept here in one place, for the owner to approve before anything is posted.
    public var words: String {
        switch kind {
        case .locked: return "\(name) is locked after a restart"
        case .waitingForLogin: return "\(name) is waiting for login"
        case .backToReady: return "\(name) is ready again"
        case .onBattery: return "\(name) is on battery"
        }
    }
}

/// Works out, from each round's results, the notices due, remembering for this run only what came before.
///
/// - The first result for a remote Mac notifies nothing: it is what the app found, not a change.
/// - Locked and Waiting for login notify when the Mac enters them, once: a miss in between (Can't reach it) does
///   not make the same one come again.
/// - Ready notifies only after a Locked or Waiting for login notice was sent, so every "ready again" answers an
///   earlier notice; a Mac that comes back after a miss, or after a state no notice was sent for, says nothing.
/// - On battery notifies when a report says the battery is the source after an earlier report said power. No
///   report, or one with no source, is no information. Going back on power says nothing.
/// - `.stillChecking` leaves the memory as it was, and a Mac taken off the list is forgotten.
struct StateChanges {
    private var last: [String: WorkhorseState] = [:]    // the last finished check's state, by id
    private var warned: [String: StateNotice.Kind] = [:] // Locked or Waiting for login, sent and not yet answered
    private var onAC: [String: Bool] = [:]               // the last power source a report gave, by id

    mutating func take(_ gathered: [Gathered], onList: Set<String>) -> [StateNotice] {
        last = last.filter { onList.contains($0.key) }
        warned = warned.filter { onList.contains($0.key) }
        onAC = onAC.filter { onList.contains($0.key) }
        var notices: [StateNotice] = []
        for case .checked(let r) in gathered {
            let id = r.workhorse.id
            guard onList.contains(id) else { continue }
            let before = last[id]
            last[id] = r.state
            let wasOnAC = onAC[id]
            if let battery = r.status?.battery, battery.present, let source = battery.onAC { onAC[id] = source }
            guard let before else { continue }
            let notice = { (kind: StateNotice.Kind) in
                notices.append(StateNotice(id: id, name: r.workhorse.name, kind: kind))
            }
            switch r.state {
            case .locked, .waitingForLogin:
                let kind: StateNotice.Kind = r.state == .locked ? .locked : .waitingForLogin
                if before != r.state, warned[id] != kind {
                    warned[id] = kind
                    notice(kind)
                }
            case .ready:
                if warned[id] != nil {
                    warned[id] = nil
                    notice(.backToReady)
                }
            default:
                break
            }
            if wasOnAC == true, onAC[id] == false { notice(.onBattery) }
        }
        return notices
    }
}
