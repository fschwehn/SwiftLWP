import Foundation
import LWPCodec

let outputVectors: [Vector] = powerVectors + speedVectors + positionVectors + otherCommandVectors + feedbackVectors

/// Immediate execution with feedback, unless stated otherwise.
private func output(
    _ port: UInt8, execution: UInt8 = 0x11, _ bytes: [UInt8], _ command: PortOutputCommand.Command,
    _ source: Source, isOpenEnded: Bool = false
) -> Vector {
    Vector(
        [UInt8(5 + bytes.count), 0x00, 0x81, port, execution] + bytes,
        .portOutputCommand(
            PortOutputCommand(
                port: PortID(rawValue: port), execution: PortOutputCommand.Execution(rawValue: execution),
                command: command)),
        source, isOpenEnded: isOpenEnded)
}

private let powerVectors: [Vector] = [
    // The second complete frame in the spec, with port 0x00 and power 0x32 filled in for its variables
    output(
        0x00, execution: 0x00, [0x51, 0x00, 0x32],
        .startPower(MotorPower(rawValue: 50)), .spec("6.6.2"), isOpenEnded: true),
    output(
        0x00, [0x51, 0x00, 0xE2],
        .startPower(MotorPower(rawValue: -30)), .capture("hw1-4-probes"), isOpenEnded: true),
    output(0x00, [0x51, 0x00, 0x00], .startPower(.float), .capture("hw1-4-probes"), isOpenEnded: true),
    output(0x00, [0x51, 0x00, 0x7F], .startPower(.brake), .capture("hw1-4-probes"), isOpenEnded: true),
    output(
        0x10, [0x02, 0x1E, 0xE2],
        .startPowers(MotorPower(rawValue: 30), MotorPower(rawValue: -30)), .capture("hw3-2-pair")),
    // Undocumented, but the hub knows it. SPEC-A4
    output(0x00, [0x01, 0x1E], .unknown(0x01, payload: Data([0x1E])), .capture("hw1-4-probes"), isOpenEnded: true),
]

private let speedVectors: [Vector] = [
    output(
        0x00, [0x05, 0xD0, 0x07, 0x00], .setAccelerationTime(milliseconds: 2000, profile: 0),
        .capture("hw3-1-single")),
    output(
        0x00, [0x07, 0x1E, 0x32, 0x00], .startSpeed(30, maxPower: 50, profiles: []), .capture("hw3-1-single")),
    output(
        0x10, [0x08, 0x1E, 0x1E, 0x32, 0x00], .startSpeeds(30, 30, maxPower: 50, profiles: []),
        .capture("hw3-2-pair")),
    output(
        0x00, [0x09, 0xE8, 0x03, 0xE2, 0x32, 0x7F, 0x00],
        .startSpeedForTime(milliseconds: 1000, speed: -30, maxPower: 50, endState: .brake, profiles: []),
        .capture("hw3-1-single")),
    output(
        0x10, [0x0A, 0xE8, 0x03, 0x1E, 0xE2, 0x32, 0x7F, 0x00],
        .startSpeedsForTime(milliseconds: 1000, 30, -30, maxPower: 50, endState: .brake, profiles: []),
        .capture("hw3-2-pair")),
    output(
        0x00, [0x0B, 0x68, 0x01, 0x00, 0x00, 0x1E, 0x32, 0x7E, 0x00],
        .startSpeedForDegrees(360, speed: 30, maxPower: 50, endState: .hold, profiles: []),
        .capture("hw3-1-single")),
    output(
        0x10, [0x0C, 0x68, 0x01, 0x00, 0x00, 0x28, 0x14, 0x32, 0x7F, 0x00],
        .startSpeedsForDegrees(360, 40, 20, maxPower: 50, endState: .brake, profiles: []),
        .capture("hw3-2-pair")),
    output(0x00, [0x05, 0xE8, 0x03, 0x00], .setAccelerationTime(milliseconds: 1000, profile: 0), .derived("3.32.3")),
    output(0x00, [0x06, 0x10, 0x27, 0x01], .setDecelerationTime(milliseconds: 10000, profile: 1), .derived("3.32.4")),
    output(
        0x00, [0x07, 0xCE, 0x64, 0x03],
        .startSpeed(-50, maxPower: 100, profiles: [.acceleration, .deceleration]), .derived("3.32.5")),
    output(
        0x10, [0x08, 0x32, 0xCE, 0x64, 0x00],
        .startSpeeds(50, -50, maxPower: 100, profiles: []), .derived("3.32.6")),
    output(
        0x00, [0x09, 0xE8, 0x03, 0x32, 0x64, 0x7F, 0x01],
        .startSpeedForTime(
            milliseconds: 1000, speed: 50, maxPower: 100, endState: .brake, profiles: .acceleration),
        .derived("3.32.7")),
    output(
        0x10, [0x0A, 0xFF, 0x7F, 0x32, 0xCE, 0x64, 0x7E, 0x00],
        .startSpeedsForTime(milliseconds: 32767, 50, -50, maxPower: 100, endState: .hold, profiles: []),
        .derived("3.32.8")),
    output(
        0x00, [0x0B, 0x68, 0x01, 0x00, 0x00, 0xCE, 0x64, 0x00, 0x02],
        .startSpeedForDegrees(360, speed: -50, maxPower: 100, endState: .float, profiles: .deceleration),
        .derived("3.32.9")),
    output(
        0x10, [0x0C, 0x80, 0x96, 0x98, 0x00, 0x4B, 0x23, 0x64, 0x7F, 0x00],
        .startSpeedsForDegrees(10_000_000, 75, 35, maxPower: 100, endState: .brake, profiles: []),
        .derived("3.32.10")),
    // An end state that the spec does not list is kept.
    output(
        0x00, execution: 0x01, [0x09, 0x01, 0x00, 0x32, 0x64, 0x05, 0x00],
        .startSpeedForTime(milliseconds: 1, speed: 50, maxPower: 100, endState: .unknown(5), profiles: []),
        .derived("3.32.7")),
]

private let positionVectors: [Vector] = [
    output(
        0x00, [0x0D, 0xA6, 0xFF, 0xFF, 0xFF, 0x1E, 0x32, 0x7F, 0x00],
        .goToPosition(-90, speed: 30, maxPower: 50, endState: .brake, profiles: []), .capture("hw3-1-single")),
    output(
        0x10, [0x0E, 0xB4, 0x00, 0x00, 0x00, 0xA6, 0xFF, 0xFF, 0xFF, 0x1E, 0x32, 0x7F, 0x00],
        .goToPositions(180, -90, speed: 30, maxPower: 50, endState: .brake, profiles: []), .capture("hw3-2-pair")),
    output(
        0x10, [0x14, 0x64, 0x00, 0x00, 0x00, 0xC8, 0x00, 0x00, 0x00], .presetEncoders(100, 200),
        .capture("hw3-2-pair")),
    output(
        0x00, [0x0D, 0xA6, 0xFF, 0xFF, 0xFF, 0x32, 0x64, 0x7E, 0x00],
        .goToPosition(-90, speed: 50, maxPower: 100, endState: .hold, profiles: []), .derived("3.32.11")),
    output(
        0x10, [0x0E, 0x5A, 0x00, 0x00, 0x00, 0xA6, 0xFF, 0xFF, 0xFF, 0x32, 0x64, 0x7F, 0x00],
        .goToPositions(90, -90, speed: 50, maxPower: 100, endState: .brake, profiles: []), .derived("3.32.12")),
    output(
        0x00, [0x51, 0x02, 0xA6, 0xFF, 0xFF, 0xFF], .presetEncoder(-90), .derived("3.32.13, 6.1"), isOpenEnded: true),
    output(
        0x10, [0x14, 0x5A, 0x00, 0x00, 0x00, 0xA6, 0xFF, 0xFF, 0xFF], .presetEncoders(90, -90), .derived("3.32.14")),
]

private let otherCommandVectors: [Vector] = [
    output(0x00, [0x15, 0x00], .invertMotorDirection(0), .capture("hw1-4-probes")),
    output(0x01, [0x50, 0x44, 0x11, 0xAA], .resetHardware, .derived("6.2.2"), isOpenEnded: true),
    // The payload of the LED example
    output(
        0x32, [0x51, 0x01, 0x30, 0x47, 0x55], .setLightColor(red: 0x30, green: 0x47, blue: 0x55),
        .derived("6.1"), isOpenEnded: true),
    output(
        0x32, [0x51, 0x01, 0xFF, 0x80, 0x00], .setLightColor(red: 255, green: 128, blue: 0), .capture("hw4-7a-led"),
        isOpenEnded: true),
    output(0x32, [0x51, 0x00, 0x09], .setLightColor(9), .capture("hw4-1-led"), isOpenEnded: true),
    output(
        0x3A, [0x51, 0x03, 0x64, 0x00, 0x00, 0x00], .presetImpactCount(100), .capture("hw4-3-tilt-settings"),
        isOpenEnded: true),
    output(0x3A, [0x51, 0x05, 0x06], .setTiltOrientation(6), .capture("hw4-3-tilt-settings"), isOpenEnded: true),
    output(
        0x3A, [0x51, 0x06, 0x05, 0x64], .setImpactDetection(threshold: 5, holdoff: 100),
        .capture("hw4-4b-impact-settings"),
        isOpenEnded: true),
    output(
        0x00, [0x52, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00],
        .setSpeedPIDs(p: 1, i: 2, d: 3), .derived("3.37.1")),
    output(
        0x00, [0x53, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00],
        .setPositionPIDs(p: 1, i: 2, d: 3), .derived("3.37.2")),
    output(0x00, [0x54, 0x00, 0x01], .setStallDetection(port: 0x00, state: 1), .capture("hw1-4-probes")),

    Vector([0x05, 0x00, 0x61, 0x00, 0x10], .virtualPortSetup(.disconnect(0x10)), .derived("3.30.1")),
    Vector([0x06, 0x00, 0x61, 0x01, 0x00, 0x01], .virtualPortSetup(.connect(0x00, 0x01)), .capture("hw1-4-probes")),
    Vector(
        [0x05, 0x00, 0x61, 0x02, 0xAA], .virtualPortSetup(.unknown(0x02, payload: Data([0xAA]))), .derived("3.30.1"),
        isOpenEnded: true),
]

private let feedbackVectors: [Vector] = [
    Vector(
        [0x05, 0x00, 0x82, 0x00, 0x0A],
        .portOutputCommandFeedback(PortOutputCommandFeedback(ports: [.init(port: 0x00, status: [.idle, .completed])])),
        .capture("hw1-4-probes")),
    Vector(
        [0x05, 0x00, 0x82, 0x00, 0x10],
        .portOutputCommandFeedback(PortOutputCommandFeedback(ports: [.init(port: 0x00, status: .busyFull)])),
        .capture("hw3-3-buffer")),
    // A brake that interrupted a movement
    Vector(
        [0x05, 0x00, 0x82, 0x00, 0x0E],
        .portOutputCommandFeedback(
            PortOutputCommandFeedback(ports: [.init(port: 0x00, status: [.idle, .discarded, .completed])])),
        .capture("hw3-3-buffer")),
    // SPEC-A7
    Vector(
        [0x07, 0x00, 0x82, 0x10, 0x0C, 0x00, 0x01],
        .portOutputCommandFeedback(
            PortOutputCommandFeedback(ports: [
                .init(port: 0x10, status: [.idle, .discarded]), .init(port: 0x00, status: .inProgress),
            ])),
        .capture("hw3-3-buffer"), isOpenEnded: true),
]
