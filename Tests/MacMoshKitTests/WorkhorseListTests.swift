import Foundation
import Testing
@testable import MacMoshKit

/// Desks on the Mac you sit at (issue #136): the saved list plus This Mac, when it is on.
@Suite struct WorkhorseListTests {
    private func store(hostHome: Bool = true) throws -> WorkhorseStore {
        var paths = try temporaryPaths()
        if !hostHome { paths.hostHome = nil }
        let store = WorkhorseStore(paths: paths)
        try store.save([.sample(id: "attic", name: "Attic"), .sample(id: "loft", name: "Loft")])
        return store
    }

    // MARK: load

    @Test func loadWithoutThisMacIsTheSavedList() throws {
        #expect(try WorkhorseList.load(store(), includeThisMac: false).map(\.id) == ["attic", "loft"])
    }

    @Test func loadWithThisMacPutsItLast() throws {
        let list = try WorkhorseList.load(store(), includeThisMac: true)
        #expect(list.map(\.id) == ["attic", "loft", "@this-mac"])
        #expect(list.last == .thisMac)
    }

    @Test func loadWithThisMacOnAnEmptyListIsThisMacAlone() throws {
        let empty = WorkhorseStore(paths: try temporaryPaths())
        #expect(try WorkhorseList.load(empty, includeThisMac: true) == [.thisMac])
    }

    @Test func loadNeverIncludesThisMacWithoutAHostFolder() throws {
        #expect(try WorkhorseList.load(store(hostHome: false), includeThisMac: true).map(\.id) == ["attic", "loft"])
    }

    @Test func loadPassesOnAStoreError() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try FileManager.default.createDirectory(at: store.paths.supportDir, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: store.paths.workhorsesFile)
        #expect(throws: StoreError.self) { try WorkhorseList.load(store, includeThisMac: true) }
    }

    // MARK: find

    @Test(arguments: ["@this-mac", "This Mac", "this mac", "THIS MAC"])
    func findsThisMacByItsIdOrName(given: String) throws {
        #expect(try WorkhorseList.find(store(), includeThisMac: true, given) == .thisMac)
    }

    @Test(arguments: ["@this-mac", "This Mac"])
    func doesNotFindThisMacWhenItIsOff(given: String) throws {
        let store = try store()
        #expect(throws: StoreError.notFound(given)) { try WorkhorseList.find(store, includeThisMac: false, given) }
    }

    @Test(arguments: ["@this-mac", "This Mac"])
    func neverFindsThisMacWithoutAHostFolder(given: String) throws {
        let store = try store(hostHome: false)
        #expect(throws: StoreError.notFound(given)) { try WorkhorseList.find(store, includeThisMac: true, given) }
    }

    @Test(arguments: [false, true])
    func findsASavedMacAsTheStoreDoes(includeThisMac: Bool) throws {
        let store = try store()
        #expect(try WorkhorseList.find(store, includeThisMac: includeThisMac, "attic").id == "attic")
        #expect(try WorkhorseList.find(store, includeThisMac: includeThisMac, "loft").id == "loft")
        #expect(throws: StoreError.notFound("Shed")) { try WorkhorseList.find(store, includeThisMac: includeThisMac, "Shed") }
    }

    /// A remote Mac saved before This Mac existed may already be called "This Mac". It is still found by its
    /// own id and by its name; This Mac is then found by its reserved id.
    @Test func aSavedMacCalledThisMacIsStillFound() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "this-mac", name: "This Mac", mainAddress: "192.168.1.20")])
        #expect(try WorkhorseList.find(store, includeThisMac: true, "this-mac").mainAddress == "192.168.1.20")
        #expect(try WorkhorseList.find(store, includeThisMac: true, "This Mac").mainAddress == "192.168.1.20")
        #expect(try WorkhorseList.find(store, includeThisMac: true, "@this-mac") == .thisMac)
    }

    @Test func findPassesOnAnAmbiguousName() throws {
        let store = WorkhorseStore(paths: try temporaryPaths())
        try store.save([.sample(id: "den", name: "Den"), .sample(id: "den-2", name: "den")])
        #expect(throws: StoreError.ambiguous("Den")) { try WorkhorseList.find(store, includeThisMac: true, "Den") }
    }
}
