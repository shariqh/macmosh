import Foundation
import Testing

/// Every test call into Security's code-signature checks runs inside `runOnOwnThread`'s closure (issue #441): on one of
/// Swift's shared threads such a call can hold the thread while it waits for work that needs another.
///
/// The rule reads each `.swift` file under `Tests/` that names a check, and follows `{` and `}` from a closure that
/// opens straight after `runOnOwnThread` (or after its `(`) to that closure's end. A check is one of `checks` written
/// as `name(`, on a line that does not start with `//`, and not as the name a `func` declares. What it cannot see:
/// - a check reached under another name, such as `Sources/` code given a real `CodeSignatureChecker()` (`UpdateStager`,
///   `StagedCopy.check`), or a Security call missing from `checks`. The staged copy's checks run in `awaitOnOwnThread`
///   (#451), which `UpdateStagerTests` and `UpdateControllerTests` see by the name of the thread, not this rule;
///   `runningIsDeveloperID` runs on the main thread;
/// - a check written with no `(` straight after its name, such as a method passed as a value;
/// - braces inside strings or block comments, which throw its count off.
/// It also fails a test helper whose body makes a check even when every caller wraps the whole helper in
/// `runOnOwnThread`: the wrap has to sit inside the helper, as it does in `validity(_:)`.
@Suite struct SharedThreadRulesTests {
    static let checks = ["SecStaticCodeCheckValidityWithErrors", "SecStaticCodeCheckValidity",
                         "SecCodeCheckValidityWithErrors", "SecCodeCheckValidity", "SecAssessmentCreate",
                         "satisfiesRunningApp", "runningIsDeveloperID"]
    static let callStarts = checks.map { $0 + "(" }
    static let helper = "runOnOwnThread"

    /// Each call to one of `checks` as "file:line", and whether it lies inside a `runOnOwnThread` closure.
    static func calls(in text: String, file: String) -> [(place: String, inside: Bool)] {
        var found: [(place: String, inside: Bool)] = []
        var depth = 0, opens: [Int] = [], helperNext = false
        for (number, line) in text.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
            var rest = Substring(line)
            while let char = rest.first {
                if rest.hasPrefix("func ") {  // the name a declaration gives is not a call
                    rest = rest.dropFirst(5).drop(while: { $0 == " " })
                        .drop(while: { $0.isLetter || $0.isNumber || $0 == "_" })
                    continue
                }
                if rest.hasPrefix(helper) {  // only a closure opening right after the name, or its `(`, counts
                    rest = rest.dropFirst(helper.count)
                    var after = rest.drop(while: \.isWhitespace)
                    if after.first == "(" { after = after.dropFirst().drop(while: \.isWhitespace) }
                    helperNext = after.first == "{"
                    continue
                }
                if let call = callStarts.first(where: { rest.hasPrefix($0) }) {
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

    /// The rule itself: a call inside the closure passes; one after the closure ends, after a mention of the helper that
    /// opens no closure (a trailing comment, a named function passed in), or in a one-line `func`'s body is caught.
    @Test func theRuleSeesACallOutsideTheClosure() {
        let text = """
            let a = try await runOnOwnThread { () -> Bool in
                checker.satisfiesRunningApp(app)
            }
            let b = checker.satisfiesRunningApp(app)
            // checker.runningIsDeveloperID() in a comment
            let c = try make() // no runOnOwnThread needed here
            @Test func x() async throws {
                #expect(checker.satisfiesRunningApp(c))
                try await runOnOwnThread(work)
                if ok { _ = SecCodeCheckValidityWithErrors(me, [], nil, nil) }
            }
            func satisfiesRunningApp(_ a: URL) -> Bool { real.satisfiesRunningApp(a) }
            let d = try await runOnOwnThread({ SecAssessmentCreate(u, [], nil, &e) })
            """
        let found = Self.calls(in: text, file: "X.swift")
        #expect(found.map(\.place) == ["2", "4", "8", "10", "12", "13"].map { "X.swift:\($0)" })
        #expect(found.map(\.inside) == [true, false, false, false, false, true])
    }
}
