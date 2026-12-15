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

    /// `saved_state_steps` alone, taken out of drive-window.sh and run by bash with a stand-in for every function and
    /// tool it calls, so nothing is started, opened or ended. `quit` says whether the log has the first start's
    /// `app quitting` line; `window` whether the open finds a new process with one window and its `window opened`
    /// line. It returns the check's result lines and each command passed to `lim`.
    func savedStateSteps(quit: Bool, window: Bool) throws -> String {
        let script = try file("scripts/ci/drive-window.sh")
        let start = try #require(script.range(of: "\nsaved_state_steps() {\n"))
        let end = try #require(script.range(of: "\n}\n", range: start.upperBound..<script.endIndex))
        let stubs = """
            start_app() { return 0; }; moment() { echo 0; }; say() { :; }; app_state() { echo state; }; stop_app() { :; }
            exec 3>&1; lim() { echo "lim $*" >&3; return 0; }; alive() { return 1; }; sleep() { SECONDS=$((SECONDS + 100)); }
            wait_log() { \(quit ? "return 0" : "return 1"); }; mktemp() { echo /nonexistent; }; pgrep() { :; }
            applog() { \(window ? "echo 'window opened'" : ":"); }; windows() { echo 1; }; kill() { :; }; ps() { :; }
            opened_pid() { \(window ? "case \" $1 \" in *\" 4242 \"*) return 1 ;; esac; echo 4242" : "return 1"); }
            result() { echo "result $1 | $3"; }
            bundle_id=io.example.macmosh; APP=/nonexistent/MacMosh.app; app_pid=""; LOG=/dev/null

            """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-325-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let steps = folder.appendingPathComponent("steps.sh")
        try (stubs + script[script.index(after: start.lowerBound)..<end.upperBound] + "saved_state_steps check\n")
            .write(to: steps, atomically: true, encoding: .utf8)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = [steps.path]
        let pipe = Pipe()
        run.standardOutput = pipe
        try run.run()
        // As AppBundleTests' runBuildScript: steps that hang are stopped after 10 seconds and fail, instead of hanging the suite.
        let deadline = Date().addingTimeInterval(10)
        while run.isRunning {
            if Date() > deadline { run.terminate(); Issue.record("saved_state_steps ran past 10 seconds"); break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        run.waitUntilExit()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: out, as: UTF8.self) }

    /// Issue #325: with no `app quitting` line from the first start, no saved state is known, so the check is NOT-SHOWN
    /// and nothing is opened. With the line it goes on, and its PASS says the saved state was inferred, not seen.
    @Test func theSavedStateCheckCannotPassBlind() throws {
        let blind = try savedStateSteps(quit: false, window: true)
        #expect(blind.contains("lim 20 osascript") && !blind.contains("open -n"), "\(blind)")
        let results = blind.split(separator: "\n").filter { $0.hasPrefix("result ") }
        #expect(results.count == 1 && results.allSatisfy {
            $0.hasPrefix("result NOT-SHOWN | the first start ended within 10 s of a quit event, with no app quitting line") },
                "\(blind)")
        let seen = try savedStateSteps(quit: true, window: true)
        #expect(seen.contains("lim 20 open -n"), "\(seen)")
        let pass = try #require(seen.split(separator: "\n").first { $0.hasPrefix("result PASS | ") }, "\(seen)")
        #expect(pass.contains("the first start quit (log: app quitting)") && pass.contains("inferred"), "\(pass)")
        let fail = try savedStateSteps(quit: true, window: false)
        #expect(fail.contains("result FAIL | "), "\(fail)")
    }

    /// The driver's verdict for "the system recolours the mark", run as `drive-menu-bar.sh --verdict`.
    func verdict(ours ink: Int, theirs tink: Int, oursFar od: String, theirsFar td: String) throws -> String {
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = [repoRoot().appendingPathComponent("scripts/ci/drive-menu-bar.sh").path,
            "--verdict", String(ink), String(tink), od, td]
        let pipe = Pipe()
        run.standardOutput = pipe
        try run.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        run.waitUntilExit()
        return String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The check can fail for the fault it is there for. On the runners' dark bar (0.024) a mark the system left
    /// black is within bartool's 0.1 of the bar, so it has no ink at all: that is a FAIL, not NOT-SHOWN.
    @Test func theRecolourCheckFailsOnAMarkLeftBlack() throws {
        #expect(try verdict(ours: 0, theirs: 232, oursFar: "0.000", theirsFar: "0.826") == "FAIL")     // black, dark bar
        #expect(try verdict(ours: 55, theirs: 232, oursFar: "0.730", theirsFar: "0.826") == "PASS")    // recoloured, dark
        #expect(try verdict(ours: 55, theirs: 232, oursFar: "-0.730", theirsFar: "0.826") == "FAIL")   // sides differ
        #expect(try verdict(ours: 55, theirs: 232, oursFar: "-0.730", theirsFar: "-0.730") == "PASS")  // light bar
        #expect(try verdict(ours: 55, theirs: 3, oursFar: "0.730", theirsFar: "0.000") == "NOT-SHOWN") // no system ink
        #expect(try verdict(ours: 55, theirs: 232, oursFar: "0.200", theirsFar: "0.826") == "NOT-SHOWN")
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
