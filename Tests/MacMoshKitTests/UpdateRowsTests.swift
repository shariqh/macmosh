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

    @Test func theWordsUseStraightApostrophesAndOneEllipsisCharacter() {
        let all = [UpdateWords.installing, UpdateWords.menuLine(v), UpdateWords.cannot(.cannotReplace),
                   UpdateWords.failure(.couldntCheck), UpdateWords.failure(.notSigned)]
        #expect(all.allSatisfy { !$0.contains("\u{2019}") && !$0.contains("...") })
        #expect(UpdateWords.installing.unicodeScalars.last == "\u{2026}")
        #expect(UpdateWords.menuLine(v).unicodeScalars.last == "\u{2026}")
    }

    @Test func nothingNewIsTheVersionACheckboxAndAButton() {
        #expect(rows(.idle) == UpdateRows(button: .init(title: "Check Now", action: .checkNow), box: box))
    }

    @Test func checkingTurnsTheButtonOff() {
        let r = rows(.checking)
        #expect(r.button == .init(title: "Check Now", action: .checkNow, isEnabled: false))
        #expect(r.lines.isEmpty && r.beside == nil && r.box == box)
    }

    @Test func upToDateStandsBesideTheButton() {
        let r = rows(.upToDate)
        #expect(r.button == .init(title: "Check Now", action: .checkNow))
        #expect(r.beside == "MacMosh is up to date.")
        #expect(r.lines.isEmpty)
        #expect(r.box == box)
    }

    @Test func aNewerReleaseShowsDownloadAndReleaseNotes() {
        let r = rows(.available(offer()))
        #expect(r.button == .init(title: "Download", action: .download))
        #expect(r.lines == [.init(words: "Version 1.1.0 is available.", tone: .plain, link: "Release Notes")])
        #expect(r.progress == nil && r.cancel == nil && r.beside == nil && r.box == box)
        let without = rows(.available(offer(notes: false)))
        #expect(without.lines == [.init(words: "Version 1.1.0 is available.", tone: .plain, link: nil)])
    }

    @Test func downloadingIsABarWithCancel() {
        let r = rows(.downloading(offer(), fraction: 0.4))
        #expect(r.button == nil)
        #expect(r.progress == 0.4)
        #expect(r.cancel == .init(title: "Cancel", action: .cancel))
        #expect(r.lines == [.init(words: "Version 1.1.0 is available.", tone: .plain, link: "Release Notes")])
        #expect(r.box == box)
    }

    @Test func readyHasInstallAndNoCheckbox() {
        let staged = StagedUpdate(folder: URL(fileURLWithPath: "/tmp/.MacMosh-update-0123456789abcdef"))
        let r = rows(.ready(offer(), staged))
        #expect(r.button == .init(title: "Install and Restart", action: .install))
        #expect(r.lines == [.init(words: "Version 1.1.0 is ready.", tone: .plain)])
        #expect(r.box == nil && r.progress == nil && r.cancel == nil && r.beside == nil)
    }

    @Test func installIsOffWhileAWindowActionRuns() {
        let staged = StagedUpdate(folder: URL(fileURLWithPath: "/tmp/.MacMosh-update-0123456789abcdef"))
        let r = rows(.ready(offer(), staged), windowBusy: true)
        #expect(r.button == .init(title: "Install and Restart", action: .install, isEnabled: false))
    }

    @Test func installingIsOff() {
        let r = rows(.installing(offer()))
        #expect(r.button == .init(title: "Installing\u{2026}", action: .install, isEnabled: false))
        #expect(r.lines == [.init(words: "Version 1.1.0 is ready.", tone: .plain)])
        #expect(r.box == nil)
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
            let with = rows(.failed(failure, offer()))
            #expect(with.lines == [.init(words: words, tone: .problem)])
            #expect(with.button == .init(title: "Download", action: .download))
            #expect(with.box == box)
            let without = rows(.failed(failure, nil))
            #expect(without.lines == [.init(words: words, tone: .problem)])
            #expect(without.button == .init(title: "Check Now", action: .checkNow))
            #expect(without.box == box)
        }
    }

    @Test func aCopyThatCantUpdateShowsDownloadAndTheGreyLine() {
        let r = rows(.cannotUpdateHere(offer(), .moveToApplications))
        #expect(r.button == .init(title: "Download", action: .download))
        #expect(r.lines == [.init(words: "Version 1.1.0 is available.", tone: .plain, link: "Release Notes"),
                            .init(words: "Move MacMosh to Applications to update from here.", tone: .note)])
        #expect(r.box == box)
    }

    /// The window starts no action of its own while the app is being replaced (final review F3).
    @Test func onlyInstallingIsInstalling() {
        let staged = StagedUpdate(folder: URL(fileURLWithPath: "/tmp/.MacMosh-update-0123456789abcdef"))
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
