import Foundation

/// Lists hubs in range.
public actor HubScanner {
    private let queue = DispatchSerialQueue(label: "SwiftLWP.HubScanner")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let makeDriver: BluetoothDriverFactory
    private var driver: (any BluetoothDriver)?
    private var continuation: AsyncThrowingStream<DiscoveredHub, any Error>.Continuation?
    /// Tells the current scan from earlier ones, whose events and termination may still arrive.
    private var scanID = 0

    public init() {
        self.init { CoreBluetoothDriver(queue: $0, onEvent: $1) }
    }

    init(makeDriver: @escaping BluetoothDriverFactory) {
        self.makeDriver = makeDriver
    }

    /// Scans until the caller stops iterating. Reports the same hub again with every advertisement.
    ///
    /// Throws `HubConnectionError.bluetoothUnavailable`. A new call ends an earlier stream.
    public func hubs() -> AsyncThrowingStream<DiscoveredHub, any Error> {
        stop()
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: DiscoveredHub.self)
        self.continuation = continuation
        let id = scanID
        driver = makeDriver(queue) { [weak self] event in
            self?.assumeIsolated { $0.handle(event, scan: id) }
        }
        // Keeps the scanner alive for as long as somebody listens.
        continuation.onTermination = { _ in Task { await self.stop(scan: id) } }
        return stream
    }

    private func handle(_ event: BluetoothEvent, scan id: Int) {
        guard id == scanID else { return }
        switch event {
        case .available: driver?.startScanning()
        case .unavailable(let problem):
            continuation?.finish(throwing: HubConnectionError.bluetoothUnavailable(problem))
        case .discovered(let hub): continuation?.yield(hub)
        case .ready, .received, .canWriteAgain, .disconnected: break
        }
    }

    private func stop(scan id: Int) {
        if id == scanID { stop() }
    }

    private func stop() {
        scanID += 1
        driver?.stopScanning()
        driver = nil
        let previous = continuation
        continuation = nil
        previous?.finish()
    }
}
