import ArgumentParser
import BoostKit
import Foundation
import LWPCodec

struct SensorStream: AsyncParsableCommand {
    enum Sensor: String, ExpressibleByArgument, CaseIterable {
        case color, reflected, ambient, rgb, angle, direction, orientation, impacts, button, voltage, current
    }

    static let configuration = CommandConfiguration(
        commandName: "sensor-stream",
        abstract: "Show the values of a sensor as they change. Nothing moves.",
        discussion: """
            color (with distance), reflected, ambient and rgb need a Color & Distance Sensor on port C or D. The others \
            are built into the hub. Voltage and current are read twice a second.
            """)

    @Argument(help: "What to show.")
    var sensor: Sensor

    @Option(help: "How long to show values, in seconds.")
    var seconds = 20.0

    @OptionGroup var options: ConnectionOptions

    func validate() throws {
        guard seconds > 0, seconds <= 3600 else { throw ValidationError("Give up to 3600 seconds.") }
    }

    func run() async throws {
        try await withHub(options) { hub in
            let showing = Task { try await show(hub) }
            let watchdog = Task {
                try await Task.sleep(for: .seconds(seconds))
                // Ends the stream.
                showing.cancel()
            }
            defer { watchdog.cancel() }
            do {
                try await showing.value
            } catch is CancellationError {
                return
            }
        }
    }

    private func show(_ hub: MoveHub) async throws {
        switch sensor {
        case .color:
            try await show(colorSensor(of: hub).readings()) {
                "\($0.color.map { "\($0)" } ?? "no colour"), distance \($0.distance)"
            }
        case .reflected: try await show(colorSensor(of: hub).reflectedLight()) { "\($0) %" }
        case .ambient: try await show(colorSensor(of: hub).ambientLight()) { "\($0) %" }
        case .rgb:
            try await show(colorSensor(of: hub).colorComponents()) {
                "red \($0.red), green \($0.green), blue \($0.blue)"
            }
        case .angle: try await show(hub.tiltSensor.angles()) { "x \($0.x), y \($0.y)" }
        case .direction: try await show(hub.tiltSensor.directions()) { "\($0)" }
        case .orientation: try await show(hub.tiltSensor.orientations()) { "\($0)" }
        case .impacts: try await show(hub.tiltSensor.impactCounts()) { "\($0)" }
        case .button: try await show(hub.buttonStates()) { $0 ? "pressed" : "released" }
        case .voltage:
            let sensor = try await hub.voltageSensor
            try await poll { String(format: "%.0f mV", try await sensor.millivolts()) }
        case .current:
            let sensor = try await hub.currentSensor
            try await poll { String(format: "%.0f mA", try await sensor.milliamps()) }
        }
    }

    private func colorSensor(of hub: MoveHub) async throws -> ColorDistanceSensor {
        guard let sensor = await hub.colorDistanceSensors.first else { throw HubError.deviceNotFound(.visionSensor) }
        return sensor
    }

    private func show<Value>(
        _ values: AsyncThrowingStream<Value, any Error>, _ text: (Value) -> String
    ) async throws {
        for try await value in values { print(text(value)) }
    }

    private func poll(_ read: () async throws -> String) async throws {
        while true {
            print(try await read())
            try await Task.sleep(for: .milliseconds(500))
        }
    }
}
