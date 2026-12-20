import Foundation

/// LWP 3.7, Hub Attached I/O
public enum HubAttachedIO: Hashable, Sendable {
    case detached(port: PortID)
    case attached(port: PortID, type: IOType, hardwareRevision: VersionNumber, softwareRevision: VersionNumber)
    /// A port that drives `portA` and `portB` together, e.g. AB on the Move Hub.
    case attachedVirtual(port: PortID, type: IOType, portA: PortID, portB: PortID)
    case unknown(port: PortID, event: UInt8, payload: Data)

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        let port = PortID(rawValue: try reader.integer())
        let event = try reader.integer(UInt8.self)
        switch event {
        case 0x00:
            self = .detached(port: port)
        case 0x01:
            self = .attached(
                port: port,
                type: IOType(rawValue: try reader.integer()),
                hardwareRevision: VersionNumber(rawValue: try reader.integer()),
                softwareRevision: VersionNumber(rawValue: try reader.integer())
            )
        case 0x02:
            self = .attachedVirtual(
                port: port,
                type: IOType(rawValue: try reader.integer()),
                portA: PortID(rawValue: try reader.integer()),
                portB: PortID(rawValue: try reader.integer())
            )
        default:
            self = .unknown(port: port, event: event, payload: reader.rest())
        }
    }

    func encode(to data: inout Data) {
        switch self {
        case .detached(let port):
            data.append(contentsOf: [port.rawValue, 0x00])
        case .attached(let port, let type, let hardwareRevision, let softwareRevision):
            data.append(contentsOf: [port.rawValue, 0x01])
            data.append(integer: type.rawValue)
            data.append(integer: hardwareRevision.rawValue)
            data.append(integer: softwareRevision.rawValue)
        case .attachedVirtual(let port, let type, let portA, let portB):
            data.append(contentsOf: [port.rawValue, 0x02])
            data.append(integer: type.rawValue)
            data.append(contentsOf: [portA.rawValue, portB.rawValue])
        case .unknown(let port, let event, let payload):
            data.append(contentsOf: [port.rawValue, event])
            data.append(payload)
        }
    }
}
