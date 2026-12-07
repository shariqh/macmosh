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
}
