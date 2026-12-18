import Foundation

/// The common header and the undecoded rest of a message. LWP 3.1, Common Message Header
public struct Frame: Hashable, Sendable {
    /// Always 0 according to the spec. Kept so that a log can show what was really received.
    public var hubID: UInt8
    public var type: MessageType
    public var payload: Data

    /// The largest payload the two-byte length field can describe.
    public static let maxPayloadCount = 0x7FFF - 4

    public init(hubID: UInt8 = 0, type: MessageType, payload: Data = Data()) {
        precondition(payload.count <= Self.maxPayloadCount, "Payload does not fit into a message")
        self.hubID = hubID
        self.type = type
        self.payload = payload
    }

    /// Decodes exactly one message.
    public init(decoding data: Data) throws(LWPDecodingError) {
        var reader = ByteReader(data)

        // LWP 3.2, Message Length Encoding: bit 7 of the first byte announces a second one.
        // The length covers the whole message, including the length field itself.
        let first = try reader.integer(UInt8.self)
        var length = Int(first & 0x7F)
        if first & 0x80 != 0 {
            length |= Int(try reader.integer(UInt8.self)) << 7
        }
        guard length == data.count else {
            throw .lengthMismatch(declared: length, actual: data.count)
        }

        hubID = try reader.integer()
        type = MessageType(rawValue: try reader.integer())
        payload = reader.rest()
    }

    /// Uses the shortest length encoding, so a total of 128 bytes never occurs. SPEC-B14
    public func encoded() -> Data {
        let contentCount = 2 + payload.count
        var data = Data()
        if contentCount + 1 <= 0x7F {
            data.append(UInt8(contentCount + 1))
        } else {
            let length = contentCount + 2
            data.append(UInt8(length & 0x7F) | 0x80)
            data.append(UInt8(length >> 7))
        }
        data.append(hubID)
        data.append(type.rawValue)
        data.append(payload)
        return data
    }
}
