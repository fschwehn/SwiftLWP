import LWPCodec

/// The Color & Distance Sensor (88007), plugged into port C or D.
///
/// Every method returns a stream that starts with the current value. If you are slower than the sensor, you get only
/// the latest one. The sensor can measure only one thing at a time, so calling a different method ends the streams of
/// the previous one with `SensorError.interrupted`. Calling the same method again is fine.
public struct ColorDistanceSensor: Sendable {
    public struct Reading: Hashable, Sendable {
        /// Nil if the sensor does not recognize one. Works only for objects that are closer than about 2 cm.
        public var color: LegoColor?
        /// From 0 (closest) to 10 (nothing in range). The unit is not known. SPEC-C2
        public var distance: Int

        public init(color: LegoColor?, distance: Int) {
            self.color = color
            self.distance = distance
        }
    }

    /// Without a unit, from 0 to 1023.
    public struct Components: Hashable, Sendable {
        public var red: Int
        public var green: Int
        public var blue: Int

        public init(red: Int, green: Int, blue: Int) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public let port: PortID
    let session: HubSession

    /// Colour and distance together.
    ///
    /// The first reading may be wrong if the sensor was measuring something else before; the next one follows at once.
    /// SPEC-C2
    ///
    /// Not from the modes COLOR and PROX, because the Move Hub garbles them when they are combined. SPEC-A15
    public func readings() async throws -> AsyncThrowingStream<Reading, any Error> {
        try await session.values(of: Self.readingMode, on: port)
    }

    /// How much of its own light the sensor gets back, in percent.
    public func reflectedLight() async throws -> AsyncThrowingStream<Int, any Error> {
        try await session.values(of: Self.reflectedLightMode, on: port)
    }

    /// The brightness of the surroundings, in percent.
    public func ambientLight() async throws -> AsyncThrowingStream<Int, any Error> {
        try await session.values(of: Self.ambientLightMode, on: port)
    }

    /// The colour as the sensor sees it, for telling apart more than the colours that it knows.
    public func colorComponents() async throws -> AsyncThrowingStream<Components, any Error> {
        try await session.values(of: Self.componentsMode, on: port)
    }

    /// Colour, distance, always 0xFF, and a value whose meaning is unknown. SPEC-C2
    static let readingMode = SensorMode(name: "SPEC 1", dataSetCount: 4) { values, _ in
        let color = UInt8(clamping: integer(values[0]))
        return Reading(color: color == 0xFF ? nil : LegoColor(rawValue: color), distance: integer(values[1]))
    }
    static let reflectedLightMode = SensorMode(name: "REFLT", dataSetCount: 1) { values, _ in integer(values[0]) }
    static let ambientLightMode = SensorMode(name: "AMBI", dataSetCount: 1) { values, _ in integer(values[0]) }
    static let componentsMode = SensorMode(name: "RGB I", dataSetCount: 3) { values, _ in
        Components(red: integer(values[0]), green: integer(values[1]), blue: integer(values[2]))
    }
}
