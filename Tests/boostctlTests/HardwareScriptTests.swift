import Foundation
import LWPCodec
import Testing

@testable import boostctl

/// The scripts run only on real hardware, so typing errors have to be found here.
@Suite struct HardwareScriptTests {
    private static let scripts: [URL] = {
        let folder = URL(filePath: #filePath).appending(path: "../../../docs/hardware").standardizedFileURL
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        return (files?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "txt" }
    }()

    @Test func findsScripts() {
        #expect(!Self.scripts.isEmpty)
    }

    @Test(arguments: scripts)
    func containsOnlyWellFormedMessages(script: URL) throws {
        for case .send(let data) in try RawInput.parse(script: String(contentsOf: script, encoding: .utf8)) {
            let message = try Message(decoding: data)
            #expect(message.type != .goIntoBootMode)
            #expect(data.count <= 20, "Would not fit into the smallest Bluetooth packet")
            if case .unknown(.portOutputCommand, let payload) = message { try checkPower(payload) }
        }
    }

    /// CLAUDE.md allows at most 50 % power. Extend this when scripts use further motor commands.
    private func checkPower(_ payload: Data) throws {
        let bytes = [UInt8](payload)
        switch bytes[2] {
        case 0x01, 0x51:
            let power = Int8(bitPattern: try #require(bytes.last))
            #expect(abs(Int(power)) <= 50 || power == 127)
        case 0x15, 0x52, 0x53, 0x54: break
        default: Issue.record("Unchecked motor command: \(hexString(payload))")
        }
    }
}
