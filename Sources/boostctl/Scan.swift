import ArgumentParser
import Foundation
import LWPCodec
import LWPTransport

struct Scan: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List LEGO hubs in range. Press the green button on the hub first.")

    @Option(help: "How long to scan, in seconds.")
    var timeout: Double = 10

    func validate() throws {
        guard timeout > 0 else { throw ValidationError("The timeout must be positive.") }
    }

    func run() async throws {
        print("Scanning for \(timeout.formatted()) s ...")
        let hubs = await HubScanner().hubs()
        let scan = Task {
            // The manufacturer data may arrive later than the hub's first advertisement, so print on change.
            var printed: [UUID: String] = [:]
            for try await hub in hubs where printed[hub.id] != describe(hub) {
                printed[hub.id] = describe(hub)
                print("\(hub.id)  \(describe(hub))  \(hub.rssi) dBm")
            }
            return printed.count
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(timeout))
            scan.cancel()
        }
        defer { timer.cancel() }
        do {
            let count = try await scan.value
            print(count == 0 ? "No hub found." : "\(count) found.")
        } catch let error as HubConnectionError {
            throw CommandFailure(error)
        }
    }

    private func describe(_ hub: DiscoveredHub) -> String {
        let type =
            switch hub.advertisement?.systemTypeID {
            case .boostMoveHub?: "Move Hub"
            case let id?: "system type \(id)"
            case nil: "type unknown"
            }
        return "\(hub.name ?? "(no name)")  [\(type)]"
    }
}
