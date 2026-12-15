import Foundation
import Testing
@testable import MacMoshKit

@Suite struct UpdateVersionTests {
    @Test(arguments: ["1.1.0", "0.0.1", "10.20.300", "999999999.0.0"]) func theseAreVersions(_ t: String) {
        #expect(UpdateVersion(t)?.description == t)
    }

    @Test(arguments: ["", "1.1", "1.1.0.1", "v1.1.0", "01.1.0", "1.01.0", "1.1.0-beta", "1.1.0 ", " 1.1.0", "1..0",
                      "+1.1.0", "1.1.x", "1000000000.0.0", "１.1.0"]) func theseAreNot(_ t: String) {
        #expect(UpdateVersion(t) == nil)
    }

    @Test func theyCompareByNumber() {
        #expect(UpdateVersion(1, 10, 0) > UpdateVersion(1, 9, 9) && UpdateVersion(2, 0, 0) > UpdateVersion(1, 99, 99))
        #expect(UpdateVersion("1.1.0")! == UpdateVersion(1, 1, 0))
    }

    @Test func itIsAStringInJSON() throws {
        #expect(String(decoding: try JSONEncoder().encode([UpdateVersion(1, 1, 0)]), as: UTF8.self) == "[\"1.1.0\"]")
    }

    @Test func aBadVersionDoesNotDecode() {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([UpdateVersion].self, from: Data("[\"1.1\"]".utf8)) }
        #expect((try? JSONDecoder().decode([UpdateVersion].self, from: Data("[\"1.1.0\"]".utf8))) == [UpdateVersion(1, 1, 0)])
    }

    @Test func theLogLinesHoldNoPath() {
        let line = UpdateLog.gatekeeper(exit: 3, output: "/tmp/x/.MacMosh-update-0123456789abcdef/MacMosh.app: rejected\nsource=Unnotarized Developer ID\n",
                                        app: "/tmp/x/.MacMosh-update-0123456789abcdef/MacMosh.app")
        #expect(line == "update: gatekeeper exit 3: MacMosh.app: rejected | source=Unnotarized Developer ID")
        #expect(UpdateLog.gatekeeper(exit: 0, output: String(repeating: "a", count: 500), app: "/x").count == "update: gatekeeper exit 0: ".count + 200)
        #expect(UpdateLog.downloadEnded(.mismatch) == "update: download failed (mismatch)")
        #expect(UpdateLog.staged(.notInstalled(UpdateVersion(1, 1, 0))) == "update: staged failed (notInstalled)")
        #expect(UpdateLog.answered(UpdateVersion(1, 1, 0)) == "update: answered, offer 1.1.0")
    }

    /// spctl may name the app by a spelling other than the one it was given: the `/private` form of `/tmp` or `/var`,
    /// or the path a link leads to (#232). Whether it does is unverified; none of those folder names may reach the log.
    @Test(arguments: [
        ("/tmp/Attic/.MacMosh-update-0123456789abcdef/MacMosh.app",
         "/private/tmp/Attic/.MacMosh-update-0123456789abcdef/MacMosh.app: rejected\nsource=Unnotarized Developer ID\n"),
        ("/private/var/folders/alex/T/Den/.MacMosh-update-0123456789abcdef/MacMosh.app",
         "/var/folders/alex/T/Den/.MacMosh-update-0123456789abcdef/MacMosh.app: rejected\nsource=Unnotarized Developer ID\n"),
        ("/Users/alex/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app",
         "/Volumes/Loft Disk/Apps/.MacMosh-update-0123456789abcdef/MacMosh.app: rejected\nsource=Unnotarized Developer ID\n"),
        ("/Users/alex/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app",
         "/Users/alex/Applications/.MacMosh-update-0123456789abcdef/MacMosh.app/: rejected\r\nsource=Unnotarized Developer ID\r\n"),
    ])
    func theGatekeeperLineHoldsNoOtherSpellingOfThePath(_ app: String, _ output: String) {
        let line = UpdateLog.gatekeeper(exit: 3, output: output, app: app)
        #expect(line.hasPrefix("update: gatekeeper exit 3: MacMosh.app"))
        #expect(line.hasSuffix(": rejected | source=Unnotarized Developer ID"))
        for word in ["private", "tmp", "var", "Users", "alex", "Attic", "Den", "Loft", "Volumes", "0123456789abcdef"] {
            #expect(!line.contains(word), "\(word) reached the log: \(line)")
        }
    }

    @Test func theOtherLogLinesAreFixed() {
        #expect(UpdateLog.checkStarted(manual: true) == "update: check (manual)")
        #expect(UpdateLog.checkStarted(manual: false) == "update: check (automatic)")
        #expect(UpdateLog.answered(nil) == "update: answered, no offer")
        #expect(UpdateLog.checkFailed == "update: check failed")
        #expect(UpdateLog.cannotUpdateHere(.moveToApplications) == "update: this copy can't update itself (moveToApplications)")
        #expect(UpdateLog.cannotUpdateHere(.cannotReplace) == "update: this copy can't update itself (cannotReplace)")
        #expect(UpdateLog.cannotUpdateHere(.fromSource) == "update: this copy can't update itself (fromSource)")
        #expect(UpdateLog.downloadStarted == "update: download started")
        #expect(UpdateLog.downloadEnded(nil) == "update: download ok")
        #expect(UpdateLog.downloadCancelled == "update: download cancelled")
        #expect(UpdateLog.staged(nil) == "update: staged ok")
        #expect(UpdateLog.staged(.notSigned) == "update: staged failed (notSigned)")
        #expect(UpdateLog.installing(from: UpdateVersion(1, 0, 0), to: UpdateVersion(1, 1, 0)) == "update: installing 1.0.0 to 1.1.0")
        #expect(UpdateLog.swapped == "update: swapped")
        #expect(UpdateLog.stagedChanged == "update: the staged copy changed; not installing")
        #expect(UpdateLog.notRecorded == "update: the attempt could not be recorded; not installing")
        #expect(UpdateLog.swapFailed == "update: swap failed")
        #expect(UpdateLog.waiterFailed == "update: the waiter did not start; swapped back")
        #expect(UpdateLog.waiterFailedSwapBackFailed
            == "update: the waiter did not start and the swap back failed; quitting")
        #expect(UpdateLog.startedAsNew(UpdateVersion(1, 1, 0)) == "update: 1.1.0 started")
        #expect(UpdateLog.wayBack == "update: the new version did not start; swapping back")
        #expect(UpdateLog.installedRunning == "update: the installed app is running; quitting")
        #expect(UpdateLog.staleRecordCleared == "update: a record that matches no running copy was cleared")
        #expect(UpdateLog.wayBackWaiterFailed == "update: swapped back; the waiter did not start")
        #expect(UpdateLog.stateNotWritten == "update: the state file could not be written")
        #expect(UpdateLog.notInstalled(UpdateVersion(1, 1, 0)) == "update: 1.1.0 was not installed")
        #expect(UpdateLog.cleaned(2) == "update: cleaned 2 folders")
    }

    @Test(arguments: [(UpdateFailure.couldntCheck, "couldntCheck"), (.downloadStopped, "downloadStopped"), (.mismatch, "mismatch"),
                      (.notSigned, "notSigned"), (.gatekeeper, "gatekeeper"), (.swapFailed, "swapFailed")])
    func aFailureLogsItsCaseName(_ failure: UpdateFailure, _ word: String) {
        #expect(UpdateLog.downloadEnded(failure) == "update: download failed (\(word))")
    }
}
