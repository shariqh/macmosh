import CryptoKit
import Foundation
import MacMoshKit
import Testing

/// The two release workflows, read from the checkout (issue #36; plan Tasks 12 to 14). Nobody may run them, so these
/// tests read them: the reader is `WorkflowFile`.
enum ReleaseWorkflows {
    static let producerPath = ".github/workflows/macos-release.yml"
    static let protectedPath = ".github/workflows/macos-release-protected.yml"
    /// Stage 3 (issue #246): the layout and picture workflow, which is no release workflow and holds no secret.
    static let picturesPath = ".github/workflows/disk-image-pictures.yml"

    /// The three actions and the commits they are pinned to (plan Global Constraints, read again 2026-11-29 with
    /// `gh api repos/<action>/commits/<tag> --jq .sha`; each tag is its action's latest release).
    static let pins: [String: (sha: String, tag: String)] = [
        "actions/checkout": ("3d3c42e5aac5ba805825da76410c181273ba90b1", "v7.0.1"),
        "actions/upload-artifact": ("cf430e030ddbb5b0abf93d22962f4752f3646cd9", "v7.0.2"),
        "actions/download-artifact": ("9000827ccba6bdab643e8b6fd33ac0654aef8333", "v8.0.2"),
    ]

    static func load(_ path: String) throws -> WorkflowFile {
        try WorkflowFile(HostHarness.repoRoot().appendingPathComponent(path))
    }

    static func producer() throws -> WorkflowFile { try load(producerPath) }
    static func protected() throws -> WorkflowFile { try load(protectedPath) }
    static func both() throws -> [(path: String, file: WorkflowFile)] {
        [(producerPath, try producer()), (protectedPath, try protected())]
    }

    /// A step's name, or `uses:<action>` for an unnamed step that uses an action.
    static func label(_ step: Step) -> String {
        if let name = step.name { return name }
        if let uses = step.uses { return "uses:" + (uses.split(separator: "@").first.map(String.init) ?? uses) }
        return "?"
    }

    /// The step of a job with that name.
    static func step(_ file: WorkflowFile, job: String, named name: String) -> Step? {
        file.jobs.first { $0.id == job }?.steps.first { $0.name == name }
    }

    /// A line with what stands between double quotes taken out, so that a sentence that names `codesign --display` is not
    /// read as a command.
    static func outsideQuotes(_ line: String) -> String {
        line.replacingOccurrences(of: #""[^"]*""#, with: "\"\"", options: .regularExpression)
    }

    /// The targets of a line's redirections (`> file`, `2> file`, `>> file`, `&> file`), quotes removed; `2>&1` has none.
    static func redirectTargets(_ line: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: #"(?:\d*|&)>>?\s*"?([^"\s&|;]+)"#) else { return [] }
        let range = NSRange(line.startIndex..., in: line)
        return expression.matches(in: line, range: range).compactMap { match in
            Range(match.range(at: 1), in: line).map { String(line[$0]) } }
    }

    /// The lines that run `codesign` with `-d` or `--display` among its options, in any order, and do not send its output to a
    /// file: no redirection at all, one to a `/dev/` file other than `/dev/null` (`/dev/stdout`, `/dev/stderr`, `/dev/tty`,
    /// `/dev/fd/..`), or a pipe. Its output names the owner of a certificate, and only one line of it may ever be read (plan
    /// Global Constraints; pre-flight ruling P-5). A sentence in double quotes that names the command is not a command.
    static func wholeDisplayOutputs(_ lines: [String]) -> [String] {
        lines.filter { line in
            let bare = outsideQuotes(line)
            guard matches(bare, #"codesign\s+(?:.*\s)?(-d[A-Za-z]*|--display)\b"#) else { return false }
            let targets = redirectTargets(line).filter { $0 != "/dev/null" }
            if targets.isEmpty || targets.contains(where: { $0.hasPrefix("/dev/") }) { return true }
            return bare.replacingOccurrences(of: "||", with: "").contains("|")
        }
    }

    /// The code lines of the pictures script that name one of the two files `codesign --display` writes (or the variables
    /// that hold their names) in a way that could print them. Allowed: the assignment that names the file, the call that
    /// redirects `codesign` into it, the `grep -m 1` that reads the one named line, and `describe_display`, whose own body
    /// is checked by `describeDisplayProblems`. So `cat`, `head`, `tail`, `sed`, `awk`, `tee`, `$(<file)` and `echo` of
    /// the file are caught, with the line shown.
    static func displayFileProblems(_ lines: [String]) -> [String] {
        let names = ["image-display.txt", "app-display.txt", "image_display", "app_display"]
        let allowed = [#"^\s*(image|app)_display="\$work/(image|app)-display\.txt"\s*$"#,
                       #"^\s*lim \d+ codesign\s[^;|&]*>\s*"\$(image|app)_display"\s+2>&1\s*$"#,
                       #"^\s*(image|app)_line=\$\(grep -m 1 '\^(Identifier=|CandidateCDHashFull sha256=)' "\$(image|app)_display" \|\| true\)\s*$"#,
                       #"^\s*(image|app)_line=\$\(describe_display "\$(image|app)_display" "\$status"\)\s*$"#]
        return lines.filter { line in names.contains { line.contains($0) } && !allowed.contains { matches(line, $0) } }
    }

    /// The lines of `describe_display`'s body that use its file argument other than as the input of `grep -q` or `wc -l`
    /// (the only things that print a yes, a no or a number and nothing of the file).
    static func describeDisplayProblems(_ body: [String]) -> [String] {
        // The echo line is literal text, `$2`, the four yes or no variables and one `wc -l` of the file, from its first
        // character to its last: nothing else may stand in it, and so `"$1"` stands once.
        let text = #"(?:[^$"\\`]|\\.|\$2|\$(?:starts|has)_\w+)*"#
        let allowed = [#"^\s*grep -q '[^']*' "\$1" && \w+=yes$"#,
                       #"^\s*echo ""# + text + #"\$\(wc -l < "\$1" \| tr -d ' '\)"# + text + #""\s*$"#]
        return body.filter { line in line.contains("$1") && !allowed.contains { pattern in matches(line, pattern) } }
    }

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The regular expression the Build job gives `swift test --filter`: one whole suite segment named `Release…Tests`.
    static let testFilter = "[./]Release[A-Za-z]*Tests/"

    /// The steps that run a disk image tool, `diskutil` or `hdiutil` (design section 4.4; issue #276), each as
    /// `<job id>/<step name>`, in the design's order. A task that adds such a step appends its entry here; the entry fails
    /// the limit rule below until the step exists.
    static let imageToolSteps = ["build/Make and check an ad hoc disk image", "sign/Make the disk image", "sign/Check the disk image",
                               "notarize/Check the disk image again", "notarize/Check the stapled disk image",
                               "check-download/Open the disk image", "check-download/Close the disk image"]

    /// The jobs of the protected workflow; every other job id of an entry names a job of the producer.
    static let protectedJobs: Set<String> = ["authorize", "verify-handoff", "sign", "notarize", "verify-publication",
                                             "publish", "check-download"]

    static func workflowPath(job: String) -> String { protectedJobs.contains(job) ? protectedPath : producerPath }

    /// What is wrong with the steps that run a disk image tool: a listed step that is missing or has no ten-minute limit,
    /// and a step outside the list with a line (by text) that contains `diskutil` or `hdiutil`.
    static func imageToolProblems(producer: WorkflowFile, protected: WorkflowFile, listed: [String] = imageToolSteps) -> [String] {
        var problems: [String] = []
        for entry in listed {
            let parts = entry.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { problems.append("\(entry): not <job>/<step>"); continue }
            let file = workflowPath(job: parts[0]) == protectedPath ? protected : producer
            guard let step = step(file, job: parts[0], named: parts[1]) else { problems.append("\(entry): no such step"); continue }
            if step.timeoutMinutes != "10" { problems.append("\(entry): timeout-minutes is \(step.timeoutMinutes ?? "not set")") }
        }
        for (path, file) in [(producerPath, producer), (protectedPath, protected)] {
            for job in file.jobs {
                for step in job.steps where ["diskutil", "hdiutil"].contains(where: { (step.run ?? "").contains($0) })
                    && !listed.contains("\(job.id)/\(step.name ?? "")") {
                    problems.append("\(path) \(job.id): \(label(step)) runs a disk image tool and is not in the list") } } }
        return problems
    }

    // MARK: The rules, as functions, so that a test can also show that each catches a broken copy of the file

    /// Design section 5's map: each secret and variable, its kind, and the only steps whose `env:` may name it.
    static let designValues: [String: (kind: String, steps: Set<String>)] = {
        let importStep = "sign/Import the signing certificate"
        let notarizeSteps: Set<String> = ["notarize/Notarize and staple", "notarize/Notarize and staple the disk image"]
        return ["APPLE_DEVELOPER_ID_P12_BASE64": ("secrets", [importStep]),
                "APPLE_DEVELOPER_ID_P12_PASSWORD": ("secrets", [importStep]),
                "APPLE_DEVELOPER_IDENTITY": ("vars", [importStep]),
                "APPLE_TEAM_ID": ("vars", [importStep, "sign/Check team", "sign/Check the disk image", "notarize/Check the signed app again",
                                           "notarize/Check the disk image again"]),
                "APPLE_NOTARY_PRIVATE_KEY_BASE64": ("secrets", notarizeSteps),
                "APPLE_NOTARY_KEY_ID": ("vars", notarizeSteps),
                "APPLE_NOTARY_ISSUER_ID": ("vars", notarizeSteps)]
    }()

    /// A secret or a variable, however it is spelt: `secrets.X`, `secrets . X`, `secrets['X']`, `vars.X`.
    static let secretOrVariable = #"\b(secrets|vars)\s*[.\[]"#

    /// Where secrets and variables are named, against a map of the allowed ones (an empty map allows none): every line
    /// that names one, however it is spelt, must be a value in some step's `env:`, written `${{ <kind>.<NAME> }}` under
    /// its own name `NAME`, and each must be in exactly the steps the map gives.
    static func valueProblems(_ file: WorkflowFile, allowed: [String: (kind: String, steps: Set<String>)]) -> [String] {
        var problems: [String] = []
        let envLines = file.stepEnvValueLines
        for (n, line) in file.text.components(separatedBy: "\n").enumerated()
            where line.contains("APPLE_") || matches(line, secretOrVariable) {
            if !envLines.contains(n + 1) { problems.append("\(n + 1): not a step's env value: \(line)") } }
        var seen: [String: Set<String>] = [:]
        for job in file.jobs {
            for step in job.steps {
                let place = "\(job.id)/\(label(step))"
                for (name, value) in step.env where name.hasPrefix("APPLE_") || matches(value, secretOrVariable) {
                    guard let kind = allowed[name]?.kind, value == "${{ \(kind).\(name) }}" else {
                        problems.append("\(place): \(name) is \(value)")
                        continue }
                    seen[name, default: []].insert(place) } } }
        for name in Set(allowed.keys).union(seen.keys) where seen[name] != allowed[name]?.steps {
            problems.append("\(name) is named in \(seen[name] ?? []), not \(allowed[name]?.steps ?? [])") }
        return problems
    }

    /// authorize's condition, whole: a successful producer run from this repository, of a push and nothing else
    /// (issue #231: no hand start).
    static func authorizeConditionHolds(_ file: WorkflowFile) -> Bool {
        file.jobs.first?.id == "authorize" && file.jobs.first?.condition == "github.event.workflow_run.conclusion == 'success' && "
            + "github.event.workflow_run.head_repository.full_name == github.repository && "
            + "github.event.workflow_run.event == 'push'"
    }

    /// The jobs that set permissions of their own, whatever the shape.
    static func jobsWithPermissions(_ file: WorkflowFile) -> [String] { file.jobs.filter { !$0.permissions.isEmpty }.map(\.id) }

    /// The jobs that name an environment, whatever the shape, and the name each gives.
    static func jobsWithAnEnvironment(_ file: WorkflowFile) -> [String] {
        file.jobs.compactMap { job in job.environment.map { "\(job.id)=\($0)" } }
    }

    /// The only steps with an `if:`, and their conditions; no step or job anywhere continues on error.
    static let stepConditions: [String: String] = [
        "sign/Remove the signing keychain": "always()",
        "check-download/Download as a user would": "needs.authorize.outputs.kind == 'release'",
        "check-download/Close the disk image": "always()",
        "check-download/Write the table": "always()"]

    /// The steps of several lines that go on after a failure on purpose, each as `<job id>/<step name>`, with the first line
    /// that is not a comment, which `stopProblems` holds them to instead of `set -euo pipefail`.
    static let stepsThatGoOnAfterAFailure: [String: String] = [
        "check-download/Record whether the quarantine flag came along": "if xattr -p com.apple.quarantine dist/download/unpacked/MacMosh.app > /dev/null 2>&1; then",
        "check-download/Record whether the quarantine flag came along from the disk image":
            "if xattr -p com.apple.quarantine dist/download/from-image/MacMosh.app > /dev/null 2>&1; then",
        "check-download/Write the table": "set -uo pipefail"]

    /// A step whose `run` has more than one line must stop at its first failure: the first line that is not a comment is
    /// `set -euo pipefail`, or, for a step in `stepsThatGoOnAfterAFailure`, the line that table gives. A one-line `run` is exempt.
    static func stopProblems(_ file: WorkflowFile) -> [String] {
        var problems: [String] = []
        for job in file.jobs {
            for step in job.steps {
                let lines = (step.run ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                guard lines.count > 1 else { continue }
                let place = "\(job.id)/\(label(step))"
                let found = lines.first { !$0.hasPrefix("#") } ?? ""
                if found != (stepsThatGoOnAfterAFailure[place] ?? "set -euo pipefail") { problems.append("\(place): first line is \(found)") } } }
        return problems
    }

    static func conditionProblems(_ file: WorkflowFile) -> [String] {
        var problems = file.text.contains("continue-on-error") ? ["continue-on-error"] : []
        for job in file.jobs {
            for step in job.steps where step.condition != stepConditions["\(job.id)/\(label(step))"] {
                problems.append("\(job.id)/\(label(step)): if \(step.condition ?? "none")") } }
        return problems
    }

    /// A run that traces its commands (in any spelling: `set -x`, `set -euxo pipefail`, `xtrace`), or uses a tool
    /// only one of the two shells' systems has.
    static func runProblems(_ run: String) -> [String] {
        var problems = ["xtrace", "sed -i", "date -d", "readlink -f", "mapfile"].filter { run.contains($0) }
        for pattern in [#"(^|[\s;&|(])set\s+-[A-Za-z]*x"#, #"(^|[\s;&|(/])bash\s+-[A-Za-z]*x"#] where matches(run, pattern) {
            problems.append(pattern) }
        return problems
    }

    /// verify-handoff: both downloads from the producer's run, the gate on the producer's zip, the producer's context
    /// compared byte for byte, and exactly the zip and its context handed on.
    static func handoffProblems(_ file: WorkflowFile) -> [String] {
        guard let job = file.jobs.first(where: { $0.id == "verify-handoff" }) else { return ["no verify-handoff"] }
        var problems: [String] = []
        let labels = ["uses:actions/checkout", "uses:actions/download-artifact", "uses:actions/download-artifact", "Check the handoff",
                      "uses:actions/upload-artifact"]
        guard job.steps.map(label) == labels else { return ["steps \(job.steps.map(label))"] }
        for (step, name) in [(job.steps[1], "release-context"), (job.steps[2], "release-unsigned")]
            where step.with != ["name": name, "path": "dist/upstream", "run-id": "${{ github.event.workflow_run.id }}", "github-token": "${{ github.token }}"] {
            problems.append("\(name): \(step.with)") }
        let run = job.steps[3].run ?? ""
        for part in ["scripts/release-tag-gate.sh context --ref \"$RELEASE_REF\" --sha \"$RELEASE_COMMIT\" \\\n"
                        + "  --zip dist/upstream/MacMosh-unsigned.zip --output dist/protected-handoff/release-context.json\n",
                     "if ! cmp -s dist/upstream/release-context.json dist/protected-handoff/release-context.json; then\n"
                        + "  echo \"verify-handoff: FAILED: the producer's context is not the one the gate writes for this zip.\" >&2\n  exit 1\nfi\n",
                     "cp dist/upstream/MacMosh-unsigned.zip dist/protected-handoff/\n",
                     "if [ \"$listed\" != \"MacMosh-unsigned.zip release-context.json \" ]; then\n"] where !run.contains(part) {
            problems.append(part) }
        if job.steps[4].with["name"] != "protected-handoff" || job.steps[4].with["path"] != "dist/protected-handoff" {
            problems.append("upload \(job.steps[4].with)") }
        return problems
    }

    /// The thirteen steps that check the public disk image, after the zip's steps and before the table: name, id and the
    /// table variable that holds the step's outcome (the quarantine record has none: its row is a value).
    static let imageSteps: [(name: String, id: String, variable: String?)] = [
        ("Download the disk image as a user would", "image-download", "IMAGE_DOWNLOAD"),
        ("Check the disk image's checksum", "image-checksum", "IMAGE_CHECKSUM"),
        ("Mark the disk image as downloaded", "image-mark", "IMAGE_MARK"),
        ("Check the disk image's signature", "image-signature", "IMAGE_SIGNATURE"),
        ("Check the disk image's ticket", "image-ticket", "IMAGE_TICKET"),
        ("Check Gatekeeper on the disk image", "image-gatekeeper", "IMAGE_GATEKEEPER"),
        ("Open the disk image", "image-open", "IMAGE_OPEN"),
        ("Copy the app out", "image-copy", "IMAGE_COPY"),
        ("Record whether the quarantine flag came along from the disk image", "image-quarantine", nil),
        ("Check the copied app", "image-app", "IMAGE_APP"),
        ("Check that the disk image's app is the zip's app", "image-same-app", "IMAGE_SAME_APP"),
        ("Run macmosh --version from the disk image's copy", "image-version", "IMAGE_VERSION"),
        ("Close the disk image", "image-close", "IMAGE_CLOSE")]

    /// The rows the table writes for the image after today's rows, in order, as the lines of the table's `run`.
    static let imageTableLines = [
        "row \"Disk image download\" \"$IMAGE_DOWNLOAD\"",
        "row \"Disk image checksum\" \"$IMAGE_CHECKSUM\"",
        "row \"Disk image marked as downloaded\" \"$IMAGE_MARK\"",
        "row \"Disk image signature\" \"$IMAGE_SIGNATURE\"",
        "row \"Disk image ticket\" \"$IMAGE_TICKET\"",
        "row \"Gatekeeper on the disk image\" \"$IMAGE_GATEKEEPER\"",
        "row \"Disk image opened\" \"$IMAGE_OPEN\"",
        "row \"App copied out\" \"$IMAGE_COPY\"",
        "echo \"| Quarantine flag on the app from the disk image | $image_quarantine |\"",
        "row \"Copied app's signature and Gatekeeper\" \"$IMAGE_APP\"",
        "row \"Same app as the zip\" \"$IMAGE_SAME_APP\"",
        "row \"macmosh --version from the disk image\" \"$IMAGE_VERSION\"",
        "if [ \"$IMAGE_CLOSE\" = success ]; then",
        "echo \"| Disk image closed | $image_close |\"",
        "else",
        "echo \"| Disk image closed | FAIL (${IMAGE_CLOSE:-not run}) |\"",
        "fi"]

    /// check-download, the only job that runs the built app: its steps in the design's order, the public download of a
    /// release, the placeholder quarantine flags, the three checks, the thirteen steps of the disk image, and a table that
    /// is always written from each outcome. Issue #231: no download of a run's artifact and no other kind.
    static func checkDownloadProblems(_ file: WorkflowFile) -> [String] {
        guard let job = file.jobs.first(where: { $0.id == "check-download" }) else { return ["no check-download"] }
        let labels = ["Describe the runner", "Download as a user would", "Check the checksum",
                      "Mark the zip as downloaded", "Unpack it", "Record whether the quarantine flag came along", "Check the signature",
                      "Check the ticket", "Check Gatekeeper", "Run macmosh --version"] + imageSteps.map(\.name) + ["Write the table"]
        guard job.steps.map(label) == labels else { return ["steps \(job.steps.map(label))"] }
        var problems: [String] = []
        let s = job.steps
        func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }
        func named(_ name: String) -> Step { s.first { $0.name == name }! }
        expect(s[1].condition == stepConditions["check-download/Download as a user would"]
               && (s[1].run ?? "").contains("curl --fail --silent --show-error --location --retry 3 --proto '=https' --proto-redir '=https' \\\n"
                                            + "    --output \"dist/download/$name\" \"$base/$name\""), "release download")
        expect((s[2].run ?? "").hasSuffix("cd dist/download\nshasum -a 256 -c \"MacMosh-$RELEASE_VERSION.zip.sha256\"\n"), "checksum")
        expect(s[3].env["QUARANTINE_FLAGS"] == "0081"
               && file.text.contains("# Placeholder until the coordinator gives the flags of a browser download (plan open point 6).\n          QUARANTINE_FLAGS: \"0081\"")
               && (s[3].run ?? "").contains("xattr -w com.apple.quarantine \"$QUARANTINE_FLAGS;"), "quarantine mark")
        expect((s[4].run ?? "").contains("ditto -x -k \"dist/download/MacMosh-$RELEASE_VERSION.zip\" dist/download/unpacked\n"), "unpack")
        expect((s[5].run ?? "").hasSuffix("exit 0\n"), "the quarantine record never stops the job")
        expect(s[6].run == "codesign --verify --deep --strict --verbose=2 dist/download/unpacked/MacMosh.app\n", "signature")
        expect(s[7].run == "xcrun stapler validate dist/download/unpacked/MacMosh.app\n", "ticket")
        expect((s[8].run ?? "").contains("spctl --assess --type execute -vv dist/download/unpacked/MacMosh.app > dist/download/gatekeeper.txt 2>&1 || status=$?\n"
                                         + "grep -m 1 '^source=' dist/download/gatekeeper.txt || true\nexit \"$status\"\n"), "gatekeeper")

        // The disk image: ids, limits, conditions and the command each step runs.
        let image = "\"dist/download/MacMosh-$RELEASE_VERSION.dmg\""
        for entry in imageSteps {
            let step = named(entry.name)
            expect(step.id == entry.id, "\(entry.name): id \(step.id ?? "none")")
            let limited = entry.id == "image-open" || entry.id == "image-close"
            expect(step.timeoutMinutes == (limited ? "10" : nil), "\(entry.name): timeout-minutes \(step.timeoutMinutes ?? "none")")
            expect(step.condition == stepConditions["check-download/\(entry.name)"], "\(entry.name): if \(step.condition ?? "none")") }
        let download = named("Download the disk image as a user would")
        expect(download.condition == nil && download.env == ["GH_REPO": "${{ github.repository }}", "RELEASE_TAG": "${{ needs.authorize.outputs.tag }}",
                                                              "RELEASE_VERSION": "${{ needs.authorize.outputs.version }}"], "image download env")
        expect((download.run ?? "").contains("for name in \"MacMosh-$RELEASE_VERSION.dmg\" \"MacMosh-$RELEASE_VERSION.dmg.sha256\"; do\n"
                                             + "  curl --fail --silent --show-error --location --retry 3 --proto '=https' --proto-redir '=https' \\\n"
                                             + "    --output \"dist/download/$name\" \"$base/$name\"\n"), "image download")
        expect((named("Check the disk image's checksum").run ?? "").hasSuffix("cd dist/download\nshasum -a 256 -c \"MacMosh-$RELEASE_VERSION.dmg.sha256\"\n"),
               "image checksum")
        let mark = named("Mark the disk image as downloaded")
        expect(mark.env["QUARANTINE_FLAGS"] == "0081"
               && file.text.components(separatedBy: "# Placeholder until the coordinator gives the flags of a browser download (plan open point 6).\n          QUARANTINE_FLAGS: \"0081\"").count == 3
               && (mark.run ?? "").contains("xattr -w com.apple.quarantine \"$QUARANTINE_FLAGS;$(printf '%x' \"$(date +%s)\");MacMosh check-download;\" \(image)\n"),
               "image quarantine mark")
        expect(named("Check the disk image's signature").run == "codesign --verify --strict --verbose=2 \(image)\n", "image signature")
        expect(named("Check the disk image's ticket").run == "xcrun stapler validate \(image)\n", "image ticket")
        let imageGatekeeper = named("Check Gatekeeper on the disk image").run ?? ""
        expect(imageGatekeeper.contains("spctl -a -t open -vvv --context context:primary-signature \(image) > dist/download/gatekeeper-disk-image.txt 2>&1 || status=$?\n"
                                        + "grep -m 1 '^source=' dist/download/gatekeeper-disk-image.txt || true\nexit \"$status\"\n"), "image gatekeeper")
        let open = named("Open the disk image").run ?? ""
        expect(open.contains("mkdir -p dist/download/volume\n")
               && open.contains("diskutil image attach --readOnly --nobrowse --mountPoint \"$GITHUB_WORKSPACE/dist/download/volume\" \(image)\n")
               && !open.contains("hdiutil")
               && open.hasSuffix(": > dist/download/volume.attached\n"), "open the image")
        expect(named("Copy the app out").run == "ditto dist/download/volume/MacMosh.app dist/download/from-image/MacMosh.app\n", "copy the app out")
        let record = named("Record whether the quarantine flag came along from the disk image").run ?? ""
        expect(record.hasSuffix("exit 0\n") && record.contains("xattr -p com.apple.quarantine dist/download/from-image/MacMosh.app > /dev/null 2>&1")
               && record.contains("echo \"$found\" > dist/download/quarantine-disk-image.txt || true\n"), "the image's quarantine record never stops the job")
        let copied = named("Check the copied app").run ?? ""
        expect(copied.contains("codesign --verify --deep --strict --verbose=2 dist/download/from-image/MacMosh.app\n")
               && copied.contains("spctl --assess --type execute -vv dist/download/from-image/MacMosh.app > dist/download/gatekeeper-copied-app.txt 2>&1 || status=$?\n"
                                  + "grep -m 1 '^source=' dist/download/gatekeeper-copied-app.txt || true\nexit \"$status\"\n")
               && !copied.contains("stapler"), "check the copied app")
        let same = named("Check that the disk image's app is the zip's app").run ?? ""
        let sameLines = same.components(separatedBy: "\n")
        expect(sameLines.filter { $0.contains("codesign --display") }.count == 2
               && wholeDisplayOutputs(sameLines) == []
               && sameLines.filter({ $0.contains("codesign --display") }).allSatisfy { $0.contains("> \"$work/") && $0.hasSuffix("2>&1 ||") }
               && same.contains("work=\"$RUNNER_TEMP/image-same-app\"\n")
               && same.components(separatedBy: "CandidateCDHashFull sha256=").count == 3
               && !matches(same, #"\bcat\b"#) && !matches(same, #"\b(head|tail|awk|tee)\b"#), "same app: display output stays in files")
        expect(sameLines.filter { matches($0, #"\bsed\b"#) }.allSatisfy { $0.contains("sed -n 's/^CandidateCDHashFull sha256=//p' \"$work/") }
               && sameLines.filter({ $0.contains("echo") }).allSatisfy { !$0.contains("$") }, "same app: only the hash line is read, and no echo names a value")
        expect(same.contains("[ -n \"$copy_hash\" ] && [ \"$copy_hash\" = \"$zip_hash\" ]")
               && same.contains("echo \"check-download: FAILED: the disk image's app is not the zip's app.\" >&2\n"), "same app: present and equal")
        // Which two apps are compared: the image's copy into copy.txt, the zip's app into zip.txt, each hash read from its own file.
        let trimmedSame = sameLines.map { $0.trimmingCharacters(in: .whitespaces) }
        expect(trimmedSame.filter { $0 == "codesign --display -vvv dist/download/from-image/MacMosh.app > \"$work/copy.txt\" 2>&1 ||" }.count == 1
               && trimmedSame.filter { $0 == "codesign --display -vvv dist/download/unpacked/MacMosh.app > \"$work/zip.txt\" 2>&1 ||" }.count == 1
               && trimmedSame.filter { $0 == "copy_hash=$(sed -n 's/^CandidateCDHashFull sha256=//p' \"$work/copy.txt\")" }.count == 1
               && trimmedSame.filter { $0 == "zip_hash=$(sed -n 's/^CandidateCDHashFull sha256=//p' \"$work/zip.txt\")" }.count == 1
               && trimmedSame.filter { $0 == "if ! { [ -n \"$copy_hash\" ] && [ \"$copy_hash\" = \"$zip_hash\" ]; }; then" }.count == 1,
               "same app: the image's copy and the zip's app, each read from its own file")
        let version = named("Run macmosh --version from the disk image's copy")
        expect(version.env == ["RELEASE_VERSION": "${{ needs.authorize.outputs.version }}"]
               && (version.run ?? "").contains("printed=$(dist/download/from-image/MacMosh.app/Contents/Helpers/macmosh --version)\n")
               && (version.run ?? "").contains("if [ \"$printed\" != \"$RELEASE_VERSION\" ]; then\n"), "image version")
        let close = named("Close the disk image")
        expect(close.condition == "always()" && (close.run ?? "").contains("if [ -e dist/download/volume.attached ]; then\n"
                                                                            + "  diskutil eject \"$GITHUB_WORKSPACE/dist/download/volume\"\n"
                                                                            + "  echo closed > dist/download/image-close.txt\nelse\n"
                                                                            + "  echo \"check-download: the disk image was not opened; nothing to close\"\n"
                                                                            + "  echo \"not opened\" > dist/download/image-close.txt || true\nfi\n"), "close the image")

        // The table: always written, found by name, with exactly these variables and the image's rows after today's.
        guard let table = s.last, table.name == "Write the table" else { return problems + ["the table is not last"] }
        expect(table.condition == "always()", "the table is always written")
        let outcomes = ["DOWNLOAD_RELEASE": "download-release", "CHECKSUM": "checksum", "MARK": "mark",
                        "UNPACK": "unpack", "SIGNATURE": "signature", "TICKET": "ticket", "GATEKEEPER": "gatekeeper", "VERSION": "version"]
            .merging(imageSteps.compactMap { entry in entry.variable.map { ($0, entry.id) } }, uniquingKeysWith: { first, _ in first })
        for (name, id) in outcomes {
            expect(table.env[name] == "${{ steps.\(id).outcome }}" && s.contains { $0.id == id }, "table \(name)") }
        expect(Set(table.env.keys) == Set(outcomes.keys).union(["KIND"]) && outcomes.count == 20, "table env \(table.env.keys.sorted())")
        let run = table.run ?? ""
        expect(run.contains("download=$DOWNLOAD_RELEASE\n") && !run.contains("DOWNLOAD_TRIAL"), "table download")
        expect(run.contains("image_quarantine=$(cat dist/download/quarantine-disk-image.txt 2> /dev/null || echo \"not recorded\")\n"), "table reads the image's quarantine record")
        expect(run.contains("image_close=$(cat dist/download/image-close.txt 2> /dev/null || echo \"not recorded\")\n"), "table reads the close word from its file")
        let lines = run.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if let last = lines.firstIndex(where: { $0.hasPrefix("echo \"| spctl --status |") }) {
            expect(Array(lines[(last + 1)...].prefix(imageTableLines.count)) == imageTableLines, "table rows of the image") }
        else { problems.append("table: no spctl --status row") }
        expect(run.contains("} | tee -a \"$GITHUB_STEP_SUMMARY\"\n"), "table summary")
        return problems
    }

    /// A folder of its own for files a test writes, moved away by `cleanUp`.
    static func scratch() throws -> URL {
        let hex = (0..<4).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-workflow-test-" + hex)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private let sample = """
name: Sample
on:
  push:
    tags:
      - "v*.*.*"
  # a comment at the second level
  workflow_dispatch:

permissions:
  contents: read
# a comment at the top
jobs:
  one:
    name: First job
    needs: zero
    if: >-
      a == 'b' &&
      c
    steps:
      - uses: actions/checkout@abc # v1.2.3
        with:
          fetch-depth: 0
          persist-credentials: false
      - name: Say it
        id: say
        env:
          WHO: ${{ github.actor }}
          QUOTED: "0081"
        run: |
          set -euo pipefail
          # a comment inside the script
          echo "hi: $WHO"

            echo indented
        timeout-minutes: 3
  two:
    needs:
      - one
      - zero
    outputs:
      kind: ${{ steps.say.outputs.kind }}
    steps:
      - name: Plain
        run: echo plain

"""

extension HostScriptTests {
    @Suite struct ReleaseWorkflowTests {
        // MARK: Task 12: the reader, and the rules every step keeps

        @Test func theReaderReadsTheSubset() throws {
            let file = try WorkflowFile(text: sample)
            #expect(file.scalar("name") == "Sample")
            #expect(file.list("on.push.tags") == ["v*.*.*"])
            #expect(file.scalar("on.push.tags") == nil)
            #expect(file.keys("on") == ["push", "workflow_dispatch"])
            #expect(file.keys("on.workflow_dispatch").isEmpty && file.scalar("on.workflow_dispatch") == nil)
            #expect(file.scalar("permissions.contents") == "read")
            #expect(file.keys("") == ["name", "on", "permissions", "jobs"])
            #expect(file.keys("jobs") == ["one", "two"])
            let jobs = file.jobs
            #expect(jobs.map(\.id) == ["one", "two"])
            #expect(jobs[0].name == "First job" && jobs[0].needs == ["zero"] && jobs[0].condition == "a == 'b' && c")
            #expect(jobs[1].needs == ["one", "zero"] && jobs[1].outputs == ["kind": "${{ steps.say.outputs.kind }}"])
            let checkout = jobs[0].steps[0]
            #expect(checkout.uses == "actions/checkout@abc" && checkout.usesComment == "v1.2.3" && checkout.name == nil)
            #expect(checkout.with == ["fetch-depth": "0", "persist-credentials": "false"] && checkout.firstLine == 20)
            let say = jobs[0].steps[1]
            #expect(say.name == "Say it" && say.id == "say" && say.firstLine == 24)
            #expect(say.env == ["WHO": "${{ github.actor }}", "QUOTED": "0081"])
            #expect(say.run == "set -euo pipefail\n# a comment inside the script\necho \"hi: $WHO\"\n\n  echo indented\n")
            #expect(say.timeoutMinutes == "3" && checkout.timeoutMinutes == nil)
            #expect(jobs[1].steps[0].run == "echo plain\n")
            #expect(file.stepEnvValueLines == [27, 28])

            let unsupported: [(String, Int)] = [
                ("a: b\n\tc: d\n", 2), ("a: &x b\n", 1), ("a: *x\n", 1), ("a: {b: c}\n", 1), ("a: [b, c]\n", 1),
                ("? a\n: b\n", 1), ("a:\n   b: c\n", 2), ("a:\n  - *x\n", 2), ("a:\n  b: c\n    d: e\n", 3),
                // A plain scalar may not hold ": " (YAML reads it as a second key); Ruby's YAML reader refuses it too.
                ("a:\n  run: echo \"x: y\"\n", 2), ("a:\n  - \"b\" c\n", 2),
                // A key twice in one map: the reader would read one value and GitHub might run the other.
                ("a: b\na: c\n", 2), ("a:\n  - name: x\n    run: one\n    run: two\n", 4)]
            for (text, line) in unsupported {
                #expect(throws: WorkflowFileError.unsupported(line: line), "\(text)") { _ = try WorkflowFile(text: text) } }

            // A job's permissions and environment are seen whatever their shape: GitHub also takes `permissions:
            // write-all` and an environment given as a map of name and url.
            let shapes = try WorkflowFile(text: """
                jobs:
                  one:
                    permissions: write-all
                    environment:
                      name: macos-release
                  two:
                    permissions:
                      contents: read
                    environment: macos-release
                  three:
                    steps:
                      - run: echo three

                """)
            #expect(shapes.jobs[0].permissions == ["(all)": "write-all"] && shapes.jobs[0].environment == "(map)")
            #expect(shapes.jobs[1].permissions == ["contents": "read"] && shapes.jobs[1].environment == "macos-release")
            #expect(shapes.jobs[2].permissions.isEmpty && shapes.jobs[2].environment == nil) }

        /// Stage 3 (issue #246, Task 5): the keys the pictures workflow is written with. If the reader refused one, the
        /// workflow would be written without it; it does not, so the workflow uses them.
        @Test func theReaderReadsThePicturesWorkflowsKeys() throws {
            let file = try WorkflowFile(text: """
                name: Sample pictures
                on:
                  pull_request:
                    paths:
                      - scripts/disk-image/**
                      - .github/workflows/sample.yml
                permissions:
                  contents: read
                concurrency:
                  group: sample-${{ github.ref }}
                  cancel-in-progress: true
                jobs:
                  layout:
                    runs-on: macos-15
                    outputs:
                      made: ${{ steps.decide.outputs.made }}
                    steps:
                      - name: Decide
                        id: decide
                        run: echo "made=true" >> "$GITHUB_OUTPUT"
                      - name: Upload
                        if: ${{ !cancelled() && steps.decide.outputs.made == 'true' }}
                        uses: actions/upload-artifact@abc # v1.2.3
                  pictures:
                    needs: layout
                    runs-on: ${{ matrix.os }}
                    strategy:
                      fail-fast: false
                      matrix:
                        os:
                          - macos-15
                          - macos-26
                    steps:
                      - name: Show
                        if: ${{ !cancelled() }}
                        run: echo shown

                """)
            #expect(file.scalar("concurrency.group") == "sample-${{ github.ref }}")
            #expect(file.scalar("concurrency.cancel-in-progress") == "true")
            #expect(file.list("on.pull_request.paths") == ["scripts/disk-image/**", ".github/workflows/sample.yml"])
            #expect(file.jobs[0].outputs == ["made": "${{ steps.decide.outputs.made }}"])
            #expect(file.jobs[0].steps[1].condition == "${{ !cancelled() && steps.decide.outputs.made == 'true' }}")
            #expect(file.jobs[1].steps[0].condition == "${{ !cancelled() }}")
            #expect(file.jobs[1].needs == ["layout"] && file.jobs[1].runsOn == "${{ matrix.os }}")
            #expect(file.list("jobs.pictures.strategy.matrix.os") == ["macos-15", "macos-26"])
            #expect(file.scalar("jobs.pictures.strategy.fail-fast") == "false") }

        @Test func bothWorkflowsAreInTheSubset() throws {
            for path in [ReleaseWorkflows.producerPath, ReleaseWorkflows.protectedPath, ReleaseWorkflows.picturesPath] {
                #expect(throws: Never.self, "\(path)") { _ = try ReleaseWorkflows.load(path) } } }

        @Test func everyActionIsPinnedToAFullCommit() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                #expect(!file.text.contains("actions/cache"), "\(path)")
                #expect(!file.text.split(separator: "\n").contains { $0.hasPrefix("    uses:") }, "\(path): a job uses a workflow")
                for job in file.jobs {
                    for step in job.steps {
                        guard let uses = step.uses else { continue }
                        #expect(ReleaseWorkflows.matches(uses, #"^actions/(checkout|upload-artifact|download-artifact)@[0-9a-f]{40}$"#),
                                "\(path) \(job.id): \(uses)")
                        let action = String(uses.split(separator: "@")[0])
                        let pin = ReleaseWorkflows.pins[action]
                        #expect(pin != nil && uses == "\(action)@\(pin!.sha)" && step.usesComment == pin!.tag, "\(path) \(job.id): \(uses)")
                        #expect(ReleaseWorkflows.matches(step.usesComment ?? "", #"^v[0-9]+\.[0-9]+\.[0-9]+$"#)) } } } }

        @Test func everyCheckoutKeepsNoCredentials() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps where step.uses?.hasPrefix("actions/checkout@") == true {
                        #expect(step.with["persist-credentials"] == "false", "\(path) \(job.id)") } } } }

        @Test func noSecretOutsideAStepsEnv() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                let allowed = path == ReleaseWorkflows.producerPath ? [:] : ReleaseWorkflows.designValues
                #expect(ReleaseWorkflows.valueProblems(file, allowed: allowed) == [], "\(path)")
                #expect(!file.text.contains("secrets: inherit"), "\(path)")
                #expect(file.keys("env").isEmpty && file.scalar("env") == nil, "\(path): a workflow-level env")
                for job in file.jobs {
                    for value in job.env.values { #expect(!value.contains("secrets.") && !value.contains("vars."), "\(path) \(job.id)") } } } }

        /// Stricter than design section 6 (plan Contradictions 3): no expression at all inside a run.
        @Test func noExpressionInsideARun() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps {
                        #expect(!(step.run ?? "").contains("${{"), "\(path) \(job.id): \(ReleaseWorkflows.label(step))") } } } }

        @Test func everyRunIsBashThatParses() throws {
            let folder = try ReleaseWorkflows.scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for (n, step) in job.steps.enumerated() {
                        guard let run = step.run else { continue }
                        let script = folder.appendingPathComponent("run-\(job.id)-\(n).sh")
                        try run.write(to: script, atomically: true, encoding: .utf8)
                        let bash = Process()
                        bash.executableURL = URL(fileURLWithPath: "/bin/bash")
                        bash.arguments = ["-n", script.path]
                        bash.standardError = FileHandle.nullDevice
                        try bash.run()
                        bash.waitUntilExit()
                        #expect(bash.terminationStatus == 0, "\(path) \(job.id): \(ReleaseWorkflows.label(step))") } } } }

        @Test func noRunTracesOrUsesALinuxOnlyTool() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                for job in file.jobs {
                    for step in job.steps {
                        let run = step.run ?? ""
                        let where_ = "\(path) \(job.id): \(ReleaseWorkflows.label(step))"
                        #expect(ReleaseWorkflows.runProblems(run) == [], "\(where_)")
                        for line in run.split(separator: "\n").map(String.init) {
                            #expect(!ReleaseWorkflows.matches(line, #"(^\s*|[;|&(]\s*|\b(then|do|else|if|!)\s+)jq(\s|$)"#), "\(where_): \(line)") } } } } }

        // MARK: Task 13: the producer, "Release inputs"

        /// Issue #231: this copy of the producer has one trigger, a pushed vX.Y.Z tag, and no hand start.
        @Test func theProducerStartsFromATagOnly() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.scalar("name") == "Release inputs")
            #expect(file.keys("on") == ["push"])
            #expect(file.keys("on.push") == ["tags"] && file.list("on.push.tags") == ["v*.*.*"])
            for banned in ["workflow_dispatch", "branches", "pull_request", "pull_request_target", "workflow_run", "schedule", "inputs"] {
                #expect(!file.text.contains(banned + ":"), "\(banned)") } }

        @Test func theProducerHasNoSecretsAndReadsOnly() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.keys("permissions") == ["contents"] && file.scalar("permissions.contents") == "read")
            #expect(ReleaseWorkflows.jobsWithPermissions(file) == [] && ReleaseWorkflows.jobsWithAnEnvironment(file) == [])
            for banned in ["secrets.", "vars.", "github.token", "environment:"] { #expect(!file.text.contains(banned), "\(banned)") } }

        // MARK: Stage 3 (issue #246, Task 5): the pictures workflow

        @Test func thePicturesWorkflowHasNoSecretsAndReadsOnly() throws {
            let file = try ReleaseWorkflows.load(ReleaseWorkflows.picturesPath)
            #expect(file.scalar("name") == "Disk image pictures")
            #expect(file.keys("permissions") == ["contents"] && file.scalar("permissions.contents") == "read")
            #expect(ReleaseWorkflows.jobsWithPermissions(file) == [] && ReleaseWorkflows.jobsWithAnEnvironment(file) == [])
            for banned in ["secrets.", "vars.", "github.token", "environment:", "workflow_dispatch", "schedule", "continue-on-error"] {
                #expect(!file.text.contains(banned), "\(banned)") }
            #expect(file.keys("on") == ["pull_request"] && file.keys("on.pull_request") == ["paths"])
            #expect(file.list("on.pull_request.paths") == [
                "scripts/disk-image/**", "scripts/make-disk-image.sh", "scripts/release-checks.sh", "scripts/build-app.sh",
                "scripts/sign-app.sh", "scripts/ci/disk-image-*.sh", ".github/workflows/disk-image-pictures.yml",
                ".github/workflows/macos-release.yml", ".github/workflows/macos-release-protected.yml",
                "Sources/MacMoshKit/MacMoshKit.swift"])
            #expect(file.scalar("concurrency.group") == "disk-image-pictures-${{ github.ref }}")
            #expect(file.scalar("concurrency.cancel-in-progress") == "true")
            for job in file.jobs {
                for step in job.steps {
                    guard let uses = step.uses else { continue }
                    let action = String(uses.split(separator: "@")[0])
                    let pin = ReleaseWorkflows.pins[action]
                    #expect(pin != nil && uses == "\(action)@\(pin!.sha)" && step.usesComment == pin!.tag, "\(job.id): \(uses)")
                    if action == "actions/checkout" { #expect(step.with["persist-credentials"] == "false", "\(job.id)") } } }
            // No run line prints a whole `codesign --display` output.
            for job in file.jobs { for step in job.steps {
                #expect(ReleaseWorkflows.wholeDisplayOutputs((step.run ?? "").components(separatedBy: "\n")) == [], "\(job.id)/\(ReleaseWorkflows.label(step))") } }
            // No expression in a run: this workflow runs on pull requests in a public repository, and an expression in a run
            // line is how a pull request's text reaches a shell.
            for job in file.jobs { for step in job.steps {
                #expect(!(step.run ?? "").contains("${{"), "\(job.id)/\(ReleaseWorkflows.label(step))") } }
            // The rule itself: it catches a line that would print the output, and lets a redirection to a file through.
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --display --verbose=4 \"$copy\""]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --display --verbose=4 \"$copy\" 2>&1 | head -n 3"]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["lim 30 codesign --display --verbose=4 \"$copy\" > \"$file\" 2>&1"]) == [])
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign -d --verbose=4 \"$x\" 2>&1 | head -n 3"]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --verbose=4 --display \"$x\""]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign -dvvv \"$x\" > \"/dev/stdout\" 2>&1"]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --display \"$x\" 2> /dev/stderr"]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --display \"$x\" > \"$f\" 2>&1 | tee log"]).count == 1)
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --verbose=4 --display \"$x\" > \"$f\" 2>&1"]) == [])
            #expect(ReleaseWorkflows.wholeDisplayOutputs(["codesign --force --deep --sign - \"$x\"", "echo \"codesign --display exited $2\""]) == [])
            #expect(ReleaseWorkflows.displayFileProblems(["cat \"$work/image-display.txt\""]).count == 1)
            #expect(ReleaseWorkflows.displayFileProblems(["step \"$(head -n 3 \"$app_display\")\""]).count == 1)
            #expect(ReleaseWorkflows.displayFileProblems(["    grep -m 1 '^CDHash=' \"$app_display\""]).count == 1)
            #expect(ReleaseWorkflows.displayFileProblems(["    app_line=$(grep -m 1 '^CandidateCDHashFull sha256=' \"$app_display\" || true)"]) == [])
            #expect(ReleaseWorkflows.describeDisplayProblems(["    cat \"$1\""]).count == 1)
            #expect(ReleaseWorkflows.describeDisplayProblems(["    grep -q 'x' \"$1\" && a=yes"]) == [])
            // A guard holds a whole line: a line that prints the file first and then holds an allowed form is refused.
            #expect(ReleaseWorkflows.displayFileProblems(["cat \"$app_display\"; app_line=$(grep -m 1 '^CandidateCDHashFull sha256=' \"$app_display\" || true)"]).count == 1)
            #expect(ReleaseWorkflows.displayFileProblems(["cat \"$app_display\"; lim 60 codesign --display -vvv \"$app\" > \"$app_display\" 2>&1"]).count == 1)
            #expect(ReleaseWorkflows.displayFileProblems(["        lim 60 codesign --display --verbose=4 \"$copy\" > \"$image_display\" 2>&1"]) == [])
            #expect(ReleaseWorkflows.displayFileProblems(["            image_line=$(describe_display \"$image_display\" \"$status\")"]) == [])
            #expect(ReleaseWorkflows.displayFileProblems(["    app_display=\"$work/app-display.txt\"; cat \"$app_display\""]).count == 1)
            let describeEcho = "    echo \"none (codesign --display exited $2; $(wc -l < \"$1\" | tr -d ' ') lines; a line starting \\\"Identifier=\\\": $starts_identifier)\""
            #expect(ReleaseWorkflows.describeDisplayProblems([describeEcho]) == [])
            #expect(ReleaseWorkflows.describeDisplayProblems([String(describeEcho.dropLast()) + "; $(cat \"$1\")\""]).count == 1)
            #expect(ReleaseWorkflows.describeDisplayProblems([describeEcho + "; cat \"$1\""]).count == 1)
            #expect(ReleaseWorkflows.describeDisplayProblems(["    echo \"`cat \\$1` $(wc -l < \"$1\" | tr -d ' ') lines\""]).count == 1)
            #expect(ReleaseWorkflows.describeDisplayProblems(["    grep -q 'x' \"$1\" && a=yes; cat \"$1\""]).count == 1)

            // The jobs, as the brief gives them.
            #expect(file.jobs.map(\.id) == ["layout", "pictures"])
            let layout = try #require(file.jobs.first { $0.id == "layout" })
            #expect(layout.runsOn == "macos-15" && file.scalar("jobs.layout.timeout-minutes") == "30")
            #expect(layout.outputs == ["made": "${{ steps.decide.outputs.made }}"])
            #expect(layout.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "Decide", "Make the layout", "Upload the layout"])
            #expect(layout.steps[1].id == "decide" && layout.steps[1].condition == nil)
            #expect(layout.steps[2].condition == "steps.decide.outputs.made == 'true'")
            #expect(layout.steps[2].run == "scripts/ci/disk-image-layout.sh \"$RUNNER_TEMP/disk-image-layout\"\n")
            #expect(layout.steps[3].condition == "${{ !cancelled() && steps.decide.outputs.made == 'true' }}")
            #expect(layout.steps[3].with == ["name": "disk-image-layout", "path": "${{ runner.temp }}/disk-image-layout",
                                             "if-no-files-found": "error", "retention-days": "7"])
            #expect((layout.steps[1].run ?? "").contains("scripts/disk-image/layout.DS_Store"))
            #expect((layout.steps[1].run ?? "").contains("take effect only after layout.DS_Store and background.tiff are moved out."))
            let pictures = try #require(file.jobs.first { $0.id == "pictures" })
            #expect(pictures.needs == ["layout"] && pictures.runsOn == "${{ matrix.os }}" && file.scalar("jobs.pictures.timeout-minutes") == "40")
            #expect(file.list("jobs.pictures.strategy.matrix.os") == ["macos-15", "macos-26"])
            #expect(file.scalar("jobs.pictures.strategy.fail-fast") == "false")
            let names = pictures.steps.map(ReleaseWorkflows.label)
            #expect(names.first == "uses:actions/checkout" && pictures.steps.last?.uses?.hasPrefix("actions/upload-artifact@") == true)
            let download = try #require(pictures.steps.first { $0.uses?.hasPrefix("actions/download-artifact@") == true })
            #expect(download.condition == "needs.layout.outputs.made == 'true'")
            #expect(download.with == ["name": "disk-image-layout", "path": "scripts/disk-image"])
            #expect(pictures.steps.contains { $0.run?.contains("scripts/build-app.sh --adhoc --into dist/pictures\n") == true })
            let script = try #require(pictures.steps.first { $0.run == "scripts/ci/disk-image-pictures.sh\n" })
            #expect(script.env == ["PICTURES_OUT": "${{ runner.temp }}/disk-image-pictures", "PICTURES_OS": "${{ matrix.os }}"])
            let upload = try #require(pictures.steps.last)
            #expect(upload.condition == "${{ !cancelled() }}")
            #expect(upload.with["name"] == "disk-image-pictures-${{ matrix.os }}"
                    && upload.with["path"] == "${{ runner.temp }}/disk-image-pictures")
            // The only steps with a condition are the four above.
            #expect(file.jobs.flatMap(\.steps).filter { $0.condition != nil }.count == 4) }

        @Test func theProducerRunsOneRefAtATime() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.scalar("concurrency.group") == "release-inputs-${{ github.ref }}")
            #expect(file.scalar("concurrency.cancel-in-progress") == "false") }

        /// Decisions 11 and 13: only the build runs on macos-26, and its check accepts any 26.x the runner records.
        @Test func theBuildIsCheckedAgainstTheRunnersSdk() throws {
            let file = try ReleaseWorkflows.producer()
            #expect(file.jobs.map(\.id) == ["validate-tag", "build"])
            let build = file.jobs.first { $0.id == "build" }
            #expect(build?.runsOn == "macos-26" && build?.needs == ["validate-tag"] && build?.name == "Build")
            #expect(file.jobs.first { $0.id == "validate-tag" }?.runsOn == "ubuntu-latest")
            let check = ReleaseWorkflows.step(file, job: "build", named: "Check the built app")?.run ?? ""
            #expect(check.split(separator: "\n").contains { $0.hasSuffix("--sdk 26") }, "\(check)")
            #expect(check.contains("scripts/release-checks.sh built --app \"dist/release/$version/MacMosh.app\" --version \"$version\" --sdk 26"))
            let protectedURL = HostHarness.repoRoot().appendingPathComponent(ReleaseWorkflows.protectedPath)
            if FileManager.default.fileExists(atPath: protectedURL.path) {
                for job in try ReleaseWorkflows.protected().jobs { #expect(job.runsOn != "macos-26", "\(job.id)") } } }

        @Test func theBuildStepsComeInOrder() throws {
            let file = try ReleaseWorkflows.producer()
            let validate = try #require(file.jobs.first { $0.id == "validate-tag" })
            #expect(validate.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "Require a release tag"])
            let gate = "scripts/release-tag-gate.sh context --ref \"$GITHUB_REF\" --sha \"$GITHUB_SHA\" --output \"$RUNNER_TEMP/release-context.json\"\n"
            #expect(validate.steps[1].run == gate)
            let build = try #require(file.jobs.first { $0.id == "build" })
            #expect(build.steps.map(ReleaseWorkflows.label) == [
                "uses:actions/checkout", "Require a release tag", "Use only the versions in Package.resolved",
                "Run the release scripts' tests", "Build the app ad hoc", "Check the built app",
                "Make and check an ad hoc disk image", "Zip the app and bind it to the context", "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            guard build.steps.count == 10 else { Issue.record("the build job has \(build.steps.count) steps, not 10"); return }
            for job in [validate, build] {
                #expect(job.steps[0].with == ["fetch-depth": "0", "persist-credentials": "false", "ref": "${{ github.ref }}"], "\(job.id)") }
            #expect(build.steps[1].run == gate)
            #expect(build.steps[2].run == "swift package --force-resolved-versions resolve\n")
            #expect(build.steps[3].run == "swift test --filter '\(ReleaseWorkflows.testFilter)'\n")
            #expect(build.steps[4].run?.contains("scripts/build-app.sh --adhoc --into \"dist/release/$version\"\n") == true)
            let image = build.steps[6].run ?? ""
            #expect(image.contains("scripts/make-disk-image.sh --app \"dist/release/$version/MacMosh.app\" --version \"$version\" --out dist/image-check\n"))
            #expect(image.contains("scripts/release-checks.sh image-built --image \"dist/image-check/MacMosh-$version.dmg\" --app \"dist/release/$version/MacMosh.app\" --version \"$version\" --out dist/image-check/checks\n"))
            let zip = build.steps[7].run ?? ""
            #expect(zip.contains("ditto -c -k --norsrc --noextattr --noacl --keepParent \"dist/release/$version/MacMosh.app\" dist/release-unsigned/MacMosh-unsigned.zip"))
            #expect(zip.contains("--zip dist/release-unsigned/MacMosh-unsigned.zip --output dist/release-context/release-context.json"))
            for (step, name, path) in [(build.steps[8], "release-context", "dist/release-context/release-context.json"),
                                       (build.steps[9], "release-unsigned", "dist/release-unsigned/MacMosh-unsigned.zip")] {
                #expect(step.with == ["name": name, "path": path, "if-no-files-found": "error", "retention-days": "7"], "\(name)") }
            for step in build.steps where step.run != nil {
                for line in (step.run ?? "").split(separator: "\n") where line.contains("version=$(") {
                    #expect(line == #"version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$RUNNER_TEMP/release-context.json")"#, "\(line)") } } }

        /// Design section 4.4: every step that runs a disk image tool stops after ten minutes, and none is missing from the
        /// list (issue #276: `diskutil` as well as `hdiutil`).
        @Test func everyDiskImageToolStepHasATenMinuteLimit() throws {
            let producer = try ReleaseWorkflows.producer(), protected = try ReleaseWorkflows.protected()
            #expect(ReleaseWorkflows.imageToolProblems(producer: producer, protected: protected) == [])
            // The rule fails when it should: a listed step without the limit, a listed step that is not there, and a step
            // outside the list that runs either tool.
            let unlimited = try WorkflowFile(text: producer.text.replacingOccurrences(of: "        timeout-minutes: 10\n", with: ""))
            #expect(ReleaseWorkflows.imageToolProblems(producer: unlimited, protected: protected).count == 1)
            #expect(ReleaseWorkflows.imageToolProblems(producer: producer, protected: protected,
                                                       listed: ReleaseWorkflows.imageToolSteps + ["sign/Not a step"]).count == 1)
            for sneak in ["hdiutil attach x.dmg", "diskutil image attach x.dmg"] {
                let extra = try WorkflowFile(text: producer.text + "      - name: Sneak\n        run: \(sneak)\n")
                #expect(ReleaseWorkflows.imageToolProblems(producer: extra, protected: protected).count == 1, "\(sneak)") } }

        /// Every step of several commands stops at its first failure; the three that go on are named, and held to their line.
        @Test func everyRunOfSeveralLinesStopsAtTheFirstFailure() throws {
            for (path, file) in try ReleaseWorkflows.both() { #expect(ReleaseWorkflows.stopProblems(file) == [], "\(path)") }
            let protectedText = try String(contentsOf: HostHarness.repoRoot().appendingPathComponent(ReleaseWorkflows.protectedPath), encoding: .utf8)
            func changed(_ from: String, _ to: String) throws -> WorkflowFile {
                #expect(protectedText.contains(from), "\(from)")
                return try WorkflowFile(text: protectedText.replacingOccurrences(of: from, with: to)) }
            let first = "          scripts/release-checks.sh image-notarized "
            let missing = try changed("        run: |\n          set -euo pipefail\n" + first, "        run: |\n" + first)
            let problems = ReleaseWorkflows.stopProblems(missing)
            #expect(problems.count == 1 && problems[0].hasPrefix("notarize/Check the stapled disk image: "), "\(problems)")
            // An exception cannot drift: the table's line is the line the step must have.
            let table = try changed("          set -uo pipefail\n          row() {", "          set -euo pipefail\n          row() {")
            #expect(ReleaseWorkflows.stopProblems(table).count == 1, "the table's step")
            #expect(ReleaseWorkflows.stepsThatGoOnAfterAFailure.count == 3) }

        /// The trial of 30 November 2026 failed here: `--filter Release` also selected two desk tests whose own names
        /// hold "Released" and "Releases", and those need tmux, which the Build job does not install. The filter now
        /// names a whole suite segment, `Release…Tests/`, so a test's own name can never select it.
        @Test func theTestFilterSelectsOnlyTheReleaseSuites() throws {
            let filter = ReleaseWorkflows.testFilter
            // Test names as `swift test list` prints them: <target>.<suite>/<suite>/<test>().
            for selected in ["MacMoshHostTests.HostScriptTests/ReleaseApproveTests/acceptsALowerLatestRelease()",
                             "MacMoshHostTests.HostScriptTests/ReleaseTagGateTests/authorizesARelease()",
                             "MacMoshHostTests.ReleaseRunbookTests/theRunbookIsTheStandingDirection()"] {
                #expect(ReleaseWorkflows.matches(selected, filter), "\(selected)") }
            for other in ["MacMoshHostTests.HostScriptTests/DeskTests/aFailedWriteStillReleasesTheLock()",
                          "MacMoshHostTests.HostScriptTests/DeskTests/aFreshLockMakesTheWriterWaitAndTheLockIsReleased()",
                          "MacMoshKitTests.BuildPathsTests/aReleaseBuildIsStrippedBeforeItIsSigned()",
                          "MacMoshKitTests.ReleaseNotes/aTest()", "MacMoshKitTests.PreReleaseTests/aTest()"] {
                #expect(!ReleaseWorkflows.matches(other, filter), "\(other)") }
            // Every suite in the test sources whose name starts with "Release" is one the filter selects, so a new
            // release suite cannot be left out by its name.
            var suites: Set<String> = []
            let tests = HostHarness.repoRoot().appendingPathComponent("Tests")
            let files = try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
            for case let url as URL in files where url.pathExtension == "swift" {
                var rest = Substring(try String(contentsOf: url, encoding: .utf8))
                // A declaration at the start of a line, with or without `@Suite` before it.
                while let range = rest.range(of: #"(?m)^[ \t]*(@Suite(\([^\n]*\))?[ \t]+)?struct Release[A-Za-z0-9_]+"#,
                                             options: .regularExpression) {
                    let name = rest[range].split(separator: " ").last.map(String.init) ?? ""
                    suites.insert(name); rest = rest[range.upperBound...] } }
            #expect(suites.count >= 13, "\(suites.sorted())")
            #expect(suites.contains("ReleaseApproveTests") && suites.contains("ReleaseRunbookTests"))
            for suite in suites.sorted() {
                #expect(ReleaseWorkflows.matches("MacMoshHostTests.HostScriptTests/\(suite)/aTest()", filter), "\(suite)")
                #expect(ReleaseWorkflows.matches("MacMoshHostTests.\(suite)/aTest()", filter), "\(suite)") } }

        // MARK: Task 14: the protected workflow, "Notarized release"

        @Test func theProtectedWorkflowFollowsTheProducerOnly() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.scalar("name") == "Notarized release")
            #expect(file.scalar("run-name") == "release run ${{ github.event.workflow_run.id }}.${{ github.event.workflow_run.run_attempt }}")
            #expect(file.keys("on") == ["workflow_run"])
            #expect(file.keys("on.workflow_run") == ["workflows", "types"])
            #expect(file.list("on.workflow_run.workflows") == ["Release inputs"] && file.list("on.workflow_run.types") == ["completed"])
            #expect(ReleaseWorkflows.authorizeConditionHolds(file), "\(file.jobs.first?.condition ?? "")")
            for banned in ["workflow_dispatch", "pull_request", "pull_request_target", "push:"] { #expect(!file.text.contains(banned), "\(banned)") } }

        @Test func theDefaultsReadOnly() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.keys("permissions") == ["actions", "contents"])
            #expect(file.scalar("permissions.actions") == "read" && file.scalar("permissions.contents") == "read")
            #expect(ReleaseWorkflows.jobsWithPermissions(file) == ["publish"])
            #expect(file.jobs.first { $0.id == "publish" }?.permissions == ["actions": "read", "contents": "write"]) }

        @Test func theRunsWaitInTurn() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(file.scalar("concurrency.group") == "macos-release-protected")
            #expect(file.scalar("concurrency.queue") == "max" && file.scalar("concurrency.cancel-in-progress") == "false") }

        @Test func theJobsAndTheirNames() throws {
            let jobs = try ReleaseWorkflows.protected().jobs
            let ids = ["authorize", "verify-handoff", "sign", "notarize", "verify-publication", "publish", "check-download"]
            #expect(jobs.map(\.id) == ids)
            #expect(jobs.map(\.name) == ["Authorize trusted release source", "Verify handoff", "Sign", "Notarize", "Verify publication",
                                         "Publish", "Check the download"])
            for (n, job) in jobs.enumerated() { #expect(job.needs == Array(ids.prefix(n)), "\(job.id)") }
            let runners = ["authorize": "ubuntu-latest", "verify-handoff": "ubuntu-latest", "sign": "macos-15", "notarize": "macos-15",
                           "verify-publication": "ubuntu-latest", "publish": "ubuntu-latest", "check-download": "macos-15"]
            for job in jobs { #expect(job.runsOn == runners[job.id], "\(job.id)") } }

        @Test func exactlyThreeJobsNameTheEnvironment() throws {
            let file = try ReleaseWorkflows.protected()
            #expect(ReleaseWorkflows.jobsWithAnEnvironment(file) == ["sign=macos-release", "notarize=macos-release", "publish=macos-release"]) }

        /// Design section 5's map: each value only in the steps that need it, under its own name, a secret as a secret
        /// and a setting as a variable. Every reference in the file is counted, however it is spelt.
        @Test func eachValueOnlyWhereTheDesignSays() throws {
            #expect(ReleaseWorkflows.valueProblems(try ReleaseWorkflows.protected(), allowed: ReleaseWorkflows.designValues) == []) }

        /// verify-handoff ties the producer's context, which holds the zip's SHA-256, to the zip it hands to Sign.
        @Test func verifyHandoffTiesTheContextToTheZip() throws {
            #expect(ReleaseWorkflows.handoffProblems(try ReleaseWorkflows.protected()) == []) }

        /// The last stage, the only job that runs the built app, in the design's order (plan Task 14).
        @Test func checkDownloadRunsInTheDesignsOrder() throws {
            #expect(ReleaseWorkflows.checkDownloadProblems(try ReleaseWorkflows.protected()) == []) }

        /// A step that continues on error would read as a success to release-approve.sh, which reads each step's
        /// conclusion; so no step continues on error, and only four steps have a condition.
        @Test func onlyFourStepsHaveAConditionAndNoneContinuesOnError() throws {
            for (path, file) in try ReleaseWorkflows.both() {
                #expect(ReleaseWorkflows.conditionProblems(file) == [], "\(path)") } }

        /// Each change the review of #208 found the rules let through, made to a copy of the workflow: each rule must
        /// now catch its change.
        @Test func theRulesCatchEachChangeTheReviewFound() throws {
            let root = HostHarness.repoRoot()
            let protectedText = try String(contentsOf: root.appendingPathComponent(ReleaseWorkflows.protectedPath), encoding: .utf8)
            let producerText = try String(contentsOf: root.appendingPathComponent(ReleaseWorkflows.producerPath), encoding: .utf8)
            func changed(_ text: String, _ from: String, _ to: String) throws -> WorkflowFile {
                #expect(text.contains(from), "\(from)")
                return try WorkflowFile(text: text.replacingOccurrences(of: from, with: to)) }
            let design = ReleaseWorkflows.designValues
            let zipStep = "      - name: Zip the signed app\n"

            // The notary key under another name, in a step the design does not give it to.
            var file = try changed(protectedText, zipStep, zipStep + "        env:\n          KEY: ${{ secrets.APPLE_NOTARY_PRIVATE_KEY_BASE64 }}\n")
            #expect(ReleaseWorkflows.valueProblems(file, allowed: design) != [], "renamed secret")
            // A secret with no space, in a with:, and one in brackets.
            file = try changed(protectedText, "          github-token: ${{ github.token }}", "          github-token: ${{secrets.RELEASE_PAT}}")
            #expect(ReleaseWorkflows.valueProblems(file, allowed: design) != [], "unspaced secret")
            file = try changed(protectedText, zipStep, zipStep + "        env:\n          X: ${{ secrets['APPLE_DEVELOPER_ID_P12_PASSWORD'] }}\n")
            #expect(ReleaseWorkflows.valueProblems(file, allowed: design) != [], "bracketed secret")
            // write-all on a job, and an environment given as a map.
            file = try changed(protectedText, "    name: Sign\n", "    name: Sign\n    permissions: write-all\n")
            #expect(ReleaseWorkflows.jobsWithPermissions(file) != ["publish"], "write-all on sign")
            file = try changed(producerText, "    name: Build\n", "    name: Build\n    permissions: write-all\n")
            #expect(ReleaseWorkflows.jobsWithPermissions(file) != [], "write-all on the producer's build")
            file = try changed(protectedText, "    name: Verify handoff\n", "    name: Verify handoff\n    environment:\n      name: macos-release\n")
            #expect(ReleaseWorkflows.jobsWithAnEnvironment(file) != ["sign=macos-release", "notarize=macos-release", "publish=macos-release"],
                    "an environment map on verify-handoff")
            // authorize's condition loosened, or a hand start admitted again (issue #231).
            file = try changed(protectedText, "github.event.workflow_run.event == 'push'\n",
                               "github.event.workflow_run.event == 'push' || true\n")
            #expect(!ReleaseWorkflows.authorizeConditionHolds(file), "a loosened condition")
            file = try changed(protectedText, "github.event.workflow_run.event == 'push'\n",
                               "(github.event.workflow_run.event == 'push' || github.event.workflow_run.event == 'workflow_dispatch')\n")
            #expect(!ReleaseWorkflows.authorizeConditionHolds(file), "a hand start admitted")
            file = try changed(producerText, "      - \"v*.*.*\"\n", "      - \"v*.*.*\"\n  workflow_dispatch:\n")
            #expect(file.keys("on") != ["push"], "a hand start of the producer")
            // A check that continues on error.
            file = try changed(protectedText, "      - name: Check identity\n", "      - name: Check identity\n        continue-on-error: true\n")
            #expect(ReleaseWorkflows.conditionProblems(file) != [], "continue-on-error")
            // Tracing in combined flags.
            for trace in ["set -euxo pipefail", "set -ex", "set -o errexit -o xtrace"] {
                #expect(ReleaseWorkflows.runProblems("\(trace)\necho hi\n") != [], "\(trace)") }
            // verify-handoff's comparison and its two-file check removed.
            let compare = "          if ! cmp -s dist/upstream/release-context.json dist/protected-handoff/release-context.json; then\n"
                + "            echo \"verify-handoff: FAILED: the producer's context is not the one the gate writes for this zip.\" >&2\n"
                + "            exit 1\n          fi\n"
            file = try changed(protectedText, compare, "")
            #expect(ReleaseWorkflows.handoffProblems(file) != [], "no comparison")
            file = try changed(protectedText, "\"MacMosh-unsigned.zip release-context.json \"", "\"$listed\"")
            #expect(ReleaseWorkflows.handoffProblems(file) != [], "no two-file check")
            // check-download without its ticket check, or with the table's condition gone.
            file = try changed(protectedText, "      - name: Check the ticket\n        id: ticket\n        run: xcrun stapler validate dist/download/unpacked/MacMosh.app\n", "")
            #expect(ReleaseWorkflows.checkDownloadProblems(file) != [], "no ticket check")
            file = try changed(protectedText, "      - name: Write the table\n        if: always()\n", "      - name: Write the table\n")
            #expect(ReleaseWorkflows.checkDownloadProblems(file) != [] && ReleaseWorkflows.conditionProblems(file) != [], "no always()")
            // Sign's disk image step with a condition (only the steps in `stepConditions` have one), and with the team
            // ID, which only the import, the team check and the disk image check may name.
            let makeStep = "      - name: Make the disk image\n"
            file = try changed(protectedText, makeStep, makeStep + "        if: always()\n")
            #expect(ReleaseWorkflows.conditionProblems(file) != [], "a condition on Make the disk image")
            file = try changed(protectedText, makeStep + "        env:\n", makeStep + "        env:\n          APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}\n")
            #expect(ReleaseWorkflows.valueProblems(file, allowed: design) != [], "the team ID on Make the disk image")
            // Notarize's disk image step that continues on error.
            let stapleImage = "      - name: Notarize and staple the disk image\n"
            file = try changed(protectedText, stapleImage, stapleImage + "        continue-on-error: true\n")
            #expect(ReleaseWorkflows.conditionProblems(file) != [], "continue-on-error on Notarize and staple the disk image")
            // Check the download's disk image: the close step without its always(), and a copied if: on the download.
            file = try changed(protectedText, "      - name: Close the disk image\n        id: image-close\n        if: always()\n",
                               "      - name: Close the disk image\n        id: image-close\n")
            #expect(ReleaseWorkflows.conditionProblems(file) != [], "no always() on Close the disk image")
            let imageDownload = "      - name: Download the disk image as a user would\n        id: image-download\n"
            file = try changed(protectedText, imageDownload, imageDownload + "        if: needs.authorize.outputs.kind == 'release'\n")
            #expect(ReleaseWorkflows.conditionProblems(file) != [], "a condition on Download the disk image as a user would")
            // The same-app check comparing the image's copy with itself: the second display line, or the second hash read.
            file = try changed(protectedText, "codesign --display -vvv dist/download/unpacked/MacMosh.app > \"$work/zip.txt\"",
                               "codesign --display -vvv dist/download/from-image/MacMosh.app > \"$work/zip.txt\"")
            #expect(ReleaseWorkflows.checkDownloadProblems(file) != [], "the second display line reads the image's copy")
            file = try changed(protectedText, "zip_hash=$(sed -n 's/^CandidateCDHashFull sha256=//p' \"$work/zip.txt\")",
                               "zip_hash=$(sed -n 's/^CandidateCDHashFull sha256=//p' \"$work/copy.txt\")")
            #expect(ReleaseWorkflows.checkDownloadProblems(file) != [], "the second hash read reads copy.txt") }

        @Test func signsInTheDesignsOrder() throws {
            let file = try ReleaseWorkflows.protected()
            let sign = try #require(file.jobs.first { $0.id == "sign" })
            let checks = ["signature", "entitlements", "runtime", "timestamp", "arm64", "build-paths", "sample-menu", "version", "identity", "team"]
            let names = ["Check signature", "Check entitlements", "Check hardened runtime", "Check timestamp", "Check arm64 only",
                         "Check no build paths", "Check no sample menu", "Check version", "Check identity", "Check team"]
            #expect(sign.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "uses:actions/download-artifact", "Check the handoff",
                "Import the signing certificate", "Sign the helper, then the app", "Make the disk image", "Sign the disk image", "Remove the signing keychain"] + names
                + ["Check the disk image", "Zip the signed app", "Write the evidence", "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            guard sign.steps.count == 23 else { return }
            #expect(sign.steps[1].with == ["name": "protected-handoff", "path": "dist/handoff"])
            let handoff = sign.steps[2].run ?? ""
            for part in ["--zip dist/handoff/MacMosh-unsigned.zip --output \"$RUNNER_TEMP/context.json\"",
                         "cmp dist/handoff/release-context.json \"$RUNNER_TEMP/context.json\"",
                         "ditto -x -k dist/handoff/MacMosh-unsigned.zip dist/app"] { #expect(handoff.contains(part), "\(part)") }
            #expect(sign.steps[3].run == "scripts/import-signing.sh import\n")
            #expect(sign.steps[4].run == "scripts/sign-app.sh --app dist/app/MacMosh.app --entitlements App/MacMosh.entitlements --identity \"$(cat \"$RUNNER_TEMP/macmosh-identity.sha1\")\" --keychain \"$RUNNER_TEMP/macmosh-signing/signing.keychain-db\"\n")
            let image = "dist/signed/MacMosh-$RELEASE_VERSION.dmg"
            #expect(sign.steps[5].run == "scripts/make-disk-image.sh --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/signed\n")
            #expect(sign.steps[5].timeoutMinutes == "10" && sign.steps[5].condition == nil)
            #expect(sign.steps[6].run == "scripts/sign-disk-image.sh --image \"\(image)\" --identity \"$(cat \"$RUNNER_TEMP/macmosh-identity.sha1\")\" --keychain \"$RUNNER_TEMP/macmosh-signing/signing.keychain-db\"\n")
            #expect(sign.steps[6].timeoutMinutes == nil && sign.steps[6].condition == nil)
            #expect(sign.steps[7].run == "scripts/import-signing.sh cleanup\n" && sign.steps[7].condition == "always()")
            for n in [5, 6] { #expect(sign.steps[n].env == ["RELEASE_VERSION": "${{ needs.authorize.outputs.version }}"], "\(sign.steps[n].name ?? "")") }
            for (n, check) in checks.enumerated() {
                let step = sign.steps[8 + n]
                var expected = "scripts/release-checks.sh signed --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --check \(check)"
                if check == "identity" { expected += " --identity-sha1-file \"$RUNNER_TEMP/macmosh-identity.sha1\"" }
                if check == "team" { expected += " --team" }
                #expect(step.run == expected + "\n", "\(check)")
                #expect(step.env["RELEASE_VERSION"] == "${{ needs.authorize.outputs.version }}", "\(check)") }
            let imageCheck = sign.steps[18]
            #expect(imageCheck.run == "scripts/release-checks.sh image-signed --image \"\(image)\" --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --identity-sha1-file \"$RUNNER_TEMP/macmosh-identity.sha1\" --team\n")
            #expect(imageCheck.env == ["RELEASE_VERSION": "${{ needs.authorize.outputs.version }}", "APPLE_TEAM_ID": "${{ vars.APPLE_TEAM_ID }}"])
            #expect(imageCheck.timeoutMinutes == "10" && imageCheck.condition == nil)
            #expect(sign.steps[19].run?.contains("cp dist/handoff/release-context.json dist/signed/") == true)
            #expect(sign.steps[21].with["name"] == "developer-id-app" && sign.steps[21].with["path"] == "dist/signed")
            #expect(sign.steps[22].with["name"] == "evidence-sign" && sign.steps[22].with["path"] == "dist/evidence/evidence-sign.json") }

        /// No program of the built app runs before check-download: a command word that is one of the two programs.
        @Test func noBuiltProgramRunsBeforeTheDownloadCheck() throws {
            let file = try ReleaseWorkflows.protected()
            func runsAProgram(_ run: String) -> Bool {
                for line in run.split(separator: "\n").map(String.init) {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("#") || code.hasPrefix("echo ") || code.hasPrefix("printf ") { continue }
                    for command in code.replacingOccurrences(of: "$(", with: ";").components(separatedBy: CharacterSet(charactersIn: ";|&")) {
                        var words = command.split(separator: " ").map(String.init)
                        while let first = words.first, ["if", "elif", "then", "else", "while", "until", "do", "!", "{", "("].contains(first) || first.contains("=") {
                            words.removeFirst() }
                        guard let word = words.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) else { continue }
                        if word.hasSuffix("MacOS/MacMosh") || word.hasSuffix("Helpers/macmosh") { return true } } }
                return false }
            for job in file.jobs where job.id != "check-download" {
                for step in job.steps { #expect(!runsAProgram(step.run ?? ""), "\(job.id): \(ReleaseWorkflows.label(step))") } }
            let version = ReleaseWorkflows.step(file, job: "check-download", named: "Run macmosh --version")?.run ?? ""
            #expect(runsAProgram(version) && version.contains("dist/download/unpacked/MacMosh.app/Contents/Helpers/macmosh --version"))
            let imageVersion = ReleaseWorkflows.step(file, job: "check-download", named: "Run macmosh --version from the disk image's copy")?.run ?? ""
            #expect(runsAProgram(imageVersion) && imageVersion.contains("dist/download/from-image/MacMosh.app/Contents/Helpers/macmosh --version")) }

        @Test func notarizeRunsInTheDesignsOrder() throws {
            let file = try ReleaseWorkflows.protected()
            let notarize = try #require(file.jobs.first { $0.id == "notarize" })
            #expect(notarize.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "uses:actions/download-artifact",
                "Unpack the signed app", "Check the signed app again", "Check the disk image again", "Zip the app for Apple",
                "Notarize and staple", "Check Gatekeeper", "Make and check the download zip", "Notarize and staple the disk image",
                "Check the stapled disk image", "Write the notes and the cask", "Write the evidence",
                "uses:actions/upload-artifact", "uses:actions/upload-artifact"])
            guard notarize.steps.count == 15 else { return }
            let image = "dist/signed/MacMosh-$RELEASE_VERSION.dmg"
            let version = "${{ needs.authorize.outputs.version }}"
            #expect(notarize.steps[1].with == ["name": "developer-id-app", "path": "dist/signed"])
            #expect(notarize.steps[2].run?.contains("ditto -x -k dist/signed/MacMosh-signed.zip dist/app") == true)
            #expect(notarize.steps[3].run == "scripts/release-checks.sh signed --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --team\n")
            #expect(notarize.steps[4].run == "scripts/release-checks.sh image-signed --image \"\(image)\" --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/checks --team\n")
            #expect(notarize.steps[4].env == ["RELEASE_VERSION": version, "APPLE_TEAM_ID": "${{ vars.APPLE_TEAM_ID }}"])
            #expect(notarize.steps[4].timeoutMinutes == "10" && notarize.steps[4].condition == nil)
            #expect(notarize.steps[5].run?.contains("ditto -c -k --keepParent dist/app/MacMosh.app dist/for-notary.zip") == true)
            #expect(notarize.steps[6].run == "scripts/notarize.sh --zip dist/for-notary.zip --app dist/app/MacMosh.app --out dist/notary\n")
            #expect(notarize.steps[7].run == "scripts/release-checks.sh notarized --app dist/app/MacMosh.app --out dist/checks\n")
            // release-checks.sh download writes Gatekeeper's answer, which names the certificate's owner, into its --out
            // folder, so only the zip and its checksum go on to dist/final, the folder that is uploaded.
            let download = notarize.steps[8].run ?? ""
            #expect(download.contains("scripts/release-checks.sh download --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/download"))
            #expect(download.contains("cp \"dist/download/MacMosh-$RELEASE_VERSION.zip\" \"dist/download/MacMosh-$RELEASE_VERSION.zip.sha256\" dist/final/"))
            // The disk image has the same ticket asked for and then checked, and only the image and its checksum go on.
            let stapleImage = notarize.steps[9]
            #expect(stapleImage.run == "scripts/notarize.sh --disk-image \"\(image)\" --out dist/notary-disk-image\n")
            #expect(stapleImage.env == notarize.steps[6].env.merging(["RELEASE_VERSION": version]) { _, new in new })
            #expect(stapleImage.timeoutMinutes == nil && stapleImage.condition == nil)
            let checkImage = notarize.steps[10]
            #expect(checkImage.run == "set -euo pipefail\n"
                    + "scripts/release-checks.sh image-notarized --image \"\(image)\" --app dist/app/MacMosh.app --version \"$RELEASE_VERSION\" --out dist/image-checks\n"
                    + "cp \"\(image)\" \"dist/image-checks/MacMosh-$RELEASE_VERSION.dmg.sha256\" dist/final/\n")
            #expect(checkImage.env == ["RELEASE_VERSION": version])
            #expect(checkImage.timeoutMinutes == "10" && checkImage.condition == nil)
            #expect(notarize.steps[13].with["name"] == "final-notarized-release" && notarize.steps[13].with["path"] == "dist/final")
            #expect(notarize.steps[14].with["name"] == "evidence-notarize" && notarize.steps[14].with["path"] == "dist/evidence/evidence-notarize.json")
            for name in ["dist/notary", "dist/checks", "dist/download", "dist/notary-disk-image", "dist/image-checks"] {
                #expect(!notarize.steps.contains { $0.with["path"]?.hasPrefix(name) == true }, "\(name) is uploaded") } }

        /// The notes' fixed opening and the cask, written by running the step as the job would (open point 5's words).
        @Test func theNotesAndTheCaskAreWritten() throws {
            let file = try ReleaseWorkflows.protected()
            let step = try #require(ReleaseWorkflows.step(file, job: "notarize", named: "Write the notes and the cask"))
            #expect(Set(step.env.keys) == ["RELEASE_VERSION", "GH_REPO"])
            let h = try ReleaseHarness(scripts: [], standInBuild: false); defer { h.cleanUp() }
            let hex = String(repeating: "ab", count: 32)
            let files = FileManager.default
            try files.createDirectory(at: h.repo.appendingPathComponent("dist/final"), withIntermediateDirectories: true)
            try files.createDirectory(at: h.repo.appendingPathComponent("dist/signed"), withIntermediateDirectories: true)
            try "\(hex)  MacMosh-0.1.0.zip\n".write(to: h.repo.appendingPathComponent("dist/final/MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            try "{\n  \"schema\": 1\n}\n".write(to: h.repo.appendingPathComponent("dist/signed/release-context.json"), atomically: true, encoding: .utf8)
            let script = h.runnerTemp.appendingPathComponent("notes.sh")
            try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)
            let out = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0", "GH_REPO": "sample/macmosh"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            let cask = """
                cask "macmosh" do
                  version "0.1.0"
                  sha256 "\(hex)"
                  url "https://github.com/sample/macmosh/releases/download/v#{version}/MacMosh-#{version}.zip"
                  name "MacMosh"
                  desc "Menu bar app for mosh and tmux sessions on another Mac"
                  homepage "https://github.com/sample/macmosh"
                  auto_updates true
                  depends_on arch: :arm64
                  depends_on macos: :sequoia
                  depends_on formula: "mosh"
                  app "MacMosh.app"
                  binary "#{appdir}/MacMosh.app/Contents/Helpers/macmosh"
                end

                """
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/final/macmosh.rb"), encoding: .utf8) == cask)
            let notes = """
                MacMosh 0.1.0 for Macs with Apple silicon and macOS 15 or later.

                Download MacMosh-0.1.0.dmg, open it and drag MacMosh to Applications. To check the download first, put MacMosh-0.1.0.dmg.sha256 beside it and run: shasum -a 256 -c MacMosh-0.1.0.dmg.sha256

                """
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/final/RELEASE_NOTES.md"), encoding: .utf8) == notes)
            #expect(files.contentsEqual(atPath: h.repo.appendingPathComponent("dist/final/release-context.json").path,
                                        andPath: h.repo.appendingPathComponent("dist/signed/release-context.json").path))
            // A checksum file that holds no SHA-256 writes no cask.
            try "not a checksum\n".write(to: h.repo.appendingPathComponent("dist/final/MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            let bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0", "GH_REPO": "sample/macmosh"])
            #expect(bad.exitCode == 1 && bad.stderr.hasPrefix("notarize: FAILED: "), "\(bad.stderr)") }

        /// The evidence the Notarize job keeps (design section 1): today's keys, then the disk image's eight, in this order,
        /// written by running the step as the job would.
        @Test func theNotarizeEvidenceNamesTheDiskImage() throws {
            let file = try ReleaseWorkflows.protected()
            let step = try #require(ReleaseWorkflows.step(file, job: "notarize", named: "Write the evidence"))
            #expect(Set(step.env.keys) == ["RELEASE_VERSION", "RELEASE_COMMIT"])
            let h = try ReleaseHarness(scripts: [], standInBuild: false); defer { h.cleanUp() }
            let zipHex = String(repeating: "ab", count: 32), imageHex = String(repeating: "cd", count: 32)
            let appHash = String(repeating: "12", count: 20), mountedHash = String(repeating: "34", count: 20)
            let zipId = "11111111-2222-3333-4444-555555555555", imageId = "66666666-7777-8888-9999-000000000000"
            let files = FileManager.default
            func write(_ text: String, _ path: String) throws {
                let url = h.repo.appendingPathComponent(path)
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: url, atomically: true, encoding: .utf8) }
            func receipt(_ id: String, _ sentKey: String, _ sent: String) -> String {
                "{\n  \"schema\": 1,\n  \"submission_id\": \"\(id)\",\n  \"status\": \"Accepted\",\n  \"\(sentKey)\": \"\(sent)\",\n  \"stapled\": true\n}\n" }
            try write(receipt(zipId, "zip_sha256", zipHex), "dist/notary/notary-receipt.json")
            try write(receipt(imageId, "sent_sha256", imageHex), "dist/notary-disk-image/notary-receipt.json")
            try write("\(zipHex)  MacMosh-0.1.0.zip\n", "dist/final/MacMosh-0.1.0.zip.sha256")
            try write("\(imageHex)  MacMosh-0.1.0.dmg\n", "dist/final/MacMosh-0.1.0.dmg.sha256")
            try write("app \(appHash)\ndisk-image-app \(mountedHash)\n", "dist/image-checks/cdhash.txt")
            let script = h.runnerTemp.appendingPathComponent("evidence.sh")
            try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)
            let out = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0", "RELEASE_COMMIT": "0123456789abcdef0123456789abcdef01234567"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            let expected = """
                {
                  "schema": 1,
                  "stage": "notarize",
                  "version": "0.1.0",
                  "commit": "0123456789abcdef0123456789abcdef01234567",
                  "submission_id": "\(zipId)",
                  "status": "Accepted",
                  "stapled": true,
                  "gatekeeper": "accepted",
                  "download": "passed",
                  "zip_sha256": "\(zipHex)",
                  "disk_image_submission_id": "\(imageId)",
                  "disk_image_status": "Accepted",
                  "disk_image_stapled": true,
                  "disk_image_gatekeeper": "accepted",
                  "disk_image_check": "passed",
                  "disk_image_sha256": "\(imageHex)",
                  "app_cdhash": "\(appHash)",
                  "disk_image_app_cdhash": "\(mountedHash)"
                }

                """
            let written = try String(contentsOf: h.repo.appendingPathComponent("dist/evidence/evidence-notarize.json"), encoding: .utf8)
            #expect(written == expected, "\(written)")
            #expect(out.stdout == expected, "\(out.stdout)")
            let parsed = try #require(JSONSerialization.jsonObject(with: Data(written.utf8)) as? [String: Any])
            #expect(parsed.count == 18 && parsed["disk_image_stapled"] as? Bool == true) }

        /// The names the in-app updater relies on (design section 8), on both sides: what the publish step uploads and
        /// marks latest, the cask's download address, and what `ReleaseFeed` builds from a version.
        @Test func theUpdaterFindsWhatAReleasePublishes() throws {
            let file = try ReleaseWorkflows.protected()
            let publish = try #require(ReleaseWorkflows.step(file, job: "publish", named: "Publish through a draft this run owns")).run ?? ""
            for text in ["[ \"$RELEASE_TAG\" != \"v$RELEASE_VERSION\" ]", "zip_name=\"MacMosh-$RELEASE_VERSION.zip\"",
                         "image_name=\"MacMosh-$RELEASE_VERSION.dmg\"",
                         "gh release upload \"$RELEASE_TAG\" \"$handoff/$zip_name\" \"$handoff/$zip_name.sha256\" \"$handoff/$image_name\" \"$handoff/$image_name.sha256\" --repo \"$GH_REPO\"",
                         "make_latest=true"] {
                #expect(publish.contains(text), "the publish step lost \(text)") }
            let cask = try #require(ReleaseWorkflows.step(file, job: "notarize", named: "Write the notes and the cask")).run ?? ""
            #expect(cask.contains("https://github.com/$GH_REPO/releases/download/v#{version}/MacMosh-#{version}.zip"))
            let version = UpdateVersion(1, 2, 3)
            #expect(ReleaseFeed.zipName(version) == "MacMosh-1.2.3.zip")
            #expect(ReleaseFeed.checksumName(version) == "MacMosh-1.2.3.zip.sha256")
            #expect(ReleaseFeed.assetAddress("MacMosh-1.2.3.zip", version).absoluteString
                    == "https://github.com/shariqh/macmosh/releases/download/v1.2.3/MacMosh-1.2.3.zip") }

        @Test func authorizeKeepsItsRecord() throws {
            let file = try ReleaseWorkflows.protected()
            let authorize = try #require(file.jobs.first { $0.id == "authorize" })
            #expect(authorize.steps.map(ReleaseWorkflows.label) == ["uses:actions/checkout", "Require the producer workflow of this repository",
                "uses:actions/download-artifact", "Require the tag on main's first-parent history", "uses:actions/upload-artifact"])
            guard authorize.steps.count == 5 else { return }
            #expect(authorize.steps[0].with["ref"] == "${{ github.workflow_sha }}")
            #expect(authorize.steps[2].with == ["name": "release-context", "path": "dist/untrusted-context",
                                                "run-id": "${{ github.event.workflow_run.id }}", "github-token": "${{ github.token }}"])
            let gate = authorize.steps[3]
            #expect(gate.id == "authorize" && gate.env["WORKFLOW_SHA"] == "${{ github.workflow_sha }}")
            #expect(gate.run == "scripts/release-tag-gate.sh authorize --context dist/untrusted-context/release-context.json --event \"$PRODUCER_EVENT\" --head-branch \"$PRODUCER_BRANCH\" --head-sha \"$PRODUCER_SHA\" --main HEAD --workflow-sha \"$WORKFLOW_SHA\" --evidence dist/evidence/evidence-authorize.json >> \"$GITHUB_OUTPUT\"\n")
            #expect(authorize.steps[4].with == ["name": "evidence-authorize", "path": "dist/evidence/evidence-authorize.json",
                                                "if-no-files-found": "error", "retention-days": "7"])
            #expect(Set(authorize.outputs.keys) == ["kind", "tag", "version", "commit", "ref", "workflow_sha"])
            for (key, value) in authorize.outputs { #expect(value == "${{ steps.authorize.outputs.\(key) }}") }
            // Every later job checks out the authorized commit and reads its values from authorize's outputs.
            for job in file.jobs where job.id != "authorize" {
                for step in job.steps where step.uses?.hasPrefix("actions/checkout@") == true {
                    #expect(step.with == ["fetch-depth": "0", "persist-credentials": "false", "ref": "${{ needs.authorize.outputs.commit }}"], "\(job.id)") }
                for step in job.steps {
                    for (name, value) in step.env where name.hasPrefix("RELEASE_") {
                        let key = ["RELEASE_REF": "ref", "RELEASE_COMMIT": "commit", "RELEASE_VERSION": "version", "RELEASE_TAG": "tag"][name]
                        #expect(value == "${{ needs.authorize.outputs.\(key ?? "?") }}", "\(job.id): \(name)") } } } }

        @Test func signedArtifactsLastOneDay() throws {
            let file = try ReleaseWorkflows.protected()
            let names: Set<String> = ["release-context", "release-unsigned", "evidence-authorize", "protected-handoff", "developer-id-app",
                                      "evidence-sign", "final-notarized-release", "evidence-notarize", "verified-publish-handoff"]
            for job in file.jobs {
                for step in job.steps {
                    guard let uses = step.uses, !uses.hasPrefix("actions/checkout@") else { continue }
                    #expect(names.contains(step.with["name"] ?? ""), "\(job.id): \(step.with)")
                    guard uses.hasPrefix("actions/upload-artifact@") else { continue }
                    #expect(step.with["if-no-files-found"] == "error", "\(job.id)")
                    let days = ["authorize": "7", "verify-handoff": "7", "sign": "1", "notarize": "1", "verify-publication": "1"][job.id]
                    #expect(days != nil && step.with["retention-days"] == days, "\(job.id): \(step.with)") } }
            let zip = ReleaseWorkflows.step(file, job: "sign", named: "Zip the signed app")?.run ?? ""
            #expect(zip.contains("ditto -c -k --norsrc --noextattr --noacl --keepParent dist/app/MacMosh.app dist/signed/MacMosh-signed.zip")) }

        /// Issue #231: check-download follows a published release only; nothing in the workflow names a trial.
        @Test func publishOnlyForARelease() throws {
            let file = try ReleaseWorkflows.protected()
            let jobs = file.jobs
            #expect(jobs.first { $0.id == "publish" }?.condition == "needs.authorize.outputs.kind == 'release'")
            #expect(jobs.first { $0.id == "check-download" }?.condition == "always() && needs.verify-publication.result == 'success' && needs.publish.result == 'success'")
            for banned in ["trial", "skipped", "download-trial", "DOWNLOAD_TRIAL"] { #expect(!file.text.contains(banned), "\(banned)") }
            for id in ["verify-handoff", "sign", "notarize", "verify-publication"] {
                #expect(jobs.first { $0.id == id }?.condition == nil, "\(id)") } }

        /// The seven fixed lines release-approve.sh reads from a job's log. Lines 1 to 6 are printed by the scripts, and
        /// their own tests run them (ReleaseTagGateTests, ReleaseNotarizeTests, ReleaseChecksTests); this test pins the
        /// step and job that run each script, and runs verify-publication's step for line 7.
        @Test func everyLogLineTheApprovalReadsIsPrinted() throws {
            let file = try ReleaseWorkflows.protected()
            let names = Dictionary(uniqueKeysWithValues: file.jobs.map { ($0.id, $0.name ?? "") })
            #expect(names["authorize"] == "Authorize trusted release source" && names["verify-handoff"] == "Verify handoff")
            #expect(names["notarize"] == "Notarize" && names["verify-publication"] == "Verify publication")
            let runs: [(String, String, String)] = [
                ("authorize", "Require the tag on main's first-parent history", "scripts/release-tag-gate.sh authorize "),
                ("verify-handoff", "Check the handoff", "scripts/release-tag-gate.sh context "),
                ("verify-handoff", "Check the handoff", "--zip dist/upstream/MacMosh-unsigned.zip"),
                ("notarize", "Notarize and staple", "scripts/notarize.sh "),
                ("notarize", "Notarize and staple the disk image", "scripts/notarize.sh --disk-image "),
                ("notarize", "Check the stapled disk image", "scripts/release-checks.sh image-notarized "),
                ("notarize", "Check Gatekeeper", "scripts/release-checks.sh notarized "),
                ("notarize", "Make and check the download zip", "scripts/release-checks.sh download ")]
            for (job, step, text) in runs {
                #expect(ReleaseWorkflows.step(file, job: job, named: step)?.run?.contains(text) == true, "\(job): \(step)") }

            let step = try #require(ReleaseWorkflows.step(file, job: "verify-publication", named: "Check the files for publication"))
            #expect(step.env == ["RELEASE_VERSION": "${{ needs.authorize.outputs.version }}"])
            let h = try ReleaseHarness(scripts: [], standInBuild: false); defer { h.cleanUp() }
            let final = h.repo.appendingPathComponent("dist/final"), handoff = h.repo.appendingPathComponent("dist/handoff")
            try FileManager.default.createDirectory(at: final, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: handoff, withIntermediateDirectories: true)
            let zip = Self.standInZip, image = Self.standInDiskImage
            try zip.write(to: final.appendingPathComponent("MacMosh-0.1.0.zip"))
            let hex = SHA256Hex.of(zip), imageHex = SHA256Hex.of(image)
            try Self.zipChecksum.write(to: final.appendingPathComponent("MacMosh-0.1.0.zip.sha256"), atomically: true, encoding: .utf8)
            try image.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg"))
            try Self.diskImageChecksum.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8)
            for (name, text) in [("RELEASE_NOTES.md", Self.standInNotes), ("macmosh.rb", Self.standInCask), ("release-context.json", Self.standInContext)] {
                try text.write(to: final.appendingPathComponent(name), atomically: true, encoding: .utf8) }
            try Self.standInContext.write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8)
            let script = h.runnerTemp.appendingPathComponent("verify-publication.sh")
            try (step.run ?? "").write(to: script, atomically: true, encoding: .utf8)
            let out = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout.hasSuffix("verify-publication: four assets, zip SHA-256 \(hex), disk image SHA-256 \(imageHex)\n"), "\(out.stdout)")
            let verified = try FileManager.default.contentsOfDirectory(atPath: h.repo.appendingPathComponent("dist/verified-publish-handoff").path)
            #expect(Set(verified) == ["MacMosh-0.1.0.zip", "MacMosh-0.1.0.zip.sha256", "MacMosh-0.1.0.dmg", "MacMosh-0.1.0.dmg.sha256",
                                      "RELEASE_NOTES.md", "release-context.json"])
            #expect(verified.count == 6)

            // Each refusal's change makes the step print its whole line and exit 1; its restore puts the setup's values back.
            for refusal in Self.verifyPublicationRefusals {
                try refusal.change(final, handoff)
                let bad = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
                #expect(bad.exitCode == 1 && bad.stderr == "verify-publication: FAILED: \(refusal.sentence)\n", "\(refusal.name): \(bad.stderr)")
                try refusal.restore(final, handoff)
                let again = h.runFile(script, environment: ["RELEASE_VERSION": "0.1.0"])
                #expect(again.exitCode == 0, "\(refusal.name) was not restored: \(again.stderr)") } }

        /// The made-up contents the step's setup writes; the refusal cases restore from these, not from literals of their own.
        static let standInZip = Data("stand-in zip".utf8)
        static let standInDiskImage = Data("stand-in disk image".utf8)
        static let standInNotes = "MacMosh 0.1.0\n"
        static let standInCask = "cask \"macmosh\" do\nend\n"
        static let standInContext = "{\n}\n"
        static let zipChecksum = "\(SHA256Hex.of(standInZip))  MacMosh-0.1.0.zip\n"
        static let diskImageChecksum = "\(SHA256Hex.of(standInDiskImage))  MacMosh-0.1.0.dmg\n"

        /// What the step prints for a dist/final that holds `names`: the sorted list, and the sorted seven it expects (the
        /// order of `LC_ALL=C sort`: by byte).
        static func listing(_ names: [String]) -> String {
            func joined(_ list: [String]) -> String { list.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }.map { $0 + " " }.joined() }
            return "dist/final holds \(joined(names)), not exactly \(joined(sevenNames))."
        }
        static let sevenNames = ["MacMosh-0.1.0.zip", "MacMosh-0.1.0.zip.sha256", "MacMosh-0.1.0.dmg", "MacMosh-0.1.0.dmg.sha256",
                                 "RELEASE_NOTES.md", "macmosh.rb", "release-context.json"]

        /// A refusal of verify-publication's step: the change that causes it, what undoes it, and the whole sentence the
        /// step prints after "verify-publication: FAILED: ".
        struct VerifyPublicationRefusal: Sendable {
            let name: String
            let sentence: String
            let change: @Sendable (_ final: URL, _ handoff: URL) throws -> Void
            let restore: @Sendable (_ final: URL, _ handoff: URL) throws -> Void
        }

        /// The cases of everyLogLineTheApprovalReadsIsPrinted that stop the step. Each is named, and noRefusalTestIsDropped
        /// (ReleaseApproveTests) pins the names.
        static let verifyPublicationRefusals: [VerifyPublicationRefusal] = [
            VerifyPublicationRefusal(
                name: "an extra file",
                sentence: listing(sevenNames + ["extra.txt"]),
                change: { final, _ in try "x\n".write(to: final.appendingPathComponent("extra.txt"), atomically: true, encoding: .utf8) },
                restore: { final, _ in try FileManager.default.removeItem(at: final.appendingPathComponent("extra.txt")) }),
            VerifyPublicationRefusal(
                name: "another context",
                sentence: "the context is not the one verify-handoff checked.",
                change: { _, handoff in
                    try "{\n  \"other\": 1\n}\n".write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8) },
                restore: { _, handoff in
                    try standInContext.write(to: handoff.appendingPathComponent("release-context.json"), atomically: true, encoding: .utf8) }),
            VerifyPublicationRefusal(
                name: "a zip that is not its checksum's",
                sentence: "MacMosh-0.1.0.zip is not the file its checksum names.",
                change: { final, _ in try Data("another zip".utf8).write(to: final.appendingPathComponent("MacMosh-0.1.0.zip")) },
                restore: { final, _ in try standInZip.write(to: final.appendingPathComponent("MacMosh-0.1.0.zip")) }),
            VerifyPublicationRefusal(
                name: "a second disk image",
                sentence: listing(sevenNames + ["MacMosh-0.1.0 copy.dmg"]),
                change: { final, _ in try standInDiskImage.write(to: final.appendingPathComponent("MacMosh-0.1.0 copy.dmg")) },
                restore: { final, _ in try FileManager.default.removeItem(at: final.appendingPathComponent("MacMosh-0.1.0 copy.dmg")) }),
            VerifyPublicationRefusal(
                name: "a disk image that is not its checksum's",
                sentence: "MacMosh-0.1.0.dmg is not the file its checksum names.",
                change: { final, _ in try Data("another disk image".utf8).write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg")) },
                restore: { final, _ in try standInDiskImage.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg")) }),
            VerifyPublicationRefusal(
                name: "today's five files, without the disk image",
                sentence: listing(sevenNames.filter { !$0.hasSuffix(".dmg") && !$0.hasSuffix(".dmg.sha256") }),
                change: { final, _ in
                    for name in ["MacMosh-0.1.0.dmg", "MacMosh-0.1.0.dmg.sha256"] { try FileManager.default.removeItem(at: final.appendingPathComponent(name)) } },
                restore: { final, _ in
                    try standInDiskImage.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg"))
                    try diskImageChecksum.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8) }),
            VerifyPublicationRefusal(
                name: "a disk image checksum that names another file",
                sentence: "MacMosh-0.1.0.dmg.sha256 does not name MacMosh-0.1.0.dmg with one SHA-256.",
                change: { final, _ in
                    try "\(SHA256Hex.of(standInDiskImage))  MacMosh-0.1.0 copy.dmg\n"
                        .write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8) },
                restore: { final, _ in
                    try diskImageChecksum.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8) }),
            VerifyPublicationRefusal(
                name: "a disk image checksum of two lines",
                sentence: "MacMosh-0.1.0.dmg.sha256 does not name MacMosh-0.1.0.dmg with one SHA-256.",
                change: { final, _ in
                    try (diskImageChecksum + "\(SHA256Hex.of(standInDiskImage))  MacMosh-0.1.0.dmg\n")
                        .write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8) },
                restore: { final, _ in
                    try diskImageChecksum.write(to: final.appendingPathComponent("MacMosh-0.1.0.dmg.sha256"), atomically: true, encoding: .utf8) }),
        ]
    }
}

/// A file's SHA-256 in lower-case hex.
enum SHA256Hex {
    static func of(_ data: Data) -> String {
        CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
