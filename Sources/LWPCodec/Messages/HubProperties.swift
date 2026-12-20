import Foundation

/// LWP 3.4, Hub Properties
///
/// Which operations a property supports (LWP 3.4.1) is not checked: the table has gaps. SPEC-B12
public enum HubProperties: Hashable, Sendable {
    case set(HubPropertyValue)
    case enableUpdates(HubProperty)
    case disableUpdates(HubProperty)
    case reset(HubProperty)
    case requestUpdate(HubProperty)
    case update(HubPropertyValue)
    case unknown(HubProperty, operation: UInt8, payload: Data)

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let property = HubProperty(rawValue: try reader.integer())
        let operation = try reader.integer(UInt8.self)
        switch operation {
        case 0x01: self = .set(try HubPropertyValue(of: property, from: &reader))
        case 0x02: self = .enableUpdates(property)
        case 0x03: self = .disableUpdates(property)
        case 0x04: self = .reset(property)
        case 0x05: self = .requestUpdate(property)
        case 0x06: self = .update(try HubPropertyValue(of: property, from: &reader))
        default: self = .unknown(property, operation: operation, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .set(let value):
            data.append(contentsOf: [value.property.rawValue, 0x01])
            value.encode(to: &data)
        case .enableUpdates(let property): data.append(contentsOf: [property.rawValue, 0x02])
        case .disableUpdates(let property): data.append(contentsOf: [property.rawValue, 0x03])
        case .reset(let property): data.append(contentsOf: [property.rawValue, 0x04])
        case .requestUpdate(let property): data.append(contentsOf: [property.rawValue, 0x05])
        case .update(let value):
            data.append(contentsOf: [value.property.rawValue, 0x06])
            value.encode(to: &data)
        case .unknown(let property, let operation, let payload):
            data.append(contentsOf: [property.rawValue, operation])
            data.append(payload)
        }
    }
}

/// LWP 3.4.3, Hub Property Reference. From `batteryChargingStatus` on new in LWP 3.1.00. SPEC-A19
public enum HubProperty: OpenEnum {
    case advertisingName
    case button
    case firmwareVersion
    case hardwareVersion
    case rssi
    /// In percent, despite its name.
    case batteryVoltage
    case batteryType
    case manufacturerName
    case radioFirmwareVersion
    case lwpVersion
    case systemTypeID
    case hardwareNetworkID
    case primaryMACAddress
    case secondaryMACAddress
    case hardwareNetworkFamily
    case batteryChargingStatus
    case batteryChargeVoltagePresent
    case speakerVolume
    case bimVersion
    case remainingChargeTime
    case batteryTemperature
    case chargerMaxCurrent
    case variantID
    case batteryMillivolts
    case batteryMilliamps
    case unknown(UInt8)

    public static let known: [Self] = [
        .advertisingName, .button, .firmwareVersion, .hardwareVersion, .rssi, .batteryVoltage, .batteryType,
        .manufacturerName, .radioFirmwareVersion, .lwpVersion, .systemTypeID, .hardwareNetworkID,
        .primaryMACAddress, .secondaryMACAddress, .hardwareNetworkFamily, .batteryChargingStatus,
        .batteryChargeVoltagePresent, .speakerVolume, .bimVersion, .remainingChargeTime, .batteryTemperature,
        .chargerMaxCurrent, .variantID, .batteryMillivolts, .batteryMilliamps,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .advertisingName: 0x01
        case .button: 0x02
        case .firmwareVersion: 0x03
        case .hardwareVersion: 0x04
        case .rssi: 0x05
        case .batteryVoltage: 0x06
        case .batteryType: 0x07
        case .manufacturerName: 0x08
        case .radioFirmwareVersion: 0x09
        case .lwpVersion: 0x0A
        case .systemTypeID: 0x0B
        case .hardwareNetworkID: 0x0C
        case .primaryMACAddress: 0x0D
        case .secondaryMACAddress: 0x0E
        case .hardwareNetworkFamily: 0x0F
        case .batteryChargingStatus: 0x10
        case .batteryChargeVoltagePresent: 0x11
        case .speakerVolume: 0x12
        case .bimVersion: 0x13
        case .remainingChargeTime: 0x14
        case .batteryTemperature: 0x15
        case .chargerMaxCurrent: 0x16
        case .variantID: 0x17
        case .batteryMillivolts: 0x18
        case .batteryMilliamps: 0x19
        case .unknown(let rawValue): rawValue
        }
    }
}
