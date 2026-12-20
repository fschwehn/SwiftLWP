import Foundation
import LWPCodec

/// What the hub has announced on a port. LWP 3.7
public struct AttachedDevice: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case physical(hardwareRevision: VersionNumber, softwareRevision: VersionNumber)
        /// Drives both ports together.
        case virtual(PortID, PortID)
    }

    public var port: PortID
    public var type: IOType
    public var kind: Kind

    public init(port: PortID, type: IOType, kind: Kind) {
        self.port = port
        self.type = type
        self.kind = kind
    }
}

/// Everything the hub tells about a port and its modes.
public struct PortDescription: Hashable, Sendable {
    public var device: AttachedDevice
    public var capabilities: PortCapabilities
    /// Sets of modes that can be reported together.
    public var combinations: [ModeMask]
    public var modes: [ModeDescription]

    public init(
        device: AttachedDevice, capabilities: PortCapabilities, combinations: [ModeMask], modes: [ModeDescription]
    ) {
        self.device = device
        self.capabilities = capabilities
        self.combinations = combinations
        self.modes = modes
    }
}

/// LWP 3.25, all information about one mode
public struct ModeDescription: Hashable, Sendable {
    public var number: UInt8
    public var isInput: Bool
    public var isOutput: Bool
    public var name: String
    public var rawRange: ValueRange
    public var percentRange: ValueRange
    public var siRange: ValueRange
    /// The unit of `siRange`, e.g. "DEG". May be empty.
    public var symbol: String
    public var inputMapping: ModeMapping
    public var outputMapping: ModeMapping
    public var format: ValueFormat

    public init(
        number: UInt8, isInput: Bool, isOutput: Bool, name: String, rawRange: ValueRange, percentRange: ValueRange,
        siRange: ValueRange, symbol: String, inputMapping: ModeMapping, outputMapping: ModeMapping, format: ValueFormat
    ) {
        self.number = number
        self.isInput = isInput
        self.isOutput = isOutput
        self.name = name
        self.rawRange = rawRange
        self.percentRange = percentRange
        self.siRange = siRange
        self.symbol = symbol
        self.inputMapping = inputMapping
        self.outputMapping = outputMapping
        self.format = format
    }

    /// The values in a port value message that was sent in this mode.
    public func rawValues(from data: Data) throws(LWPDecodingError) -> [Double] {
        try format.values(from: data, isSigned: rawRange.min < 0)
    }

    /// Converts to the unit `symbol`. The spec gives no formula; linear interpolation is assumed. SPEC-C4
    public func siValue(fromRaw raw: Double) -> Double {
        let (rawMin, rawMax) = (Double(rawRange.min), Double(rawRange.max))
        let (siMin, siMax) = (Double(siRange.min), Double(siRange.max))
        guard rawMax != rawMin else { return raw }
        return siMin + (raw - rawMin) / (rawMax - rawMin) * (siMax - siMin)
    }
}
