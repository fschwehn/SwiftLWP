import Foundation
import LWPCodec

/// Lets a script talk to a device without knowing where it is plugged in.
actor DeviceFinder {
    private var types: [PortID: IOType] = [:]
    private var redirections: [PortID: PortID] = [:]

    func handle(_ message: Message) {
        guard case .hubAttachedIO(let event) = message else { return }
        switch event {
        case .attached(let port, let type, _, _): types[port] = type
        case .detached(let port): types[port] = nil
        case .attachedVirtual, .unknown: break
        }
    }

    /// Returns the port with the lowest number that has such a device, and remembers it for `redirect`.
    func find(_ type: IOType, as scriptPort: PortID) -> PortID? {
        let port = types.filter { $0.value == type }.keys.min { $0.rawValue < $1.rawValue }
        if let port { redirections[scriptPort] = port }
        return port
    }

    /// Replaces the port in messages that start with one.
    func redirect(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        // 0x21, 0x22, 0x41, 0x42 and 0x81. All of them are short, so the length takes one byte.
        guard bytes.count > 3, [0x21, 0x22, 0x41, 0x42, 0x81].contains(bytes[2]),
            let port = redirections[PortID(rawValue: bytes[3])]
        else { return data }
        bytes[3] = port.rawValue
        return Data(bytes)
    }
}
