import Foundation

/// The manufacturer data a hub advertises. LWP 2.1, The Manufacturer Data
///
/// Not a message: there is no common header, and the first two fields of the spec's table (length and data type)
/// are already consumed by the Bluetooth stack.
public struct Advertisement: Hashable, Sendable {
    /// LEGO System A/S
    public static let manufacturerID: UInt16 = 0x0397

    public var button: ButtonState
    public var systemTypeID: SystemTypeID
    /// LWP 2.3, 2.4 and 2.5. Nil if the data ends early: we need only the fields above to recognise a hub.
    public var capabilities: UInt8?
    public var lastNetworkID: UInt8?
    public var status: UInt8?

    /// Returns nil for data of other manufacturers.
    public init?(manufacturerData: Data) {
        var reader = ByteReader(manufacturerData)
        guard let manufacturer = try? reader.integer(UInt16.self), manufacturer == Self.manufacturerID,
            let button = try? reader.integer(UInt8.self), let systemType = try? reader.integer(UInt8.self)
        else { return nil }
        self.button = ButtonState(rawValue: button)
        systemTypeID = SystemTypeID(rawValue: systemType)
        capabilities = try? reader.integer()
        lastNetworkID = try? reader.integer()
        status = try? reader.integer()
    }
}
