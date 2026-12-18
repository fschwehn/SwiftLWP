import Foundation
import LWPCodec

/// A hub seen while scanning.
public struct DiscoveredHub: Identifiable, Hashable, Sendable {
    /// Assigned by the operating system. Other computers see the same hub under a different identifier.
    public let id: UUID
    public let name: String?
    /// Nil until the hub's manufacturer data has been received.
    public let advertisement: Advertisement?
    /// In dBm, measured by this computer.
    public let rssi: Int
}
