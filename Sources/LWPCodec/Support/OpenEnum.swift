/// An enumeration from the spec that keeps values it does not know, because the hub's firmware and the spec
/// differ in age.
///
/// Conforming types write out `rawValue` as a switch; the reverse lookup comes from `known`.
public protocol OpenEnum: RawRepresentable, Hashable, Sendable where RawValue: FixedWidthInteger & Sendable {
    /// Every case except `unknown`.
    static var known: [Self] { get }

    /// Prefer `init(rawValue:)`, which finds the matching case if there is one.
    static func unknown(_ rawValue: RawValue) -> Self

    /// Never fails, unlike the initializer that `RawRepresentable` asks for.
    init(rawValue: RawValue)
}

extension OpenEnum {
    public init(rawValue: RawValue) {
        self = Self.known.first { $0.rawValue == rawValue } ?? .unknown(rawValue)
    }

    /// Values are equal if they are transmitted the same way, so `.unknown` with a known number equals that case.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }
}
