import Foundation
import LWPCodec
import Testing

@Suite struct MessageTests {
    @Test(arguments: messageVectors)
    func decodes(vector: Vector) throws {
        #expect(try Message(decoding: vector.data) == vector.message)
    }

    /// Together with `decodes` this is also the round trip.
    @Test(arguments: messageVectors)
    func encodes(vector: Vector) {
        #expect(vector.message.encoded() == vector.data)
    }

    @Test(arguments: messageVectors)
    func rejectsFramesCutShort(vector: Vector) {
        for count in 0..<vector.bytes.count {
            #expect(throws: LWPDecodingError.self) { try Message(decoding: vector.data.prefix(count)) }
        }
    }

    /// The header is consistent here, so this reaches the decoding of the fields.
    @Test(arguments: messageVectors.filter { !$0.isOpenEnded && $0.bytes.count > 3 })
    func rejectsMissingFieldBytes(vector: Vector) {
        for count in 3..<vector.bytes.count {
            var bytes = Array(vector.bytes.prefix(count))
            bytes[0] = UInt8(count)
            #expect(throws: LWPDecodingError.self) { try Message(decoding: Data(bytes)) }
        }
    }

    @Test func rejectsTrailingBytes() {
        #expect(throws: LWPDecodingError.trailingBytes(count: 1)) {
            try Message(decoding: Data([0x05, 0x00, 0x02, 0x01, 0x00]))
        }
    }

    @Test func rejectsOtherHubs() {
        #expect(throws: LWPDecodingError.unexpectedHubID(1)) {
            try Message(decoding: Data([0x04, 0x01, 0x02, 0x01]))
        }
    }

    @Test func rejectsInvalidBool() {
        #expect(throws: LWPDecodingError.invalidBool(2)) {
            try Message(decoding: Data([0x06, 0x00, 0x01, 0x11, 0x06, 0x02]))
        }
    }

    @Test func textEndsAtFirstNUL() throws {
        let data = Data([0x0A, 0x00, 0x01, 0x01, 0x06, 0x48, 0x75, 0x62, 0x00, 0x00])
        #expect(try Message(decoding: data) == .hubProperties(.update(.advertisingName("Hub"))))
    }

    @Test func decodesSlicesThatDoNotStartAtZero() throws {
        let slice = Data([0xAA, 0xBB, 0x04, 0x00, 0x02, 0x01]).dropFirst(2)
        #expect(slice.startIndex == 2)
        #expect(try Message(decoding: slice) == .hubAction(.switchOffHub))
    }

    /// Whatever arrives must throw or decode, never crash, and what decodes must encode and decode to itself.
    @Test func survivesRandomPayloads() throws {
        var random = SplitMix64(state: 17101)
        for type in UInt8.min...UInt8.max {
            for _ in 0..<200 {
                // Small values reach more branches than evenly distributed ones.
                let payload = Data(
                    (0..<Int.random(in: 0...20, using: &random)).map { _ in
                        UInt8.random(in: 0...(Bool.random(using: &random) ? 8 : 255), using: &random)
                    })
                let data = Frame(type: MessageType(rawValue: type), payload: payload).encoded()
                guard let message = try? Message(decoding: data) else { continue }
                #expect(try Message(decoding: message.encoded()) == message)
            }
        }
    }
}

/// A seeded generator, so that a failure can be reproduced.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
