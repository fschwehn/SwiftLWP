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
            ask Did it click?
            """
        #expect(
            try RawInput.parse(script: script) == [
                .note("Firmware version"), .send(Data([5, 0, 1, 3, 5])), .wait(seconds: 1.5),
                .pause("Press the button"), .ask("Did it click?"),
            ])
    }

    @Test(arguments: ["hello", "wait", "wait long", "wait -1", "wait nan", "ask", "05 0"])
    func rejectsOtherLines(line: String) {
        #expect(throws: RawInput.SyntaxError(line: line)) { try RawInput(line: line) }
    }
}

@Suite struct PromptTests {
    @Test func numbersPromptsOnly() {
        let prompts = Prompt.prompts(in: [.note("n"), .pause("a"), .wait(seconds: 1), .ask("b")])
        #expect(
            prompts == [
                1: Prompt(kind: .pause, text: "a", number: 1, count: 2),
                3: Prompt(kind: .question, text: "b", number: 2, count: 2),
            ])
    }

    @Test func showsHeadlineAndDetails() {
        let prompt = Prompt(kind: .pause, text: "Motor A moves.|Watch: the wheel", number: 2, count: 5)
        let lines = prompt.rendered(colored: false).split(separator: "\n")
        #expect(
            lines.dropFirst() == [
                "[2/5] READY?  Motor A moves.", "    Watch: the wheel", ">>> Press Return to start: ",
            ])
        #expect(!prompt.rendered(colored: false).contains("\u{1B}"))
        #expect(prompt.rendered(colored: true).contains("\u{1B}[1;33m"))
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
