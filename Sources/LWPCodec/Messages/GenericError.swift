import Foundation

/// LWP 3.8, Generic Error Messages. Also used for acknowledgements.
public struct GenericError: Hashable, Sendable {
    /// The type of the message that caused this. Port and sub-command are not transmitted. SPEC-A12
    public var command: MessageType
    public var code: ErrorCode

    public init(command: MessageType, code: ErrorCode) {
        self.command = command
        self.code = code
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        command = MessageType(rawValue: try reader.integer())
        code = ErrorCode(rawValue: try reader.integer())
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [command.rawValue, code.rawValue])
    }
}

/// LWP 3.8.2, Error Codes
public enum ErrorCode: OpenEnum {
    case ack
    /// Called "MACK" in the 2019 revision of the spec. SPEC-B13
    case nack
    case bufferOverflow
    case timeout
    case commandNotRecognized
    case invalidUse
    case overcurrent
    case internalError
    case unknown(UInt8)

    public static let known: [Self] = [
        .ack, .nack, .bufferOverflow, .timeout, .commandNotRecognized, .invalidUse, .overcurrent, .internalError,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .ack: 0x01
        case .nack: 0x02
        case .bufferOverflow: 0x03
        case .timeout: 0x04
        case .commandNotRecognized: 0x05
        case .invalidUse: 0x06
        case .overcurrent: 0x07
        case .internalError: 0x08
        case .unknown(let rawValue): rawValue
        }
    }
}
