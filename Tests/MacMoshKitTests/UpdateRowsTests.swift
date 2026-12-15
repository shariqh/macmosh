import Foundation
import Testing
@testable import MacMoshKit

/// The About section's update rows and every word of design section 1 of the in-app updates design. The words are
/// compared with literal strings, never with `UpdateWords` itself.
@Suite struct UpdateRowsTests {
    private let v = UpdateVersion(1, 1, 0)

    private func offer(notes: Bool = true) -> UpdateOffer {
        UpdateOffer(version: v, zipAddress: URL(string: "https://example.com/MacMosh-1.1.0.zip")!, size: 10,
                    sha256: nil, checksumAddress: nil, showsReleaseNotes: notes)
    }

    private func rows(_ phase: UpdatePhase, automatic: Bool = true, windowBusy: Bool = false) -> UpdateRows {
        UpdateRows.build(phase, automatic: automatic, windowBusy: windowBusy)
    }

    private let box = UpdateRows.Box(title: "Check for updates automatically", isOn: true)

    @Test func everyLineIsTheDesigns() {
        #expect([UpdateWords.checkNow, UpdateWords.upToDate, UpdateWords.automatic, UpdateWords.download,
                 UpdateWords.available(v), UpdateWords.releaseNotes, UpdateWords.cancel, UpdateWords.ready(v),
                 UpdateWords.installAndRestart, UpdateWords.installing, UpdateWords.menuLine(v)] ==
                ["Check Now", "MacMosh is up to date.", "Check for updates automatically", "Download",
                 "Version 1.1.0 is available.", "Release Notes", "Cancel", "Version 1.1.0 is ready.",
                 "Install and Restart", "Installing\u{2026}", "Update to 1.1.0\u{2026}"])
        #expect([UpdateFailure.couldntCheck, .downloadStopped, .mismatch, .notSigned, .gatekeeper, .swapFailed,
                .notInstalled(v)].map(UpdateWords.failure) ==
                ["Couldn't check for updates.", "The download didn't finish.",
                 "The download didn't match the release.",
                 "This update isn't signed by MacMosh's developer.", "macOS didn't accept this update.",
                 "Couldn't replace MacMosh. The old version is still here.", "Version 1.1.0 wasn't installed."])
        #expect([Infeasible.moveToApplications, .cannotReplace, .fromSource].map(UpdateWords.cannot) ==
                ["Move MacMosh to Applications to update from here.", "This copy can't replace itself.",
                 "A build from source doesn't update itself."])
        #expect(UpdateWords.readme ==
                "MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings.")
    }

    /// The README says what the automatic check does in the sentence `UpdateWords.readme` holds, once.
    @Test func theReadmeHasTheSentenceOnce() throws {
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        #expect(readme.components(separatedBy: UpdateWords.readme).count - 1 == 1)
    }

    @Test func theWordsUseStraightApostrophesAndOneEllipsisCharacter() {
        let all = [UpdateWords.installing, UpdateWords.menuLine(v), UpdateWords.cannot(.cannotReplace),
                   UpdateWords.failure(.couldntCheck), UpdateWords.failure(.notSigned)]
        #expect(all.allSatisfy { !$0.contains("\u{2019}") && !$0.contains("...") })
        #expect(UpdateWords.installing.unicodeScalars.last == "\u{2026}")
        #expect(UpdateWords.menuLine(v).unicodeScalars.last == "\u{2026}")
    }

    // Each phase is compared with the whole `UpdateRows` value, so a field the table leaves empty is asserted empty.

    private let staged = StagedUpdate(folder: URL(fileURLWithPath: "/tmp/.MacMosh-update-0123456789abcdef"))
    private let checkNow = UpdateRows.Button(title: "Check Now", action: .checkNow)
    private let download = UpdateRows.Button(title: "Download", action: .download)
    private let available = UpdateRows.Line(words: "Version 1.1.0 is available.", tone: .plain, link: "Release Notes")

    @Test func nothingNewIsTheVersionACheckboxAndAButton() {
        #expect(rows(.idle) == UpdateRows(button: checkNow, box: box))
    }

    @Test func checkingTurnsTheButtonOff() {
        #expect(rows(.checking) ==
                UpdateRows(button: .init(title: "Check Now", action: .checkNow, isEnabled: false), box: box))
    }

    @Test func upToDateStandsBesideTheButton() {
        #expect(rows(.upToDate) == UpdateRows(button: checkNow, beside: "MacMosh is up to date.", box: box))
    }

    @Test func aNewerReleaseShowsDownloadAndReleaseNotes() {
        #expect(rows(.available(offer())) == UpdateRows(button: download, lines: [available], box: box))
        #expect(rows(.available(offer(notes: false))) ==
                UpdateRows(button: download,
                           lines: [.init(words: "Version 1.1.0 is available.", tone: .plain, link: nil)], box: box))
    }

    @Test func downloadingIsABarWithCancel() {
        #expect(rows(.downloading(offer(), fraction: 0.4)) ==
                UpdateRows(progress: 0.4, cancel: .init(title: "Cancel", action: .cancel), lines: [available],
                           box: box))
    }

    @Test func readyHasInstallAndNoCheckbox() {
        #expect(rows(.ready(offer(), staged)) ==
                UpdateRows(button: .init(title: "Install and Restart", action: .install),
                           lines: [.init(words: "Version 1.1.0 is ready.", tone: .plain)]))
    }

    @Test func installIsOffWhileAWindowActionRuns() {
        #expect(rows(.ready(offer(), staged), windowBusy: true) ==
                UpdateRows(button: .init(title: "Install and Restart", action: .install, isEnabled: false),
                           lines: [.init(words: "Version 1.1.0 is ready.", tone: .plain)]))
    }

    @Test func installingIsOff() {
        #expect(rows(.installing(offer())) ==
                UpdateRows(button: .init(title: "Installing\u{2026}", action: .install, isEnabled: false),
                           lines: [.init(words: "Version 1.1.0 is ready.", tone: .plain)]))
    }

    @Test func aFailureIsOneRedLine() {
        let failures: [(UpdateFailure, String)] = [
            (.couldntCheck, "Couldn't check for updates."),
            (.downloadStopped, "The download didn't finish."),
            (.mismatch, "The download didn't match the release."),
            (.notSigned, "This update isn't signed by MacMosh's developer."),
            (.gatekeeper, "macOS didn't accept this update."),
            (.swapFailed, "Couldn't replace MacMosh. The old version is still here."),
            (.notInstalled(v), "Version 1.1.0 wasn't installed."),
        ]
        for (failure, words) in failures {
            let line = UpdateRows.Line(words: words, tone: .problem)
            #expect(rows(.failed(failure, offer())) == UpdateRows(button: download, lines: [line], box: box),
                    "\(words)")
            #expect(rows(.failed(failure, nil)) == UpdateRows(button: checkNow, lines: [line], box: box), "\(words)")
        }
    }

    @Test(arguments: [(Infeasible.moveToApplications, "Move MacMosh to Applications to update from here."),
                      (.cannotReplace, "This copy can't replace itself."),
                      (.fromSource, "A build from source doesn't update itself.")])
    func aCopyThatCantUpdateShowsDownloadAndTheGreyLine(_ why: Infeasible, _ words: String) {
        #expect(rows(.cannotUpdateHere(offer(), why)) ==
                UpdateRows(button: download, lines: [available, .init(words: words, tone: .note)], box: box))
    }

    @Test func aCopyThatCantUpdateWithoutReleaseNotesHasNoLink() {
        #expect(rows(.cannotUpdateHere(offer(notes: false), .fromSource)) ==
                UpdateRows(button: download,
                           lines: [.init(words: "Version 1.1.0 is available.", tone: .plain),
                                   .init(words: "A build from source doesn't update itself.", tone: .note)],
                           box: box))
    }

    /// The window starts no action of its own while the app is being replaced (final review F3).
    @Test func onlyInstallingIsInstalling() {
        #expect(UpdatePhase.installing(offer()).isInstalling)
        let others: [UpdatePhase] = [.idle, .checking, .upToDate, .available(offer()), .downloading(offer(), fraction: 1),
                                     .ready(offer(), staged), .failed(.swapFailed, offer()), .failed(.couldntCheck, nil),
                                     .cannotUpdateHere(offer(), .cannotReplace)]
        #expect(others.allSatisfy { !$0.isInstalling })
    }

    @Test func theBoxFollowsTheSetting() {
        #expect(rows(.idle, automatic: false).box == .init(title: "Check for updates automatically", isOn: false))
        #expect(rows(.idle, automatic: true).box == .init(title: "Check for updates automatically", isOn: true))
    }
}
