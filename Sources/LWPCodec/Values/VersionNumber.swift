/// LWP 3.4.6, Version Number Encoding: `0MMM mmmm BBBB BBBB bbbb bbbb bbbb bbbb`, mostly BCD.
public struct VersionNumber: RawRepresentable, Hashable, Sendable {
    public var rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    private var bits: UInt32 { UInt32(bitPattern: rawValue) }

    public var major: Int { Int(bits >> 28 & 0x7) }
    public var minor: Int { Int(bits >> 24 & 0xF) }
    public var bugfix: Int { decimal(fromBCD: bits >> 16 & 0xFF) }
    public var build: Int { decimal(fromBCD: bits & 0xFFFF) }
}

extension VersionNumber: Comparable {
    /// BCD keeps the order of the numbers it encodes.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension VersionNumber: CustomStringConvertible {
    /// As written in the spec, e.g. `1.7.37.1510`.
    public var description: String {
        "\(major).\(minor).\(hex(bits >> 16 & 0xFF, digits: 2)).\(hex(bits & 0xFFFF, digits: 4))"
    }
}

/// LWP 3.4.7, LWP Version Number Encoding: major and minor as one BCD byte each.
public struct LWPVersion: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public var major: Int { decimal(fromBCD: UInt32(rawValue >> 8)) }
    public var minor: Int { decimal(fromBCD: UInt32(rawValue & 0xFF)) }
}

extension LWPVersion: Comparable {
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension LWPVersion: CustomStringConvertible {
    public var description: String {
        "\(major).\(hex(UInt32(rawValue & 0xFF), digits: 2))"
    }
}

private func decimal(fromBCD value: UInt32) -> Int {
    var result = 0
    for shift in stride(from: 28, through: 0, by: -4) {
        result = result * 10 + Int(value >> UInt32(shift) & 0xF)
    }
    return result
}
