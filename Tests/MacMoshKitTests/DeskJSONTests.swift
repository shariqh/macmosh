import Foundation
import Testing
@testable import MacMoshKit

/// The one JSON line a desk action prints (issue #99, design 2 and 5): its keys, its exit code (design 1), and the
/// encoder both the `--json` line and the MCP text block come from (Ruling R5).
private let attic = Workhorse.sample(id: "attic", name: "Attic")

@Suite struct DeskJSONTests {
    @Test func aMadeDeskIsOneLine() {
        let r = AgentResult.done(desk: "Loft", mac: "attic", message: "Created the desk Loft on Attic.")
        #expect(r.line == #"{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}"#)
        #expect(r.exitCode == 0)
        #expect(r.ok)
    }

    @Test func aRenameSaysWhatItWas() {
        #expect(AgentResult.done(desk: "Den", mac: "attic", message: "Renamed Loft to Den on Attic.", renamedFrom: "Loft").line
            == #"{"desk":"Den","mac":"attic","message":"Renamed Loft to Den on Attic.","ok":true,"renamedFrom":"Loft"}"#)
    }

    @Test func theOtherSuccessLines() {
        #expect(AgentResult.done(desk: "Den", mac: "attic", message: "Removed the desk Den and closed its windows.").line
            == #"{"desk":"Den","mac":"attic","message":"Removed the desk Den and closed its windows.","ok":true}"#)
        #expect(AgentResult.done(desk: "Den", mac: "attic",
                                 message: "Removed the desk Den. Anything running in it keeps running.").line
            == #"{"desk":"Den","mac":"attic","message":"Removed the desk Den. Anything running in it keeps running.","ok":true}"#)
        let window = AgentResult.done(desk: "Loft", mac: "attic", message: "Added a window to Loft.")
        #expect(window.line == #"{"desk":"Loft","mac":"attic","message":"Added a window to Loft.","ok":true}"#)
        #expect(window.exitCode == 0)
    }

    @Test func aFailureIsCauseMessageAndOk() {
        let r = AgentResult.failed(.alreadyExists, "Attic already has a desk with that name. Pick another name.")
        #expect(r.line == #"{"cause":"already-exists","message":"Attic already has a desk with that name. Pick another name.","ok":false}"#)
        #expect(r.exitCode == 7)
        #expect(!r.ok)
    }

    @Test func notReadyCarriesStateAndANullReason() {
        let r = AgentResult.notReady(.sample(.locked, workhorse: attic), message: "M")
        #expect(r.line == #"{"cause":"not-ready","message":"M","ok":false,"reason":null,"state":"locked"}"#)
        #expect(r.exitCode == 10)
        #expect(AgentResult.notReady(.sample(.cantReach(.tailscaleOff), workhorse: attic), message: "M").line
            == #"{"cause":"not-ready","message":"M","ok":false,"reason":"tailscaleOff","state":"cant-reach"}"#)
    }

    @Test func aListCarriesDataAndNoMessage() throws {
        let data = try JSONValue.parse(#"{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"}"#)
        #expect(AgentResult.listed(data, mac: "attic").line
            == #"{"data":{"desks":[{"attached":0,"name":"Loft","windows":1}],"reason":null,"state":"ready"},"mac":"attic","ok":true}"#)
        #expect(AgentResult.listed(.array([]), mac: nil).line == #"{"data":[],"ok":true}"#)
    }

    @Test func noLineHoldsANewlineAndSlashesStay() {
        #expect(!AgentResult.failed(.failed, "a\nb").line.contains("\n"))
        #expect(AgentResult.failed(.badInput, "~/code/Loft").line.contains("~/code/Loft"))
    }

    @Test func unicodeSurvivesARoundTrip() throws {
        let v = JSONValue.object(["name": "Loft é ✓", "n": .int(1), "t": .bool(true), "x": .double(1.5), "z": .null])
        let back = try JSONValue.parse(v.line())
        #expect(back == v)
    }

    @Test func statusJSONParsesBack() throws {
        let ready = CheckResult.sample(.ready(signIns: true), workhorse: attic, status: windowsReport(version: "0.14.0"),
                                       homeReachable: true)
        let down = CheckResult.sample(.cantReach(.noNetwork), workhorse: .sample(id: "shed", name: "Shed"))
        let text = try StatusFormat.json([ready, down], now: formatNow, timeZone: formatZone)
        let back = try JSONValue.parse(text)
        #expect(back.line() == text)
    }

    /// `--json` runs the agent's actions, which have no clone and never ask, so `--clone` and `--ask` are refused as
    /// usage mistakes: exit 64 and no JSON (design 5).
    @Test func jsonRefusesCloneAndAsk() {
        #expect(DeskUsageError.forJSON(clone: "https://example.com/x.git", ask: false)?.description == "--json and --clone can't be used together.")
        #expect(DeskUsageError.forJSON(clone: nil, ask: true)?.description == "--json and --ask can't be used together.")
        #expect(DeskUsageError.forJSON(clone: nil, ask: false) == nil)
    }
}
