import Foundation
import LWPCodec
import LWPTransport
import Testing

@testable import boostctl

@Suite struct TranscriptTests {
    private let start = ContinuousClock.now
    private let logURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).jsonl")

    private func event(_ bytes: [UInt8], after time: Duration, notificationCount: Int = 1) -> LinkEvent {
        let data = Data(bytes)
        let result = Result { () throws(LWPDecodingError) in try Message(decoding: data) }
        return LinkEvent(time: start + time, kind: .received(data, result, notificationCount: notificationCount))
    }

    @Test func writesOneObjectPerLine() async throws {
        defer { try? FileManager.default.removeItem(at: logURL) }
        let transcript = try Transcript(
            logPath: logURL.path(), redacts: true, date: Date(timeIntervalSince1970: 0), start: start, output: { _ in })
        try await transcript.record(
            LinkEvent(time: start + .milliseconds(5), kind: .stateChanged(.connected(maxWriteLength: 20))))
        try await transcript.note("Test", at: start + .milliseconds(10))
        try await transcript.record(event([0x05, 0x00, 0x04, 0x02, 0x00], after: .milliseconds(1234)))
        try await transcript.record(event([0x05, 0x00, 0x02, 0x01, 0x00], after: .seconds(2), notificationCount: 2))
        try await transcript.record(
            event([0x0B, 0x00, 0x01, 0x0D, 0x06, 1, 2, 3, 4, 5, 6], after: .seconds(3)))

        let lines = try String(contentsOf: logURL, encoding: .utf8).split(separator: "\n")
        #expect(
            lines == [
                #"{"kind":"start","text":"boostctl transcript, 1970-01-01T00:00:00Z","time":0}"#,
                #"{"kind":"state","text":"connected, writes up to 20 bytes","time":0.005}"#,
                #"{"kind":"note","text":"Test","time":0.01}"#,
                #"{"hex":"05 00 04 02 00","kind":"received","text":"hubAttachedIO(HubAttachedIO.detached(port: 0x02))","time":1.234}"#,
                #"{"error":"trailingBytes(count: 1)","hex":"05 00 02 01 00","kind":"received","notifications":2,"time":2}"#,
                #"{"hex":"0B 00 01 0D 06 EE EE EE EE EE EE","kind":"received","redacted":true,"text":"hubProperties(HubProperties.update(HubPropertyValue.primaryMACAddress(EE:EE:EE:EE:EE:EE)))","time":3}"#,
            ])
    }

    @Test func neverOverwritesALog() throws {
        defer { try? FileManager.default.removeItem(at: logURL) }
        try Data("old".utf8).write(to: logURL)
        #expect(throws: (any Error).self) { try Transcript(logPath: logURL.path(), redacts: true) }
        #expect(try Data(contentsOf: logURL) == Data("old".utf8))
    }

    @Test func hiddenEntriesAreStillLogged() async throws {
        defer { try? FileManager.default.removeItem(at: logURL) }
        let transcript = try Transcript(
            logPath: logURL.path(), redacts: true, showsMessages: false, start: start,
            output: { Issue.record("Printed: \($0)") })
        try await transcript.record(event([0x05, 0x00, 0x04, 0x02, 0x00], after: .seconds(1)))
        try await transcript.note("answer: yes", isShown: false)
        let log = try String(contentsOf: logURL, encoding: .utf8)
        #expect(log.contains("05 00 04 02 00") && log.contains("answer: yes"))
    }

    @Test func showsUnknownPayloads() {
        #expect(
            describe(Message.unknown(type: .portValueSingle, payload: Data([0x3C, 0xA4, 0x0F])))
                == "portValueSingle: 3C A4 0F")
    }
}
