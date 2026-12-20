import Foundation
import LWPCodec

private let versionOne = VersionNumber(rawValue: 0x1000_0000)

let messageVectors: [Vector] =
    attachedIOVectors + propertyVectors + actionAndAlertVectors + errorVectors + portVectors + unknownVectors

private let attachedIOVectors: [Vector] = [
    Vector(
        [0x0F, 0x00, 0x04, 0x32, 0x01, 0x17, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x10],
        .hubAttachedIO(
            .attached(port: 0x32, type: .rgbLight, hardwareRevision: versionOne, softwareRevision: versionOne)),
        .spec("6.6.2")),
    Vector(
        [0x05, 0x00, 0x04, 0x02, 0x00],
        .hubAttachedIO(.detached(port: 0x02)),
        .thirdparty("BoostBLEKit")),
    Vector(
        [0x0F, 0x00, 0x04, 0x01, 0x01, 0x26, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x10],
        .hubAttachedIO(
            .attached(
                port: 0x01, type: .externalMotorWithTacho, hardwareRevision: versionOne, softwareRevision: versionOne)),
        .thirdparty("pylgbst")),
    Vector(
        [0x09, 0x00, 0x04, 0x10, 0x02, 0x27, 0x00, 0x00, 0x01],
        .hubAttachedIO(.attachedVirtual(port: 0x10, type: .internalMotorWithTacho, portA: 0x00, portB: 0x01)),
        .capture("hw1-1-startup")),
    // Not in the spec's list. SPEC-A25
    Vector(
        [0x0F, 0x00, 0x04, 0x46, 0x01, 0x42, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10],
        .hubAttachedIO(
            .attached(
                port: 0x46, type: .unknown(0x42), hardwareRevision: VersionNumber(rawValue: 1),
                softwareRevision: versionOne)),
        .capture("hw1-1-startup")),
    // Both bytes of the type and the order of hardware and software revision
    Vector(
        [0x0F, 0x00, 0x04, 0x03, 0x01, 0x34, 0x12, 0x10, 0x15, 0x37, 0x17, 0x17, 0x00, 0x00, 0x20],
        .hubAttachedIO(
            .attached(
                port: 0x03, type: .unknown(0x1234), hardwareRevision: VersionNumber(rawValue: 0x1737_1510),
                softwareRevision: VersionNumber(rawValue: 0x2000_0017))),
        .derived("3.7.1")),
    Vector(
        [0x06, 0x00, 0x04, 0x03, 0x07, 0xAA],
        .hubAttachedIO(.unknown(port: 0x03, event: 0x07, payload: Data([0xAA]))),
        .derived("3.7.1"), isOpenEnded: true),
]

private func update(
    _ property: UInt8, _ payload: [UInt8], _ value: HubPropertyValue, _ source: Source = .derived("3.4.5"),
    isOpenEnded: Bool = false
) -> Vector {
    Vector(
        [UInt8(5 + payload.count), 0x00, 0x01, property, 0x06] + payload, .hubProperties(.update(value)), source,
        isOpenEnded: isOpenEnded)
}

private let propertyVectors: [Vector] = [
    Vector([0x05, 0x00, 0x01, 0x02, 0x02], .hubProperties(.enableUpdates(.button)), .derived("3.4.4")),
    Vector([0x05, 0x00, 0x01, 0x05, 0x03], .hubProperties(.disableUpdates(.rssi)), .derived("3.4.4")),
    Vector([0x05, 0x00, 0x01, 0x01, 0x04], .hubProperties(.reset(.advertisingName)), .derived("3.4.4")),
    Vector([0x05, 0x00, 0x01, 0x03, 0x05], .hubProperties(.requestUpdate(.firmwareVersion)), .derived("3.4.4")),
    Vector(
        [0x08, 0x00, 0x01, 0x01, 0x01, 0x48, 0x75, 0x62],
        .hubProperties(.set(.advertisingName("Hub"))), .derived("3.4.5"), isOpenEnded: true),
    Vector([0x06, 0x00, 0x01, 0x12, 0x01, 0x32], .hubProperties(.set(.speakerVolume(percent: 50))), .derived("3.4.5")),
    Vector(
        [0x06, 0x00, 0x01, 0x02, 0x09, 0x55],
        .hubProperties(.unknown(.button, operation: 0x09, payload: Data([0x55]))), .derived("3.4.2"),
        isOpenEnded: true),

    Vector(
        [0x12, 0x00, 0x01, 0x01, 0x06] + Array("LEGO Move Hub".utf8),
        .hubProperties(.update(.advertisingName("LEGO Move Hub"))), .capture("hw1-1-startup"), isOpenEnded: true),
    Vector(
        [0x09, 0x00, 0x01, 0x01, 0x01, 0x48, 0xC3, 0xBC, 0x62],
        .hubProperties(.set(.advertisingName("H\u{FC}b"))), .capture("hw1-7-name"), isOpenEnded: true),
    update(0x01, [0x48, 0xC3, 0xBC, 0x62], .advertisingName("H\u{FC}b"), .capture("hw1-7-name"), isOpenEnded: true),
    update(0x02, [0x01], .button(.pressed), .capture("hw1-2-properties")),
    update(0x02, [0x00], .button(.released), .capture("hw1-2-properties")),
    Vector(
        [0x0B, 0x00, 0x01, 0x0D, 0x06, 0x00, 0x16, 0x53, 0xA0, 0xD1, 0xD4],
        .hubProperties(.update(.primaryMACAddress(MACAddress(bytes: [0x00, 0x16, 0x53, 0xA0, 0xD1, 0xD4])!))),
        .thirdparty("pylgbst")),

    update(0x02, [0x02], .button(.unknown(2)), .capture("hw1-2-properties")),
    update(
        0x03, [0x17, 0x00, 0x00, 0x20], .firmwareVersion(VersionNumber(rawValue: 0x2000_0017)),
        .capture("hw1-2-properties")),
    // The four version bytes are the spec's own example
    update(0x03, [0x10, 0x15, 0x37, 0x17], .firmwareVersion(VersionNumber(rawValue: 0x1737_1510)), .derived("3.4.6")),
    update(0x04, [0x00, 0x00, 0x00, 0x10], .hardwareVersion(versionOne)),
    update(0x05, [0xC4], .rssi(-60)),
    update(0x06, [0x64], .batteryVoltage(percent: 100), .capture("hw1-2-properties")),
    update(0x07, [0x00], .batteryType(.normal)),
    update(0x07, [0x01], .batteryType(.rechargeable)),
    update(0x08, Array("LEGO System A/S".utf8), .manufacturerName("LEGO System A/S"), isOpenEnded: true),
    update(
        0x09, Array("7.2c".utf8), .radioFirmwareVersion("7.2c"), .capture("hw1-2-properties"), isOpenEnded: true),
    update(0x0A, [0x00, 0x03], .lwpVersion(LWPVersion(rawValue: 0x0300)), .capture("hw1-2-properties")),
    update(0x0B, [0x40], .systemTypeID(.boostMoveHub)),
    update(0x0C, [0xFB], .hardwareNetworkID(251)),
    update(0x0E, [1, 2, 3, 4, 5, 6], .secondaryMACAddress(MACAddress(bytes: [1, 2, 3, 4, 5, 6])!)),
    update(0x0F, [0x08], .hardwareNetworkFamily(8)),
    update(0x10, [0x00], .batteryChargingStatus(.charging)),
    update(0x10, [0x01], .batteryChargingStatus(.charged)),
    update(0x11, [0x01], .batteryChargeVoltagePresent(true)),
    update(0x12, [0x64], .speakerVolume(percent: 100)),
    update(0x13, [0x78, 0x56, 0x34, 0x12], .bimVersion(0x1234_5678)),
    update(0x14, [0x10, 0x0E, 0x00, 0x00], .remainingChargeTime(seconds: 3600)),
    update(0x15, [0xFE, 0xFF], .batteryTemperature(raw: -2)),
    update(0x16, [0xB8, 0x0B], .chargerMaxCurrent(milliamps: 3000)),
    update(0x17, [0x02], .variantID(2)),
    update(0x18, [0x28, 0x23], .batteryMillivolts(9000)),
    update(0x19, [0x2C, 0x01], .batteryMilliamps(300)),
    update(0x7E, [0x01, 0x02], .unknown(.unknown(0x7E), payload: Data([0x01, 0x02])), isOpenEnded: true),
]

private let actionAndAlertVectors: [Vector] = [
    Vector([0x04, 0x00, 0x02, 0x01], .hubAction(.switchOffHub), .derived("3.5.2")),
    Vector([0x04, 0x00, 0x02, 0x02], .hubAction(.disconnect), .derived("3.5.2")),
    Vector([0x04, 0x00, 0x02, 0x30], .hubAction(.hubWillSwitchOff), .capture("hw1-5-silent")),
    Vector([0x04, 0x00, 0x02, 0x31], .hubAction(.hubWillDisconnect), .capture("hw1-5-silent")),
    Vector([0x04, 0x00, 0x02, 0x2F], .hubAction(.unknown(0x2F)), .derived("3.5.2")),

    Vector([0x05, 0x00, 0x03, 0x01, 0x01], .hubAlert(.enableUpdates(.lowVoltage)), .derived("3.6.1")),
    Vector([0x05, 0x00, 0x03, 0x02, 0x02], .hubAlert(.disableUpdates(.highCurrent)), .derived("3.6.1")),
    Vector([0x05, 0x00, 0x03, 0x04, 0x03], .hubAlert(.requestUpdate(.overPowerCondition)), .derived("3.6.1")),
    Vector([0x06, 0x00, 0x03, 0x01, 0x04, 0xFF], .hubAlert(.update(.lowVoltage, .alert)), .thirdparty("pylgbst")),
    Vector([0x06, 0x00, 0x03, 0x03, 0x04, 0x00], .hubAlert(.update(.lowSignalStrength, .ok)), .derived("3.6.4")),
    Vector(
        [0x05, 0x00, 0x03, 0x01, 0x09], .hubAlert(.unknown(.lowVoltage, operation: 0x09, payload: Data())),
        .derived("3.6.1")),
]

private let errorVectors: [Vector] = [
    Vector(
        [0x05, 0x00, 0x05, 0x61, 0x05],
        .genericError(GenericError(command: .virtualPortSetup, code: .commandNotRecognized)),
        .capture("hw1-4-probes")),
    Vector(
        [0x05, 0x00, 0x05, 0x81, 0x06],
        .genericError(GenericError(command: .portOutputCommand, code: .invalidUse)), .derived("3.8.1")),
    Vector(
        [0x05, 0x00, 0x05, 0x99, 0x05],
        .genericError(GenericError(command: .unknown(0x99), code: .commandNotRecognized)), .derived("3.8.1")),
]

private let unknownVectors: [Vector] = [
    // StartPower: the second complete frame in the spec, with port 0x00 and power 0x32 filled in for its
    // variables. Gets a type of its own in M4.
    Vector(
        [0x08, 0x00, 0x81, 0x00, 0x00, 0x51, 0x00, 0x32],
        .unknown(type: .portOutputCommand, payload: Data([0x00, 0x00, 0x51, 0x00, 0x32])),
        .spec("6.6.2"), isOpenEnded: true),
    Vector([0x03, 0x00, 0x77], .unknown(type: .unknown(0x77), payload: Data()), .derived("3.1")),
]
