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

/// The New desk from a repository form (issue #218, design section 5): every rule and word, with no view.
@Suite struct RepositoryDeskFormTests {
    func macs() throws -> [RepositoryDeskForm.Mac] { [
        .init(check: try ready(attic(), version: "0.14.0"), saved: attic()),
        .init(check: try ready(den(), version: "0.13.0"), saved: den()),
        .init(check: locked(spare()), saved: spare()),
        .init(check: nil, saved: loft()) ] }

    @Test func theWordsAreTheDesigns() throws {
        #expect(RepositoryDeskForm.Words.title == "New desk from a repository")
        #expect(RepositoryDeskForm.Words.button == "New desk from a repository…")
        #expect(RepositoryDeskForm.Words.repositoryHelp == "The address you would give to \"git clone\".")
        #expect(RepositoryDeskForm.Words.cloneIntoHelp("Attic") == "A new folder on Attic. It must not exist yet.")
        #expect(RepositoryDeskForm.Words.chooseAMacFirst == "Choose a remote Mac first.")
        #expect(RepositoryDeskForm.Words.needsNewerScript("Den", has: "")
            == "Den · Needs a newer MacMosh script: it has an older one, and this needs 0.14.0. Run the checklist… on its page to see how to update it.")
    }

    @Test func theMacOfThePageIsChosenAndTheOthersSayWhyNot() throws {
        let f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.chosen == "attic" && f.choosable.map(\.id) == ["attic"])
        #expect(f.notChoosable.map(\.whyNot) == [
            "Den · Needs a newer MacMosh script: it has 0.13.0, and this needs 0.14.0. Run the checklist… on its page to see how to update it.",
            "Spare · Locked after a restart", "Loft · Still checking…"])
        #expect(f.openInTab)
    }

    @Test func aPageWhoseMacCantBeChosenStartsWithNothingChosen() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "den")
        f.setAddress("git@example.com:alex/garden.git")
        #expect(f.chosen == nil && f.makeReason == "Choose a remote Mac first." && !f.canMake)
        #expect(f.folder == "~/Development/garden" && f.cloneIntoHelp == "" && f.nameProblem == nil)   // Planner's choice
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
        #expect(f.folder == "" && f.folderLine == "Type the folder to clone into." && f.folderLineIsProblem && !f.canMake)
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
        #expect(f.nameProblem == "Attic already has a desk called garden." && f.nameLineIsProblem && !f.canMake)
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
        #expect(f.nameProblem == nil && f.cloneIntoHelp == "A new folder on Shed. It must not exist yet." && f.canMake)
        f.choose("attic"); #expect(f.nameProblem == "Attic already has a desk called garden." && !f.canMake)
    }

    @Test(arguments: [("~", "Clone into needs a new folder, not the home folder or /."),
                      ("~/", "Clone into needs a new folder, not the home folder or /."),
                      ("/", "Clone into needs a new folder, not the home folder or /."),
                      ("Development/garden", "Type a full path, starting with / or with ~."),
                      ("~/Development/gar\tden", "A path can't contain a tab or a new line."),
                      ("~/Development/../garden", "A folder can't have . or .. as one of its parts."),
                      ("~/Development/./garden", "A folder can't have . or .. as one of its parts."),
                      ("~/Development/..", "A folder can't have . or .. as one of its parts.")])
    func theFolderRules(_ typed: String, _ sentence: String) throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://example.com/alex/orchard.git"); f.setFolder(typed)
        #expect(f.folderProblem == sentence && f.folderLine == sentence && f.folderLineIsProblem && !f.canMake)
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
        #expect(f.nameLine == "Give the desk a name." && f.nameLineIsProblem)   // Planner's choice: Make desk is off, so say why
        f.setFolder("~/Development/plot"); f.setName("plot"); #expect(f.canMake)
    }

    /// While the address is refused, the folder's line keeps its help, as the name's does: only the address is wrong.
    @Test func aRefusedAddressLeavesTheFolderLineItsHelp() throws {
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("https://alex:token@example.com/alex/garden.git")
        #expect(f.addressLineIsProblem && f.folder == "")
        #expect(f.folderLine == "A new folder on Attic. It must not exist yet." && !f.folderLineIsProblem)
        #expect(f.nameLine == "Letters, digits, - and _ only." && !f.nameLineIsProblem && !f.canMake)
    }

    @Test func anEmptyNameShowsItsHelpLineOtherwise() throws {   // as NewDeskForm.nameLine
        let f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.nameLine == "Letters, digits, - and _ only." && !f.nameLineIsProblem)
    }

    @Test func theFolderLineIsItsHelpUntilThereIsSomethingToSay() throws {
        let f = RepositoryDeskForm(macs: try macs(), from: "attic")
        #expect(f.folderLine == "A new folder on Attic. It must not exist yet." && !f.folderLineIsProblem)
        #expect(f.addressLine == "The address you would give to \"git clone\"." && !f.addressLineIsProblem)
    }

    @Test func aPastedAddressLosesItsEndsAndKeepsItsInside() throws {   // Review Focus 1
        var f = RepositoryDeskForm(macs: try macs(), from: "attic")
        f.setAddress("  git@example.com:alex/orchard.git\n")
        #expect(f.sentAddress == "git@example.com:alex/orchard.git" && f.addressProblem == nil && f.canMake)
        f.setAddress("git@example.com:alex/my orchard.git")
        #expect(f.addressProblem == RepositoryAddress.Words.invisible && f.addressLineIsProblem && !f.canMake)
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
