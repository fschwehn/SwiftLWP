import Foundation
import LWPCodec
import LWPTransport
import Testing

@testable import BoostKit

@Suite(.timeLimit(.minutes(1))) struct HubSessionTests {
    private let hub: FakeHub
    private let session: HubSession

    private static let never: @Sendable (Duration) async throws -> Void = { _ in
        try await Task.sleep(for: .seconds(3600))
    }
    private static let firmwareRequest = Message.hubProperties(.requestUpdate(.firmwareVersion))
    private static let firmware = Message.hubProperties(
        .update(.firmwareVersion(VersionNumber(rawValue: 0x2000_0017))))

    init() throws {
        hub = FakeHub(recording: try Recording.hw1.get())
        session = HubSession(link: hub, sleep: Self.never)
    }

    // MARK: Connection

    @Test func knowsAllPortsOnceConnected() async throws {
        #expect(try await session.connect(to: nil, timeout: .seconds(1)) == "LEGO Move Hub")
        #expect(hub.sent == [.hubProperties(.requestUpdate(.advertisingName))])
        let ports = await session.devices.keys.map(\.rawValue).sorted()
        #expect(ports == [0x00, 0x01, 0x02, 0x03, 0x10, 0x32, 0x3A, 0x3B, 0x3C, 0x46])
        #expect(await session.devices[0x10]?.kind == .virtual(0x00, 0x01))
    }

    @Test func forgetsDetachedDevices() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.emit(.hubAttachedIO(.detached(port: 0x02)))
        // The reply to a request comes after the event, so this waits for it.
        _ = try await session.property(.firmwareVersion)
        #expect(await session.devices[0x02] == nil)
        await #expect(throws: HubError.nothingAttached(0x02)) { try await session.describe(0x02) }
    }

    @Test func failsRequestsWhenTheConnectionEnds() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        let running = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(2)
        let waiting = Task { try await session.property(.rssi) }
        await hub.disconnect()
        await #expect(throws: HubError.notConnected) { try await running.value }
        await #expect(throws: HubError.notConnected) { try await waiting.value }
        await #expect(throws: HubError.notConnected) { try await session.property(.button) }
    }

    /// Otherwise a second listener would handle every message twice.
    @Test func connectsOnlyOnce() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        await #expect(throws: HubConnectionError.alreadyUsed) {
            try await session.connect(to: nil, timeout: .seconds(1))
        }
        #expect(hub.sent.count == 1)

        let readings = session.readings()
        hub.emit(.portValueSingle(PortValueSingle(port: 0x3A, data: Data([0x00]))))
        await hub.disconnect()
        var received: [PortReading] = []
        for await reading in readings { received.append(reading) }
        #expect(received == [PortReading(port: 0x3A, mode: 0, data: Data([0x00]))])
    }

    // MARK: Requests

    @Test func reportsRejectedRequests() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        await #expect(throws: HubError.rejected(.hubProperties, .commandNotRecognized)) {
            try await session.property(.variantID)
        }
        // The next request is not affected.
        #expect(try await session.property(.batteryVoltage) == .batteryVoltage(percent: 100))
    }

    @Test func ignoresErrorsOfOtherCommands() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        let request = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(2)
        hub.emit(.genericError(GenericError(command: .portOutputCommand, code: .invalidUse)))
        hub.emit(.genericError(GenericError(command: .hubProperties, code: .ack)))
        hub.emit(Self.firmware)
        #expect(try await request.value == .firmwareVersion(VersionNumber(rawValue: 0x2000_0017)))
    }

    @Test func sendsOneRequestAtATime() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        let first = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(2)
        let second = Task { try await session.property(.rssi) }
        // Gives the second request every chance to overtake.
        for _ in 0..<1000 { await Task.yield() }
        #expect(hub.sent.last == Self.firmwareRequest)

        hub.emit(Self.firmware)
        _ = try await first.value
        await hub.waitForSent(3)
        hub.emit(.hubProperties(.update(.rssi(-60))))
        #expect(try await second.value == .rssi(-60))
    }

    /// Otherwise the late error would be taken for the answer to the next request.
    @Test func waitsForTheReplyOfACancelledRequest() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        let first = Task { try await session.property(.variantID) }
        await hub.waitForSent(2)
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }

        let second = Task { try await session.property(.firmwareVersion) }
        for _ in 0..<1000 { await Task.yield() }
        #expect(hub.sent.count == 2)
        hub.emit(.genericError(GenericError(command: .hubProperties, code: .commandNotRecognized)))
        await hub.waitForSent(3)
        hub.emit(Self.firmware)
        #expect(try await second.value == .firmwareVersion(VersionNumber(rawValue: 0x2000_0017)))
    }

    /// Otherwise the late error would be taken for the answer to the next request.
    @Test func ignoresTheLateErrorOfATimedOutRequest() async throws {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: [1]).sleep)
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        await #expect(throws: HubError.timedOut(.hubProperties)) { try await session.property(.variantID) }

        let second = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(3)
        hub.emit(.genericError(GenericError(command: .hubProperties, code: .commandNotRecognized)))
        hub.emit(Self.firmware)
        #expect(try await second.value == .firmwareVersion(VersionNumber(rawValue: 0x2000_0017)))
    }

    /// The oldest unanswered request of a type gets the reply. SPEC-A12
    @Test func givesTheLateReplyToTheTimedOutRequest() async throws {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: [1]).sleep)
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        await #expect(throws: HubError.timedOut(.hubProperties)) { try await session.property(.batteryVoltage) }

        let second = Task { try await session.property(.batteryVoltage) }
        await hub.waitForSent(3)
        hub.emit(.hubProperties(.update(.batteryVoltage(percent: 50))))
        hub.emit(.hubProperties(.update(.batteryVoltage(percent: 49))))
        #expect(try await second.value == .batteryVoltage(percent: 49))
    }

    /// Once a later request of the type is answered, the hub will not answer the timed-out one any more. SPEC-A12
    @Test func stopsWaitingForALateAnswerOnceALaterRequestIsAnswered() async throws {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: [1]).sleep)
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        await #expect(throws: HubError.timedOut(.hubProperties)) { try await session.property(.variantID) }

        let second = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(3)
        hub.emit(Self.firmware)
        _ = try await second.value

        let third = Task { try await session.property(.variantID) }
        await hub.waitForSent(4)
        hub.emit(.genericError(GenericError(command: .hubProperties, code: .commandNotRecognized)))
        await #expect(throws: HubError.rejected(.hubProperties, .commandNotRecognized)) { try await third.value }
    }

    @Test func timesOut() async throws {
        let session = HubSession(link: hub, sleep: { _ in })
        hub.stopAnswering()
        await #expect(throws: HubError.timedOut(.hubProperties)) {
            try await session.connect(to: nil, timeout: .seconds(1))
        }
    }

    // MARK: Port information

    @Test func describesEveryPort() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        var names: [UInt8: [String]] = [:]
        for port in await session.devices.keys {
            names[port.rawValue] = try await session.describe(port).modes.map(\.name)
        }
        let motor = ["POWER", "SPEED", "POS"]
        #expect(
            names == [
                0x00: motor, 0x01: motor, 0x10: motor, 0x02: motor + ["TEST"],
                0x03: [
                    "COLOR", "PROX", "COUNT", "REFLT", "AMBI", "COL O", "RGB I", "IR Tx", "SPEC 1", "DEBUG", "CALIB",
                ],
                0x32: ["COL O", "RGB O"],
                0x3A: ["ANGLE", "TILT", "ORINT", "IMPCT", "ACCEL", "OR_CF", "IM_CF", "CALIB"],
                0x3B: ["CUR L", "CUR S"], 0x3C: ["VLT L", "VLT S"], 0x46: ["TRIGGER", "CANVAS", "VAR"],
            ])
    }

    @Test func describesModesCompletely() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        let tilt = try await session.describe(0x3A)
        #expect(tilt.capabilities == [.input, .combinable])
        #expect(tilt.combinations == [[0, 1, 2, 3, 4]])
        let range = ValueRange(min: -90, max: 90)
        #expect(
            tilt.modes[0]
                == ModeDescription(
                    number: 0, isInput: true, isOutput: false, name: "ANGLE", rawRange: range,
                    percentRange: ValueRange(min: -100, max: 100), siRange: range, symbol: "DEG",
                    inputMapping: [.absolute, .functionalMapping2], outputMapping: [],
                    format: ValueFormat(dataSetCount: 2, type: .int8, figures: 3, decimals: 0)))
        // Recorded while tilting the hub (hw1-4-probes)
        #expect(try tilt.modes[0].rawValues(from: Data([0xDA, 0x02])) == [-38, 2])

        let voltage = try await session.describe(0x3C).modes[0]
        #expect(voltage.siValue(fromRaw: 3893) == 9600)
        #expect(try voltage.rawValues(from: Data([0x35, 0x0F])) == [3893])
    }

    /// hw2-1-info is what `boostctl info` exchanged with the hub, so replaying it has to give the same descriptions as
    /// the mode dump of HW-1.
    @Test func describesThePortsAsInHW2() async throws {
        let replayedHub = FakeHub(recording: try Recording(captures: ["hw2-1-info"]))
        let replayed = HubSession(link: replayedHub, sleep: Self.never)
        _ = try await replayed.connect(to: nil, timeout: .seconds(1))
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        let ports = await replayed.devices.keys.sorted { $0.rawValue < $1.rawValue }
        #expect(ports.count == 10)
        for port in ports {
            let description = try await replayed.describe(port)
            #expect(try await description == session.describe(port))
        }
    }

    @Test func asksOnlyOnceForEqualDevices() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        let motorA = try await session.describe(0x00)
        let count = hub.sent.count
        let motorB = try await session.describe(0x01)
        #expect(hub.sent.count == count + 2)
        #expect(motorB.modes == motorA.modes)
        #expect(motorB.device.port == 0x01)
    }

    // MARK: Input

    @Test func labelsReadingsWithTheConfirmedMode() async throws {
        _ = try await session.connect(to: nil, timeout: .seconds(1))
        hub.stopAnswering()
        let readings = session.readings()
        let format = PortInputFormat(port: 0x3A, mode: 1, deltaInterval: 1, notificationsEnabled: true)
        let setup = Task { try await session.setInputFormat(format) }
        await hub.waitForSent(2)
        #expect(hub.sent.last == .portInputFormatSetupSingle(format))
        // The order recorded in hw2-2-switching after 23.6 s: one more ANGLE value, the confirmation, then TILT
        hub.emit(.portValueSingle(PortValueSingle(port: 0x3A, data: Data([0x03, 0x0B]))))
        hub.emit(.portInputFormatSingle(format))
        hub.emit(.portValueSingle(PortValueSingle(port: 0x3A, data: Data([0x00]))))
        try await setup.value
        await hub.disconnect()

        var received: [PortReading] = []
        for await reading in readings { received.append(reading) }
        #expect(
            received == [
                PortReading(port: 0x3A, mode: 0, data: Data([0x03, 0x0B])),
                PortReading(port: 0x3A, mode: 1, data: Data([0x00])),
            ])
    }

    // MARK: MoveHub

    @Test func readsTheHubsInformation() async throws {
        let moveHub = MoveHub(session: session)
        try await moveHub.connect()
        let information = try await moveHub.information()
        #expect(information.firmwareVersion.description == "2.0.00.0017")
        #expect(information.hardwareVersion.description == "0.4.00.0000")
        #expect(information.radioFirmwareVersion == "7.2c")
        #expect(information.lwpVersion.description == "3.00")
        #expect(information.manufacturer == "LEGO System A/S")
        #expect(information.batteryLevel == 100)
        #expect(await moveHub.attachedDevices.first?.type == .internalMotorWithTacho)
    }
}
