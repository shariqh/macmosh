import Foundation
@testable import MacMoshKit

/// What a stand-in private key file holds. Made-up text, not a key.
private let standInKey = """
-----BEGIN STAND-IN KEY (made up for tests, not a real key)-----
bWFjbW9zaC10ZXN0LXN0YW5kLWluLW5vdC1hLXJlYWwta2V5
-----END STAND-IN KEY-----

"""

/// A fresh folder in the system's temporary folder. `Paths.supportDir` is not created yet
/// (the store makes it); `sshDir` exists and holds a stand-in `macmosh_ed25519` with mode 0600.
/// Tests never touch the real `~/.ssh` or the real Application Support folder.
func temporaryPaths(withSpaceInPath: Bool = false) throws -> Paths {
    let fm = FileManager.default
    var root = fm.temporaryDirectory.appendingPathComponent("macmosh-test-\(UUID().uuidString)")
    if withSpaceInPath { root = root.appendingPathComponent("Application Support") }
    let ssh = root.appendingPathComponent("ssh")
    try fm.createDirectory(at: ssh, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let key = ssh.appendingPathComponent("macmosh_ed25519")
    try Data(standInKey.utf8).write(to: key)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.path)
    return Paths(supportDir: root.appendingPathComponent("support"), sshDir: ssh)
}

extension Paths {
    /// Made once per test run. Tests that write use `temporaryPaths()` instead.
    static let test: Paths = {
        do { return try temporaryPaths() } catch { fatalError("could not make Paths.test: \(error)") }
    }()
}

extension Workhorse {
    /// Every field is optional so a test names only the ones it cares about.
    static func sample(
        id: String = "mbp",
        name: String = "MacBook Pro",
        user: String = "alex",
        mainAddress: String = "workhorse",
        homeAddress: String? = nil,
        homePrefix: Int? = nil,
        localName: String? = nil,
        hostKey: String = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpKeyForTestsOnly",
        paired: Bool = true,
        mode: ConnectionMode = .mosh,
        prediction: Prediction = .adaptive,
        projectsFolder: String? = nil,
        identityFile: String? = nil,
        osVersion: String? = nil,
        arch: String? = nil,
        lastSeen: Date? = nil,
        lastKeyAccepted: Date? = nil,
        powerChanges: [String] = [],
        system: String? = nil
    ) -> Workhorse {
        Workhorse(id: id, name: name, user: user, mainAddress: mainAddress, homeAddress: homeAddress,
                  homePrefix: homePrefix, localName: localName, hostKey: hostKey, paired: paired,
                  mode: mode, prediction: prediction, projectsFolder: projectsFolder,
                  identityFile: identityFile, osVersion: osVersion, arch: arch, lastSeen: lastSeen,
                  lastKeyAccepted: lastKeyAccepted, powerChanges: powerChanges, system: system)
    }
}

/// This file's own path. A `#filePath` default argument would be the calling test's file
/// (`Tests/MacMoshKitTests/X.swift`), one folder higher than this one, so the walk up would overshoot.
let samplesFilePath: String = #filePath

/// The repository's root folder, worked out from this file's own path.
func repoRoot(file: String = samplesFilePath) -> URL {
    URL(fileURLWithPath: file)
        .deletingLastPathComponent()   // Support
        .deletingLastPathComponent()   // MacMoshKitTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // the repository
}

/// Reads `Tests/MacMoshKitTests/Fixtures/<name>` from the source tree.
func fixture(_ name: String, file: String = samplesFilePath) throws -> String {
    let url = repoRoot(file: file).appendingPathComponent("Tests/MacMoshKitTests/Fixtures/\(name)")
    return try String(contentsOf: url, encoding: .utf8)
}

extension HostStatus {
    /// A report from a workhorse that is Ready: somebody logged in, the desk server up, sign-ins working.
    static var sampleReady: HostStatus {
        var s = HostStatus()
        s.scriptVersion = "0.1.0"
        s.osVersion = "27.3"
        s.arch = "arm64"
        s.consoleUser = "alex"
        s.serverUp = true
        s.signIns = .yes
        s.agentInstalled = true
        return s
    }
}

extension HostStatus.Glance {
    /// A `glance` record with made-up numbers, the same as `StatusFormatTests`' own: its cells show "12.8",
    /// "10/16 GB" and "739 GB".
    static let sample = HostStatus.Glance(load: 12.84, cpus: 8, memsize: 17_179_869_184, pagesize: 16384,
                                          active: 328_182, wired: 202_874, compressed: 136_028,
                                          diskfree: 775_727_182, disksize: 2_353_602_874)
}

extension Hints {
    /// A daily Mac with Tailscale on, the workhorse online on it, a network, no other VPN, at home.
    static let allFine = Hints(tailscaleRunning: true, peerOnline: true, hasNetwork: true, otherVPN: false, atHome: true)
}
