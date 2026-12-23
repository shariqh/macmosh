import Foundation
import Testing

/// A source folder for a stand-in image: a file, a file in a folder, and a link.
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

/// The names in the committed layout folder, sorted, without Finder's own `.DS_Store` (make-disk-image.sh copies two
/// named files, so that name can never reach an image).
private func layoutFolderNames(_ folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != ".DS_Store" }.sorted()
}

/// The script's arguments for the stand-in app, version 0.1.0, into dist/out.
private let arguments = ["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out", "dist/out"]

private let committedLayoutNames = ["background.png", "background.tiff", "background@2x.png", "draw-background.swift", "layout-settings.txt", "layout.DS_Store"]

/// The calls of the two disk image tools, `diskutil` and `hdiutil`.
private func imageToolCalls(_ h: ReleaseHarness) -> [String] { h.calls.filter { $0.hasPrefix("diskutil ") || $0.hasPrefix("hdiutil ") } }

private func trash(_ h: ReleaseHarness) throws -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: h.home.appendingPathComponent(".Trash").path)) ?? []
}

/// What the stand-in `diskutil` holds as attached: one line per image, none when nothing is.
private func attachedNow(_ h: ReleaseHarness) -> [String] {
    let text = (try? String(contentsOf: h.root.appendingPathComponent("diskutil-attached"), encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init)
}

/// `du -sk <path>`'s number, the size make-disk-image.sh reads.
private func kibibytes(_ path: URL) throws -> Int {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/du")
    process.arguments = ["-sk", path.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self)
    guard let number = Int(text.prefix { $0.isNumber }) else { throw ReleaseHarnessError.setUp("du -sk said \(text)") }
    return number
}

extension HostScriptTests {
    /// scripts/make-disk-image.sh and the stand-in `diskutil` (issues #246 and #276). No test runs the real `diskutil`: the
    /// harness puts its stand-in first on `PATH`, and the stand-in's image is a header line and a tar archive.
    @Suite struct ReleaseDiskImageTests {
        /// The base every later stand-in test stands on (Ruling 16): a stand-in staple appends bytes to the image, and
        /// `attach` reads only the archive's own length. The options may stand in any order before the image.
        @Test func theStandInImageIgnoresBytesAfterItsArchive() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let source = try makeSource(h)
            let image = "dist/stand-in.dmg"
            try h.makeStandInImage(from: "dist/src", to: image)
            let imageURL = h.repo.appendingPathComponent(image)
            let handle = try FileHandle(forWritingTo: imageURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\nstand-in ticket\n".utf8))
            try handle.close()
            #expect(try String(contentsOf: imageURL, encoding: .isoLatin1).hasPrefix("stand-in disk image "))

            for (name, options) in [("mount-last", ["--readOnly", "--nobrowse", "--mountPoint"]),
                                    ("mount-first", ["--mountPoint"])] {
                let mount = try makeMount(h, name)
                let given = name == "mount-last" ? options + [mount.path, image] : options + [mount.path, "--readOnly", "--nobrowse", image]
                let out = h.standIn("diskutil", ["image", "attach"] + given)
                #expect(out.exitCode == 0, "\(name): \(out.stderr)")
                let files = FileManager.default
                #expect(try files.contentsOfDirectory(atPath: mount.path).sorted() == ["a.txt", "link", "nested"], "\(name)")
                #expect(try String(contentsOf: mount.appendingPathComponent("a.txt"), encoding: .utf8) == "one\n", "\(name)")
                #expect(try String(contentsOf: mount.appendingPathComponent("nested/b.txt"), encoding: .utf8) == "two\n", "\(name)")
                #expect(try files.destinationOfSymbolicLink(atPath: mount.appendingPathComponent("link").path)
                        == files.destinationOfSymbolicLink(atPath: source.appendingPathComponent("link").path), "\(name)")
            }

            let relative = h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", "mount-relative", image])
            #expect(relative.exitCode == 97, "\(relative.stderr)")
            let hidden = h.standIn("diskutil", ["image", "attach", "--readOnly", image])
            #expect(hidden.exitCode == 97, "no mount point: \(hidden.stderr)")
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
            try h.makeStandInImage(from: "dist/src", to: "dist/i.dmg")
            #expect(h.standIn("hdiutil", ["verify", "dist/i.dmg"]).exitCode == 0)
            #expect(h.standIn("hdiutil", ["verify", "dist/i.dmg"], fault: "hdiutil-verify-fails").exitCode == 1)
            // hdiutil stands in for `verify` only: anything else a script still asks of it fails.
            for verb in [["create", "-srcfolder", "dist/src", "dist/k.dmg"], ["attach", "dist/i.dmg"], ["detach", h.root.path + "/x"], ["info"]] {
                #expect(h.standIn("hdiutil", verb).exitCode == 97, "\(verb)") }
            #expect(h.standIn("diskutil", ["image", "create", "from", "--format", "UDZO", "dist/i.dmg", "dist/j.dmg"], fault: "create-fails").exitCode == 1)
            #expect(h.standIn("diskutil", ["image", "create", "blank", "--format", "RAW", "dist/b.dmg"], fault: "blank-fails").exitCode == 1)
            #expect(h.standIn("diskutil", ["frobnicate"]).exitCode == 97)

            func attach(_ name: String, fault: String? = nil, readOnly: Bool = true) throws -> URL {
                let mount = try makeMount(h, name)
                let out = h.standIn("diskutil", ["image", "attach"] + (readOnly ? ["--readOnly"] : []) + ["--mountPoint", mount.path, "dist/i.dmg"], fault: fault)
                #expect(out.exitCode == (fault == "attach-fails" ? 1 : 0), "\(name): \(out.stderr)")
                return mount
            }
            let plain = try attach("plain")
            #expect(Set(try files.contentsOfDirectory(atPath: plain.path)) == [".DS_Store", "MacMosh.app"])
            let extra = try attach("extra", fault: "image-extra-entry")
            #expect(Set(try files.contentsOfDirectory(atPath: extra.path)) == [".DS_Store", "MacMosh.app", "stand-in-extra"])
            // A writable attach is the making of an image, not a check of one: the faults do not show there.
            let writable = try attach("writable", fault: "image-extra-entry", readOnly: false)
            #expect(Set(try files.contentsOfDirectory(atPath: writable.path)) == [".DS_Store", "MacMosh.app"])
            let layout = try attach("layout", fault: "image-other-layout")
            #expect(try String(contentsOf: layout.appendingPathComponent(".DS_Store"), encoding: .utf8) == "stand-in other layout\n")
            let other = try attach("app", fault: "image-other-app")
            let program = try Data(contentsOf: other.appendingPathComponent("MacMosh.app/Contents/MacOS/MacMosh"))
            #expect(program != Data("stand-in app\n".utf8) && program.count == 13)
            let link = try attach("link", fault: "image-other-link")
            #expect(try files.destinationOfSymbolicLink(atPath: link.appendingPathComponent("MacMosh.app/Contents/Resources/current").path) != "one")
            #expect(try files.destinationOfSymbolicLink(atPath: plain.appendingPathComponent("MacMosh.app/Contents/Resources/current").path) == "one")
            _ = try attach("fails", fault: "attach-fails")
            let twice = h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", plain.path, "dist/i.dmg"])
            #expect(twice.exitCode == 1, "a second image at the same mount point: \(twice.stderr)")

            let trashedBefore = try trash(h).count
            let stuck = h.standIn("diskutil", ["eject", plain.path], fault: "eject-fails")
            #expect(stuck.exitCode != 0)
            #expect(try !files.contentsOfDirectory(atPath: plain.path).isEmpty)
            let ejected = h.standIn("diskutil", ["eject", plain.path])
            #expect(ejected.exitCode == 0, "\(ejected.stderr)")
            #expect(ejected.stdout == "Disk \(plain.path) ejected\n", "\(ejected.stdout)")
            #expect(try files.contentsOfDirectory(atPath: plain.path).isEmpty)
            #expect(try trash(h).count == trashedBefore + 1)
            #expect(!attachedNow(h).contains { $0.hasPrefix(plain.path + "|") }, "\(attachedNow(h))")
            #expect(h.standIn("diskutil", ["eject", "force", extra.path]).exitCode == 0)
            let again = h.standIn("diskutil", ["eject", plain.path])
            #expect(again.exitCode == 1, "nothing is attached there any more: \(again.stderr)")
        }

        /// A wrong or empty variable in a script under test must never reach a real folder: `attach` and `eject` act only
        /// inside the harness folder.
        @Test func theStandInTouchesNothingOutsideTheHarness() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let files = FileManager.default
            let outside = files.temporaryDirectory.appendingPathComponent("macmosh-outside-test-" + UUID().uuidString)
            try files.createDirectory(at: outside, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: outside) }
            try "known\n".write(to: outside.appendingPathComponent("keep.txt"), atomically: true, encoding: .utf8)
            _ = try makeSource(h)
            try h.makeStandInImage(from: "dist/src", to: "dist/i.dmg")
            let trashed = try trash(h)

            func untouched(_ what: Comment) throws {
                #expect(try files.contentsOfDirectory(atPath: outside.path) == ["keep.txt"], what)
                #expect(try String(contentsOf: outside.appendingPathComponent("keep.txt"), encoding: .utf8) == "known\n", what)
            }
            let attach = h.standIn("diskutil", ["image", "attach", "--mountPoint", outside.path, "dist/i.dmg"])
            #expect(attach.exitCode == 97, "\(attach.stderr)")
            try untouched("attach")
            let eject = h.standIn("diskutil", ["eject", outside.path])
            #expect(eject.exitCode == 97, "\(eject.stderr)")
            try untouched("eject")
            let forced = h.standIn("diskutil", ["eject", "force", outside.path])
            #expect(forced.exitCode == 97, "\(forced.stderr)")
            try untouched("eject force")
            let inside = try makeMount(h, "inside")
            let dotted = h.standIn("diskutil", ["eject", inside.path + "/../../" + outside.lastPathComponent])
            #expect(dotted.exitCode == 97, "\(dotted.stderr)")
            try untouched("eject with ..")
            let relative = h.standIn("diskutil", ["eject", "dist"])
            #expect(relative.exitCode == 97, "\(relative.stderr)")
            #expect(files.fileExists(atPath: h.repo.appendingPathComponent("dist/src/a.txt").path))
            let empty = h.standIn("diskutil", ["eject", ""])
            #expect(empty.exitCode == 97, "\(empty.stderr)")
            #expect(try trash(h) == trashed)
            #expect(relative.stderr.contains("outside the harness"), "\(relative.stderr)")
        }

        /// The four verbs make-disk-image.sh uses, on the stand-in alone: a blank image holds nothing; what is copied
        /// into it while it is attached writable is in it once it is ejected; it is not converted while it is attached; and
        /// `create from` writes over an existing file, as the real tool did on macOS 27.3 (a trial, 18 December 2026: the
        /// manual does not say), which is why make-disk-image.sh refuses a folder that already holds an image.
        @Test func theStandInKeepsWhatAWritableImageWasGiven() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let files = FileManager.default
            let blank = h.root.appendingPathComponent("blank.dmg").path
            #expect(h.standIn("diskutil", ["image", "create", "blank", "--size", "1MiB", blank]).exitCode == 97, "no --format RAW")
            // macOS 15 has no file-system option (run 50721907950), so the stand-in refuses one in either spelling.
            for option in ["-fs", "--fs"] {
                let refused = h.standIn("diskutil", ["image", "create", "blank", "--format", "RAW", "--size", "1MiB", option, "APFS", blank])
                #expect(refused.exitCode == 97 && refused.stderr.contains("no file-system option: \(option)"), "\(option): \(refused.stderr)")
                #expect(!files.fileExists(atPath: blank), "\(option)") }
            let made = h.standIn("diskutil", ["image", "create", "blank", "--format", "RAW", "--size", "1MiB", "--volumeName", "MacMosh", blank])
            #expect(made.exitCode == 0, "\(made.stderr)")
            let fill = try makeMount(h, "fill")
            #expect(h.standIn("diskutil", ["image", "attach", "--nobrowse", "--mountPoint", fill.path, blank]).exitCode == 0)
            #expect(try files.contentsOfDirectory(atPath: fill.path).isEmpty)
            try "kept\n".write(to: fill.appendingPathComponent("kept.txt"), atomically: true, encoding: .utf8)
            let early = h.standIn("diskutil", ["image", "create", "from", "--format", "UDZO", blank, "dist/early.dmg"])
            #expect(early.exitCode == 1, "converted while attached: \(early.stderr)")
            #expect(!files.fileExists(atPath: h.repo.appendingPathComponent("dist/early.dmg").path))
            #expect(h.standIn("diskutil", ["eject", fill.path]).exitCode == 0)
            try files.createDirectory(at: h.repo.appendingPathComponent("dist"), withIntermediateDirectories: true)
            try "older\n".write(to: h.repo.appendingPathComponent("dist/i.dmg"), atomically: true, encoding: .utf8)
            let converted = h.standIn("diskutil", ["image", "create", "from", "--format", "UDZO", blank, "dist/i.dmg"])
            #expect(converted.exitCode == 0, "\(converted.stderr)")
            let mount = try makeMount(h, "mount")
            #expect(h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", mount.path, "dist/i.dmg"]).exitCode == 0)
            #expect(try files.contentsOfDirectory(atPath: mount.path) == ["kept.txt"])
            #expect(try String(contentsOf: mount.appendingPathComponent("kept.txt"), encoding: .utf8) == "kept\n")
            let notAnImage = h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", fill.path, "dist/early.txt"])
            #expect(notAnImage.exitCode == 1 && notAnImage.stderr == "Error: The disk image is corrupted\n", "\(notAnImage.stderr)") }

        /// The stand-in's events service (the fault `fseventsd-logs`, issue #276): a writable attach made without
        /// .fseventsd/no_log gets the folder back at its eject even when it was moved out, so one attach that writes no_log
        /// and moves the folder out is not enough; an attach made with no_log already there writes nothing.
        @Test func theStandInEventsServiceLogsUnlessNoLogWasThereAtTheAttach() throws {
            let h = try ReleaseHarness(scripts: [], standInBuild: false, diskImageLayout: true); defer { h.cleanUp() }
            let files = FileManager.default
            let blank = h.root.appendingPathComponent("blank.dmg").path
            let fault = "fseventsd-logs"
            #expect(h.standIn("diskutil", ["image", "create", "blank", "--format", "RAW", "--size", "1MiB", blank]).exitCode == 0)
            let fill = try makeMount(h, "fill")
            let away = h.root.appendingPathComponent("away")
            func topLevel() throws -> [String] {
                let mount = try makeMount(h, "look")
                #expect(h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", mount.path, blank]).exitCode == 0)
                let names = try files.contentsOfDirectory(atPath: mount.path).sorted()
                #expect(h.standIn("diskutil", ["eject", mount.path]).exitCode == 0)
                return names }

            #expect(h.standIn("diskutil", ["image", "attach", "--nobrowse", "--mountPoint", fill.path, blank], fault: fault).exitCode == 0)
            #expect(files.fileExists(atPath: fill.appendingPathComponent(".fseventsd").path), "the service makes its folder at the attach")
            try "kept\n".write(to: fill.appendingPathComponent("kept.txt"), atomically: true, encoding: .utf8)
            try files.createDirectory(at: away, withIntermediateDirectories: true)
            try files.moveItem(at: fill.appendingPathComponent(".fseventsd"), to: away.appendingPathComponent("first"))
            #expect(h.standIn("diskutil", ["eject", fill.path], fault: fault).exitCode == 0)
            #expect(try topLevel() == [".fseventsd", "kept.txt"], "written again at the eject")

            #expect(h.standIn("diskutil", ["image", "attach", "--nobrowse", "--mountPoint", fill.path, blank], fault: fault).exitCode == 0)
            try Data().write(to: fill.appendingPathComponent(".fseventsd/no_log"))
            #expect(h.standIn("diskutil", ["eject", fill.path], fault: fault).exitCode == 0)
            #expect(h.standIn("diskutil", ["image", "attach", "--nobrowse", "--mountPoint", fill.path, blank], fault: fault).exitCode == 0)
            #expect(try files.contentsOfDirectory(atPath: fill.appendingPathComponent(".fseventsd").path).contains("no_log"))
            try files.moveItem(at: fill.appendingPathComponent(".fseventsd"), to: away.appendingPathComponent("second"))
            #expect(h.standIn("diskutil", ["eject", fill.path], fault: fault).exitCode == 0)
            #expect(try topLevel() == ["kept.txt"], "no_log was there at the attach") }

        @Test func everyDiskImageToolHasAStandIn() {
            let names = ReleaseHarness.stubs.map(\.0)
            for tool in ["diskutil", "hdiutil", "codesign", "xcrun", "spctl", "ditto", "plutil"] { #expect(names.contains(tool), "\(tool)") } }

        /// The image is made in four steps (issue #276): a blank APFS image named MacMosh, sized from the app, with no
        /// file-system option (macOS 15 has none); attached writable and hidden in a scratch folder, its volume checked
        /// with `diskutil info`, .fseventsd/no_log written, and ejected; attached again, the app, the link and the layout's two files copied in, the
        /// .fseventsd folder moved out, and ejected; and converted to UDZO under its release name. Nothing stays attached,
        /// and the scratch folder goes to the Trash. The image holds no .fseventsd, also when the stand-in's events service
        /// logs on every writable attach made without no_log.
        @Test(arguments: [nil, "fseventsd-logs"])
        func makesTheImageFromTheSignedApp(_ fault: String?) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: script, fault: fault)
            #expect(out.exitCode == 0, "\(out.stderr)")
            #expect(lastLine(out.stdout) == "make-disk-image.sh: made MacMosh-0.1.0.dmg")
            let calls = imageToolCalls(h)
            try #require(calls.count == 7, "\(calls)")
            let scratchPrefix = "\(h.runnerTemp.path)/macmosh-disk-image."
            let kib = try kibibytes(h.repo.appendingPathComponent("dist/app/MacMosh.app"))
            let size = (kib + kib / 4 + 32768) * 1024
            let blankPrefix = "diskutil image create blank --format RAW --size \(size) --volumeName MacMosh \(scratchPrefix)"
            #expect(calls[0].hasPrefix(blankPrefix) && calls[0].hasSuffix("/blank.dmg"), "\(calls)")
            let scratch = String(calls[0].dropFirst("diskutil image create blank --format RAW --size \(size) --volumeName MacMosh ".count).dropLast("/blank.dmg".count))
            for index in [1, 4] {
                #expect(calls[index] == "diskutil image attach --nobrowse --mountPoint \(scratch)/volume \(scratch)/blank.dmg", "\(calls)") }
            #expect(calls[2] == "diskutil info \(scratch)/volume", "\(calls)")
            for index in [3, 5] { #expect(calls[index] == "diskutil eject \(scratch)/volume", "\(calls)") }
            #expect(!out.stdout.contains("STAND-IN-VOLUME-UUID") && !out.stderr.contains("STAND-IN-VOLUME-UUID"))
            #expect(calls[6] == "diskutil image create from --format UDZO \(scratch)/blank.dmg dist/out/MacMosh-0.1.0.dmg", "\(calls)")
            #expect(attachedNow(h).isEmpty, "\(attachedNow(h))")

            let mount = try makeMount(h, "mount")
            let attached = h.standIn("diskutil", ["image", "attach", "--readOnly", "--mountPoint", mount.path, "dist/out/MacMosh-0.1.0.dmg"])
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
            #expect(imageToolCalls(h).isEmpty) }

        /// An existing image is refused whatever the case of its ending: on a disk that ignores case, `diskutil image create
        /// from` would write over the same name, and the partial-image branch would then move a file this run did not write.
        @Test func refusesAFolderThatAlreadyHoldsADiskImageInAnyCase() throws {
            let h = try harness(); defer { h.cleanUp() }
            try FileManager.default.createDirectory(at: h.repo.appendingPathComponent("dist/out"), withIntermediateDirectories: true)
            try "other\n".write(to: h.repo.appendingPathComponent("dist/out/Other.DMG"), atomically: true, encoding: .utf8)
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/out already holds a disk image (Other.DMG).\n", "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        /// Each step can fail: the blank, either attach, the check of the volume, the second eject, and the conversion. Each
        /// failure leaves no image under the release name, nothing attached, and the scratch folder in the Trash; the exit
        /// trap force-ejects only an image that is still mounted. A partial image from the last step goes to the Trash too.
        /// Of `diskutil info` only the file system and the volume name are ever printed.
        @Test(arguments: [
            ("blank-fails", "diskutil could not make a blank disk image for MacMosh-0.1.0.dmg; its output is above."),
            ("attach-fails", "diskutil could not attach the blank disk image for MacMosh-0.1.0.dmg; its output is above."),
            ("attach-fails-2", "diskutil could not attach the blank disk image for MacMosh-0.1.0.dmg; its output is above."),
            ("info-fails", "diskutil could not read the volume of the blank disk image for MacMosh-0.1.0.dmg."),
            ("volume-not-apfs", "the blank disk image for MacMosh-0.1.0.dmg is not an APFS volume named MacMosh (File System Personality: ExFAT; Volume Name: MacMosh)."),
            ("volume-other-name", "the blank disk image for MacMosh-0.1.0.dmg is not an APFS volume named MacMosh (File System Personality: APFS; Volume Name: untitled)."),
            ("eject-fails-2", "diskutil could not eject the blank disk image for MacMosh-0.1.0.dmg; its output is above."),
            ("create-fails", "diskutil could not make MacMosh-0.1.0.dmg; its output is above.")])
        func leavesNoImageWhenDiskutilFails(_ fault: String, _ sentence: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: script, fault: fault)
            #expect(out.exitCode == 1)
            #expect(lastLine(out.stderr) == "make-disk-image.sh: FAILED: " + sentence, "\(out.stderr)")
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: " + sentence + "\n"))
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            #expect(attachedNow(h).isEmpty, "\(attachedNow(h))")
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }.isEmpty)
            let moved = try trash(h)
            #expect(moved.contains { $0.hasPrefix("macmosh-disk-image.") }, "\(moved)")
            #expect(moved.contains("MacMosh-0.1.0.dmg") == (fault == "create-fails"), "\(moved)")
            #expect(!imageToolCalls(h).contains { $0.hasPrefix("diskutil image create from ") } == (fault != "create-fails"), "\(imageToolCalls(h))")
            let forced = ["info-fails", "volume-not-apfs", "volume-other-name", "eject-fails-2"].contains(fault)
            #expect(imageToolCalls(h).contains { $0.hasPrefix("diskutil eject force ") } == forced, "\(imageToolCalls(h))")
            let attaches = ["blank-fails": 0, "attach-fails": 1, "info-fails": 1, "volume-not-apfs": 1, "volume-other-name": 1][fault] ?? 2
            #expect(imageToolCalls(h).filter { $0.hasPrefix("diskutil image attach ") }.count == attaches, "\(imageToolCalls(h))")
            #expect(!out.stdout.contains("STAND-IN-VOLUME-UUID") && !out.stderr.contains("STAND-IN-VOLUME-UUID")) }

        /// An image that will not eject is never converted, and its scratch folder stays where it is, with a line that says
        /// where the image is still attached.
        @Test func leavesTheScratchFolderWhenTheBlankImageWillNotEject() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(arguments, script: script, fault: "eject-fails")
            #expect(out.exitCode == 1)
            let calls = imageToolCalls(h)
            let scratches = try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }
            try #require(scratches.count == 1, "\(scratches)")
            let scratch = "\(h.runnerTemp.path)/\(scratches[0])"
            let lines = out.stderr.split(separator: "\n").map(String.init)
            #expect(lines.contains("make-disk-image.sh: FAILED: diskutil could not eject the blank disk image for MacMosh-0.1.0.dmg; its output is above."), "\(out.stderr)")
            #expect(lastLine(out.stderr) == "make-disk-image.sh: the blank disk image is still attached at \(scratch)/volume; \(scratch) stays.", "\(out.stderr)")
            #expect(Array(calls.suffix(2)) == ["diskutil eject \(scratch)/volume", "diskutil eject force \(scratch)/volume"], "\(calls)")
            #expect(!calls.contains { $0.hasPrefix("diskutil image create from ") }, "\(calls)")
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            #expect(!(try trash(h)).contains { $0.hasPrefix("macmosh-disk-image.") }) }

        @Test(arguments: ["layout.DS_Store", "background.tiff"])
        func refusesMissingLayoutFiles(_ file: String) throws {
            let h = try harness(); defer { h.cleanUp() }
            try FileManager.default.moveItem(at: h.repo.appendingPathComponent("scripts/disk-image/\(file)"),
                                             to: h.repo.appendingPathComponent("dist/away"))
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: scripts/disk-image/\(file) is missing.\n", "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        /// Design 4.2: every failure prints `FAILED: <what>`; a tool's own exit status is not always 1. A copy that fails
        /// inside the attached blank image ejects it (forced, from the exit trap) and converts nothing.
        @Test func saysSoWhenTheContentsCannotBePrepared() throws {
            let h = try harness(); defer { h.cleanUp() }
            let picture = h.repo.appendingPathComponent("scripts/disk-image/background.tiff")
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: picture.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: picture.path) }
            let out = h.run(arguments, script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: could not prepare the contents of MacMosh-0.1.0.dmg; the failing command's output is above.\n"), "\(out.stderr)")
            let calls = imageToolCalls(h)
            // The blank, the attach that writes no_log, its check and its eject, the attach that fills, and the forced eject.
            #expect(calls.count == 6 && calls[5].hasPrefix("diskutil eject force "), "\(calls)")
            #expect(attachedNow(h).isEmpty, "\(attachedNow(h))")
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
            #expect(!imageToolCalls(h).contains { $0.hasPrefix("diskutil image create from ") }, "\(imageToolCalls(h))")
            #expect(attachedNow(h).isEmpty, "\(attachedNow(h))")
            #expect(!FileManager.default.fileExists(atPath: h.repo.appendingPathComponent("dist/out/MacMosh-0.1.0.dmg").path))
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.runnerTemp.path).filter { $0.hasPrefix("macmosh-disk-image.") }.isEmpty)
            #expect(try trash(h).contains { $0.hasPrefix("macmosh-disk-image.") }) }

        @Test func saysSoWhenTheOutFolderCannotBeMade() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "a file\n".write(to: h.repo.appendingPathComponent("dist/blocker"), atomically: true, encoding: .utf8)
            let out = h.run(["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out", "dist/blocker/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr.hasSuffix("make-disk-image.sh: FAILED: could not make the folder dist/blocker/out.\n"), "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        @Test func refusesAMissingApp() throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(["--app", "dist/none/MacMosh.app", "--version", "0.1.0", "--out", "dist/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/none/MacMosh.app does not exist.\n", "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        /// A path that exists and is not a folder is not "missing".
        @Test func refusesAnAppThatIsAFile() throws {
            let h = try harness(); defer { h.cleanUp() }
            try "not an app\n".write(to: h.repo.appendingPathComponent("dist/afile"), atomically: true, encoding: .utf8)
            let out = h.run(["--app", "dist/afile", "--version", "0.1.0", "--out", "dist/out"], script: script)
            #expect(out.exitCode == 1)
            #expect(out.stderr == "make-disk-image.sh: FAILED: dist/afile is not a folder.\n", "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        @Test(arguments: [[], ["--app", "dist/app/MacMosh.app", "--version", "0.1.0"], arguments + ["--adhoc"],
                          ["--app", "dist/app/MacMosh.app", "--version", "", "--out", "dist/out"], ["--app", "dist/app/MacMosh.app", "--version", "0.1.0", "--out"]])
        func refusesAWrongShape(_ given: [String]) throws {
            let h = try harness(); defer { h.cleanUp() }
            let out = h.run(given, script: script)
            #expect(out.exitCode == 2, "\(given)")
            #expect(out.stderr.hasPrefix(usage), "\(out.stderr)")
            #expect(imageToolCalls(h).isEmpty) }

        /// The layout job's settings (Ruling 3): exactly the design's six keys, as `key=value` lines the script reads
        /// with `sed`. No test runs the layout job: only a runner does (Gate G1).
        @Test func theLayoutSettingsAreTheDesigns() throws {
            let url = HostHarness.repoRoot().appendingPathComponent("scripts/disk-image/layout-settings.txt")
            let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            var values: [String: String] = [:]
            for line in lines {
                let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                #expect(parts.count == 2 && values[parts[0]] == nil, "\(line)")
                if parts.count == 2 { values[parts[0]] = parts[1] } }
            #expect(Set(values.keys) == ["icon_size", "content_width", "content_height", "window_origin", "app_position", "applications_position"], "\(values)")
            #expect(lines.count == 6, "\(lines)")
            #expect(values["icon_size"] == "128" && values["content_width"] == "640" && values["content_height"] == "400", "\(values)")
            func point(_ key: String) -> (Int, Int)? {
                let numbers = (values[key] ?? "").split(separator: ",", omittingEmptySubsequences: false).map { Int($0) }
                guard numbers.count == 2, let x = numbers[0], let y = numbers[1] else { return nil }
                return (x, y) }
            let origin = point("window_origin"), app = point("app_position"), applications = point("applications_position")
            #expect(origin != nil && app != nil && applications != nil, "\(values)")
            if let app, let applications {
                #expect(app.1 == applications.1, "the two icons stand at the same height: \(values)")
                #expect(app.0 < applications.0, "MacMosh stands left of Applications: \(values)") } }

        /// The committed layout every release copies (design 4.1.5, 4.1.6): the layout job's saved files beside its script
        /// and settings, exactly these six names, each a non-empty regular file.
        @Test func theCommittedLayoutIsComplete() throws {
            let folder = HostHarness.repoRoot().appendingPathComponent("scripts/disk-image")
            let names = try layoutFolderNames(folder)
            #expect(names == committedLayoutNames, "\(names)")
            for name in names {
                let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)
                #expect(attributes[.type] as? FileAttributeType == .typeRegular, "\(name) is not a regular file")
                #expect(((attributes[.size] as? NSNumber)?.intValue ?? 0) > 0, "\(name) is empty") } }

        /// The listing rule of the test above, on a temporary copy of the folder: Finder's own `.DS_Store` does not count
        /// (it is ignored by .gitignore), and any other extra name still does.
        @Test(arguments: [(".DS_Store", true), (".DS_Store2", false), ("notes.txt", false)])
        func theLayoutListingLeavesOutOnlyFindersOwnFile(extra: String, passes: Bool) throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("macmosh-layout-copy-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.copyItem(at: HostHarness.repoRoot().appendingPathComponent("scripts/disk-image"), to: folder)
            try "x\n".write(to: folder.appendingPathComponent(extra), atomically: true, encoding: .utf8)
            let names = try layoutFolderNames(folder)
            #expect((names == committedLayoutNames) == passes, "\(extra): \(names)") }

        /// The layout job's script keeps the design's limits (Q1: our own script, no third-party tool, no secret, no
        /// variable of the repository) and reads the settings file as text, never as a script.
        @Test func theLayoutAndPictureScriptsKeepTheirLimits() throws {
            let root = HostHarness.repoRoot()
            let url = root.appendingPathComponent("scripts/ci/disk-image-layout.sh")
            let script = try String(contentsOf: url, encoding: .utf8)
            #expect(FileManager.default.isExecutableFile(atPath: url.path))
            // A blank writable APFS image named MacMosh (issue #276), filled while hidden, then attached for Finder.
            // No file-system option: macOS 15 has none (run 50721907950).
            #expect(script.contains("diskutil image create blank --format RAW --size 64MiB --volumeName MacMosh \"$image\""))
            #expect(!script.contains(" -fs ") && !script.contains(" --fs "))
            // "pipefail" is the shell's own option, not the Python installer; leave it out before looking for the tool.
            let withoutPipefail = script.replacingOccurrences(of: "pipefail", with: "")
            for banned in ["secrets.", "vars.", "curl", "pip", "brew", "npm", "dmgbuild", "defaults write", "/usr/bin/", "set -x"] {
                #expect(!withoutPipefail.contains(banned), "\(banned)") }
            #expect(script.hasPrefix("#!/bin/bash\n"))
            let firstCode = script.split(separator: "\n").dropFirst().first { !$0.hasPrefix("#") }
            #expect(firstCode == "set -euo pipefail")
            #expect(script.range(of: #"(^|[\s;|&(])rm\s"#, options: .regularExpression) == nil)
            for line in script.split(separator: "\n").map(String.init) {
                #expect(line.range(of: #"(^|\s)(\.|source)\s+\S*layout-settings"#, options: .regularExpression) == nil, "\(line)") }
            #expect(script.contains("layout-settings.txt") && script.contains("sed -n"))
            // What the script does, pinned on its code lines (comments do not count): the tools and forms a run relies on.
            let code = script.split(separator: "\n").map(String.init).filter {
                let line = $0.trimmingCharacters(in: .whitespaces)
                return !line.isEmpty && !line.hasPrefix("#") }
            #expect(!code.contains { $0.contains("hdiutil") }, "the layout uses diskutil only (issue #276)")
            for pinned in ["tiffutil -cathidpicheck", "--readOnly --nobrowse --mountPoint", "diskutil image attach --nobrowse --mountPoint",
                           #"ditto "$staging" "$mount""#, "diskutil eject", "mktemp -d", "trap ", #"exists disk "MacMosh""#,
                           "set arrangement to not arranged", #"set position of item "MacMosh.app" to"#,
                           #"set position of item "Applications" to"#] {
                #expect(code.contains { $0.contains(pinned) }, "\(pinned)") }
            #expect(!script.contains(" of theWindow"))
            // tiffutil prints one line when it succeeds (GitHub's run of 7 December 2026): that line passes, built from the path the
            // call writes to and compared for equality; anything else fails. Not "any output fails".
            #expect(code.contains(#"expected_line="2 images written to $out/background.tiff.""#))
            #expect(code.contains(#"if [ "$tiffed" != "$expected_line" ]; then"#))
            #expect(!code.contains { $0.contains(#"[ -n "$tiffed" ]"#) }, "a rule that fails on any output")
            // The script sources nothing at all: no `.` and no `source` stands as a command, at the start of a line or
            // after `;`, `&&`, `||`, `then`, `do`, `else`, `{` or `(`.
            for line in code {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                #expect(trimmed.range(of: #"(^|;|&&|\|\||\bthen\b|\bdo\b|\belse\b|\{|\()\s*(\.|source)(\s|$)"#, options: .regularExpression) == nil,
                        "the script sources a file: \(line)") }
            let drawing = try String(contentsOf: root.appendingPathComponent("scripts/disk-image/draw-background.swift"), encoding: .utf8)
            for banned in ["URLSession", "Process("] { #expect(!drawing.contains(banned), "\(banned)") }
            let check = try String(contentsOf: root.appendingPathComponent("scripts/check.sh"), encoding: .utf8)
            #expect(check.contains("\nswiftc -typecheck scripts/disk-image/draw-background.swift\n"))
            #expect(check.contains("\nshellcheck scripts/ci/disk-image-layout.sh\n"))

            // The picture script (Task 5) keeps the same limits. It carries on after a failed part and says so at the end,
            // so its first code line is `set -uo pipefail`, as scripts/ci/icon-pictures.sh has it, not `set -e`.
            let picturesURL = root.appendingPathComponent("scripts/ci/disk-image-pictures.sh")
            let pictures = try String(contentsOf: picturesURL, encoding: .utf8)
            #expect(FileManager.default.isExecutableFile(atPath: picturesURL.path))
            let picturesWithoutPipefail = pictures.replacingOccurrences(of: "pipefail", with: "")
            for banned in ["secrets.", "vars.", "curl", "pip", "brew", "npm", "dmgbuild", "defaults write", "/usr/bin/", "set -x"] {
                #expect(!picturesWithoutPipefail.contains(banned), "pictures: \(banned)") }
            #expect(pictures.hasPrefix("#!/bin/bash\n"))
            let picturesCode = pictures.split(separator: "\n").map(String.init).filter {
                let line = $0.trimmingCharacters(in: .whitespaces)
                return !line.isEmpty && !line.hasPrefix("#") }
            #expect(picturesCode.first == "set -uo pipefail")
            #expect(pictures.range(of: #"(^|[\s;|&(])rm\s"#, options: .regularExpression) == nil)
            for line in picturesCode {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                #expect(trimmed.range(of: #"(^|;|&&|\|\||\bthen\b|\bdo\b|\belse\b|\{|\()\s*(\.|source)(\s|$)"#, options: .regularExpression) == nil,
                        "the picture script sources a file: \(line)") }
            // No code line prints a whole `codesign --display` output (pre-flight ruling P-5): each goes to a file, no other
            // line prints a file, and the helper that describes a missing line reads its file only to count and to answer.
            #expect(ReleaseWorkflows.wholeDisplayOutputs(picturesCode) == [])
            #expect(ReleaseWorkflows.displayFileProblems(picturesCode) == [])
            // The code lines of a function: after its first line up to the first line that is a lone `}`.
            func body(_ name: String) -> [String] {
                guard let first = picturesCode.firstIndex(of: "\(name)() {"),
                      let last = picturesCode[first...].firstIndex(of: "}") else { return [] }
                return Array(picturesCode[(first + 1)..<last]) }
            // `ordered` names the first of the prefixes that does not follow the one before it, in the lines.
            func ordered(_ lines: [String], _ prefixes: [String]) -> String? {
                var position = 0
                for prefix in prefixes {
                    guard let found = lines[position...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix) }) else { return prefix }
                    position = found + 1 }
                return nil }
            let describing = body("describe_display")
            #expect(!describing.isEmpty && ReleaseWorkflows.describeDisplayProblems(describing) == [])
            // The parts, as the script calls them, in order: removing or moving one changes the list. The guard comes last,
            // before the summary of failed parts.
            let calls = picturesCode.filter { $0.hasPrefix("part_") && !$0.contains("(") }
            #expect(calls == ["part_prepare", "part_make", "part_listing", "part_built", "part_signatures", "part_verify",
                              "part_pictures", "part_guard"], "\(calls)")
            #expect(ordered(picturesCode, ["part_guard", #"if [ "$failed_count" -eq 0 ]; then"#]) == nil)
            #expect(picturesCode.last == #"[ "$failed_count" -eq 0 ]"#)
            // Finder is brought to the front after the window opens, in show_window, and each picture follows show_window.
            #expect(ordered(body("show_window"), ["if ! finder_disk open; then", #"bring_to_front "$1""#]) == nil)
            // The pictures part: the free-name check before the visible attach, the picture in light, the switch to dark and
            // its read-back, the failed part when it stayed light, the close and the reopen before the dark picture.
            #expect(picturesCode.contains(#"volume="/Volumes/MacMosh""#))
            #expect(ordered(body("part_pictures"), [
                #"if [ -e "$volume" ]; then"#, #"if ! text=$(lim 120 diskutil image attach --readOnly "$image""#,
                #"show_window "the light picture" && take_picture "$light_picture" "the light picture""#,
                "lim 30 osascript -e 'tell application \"System Events\" to tell appearance preferences to set dark mode to true'",
                #"style=$(lim 10 defaults read -g AppleInterfaceStyle"#, #"if [ "$style" = Dark ]; then"#,
                "finder_disk close", #"show_window "the dark picture" && take_picture "$dark_picture" "the dark picture""#,
                "else", #"part_failed "the dark picture: The runner did not switch to dark; no dark pictures were taken.""#]) == nil)
            // The listing part, while the image is mounted, also records which files of the app are owner-executable, on the
            // image and in the app it was made from, in a file of its own (inside MacMosh.app's paths only), and says in
            // one step line whether the two lists are the same. A record: nothing in it calls `fail` or marks the part failed.
            #expect(picturesCode.contains(#"app_executables="$out/disk-image-$os-app-executables.txt""#))
            let listingBody = body("part_listing")
            let recordingAt = listingBody.firstIndex { $0.contains(#"step "listing the owner-executable files"#) }
            let detachAt = listingBody.firstIndex { $0.contains("detach_hidden") }
            #expect(recordingAt != nil && detachAt != nil && (recordingAt ?? 0) < (detachAt ?? 0), "\(listingBody)")
            let recording = recordingAt != nil && detachAt != nil && recordingAt! < detachAt! ? Array(listingBody[recordingAt!..<detachAt!]) : []
            #expect(recording.filter { $0.contains("lim 60 find . -type f -perm -u+x | LC_ALL=C sort") }.count == 2, "\(recording)")
            #expect(recording.contains { $0.contains(#"cd "$mount/MacMosh.app""#) } && recording.contains { $0.contains(#"cd "$app" "#) }, "\(recording)")
            #expect(recording.contains { $0.contains(#"> "$app_executables""#) }, "\(recording)")
            #expect(recording.contains { $0.contains("are the same") } && recording.contains { $0.contains("differ") }, "\(recording)")
            #expect(!recording.contains { $0.contains("fail") }, "a record, never a failed part: \(recording)")
            // image-built's check, and diskutil list after it, whether or not there was an image.
            #expect(ordered(body("part_built"), ["if need_image", "if ! lim 300 scripts/release-checks.sh image-built", "fi", "step \"what is attached now", "if ! lim 60 diskutil list"]) == nil)
            #expect(!picturesCode.contains { $0.contains("hdiutil") }, "the pictures use diskutil only (issue #276)")
            #expect(picturesCode.contains { $0.contains("codesign --display") }, "the script reads the two signature lines")
            for pinned in ["trap ", "mktemp -d", "diskutil list", "screencapture -x", "codesign --verify --strict", "release-checks.sh image-built",
                           #"exists disk "MacMosh""#, "make-disk-image.sh --app", "diskutil image attach --readOnly --nobrowse --mountPoint",
                           #"diskutil eject ${2:+"$2"} "$1""#] {
                #expect(picturesCode.contains { $0.contains(pinned) }, "pictures: \(pinned)") }
            // No disk image in the folder that is uploaded (the repository is public): the image is made in the scratch area,
            // the image's folder of the brief is gone, and the last part looks for a *.dmg under PICTURES_OUT.
            for gone in [#"PICTURES_OUT/image""#, "PICTURES_OUT/image ", #"$out/image""#, "$out/image "] {
                #expect(!picturesCode.contains { $0.contains(gone) }, "pictures: \(gone)") }
            #expect(picturesCode.contains { $0.contains(#"--out "$work/image""#) })
            #expect(picturesCode.contains { $0.contains(#"find "$out" -iname '*.dmg'"#) })
            #expect(picturesCode.contains { $0.contains("a disk image was in the folder that is uploaded; it was moved out.") })
            // Finder is brought to the front before a picture (Finder.sdef: activate), and a picture waits 15 seconds.
            #expect(picturesCode.contains { $0.contains(#"lim 30 osascript -e 'tell application "Finder" to activate'"#) })
            #expect(picturesCode.contains { $0 == "    sleep 15" })
            #expect(!picturesCode.contains { $0 == "    sleep 8" })
            #expect(check.contains("\nshellcheck scripts/ci/disk-image-pictures.sh\n")) }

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
                #expect(said.exitCode == 0 && said.stderr.contains("Using identity \"\(ReleaseHarness.sampleCertificateName)\""), "\(said.stderr)")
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
