import Foundation
import LWPCodec
import Testing

@testable import BoostKit

/// Values and their order are those recorded in HW-1, HW-2 and HW-4, unless a test says otherwise.
@Suite(.timeLimit(.minutes(1))) struct SensorTests {
    private let hub: FakeHub

    init() throws {
        hub = FakeHub(recording: try Recording.hw1.get())
    }

    private func connect() async throws -> MoveHub {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: []).sleep)
        let moveHub = MoveHub(session: session)
        try await moveHub.connect()
        return moveHub
    }

    private func format(_ port: PortID, _ mode: UInt8, notifies: Bool = true) -> PortInputFormat {
        PortInputFormat(port: port, mode: mode, deltaInterval: 1, notificationsEnabled: notifies)
    }

    private func emit(_ port: PortID, _ bytes: UInt8...) {
        hub.emit(.portValueSingle(PortValueSingle(port: port, data: Data(bytes))))
    }

    /// Plays the hub's part in setting up a mode: confirmation, then the current value.
    private func confirm(_ format: PortInputFormat, times: Int = 1, value: UInt8...) async {
        await hub.waitForSent(.portInputFormatSetupSingle(format), times: times)
        hub.emit(.portInputFormatSingle(format))
        if !value.isEmpty { hub.emit(.portValueSingle(PortValueSingle(port: format.port, data: Data(value)))) }
    }

    /// Feedback for commands that are done at once, as recorded for the light and the tilt sensor in HW-4. SPEC-A31
    private func complete(_ command: PortOutputCommand.Command, on port: PortID) async {
        await hub.waitForSent(
            .portOutputCommand(
                PortOutputCommand(port: port, execution: .init(immediately: true, feedback: true), command: command)))
        hub.emit(
            .portOutputCommandFeedback(
                PortOutputCommandFeedback(ports: [.init(port: port, status: [.idle, .completed])])))
    }

    /// Lets everything that can happen without another message happen.
    private func settle() async { for _ in 0..<1000 { await Task.yield() } }

    // MARK: Finding devices

    @Test func findsTheDevices() async throws {
        let moveHub = try await connect()
        #expect(try await moveHub.led.port == 0x32)
        #expect(try await moveHub.tiltSensor.port == 0x3A)
        #expect(try await moveHub.currentSensor.port == 0x3B)
        #expect(try await moveHub.voltageSensor.port == 0x3C)
        #expect(await moveHub.colorDistanceSensors.map(\.port) == [0x03])
    }

    @Test func reportsMissingDevices() async throws {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: []).sleep)
        let moveHub = MoveHub(session: session)
        await #expect(throws: HubError.notConnected) { try await moveHub.led }
        #expect(await moveHub.colorDistanceSensors.isEmpty)
        try await moveHub.connect()
        hub.emit(.hubAttachedIO(.detached(port: 0x32)))
        // The reply to a request comes after the event, so this waits for it.
        _ = try await session.property(.firmwareVersion)
        await #expect(throws: HubError.deviceNotFound(.rgbLight)) { try await moveHub.led }
    }

    // MARK: Streams

    /// hw2-5-color-distance
    @Test func readsColorAndDistance() async throws {
        let sensor = try #require(await connect().colorDistanceSensors.first)
        async let stream = sensor.readings()
        await confirm(format(0x03, 8), value: 0xFF, 0x0A, 0xFF, 0x00)
        var readings = try await stream.makeAsyncIterator()
        #expect(try await readings.next() == .init(color: nil, distance: 10))
        emit(0x03, 0x09, 0x01, 0xFF, 0x01)
        #expect(try await readings.next() == .init(color: .red, distance: 1))
    }

    /// hw4-5c-color-distance: a white brick from 0 to 20 cm, then bricks in the order that the user noted. SPEC-C2, C3
    @Test func readsBricksAsRecorded() async throws {
        let mode = try await connect().describe(0x03).modes[8]
        var isColorMode = false
        var isWaiting = false
        var readings: [ColorDistanceSensor.Reading] = []
        for frame in try RecordedFrame.all(in: "hw4-5c-color-distance") {
            switch frame.message {
            case .portInputFormatSingle(let format): isColorMode = format.mode == 8
            case .portInformationRequest: isWaiting = isColorMode
            case .portValueSingle(let value) where isWaiting:
                readings.append(try ColorDistanceSensor.readingMode.value(from: value.data, mode))
                isWaiting = false
            default: break
            }
        }
        // Touching, 1, 2, 3, 5, 8, 12 and 20 cm, each read twice
        #expect(readings.prefix(16).map(\.distance) == [2, 2, 1, 1, 0, 0, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8])
        #expect(readings[2].color == .white)
        // Green, orange, yellow, black, blue, red, nothing
        #expect(readings.dropFirst(16).map(\.color) == [.green, .red, .yellow, .black, .blue, .red, nil])
    }

    /// Reading all modes of this sensor would take about 80 requests.
    @Test func asksOnlyForTheModeItNeeds() async throws {
        let sensor = try #require(await connect().colorDistanceSensors.first)
        async let first = sensor.reflectedLight()
        await confirm(format(0x03, 3), value: 0x00)
        _ = try await first
        // The hub's name, the number of modes, the names of modes 0 to 3, everything about mode 3, the setup
        #expect(hub.sent.prefix { $0 != .portInputFormatSetupSingle(format(0x03, 3)) }.count == 1 + 1 + 4 + 7)

        let count = hub.sent.count
        async let second = sensor.reflectedLight()
        await confirm(format(0x03, 3), times: 2, value: 0x00)
        _ = try await second
        #expect(hub.sent[count...].allSatisfy { $0.type == .portInputFormatSetupSingle })
    }

    /// hw2-2-switching after 23.6 s: one more ANGLE value arrives before the hub confirms TILT. SPEC-A21
    @Test func ignoresValuesOfThePreviousMode() async throws {
        let sensor = try await connect().tiltSensor
        async let angleStream = sensor.angles()
        await confirm(format(0x3A, 0), value: 0x02, 0x08)
        var angles = try await angleStream.makeAsyncIterator()
        #expect(try await angles.next() == .init(x: 2, y: 8))

        async let directionStream = sensor.directions()
        await hub.waitForSent(.portInputFormatSetupSingle(format(0x3A, 1)))
        emit(0x3A, 0x03, 0x0B)
        await confirm(format(0x3A, 1), value: 0x00)
        var directions = try await directionStream.makeAsyncIterator()
        #expect(try await directions.next() == .level)
        emit(0x3A, 0x03)
        #expect(try await directions.next() == .back)
        await #expect(throws: SensorError.interrupted) { try await angles.next() }
    }

    @Test func sharesAMode() async throws {
        let sensor = try await connect().tiltSensor
        async let firstStream = sensor.angles()
        await confirm(format(0x3A, 0), value: 0x00, 0x00)
        var first: AsyncThrowingStream<TiltSensor.Angles, any Error>.Iterator? =
            try await firstStream
            .makeAsyncIterator()
        _ = try await first?.next()
        async let secondStream = sensor.angles()
        await confirm(format(0x3A, 0), times: 2, value: 0xFE, 0x00)
        var second: AsyncThrowingStream<TiltSensor.Angles, any Error>.Iterator? =
            try await secondStream
            .makeAsyncIterator()
        #expect(try await first?.next() == .init(x: -2, y: 0))
        #expect(try await second?.next() == .init(x: -2, y: 0))
    }

    @Test func turnsNotificationsOffWhenNobodyListens() async throws {
        let sensor = try await connect().tiltSensor
        let listening = (0..<2).map { _ in
            Task { for try await _ in try await sensor.angles() {} }
        }
        await confirm(format(0x3A, 0), value: 0x00, 0x00)
        await confirm(format(0x3A, 0), times: 2, value: 0x00, 0x00)
        await settle()

        let off = Message.portInputFormatSetupSingle(format(0x3A, 0, notifies: false))
        listening[0].cancel()
        try await listening[0].value
        await settle()
        #expect(!hub.sent.contains(off))
        listening[1].cancel()
        try await listening[1].value
        await hub.waitForSent(off)
    }

    /// The setup for the second stream must come after the one that ends the first, or no values would arrive.
    @Test func startsAgainRightAfterStopping() async throws {
        let sensor = try await connect().tiltSensor
        let listening = Task { for try await _ in try await sensor.angles() {} }
        await confirm(format(0x3A, 0), value: 0x00, 0x00)
        await settle()
        listening.cancel()
        try await listening.value
        await hub.waitForSent(.portInputFormatSetupSingle(format(0x3A, 0, notifies: false)))
        async let stream = sensor.angles()
        await settle()
        #expect(hub.sent.last == .portInputFormatSetupSingle(format(0x3A, 0, notifies: false)))
        hub.emit(.portInputFormatSingle(format(0x3A, 0, notifies: false)))
        await confirm(format(0x3A, 0), times: 2, value: 0x05, 0x00)
        var angles = try await stream.makeAsyncIterator()
        #expect(try await angles.next() == .init(x: 5, y: 0))
    }

    @Test func endsWhenTheSensorIsUnplugged() async throws {
        let sensor = try #require(await connect().colorDistanceSensors.first)
        async let stream = sensor.ambientLight()
        await confirm(format(0x03, 4), value: 0x07)
        var values = try await stream.makeAsyncIterator()
        #expect(try await values.next() == 7)
        hub.emit(.hubAttachedIO(.detached(port: 0x03)))
        await #expect(throws: HubError.nothingAttached(0x03)) { try await values.next() }
        await #expect(throws: HubError.nothingAttached(0x03)) { try await sensor.ambientLight() }
    }

    @Test func endsWithTheConnection() async throws {
        let sensor = try await connect().tiltSensor
        async let stream = sensor.orientations()
        await confirm(format(0x3A, 2), value: 0x05)
        var values = try await stream.makeAsyncIterator()
        #expect(try await values.next() == .top)
        await hub.disconnect()
        await #expect(throws: HubError.notConnected) { try await values.next() }
    }

    @Test func reportsUnreadableValues() async throws {
        let sensor = try await connect().tiltSensor
        async let stream = sensor.angles()
        await confirm(format(0x3A, 0), value: 0x00)
        var values = try await stream.makeAsyncIterator()
        await #expect(throws: SensorError.unreadableValue) { try await values.next() }
    }

    @Test func reportsARejectedMode() async throws {
        let sensor = try await connect().tiltSensor
        let setup = Task { try await sensor.angles() }
        await hub.waitForSent(.portInputFormatSetupSingle(format(0x3A, 0)))
        hub.emit(.genericError(GenericError(command: .portInputFormatSetupSingle, code: .invalidUse)))
        await #expect(throws: HubError.rejected(.portInputFormatSetupSingle, .invalidUse)) { _ = try await setup.value }
    }

    /// In hw2-2-switching, every direction was followed by angles that show where it points. SPEC-A32
    @Test func directionsMatchTheRecordedAngles() throws {
        var mode: UInt8 = 0
        var direction = TiltDirection.level
        var checked: Set<TiltDirection> = []
        for frame in try RecordedFrame.all(in: "hw2-2-switching") {
            switch frame.message {
            case .portInputFormatSingle(let format) where format.port == 0x3A: mode = format.mode
            case .portValueSingle(let value) where value.port == 0x3A && mode == 1:
                direction = TiltDirection(rawValue: try #require(value.data.first))
            case .portValueSingle(let value) where value.port == 0x3A && direction != .level:
                let (x, y) = (Int8(bitPattern: value.data[0]), Int8(bitPattern: value.data[1]))
                switch direction {
                case .back: #expect(y > 0)
                case .left: #expect(x < 0)
                case .right: #expect(x > 0)
                case .front: #expect(y < 0)
                case .level, .unknown: Issue.record("Unexpected \(direction)")
                }
                checked.insert(direction)
                // Only the first one: the hub was moving.
                direction = .level
            default: break
            }
        }
        #expect(checked == [.front, .back, .left, .right])
    }

    /// The hub rested on each side in turn, in the order that the user noted. SPEC-A32
    @Test func namesTheSidesAsRecorded() throws {
        var mode: UInt8 = 0
        var isNew = false
        var orientations: [HubOrientation] = []
        for frame in try RecordedFrame.all(in: "hw4-2-tilt") {
            switch frame.message {
            case .portInputFormatSingle(let format): (mode, isNew) = (format.mode, true)
            case .portValueSingle(let value) where mode == 2 && isNew:
                orientations.append(HubOrientation(rawValue: try #require(value.data.first)))
                isNew = false
            default: break
            }
        }
        #expect(orientations == [.bottom, .front, .back, .right, .left, .top])
    }

    // MARK: Single values

    /// 0x0F35 = 3893 is full scale, 9.6 V.
    @Test func readsTheVoltage() async throws {
        let sensor = try await connect().voltageSensor
        async let voltage = sensor.millivolts()
        await confirm(format(0x3C, 0, notifies: false))
        await hub.waitForSent(.portInformationRequest(PortInformationRequest(port: 0x3C, type: .value)))
        emit(0x3C, 0x35, 0x0F)
        #expect(try await voltage == 9600)

        // The mode is still set up.
        async let next = sensor.millivolts()
        await hub.waitForSent(.portInformationRequest(PortInformationRequest(port: 0x3C, type: .value)), times: 2)
        emit(0x3C, 0x00, 0x00)
        #expect(try await next == 0)
        #expect(hub.sent.count { $0.type == .portInputFormatSetupSingle } == 1)
    }

    // MARK: Light and settings

    /// The light has to be in the right mode first. LWP 6.1
    @Test func setsTheLight() async throws {
        let led = try await connect().led
        async let red: Void = led.setColor(.red)
        await confirm(format(0x32, 0, notifies: false))
        await complete(.setLightColor(9), on: 0x32)
        try await red

        async let white: Void = led.setColor(.white)
        await complete(.setLightColor(10), on: 0x32)
        try await white
        #expect(hub.sent.count { $0.type == .portInputFormatSetupSingle } == 1)

        async let orange: Void = led.setColor(red: 255, green: 128, blue: 0)
        await confirm(format(0x32, 1, notifies: false))
        await complete(.setLightColor(red: 255, green: 128, blue: 0), on: 0x32)
        try await orange
    }

    /// hw4-1-led and hw4-7a-led: what `boostctl led red green blue 255,128,0 black` sent, and the light showed it.
    @Test func setsTheLightAsRecorded() async throws {
        let frames = try RecordedFrame.all(in: "hw4-7a-led").filter {
            $0.message.type != .hubAttachedIO && $0.message.type != .hubProperties
        }
        let led = try await connect().led
        let running = Task {
            for color in [LegoColor.red, .green, .blue] { try await led.setColor(color) }
            try await led.setColor(red: 255, green: 128, blue: 0)
            try await led.setColor(.black)
        }
        for (index, frame) in frames.enumerated() {
            if frame.isSent {
                await hub.waitForSent(2 + frames[..<index].count { $0.isSent })
                #expect(hub.sent.last == frame.message)
            } else {
                hub.emit(frame.message)
            }
        }
        try await running.value
    }

    /// hw4-3-tilt-settings: the count changes in any mode, and the mode stays as it is. SPEC-A33
    @Test func resettingImpactsKeepsOtherStreams() async throws {
        let sensor = try await connect().tiltSensor
        async let stream = sensor.angles()
        await confirm(format(0x3A, 0), value: 0x00, 0x00)
        var angles = try await stream.makeAsyncIterator()
        _ = try await angles.next()
        async let reset: Void = sensor.resetImpactCount(to: 100)
        await complete(.presetImpactCount(100), on: 0x3A)
        try await reset
        emit(0x3A, 0x01, 0x00)
        #expect(try await angles.next() == .init(x: 1, y: 0))
    }

    @Test func resettingImpactsKeepsTheirStream() async throws {
        let sensor = try await connect().tiltSensor
        async let stream = sensor.impactCounts()
        await confirm(format(0x3A, 3), value: 0x02, 0x00, 0x00, 0x00)
        var counts = try await stream.makeAsyncIterator()
        #expect(try await counts.next() == 2)
        async let reset: Void = sensor.resetImpactCount()
        await complete(.presetImpactCount(0), on: 0x3A)
        try await reset
        emit(0x3A, 0x00, 0x00, 0x00, 0x00)
        #expect(try await counts.next() == 0)
    }

    @Test func changesTiltSettings() async throws {
        let sensor = try await connect().tiltSensor
        async let normal: Void = sensor.useCurrentOrientationAsNormal()
        await confirm(format(0x3A, 5, notifies: false))
        await complete(.setTiltOrientation(6), on: 0x3A)
        try await normal

        async let impacts: Void = sensor.setImpactDetection(threshold: 127, holdoff: .milliseconds(1270))
        await confirm(format(0x3A, 6, notifies: false))
        await complete(.setImpactDetection(threshold: 127, holdoff: 127), on: 0x3A)
        try await impacts
    }

    @Test func refusesImpossibleSettings() async throws {
        let sensor = try await connect().tiltSensor
        await #expect(throws: SensorError.countOutOfRange(-1)) { try await sensor.resetImpactCount(to: -1) }
        await #expect(throws: SensorError.thresholdOutOfRange(128)) {
            try await sensor.setImpactDetection(threshold: 128, holdoff: .milliseconds(100))
        }
        for holdoff in [Duration.zero, .milliseconds(1280), .seconds(-1)] {
            await #expect(throws: SensorError.holdoffOutOfRange(holdoff)) {
                try await sensor.setImpactDetection(threshold: 1, holdoff: holdoff)
            }
        }
        #expect(hub.sent.count == 1)
    }

    // MARK: Button

    /// hw2-6-button. The hub sends 2 after every 1. SPEC-A23
    @Test func reportsTheButton() async throws {
        let moveHub = try await connect()
        let received = Task {
            var states: [Bool] = []
            for try await isPressed in try await moveHub.buttonStates() {
                states.append(isPressed)
                if states.count == 3 { break }
            }
            return states
        }
        await hub.waitForSent(.hubProperties(.enableUpdates(.button)))
        for state: UInt8 in [0, 1, 2, 0] {
            hub.emit(.hubProperties(.update(.button(ButtonState(rawValue: state)))))
        }
        #expect(try await received.value == [false, true, false])
        await hub.waitForSent(.hubProperties(.disableUpdates(.button)))
    }

    @Test func tellsLaterListenersTheCurrentButtonState() async throws {
        let moveHub = try await connect()
        async let firstStream = moveHub.buttonStates()
        await hub.waitForSent(.hubProperties(.enableUpdates(.button)))
        hub.emit(.hubProperties(.update(.button(.pressed))))
        var first = try await firstStream.makeAsyncIterator()
        #expect(try await first.next() == true)
        var second = try await moveHub.buttonStates().makeAsyncIterator()
        #expect(try await second.next() == true)
        #expect(hub.sent.count { $0 == .hubProperties(.enableUpdates(.button)) } == 1)
    }
}
