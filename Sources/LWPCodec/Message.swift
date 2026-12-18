import Foundation

/// One LWP message, in either direction.
///
/// Message types that are not implemented yet decode as `unknown`.
public enum Message: Hashable, Sendable {
    case hubProperties(HubProperties)
    case hubAction(HubAction)
    case hubAlert(HubAlert)
    case hubAttachedIO(HubAttachedIO)
    case genericError(GenericError)
    case unknown(type: MessageType, payload: Data)

    public init(decoding data: Data) throws(LWPDecodingError) {
        try self.init(Frame(decoding: data))
    }

    public init(_ frame: Frame) throws(LWPDecodingError) {
        guard frame.hubID == 0 else { throw .unexpectedHubID(frame.hubID) }

        var reader = ByteReader(frame.payload)
        switch frame.type {
        case .hubProperties: self = .hubProperties(try HubProperties(from: &reader))
        case .hubActions: self = .hubAction(HubAction(rawValue: try reader.integer()))
        case .hubAlerts: self = .hubAlert(try HubAlert(from: &reader))
        case .hubAttachedIO: self = .hubAttachedIO(try HubAttachedIO(from: &reader))
        case .genericError: self = .genericError(try GenericError(from: &reader))
        default: self = .unknown(type: frame.type, payload: reader.rest())
        }
        try reader.finish()
    }

    public var type: MessageType {
        switch self {
        case .hubProperties: .hubProperties
        case .hubAction: .hubActions
        case .hubAlert: .hubAlerts
        case .hubAttachedIO: .hubAttachedIO
        case .genericError: .genericError
        case .unknown(let type, _): type
        }
    }

    public var frame: Frame {
        var payload = Data()
        switch self {
        case .hubProperties(let message): message.encode(to: &payload)
        case .hubAction(let action): payload.append(action.rawValue)
        case .hubAlert(let message): message.encode(to: &payload)
        case .hubAttachedIO(let message): message.encode(to: &payload)
        case .genericError(let message): message.encode(to: &payload)
        case .unknown(_, let bytes): payload = bytes
        }
        return Frame(type: type, payload: payload)
    }

    public func encoded() -> Data {
        frame.encoded()
    }
}
