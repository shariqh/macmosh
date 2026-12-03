// Debug builds only, like `SampleForms`. A release build has none of this, and `scripts/build-app.sh` checks that
// the release app does not even contain the sample variable's name.
#if DEBUG
import Foundation

/// The `window-repository` sample (issue #218): Attic, Ready with script 0.14.0 and ~/Development saved as its projects
/// folder; Den, Ready with script 0.13.0; Spare, Locked after a restart. The window's New desk from a repository form
/// lists the three, and its Make desk goes to a stand-in ssh (`SampleSSH`) that writes the exact remote command to the
/// log and answers as each Mac's script would. No ssh runs. Every name and address in here is made up.
public enum SampleRepository {
    static let attic = Workhorse(id: "attic", name: "Attic", user: "alex", mainAddress: "attic",
                                 hostKey: "ssh-ed25519 SAMPLE-KEY-NOT-REAL", paired: true, projectsFolder: "~/Development",
                                 osVersion: "26.1", arch: "arm64")
    static let den = Workhorse(id: "den", name: "Den", user: "alex", mainAddress: "den",
                               hostKey: "ssh-ed25519 SAMPLE-KEY-NOT-REAL", paired: true, osVersion: "26.1", arch: "arm64")
    static let spare = Workhorse(id: "spare", name: "Spare", user: "alex", mainAddress: "spare",
                                 hostKey: "ssh-ed25519 SAMPLE-KEY-NOT-REAL", paired: true, osVersion: "26.1", arch: "arm64")
    static let workhorses = [attic, den, spare]

    /// Where each Ready Mac answered: two addresses, so the stand-in ssh tells the calls apart.
    static let atticAt = "192.168.1.20"
    static let denAt = "192.168.1.21"

    /// Attic's desks, from a script that takes `--clone`; Den's, from one that doesn't.
    static let atticDesks = SampleDesks(version: "0.14.0")
    static let denDesks = SampleDesks([SampleDesks.Desk(name: "shop", windows: SampleDesks.windows(1, ["zsh"]),
                                                        folder: "/Users/alex/Development/shop", command: "",
                                                        permanent: false, isOpen: true)],
                                      nextWindow: 2, version: "0.13.0")

    /// The stand-in ssh: a call to Attic's address reaches Attic's desks, one to Den's reaches Den's.
    static let ssh = SampleSSH(desks: atticDesks, byTarget: ["alex@\(atticAt)": atticDesks, "alex@\(denAt)": denDesks])

    /// The sample's own folder, under the temporary folder: its saved list, and a stand-in key file (made-up text, not
    /// a key) so that `HostCommands` finds a usable key. Never the real support folder or `~/.ssh`.
    public static let paths: Paths = {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macmosh-sample-repository-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let paths = Paths(supportDir: root.appendingPathComponent("support", isDirectory: true),
                          sshDir: root.appendingPathComponent("ssh", isDirectory: true))
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: paths.sshDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let key = paths.defaultIdentity
            try Data("stand-in for the window-repository sample, not a key\n".utf8).write(to: key)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.path)
            try WorkhorseStore(paths: paths).save(workhorses)
        } catch {
            MenuLog.write("sample: the repository sample's folder was not made")
        }
        return paths
    }()

    /// What a check finds: Attic and Den Ready with their desks as they are now, Spare Locked.
    static func gathered(_ list: [Workhorse]) -> [Gathered] {
        list.map { w in
            switch w.id {
            case attic.id: return .checked(result(w, desks: atticDesks, at: atticAt))
            case den.id: return .checked(result(w, desks: denDesks, at: denAt))
            default:
                return .checked(CheckResult(workhorse: w, state: .locked, status: nil, probes: ProbeSet(), answeredAt: nil,
                                            homeReachable: nil, checkedAt: Date()))
            }
        }
    }

    static func result(_ w: Workhorse, desks: SampleDesks, at address: String) -> CheckResult {
        CheckResult(workhorse: w, state: .ready(signIns: true), status: try? HostStatus.parse(desks.report()),
                    probes: ProbeSet(), answeredAt: address, homeReachable: true, checkedAt: Date())
    }

    /// The real refresher, reading the sample's saved list, with checks that take as long as the forms sample's.
    @MainActor static func refresher() -> MenuRefresher {
        let store = WorkhorseStore(paths: paths)
        return MenuRefresher(
            load: { try store.load() },
            gather: { list in
                try? await Task.sleep(for: SampleForms.checkTakes)
                return gathered(list)
            },
            save: { _ in })
    }
}
#endif
