import LWPCodec

/// Problems while talking to a connected hub. Connecting itself throws `HubConnectionError`.
public enum HubError: Error, Hashable, Sendable {
    /// The hub answered a message of this type with an error.
    case rejected(MessageType, ErrorCode)
    /// The hub did not answer a message of this type in time.
    case timedOut(MessageType)
    case notConnected
    case nothingAttached(PortID)
    /// The hub has not announced such a motor.
    case motorNotFound
}

public enum MotorError: Error, Hashable, Sendable {
    /// Another command took over, or the motor was stalled. The hub does not say which. SPEC-A6
    case interrupted
    /// One command is running and another one is already waiting. The hub has no room for a third.
    case bufferFull
    case speedOutOfRange(Int)
    case powerOutOfRange(Int)
    case degreesOutOfRange(Int)
    case positionOutOfRange(Int)
    case durationOutOfRange(Duration)
}
