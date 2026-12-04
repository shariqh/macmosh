import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateFeasibilityTests {
    /// A temporary folder with `Applications/MacMosh.app` made in it.
    struct Layout {
        var root: URL
        var folder: URL { root.appendingPathComponent("Applications") }
        var app: URL { folder.appendingPathComponent("MacMosh.app") }

        func remove() {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: root)
        }
    }

    func layout() throws -> Layout {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
        let layout = Layout(root: root)
        try FileManager.default.createDirectory(at: layout.app, withIntermediateDirectories: true)
        return layout
    }

    /// File facts for a plain, writable, own-user copy; a test changes the one it is about.
    var usual: FileFacts {
        FileFacts(volumeIsReadOnly: { _ in false }, volumeSupportsSwap: { _ in true }, ownerOf: { _ in getuid() },
                  me: getuid())
    }

    @Test func aTranslocatedCopyIsToldToMove() {
        let app = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppTranslocation/0A1B/d/MacMosh.app")
        for developerID in [true, false] {
            let feasibility = UpdateFeasibility(installedApp: app, signature: StubSignature(developerID: developerID),
                                                facts: usual)
            #expect(feasibility.check() == .moveToApplications)
        }
    }

    @Test func aReadOnlyVolumeIsToldToMove() throws {
        let layout = try layout()
        defer { layout.remove() }
        var facts = usual
        facts.volumeIsReadOnly = { _ in true }
        facts.ownerOf = { _ in getuid() + 1 }   // also .cannotReplace's, so this fails if that row came first
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(), facts: facts)
        #expect(feasibility.check() == .moveToApplications)
    }

    @Test(.enabled(if: getuid() != 0, "root can write to any folder"))
    func aFolderThisUserCantWriteCantBeReplaced() throws {
        let layout = try layout()
        defer { layout.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: layout.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: layout.folder.path) }
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(), facts: usual)
        #expect(feasibility.check() == .cannotReplace)
    }

    @Test func aFolderThatIsALinkCantBeReplaced() throws {
        let layout = try layout()
        defer { layout.remove() }
        let link = layout.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: layout.folder)
        let feasibility = UpdateFeasibility(installedApp: link.appendingPathComponent("MacMosh.app"),
                                            signature: StubSignature(), facts: usual)
        #expect(feasibility.check() == .cannotReplace)
    }

    @Test func anAppOfAnotherUserCantBeReplaced() throws {
        let layout = try layout()
        defer { layout.remove() }
        var facts = usual
        facts.ownerOf = { _ in getuid() + 1 }
        // Not Developer ID either, so this fails if .fromSource were checked first.
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(developerID: false),
                                            facts: facts)
        #expect(feasibility.check() == .cannotReplace)
    }

    @Test func aVolumeThatCantSwapCantBeReplaced() throws {
        let layout = try layout()
        defer { layout.remove() }
        var facts = usual
        facts.volumeSupportsSwap = { _ in false }
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(), facts: facts)
        #expect(feasibility.check() == .cannotReplace)
        #expect(FileFacts.system.volumeSupportsSwap(layout.app))
    }

    @Test func aBuildFromSourceIsSaid() throws {
        let layout = try layout()
        defer { layout.remove() }
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(developerID: false),
                                            facts: usual)
        #expect(feasibility.check() == .fromSource)
    }

    @Test func aGoodCopyCanUpdate() throws {
        let layout = try layout()
        defer { layout.remove() }
        let feasibility = UpdateFeasibility(installedApp: layout.app, signature: StubSignature(), facts: .system)
        #expect(feasibility.check() == nil)
    }
}
