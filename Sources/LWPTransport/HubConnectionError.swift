/// Why this computer cannot use Bluetooth.
public enum BluetoothProblem: Hashable, Sendable {
    case poweredOff
    /// The user has not allowed this app (or the terminal it runs in) to use Bluetooth.
    case unauthorized
    case unsupported
}

/// Why a connection could not be made, has ended, or did not accept a message.
public enum HubConnectionError: Error, Hashable, Sendable {
    case bluetoothUnavailable(BluetoothProblem)
    /// No matching hub advertised itself in time.
    case hubNotFound
    /// A hub was found, or Bluetooth was starting, but the connection was not ready in time.
    case timedOut
    case connectionFailed(reason: String?)
    case connectionLost(reason: String?)
    /// The hub announced the end of the connection, for example because somebody switched it off.
    case closedByHub
    /// `disconnect()` was called.
    case closed
    case notConnected
    /// A connection can be used only once.
    case alreadyUsed
    case messageTooLong(count: Int, limit: Int)
    /// Go Into Boot Mode starts a firmware update, which this library does not support. It is never sent.
    case bootModeRefused
}
