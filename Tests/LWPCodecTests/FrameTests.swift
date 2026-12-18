import Foundation
import LWPCodec
import Testing

@Suite struct FrameTests {
    /// LWP 3.2. The spec's third value, 128, is covered below because we never produce it.
    @Test(
        arguments: [
            (total: 3, header: [0x03]),
            (total: 127, header: [0x7F]),
            (total: 129, header: [0x81, 0x01]),
            (total: 130, header: [0x82, 0x01]),
            (total: 256, header: [0x80, 0x02]),
            (total: 0x7FFF, header: [0xFF, 0xFF]),
        ] as [(total: Int, header: [UInt8])])
    func lengthEncoding(total: Int, header: [UInt8]) throws {
        let frame = Frame(type: .hubCommand, payload: Data(repeating: 0x5A, count: total - header.count - 2))
        let data = frame.encoded()
        #expect(data.count == total)
        #expect(Array(data.prefix(header.count)) == header)
        #expect(try Frame(decoding: data) == frame)
    }

    @Test func acceptsLength128() throws {
        let data = Data([0x80, 0x01, 0x00, 0x18]) + Data(repeating: 0x5A, count: 124)
        #expect(data.count == 128)
        let frame = try Frame(decoding: data)
        #expect(frame.payload.count == 124)
        #expect(frame.encoded().count == 127)
    }

    @Test func reportsLengthMismatch() {
        #expect(throws: LWPDecodingError.lengthMismatch(declared: 5, actual: 4)) {
            try Frame(decoding: Data([0x05, 0x00, 0x02, 0x01]))
        }
        #expect(throws: LWPDecodingError.lengthMismatch(declared: 4, actual: 5)) {
            try Frame(decoding: Data([0x04, 0x00, 0x02, 0x01, 0x00]))
        }
    }

    @Test(arguments: [[], [0x01], [0x02, 0x00], [0x80], [0x82, 0x00], [0x83, 0x00, 0x00]] as [[UInt8]])
    func rejectsIncompleteHeaders(bytes: [UInt8]) {
        #expect(throws: LWPDecodingError.self) { try Frame(decoding: Data(bytes)) }
    }

    @Test func keepsHubID() throws {
        #expect(try Frame(decoding: Data([0x04, 0x07, 0x02, 0x01])).hubID == 7)
    }
}
