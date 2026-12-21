import Foundation

/// LWP 3.20, Port Information Request
public struct PortInformationRequest: Hashable, Sendable {
    public var port: PortID
    public var type: PortInformationType

    public init(port: PortID, type: PortInformationType) {
        self.port = port
        self.type = type
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        type = PortInformationType(rawValue: try reader.integer())
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, type.rawValue])
    }
}

/// LWP 3.20.2, Information Type
public enum PortInformationType: OpenEnum {
    /// Answered with a port value message.
    case value
    case modeInfo
    /// Only for ports with `PortCapabilities.combinable`. The spec calls this 0x03 in one place. SPEC-B4
    case possibleModeCombinations
    case unknown(UInt8)

    public static let known: [Self] = [.value, .modeInfo, .possibleModeCombinations]

    public var rawValue: UInt8 {
        switch self {
        case .value: 0x00
        case .modeInfo: 0x01
        case .possibleModeCombinations: 0x02
        case .unknown(let rawValue): rawValue
        }
    }
}

/// LWP 3.24.1, Capabilities. Input and output as seen from the hub.
public struct PortCapabilities: OptionSet, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let output = Self(rawValue: 1 << 0)
    public static let input = Self(rawValue: 1 << 1)
    public static let combinable = Self(rawValue: 1 << 2)
    /// Another device of the same kind is attached, so that both can form a virtual port.
    public static let synchronizable = Self(rawValue: 1 << 3)
}

/// LWP 3.24, Port Information
public enum PortInformation: Hashable, Sendable {
    case modeInfo(
        port: PortID, capabilities: PortCapabilities, modeCount: UInt8, inputModes: ModeMask, outputModes: ModeMask)
    /// At most 8. An empty mask marks the end, but the Move Hub leaves it out.
    case possibleModeCombinations(port: PortID, [ModeMask])
    case unknown(port: PortID, type: PortInformationType, payload: Data)

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let port = PortID(rawValue: try reader.integer())
        let type = PortInformationType(rawValue: try reader.integer())
        switch type {
        case .modeInfo:
            self = .modeInfo(
                port: port,
                capabilities: PortCapabilities(rawValue: try reader.integer()),
                modeCount: try reader.integer(),
                inputModes: ModeMask(rawValue: try reader.integer()),
                outputModes: ModeMask(rawValue: try reader.integer()))
        case .possibleModeCombinations:
            var combinations: [ModeMask] = []
            while !reader.isAtEnd { combinations.append(ModeMask(rawValue: try reader.integer())) }
            self = .possibleModeCombinations(port: port, combinations)
        case .value, .unknown:
            self = .unknown(port: port, type: type, payload: reader.rest())
        }
    }

    public var port: PortID {
        switch self {
        case .modeInfo(let port, _, _, _, _), .possibleModeCombinations(let port, _), .unknown(let port, _, _): port
        }
    }

    public var type: PortInformationType {
        switch self {
        case .modeInfo: .modeInfo
        case .possibleModeCombinations: .possibleModeCombinations
        case .unknown(_, let type, _): type
        }
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, type.rawValue])
        switch self {
        case .modeInfo(_, let capabilities, let modeCount, let inputModes, let outputModes):
            data.append(contentsOf: [capabilities.rawValue, modeCount])
            data.append(integer: inputModes.rawValue)
            data.append(integer: outputModes.rawValue)
        case .possibleModeCombinations(_, let combinations):
            for combination in combinations { data.append(integer: combination.rawValue) }
        case .unknown(_, _, let payload):
            data.append(payload)
        }
    }
}
