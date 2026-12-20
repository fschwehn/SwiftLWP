import Foundation
import LWPCodec

let portVectors: [Vector] = requestVectors + informationVectors + inputFormatVectors + valueVectors

private let requestVectors: [Vector] = [
    Vector(
        [0x05, 0x00, 0x21, 0x00, 0x01],
        .portInformationRequest(PortInformationRequest(port: 0x00, type: .modeInfo)), .derived("3.20.1")),
    Vector(
        [0x06, 0x00, 0x22, 0x3A, 0x01, 0x80],
        .portModeInformationRequest(PortModeInformationRequest(port: 0x3A, mode: 1, type: .valueFormat)),
        .derived("3.21.1")),
]

private func mode(
    _ port: UInt8, _ mode: UInt8, _ type: UInt8, _ payload: [UInt8], _ value: ModeInformationValue, _ source: Source,
    isOpenEnded: Bool = false
) -> Vector {
    Vector(
        [UInt8(6 + payload.count), 0x00, 0x44, port, mode, type] + payload,
        .portModeInformation(PortModeInformation(port: PortID(rawValue: port), mode: mode, value: value)), source,
        isOpenEnded: isOpenEnded)
}

private let informationVectors: [Vector] = [
    Vector(
        [0x0B, 0x00, 0x43, 0x03, 0x01, 0x07, 0x0B, 0x5F, 0x06, 0xA0, 0x00],
        .portInformation(
            .modeInfo(
                port: 0x03, capabilities: [.output, .input, .combinable], modeCount: 11,
                inputModes: [0, 1, 2, 3, 4, 6, 9, 10], outputModes: [5, 7])),
        .capture("hw1-3-modes")),
    Vector(
        [0x07, 0x00, 0x43, 0x03, 0x02, 0x4F, 0x00],
        .portInformation(.possibleModeCombinations(port: 0x03, [[0, 1, 2, 3, 6]])), .capture("hw1-3-modes"),
        isOpenEnded: true),
    // The example table in the spec, including the end marker
    Vector(
        [0x0D, 0x00, 0x43, 0x01, 0x02, 0x16, 0x00, 0x03, 0x00, 0x09, 0x00, 0x00, 0x00],
        .portInformation(.possibleModeCombinations(port: 0x01, [[1, 2, 4], [0, 1], [0, 3], []])),
        .derived("3.23.3"), isOpenEnded: true),
    Vector(
        [0x06, 0x00, 0x43, 0x01, 0x07, 0xAA],
        .portInformation(.unknown(port: 0x01, type: .unknown(0x07), payload: Data([0xAA]))), .derived("3.24.1"),
        isOpenEnded: true),

    // Cutting off padding leaves a valid name, which is then padded again.
    mode(
        0x00, 0, 0x00, Array("POWER".utf8) + [0, 0, 0, 0, 0, 0], .name("POWER"), .capture("hw1-3-modes"),
        isOpenEnded: true),
    mode(
        0x00, 2, 0x01, [0x00, 0x00, 0xB4, 0xC3, 0x00, 0x00, 0xB4, 0x43], .rawRange(ValueRange(min: -360, max: 360)),
        .capture("hw1-3-modes")),
    mode(
        0x00, 0, 0x02, [0x00, 0x00, 0xC8, 0xC2, 0x00, 0x00, 0xC8, 0x42],
        .percentRange(ValueRange(min: -100, max: 100)), .capture("hw1-3-modes")),
    mode(
        0x3C, 0, 0x03, [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x16, 0x46], .siRange(ValueRange(min: 0, max: 9600)),
        .capture("hw1-3b-modes-rest")),
    mode(0x00, 0, 0x04, [0x50, 0x43, 0x54, 0x00], .symbol("PCT"), .capture("hw1-3-modes"), isOpenEnded: true),
    // An output-only mode, so the second byte is the output side
    mode(0x00, 0, 0x05, [0x00, 0x10], .mapping(input: [], output: .absolute), .capture("hw1-3-modes")),
    mode(0x00, 0, 0x07, [0x14], .motorBias(percent: 20), .derived("3.25.1")),
    mode(0x00, 0, 0x08, [1, 2, 3, 4, 5, 6], .capabilityBits([1, 2, 3, 4, 5, 6]), .derived("3.25.1")),
    mode(
        0x00, 2, 0x80, [0x01, 0x02, 0x04, 0x00],
        .valueFormat(ValueFormat(dataSetCount: 1, type: .int32, figures: 4, decimals: 0)), .capture("hw1-3-modes")),
    mode(
        0x00, 0, 0x06, [0x01], .unknown(.unknown(0x06), payload: Data([0x01])), .derived("3.25.1"), isOpenEnded: true),
]

private func combinedSetup(
    _ bytes: [UInt8], _ command: PortInputFormatCombinedSetup.Command, _ source: Source = .derived("3.23.2"),
    isOpenEnded: Bool = false
) -> Vector {
    Vector(
        [UInt8(4 + bytes.count), 0x00, 0x42, 0x00] + bytes,
        .portInputFormatSetupCombined(PortInputFormatCombinedSetup(port: 0x00, command: command)), source,
        isOpenEnded: isOpenEnded)
}

private let inputFormatVectors: [Vector] = [
    Vector(
        [0x0A, 0x00, 0x41, 0x00, 0x02, 0x05, 0x00, 0x00, 0x00, 0x01],
        .portInputFormatSetupSingle(
            PortInputFormat(port: 0x00, mode: 2, deltaInterval: 5, notificationsEnabled: true)),
        .derived("3.22.1")),
    Vector(
        [0x0A, 0x00, 0x47, 0x00, 0x02, 0x05, 0x00, 0x00, 0x00, 0x01],
        .portInputFormatSingle(PortInputFormat(port: 0x00, mode: 2, deltaInterval: 5, notificationsEnabled: true)),
        .capture("hw1-4-probes")),
    // Sent to motor A in HW-2 step 4 and accepted by the hub
    combinedSetup(
        [0x01, 0x00, 0x10, 0x20],
        .setModeDataSets(
            combinationIndex: 0, dataSets: [ModeDataSet(mode: 1, dataSet: 0)!, ModeDataSet(mode: 2, dataSet: 0)!]),
        .capture("hw2-4-combined-motor"), isOpenEnded: true),
    combinedSetup([0x02], .lock, .capture("hw2-4-combined-motor")),
    combinedSetup([0x03], .unlockAndStart(multiUpdate: true)),
    combinedSetup([0x04], .unlockAndStart(multiUpdate: false), .capture("hw2-4-combined-motor")),
    combinedSetup([0x06], .reset, .capture("hw2-4-combined-motor")),
    combinedSetup([0x05, 0xAA], .unknown(0x05, payload: Data([0xAA])), isOpenEnded: true),
    Vector(
        [0x07, 0x00, 0x48, 0x00, 0x81, 0x1F, 0x00],
        .portInputFormatCombined(PortInputFormatCombined(port: 0x00, control: 0x81, dataSetPointers: 0x1F)),
        .derived("3.29.1")),
    // Multi-update on, three data sets
    Vector(
        [0x07, 0x00, 0x48, 0x3A, 0x80, 0x07, 0x00],
        .portInputFormatCombined(PortInputFormatCombined(port: 0x3A, control: 0x80, dataSetPointers: 0x07)),
        .capture("hw2-3-combined-tilt")),
    // Multi-update off, two data sets
    Vector(
        [0x07, 0x00, 0x48, 0x00, 0x00, 0x03, 0x00],
        .portInputFormatCombined(PortInputFormatCombined(port: 0x00, control: 0x00, dataSetPointers: 0x03)),
        .capture("hw2-4-combined-motor")),
]

private let valueVectors: [Vector] = [
    Vector(
        [0x08, 0x00, 0x45, 0x00, 0xFF, 0xFF, 0xFF, 0xFF],
        .portValueSingle(PortValueSingle(port: 0x00, data: Data([0xFF, 0xFF, 0xFF, 0xFF]))), .capture("hw1-4-probes"),
        isOpenEnded: true),
    Vector(
        [0x05, 0x00, 0x45, 0x3A, 0x07],
        .portValueSingle(PortValueSingle(port: 0x3A, data: Data([0x07]))), .capture("hw2-2-switching"),
        isOpenEnded: true),
    Vector(
        [0x08, 0x00, 0x46, 0x3A, 0x00, 0x05, 0xFE, 0x01],
        .portValueCombined(PortValueCombined(port: 0x3A, dataSetPointers: 0b101, data: Data([0xFE, 0x01]))),
        .derived("3.27.1"), isOpenEnded: true),
    // Tilt with TILT, ANGLE x, ANGLE y: only x and y changed
    Vector(
        [0x08, 0x00, 0x46, 0x3A, 0x00, 0x06, 0xD8, 0x04],
        .portValueCombined(PortValueCombined(port: 0x3A, dataSetPointers: 0b110, data: Data([0xD8, 0x04]))),
        .capture("hw2-3-combined-tilt"), isOpenEnded: true),
    // Motor A with SPEED (Int8) and POS (Int32): -16 and -17
    Vector(
        [0x0B, 0x00, 0x46, 0x00, 0x00, 0x03, 0xF0, 0xEF, 0xFF, 0xFF, 0xFF],
        .portValueCombined(
            PortValueCombined(port: 0x00, dataSetPointers: 0b11, data: Data([0xF0, 0xEF, 0xFF, 0xFF, 0xFF]))),
        .capture("hw2-4-combined-motor"), isOpenEnded: true),
]
