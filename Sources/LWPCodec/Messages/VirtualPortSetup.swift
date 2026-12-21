import Foundation

/// LWP 3.30, Virtual Port Setup
///
/// The Move Hub refuses this and announces its virtual port by itself. SPEC-A8
public enum VirtualPortSetup: Hashable, Sendable {
    case disconnect(PortID)
    case connect(PortID, PortID)
    case unknown(UInt8, payload: Data)

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let subCommand = try reader.integer(UInt8.self)
        switch subCommand {
        case 0x00: self = .disconnect(PortID(rawValue: try reader.integer()))
        case 0x01:
            self = .connect(PortID(rawValue: try reader.integer()), PortID(rawValue: try reader.integer()))
        default: self = .unknown(subCommand, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .disconnect(let port): data.append(contentsOf: [0x00, port.rawValue])
        case .connect(let portA, let portB): data.append(contentsOf: [0x01, portA.rawValue, portB.rawValue])
        case .unknown(let subCommand, let payload):
            data.append(subCommand)
            data.append(payload)
        }
    }
}
