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
            case .notConnected: "The hub is not connected."
            case .connectionLost: "The connection to the hub was lost."
            case .nothingAttached(let port): "Nothing is attached to port \(port)."
            case .motorNotFound: "The hub has no such motor."
            case .deviceNotFound(let type): "The hub has no device of type \(type)."
            }
    }

    init(_ error: SensorError) {
        description =
            switch error {
            case .interrupted: "Interrupted: something else was requested from the same sensor."
            case .modeNotFound(let name): "The sensor has no mode \(name)."
            case .unreadableValue: "The hub sent a value that does not match the announced format."
            case .countOutOfRange(let count): "The count cannot be \(count)."
            case .thresholdOutOfRange(let threshold): "The threshold cannot be \(threshold)."
            case .holdoffOutOfRange(let duration): "The holdoff time cannot be \(duration)."
            }
    }

    init(_ error: MotorError) {
        description =
            switch error {
            case .interrupted: "Interrupted: the motor was stalled, or another command took over."
            case .bufferFull: "Another command is already waiting."
            case .speedOutOfRange(let speed): "The speed cannot be \(speed)."
            case .powerOutOfRange(let power): "The power cannot be \(power)."
            case .degreesOutOfRange(let degrees): "Cannot turn by \(degrees) degrees. The sign belongs to the speed."
            case .positionOutOfRange(let position): "The position cannot be \(position)."
            case .durationOutOfRange(let duration): "The time cannot be \(duration)."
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
            case .closedByHub: "The hub ended the connection. It was probably switched off."
            case .closed: "Disconnected."
            case .notConnected: "Not connected."
            case .alreadyUsed: "This connection has already been used."
            case .messageTooLong(let count, let limit): "\(count) bytes are too many; the limit is \(limit)."
            case .bootModeRefused: "Refused: Go Into Boot Mode (0x10) would start a firmware update."
            }
    }
}
