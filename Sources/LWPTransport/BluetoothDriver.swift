import Foundation

/// What `HubConnection` and `HubScanner` need from CoreBluetooth. Exists so that tests can do without a radio.
///
/// Used only on the queue it was created for, and reports its events there.
protocol BluetoothDriver: AnyObject {
    func startScanning()
    func stopScanning()
    /// Connects, finds the LEGO Hub Characteristic and subscribes to it. Ends in `ready` or `disconnected`.
    func connect(to id: UUID)
    func cancelConnection()
    var canWrite: Bool { get }
    func write(_ data: Data)
}

enum BluetoothEvent: Sendable {
    case available
    case unavailable(BluetoothProblem)
    case discovered(DiscoveredHub)
    case ready(maxWriteLength: Int)
    case received(Data)
    /// `canWrite` is true again.
    case canWriteAgain
    /// Also sent if a connection could not be set up.
    case disconnected(reason: String?)
}

typealias BluetoothDriverFactory =
    @Sendable (DispatchSerialQueue, @escaping @Sendable (BluetoothEvent) -> Void) -> any BluetoothDriver
