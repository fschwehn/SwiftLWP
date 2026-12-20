import Foundation
import Synchronization

@testable import LWPTransport

/// Stands in for CoreBluetooth. Events are delivered on the connection's queue, as the real driver does.
final class FakeDriver: BluetoothDriver, Sendable {
    enum Call: Equatable {
        case startScanning, stopScanning
        case connect(UUID)
        case cancelConnection
        case write([UInt8])
    }

    private struct State {
        var calls: [Call] = []
        var canWrite = true
    }

    private let state = Mutex(State())
    private let queue: DispatchSerialQueue
    private let onEvent: @Sendable (BluetoothEvent) -> Void

    init(queue: DispatchSerialQueue, onEvent: @escaping @Sendable (BluetoothEvent) -> Void) {
        self.queue = queue
        self.onEvent = onEvent
    }

    var calls: [Call] { state.withLock { $0.calls } }
    var writes: [[UInt8]] { calls.compactMap { if case .write(let bytes) = $0 { bytes } else { nil } } }

    /// Returns after the event has been handled.
    func emit(_ event: BluetoothEvent) async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.onEvent(event)
                continuation.resume()
            }
        }
    }

    /// Runs `action` right after the event is handled, before anything else on the queue.
    func emit(_ event: BluetoothEvent, then action: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.onEvent(event)
                action()
                continuation.resume()
            }
        }
    }

    var canWrite: Bool { state.withLock { $0.canWrite } }
    func setCanWrite(_ value: Bool) { state.withLock { $0.canWrite = value } }

    func startScanning() { record(.startScanning) }
    func stopScanning() { record(.stopScanning) }
    func connect(to id: UUID) { record(.connect(id)) }
    func cancelConnection() { record(.cancelConnection) }
    func write(_ data: Data) { record(.write([UInt8](data))) }

    private func record(_ call: Call) { state.withLock { $0.calls.append(call) } }
}

/// Hands out the driver that a connection or scanner creates.
final class FakeBluetooth: Sendable {
    private let created = AsyncStream.makeStream(of: FakeDriver.self)

    var factory: BluetoothDriverFactory {
        { [created] queue, onEvent in
            let driver = FakeDriver(queue: queue, onEvent: onEvent)
            created.continuation.yield(driver)
            return driver
        }
    }

    func driver() async -> FakeDriver {
        for await driver in created.stream { return driver }
        fatalError("No driver was created")
    }
}
