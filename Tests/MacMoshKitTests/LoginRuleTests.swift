import Foundation
import Testing
@testable import MacMoshKit

/// Open at login (regular-app design rule 12): the box and the one line, from macOS's answers, and how a start at
/// login is known. No test here calls macOS's login-item service (design rule 14).
@Suite struct LoginRuleTests {
    @Test func eachStatusGivesTheBox() {
        #expect(LoginItemStatus.allCases.map(LoginRule.isOn) == [true, true, false, false])
    }

    /// Every status with every change (none, and the five cases): 24 lines, written out.
    @Test func eachAnswerOfRule12GivesItsLine() {
        let changes: [LoginItemChange?] = [nil, .done, .alreadyRegistered, .launchDeniedByUser, .jobNotFound, .failed]
        let expected: [LoginItemStatus: [LoginLine?]] = [
            //                 nil     done    already launchDenied jobNotFound failed
            .enabled:          [nil,    nil,    nil,    nil,         nil,        .failed],
            .requiresApproval: [.allow, .allow, .allow, .allow,      .allow,     .allow],
            .notRegistered:    [nil,    nil,    nil,    .allow,      nil,        .failed],
            .notFound:         [nil,    nil,    nil,    .allow,      nil,        .failed],
        ]
        var compared = 0
        for status in LoginItemStatus.allCases {
            for (change, line) in zip(changes, expected[status] ?? []) {
                #expect(LoginRule.line(status: status, change: change) == line, "\(status) \(String(describing: change))")
                compared += 1
            }
        }
        #expect(compared == 24)
    }

    /// Rule 12's two "it is what he asked for" rows, and done, are what the person asked for; the rest are not.
    @Test func whatWasAskedIsDoneOrAlreadySo() {
        #expect(LoginItemChange.allCases.map(\.isWhatWasAsked) == [true, true, false, true, false])
        #expect(LoginItemChange.allCases == [.done, .alreadyRegistered, .launchDeniedByUser, .jobNotFound, .failed])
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

        // keyAEPropData set to a value that is not an enum code.
        let notEnum = openApplication()
        notEnum.setParam(NSAppleEventDescriptor(string: "login"), forKeyword: 0x7072_6474)
        #expect(!LoginStart.wasLoginStart(notEnum))

        // A descriptor that is not an Apple event.
        #expect(!LoginStart.wasLoginStart(NSAppleEventDescriptor(string: "lgit")))

        // Neither, and no event at all.
        #expect(!LoginStart.wasLoginStart(openApplication()))
        #expect(!LoginStart.wasLoginStart(nil))
    }

    /// Issue #325: the check says why it found no start at login, and in which of the two places it found 'lgit'.
    /// One case per reason; `wasLoginStart` is true for exactly the `atLogin` answers.
    @Test func theCheckSaysWhyForEachReason() {
        let aevt: UInt32 = 0x6165_7674, oapp: UInt32 = 0x6F61_7070, prdt: UInt32 = 0x7072_6474

        // No event at all.
        #expect(LoginStart.check(nil) == .noEvent)

        // 'lgit' as a parameter of its own.
        let own = openApplication()
        own.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: 0x6C67_6974)
        #expect(LoginStart.check(own) == .atLogin(.parameter))

        // 'lgit' as the enum code of keyAEPropData.
        let inProp = openApplication()
        inProp.setParam(NSAppleEventDescriptor(enumCode: 0x6C67_6974), forKeyword: prdt)
        #expect(LoginStart.check(inProp) == .atLogin(.propertyData))

        // An event with no parameters.
        #expect(LoginStart.check(openApplication()) == .notAtLogin(eventClass: aevt, eventID: oapp, keys: []))

        // keyAEPropData with another enum code: the event's keys are named, never their values.
        let other = openApplication()
        other.setParam(NSAppleEventDescriptor(enumCode: 0x7365_7276), forKeyword: prdt)
        #expect(LoginStart.check(other) == .notAtLogin(eventClass: aevt, eventID: oapp, keys: [prdt]))

        // Two parameters, neither of them 'lgit': both keys, in the event's order.
        let two = openApplication()
        two.setParam(NSAppleEventDescriptor(string: "x"), forKeyword: 0x2D2D_2D2D)
        two.setParam(NSAppleEventDescriptor(string: "login"), forKeyword: prdt)
        #expect(LoginStart.check(two) == .notAtLogin(eventClass: aevt, eventID: oapp, keys: [0x2D2D_2D2D, prdt]))

        // A descriptor that is not an Apple event has no class, ID or keys.
        #expect(LoginStart.check(NSAppleEventDescriptor(string: "lgit")) == .notAtLogin(eventClass: 0, eventID: 0, keys: []))

        for event in [nil, own, inProp, openApplication(), other, two, NSAppleEventDescriptor(string: "lgit")] {
            #expect(LoginStart.check(event).isLoginStart == LoginStart.wasLoginStart(event))
        }
        #expect([LoginCheck.atLogin(.parameter), .atLogin(.propertyData), .noEvent,
                 .notAtLogin(eventClass: aevt, eventID: oapp, keys: [])].map(\.isLoginStart) == [true, true, false, false])
    }
}
