import BoostKit
import Testing

@testable import boostctl

@Suite struct SoakTests {
    @Test(arguments: [
        ["soak", "--minutes", "0"], ["soak", "--motor", "a", "--speed", "51"], ["soak", "--speed", "0"],
        ["soak", "--motor", "c"], ["soak", "--rest", "nan"],
    ])
    func refuses(arguments: [String]) {
        #expect(throws: (any Error).self) { try Boostctl.parseAsRoot(arguments) }
    }

    @Test func movesNothingUnlessAsked() throws {
        #expect(try Soak.parse([]).motor == nil)
        #expect(try Soak.parse(["--motor", "AB"]).motor == .ab)
    }

    @Test func countsLossesAndFailures() async {
        let report = SoakReport(output: { _ in })
        for state in [MoveHub.ConnectionState.connected, .reconnecting, .connected] { await report.note(state) }
        await report.count("tilt")
        await report.count("tilt")
        await report.note(HubError.connectionLost, in: "motor")
        await report.note(HubError.notConnected, in: "motor")
        let lines = await report.summary.split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines[0].hasSuffix("Connection lost 1 times."))
        #expect(lines[1] == "    tilt: 2")
        #expect(lines[2] == "    FAILED 1 times, motor: connectionLost")
    }
}
