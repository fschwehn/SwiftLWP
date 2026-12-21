/// A set of mode numbers from 0 to 15, as transmitted in bit fields. LWP 3.24.1
public struct ModeMask: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// In ascending order.
    public var modes: [UInt8] { (0..<16).filter { rawValue >> $0 & 1 == 1 } }

    public func contains(_ mode: UInt8) -> Bool {
        mode < 16 && rawValue >> mode & 1 == 1
    }
}

extension ModeMask: ExpressibleByArrayLiteral {
    /// Modes above 15 cannot be represented and are ignored.
    public init(arrayLiteral modes: UInt8...) {
        self.init(rawValue: modes.reduce(0) { $1 < 16 ? $0 | 1 << UInt16($1) : $0 })
    }
}

extension ModeMask: CustomStringConvertible {
    public var description: String { "\(modes)" }
}
