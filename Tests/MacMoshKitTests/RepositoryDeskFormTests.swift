import Foundation
import Testing
@testable import MacMoshKit

/// Attic, whose user is alex, with ~/Development saved as its projects folder.
private func attic() -> Workhorse {
    Workhorse.sample(id: "attic", name: "Attic", user: "alex", projectsFolder: "~/Development")
}
/// Den, with no projects folder saved.
private func den() -> Workhorse { Workhorse.sample(id: "den", name: "Den", user: "alex") }
private func spare() -> Workhorse { Workhorse.sample(id: "spare", name: "Spare", user: "alex") }
private func loft() -> Workhorse { Workhorse.sample(id: "loft", name: "Loft", user: "alex") }

/// A Ready check from `Fixtures/status/desks-board.txt` (open desks website, api, garden, recipes, blog; notes
/// permanent), from a script of that version.
private func ready(_ w: Workhorse, version: String) throws -> CheckResult {
    var status = try HostStatus.parse(fixture("status/desks-board.txt"))
    status.scriptVersion = version
    return .sample(.ready(signIns: true), workhorse: w, status: status, answeredAt: "192.168.1.20")
}

private func locked(_ w: Workhorse) -> CheckResult { .sample(.locked, workhorse: w) }

/// The Clone Repository form (issue #218, design section 5): every rule and word, with no view.
@Suite struct RepositoryDeskFormTests {
    func macs() throws -> [RepositoryDeskForm.Mac] { [
        .init(check: try ready(attic(), version: "0.14.0"), saved: attic()),
        .init(check: try ready(den(), version: "0.13.0"), saved: den()),
        .init(check: locked(spare()), saved: spare()),
        .init(check: nil, saved: loft()) ] }

    /// The owner's rule of 1 December 2026 ("far fewer words"): when nothing is wrong the form says only these.
    @Test func theWordsWhenNothingIsWrongAreExactlyThese() throws {
        typealias W = RepositoryDeskForm.Words
        #expect(W.title == "Clone Repository" && W.button == "Clone Repository…")
        #expect(W.repository == "Repository" && W.mac == "Mac" && W.folder == "Folder" && W.name == "Name")
        #expect(W.openInATab == "Open in a tab" && W.cancel == "Cancel" && W.clone == "Clone")
        #expect(W.repositoryExample == "https://github.com/owner/repo.git"
                && W.folderExample == "~/Development/repo" && W.nameExample == "repo")
        #expect(W.shown == ["Clone Repository", "Repository", "Mac", "Folder", "Name", "Open in a tab", "Cancel", "Clone"])
        #expect(W.examples == ["https://github.com/owner/repo.git", "~/Development/repo", "repo"])
        // An empty form and a filled one say nothing else: no message under any field, and Clone is off only while empty.
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.messages.isEmpty && !f.canMake)
        f.setAddress("https://example.com/alex/orchard.git")
        #expect(f.messages.isEmpty && f.canMake)
    }

    /// The pop-up lists every saved Mac; one that can't be chosen says why in two or three plain words.
    @Test func theMacOfThePageIsChosenAndTheOthersSayWhyNot() throws {
        let f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.chosen == "attic" && f.choosable.map(\.id) == ["attic"])
        #expect(f.macs.map(\.menuTitle) == ["Attic", "Den · needs update", "Spare · locked", "Loft · checking"])
        #expect(f.notChoosable.map(\.whyNot) == ["needs update", "locked", "checking"])
        #expect(f.openInTab)
    }

    /// Every state a check can be in has its own short reason, in lower case, and none is a sentence.
    @Test func everyStateThatCantBeChosenHasShortWords() throws {
        func why(_ state: WorkhorseState) -> String? {
            RepositoryDeskForm.Mac(check: .sample(state, workhorse: den(), status: nil), saved: den()).whyNot
        }
        #expect(why(.waitingForLogin) == "waiting for login")
        #expect(why(.locked) == "locked")
        #expect(why(.cantVerify) == "can't verify")
        #expect(why(.cantReach(.nothingAnswers)) == "can't reach")
        #expect(why(.notSetUp(.notPaired)) == "not paired")
        #expect(why(.notSetUp(.identityUnusable)) == "key unusable")
        #expect(why(.notSetUp(.hostScriptMissing)) == "needs setup")
        #expect(why(.notSetUp(.hostScriptOutdated)) == "needs update")
        #expect(why(.notSetUp(.unreadableReport)) == "can't read status")
        #expect(why(.notSetUp(.deskServerDown)) == "desk server off")
        #expect(why(.notSetUp(.tmuxMissing)) == "needs tmux")
        #expect(why(.notSetUp(.newerScript)) == "needs update")
        #expect(RepositoryDeskForm.Mac(check: nil, saved: den()).whyNot == "checking")
        // A Ready Mac whose script has no version is older than the floor too.
        #expect(RepositoryDeskForm.Mac(check: .sample(.ready(signIns: true), workhorse: den(), status: nil), saved: den()).whyNot == "needs update")
        for state: WorkhorseState in [.waitingForLogin, .locked, .cantVerify, .cantReach(.noNetwork), .notSetUp(.notPaired)] {
            let words = try #require(why(state))
            #expect(words.split(separator: " ").count <= 3 && !words.hasSuffix("."))
        }
    }

    @Test func aPageWhoseMacCantBeChosenStartsWithNothingChosen() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "den")
        f.setAddress("git@example.com:alex/garden.git")
        #expect(f.chosen == nil && f.makeReason == "Choose a remote Mac first." && !f.canMake)
        #expect(f.folder == "~/Development/garden" && f.nameProblem == nil && f.messages.isEmpty)   // Planner's choice
        f.choose("spare"); #expect(f.chosen == nil)
    }

    @Test func theFolderAndTheNameFollowTheAddress() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.makeReason == "Paste the repository's address first." && f.folder == "" && f.name == "")
        f.setAddress("git@example.com:alex/garden.git")
        #expect(f.folder == "~/Development/garden" && f.name == "garden" && f.makeReason == nil)
        f.setName("plot"); f.setAddress("https://example.com/alex/orchard.git")
        #expect(f.name == "plot" && f.folder == "~/Development/orchard")
        // Cleared, the name stays empty under the keys and follows again at the next change (as NewDeskForm.setName).
        f.setName(""); #expect(f.name == "")
        f.setAddress("https://example.com/alex/orchard.git "); #expect(f.name == "orchard")
    }

    /// Deleting Clone into key by key and typing a new folder sends exactly what was typed (the first picture run
    /// sent "~/Develo~/Development/recipes" when an emptied field filled again at once).
    @Test func aFolderDeletedKeyByKeyThenTypedIsSentAsTyped() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("git@example.com:alex/garden.git")
        var text = f.folder
        for _ in 0..<40 where !text.isEmpty { text.removeLast(); f.setFolder(text); text = f.folder }
        #expect(f.folder == "" && f.folderMessage == "Type a folder." && !f.canMake)
        for c in "~/Development/recipes" { text.append(c); f.setFolder(text); text = f.folder }
        #expect(f.sentFolder == "~/Development/recipes")
        var name = f.name
        for _ in 0..<40 where !name.isEmpty { name.removeLast(); f.setName(name); name = f.name }
        for c in "plot" { name.append(c); f.setName(name); name = f.name }
        #expect(f.name == "plot" && f.request?.name == "plot" && f.request?.folder == "~/Development/recipes")
    }

    @Test func aMacWithNoProjectsFolderUsesTheNewDeskFormsDefault() throws {
        let newDen = RepositoryDeskForm.Mac(check: try ready(den(), version: "0.14.0"), saved: den())
        var f = RepositoryDeskForm(macs: [newDen], from: "den")
        f.setAddress("git@example.com:alex/garden.git")
        #expect(f.folder == "~/Development/garden")
    }

    @Test func choosingAnotherMacWorksOutTheFolderAgainUnlessEdited() throws {
        let other = Workhorse.sample(id: "shed", name: "Shed", user: "alex", projectsFolder: "~/code")
        var f = RepositoryDeskForm(macs: try macs() + [.init(check: try ready(other, version: "0.14.0"), saved: other)], from: "attic")
        f.setAddress("git@example.com:alex/garden.git")
        f.choose("shed"); #expect(f.folder == "~/code/garden")
        f.setFolder("/Volumes/Work/garden"); f.choose("attic"); #expect(f.folder == "/Volumes/Work/garden")
        f.setFolder(""); #expect(f.folder == "")
        f.choose("attic"); #expect(f.folder == "~/Development/garden")   // cleared, it follows again at the next change
    }

    @Test func theNameIsCheckedAgainstTheChosenMacsDesks() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("git@example.com:alex/garden.git")   // garden is open on Attic in the fixture
        #expect(f.nameProblem == "Attic already has a desk called garden." && f.nameMessage == "Attic already has a desk called garden." && !f.canMake)
        #expect(f.addressMessage == nil && f.macMessage == nil && f.folderMessage == nil)
    }

    /// Shed, Ready with sign-ins off and no desks: it can be chosen, and garden, taken on Attic, is free on it.
    @Test func aReadyMacWithSignInsOffCanBeChosenAndItsOwnDesksCount() throws {
        let shed = Workhorse.sample(id: "shed", name: "Shed", user: "alex", projectsFolder: "~/code")
        var status = try HostStatus.parse(fixture("status/desks-board.txt"))
        status.scriptVersion = "0.14.0"; status.desks = []; status.definitions = []
        let check = CheckResult.sample(.ready(signIns: false), workhorse: shed, status: status, answeredAt: "192.168.1.22")
        var f = RepositoryDeskForm(macs: try macs() + [.init(check: check, saved: shed)], from: "attic")
        #expect(f.choosable.map(\.id) == ["attic", "shed"])
        f.setAddress("git@example.com:alex/garden.git")
        #expect(f.nameProblem == "Attic already has a desk called garden.")
        f.choose("shed")
        #expect(f.nameProblem == nil && f.nameMessage == nil && f.canMake)
        f.choose("attic"); #expect(f.nameProblem == "Attic already has a desk called garden." && !f.canMake)
    }

    @Test(arguments: [("~", "Use a new folder, not ~ or /."),
                      ("~/", "Use a new folder, not ~ or /."),
                      ("/", "Use a new folder, not ~ or /."),
                      ("Development/garden", "Start the path with / or ~."),
                      ("~/Development/gar\tden", "Remove the tab or new line."),
                      ("~/Development/../garden", "Remove . or .. from the path."),
                      ("~/Development/./garden", "Remove . or .. from the path."),
                      ("~/Development/..", "Remove . or .. from the path.")])
    func theFolderRules(_ typed: String, _ sentence: String) throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://example.com/alex/orchard.git"); f.setFolder(typed)
        #expect(f.folderProblem != nil && f.folderMessage == sentence && !f.canMake)
        #expect(sentence.split(separator: " ").count <= 8 && sentence.hasSuffix("."))
        // The terminal's sentence for the same folder is unchanged (DeskFlow uses it for --folder).
        #expect(f.folderProblem?.count ?? 0 > 0 && f.folderProblem != sentence)
    }

    @Test func theFolderLosesSpacesAndTrailingSlashesBeforeItIsSent() throws {   // Planner's choice
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://example.com/alex/orchard.git"); f.setFolder("  ~/Development/plot// ")
        #expect(f.sentFolder == "~/Development/plot" && f.request?.folder == "~/Development/plot")
        #expect(RepositoryDeskForm.cleaned(folder: "/") == "/" && RepositoryDeskForm.cleaned(folder: "~/") == "~")
        #expect(RepositoryDeskForm.cleaned(folder: "~/Development/..garden") == "~/Development/..garden")
        #expect(RepositoryDeskForm.folderRule("~/Development/..garden") == nil)   // only a whole "." or ".." part is refused
    }

    @Test func anAddressThatGivesNoNameLeavesTheFolderAndTheNameToType() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("alex@den.local:.git")
        #expect(f.addressProblem == nil && f.folder == "" && f.name == "")
        #expect(f.folderProblem == "Type the folder to clone into." && f.nameProblem == "Give the desk a name.")
        #expect(f.problems == ["Type the folder to clone into.", "Give the desk a name."])
        // Clone is off and the two empty fields say why, in the form's short words.
        #expect(f.folderMessage == "Type a folder." && f.nameMessage == "Type a name.")
        f.setFolder("~/Development/plot"); f.setName("plot"); #expect(f.canMake && f.messages.isEmpty)
    }

    /// Nothing is shown for a field the person has not typed in: an empty form, an address that is refused (the folder
    /// and the name follow it to empty), and a Mac that is not chosen.
    @Test func nothingShowsForAFieldNobodyTypedIn() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.addressMessage == nil && f.macMessage == nil && f.folderMessage == nil && f.nameMessage == nil)
        f.setAddress("https://alex:token@example.com/alex/garden.git")
        #expect(f.addressMessage == "Remove the password from the address.")
        #expect(f.folderMessage == nil && f.nameMessage == nil && f.macMessage == nil && !f.canMake)
        var none = RepositoryDeskForm(macs: try macs(), from: "den")
        #expect(none.chosen == nil && none.macMessage == nil && none.messages.isEmpty && !none.canMake)
        none.setAddress("git@example.com:alex/garden.git"); #expect(none.macMessage == nil && !none.canMake)
    }

    /// While the address is refused only the address shows a message: the folder and the name follow it to empty.
    @Test func aRefusedAddressShowsOnlyItsOwnMessage() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://alex:token@example.com/alex/garden.git")
        #expect(f.folder == "" && f.name == "" && f.messages == ["Remove the password from the address."] && !f.canMake)
    }

    /// Every refusal of the address rule has one short sentence of the form's, and the terminal's long one is unchanged.
    @Test func everyAddressRefusalHasAShortSentence() throws {
        let expected: [String: String] = [
            "invisible": "Remove the spaces from the address.", "leadingDash": "An address can't start with -.",
            "dashedPart": "The user and host can't start with -.", "shape": "Not a repository address.",
            "userInHTTPS": "Remove the password from the address.", "passwordInSSH": "Remove the password from the address."]
        var seen = Set<String>()
        for row in try AddressTable.rows(fixture("address/repository-addresses.txt")) {
            var f = RepositoryDeskForm(macs: try macs(), from: "attic")
            f.setAddress(row.address)
            // The form drops the spaces at the ends of a paste first, so it can accept what the bare rule refuses.
            guard let problem = f.addressProblem,
                  let verdict = RepositoryAddressTests.sentences.first(where: { $0.value == problem })?.key else { continue }
            if verdict == "pasteFirst" { #expect(f.addressMessage == nil); continue }   // an empty field shows nothing
            #expect(f.addressMessage == expected[verdict], "line \(row.line): \(verdict)")
            seen.insert(verdict)
        }
        #expect(seen == Set(expected.keys), "seen \(seen.sorted())")
        for sentence in expected.values { #expect(sentence.split(separator: " ").count <= 8 && sentence.hasSuffix(".")) }
    }

    @Test func theNameRulesHaveShortSentences() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://example.com/alex/orchard.git")
        f.setName("not a name"); #expect(f.nameMessage == "Use letters, digits, - and _ only.")
        f.setName("-orchard"); #expect(f.nameMessage == "A name can't start with -.")
        f.setName(String(repeating: "a", count: 65)); #expect(f.nameMessage == "Use letters, digits, - and _ only.")
        f.setName("garden"); #expect(f.nameMessage == "Attic already has a desk called garden.")
        f.setName("plot"); #expect(f.nameMessage == nil && f.canMake)
    }

    /// What the Mac's script refuses after Clone is pressed shows under the field it is about, and goes when that
    /// field changes: the folder that is there under Folder, no git under Mac.
    @Test func aRefusalFromTheMacShowsUnderItsFieldAndGoesWhenThatFieldChanges() throws {
        var f = RepositoryDeskForm(macs: try macs() + [.init(check: try ready(Workhorse.sample(id: "shed", name: "Shed", user: "alex"), version: "0.14.0"),
                                                             saved: Workhorse.sample(id: "shed", name: "Shed", user: "alex"))], from: "attic")
        f.setAddress("git@example.com:alex/plot.git")
        f.refuse(.folderExists)
        #expect(f.folderMessage == "That folder already exists." && f.addressMessage == nil && f.macMessage == nil && f.canMake)
        f.setFolder("~/Development/plot2"); #expect(f.folderMessage == nil)
        f.refuse(.gitMissing)
        #expect(f.macMessage == "Git isn't installed on Attic." && f.folderMessage == nil)
        f.choose("shed"); #expect(f.macMessage == nil)
        f.refuse(.folderExists); f.setAddress("git@example.com:alex/plot3.git"); #expect(f.folderMessage == nil)
        f.refuse(.gitMissing); f.clearRefusal(); #expect(f.macMessage == nil)
    }

    @Test func aPastedAddressLosesItsEndsAndKeepsItsInside() throws {   // Review Focus 1
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("  git@example.com:alex/orchard.git\n")
        #expect(f.sentAddress == "git@example.com:alex/orchard.git" && f.addressProblem == nil && f.canMake)
        f.setAddress("git@example.com:alex/my orchard.git")
        #expect(f.addressProblem == RepositoryAddress.Words.invisible && f.addressMessage == "Remove the spaces from the address." && !f.canMake)
    }

    @Test func theRequestIsTheDesignsDefaults() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("git@example.com:alex/orchard.git")
        #expect(f.request == NewDeskRequest(name: "orchard", folder: "~/Development/orchard", reopen: true, keep: false,
                                            permanent: false, command: nil, firstWindow: .deskName,
                                            firstWindowAfterDesk: false, clone: "git@example.com:alex/orchard.git"))
        f.setAddress("https://alex:token@example.com/alex/orchard.git"); #expect(f.request == nil)
    }
}
