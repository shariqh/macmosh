import Foundation
import Testing

private let script = "notarize.sh"
private let usage = """
    usage: scripts/notarize.sh --zip <for-notary.zip> --app <MacMosh.app> --out <folder>
           scripts/notarize.sh --disk-image <MacMosh-X.Y.Z.dmg> --out <folder>

    """
private let id = "2efe2717-0000-4000-8000-000000000036"
private let issuer = "00000000-0000-4000-8000-0000000000aa"
private let arguments = ["--zip", "dist/c/for-notary.zip", "--app", "dist/c/MacMosh.app", "--out", "dist/c/notary"]
private let notaryNames = ["APPLE_NOTARY_PRIVATE_KEY_BASE64", "APPLE_NOTARY_KEY_ID", "APPLE_NOTARY_ISSUER_ID"]

/// A harness with notarize.sh and the stand-in app in dist/c, zipped for Apple with the real ditto.
private func harness() throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: [script])
    #expect(h.run(["--into", "dist/c"], script: "build-app.sh").exitCode == 0)
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.currentDirectoryURL = h.repo
    p.arguments = ["-c", "-k", "--keepParent", "dist/c/MacMosh.app", "dist/c/for-notary.zip"]; try p.run(); p.waitUntilExit()
    return h
}

private func values(_ changes: [String: String?] = [:]) -> [String: String?] {
    var env: [String: String?] = [:]
    for name in notaryNames { env[name] = ReleaseHarness.standInValues[name] }
    for (name, value) in changes { env[name] = value }
    return env
}

private func notarize(_ h: ReleaseHarness, fault: String? = nil, _ changes: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    h.run(arguments, script: script, fault: fault, environment: values(changes))
}

private let imagePath = "dist/signed/MacMosh-0.1.0.dmg"
private let imageArguments = ["--disk-image", imagePath, "--out", "dist/signed/notary"]
private let imagePrefix = "notarize.sh: disk image: "

/// A harness with notarize.sh and a stand-in disk image (the stand-in `hdiutil`'s header and archive) in dist/signed.
private func imageHarness() throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: [script], standInBuild: false)
    let files = FileManager.default
    let contents = h.repo.appendingPathComponent("dist/src/MacMosh.app/Contents/MacOS")
    try files.createDirectory(at: contents, withIntermediateDirectories: true)
    try "stand-in app\n".write(to: contents.appendingPathComponent("MacMosh"), atomically: true, encoding: .utf8)
    try files.createDirectory(at: h.repo.appendingPathComponent("dist/signed"), withIntermediateDirectories: true)
    let made = h.standIn("hdiutil", ["create", "-volname", "MacMosh", "-srcfolder", "dist/src", imagePath])
    #expect(made.exitCode == 0, "\(made.stderr)")
    return h
}

private func notarizeImage(_ h: ReleaseHarness, fault: String? = nil, _ changes: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    h.run(imageArguments, script: script, fault: fault, environment: values(changes))
}

/// The same run for the zip form (`image` false) and the disk image form (true).
private func harness(image: Bool) throws -> ReleaseHarness { try image ? imageHarness() : harness() }

private func notarize(_ h: ReleaseHarness, image: Bool, fault: String? = nil, _ changes: [String: String?] = [:]) -> (exitCode: Int32, stdout: String, stderr: String) {
    image ? notarizeImage(h, fault: fault, changes) : notarize(h, fault: fault, changes)
}

/// What the stand-in `stapler` prints, which the script relays as it does for an app (Ruling 8).
private let staplerLines: Set<String> = ["The staple and validate action worked!", "The validate action worked!",
                                         "Error: NSURLErrorDomain stand-in", "stand-in: the ticket did not validate"]

/// The faults that stop the disk image form before stapling, with their last stderr line (after its prefix).
private let imageStops: [(String, String)] = [
    ("json-upload-fails", "notarytool could not send MacMosh-0.1.0.dmg to Apple; what it said is above."),
    ("json-notary-invalid", "Apple's answer is Invalid, not Accepted, so nothing was stapled; the whole log is in dist/signed/notary/notary-log.json."),
    ("json-notary-unfinished", "Apple had not finished after 30 minutes; submission \(id) goes on without this run."),
    ("log-fails", "could not download Apple's notary log for submission \(id), so nothing was stapled."),
    ("log-other-sha", "Apple's notary log is not for submission \(id) of MacMosh-0.1.0.dmg (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("log-other-job", "Apple's notary log is not for submission \(id) of MacMosh-0.1.0.dmg (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("log-other-name", "Apple's notary log is not for submission \(id) of MacMosh-0.1.0.dmg (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("log-not-accepted", "Apple's notary log for submission \(id) says Invalid (status code 2), not Accepted, so nothing was stapled; the whole log is in dist/signed/notary/notary-log.json."),
]

private func lastLine(_ text: String) -> String? { text.split(separator: "\n").last.map(String.init) }

private func noNotaryFolder(_ h: ReleaseHarness) throws -> Bool {
    try !FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).contains { $0.hasPrefix("macmosh-notary.") }
}

/// The faults that stop before stapling, with their last stderr line.
private let stops: [(String, String)] = [
    ("json-upload-fails", "notarytool could not send for-notary.zip to Apple; what it said is above."),
    ("json-notary-unfinished", "Apple had not finished after 30 minutes; submission \(id) goes on without this run."),
    ("log-fails", "could not download Apple's notary log for submission \(id), so nothing was stapled."),
    ("log-other-sha", "Apple's notary log is not for submission \(id) of for-notary.zip (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("log-other-job", "Apple's notary log is not for submission \(id) of for-notary.zip (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("log-other-name", "Apple's notary log is not for submission \(id) of for-notary.zip (job ID, file name or SHA-256 differ), so nothing was stapled."),
    ("json-notary-invalid", "Apple's answer is Invalid, not Accepted, so nothing was stapled; the whole log is in dist/c/notary/notary-log.json."),
    ("log-not-accepted", "Apple's notary log for submission \(id) says Invalid (status code 2), not Accepted, so nothing was stapled; the whole log is in dist/c/notary/notary-log.json."),
]

extension HostScriptTests {
    /// scripts/notarize.sh (issue #36): the team key in a private file, Apple's answer and log checked, the ticket
    /// stapled with Agent Inbox's retry, and no value on the terminal.
    @Suite struct ReleaseNotarizeTests {
        @Test func notarizesStaplesAndWritesTheReceipt() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = notarize(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let calls = h.calls.filter { $0.hasPrefix("xcrun ") || $0.hasPrefix("key-file ") }
            try #require(calls.count == 5, "\(calls)")
            let key = "--key \(h.runnerTemp.path)/macmosh-notary."
            #expect(calls[0].hasPrefix("xcrun notarytool submit dist/c/for-notary.zip \(key)"))
            #expect(calls[0].hasSuffix("/AuthKey_STANDINKEY.p8 --key-id STANDINKEY --issuer \(issuer) --wait --timeout 30m --output-format json"))
            #expect(calls[1] == "key-file 600")
            #expect(calls[2].hasPrefix("xcrun notarytool log \(id) dist/c/notary/notary-log.json \(key)"))
            #expect(calls[2].hasSuffix("/AuthKey_STANDINKEY.p8 --key-id STANDINKEY --issuer \(issuer)"))
            #expect(Array(calls[3...]) == ["xcrun stapler staple dist/c/MacMosh.app", "xcrun stapler validate dist/c/MacMosh.app"])
            let hex = try sha256Hex(h.repo.appendingPathComponent("dist/c/for-notary.zip"))
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/c/notary/notary-receipt.json"), encoding: .utf8) == """
                {
                  "schema": 1,
                  "submission_id": "\(id)",
                  "status": "Accepted",
                  "zip_sha256": "\(hex)",
                  "stapled": true
                }

                """)
            #expect(out.stdout.contains("notarize.sh: Apple's notary log lists no issues.\n"))
            // Log lines 3 and 4 of the approval script (plan Task 10).
            #expect(out.stdout.contains("\nnotarize.sh: Apple accepted submission \(id)\n"))
            #expect(lastLine(out.stdout) == "notarize.sh: stapled and validated dist/c/MacMosh.app") }

        /// Every line the zip form prints, on both streams, as it printed them before the disk image form was added
        /// (issue #246): the success path, each fault the tests above use, and the notary log's issue shapes.
        @Test func theZipFormPrintsExactlyWhatItPrintsToday() throws {
            let sending = "notarize.sh: sending for-notary.zip to Apple's notary service; this waits up to 30 minutes\n"
            let noIssues = "notarize.sh: Apple's notary log lists no issues.\n"
            let accepted = "notarize.sh: Apple accepted submission 2efe2717-0000-4000-8000-000000000036\n"
            let stapled = "notarize.sh: stapled and validated dist/c/MacMosh.app\n"
            let passing = "notarize.sh: xcrun stapler staple hit a passing fault; trying again in "
            let worked = "The staple and validate action worked!\nThe validate action worked!\n"
            let notYours = "notarize.sh: FAILED: Apple's notary log is not for submission 2efe2717-0000-4000-8000-000000000036 of for-notary.zip (job ID, file name or SHA-256 differ), so nothing was stapled.\n"
            let cases: [(name: String, fault: String?, exit: Int32, stdout: String, stderr: String)] = [
                ("success", nil, 0, sending + noIssues + accepted + stapled, worked),
                ("json-upload-fails", "json-upload-fails", 1, sending,
                 "notarize.sh: notarytool said: Error: stand-in upload failure for key APPLE_NOTARY_KEY_ID, issuer APPLE_NOTARY_ISSUER_ID\n"
                 + "notarize.sh: FAILED: notarytool could not send for-notary.zip to Apple; what it said is above.\n"),
                ("json-notary-unfinished", "json-notary-unfinished", 1, sending,
                 "notarize.sh: FAILED: Apple had not finished after 30 minutes; submission 2efe2717-0000-4000-8000-000000000036 goes on without this run.\n"),
                ("log-fails", "log-fails", 1, sending,
                 "notarize.sh: FAILED: could not download Apple's notary log for submission 2efe2717-0000-4000-8000-000000000036, so nothing was stapled.\n"),
                ("log-other-sha", "log-other-sha", 1, sending, notYours),
                ("log-other-job", "log-other-job", 1, sending, notYours),
                ("log-other-name", "log-other-name", 1, sending, notYours),
                ("json-notary-invalid", "json-notary-invalid", 1, sending + noIssues,
                 "notarize.sh: FAILED: Apple's answer is Invalid, not Accepted, so nothing was stapled; the whole log is in dist/c/notary/notary-log.json.\n"),
                ("log-not-accepted", "log-not-accepted", 1, sending + noIssues,
                 "notarize.sh: FAILED: Apple's notary log for submission 2efe2717-0000-4000-8000-000000000036 says Invalid (status code 2), not Accepted, so nothing was stapled; the whole log is in dist/c/notary/notary-log.json.\n"),
                ("log-no-issues", "log-no-issues", 0, sending + noIssues + accepted + stapled, worked),
                ("log-upper-job", "log-upper-job", 0, sending + noIssues + accepted + stapled, worked),
                ("log-issues", "log-issues", 0,
                 sending + "notarize.sh: Apple's notary log lists 1 issue(s):\n  warning: MacMosh.app/Contents/Helpers/macmosh: stand-in warning\n" + accepted + stapled, worked),
                ("log-issues with plutil errors on stdout", "log-issues plutil-errors-on-stdout", 0,
                 sending + "notarize.sh: Apple's notary log lists 1 issue(s):\n  warning: MacMosh.app/Contents/Helpers/macmosh: stand-in warning\n" + accepted + stapled, worked),
                ("log-no-issues with plutil errors on stdout", "log-no-issues plutil-errors-on-stdout", 0,
                 sending + noIssues + accepted + stapled, worked),
                ("staple-passing-once", "staple-passing-once", 0,
                 sending + noIssues + accepted + passing + "15 seconds (try 1 of 5)\n" + stapled,
                 "Error: NSURLErrorDomain stand-in\n" + worked),
                ("staple-passing-always", "staple-passing-always", 1,
                 sending + noIssues + accepted + passing + "15 seconds (try 1 of 5)\n" + passing + "30 seconds (try 2 of 5)\n"
                 + passing + "60 seconds (try 3 of 5)\n" + passing + "120 seconds (try 4 of 5)\n",
                 String(repeating: "Error: NSURLErrorDomain stand-in\n", count: 5)
                 + "notarize.sh: FAILED: xcrun stapler staple dist/c/MacMosh.app failed after 5 tries; its output is above.\n"),
                ("validate-fails", "validate-fails", 1, sending + noIssues + accepted,
                 "The staple and validate action worked!\nstand-in: the ticket did not validate\n"
                 + "notarize.sh: FAILED: xcrun stapler validate dist/c/MacMosh.app failed after 1 tries; its output is above.\n"),
                ("staple-fails", "staple-fails", 1, sending + noIssues + accepted,
                 "notarize.sh: FAILED: xcrun stapler staple dist/c/MacMosh.app failed after 1 tries; its output is above.\n"),
            ]
            for item in cases {
                let h = try harness(); defer { h.cleanUp() }
                let out = notarize(h, fault: item.fault)
                #expect(out.exitCode == item.exit, "\(item.name)")
                #expect(out.stdout.replacingOccurrences(of: h.root.path, with: "<root>") == item.stdout, "\(item.name) stdout: \(out.stdout)")
                #expect(out.stderr.replacingOccurrences(of: h.root.path, with: "<root>") == item.stderr, "\(item.name) stderr: \(out.stderr)") } }

        @Test(arguments: stops.indices)
        func stopsBeforeStapling(_ index: Int) throws {
            let (fault, sentence) = stops[index]
            let h = try harness(); defer { h.cleanUp() }
            let out = notarize(h, fault: fault)
            #expect(out.exitCode == 1)
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.last == "notarize.sh: FAILED: " + sentence, "\(out.stderr)")
            if fault == "json-upload-fails" {
                #expect(lines.dropLast().last == "notarize.sh: notarytool said: Error: stand-in upload failure for key APPLE_NOTARY_KEY_ID, issuer APPLE_NOTARY_ISSUER_ID") }
            #expect(!h.calls.contains { $0.hasPrefix("xcrun stapler") })
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/c/notary/notary-receipt.json").path)) }

        /// The macos-15 runner's plutil writes its errors on stdout (seen in CI on pull request #206): an answer it
        /// cannot parse is still no answer, so each stop is the same.
        @Test(arguments: stops.indices)
        func stopsTheSameWhenPlutilPrintsItsErrorsOnStdout(_ index: Int) throws {
            let (fault, sentence) = stops[index]
            let h = try harness(); defer { h.cleanUp() }
            let out = notarize(h, fault: fault + " plutil-errors-on-stdout")
            #expect(out.exitCode == 1)
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.last == "notarize.sh: FAILED: " + sentence, "\(out.stderr)")
            if fault == "json-upload-fails" {
                #expect(lines.dropLast().last == "notarize.sh: notarytool said: Error: stand-in upload failure for key APPLE_NOTARY_KEY_ID, issuer APPLE_NOTARY_ISSUER_ID") }
            #expect(!h.calls.contains { $0.hasPrefix("xcrun stapler") }) }

        /// Apple's log holds JSON null (ticketContents, and issues on an accepted app), shows the submission ID in upper
        /// case in Apple's example, and may list issues or none. Each is read the same with the macos-15 runner's
        /// plutil (ci.yml runs these tests there) and with errors on stdout.
        @Test(arguments: [
            (nil, "notarize.sh: Apple's notary log lists no issues.\n"),
            ("log-no-issues", "notarize.sh: Apple's notary log lists no issues.\n"),
            ("log-upper-job", "notarize.sh: Apple's notary log lists no issues.\n"),
            ("log-issues", "notarize.sh: Apple's notary log lists 1 issue(s):\n  warning: MacMosh.app/Contents/Helpers/macmosh: stand-in warning\n"),
        ] as [(String?, String)])
        func readsEveryShapeOfAnAcceptedLog(_ fault: String?, _ issues: String) throws {
            for extra in [nil, "plutil-errors-on-stdout"] as [String?] {
                let h = try harness(); defer { h.cleanUp() }
                let faults = [fault, extra].compactMap { $0 }.joined(separator: " ")
                let out = notarize(h, fault: faults.isEmpty ? nil : faults)
                #expect(out.exitCode == 0, "\(faults): \(out.stderr)")
                #expect(out.stdout.contains(issues), "\(faults): \(out.stdout)")
                #expect(out.stdout.contains("\nnotarize.sh: Apple accepted submission \(id)\n"), "\(faults)") } }

        @Test func retriesAPassingStapleFault() throws {
            let once = try harness(); defer { once.cleanUp() }
            let passed = notarize(once, fault: "staple-passing-once")
            #expect(passed.exitCode == 0, "\(passed.stderr)")
            #expect(once.calls.filter { $0.hasPrefix("sleep ") } == ["sleep 15"])
            #expect(once.calls.filter { $0 == "xcrun stapler staple dist/c/MacMosh.app" }.count == 2)
            #expect(passed.stdout.contains("notarize.sh: xcrun stapler staple hit a passing fault; trying again in 15 seconds (try 1 of 5)\n"))

            let always = try harness(); defer { always.cleanUp() }
            let failed = notarize(always, fault: "staple-passing-always")
            #expect(failed.exitCode == 1)
            #expect(always.calls.filter { $0.hasPrefix("sleep ") } == ["sleep 15", "sleep 30", "sleep 60", "sleep 120"])
            #expect(always.calls.filter { $0 == "xcrun stapler staple dist/c/MacMosh.app" }.count == 5)
            #expect(lastLine(failed.stderr) == "notarize.sh: FAILED: xcrun stapler staple dist/c/MacMosh.app failed after 5 tries; its output is above.")

            let validate = try harness(); defer { validate.cleanUp() }
            let stopped = notarize(validate, fault: "validate-fails")
            #expect(stopped.exitCode == 1 && validate.calls.filter { $0.hasPrefix("sleep ") }.isEmpty)
            #expect(validate.calls.filter { $0.hasPrefix("xcrun stapler validate") }.count == 1)
            #expect(lastLine(stopped.stderr) == "notarize.sh: FAILED: xcrun stapler validate dist/c/MacMosh.app failed after 1 tries; its output is above.") }

        @Test func notarizesStaplesAndValidatesTheDiskImage() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let image = h.repo.appendingPathComponent(imagePath)
            let before = try sha256Hex(image)
            let out = notarizeImage(h)
            #expect(out.exitCode == 0, "\(out.stderr)")
            let calls = h.calls.filter { $0.hasPrefix("xcrun ") || $0.hasPrefix("key-file ") }
            try #require(calls.count == 5, "\(calls)")
            let key = "--key \(h.runnerTemp.path)/macmosh-notary."
            #expect(calls[0].hasPrefix("xcrun notarytool submit \(imagePath) \(key)"))
            #expect(calls[0].hasSuffix("/AuthKey_STANDINKEY.p8 --key-id STANDINKEY --issuer \(issuer) --wait --timeout 30m --output-format json"))
            #expect(calls[1] == "key-file 600")
            #expect(calls[2].hasPrefix("xcrun notarytool log \(id) dist/signed/notary/notary-log.json \(key)"))
            #expect(calls[2].hasSuffix("/AuthKey_STANDINKEY.p8 --key-id STANDINKEY --issuer \(issuer)"))
            #expect(Array(calls[3...]) == ["xcrun stapler staple \(imagePath)", "xcrun stapler validate \(imagePath)"])
            let after = try sha256Hex(image)
            #expect(after != before, "the stand-in staple appends its ticket to the image")
            #expect(try String(contentsOf: h.repo.appendingPathComponent("dist/signed/notary/notary-receipt.json"), encoding: .utf8) == """
                {
                  "schema": 1,
                  "submission_id": "\(id)",
                  "status": "Accepted",
                  "sent_sha256": "\(before)",
                  "stapled": true
                }

                """)
            #expect(out.stdout == """
                notarize.sh: disk image: sending MacMosh-0.1.0.dmg to Apple's notary service; this waits up to 30 minutes
                notarize.sh: disk image: Apple's notary log lists no issues.
                notarize.sh: disk image: Apple accepted submission \(id)
                notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg

                """)
            #expect(out.stderr == "The staple and validate action worked!\nThe validate action worked!\n")
            #expect(lastLine(out.stdout) == "notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg") }

        /// The notary log's issues, each on its own prefixed line, and a passing staple fault's wait line.
        @Test func listsTheDiskImagesIssuesAndRetriesWithTheirPrefix() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            let out = notarizeImage(h, fault: "log-issues staple-passing-once")
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(out.stdout == """
                notarize.sh: disk image: sending MacMosh-0.1.0.dmg to Apple's notary service; this waits up to 30 minutes
                notarize.sh: disk image: Apple's notary log lists 1 issue(s):
                notarize.sh: disk image: issue: warning: MacMosh.app/Contents/Helpers/macmosh: stand-in warning
                notarize.sh: disk image: Apple accepted submission \(id)
                notarize.sh: disk image: xcrun stapler staple hit a passing fault; trying again in 15 seconds (try 1 of 5)
                notarize.sh: disk image: stapled and validated dist/signed/MacMosh-0.1.0.dmg

                """)
            #expect(h.calls.filter { $0.hasPrefix("sleep ") } == ["sleep 15"])
            #expect(h.calls.filter { $0 == "xcrun stapler staple \(imagePath)" }.count == 2)

            let always = try imageHarness(); defer { always.cleanUp() }
            let failed = notarizeImage(always, fault: "staple-passing-always")
            #expect(failed.exitCode == 1)
            #expect(always.calls.filter { $0.hasPrefix("sleep ") } == ["sleep 15", "sleep 30", "sleep 60", "sleep 120"])
            #expect(lastLine(failed.stderr) == imagePrefix + "FAILED: xcrun stapler staple \(imagePath) failed after 5 tries; its output is above.")

            let validate = try imageHarness(); defer { validate.cleanUp() }
            let stopped = notarizeImage(validate, fault: "validate-fails")
            #expect(stopped.exitCode == 1 && validate.calls.filter { $0.hasPrefix("sleep ") }.isEmpty)
            #expect(lastLine(stopped.stderr) == imagePrefix + "FAILED: xcrun stapler validate \(imagePath) failed after 1 tries; its output is above.") }

        /// Ruling 8: every line the script writes starts `notarize.sh: disk image: `; `stapler`'s relayed output keeps
        /// its words; no line starts `notarize.sh: ` without `disk image: `.
        @Test func everyDiskImageLineHasItsPrefix() throws {
            for fault in [nil, "json-upload-fails", "json-notary-invalid", "log-issues", "log-other-sha", "staple-passing-once"] as [String?] {
                let h = try imageHarness(); defer { h.cleanUp() }
                let out = notarizeImage(h, fault: fault)
                for line in (out.stdout + out.stderr).split(separator: "\n").map(String.init) {
                    #expect(line.hasPrefix(imagePrefix) || staplerLines.contains(line), "\(fault ?? "no fault"): \(line)")
                    #expect(!line.hasPrefix("notarize.sh: ") || line.hasPrefix(imagePrefix), "\(fault ?? "no fault"): \(line)") } } }

        @Test(arguments: imageStops.indices)
        func stopsBeforeStaplingTheDiskImage(_ index: Int) throws {
            let (fault, sentence) = imageStops[index]
            let h = try imageHarness(); defer { h.cleanUp() }
            let out = notarizeImage(h, fault: fault)
            #expect(out.exitCode == 1)
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.last == imagePrefix + "FAILED: " + sentence, "\(out.stderr)")
            if fault == "json-upload-fails" {
                #expect(lines.dropLast().last == imagePrefix + "notarytool said: Error: stand-in upload failure for key APPLE_NOTARY_KEY_ID, issuer APPLE_NOTARY_ISSUER_ID") }
            #expect(!h.calls.contains { $0.hasPrefix("xcrun stapler") })
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/signed/notary/notary-receipt.json").path)) }

        @Test func theKeyFileIsGoneAfterEveryRun() throws {
            for image in [false, true] {
                for fault in [nil] + stops.map(\.0) + ["staple-passing-always", "validate-fails"] as [String?] {
                    let h = try harness(image: image); defer { h.cleanUp() }
                    let out = notarize(h, image: image, fault: fault)
                    let name = "\(image ? "disk image" : "zip"): \(fault ?? "none")"
                    #expect(out.exitCode == (fault == nil ? 0 : 1), "\(name)")
                    #expect(try noNotaryFolder(h), "\(name)")
                    if fault == nil { #expect(h.calls.contains("key-file 600"), "\(name)") } } } }

        /// Review Focus 4: no value of the seven, on any path, json-upload-fails included (its stand-in error holds both).
        @Test func noValueIsPrintedOnAnyPath() throws {
            let secrets = ["Stand-in Signer", "TEAM000000", "stand-in-password", ReleaseHarness.standInValues["APPLE_DEVELOPER_ID_P12_BASE64"]!,
                           ReleaseHarness.standInValues["APPLE_NOTARY_PRIVATE_KEY_BASE64"]!, "STANDINKEY", issuer]
            var runs: [(String?, [String: String?])] = ([nil] + stops.map(\.0) + ["staple-passing-once", "staple-passing-always", "validate-fails"]).map { ($0, [:]) }
            runs += notaryNames.map { (nil, [$0: ""]) }
            runs.append((nil, ["APPLE_NOTARY_PRIVATE_KEY_BASE64": "c3RhbmQt\naW4gcDg="]))
            for image in [false, true] {
                for (fault, changes) in runs {
                    let h = try harness(image: image); defer { h.cleanUp() }
                    var env = changes
                    for name in ["APPLE_DEVELOPER_ID_P12_BASE64", "APPLE_DEVELOPER_ID_P12_PASSWORD", "APPLE_DEVELOPER_IDENTITY", "APPLE_TEAM_ID"] where env[name] == nil {
                        env[name] = ReleaseHarness.standInValues[name] }
                    let out = notarize(h, image: image, fault: fault, env)
                    for text in [out.stdout, out.stderr] {
                        for secret in secrets { #expect(!text.contains(secret), "\(secret) with \(fault ?? "no fault"), \(image ? "disk image" : "zip")") } } } } }

        /// An xtrace the step inherits (SHELLOPTS, BASH_ENV, bash -x) is switched off before any value is read.
        @Test func anInheritedTraceShowsNoValue() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = notarize(h, ["SHELLOPTS": "xtrace"])
            #expect(out.exitCode == 0, "\(out.stderr)")
            for secret in [ReleaseHarness.standInValues["APPLE_NOTARY_PRIVATE_KEY_BASE64"]!, "STANDINKEY", issuer] {
                #expect(!(out.stdout + out.stderr).contains(secret), "\(secret)") } }

        @Test func refusesAWrongShapeAndMissingValues() throws {
            let h = try harness(); defer { h.cleanUp() }
            for shape in [[], ["--zip", "dist/c/for-notary.zip"], arguments + ["--extra"], ["--zip", "dist/c/for-notary.zip", "--app", "dist/c/MacMosh.app", "--out"]] {
                let out = h.run(shape, script: script, environment: values())
                #expect(out.exitCode == 2 && out.stderr == usage, "\(shape)") }
            for shape in [["--disk-image", "x.dmg", "--zip", "y.zip", "--out", "o"], ["--zip", "y.zip", "--disk-image", "x.dmg", "--out", "o"],
                          ["--disk-image", "x.dmg", "--app", "y.app", "--out", "o"], ["--disk-image", "x.dmg"], ["--disk-image", "x.dmg", "--out"],
                          ["--disk-image", "", "--out", "o"], ["--disk-image", ""], ["--disk-image"], ["--out", "o"],
                          imageArguments + ["--extra"]] {
                let out = h.run(shape, script: script, environment: values())
                #expect(out.exitCode == 2 && out.stderr == usage, "\(shape)") }
            for name in notaryNames {
                let out = notarize(h, [name: ""])
                #expect(out.exitCode == 1 && out.stderr == "notarize.sh: FAILED: \(name) is empty; set it in the macos-release environment.\n") }
            let broken = notarize(h, ["APPLE_NOTARY_PRIVATE_KEY_BASE64": "c3RhbmQt\naW4gcDg="])
            #expect(broken.exitCode == 1 && lastLine(broken.stderr) == "notarize.sh: FAILED: APPLE_NOTARY_PRIVATE_KEY_BASE64 is not one unbroken base64 text, so it was not decoded.")
            let zip = h.run(["--zip", "dist/c/none.zip", "--app", "dist/c/MacMosh.app", "--out", "dist/c/notary"], script: script, environment: values())
            #expect(zip.exitCode == 1 && zip.stderr == "notarize.sh: FAILED: dist/c/none.zip does not exist.\n")
            let app = h.run(["--zip", "dist/c/for-notary.zip", "--app", "dist/c/None.app", "--out", "dist/c/notary"], script: script, environment: values())
            #expect(app.exitCode == 1 && app.stderr == "notarize.sh: FAILED: dist/c/None.app does not exist.\n")
            #expect(!h.calls.contains { $0.hasPrefix("xcrun ") })
            #expect(try noNotaryFolder(h)) }

        @Test func refusesMissingValuesAndAMissingImageWithItsPrefix() throws {
            let h = try imageHarness(); defer { h.cleanUp() }
            for name in notaryNames {
                let out = notarizeImage(h, [name: ""])
                #expect(out.exitCode == 1 && out.stderr == imagePrefix + "FAILED: \(name) is empty; set it in the macos-release environment.\n") }
            let broken = notarizeImage(h, ["APPLE_NOTARY_PRIVATE_KEY_BASE64": "c3RhbmQt\naW4gcDg="])
            #expect(broken.exitCode == 1 && broken.stderr == imagePrefix + "FAILED: APPLE_NOTARY_PRIVATE_KEY_BASE64 is not one unbroken base64 text, so it was not decoded.\n")
            let missing = h.run(["--disk-image", "dist/signed/None.dmg", "--out", "dist/signed/notary"], script: script, environment: values())
            #expect(missing.exitCode == 1 && missing.stderr == imagePrefix + "FAILED: dist/signed/None.dmg does not exist.\n")
            #expect(!h.calls.contains { $0.hasPrefix("xcrun ") })
            #expect(try noNotaryFolder(h)) }
    }
}
