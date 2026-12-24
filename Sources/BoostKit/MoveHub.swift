import Foundation
import LWPCodec
import LWPTransport

/// LEGO BOOST Move Hub (17101). Can be connected once; create a new one to connect again.
public final class MoveHub: Sendable {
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

    public convenience init() {
        self.init(connection: HubConnection())
    }

    /// For access to the connection's events. Do not connect it yourself.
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

    public func disconnect() async {
        await session.disconnect()
    }

    /// Ordered by port. Changes when something is plugged in or out.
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
            throw HubError.motorNotFound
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
            throw HubError.deviceNotFound(type)
        }
        return device.port
    }

    /// Asks the hub for the modes of a port. Takes a few seconds for a device with many modes.
    public func describe(_ port: PortID) async throws -> PortDescription {
        try await session.describe(port)
    }
}
