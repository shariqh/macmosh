import Foundation
import Testing
@testable import MacMoshKit

/// `Workhorse.system` (issue #225, design section 1): the kind of machine, taken from a report that has the
/// `system` record. Optional, so a file saved before it existed still loads, and a machine with no kind is
/// written exactly as before. (A Mac whose report has the record gets `darwin` saved; that is not tested here.)
@Suite struct WorkhorseSystemTests {
    /// `workhorses.json` as the store wrote it before the field existed: one Mac with every other field, one
    /// with only what pairing fills.
    private static let fileSavedBefore = #"""
    {
      "version" : 1,
      "workhorses" : [
        {
          "arch" : "arm64",
          "homeAddress" : "192.168.1.20",
          "homePrefix" : 24,
          "hostKey" : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly",
          "id" : "attic",
          "lastDeskCommand" : "claude --continue",
          "lastKeyAccepted" : "2026-12-01T10:00:00Z",
          "lastSeen" : "2026-12-01T10:05:00Z",
          "localName" : "attic.local",
          "mainAddress" : "attic",
          "mode" : "mosh",
          "name" : "Attic",
          "osVersion" : "27.3",
          "paired" : true,
          "powerChanges" : [
            "pmset -a sleep 0"
          ],
          "prediction" : "adaptive",
          "projectsFolder" : "~\/Development",
          "user" : "alex"
        },
        {
          "hostKey" : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly",
          "id" : "spare",
          "mainAddress" : "spare",
          "mode" : "tabs",
          "name" : "Spare",
          "paired" : false,
          "powerChanges" : [

          ],
          "prediction" : "never",
          "user" : "alex"
        }
      ]
    }
    """#

    @Test func aFileSavedBeforeTheFieldLoadsAsAMac() throws {
        let json = #"{"id":"attic","name":"Attic","user":"alex","mainAddress":"attic","hostKey":"ssh-ed25519 AAAA"}"#
        let w = try JSONDecoder().decode(Workhorse.self, from: Data(json.utf8))
        #expect(w.system == nil)
        #expect(!w.isLinux)

        let store = WorkhorseStore(paths: try temporaryPaths())
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try Data(Self.fileSavedBefore.utf8).write(to: store.paths.workhorsesFile)
        let list = try store.load()
        #expect(list.map(\.id) == ["attic", "spare"])
        #expect(list.allSatisfy { $0.system == nil && !$0.isLinux })
    }

    @Test func theKindIsSavedAndReadBack() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "shed", name: "Shed", system: MachineSystem.linux)])
        let w = try #require(try store.load().first)
        #expect(w.system == "linux")
        #expect(w.isLinux)
        let text = try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)
        #expect(text.contains(#""system" : "linux""#))
    }

    @Test func aMacsKindIsNotALinuxServer() {
        #expect(!Workhorse.sample(system: MachineSystem.darwin).isLinux)
        #expect(!Workhorse.sample(system: nil).isLinux)
        #expect(!Workhorse.sample(system: "bsd").isLinux)
        #expect(MachineSystem.isLinux("linux"))
        #expect(!MachineSystem.isLinux("Linux"))
        #expect(!MachineSystem.isLinux(nil))
    }

    @Test func noKindIsNotWrittenAtAll() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "attic", name: "Attic")])
        let text = try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)
        #expect(!text.contains("system"))
    }

    @Test func aMacsFileIsWrittenByteForByteAsBefore() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try Data(Self.fileSavedBefore.utf8).write(to: store.paths.workhorsesFile)
        try store.save(try store.load())
        let written = try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)
        #expect(written == Self.fileSavedBefore)
    }
}
