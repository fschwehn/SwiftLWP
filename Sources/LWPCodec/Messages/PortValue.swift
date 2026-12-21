import Foundation

/// LWP 3.26, Port Value (Single)
///
/// The message does not say how to read the value. That depends on the mode set up last, see `ValueFormat`. SPEC-A21
public struct PortValueSingle: Hashable, Sendable {
    public var port: PortID
    /// According to the spec, further ports with their values may follow the first value. SPEC-A26
    public var data: Data

    public init(port: PortID, data: Data) {
        self.port = port
        self.data = data
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        data = reader.rest()
    }

    func encode(to data: inout Data) {
        data.append(port.rawValue)
        data.append(self.data)
    }
}

extension PortValueSingle: CustomStringConvertible {
    public var description: String { "PortValueSingle(port: \(port), data: \(hex(data)))" }
}

/// LWP 3.27, Port Value (CombinedMode)
public struct PortValueCombined: Hashable, Sendable {
    public var port: PortID
    /// Which of the data sets in `setModeDataSets` follow, lowest bit first. Often only some of them do: those that
    /// changed. Big-endian, unlike all other fields. SPEC-A2
    public var dataSetPointers: UInt16
    public var data: Data

    public init(port: PortID, dataSetPointers: UInt16, data: Data) {
        self.port = port
        self.dataSetPointers = dataSetPointers
        self.data = data
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        dataSetPointers = try reader.integer(UInt16.self).byteSwapped
        data = reader.rest()
    }

    func encode(to data: inout Data) {
        data.append(port.rawValue)
        data.append(integer: dataSetPointers.byteSwapped)
        data.append(self.data)
    }
}

extension PortValueCombined: CustomStringConvertible {
    public var description: String {
        "PortValueCombined(port: \(port), dataSetPointers: 0x\(hex(dataSetPointers, digits: 4)), data: \(hex(data)))"
    }
}
