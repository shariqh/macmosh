import CryptoKit
import Foundation
@testable import MacMoshKit
import Testing

private let environment = ProcessInfo.processInfo.environment

private struct DiagnosisTimedOut: Error, CustomStringConvertible {
    var description: String { "no whole file within 120 seconds" }
}

extension HostScriptTests {
    /// Design #261, task 1: the tools probe (`.github/workflows/tools-probe.yml`) runs this on GitHub's Macs, and only
    /// with `MACMOSH_LIVE_TOOLS=1`; every other run skips it and downloads nothing. For each pin it fetches the real
    /// files through `ToolFetcher`, which checks the archive's size and SHA-256 and each program's stored path, size
    /// and SHA-256, writes the checked programs into `MACMOSH_LIVE_TOOLS_BIN`, and copies them with the fix's own
    /// commands into the temporary home `MACMOSH_LIVE_TOOLS_HOME`, which the workflow's later steps use. Each fact is
    /// printed on a line that starts with `live-tools:`, so the job log holds it.
    ///
    /// For mosh it writes and copies `mosh-server` alone, the one program the fix sends to a remote Mac, and compares the
    /// first line of `mosh-server --version` with the pin. `LiveMoshTests`, below, runs the rest of mosh on this Mac.
    @Suite struct LiveToolDownloadTests {
        /// The folder beside the programs' that holds what the workflow reads back: `<program>.version-line`, the line
        /// the pin expects from `<program> -V`.
        static let factsFolder = "tools-facts"
        static let licencesFolder = "tools-licenses"

        fileprivate static func say(_ line: String) { print("live-tools: \(line)") }

        fileprivate static func folder(_ name: String) throws -> URL {
            let path = try #require(environment[name], "\(name) must name a folder for the tools probe")
            try #require(path.hasPrefix("/"), "\(name) must be an absolute path, not \(path)")
            let url = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }

        private static func sha256(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }

        private static func write(_ data: Data, to url: URL, mode: Int) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        }

        /// `xattr -l` of a file on one line, or `none`: a quarantine mark shows as `com.apple.quarantine`.
        fileprivate static func attributes(_ url: URL) async -> String {
            let r = await ProcessRunner().run("/usr/bin/xattr", ["-l", url.path], environment: [:], stdin: nil,
                                              timeout: .seconds(30))
            let text = (r.stdout + r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            return r.exitCode == 0 && text.isEmpty ? "none" : text.replacingOccurrences(of: "\n", with: "; ")
        }

        /// What tmux's copy test asks for; mosh's programs answer `--version`.
        private static func versionArguments(_ program: String) -> [String] {
            program == "tmux" ? ["-V"] : ["--version"]
        }

        /// The program's version run: every line joined with "; ", its first line alone (a pin's `versionLine` is a first
        /// line, and `mosh-server --version` prints five), and the exit code and standard error on the same log line.
        fileprivate static func version(_ url: URL, _ program: String,
                                        environment: [String: String]) async -> (line: String, first: String, said: String) {
            let v = await ProcessRunner().run(url.path, versionArguments(program), environment: environment,
                                              stdin: nil, timeout: .seconds(30))
            let line = v.stdout.trimmingCharacters(in: .newlines).replacingOccurrences(of: "\n", with: "; ")
            let first = v.stdout.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let stderr = v.stderr.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "; ")
            return (line, first, "'\(line)' (exit \(v.exitCode), stderr '\(stderr)')")
        }

        /// The program whose first version line is the pin's `versionLine`: tmux itself, or mosh's `mosh-server`.
        static func versionProgram(_ pin: ToolPin) -> String { pin.name == "mosh" ? "mosh-server" : pin.name }

        /// The diagnosis's cap on a download and on gunzip's output, well above any pinned size.
        private static let diagnosisCap = 64 * 1024 * 1024

        /// Which stage refused the pin, printed only, after `fetch` threw: the archive as received, gunzip and unpack
        /// of it, and the licence file as received. Nothing here throws, so the test reports `fetch`'s own error.
        private static func diagnose(_ pin: ToolPin) async {
            if let archive = await received(pin.archive, "archive", of: pin.name) {
                let limit = pin.members.map(\.size).reduce(ToolFetcher.headroom, +)
                do {
                    let tar = try ToolFetcher.gunzip([UInt8](archive), limit: diagnosisCap)
                    say("\(pin.name): gunzip: \(tar.count) bytes inflated (the fetcher allows \(limit))")
                } catch { say("\(pin.name): gunzip: throws \(named(error))") }
                do {
                    _ = try ToolFetcher.unpack(archive, members: pin.members)
                    say("\(pin.name): unpack: works")
                } catch { say("\(pin.name): unpack: throws \(named(error))") }
            }
            _ = await received(pin.licences, "licence file", of: pin.name)
        }

        /// The file as received, the fetcher's way (`UpdateFetch`, its User-Agent and idle limit) but capped at
        /// `diagnosisCap` and given two minutes in all; its size and SHA-256 are printed next to the pin's.
        private static func received(_ file: PinnedFile, _ what: String, of name: String) async -> Data? {
            do {
                let (bytes, digest) = try await withThrowingTaskGroup(of: (Data, String).self) { group in
                    group.addTask {
                        let body = try await UpdateFetch.follow(file.address, network: URLSessionUpdateNetwork(),
                                                                headers: ["User-Agent": "MacMosh/\(MacMoshInfo.version)"],
                                                                timeout: UpdateDownloader.idleTimeout,
                                                                byteLimit: Int64(diagnosisCap))
                        return try await UpdateFetch.collect(body, maxBytes: diagnosisCap)
                    }
                    group.addTask { try await Task.sleep(for: .seconds(120)); throw DiagnosisTimedOut() }
                    defer { group.cancelAll() }
                    return try await group.next()!
                }
                say("\(name): \(what) as received: \(bytes.count) bytes, SHA-256 \(digest) "
                    + "(pinned \(file.size) bytes, SHA-256 \(file.sha256))")
                return bytes
            } catch {
                say("\(name): \(what) as received: none, \(named(error))")
                return nil
            }
        }

        /// An error as the log may hold it. MacMosh's own problems print as their case names. Any other error prints
        /// as its domain and code only: a URL error's description holds the signed address the download was sent on to.
        fileprivate static func named(_ error: Error) -> String {
            switch error {
            case is ToolFetchProblem, is FetchProblem, is CollectProblem, is DiagnosisTimedOut, is CancellationError:
                return "\(error)"
            default:
                let other = error as NSError
                return "\(other.domain) \(other.code)"
            }
        }

        @Test(.enabled(if: environment["MACMOSH_LIVE_TOOLS"] == "1",
                       "downloads the real tools; the tools probe sets MACMOSH_LIVE_TOOLS=1"),
              arguments: ToolPins.all)
        func theRealFilesArriveCheckedAndTheFixCopiesThem(pin: ToolPin) async throws {
            let bin = try Self.folder("MACMOSH_LIVE_TOOLS_BIN")
            let home = try Self.folder("MACMOSH_LIVE_TOOLS_HOME")
            let side = bin.deletingLastPathComponent()
            let facts = side.appendingPathComponent(Self.factsFolder)
            try FileManager.default.createDirectory(at: facts, withIntermediateDirectories: true)

            let fetched: FetchedTool
            do {
                fetched = try await ToolFetcher(network: URLSessionUpdateNetwork()).fetch(pin)
            } catch {
                Self.say("\(pin.name): fetch threw \(Self.named(error))")
                await Self.diagnose(pin)
                throw error
            }
            Self.say("\(pin.name) \(pin.version): archive \(pin.archive.address.absoluteString), \(pin.archive.size) bytes, "
                     + "SHA-256 \(pin.archive.sha256) (checked by ToolFetcher)")
            Self.say("\(pin.name): licences \(pin.licences.address.absoluteString), \(fetched.licences.count) bytes, "
                     + "SHA-256 \(Self.sha256(fetched.licences))")
            let licences = side.appendingPathComponent("\(Self.licencesFolder)/\(pin.name)-LICENSES.tar.gz")
            try Self.write(fetched.licences, to: licences, mode: 0o644)

            // As ToolCopyCommandTests runs them: startup files and the home point at the temporary home only.
            let shell = ["HOME": home.path, "ZDOTDIR": home.path, "BASH_ENV": "", "ENV": "",
                         "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            // Only the programs the fix copies to a remote Mac (`WorkhorseChecks.toolsFix`).
            for member in pin.members where ["tmux", "mosh-server"].contains(member.path) {
                let program = member.path
                let bytes = try #require(fetched.programs[program], "\(pin.name): no \(program) in what was fetched")
                Self.say("\(program): stored path '\(program)', \(bytes.count) bytes, SHA-256 \(Self.sha256(bytes))")
                #expect(bytes.count == member.size && Self.sha256(bytes) == member.sha256)
                let written = bin.appendingPathComponent(program)
                try Self.write(bytes, to: written, mode: 0o755)
                Self.say("\(program): written to \(written.path); xattr -l: \(await Self.attributes(written))")
                // Run before the copy, whose version test prints nothing and removes a copy that fails it, so the
                // log keeps what this program prints, or why it will not run.
                Self.say("\(program): as written, \(Self.versionArguments(program).joined(separator: " ")) prints "
                         + (await Self.version(written, program, environment: shell)).said)

                // The fix's two commands in its order, licences first, each with its bytes on standard input.
                let licenceCopy = Checklist.licenceCopyCommand(name: pin.name, token: HostInstaller.newToken(),
                                                               byteCount: fetched.licences.count)
                let l = await ProcessRunner().run("/bin/sh", ["-c", licenceCopy], environment: shell,
                                                  stdin: fetched.licences, timeout: .seconds(120))
                try #require(!l.timedOut && l.exitCode == 0, "licence copy: exit \(l.exitCode), stderr \(l.stderr)")
                let copy = Checklist.toolCopyCommand(name: program, token: HostInstaller.newToken(), byteCount: bytes.count,
                                                     versionTest: Checklist.versionTest(program: program, version: pin.version))
                let c = await ProcessRunner().run("/bin/sh", ["-c", copy], environment: shell, stdin: bytes,
                                                  timeout: .seconds(120))
                try #require(!c.timedOut && c.exitCode == 0, "\(program) copy: exit \(c.exitCode), stderr \(c.stderr)")
                let copied = home.appendingPathComponent(".macmosh/tools/bin/\(program)")
                #expect(try Data(contentsOf: copied) == bytes)
                Self.say("\(program): copied to \(copied.path); xattr -l: \(await Self.attributes(copied))")

                let (_, first, said) = await Self.version(copied, program, environment: shell)
                Self.say("\(program): version line \(said)")
                if program == Self.versionProgram(pin) {
                    Self.say("\(program): first line '\(first)' (the pin expects '\(pin.versionLine)')")
                    #expect(first == pin.versionLine)
                    try Data((pin.versionLine + "\n").utf8).write(to: facts.appendingPathComponent("\(program).version-line"))
                }
            }
            Self.say("\(pin.name): done")
        }
    }
}
