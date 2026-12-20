import Foundation

/// LWP 3.22, Port Input Format Setup (Single), and the hub's confirmation, LWP 3.28, Port Input Format (Single).
/// Both have the same fields.
public struct PortInputFormat: Hashable, Sendable {
    public var port: PortID
    public var mode: UInt8
    /// How much the value has to change before the hub reports it. The spec advises against 0, which floods the link.
    public var deltaInterval: UInt32
    /// Without notifications, the value has to be requested with `PortInformationRequest`.
    public var notificationsEnabled: Bool

    public init(port: PortID, mode: UInt8, deltaInterval: UInt32, notificationsEnabled: Bool) {
        self.port = port
        self.mode = mode
        self.deltaInterval = deltaInterval
        self.notificationsEnabled = notificationsEnabled
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        mode = try reader.integer()
        deltaInterval = try reader.integer()
        notificationsEnabled = try reader.bool()
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, mode])
        data.append(integer: deltaInterval)
        data.append(notificationsEnabled ? 1 : 0)
    }
}

/// LWP 3.23, Port Input Format Setup (CombinedMode)
///
/// The order is: `lock`, one `PortInputFormat` per mode, `setModeDataSets`, then `unlockAndStart`.
public struct PortInputFormatCombinedSetup: Hashable, Sendable {
    /// LWP 3.23.2, Port Input Format Setup (Sub-) Commands
    public enum Command: Hashable, Sendable {
        /// `combinationIndex` points into `PortInformation.possibleModeCombinations`. The position in `dataSets` is the
        /// bit by which values are addressed later. The hub accepts any order. SPEC-A14
        case setModeDataSets(combinationIndex: UInt8, dataSets: [ModeDataSet])
        case lock
        /// Each data set is reported when it changes, alone or with others that changed at the same time. With
        /// `multiUpdate`, a change of the first data set reports all of them.
        case unlockAndStart(multiUpdate: Bool)
        /// Back to single mode 0.
        case reset
        case unknown(UInt8, payload: Data)
    }

    public var port: PortID
    public var command: Command

    public init(port: PortID, command: Command) {
        self.port = port
        self.command = command
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        let subCommand = try reader.integer(UInt8.self)
        switch subCommand {
        case 0x01:
            let index = try reader.integer(UInt8.self)
            command = .setModeDataSets(
                combinationIndex: index, dataSets: reader.rest().map { ModeDataSet(rawValue: $0) })
        case 0x02: command = .lock
        case 0x03: command = .unlockAndStart(multiUpdate: true)
        case 0x04: command = .unlockAndStart(multiUpdate: false)
        case 0x06: command = .reset
        default: command = .unknown(subCommand, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        data.append(port.rawValue)
        switch command {
        case .setModeDataSets(let combinationIndex, let dataSets):
            data.append(contentsOf: [0x01, combinationIndex])
            data.append(contentsOf: dataSets.map(\.rawValue))
        case .lock: data.append(0x02)
        case .unlockAndStart(let multiUpdate): data.append(multiUpdate ? 0x03 : 0x04)
        case .reset: data.append(0x06)
        case .unknown(let subCommand, let payload):
            data.append(subCommand)
            data.append(payload)
        }
    }
}

/// LWP 3.23.1, one data set of a mode, e.g. the green part of a colour: `MMMM DDDD`
public struct ModeDataSet: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Both have to be below 16. Returns nil otherwise.
    public init?(mode: UInt8, dataSet: UInt8) {
        guard mode < 16, dataSet < 16 else { return nil }
        self.init(rawValue: mode << 4 | dataSet)
    }

    public var mode: UInt8 { rawValue >> 4 }
    public var dataSet: UInt8 { rawValue & 0x0F }
}

extension ModeDataSet: CustomStringConvertible {
    public var description: String { "\(mode).\(dataSet)" }
}

/// LWP 3.29, Port Input Format (CombinedMode)
public struct PortInputFormatCombined: Hashable, Sendable {
    public var port: PortID
    /// Use `combinationIndex` and `isMultiUpdateEnabled`.
    public var control: UInt8
    /// The positions in `setModeDataSets` that are set up. Little-endian, unlike the same field in
    /// `PortValueCombined`. SPEC-A2
    ///
    /// The hub sends this after `unlockAndStart` only. It answers `lock` and `reset` with `PortInputFormat`, not with
    /// this message and pointer 0, as the spec says. SPEC-A13
    public var dataSetPointers: UInt16

    public init(port: PortID, control: UInt8, dataSetPointers: UInt16) {
        self.port = port
        self.control = control
        self.dataSetPointers = dataSetPointers
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        port = PortID(rawValue: try reader.integer())
        control = try reader.integer()
        dataSetPointers = try reader.integer()
    }

    func encode(to data: inout Data) {
        data.append(contentsOf: [port.rawValue, control])
        data.append(integer: dataSetPointers)
    }

    public var combinationIndex: UInt8 { control & 0x0F }
    /// Bit 7; the spec prints the bits as hex. SPEC-B5
    public var isMultiUpdateEnabled: Bool { control & 0x80 != 0 }
}
