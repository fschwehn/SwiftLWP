import Foundation
import LWPCodec
import LWPTransport

/// LEGO BOOST Move Hub (17101). Can be connected once; create a new one to connect again.
///
/// If the connection is lost by accident, it is restored by itself, for up to a minute. The hub turns itself off after
/// about 10 seconds without a connection; pressing its button within the minute is enough then. SPEC-A35
///
/// - Calls that were waiting for the hub throw `HubError.connectionLost`. New ones throw `HubError.notConnected` until
///   the connection is back. **No command is repeated.**
/// - The hub stops a motor when the connection ends. To be safe, motors whose commands were cut off are also braked
///   after reconnecting. SPEC-A34
/// - Streams of sensors and of the button pause and go on with the current value. If that sensor has been unplugged
///   meanwhile, its streams end with `HubError.nothingAttached`.
///
/// If the hub was switched off, or does not come back in time, everything ends with `HubError.connectionLost`.
public final class MoveHub: Sendable {
    /// The connection as far as callers are concerned. For details, see the events of `HubConnection`.
    public enum ConnectionState: Hashable, Sendable {
        /// Not connected yet, or not any more.
        case disconnected
        case connecting
        case connected
        /// The connection was lost and is being restored.
        case reconnecting
    }

    /// What the hub tells about itself. LWP 3.4
    public struct Information: Hashable, Sendable {
        public var name: String
        public var firmwareVersion: VersionNumber
        public var hardwareVersion: VersionNumber
        public var radioFirmwareVersion: String
        public var lwpVersion: LWPVersion
        public var manufacturer: String
        public var macAddress: MACAddress
        /// 0 to 100 percent.
        public var batteryLevel: UInt8
    }

    private let session: HubSession

    /// - Parameter reconnect: How to restore a lost connection. Nil to end everything instead.
    public convenience init(reconnect: ReconnectPolicy? = ReconnectPolicy()) {
        self.init(connection: HubConnection(reconnect: reconnect))
    }

    /// For access to the connection's events. Do not connect it yourself. Lost connections are restored only if the
    /// connection was created with a `ReconnectPolicy`.
    public init(connection: HubConnection) {
        session = HubSession(link: connection)
    }

    init(session: HubSession) {
        self.session = session
    }

    /// Waits for a hub to advertise itself (press its green button) and connects to it.
    ///
    /// - Parameters:
    ///   - id: The hub to connect to, or nil for the first Move Hub.
    ///   - timeout: For the search and the connection together.
    public func connect(to id: UUID? = nil, timeout: Duration = .seconds(30)) async throws {
        _ = try await session.connect(to: id, timeout: timeout)
    }

    /// Waits until motors whose commands were cancelled have been braked. The hub stops a motor that is still turning
    /// when the connection ends (SPEC-A34), and turns itself off about 10 seconds later.
    public func disconnect() async {
        await session.disconnect()
    }

    public var connectionState: ConnectionState {
        get async { await session.connectionState }
    }

    /// From the current state on. Ends after the final `disconnected`.
    public func connectionStates() async -> AsyncStream<ConnectionState> {
        await session.connectionStates()
    }

    /// Ordered by port. Changes when something is plugged in or out. Empty without a connection.
    public var attachedDevices: [AttachedDevice] {
        get async { await session.devices.values.sorted { $0.port.rawValue < $1.port.rawValue } }
    }

    public func information() async throws -> Information {
        func value<T>(of property: HubProperty, _ extract: (HubPropertyValue) -> T?) async throws -> T {
            guard let value = try await session.property(property).flatMap(extract) else {
                throw HubError.timedOut(.hubProperties)
            }
            return value
        }
        return Information(
            name: try await value(of: .advertisingName) { if case .advertisingName(let v) = $0 { v } else { nil } },
            firmwareVersion: try await value(of: .firmwareVersion) {
                if case .firmwareVersion(let v) = $0 { v } else { nil }
            },
            hardwareVersion: try await value(of: .hardwareVersion) {
                if case .hardwareVersion(let v) = $0 { v } else { nil }
            },
            radioFirmwareVersion: try await value(of: .radioFirmwareVersion) {
                if case .radioFirmwareVersion(let v) = $0 { v } else { nil }
            },
            lwpVersion: try await value(of: .lwpVersion) { if case .lwpVersion(let v) = $0 { v } else { nil } },
            manufacturer: try await value(of: .manufacturerName) {
                if case .manufacturerName(let v) = $0 { v } else { nil }
            },
            macAddress: try await value(of: .primaryMACAddress) {
                if case .primaryMACAddress(let v) = $0 { v } else { nil }
            },
            batteryLevel: try await value(of: .batteryVoltage) {
                if case .batteryVoltage(let v) = $0 { v } else { nil }
            })
    }

    // MARK: Motors

    /// The first of the two built-in motors.
    public var motorA: Motor {
        get async throws { Motor(port: try await motorsAB.portA, session: session) }
    }

    public var motorB: Motor {
        get async throws { Motor(port: try await motorsAB.portB, session: session) }
    }

    /// Both built-in motors, synchronized.
    ///
    /// Found through the virtual port, which names its motors. Port numbers differ between firmwares. SPEC-A9
    public var motorsAB: MotorPair {
        get async throws {
            for device in await attachedDevices where device.type == .internalMotorWithTacho {
                if case .virtual(let portA, let portB) = device.kind {
                    return MotorPair(port: device.port, portA: portA, portB: portB, session: session)
                }
            }
            throw await session.missing(.motorNotFound)
        }
    }

    /// The motors plugged into ports C and D, in this order. May be empty.
    public var externalMotors: [Motor] {
        get async {
            await attachedDevices.filter { $0.type == .externalMotorWithTacho }.map {
                Motor(port: $0.port, session: session)
            }
        }
    }

    // MARK: Sensors and light

    /// The light around the green button.
    public var led: HubLED {
        get async throws { HubLED(port: try await port(of: .rgbLight), session: session) }
    }

    /// Built into the hub.
    public var tiltSensor: TiltSensor {
        get async throws { TiltSensor(port: try await port(of: .internalTilt), session: session) }
    }

    public var voltageSensor: VoltageSensor {
        get async throws { VoltageSensor(port: try await port(of: .voltage), session: session) }
    }

    public var currentSensor: CurrentSensor {
        get async throws { CurrentSensor(port: try await port(of: .current), session: session) }
    }

    /// The sensors plugged into ports C and D, in this order. May be empty.
    public var colorDistanceSensors: [ColorDistanceSensor] {
        get async {
            await attachedDevices.filter { $0.type == .visionSensor }.map {
                ColorDistanceSensor(port: $0.port, session: session)
            }
        }
    }

    /// Whether the green button is pressed, from the current state on.
    ///
    /// Holding it for several seconds turns the hub off.
    public func buttonStates() async throws -> AsyncThrowingStream<Bool, any Error> {
        try await session.buttonStates()
    }

    /// For devices that are built in once. Port numbers differ between firmwares. SPEC-A9
    private func port(of type: IOType) async throws -> PortID {
        guard let device = await attachedDevices.first(where: { $0.type == type }) else {
            throw await session.missing(.deviceNotFound(type))
        }
        return device.port
    }

    /// Asks the hub for the modes of a port. Takes a few seconds for a device with many modes.
    public func describe(_ port: PortID) async throws -> PortDescription {
        try await session.describe(port)
    }
}
