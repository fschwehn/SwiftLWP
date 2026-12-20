import Foundation
import LWPCodec

/// The second is what a hub with firmware 2.0.00.0017 calls itself after its name is reset. SPEC-A22
private let defaultNames = ["LEGO Move Hub", "Move Hub"]

/// Removes what identifies the user's hub from a frame: its MAC addresses, and its name unless that is the default.
///
/// Lengths stay, and so do the NUL bytes of a name, because open questions about the spec depend on them. Every byte
/// of a MAC address is replaced, zeros included. Works on the bytes, so that frames we cannot decode are covered as well.
func redact(_ frame: Data) -> Data {
    let bytes = [UInt8](frame)
    guard let first = bytes.first else { return frame }
    let typeIndex = first & 0x80 == 0 ? 2 : 3
    let payloadIndex = typeIndex + 3
    guard bytes.count > payloadIndex, bytes[typeIndex] == MessageType.hubProperties.rawValue else { return frame }

    let payload = bytes[payloadIndex...]
    let redactedPayload: [UInt8]
    switch HubProperty(rawValue: bytes[typeIndex + 1]) {
    case .advertisingName:
        let name = payload.prefix(while: { $0 != 0 })
        if defaultNames.contains(where: { name.elementsEqual($0.utf8) }) { return frame }
        redactedPayload = payload.map { $0 == 0 ? 0 : UInt8(ascii: "X") }
    case .primaryMACAddress, .secondaryMACAddress:
        redactedPayload = payload.map { _ in 0xEE }
    default:
        return frame
    }
    return Data(bytes[..<payloadIndex] + redactedPayload)
}
