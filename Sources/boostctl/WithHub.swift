import BoostKit
import LWPTransport

/// Connects, runs the body, and disconnects whatever happens. Records everything if a log was asked for.
///
/// - Parameter reconnect: Most commands are short, and should fail rather than go on after a loss.
func withHub(
    _ options: ConnectionOptions, reconnect: ReconnectPolicy? = nil, _ body: (MoveHub) async throws -> Void
) async throws {
    let transcript = try Transcript(logPath: options.log, redacts: !options.showIdentity, output: { _ in })
    let connection = HubConnection(reconnect: reconnect)
    let events = connection.events()
    let recorder = Task {
        for await event in events { try await transcript.record(event) }
    }
    let hub = MoveHub(connection: connection)

    print("Press the green button on the hub.")
    let result: Result<Void, any Error>
    do {
        try await hub.connect(to: options.hubID, timeout: options.connectionTimeout)
        try await body(hub)
        result = .success(())
    } catch let error as HubConnectionError {
        result = .failure(CommandFailure(error))
    } catch let error as HubError {
        result = .failure(CommandFailure(error))
    } catch let error as MotorError {
        result = .failure(CommandFailure(error))
    } catch let error as SensorError {
        result = .failure(CommandFailure(error))
    } catch {
        result = .failure(error)
    }
    await hub.disconnect()
    // The events end with the connection, so this waits until everything is on file.
    try await recorder.value
    try result.get()
}
