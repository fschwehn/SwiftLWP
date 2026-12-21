import Foundation
import LWPCodec
import LWPTransport

/// What BoostKit needs from a connection, so that tests can replace the hub.
protocol HubLink: Sendable {
    /// Starts with the next message. Ends when the connection does.
    func messages() -> AsyncStream<Message>
    /// Sends nothing to the hub by itself.
    func open(hub id: UUID?, timeout: Duration) async throws
    func send(_ message: Message) async throws
    func disconnect() async
}

extension HubConnection: HubLink {
    func open(hub id: UUID?, timeout: Duration) async throws {
        try await connect(to: id, timeout: timeout, greeting: nil)
    }

    /// `disconnect(timeout:)` has a default argument, which does not satisfy the protocol by itself.
    func disconnect() async {
        await disconnect(timeout: .seconds(5))
    }
}
