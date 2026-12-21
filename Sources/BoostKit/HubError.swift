import LWPCodec

/// Problems while talking to a connected hub. Connecting itself throws `HubConnectionError`.
public enum HubError: Error, Hashable, Sendable {
    /// The hub answered a message of this type with an error.
    case rejected(MessageType, ErrorCode)
    /// The hub did not answer a message of this type in time.
    case timedOut(MessageType)
    case notConnected
    case nothingAttached(PortID)
}
