import Foundation
import LWPCodec
import Synchronization
import Testing

@testable import LWPTransport

@Suite(.timeLimit(.minutes(1))) struct ReconnectTests {
    private let bluetooth = FakeBluetooth()
    private let clock = ManualClock()
    /// A connection ends when nobody holds it any more.
    private let connections = Kept<HubConnection>()
    private let hub = DiscoveredHub(
        id: UUID(), name: "Move Hub", advertisement: Advertisement(manufacturerData: Data([0x97, 0x03, 0x00, 0x40])),
        rssi: -50)
    /// Every duration is different, so that the tests can tell the timers apart.
    private let policy = ReconnectPolicy(
        initialDelay: .seconds(1), maximumDelay: .seconds(3), attemptTimeout: .seconds(10), timeout: .seconds(60))

    private func connect(
        _ policy: ReconnectPolicy?, greeting: Message? = nil
    ) async throws -> (HubConnection, FakeDriver, AsyncStream<LinkEvent>) {
        let connection = HubConnection(reconnect: policy, makeDriver: bluetooth.factory, sleep: clock.sleep)
        connections.keep(connection)
        let events = connection.events()
        async let connected: Void = connection.connect(timeout: .seconds(30), greeting: greeting)
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(hub))
        await driver.emit(.ready(maxWriteLength: 20))
        try await connected
        return (connection, driver, events)
    }

    /// Only once the events have ended.
    private func states(_ events: AsyncStream<LinkEvent>) async -> [ConnectionState] {
        await events.reduce(into: []) { if case .stateChanged(let state) = $1.kind { $0.append(state) } }
    }

    private func waitForAttempts(_ count: Int, _ driver: FakeDriver) async {
        // One more for the first connection.
        while driver.calls.count(where: { $0 == .connect(hub.id) }) < count + 1, !Task.isCancelled { await Task.yield() }
    }

    @Test func waitsLongerAndLonger() {
        #expect((1...6).map(policy.delay) == [.seconds(1), .seconds(2), .seconds(3), .seconds(3), .seconds(3), .seconds(3)])
        #expect(ReconnectPolicy(initialDelay: .zero).delay(beforeAttempt: 1_000_000) == .zero)
        #expect(ReconnectPolicy(initialDelay: .seconds(9)).delay(beforeAttempt: 1) == .seconds(8))
    }

    @Test func reconnectsToTheSameHubAndKeepsItsStreams() async throws {
        let (connection, driver, events) = try await connect(policy)
        let messages = connection.messages()
        await driver.emit(.received(Data([0x05, 0x00])))  // Half a message, lost with the link
        await driver.emit(.disconnected(reason: "Out of range"))
        await #expect(throws: HubConnectionError.notConnected) { try await connection.send(.hubAction(.switchOffHub)) }

        await clock.finish(.seconds(1))
        await waitForAttempts(1, driver)
        // As with the first connection, a message may overtake `ready`.
        await driver.emit(.received(Data([0x05, 0x00, 0x04, 0x02, 0x00])))
        await driver.emit(.ready(maxWriteLength: 20))
        try await connection.send(.hubProperties(.requestUpdate(.rssi)))
        #expect(driver.writes == [[0x05, 0x00, 0x01, 0x05, 0x05]])
        while !clock.pending.isEmpty, !Task.isCancelled { await Task.yield() }

        // The next loss starts from the beginning.
        await driver.emit(.disconnected(reason: nil))
        await clock.finish(.seconds(1))
        await waitForAttempts(2, driver)
        await connection.disconnect()
        #expect(await messages.reduce(into: []) { $0.append($1) } == [.hubAttachedIO(.detached(port: 2))])
        #expect(
            await states(events) == [
                .scanning, .connecting(hub), .connected(maxWriteLength: 20),
                .reconnecting(attempt: 1, reason: "Out of range"), .connecting(hub), .connected(maxWriteLength: 20),
                .reconnecting(attempt: 1, reason: nil), .connecting(hub), .disconnected(.closed),
            ])
    }

    @Test func triesAgainUntilTimeIsUp() async throws {
        let (_, driver, events) = try await connect(policy)
        await driver.emit(.disconnected(reason: "Out of range"))
        await clock.finish(.seconds(1))
        await waitForAttempts(1, driver)
        await clock.finish(.seconds(10))
        // The system confirms the end of the first attempt, which must not count as that of the second.
        while driver.calls.last != .cancelConnection, !Task.isCancelled { await Task.yield() }
        await driver.emit(.disconnected(reason: nil))
        await clock.finish(.seconds(2))
        await waitForAttempts(2, driver)
        await driver.emit(.disconnected(reason: "Failed"))
        await clock.finish(.seconds(60))
        #expect(
            await states(events).dropFirst(3) == [
                .reconnecting(attempt: 1, reason: "Out of range"), .connecting(hub),
                .reconnecting(attempt: 2, reason: "Timed out"), .connecting(hub),
                .reconnecting(attempt: 3, reason: "Failed"),
                // The reason of the loss, not of the last attempt
                .disconnected(.connectionLost(reason: "Out of range")),
            ])
        while !clock.pending.isEmpty, !Task.isCancelled { await Task.yield() }
    }

    /// hw1-5-silent and hw5-5-off: the hub announces both before it goes. SPEC-A36
    @Test(arguments: [[0x04, 0x00, 0x02, 0x30], [0x04, 0x00, 0x02, 0x31]] as [[UInt8]])
    func acceptsThatTheHubWasSwitchedOff(announcement: [UInt8]) async throws {
        let (_, driver, events) = try await connect(policy)
        await driver.emit(.received(Data(announcement)))
        await driver.emit(.disconnected(reason: nil))
        #expect(await states(events).last == .disconnected(.closedByHub))
        #expect(driver.calls.count { $0 == .connect(hub.id) } == 1)
    }

    @Test func doesNotReconnectWithoutAPolicy() async throws {
        let (_, driver, events) = try await connect(nil)
        await driver.emit(.disconnected(reason: "Out of range"))
        #expect(await states(events).last == .disconnected(.connectionLost(reason: "Out of range")))
    }

    @Test(arguments: [false, true])
    func canBeDisconnectedWhileReconnecting(duringAttempt: Bool) async throws {
        let (connection, driver, events) = try await connect(policy)
        await driver.emit(.disconnected(reason: nil))
        if duringAttempt {
            await clock.finish(.seconds(1))
            await waitForAttempts(1, driver)
        }
        await connection.disconnect()
        #expect(await states(events).last == .disconnected(.closed))
        #expect(driver.calls.last == .cancelConnection)
        while !clock.pending.isEmpty, !Task.isCancelled { await Task.yield() }
    }

    @Test func givesUpWhenBluetoothIsTurnedOff() async throws {
        let (_, driver, events) = try await connect(policy)
        await driver.emit(.disconnected(reason: nil))
        await driver.emit(.unavailable(.poweredOff))
        #expect(await states(events).last == .disconnected(.bluetoothUnavailable(.poweredOff)))
    }

    @Test func dropsWritesThatWereWaiting() async throws {
        let (connection, driver, _) = try await connect(policy)
        driver.setCanWrite(false)
        let write = Task { try await connection.send(.hubAction(.switchOffHub)) }
        while await connection.pendingWriteCount < 1, !Task.isCancelled { await Task.yield() }
        await driver.emit(.disconnected(reason: "Out of range"))
        await #expect(throws: HubConnectionError.connectionLost(reason: "Out of range")) { try await write.value }

        driver.setCanWrite(true)
        await clock.finish(.seconds(1))
        await waitForAttempts(1, driver)
        await driver.emit(.ready(maxWriteLength: 20))
        await driver.emit(.canWriteAgain)
        #expect(driver.writes == [])
    }

    /// The hub switches itself off if it hears nothing. SPEC-A11
    @Test func greetsAgain() async throws {
        let (_, driver, _) = try await connect(policy, greeting: .hubProperties(.requestUpdate(.rssi)))
        await driver.emit(.disconnected(reason: nil))
        await clock.finish(.seconds(1))
        await waitForAttempts(1, driver)
        await driver.emit(.ready(maxWriteLength: 20))
        while driver.writes.count < 2, !Task.isCancelled { await Task.yield() }
        #expect(driver.writes == Array(repeating: [0x05, 0x00, 0x01, 0x05, 0x05], count: 2))
    }

    @Test func neverRepeatsAMotorCommandAsGreeting() async throws {
        let brake = PortOutputCommand(
            port: 0, execution: .init(immediately: true, feedback: true), command: .startPower(.brake))
        let (connection, driver, _) = try await connect(policy, greeting: .portOutputCommand(brake))
        await driver.emit(.disconnected(reason: nil))
        await clock.finish(.seconds(1))
        await waitForAttempts(1, driver)
        await driver.emit(.ready(maxWriteLength: 20))
        for _ in 0..<1000 { await Task.yield() }
        try await connection.send(.hubProperties(.requestUpdate(.rssi)))
        #expect(driver.writes.count == 2)
    }
}

private final class Kept<Element: Sendable>: Sendable {
    private let elements = Mutex<[Element]>([])
    func keep(_ element: Element) { elements.withLock { $0.append(element) } }
}
