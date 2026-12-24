import LWPCodec

/// The tilt sensor inside the hub.
///
/// `angles`, `directions`, `orientations` and `impactCounts` return streams that start with the current value. If you
/// are slower than the sensor, you get only the latest one. The sensor can measure only one thing at a time, so calling
/// a different method ends the streams of the previous one with `SensorError.interrupted`. This includes the methods
/// that change settings, except `resetImpactCount`.
public struct TiltSensor: Sendable {
    /// In degrees, from -90 to 90. Both are 0 when the hub lies flat.
    public struct Angles: Hashable, Sendable {
        public var x: Int
        public var y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }
    }

    public let port: PortID
    let session: HubSession

    // MARK: Measuring

    public func angles() async throws -> AsyncThrowingStream<Angles, any Error> {
        try await session.values(of: Self.anglesMode, on: port)
    }

    /// Which side of the hub is lower, if any. A hub that rests on one of its sides may count as level; use
    /// `orientations` for that. SPEC-A32
    public func directions() async throws -> AsyncThrowingStream<TiltDirection, any Error> {
        try await session.values(of: Self.directionMode, on: port)
    }

    /// Which side of the hub is at the bottom.
    public func orientations() async throws -> AsyncThrowingStream<HubOrientation, any Error> {
        try await session.values(of: Self.orientationMode, on: port)
    }

    /// How many bumps the hub has felt.
    public func impactCounts() async throws -> AsyncThrowingStream<Int, any Error> {
        try await session.values(of: Self.impactMode, on: port)
    }

    // MARK: Settings

    /// - Parameter count: From 0 to 2 147 483 647.
    public func resetImpactCount(to count: Int = 0) async throws {
        guard count >= 0, let value = Int32(exactly: count) else { throw SensorError.countOutOfRange(count) }
        // Works in every mode, so no stream has to end. SPEC-A33
        try await session.perform(
            .presetImpactCount(value), on: port, immediately: true, until: .accepted, needsBrake: false)
    }

    /// Declares which side is normally at the bottom. The hub's own default is `.bottom`.
    ///
    /// `angles` and `directions` are relative to it, `orientations` are not. Only `.bottom` has been tested. SPEC-A33
    public func setNormalOrientation(_ orientation: HubOrientation) async throws {
        try await session.write(.setTiltOrientation(orientation.rawValue), on: port)
    }

    /// Declares the side that is at the bottom now to be the normal one, for `angles` and `directions`. SPEC-A33
    public func useCurrentOrientationAsNormal() async throws {
        try await session.write(.setTiltOrientation(6), on: port)
    }

    /// The hub starts with a threshold of 127 and 200 ms, and returns to them when it is turned off. SPEC-A33
    ///
    /// - Parameters:
    ///   - threshold: How strong a bump has to be, from 0 to 127. The unit is not known.
    ///   - holdoff: The shortest time between two bumps, from 10 ms to 1.27 s, in steps of 10 ms.
    public func setImpactDetection(threshold: Int, holdoff: Duration) async throws {
        guard threshold >= 0, let threshold8 = Int8(exactly: threshold) else {
            throw SensorError.thresholdOutOfRange(threshold)
        }
        let steps = (holdoff / .milliseconds(10)).rounded()
        guard steps >= 1, let holdoff8 = Int8(exactly: steps) else { throw SensorError.holdoffOutOfRange(holdoff) }
        try await session.write(.setImpactDetection(threshold: threshold8, holdoff: holdoff8), on: port)
    }

    static let anglesMode = SensorMode(name: "ANGLE", dataSetCount: 2) { values, _ in
        Angles(x: integer(values[0]), y: integer(values[1]))
    }
    static let directionMode = SensorMode(name: "TILT", dataSetCount: 1) { values, _ in
        TiltDirection(rawValue: UInt8(clamping: integer(values[0])))
    }
    static let orientationMode = SensorMode(name: "ORINT", dataSetCount: 1) { values, _ in
        HubOrientation(rawValue: UInt8(clamping: integer(values[0])))
    }
    static let impactMode = SensorMode(name: "IMPCT", dataSetCount: 1) { values, _ in integer(values[0]) }
}

/// The side of the hub that is lower than the others. Named like those of `HubOrientation`. SPEC-A32
public enum TiltDirection: OpenEnum {
    case level
    /// The end with motors A and B. `y` is negative.
    case front
    /// The end away from the motors. `y` is positive.
    case back
    /// The side of motor A. `x` is negative.
    case left
    /// The side of motor B. `x` is positive.
    case right
    case unknown(UInt8)

    public static let known: [Self] = [.level, .front, .back, .left, .right]

    public var rawValue: UInt8 {
        switch self {
        case .level: 0
        case .back: 3
        case .left: 5
        case .right: 7
        case .front: 9
        case .unknown(let rawValue): rawValue
        }
    }
}

/// The side of the hub that is at the bottom. Names from LWP 3.32.17. SPEC-A32
public enum HubOrientation: OpenEnum {
    /// The batteries.
    case bottom
    /// The end with motors A and B.
    case front
    /// The end away from the motors.
    case back
    /// The side of motor A.
    case left
    /// The side of motor B.
    case right
    /// The button.
    case top
    case unknown(UInt8)

    public static let known: [Self] = [.bottom, .front, .back, .left, .right, .top]

    public var rawValue: UInt8 {
        switch self {
        case .bottom: 0
        case .front: 1
        case .back: 2
        case .left: 3
        case .right: 4
        case .top: 5
        case .unknown(let rawValue): rawValue
        }
    }
}
