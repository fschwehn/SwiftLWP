import LWPCodec

/// Two motors that the hub keeps in step. Behaves like `Motor` in all other respects.
///
/// A command to the pair interrupts commands to its single motors, and the other way round: a command to one motor also
/// stops the other one. SPEC-A7
public struct MotorPair: Sendable {
    /// The virtual port that drives both motors.
    public let port: PortID
    public let portA: PortID
    public let portB: PortID
    let session: HubSession

    // MARK: Without a target

    /// Keeps turning until the next command, slower under load.
    public func start(powerA: Int, powerB: Int) async throws {
        try await perform(.startPowers(checkedPower(powerA), checkedPower(powerB)), needsBrake: true)
    }

    /// Keeps turning until the next command, at regulated speeds.
    public func start(
        speedA: Int, speedB: Int, maxPower: Int = 100, profiles: MotorProfiles = []
    ) async throws {
        try await perform(
            .startSpeeds(
                checkedSpeed(speedA), checkedSpeed(speedB), maxPower: checkedMaxPower(maxPower), profiles: profiles),
            needsBrake: true)
    }

    /// Ends whatever is in progress, whose caller gets `MotorError.interrupted`.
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
    ///   - degrees: From 1 to 10 000 000, as the average of both motors: at speeds 75 and 35, 88 degrees turn motor A
    ///     by 120 and motor B by 56. LWP 3.36
    ///   - speedA: The signs give the directions. One of the speeds may be 0.
    public func run(
        degrees: Int, speedA: Int, speedB: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        guard speedA != 0 || speedB != 0 else { throw MotorError.speedOutOfRange(0) }
        try await run(
            .startSpeedsForDegrees(
                checkedDegrees(degrees, max: 10_000_000), checkedSpeed(speedA), checkedSpeed(speedB),
                maxPower: checkedMaxPower(maxPower), endState: endState, profiles: profiles), start)
    }

    /// - Parameter duration: Up to 32.767 s.
    public func run(
        for duration: Duration, speedA: Int, speedB: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        try await run(
            .startSpeedsForTime(
                milliseconds: checkedMilliseconds(duration), checkedSpeed(speedA), checkedSpeed(speedB),
                maxPower: checkedMaxPower(maxPower), endState: endState, profiles: profiles), start)
    }

    /// The hub slows down the motor with the shorter way, so that both arrive together.
    ///
    /// - Parameter speed: Above 0. The motors find their directions themselves.
    public func go(
        toA positionA: Int, b positionB: Int, speed: Int, maxPower: Int = 100, endState: MotorEndState = .brake,
        profiles: MotorProfiles = [], start: MotorCommandStart = .immediately
    ) async throws {
        try await run(
            .goToPositions(
                checkedPosition(positionA), checkedPosition(positionB), speed: checkedPositiveSpeed(speed),
                maxPower: checkedMaxPower(maxPower), endState: endState, profiles: profiles), start)
    }

    // MARK: Settings

    /// Declares the current position of the pair and of both motors to be this one. Stops the motors. SPEC-B16
    public func resetPosition(to position: Int = 0) async throws {
        try await perform(.presetEncoder(checkedPosition(position)))
    }

    /// Declares the current positions of both motors to be these, and that of the pair to be their average. Stops the
    /// motors. SPEC-B16
    public func resetPositions(a positionA: Int = 0, b positionB: Int = 0) async throws {
        try await perform(.presetEncoders(checkedPosition(positionA), checkedPosition(positionB)))
    }

    /// The time from standstill to full speed, up to 10 s. Used by commands with `profiles: .acceleration`.
    ///
    /// Waits in the hub for the command in progress, so it throws `MotorError.bufferFull` if another one is waiting.
    public func setAccelerationTime(_ duration: Duration) async throws {
        // Profile 0 is the only one known to exist. SPEC-C6
        try await setProfile(
            .setAccelerationTime(milliseconds: checkedMilliseconds(duration, max: 10_000), profile: 0))
    }

    /// The time from full speed to standstill, up to 10 s. Used by commands with `profiles: .deceleration`.
    ///
    /// Waits in the hub for the command in progress, so it throws `MotorError.bufferFull` if another one is waiting.
    public func setDecelerationTime(_ duration: Duration) async throws {
        try await setProfile(
            .setDecelerationTime(milliseconds: checkedMilliseconds(duration, max: 10_000), profile: 0))
    }

    private func perform(_ command: PortOutputCommand.Command, needsBrake: Bool = false) async throws {
        try await session.perform(
            command, on: port, immediately: true, until: .accepted, needsBrake: needsBrake)
    }

    /// Not immediately: the hub would report the command in progress as discarded, although the motor carries on, and
    /// would not say when it is done. SPEC-A29
    private func setProfile(_ command: PortOutputCommand.Command) async throws {
        try await session.perform(command, on: port, immediately: false, until: .accepted, needsBrake: false)
    }

    private func run(_ command: PortOutputCommand.Command, _ start: MotorCommandStart) async throws {
        try await session.perform(
            command, on: port, immediately: start == .immediately, until: .completed, needsBrake: true)
    }
}
