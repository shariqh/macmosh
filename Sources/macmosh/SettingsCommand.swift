import ArgumentParser
import Foundation
import MacMoshKit

struct SettingsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "settings",
        abstract: "Change a setting that belongs to MacMosh itself, not to a remote Mac.",
        subcommands: [Terminal.self]
    )

    struct Terminal: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "terminal",
            abstract: "Choose the terminal app MacMosh opens tabs in: iterm2, terminal, or auto to pick for you."
        )

        @Argument(help: "iterm2, terminal or auto.")
        var choice: String

        func run() async throws {
            let store = WorkhorseStore(paths: Paths.standard())
            do {
                // A damaged file, then a bad choice, is refused here before the lock is taken, in that order.
                var settings = try store.loadSettings()
                try WorkhorseSetting.applyTerminal(choice, to: &settings)
                // Read again and changed under the store's lock, so a key the app saved since the read above is kept.
                try store.updateSettings { saved in
                    try WorkhorseSetting.applyTerminal(choice, to: &saved)
                    settings = saved
                }
                print(WorkhorseSetting.describeTerminal(settings))
            } catch let error as SettingError {
                printError(error.description)
                throw ExitCode(1)
            } catch {
                throw failing(error)
            }
        }
    }
}
