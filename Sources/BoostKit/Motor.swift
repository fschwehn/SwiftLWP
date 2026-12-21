import LWPCodec

/// A motor with a position sensor, built into the hub or plugged in.
///
/// Speeds and powers are in percent. Positive values turn clockwise.
///
/// - `run` and `go` return when the hub reports that the target has been reached. They throw
///   `MotorError.interrupted` if another command takes over or the motor is stalled. Cancelling the task brakes the
///   motor.
/// - The other methods return as soon as the hub has accepted the command.
///
/// No command is ever repeated automatically.
public struct Motor: Sendable {
    public let port: PortID
    let session: HubSession

    // MARK: Without a target

    /// Keeps turning until the next command, slower under load.
    public func start(power: Int) async throws {
        try await perform(.startPower(checkedPower(power)), needsBrake: true)
    }

    /// Keeps turning until the next command, at a regulated speed.
    public func start(speed: Int, maxPower: Int = 100, profiles: MotorProfiles = []) async throws {
        try await perform(
            .startSpeed(checkedSpeed(speed), maxPower: checkedMaxPower(maxPower), profiles: profiles),
            needsBrake: true)
    }

    public func stop(_ endState: MotorEndState = .brake) async throws {
        switch endState {
        case .float: try await perform(.startPower(.float))
        // Speed 0 means "hold". LWP 3.32.5
        case .hold: try await perform(.startSpeed(0, maxPower: 100, profiles: []))
        case .brake, .unknown: try await perform(.startPower(.brake))
        }
    }

    // MARK: With a target

    /// - Parameters:
    ///   - degrees: At least 1. The sign of the speed gives the direction.
    ///   - speed: Not 0.
    public func run(
        degrees: Int, speed: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        try await run(
            .startSpeedForDegrees(
                checkedDegrees(degrees, max: Int(Int32.max)), speed: checkedMovingSpeed(speed),
                maxPower: checkedMaxPower(maxPower), endState: endState, profiles: profiles), start)
    }

    /// - Parameter duration: Up to 32.767 s.
    public func run(
        for duration: Duration, speed: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        try await run(
            .startSpeedForTime(
                milliseconds: checkedMilliseconds(duration), speed: checkedSpeed(speed),
                maxPower: checkedMaxPower(maxPower), endState: endState, profiles: profiles), start)
    }

    /// Turns to a position, in degrees from where the motor was when the hub was switched on, or from the last
    /// `resetPosition`. SPEC-B10
    ///
    /// - Parameter speed: Above 0. The motor finds the direction itself.
    public func go(
        to position: Int, speed: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        try await run(
            .goToPosition(
                checkedPosition(position), speed: checkedPositiveSpeed(speed), maxPower: checkedMaxPower(maxPower),
                endState: endState, profiles: profiles), start)
    }

    // MARK: Settings

    /// Declares the current position to be this one. Stops the motor.
    public func resetPosition(to position: Int = 0) async throws {
        try await perform(.presetEncoder(checkedPosition(position)))
    }

    /// The time from standstill to full speed, up to 10 s. Used by commands with `profiles: .acceleration`.
    public func setAccelerationTime(_ duration: Duration) async throws {
        // Profile 0 is the only one known to exist. SPEC-C6
        try await perform(
            .setAccelerationTime(milliseconds: checkedMilliseconds(duration, max: 10_000), profile: 0))
    }

    /// The time from full speed to standstill, up to 10 s. Used by commands with `profiles: .deceleration`.
    public func setDecelerationTime(_ duration: Duration) async throws {
        try await perform(
            .setDecelerationTime(milliseconds: checkedMilliseconds(duration, max: 10_000), profile: 0))
    }

    private func perform(_ command: PortOutputCommand.Command, needsBrake: Bool = false) async throws {
        try await session.perform(
            command, on: port, immediately: true, until: .accepted, needsBrake: needsBrake)
    }

    private func run(_ command: PortOutputCommand.Command, _ start: MotorCommandStart) async throws {
        try await session.perform(
            command, on: port, immediately: start == .immediately, until: .completed, needsBrake: true)
    }
}
