import Foundation
import LWPCodec
import Testing

@testable import boostctl

/// The scripts run only on real hardware, so typing errors have to be found here.
@Suite struct HardwareScriptTests {
    private static let scripts: [URL] = {
        let folder = URL(filePath: #filePath).appending(path: "../../../docs/hardware").standardizedFileURL
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        return (files?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "txt" }
    }()

    /// HW-1 sent SetSpeedPIDs and SetPositionPIDs without parameters on purpose.
    private static let malformedOnPurpose = ["06 00 81 00 11 52", "06 00 81 00 11 53"]

    /// Light and tilt sensor of the hub that the scripts are written for. WriteDirectModeData sets a colour or a setting
    /// there, not the power of a motor.
    private static let motorlessPorts: Set<PortID> = [0x32, 0x3A]

    @Test func findsScripts() {
        #expect(!Self.scripts.isEmpty)
    }

    @Test(arguments: scripts)
    func containsOnlyWellFormedMessages(script: URL) throws {
        for case .send(let data) in try RawInput.parse(script: String(contentsOf: script, encoding: .utf8)) {
            #expect(data.count <= 20, "Would not fit into the smallest Bluetooth packet")
            if Self.malformedOnPurpose.contains(hexString(data)) { continue }
            let message = try Message(decoding: data)
            #expect(message.type != .goIntoBootMode)
        }
    }

    /// CLAUDE.md asks for a warning first, at most 50 % power, and a limit in time or degrees.
    @Test(arguments: scripts)
    func movesMotorsOnlyWithinLimits(script: URL) throws {
        var hasPaused = false
        /// Ports whose motors turn until something stops them.
        var endless: Set<PortID> = []

        for input in try RawInput.parse(script: String(contentsOf: script, encoding: .utf8)) {
            if case .pause = input { hasPaused = true }
            // Nobody knows how long the answer takes.
            if Prompt(input) != nil { #expect(endless.isEmpty, "Waits for input while a motor runs: \(input)") }
            guard case .send(let data) = input, !Self.malformedOnPurpose.contains(hexString(data)),
                case .portOutputCommand(let output) = try Message(decoding: data)
            else { continue }
            if Self.motorlessPorts.contains(output.port) {
                if case .writeDirectModeData = output.command { continue }
            }
            let motion = try #require(Motion(output.command), "Unchecked motor command: \(hexString(data))")
            #expect(motion.powers.allSatisfy { (-50...50).contains($0) }, "Above 50 %: \(hexString(data))")
            #expect(hasPaused || motion.kind == .none, "Moves without a warning: \(hexString(data))")
            switch motion.kind {
            case .none: break
            case .endless: endless.insert(output.port)
            // One in the buffer may never get its turn.
            case .limited, .stop: if output.execution.isImmediate { endless.remove(output.port) }
            }
        }
        #expect(endless.isEmpty, "Leaves motors running")
    }

    @Test func recognizesDangerousCommands() throws {
        let fullSpeed = try #require(Motion(.startSpeed(20, maxPower: 100, profiles: [])))
        #expect(fullSpeed.powers.contains(100))
        #expect(Motion(.startSpeed(20, maxPower: 20, profiles: []))?.kind == .endless)
        #expect(Motion(.startPower(.brake))?.kind == .stop)
        // Too long, or not known to this test
        #expect(
            Motion(.startSpeedForDegrees(5000, speed: 20, maxPower: 20, endState: .brake, profiles: [])) == nil)
        #expect(Motion(.unknown(0x7E, payload: Data([0x01]))) == nil)
    }
}

/// What a motor command does, as far as safety is concerned.
private struct Motion {
    enum Kind { case none, stop, limited, endless }

    var kind: Kind
    /// Speeds and power limits, in percent.
    var powers: [Int]

    /// Nil for commands that hardware scripts must not contain. Extend this when they need more.
    init?(_ command: PortOutputCommand.Command) {
        switch command {
        case .startPowers(let first, let second):
            self.init(powers: [first, second])
        case .writeDirectModeData(mode: 0, let data) where data.count == 1:
            self.init(powers: data.map { MotorPower(rawValue: Int8(bitPattern: $0)) })
        // StartPower as in SPEC-A4
        case .unknown(0x01, let data) where data.count == 1:
            self.init(powers: data.map { MotorPower(rawValue: Int8(bitPattern: $0)) })
        // Presets an encoder.
        case .writeDirectModeData(mode: 2, let data) where data.count == 4:
            self.init(kind: .stop, powers: [])
        case .presetEncoders:
            self.init(kind: .stop, powers: [])
        case .startSpeed(let speed, let maxPower, _):
            self.init(speeds: [speed], maxPower)
        case .startSpeeds(let first, let second, let maxPower, _):
            self.init(speeds: [first, second], maxPower)
        case .startSpeedForTime(let time, let speed, let maxPower, _, _) where time <= 5000:
            self.init(kind: .limited, powers: [Int(speed), Int(maxPower)])
        case .startSpeedsForTime(let time, let first, let second, let maxPower, _, _) where time <= 5000:
            self.init(kind: .limited, powers: [Int(first), Int(second), Int(maxPower)])
        case .startSpeedForDegrees(let degrees, let speed, let maxPower, _, _) where degrees <= 1080:
            self.init(kind: .limited, powers: [Int(speed), Int(maxPower)])
        case .startSpeedsForDegrees(let degrees, let first, let second, let maxPower, _, _) where degrees <= 1080:
            self.init(kind: .limited, powers: [Int(first), Int(second), Int(maxPower)])
        case .goToPosition(let position, let speed, let maxPower, _, _) where abs(Int(position)) <= 1080:
            self.init(kind: .limited, powers: [Int(speed), Int(maxPower)])
        case .goToPositions(let first, let second, let speed, let maxPower, _, _)
        where max(abs(Int(first)), abs(Int(second))) <= 1080:
            self.init(kind: .limited, powers: [Int(speed), Int(maxPower)])
        case .setAccelerationTime, .setDecelerationTime, .invertMotorDirection, .setStallDetection:
            self.init(kind: .none, powers: [])
        // Does not exist. SPEC-A24
        case .unknown(0x7F, let data) where data.isEmpty:
            self.init(kind: .none, powers: [])
        default:
            return nil
        }
    }

    private init(kind: Kind, powers: [Int]) {
        self.kind = kind
        self.powers = powers
    }

    private init(powers: [MotorPower]) {
        let moving = powers.filter { $0 != .float && $0 != .brake }
        self.init(kind: moving.isEmpty ? .stop : .endless, powers: moving.map { Int($0.rawValue) })
    }

    /// Speed 0 holds the position, which still needs power, but moves nothing.
    private init(speeds: [Int8], _ maxPower: UInt8) {
        self.init(
            kind: speeds.allSatisfy { $0 == 0 } ? .stop : .endless, powers: speeds.map(Int.init) + [Int(maxPower)])
    }
}
