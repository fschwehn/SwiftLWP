import Foundation

/// LWP 3.31, Port Output Command
public struct PortOutputCommand: Hashable, Sendable {
    /// LWP 3.31.2, Startup and Completion Information: `ssss cccc`. Undocumented values are kept. SPEC-B7
    public struct Execution: RawRepresentable, Hashable, Sendable {
        public var rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        /// - Parameters:
        ///   - immediately: Replaces the command in progress. Otherwise waits for it, in a buffer for one command.
        ///   - feedback: Whether the hub reports the progress with `PortOutputCommandFeedback`.
        public init(immediately: Bool, feedback: Bool) {
            rawValue = (immediately ? 0x10 : 0) | (feedback ? 0x01 : 0)
        }

        public var isImmediate: Bool { rawValue >> 4 == 1 }
        public var requestsFeedback: Bool { rawValue & 0x0F == 1 }
    }

    /// Speeds are in percent from -100 to 100, where the sign gives the direction and 0 holds the position.
    /// `maxPower` is in percent from 0 to 100. Nothing is validated here.
    public enum Command: Hashable, Sendable {
        /// LWP 3.32.2, StartPower(Power1, Power2). Only for virtual ports. SPEC-A5
        case startPowers(MotorPower, MotorPower)
        /// LWP 3.32.3, SetAccTime. The time from 0 to 100 %.
        case setAccelerationTime(milliseconds: Int16, profile: Int8)
        /// LWP 3.32.4, SetDecTime. The time from 100 % to 0.
        case setDecelerationTime(milliseconds: Int16, profile: Int8)
        /// LWP 3.32.5, StartSpeed
        case startSpeed(Int8, maxPower: UInt8, profiles: MotorProfiles)
        /// LWP 3.32.6, StartSpeed(Speed1, Speed2). Only for virtual ports.
        case startSpeeds(Int8, Int8, maxPower: UInt8, profiles: MotorProfiles)
        /// LWP 3.32.7, StartSpeedForTime
        case startSpeedForTime(
            milliseconds: Int16, speed: Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.8, StartSpeedForTime(SpeedL, SpeedR). Only for virtual ports.
        case startSpeedsForTime(
            milliseconds: Int16, Int8, Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.9, StartSpeedForDegrees. The sign of the speed alone gives the direction.
        case startSpeedForDegrees(
            Int32, speed: Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.10, StartSpeedForDegrees(SpeedL, SpeedR). Only for virtual ports. The degrees are the average of
        /// both motors, see LWP 3.36.
        case startSpeedsForDegrees(
            Int32, Int8, Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.11, GotoPosition. The target is absolute. SPEC-B10
        case goToPosition(
            Int32, speed: Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.12, GotoPosition(Pos1, Pos2). Only for virtual ports. SPEC-B9
        case goToPositions(
            Int32, Int32, speed: Int8, maxPower: UInt8, endState: MotorEndState, profiles: MotorProfiles)
        /// LWP 3.32.14, PresetEncoder(LeftPosition, RightPosition). Only for virtual ports, whose own encoder
        /// is set to the average, unlike the spec says. SPEC-B16
        case presetEncoders(Int32, Int32)
        /// LWP 3.32.15, InvertMotorDirection. 0 is normal, everything else inverted. SPEC-A18
        case invertMotorDirection(UInt8)
        /// LWP 3.33, WriteDirect, including the checksum
        case writeDirect(Data)
        /// LWP 3.34, WriteDirectModeData
        case writeDirectModeData(mode: UInt8, Data)
        /// LWP 3.37.1, SetSpeedPIDs. SPEC-A18
        case setSpeedPIDs(p: UInt32, i: UInt32, d: UInt32)
        /// LWP 3.37.2, SetPositionPIDs. SPEC-A18
        case setPositionPIDs(p: UInt32, i: UInt32, d: UInt32)
        /// LWP 3.37.3, StallEnableDisable. Repeats the port. 0 disables, everything else enables. SPEC-A18, SPEC-C7
        case setStallDetection(port: PortID, state: UInt8)
        case unknown(UInt8, payload: Data)
    }

    public var port: PortID
    public var execution: Execution
    public var command: Command

    public init(port: PortID, execution: Execution, command: Command) {
        self.port = port
        self.execution = execution
        self.command = command
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        execution = Execution(rawValue: try reader.integer())
        command = try Command(from: &reader)
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, execution.rawValue])
        command.encode(to: &data)
    }
}

extension PortOutputCommand.Command {
    /// LWP 3.32.1, StartPower(Power). The mode is fixed by LWP 6.1. SPEC-A4
    public static func startPower(_ power: MotorPower) -> Self {
        .writeDirectModeData(mode: 0, Data([UInt8(bitPattern: power.rawValue)]))
    }

    /// LWP 3.32.13, PresetEncoder(Position). On a virtual port it sets all three encoders. The mode is fixed by
    /// LWP 6.1. SPEC-B16
    public static func presetEncoder(_ position: Int32) -> Self {
        var data = Data()
        data.append(integer: position)
        return .writeDirectModeData(mode: 2, data)
    }

    // The modes of the following commands are fixed by LWP 6.1.

    /// LWP 3.32.16, TiltImpactPreset. From 0 to the maximum.
    public static func presetImpactCount(_ count: Int32) -> Self {
        var data = Data()
        data.append(integer: count)
        return .writeDirectModeData(mode: 3, data)
    }

    /// LWP 3.32.17, TiltConfigOrientation. From 0 to 5, or 6 to use the current orientation as "bottom".
    public static func setTiltOrientation(_ orientation: UInt8) -> Self {
        .writeDirectModeData(mode: 5, Data([orientation]))
    }

    /// LWP 3.32.18, TiltConfigImpact
    ///
    /// - Parameters:
    ///   - threshold: From 0 to 127, without a unit.
    ///   - holdoff: The shortest time between two impacts, from 1 to 127, in steps of 10 ms. SPEC-B8
    public static func setImpactDetection(threshold: Int8, holdoff: Int8) -> Self {
        .writeDirectModeData(mode: 6, Data([byte(threshold), byte(holdoff)]))
    }

    /// LWP 3.32.21, SetRgbColorNo(ColorNo). From 0 to 10. SPEC-A31
    public static func setLightColor(_ number: UInt8) -> Self {
        .writeDirectModeData(mode: 0, Data([number]))
    }

    /// LWP 3.32.22, SetRgbColors. SPEC-A31
    public static func setLightColor(red: UInt8, green: UInt8, blue: UInt8) -> Self {
        .writeDirectModeData(mode: 1, Data([red, green, blue]))
    }

    /// LWP 3.32.20, GenericZeroSetHardware
    public static let resetHardware = Self.writeDirect(Data([0x44, 0x11, 0xAA]))

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let subCommand = try reader.integer(UInt8.self)
        switch subCommand {
        case 0x02:
            self = .startPowers(
                MotorPower(rawValue: try reader.integer()), MotorPower(rawValue: try reader.integer()))
        case 0x05:
            self = .setAccelerationTime(milliseconds: try reader.integer(), profile: try reader.integer())
        case 0x06:
            self = .setDecelerationTime(milliseconds: try reader.integer(), profile: try reader.integer())
        case 0x07:
            self = .startSpeed(
                try reader.integer(), maxPower: try reader.integer(), profiles: try reader.profiles())
        case 0x08:
            self = .startSpeeds(
                try reader.integer(), try reader.integer(), maxPower: try reader.integer(),
                profiles: try reader.profiles())
        case 0x09:
            self = .startSpeedForTime(
                milliseconds: try reader.integer(), speed: try reader.integer(), maxPower: try reader.integer(),
                endState: try reader.endState(), profiles: try reader.profiles())
        case 0x0A:
            self = .startSpeedsForTime(
                milliseconds: try reader.integer(), try reader.integer(), try reader.integer(),
                maxPower: try reader.integer(), endState: try reader.endState(), profiles: try reader.profiles())
        case 0x0B:
            self = .startSpeedForDegrees(
                try reader.integer(), speed: try reader.integer(), maxPower: try reader.integer(),
                endState: try reader.endState(), profiles: try reader.profiles())
        case 0x0C:
            self = .startSpeedsForDegrees(
                try reader.integer(), try reader.integer(), try reader.integer(), maxPower: try reader.integer(),
                endState: try reader.endState(), profiles: try reader.profiles())
        case 0x0D:
            self = .goToPosition(
                try reader.integer(), speed: try reader.integer(), maxPower: try reader.integer(),
                endState: try reader.endState(), profiles: try reader.profiles())
        case 0x0E:
            self = .goToPositions(
                try reader.integer(), try reader.integer(), speed: try reader.integer(),
                maxPower: try reader.integer(), endState: try reader.endState(), profiles: try reader.profiles())
        case 0x14: self = .presetEncoders(try reader.integer(), try reader.integer())
        case 0x15: self = .invertMotorDirection(try reader.integer())
        case 0x50: self = .writeDirect(reader.rest())
        case 0x51: self = .writeDirectModeData(mode: try reader.integer(), reader.rest())
        case 0x52:
            self = .setSpeedPIDs(p: try reader.integer(), i: try reader.integer(), d: try reader.integer())
        case 0x53:
            self = .setPositionPIDs(p: try reader.integer(), i: try reader.integer(), d: try reader.integer())
        case 0x54:
            self = .setStallDetection(port: PortID(rawValue: try reader.integer()), state: try reader.integer())
        default: self = .unknown(subCommand, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .startPowers(let first, let second):
            data.append(contentsOf: [0x02, byte(first.rawValue), byte(second.rawValue)])
        case .setAccelerationTime(let milliseconds, let profile):
            data.append(0x05)
            data.append(integer: milliseconds)
            data.append(byte(profile))
        case .setDecelerationTime(let milliseconds, let profile):
            data.append(0x06)
            data.append(integer: milliseconds)
            data.append(byte(profile))
        case .startSpeed(let speed, let maxPower, let profiles):
            data.append(contentsOf: [0x07, byte(speed), maxPower, profiles.rawValue])
        case .startSpeeds(let first, let second, let maxPower, let profiles):
            data.append(contentsOf: [0x08, byte(first), byte(second), maxPower, profiles.rawValue])
        case .startSpeedForTime(let milliseconds, let speed, let maxPower, let endState, let profiles):
            data.append(0x09)
            data.append(integer: milliseconds)
            data.append(contentsOf: [byte(speed), maxPower, endState.rawValue, profiles.rawValue])
        case .startSpeedsForTime(let milliseconds, let first, let second, let maxPower, let endState, let profiles):
            data.append(0x0A)
            data.append(integer: milliseconds)
            data.append(contentsOf: [byte(first), byte(second), maxPower, endState.rawValue, profiles.rawValue])
        case .startSpeedForDegrees(let degrees, let speed, let maxPower, let endState, let profiles):
            data.append(0x0B)
            data.append(integer: degrees)
            data.append(contentsOf: [byte(speed), maxPower, endState.rawValue, profiles.rawValue])
        case .startSpeedsForDegrees(let degrees, let first, let second, let maxPower, let endState, let profiles):
            data.append(0x0C)
            data.append(integer: degrees)
            data.append(contentsOf: [byte(first), byte(second), maxPower, endState.rawValue, profiles.rawValue])
        case .goToPosition(let position, let speed, let maxPower, let endState, let profiles):
            data.append(0x0D)
            data.append(integer: position)
            data.append(contentsOf: [byte(speed), maxPower, endState.rawValue, profiles.rawValue])
        case .goToPositions(let first, let second, let speed, let maxPower, let endState, let profiles):
            data.append(0x0E)
            data.append(integer: first)
            data.append(integer: second)
            data.append(contentsOf: [byte(speed), maxPower, endState.rawValue, profiles.rawValue])
        case .presetEncoders(let first, let second):
            data.append(0x14)
            data.append(integer: first)
            data.append(integer: second)
        case .invertMotorDirection(let direction): data.append(contentsOf: [0x15, direction])
        case .writeDirect(let bytes):
            data.append(0x50)
            data.append(bytes)
        case .writeDirectModeData(let mode, let bytes):
            data.append(contentsOf: [0x51, mode])
            data.append(bytes)
        case .setSpeedPIDs(let p, let i, let d):
            data.append(0x52)
            for value in [p, i, d] { data.append(integer: value) }
        case .setPositionPIDs(let p, let i, let d):
            data.append(0x53)
            for value in [p, i, d] { data.append(integer: value) }
        case .setStallDetection(let port, let state): data.append(contentsOf: [0x54, port.rawValue, state])
        case .unknown(let subCommand, let payload):
            data.append(subCommand)
            data.append(payload)
        }
    }
}

private func byte(_ value: Int8) -> UInt8 { UInt8(bitPattern: value) }

extension ByteReader {
    fileprivate mutating func endState() throws(LWPDecodingError) -> MotorEndState {
        MotorEndState(rawValue: try integer())
    }

    fileprivate mutating func profiles() throws(LWPDecodingError) -> MotorProfiles {
        MotorProfiles(rawValue: try integer())
    }
}
