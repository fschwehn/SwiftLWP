import Foundation
import Testing

@testable import LWPTransport

@Suite(.timeLimit(.minutes(1))) struct HubScannerTests {
    @Test func reportsHubsAndStopsWithTheCaller() async throws {
        let bluetooth = FakeBluetooth()
        let scanner = HubScanner(makeDriver: bluetooth.factory)
        let hub = DiscoveredHub(id: UUID(), name: "Hub", advertisement: nil, rssi: -50)

        let stream = await scanner.hubs()
        let driver = await bluetooth.driver()
        await driver.emit(.available)
        await driver.emit(.discovered(hub))
        for try await found in stream {
            #expect(found == hub)
            break
        }
        // Ending the old stream is part of this call, so nothing has to be waited for.
        _ = await scanner.hubs()
        #expect(driver.calls == [.startScanning, .stopScanning])
    }

    @Test func throwsWithoutBluetooth() async {
        let bluetooth = FakeBluetooth()
        let stream = await HubScanner(makeDriver: bluetooth.factory).hubs()
        await bluetooth.driver().emit(.unavailable(.unauthorized))
        await #expect(throws: HubConnectionError.bluetoothUnavailable(.unauthorized)) {
            for try await _ in stream {}
        }
    }
}
