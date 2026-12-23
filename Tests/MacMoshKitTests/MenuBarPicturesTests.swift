import Foundation
import Testing
@testable import MacMoshKit

/// What CI runs to picture the menu bar (look step 6, issue 183), pinned as `AppBundleTests` pins the icon's scripts.
@Suite struct MenuBarPicturesTests {
    func file(_ path: String) throws -> String {
        try String(contentsOf: repoRoot().appendingPathComponent(path), encoding: .utf8) }

    /// Look step 6: CI pictures the menu bar in light and dark, every sample in Task 2's order.
    @Test func ciPicturesTheMenuBarInLightAndDark() throws {
        #expect(try file("scripts/check.sh").contains("shellcheck scripts/ci/drive-menu-bar.sh"))
        let flow = try file(".github/workflows/menu-pictures.yml")
        let steps = flow.components(separatedBy: "      - name: ")
        let light = try #require(steps.first { $0.hasPrefix("Picture the menu bar\n") })
        let dark = try #require(steps.first { $0.hasPrefix("Picture the menu bar in dark\n") })
        #expect(light.contains("MENU_BAR_APPEARANCE: light") && dark.contains("MENU_BAR_APPEARANCE: dark"))
        #expect(light.contains("run: scripts/ci/drive-menu-bar.sh") && dark.contains("run: scripts/ci/drive-menu-bar.sh"))
        let driver = try file("scripts/ci/drive-menu-bar.sh")
        #expect(driver.contains("samples=\"six-desks sign-ins-off waiting-for-login locked unreadable-list cant-reach not-set-up still-checking no-workhorses\""))
        let ax = try file("scripts/ci/menu-ax.applescript")   // the AX attribute, never System Events' description
        #expect(ax.contains("value of attribute \"AXDescription\"") && ax.contains("barinfo pos="))
        #expect(ax.contains("value of attribute \"AXTitle\"") && driver.contains("[ \"$title\" = \"$want\" ]"))
    }

    /// Task 20 (issue #241): the check of a start through open with saved state needs windows kept at quit. No script
    /// changes a setting (`AppBundleTests`), so the `pictures` job turns it on in a step of its own, runs the check, and
    /// turns it off again whatever happened; `drive-window.sh` only reads it.
    @Test func theSavedStateSettingIsTurnedOnAndOffByTheWorkflow() throws {
        let flow = try file(".github/workflows/menu-pictures.yml")
        let steps = flow.components(separatedBy: "      - name: ")
        let writes = steps.filter { $0.contains("defaults write -g NSQuitAlwaysKeepsWindows -bool true") }
        #expect(writes.count == 1)
        #expect(writes.first?.hasPrefix("Keep windows at quit\n") == true)
        let run = try #require(steps.first { $0.hasPrefix("A start through open with saved state\n") })
        #expect(run.contains("run: scripts/ci/drive-window.sh saved-state"))
        #expect(run.contains("menu-pictures/window-saved-state"))
        let off = try #require(steps.first { $0.hasPrefix("Close windows at quit again\n") })
        #expect(off.contains("defaults delete -g NSQuitAlwaysKeepsWindows") && off.contains("always()"))
        let order = ["Drive the window\n", "Keep windows at quit\n", "A start through open with saved state\n",
            "Close windows at quit again\n", "Picture the menu bar\n"].map { name in steps.firstIndex { $0.hasPrefix(name) } }
        #expect(order.allSatisfy { $0 != nil })
        let found = order.compactMap { $0 }
        #expect(found.count == 5 && found == found.sorted() && Set(found).count == 5)
        let driver = try file("scripts/ci/drive-window.sh")
        #expect(driver.contains("defaults read -g NSQuitAlwaysKeepsWindows"))
        #expect(!driver.contains("defaults write") && !driver.contains("defaults delete"))
    }

    /// The driver's verdict for "the system recolours the mark", run as `drive-menu-bar.sh --verdict`.
    func verdict(ours ink: Int, theirs tink: Int, oursFar od: String, theirsFar td: String) async throws -> String {
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = [repoRoot().appendingPathComponent("scripts/ci/drive-menu-bar.sh").path,
            "--verdict", String(ink), String(tink), od, td]
        let end = try await runCapturing(run, limit: .seconds(60))
        if end.status != 0 || end.stopped {
            Issue.record("drive-menu-bar.sh --verdict: exit \(end.status), stopped \(end.stopped): \(end.stderr)")
        }
        return end.stdout.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The check can fail for the fault it is there for. On the runners' dark bar (0.024) a mark the system left
    /// black is within bartool's 0.1 of the bar, so it has no ink at all: that is a FAIL, not NOT-SHOWN.
    @Test func theRecolourCheckFailsOnAMarkLeftBlack() async throws {
        #expect(try await verdict(ours: 0, theirs: 232, oursFar: "0.000", theirsFar: "0.826") == "FAIL")     // black, dark bar
        #expect(try await verdict(ours: 55, theirs: 232, oursFar: "0.730", theirsFar: "0.826") == "PASS")    // recoloured, dark
        #expect(try await verdict(ours: 55, theirs: 232, oursFar: "-0.730", theirsFar: "0.826") == "FAIL")   // sides differ
        #expect(try await verdict(ours: 55, theirs: 232, oursFar: "-0.730", theirsFar: "-0.730") == "PASS")  // light bar
        #expect(try await verdict(ours: 55, theirs: 3, oursFar: "0.730", theirsFar: "0.000") == "NOT-SHOWN") // no system ink
        #expect(try await verdict(ours: 55, theirs: 232, oursFar: "0.200", theirsFar: "0.826") == "NOT-SHOWN")
    }

    /// The words are kept in one place: the driver expects `MenuBarMark.spokenName` of each sample's symbol.
    @Test func theDriverExpectsTheSameWords() throws {
        let pairs = ["six-desks": "checkmark.circle", "sign-ins-off": "exclamationmark.circle",
            "waiting-for-login": "person.crop.circle.badge.questionmark", "locked": "lock.circle",
            "unreadable-list": "exclamationmark.triangle", "cant-reach": "wifi.slash", "not-set-up": "wrench.and.screwdriver",
            "still-checking": "ellipsis.circle", "no-workhorses": "plus.circle"]
        let driver = try file("scripts/ci/drive-menu-bar.sh")
        // Changed on purpose for look step 7 after the owner's look (issue 200): a sample whose Mac's line carries the
        // triangle says `MenuBarIcon.spokenName` with one such line, the same words for each of them.
        let attention = ["sign-ins-off", "waiting-for-login", "locked", "cant-reach", "not-set-up"]
        for (sample, symbol) in pairs where !attention.contains(sample) {
            #expect(driver.contains("        \(sample)) echo \"\(MenuBarMark.spokenName(for: symbol) ?? "")\" ;;"), "\(sample)") }
        let words = MenuBarIcon(symbol: "lock.circle", attention: 1).spokenName ?? ""
        #expect(driver.contains("        \(attention.joined(separator: " | "))) echo \"\(words)\" ;;"))
        for sample in attention {
            #expect(MenuBarIcon(symbol: pairs[sample] ?? "", attention: 1).spokenName == words, "\(sample)") }
        #if DEBUG
        for sample in attention {
            let menu = MenuModel.build(SampleMenu(rawValue: sample)?.gathered(change: 0) ?? [])
            #expect(menu.icon.attention == 1 && menu.symbol == pairs[sample], "\(sample)") }
        #endif
        #expect(Set(pairs.values) == Set(MenuBarMark.symbols)) }
}
