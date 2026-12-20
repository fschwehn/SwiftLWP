import Foundation

/// LWP 3.21, Port Mode Information Request
public struct PortModeInformationRequest: Hashable, Sendable {
    public var port: PortID
    public var mode: UInt8
    public var type: ModeInformationType

    public init(port: PortID, mode: UInt8, type: ModeInformationType) {
        self.port = port
        self.mode = mode
        self.type = type
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        mode = try reader.integer()
        type = ModeInformationType(rawValue: try reader.integer())
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, mode, type.rawValue])
    }
}

/// LWP 3.21.2, Mode Information Types
public enum ModeInformationType: OpenEnum {
    case name
    case rawRange
    case percentRange
    case siRange
    case symbol
    case mapping
    /// The Move Hub does not know this one. SPEC-A19
    case motorBias
    /// The Move Hub does not know this one. SPEC-A19
    case capabilityBits
    case valueFormat
    case unknown(UInt8)

    public static let known: [Self] = [
        .name, .rawRange, .percentRange, .siRange, .symbol, .mapping, .motorBias, .capabilityBits, .valueFormat,
    ]

    public var rawValue: UInt8 {
        switch self {
        case .name: 0x00
        case .rawRange: 0x01
        case .percentRange: 0x02
        case .siRange: 0x03
        case .symbol: 0x04
        case .mapping: 0x05
        case .motorBias: 0x07
        case .capabilityBits: 0x08
        case .valueFormat: 0x80
        case .unknown(let rawValue): rawValue
        }
    }
}

/// LWP 3.25, Port Mode Information
public struct PortModeInformation: Hashable, Sendable {
    public var port: PortID
    public var mode: UInt8
    public var value: ModeInformationValue

    public init(port: PortID, mode: UInt8, value: ModeInformationValue) {
        self.port = port
        self.mode = mode
        self.value = value
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        mode = try reader.integer()
        let type = ModeInformationType(rawValue: try reader.integer())
        value = try ModeInformationValue(of: type, from: &reader)
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, mode, value.type.rawValue])
        value.encode(to: &data)
    }
}

/// LWP 3.25.1, the part of Port Mode Information that depends on the information type
public enum ModeInformationValue: Hashable, Sendable {
    case name(String)
    /// The range of transmitted values.
    case rawRange(ValueRange)
    case percentRange(ValueRange)
    /// The range in the unit given by `symbol`.
    case siRange(ValueRange)
    case symbol(String)
    /// Which of the two comes first is not stated clearly; confirmed by output-only modes. SPEC-C5
    case mapping(input: ModeMapping, output: ModeMapping)
    case motorBias(percent: UInt8)
    /// Six bytes, kept as received. SPEC-C5
    case capabilityBits([UInt8])
    case valueFormat(ValueFormat)
    case unknown(ModeInformationType, payload: Data)

    init(of type: ModeInformationType, from reader: inout ByteReader) throws(LWPDecodingError) {
        switch type {
        case .name: self = .name(reader.text())
        case .rawRange: self = .rawRange(try ValueRange(from: &reader))
        case .percentRange: self = .percentRange(try ValueRange(from: &reader))
        case .siRange: self = .siRange(try ValueRange(from: &reader))
        case .symbol: self = .symbol(reader.text())
        case .mapping:
            self = .mapping(
                input: ModeMapping(rawValue: try reader.integer()), output: ModeMapping(rawValue: try reader.integer()))
        case .motorBias: self = .motorBias(percent: try reader.integer())
        case .capabilityBits: self = .capabilityBits(try reader.bytes(6))
        case .valueFormat: self = .valueFormat(try ValueFormat(from: &reader))
        case .unknown: self = .unknown(type, payload: reader.rest())
        }
    }

    public var type: ModeInformationType {
        switch self {
        case .name: .name
        case .rawRange: .rawRange
        case .percentRange: .percentRange
        case .siRange: .siRange
        case .symbol: .symbol
        case .mapping: .mapping
        case .motorBias: .motorBias
        case .capabilityBits: .capabilityBits
        case .valueFormat: .valueFormat
        case .unknown(let type, _): type
        }
    }

    func encode(to data: inout Data) {
        switch self {
        // Only hubs send these. Padded with NUL the way the Move Hub does it. SPEC-A17
        case .name(let text): data.append(text: text, paddedTo: 11)
        case .symbol(let text): data.append(text: text, paddedTo: 4)
        case .rawRange(let range), .percentRange(let range), .siRange(let range): range.encode(to: &data)
        case .mapping(let input, let output): data.append(contentsOf: [input.rawValue, output.rawValue])
        case .motorBias(let percent): data.append(percent)
        case .capabilityBits(let bytes): data.append(contentsOf: bytes)
        case .valueFormat(let format): format.encode(to: &data)
        case .unknown(_, let payload): data.append(payload)
        }
    }
}

/// Unlike `ClosedRange` this also holds what a hub should not send, such as a minimum above the maximum.
public struct ValueRange: Hashable, Sendable {
    public var min: Float
    public var max: Float

    public init(min: Float, max: Float) {
        self.min = min
        self.max = max
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        min = try reader.float()
        max = try reader.float()
    }

    func encode(to data: inout Data) {
        data.append(integer: min.bitPattern)
        data.append(integer: max.bitPattern)
    }
}

/// LWP 3.25.1, one half of MAPPING: how the values of a mode are meant to be used.
public struct ModeMapping: OptionSet, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// One of several distinct values, e.g. a colour number.
    public static let discrete = Self(rawValue: 1 << 2)
    public static let relative = Self(rawValue: 1 << 3)
    public static let absolute = Self(rawValue: 1 << 4)
    public static let functionalMapping2 = Self(rawValue: 1 << 6)
    public static let supportsNull = Self(rawValue: 1 << 7)
}
