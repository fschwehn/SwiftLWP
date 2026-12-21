import Foundation
import LWPCodec
import LWPTransport
import Synchronization

@testable import BoostKit

/// Answers with what the real hub answered in hardware session HW-1.
final class FakeHub: HubLink, Sendable {
    private struct State {
        var sent: [Message] = []
        var isSilent = false
    }

    private let broadcaster = Broadcaster<Message>()
    private let state = Mutex(State())
    private let recording: Recording

    init(recording: Recording) { self.recording = recording }

    var sent: [Message] { state.withLock { $0.sent } }

    /// From now on, replies have to be sent with `emit`.
    func stopAnswering() { state.withLock { $0.isSilent = true } }
    func emit(_ message: Message) { broadcaster.send(message) }

    /// Returns once this many messages have been sent.
    func waitForSent(_ count: Int) async { while sent.count < count { await Task.yield() } }

    func messages() -> AsyncStream<Message> { broadcaster.stream() }

    func open(hub id: UUID?, timeout: Duration) async throws {
        for message in recording.startup { broadcaster.send(message) }
    }

    func send(_ message: Message) async throws {
        let isSilent = state.withLock {
            $0.sent.append(message)
            return $0.isSilent
        }
        if !isSilent, let reply = recording.replies[message] { broadcaster.send(reply) }
    }

    func disconnect() async { broadcaster.finish() }
}

/// An injected clock for `HubSession`: the requests with these numbers time out at once, the others never do.
/// Requests are counted from 0 in the order they are sent.
final class Timeouts: Sendable {
    private let expiring: Set<Int>
    private let count = Mutex(0)

    init(expiring: Set<Int>) { self.expiring = expiring }

    func sleep(_ duration: Duration) async throws {
        let number = count.withLock { count in
            defer { count += 1 }
            return count
        }
        if !expiring.contains(number) { try await Task.sleep(for: .seconds(3600)) }
    }
}

/// Requests and replies taken from `Tests/Fixtures/captures`.
struct Recording: Sendable {
    private struct Entry: Decodable {
        var kind: String
        var hex: String?
    }

    var startup: [Message] = []
    var replies: [Message: Message] = [:]

    static let hw1 = Result { try Recording(captures: ["hw1-2-properties", "hw1-3-modes", "hw1-3b-modes-rest"]) }

    init(captures: [String]) throws {
        let folder = URL(filePath: #filePath).appending(path: "../../Fixtures/captures").standardizedFileURL
        for capture in captures {
            let text = try String(contentsOf: folder.appending(path: "\(capture).jsonl"), encoding: .utf8)
            var frames: [(isSent: Bool, message: Message)] = []
            for line in text.split(separator: "\n") {
                let entry = try JSONDecoder().decode(Entry.self, from: Data(line.utf8))
                guard let hex = entry.hex else { continue }
                let data = Data(hex.split(separator: " ").compactMap { UInt8($0, radix: 16) })
                frames.append((entry.kind == "sent", try Message(decoding: data)))
            }
            startup = frames.map(\.message).filter { $0.type == .hubAttachedIO }
            for (index, frame) in frames.enumerated() where frame.isSent && replies[frame.message] == nil {
                replies[frame.message] =
                    frames[index...].first { !$0.isSent && Self.answers($0.message, frame.message) }?
                    .message
            }
        }
    }

    private static func answers(_ reply: Message, _ request: Message) -> Bool {
        switch (request, reply) {
        case (_, .genericError(let error)):
            error.command == request.type
        case (.hubProperties(.requestUpdate(let property)), .hubProperties(.update(let value))):
            value.property == property
        case (.portInformationRequest(let request), .portInformation(let reply)):
            reply.port == request.port && reply.type == request.type
        case (.portModeInformationRequest(let request), .portModeInformation(let reply)):
            reply.port == request.port && reply.mode == request.mode && reply.value.type == request.type
        default:
            false
        }
    }
}
