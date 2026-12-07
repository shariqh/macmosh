import Foundation
import Testing
@testable import MacMoshKit

/// Open at login (regular-app design rule 12): the box and the one line, from macOS's answers, and how a start at
/// login is known. No test here calls macOS's login-item service (design rule 14).
@Suite struct LoginRuleTests {
    @Test func eachStatusGivesTheBox() {
        #expect(LoginItemStatus.allCases.map(LoginRule.isOn) == [true, true, false, false])
    }

    @Test func eachAnswerOfRule12GivesItsLine() {
        let rows: [(LoginItemStatus, LoginItemChange?, LoginLine?)] = [
            (.enabled, nil, nil), (.requiresApproval, nil, .allow), (.notRegistered, nil, nil), (.notFound, nil, nil),
            (.enabled, .done, nil), (.enabled, .alreadyRegistered, nil), (.requiresApproval, .launchDeniedByUser, .allow),
            (.notRegistered, .done, nil), (.notRegistered, .jobNotFound, nil), (.notRegistered, .failed, .failed),
            (.enabled, .failed, .failed), (.requiresApproval, .failed, .allow), (.notRegistered, .launchDeniedByUser, .allow)]
        for (status, change, line) in rows {
            #expect(LoginRule.line(status: status, change: change) == line, "\(status) \(String(describing: change))")
        }
    }

    @Test func theWordsAreTheDesigns() {
        #expect([SettingsWords.openAtLogin, SettingsWords.showInMenuBar, SettingsWords.allowInLoginItems, SettingsWords.loginFailed]
                == ["Open at login", "Show in menu bar", "Allow in Login Items\u{2026}", "Couldn't change Open at login."])
        #expect(LoginLine.allow.words == SettingsWords.allowInLoginItems && LoginLine.failed.words == SettingsWords.loginFailed)
    }

    /// An open-application event ('aevt'/'oapp') with no parameters yet.
    private func openApplication() -> NSAppleEventDescriptor {
        NSAppleEventDescriptor.appleEvent(withEventClass: 0x6165_7674, eventID: 0x6F61_7070,
                                          targetDescriptor: nil, returnID: -1, transactionID: 0)
    }

    @Test func aStartAtLoginIsKnownByEitherForm() {
        #expect(LoginStart.launchedAsLogInItem == 0x6C67_6974)

        // A parameter of its own with the keyword 'lgit'.
        let own = openApplication()
        own.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: 0x6C67_6974)
        #expect(LoginStart.wasLoginStart(own))

        // The value of the keyAEPropData ('prdt') parameter, as the enum code 'lgit'.
        let inProp = openApplication()
        inProp.setParam(NSAppleEventDescriptor(enumCode: 0x6C67_6974), forKeyword: 0x7072_6474)
        #expect(LoginStart.wasLoginStart(inProp))

        // keyAEPropData set to another enum code.
        let other = openApplication()
        other.setParam(NSAppleEventDescriptor(enumCode: 0x7365_7276), forKeyword: 0x7072_6474)
        #expect(!LoginStart.wasLoginStart(other))

        // Neither, and no event at all.
        #expect(!LoginStart.wasLoginStart(openApplication()))
        #expect(!LoginStart.wasLoginStart(nil))
    }
}
