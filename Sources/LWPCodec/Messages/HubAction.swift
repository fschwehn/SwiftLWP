/// LWP 3.5, Hub Actions
public enum HubAction: OpenEnum {
    // Downstream
    case switchOffHub
    case disconnect
    case vccPortControlOn
    case vccPortControlOff
    case activateBusyIndication
    case resetBusyIndication
    /// New in LWP 3.1.00; Move Hub support unknown. SPEC-A19
    case reboot
    /// New in LWP 3.1.00; Move Hub support unknown. SPEC-A19
    case reset
    // Upstream
    case hubWillSwitchOff
    case hubWillDisconnect
    case hubWillGoIntoBootMode
    case hubWillReboot
    case hubWillReset
    case unknown(UInt8)

    public static let known: [Self] = [
        .switchOffHub, .disconnect, .vccPortControlOn, .vccPortControlOff, .activateBusyIndication,
        .resetBusyIndication, .reboot, .reset, .hubWillSwitchOff, .hubWillDisconnect, .hubWillGoIntoBootMode,
        .hubWillReboot, .hubWillReset,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .switchOffHub: 0x01
        case .disconnect: 0x02
        case .vccPortControlOn: 0x03
        case .vccPortControlOff: 0x04
        case .activateBusyIndication: 0x05
        case .resetBusyIndication: 0x06
        case .reboot: 0x07
        case .reset: 0x08
        case .hubWillSwitchOff: 0x30
        case .hubWillDisconnect: 0x31
        case .hubWillGoIntoBootMode: 0x32
        case .hubWillReboot: 0x34
        case .hubWillReset: 0x35
        case .unknown(let rawValue): rawValue
        }
    }
}
