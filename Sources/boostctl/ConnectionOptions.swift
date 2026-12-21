import ArgumentParser
import Foundation

/// Shared by all commands that connect to a hub.
struct ConnectionOptions: ParsableArguments {
    @Option(help: "Record everything in this new file, as JSON Lines.", completion: .file())
    var log: String?

    @Option(help: "Connect to the hub with this identifier (see scan) instead of the first Move Hub.")
    var id: String?

    @Option(help: "How long to look for the hub, in seconds.")
    var timeout: Double = 30

    @Flag(help: "Keep the hub's MAC address and name in output and log.")
    var showIdentity = false

    func validate() throws {
        guard timeout > 0 else { throw ValidationError("The timeout must be positive.") }
        if let id, UUID(uuidString: id) == nil { throw ValidationError("The identifier is not a UUID.") }
    }

    var hubID: UUID? { id.flatMap(UUID.init) }
    var connectionTimeout: Duration { .seconds(timeout) }
}
