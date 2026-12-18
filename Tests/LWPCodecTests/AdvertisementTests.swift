import Foundation
import LWPCodec
import Testing

/// derived, LWP 2.1
@Suite struct AdvertisementTests {
    @Test func moveHub() throws {
        let data = Data([0x97, 0x03, 0x01, 0x40, 0x06, 0xFE, 0x61, 0x00])
        let advertisement = try #require(Advertisement(manufacturerData: data))
        #expect(advertisement.button == .pressed)
        #expect(advertisement.systemTypeID == .boostMoveHub)
        #expect(advertisement.capabilities == 0x06)
        #expect(advertisement.lastNetworkID == 0xFE)
        #expect(advertisement.status == 0x61)
    }

    @Test func toleratesMissingOptionalFields() throws {
        let advertisement = try #require(Advertisement(manufacturerData: Data([0x97, 0x03, 0x00, 0x40])))
        #expect(advertisement.systemTypeID == .boostMoveHub)
        #expect(advertisement.capabilities == nil)
    }

    @Test(arguments: [[], [0x97], [0x97, 0x03, 0x00], [0x4C, 0x00, 0x00, 0x40, 0x06]] as [[UInt8]])
    func rejectsOthers(bytes: [UInt8]) {
        #expect(Advertisement(manufacturerData: Data(bytes)) == nil)
    }
}
