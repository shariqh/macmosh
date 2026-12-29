import ArgumentParser
import Foundation
import MacMoshKit

struct StatusCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Check a remote Mac, or all of them, and say how each is."
    )

    @Argument(help: ArgumentHelp("The remote Mac's id or name. Leave it out to check every remote Mac.", valueName: "mac"))
    var workhorse: String?

    @Flag(help: "Print JSON for programs instead of words for a person.")
    var json = false

    func run() async throws {
        let paths = Paths.standard()
        let store = WorkhorseStore(paths: paths)
        let list: [Workhorse]
        do {
            if let workhorse {
                list = [try WorkhorseList.find(store, includeThisMac: WorkhorseList.forCommand(store, named: true), workhorse)]
            } else {
                list = try WorkhorseList.load(store, includeThisMac: WorkhorseList.forCommand(store, named: false))
            }
        } catch {
            throw failing(error)
        }
        // A workhorse that can't be reached is a result, not an error: the exit code stays 0.
        let results = await makeChecker(paths: paths).checkAll(list)
        save(results, in: store)
        if json {
            print(try StatusFormat.json(results))
        } else {
            print(StatusFormat.text(results), terminator: "")
        }
    }
}
