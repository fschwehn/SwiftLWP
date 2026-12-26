import LWPCodec
import Testing

@testable import BoostKit

/// Follows the commands and feedback recorded in HW-3 and HW-5. The expected fates were read off the logs by hand, from what the
/// script intended and how the positions changed.
@Suite struct PortCommandReplayTests {
    struct Session: Sendable, CustomTestStringConvertible {
        var capture: String
        /// In the order of sending: `C` completed, `D` discarded, `-` never answered.
        var fates: [PortID: String]

        var testDescription: String { capture }
    }

    @Test(arguments: [
        Session(capture: "hw3-1-single", fates: [0x00: String(repeating: "C", count: 23)]),
        Session(capture: "hw3-2-pair", fates: [0x10: String(repeating: "C", count: 17)]),
        // Groups as in the script. The third command found the buffer full. SPEC-A30
        Session(
            capture: "hw3-3-buffer",
            fates: [
                0x00: ["CC-", "DC", "DC", "DDC", "DDC", "CC", "DC", "CCC", "CCC", "C", "D", "C"].joined(),
                0x01: "C", 0x10: "DCC",
            ]),
        // Blocked: for degrees, for time, at speed (does not end by itself), for degrees "without" stall detection.
        Session(capture: "hw3-4-stall", fates: [0x00: ["DC", "DC", "CC", "CDC", "C"].joined()]),
        Session(capture: "hw3-5-new", fates: [0x00: String(repeating: "C", count: 8)]),
        Session(capture: "hw3-6-external", fates: [0x02: "CCCCCCCCC" + "DC"]),
        Session(capture: "hw3-7a-degrees", fates: [0x00: "C"]),
        Session(capture: "hw3-7b-position", fates: [0x00: "C"]),
        Session(capture: "hw3-7c-pair", fates: [0x10: "C"]),
        Session(capture: "hw3-7d-cancelled", fates: [0x00: "DC"]),
        Session(
            capture: "hw5-5-off",
            fates: [0x00: String(repeating: "C", count: 16), 0x32: String(repeating: "C", count: 36)]),
        // 30 minutes. The time was up during the last movement, which was braked.
        Session(
            capture: "hw5-6-soak",
            fates: [0x00: String(repeating: "C", count: 134) + "DC", 0x32: String(repeating: "C", count: 971)]),
    ])
    func findsOutWhatBecameOfEveryCommand(session: Session) throws {
        var trackers: [PortID: PortCommandTracker] = [:]
        var fates: [PortID: [Int: Character]] = [:]
        var sentAt: [Int: Double] = [:]
        var nextID = 0

        for frame in try RecordedFrame.all(in: session.capture) {
            // Like the timeout of `HubSession`
            for (port, tracker) in trackers {
                for command in tracker.unanswered where frame.time - sentAt[command.id, default: 0] > 2 {
                    trackers[port]?.remove(command.id)
                }
            }
            switch frame.message {
            case .portOutputCommand(let output) where output.execution.requestsFeedback:
                trackers[output.port, default: PortCommandTracker()].send(
                    .init(id: nextID, isImmediate: output.execution.isImmediate))
                fates[output.port, default: [:]][nextID] = "-"
                sentAt[nextID] = frame.time
                nextID += 1
            case .portOutputCommandFeedback(let feedback):
                for port in feedback.ports {
                    for outcome in trackers[port.port]?.receive(port.status) ?? [] {
                        fates[port.port]?[outcome.id] = outcome.fate == .completed ? "C" : "D"
                    }
                }
            default: break
            }
        }

        #expect(fates.mapValues { String($0.sorted { $0.key < $1.key }.map(\.value)) } == session.fates)
        #expect(trackers.values.allSatisfy { $0.commands.isEmpty }, "Commands left over")
    }
}
