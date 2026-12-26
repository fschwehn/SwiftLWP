import Foundation
import LWPCodec
import LWPTransport
import Testing

@testable import BoostKit

/// After a loss the hub announces its ports as after any other connection (hw5-3-range).
@Suite(.timeLimit(.minutes(1))) struct ReconnectTests {
    private let hub: FakeHub
    private let session: HubSession
    private let moveHub: MoveHub

    private static let nameRequest = Message.hubProperties(.requestUpdate(.advertisingName))
    private static let enableButton = Message.hubProperties(.enableUpdates(.button))

    init() async throws {
        hub = FakeHub(recording: try Recording.hw1.get())
        session = HubSession(link: hub, sleep: Timeouts(expiring: []).sleep)
        moveHub = MoveHub(session: session)
        try await moveHub.connect()
    }

    private func setup(_ port: PortID, _ mode: UInt8, notifies: Bool = true) -> PortInputFormat {
        PortInputFormat(port: port, mode: mode, deltaInterval: 1, notificationsEnabled: notifies)
    }

    private func confirm(_ format: PortInputFormat, times: Int = 1, value: UInt8...) async {
        await hub.waitForSent(.portInputFormatSetupSingle(format), times: times)
        hub.emit(.portInputFormatSingle(format))
        hub.emit(.portValueSingle(PortValueSingle(port: format.port, data: Data(value))))
    }

    private func feedback(_ port: PortID, _ status: PortOutputCommandFeedback.Status) {
        hub.emit(.portOutputCommandFeedback(PortOutputCommandFeedback(ports: [.init(port: port, status: status)])))
    }

    private func command(_ port: PortID, _ command: PortOutputCommand.Command) -> Message {
        .portOutputCommand(
            PortOutputCommand(port: port, execution: .init(immediately: true, feedback: true), command: command))
    }

    private func waitFor(_ state: MoveHub.ConnectionState) async {
        while await moveHub.connectionState != state, !Task.isCancelled { await Task.yield() }
    }

    private func settle() async { for _ in 0..<1000 { await Task.yield() } }

    private var motorCommands: [Message] { hub.sent.filter { $0.type == .portOutputCommand } }

    // MARK: Streams

    @Test func streamsGoOn() async throws {
        let sensor = try await moveHub.tiltSensor
        async let stream = sensor.directions()
        await confirm(setup(0x3A, 1), value: 0x00)
        var directions = try await stream.makeAsyncIterator()
        #expect(try await directions.next() == .level)

        hub.loseLink()
        await waitFor(.reconnecting)
        await #expect(throws: HubError.notConnected) { try await sensor.directions() }
        await #expect(throws: HubError.notConnected) { try await moveHub.motorA }
        await #expect(throws: HubError.notConnected) { try await moveHub.describe(0x00) }
        // Reported again for every failed attempt.
        hub.loseLink()
        hub.restoreLink()
        await hub.waitForSent(Self.nameRequest, times: 2)
        // Before the hub has confirmed the mode, nobody knows what this means.
        hub.emit(.portValueSingle(PortValueSingle(port: 0x3A, data: Data([0x07]))))
        await confirm(setup(0x3A, 1), times: 2, value: 0x09)
        #expect(try await directions.next() == .front)
        await waitFor(.connected)
        #expect(hub.sent.count { $0 == Self.nameRequest } == 2)
    }

    @Test func streamsOfAMissingSensorEnd() async throws {
        let sensor = try #require(await moveHub.colorDistanceSensors.first)
        async let stream = sensor.ambientLight()
        await confirm(setup(0x03, 4), value: 0x07)
        var values = try await stream.makeAsyncIterator()
        #expect(try await values.next() == 7)
        hub.loseLink()
        hub.restoreLink(without: [0x03])
        await #expect(throws: HubError.nothingAttached(0x03)) { try await values.next() }
        await waitFor(.connected)
    }

    @Test func streamsOfAnExchangedSensorEnd() async throws {
        let sensor = try #require(await moveHub.colorDistanceSensors.first)
        async let stream = sensor.ambientLight()
        await confirm(setup(0x03, 4), value: 0x07)
        var values = try await stream.makeAsyncIterator()
        #expect(try await values.next() == 7)
        hub.loseLink()
        hub.emit(
            .hubAttachedIO(
                .attached(
                    port: 0x03, type: .externalMotorWithTacho, hardwareRevision: VersionNumber(rawValue: 0),
                    softwareRevision: VersionNumber(rawValue: 0))))
        hub.restoreLink(without: [0x03])
        await #expect(throws: HubError.nothingAttached(0x03)) { try await values.next() }
        #expect(hub.sent.count { $0 == .portInputFormatSetupSingle(setup(0x03, 4)) } == 1)
    }

    @Test func abandonedStreamsAreNotRestored() async throws {
        let sensor = try await moveHub.tiltSensor
        let listening = Task { for try await _ in try await sensor.angles() {} }
        await confirm(setup(0x3A, 0), value: 0x00, 0x00)
        await settle()
        hub.loseLink()
        await waitFor(.reconnecting)
        listening.cancel()
        try await listening.value
        await settle()
        hub.restoreLink()
        await waitFor(.connected)
        #expect(hub.sent.count { $0.type == .portInputFormatSetupSingle } == 1)
    }

    @Test func aRejectedModeEndsOnlyItsStreams() async throws {
        let sensor = try await moveHub.tiltSensor
        async let stream = sensor.directions()
        await confirm(setup(0x3A, 1), value: 0x00)
        var directions = try await stream.makeAsyncIterator()
        _ = try await directions.next()
        hub.loseLink()
        hub.restoreLink()
        await hub.waitForSent(.portInputFormatSetupSingle(setup(0x3A, 1)), times: 2)
        hub.emit(.genericError(GenericError(command: .portInputFormatSetupSingle, code: .invalidUse)))
        await #expect(throws: HubError.rejected(.portInputFormatSetupSingle, .invalidUse)) {
            try await directions.next()
        }
        await waitFor(.connected)
    }

    @Test func buttonStatesGoOn() async throws {
        async let stream = moveHub.buttonStates()
        await hub.waitForSent(Self.enableButton)
        hub.emit(.hubProperties(.update(.button(.released))))
        var states = try await stream.makeAsyncIterator()
        #expect(try await states.next() == false)
        hub.loseLink()
        hub.restoreLink()
        await hub.waitForSent(Self.enableButton, times: 2)
        // Nothing new, so nothing is reported.
        hub.emit(.hubProperties(.update(.button(.released))))
        await waitFor(.connected)
        hub.emit(.hubProperties(.update(.button(.pressed))))
        #expect(try await states.next() == true)
    }

    /// The link breaks again while the first restoration is under way.
    @Test func survivesASecondLoss() async throws {
        let sensor = try await moveHub.tiltSensor
        async let stream = sensor.directions()
        await confirm(setup(0x3A, 1), value: 0x00)
        var directions = try await stream.makeAsyncIterator()
        _ = try await directions.next()
        hub.loseLink()
        hub.restoreLink()
        await hub.waitForSent(.portInputFormatSetupSingle(setup(0x3A, 1)), times: 2)
        hub.loseLink()
        hub.restoreLink()
        await confirm(setup(0x3A, 1), times: 3, value: 0x05)
        #expect(try await directions.next() == .left)
        await waitFor(.connected)
    }

    /// hw5-3-range from 70.3 s on: the link broke while the motor was turning, and tilt sensor and button were in use.
    @Test func restoresEverythingAsRecorded() async throws {
        let sensor = try await moveHub.tiltSensor
        async let angleStream = sensor.angles()
        await confirm(setup(0x3A, 0), value: 0x00, 0x00)
        var angles = try await angleStream.makeAsyncIterator()
        _ = try await angles.next()
        async let buttonStream = moveHub.buttonStates()
        await hub.waitForSent(Self.enableButton)
        hub.emit(.hubProperties(.update(.button(.released))))
        _ = try await buttonStream
        let motor = try await moveHub.motorA
        let before = hub.sent.count
        let run = Task { try await motor.run(for: .seconds(2), speed: -30, maxPower: 50) }
        await hub.waitForSent(before + 1)

        hub.stopAnswering()
        hub.loseLink()
        await #expect(throws: HubError.connectionLost) { try await run.value }
        hub.emit(.connected(maxWriteLength: 20))
        // The next command of `boostctl soak` was sent at 76.866 s.
        let frames = try RecordedFrame.all(in: "hw5-3-range").filter { (75.7..<76.8).contains($0.time) }
        var recorded: [Message] = []
        for frame in frames {
            if frame.isSent {
                recorded.append(frame.message)
                await hub.waitForSent(before + 1 + recorded.count)
            } else {
                hub.emit(frame.message)
            }
        }
        await waitFor(.connected)
        // The brake and the setup of the sensor are sent independently, so their order may differ.
        #expect(recorded.count == 4)
        #expect(hub.sent.count == before + 1 + recorded.count)
        #expect(Set(hub.sent.dropFirst(before + 1)) == Set(recorded))
        #expect(try await angles.next() != nil)
    }

    // MARK: Commands

    @Test func interruptedMovementsFailAndAreBraked() async throws {
        let motor = try await moveHub.motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        await settle()
        hub.loseLink()
        await #expect(throws: HubError.connectionLost) { try await run.value }
        await #expect(throws: HubError.notConnected) { try await motor.stop() }

        hub.restoreLink()
        await waitFor(.connected)
        await settle()
        #expect(
            motorCommands == [
                command(
                    0x00,
                    .startSpeedForDegrees(360, speed: 50, maxPower: 100, endState: .brake, profiles: [])),
                command(0x00, .startPower(.brake)),
            ])
        feedback(0x00, [.idle, .completed])

        // Once is enough.
        hub.loseLink()
        await waitFor(.reconnecting)
        hub.restoreLink()
        await waitFor(.connected)
        await settle()
        #expect(motorCommands.count == 2)
    }

    @Test func finishedMovementsAreLeftAlone() async throws {
        let motor = try await moveHub.motorA
        let start = Task { try await motor.start(speed: 20) }
        await hub.waitForSent(2)
        feedback(0x00, [.idle, .completed])
        try await start.value
        hub.loseLink()
        hub.restoreLink()
        await waitFor(.reconnecting)
        await waitFor(.connected)
        await settle()
        #expect(motorCommands.count == 1)
    }

    /// The brake may not have reached the hub.
    @Test func repeatsABrakeThatWasCutOff() async throws {
        let motor = try await moveHub.motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        await hub.waitForSent(command(0x00, .startPower(.brake)))
        feedback(0x00, [.inProgress, .discarded])
        hub.loseLink()
        hub.restoreLink()
        await hub.waitForSent(command(0x00, .startPower(.brake)), times: 2)
    }

    @Test func requestsFail() async throws {
        hub.stopAnswering()
        let request = Task { try await session.property(.firmwareVersion) }
        await hub.waitForSent(2)
        hub.loseLink()
        await #expect(throws: HubError.connectionLost) { try await request.value }
    }

    /// The connection knows of the loss before the session does.
    @Test func explainsWhySendingFailed() async throws {
        hub.failSending(with: .connectionLost(reason: "Out of range"))
        await #expect(throws: HubError.connectionLost) { try await session.property(.firmwareVersion) }
        let motor = try await moveHub.motorA
        await #expect(throws: HubError.connectionLost) { try await motor.stop() }
        hub.failSending(with: .notConnected)
        await #expect(throws: HubError.notConnected) { try await motor.stop() }
    }

    // MARK: The end

    @Test func everythingEndsWhenTheHubDoesNotComeBack() async throws {
        let states = await moveHub.connectionStates()
        let sensor = try await moveHub.tiltSensor
        async let stream = sensor.directions()
        await confirm(setup(0x3A, 1), value: 0x00)
        var directions = try await stream.makeAsyncIterator()
        _ = try await directions.next()
        hub.loseLink()
        hub.emit(.disconnected(.connectionLost(reason: "Out of range")))
        await #expect(throws: HubError.connectionLost) { try await directions.next() }
        #expect(await states.reduce(into: []) { $0.append($1) } == [.connected, .reconnecting, .disconnected])
        // Too late to see anything else
        #expect(await moveHub.connectionStates().reduce(into: []) { $0.append($1) } == [.disconnected])
    }

    /// The link is back, but the hub says nothing.
    @Test func givesUpIfTheHubDoesNotAnswer() async throws {
        let hub = FakeHub(recording: try Recording.hw1.get())
        let moveHub = MoveHub(session: HubSession(link: hub, sleep: Timeouts(expiring: [1]).sleep))
        try await moveHub.connect()
        let states = await moveHub.connectionStates()
        hub.stopAnswering()
        hub.loseLink()
        hub.restoreLink()
        #expect(await states.reduce(into: []) { $0.append($1) } == [.connected, .reconnecting, .disconnected])
    }
}
