import Foundation
import LWPCodec

/// The state of a `HubConnection`.
public enum ConnectionState: Hashable, Sendable {
    case scanning
    case connecting(DiscoveredHub)
    case connected(maxWriteLength: Int)
    /// The connection was lost, or an attempt to restore it has failed. `connecting` follows when the attempt with this
    /// number, counted from 1, begins. Only with a `ReconnectPolicy`.
    case reconnecting(attempt: Int, reason: String?)
    /// Final. `closed` after `disconnect()`.
    case disconnected(HubConnectionError)
}

/// Everything that happens on a connection, in order. Meant for logs; use `messages()` to talk to the hub.
public struct LinkEvent: Sendable {
    public enum Kind: Sendable {
        case stateChanged(ConnectionState)
        case sent(Data)
        /// `notificationCount` is 1 unless the hub split the frame. SPEC-A16
        case received(Data, Result<Message, LWPDecodingError>, notificationCount: Int)
    }

    public var time: ContinuousClock.Instant
    public var kind: Kind

    public init(time: ContinuousClock.Instant, kind: Kind) {
        self.time = time
        self.kind = kind
    }
}
