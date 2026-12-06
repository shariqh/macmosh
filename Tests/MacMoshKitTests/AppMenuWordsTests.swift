import Testing
@testable import MacMoshKit

@Suite struct AppMenuWordsTests {
    @Test func theAppMenusWordsAreTheDesigns() {
        #expect([AppMenuWords.about, AppMenuWords.settings, AppMenuWords.quit, AppMenuWords.close]
                == ["About MacMosh", "Settings\u{2026}", "Quit MacMosh", "Close"])
    }
}
