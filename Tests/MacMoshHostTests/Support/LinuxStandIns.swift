import Foundation

/// Stand-ins that make `host/macmosh-host` take its Linux branch on this Mac (issue #225). Nothing here proves
/// what GNU or systemd tools do: each stand-in answers the way the design says the Linux tool answers, and the
/// `host-linux` runner job checks the real ones.
///
/// - `uname -s` prints `Linux` and `uname -m` prints `x86_64`; anything else goes to the real `uname`.
/// - `id -un` prints `alex`, or what the file `<home>/id-un` holds when it exists (an empty file: no name).
/// - `stat -c %Y` and `stat -c %a` (the GNU forms) are run as the BSD `stat -f %m` and `stat -f %Lp`.
/// - `ps -o tty= -p <pid>` prints `?` where macOS prints `??`, as procps is expected to (unverified).
/// - `loginctl show-user` prints what `<home>/linger` holds, or `no`; with `<home>/loginctl-fails` every
///   `loginctl` call fails.
/// - `sw_vers`, `pmset`, `fdesetup`, `scutil`, `security`, `ipconfig` and `route` only note that they ran.
///
/// Every stand-in writes its arguments, one call a line, to `<home>/<tool>.log`.
extension HostHarness {
    /// The file the script reads instead of `/etc/os-release` (`MACMOSH_OS_RELEASE`).
    var osReleaseURL: URL { home.appendingPathComponent("os-release") }

    /// An Ubuntu 24.04 os-release, with the quotes and the extra keys a real one has.
    static let ubuntuOSRelease = """
        PRETTY_NAME="Ubuntu 24.04.1 LTS"
        NAME="Ubuntu"
        VERSION_ID="24.04"
        VERSION="24.04.1 LTS (Noble Numbat)"
        ID=ubuntu
        ID_LIKE=debian

        """

    /// The macOS tools a Linux branch must never run.
    static let macOnlyTools = ["sw_vers", "pmset", "fdesetup", "scutil", "security", "ipconfig", "route"]

    /// Makes every later call take the Linux branch. Call it before `start`: the desk server hands its PATH and
    /// environment to the hooks that run the script again.
    func actAsLinux(osRelease: String = HostHarness.ubuntuOSRelease) throws {
        try osRelease.write(to: osReleaseURL, atomically: true, encoding: .utf8)
        setEnvironment("MACMOSH_OS_RELEASE", osReleaseURL.path)
        try stub("uname", script: """
            echo "$*" >> "$HOME/uname.log"
            case "$*" in
                -s) echo Linux ;;
                -m) echo x86_64 ;;
                *) exec /usr/bin/uname "$@" ;;
            esac
            """)
        try stub("id", script: """
            if [ "$*" = "-un" ]; then
                echo "$*" >> "$HOME/id.log"
                if [ -f "$HOME/id-un" ]; then cat "$HOME/id-un"; else echo alex; fi
                exit 0
            fi
            exec /usr/bin/id "$@"
            """)
        try stub("stat", script: """
            echo "$*" >> "$HOME/stat.log"
            if [ "$#" = 3 ] && [ "$1" = "-c" ]; then
                case "$2" in
                    %Y) exec /usr/bin/stat -f %m "$3" ;;
                    %a) exec /usr/bin/stat -f %Lp "$3" ;;
                esac
            fi
            exec /usr/bin/stat "$@"
            """)
        try stub("ps", script: """
            echo "$*" >> "$HOME/ps.log"
            if [ "$#" = 4 ] && [ "$1" = "-o" ] && [ "$2" = "tty=" ] && [ "$3" = "-p" ]; then
                /bin/ps "$@" | awk '{ if (NF == 1 && $1 == "??") print "?"; else print }'
                exit 0
            fi
            exec /bin/ps "$@"
            """)
        try stub("loginctl", script: """
            echo "$*" >> "$HOME/loginctl.log"
            [ ! -f "$HOME/loginctl-fails" ] || { echo "loginctl: failed" >&2; exit 1; }
            case "$1" in
                show-user) if [ -f "$HOME/linger" ]; then cat "$HOME/linger"; else echo no; fi ;;
            esac
            exit 0
            """)
        for tool in Self.macOnlyTools {
            try stub(tool, script: """
                echo "$*" >> "$HOME/\(tool).log"
                exit 1
                """)
        }
    }

    /// A stand-in `systemd-run` that notes its arguments and runs the command after `--`, or fails when
    /// `<home>/systemd-run-fails` exists.
    func stubSystemdRun() throws {
        try stub("systemd-run", script: """
            echo "$*" >> "$HOME/systemd-run.log"
            [ ! -f "$HOME/systemd-run-fails" ] || exit 1
            while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do shift; done
            shift
            exec "$@"
            """)
    }

    /// The lines a stand-in wrote to `<home>/<tool>.log`, oldest first.
    func standInCalls(_ tool: String) -> [String] {
        let text = (try? String(contentsOf: home.appendingPathComponent("\(tool).log"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// Writes `text` to `<home>/<name>`, for the stand-ins' switches (`linger`, `id-un`, `loginctl-fails`).
    func setStandIn(_ name: String, _ text: String) throws {
        try text.write(to: home.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}
