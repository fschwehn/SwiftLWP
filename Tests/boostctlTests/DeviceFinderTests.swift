import Foundation
import LWPCodec
import Testing

@testable import boostctl

@Suite struct DeviceFinderTests {
    private static let version = VersionNumber(rawValue: 0)

    @Test func sendsToWhereTheDeviceIs() async throws {
        let finder = DeviceFinder()
        #expect(await finder.find(.visionSensor, as: 0x02) == nil)
        await finder.handle(
            .hubAttachedIO(
                .attached(
                    port: 0x03, type: .visionSensor, hardwareRevision: Self.version, softwareRevision: Self.version)))
        #expect(await finder.find(.visionSensor, as: 0x02) == 0x03)

        let request = Data([0x05, 0x00, 0x21, 0x02, 0x00])
        #expect(await finder.redirect(request) == Data([0x05, 0x00, 0x21, 0x03, 0x00]))
        // Another port, and a message without one
        let others = [Data([0x05, 0x00, 0x21, 0x00, 0x00]), Data([0x05, 0x00, 0x01, 0x02, 0x05])]
        for data in others { #expect(await finder.redirect(data) == data) }

        await finder.handle(.hubAttachedIO(.detached(port: 0x03)))
        #expect(await finder.find(.visionSensor, as: 0x02) == nil)
    }

    @Test func parses() throws {
        #expect(
            try RawInput(line: "device 25 02 Color & Distance Sensor")
                == .device(.visionSensor, scriptPort: 0x02, name: "Color & Distance Sensor"))
        for wrong in ["device", "device 25", "device 25 02", "device xx 02 name"] {
            #expect(throws: RawInput.SyntaxError.self) { try RawInput(line: wrong) }
        }
    }
}
