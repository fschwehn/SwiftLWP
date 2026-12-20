/// LWP 3.7.2, Port ID. Assigned by the hub and announced through Hub Attached I/O.
public struct PortID: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

extension PortID: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: UInt8) {
        self.init(rawValue: value)
    }
}

extension PortID: CustomStringConvertible {
    public var description: String { "0x" + hex(rawValue, digits: 2) }
}

/// LWP 2.2, System Type and Device Number: `SSS DDDDD`
public struct SystemTypeID: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public var systemType: UInt8 { rawValue >> 5 }
    public var deviceNumber: UInt8 { rawValue & 0x1F }

    public static let boostMoveHub = SystemTypeID(rawValue: 0b010_00000)
}

extension SystemTypeID: CustomStringConvertible {
    public var description: String { "0x" + hex(rawValue, digits: 2) }
}

/// Transmitted in big-endian order. LWP 3.4.5, note G
public struct MACAddress: Hashable, Sendable {
    /// Six bytes, most significant first.
    public let bytes: [UInt8]

    public init?(bytes: [UInt8]) {
        guard bytes.count == 6 else { return nil }
        self.bytes = bytes
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        bytes = try reader.bytes(6)
    }
}

extension MACAddress: CustomStringConvertible {
    public var description: String {
        bytes.map { hex($0, digits: 2) }.joined(separator: ":")
    }
}

/// LWP 3.7.4, IO Type ID. The spec calls its own list incomplete.
public enum IOType: OpenEnum {
    case motor
    case systemTrainMotor
    case button
    /// Missing from the current spec, but listed in the 2019 revision.
    case ledLight
    case voltage
    case current
    case piezoTone
    case rgbLight
    case externalTiltSensor
    case motionSensor
    /// Sold as the Color & Distance Sensor.
    case visionSensor
    case externalMotorWithTacho
    case internalMotorWithTacho
    case internalTilt
    case unknown(UInt16)

    public static let known: [Self] = [
        .motor, .systemTrainMotor, .button, .ledLight, .voltage, .current, .piezoTone, .rgbLight,
        .externalTiltSensor, .motionSensor, .visionSensor, .externalMotorWithTacho, .internalMotorWithTacho,
        .internalTilt,
    ]

    public var rawValue: UInt16 {
        switch self {
        case .motor: 0x0001
        case .systemTrainMotor: 0x0002
        case .button: 0x0005
        case .ledLight: 0x0008
        case .voltage: 0x0014
        case .current: 0x0015
        case .piezoTone: 0x0016
        case .rgbLight: 0x0017
        case .externalTiltSensor: 0x0022
        case .motionSensor: 0x0023
        case .visionSensor: 0x0025
        case .externalMotorWithTacho: 0x0026
        case .internalMotorWithTacho: 0x0027
        case .internalTilt: 0x0028
        case .unknown(let rawValue): rawValue
        }
    }
}
