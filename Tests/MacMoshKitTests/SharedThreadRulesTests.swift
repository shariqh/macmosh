import Foundation
import Testing

/// Every test call into Security's code-signature checks runs inside `runOnOwnThread`'s closure (issue #441): on one of
/// Swift's shared threads such a call can hold the thread while it waits for work that needs another.
///
/// The rule reads each `.swift` file under `Tests/` and follows `{` and `}` from a `runOnOwnThread` to the end of its
/// closure. It cannot see a call made under another name (a function of `Sources/` or a test helper that calls one of
/// these for the test), a call written with no `(` straight after the name, or braces inside strings and block comments,
/// which throw its count off. Lines that start with `//` are skipped.
@Suite struct SharedThreadRulesTests {
    static let checks = ["SecStaticCodeCheckValidityWithErrors", "SecStaticCodeCheckValidity", "SecCodeCheckValidity",
                         "satisfiesRunningApp", "runningIsDeveloperID"]
    static let callStarts = checks.map { $0 + "(" }

    /// Each call to one of `checks` as "file:line", and whether it lies inside a `runOnOwnThread` closure.
    static func calls(in text: String, file: String) -> [(place: String, inside: Bool)] {
        var found: [(place: String, inside: Bool)] = []
        var depth = 0, opens: [Int] = [], helperNext = false
        for (number, line) in text.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
            var rest = Substring(line)
            while let char = rest.first {
                if rest.hasPrefix("runOnOwnThread") { helperNext = true }
                if let call = callStarts.first(where: { rest.hasPrefix($0) }), !line.contains("func \(call)") {
                    found.append(("\(file):\(number + 1)", !opens.isEmpty))
                    rest = rest.dropFirst(call.count)
                    continue
                }
                if char == "{" {
                    depth += 1
                    if helperNext { opens.append(depth); helperNext = false }
                } else if char == "}" {
                    if opens.last == depth { opens.removeLast() }
                    depth -= 1
                }
                rest = rest.dropFirst()
            }
        }
        return found
    }

    @Test func securityChecksInTestsRunOnTheirOwnThread() throws {
        let tests = repoRoot().appendingPathComponent("Tests")
        let files = try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
        var all: [(place: String, inside: Bool)] = []
        for case let url as URL in files
        where url.pathExtension == "swift" && url.lastPathComponent != "SharedThreadRulesTests.swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            // Only files that name a check are walked; walking every file one character at a time takes minutes.
            guard Self.checks.contains(where: { text.contains($0) }) else { continue }
            all += Self.calls(in: text, file: url.path.replacingOccurrences(of: tests.path + "/", with: ""))
        }
        #expect(all.count >= 10, "the rule found only \(all.count) calls; it may be reading the wrong files")
        #expect(all.filter { !$0.inside }.map(\.place) == [])
    }

    /// The rule itself: a call outside the closure is caught, one inside it is not, nor one after the closure ends.
    @Test func theRuleSeesACallOutsideTheClosure() {
        let text = """
            let a = try await runOnOwnThread { () -> Bool in
                checker.satisfiesRunningApp(app)
            }
            let b = checker.satisfiesRunningApp(app)
            // checker.runningIsDeveloperID() in a comment
            """
        let found = Self.calls(in: text, file: "X.swift")
        #expect(found.map(\.place) == ["X.swift:2", "X.swift:4"])
        #expect(found.map(\.inside) == [true, false])
    }
}
