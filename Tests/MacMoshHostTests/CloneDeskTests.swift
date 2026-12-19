import Foundation
import Testing

/// `desk-new --clone` (issue #218, design sections 6 to 8), against a real git and no network: every repository is a
/// small one made inside the test's temporary home and cloned with a `file://` address. git reads no settings of the
/// test Mac: every `GIT_*` variable is dropped, `GIT_CONFIG_NOSYSTEM=1` and `GIT_CONFIG_GLOBAL=/dev/null` are set, and
/// HOME is the test's own.
extension HostScriptTests {
@Suite struct CloneDeskTests {
    /// A harness whose git is cut off from the test Mac's settings; the login agent stand-in starts the server.
    private func harness() throws -> HostHarness {
        let h = try HostHarness()
        h.removeEnvironment(prefix: "GIT_")
        h.setEnvironment("GIT_CONFIG_NOSYSTEM", "1")
        h.setEnvironment("GIT_CONFIG_GLOBAL", "/dev/null")
        try loginAgentStub(h)
        return h
    }

    private func loginAgentStub(_ h: HostHarness) throws {
        try h.stub("launchctl", script: """
            echo "$*" >> "$HOME/launchctl.log"
            if [ "$1" = "kickstart" ]; then "\(h.scriptURL.path)" start; fi
            exit 0
            """)
    }

    private func desksFile(_ h: HostHarness) -> String? {
        try? String(contentsOf: h.home.appendingPathComponent(".macmosh/desks.tsv"), encoding: .utf8)
    }

    private func hostLog(_ h: HostHarness) -> String {
        (try? String(contentsOf: h.home.appendingPathComponent(".macmosh/host.log"), encoding: .utf8)) ?? ""
    }

    private func exists(_ h: HostHarness, _ relative: String) -> Bool {
        FileManager.default.fileExists(atPath: h.home.appendingPathComponent(relative).path)
    }

    private func hasSession(_ h: HostHarness, _ name: String) -> Bool {
        h.tmux(["list-sessions", "-F", "#{session_name}"]).stdout.split(separator: "\n").contains { $0 == name }
    }

    private func makeExecutable(_ url: URL, _ body: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("#!/bin/bash\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// No git anywhere the script looks.
    private func noGit(_ h: HostHarness) throws {
        let empty = h.home.appendingPathComponent("empty-bin")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        h.setEnvironment("MACMOSH_GIT_PLACES", empty.path)
    }

    /// A stand-in for Apple's /usr/bin/git that only notes it ran, and a stand-in `xcode-select` with `body`.
    private func placeholder(_ h: HostHarness, xcodeSelect body: String, places: String? = nil) throws {
        let git = h.home.appendingPathComponent("fake-usr-bin/git")
        try makeExecutable(git, "echo ran >> \"$HOME/placeholder.log\"")
        h.setEnvironment("MACMOSH_GIT_PLACES", places ?? git.deletingLastPathComponent().path)
        h.setEnvironment("MACMOSH_GIT_PLACEHOLDER", git.path)
        try h.stub("xcode-select", script: body)
    }

    /// `<home>/src/garden`, a repository with one commit (a README holding "garden\n"), made with the test's own git
    /// settings only.
    @discardableResult
    static func makeRepository(_ h: HostHarness) throws -> URL {
        let repo = h.home.appendingPathComponent("src/garden")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try "garden\n".write(to: repo.appendingPathComponent("README"), atomically: true, encoding: .utf8)
        let base = ["-c", "init.defaultBranch=main", "-c", "user.name=alex", "-c", "user.email=alex@example.com", "-C", repo.path]
        for args in [["init", "-q"], ["add", "README"], ["commit", "-q", "-m", "garden"]] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = base + args
            p.environment = ["HOME": h.home.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1",
                             "GIT_CONFIG_GLOBAL": "/dev/null"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw HarnessError.timedOut }
        }
        return repo
    }

    private func repositoryAddress(_ h: HostHarness) -> String { "file://" + h.home.appendingPathComponent("src/garden").path }

    // MARK: - Task 3: the checks, the exit codes, the parent folder and git

    @Test(arguments: ["", "https://example.com/alex/my garden.git", "--upload-pack=x", "ext::sh", "fd::3",
                      "http://example.com/a/garden.git", "example.com:alex/garden.git", "ssh://-oProxyCommand=x/garden",
                      "/Users/alex/src/garden.git", "file://example.com/srv/garden.git"])
    func everyRefusedAddressIsBadInputAndMakesNothing(_ address: String) throws {
        let h = try harness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", address])
        #expect(r.exitCode == 6, "\(r.stderr)")
        #expect(r.stderr.hasPrefix("macmosh-host: a repository address "), "\(r.stderr)")
        if !address.isEmpty { #expect(!r.stderr.contains(address)) }
        #expect(!(desksFile(h) ?? "").contains("garden\t"))
        #expect(!exists(h, "Development/garden") && !exists(h, "Development"))
        #expect(hostLog(h).contains("refused: bad address"))
    }

    @Test func aTokenAddressIsRefusedAndWrittenNowhere() throws {   // Review Focus 2
        let h = try harness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", "https://alex:tok3n@example.com/alex/garden.git"])
        #expect(r.exitCode == 6)
        #expect(r.stderr == "macmosh-host: a repository address can't hold a user name or a password\n")
        for text in [r.stderr, r.stdout, desksFile(h) ?? "", hostLog(h)] { #expect(!text.contains("tok3n")) }
        let ssh = h.run(["desk-new", "garden", "~/Development/garden", "--clone", "ssh://alex:secr3t@example.com/garden.git"])
        #expect(ssh.exitCode == 6 && ssh.stderr == "macmosh-host: a repository address can't hold a user name or a password\n")
        #expect(!hostLog(h).contains("secr3t"))
    }

    @Test func theScriptRefusesWhatTheFormWouldHaveTrimmed() throws {   // Review Focus 1
        let h = try harness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        for address in ["git@example.com:alex/garden.git\n", " git@example.com:alex/garden.git", "git@example.com:alex/gar\u{7F}den.git"] {
            let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", address])
            #expect(r.exitCode == 6)
            #expect(r.stderr == "macmosh-host: a repository address can't contain a space or a control character\n")
        }
    }

    /// The script's reason for each verdict name of the shared table. It has one reason for a user name in an
    /// https address and a password in an ssh one.
    private static let reasons: [String: String] = [
        "pasteFirst": "can't be empty", "invisible": "can't contain a space or a control character",
        "leadingDash": "can't start with -", "dashedPart": "can't have a user or host that starts with -",
        "shape": "must start with https://, ssh:// or file://, or be user@host:path",
        "userInHTTPS": "can't hold a user name or a password", "passwordInSSH": "can't hold a user name or a password",
    ]

    /// The locales the table is run in. The script's rule reads bytes under LC_ALL=C whatever its caller's locale;
    /// before it did, U+2185 counted as a port digit in en_US.UTF-8 (which ConnectPlanner sets when the local one
    /// isn't UTF-8), fullwidth digits in ja_JP.UTF-8, and a two-byte locale hid an '@' or ':' inside a character.
    private static let locales = ["C", "en_US.UTF-8", "ja_JP.UTF-8", "ar_SA.UTF-8", "hi_IN.UTF-8", "zh_CN.UTF-8",
                                  "ja_JP.SJIS", "ja_JP.eucJP", "zh_CN.GBK"]

    /// Every row of the table the app's rule is tested on too (RepositoryAddressTests):
    /// `Tests/MacMoshKitTests/Fixtures/address/repository-addresses.txt`, in each locale macOS has of `locales`.
    @Test func theScriptsAddressRuleMatchesTheDesign() throws {
        let h = try harness(); defer { h.cleanUp() }
        try noGit(h)   // a good address then stops at git (exit 9), after the address rule passed
        _ = h.run(["start"])
        let table = HostHarness.repoRoot().appendingPathComponent("Tests/MacMoshKitTests/Fixtures/address/repository-addresses.txt")
        let rows = addressRows(try String(contentsOf: table, encoding: .utf8))
        #expect(rows.count >= 60)
        let locales = Self.locales.filter { $0 == "C" || FileManager.default.fileExists(atPath: "/usr/share/locale/\($0)") }
        #expect(locales.contains("en_US.UTF-8") && locales.contains("ja_JP.SJIS"))
        for locale in locales {
            h.setEnvironment("LC_ALL", locale)
            for row in rows {
                let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", row.address])
                if row.verdict == "accepted" {
                    #expect(r.exitCode == 9, "\(locale), line \(row.line): \(r.stderr)")
                } else {
                    let reason = Self.reasons[row.verdict]
                    #expect(reason != nil, "line \(row.line): no verdict called \(row.verdict)")
                    #expect(r.exitCode == 6 && r.stderr == "macmosh-host: a repository address \(reason ?? "")\n",
                            "\(locale), line \(row.line): \(r.stderr)")
                }
            }
        }
    }

    /// The shared table's rows: verdict, a tab, the address with `\u{hex}` decoded; a row with no tab is the empty
    /// address. RepositoryAddressTests (MacMoshKitTests) has the same reader, since the targets share no code.
    private func addressRows(_ text: String) -> [(line: Int, verdict: String, address: String)] {
        var rows: [(line: Int, verdict: String, address: String)] = []
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if raw.isEmpty || raw.hasPrefix("#") { continue }
            #expect(raw.unicodeScalars.allSatisfy { $0 == "\t" || (0x20...0x7E).contains($0.value) }, "line \(index + 1)")
            let fields = raw.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            var address = String.UnicodeScalarView()
            var rest = fields.count > 1 ? fields[1].unicodeScalars[...] : Substring.UnicodeScalarView()
            while let first = rest.first {
                if first == "\\", rest.dropFirst().starts(with: "u{".unicodeScalars),
                   let close = rest.firstIndex(of: "}"),
                   let value = UInt32(String(String.UnicodeScalarView(rest[rest.index(rest.startIndex, offsetBy: 3)..<close])), radix: 16),
                   let scalar = Unicode.Scalar(value) {
                    address.append(scalar)
                    rest = rest[rest.index(after: close)...]
                } else {
                    #expect(first != "\\", "line \(index + 1): a backslash that isn't \\u{hex}")
                    address.append(first)
                    rest = rest.dropFirst()
                }
            }
            rows.append((index + 1, String(fields[0]), String(address)))
        }
        return rows
    }

    @Test func cloneCantGoWithACommandOrKeep() throws {
        let h = try harness(); defer { h.cleanUp() }
        let command = h.run(["desk-new", "garden", "~/Development/garden", "--clone", "git@example.com:alex/garden.git", "--command", "ls"])
        #expect(command.exitCode == 2 && command.stderr == "macmosh-host: --clone can't be used with --command or --keep\n")
        let keep = h.run(["desk-new", "garden", "~/Development/garden", "--keep", "--clone", "git@example.com:alex/garden.git"])
        #expect(keep.exitCode == 2 && keep.stderr == "macmosh-host: --clone can't be used with --command or --keep\n")
        let last = h.run(["desk-new", "garden", "~/Development/garden", "--clone"])
        #expect(last.exitCode == 2 && last.stderr == "macmosh-host: --clone needs a value\n")
    }

    @Test func aFolderThatIsThereIsExitEight() throws {
        let h = try harness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        let target = h.home.appendingPathComponent("Development/garden")
        let line = "macmosh-host: the folder \(h.home.path)/Development/garden is already there; a clone needs a new folder\n"
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let folder = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(folder.exitCode == 8 && folder.stderr == line, "\(folder.stderr)")
        try FileManager.default.removeItem(at: target)
        try "x".write(to: target, atomically: true, encoding: .utf8)
        let file = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(file.exitCode == 8 && file.stderr == line)
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createSymbolicLink(atPath: target.path, withDestinationPath: h.home.appendingPathComponent("nowhere").path)
        let link = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(link.exitCode == 8 && link.stderr == line)
        #expect(desksFile(h) == nil && !hasSession(h, "garden"))
        #expect(hostLog(h).contains("refused: folder is already there"))
    }

    @Test func noGitIsExitNineBeforeAnythingIsMade() throws {
        let h = try harness(); defer { h.cleanUp() }
        try noGit(h)
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 9 && r.stderr == "macmosh-host: git isn't installed\n")
        #expect(!exists(h, "Development") && desksFile(h) == nil && !hasSession(h, "garden"))
        #expect(hostLog(h).contains("refused: no git"))
    }

    @Test func thePlaceholderGitDoesNotCount() throws {   // Review Focus 5
        let failing = try harness(); defer { failing.cleanUp() }
        try placeholder(failing, xcodeSelect: "exit 2")
        _ = failing.run(["start"])
        #expect(failing.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(failing)]).exitCode == 9)
        #expect(!exists(failing, "placeholder.log"))

        let missing = try harness(); defer { missing.cleanUp() }
        try placeholder(missing, xcodeSelect: "echo \"$HOME/fake-dev\"")
        _ = missing.run(["start"])
        #expect(missing.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(missing)]).exitCode == 9)
        #expect(!exists(missing, "placeholder.log"))

        let real = try harness(); defer { real.cleanUp() }
        try FileManager.default.createDirectory(at: real.home.appendingPathComponent("dev"), withIntermediateDirectories: true)
        try placeholder(real, xcodeSelect: "echo \"$HOME/dev\"")
        _ = real.run(["start"])
        let made = real.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(real)])
        #expect(made.exitCode == 0, "\(made.stderr)")
    }

    @Test func aHomebrewGitCountsWhenThePlaceholderDoesNot() throws {   // Review Focus 5
        let h = try harness(); defer { h.cleanUp() }
        let brew = h.home.appendingPathComponent("fake-brew-bin/git")
        try makeExecutable(brew, "exit 1")
        try placeholder(h, xcodeSelect: "exit 2",
                        places: h.home.appendingPathComponent("fake-usr-bin").path + " " + brew.deletingLastPathComponent().path)
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 0, "\(r.stderr)")
        #expect(!exists(h, "placeholder.log"))
    }

    @Test func theParentFolderIsMadeWhenMissing() throws {   // Review Focus 4
        let h = try harness(); defer { h.cleanUp() }
        try Self.makeRepository(h)
        _ = h.run(["start"])
        #expect(!exists(h, "Development"))
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 0, "\(r.stderr)")
        var isFolder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: h.home.appendingPathComponent("Development").path, isDirectory: &isFolder) && isFolder.boolValue)
        #expect(desksFile(h) == "garden\t1\t0\t0\t\(h.home.path)/Development/garden\t\n")
        let path = h.tmux(["display-message", "-p", "-t", "=garden:", "#{session_path}"]).stdout
        #expect(path.trimmingCharacters(in: .newlines) == h.home.path + "/Development")
        #expect(hostLog(h).contains("created garden with a clone") && !hostLog(h).contains("file://"))
    }

    @Test func aParentThatCantBeMadeIsExitOne() throws {   // Planner's choice: the one failure of mkdir a test can cause
        let h = try harness(); defer { h.cleanUp() }
        try Self.makeRepository(h)
        try "x".write(to: h.home.appendingPathComponent("plain"), atomically: true, encoding: .utf8)
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/plain/sub/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 1)
        #expect(r.stderr == "macmosh-host: could not make the folder \(h.home.path)/plain/sub\n")
        #expect(!(desksFile(h) ?? "").contains("garden\t") && !hasSession(h, "garden"))
    }

    @Test func theFolderLosesTrailingSlashesAndRefusesDotParts() throws {   // Planner's choice
        let h = try harness(); defer { h.cleanUp() }
        try Self.makeRepository(h)
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "garden", "~/Development/garden/", "--clone", repositoryAddress(h)]).exitCode == 0)
        #expect(desksFile(h) == "garden\t1\t0\t0\t\(h.home.path)/Development/garden\t\n")

        let fresh = try harness(); defer { fresh.cleanUp() }
        try Self.makeRepository(fresh)
        _ = fresh.run(["start"])
        for folder in ["~/Development/../garden", "~/Development/./garden", "~/Development/.."] {
            let r = fresh.run(["desk-new", "garden", folder, "--clone", repositoryAddress(fresh)])
            #expect(r.exitCode == 6 && r.stderr == "macmosh-host: the folder can't have . or .. as one of its parts\n", "\(folder)")
        }
        #expect(!exists(fresh, "Development") && !exists(fresh, "garden") && desksFile(fresh) == nil)
        #expect(hostLog(fresh).contains("refused: dot in folder"))
    }

    @Test func aTakenNameIsStillSeven() throws {
        let h = try harness(); defer { h.cleanUp() }
        try Self.makeRepository(h)
        let elsewhere = h.home.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "garden", elsewhere.path]).exitCode == 0)
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 7 && r.stderr == "macmosh-host: the desk garden already exists\n")
        #expect(!exists(h, "Development/garden") && !exists(h, "Development"))
    }

    // MARK: - Task 4: the first window's program, and a desk whose folder is missing

    private func screen(_ h: HostHarness, _ desk: String) -> String {
        h.tmux(["capture-pane", "-p", "-J", "-S", "-200", "-t", "=\(desk):"]).stdout
    }

    private func paneField(_ h: HostHarness, _ desk: String, _ format: String) -> String {
        h.tmux(["display-message", "-p", "-t", "=\(desk):", format]).stdout.trimmingCharacters(in: .newlines)
    }

    /// True when the desk's pane is in `path`. tmux reads the pane's folder from the process, which names the real
    /// folder (/private/var/... for the temporary home), so both sides are resolved with realpath(3).
    private func paneIsIn(_ h: HostHarness, _ desk: String, _ path: String) -> Bool {
        func real(_ p: String) -> String {
            guard let r = realpath(p, nil) else { return p }
            defer { free(r) }
            return String(cString: r)
        }
        return real(paneField(h, desk, "#{pane_current_path}")) == real(path)
    }

    /// True when the pane's own process is a login shell: its command line starts with a dash (`ps -o command=`).
    private func loginShellRuns(_ h: HostHarness, _ desk: String) -> Bool {
        let pid = paneField(h, desk, "#{pane_pid}")
        guard !pid.isEmpty else { return false }
        let p = Process()
        let out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-o", "command=", "-p", pid]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).hasPrefix("-")
    }

    /// A stand-in git, found first because MACMOSH_GIT_PLACES names only its folder.
    private func fakeGit(_ h: HostHarness, _ body: String) throws {
        let git = h.home.appendingPathComponent("fake-bin/git")
        try makeExecutable(git, body)
        h.setEnvironment("MACMOSH_GIT_PLACES", git.deletingLastPathComponent().path)
    }

    /// Makes the desk garden from the test's repository and waits for the clone to finish.
    private func clonedDesk(_ h: HostHarness) throws {
        try Self.makeRepository(h)
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--reopen", "--window-name", "garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 0, "\(r.stderr)")
        let readme = h.home.appendingPathComponent("Development/garden/README")
        try waitShowing(h, "garden") { (try? String(contentsOf: readme, encoding: .utf8)) == "garden\n" }
        // MacMosh says nothing when the clone worked (the owner's rule of 1 December 2026): the script's log is how a
        // test knows the clone ended.
        try waitShowing(h, "garden") { hostLog(h).contains("first-window\tclone finished") }
    }

    /// Waits up to 90 seconds: the first git a fresh CI runner starts can be slow (one wait of 30 seconds timed out on
    /// macOS 26 while later clones in the same run took a second). On a timeout the desk's screen goes into the record.
    private func waitShowing(_ h: HostHarness, _ desk: String, _ condition: () -> Bool) throws {
        do {
            try waitFor(seconds: 90, condition)
        } catch {
            Issue.record(Comment(rawValue: "timed out; the screen of \(desk):\n\(screen(h, desk))\nhost.log:\n\(hostLog(h))"))
            throw error
        }
    }

    @Test func theCloneRunsInTheFirstWindowAndLeavesAPromptInTheFolder() throws {
        let h = try harness(); defer { h.cleanUp() }
        try clonedDesk(h)
        let folder = h.home.path + "/Development/garden"
        // git's own words are on the window, and MacMosh's two lines around the clone are gone.
        #expect(screen(h, "garden").contains("Cloning into"))
        #expect(!screen(h, "garden").contains("MacMosh:") && !hostLog(h).contains(repositoryAddress(h)))
        // The window's program replaced itself with a login shell: the pane's process is now named with bash's
        // "exec -l" dash ("-zsh", or "-bash" where SHELL is bash, as on CI's runners), no longer "first-window".
        try waitFor(seconds: 30) { paneIsIn(h, "garden", folder) && loginShellRuns(h, "garden") }
        #expect(paneField(h, "garden", "#{window_name}") == "garden")
        #expect(desksFile(h) == "garden\t1\t0\t0\t\(folder)\t\n")
        try waitFor(seconds: 10) { hostLog(h).contains("first-window\tclone finished") }
        #expect(!hostLog(h).contains("src/garden"))
    }

    /// Issue #291: the clone's desk is made in the parent folder, but a window from window-new or attach --new-window
    /// starts in the cloned folder.
    @Test func newWindowsStartInTheClonedFolder() throws {
        let h = try harness(); defer { h.cleanUp() }
        try clonedDesk(h)
        let folder = h.home.path + "/Development/garden"
        func windows() -> [String] {
            h.tmux(["list-windows", "-t", "=garden:", "-F", "#{window_id}"]).stdout.split(separator: "\n").map(String.init)
        }
        func folderOf(_ window: String) -> String {
            h.tmux(["display-message", "-p", "-t", window, "#{pane_current_path}"]).stdout.trimmingCharacters(in: .newlines)
        }
        func isIn(_ window: String) -> Bool {
            let path = folderOf(window)
            guard let a = realpath(path, nil), let b = realpath(folder, nil) else { return false }
            defer { free(a); free(b) }
            return String(cString: a) == String(cString: b)
        }
        let first = windows()
        #expect(h.run(["window-new", "garden"]).exitCode == 0)
        try h.startClient("new", ["/bin/bash", h.scriptURL.path, "attach", "--new-window", "garden"])
        try waitFor(seconds: 30) { windows().count == first.count + 2 }
        let added = windows().filter { !first.contains($0) }
        #expect(added.count == 2)
        for window in added {
            try? waitFor(seconds: 10) { isIn(window) }
            #expect(isIn(window), "\(window) is in \(folderOf(window))")
        }
    }

    @Test func theCloneIsNotRunAgainAfterARestart() throws {
        let h = try harness(); defer { h.cleanUp() }
        try clonedDesk(h)
        _ = h.tmux(["kill-server"])
        _ = h.run(["start"])
        try waitFor(seconds: 30) { hasSession(h, "garden") }
        Thread.sleep(forTimeInterval: 1)
        #expect(!screen(h, "garden").contains("Cloning into"))
        #expect(paneIsIn(h, "garden", h.home.path + "/Development/garden"))
        let p = Process()
        let out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", h.home.path + "/Development/garden", "rev-list", "--count", "HEAD"]
        p.environment = ["HOME": h.home.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
        p.standardOutput = out
        try p.run(); p.waitUntilExit()
        #expect(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "1\n")
    }

    /// A clone of a repository that is not there: git's words, MacMosh's two lines, and a shell in the parent.
    private func failedDesk(_ h: HostHarness) throws {
        _ = h.run(["start"])
        let missing = "file://" + h.home.appendingPathComponent("src/missing").path
        #expect(h.run(["desk-new", "garden", "~/Development/garden", "--clone", missing]).exitCode == 0)
        // One MacMosh line, what to do next, after git's own words; the line about the exit code is gone.
        try waitShowing(h, "garden") {
            screen(h, "garden").contains("MacMosh: this window is in ~/Development. To try again, run: git clone \(missing) garden")
        }
        #expect(screen(h, "garden").contains("fatal:") && !screen(h, "garden").contains("didn't finish"))
        #expect(screen(h, "garden").components(separatedBy: "MacMosh:").count == 2)
    }

    @Test func aFailedCloneLeavesAShellInTheParentWithGitsWords() throws {
        let h = try harness(); defer { h.cleanUp() }
        try failedDesk(h)
        Thread.sleep(forTimeInterval: 2)
        #expect(hasSession(h, "garden"))
        try waitFor(seconds: 10) { paneIsIn(h, "garden", h.home.path + "/Development") }
        #expect(hostLog(h).contains("clone failed: exit 128") && !hostLog(h).contains("src/missing"))
    }

    @Test func aDeskWhoseFolderIsMissingOpensInTheNearestFolderAndSaysSo() throws {
        let h = try harness(); defer { h.cleanUp() }
        try failedDesk(h)
        _ = h.tmux(["kill-server"])
        _ = h.run(["start"])
        try waitFor(seconds: 30) {
            screen(h, "garden").contains("MacMosh: the folder ~/Development/garden is missing, so this desk opened in ~/Development.")
        }
        try waitFor(seconds: 10) { paneIsIn(h, "garden", h.home.path + "/Development") }
        #expect(hostLog(h).contains("folder is gone, using the nearest folder that is there"))
        #expect(hostLog(h).contains("first-window\tfolder missing"))
    }

    @Test func aDeskWithACommandAndAMissingFolderKeepsTodaysWayApartFromTheFolder() throws {
        let h = try harness(); defer { h.cleanUp() }
        let x = h.home.appendingPathComponent("w/x")
        try FileManager.default.createDirectory(at: x, withIntermediateDirectories: true)
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "typed", x.path, "--command", "echo hi > typed.txt"]).exitCode == 0)
        try waitFor(seconds: 10) { FileManager.default.fileExists(atPath: x.appendingPathComponent("typed.txt").path) }
        try FileManager.default.moveItem(at: x, to: h.home.appendingPathComponent("gone-x"))
        _ = h.tmux(["kill-server"])
        _ = h.run(["start"])
        try waitFor(seconds: 30) { exists(h, "w/typed.txt") }
        #expect(!screen(h, "typed").contains("MacMosh: the folder"))
    }

    @Test func ctrlCDuringTheCloneLeavesAShellInTheParent() throws {   // Review Focus 3
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "trap 'exit 130' INT; echo stand-in clone; sleep 30")
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)]).exitCode == 0)
        try waitFor(seconds: 30) { screen(h, "garden").contains("stand-in clone") }
        _ = h.tmux(["send-keys", "-t", "=garden:", "C-c"])
        try waitFor(seconds: 30) { screen(h, "garden").contains("To try again, run: git clone") }   // the one line after a failed clone; the host log has the exit code
        try waitFor(seconds: 10) { hostLog(h).contains("clone failed: exit 130") }
        #expect(hasSession(h, "garden"))
        try waitFor(seconds: 10) { paneIsIn(h, "garden", h.home.path + "/Development") }
    }

    /// Ctrl-\ (QUIT) during the clone stops git, not the first window's program, so the desk stays.
    @Test func ctrlBackslashDuringTheCloneLeavesAShellInTheParent() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "trap 'exit 131' QUIT; echo stand-in clone; sleep 30")
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)]).exitCode == 0)
        try waitFor(seconds: 30) { screen(h, "garden").contains("stand-in clone") }
        _ = h.tmux(["send-keys", "-t", "=garden:", "C-\\"])
        try waitFor(seconds: 30) { screen(h, "garden").contains("To try again, run: git clone") }   // the one line after a failed clone; the host log has the exit code
        try waitFor(seconds: 10) { hostLog(h).contains("clone failed: exit 131") }
        #expect(hasSession(h, "garden"))
        try waitFor(seconds: 10) { paneIsIn(h, "garden", h.home.path + "/Development") }
    }

    /// tmux reads a trailing ";" as the end of a command, even in an argument of its own (man tmux 3.8: "a trailing
    /// semicolon is also interpreted as a command separator"), so the script escapes it. An address ending in ";",
    /// folders ending in ";" or "\;", and a parent folder ending in ";" reach git exactly as the desk list records them.
    @Test func aTrailingSemicolonReachesGitAsSent() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "printf '%s\\t%s\\n' \"$3\" \"$4\" >> \"$HOME/git-args.tsv\"; exit 1")
        _ = h.run(["start"])
        let home = h.home.path
        let cases = [("a", "~/Development/a", "file://\(home)/src/g;", "\(home)/Development/a"),
                     ("b", "~/Development/b;", "file://\(home)/src/g", "\(home)/Development/b;"),
                     ("c", "~/Development/c\\;", "file://\(home)/src/g", "\(home)/Development/c\\;"),
                     ("d", "~/Dev;/d", "file://\(home)/src/g", "\(home)/Dev;/d")]
        for (name, typed, address, folder) in cases {
            let r = h.run(["desk-new", name, typed, "--clone", address])
            #expect(r.exitCode == 0, "\(name): \(r.stderr)")
            try waitFor(seconds: 30) {
                (try? String(contentsOf: h.home.appendingPathComponent("git-args.tsv"), encoding: .utf8))?
                    .contains("\(address)\t\(folder)\n") == true
            }
            let line = desksFile(h)?.split(separator: "\n").first { $0.hasPrefix("\(name)\t") }
            #expect(line?.contains("\t\(folder)\t") == true, "\(desksFile(h) ?? "")")
        }
    }

    /// The retry line writes a folder whose last part starts with - as ./<part>, so a copied line can't give git an option.
    @Test func theRetryLineNeverStartsTheFolderWithADash() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "exit 1")
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "dash", "~/Development/--upload-pack=touch", "--clone", repositoryAddress(h)]).exitCode == 0)
        try waitFor(seconds: 30) { screen(h, "dash").contains("To try again, run: git clone \(repositoryAddress(h)) ./--upload-pack=touch") }
    }

    @Test func gitOnlyGetsTheAllowedTransports() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "echo \"allow=$GIT_ALLOW_PROTOCOL args=$*\"; exit 1")
        _ = h.run(["start"])
        #expect(h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)]).exitCode == 0)
        try waitFor(seconds: 30) {
            screen(h, "garden").contains("allow=https:ssh:file args=clone -- \(repositoryAddress(h)) \(h.home.path)/Development/garden")
        }
    }

    /// tmux's respawn-pane runs the program and its arguments with no shell (design section 14): an address with
    /// characters a shell would read reaches git exactly as sent.
    @Test func theAddressReachesGitWithNoShellInBetween() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "printf 'arg=[%s]\\n' \"$3\"; exit 1")
        _ = h.run(["start"])
        let odd = "file://" + h.home.path + "/src/g$HOME;'x\"`id`$(id)"
        #expect(h.run(["desk-new", "garden", "~/Development/garden", "--clone", odd]).exitCode == 0)
        try waitFor(seconds: 30) { screen(h, "garden").contains("arg=[\(odd)]") }
        #expect(screen(h, "garden").contains("To try again, run: git clone '\(odd.replacingOccurrences(of: "'", with: "'\\''"))' garden"))
    }

    /// The design's unchecked fact: git honours GIT_ALLOW_PROTOCOL. The test Mac's own git, with no settings of its own,
    /// refuses a file:// clone when the list leaves file out, and makes it when the list is the script's.
    @Test func gitHonoursTheAllowList() throws {
        let h = try harness(); defer { h.cleanUp() }
        let repo = try Self.makeRepository(h)
        func clone(_ allowed: String, into folder: String) throws -> (Int32, String) {
            let p = Process()
            let err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["clone", "-q", "--", "file://" + repo.path, h.home.path + "/" + folder]
            p.environment = ["HOME": h.home.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1",
                             "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_ALLOW_PROTOCOL": allowed]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = err
            try p.run(); p.waitUntilExit()
            return (p.terminationStatus, String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        let refused = try clone("https:ssh", into: "refused")
        #expect(refused.0 != 0 && refused.1.contains("transport 'file' not allowed"), "\(refused.1)")
        #expect(!exists(h, "refused"))
        let allowed = try clone("https:ssh:file", into: "allowed")
        #expect(allowed.0 == 0 && exists(h, "allowed/README"), "\(allowed.1)")
    }

    // MARK: - What the phase 1 design left open: an answer typed into the first window, and a clone cut off part-way

    /// The script starts git with no redirection, so a program that asks for an answer reads it from the first
    /// window's terminal. The stand-in asks as a password prompt would; whether real git asks there is for the sitting
    /// at a real remote Mac (unverified here).
    @Test func aProgramInTheFirstWindowCanAskAndBeAnswered() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "printf 'Password: '; read -r answer; printf '%s\\n' \"$answer\" > \"$HOME/answered\"; mkdir -p \"$4\"; exit 0")
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 0, "\(r.stderr)")
        try waitShowing(h, "garden") { screen(h, "garden").contains("Password:") }
        _ = h.tmux(["send-keys", "-t", "=garden:", "-l", "--", "secret"])
        _ = h.tmux(["send-keys", "-t", "=garden:", "Enter"])
        let answered = h.home.appendingPathComponent("answered")
        try waitShowing(h, "garden") { (try? String(contentsOf: answered, encoding: .utf8)) == "secret\n" }
        // Exit 0 from the stand-in is what writes this line, and then the window's shell starts in the new folder.
        try waitShowing(h, "garden") { hostLog(h).contains("first-window\tclone finished") }
        try waitFor(seconds: 30) { paneIsIn(h, "garden", h.home.path + "/Development/garden") }
        #expect(!hostLog(h).contains("secret") && !(desksFile(h) ?? "").contains("secret"))
    }

    /// A clone cut off by the desk server's end (a restart, or the remote Mac going down): here the stand-in leaves a
    /// half-made folder. The desk comes back in that folder, and the clone is not run again. The stand-in writes one
    /// file into the folder and then waits; `exec` keeps its process number (`man bash`, `exec`: "If command is
    /// specified, it replaces the shell. No new process is created."), so the test can see whether it outlives the
    /// server. What real git leaves behind when cut off is for the sitting (unverified here).
    @Test func aCloneCutOffPartWayComesBackInTheHalfMadeFolder() throws {
        let h = try harness(); defer { h.cleanUp() }
        try fakeGit(h, "echo run >> \"$HOME/git-runs\"; echo $$ > \"$HOME/git-pid\"; mkdir -p \"$4\"; echo x > \"$4/half\"; exec sleep 60")
        _ = h.run(["start"])
        let r = h.run(["desk-new", "garden", "~/Development/garden", "--reopen", "--window-name", "garden", "--clone", repositoryAddress(h)])
        #expect(r.exitCode == 0, "\(r.stderr)")
        try waitFor(seconds: 30) { exists(h, "Development/garden/half") }
        let pidText = try String(contentsOf: h.home.appendingPathComponent("git-pid"), encoding: .utf8)
        let pid = try #require(pid_t(pidText.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(pid > 1)
        _ = h.tmux(["kill-server"])
        _ = h.run(["start"])
        try waitFor(seconds: 30) { hasSession(h, "garden") }
        try waitFor(seconds: 30) { paneIsIn(h, "garden", h.home.path + "/Development/garden") }
        Thread.sleep(forTimeInterval: 1)
        #expect(exists(h, "Development/garden/half"))
        let runs = try String(contentsOf: h.home.appendingPathComponent("git-runs"), encoding: .utf8)
        #expect(runs == "run\n", "the clone ran again: \(runs)")
        // Comment 2 of #218 says nothing was left running after a clone that finished. This asks the same of one that
        // was cut off: whether tmux's kill-server ends the pane's program is unverified, and this check is the run.
        try waitFor(seconds: 10) { kill(pid, 0) != 0 }
    }

    @Test func firstWindowChecksTheAddressItself() throws {
        let h = try harness(); defer { h.cleanUp() }
        _ = h.run(["start"])
        _ = h.tmux(["new-session", "-d", "-s", "byhand", "-c", h.home.path, h.scriptURL.path, "first-window", "clone", "\(h.home.path)/x", "fd::3"])
        try waitFor(seconds: 30) {
            screen(h, "byhand").contains("MacMosh: that address can't be cloned: must start with https://, ssh:// or file://, or be user@host:path.")
        }
        Thread.sleep(forTimeInterval: 1)
        #expect(hasSession(h, "byhand") && !exists(h, "x"))
    }

    @Test func firstWindowWithAnotherShapeIsAUsageError() throws {
        let h = try harness(); defer { h.cleanUp() }
        #expect(h.run(["first-window"]).exitCode == 2)
        let r = h.run(["first-window", "clone", "/x"])
        #expect(r.exitCode == 2 && r.stderr == "macmosh-host: usage: first-window clone <folder> <address> | missing <folder>\n")
        #expect(!h.run([]).stderr.contains("first-window"))
    }
}
}
