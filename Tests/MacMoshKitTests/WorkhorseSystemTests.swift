import Foundation
import Testing
@testable import MacMoshKit

/// A record as MacMosh 1.1.2 saved it: no `system` field.
private let savedBefore = """
{
  "version" : 1,
  "workhorses" : [
    {
      "arch" : "arm64",
      "hostKey" : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly",
      "id" : "attic",
      "mainAddress" : "192.168.1.20",
      "mode" : "mosh",
      "name" : "Attic",
      "osVersion" : "27.3",
      "paired" : true,
      "powerChanges" : [],
      "prediction" : "adaptive",
      "user" : "alex"
    }
  ]
}
"""

/// What MacMosh 1.1.2 reads a saved record with, written out field by field: the five it requires and every
/// other field it reads if present. A key this list doesn't name is skipped, as JSONDecoder skips any key a type
/// doesn't ask for. If this list and `Workhorse` drift, the test below says so.
private struct RecordAt112: Decodable {
    var id, name, user, mainAddress, hostKey: String
    var homeAddress: String?
    var homePrefix: Int?
    var localName: String?
    var paired: Bool?
    var mode: ConnectionMode?
    var prediction: Prediction?
    var projectsFolder, identityFile, osVersion, arch: String?
    var lastSeen, lastKeyAccepted: Date?
    var powerChanges: [String]?
    var lastDeskCommand: String?
}

private struct FileAt112: Decodable {
    var version: Int
    var workhorses: [RecordAt112]
}

/// The machine's kind, saved with the workhorse (issue #225, design section 1). nil and `darwin` mean a Mac.
@Suite struct WorkhorseSystemTests {
    private func write(_ text: String, to paths: Paths) throws {
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: paths.workhorsesFile)
    }

    @Test func aListSavedBeforeLoadsAsAMac() throws {
        let paths = try temporaryPaths()
        try write(savedBefore, to: paths)
        let w = try #require(try WorkhorseStore(paths: paths).load().first)
        #expect(w.system == nil)
        #expect(!w.isLinux)
        #expect(w.name == "Attic" && w.osVersion == "27.3" && w.paired)
    }

    @Test func theKindIsSavedAndReadBack() throws {
        let paths = try temporaryPaths()
        let store = WorkhorseStore(paths: paths)
        var shed = Workhorse.sample(id: "shed", name: "Shed", mainAddress: "192.168.1.20")
        shed.system = "linux"
        try store.save([shed, .sample(id: "attic", name: "Attic")])
        let loaded = try store.load()
        #expect(loaded.map(\.system) == ["linux", nil])
        #expect(loaded.map(\.isLinux) == [true, false])
    }

    @Test func aMacWithNoKindIsSavedWithoutTheField() throws {
        // A Mac's saved record keeps the shape 1.1.2 writes: no new key at all.
        let paths = try temporaryPaths()
        try WorkhorseStore(paths: paths).save([.sample(id: "attic", name: "Attic")])
        let text = try String(contentsOf: paths.workhorsesFile, encoding: .utf8)
        #expect(!text.contains("\"system\""))
    }

    @Test func aListSavedNowLoadsInMacMosh112() throws {
        let paths = try temporaryPaths()
        var shed = Workhorse.sample(id: "shed", name: "Shed", mainAddress: "192.168.1.20")
        shed.system = "linux"
        try WorkhorseStore(paths: paths).save([shed, .sample(id: "attic", name: "Attic")])
        let data = try Data(contentsOf: paths.workhorsesFile)
        #expect(String(decoding: data, as: UTF8.self).contains("\"system\" : \"linux\""))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(FileAt112.self, from: data)
        // 1.1.2 refuses a file whose version is above 1 (`StoreError.newerVersion`).
        #expect(file.version == 1)
        #expect(file.workhorses.map(\.id) == ["shed", "attic"])
        #expect(file.workhorses.map(\.name) == ["Shed", "Attic"])
    }

    @Test func theOldReaderNamesEveryFieldButTheKind() throws {
        // Keeps RecordAt112 honest: the keys a full record is saved with are its keys plus `system`.
        var full = Workhorse.sample(id: "shed", name: "Shed", homeAddress: "192.168.1.20", homePrefix: 24,
                                    localName: "shed.local", projectsFolder: "~/Development",
                                    identityFile: "~/.ssh/other", osVersion: "24.04", arch: "x86_64",
                                    lastSeen: Date(timeIntervalSince1970: 1_800_000_000),
                                    lastKeyAccepted: Date(timeIntervalSince1970: 1_800_000_000),
                                    powerChanges: ["pmset -a sleep 0"])
        full.lastDeskCommand = "make"
        full.system = "linux"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try #require(try JSONSerialization.jsonObject(with: encoder.encode(full)) as? [String: Any])
        let oldKeys = ["id", "name", "user", "mainAddress", "hostKey", "homeAddress", "homePrefix", "localName",
                       "paired", "mode", "prediction", "projectsFolder", "identityFile", "osVersion", "arch",
                       "lastSeen", "lastKeyAccepted", "powerChanges", "lastDeskCommand"]
        #expect(object.keys.sorted() == (oldKeys + ["system"]).sorted())
    }

    @Test func onlyLinuxIsAServer() {
        for (system, linux) in [(nil, false), ("darwin", false), ("linux", true), ("freebsd", false)] as [(String?, Bool)] {
            var w = Workhorse.sample()
            w.system = system
            #expect(w.isLinux == linux, "\(system ?? "nil")")
        }
    }

    @Test func aServerCannotBeUnlockedOverSSH() {
        var w = Workhorse.sample(osVersion: "27.3", arch: "arm64")
        #expect(w.canUnlockOverSSH)
        w.system = "darwin"
        #expect(w.canUnlockOverSSH)
        w.system = "linux"
        #expect(!w.canUnlockOverSSH)
    }
}
