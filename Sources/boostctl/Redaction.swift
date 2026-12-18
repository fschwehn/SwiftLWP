import Foundation
import LWPCodec

/// Removes what identifies the user's hub from a frame: its MAC addresses, and its name unless that is the default.
///
/// Lengths and NUL bytes stay, because open questions about the spec depend on them. Works on the bytes, so that
/// frames we cannot decode are covered as well.
func redact(_ frame: Data) -> Data {
    let bytes = [UInt8](frame)
    guard let first = bytes.first else { return frame }
    let typeIndex = first & 0x80 == 0 ? 2 : 3
    let payloadIndex = typeIndex + 3
    guard bytes.count > payloadIndex, bytes[typeIndex] == MessageType.hubProperties.rawValue else { return frame }

    let payload = bytes[payloadIndex...]
    let placeholder: UInt8
    switch HubProperty(rawValue: bytes[typeIndex + 1]) {
    case .advertisingName:
        if payload.prefix(while: { $0 != 0 }).elementsEqual("LEGO Move Hub".utf8) { return frame }
        placeholder = UInt8(ascii: "X")
    case .primaryMACAddress, .secondaryMACAddress:
        placeholder = 0xEE
    default:
        return frame
    }
    return Data(bytes[..<payloadIndex] + payload.map { $0 == 0 ? 0 : placeholder })
}
