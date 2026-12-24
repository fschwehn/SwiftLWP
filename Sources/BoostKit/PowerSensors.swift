import LWPCodec

/// Measures the voltage of the batteries.
public struct VoltageSensor: Sendable {
    public let port: PortID
    let session: HubSession

    /// The current value, at most 9600. SPEC-C4
    public func millivolts() async throws -> Double {
        try await session.value(of: Self.mode, on: port)
    }

    /// "VLT S" would react faster, but also to short peaks. SPEC-C11
    static let mode = SensorMode(name: "VLT L", dataSetCount: 1) { values, mode in mode.siValue(fromRaw: values[0]) }
}

/// Measures how much current the hub and everything attached to it draw.
public struct CurrentSensor: Sendable {
    public let port: PortID
    let session: HubSession

    /// The current value, at most 2444. SPEC-C4
    public func milliamps() async throws -> Double {
        try await session.value(of: Self.mode, on: port)
    }

    /// "CUR S" would react faster, but also to short peaks. SPEC-C11
    static let mode = SensorMode(name: "CUR L", dataSetCount: 1) { values, mode in mode.siValue(fromRaw: values[0]) }
}
