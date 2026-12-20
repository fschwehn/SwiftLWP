import Foundation
import LWPCodec

/// A connection to one hub, from scanning to disconnecting. Can be used once.
///
/// The hub announces its ports as soon as it is connected, so call `messages()` *before* `connect()`:
///
///     let connection = HubConnection()
///     let messages = connection.messages()
///     try await connection.connect()
public actor HubConnection {
    private enum Phase {
        case idle
        case waitingForBluetooth
        case scanning
        case connecting
        case connected(maxWriteLength: Int)
        case disconnecting
        case closed
    }

    private struct PendingWrite {
        var id: Int
        var data: Data
        var continuation: CheckedContinuation<Void, any Error>
    }

    /// CoreBluetooth calls back on this queue, which is also the actor's executor. Events therefore arrive in order
    /// and without a hop.
    private let queue = DispatchSerialQueue(label: "SwiftLWP.HubConnection")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let makeDriver: BluetoothDriverFactory
    private let sleep: @Sendable (Duration) async throws -> Void
    private nonisolated let messageBroadcaster = Broadcaster<Message>()
    private nonisolated let eventBroadcaster = Broadcaster<LinkEvent>()

    private var phase = Phase.idle
    private var driver: (any BluetoothDriver)?
    private var wantedHub: UUID?
    private var connectContinuation: CheckedContinuation<Void, any Error>?
    /// Why the connection was closed, once it is.
    private var closeError: HubConnectionError?
    private var disconnectContinuations: [CheckedContinuation<Void, Never>] = []
    private var assembler = FrameAssembler()
    private var pendingWrites: [PendingWrite] = []
    private var nextWriteID = 0

    public init() {
        self.init(
            makeDriver: { CoreBluetoothDriver(queue: $0, onEvent: $1) },
            sleep: { try await Task.sleep(for: $0) })
    }

    init(makeDriver: @escaping BluetoothDriverFactory, sleep: @escaping @Sendable (Duration) async throws -> Void) {
        self.makeDriver = makeDriver
        self.sleep = sleep
    }

    // MARK: Streams

    /// Messages from the hub, starting now. Ends when the connection does. Frames that cannot be decoded are left
    /// out here, but appear in `events()`.
    public nonisolated func messages() -> AsyncStream<Message> {
        messageBroadcaster.stream()
    }

    /// Everything that happens from now on, including raw bytes. Ends when the connection does.
    public nonisolated func events() -> AsyncStream<LinkEvent> {
        eventBroadcaster.stream()
    }

    // MARK: Connecting

    /// Waits for a hub to advertise itself (press its green button) and connects to it.
    ///
    /// - Parameters:
    ///   - id: The hub to connect to, or nil for the first Move Hub.
    ///   - timeout: For the whole process, including the search.
    ///   - greeting: Sent at once, because the hub switches itself off after about 9 s without any message. SPEC-A11
    public func connect(
        to id: UUID? = nil, timeout: Duration = .seconds(30),
        greeting: Message? = .hubProperties(.requestUpdate(.advertisingName))
    ) async throws {
        guard case .idle = phase else { throw HubConnectionError.alreadyUsed }
        phase = .waitingForBluetooth
        wantedHub = id
        driver = makeDriver(queue) { [weak self] event in
            self?.assumeIsolated { $0.handle(event) }
        }

        let timer = Task {
            try await sleep(timeout)
            timeOut()
        }
        defer { timer.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                // The driver may have reported a problem while it was being created.
                if let closeError {
                    continuation.resume(throwing: closeError)
                } else {
                    connectContinuation = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelConnecting() }
        }
        // Cancelled just as the link became ready: the caller expects no open connection.
        if Task.isCancelled {
            close(.closed)
            throw CancellationError()
        }
        if let greeting {
            do {
                try await send(greeting)
            } catch {
                // The link is open by now, and a caller whose `connect` threw has no reason to close it.
                close(error as? HubConnectionError ?? .closed)
                throw error
            }
        }
    }

    /// Returns once the connection is closed. The hub then advertises itself again for a while.
    ///
    /// - Parameter timeout: How long to wait for the system to confirm. CoreBluetooth does not always do so, for
    ///   example for a connection that was still being set up, or while Bluetooth is resetting. The connection counts
    ///   as closed afterwards either way.
    public func disconnect(timeout: Duration = .seconds(5)) async {
        switch phase {
        case .closed:
            return
        case .idle, .waitingForBluetooth, .scanning:
            close(.closed)
        case .connecting, .connected, .disconnecting:
            if case .disconnecting = phase {
            } else {
                phase = .disconnecting
                driver?.cancelConnection()
            }
            let timer = Task {
                try await sleep(timeout)
                timeOut()
            }
            defer { timer.cancel() }
            await withCheckedContinuation { disconnectContinuations.append($0) }
        }
    }

    private func timeOut() {
        switch phase {
        case .scanning: close(.hubNotFound)
        case .waitingForBluetooth, .connecting: close(.timedOut)
        case .disconnecting: close(.closed)
        case .idle, .connected, .closed: break
        }
    }

    private func cancelConnecting() {
        guard let continuation = connectContinuation else { return }
        connectContinuation = nil
        continuation.resume(throwing: CancellationError())
        close(.closed)
    }

    // MARK: Sending

    public func send(_ message: Message) async throws {
        try await send(message.encoded())
    }

    /// Sends bytes as they are. Returns when the operating system has accepted them, which does not mean that the hub
    /// has received them.
    public func send(_ data: Data) async throws {
        guard case .connected(let limit) = phase, let driver else { throw HubConnectionError.notConnected }
        guard data.count <= limit else {
            throw HubConnectionError.messageTooLong(count: data.count, limit: limit)
        }
        guard !Self.isGoIntoBootMode(data) else { throw HubConnectionError.bootModeRefused }

        if pendingWrites.isEmpty, driver.canWrite {
            write(data, to: driver)
            return
        }
        let id = nextWriteID
        nextWriteID += 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                pendingWrites.append(PendingWrite(id: id, data: data, continuation: $0))
            }
        } onCancel: {
            Task { await self.cancelWrite(id) }
        }
    }

    /// True if any message in the write could be Go Into Boot Mode. A write may hold several messages, so this follows
    /// the declared lengths and looks at the message type of each (LWP 3.1, Common Message Header). Where a length is
    /// too short to reach a message type, there is no telling how the hub reads the rest, so any 0x10 in it counts.
    /// Writes are not otherwise checked, because the hub may be less strict about the length than we are.
    static func isGoIntoBootMode(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        let bootMode = MessageType.goIntoBootMode.rawValue
        var start = 0
        while start < bytes.count {
            let isLong = bytes[start] & 0x80 != 0
            let typeIndex = start + (isLong ? 3 : 2)
            var length = Int(bytes[start] & 0x7F)
            if isLong {
                guard start + 1 < bytes.count else { return false }
                length |= Int(bytes[start + 1]) << 7
            }
            guard typeIndex < bytes.count else { return false }
            if bytes[typeIndex] == bootMode { return true }
            guard length > typeIndex - start else { return bytes[typeIndex...].contains(bootMode) }
            start += length
        }
        return false
    }

    /// For tests.
    var pendingWriteCount: Int { pendingWrites.count }

    private func write(_ data: Data, to driver: any BluetoothDriver) {
        driver.write(data)
        emit(.sent(data))
    }

    private func flushWrites() {
        guard case .connected = phase, let driver else { return }
        while !pendingWrites.isEmpty, driver.canWrite {
            let next = pendingWrites.removeFirst()
            write(next.data, to: driver)
            next.continuation.resume()
        }
    }

    private func cancelWrite(_ id: Int) {
        guard let index = pendingWrites.firstIndex(where: { $0.id == id }) else { return }
        pendingWrites.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    // MARK: Events

    private func handle(_ event: BluetoothEvent) {
        switch (event, phase) {
        case (_, .closed), (_, .idle):
            break

        case (.available, .waitingForBluetooth):
            phase = .scanning
            emit(.stateChanged(.scanning))
            driver?.startScanning()

        case (.unavailable(let problem), _):
            close(.bluetoothUnavailable(problem))

        case (.discovered(let hub), .scanning) where isWanted(hub):
            phase = .connecting
            driver?.stopScanning()
            emit(.stateChanged(.connecting(hub)))
            driver?.connect(to: hub.id)

        case (.ready(let maxWriteLength), .connecting):
            phase = .connected(maxWriteLength: maxWriteLength)
            emit(.stateChanged(.connected(maxWriteLength: maxWriteLength)))
            connectContinuation?.resume()
            connectContinuation = nil

        // The first notifications may overtake `ready`.
        case (.received(let data), _):
            for frame in assembler.append(data) { receive(frame) }

        case (.canWriteAgain, _):
            flushWrites()

        case (.disconnected, .disconnecting):
            close(.closed)
        case (.disconnected(let reason), .connecting):
            close(.connectionFailed(reason: reason))
        case (.disconnected(let reason), _):
            close(.connectionLost(reason: reason))

        case (.available, _), (.discovered, _), (.ready, _):
            break
        }
    }

    private func isWanted(_ hub: DiscoveredHub) -> Bool {
        if let wantedHub { return hub.id == wantedHub }
        return hub.advertisement?.systemTypeID == .boostMoveHub
    }

    private func receive(_ frame: FrameAssembler.Output) {
        let result = Result { () throws(LWPDecodingError) in try Message(decoding: frame.data) }
        emit(.received(frame.data, result, notificationCount: frame.notificationCount))
        if case .success(let message) = result { messageBroadcaster.send(message) }
    }

    private func close(_ error: HubConnectionError) {
        if case .closed = phase { return }
        phase = .closed
        closeError = error
        // The driver itself stays until the connection is released: this may run inside one of its callbacks.
        driver?.stopScanning()
        driver?.cancelConnection()

        connectContinuation?.resume(throwing: error)
        connectContinuation = nil
        for write in pendingWrites { write.continuation.resume(throwing: error) }
        pendingWrites = []

        emit(.stateChanged(.disconnected(error)))
        eventBroadcaster.finish()
        messageBroadcaster.finish()

        for continuation in disconnectContinuations { continuation.resume() }
        disconnectContinuations = []
    }

    private func emit(_ kind: LinkEvent.Kind) {
        eventBroadcaster.send(LinkEvent(time: .now, kind: kind))
    }
}
