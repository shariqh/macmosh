import Foundation
import Testing
@testable import MacMoshKit

/// The words the remote Mac's script update shows a person (issue #253, design rule 9): defined once, pinned here.
@Suite struct ScriptLinesTests {
    @Test func everyWordIsTheDesigns() {
        #expect(ScriptUpdateWords.needsUpdate == "Needs an update")
        #expect(ScriptUpdateWords.couldntUpdate("Attic") == "Couldn't update MacMosh's script on Attic.")
        #expect(ScriptUpdateWords.aboutLine("Spare", version: "0.13.1") == "Spare: script 0.13.1")
        #expect(ScriptUpdateWords.readme
            == "MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date.")
        #expect(![ScriptUpdateWords.couldntUpdate("Attic"), ScriptUpdateWords.readme].contains {
            $0.contains("\u{2019}") || $0.lowercased().contains("workhorse")
        })
    }

    /// The README says the two-parts sentence once, after `## First use` and before that section's step 1.
    @Test func theReadmeHasTheTwoPartsSentenceOnce() throws {
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        #expect(readme.components(separatedBy: ScriptUpdateWords.readme).count - 1 == 1)
        let heading = try #require(readme.range(of: "## First use\n"))
        let sentence = try #require(readme.range(of: ScriptUpdateWords.readme))
        let firstStep = try #require(readme.range(of: "\n1. ", range: heading.upperBound..<readme.endIndex))
        #expect(heading.upperBound <= sentence.lowerBound)
        #expect(sentence.upperBound <= firstStep.lowerBound)
    }

    @Test func aboutHasOneLinePerMacWithAKnownVersion() {
        let order: [Workhorse] = [.sample(id: "attic", name: "Attic"), .sample(id: "spare", name: "Spare"),
                                  .sample(id: "den", name: "Den")]
        let latest = Dictionary(uniqueKeysWithValues: order.map {
            ($0.id, CheckResult.sample(.locked, workhorse: $0))
        })
        let board = BoardModel.build(latest: latest, lastReady: [:], checking: [], order: order, waitingForDeskServer: [],
                                     scripts: ScriptsSeen(versions: ["attic": "0.14.1", "spare": "0.13.1"], failed: ["spare"]),
                                     now: formatNow, timeZone: formatZone)
        #expect(ScriptLine.list(board) == [
            ScriptLine(id: "attic", words: "Attic: script 0.14.1", needsUpdate: false),
            ScriptLine(id: "spare", words: "Spare: script 0.13.1", needsUpdate: true),
        ])
    }
}
