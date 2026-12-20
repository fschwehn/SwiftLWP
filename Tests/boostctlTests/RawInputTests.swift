import Foundation
import Testing

@testable import boostctl

@Suite struct RawInputTests {
    @Test func parsesScripts() throws {
        let script = """
            # Firmware version
            05 00 01 03 05   # with a comment

            wait 1.5
            pause Press the button
            """
        #expect(
            try RawInput.parse(script: script) == [
                .note("Firmware version"), .send(Data([5, 0, 1, 3, 5])), .wait(seconds: 1.5),
                .pause("Press the button"),
            ])
    }

    @Test(arguments: ["hello", "wait", "wait long", "wait -1", "wait nan", "05 0"])
    func rejectsOtherLines(line: String) {
        #expect(throws: RawInput.SyntaxError(line: line)) { try RawInput(line: line) }
    }
}

@Suite struct RedactionTests {
    @Test func hidesAddressAndName() {
        #expect(
            redact(Data([0x0B, 0x00, 0x01, 0x0D, 0x06, 0x00, 0x16, 0x53, 0xA0, 0xD1, 0xD4]))
                == Data([0x0B, 0x00, 0x01, 0x0D, 0x06, 0xEE, 0xEE, 0xEE, 0xEE, 0xEE, 0xEE]),
            "Zero bytes of an address are hidden too")
        #expect(
            redact(Data([0x09, 0x00, 0x01, 0x01, 0x06] + Array("Bob".utf8) + [0]))
                == Data([0x09, 0x00, 0x01, 0x01, 0x06] + Array("XXX".utf8) + [0]))
    }

    @Test func keepsEverythingElse() {
        for frame in [
            Data([0x12, 0x00, 0x01, 0x01, 0x06] + Array("LEGO Move Hub".utf8)),
            Data([0x0D, 0x00, 0x01, 0x01, 0x06] + Array("Move Hub".utf8)),
            Data([0x05, 0x00, 0x01, 0x01, 0x05]), Data([0x06, 0x00, 0x01, 0x06, 0x06, 0x64]),
            Data([0x05, 0x00, 0x04, 0x0D, 0x00]), Data([0x80]), Data(),
        ] {
            #expect(redact(frame) == frame)
        }
    }
}
