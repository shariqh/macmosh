import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateStateTests {
    private func fullState() -> UpdateState {
        var state = UpdateState()
        state.highestVerified = UpdateVersion(1, 1, 0)
        state.lastCheck = Date(timeIntervalSince1970: 1_796_000_000)
        state.attempt = UpdateAttempt(from: UpdateVersion(1, 0, 0), to: UpdateVersion(1, 1, 0),
                                      at: Date(timeIntervalSince1970: 1_796_000_100),
                                      installed: "/Applications/MacMosh.app",
                                      staged: "/Applications/.MacMosh-update-0123456789abcdef")
        state.notInstalled = UpdateVersion(1, 1, 0)
        return state
    }

    private func keys(_ object: Any?) -> [String] {
        ((object as? [String: Any]) ?? [:]).keys.sorted()
    }

    @Test func thePathsAreTheDesigns() throws {
        let p = Paths(supportDir: URL(fileURLWithPath: "/x/Support"), sshDir: URL(fileURLWithPath: "/x/ssh"))
        #expect(p.updatesDir.path == "/x/Support/Updates" && p.updatesStateFile.path == "/x/Support/updates.json"
                && p.updatesMarker.path == "/x/Support/Updates/installing")
    }

    @Test func anAbsentFileIsEmpty() throws {
        let paths = try temporaryPaths()
        #expect(UpdateStateStore(paths: paths).load() == UpdateState())
    }

    @Test func itRoundTripsWithTheDesignsKeys() throws {
        let paths = try temporaryPaths()
        let store = UpdateStateStore(paths: paths)
        let state = fullState()
        try store.save(state)
        #expect(store.load() == state)

        let data = try Data(contentsOf: paths.updatesStateFile)
        let top = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(keys(top) == ["attempt", "highestVerified", "lastCheck", "notInstalled", "schema"])
        #expect(keys(top["attempt"]) == ["at", "from", "installed", "staged", "to"])
        #expect(top["schema"] as? Int == 1)
        #expect(top["highestVerified"] as? String == "1.1.0")
        #expect(top["notInstalled"] as? String == "1.1.0")
        let attempt = try #require(top["attempt"] as? [String: Any])
        #expect(attempt["from"] as? String == "1.0.0" && attempt["to"] as? String == "1.1.0")
        #expect((top["lastCheck"] as? String)?.hasSuffix("Z") == true)

        let mode = try FileManager.default.attributesOfItem(atPath: paths.updatesStateFile.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let folderMode = try FileManager.default.attributesOfItem(atPath: paths.supportDir.path)[.posixPermissions] as? Int
        #expect(folderMode == 0o700)
        let left = try FileManager.default.contentsOfDirectory(atPath: paths.supportDir.path)
        #expect(!left.contains { $0.hasPrefix(".") })
    }

    @Test func anEmptyStateWritesOnlyTheSchema() throws {
        let paths = try temporaryPaths()
        try UpdateStateStore(paths: paths).save(UpdateState())
        let top = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: paths.updatesStateFile)) as? [String: Any])
        #expect(keys(top) == ["schema"])
    }

    @Test func anUnreadableFileCountsAsEmptyAndIsReplaced() throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try Data("not JSON".utf8).write(to: paths.updatesStateFile)
        let store = UpdateStateStore(paths: paths)
        #expect(store.load() == UpdateState())
        let state = fullState()
        try store.save(state)
        #expect(store.load() == state)
    }

    @Test func aFileWithABadVersionCountsAsEmpty() throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try Data(#"{"schema": 1, "highestVerified": "1.x"}"#.utf8).write(to: paths.updatesStateFile)
        #expect(UpdateStateStore(paths: paths).load() == UpdateState())
    }

    @Test func aDamagedFieldKeepsTheMarkAndASaveKeepsIt() throws {
        // Rule 6: one malformed field must not lower the no-going-back mark.
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        let text = #"{"schema": 1, "highestVerified": "1.2.0", "lastCheck": "2026-12-03T10:00:00Z", "attempt": {"from": 7}}"#
        try Data(text.utf8).write(to: paths.updatesStateFile)
        let store = UpdateStateStore(paths: paths)

        var expected = UpdateState()
        expected.highestVerified = UpdateVersion(1, 2, 0)
        #expect(store.load() == expected)

        try store.update { $0.lastCheck = Date(timeIntervalSince1970: 1_796_000_000) }
        expected.lastCheck = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(store.load() == expected)
    }

    @Test func aHigherSchemaIsReadForTheMarkOnlyAndNeverOverwritten() throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        let text = #"{"schema": 2, "highestVerified": "1.3.0", "lastCheck": "2026-12-03T10:00:00Z", "later": true}"#
        try Data(text.utf8).write(to: paths.updatesStateFile)
        let store = UpdateStateStore(paths: paths)

        var expected = UpdateState()
        expected.highestVerified = UpdateVersion(1, 3, 0)
        #expect(store.load() == expected)

        try store.save(fullState())
        try store.update { $0.notInstalled = UpdateVersion(1, 4, 0) }
        #expect(try Data(contentsOf: paths.updatesStateFile) == Data(text.utf8))
        let left = try FileManager.default.contentsOfDirectory(atPath: paths.supportDir.path)
        #expect(left == ["updates.json"])
    }

    @Test func aHigherSchemaWithAnUnreadableMarkIsEmpty() throws {
        let paths = try temporaryPaths()
        try FileManager.default.createDirectory(at: paths.supportDir, withIntermediateDirectories: true)
        try Data(#"{"schema": 2, "highestVerified": 7}"#.utf8).write(to: paths.updatesStateFile)
        #expect(UpdateStateStore(paths: paths).load() == UpdateState())
    }

    @Test func updateLoadsChangesAndSaves() throws {
        let paths = try temporaryPaths()
        let store = UpdateStateStore(paths: paths)
        try store.save(fullState())
        try store.update {
            $0.lastCheck = nil
            $0.attempt = nil
            $0.highestVerified = UpdateVersion(1, 2, 0)
        }
        var expected = fullState()
        expected.lastCheck = nil
        expected.attempt = nil
        expected.highestVerified = UpdateVersion(1, 2, 0)
        #expect(store.load() == expected)
    }

    @Test func datesAreKeptToTheWholeSecond() throws {
        let store = UpdateStateStore(paths: try temporaryPaths())
        var state = fullState()
        state.lastCheck = Date(timeIntervalSince1970: 1_796_000_000.75)
        state.attempt?.at = Date(timeIntervalSince1970: 1_796_000_100.5)
        try store.save(state)
        let loaded = store.load()
        #expect(loaded != state)
        #expect(loaded.lastCheck == Date(timeIntervalSince1970: 1_796_000_000))
        #expect(loaded.attempt?.at == Date(timeIntervalSince1970: 1_796_000_100))
    }
}
