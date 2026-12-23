import LWPCodec

/// The light around the green button. Untested on hardware. SPEC-A31
public struct HubLED: Sendable {
    public let port: PortID
    let session: HubSession

    /// Returns when the hub has accepted the command. `.black` turns the light off.
    public func setColor(_ color: LegoColor) async throws {
        try await session.write(.setLightColor(color.rawValue), on: port)
    }

    /// Returns when the hub has accepted the command.
    public func setColor(red: UInt8, green: UInt8, blue: UInt8) async throws {
        try await session.write(.setLightColor(red: red, green: green, blue: blue), on: port)
    }
}
