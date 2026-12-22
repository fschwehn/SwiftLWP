/// The duty cycle of a motor in percent, from -100 (counter-clockwise) to 100 (clockwise), or a way of stopping.
/// LWP 3.32.1
public struct MotorPower: RawRepresentable, Hashable, Sendable {
    public var rawValue: Int8

    public init(rawValue: Int8) {
        self.rawValue = rawValue
    }

    /// Switches the motor off and lets it run out.
    public static let float = MotorPower(rawValue: 0)
    public static let brake = MotorPower(rawValue: 127)
}

/// LWP 3.32.7, what a motor does once it has reached its target
public enum MotorEndState: OpenEnum {
    /// Switched off, turns freely.
    case float
    /// Actively keeps the position.
    case hold
    case brake
    case unknown(UInt8)

    public static let known: [Self] = [.float, .hold, .brake]

    public var rawValue: UInt8 {
        switch self {
        case .float: 0
        case .hold: 126
        case .brake: 127
        case .unknown(let rawValue): rawValue
        }
    }
}

/// LWP 3.32.5, UseProfile. Two separate bits, although the spec also calls it a yes/no value. SPEC-B6
public struct MotorProfiles: OptionSet, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let acceleration = MotorProfiles(rawValue: 0x01)
    public static let deceleration = MotorProfiles(rawValue: 0x02)
}
