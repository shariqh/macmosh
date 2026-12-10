import Testing
@testable import MacMoshKit

@Suite struct AppMenuWordsTests {
    @Test func theAppMenusWordsAreTheDesigns() {
        #expect([AppMenuWords.about, AppMenuWords.settings, AppMenuWords.quit, AppMenuWords.close]
                == ["About MacMosh", "Settings\u{2026}", "Quit MacMosh", "Close"])
    }

    /// Gate A3 (issue #241): the View and Help menus leave the menu bar, by the titles GitHub's run printed.
    @Test func theHiddenMenusAreViewAndHelp() {
        #expect(AppMenuWords.hiddenMenus == ["View", "Help"])
    }

    @Test func theMenusToHideAreViewAndHelpOnce() {
        let bar = ["MacMosh", "File", "Edit", "View", "Window", "Help"]
        #expect(AppMenuWords.menusToHide(titles: bar, helpIndex: nil) == [3, 5])
        #expect(AppMenuWords.menusToHide(titles: bar, helpIndex: 5) == [3, 5])
        #expect(AppMenuWords.menusToHide(titles: ["MacMosh", "File", "Edit", "Window"], helpIndex: nil) == [])
        #expect(AppMenuWords.menusToHide(titles: [], helpIndex: nil) == [])
    }

    @Test func anotherLanguagesHelpIsFoundOnlyAsTheHelpMenu() {
        let bar = ["MacMosh", "File", "Edit", "Darstellung", "Fenster", "Hilfe"]
        #expect(AppMenuWords.menusToHide(titles: bar, helpIndex: 5) == [5])
        #expect(AppMenuWords.menusToHide(titles: bar, helpIndex: 9) == [])
    }
}
