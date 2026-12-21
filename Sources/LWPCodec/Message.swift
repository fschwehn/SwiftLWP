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
    case portInformationRequest(PortInformationRequest)
    case portModeInformationRequest(PortModeInformationRequest)
    case portInputFormatSetupSingle(PortInputFormat)
    case portInputFormatSetupCombined(PortInputFormatCombinedSetup)
    case portInformation(PortInformation)
    case portModeInformation(PortModeInformation)
    case portValueSingle(PortValueSingle)
    case portValueCombined(PortValueCombined)
    case portInputFormatSingle(PortInputFormat)
    case portInputFormatCombined(PortInputFormatCombined)
    case virtualPortSetup(VirtualPortSetup)
    case portOutputCommand(PortOutputCommand)
    case portOutputCommandFeedback(PortOutputCommandFeedback)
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
        case .portInformationRequest: self = .portInformationRequest(try PortInformationRequest(from: &reader))
        case .portModeInformationRequest:
            self = .portModeInformationRequest(try PortModeInformationRequest(from: &reader))
        case .portInputFormatSetupSingle: self = .portInputFormatSetupSingle(try PortInputFormat(from: &reader))
        case .portInputFormatSetupCombined:
            self = .portInputFormatSetupCombined(try PortInputFormatCombinedSetup(from: &reader))
        case .portInformation: self = .portInformation(try PortInformation(from: &reader))
        case .portModeInformation: self = .portModeInformation(try PortModeInformation(from: &reader))
        case .portValueSingle: self = .portValueSingle(try PortValueSingle(from: &reader))
        case .portValueCombined: self = .portValueCombined(try PortValueCombined(from: &reader))
        case .portInputFormatSingle: self = .portInputFormatSingle(try PortInputFormat(from: &reader))
        case .portInputFormatCombined: self = .portInputFormatCombined(try PortInputFormatCombined(from: &reader))
        case .virtualPortSetup: self = .virtualPortSetup(try VirtualPortSetup(from: &reader))
        case .portOutputCommand: self = .portOutputCommand(try PortOutputCommand(from: &reader))
        case .portOutputCommandFeedback:
            self = .portOutputCommandFeedback(try PortOutputCommandFeedback(from: &reader))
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
        case .portInformationRequest: .portInformationRequest
        case .portModeInformationRequest: .portModeInformationRequest
        case .portInputFormatSetupSingle: .portInputFormatSetupSingle
        case .portInputFormatSetupCombined: .portInputFormatSetupCombined
        case .portInformation: .portInformation
        case .portModeInformation: .portModeInformation
        case .portValueSingle: .portValueSingle
        case .portValueCombined: .portValueCombined
        case .portInputFormatSingle: .portInputFormatSingle
        case .portInputFormatCombined: .portInputFormatCombined
        case .virtualPortSetup: .virtualPortSetup
        case .portOutputCommand: .portOutputCommand
        case .portOutputCommandFeedback: .portOutputCommandFeedback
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
        case .portInformationRequest(let message): message.encode(to: &payload)
        case .portModeInformationRequest(let message): message.encode(to: &payload)
        case .portInputFormatSetupSingle(let message): message.encode(to: &payload)
        case .portInputFormatSetupCombined(let message): message.encode(to: &payload)
        case .portInformation(let message): message.encode(to: &payload)
        case .portModeInformation(let message): message.encode(to: &payload)
        case .portValueSingle(let message): message.encode(to: &payload)
        case .portValueCombined(let message): message.encode(to: &payload)
        case .portInputFormatSingle(let message): message.encode(to: &payload)
        case .portInputFormatCombined(let message): message.encode(to: &payload)
        case .virtualPortSetup(let message): message.encode(to: &payload)
        case .portOutputCommand(let message): message.encode(to: &payload)
        case .portOutputCommandFeedback(let message): message.encode(to: &payload)
        case .unknown(_, let bytes): payload = bytes
        }
        return Frame(type: type, payload: payload)
    }

    public func encoded() -> Data {
        frame.encoded()
    }
}
