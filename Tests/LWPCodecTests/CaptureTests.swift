import Foundation
import LWPCodec
import Testing

/// Every frame ever exchanged with a real hub has to survive decoding and encoding unchanged.
@Suite struct CaptureTests {
    private struct Entry: Decodable {
        var kind: String
        var hex: String?
        var error: String?
    }

    private static let captures: [URL] = {
        let folder = URL(filePath: #filePath).appending(path: "../../Fixtures/captures").standardizedFileURL
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == "jsonl" }
    }()

    /// Sent without parameters on purpose, see `docs/hardware/hw1/4-probes.txt`. The hub never sent a malformed frame.
    private static let malformedOnPurpose = ["06 00 81 00 11 52", "06 00 81 00 11 53"]

    @Test func findsCaptures() {
        #expect(!Self.captures.isEmpty)
    }

    @Test(arguments: captures)
    func framesSurviveARoundTrip(capture: URL) throws {
        let lines = try String(contentsOf: capture, encoding: .utf8).split(separator: "\n")
        var frameCount = 0
        for line in lines {
            let entry = try JSONDecoder().decode(Entry.self, from: Data(line.utf8))
            guard let hex = entry.hex else { continue }
            frameCount += 1
            let data = Data(try hex.split(separator: " ").map { try #require(UInt8($0, radix: 16)) })
            #expect(entry.error == nil)
            if entry.kind == "sent", Self.malformedOnPurpose.contains(hex) { continue }
            #expect(try Message(decoding: data).encoded() == data, "\(hex)")
        }
        #expect(frameCount > 0)
    }
}
