import Foundation

/// LWP 3.6, Hub Alerts. The payload is upstream only. SPEC-B1
public enum HubAlert: Hashable, Sendable {
    case enableUpdates(AlertType)
    case disableUpdates(AlertType)
    case requestUpdate(AlertType)
    case update(AlertType, AlertStatus)
    case unknown(AlertType, operation: UInt8, payload: Data)

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let type = AlertType(rawValue: try reader.integer())
        let operation = try reader.integer(UInt8.self)
        switch operation {
        case 0x01: self = .enableUpdates(type)
        case 0x02: self = .disableUpdates(type)
        case 0x03: self = .requestUpdate(type)
        case 0x04: self = .update(type, AlertStatus(rawValue: try reader.integer()))
        default: self = .unknown(type, operation: operation, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .enableUpdates(let type): data.append(contentsOf: [type.rawValue, 0x01])
        case .disableUpdates(let type): data.append(contentsOf: [type.rawValue, 0x02])
        case .requestUpdate(let type): data.append(contentsOf: [type.rawValue, 0x03])
        case .update(let type, let status): data.append(contentsOf: [type.rawValue, 0x04, status.rawValue])
        case .unknown(let type, let operation, let payload):
            data.append(contentsOf: [type.rawValue, operation])
            data.append(payload)
        }
    }
}

/// LWP 3.6.2, Alert type. From `gyroBusy` on new in LWP 3.1.00. SPEC-A19
public enum AlertType: OpenEnum {
    case lowVoltage
    case highCurrent
    case lowSignalStrength
    case overPowerCondition
    case gyroBusy
    case badRechargeableBattery
    case highTemperature
    case unknown(UInt8)

    public static let known: [Self] = [
        .lowVoltage, .highCurrent, .lowSignalStrength, .overPowerCondition, .gyroBusy, .badRechargeableBattery,
        .highTemperature,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .lowVoltage: 0x01
        case .highCurrent: 0x02
        case .lowSignalStrength: 0x03
        case .overPowerCondition: 0x04
        case .gyroBusy: 0x05
        case .badRechargeableBattery: 0x06
        case .highTemperature: 0x07
        case .unknown(let rawValue): rawValue
        }
    }
}

/// LWP 3.6.4, Alert Payload
public enum AlertStatus: OpenEnum {
    case ok
    case alert
    case unknown(UInt8)

    public static let known: [Self] = [.ok, .alert]

    public var rawValue: UInt8 {
        switch self {
        case .ok: 0x00
        case .alert: 0xFF
        case .unknown(let rawValue): rawValue
        }
    }
}
