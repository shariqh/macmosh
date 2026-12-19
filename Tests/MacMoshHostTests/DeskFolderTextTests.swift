import Foundation
import Testing

/// A desk's folder reaches tmux's -c as the folder itself. tmux expands a start folder as a format (seen in this
/// suite with tmux 3.8), and in a format "'##' is replaced by a single '#'" and "the last line of a shell command's
/// output may be inserted using '#()'" (man tmux 3.8, FORMATS). Folder names with '#' in them must still be taken
/// as text: the desk's folder and its first pane's folder are the real folder, and no command in a name runs.
extension HostScriptTests {
@Suite struct DeskFolderTextTests {
    /// The file a "#(touch ...)" name would make if tmux ran it.
    private func marker(_ h: HostHarness) -> URL { h.home.appendingPathComponent("marker") }

    /// Names tmux would read as a format. The last holds a slash, so it is a few folders deep.
    private func oddNames(_ h: HostHarness) -> [String] {
        ["a#Sb", "x##y", "#{session_name}", "#(touch \(marker(h).path))"]
    }

    private func makeFolder(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    private func field(_ h: HostHarness, _ desk: String, _ format: String) -> String {
        h.tmux(["display-message", "-p", "-t", "=\(desk):", format]).stdout.trimmingCharacters(in: .newlines)
    }

    /// tmux reads a pane's folder from its process, which names the real folder (/private/var/... for the
    /// temporary home), so both sides are resolved with realpath(3).
    private func real(_ p: String) -> String {
        guard let r = realpath(p, nil) else { return p }
        defer { free(r) }
        return String(cString: r)
    }

    /// The desk's #{session_path} and its first pane's #{pane_current_path}, once the pane's folder is `folder`
    /// or after five seconds.
    private func paths(_ h: HostHarness, _ desk: String, _ folder: String) -> (session: String, pane: String) {
        try? waitFor(seconds: 5) { real(field(h, desk, "#{pane_current_path}")) == real(folder) }
        return (field(h, desk, "#{session_path}"), real(field(h, desk, "#{pane_current_path}")))
    }

    private func expectIn(_ h: HostHarness, _ desk: String, _ folder: String, _ step: String) {
        let seen = paths(h, desk, folder)
        #expect(seen.session == folder, "\(step) \(desk): session_path")
        #expect(seen.pane == real(folder), "\(step) \(desk): pane_current_path")
    }

    /// A "#()" job runs in the background (man tmux 3.8, FORMATS: "tmux does not wait for '#()' commands to
    /// finish"), so the marker is looked for after a wait.
    private func expectNoMarker(_ h: HostHarness) {
        Thread.sleep(forTimeInterval: 2)
        #expect(!FileManager.default.fileExists(atPath: marker(h).path), "a folder name ran a command")
    }

    @Test func deskNewTakesTheFolderAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for (i, name) in oddNames(h).enumerated() {
            let folder = h.home.path + "/" + name
            try makeFolder(folder)
            let r = h.run(["desk-new", "den\(i)", folder])
            #expect(r.exitCode == 0, "\(name): \(r.stderr)")
            expectIn(h, "den\(i)", folder, "desk-new")
        }
        expectNoMarker(h)
    }

    @Test func reopenAndAttachTakeTheFolderAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let names = oddNames(h)
        for (i, name) in names.enumerated() {
            try makeFolder(h.home.path + "/" + name)
            #expect(h.run(["desk-new", "den\(i)", h.home.path + "/" + name, "--permanent"]).exitCode == 0)
        }
        _ = h.tmux(["kill-server"])
        #expect(h.run(["start"]).exitCode == 0)
        for (i, name) in names.enumerated() { expectIn(h, "den\(i)", h.home.path + "/" + name, "reopen") }
        for (i, name) in names.enumerated() {
            _ = h.tmux(["kill-session", "-t", "=den\(i)"])
            #expect(h.run(["attach", "--dry-run", "den\(i)"]).exitCode == 0)
            expectIn(h, "den\(i)", h.home.path + "/" + name, "attach")
        }
        expectNoMarker(h)
    }

    /// A desk whose folder has gone opens in the nearest folder above it (respawn-pane -c).
    @Test func aMissingFolderOpensInTheNearestOneAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for (i, name) in oddNames(h).enumerated() {
            let parent = h.home.path + "/" + name
            try makeFolder(parent + "/gone")
            #expect(h.run(["desk-new", "den\(i)", parent + "/gone", "--permanent"]).exitCode == 0)
            _ = h.tmux(["kill-session", "-t", "=den\(i)"])
            try FileManager.default.removeItem(atPath: parent + "/gone")
            #expect(h.run(["attach", "--dry-run", "den\(i)"]).exitCode == 0)
            expectIn(h, "den\(i)", parent, "missing")
        }
        expectNoMarker(h)
    }

    /// A clone's desk opens in the parent folder (new-session -c and respawn-pane -c). A stand-in git notes the folder
    /// it runs in, which is respawn-pane's -c (the first window's program only changes folder after git), and the
    /// folder it was given; it fails, which leaves the pane in the parent folder.
    @Test func aCloneTakesTheParentFolderAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        let git = h.home.appendingPathComponent("fake-bin/git")
        try makeFolder(git.deletingLastPathComponent().path)
        try "#!/bin/bash\nprintf '%s\\t%s\\n' \"$(pwd -P)\" \"$4\" >> \"$HOME/git-folders.txt\"\nexit 1\n"
            .write(to: git, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path)
        h.setEnvironment("MACMOSH_GIT_PLACES", git.deletingLastPathComponent().path)
        _ = h.run(["start"])
        for (i, name) in oddNames(h).enumerated() {
            let parent = h.home.path + "/" + name
            let r = h.run(["desk-new", "den\(i)", parent + "/garden", "--clone", "file://\(h.home.path)/src/garden"])
            #expect(r.exitCode == 0, "\(name): \(r.stderr)")
            expectIn(h, "den\(i)", parent, "clone")
        }
        let wanted = oddNames(h).map { real(h.home.path + "/" + $0) + "\t" + h.home.path + "/" + $0 + "/garden\n" }.joined()
        let noted = { (try? String(contentsOf: h.home.appendingPathComponent("git-folders.txt"), encoding: .utf8)) ?? "" }
        try? waitFor(seconds: 10) { noted() == wanted }
        let seen = noted()
        #expect(seen == wanted)
        expectNoMarker(h)
    }

    private func windowIDs(_ h: HostHarness, _ desk: String) -> [String] {
        h.tmux(["list-windows", "-t", "=\(desk):", "-F", "#{window_id}"]).stdout.split(separator: "\n").map(String.init)
    }

    /// The folder the pane of `window` is in, once it is `folder` or after five seconds.
    private func windowFolder(_ h: HostHarness, _ window: String, _ folder: String) -> String {
        let read = { real(h.tmux(["display-message", "-p", "-t", window, "#{pane_current_path}"]).stdout
            .trimmingCharacters(in: .newlines)) }
        try? waitFor(seconds: 5) { read() == real(folder) }
        return read()
    }

    /// A window from window-new starts in the desk's folder (new-window -c).
    @Test func windowNewTakesTheFolderAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for (i, name) in oddNames(h).enumerated() {
            let folder = h.home.path + "/" + name
            try makeFolder(folder)
            #expect(h.run(["desk-new", "den\(i)", folder]).exitCode == 0)
            let first = windowIDs(h, "den\(i)")
            let r = h.run(["window-new", "den\(i)"])
            #expect(r.exitCode == 0, "\(name): \(r.stderr)")
            let added = try #require(windowIDs(h, "den\(i)").first { !first.contains($0) }, "\(name): no new window")
            #expect(windowFolder(h, added, folder) == real(folder), "window-new den\(i)")
        }
        expectNoMarker(h)
    }

    /// A window from attach --new-window starts in the desk's folder (new-window -c in the tab's attach).
    @Test func attachNewWindowTakesTheFolderAsText() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for (i, name) in oddNames(h).enumerated() {
            let folder = h.home.path + "/" + name
            try makeFolder(folder)
            #expect(h.run(["desk-new", "den\(i)", folder]).exitCode == 0)
            let first = windowIDs(h, "den\(i)")
            try h.startClient("new\(i)", ["/bin/bash", h.scriptURL.path, "attach", "--new-window", "den\(i)"])
            try waitFor(seconds: 10) { windowIDs(h, "den\(i)").count == first.count + 1 }
            let added = try #require(windowIDs(h, "den\(i)").first { !first.contains($0) }, "\(name): no new window")
            #expect(windowFolder(h, added, folder) == real(folder), "attach --new-window den\(i)")
        }
        expectNoMarker(h)
    }

    /// The other direction: ordinary names, spaces and a trailing ";" still reach tmux as they are.
    @Test func plainFoldersStillWork() throws {
        let h = try HostHarness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for (i, name) in ["Loft", "Attic and Den", "Shed;"].enumerated() {
            let folder = h.home.path + "/" + name
            try makeFolder(folder)
            #expect(h.run(["desk-new", "loft\(i)", folder]).exitCode == 0)
            expectIn(h, "loft\(i)", folder, "desk-new")
        }
    }
}
}
