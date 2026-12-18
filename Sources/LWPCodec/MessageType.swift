/// LWP 3.3, Message Types
public enum MessageType: OpenEnum {
    case hubProperties
    case hubActions
    case hubAlerts
    case hubAttachedIO
    case genericError
    case hardwareNetworkCommands
    case goIntoBootMode
    case hubCommand
    case initiateBTCDiscoverable
    case initiateBLEAdvertising
    case portInformationRequest
    case portModeInformationRequest
    case portInputFormatSetupSingle
    case portInputFormatSetupCombined
    case portInformation
    case portModeInformation
    case portValueSingle
    case portValueCombined
    case portInputFormatSingle
    case portInputFormatCombined
    case virtualPortSetup
    case portOutputCommand
    case portOutputCommandFeedback
    case unknown(UInt8)

    public static let known: [Self] = [
        .hubProperties, .hubActions, .hubAlerts, .hubAttachedIO, .genericError, .hardwareNetworkCommands,
        .goIntoBootMode, .hubCommand, .initiateBTCDiscoverable, .initiateBLEAdvertising,
        .portInformationRequest, .portModeInformationRequest, .portInputFormatSetupSingle,
        .portInputFormatSetupCombined, .portInformation, .portModeInformation, .portValueSingle,
        .portValueCombined, .portInputFormatSingle, .portInputFormatCombined, .virtualPortSetup,
        .portOutputCommand, .portOutputCommandFeedback,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .hubProperties: 0x01
        case .hubActions: 0x02
        case .hubAlerts: 0x03
        case .hubAttachedIO: 0x04
        case .genericError: 0x05
        case .hardwareNetworkCommands: 0x08
        case .goIntoBootMode: 0x10
        case .hubCommand: 0x18
        case .initiateBTCDiscoverable: 0x19
        case .initiateBLEAdvertising: 0x1A
        case .portInformationRequest: 0x21
        case .portModeInformationRequest: 0x22
        case .portInputFormatSetupSingle: 0x41
        case .portInputFormatSetupCombined: 0x42
        case .portInformation: 0x43
        case .portModeInformation: 0x44
        case .portValueSingle: 0x45
        case .portValueCombined: 0x46
        case .portInputFormatSingle: 0x47
        case .portInputFormatCombined: 0x48
        case .virtualPortSetup: 0x61
        case .portOutputCommand: 0x81
        case .portOutputCommandFeedback: 0x82
        case .unknown(let rawValue): rawValue
        }
    }
}
