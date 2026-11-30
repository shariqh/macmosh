import Foundation

/// One row as the menu's view draws it (issue #107). The view only switches on `kind`; every choice is
/// made here, where it is tested.
public struct MenuRow: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// A line that can't be clicked.
        case text
        case separator
        /// A line that does `MenuAction` when clicked.
        case button(MenuAction)
        /// A row that opens a submenu of these rows when the pointer rests on it, and does the action,
        /// if any, when it is clicked (its primary action).
        case submenu([MenuRow], primaryAction: MenuAction?)
    }

    /// The entry's id, unique across the menu: SwiftUI's identity for the row.
    public var id: String
    /// What the row says: the title, after three spaces a level at the menu's top level. A row with a mark has no
    /// spaces: the mark's room is its indent (look step 7, issue 200).
    public var label: String
    /// The title alone, as the action is told it.
    public var title: String
    public var kind: Kind
    /// The picture in front of the label (look step 7); nil for none.
    public var mark: MenuMark? = nil
    /// The label in the secondary text colour (look step 7).
    public var isDimmed: Bool = false
    /// What VoiceOver says for the row (look step 7): the title, or the title with what the mark or the grey shows.
    public var spoken: String = ""

    /// What the row's picture says by itself (look step 7): "needs attention" for the triangle, "open in a tab" for
    /// the dot, "closed" for the dot's room in front of a grey name; nil for none. The app gives it to the picture,
    /// so a reader that reads a line's picture after its words hears the same as `spoken`.
    public var markWords: String? {
        switch mark {
        case .attention?: return MenuModel.attentionWords
        case .openInTab?: return MenuModel.inATabWords
        case .room?: return isDimmed ? MenuModel.closedWords : nil
        case nil: return nil
        }
    }
}

extension MenuLines {
    /// The menu's top level as rows: each entry, then the lines drawn under it one level in. A row
    /// that opens a submenu carries the submenu's rows, which are not indented.
    public var rows: [MenuRow] { MenuRow.rows(entries, depth: 0) }

    /// The words VoiceOver says for the menu's items, given the items' titles as AppKit lists them, top to bottom:
    /// item index to words, for each top-level row (separators aside) matched to an item (look step 7 after the
    /// owner's look, issue 200). SwiftUI's accessibility label did not reach a menu line on CI's runners, so the app
    /// sets these on the items. A row is matched to the next item, after the last match, whose title is its label, so
    /// an item the view adds (the notice, a divider, Open MacMosh) is passed over, and two rows of one label (a desk
    /// of the same name under two Macs) each get their own item. A row with no such item is passed over.
    public func spokenWords(forItemTitles titles: [String]) -> [Int: String] {
        var words: [Int: String] = [:]
        var next = 0
        for row in rows where row.kind != .separator {
            guard let at = titles[next...].firstIndex(of: row.label) else { continue }
            words[at] = row.spoken
            next = at + 1
        }
        return words
    }
}

extension MenuRow {
    static func rows(_ entries: [MenuEntry], depth: Int) -> [MenuRow] {
        entries.flatMap { [row($0, depth: depth)] + rows($0.children, depth: depth + 1) }
    }

    private static func row(_ entry: MenuEntry, depth: Int) -> MenuRow {
        let kind: Kind
        if entry.isSeparator {
            kind = .separator
        } else if entry.opensSubmenu {
            kind = .submenu(rows(entry.submenu, depth: 0), primaryAction: entry.action == .none ? nil : entry.action)
        } else if entry.action == .none {
            kind = .text
        } else {
            kind = .button(entry.action)
        }
        let indent = entry.mark == nil ? String(repeating: "   ", count: depth) : ""
        return MenuRow(id: entry.id, label: indent + entry.title, title: entry.title, kind: kind, mark: entry.mark,
                       isDimmed: entry.isDimmed, spoken: entry.spoken)
    }
}
