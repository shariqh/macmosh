import Foundation
import Testing
@testable import MacMoshKit

/// The address rule of a new desk from a repository (issue #218, design section 8): the table row by row.
@Suite struct RepositoryAddressTests {
    /// The sentence each verdict name of the shared table stands for.
    static let sentences: [String: String] = [
        "pasteFirst": RepositoryAddress.Words.pasteFirst, "invisible": RepositoryAddress.Words.invisible,
        "leadingDash": RepositoryAddress.Words.leadingDash, "dashedPart": RepositoryAddress.Words.dashedPart,
        "shape": RepositoryAddress.Words.shape, "userInHTTPS": RepositoryAddress.Words.userInHTTPS,
        "passwordInSSH": RepositoryAddress.Words.passwordInSSH,
    ]

    /// Every row of `Fixtures/address/repository-addresses.txt`, the table the script's rule is tested on too
    /// (CloneDeskTests.theScriptsAddressRuleMatchesTheDesign): the design's section 8 and the rows found since.
    @Test func everyRowOfTheSharedTable() throws {
        let rows = try AddressTable.rows(fixture("address/repository-addresses.txt"))
        #expect(rows.count >= 60)
        #expect(Set(rows.map(\.verdict)) == Set(Self.sentences.keys).union(["accepted"]))
        for row in rows {
            let problem = RepositoryAddress.problem(row.address)
            if row.verdict == "accepted" {
                #expect(problem == nil, "line \(row.line): \(row.verdict), got \(problem ?? "nil")")
                if let name = row.name { #expect(RepositoryAddress.deskName(of: row.address) == name, "line \(row.line)") }
            } else {
                #expect(Self.sentences[row.verdict] != nil, "line \(row.line): no verdict called \(row.verdict)")
                #expect(problem == Self.sentences[row.verdict], "line \(row.line): \(row.verdict), got \(problem ?? "nil")")
            }
        }
    }

    @Test func theTableReaderDecodesEscapesExactly() {
        let rows = AddressTable.rows("# a comment\n\naccepted\ta\\u{301}b\\u{FF20}c\\u{5C}\tname\npasteFirst\n")
        #expect(rows.count == 2)
        #expect(rows[0].address.unicodeScalars.map(\.value) == [0x61, 0x301, 0x62, 0xFF20, 0x63, 0x5C])
        #expect(rows[0].name == "name" && rows[0].line == 3)
        #expect(rows[1].verdict == "pasteFirst" && rows[1].address == "" && rows[1].name == nil)
    }

    @Test func theSentencesNeverRepeatTheSecret() {   // Review Focus 2
        for sentence in [RepositoryAddress.Words.userInHTTPS, RepositoryAddress.Words.passwordInSSH] {
            #expect(!sentence.contains("token@") && !sentence.contains("secret"))
        }
    }

    @Test func aNameIsEmptyWhenNothingFits() {
        #expect(RepositoryAddress.deskName(of: "alex@den.local:.git") == "")
        #expect(RepositoryAddress.deskName(of: "https://example.com/alex/---.git") == "")
    }

    @Test func theAllowListIsGitsNames() { #expect(RepositoryAddress.allowedProtocols == "https:ssh:file") }

    @Test func trimmingDropsControlCharactersAtTheEndsOnly() {   // Review Focus 1
        #expect(RepositoryAddress.trimmed(" \t git@example.com:alex/garden.git\r\n") == "git@example.com:alex/garden.git")
        #expect(RepositoryAddress.trimmed("git@example.com:alex/my garden.git") == "git@example.com:alex/my garden.git")
        #expect(RepositoryAddress.trimmed("\u{00A0}git@example.com:alex/garden.git") == "\u{00A0}git@example.com:alex/garden.git")
    }
}

/// The reader of the shared address table. CloneDeskTests (MacMoshHostTests) has the same reader again, since
/// the two test targets share no code; both follow the format the table's own first lines give.
enum AddressTable {
    struct Row {
        let line: Int
        let verdict: String
        let address: String
        let name: String?
    }

    static func rows(_ text: String) -> [Row] {
        var rows: [Row] = []
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if raw.isEmpty || raw.hasPrefix("#") { continue }
            let printable = raw.unicodeScalars.allSatisfy { $0 == "\t" || (0x20...0x7E).contains($0.value) }
            #expect(printable, "line \(index + 1) holds a character that isn't printable ASCII; write it \\u{hex}")
            let fields = raw.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            rows.append(Row(line: index + 1, verdict: String(fields[0]), address: fields.count > 1 ? decode(fields[1]) : "",
                            name: fields.count == 3 ? String(fields[2]) : nil))
        }
        return rows
    }

    /// `\u{hex}` to its code point; every other character as it stands.
    static func decode(_ field: Substring) -> String {
        var out = String.UnicodeScalarView()
        var rest = field.unicodeScalars[...]
        while let first = rest.first {
            if first == "\\", rest.dropFirst().starts(with: "u{".unicodeScalars),
               let close = rest.firstIndex(of: "}"),
               let value = UInt32(String(String.UnicodeScalarView(rest[rest.index(rest.startIndex, offsetBy: 3)..<close])), radix: 16),
               let scalar = Unicode.Scalar(value) {
                out.append(scalar)
                rest = rest[rest.index(after: close)...]
            } else {
                #expect(first != "\\", "a backslash that isn't \\u{hex} in \(field)")
                out.append(first)
                rest = rest.dropFirst()
            }
        }
        return String(out)
    }
}
