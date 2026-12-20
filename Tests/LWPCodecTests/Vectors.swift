import Foundation
import LWPCodec
import Testing

/// Where the bytes of a vector come from. See "Testing" in CLAUDE.md.
enum Source: Sendable {
    /// Printed in the spec, in this section.
    case spec(String)
    /// Built by hand from the field table in this section.
    case derived(String)
    /// Recorded from a real hub, in this file of `Tests/Fixtures/captures`.
    case capture(String)
    /// Found in this project's tests.
    case thirdparty(String)
}

struct Vector: Sendable, CustomTestStringConvertible {
    let bytes: [UInt8]
    let message: Message
    let source: Source
    /// Whether removing the last byte leaves something that is still well-formed, as with text.
    let isOpenEnded: Bool

    init(_ bytes: [UInt8], _ message: Message, _ source: Source, isOpenEnded: Bool = false) {
        self.bytes = bytes
        self.message = message
        self.source = source
        self.isOpenEnded = isOpenEnded
    }

    var data: Data { Data(bytes) }
    var testDescription: String { "\(message) [\(source)]" }
}
