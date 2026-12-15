import Foundation

/// The desks that ended, by workhorse (main window design, sections 7.1 C and 7.2): an ordinary desk whose last
/// shell exited, so the workhorse removed it. The window lists them under "Ended" with Start again and Forget.
///
/// It compares each workhorse's Ready check with its last Ready check before it. A desk is ended when its session
/// was open in that earlier check and its definition there was not permanent, and it is not open in the new one,
/// whether or not its definition is still listed (the script removes it about a minute after the exit). Only
/// Ready checks are compared: a check in any other state changes nothing and is not the one compared with. What it
/// keeps is what Start again needs, from the definition in the earlier check: the name, the folder exactly as the
/// report gave it, the startup command, the reopen and keep flags, the time of the check that first missed it, and
/// the time of the last check that found it open (far apart, the row says it ended between the two).
///
/// Not listed:
/// - a desk with no definition in the earlier check (made by hand with tmux): no folder is known, so it could not
///   be started again;
/// - a permanent desk that closed: it stays on the board as closed;
/// - a view, a tab's own session on one window of a desk (the desk's name, `+` and digits): the report lists it
///   only under its desk (`HostStatus.Desk.views`), never as a desk;
/// - a desk the window itself removed or renamed: the runner marks it before it sends the call (`expectGone`), and
///   the mark lasts until a Ready check after the call has been compared (`stopExpecting`);
/// - a desk that disappears in the same check in which a new desk appears with the same folder and startup
///   command: that is a rename made elsewhere (the menu's tab, a terminal);
/// - a desk Start again made with keep it: it is permanent;
/// - while the refresher waits for the desk server after a login, nothing (that wait is never a Ready check);
/// - at the first Ready check that misses it, a desk whose definition is still there with reopen: after a restart
///   of the workhorse or its desk server the agent opens those one by one, and a check can land in between, with
///   or without a check in another state before it (the report doesn't say a restart happened). So it gets one
///   more Ready check, and is listed then, from the time it was first missed, if it is still not open. A desk
///   without reopen that a restart closed is listed at once, which the design calls useful. An ordinary desk with
///   reopen that ended shows one check later; the script keeps its line for a minute after the exit.
///
/// A desk Start again made counts as seen open when the call returned (`startedAgain`), so it is listed again when
/// it ends before any check found it open. Only a Ready check that started after the call counts it; a check
/// already under way may have started before the desk was made, and would list it at once (issue 156, item 6).
///
/// A desk that is open again in a later Ready check leaves the list at that check. The list is in memory only: it
/// starts empty when MacMosh starts and nothing is written to disk. It keeps at most `limit` desks per workhorse,
/// newest first, dropping the oldest. Pure: the refresher feeds it each check's results.
public struct EndedDeskTracker: Sendable, Equatable {
    /// At most this many ended desks per workhorse; the oldest goes first.
    public static let limit = 20

    /// By workhorse id, newest first.
    public private(set) var ended: [String: [EndedDesk]] = [:]

    /// One desk of the Ready check compared with: its definition in that check (nil: made by hand), when a check
    /// last found it open, and, for a desk given one more check, when it was first missed.
    private struct Seen: Sendable, Equatable {
        var definition: HostStatus.Definition?
        var lastSeenAt: Date
        var missedAt: Date?
    }

    /// By workhorse id: the desks open in its last Ready check, and those given one more check.
    private var seen: [String: [String: Seen]] = [:]
    /// By workhorse id: the desks the window is removing or renaming.
    private var expected: [String: Set<String>] = [:]
    /// By workhorse id: marks taken back, which go at the next Ready comparison.
    private var releasing: [String: Set<String>] = [:]
    /// By workhorse id: the desks Start again made, with what it sent and when the call returned, until a Ready
    /// check that started after then has been compared.
    private var made: [String: [String: Made]] = [:]
    /// By workhorse id: the entries whose note is the unsure one after a Start again that timed out, with when that
    /// call returned. The first Ready check that started after then has answered, so the note goes (issue 156, item 1).
    private var unsure: [String: [String: Date]] = [:]

    private struct Made: Sendable, Equatable {
        var definition: HostStatus.Definition
        var at: Date
    }

    public init() {}

    /// Takes one refresh's results. `waiting` are the workhorses the refresher shows as waiting for the desk server;
    /// `onList` the ids on the saved list, so a workhorse taken off it is forgotten. A workhorse still being
    /// checked (`.stillChecking`) changes nothing.
    public mutating func take(_ gathered: [Gathered], waiting: Set<String>, onList ids: Set<String>) {
        for case .checked(let r) in gathered {
            take(r, waitingForDeskServer: waiting.contains(r.workhorse.id))
        }
        ended = ended.filter { ids.contains($0.key) }
        seen = seen.filter { ids.contains($0.key) }
        expected = expected.filter { ids.contains($0.key) }
        releasing = releasing.filter { ids.contains($0.key) }
        made = made.filter { ids.contains($0.key) }
        unsure = unsure.filter { ids.contains($0.key) }
    }

    private mutating func take(_ r: CheckResult, waitingForDeskServer waiting: Bool) {
        let id = r.workhorse.id
        guard case .ready = r.state, !waiting, let status = r.status else { return }
        let open = Set(status.desks.map(\.name.value))
        var definitions: [String: HostStatus.Definition] = [:]
        for d in status.definitions where definitions[d.name.value] == nil { definitions[d.name.value] = d }

        // Open again, by itself or made again elsewhere: no longer ended.
        if var list = ended[id] {
            list.removeAll { open.contains($0.name) }
            ended[id] = list.isEmpty ? nil : list
        }

        // A check that started after a timed-out Start again and still finds the desk closed has answered: the note
        // that waits for it goes, and the entry stays. A check already under way then doesn't count.
        for (name, at) in unsure[id] ?? [:] where r.checkedAt > at {
            unsure[id]?[name] = nil
            if let i = ended[id]?.firstIndex(where: { $0.name == name }) { ended[id]?[i].problem = nil }
        }
        if unsure[id]?.isEmpty == true { unsure[id] = nil }

        // A desk Start again made counts as open in the check compared with, from when the call returned, unless that
        // check had it already. It counts for this one check only: from here on, this check's own finding holds.
        var before = seen[id]
        for (name, m) in made[id] ?? [:] where r.checkedAt > m.at {
            made[id]?[name] = nil
            guard before?[name] == nil else { continue }
            var all = before ?? [:]
            all[name] = Seen(definition: m.definition, lastSeenAt: m.at, missedAt: nil)
            before = all
        }
        if made[id]?.isEmpty == true { made[id] = nil }

        var next: [String: Seen] = [:]
        if let before {
            let appeared = open.subtracting(before.keys)
            var gone: [EndedDesk] = []
            for (name, was) in before where !open.contains(name) {
                if expected[id]?.remove(name) != nil { continue }
                guard let def = was.definition, !def.permanent else { continue }
                let renamed = appeared.contains { new in
                    definitions[new].map { $0.folder == def.folder && $0.command == def.command } ?? false
                }
                if renamed { continue }
                if was.missedAt == nil, definitions[name]?.reopen == true {
                    next[name] = Seen(definition: def, lastSeenAt: was.lastSeenAt, missedAt: r.checkedAt)
                    continue
                }
                gone.append(EndedDesk(name: name, folder: def.folder, command: def.command.isEmpty ? nil : def.command,
                                      reopen: def.reopen, keep: def.keep, endedAt: was.missedAt ?? r.checkedAt,
                                      lastSeenAt: was.lastSeenAt))
            }
            if !gone.isEmpty {
                let names = Set(gone.map(\.name))
                var list = ended[id] ?? []
                list.removeAll { names.contains($0.name) }
                // Newest first by when each was first missed (a desk given one more check is listed a check later,
                // in its place); desks missed at the same check in name order.
                list = (gone + list).sorted { $0.endedAt != $1.endedAt ? $0.endedAt > $1.endedAt : $0.name < $1.name }
                ended[id] = Array(list.prefix(Self.limit))
            }
        }
        for name in open { next[name] = Seen(definition: definitions[name], lastSeenAt: r.checkedAt, missedAt: nil) }
        seen[id] = next
        // Marks taken back since the last Ready check go now that one after the call has been compared.
        for name in releasing[id] ?? [] { expected[id]?.remove(name) }
        if expected[id]?.isEmpty == true { expected[id] = nil }
        releasing[id] = nil
    }

    /// The window is about to remove or rename that desk: when a Ready check finds it gone, it is not listed.
    public mutating func expectGone(workhorse id: String, desk: String) {
        expected[id, default: []].insert(desk)
    }

    /// The removal or rename failed, or the check after it has landed: the mark is taken back at the next Ready
    /// comparison, not at once, as the check after the call may have been in another state or never finished,
    /// and so compared nothing.
    public mutating func stopExpecting(workhorse id: String, desk: String) {
        guard expected[id]?.contains(desk) == true else { return }
        releasing[id, default: []].insert(desk)
    }

    /// Takes that ended desk off the list: Forget, or Start again worked.
    public mutating func forget(workhorse id: String, desk: String) {
        unsure[id]?[desk] = nil
        guard var list = ended[id] else { return }
        list.removeAll { $0.name == desk }
        ended[id] = list.isEmpty ? nil : list
    }

    /// Start again made that desk again from `definition`; the call returned at `at`. The entry leaves the list.
    public mutating func startedAgain(workhorse id: String, desk: String, definition: HostStatus.Definition, at: Date) {
        forget(workhorse: id, desk: desk)
        made[id, default: [:]][desk] = Made(definition: definition, at: at)
    }

    /// Start again didn't work: the entry stays, with why, in one line. `unsureSince`, when the call timed out: when
    /// it returned, so the first Ready check that started after then takes the unsure note away.
    public mutating func failed(workhorse id: String, desk: String, reason: String, unsureSince: Date? = nil) {
        guard let i = ended[id]?.firstIndex(where: { $0.name == desk }) else { return }
        ended[id]?[i].problem = reason
        unsure[id, default: [:]][desk] = unsureSince
        if unsure[id]?.isEmpty == true { unsure[id] = nil }
    }
}
