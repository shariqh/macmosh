import Foundation

extension UpdateParts {
    /// The real parts (design 7). It only makes the objects: no file, no folder and no request until the controller
    /// uses them. The network is shared by the check and the download; logs go to `MenuLog`.
    public static func standard(installedApp: URL, runningVersion: UpdateVersion, bundleID: String, paths: Paths,
                                automatic: @escaping @Sendable () -> Bool,
                                windowBusy: @escaping @MainActor @Sendable () -> Bool,
                                open: @escaping @MainActor @Sendable (URL) -> Void,
                                quit: @escaping @MainActor @Sendable () -> Void) -> UpdateParts {
        let network = URLSessionUpdateNetwork()
        let appVersion = runningVersion.description
        let signature = CodeSignatureChecker()
        return UpdateParts(
            runningVersion: runningVersion,
            checker: ReleaseChecker(network: network, appVersion: appVersion),
            downloader: UpdateDownloader(network: network, paths: paths, appVersion: appVersion),
            stager: UpdateStager(installedApp: installedApp, bundleID: bundleID, runner: ProcessRunner(),
                                 signature: signature, gatekeeper: SpctlChecker(runner: ProcessRunner())),
            installer: UpdateInstaller(installedApp: installedApp, bundleID: bundleID, paths: paths,
                                       feasibility: UpdateFeasibility(installedApp: installedApp, signature: signature),
                                       signature: signature, renamer: SystemRenamer(),
                                       launcher: ProcessWaiterLauncher()),
            state: UpdateStateStore(paths: paths),
            automatic: automatic, windowBusy: windowBusy, open: open, quit: quit,
            now: { Date() }, log: { MenuLog.write($0) })
    }
}
