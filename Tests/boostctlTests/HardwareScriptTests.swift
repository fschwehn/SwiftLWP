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
            // By message type, not by case: this must keep working once Port Output Command has its own case.
            if message.type == .portOutputCommand { checkPower(of: data) }
        }
    }

    /// CLAUDE.md allows at most 50 % power. Reads the frame itself (length, hub ID, 0x81, port, startup and
    /// completion, sub-command, ...), and refuses to pass a command whose layout it does not know.
    /// Extend this when scripts use further motor commands.
    private func checkPower(of frame: Data) {
        let bytes = [UInt8](frame)
        guard bytes.count >= 6 else {
            Issue.record("Too short for a motor command: \(hexString(frame))")
            return
        }
        // StartPower(Power), and WriteDirectModeData in mode 0, which for these motors is the power.
        let isOnePower = (bytes[5] == 0x01 && bytes.count == 7) || (bytes[5] == 0x51 && bytes.count == 8 && bytes[6] == 0)
        if isOnePower {
            let power = Int8(bitPattern: bytes[bytes.count - 1])
            #expect(abs(Int(power)) <= 50 || power == 127, "Above 50 % power: \(hexString(frame))")
        } else if ![0x15, 0x52, 0x53, 0x54].contains(bytes[5]) {
            Issue.record("Unchecked motor command: \(hexString(frame))")
        }
    }
}
