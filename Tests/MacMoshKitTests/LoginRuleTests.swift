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

    /// Issue #325: every check has a line, so the log tells no event from an event without the keyword, names what
    /// the event held, and for a start at login says where 'lgit' sat. prdt's value is told by its type, and by its
    /// enum code when it is one. The behaviour of `NSAppleEventDescriptor` this relies on (the keys of a descriptor,
    /// its type codes, and 0 for the class and ID of a descriptor that is not an Apple event) is pinned here, not
    /// taken from Apple's documentation.
    @Test func everyCheckIsToldByItsLine() {
        #expect(LoginStart.checkLine(nil) == "login check: no event")
        #expect(LoginStart.checkLine(openApplication()) == "login check: not at login (event aevt/oapp, keys none)")

        let other = openApplication()
        other.setParam(NSAppleEventDescriptor(enumCode: 0x7365_7276), forKeyword: 0x7072_6474)
        #expect(LoginStart.checkLine(other) == "login check: not at login (event aevt/oapp, keys prdt=enum:serv)")

        // Two parameters: the keys in the order of their codes; a prdt that is not an enum code gives only its type.
        let two = openApplication()
        two.setParam(NSAppleEventDescriptor(string: "login"), forKeyword: 0x7072_6474)
        two.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: 0x2D2D_2D2D)
        #expect(LoginStart.checkLine(two) == "login check: not at login (event aevt/oapp, keys ---- prdt=utxt)")

        // A descriptor that is not an Apple event has no class, no ID and no keys.
        #expect(LoginStart.checkLine(NSAppleEventDescriptor(string: "lgit"))
                == "login check: not at login (event 0x00000000/0x00000000, keys none)")

        // A start at login, with 'lgit' in either place: the line says which.
        let own = openApplication()
        own.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: 0x6C67_6974)
        #expect(LoginStart.checkLine(own) == "login check: at login (event aevt/oapp, keys lgit)")
        let inProp = openApplication()
        inProp.setParam(NSAppleEventDescriptor(enumCode: 0x6C67_6974), forKeyword: 0x7072_6474)
        #expect(LoginStart.checkLine(inProp) == "login check: at login (event aevt/oapp, keys prdt=enum:lgit)")
        #expect(![own, inProp].contains { LoginStart.checkLine($0).contains(MenuLog.startedAtLogin) })
    }
}
