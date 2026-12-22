import Foundation
import LWPCodec
import LWPTransport
import Testing

@testable import BoostKit

/// The feedback here is what the hub sent in HW-3 in the same situations, unless a test says otherwise.
@Suite(.timeLimit(.minutes(1))) struct MotorTests {
    private let hub: FakeHub

    init() throws {
        hub = FakeHub(recording: try Recording.hw1.get())
    }

    /// The connection takes one message, so the first motor command is message 1.
    private func connect(expiring: Set<Int> = []) async throws -> MoveHub {
        let session = HubSession(link: hub, sleep: Timeouts(expiring: expiring).sleep)
        let moveHub = MoveHub(session: session)
        try await moveHub.connect()
        return moveHub
    }

    private func feedback(_ port: PortID, _ status: PortOutputCommandFeedback.Status) {
        hub.emit(.portOutputCommandFeedback(PortOutputCommandFeedback(ports: [.init(port: port, status: status)])))
    }

    private var lastCommand: PortOutputCommand? {
        if case .portOutputCommand(let command)? = hub.sent.last { command } else { nil }
    }

    private static let brake = PortOutputCommand.Command.startPower(.brake)

    /// Lets everything that can happen without another message happen.
    private func settle() async { for _ in 0..<1000 { await Task.yield() } }

    // MARK: Finding motors

    @Test func findsTheMotors() async throws {
        let moveHub = try await connect()
        #expect(try await moveHub.motorA.port == 0x00)
        #expect(try await moveHub.motorB.port == 0x01)
        #expect(try await moveHub.motorsAB.port == 0x10)
        #expect(await moveHub.externalMotors.map(\.port) == [0x02])
    }

    @Test func findsNoMotorsWithoutAConnection() async throws {
        let moveHub = MoveHub(session: HubSession(link: hub))
        await #expect(throws: HubError.motorNotFound) { try await moveHub.motorA }
        #expect(await moveHub.externalMotors.isEmpty)
    }

    // MARK: Waiting

    @Test func runReturnsWhenTheTargetIsReached() async throws {
        let motor = try await connect().motorA
        let run = Task { try await motor.run(degrees: 360, speed: -50, endState: .hold) }
        await hub.waitForSent(2)
        #expect(
            lastCommand
                == PortOutputCommand(
                    port: 0x00, execution: .init(immediately: true, feedback: true),
                    command: .startSpeedForDegrees(360, speed: -50, maxPower: 100, endState: .hold, profiles: [])))
        feedback(0x00, .inProgress)
        // Another port must not matter.
        feedback(0x01, [.idle, .completed])
        feedback(0x00, [.idle, .completed])
        try await run.value
        #expect(hub.sent.count == 2)
    }

    @Test func startReturnsWhenAccepted() async throws {
        let motor = try await connect().motorA
        let start = Task { try await motor.start(speed: 20) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        try await start.value
    }

    /// Recorded in hw1-4-probes: StartPower is over at once.
    @Test func startReturnsWhenCompletedAtOnce() async throws {
        let motor = try await connect().motorA
        let start = Task { try await motor.start(power: 30) }
        await hub.waitForSent(2)
        hub.emit(try Message(decoding: Data([0x05, 0x00, 0x82, 0x00, 0x0A])))
        try await start.value
    }

    /// Decision D3
    @Test func throwsWhenStalled() async throws {
        let motor = try await connect().motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        feedback(0x00, [.idle, .discarded])
        await #expect(throws: MotorError.interrupted) { try await run.value }
        #expect(hub.sent.count == 2)
    }

    @Test func aNewCommandInterruptsTheOldOne() async throws {
        let motor = try await connect().motorA
        let first = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        let second = Task { try await motor.run(for: .seconds(1), speed: 50) }
        await hub.waitForSent(3)
        feedback(0x00, [.inProgress, .discarded])
        await #expect(throws: MotorError.interrupted) { try await first.value }
        feedback(0x00, [.idle, .completed])
        try await second.value
    }

    /// As in hw3-3-buffer. SPEC-A7
    @Test func aSingleMotorInterruptsThePair() async throws {
        let moveHub = try await connect()
        let (pair, motor) = (try await moveHub.motorsAB, try await moveHub.motorA)
        let both = Task { try await pair.run(degrees: 360, speedA: 50, speedB: 50) }
        await hub.waitForSent(2)
        feedback(0x10, .inProgress)
        let single = Task { try await motor.run(degrees: 90, speed: 50) }
        await hub.waitForSent(3)
        hub.emit(try Message(decoding: Data([0x07, 0x00, 0x82, 0x10, 0x0C, 0x00, 0x01])))
        await #expect(throws: MotorError.interrupted) { try await both.value }
        feedback(0x00, [.idle, .completed])
        try await single.value
    }

    // MARK: Buffering

    @Test func buffersOneCommand() async throws {
        let motor = try await connect().motorA
        let first = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        let second = Task { try await motor.run(degrees: 90, speed: 50, start: .afterCurrent) }
        await hub.waitForSent(3)
        #expect(lastCommand?.execution.rawValue == 0x01)
        await #expect(throws: MotorError.bufferFull) {
            try await motor.run(degrees: 45, speed: 50, start: .afterCurrent)
        }
        #expect(hub.sent.count == 3)

        feedback(0x00, .busyFull)
        feedback(0x00, [.inProgress, .completed])
        try await first.value
        feedback(0x00, [.idle, .completed])
        try await second.value
    }

    // MARK: Cancelling. Decision D2

    @Test func cancellingBrakes() async throws {
        let motor = try await connect().motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        await hub.waitForSent(3)
        #expect(
            lastCommand
                == PortOutputCommand(
                    port: 0x00, execution: .init(immediately: true, feedback: true), command: Self.brake))
        // The hub's answer to the brake must not be taken for that of the next command.
        let next = Task { try await motor.run(degrees: 90, speed: 50) }
        await hub.waitForSent(4)
        feedback(0x00, [.idle, .discarded, .completed])
        feedback(0x00, .inProgress)
        feedback(0x00, [.idle, .completed])
        try await next.value
        #expect(hub.sent.count == 4)
    }

    /// Braking at once would also stop the command in progress, which has not been cancelled.
    @Test func cancellingABufferedCommandWaitsForItsTurn() async throws {
        let motor = try await connect().motorA
        let first = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        let second = Task { try await motor.run(degrees: 90, speed: 50, start: .afterCurrent) }
        await hub.waitForSent(3)
        feedback(0x00, .busyFull)
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        await settle()
        #expect(hub.sent.count == 3)

        feedback(0x00, [.inProgress, .completed])
        try await first.value
        await hub.waitForSent(4)
        #expect(lastCommand?.command == Self.brake)
    }

    @Test func cancellingDoesNotStopTheSuccessor() async throws {
        let motor = try await connect().motorA
        let first = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        let second = Task { try await motor.run(degrees: 90, speed: 50) }
        await hub.waitForSent(3)
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        feedback(0x00, [.inProgress, .discarded])
        feedback(0x00, [.idle, .completed])
        try await second.value
        #expect(hub.sent.count == 3)
    }

    @Test func cancelledBeforehandSendsNothing() async throws {
        let motor = try await connect().motorA
        let run = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await motor.run(degrees: 360, speed: 50)
        }
        await #expect(throws: CancellationError.self) { try await run.value }
        await settle()
        #expect(hub.sent.count == 1)
    }

    /// Without the wait, the connection could be gone before the brake is sent.
    @Test func disconnectingWaitsForTheBrake() async throws {
        let moveHub = try await connect()
        let motor = try await moveHub.motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        let disconnecting = Task { await moveHub.disconnect() }
        await hub.waitForSent(3)
        #expect(lastCommand?.command == Self.brake)
        await settle()
        #expect(!(await moveHub.attachedDevices.isEmpty))
        feedback(0x00, [.idle, .discarded, .completed])
        await disconnecting.value
        #expect(await moveHub.attachedDevices.isEmpty)
    }

    // MARK: Problems

    @Test func brakesIfTheHubDoesNotAnswer() async throws {
        let motor = try await connect(expiring: [1]).motorA
        await #expect(throws: HubError.timedOut(.portOutputCommand)) {
            try await motor.run(degrees: 360, speed: 50)
        }
        await hub.waitForSent(3)
        #expect(lastCommand?.command == Self.brake)
    }

    @Test func settingsDoNotBrake() async throws {
        let motor = try await connect(expiring: [1]).motorA
        await #expect(throws: HubError.timedOut(.portOutputCommand)) {
            try await motor.setAccelerationTime(.seconds(1))
        }
        await settle()
        #expect(hub.sent.count == 2)
    }

    /// Sent immediately, they would end the running command as far as the hub's feedback goes. SPEC-A29
    @Test(arguments: [true, false])
    func settingsDoNotInterrupt(isPair: Bool) async throws {
        let moveHub = try await connect()
        let (motor, pair) = (try await moveHub.motorA, try await moveHub.motorsAB)
        let port: PortID = isPair ? pair.port : motor.port
        let run = Task {
            if isPair {
                try await pair.run(degrees: 720, speedA: 30, speedB: 30)
            } else {
                try await motor.run(degrees: 720, speed: 30)
            }
        }
        await hub.waitForSent(2)
        feedback(port, .inProgress)
        let setting = Task {
            if isPair {
                try await pair.setDecelerationTime(.milliseconds(500))
            } else {
                try await motor.setAccelerationTime(.milliseconds(500))
            }
        }
        await hub.waitForSent(3)
        #expect(lastCommand?.execution.rawValue == 0x01)
        feedback(port, .busyFull)
        try await setting.value
        feedback(port, [.idle, .completed])
        try await run.value
    }

    /// The error names no port. SPEC-A12
    @Test func anErrorGoesToTheOldestUnansweredCommand() async throws {
        let moveHub = try await connect()
        let (motorA, motorB) = (try await moveHub.motorA, try await moveHub.motorB)
        let first = Task { try await motorA.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        let second = Task { try await motorB.run(degrees: 360, speed: 50) }
        await hub.waitForSent(3)
        hub.emit(.genericError(GenericError(command: .portOutputCommand, code: .invalidUse)))
        await #expect(throws: HubError.rejected(.portOutputCommand, .invalidUse)) { try await second.value }
        feedback(0x00, [.idle, .completed])
        try await first.value
    }

    @Test func failsWhenTheMotorIsUnplugged() async throws {
        let moveHub = try await connect()
        let motor = try #require(await moveHub.externalMotors.first)
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        hub.emit(.hubAttachedIO(.detached(port: 0x02)))
        await #expect(throws: HubError.nothingAttached(0x02)) { try await run.value }
        await #expect(throws: HubError.nothingAttached(0x02)) { try await motor.stop() }
        #expect(hub.sent.count == 2)
    }

    @Test func failsWhenTheConnectionEnds() async throws {
        let motor = try await connect().motorA
        let run = Task { try await motor.run(degrees: 360, speed: 50) }
        await hub.waitForSent(2)
        feedback(0x00, .inProgress)
        await hub.disconnect()
        await #expect(throws: HubError.notConnected) { try await run.value }
        await #expect(throws: HubError.notConnected) { try await motor.stop() }
        #expect(hub.sent.count == 2)
    }

    // MARK: Parameters

    @Test func refusesImpossibleValues() async throws {
        let moveHub = try await connect()
        let (motor, pair) = (try await moveHub.motorA, try await moveHub.motorsAB)
        await #expect(throws: MotorError.speedOutOfRange(101)) { try await motor.start(speed: 101) }
        // 127 would mean "brake".
        await #expect(throws: MotorError.powerOutOfRange(127)) { try await motor.start(power: 127) }
        await #expect(throws: MotorError.powerOutOfRange(-1)) { try await motor.start(speed: 1, maxPower: -1) }
        await #expect(throws: MotorError.speedOutOfRange(0)) { try await motor.run(degrees: 1, speed: 0) }
        await #expect(throws: MotorError.degreesOutOfRange(-90)) { try await motor.run(degrees: -90, speed: 1) }
        await #expect(throws: MotorError.speedOutOfRange(-5)) { try await motor.go(to: 0, speed: -5) }
        await #expect(throws: MotorError.positionOutOfRange(.max)) { try await motor.go(to: .max, speed: 5) }
        await #expect(throws: MotorError.durationOutOfRange(.seconds(33))) {
            try await motor.run(for: .seconds(33), speed: 5)
        }
        await #expect(throws: MotorError.durationOutOfRange(.seconds(11))) {
            try await motor.setAccelerationTime(.seconds(11))
        }
        await #expect(throws: MotorError.speedOutOfRange(0)) {
            try await pair.run(degrees: 1, speedA: 0, speedB: 0)
        }
        await #expect(throws: MotorError.degreesOutOfRange(10_000_001)) {
            try await pair.run(degrees: 10_000_001, speedA: 1, speedB: 1)
        }
        #expect(hub.sent.count == 1)
    }

    @Test func pairUsesTheVirtualPort() async throws {
        let pair = try await connect().motorsAB
        let run = Task { try await pair.go(toA: 90, b: -90, speed: 40, maxPower: 50) }
        await hub.waitForSent(2)
        #expect(lastCommand?.port == 0x10)
        #expect(
            lastCommand?.command
                == .goToPositions(90, -90, speed: 40, maxPower: 50, endState: .brake, profiles: []))
        feedback(0x10, .inProgress)
        feedback(0x10, [.idle, .completed])
        try await run.value
    }
}
