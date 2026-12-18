import Foundation
import Testing

@testable import boostctl

@Suite struct HexBytesTests {
    @Test(arguments: ["0F 00 04", "0f-00-04", "0F:00:04", "0x0F, 0x00, 0x04", "0F0004", " 0F00 04\n"])
    func acceptsCommonNotations(text: String) {
        #expect(parseHexBytes(text) == Data([0x0F, 0x00, 0x04]))
    }

    @Test(arguments: ["", "  ", "0", "0F0", "0x", "GG", "+1", "0F 0"])
    func rejectsAnythingElse(text: String) {
        #expect(parseHexBytes(text) == nil)
    }
}
