import Foundation
import LWPCodec
import Testing

@testable import LWPTransport

@Suite(.timeLimit(.minutes(1))) struct HubConnectionTests {
    private let bluetooth = FakeBluetooth()
    private let moveHub = DiscoveredHub(
        id: UUID(), name: "LEGO Move Hub",
        advertisement: Advertisement(manufacturerData: Data([0x97, 0x03, 0x00, 0x40])), rssi: -50)

    private static let never: @Sendable (Duration) async throws -> Void = { _ in
        try await Task.sleep(for: .seconds(3600))
    }

    private func makeConnection() -> HubConnection {
        HubConnection(makeDriver: bluetooth.factory, sleep: Self.never)
    }

    /// Takes a connection all the way to `connected`.
    private func connect(
        _ connection: HubConnection, maxWriteLength: Int = 20, greeting: Message? = nil
    ) async throws -> FakeDriver {
        async let connected: Void = connection.connect(greeting: greeting)
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        await driver.emit(.ready(maxWriteLength: maxWriteLength))
        try await connected
        return driver
    }

    // MARK: Connecting

    @Test func connectsToTheFirstMoveHub() async throws {
        let connection = makeConnection()
        let events = connection.events()
        async let connected: Void = connection.connect()
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        // Neither a hub without manufacturer data nor another type of hub
        await driver.emit(.discovered(DiscoveredHub(id: UUID(), name: nil, advertisement: nil, rssi: -40)))
        await driver.emit(
            .discovered(
                DiscoveredHub(
                    id: UUID(), name: nil,
                    advertisement: Advertisement(manufacturerData: Data([0x97, 0x03, 0x00, 0x41])), rssi: -40)))
        await driver.emit(.discovered(moveHub))
        await driver.emit(.ready(maxWriteLength: 20))
        try await connected

        #expect(
            driver.calls == [
                .startScanning, .stopScanning, .connect(moveHub.id), .write([0x05, 0x00, 0x01, 0x01, 0x05]),
            ])

        async let disconnected: Void = connection.disconnect()
        while !driver.calls.contains(.cancelConnection) { await Task.yield() }
        await driver.emit(.disconnected(reason: nil))
        await disconnected
        var states: [ConnectionState] = []
        for await event in events {
            if case .stateChanged(let state) = event.kind { states.append(state) }
        }
        #expect(
            states == [.scanning, .connecting(moveHub), .connected(maxWriteLength: 20), .disconnected(.closed)])
    }

    @Test func connectsToTheRequestedHub() async throws {
        let other = DiscoveredHub(id: UUID(), name: nil, advertisement: nil, rssi: -40)
        let connection = makeConnection()
        async let connected: Void = connection.connect(to: other.id, greeting: nil)
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        await driver.emit(.discovered(other))
        await driver.emit(.ready(maxWriteLength: 20))
        try await connected
        #expect(driver.calls == [.startScanning, .stopScanning, .connect(other.id)])
    }

    @Test func reportsMissingBluetooth() async {
        let connection = makeConnection()
        let connected = Task { try await connection.connect() }
        await bluetooth.driver().emit(.unavailable(.poweredOff))
        await #expect(throws: HubConnectionError.bluetoothUnavailable(.poweredOff)) { try await connected.value }
    }

    @Test func reportsFailedConnection() async {
        let connection = makeConnection()
        let connected = Task { try await connection.connect() }
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        await driver.emit(.disconnected(reason: "No service"))
        await #expect(throws: HubConnectionError.connectionFailed(reason: "No service")) { try await connected.value }
    }

    @Test(arguments: [false, true])
    func timesOut(hubWasFound: Bool) async {
        let timeout = AsyncStream.makeStream(of: Void.self)
        let connection = HubConnection(
            makeDriver: bluetooth.factory,
            sleep: { duration in
                #expect(duration == .seconds(5))
                for await _ in timeout.stream { break }
            })
        let connected = Task { try await connection.connect(timeout: .seconds(5)) }
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        if hubWasFound { await driver.emit(.discovered(moveHub)) }
        timeout.continuation.yield()
        await #expect(throws: hubWasFound ? HubConnectionError.timedOut : .hubNotFound) { try await connected.value }
        #expect(driver.calls.suffix(2) == [.stopScanning, .cancelConnection])
    }

    @Test func connectingCanBeCancelled() async {
        let connection = makeConnection()
        let task = Task { try await connection.connect() }
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(driver.calls.contains(.stopScanning))
    }

    @Test func closesTheLinkWhenTheGreetingIsCancelled() async throws {
        let connection = makeConnection()
        let task = Task { try await connection.connect() }
        let driver = await bluetooth.driver()
        driver.setCanWrite(false)
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        await driver.emit(.ready(maxWriteLength: 20))
        // `connect` is now past the connection and waits to send its greeting.
        while await connection.pendingWriteCount < 1 { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(driver.calls.contains(.cancelConnection))
        #expect(driver.writes == [])
        await #expect(throws: HubConnectionError.notConnected) { try await connection.send(Data([4, 0, 2, 1])) }
    }

    @Test func reportsProblemsFromWhileTheDriverIsCreated() async {
        let connection = HubConnection(
            makeDriver: { queue, onEvent in
                let driver = FakeDriver(queue: queue, onEvent: onEvent)
                onEvent(.unavailable(.poweredOff))
                return driver
            },
            sleep: Self.never)
        await #expect(throws: HubConnectionError.bluetoothUnavailable(.poweredOff)) { try await connection.connect() }
    }

    @Test func cancellingJustAsTheLinkIsReadyLeavesItClosed() async {
        let connection = makeConnection()
        let task = Task { try await connection.connect() }
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        // `ready` has resumed `connect` already when the cancellation arrives.
        await driver.emit(.ready(maxWriteLength: 20), then: { task.cancel() })
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(driver.writes == [])
        #expect(driver.calls.contains(.cancelConnection))
        await #expect(throws: HubConnectionError.notConnected) { try await connection.send(Data([4, 0, 2, 1])) }
    }

    /// A sleep that never ends, except for `duration`, which ends when the returned continuation yields.
    private func connection(deadline duration: Duration) -> (HubConnection, AsyncStream<Void>.Continuation) {
        let deadline = AsyncStream.makeStream(of: Void.self)
        let connection = HubConnection(
            makeDriver: bluetooth.factory,
            sleep: { requested in
                guard requested == duration else { return try await Self.never(requested) }
                for await _ in deadline.stream { return }
            })
        return (connection, deadline.continuation)
    }

    @Test func disconnectingGivesUpWaitingForTheSystem() async throws {
        let (connection, deadline) = connection(deadline: .seconds(1))
        let events = connection.events()
        let driver = try await connect(connection)
        async let disconnected: Void = connection.disconnect(timeout: .seconds(1))
        while !driver.calls.contains(.cancelConnection) { await Task.yield() }
        // CoreBluetooth never confirms.
        deadline.yield()
        await disconnected
        var states: [ConnectionState] = []
        for await event in events {
            if case .stateChanged(let state) = event.kind { states.append(state) }
        }
        #expect(states.last == .disconnected(.closed))
    }

    @Test func disconnectingWhileConnectingEndsBoth() async {
        let (connection, deadline) = connection(deadline: .seconds(1))
        let connected = Task { try await connection.connect() }
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        async let disconnected: Void = connection.disconnect(timeout: .seconds(1))
        while !driver.calls.contains(.cancelConnection) { await Task.yield() }
        deadline.yield()
        await disconnected
        await #expect(throws: HubConnectionError.closed) { try await connected.value }
    }

    @Test func canBeUsedOnlyOnce() async throws {
        let connection = makeConnection()
        await connection.disconnect()
        await #expect(throws: HubConnectionError.alreadyUsed) { try await connection.connect() }
    }

    // MARK: Receiving

    @Test func deliversMessagesToEveryStream() async throws {
        let connection = makeConnection()
        let first = connection.messages()
        let second = connection.messages()
        let driver = try await connect(connection)
        await driver.emit(.received(Data([0x05, 0x00, 0x04, 0x02, 0x00])))
        await driver.emit(.received(Data([0x04, 0x00])))  // Incomplete
        await driver.emit(.received(Data([0x02, 0x31])))  // The rest
        await driver.emit(.disconnected(reason: nil))

        let expected: [Message] = [.hubAttachedIO(.detached(port: 2)), .hubAction(.hubWillDisconnect)]
        #expect(await first.reduce(into: []) { $0.append($1) } == expected)
        #expect(await second.reduce(into: []) { $0.append($1) } == expected)
    }

    @Test func keepsMessagesThatOvertakeReady() async throws {
        let connection = makeConnection()
        let messages = connection.messages()
        async let connected: Void = connection.connect(greeting: nil)
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(moveHub))
        await driver.emit(.received(Data([0x05, 0x00, 0x04, 0x02, 0x00])))
        await driver.emit(.ready(maxWriteLength: 20))
        try await connected
        await driver.emit(.disconnected(reason: nil))
        #expect(await messages.reduce(into: []) { $0.append($1) } == [.hubAttachedIO(.detached(port: 2))])
    }

    @Test func showsUndecodableFramesOnlyAsEvents() async throws {
        let connection = makeConnection()
        let messages = connection.messages()
        let events = connection.events()
        let driver = try await connect(connection)
        await driver.emit(.received(Data([0x05, 0x00, 0x02, 0x01, 0x00])))
        await driver.emit(.disconnected(reason: nil))

        #expect(await messages.reduce(into: []) { $0.append($1) } == [])
        var errors: [LWPDecodingError] = []
        for await event in events {
            if case .received(_, .failure(let error), _) = event.kind { errors.append(error) }
        }
        #expect(errors == [.trailingBytes(count: 1)])
    }

    @Test func streamsRequestedTooLateEndAtOnce() async throws {
        let connection = makeConnection()
        await connection.disconnect()
        #expect(await connection.messages().reduce(0) { count, _ in count + 1 } == 0)
    }

    // MARK: Sending

    @Test func waitsUntilTheSystemCanWrite() async throws {
        let connection = makeConnection()
        let driver = try await connect(connection)
        driver.setCanWrite(false)

        let first = Task { try await connection.send(.hubAction(.switchOffHub)) }
        // Both `send` calls must have queued up in this order before writing resumes.
        while await connection.pendingWriteCount < 1 { await Task.yield() }
        let second = Task { try await connection.send(.hubAction(.disconnect)) }
        while await connection.pendingWriteCount < 2 { await Task.yield() }
        #expect(driver.writes == [])

        driver.setCanWrite(true)
        await driver.emit(.canWriteAgain)
        try await first.value
        try await second.value
        #expect(driver.writes == [[4, 0, 2, 1], [4, 0, 2, 2]])
    }

    @Test func cancelledWritesAreNotSent() async throws {
        let connection = makeConnection()
        let driver = try await connect(connection)
        driver.setCanWrite(false)
        let task = Task { try await connection.send(.hubAction(.switchOffHub)) }
        while await connection.pendingWriteCount < 1 { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        driver.setCanWrite(true)
        await driver.emit(.canWriteAgain)
        #expect(driver.writes == [])
    }

    @Test func losingTheConnectionFailsPendingWrites() async throws {
        let connection = makeConnection()
        let driver = try await connect(connection)
        driver.setCanWrite(false)
        let task = Task { try await connection.send(.hubAction(.switchOffHub)) }
        while await connection.pendingWriteCount < 1 { await Task.yield() }
        await driver.emit(.disconnected(reason: "Out of range"))
        await #expect(throws: HubConnectionError.connectionLost(reason: "Out of range")) { try await task.value }
        await #expect(throws: HubConnectionError.notConnected) { try await connection.send(Data([4, 0, 2, 1])) }
    }

    @Test func refusesMessagesThatDoNotFit() async throws {
        let connection = makeConnection()
        let driver = try await connect(connection, maxWriteLength: 20)
        await #expect(throws: HubConnectionError.messageTooLong(count: 21, limit: 20)) {
            try await connection.send(Data(repeating: 0, count: 21))
        }
        #expect(driver.writes == [])
    }

    /// derived (LWP 3.1, Common Message Header): the type follows a one- or two-byte length and the hub ID.
    @Test(arguments: [
        [0x0C, 0x00, 0x10, 0x4C], [0x03, 0x00, 0x10], [0x80, 0x01, 0x00, 0x10],
        // The second message of the write
        [0x04, 0x00, 0x02, 0x01, 0x03, 0x00, 0x10],
        // A length too short to reach the type, then a 0x10 the hub might read as one
        [0x02, 0x00, 0x02, 0x03, 0x00, 0x10],
    ] as [[UInt8]])
    func neverSendsGoIntoBootMode(bytes: [UInt8]) async throws {
        let connection = makeConnection()
        let driver = try await connect(connection)
        await #expect(throws: HubConnectionError.bootModeRefused) { try await connection.send(Data(bytes)) }
        #expect(driver.writes == [])
    }

    /// derived (LWP 3.1, Common Message Header): 0x10 elsewhere than at a message type is harmless.
    @Test(arguments: [
        [0x05, 0x00, 0x01, 0x10, 0x05],
        [0x04, 0x00, 0x02, 0x01, 0x08, 0x00, 0x81, 0x00, 0x11, 0x51, 0x00, 0x10],
        [0x03, 0x00], [0x80], [],
    ] as [[UInt8]])
    func letsOtherWritesThrough(bytes: [UInt8]) {
        #expect(!HubConnection.isGoIntoBootMode(Data(bytes)))
    }
}
