import Compression
import Darwin
import Foundation
import Testing
@testable import MacMoshKit

/// Design #261, step 2 and "How it is tested", Fetching: the pinned archive and licence file are downloaded the
/// updater's way, held in memory, and refused unless their size and SHA-256 match the pin. The network is always a
/// stand-in; nothing here downloads anything.
struct ToolFetcherTests {
    static let archiveAddress = "https://example.com/tools/tmux.tar.gz"
    static let licencesAddress = "https://example.com/tools/LICENSES.tar.gz"

    let program = ToolArchives.program()
    let licences = Data("ISC licence text, as a stand-in".utf8)
    var archive: Data { ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: program)])) }

    func pin(archive: Data? = nil, licences: Data? = nil) -> ToolPin {
        let archive = archive ?? self.archive
        let licences = licences ?? self.licences
        return ToolPin(name: "tmux", version: "3.8a",
                       archive: PinnedFile(address: URL(string: Self.archiveAddress)!, size: archive.count,
                                           sha256: ToolArchives.sha256(archive)),
                       members: [ToolArchives.member(program)], versionLine: "tmux 3.8a",
                       licences: PinnedFile(address: URL(string: Self.licencesAddress)!, size: licences.count,
                                            sha256: ToolArchives.sha256(licences)))
    }

    func network(archive: FakeNetwork.Reply? = nil, licences: FakeNetwork.Reply? = nil,
                 more: [String: FakeNetwork.Reply] = [:]) -> FakeNetwork {
        var replies = more
        replies[Self.archiveAddress] = archive ?? .ok([self.archive])
        replies[Self.licencesAddress] = licences ?? .ok([self.licences])
        return FakeNetwork(replies)
    }

    func problem(_ network: FakeNetwork, _ pin: ToolPin? = nil) async -> ToolFetchProblem? {
        do {
            _ = try await ToolFetcher(network: network).fetch(pin ?? self.pin())
            return nil
        } catch {
            return error as? ToolFetchProblem
        }
    }

    @Test func theExactBytesGiveTheProgramAndTheLicences() async throws {
        let net = network(archive: .ok([archive.prefix(100), archive.dropFirst(100)]))
        let fetched = try await ToolFetcher(network: net).fetch(pin())
        #expect(fetched.programs == ["tmux": program])
        #expect(fetched.licences == licences)
        #expect(net.requests.map(\.url) == [Self.archiveAddress, Self.licencesAddress])
    }

    @Test func everyRequestCarriesTheUpdatersUserAgent() async throws {
        let net = network()
        _ = try await ToolFetcher(network: net).fetch(pin())
        #expect(net.requests.count == 2)
        #expect(net.requests.allSatisfy { $0.headers == ["User-Agent": "MacMosh/\(MacMoshInfo.version)"] })
        #expect(net.requests.allSatisfy { $0.timeout == UpdateDownloader.idleTimeout })
    }

    @Test func oneChangedByteIsRefusedAndNothingMoreIsFetched() async {
        var changed = archive
        changed[changed.count / 2] ^= 0x01
        let net = network(archive: .ok([changed]))
        #expect(await problem(net) == .mismatch)
        #expect(net.requests.map(\.url) == [Self.archiveAddress])
    }

    @Test func oneByteTooManyIsRefused() async {
        #expect(await problem(network(archive: .ok([archive, Data([0])]))) == .mismatch)
    }

    @Test func oneByteTooFewIsRefused() async {
        #expect(await problem(network(archive: .ok([archive.dropLast()]))) == .mismatch)
    }

    @Test func aChangedLicenceFileIsRefused() async {
        var changed = licences
        changed[0] ^= 0x01
        #expect(await problem(network(licences: .ok([changed]))) == .mismatch)
    }

    @Test func aRedirectToAnotherHostIsRefused() async {
        let net = network(archive: .redirect("https://example.org/tools/tmux.tar.gz"),
                          more: ["https://example.org/tools/tmux.tar.gz": .ok([archive])])
        #expect(await problem(net) == .fetch(.badRedirect))
        #expect(net.requests.map(\.url) == [Self.archiveAddress])
    }

    @Test func aRedirectToGitHubsAssetHostIsFollowed() async throws {
        let asset = "https://objects.githubusercontent.com/tools/tmux.tar.gz"
        let net = network(archive: .redirect(asset), more: [asset: .ok([archive])])
        let fetched = try await ToolFetcher(network: net).fetch(pin())
        #expect(fetched.programs == ["tmux": program])
        #expect(net.requests.map(\.url) == [Self.archiveAddress, asset, Self.licencesAddress])
    }

    @Test func eachFetchProblemIsKeptApart() async {
        #expect(await problem(network(archive: .transportError)) == .fetch(.transport))
        #expect(await problem(network(archive: .status(404))) == .fetch(.status(404)))
        #expect(await problem(network(licences: .status(503))) == .fetch(.status(503)))
        #expect(await problem(network(archive: .redirect("http://objects.githubusercontent.com/x"))) == .fetch(.badRedirect))
        let loop = "https://objects.githubusercontent.com/loop"
        #expect(await problem(network(archive: .redirect(loop), more: [loop: .redirect(loop)])) == .fetch(.tooManyRedirects))
    }

    @Test func aBodyThatBreaksPartwayIsItsOwnProblem() async {
        #expect(await problem(network(archive: .breaksAfter([archive.prefix(10)]))) == .stoppedPartway)
        #expect(await problem(network(licences: .breaksAfter([]))) == .stoppedPartway)
    }

    @Test func anArchiveWithTheWrongMemberIsRefused() async {
        let other = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: ToolArchives.program(9))]))
        #expect(await problem(network(archive: .ok([other])), pin(archive: other)) == .mismatch)
    }

    /// The same through the real `URLSessionUpdateNetwork` and the `URLProtocol` stand-in of
    /// `URLSessionUpdateNetworkTests`, which sees the request's own headers.
    @Test(.timeLimit(.minutes(1))) func theRealNetworkCodeGetsTheExactBytes() async throws {
        let book = StandInProtocol.book
        book.serve("tool-fetcher/tmux.tar.gz", .answer(status: 200, headers: [:], pieces: [archive]))
        book.serve("tool-fetcher/LICENSES.tar.gz", .answer(status: 200, headers: [:], pieces: [licences]))
        var pin = pin()
        pin.archive.address = URL(string: StandInProtocol.address("tool-fetcher/tmux.tar.gz"))!
        pin.licences.address = URL(string: StandInProtocol.address("tool-fetcher/LICENSES.tar.gz"))!
        let net = URLSessionUpdateNetwork(protocolClasses: [StandInProtocol.self])
        let fetched = try await ToolFetcher(network: net).fetch(pin)
        #expect(fetched == FetchedTool(programs: ["tmux": program], licences: licences))
        let agent = ["User-Agent": "MacMosh/\(MacMoshInfo.version)"]
        #expect(book.seen("tool-fetcher/tmux.tar.gz")?.requests == [agent])
        #expect(book.seen("tool-fetcher/LICENSES.tar.gz")?.requests == [agent])
    }
}

/// The archive helper's own sums, which its gzip trailers carry.
struct ToolArchivesTests {
    /// The table-driven CRC-32 gives the standard check values: CRC-32 of the ASCII "123456789" is 0xCBF43926.
    @Test func theCRC32IsGzips() {
        #expect(ToolArchives.crc32(Data()) == 0)
        #expect(ToolArchives.crc32(Data("123456789".utf8)) == 0xcbf4_3926)
        #expect(ToolArchives.crc32(Data("The quick brown fox jumps over the lazy dog".utf8)) == 0x414f_a339)
    }

    /// The table gives what the sum worked out bit by bit gives, over every byte value and some made-up bytes.
    @Test func theTableMatchesTheSumBitByBit() {
        func bitByBit(_ data: Data) -> UInt32 {
            var crc: UInt32 = 0xffff_ffff
            for byte in data {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
            }
            return ~crc
        }
        let inputs = [Data((0...255).map { UInt8($0) }), ToolArchives.program(),
                      ToolUnpackTests.partlyCompressible(4096)]
        for data in inputs {
            #expect(ToolArchives.crc32(data) == bitByBit(data))
        }
    }
}

/// Design #261, step 2, "Unpacking in memory", with archives built by hand.
struct ToolUnpackTests {
    let program = ToolArchives.program()
    var member: PinnedMember { ToolArchives.member(program) }

    func unpack(_ entries: [Data], member: PinnedMember? = nil) throws -> Data? {
        let member = member ?? self.member
        return try ToolFetcher.unpack(ToolArchives.gzip(ToolArchives.tar(entries)), members: [member])[member.path]
    }

    /// The one pinned member of `archive`, unpacked.
    func unpack(_ archive: Data, member: PinnedMember) throws -> Data? {
        try ToolFetcher.unpack(archive, members: [member])[member.path]
    }

    @Test func aPlainArchiveGivesTheProgram() throws {
        #expect(try unpack([ToolArchives.entry("tmux", body: program)]) == program)
    }

    @Test func gzipsOptionalFieldsAreSkipped() throws {
        let tar = ToolArchives.tar([ToolArchives.entry("tmux", body: program)])
        let archive = ToolArchives.gzip(tar, name: "tmux-X.Y.Z-macos-arm64.tar", extra: Data("AB\u{4}\0Loft".utf8),
                                        comment: "made on Attic", headerCRC: true)
        #expect(archive[3] == 0x1e)
        #expect(try unpack(archive, member: member) == program)
        let named = ToolArchives.gzip(tar, name: "tmux.tar", extra: Data([1, 2, 0, 0]))
        #expect(try unpack(named, member: member) == program)
    }

    @Test func somethingThatIsNotGzipIsRefused() {
        let tar = ToolArchives.tar([ToolArchives.entry("tmux", body: program)])
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(tar, member: member) }
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(Data(), member: member) }
        let stored = ToolArchives.gzip(tar, method: 0)
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(stored, member: member) }
    }

    @Test func aWrongLengthInTheTrailerIsRefused() {
        var archive = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: program)]))
        archive[archive.count - 4] ^= 0x01
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(archive, member: member) }
    }

    /// The CRC-32 is not checked: the member's SHA-256 covers the bytes that matter (design #261, step 2.3).
    @Test func aWrongCRCInTheTrailerIsNotChecked() throws {
        var archive = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: program)]))
        archive[archive.count - 8] ^= 0x01
        #expect(try unpack(archive, member: member) == program)
    }

    @Test func aCutShortArchiveIsRefused() {
        let archive = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: program)]))
        for cut in [archive.prefix(9), archive.prefix(30), archive.prefix(archive.count / 2), archive.dropLast(9)] {
            #expect(throws: ToolFetchProblem.mismatch) { try unpack(Data(cut), member: member) }
        }
    }

    /// The inflated archive may be the member's size plus 64 KiB for headers and skipped entries, and no more.
    @Test func moreThan64KiBBesidesTheMemberIsRefused() throws {
        let filler = Data(count: 64 * 1024)
        #expect(throws: ToolFetchProblem.mismatch) {
            try unpack([ToolArchives.entry("filler", body: filler), ToolArchives.entry("tmux", body: program)])
        }
        let smaller = Data(count: 60 * 1024)
        #expect(try unpack([ToolArchives.entry("filler", body: smaller), ToolArchives.entry("tmux", body: program)])
            == program)
    }

    @Test func aDirectoryAndAnAppleDoubleEntryBeforeTmuxAreSkipped() throws {
        let entries = [ToolArchives.entry("bin/", type: "5"),
                       ToolArchives.entry("._tmux", body: Data("apple double".utf8)),
                       ToolArchives.entry("tmux", body: program)]
        #expect(try unpack(entries) == program)
    }

    /// An entry whose last name part starts with `._` is skipped even when its prefix would make it look like tmux.
    @Test func anAppleDoubleEntryInAFolderIsSkippedToo() throws {
        let entries = [ToolArchives.entry("._tmux", prefix: "Den", body: Data("x".utf8)),
                       ToolArchives.entry("tmux", body: program)]
        #expect(try unpack(entries) == program)
    }

    @Test func aPaxHeaderWithoutAPathIsSkipped() throws {
        let entries = [ToolArchives.pax([("mtime", "1765370621.5"), ("SCHILY.xattr.com.example", "Loft")]),
                       ToolArchives.entry("tmux", body: program)]
        #expect(try unpack(entries) == program)
    }

    @Test func aPaxHeaderWithAPathOrASizeIsRefused() {
        for records in [[("path", "tmux")], [("mtime", "1"), ("size", "3000")], [("path", "Loft/tmux")]] {
            let entries = [ToolArchives.pax(records), ToolArchives.entry("tmux", body: program)]
            #expect(throws: ToolFetchProblem.mismatch) { try unpack(entries) }
        }
        let global = [ToolArchives.pax([("path", "tmux")], type: "g"), ToolArchives.entry("tmux", body: program)]
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(global) }
    }

    @Test func dotSlashTmuxIsNotTmux() {
        #expect(throws: ToolFetchProblem.mismatch) { try unpack([ToolArchives.entry("./tmux", body: program)]) }
    }

    @Test func aUstarPrefixIsJoinedWithASlash() throws {
        #expect(throws: ToolFetchProblem.mismatch) {
            try unpack([ToolArchives.entry("tmux", prefix: "Den", body: program)])
        }
        let nested = ToolArchives.member(program, path: "Den/tmux")
        #expect(try unpack([ToolArchives.entry("tmux", prefix: "Den", body: program)], member: nested) == program)
    }

    @Test func otherEntriesBeforeTmuxAreSkipped() throws {
        let entries = [ToolArchives.entry("README", body: Data("Shed".utf8)),
                       ToolArchives.entry("tmux.1", type: "2"),
                       ToolArchives.entry("tmux", type: "\0", body: program)]
        #expect(try unpack(entries) == program)
    }

    @Test func aLinkNamedTmuxIsNotTheProgram() {
        #expect(throws: ToolFetchProblem.mismatch) { try unpack([ToolArchives.entry("tmux", type: "2")]) }
    }

    /// A pinned name stored twice refuses the archive, whichever copy is the right one (design #261, step 2.4).
    @Test func aPinnedNameTwiceIsRefused() {
        let wrong = ToolArchives.entry("tmux", body: ToolArchives.program(9))
        let right = ToolArchives.entry("tmux", body: program)
        for entries in [[wrong, right], [right, wrong], [right, right]] {
            #expect(throws: ToolFetchProblem.mismatch) { try unpack(entries) }
        }
    }

    /// mosh's archive holds three programs (design #261, step 1 and "How it is tested", In-memory unpacking).
    static let moshNames = ["mosh-server", "mosh-client", "mosh"]
    var moshPrograms: [String: Data] {
        Dictionary(uniqueKeysWithValues: Self.moshNames.enumerated().map {
            ($1, ToolArchives.program(UInt8($0 + 11), count: 2_000 + 500 * $0))
        })
    }
    var moshMembers: [PinnedMember] { Self.moshNames.map { ToolArchives.member(moshPrograms[$0]!, path: $0) } }

    @Test func threeMembersAreAllFound() throws {
        let entries = [ToolArchives.entry("._mosh", body: Data("apple double".utf8))]
            + Self.moshNames.reversed().map { ToolArchives.entry($0, body: moshPrograms[$0]!) }
        let archive = ToolArchives.gzip(ToolArchives.tar(entries))
        #expect(try ToolFetcher.unpack(archive, members: moshMembers) == moshPrograms)
    }

    @Test(arguments: moshNames) func oneOfThreeMembersMissingIsRefused(_ missing: String) {
        let entries = Self.moshNames.filter { $0 != missing }.map { ToolArchives.entry($0, body: moshPrograms[$0]!) }
        let archive = ToolArchives.gzip(ToolArchives.tar(entries))
        #expect(throws: ToolFetchProblem.mismatch) { try ToolFetcher.unpack(archive, members: moshMembers) }
    }

    @Test func oneWrongMemberOfThreeIsRefused() {
        let entries = Self.moshNames.map {
            ToolArchives.entry($0, body: $0 == "mosh-client" ? ToolArchives.program(99) : moshPrograms[$0]!)
        }
        let archive = ToolArchives.gzip(ToolArchives.tar(entries))
        #expect(throws: ToolFetchProblem.mismatch) { try ToolFetcher.unpack(archive, members: moshMembers) }
    }

    /// With several members the inflated archive may be all their pinned sizes together plus 64 KiB, and no more,
    /// so 60 KiB of other entries fit beside three programs that one program's room would not hold.
    @Test func theRoomIsEveryMembersSizePlus64KiB() throws {
        let members = Self.moshNames.map { ToolArchives.entry($0, body: moshPrograms[$0]!) }
        let fits = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("filler", body: Data(count: 60 * 1024))]
            + members))
        #expect(try ToolFetcher.unpack(fits, members: moshMembers) == moshPrograms)
        let over = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("filler", body: Data(count: 64 * 1024))]
            + members))
        #expect(throws: ToolFetchProblem.mismatch) { try ToolFetcher.unpack(over, members: moshMembers) }
    }

    @Test func aWrongMemberHashOrSizeIsRefused() {
        let entries = [ToolArchives.entry("tmux", body: program)]
        var hash = member
        hash.sha256 = ToolArchives.sha256(Data("Attic".utf8))
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(entries, member: hash) }
        var size = member
        size.size += 1
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(entries, member: size) }
    }

    @Test func anArchiveWithoutTmuxIsRefused() {
        #expect(throws: ToolFetchProblem.mismatch) { try unpack([]) }
        #expect(throws: ToolFetchProblem.mismatch) { try unpack([ToolArchives.entry("mosh-server", body: program)]) }
    }

    /// Made-up bytes that compress only partly: each is one of sixteen values, picked by a fixed-seed xorshift, so
    /// DEFLATE's codes shrink them by about half and it finds few long repeats.
    static func partlyCompressible(_ count: Int, seed: UInt64 = 0x2545_f491_4f6c_dd1d) -> Data {
        var state = seed
        var bytes = [UInt8](repeating: 0, count: count)
        for index in bytes.indices {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            bytes[index] = UInt8(truncatingIfNeeded: state >> 60) &* 13 &+ 0x41
        }
        return Data(bytes)
    }

    /// A program of 512 KiB, built once for the large-archive tests. With these bytes, measured when the tests were
    /// written, one finishing call to `compression_stream_process` ends the stream for bodies up to 128 KiB and
    /// needs a second call from 192 KiB up, so 512 KiB needs the repeated call with room to spare.
    static let large = partlyCompressible(512 * 1024)
    /// `large` as the only entry, `tmux`, of a gzip archive, also built once.
    static let largeArchive = ToolArchives.gzip(ToolArchives.tar([ToolArchives.entry("tmux", body: large)]))
    var largeMember: PinnedMember { ToolArchives.member(Self.large) }

    /// A program of 512 KiB whose DEFLATE body the Compression framework does not inflate in one call to
    /// `compression_stream_process`: the call is repeated until the stream ends.
    @Test func aLargeProgramIsInflatedToTheEnd() throws {
        #expect(Self.largeArchive.count < Self.large.count * 3 / 4)
        #expect(try unpack(Self.largeArchive, member: largeMember) == Self.large)
    }

    /// The large-archive tests guard the repeated call only while this holds: one finishing call to
    /// `compression_stream_process` does not end `largeArchive`'s body. If a Compression framework ends it in one
    /// call, this fails on that system and `large` must grow.
    @Test func theLargeArchiveNeedsMoreThanOneCall() throws {
        // `ToolArchives.gzip` without optional fields: a 10-byte header, the DEFLATE body, an 8-byte trailer.
        let body = [UInt8](Self.largeArchive.dropFirst(10).dropLast(8))
        var room = [UInt8](repeating: 0, count: Self.large.count + ToolFetcher.headroom)
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        let ready = compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        try #require(ready == COMPRESSION_STATUS_OK)
        defer { compression_stream_destroy(stream) }
        let status = try body.withUnsafeBufferPointer { source in
            try room.withUnsafeMutableBufferPointer { destination in
                stream.pointee.src_ptr = try #require(source.baseAddress)
                stream.pointee.src_size = source.count
                stream.pointee.dst_ptr = try #require(destination.baseAddress)
                stream.pointee.dst_size = destination.count
                return compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            }
        }
        #expect(status == COMPRESSION_STATUS_OK)
    }

    /// The 512 KiB program's archive cut short is refused: the repeated call ends in an error or in a call that
    /// moves nothing.
    @Test func aLargeProgramCutShortIsRefused() {
        let archive = Self.largeArchive
        for cut in [archive.prefix(archive.count / 2), archive.dropLast(4096), archive.dropLast(9)] {
            #expect(throws: ToolFetchProblem.mismatch) { try unpack(Data(cut), member: largeMember) }
        }
    }

    /// With the 512 KiB program the room is still its size plus 64 KiB, and no more, however many calls inflating
    /// takes.
    @Test func aLargeBodyPastTheRoomIsRefused() throws {
        func archive(filler: Int) -> Data {
            let filler = ToolArchives.entry("filler", body: Self.partlyCompressible(filler, seed: 5))
            return ToolArchives.gzip(ToolArchives.tar([filler, ToolArchives.entry("tmux", body: Self.large)]))
        }
        #expect(try unpack(archive(filler: 60 * 1024), member: largeMember) == Self.large)
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(archive(filler: 64 * 1024), member: largeMember) }
        // The small program's pin leaves room for about 67 KiB, far less than the 512 KiB the body inflates to.
        #expect(throws: ToolFetchProblem.mismatch) { try unpack(Self.largeArchive, member: member) }
    }

    @Test func anEntryCutShortIsRefused() {
        let whole = ToolArchives.entry("tmux", body: program)
        let tar = whole.prefix(512 + program.count / 2)
        #expect(throws: ToolFetchProblem.mismatch) {
            try unpack(ToolArchives.gzip(Data(tar)), member: member)
        }
    }

    /// One archive made by `/usr/bin/tar` in a temporary folder, the way tmux-builds' release is a `.tar.gz`, with
    /// and without `COPYFILE_DISABLE=1`. The file carries an extended attribute, so tar has something to write as a
    /// `._tmux` entry; whether it does is unverified, and the hand-built `._tmux` case covers it either way.
    @Test(arguments: [true, false]) func anArchiveMadeByTar(copyfileDisabled: Bool) async throws {
        let folder = try temporaryFolder()
        let file = folder.appendingPathComponent("tmux")
        try program.write(to: file)
        #expect(setxattr(file.path, "com.example.macmosh", "Loft", 4, 0, 0) == 0)
        let out = folder.appendingPathComponent("tmux.tar.gz")
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-czf", out.path, "-C", folder.path, "tmux"]
        var environment = ["PATH": "/usr/bin:/bin"]
        if copyfileDisabled { environment["COPYFILE_DISABLE"] = "1" }
        tar.environment = environment
        let end = try await runToExit(tar, limit: .seconds(60))
        #expect(!end.stopped)
        #expect(end.status == 0)
        let archive = try Data(contentsOf: out)
        #expect(try unpack(archive, member: member) == program)
    }
}
