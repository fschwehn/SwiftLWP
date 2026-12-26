import Foundation
import LWPCodec
import LWPTransport

/// What BoostKit needs from a connection, so that tests can replace the hub.
protocol HubLink: Sendable {
    /// Starts with the next event. Ends when the connection does. Losing and restoring the link are part of it, so that
    /// messages can be told apart by the link that they came from.
    func events() -> AsyncStream<LinkEvent>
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
