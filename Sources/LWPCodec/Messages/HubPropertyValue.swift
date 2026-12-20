import Foundation

/// LWP 3.4.5, Hub Property Payload
public enum HubPropertyValue: Hashable, Sendable {
    /// The hub accepts 1 to 14 bytes; the codec does not check this. SPEC-A22
    case advertisingName(String)
    case button(ButtonState)
    case firmwareVersion(VersionNumber)
    case hardwareVersion(VersionNumber)
    /// Not calibrated in dBm, but higher still means a better signal.
    case rssi(Int8)
    /// 0 to 100 percent.
    case batteryVoltage(percent: UInt8)
    case batteryType(BatteryType)
    case manufacturerName(String)
    case radioFirmwareVersion(String)
    case lwpVersion(LWPVersion)
    case systemTypeID(SystemTypeID)
    /// LWP 2.4, Last Network ID
    case hardwareNetworkID(UInt8)
    case primaryMACAddress(MACAddress)
    /// The spec leaves the format blank; assumed to match the primary address.
    case secondaryMACAddress(MACAddress)
    case hardwareNetworkFamily(UInt8)
    case batteryChargingStatus(BatteryChargingStatus)
    case batteryChargeVoltagePresent(Bool)
    /// 0 to 100 percent.
    case speakerVolume(percent: UInt8)
    case bimVersion(UInt32)
    case remainingChargeTime(seconds: UInt32)
    /// Unscaled, because the spec contradicts itself about the unit. SPEC-B15
    case batteryTemperature(raw: Int16)
    case chargerMaxCurrent(milliamps: UInt16)
    case variantID(UInt8)
    case batteryMillivolts(UInt16)
    case batteryMilliamps(UInt16)
    case unknown(HubProperty, payload: Data)

    init(of property: HubProperty, from reader: inout ByteReader) throws(LWPDecodingError) {
        switch property {
        case .advertisingName: self = .advertisingName(reader.text())
        case .button: self = .button(ButtonState(rawValue: try reader.integer()))
        case .firmwareVersion: self = .firmwareVersion(VersionNumber(rawValue: try reader.integer()))
        case .hardwareVersion: self = .hardwareVersion(VersionNumber(rawValue: try reader.integer()))
        case .rssi: self = .rssi(try reader.integer())
        case .batteryVoltage: self = .batteryVoltage(percent: try reader.integer())
        case .batteryType: self = .batteryType(BatteryType(rawValue: try reader.integer()))
        case .manufacturerName: self = .manufacturerName(reader.text())
        case .radioFirmwareVersion: self = .radioFirmwareVersion(reader.text())
        case .lwpVersion: self = .lwpVersion(LWPVersion(rawValue: try reader.integer()))
        case .systemTypeID: self = .systemTypeID(SystemTypeID(rawValue: try reader.integer()))
        case .hardwareNetworkID: self = .hardwareNetworkID(try reader.integer())
        case .primaryMACAddress: self = .primaryMACAddress(try MACAddress(from: &reader))
        case .secondaryMACAddress: self = .secondaryMACAddress(try MACAddress(from: &reader))
        case .hardwareNetworkFamily: self = .hardwareNetworkFamily(try reader.integer())
        case .batteryChargingStatus:
            self = .batteryChargingStatus(BatteryChargingStatus(rawValue: try reader.integer()))
        case .batteryChargeVoltagePresent: self = .batteryChargeVoltagePresent(try reader.bool())
        case .speakerVolume: self = .speakerVolume(percent: try reader.integer())
        case .bimVersion: self = .bimVersion(try reader.integer())
        case .remainingChargeTime: self = .remainingChargeTime(seconds: try reader.integer())
        case .batteryTemperature: self = .batteryTemperature(raw: try reader.integer())
        case .chargerMaxCurrent: self = .chargerMaxCurrent(milliamps: try reader.integer())
        case .variantID: self = .variantID(try reader.integer())
        case .batteryMillivolts: self = .batteryMillivolts(try reader.integer())
        case .batteryMilliamps: self = .batteryMilliamps(try reader.integer())
        case .unknown: self = .unknown(property, payload: reader.rest())
        }
    }

    public var property: HubProperty {
        switch self {
        case .advertisingName: .advertisingName
        case .button: .button
        case .firmwareVersion: .firmwareVersion
        case .hardwareVersion: .hardwareVersion
        case .rssi: .rssi
        case .batteryVoltage: .batteryVoltage
        case .batteryType: .batteryType
        case .manufacturerName: .manufacturerName
        case .radioFirmwareVersion: .radioFirmwareVersion
        case .lwpVersion: .lwpVersion
        case .systemTypeID: .systemTypeID
        case .hardwareNetworkID: .hardwareNetworkID
        case .primaryMACAddress: .primaryMACAddress
        case .secondaryMACAddress: .secondaryMACAddress
        case .hardwareNetworkFamily: .hardwareNetworkFamily
        case .batteryChargingStatus: .batteryChargingStatus
        case .batteryChargeVoltagePresent: .batteryChargeVoltagePresent
        case .speakerVolume: .speakerVolume
        case .bimVersion: .bimVersion
        case .remainingChargeTime: .remainingChargeTime
        case .batteryTemperature: .batteryTemperature
        case .chargerMaxCurrent: .chargerMaxCurrent
        case .variantID: .variantID
        case .batteryMillivolts: .batteryMillivolts
        case .batteryMilliamps: .batteryMilliamps
        case .unknown(let property, _): property
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .advertisingName(let text), .manufacturerName(let text), .radioFirmwareVersion(let text):
            data.append(contentsOf: text.utf8)
        case .firmwareVersion(let version), .hardwareVersion(let version):
            data.append(integer: version.rawValue)
        case .primaryMACAddress(let address), .secondaryMACAddress(let address):
            data.append(contentsOf: address.bytes)
        case .batteryVoltage(let value), .hardwareNetworkID(let value), .hardwareNetworkFamily(let value),
            .speakerVolume(let value), .variantID(let value):
            data.append(value)
        case .bimVersion(let value), .remainingChargeTime(let value):
            data.append(integer: value)
        case .chargerMaxCurrent(let value), .batteryMillivolts(let value), .batteryMilliamps(let value):
            data.append(integer: value)
        case .button(let state): data.append(state.rawValue)
        case .rssi(let value): data.append(integer: value)
        case .batteryType(let type): data.append(type.rawValue)
        case .lwpVersion(let version): data.append(integer: version.rawValue)
        case .systemTypeID(let id): data.append(id.rawValue)
        case .batteryChargingStatus(let status): data.append(status.rawValue)
        case .batteryChargeVoltagePresent(let present): data.append(present ? 1 : 0)
        case .batteryTemperature(let raw): data.append(integer: raw)
        case .unknown(_, let payload): data.append(payload)
        }
    }
}

/// The spec knows only these two states. The Move Hub also sends 0x02 within a few milliseconds of every `pressed`,
/// however long the button is held. It decodes as `.unknown(2)`; treat everything except `released` as held down.
/// SPEC-A23
public enum ButtonState: OpenEnum {
    case released
    case pressed
    case unknown(UInt8)

    public static let known: [Self] = [.released, .pressed]

    public var rawValue: UInt8 {
        switch self {
        case .released: 0x00
        case .pressed: 0x01
        case .unknown(let rawValue): rawValue
        }
    }
}

public enum BatteryType: OpenEnum {
    case normal
    case rechargeable
    case unknown(UInt8)

    public static let known: [Self] = [.normal, .rechargeable]

    public var rawValue: UInt8 {
        switch self {
        case .normal: 0x00
        case .rechargeable: 0x01
        case .unknown(let rawValue): rawValue
        }
    }
}

public enum BatteryChargingStatus: OpenEnum {
    case charging
    case charged
    case unknown(UInt8)

    public static let known: [Self] = [.charging, .charged]

    public var rawValue: UInt8 {
        switch self {
        case .charging: 0x00
        case .charged: 0x01
        case .unknown(let rawValue): rawValue
        }
    }
}
