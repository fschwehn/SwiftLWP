import LWPCodec

/// The colours that the hub and its sensors know by number. LWP 3.32.21
///
/// The spec gives no names. These are the ones that the reference projects agree on. SPEC-C3
public enum LegoColor: OpenEnum {
    /// Turns a light off.
    case black
    case pink
    case purple
    case blue
    case lightBlue
    case cyan
    case green
    case yellow
    case orange
    case red
    case white
    case unknown(UInt8)

    public static let known: [Self] = [
        .black, .pink, .purple, .blue, .lightBlue, .cyan, .green, .yellow, .orange, .red, .white,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .black: 0
        case .pink: 1
        case .purple: 2
        case .blue: 3
        case .lightBlue: 4
        case .cyan: 5
        case .green: 6
        case .yellow: 7
        case .orange: 8
        case .red: 9
        case .white: 10
        case .unknown(let rawValue): rawValue
        }
    }
}
