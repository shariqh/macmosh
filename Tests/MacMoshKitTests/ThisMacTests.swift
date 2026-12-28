import Foundation
import Testing
@testable import MacMoshKit

/// The built-in record for the Mac you sit at, the list that can hold it, and the store that never saves it (#136).
/// Every test works in its own temporary folders.
@Suite struct ThisMacTests {
    /// A store holding Attic and Spare, in that order.
    private func storeWithAtticAndSpare(_ paths: Paths) throws -> WorkhorseStore {
        let store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", name: "Attic"), .sample(id: "spare", name: "Spare")])
        return store
    }

    private func isNotFound(_ body: () throws -> Workhorse) -> Bool {
        do { _ = try body(); return false } catch let error as StoreError {
            if case .notFound = error { return true }
            return false
        } catch { return false }
    }

    @Test func theRecordIsBuiltInCode() {
        let m = Workhorse.thisMac(user: "alex")
        #expect(m.id == "@this-mac" && m.name == "This Mac" && m.user == "alex" && m.mainAddress == ""
                && m.hostKey == "" && m.mode == .ssh && m.isThisMac)
        #expect(!m.paired && m.projectsFolder == nil && m.lastDeskCommand == nil)
        #expect(!Workhorse.sample(id: "attic").isThisMac)
        #expect(Workhorse.makeID(from: "@this-mac", existing: []) != "@this-mac")
        #expect(TabCommand.isSafe("@this-mac"))   // the tab line accepts the id (Terminal/TabCommand.swift)
        #expect(ThisMac.refusal == "MacMosh doesn't do that on This Mac.")
    }

    @Test func theReservedNameIsThisMacInAnyCase() {
        #expect(ThisMac.isReservedName("This Mac"))
        #expect(ThisMac.isReservedName("this mac"))
        #expect(ThisMac.isReservedName("  THIS MAC \n"))
        #expect(!ThisMac.isReservedName("This Mac 2"))
        #expect(!ThisMac.isReservedName("Attic"))
    }

    @Test func theListAddsThisMacLastOnlyWhenAsked() throws {
        let store = try storeWithAtticAndSpare(try temporaryPaths())
        #expect(try WorkhorseList.load(store, includeThisMac: false).map(\.id) == ["attic", "spare"])
        #expect(try WorkhorseList.load(store, includeThisMac: true).map(\.id) == ["attic", "spare", "@this-mac"])
    }

    @Test func withNoHostHomeThisMacIsNeverListed() throws {
        let t = try temporaryPaths()
        let store = try storeWithAtticAndSpare(Paths(supportDir: t.supportDir, sshDir: t.sshDir, hostHome: nil))
        #expect(try WorkhorseList.load(store, includeThisMac: true).map(\.id) == ["attic", "spare"])
        #expect(isNotFound { try WorkhorseList.find(store, includeThisMac: true, "@this-mac") })
        #expect(isNotFound { try WorkhorseList.find(store, includeThisMac: true, "This Mac") })
    }

    @Test func findMatchesTheIdThenTheSavedListThenTheName() throws {
        let store = try storeWithAtticAndSpare(try temporaryPaths())
        #expect(try WorkhorseList.find(store, includeThisMac: true, "@this-mac").isThisMac)
        #expect(try WorkhorseList.find(store, includeThisMac: true, "This Mac").isThisMac)
        #expect(try WorkhorseList.find(store, includeThisMac: true, "this mac").isThisMac)
        #expect(try WorkhorseList.find(store, includeThisMac: true, "attic").id == "attic")
        #expect(try WorkhorseList.find(store, includeThisMac: true, "Spare").id == "spare")
    }

    @Test func aRemoteMacNamedThisMacIsFoundFirstByName() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "this-mac", name: "This Mac")])
        #expect(try WorkhorseList.find(store, includeThisMac: true, "This Mac").id == "this-mac")
        #expect(try WorkhorseList.find(store, includeThisMac: true, "this-mac").id == "this-mac")
        #expect(try WorkhorseList.find(store, includeThisMac: true, "@this-mac").isThisMac)
    }

    @Test func thisMacIsNeverFoundWhenNotIncluded() throws {
        let store = try storeWithAtticAndSpare(try temporaryPaths())
        #expect(isNotFound { try WorkhorseList.find(store, includeThisMac: false, "@this-mac") })
        #expect(isNotFound { try WorkhorseList.find(store, includeThisMac: false, "This Mac") })
        #expect(try WorkhorseList.find(store, includeThisMac: false, "attic").id == "attic")
    }

    @Test func theIdStillWorksWithADamagedList() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.paths.workhorsesFile)
        #expect(try WorkhorseList.find(store, includeThisMac: true, "@this-mac").isThisMac)
        let error = #expect(throws: StoreError.self) {
            try WorkhorseList.find(store, includeThisMac: true, "This Mac")
        }
        guard case .unreadable = error else { Issue.record("expected unreadable, got \(String(describing: error))"); return }
    }

    @Test func theStoreNeverWritesTheReservedId() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        let attic = Workhorse.sample(id: "attic", name: "Attic")
        var thisMac = Workhorse.thisMac(user: "alex")
        thisMac.hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly"
        try store.upsert(thisMac)
        try store.save([attic, thisMac])
        try store.upsert(thisMac)
        #expect(throws: StoreError.notFound("@this-mac")) { try store.update(id: "@this-mac") { $0.name = "Den" } }
        #expect(throws: StoreError.notFound("@this-mac")) { try store.remove(id: "@this-mac") }
        let saved = try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)
        let pinned = try String(contentsOf: store.paths.knownHostsFile, encoding: .utf8)
        #expect(!saved.contains("@this-mac") && !pinned.contains("@this-mac"))
        #expect(try store.load().map(\.id) == ["attic"])
    }

    @Test func theStoreSkipsTheReservedIdInAFile() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true)
        let record = { (id: String, name: String) in
            """
            {"id": "\(id)", "name": "\(name)", "user": "alex", "mainAddress": "192.168.1.20",
             "hostKey": "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly"}
            """
        }
        let file = "{\"version\": 1, \"workhorses\": [\(record("attic", "Attic")), \(record("@this-mac", "Den"))]}"
        try Data(file.utf8).write(to: store.paths.workhorsesFile)
        #expect(try store.load().map(\.id) == ["attic"])
        #expect(isNotFound { try store.find("@this-mac") })
        #expect(isNotFound { try store.find("Den") })
        try store.update(id: "attic") { $0.paired = true }   // writes both files from the list as read
        let pinned = try String(contentsOf: store.paths.knownHostsFile, encoding: .utf8)
        #expect(pinned.contains("macmosh-attic ") && !pinned.contains("@this-mac"))
        #expect(!(try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)).contains("@this-mac"))
    }

    /// Question 5 (d): a command given a Mac's name (`connect`, `desk`, `desks`, `folders`, `status <name>`) always
    /// finds This Mac, so a tab opened before the box was unticked still works; `status` and `list` with no name
    /// follow the box.
    @Test func theCommandLineFollowsQuestion5d() throws {
        let store = try storeWithAtticAndSpare(try temporaryPaths())
        #expect(WorkhorseList.forCommand(store, named: true))
        #expect(!WorkhorseList.forCommand(store, named: false))
        try store.updateSettings { $0.desksOnThisMac = true }
        #expect(WorkhorseList.forCommand(store, named: true))
        #expect(WorkhorseList.forCommand(store, named: false))
        try store.updateSettings { $0.desksOnThisMac = false }
        #expect(!WorkhorseList.forCommand(store, named: false))
    }

    /// The app's list follows the box, read each time it is loaded.
    @Test func theAppsListFollowsTheBox() throws {
        let store = try storeWithAtticAndSpare(try temporaryPaths())
        #expect(try WorkhorseList.loadFollowingTheBox(store).map(\.id) == ["attic", "spare"])
        try store.updateSettings { $0.desksOnThisMac = true }
        #expect(try WorkhorseList.loadFollowingTheBox(store).map(\.id) == ["attic", "spare", "@this-mac"])
    }

    @Test func theListLineForThisMacIsItsNameAndId() {
        let text = StatusFormat.listText([.thisMac(user: "alex")])
        #expect(text == "This Mac (@this-mac)\n")
        #expect(text.contains("This Mac (@this-mac)"))
        #expect(!text.contains("alex@"))
        // A remote Mac's line is as before.
        #expect(StatusFormat.listText([.sample(id: "attic", name: "Attic", mainAddress: "192.168.1.20")])
                == "Attic (attic) · alex@192.168.1.20 · paired\n")
    }
}
