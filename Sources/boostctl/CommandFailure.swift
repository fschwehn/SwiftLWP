import BoostKit
import LWPTransport

/// An error with a message for people. ArgumentParser prints the description and exits with status 1.
struct CommandFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }

    init(_ error: HubError) {
        description =
            switch error {
            case .rejected(let type, let code): "The hub rejected \(type): \(code)."
            case .timedOut(let type): "The hub did not answer \(type)."
            case .notConnected: "The connection to the hub was lost."
            case .nothingAttached(let port): "Nothing is attached to port \(port)."
            }
    }

    init(_ error: HubConnectionError) {
        description =
            switch error {
            case .bluetoothUnavailable(.poweredOff): "Bluetooth is turned off."
            case .bluetoothUnavailable(.unauthorized):
                "No permission to use Bluetooth. Allow it for your terminal app in System Settings > Privacy & "
                    + "Security > Bluetooth, then restart the terminal."
            case .bluetoothUnavailable(.unsupported): "This Mac does not support Bluetooth Low Energy."
            case .hubNotFound: "No Move Hub found. Press its green button so that the light flashes, then try again."
            case .timedOut: "Timed out while connecting."
            case .connectionFailed(let reason): "Connecting failed: \(reason ?? "no reason given")"
            case .connectionLost(let reason): "Connection lost: \(reason ?? "no reason given")"
            case .closed: "Disconnected."
            case .notConnected: "Not connected."
            case .alreadyUsed: "This connection has already been used."
            case .messageTooLong(let count, let limit): "\(count) bytes are too many; the limit is \(limit)."
            case .bootModeRefused: "Refused: Go Into Boot Mode (0x10) would start a firmware update."
            }
    }
}
