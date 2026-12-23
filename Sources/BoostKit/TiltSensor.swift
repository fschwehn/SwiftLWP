import LWPCodec

/// The tilt sensor inside the hub.
///
/// `angles`, `directions`, `orientations` and `impactCounts` return streams that start with the current value. If you
/// are slower than the sensor, you get only the latest one. The sensor can measure only one thing at a time, so calling
/// a different method ends the streams of the previous one with `SensorError.interrupted`. This includes the methods
/// that change settings, except that `resetImpactCount` leaves `impactCounts` alone.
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

    /// In which direction the hub is tilted, if at all.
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

    // MARK: Settings. Untested on hardware. SPEC-A33

    /// - Parameter count: From 0 to 2 147 483 647.
    public func resetImpactCount(to count: Int = 0) async throws {
        guard count >= 0, let value = Int32(exactly: count) else { throw SensorError.countOutOfRange(count) }
        try await session.write(.presetImpactCount(value), on: port)
    }

    /// Declares which side is normally at the bottom. The hub's own default is `.bottom`.
    public func setNormalOrientation(_ orientation: HubOrientation) async throws {
        try await session.write(.setTiltOrientation(orientation.rawValue), on: port)
    }

    /// Declares the side that is at the bottom now to be the normal one.
    public func useCurrentOrientationAsNormal() async throws {
        try await session.write(.setTiltOrientation(6), on: port)
    }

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

/// The numbers and their relation to `TiltSensor.Angles` come from HW-2. The names are those of pylgbst; which edge of
/// the hub they refer to is still to be checked. SPEC-A32
public enum TiltDirection: OpenEnum {
    case level
    /// `y` is positive.
    case down
    /// `x` is negative.
    case left
    /// `x` is positive.
    case right
    /// `y` is negative.
    case up
    case unknown(UInt8)

    public static let known: [Self] = [.level, .down, .left, .right, .up]

    public var rawValue: UInt8 {
        switch self {
        case .level: 0
        case .down: 3
        case .left: 5
        case .right: 7
        case .up: 9
        case .unknown(let rawValue): rawValue
        }
    }
}

/// The side of the hub that is at the bottom. Names from LWP 3.32.17; the sensor is assumed to report the same numbers.
/// SPEC-A32
public enum HubOrientation: OpenEnum {
    case bottom
    case front
    case back
    case left
    case right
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
