import ArgumentParser
import Testing

@testable import boostctl

@Suite struct MotorCommandTests {
    @Test func readsNegativeValues() throws {
        let turn = try MotorCommand.parse(["AB", "--degrees", "360", "--speed", "-30"])
        #expect(turn.motor == .ab)
        #expect(turn.movement == .degrees(360))
        #expect(turn.speed == -30)
        #expect(turn.maxPower == 50)
        #expect(try MotorCommand.parse(["a", "--to", "-90"]).movement == .position(-90))
        #expect(try MotorCommand.parse(["external", "--seconds", "1.5"]).movement == .duration(.seconds(1.5)))
    }

    /// There must be a target, and only one.
    @Test(arguments: [
        ["a"], ["a", "--degrees", "90", "--seconds", "1"], ["a", "--seconds", "99"], ["a", "--seconds", "nan"],
        ["c", "--degrees", "90"], ["a", "--degrees", "90", "--give-up", "0"],
    ])
    func refuses(arguments: [String]) {
        #expect(throws: (any Error).self) { try MotorCommand.parse(arguments) }
    }
}
