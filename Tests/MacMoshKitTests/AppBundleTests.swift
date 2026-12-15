import Foundation
import ImageIO
import Testing
@testable import MacMoshKit

private func readPlist(_ relativePath: String) throws -> [String: Any]? {
    let url = repoRoot().appendingPathComponent(relativePath)
    return try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
}

/// A picture's width and height in pixels, read through ImageIO.
private func pixelSize(_ relativePath: String) throws -> [Int] {
    let url = repoRoot().appendingPathComponent(relativePath)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "cannot read \(relativePath)")
    let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    return [properties[kCGImagePropertyPixelWidth] as? Int ?? -1, properties[kCGImagePropertyPixelHeight] as? Int ?? -1]
}

/// Runs scripts/build-app.sh with every MACMOSH_* variable removed, for its refusals only: past 10 seconds it is
/// stopped and the test fails, so a refusal that slipped through and started a build cannot run on.
private func runBuildScript(_ arguments: [String]) throws -> (exitCode: Int32, stdout: String, stderr: String) {
    let process = Process()
    process.executableURL = repoRoot().appendingPathComponent("scripts/build-app.sh")
    process.arguments = arguments
    process.currentDirectoryURL = repoRoot()
    process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("MACMOSH_") }
    let out = Pipe(), err = Pipe()
    process.standardOutput = out
    process.standardError = err
    try process.run()
    let deadline = Date().addingTimeInterval(10)
    while process.isRunning {
        if Date() > deadline {
            process.terminate()
            Issue.record("build-app.sh ran past 10 seconds")
            break
        }
        Thread.sleep(forTimeInterval: 0.02)
    }
    process.waitUntilExit()
    let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return (process.terminationStatus, stdout, stderr)
}

@Suite struct AppBundleTests {
    /// The release script builds into dist/release/<version>, never over dist/MacMosh.app (issue #36).
    @Test func theBuildScriptBuildsIntoAFolderUnderDist() throws {
        let script = try String(contentsOf: repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        for part in ["usage: scripts/build-app.sh [--adhoc | --debug] [--into <folder under dist/>]", "app=\"$into/MacMosh.app\"",
                     "--into takes a folder under dist/, such as dist/release/0.1.0", "while [ \"$#\" -gt 0 ]"] {
            #expect(script.contains(part), "\(part)") }
        let parse = try #require(script.range(of: "while [ \"$#\" -gt 0 ]"))
        let version = try #require(script.range(of: "version=$(sed -n"))
        #expect(parse.lowerBound < version.lowerBound) }

    /// Each refusal comes before the version read, so it builds nothing and writes nothing.
    @Test func theBuildScriptRefusesABadInto() throws {
        let script = try String(contentsOf: repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        try #require(script.contains("while [ \"$#\" -gt 0 ]"), "no new parser yet; running the script now would build")
        for (arguments, line) in [(["--into", "/tmp/elsewhere"], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  (["--into", "dist/../elsewhere"], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  // dist/. and dist// are dist/ itself, so they would build over dist/MacMosh.app.
                                  (["--into", "dist/."], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  (["--into", "dist//"], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  (["--into", "dist/./x"], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  (["--into", "dist/"], "build-app.sh: FAILED: --into takes a folder under dist/, such as dist/release/0.1.0"),
                                  (["--into", ""], "usage: scripts/build-app.sh [--adhoc | --debug] [--into <folder under dist/>]"),
                                  (["--into"],"usage: scripts/build-app.sh [--adhoc | --debug] [--into <folder under dist/>]"),
                                  (["--debug", "--into", "dist/x"], "usage: scripts/build-app.sh [--adhoc | --debug] [--into <folder under dist/>]")] {
            let out = try runBuildScript(arguments)
            #expect(out.exitCode == 2 && out.stderr == line + "\n" && out.stdout.isEmpty, "\(arguments)") } }

    @Test func theInfoPlistSaysWhatTheDesignSays() throws {
        let plist = try readPlist("App/Info.plist")
        #expect(plist?["CFBundleIdentifier"] as? String == "io.github.shariqh.macmosh")
        #expect(plist?["CFBundleIdentifier"] as? String == MacMoshInfo.bundleID)
        #expect(plist?["CFBundleName"] as? String == "MacMosh")
        #expect(plist?["CFBundleDisplayName"] as? String == "MacMosh")
        #expect(plist?["CFBundleExecutable"] as? String == "MacMosh")
        #expect(plist?["CFBundlePackageType"] as? String == "APPL")
        #expect(plist?["LSUIElement"] == nil)
        #expect(plist?["LSMinimumSystemVersion"] as? String == "15.0")
        #expect((plist?["NSAppleEventsUsageDescription"] as? String)?.isEmpty == false)
        #expect((plist?["NSLocalNetworkUsageDescription"] as? String)?.isEmpty == false)
    }

    /// Anti-goal and rule 7 of the regular-app design: no delegate cancels a quit, so a logout is never held up.
    @Test func theAppNeverCancelsAQuit() throws {                // Review Focus 1
        let folder = repoRoot().appendingPathComponent("Sources/MacMoshApp")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var read = 0
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            read += 1
            for refused in ["func applicationShouldTerminate(", ".terminateCancel"] {
                #expect(!text.contains(refused), "\(url.lastPathComponent) contains \(refused)") }
        }
        #expect(read > 0, "no Swift file was read under Sources/MacMoshApp")
    }

    @Test func theEntitlementsFileHasOnlyAppleEvents() throws {
        let plist = try readPlist("App/MacMosh.entitlements")
        #expect(plist?.count == 1)
        #expect(plist?["com.apple.security.automation.apple-events"] as? Bool == true)
    }

    /// `MacMosh` and `macmosh` are one file on a case-insensitive volume (macOS's default), so the app
    /// and the command can't share a folder. The command lives in `Contents/Helpers`.
    @Test func theBundleKeepsTheAppAndTheCommandApart() throws {
        let url = repoRoot().appendingPathComponent("scripts/build-app.sh")
        let script = try String(contentsOf: url, encoding: .utf8)
        #expect(script.contains("Contents/Helpers/macmosh"))
        #expect(!script.contains("Contents/MacOS/macmosh"))
    }

    @Test func theSigningIdentityIsNeverInTheRepo() throws {
        let root = repoRoot()
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["ls-files", "-z"]
        git.currentDirectoryURL = root
        let pipe = Pipe()
        git.standardOutput = pipe
        try git.run()
        let listing = pipe.fileHandleForReading.readDataToEndOfFile()
        git.waitUntilExit()
        #expect(git.terminationStatus == 0)

        let names = String(decoding: listing, as: UTF8.self).split(separator: "\0").map(String.init)
        #expect(names.contains("Package.swift"))   // the listing worked
        // A real certificate name has the phrase, a colon, then a space and the owner's name. The plan
        // names the bare prefix, with a backtick after the colon, which is not a certificate name.
        // The phrase is built in pieces so that this file doesn't contain it itself.
        let phrase = "Developer ID " + "Application:" + " "
        var offenders: [String] = []
        for name in names {
            guard let data = FileManager.default.contents(atPath: root.appendingPathComponent(name).path) else { continue }
            if data.range(of: Data(phrase.utf8)) != nil { offenders.append(name) }
        }
        #expect(offenders.isEmpty, "found the signing identity in: \(offenders)")
    }

    @Test func theIconDocumentHasALightAndADarkLayer() throws {
        let url = repoRoot().appendingPathComponent("App/AppIcon.icon/icon.json")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let layers = try #require(((json["groups"] as? [[String: Any]])?.first?["layers"]) as? [[String: Any]])
        try #require(layers.count == 2)
        #expect(layers.map { $0["name"] as? String } == ["m-light", "m-dark"])
        #expect(layers.map { $0["image-name"] as? String } == ["m-light.png", "m-dark.png"])
        func hidden(_ l: [String: Any]) -> [String] {
            (l["hidden-specializations"] as? [[String: Any]] ?? []).map { "\($0["appearance"] as? String ?? "default")=\($0["value"] as? Bool ?? false)" } }
        #expect(hidden(layers[0]) == ["default=false", "dark=true"] && hidden(layers[1]) == ["default=true", "dark=false"])
        #expect((json["supported-platforms"] as? [String: Any])?["squares"] as? [String] == ["macOS"])
        // Round 2, decision 6: with the group's translucency on (the default), ictool's renders lightened the light
        // M's lower rows and darkened the dark M's; with it off they match the layer pictures.
        let translucency = (json["groups"] as? [[String: Any]])?.first?["translucency"] as? [String: Any]
        #expect(translucency?["enabled"] as? Bool == false)
        #expect(try pixelSize("App/AppIcon.icon/Assets/m-light.png") == [1024, 1024])
        #expect(try pixelSize("App/AppIcon.icon/Assets/m-dark.png") == [1024, 1024])
        #expect(try pixelSize("App/AppIcon-16.png") == [16, 16]) }

    /// Round 2, decision 1: the layered icon. Assets.car carries the light and dark M, AppIcon.icns the light M
    /// with the solid 16-pixel M. On CI's macOS 15 and 26 runners the system's 16-point icon showed Assets.car's
    /// tiles, not the .icns's solid M (pull request 176), so both draw from Assets.car.
    @Test func theInfoPlistNamesTheIcon() throws {
        let plist = try readPlist("App/Info.plist")
        #expect(plist?["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist?["CFBundleIconName"] as? String == "AppIcon") }

    /// Round 2, decisions 2 and 4: the build copies the committed Assets.car and packs the iconset; it never runs
    /// actool, so no Xcode is needed (actool from Xcode 26 crashed on CI's macOS 15 image, pull request 176). Both
    /// files go in after the sample-menu check and before signing, so the final verify covers them.
    @Test func theBuildScriptCopiesTheIconBeforeItSigns() throws {
        let script = try String(contentsOf: repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        for part in ["-s App/Assets.car ]", "iconutil -c icns -o", "App/AppIcon.iconset"] {
            #expect(script.contains(part), "\(part)") }
        #expect(!script.contains("actool"))
        let carCheck = try #require(script.range(of: "-s App/Assets.car ]"))
        let pack = try #require(script.range(of: "iconutil -c icns -o"))
        let makeApp = try #require(script.range(of: "rm -rf \"$app\""))
        let sampleCheck = try #require(script.range(of: "sample_variable=MACMOSH_SAMPLE_MENU"))
        let copyCar = try #require(script.range(of: "cp App/Assets.car \"$app/Contents/Resources/\""))
        let copyIcns = try #require(script.range(of: "cp \"$work/AppIcon.icns\" \"$app/Contents/Resources/\""))
        let firstSign = try #require(script.range(of: "scripts/sign-app.sh --app \"$app\""))
        #expect(carCheck.lowerBound < makeApp.lowerBound && pack.lowerBound < makeApp.lowerBound)
        #expect(makeApp.lowerBound < sampleCheck.lowerBound)
        for copy in [copyCar, copyIcns] {
            #expect(sampleCheck.lowerBound < copy.lowerBound && copy.lowerBound < firstSign.lowerBound) }
        #expect(script.components(separatedBy: "codesign --verify --deep --strict").count == 2) }

    /// Round 2, decision 2: App/Assets.car is actool's compile of App/AppIcon.icon, committed. An asset catalog is
    /// a BOM file; the three appearance names are those round 1's compile listed (light, dark and tintable).
    @Test func theCommittedAssetsCarIsThere() throws {
        let car = try Data(contentsOf: repoRoot().appendingPathComponent("App/Assets.car"))
        #expect(car.count > 100_000)
        #expect(car.prefix(8) == Data("BOMStore".utf8))
        for name in ["NSAppearanceNameAqua", "NSAppearanceNameDarkAqua", "ISAppearanceTintable"] {
            #expect(car.range(of: Data(name.utf8)) != nil, "\(name)") } }

    /// Round 2, decision 3: scripts/make-icon.sh is the one written way to make the icon's files again, by hand,
    /// with Xcode 26 or newer. It writes only under App/ and in its own work folder, and deletes nothing.
    @Test func theIconIsMadeAgainOnlyByMakeIcon() throws {
        let url = repoRoot().appendingPathComponent("scripts/make-icon.sh")
        let script = try String(contentsOf: url, encoding: .utf8)
        #expect(script.filter { $0 == "\n" }.count <= 70)
        #expect(FileManager.default.isExecutableFile(atPath: url.path))
        for part in ["xcrun actool \"$work/App/AppIcon.icon\"", "--platform macosx", "--minimum-deployment-target 15.0",
                     "--app-icon AppIcon", "--target-device mac", "--standalone-icon-behavior all", "DEVELOPER_DIR",
                     "scripts/draw-icon/main.swift Sources/MacMoshKit/Look/IconArt.swift", "iconutil -c iconset -o",
                     "icon_16x16.png", "App/AppIcon-16.png", "App/Assets.car", "App/AppIcon.iconset", "mktemp -d"] {
            #expect(script.contains(part), "\(part)") }
        for line in script.split(separator: "\n") where line.trimmingCharacters(in: .whitespaces).hasPrefix("cp ") {
            let target = String(line.split(separator: " ").last ?? "")
            #expect(target.hasPrefix("\"App/") || target.hasPrefix("App/") || target.hasPrefix("\"$work"), "\(line)") }
        #expect(script.range(of: #"(^|[\s;|&(])rm\s"#, options: .regularExpression) == nil)
        // Issue 183: everything is made and checked in the work folder first; the copies into App/ come after the last
        // check, so a stop partway leaves App/ as it was.
        let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let lastStop = try #require(lines.lastIndex { $0.contains("stop \"") && !$0.hasPrefix("stop()") })
        let firstCopy = try #require(lines.firstIndex { line in
            guard line.hasPrefix("cp "), let target = line.split(separator: " ").last else { return false }
            return target.hasPrefix("App/") || target.hasPrefix("\"App/") })
        #expect(lastStop < firstCopy)
        // A loop that checks and copies in turn would pass that by its lines' order alone (make-icon.sh before issue 183
        // did, with its size loop): every loop that holds a check ends before the first copy.
        for (i, line) in lines.enumerated() where i < lastStop && (line.hasPrefix("for ") || line.hasPrefix("while ")) {
            let end = lines[i...].firstIndex { $0 == "done" || $0.hasPrefix("done ") || $0.hasPrefix("done<") } ?? lines.count
            if end > lastStop { #expect(end < firstCopy, "\(line)") } }
        #expect(script.contains("\"$work/draw-icon\" \"$work\"") && !script.contains("\"$work/draw-icon\" ."))
        // Every copy stands on a line of its own, so the order check sees it (no `; cp`, `&& cp` or `do cp`).
        for line in lines where !line.hasPrefix("#") && line.range(of: #"(^|[\s;&|])cp\s"#, options: .regularExpression) != nil {
            #expect(line.hasPrefix("cp "), "\(line)") }
        let check = try String(contentsOf: repoRoot().appendingPathComponent("scripts/check.sh"), encoding: .utf8)
        #expect(check.contains("shellcheck scripts/make-icon.sh"))
        let workflow = try String(contentsOf: repoRoot().appendingPathComponent(".github/workflows/icon-pictures.yml"),
                                  encoding: .utf8)
        #expect(workflow.contains("'scripts/make-icon.sh'"))
        let build = try String(contentsOf: repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        // The build only names it, in comments and in its stop message; it never runs it.
        #expect(!build.split(separator: "\n").contains { line in
            let code = line.trimmingCharacters(in: .whitespaces)
            return code.contains("make-icon.sh") && !code.hasPrefix("#") && !code.hasPrefix("echo ") }) }

    /// The iconset that build-app.sh packs into AppIcon.icns: actool's light render, every size, with the solid M at 16.
    @Test func theIconsetHasEverySize() throws {
        let sizes = [("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
                     ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256),
                     ("icon_256x256@2x.png", 512), ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)]
        for (name, side) in sizes {
            #expect(try pixelSize("App/AppIcon.iconset/\(name)") == [side, side], "\(name)") }
        // The 16-pixel picture is the solid M, not a shrunk render of the tiles (design 8.1).
        let root = repoRoot()
        #expect(try Data(contentsOf: root.appendingPathComponent("App/AppIcon.iconset/icon_16x16.png"))
            == Data(contentsOf: root.appendingPathComponent("App/AppIcon-16.png"))) }

    /// A runner that stayed light must not leave light pictures under dark names: the dark pictures
    /// run only when the switch to dark was read back.
    @Test func theDarkPicturesWaitForTheDarkSwitch() throws {
        let workflow = try String(contentsOf: repoRoot().appendingPathComponent(".github/workflows/icon-pictures.yml"),
                                  encoding: .utf8)
        let steps = workflow.components(separatedBy: "      - name: ")
        let turn = try #require(steps.first { $0.hasPrefix("Turn on dark\n") })
        let dark = try #require(steps.first { $0.hasPrefix("The icon in dark\n") })
        #expect(turn.contains("        id: dark\n"))
        #expect(dark.contains("steps.dark.outcome == 'success'"))
    }

    /// The Finder check names what it checks, that the pictures were taken; a person reads what they show.
    @Test func theFinderCheckSaysOnlyThatThePicturesWereTaken() throws {
        let check = try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/icon-pictures.sh"),
                               encoding: .utf8)
        #expect(check.contains("result \"Finder pictures were taken\" PASS"))
        #expect(!check.contains("Finder shows the app"))
    }

    /// Round 2, decision 5: the Dark icon style is tried on the macOS 26 runner only, in the workflow, through
    /// AppleIconAppearanceTheme (a guessed name, not Apple's). Its pictures run whether or not the try took, and the
    /// check reads NOT-SHOWN, naming the setting and what it reads, when the read-back is not RegularDark. No script
    /// in the repository changes a setting, so none can change one on a person's own Mac.
    @Test func theDarkIconStyleIsTriedOnlyOnTheRunner() throws {
        let workflow = try String(contentsOf: repoRoot().appendingPathComponent(".github/workflows/icon-pictures.yml"),
                                  encoding: .utf8)
        let steps = workflow.components(separatedBy: "      - name: ")
        let style = try #require(steps.first { $0.hasPrefix("Try the Dark icon style\n") })
        let pictures = try #require(steps.first { $0.hasPrefix("The icon in the Dark icon style\n") })
        #expect(style.contains("        id: style\n") && style.contains("matrix.os == 'macos-26'"))
        #expect(style.contains("defaults write -g AppleIconAppearanceTheme"))
        #expect(style.contains("defaults read -g AppleIconAppearanceTheme"))
        #expect(pictures.contains("matrix.os == 'macos-26' && steps.build.outcome == 'success'"))
        #expect(!pictures.contains("steps.style.outcome") && pictures.contains("icon-pictures.sh darkstyle"))
        let check = try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/icon-pictures.sh"),
                               encoding: .utf8)
        #expect(check.contains("if [ \"$theme\" != RegularDark ]; then\n        result \"$check\" NOT-SHOWN"))
        #expect(check.contains("AppleIconAppearanceTheme (a guessed name, not Apple's) $(defaults read"))
        // Issue 183: the check also wants the system's icon to show a lit tile of the M, not only a dark unlit one.
        #expect(check.contains("lit_tinted light") && check.contains("lit_tinted()"))
        #expect(steps.filter { $0.contains("defaults write") }.count == 1)
        let root = repoRoot()
        let scripts = try #require(FileManager.default.enumerator(at: root.appendingPathComponent("scripts"),
                                                                  includingPropertiesForKeys: nil))
        for case let url as URL in scripts where !url.hasDirectoryPath {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            #expect(!text.contains("defaults write"), "\(url.lastPathComponent)") }
    }

    /// Issue #325: the runner's login trial is debug-only code, as the sample menus are. build-app.sh looks for the
    /// name of its variable in both programs of a release build and in the debug app, as it looks for the sample
    /// menu's (it is not run here: it builds).
    @Test func theBuildScriptLooksForTheLoginTrialToo() throws {
        let script = try String(contentsOf: repoRoot().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        let start = try #require(script.range(of: "sample_variable=MACMOSH_SAMPLE_MENU"))
        let end = try #require(script.range(of: "# Block B:"))
        let check = script[start.lowerBound..<end.lowerBound]
        #expect(check.contains("trial_variable=MACMOSH_LOGIN_TRIAL"))
        #expect(check.components(separatedBy: "for variable in \"$sample_variable\" \"$trial_variable\"; do").count == 3)
    }

    /// Issue #325: release-checks.sh's sample-menu check stops on a program that contains either debug-only name, and
    /// passes one with neither. Run on stand-in programs in a temporary folder.
    @Test func theReleaseCheckStopsOnTheLoginTrial() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-325-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("MacMosh.app")
        for sub in ["Contents/MacOS", "Contents/Helpers"] {
            try FileManager.default.createDirectory(at: app.appendingPathComponent(sub), withIntermediateDirectories: true) }
        for (name, held) in [(nil, nil), ("Contents/MacOS/MacMosh", "MACMOSH_LOGIN_TRIAL"),
                             ("Contents/Helpers/macmosh", "MACMOSH_LOGIN_TRIAL"), ("Contents/MacOS/MacMosh", "MACMOSH_SAMPLE_MENU")]
                as [(String?, String?)] {
            for program in ["Contents/MacOS/MacMosh", "Contents/Helpers/macmosh"] {
                let text = "stand-in\n" + (program == name ? (held ?? "") + "\n" : "")
                try text.write(to: app.appendingPathComponent(program), atomically: true, encoding: .utf8) }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [repoRoot().appendingPathComponent("scripts/release-checks.sh").path, "built", "--app", app.path,
                                 "--version", "0.1.0", "--sdk", "15.5", "--check", "sample-menu"]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            try process.run()
            // As runBuildScript: a check that hangs is stopped after 10 seconds and fails, instead of hanging the suite.
            let deadline = Date().addingTimeInterval(10)
            while process.isRunning {
                if Date() > deadline { process.terminate(); Issue.record("release-checks.sh ran past 10 seconds"); break }
                Thread.sleep(forTimeInterval: 0.02)
            }
            process.waitUntilExit()
            let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            if let name, let held {
                #expect(process.terminationStatus == 1 && stderr
                        == "release-checks.sh: FAILED: \(name) contains \(held), so it is not a release build.\n", "\(name) \(held)")
            } else {
                #expect(process.terminationStatus == 0 && stdout == "release-checks.sh: built: sample-menu passed\n", "\(stderr)")
            }
        }
    }

    /// Issue #325: CI's login trial registers a real login item, so drive-window.sh starts it only on a GitHub-hosted
    /// runner: the guard comes first in login_trial and returns before the one line that sets the variable.
    @Test func theLoginTrialRunsOnlyOnAGitHubHostedRunner() throws {
        let script = try String(contentsOf: repoRoot().appendingPathComponent("scripts/ci/drive-window.sh"), encoding: .utf8)
        let body = try #require(script.components(separatedBy: "\nlogin_trial() {\n").dropFirst().first)
        let guardLine = try #require(body.range(of:
            "    if [ -z \"${GITHUB_ACTIONS:-}\" ] || [ \"${RUNNER_ENVIRONMENT:-}\" != github-hosted ]; then\n"))
        let stop = try #require(body.range(of: "        return 0\n    fi\n", range: guardLine.upperBound..<body.endIndex))
        let start = try #require(body.range(of: "MACMOSH_LOGIN_TRIAL=1 MACMOSH_SUPPORT_DIR="))
        #expect(!body[..<guardLine.lowerBound].contains("$APP") && stop.upperBound <= start.lowerBound)
        #expect(script.components(separatedBy: "MACMOSH_LOGIN_TRIAL=1 MACMOSH_SUPPORT_DIR=").count == 2)
    }
}
