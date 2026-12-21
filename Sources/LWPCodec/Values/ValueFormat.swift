import Foundation

/// LWP 3.26.2, Value Format: how the values of a mode are transmitted.
public struct ValueFormat: Hashable, Sendable {
    /// E.g. 3 for a colour given as red, green and blue.
    public var dataSetCount: UInt8
    public var type: DataSetType
    /// How many digits to display in total.
    public var figures: UInt8
    public var decimals: UInt8

    public init(dataSetCount: UInt8, type: DataSetType, figures: UInt8, decimals: UInt8) {
        self.dataSetCount = dataSetCount
        self.type = type
        self.figures = figures
        self.decimals = decimals
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        dataSetCount = try reader.integer()
        type = DataSetType(rawValue: try reader.integer())
        figures = try reader.integer()
        decimals = try reader.integer()
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [dataSetCount, type.rawValue, figures, decimals])
    }

    /// Reads one value per data set from the bytes of a port value message.
    ///
    /// - Parameter isSigned: The format does not tell. Known to be right for the Move Hub: signed if the minimum of the
    ///   mode's raw range is negative. SPEC-A3
    public func values(from data: Data, isSigned: Bool) throws(LWPDecodingError) -> [Double] {
        var reader = ByteReader(data)
        var values: [Double] = []
        for _ in 0..<dataSetCount { values.append(try type.value(from: &reader, isSigned: isSigned)) }
        try reader.finish()
        return values
    }
}

public enum DataSetType: OpenEnum {
    case int8
    case int16
    case int32
    case float
    case unknown(UInt8)

    public static let known: [Self] = [.int8, .int16, .int32, .float]

    public var rawValue: UInt8 {
        switch self {
        case .int8: 0x00
        case .int16: 0x01
        case .int32: 0x02
        case .float: 0x03
        case .unknown(let rawValue): rawValue
        }
    }

    func value(from reader: inout ByteReader, isSigned: Bool) throws(LWPDecodingError) -> Double {
        switch self {
        case .int8: isSigned ? Double(try reader.integer(Int8.self)) : Double(try reader.integer(UInt8.self))
        case .int16: isSigned ? Double(try reader.integer(Int16.self)) : Double(try reader.integer(UInt16.self))
        case .int32: isSigned ? Double(try reader.integer(Int32.self)) : Double(try reader.integer(UInt32.self))
        case .float: Double(try reader.float())
        case .unknown(let rawValue): throw .unknownDataSetType(rawValue)
        }
    }
}
