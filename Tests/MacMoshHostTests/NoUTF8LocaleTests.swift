import Foundation
import Testing

extension HostScriptTests {
/// Issue #243: the script called with no UTF-8 locale. The MacMosh app runs ssh with the environment macOS gives an app,
/// which has no LANG, LC_ALL or LC_CTYPE, so none is passed on and the script's tmux client is not a UTF-8 one. tmux
/// then prints a tab in a `-F` format as `_` (seen with tmux 3.8: `@0_Den`), and every lookup that splits tmux's
/// lines at a tab finds nothing. A terminal tab passes its UTF-8 LANG on, so `macmosh desk new` worked where the
/// window's New desk failed with "could not create the desk".
///
/// man tmux (3.8), -u: "Write UTF-8 output to the terminal even if the first environment variable of LC_ALL,
/// LC_CTYPE, or LANG that is set does not contain "UTF-8" or "UTF8"."
@Suite struct NoUTF8LocaleTests {
    private func desksFile(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)) ?? ""
    }

    private func windows(_ h: HostHarness, _ session: String) -> [String] {
        h.tmux(["list-windows", "-t", session + ":", "-F", "#{window_id}|#{window_name}"]).stdout
            .split(separator: "\n").map(String.init)
    }

    /// A harness with its desk server up and ~/Development/Den there. It still has the test Mac's locale: a test
    /// calls `dropLocale` itself, when it wants the calls that follow to have none.
    private func harness() throws -> HostHarness {
        let h = try HostHarness()
        // Once the server is up, a failure here would leave it running, so the harness is cleaned up first.
        do {
            _ = h.run(["start"])
            try FileManager.default.createDirectory(at: h.home.appendingPathComponent("Development/Den"),
                                                    withIntermediateDirectories: true)
        } catch {
            h.cleanUp()
            throw error
        }
        return h
    }

    private func dropLocale(_ h: HostHarness) {
        h.removeEnvironment(prefix: "LC_")
        h.removeEnvironment(prefix: "LANG")
    }

    /// The window's New desk call for a folder picked from ~/Development, its first window named after the desk.
    @Test func newDeskWithItsFirstWindowNamedIsMade() throws {
        let h = try harness(); defer { h.cleanUp() }
        dropLocale(h)
        let r = h.run(["desk-new", "Den", "~/Development/Den", "--reopen", "--window-name", "Den"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(windows(h, "Den").map { $0.split(separator: "|").last.map(String.init) } == ["Den"])
        #expect(desksFile(h).hasPrefix("Den\t1\t0\t0\t"), "\(desksFile(h))")
    }

    /// A name an open desk has is refused with exit 7, and that desk keeps its line in the desk list.
    @Test func aTakenNameIsRefusedAndTheOpenDeskKeepsItsDefinition() throws {
        let h = try harness(); defer { h.cleanUp() }
        #expect(h.run(["desk-new", "Den", "~/Development/Den"]).exitCode == 0)
        dropLocale(h)
        let r = h.run(["desk-new", "Den", "~/Development/Den", "--no-reopen"])
        #expect(r.exitCode == 7, "\(r.stderr)")
        #expect(desksFile(h).hasPrefix("Den\t1\t0\t0\t"), "\(desksFile(h))")
    }

    /// Before the fix, closing a desk for good reported success, dropped its line from the desk list and left its
    /// tmux session running, because the lookup of the session came back empty.
    @Test func aDeskRemovedWithKillIsGoneFromTheListAndFromTheServer() throws {
        let h = try harness(); defer { h.cleanUp() }
        #expect(h.run(["desk-new", "Den", "~/Development/Den"]).exitCode == 0)
        #expect(h.tmux(["has-session", "-t", "=Den"]).exitCode == 0)
        dropLocale(h)
        let r = h.run(["desk-remove", "Den", "--kill"])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(!desksFile(h).contains("Den\t"), "\(desksFile(h))")
        #expect(h.tmux(["has-session", "-t", "=Den"]).exitCode != 0, "the session Den is still on the server")
    }

    /// Naming a window and renaming a desk, as the window's sheets do.
    @Test func aWindowIsNamedAndADeskRenamed() throws {
        let h = try harness(); defer { h.cleanUp() }
        #expect(h.run(["desk-new", "Den", "~/Development/Den"]).exitCode == 0)
        let window = try #require(windows(h, "Den").first?.split(separator: "|").first.map(String.init))
        dropLocale(h)
        let named = h.run(["window-name", "Den", window, "logs"])
        #expect(named.exitCode == 0, "\(named.stderr)")
        #expect(windows(h, "Den") == ["\(window)|logs"])
        let renamed = h.run(["desk-rename", "Den", "Attic"])
        #expect(renamed.exitCode == 0, "\(renamed.stderr)")
        #expect(desksFile(h).hasPrefix("Attic\t"), "\(desksFile(h))")
    }
}
}
