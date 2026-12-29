import Foundation
import Testing
@testable import MacMoshKit

@Suite struct ModelTests {
    @Test(arguments: ["website", "a_b-1", String(repeating: "a", count: 64)])
    func acceptsDeskName(_ s: String) { #expect(DeskName(s)?.value == s) }

    @Test(arguments: ["", "a b", "a/b", "é", "a;b", "a\nb", String(repeating: "a", count: 65)])
    func rejectsDeskName(_ s: String) { #expect(DeskName(s) == nil) }

    @Test func deskNameIsCheckedWhenDecoded() throws {
        let good = try JSONDecoder().decode([DeskName].self, from: Data(#"["web"]"#.utf8))
        #expect(good.first?.value == "web")
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([DeskName].self, from: Data(#"["a b"]"#.utf8))
        }
    }

    @Test func idsAreSlugsAndUnique() {
        #expect(Workhorse.makeID(from: "MacBook Pro", existing: []) == "macbook-pro")
        #expect(Workhorse.makeID(from: "MacBook Pro", existing: ["macbook-pro"]) == "macbook-pro-2")
        #expect(Workhorse.makeID(from: "MacBook Pro", existing: ["macbook-pro", "macbook-pro-2"]) == "macbook-pro-3")
        #expect(Workhorse.makeID(from: "!!!", existing: []) == "mac")
        #expect(Workhorse.makeID(from: "  Café  Mac--Mini ", existing: []) == "cafe-mac-mini")
    }

    @Test func hostKeyAliasIsPrefixedWithTheId() {
        #expect(Workhorse.sample(id: "mbp").hostKeyAlias == "macmosh-mbp")
    }

    @Test func decodesAFileThatLacksOptionalFieldsAndDefaults() throws {
        let json = #"{"id":"mbp","name":"MacBook Pro","user":"alex","mainAddress":"workhorse","hostKey":"ssh-ed25519 AAAA"}"#
        let w = try JSONDecoder().decode(Workhorse.self, from: Data(json.utf8))
        #expect(w.id == "mbp")
        #expect(w.mode == .mosh)
        #expect(w.prediction == .adaptive)
        #expect(w.paired == false)
        #expect(w.powerChanges == [])
        #expect(w.homeAddress == nil && w.homePrefix == nil && w.localName == nil)
        #expect(w.projectsFolder == nil && w.identityFile == nil)
        #expect(w.osVersion == nil && w.arch == nil && w.lastSeen == nil && w.lastKeyAccepted == nil)
    }

    @Test func ignoresFieldsAddedByALaterVersion() throws {
        let json = #"{"id":"mbp","name":"M","user":"alex","mainAddress":"workhorse","hostKey":"k","futureField":[1,2]}"#
        #expect(try JSONDecoder().decode(Workhorse.self, from: Data(json.utf8)).id == "mbp")
    }

    @Test func missingRequiredFieldIsAnError() {
        let json = #"{"id":"mbp","name":"M","user":"alex","hostKey":"k"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Workhorse.self, from: Data(json.utf8))
        }
    }

    @Test func settingsDecodeWithoutATerminal() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(s.terminal == nil)
    }

    @Test func anOldSettingsFileMeansOn() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"terminal":"iterm2"}"#.utf8))
        #expect(old.terminal == .iterm2)
        #expect(old.checksForUpdates == nil)
        #expect(old.checksAutomatically)
        let written = try JSONEncoder().encode(AppSettings(terminal: .iterm2))
        #expect(!String(decoding: written, as: UTF8.self).contains("checksForUpdates"))
        #expect(AppSettings(checksForUpdates: false).checksAutomatically == false)
        #expect(AppSettings(checksForUpdates: true).checksAutomatically)
    }

    @Test func anAbsentMenuBarKeyMeansOn() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"terminal":"iterm2"}"#.utf8))
        #expect(old.showsInMenuBar == nil)
        #expect(old.inMenuBar)
        let off = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(AppSettings(showsInMenuBar: false)))
        #expect(off.showsInMenuBar == false)
        #expect(!off.inMenuBar)
        let written = try JSONEncoder().encode(AppSettings())
        #expect(!String(decoding: written, as: UTF8.self).contains("showsInMenuBar"))
    }

    /// Design rule 16: an older copy drops the key the same way, because the model keeps only the keys it knows.
    @Test func unknownKeysAreNotKept() throws {
        let decoded = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"terminal":"iterm2","showsInMenuBar":false,"later":true}"#.utf8))
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any]
        #expect(object?.keys.sorted() == ["showsInMenuBar", "terminal"])
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(decoded))
        #expect(decoded.showsInMenuBar == false)
        #expect(again.showsInMenuBar == false)
    }

    /// The M follows the file: a readable file holding false takes it away; a missing file shows it.
    @Test func theMenuBarSettingIsReadFromTheStore() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        #expect(AppSettings.inMenuBar(in: store))
        try store.saveSettings(AppSettings(showsInMenuBar: false))
        #expect(!AppSettings.inMenuBar(in: store))
    }

    // MARK: Desks on this Mac (#136, design 5 (c) and 5 (e))

    @Test func anAbsentDesksKeyMeansOff() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"terminal":"iterm2"}"#.utf8))
        #expect(old.desksOnThisMac == nil)
        #expect(old.thisMacProjectsFolder == nil && old.thisMacLastDeskCommand == nil)
        let written = String(decoding: try JSONEncoder().encode(AppSettings()), as: UTF8.self)
        #expect(!written.contains("desksOnThisMac") && !written.contains("thisMac"))
        let store = WorkhorseStore(paths: try temporaryPaths())
        #expect(!AppSettings.desksOnThisMac(in: store))
        try store.saveSettings(AppSettings(terminal: .iterm2))
        #expect(!AppSettings.desksOnThisMac(in: store))
    }

    @Test func anUnreadableSettingsFileMeansOff() throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try Data(#"{"desksOnThisMac":tru"#.utf8).write(to: paths.settingsFile)
        let store = WorkhorseStore(paths: paths)
        #expect(throws: StoreError.self) { try store.loadSettings() }
        #expect(!AppSettings.desksOnThisMac(in: store))
    }

    @Test func theDesksKeyIsSavedAndReadBack() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        let saved = AppSettings(desksOnThisMac: true, thisMacProjectsFolder: "/Users/alex/Projects",
                                thisMacLastDeskCommand: "claude")
        try store.saveSettings(saved)
        #expect(try store.loadSettings() == saved)
        #expect(AppSettings.desksOnThisMac(in: store))
        try store.saveSettings(AppSettings(desksOnThisMac: false))
        #expect(try store.loadSettings().desksOnThisMac == false)
        #expect(!AppSettings.desksOnThisMac(in: store))
    }

    /// An older copy keeps only the keys it knows, so opening the file with it and saving loses all three: the
    /// box reads off again and This Mac forgets its folder and command (the documented downgrade cost).
    @Test func anOlderCopyDropsTheDesksKey() throws {
        struct OlderSettings: Codable { var terminal: TerminalApp?; var checksForUpdates: Bool?; var showsInMenuBar: Bool? }
        let file = try JSONEncoder().encode(AppSettings(terminal: .iterm2, desksOnThisMac: true,
                                                        thisMacProjectsFolder: "/Users/alex/Projects",
                                                        thisMacLastDeskCommand: "claude"))
        let older = try JSONDecoder().decode(OlderSettings.self, from: file)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as? [String: Any]
        #expect(object?.keys.sorted() == ["terminal"])
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(older))
        #expect(again == AppSettings(terminal: .iterm2))
        #expect(again.desksOnThisMac == nil)
    }

    @Test func updateSettingsChangesOnlyItsKey() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.saveSettings(AppSettings(terminal: .appleTerminal, showsInMenuBar: false))
        try store.updateSettings { $0.desksOnThisMac = true }
        #expect(try store.loadSettings()
                == AppSettings(terminal: .appleTerminal, showsInMenuBar: false, desksOnThisMac: true))
        try store.updateSettings { $0.thisMacProjectsFolder = "/Users/alex/Projects" }
        #expect(try store.loadSettings()
                == AppSettings(terminal: .appleTerminal, showsInMenuBar: false, desksOnThisMac: true,
                               thisMacProjectsFolder: "/Users/alex/Projects"))
        // A damaged file is refused, as `saveSettings` refuses it, and left as it was.
        let damaged = Data(#"{"terminal":"#.utf8)
        try damaged.write(to: store.paths.settingsFile)
        #expect(throws: StoreError.self) { try store.updateSettings { $0.desksOnThisMac = false } }
        #expect(try Data(contentsOf: store.paths.settingsFile) == damaged)
    }

    @Test func thisMacCarriesItsTwoKeys() throws {
        let settings = AppSettings(thisMacProjectsFolder: "/Users/alex/Projects", thisMacLastDeskCommand: "claude")
        #expect(Workhorse.thisMac(user: "alex", settings: settings).projectsFolder == "/Users/alex/Projects")
        #expect(Workhorse.thisMac(user: "alex", settings: settings).lastDeskCommand == "claude")
        #expect(Workhorse.thisMac(user: "alex").projectsFolder == nil)
        #expect(Workhorse.thisMac(user: "alex").lastDeskCommand == nil)
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.saveSettings(settings)
        let listed = try WorkhorseList.load(store, includeThisMac: true).last
        #expect(listed?.isThisMac == true)
        #expect(listed?.projectsFolder == "/Users/alex/Projects")
        #expect(listed?.lastDeskCommand == "claude")
        let found = try WorkhorseList.find(store, includeThisMac: true, Workhorse.thisMacID)
        #expect(found.projectsFolder == "/Users/alex/Projects" && found.lastDeskCommand == "claude")
    }

    /// The two keys live in settings.json, so the list's file format does not change.
    @Test func workhorsesFileVersionStaysOne() {
        #expect(WorkhorseStore.fileVersion == 1)
    }

    @Test func pathsAreBuiltFromTheTwoFolders() {
        let p = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"))
        #expect(p.workhorsesFile.path == "/x/Support/workhorses.json")
        #expect(p.settingsFile.path == "/x/Support/settings.json")
        #expect(p.knownHostsFile.path == "/x/Support/known_hosts")
        #expect(p.defaultIdentity.path == "/x/ssh/macmosh_ed25519")
        #expect(p.toolsDir.path == "/x/Support/Tools")
        #expect(p.toolsBinDir.path == "/x/Support/Tools/bin")
        #expect(p.toolsLicensesDir.path == "/x/Support/Tools/licenses")
    }

    @Test func theSupportFolderCanBeNamedByTheEnvironment() {
        let home = URL(fileURLWithPath: "/Users/alex")
        let normal = Paths.forHome(home, environment: [:])
        #expect(normal.supportDir.path == "/Users/alex/Library/Application Support/MacMosh")
        #expect(normal.sshDir.path == "/Users/alex/.ssh")
        let named = Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": "/tmp/macmosh-try"])
        #expect(named.supportDir.path == "/tmp/macmosh-try")
        #expect(named.sshDir.path == "/Users/alex/.ssh")       // only the support folder moves
        let empty = Paths.forHome(home, environment: ["MACMOSH_SUPPORT_DIR": ""])
        #expect(empty.supportDir.path == normal.supportDir.path)
    }
}
