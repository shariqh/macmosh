import Foundation
import Testing

/// A source folder for the stand-in `hdiutil`: a file, a file in a folder, and a link.
private func makeSource(_ h: ReleaseHarness) throws -> URL {
    let files = FileManager.default
    let source = h.repo.appendingPathComponent("dist/src")
    try files.createDirectory(at: source.appendingPathComponent("nested"), withIntermediateDirectories: true)
    try "one\n".write(to: source.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
    try "two\n".write(to: source.appendingPathComponent("nested/b.txt"), atomically: true, encoding: .utf8)
    try files.createSymbolicLink(atPath: source.appendingPathComponent("link").path, withDestinationPath: "a.txt")
    return source
}

/// A made-up mount folder in the harness, absolute, as the stand-in requires (Ruling 16).
private func makeMount(_ h: ReleaseHarness, _ name: String) throws -> URL {
    let mount = h.root.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
    return mount
}

private let script = "make-disk-image.sh"
private let usage = "usage: scripts/make-disk-image.sh"

private func lastLine(_ text: String) -> String? { text.split(separator: "\n").last.map(String.init) }

/// A harness with make-disk-image.sh, the made-up layout files, and a two-file stand-in app in dist/app.
private func harness() throws -> ReleaseHarness {
    let h = try ReleaseHarness(scripts: [script], standInBuild: false, diskImageLayout: true)
    let app = h.repo.appendingPathComponent("dist/app/MacMosh.app/Contents")
    try FileManager.default.createDirectory(at: app.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    try "stand-in app\n".write(to: app.appendingPathComponent("MacOS/MacMosh"), atomically: true, encoding: .utf8)
    try "stand-in plist\n".write(to: app.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
    return h
}

/// The script's arguments for the stand-in app, version 0.1.0, into dist/out.
private let arguments = ["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out", "dist/out"]

private func hdiutilCalls(_ h: ReleaseHarness) -> [String] { h.calls.filter { $0.hasPrefix("hdiutil ") } }

private func trash(_ h: ReleaseHarness) throws -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".Trash").path)) ?? []
}

extension HostScriptTests {
    /// scripts/make-disk-image.sh and the stand-in `hdiutil` (issue #246). No test runs the real `hdiutil`: the
    /// harness puts its stand-in first on `PATH`, and the stand-in's image is a header line and a tar archive.
    @Suite struct ReleaseDiskImageTests {
        /// The base every later stand-in test stands on (Ruling 16): a stand-in staple appends bytes to the image, and
        /// `attach` reads only the archive's own length. The image may stand first or last (pre-flight ruling P-2).
        @Test func theStandInImageIgnoresBytesAfterItsArchive() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let source = try makeSource(h)
            let image = "dist/stand-in.dmg"
            let made = h.standIn("hdiutil", ["create", "-volname", "MacMosh", "-srcfolder", "dist/src", "-fs", "APFS", "-format", "UDZO", image])
            #expect(made.exitCode == 0, "\(made.stderr)")
            let imageURL = h.repo.appendingPathComponent(image)
            let handle = try FileHandle(forWritingTo: imageURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\nstand-in ticket\n".utf8))
            try handle.close()
            #expect(try String(contentsOf: imageURL, encoding: .isoLatin1).hasPrefix("stand-in disk image "))

            for (name, arguments) in [("mount-first", ["attach", image, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint"]),
                                      ("mount-last", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint"])] {
                let mount = try makeMount(h, name)
                let out = h.standIn("hdiutil", name == "mount-first" ? arguments + [mount.path] : arguments + [mount.path, image])
                #expect(out.exitCode == 0, "\(name): \(out.stderr)")
                let files = FileManager.default
                #expect(try files.contentsOfDirectory(atPath: mount.path).sorted() == ["a.txt", "link", "nested"], "\(name)")
                #expect(try String(contentsOf: mount.appendingPathComponent("a.txt"), encoding: .utf8) == "one\n", "\(name)")
                #expect(try String(contentsOf: mount.appendingPathComponent("nested/b.txt"), encoding: .utf8) == "two\n", "\(name)")
                #expect(try files.destinationOfSymbolicLink(atPath: mount.appendingPathComponent("link").path)
                        == files.destinationOfSymbolicLink(atPath: source.appendingPathComponent("link").path), "\(name)")
            }

            let relative = h.standIn("hdiutil", ["attach", image, "-mountpoint", "mount-relative"])
            #expect(relative.exitCode == 97, "\(relative.stderr)")
        }

        /// The stand-in's own faults, which later tasks' tests rely on (Ruling 16, pre-flight rulings P-3, P-6, P-14).
        @Test func theStandInFaultsChangeWhatAnAttachedImageShows() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let source = h.repo.appendingPathComponent("dist/src")
            let files = FileManager.default
            try files.createDirectory(at: source.appendingPathComponent("MacMosh.app/Contents/Resources"), withIntermediateDirectories: true)
            try files.createDirectory(at: source.appendingPathComponent("MacMosh.app/Contents/MacOS"), withIntermediateDirectories: true)
            try "stand-in app\n".write(to: source.appendingPathComponent("MacMosh.app/Contents/MacOS/MacMosh"), atomically: true, encoding: .utf8)
            try "stand-in layout\n".write(to: source.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
            try files.createSymbolicLink(atPath: source.appendingPathComponent("MacMosh.app/Contents/Resources/current").path, withDestinationPath: "one")
            #expect(h.standIn("hdiutil", ["create", "-srcfolder", "dist/src", "dist/i.dmg"]).exitCode == 0)
            #expect(h.standIn("hdiutil", ["verify", "dist/i.dmg"]).exitCode == 0)
            #expect(h.standIn("hdiutil", ["verify", "dist/i.dmg"], fault: "hdiutil-verify-fails").exitCode == 1)
            #expect(h.standIn("hdiutil", ["create", "-srcfolder", "dist/src", "dist/j.dmg"], fault: "create-fails").exitCode == 1)
            #expect(h.standIn("hdiutil", ["frobnicate"]).exitCode == 97)

            func attach(_ name: String, fault: String? = nil) throws -> URL {
                let mount = try makeMount(h, name)
                let out = h.standIn("hdiutil", ["attach", "dist/i.dmg", "-mountpoint", mount.path], fault: fault)
                #expect(out.exitCode == (fault == "attach-fails" ? 1 : 0), "\(name): \(out.stderr)")
                return mount
            }
            let plain = try attach("plain")
            #expect(Set(try files.contentsOfDirectory(atPath: plain.path)) == [".DS_Store", "MacMosh.app"])
            let extra = try attach("extra", fault: "image-extra-entry")
            #expect(Set(try files.contentsOfDirectory(atPath: extra.path)) == [".DS_Store", "MacMosh.app", "stand-in-extra"])
            let layout = try attach("layout", fault: "image-other-layout")
            #expect(try String(contentsOf: layout.appendingPathComponent(".DS_Store"), encoding: .utf8) == "stand-in other layout\n")
            let other = try attach("app", fault: "image-other-app")
            let program = try Data(contentsOf: other.appendingPathComponent("MacMosh.app/Contents/MacOS/MacMosh"))
            #expect(program != Data("stand-in app\n".utf8) && program.count == 13)
            let link = try attach("link", fault: "image-other-link")
            #expect(try files.destinationOfSymbolicLink(atPath: link.appendingPathComponent("MacMosh.app/Contents/Resources/current").path) != "one")
            #expect(try files.destinationOfSymbolicLink(atPath: plain.appendingPathComponent("MacMosh.app/Contents/Resources/current").path) == "one")
            _ = try attach("fails", fault: "attach-fails")

            let stuck = h.standIn("hdiutil", ["detach", plain.path], fault: "detach-fails")
            #expect(stuck.exitCode != 0)
            #expect(try !files.contentsOfDirectory(atPath: plain.path).isEmpty)
            let detached = h.standIn("hdiutil", ["detach", plain.path])
            #expect(detached.exitCode == 0, "\(detached.stderr)")
            #expect(try files.contentsOfDirectory(atPath: plain.path).isEmpty)
            #expect(try trash(h).contains("hdiutil-detached-1"))
        }

        /// A wrong or empty variable in a script under test must never reach a real folder: `attach` and `detach` act only
        /// inside the harness folder.
        @Test func theStandInTouchesNothingOutsideTheHarness() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let files = FileManager.default
            let outside = files.temporaryDirectory.appendingPathComponent("macmosh-outside-test-" + UUID().uuidString)
            try files.createDirectory(at: outside, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: outside) }
            try "known\n".write(to: outside.appendingPathComponent("keep.txt"), atomically: true, encoding: .utf8)
            _ = try makeSource(h)
            #expect(h.standIn("hdiutil", ["create", "-srcfolder", "dist/src", "dist/i.dmg"]).exitCode == 0)

            func untouched(_ what: Comment) throws {
                #expect(try files.contentsOfDirectory(atPath: outside.path) == ["keep.txt"], what)
                #expect(try String(contentsOf: outside.appendingPathComponent("keep.txt"), encoding: .utf8) == "known\n", what)
            }
            let attach = h.standIn("hdiutil", ["attach", "dist/i.dmg", "-mountpoint", outside.path])
            #expect(attach.exitCode == 97, "\(attach.stderr)")
            try untouched("attach")
            let detach = h.standIn("hdiutil", ["detach", outside.path])
            #expect(detach.exitCode == 97, "\(detach.stderr)")
            try untouched("detach")
            let inside = try makeMount(h, "inside")
            let dotted = h.standIn("hdiutil", ["detach", inside.path + "/../../" + outside.lastPathComponent])
            #expect(dotted.exitCode == 97, "\(dotted.stderr)")
            try untouched("detach with ..")
            let relative = h.standIn("hdiutil", ["detach", "dist"])
            #expect(relative.exitCode == 97, "\(relative.stderr)")
            #expect(files.fileExists(atPath: h.repo.appendingPathComponent("dist/src/a.txt").path))
            let empty = h.standIn("hdiutil", ["detach", ""])
            #expect(empty.exitCode == 97, "\(empty.stderr)")
            #expect(try trash(h).isEmpty)
            #expect(relative.stderr.contains("outside the harness"), "\(relative.stderr)")
        }

        /// The real tool does not overwrite: `man hdiutil` says "-ov overwrite an existing file. The default is not to
        /// overwrite existing files." So the stand-in refuses to, unless it is given -ov.
        @Test func theStandInCreateRefusesAnExistingFile() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            _ = try makeSource(h)
            let image = h.repo.appendingPathComponent("dist/i.dmg")
            #expect(h.standIn("hdiutil", ["create", "-srcfolder", "dist/src", "dist/i.dmg"]).exitCode == 0)
            let first = try Data(contentsOf: image)
            try "three\n".write(to: h.repo.appendingPathComponent("dist/src/c.txt"), atomically: true, encoding: .utf8)
            let second = h.standIn("hdiutil", ["create", "-srcfolder", "dist/src", "dist/i.dmg"])
            #expect(second.exitCode == 1, "\(second.stderr)")
            #expect(second.stderr == "hdiutil: create failed - File exists\n", "\(second.stderr)")
            #expect(try Data(contentsOf: image) == first)
            let forced = h.standIn("hdiutil", ["create", "-ov", "-srcfolder", "dist/src", "dist/i.dmg"])
            #expect(forced.exitCode == 0, "\(forced.stderr)")
            #expect(try Data(contentsOf: image) != first) }

        @Test func everyDiskImageToolHasAStandIn() {
            let names = ReleaseHarness.stubs.map(\.0)
            for tool in ["hdiutil", "codesign", "xcrun", "spctl", "ditto", "plutil"] { #expect(names.contains(tool), "\(tool)") } }

        @Test func makesTheImageFromTheSignedApp() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "make-disk-image.sh: made MacMosh-0.1.0.dmg")
            let calls = hdiutilCalls(h)
            let prefix = "hdiutil create -volname MacMosh -srcfolder \(h.runnerTemp.path)/macmosh-disk-image."
            #expect(calls.count == 1 && calls[0].hasPrefix(prefix) && calls[0].hasSuffix(" -fs APFS -format UDZO dist/out/MacMosh-0.1.0.dmg"), "\(calls)")
            #expect(!calls.joined().contains("-ov"))

            let mount = try makeMount(h, "mount")
            let attached = h.standIn("hdiutil", ["attach", "dist/out/MacMosh-0.1.0.dmg", "-readonly", "-mountpoint", mount.path])
            #expect(attached.exitCode == 0, "\(attached.stderr)")
            let files = FileManager.default
            #expect(Set(try files.contentsOfDirectory(atPath: mount.path)) == [".DS_Store", ".background", "Applications", "MacMosh.app"])
            #expect(try files.destinationOfSymbolicLink(atPath: mount.appendingPathComponent("Applications").path) == "/Applications")
            #expect(try String(contentsOf: mount.appendingPathComponent(".DS_Store"), encoding: .utf8) == "stand-in layout\n")
            #expect(try String(contentsOf: mount.appendingPathComponent(".background/background.tiff"), encoding: .utf8) == "stand-in picture\n")
            #expect(try String(contentsOf: mount.appendingPathComponent("MacMosh.app/Contents/MacOS/MacMosh"), encoding: .utf8) == "stand-in app\n")
            #expect(try files.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }.isEmpty)
            #expect(try trash(h).contains { $0.hasPrefix("macmosh-disk-image.") }) }

        /// Review Focus 5: a second disk image in the hand-off folder must not reach a later stage.
        @Test func refusesAFolderThatAlreadyHoldsADiskImage() throws {
            let h = try harness(); defer { h.cleanUp() }
            try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/out"), withIntermediateDirectories: true)
            try "other\n".write(to: h.repo.appendingPathComponent("dist/out/Other.dmg"), atomically: true, encoding: .utf8)
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/out already holds a disk image (Other.dmg).\n", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        /// An existing image is refused whatever the case of its ending: on a disk that ignores case, `hdiutil create`
        /// would fail on the same name, and the partial-image branch would then move a file this run did not write.
        @Test func refusesAFolderThatAlreadyHoldsADiskImageInAnyCase() throws {
            let h = try harness(); defer { h.cleanUp() }
            try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/out"), withIntermediateDirectories: true)
            try "other\n".write(to: h.repo.appendingPathComponent("dist/out/Other.DMG"), atomically: true, encoding: .utf8)
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/out already holds a disk image (Other.DMG).\n", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        @Test func leavesNoImageWhenHdiutilFails() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: script, fault: "create-fails")
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "make-disk-image.sh: FAILED: hdiutil could not make MacMosh-0.1.0.dmg; its output is above.", "\(out.stderr)")
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: hdiutil could not make MacMosh-0.1.0.dmg; its output is above.\n"))
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            let moved = try trash(h)
            #expect(moved.contains { $0.hasPrefix("macmosh-disk-image.") }, "\(moved)")
            #expect(moved.contains("MacMosh-0.1.0.dmg"), "\(moved)") }

        @Test(arguments: ["layout.DS_Store", "background.tiff"])
        func refusesMissingLayoutFiles(_ file: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            try FileManager.default.moveItem(at: h.repo.appendingPathComponent("scripts/disk-image/\(file)"),
                                             to: h.repo.appendingPathComponent("dist/away"))
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: scripts/disk-image/\(file) is missing.\n", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        /// Design 4.2: every failure prints `FAILED: <what>`; a tool's own exit status is not always 1.
        @Test func saysSoWhenTheContentsCannotBePrepared() throws {
            let h = try harness(); defer { h.cleanUp() }
            let picture = h.repo.appendingPathComponent("scripts/disk-image/background.tiff")
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: picture.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: picture.path) }
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: could not prepare the contents of MacMosh-0.1.0.dmg; the failing command's output is above.\n"), "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }.isEmpty)
            #expect(try trash(h).contains { $0.hasPrefix("macmosh-disk-image.") }) }

        /// The `ditto` step's failure: a file `ditto` cannot read (mode 000), which the stand-in hands on to the real tool.
        @Test func saysSoWhenTheAppCannotBeCopied() throws {
            let h = try harness(); defer { h.cleanUp() }
            let file = h.repo.appendingPathComponent("dist/app/MacMosh.app/Contents/unreadable")
            try "hidden\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1, "\(out.stderr)")
            #expect(lastLine(out.stderr) == "make-disk-image.sh: FAILED: could not prepare the contents of MacMosh-0.1.0.dmg; the failing command's output is above.", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }.isEmpty)
            #expect(try trash(h).contains { $0.hasPrefix("macmosh-disk-image.") }) }

        @Test func saysSoWhenTheOutFolderCannotBeMade() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "a file\n".write(to: h.repo.appendingPathComponent("dist/blocker"), atomically: true, encoding: .utf8)
            let out = h.run(["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out", "dist/blocker/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: could not make the folder dist/blocker/out.\n"), "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        @Test func refusesAMissingApp() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", "dist/none/MacMosh.app", "--version", "0.1.0", "--out", "dist/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/none/MacMosh.app does not exist.\n", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        /// A path that exists and is not a folder is not "missing".
        @Test func refusesAnAppThatIsAFile() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "not an app\n".write(to: h.repo.appendingPathComponent("dist/afile"), atomically: true, encoding: .utf8)
            let out = h.run(["--app", "dist/afile", "--version", "0.1.0", "--out", "dist/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/afile is not a folder.\n", "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        @Test(arguments: [[], ["--app", "dist/app/MacMosh.app", "--version", "0.1.0"], arguments + ["--adhoc"],
                          ["--app", "dist/app/MacMosh.app", "--version", "", "--out", "dist/out"], ["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out"]])
        func refusesAWrongShape(_ given: [String]) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(given, script: script)
            #expect(out.exitCode == 2, "\(given)")
            #expect(out.stderr.hasPrefix(usage), "\(out.stderr)")
            #expect(hdiutilCalls(h).isEmpty) }

        /// scripts/sign-disk-image.sh (design 4.2): signs the made image with the Developer ID certificate. In a suite of
        /// its own inside this one, so `refusesAWrongShape` here does not meet make-disk-image.sh's of the same name.
        @Suite struct SigningTheImage {
            private let signScript = "sign-disk-image.sh"
            private let signUsage = "usage: scripts/sign-disk-image.sh --image <file.dmg> --identity <SHA-1> --keychain <file>\n"
            private let image = "dist/signed/MacMosh-0.1.0.dmg"
            private let hash = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"
            /// An Info.plist that reads but has no CFBundleIdentifier.
            private let missingKey = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict><key>CFBundleName</key><string>MacMosh</string></dict></plist>\n"

            /// A harness with sign-disk-image.sh, the made-up bundle identifier, an image in dist/signed and a keychain file.
            private func signingHarness() throws -> (h: ReleaseHarness, keychain: String) {
                let h = try ReleaseHarness(scripts: [signScript], standInBuild: false, diskImageLayout: true)
                try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/signed"), withIntermediateDirectories: true)
                try "stand-in image\n".write(to: h.repo.appendingPathComponent(image), atomically: true, encoding: .utf8)
                let keychain = h.runnerTemp.appendingPathComponent("k.keychain-db").path
                FileManager.default.createFile(atPath: keychain, contents: Data())
                return (h, keychain)
            }

            /// Every stand-in call but git's.
            private func steps(_ h: ReleaseHarness) -> [String] { h.calls.filter { !$0.hasPrefix("git ") } }

            @Test func signsTheImageWithItsIdentifier() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let out = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript)
                #expect(out.exitCode == 0, "\(out.stderr)")
                #expect(steps(h) == ["codesign --force --timestamp --keychain \(keychain) --sign \(hash) -i io.example.macmosh.dmg \(image)"], "\(steps(h))")
                #expect(out.stdout == "sign-disk-image.sh: signed MacMosh-0.1.0.dmg (Developer ID)\n", "\(out.stdout)")
                #expect(out.stderr.isEmpty, "\(out.stderr)") }

            /// The stand-in remembers the identifier a signed image was given and shows it on the first line of a --display
            /// at --verbose=4, as the checks of the stage read it (the stand-in's own choice: no source shows the real order).
            @Test func theStandInShowsTheIdentifierOfASignedImage() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let shown = h.standIn("codesign", ["--display", "--verbose=4", image])
                #expect(shown.exitCode == 0 && !shown.stderr.contains("\nIdentifier=") && !shown.stderr.hasPrefix("Identifier="), "\(shown.stderr)")
                let signed = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript)
                #expect(signed.exitCode == 0, "\(signed.stderr)")
                #expect(try String(contentsOf: h.root.appendingPathComponent("identifier-MacMosh-0.1.0.dmg"), encoding: .utf8) == "io.example.macmosh.dmg\n")
                let after = h.standIn("codesign", ["--display", "--verbose=4", image])
                #expect(after.exitCode == 0 && after.stderr.hasPrefix("Identifier=io.example.macmosh.dmg\n"), "\(after.stderr)")
                let other = h.standIn("codesign", ["--display", "--verbose=4", image], fault: "image-other-identifier")
                #expect(other.exitCode == 0 && other.stderr.hasPrefix("Identifier=io.example.other.dmg\n"), "\(other.stderr)") }

            /// Nothing codesign writes is printed, on success or on failure: its words can name the certificate (the tool's own
            /// strings hold `Using identity "%s"` and `%s: ambiguous (matches "%s" and "%s" in %s)`). A refusal prints only a fixed
            /// phrase from a list, and the exit status. First that the stand-in's refusals say what these cases rely on.
            @Test func neverPrintsTheIdentity() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let out = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript)
                #expect(out.exitCode == 0, "\(out.stderr)")
                #expect(!(out.stdout + out.stderr).contains("ABCDEF01"))
                let refused = "0123456789ABCDEF0123456789ABCDEF01234567"
                let named = h.standIn("codesign", ["--force", "--timestamp", "--sign", refused, "-i", "io.example.macmosh.dmg", image])
                #expect(named.exitCode == 97 && named.stderr == "\(refused): no identity found\n", "\(named.stderr)")
                for given in [refused, refused.lowercased()] {
                    let failed = h.run(["--image", image, "--identity", given, "--keychain", keychain], script: signScript)
                    #expect(failed.exitCode == 1)
                    #expect(failed.stderr == "sign-disk-image.sh: codesign said: no identity found\n"
                            + "sign-disk-image.sh: FAILED: codesign could not sign MacMosh-0.1.0.dmg (exit 97, 1 line(s) of output not shown: they can name the certificate).\n", "\(failed.stderr)")
                    #expect(failed.stdout.isEmpty, "\(failed.stdout)")
                    #expect(!(failed.stdout + failed.stderr).localizedCaseInsensitiveContains("0123456789ABCDEF"), "\(failed.stderr)")
                } }

            /// codesign's words about two certificates with one name hold the owner's name and team: none of it is printed,
            /// only the phrase `ambiguous (matches` and the exit status.
            @Test func neverPrintsWhatCodesignSaysOfAnAmbiguousIdentity() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let said = h.standIn("codesign", ["--force", "--timestamp", "--keychain", keychain, "--sign", hash, "-i", "io.example.macmosh.dmg", image],
                                     fault: "image-sign-ambiguous")
                #expect(said.exitCode == 1 && said.stderr.contains("Alex Example (EXAMPLE123)") && said.stderr.contains("\""), "\(said.stderr)")
                let out = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript, fault: "image-sign-ambiguous")
                #expect(out.exitCode == 1)
                #expect(out.stderr == "sign-disk-image.sh: codesign said: ambiguous (matches\n"
                        + "sign-disk-image.sh: FAILED: codesign could not sign MacMosh-0.1.0.dmg (exit 1, 1 line(s) of output not shown: they can name the certificate).\n", "\(out.stderr)")
                let all = out.stdout + out.stderr
                #expect(out.stdout.isEmpty, "\(out.stdout)")
                for forbidden in ["Alex Example", "EXAMPLE123", "\"", hash, hash.lowercased(), keychain] {
                    #expect(!all.contains(forbidden), "\(forbidden): \(all)")
                } }

            /// On success nothing codesign writes is printed either: the script's one line only.
            @Test func printsOnlyItsOwnLineWhenCodesignSaysSomething() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let said = h.standIn("codesign", ["--force", "--timestamp", "--keychain", keychain, "--sign", hash, "-i", "io.example.macmosh.dmg", image],
                                     fault: "image-sign-says")
                #expect(said.exitCode == 0 && said.stderr.contains("Using identity \"Developer ID Application: Alex Example (EXAMPLE123)\""), "\(said.stderr)")
                let out = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript, fault: "image-sign-says")
                #expect(out.exitCode == 0, "\(out.stderr)")
                #expect(out.stdout == "sign-disk-image.sh: signed MacMosh-0.1.0.dmg (Developer ID)\n" && out.stderr.isEmpty, "\(out.stdout)\(out.stderr)") }

            /// The app's signing refuses an identity in silence, as before: only a disk image's refusal names it.
            @Test func theStandInNamesARefusedIdentityForADiskImageOnly() throws {
                let (h, _) = try signingHarness(); defer { h.cleanUp() }
                let app = h.standIn("codesign", ["--force", "--sign", "0123456789ABCDEF0123456789ABCDEF01234567", "dist/signed/MacMosh.app"])
                #expect(app.exitCode == 97 && app.stderr.isEmpty && app.stdout.isEmpty, "\(app.stderr)") }

            @Test func refuses() throws {
                let cases: [(name: String, sentence: String)] = [
                    ("a 39-digit identity", "the identity is the certificate's SHA-1 (40 hexadecimal digits)."),
                    ("a dash for an identity", "the identity is the certificate's SHA-1 (40 hexadecimal digits)."),
                    ("an identity with a second line", "the identity is the certificate's SHA-1 (40 hexadecimal digits)."),
                    ("a missing keychain", "the keychain missing.keychain-db does not exist."),
                    ("a missing image", "dist/signed/none.dmg does not exist."),
                    ("a plist without the key", "could not read CFBundleIdentifier from App/Info.plist.")]
                for (name, sentence) in cases {
                    let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                    var given = ["--image", image, "--identity", hash, "--keychain", keychain]
                    switch name {
                    case "a 39-digit identity": given[3] = String(hash.dropLast())
                    case "a dash for an identity": given[3] = "-"
                    case "an identity with a second line": given[3] = hash + "\nnot a hash"
                    case "a missing keychain": given[5] = "missing.keychain-db"
                    case "a missing image": given[1] = "dist/signed/none.dmg"
                    default: try missingKey.write(to: h.repo.appendingPathComponent("App/Info.plist"), atomically: true, encoding: .utf8)
                    }
                    let out = h.run(given, script: signScript)
                    #expect(out.exitCode == 1 && out.stderr == "sign-disk-image.sh: FAILED: " + sentence + "\n", "\(name): \(out.stderr)")
                    #expect(out.stdout.isEmpty, "\(name): \(out.stdout)")
                    #expect(steps(h).isEmpty, "\(name): \(steps(h))") } }

            /// A lower-case SHA-1 is a SHA-1: it reaches codesign as given.
            @Test func acceptsALowerCaseIdentity() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let lower = hash.lowercased()
                let out = h.run(["--image", image, "--identity", lower, "--keychain", keychain], script: signScript)
                #expect(out.exitCode == 0, "\(out.stderr)")
                #expect(steps(h) == ["codesign --force --timestamp --keychain \(keychain) --sign \(lower) -i io.example.macmosh.dmg \(image)"], "\(steps(h))")
                #expect(out.stdout == "sign-disk-image.sh: signed MacMosh-0.1.0.dmg (Developer ID)\n" && out.stderr.isEmpty, "\(out.stdout)\(out.stderr)") }

            /// An Info.plist plutil cannot read gives no identifier, even where plutil writes its error on stdout (as on the
            /// macos-15 runner): the error text is never taken for the bundle identifier, and nothing is signed.
            @Test func takesNoIdentifierFromAPlistPlutilCannotRead() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                try missingKey.write(to: h.repo.appendingPathComponent("App/Info.plist"), atomically: true, encoding: .utf8)
                let out = h.run(["--image", image, "--identity", hash, "--keychain", keychain], script: signScript, fault: "plutil-errors-on-stdout")
                #expect(out.exitCode == 1 && out.stderr == "sign-disk-image.sh: FAILED: could not read CFBundleIdentifier from App/Info.plist.\n", "\(out.stderr)")
                #expect(out.stdout.isEmpty && steps(h).isEmpty, "\(out.stdout) \(steps(h))") }

            /// A codesign that fails ends in one FAILED line (an identity the stand-in refuses).
            @Test func aFailedCodesignEndsInOneLine() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let out = h.run(["--image", image, "--identity", "0123456789ABCDEF0123456789ABCDEF01234567", "--keychain", keychain], script: signScript)
                #expect(out.exitCode == 1, "\(out.stderr)")
                #expect(out.stderr.split(separator: "\n").last == "sign-disk-image.sh: FAILED: codesign could not sign MacMosh-0.1.0.dmg (exit 97, 1 line(s) of output not shown: they can name the certificate).", "\(out.stderr)")
                #expect(steps(h).count == 1)
                #expect(out.stdout.isEmpty) }

            @Test func refusesAWrongShape() throws {
                let (h, keychain) = try signingHarness(); defer { h.cleanUp() }
                let whole = ["--image", image, "--identity", hash, "--keychain", keychain]
                let shapes: [[String]] = [[], whole + ["--adhoc"], Array(whole.prefix(4)), Array(whole.suffix(4)), ["--image"],
                                          ["--image", "", "--identity", hash, "--keychain", keychain],
                                          ["--image", image, "--identity", "", "--keychain", keychain],
                                          ["--image", image, "--identity", hash, "--keychain", ""], whole + ["extra"]]
                for given in shapes {
                    let out = h.run(given, script: signScript)
                    #expect(out.exitCode == 2 && out.stderr == signUsage, "\(given): \(out.stderr)")
                    #expect(steps(h).isEmpty, "\(given)") } }
        }
    }
}
