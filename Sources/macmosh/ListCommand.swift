import ArgumentParser
import Foundation
import MacMoshKit

struct ListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the remote Macs MacMosh knows, without checking them."
    )

    @Flag(help: "Print JSON for programs instead of words for a person.")
    var json = false

    func run() throws {
        let list: [Workhorse]
        do {
            let store = WorkhorseStore(paths: Paths.standard())
            list = try WorkhorseList.load(store, includeThisMac: WorkhorseList.forCommand(store, named: false))
        } catch {
            throw failing(error)
        }
        if json {
            print(try StatusFormat.listJSON(list))
        } else {
            print(StatusFormat.listText(list), terminator: "")
        }
    }
}
