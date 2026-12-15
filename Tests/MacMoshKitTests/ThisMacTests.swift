import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): the This Mac record, which is built in code and never saved,
/// and the saved list, which never holds it.
@Suite struct ThisMacTests {
    // MARK: The record

    @Test func theRecordIsBuiltInCode() {
        let mac = Workhorse.thisMac
        #expect(mac.id == "@this-mac")
        #expect(mac.name == "This Mac")
        #expect(mac.user == NSUserName())
        #expect(mac.mainAddress == "")
        #expect(mac.hostKey == "")
        #expect(mac.mode == .ssh)
        #expect(mac.isThisMac)
        #expect(Workhorse.isThisMac("@this-mac"))
        #expect(!Workhorse.isThisMac("this-mac"))
        #expect(!Workhorse.sample(id: "attic", name: "Attic").isThisMac)
    }

    @Test(arguments: ["This Mac", "@this-mac", "this mac", "@", ""])
    func makeIDNeverMakesTheReservedID(name: String) {
        #expect(Workhorse.makeID(from: name, existing: []) != ThisMac.id)
        #expect(Workhorse.makeID(from: name, existing: ["this-mac"]) != ThisMac.id)
    }

    @Test func aTabCanCarryTheReservedID() throws {
        let tab = try TabCommand(macmoshPath: "/Applications/MacMosh.app/Contents/MacOS/macmosh",
                                 arguments: ["connect", ThisMac.id, "Den"])
        #expect(tab.argv[2] == "@this-mac")
    }

    @Test func theRefusalIsOneSentence() {
        #expect(ThisMac.refusal == "MacMosh doesn't do that on This Mac.")
        #expect("\(ThisMacError.notOnThisMac)" == ThisMac.refusal)
    }

    // MARK: The saved list never holds it

    @Test func upsertLeavesItOutOfTheFile() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.upsert(.sample(id: "attic", name: "Attic"))
        try store.upsert(.thisMac)
        #expect(try store.load().map(\.id) == ["attic"])
        #expect(try !savedText(store).contains("@this-mac"))
    }

    @Test func saveLeavesItOutOfTheFile() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "attic", name: "Attic"), .thisMac, .sample(id: "loft", name: "Loft")])
        #expect(try store.load().map(\.id) == ["attic", "loft"])
        #expect(try !savedText(store).contains("@this-mac"))
        #expect(try String(contentsOf: store.paths.knownHostsFile, encoding: .utf8).split(separator: "\n").count == 2)
    }

    @Test func updateAndRemoveDoNotFindIt() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.upsert(.sample(id: "attic", name: "Attic"))
        #expect(throws: StoreError.notFound("@this-mac")) { try store.update(id: "@this-mac") { $0.paired = true } }
        #expect(throws: StoreError.notFound("@this-mac")) { try store.remove(id: "@this-mac") }
        #expect(try store.load().map(\.id) == ["attic"])
    }

    /// A file that holds the reserved id (written by hand, or by a build with a bug) is read without it,
    /// and the next save writes it out.
    @Test func loadAndFindSkipAFileThatHoldsIt() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try writeSaved(store, """
            {"version": 1, "workhorses": [
              {"id": "@this-mac", "name": "This Mac", "user": "alex", "mainAddress": "", "hostKey": ""},
              {"id": "attic", "name": "Attic", "user": "alex", "mainAddress": "192.168.1.20", "hostKey": "ssh-ed25519 AAAA"}
            ]}
            """)
        #expect(try store.load().map(\.id) == ["attic"])
        #expect(throws: StoreError.notFound("@this-mac")) { try store.find("@this-mac") }
        #expect(throws: StoreError.notFound("This Mac")) { try store.find("This Mac") }
        try store.update(id: "attic") { $0.paired = true }
        #expect(try !savedText(store).contains("@this-mac"))
    }

    // MARK: The file keeps its shape

    /// A list saved by today's app loads here, field for field.
    @Test func aListSavedByTodaysAppLoads() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try writeSaved(store, """
            {
              "version" : 1,
              "workhorses" : [
                {
                  "hostKey" : "ssh-ed25519 AAAA",
                  "id" : "attic",
                  "mainAddress" : "192.168.1.20",
                  "mode" : "tabs",
                  "name" : "Attic",
                  "paired" : true,
                  "powerChanges" : [

                  ],
                  "prediction" : "adaptive",
                  "user" : "alex"
                }
              ]
            }
            """)
        #expect(try store.load() == [.sample(id: "attic", name: "Attic", user: "alex", mainAddress: "192.168.1.20",
                                             hostKey: "ssh-ed25519 AAAA", paired: true, mode: .tabs)])
    }

    /// A list saved here loads in today's app, whose reader is the envelope below over the same record
    /// decoder; and it is byte for byte the file saved without This Mac.
    @Test func aListSavedHereLoadsInTodaysApp() throws {
        let attic = Workhorse.sample(id: "attic", name: "Attic", mainAddress: "192.168.1.20")
        let withIt = WorkhorseStore(paths: try temporaryPaths())
        try withIt.save([attic, .thisMac])
        let without = WorkhorseStore(paths: try temporaryPaths())
        try without.save([attic])
        let bytes = try Data(contentsOf: withIt.paths.workhorsesFile)
        #expect(bytes == (try Data(contentsOf: without.paths.workhorsesFile)))

        struct TodaysEnvelope: Decodable { var version: Int; var workhorses: [Workhorse] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let read = try decoder.decode(TodaysEnvelope.self, from: bytes)
        #expect(read.version == 1)
        #expect(read.workhorses == [attic])
        let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(object.keys) == ["version", "workhorses"])
    }

    // MARK: Helpers

    private func savedText(_ store: WorkhorseStore) throws -> String {
        try String(contentsOf: store.paths.workhorsesFile, encoding: .utf8)
    }

    private func writeSaved(_ store: WorkhorseStore, _ text: String) throws {
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.paths.workhorsesFile)
    }
}
