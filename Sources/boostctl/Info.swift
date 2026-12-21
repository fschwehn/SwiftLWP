import ArgumentParser
import BoostKit
import Foundation
import LWPCodec
import LWPTransport

struct Info: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show versions, battery level, and all ports with their modes. Nothing moves.")

    @OptionGroup var options: ConnectionOptions

    func run() async throws {
        let transcript = try Transcript(logPath: options.log, redacts: !options.showIdentity, output: { _ in })
        let connection = HubConnection()
        let events = connection.events()
        let recorder = Task {
            for await event in events { try await transcript.record(event) }
        }
        let hub = MoveHub(connection: connection)

        print("Press the green button on the hub.")
        let result: Result<Void, any Error>
        do {
            try await hub.connect(to: options.hubID, timeout: options.connectionTimeout)
            try await show(hub)
            result = .success(())
        } catch let error as HubConnectionError {
            result = .failure(CommandFailure(error))
        } catch let error as HubError {
            result = .failure(CommandFailure(error))
        } catch {
            result = .failure(error)
        }
        await hub.disconnect()
        // The events end with the connection, so this waits until everything is on file.
        try await recorder.value
        try result.get()
    }

    private func show(_ hub: MoveHub) async throws {
        print(describe(try await hub.information(), showIdentity: options.showIdentity))
        for device in await hub.attachedDevices {
            do {
                print("\n" + describe(try await hub.describe(device.port)))
            } catch let error as HubError where error != .notConnected {
                // One odd device should not hide the others.
                print("\nPort \(device.port)  \(device.type)\n  \(CommandFailure(error))")
            }
        }
    }
}

func describe(_ information: MoveHub.Information, showIdentity: Bool) -> String {
    var lines = [
        "Firmware      \(information.firmwareVersion)",
        "Hardware      \(information.hardwareVersion)",
        "Radio         \(information.radioFirmwareVersion)",
        "LWP version   \(information.lwpVersion)",
        "Manufacturer  \(information.manufacturer)",
        "Battery       \(information.batteryLevel) %",
    ]
    if showIdentity {
        lines.insert("Name          \(information.name)", at: 0)
        lines.append("MAC address   \(information.macAddress)")
    }
    return lines.joined(separator: "\n")
}

func describe(_ port: PortDescription) -> String {
    let kind =
        switch port.device.kind {
        case .physical(let hardware, let software): "hardware \(hardware), software \(software)"
        case .virtual(let portA, let portB): "virtual, \(portA) and \(portB)"
        }
    let capabilities = [
        (PortCapabilities.output, "output"), (.input, "input"), (.combinable, "combinable"),
        (.synchronizable, "synchronizable"),
    ].filter { port.capabilities.contains($0.0) }.map(\.1)

    var lines = [
        "Port \(port.device.port)  \(port.device.type)  (\(kind))",
        "  \(capabilities.joined(separator: ", "))",
    ]
    for combination in port.combinations {
        lines.append("  can combine modes \(combination.modes.map { "\($0)" }.joined(separator: ", "))")
    }
    let header = ["Mode", "Name", "Use", "Values", "Raw", "SI", "Unit", "In", "Out"]
    let rows = port.modes.map { mode in
        [
            "\(mode.number)", mode.name,
            [mode.isInput ? "in" : nil, mode.isOutput ? "out" : nil].compactMap { $0 }.joined(separator: "/"),
            "\(mode.format.dataSetCount) x \(mode.format.type)", describe(mode.rawRange), describe(mode.siRange),
            mode.symbol, describe(mode.inputMapping), describe(mode.outputMapping),
        ]
    }
    let widths = header.indices.map { column in ([header] + rows).map { $0[column].count }.max() ?? 0 }
    for row in [header] + rows {
        let cells = zip(row, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }
        var line = "  " + cells.joined(separator: "  ")
        while line.last == " " { line.removeLast() }
        lines.append(line)
    }
    return lines.joined(separator: "\n")
}

private func describe(_ range: ValueRange) -> String {
    String(format: "%g...%g", range.min, range.max)
}

private func describe(_ mapping: ModeMapping) -> String {
    [
        (ModeMapping.absolute, "abs"), (.relative, "rel"), (.discrete, "dis"), (.functionalMapping2, "fm2"),
        (.supportsNull, "null"),
    ].filter { mapping.contains($0.0) }.map(\.1).joined(separator: "+")
}
