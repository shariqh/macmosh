import ArgumentParser
import MacMoshKit

@main
struct Macmosh: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "macmosh",
        abstract: "Drive a spare Mac that runs your work.",
        version: MacMoshInfo.version,
        subcommands: [
            AddCommand.self,
            ConnectCommand.self,
            DeskCommand.self,
            DesksCommand.self,
            FoldersCommand.self,
            ListCommand.self,
            McpCommand.self,
            OpenCommand.self,
            PairCommand.self,
            PowerCommand.self,
            PrepareCommand.self,
            RemoveCommand.self,
            RestartCommand.self,
            ScreenCommand.self,
            SetCommand.self,
            SettingsCommand.self,
            StatusCommand.self,
            UnlockCommand.self,
        ]
    )
}
