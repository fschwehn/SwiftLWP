import ArgumentParser
import BoostKit
import Foundation
import LWPCodec
import LWPTransport

struct Soak: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Use everything at once for a long time and count what goes wrong. MOVES A MOTOR with --motor.",
        discussion: """
            Shows the tilt sensor, the button and a Color & Distance Sensor, reads the voltage, and changes the light. \
            A lost connection is restored, and an unplugged sensor is used again once it is back.
            """)

    @Option(help: "How long, in minutes.")
    var minutes = 30.0

    @Option(help: "Also turn this motor back and forth, for 2 seconds each: a, b, ab or external.")
    var motor: MotorCommand.Selection?

    @Option(help: "In percent, up to 50.")
    var speed = 30

    @Option(help: "Rest between two movements, in seconds.")
    var rest = 5.0

    @OptionGroup var options: ConnectionOptions

    func validate() throws {
        guard minutes > 0, minutes <= 600 else { throw ValidationError("Give up to 600 minutes.") }
        guard (1...50).contains(speed) else { throw ValidationError("The speed must be from 1 to 50.") }
        guard rest >= 0, rest <= 3600 else { throw ValidationError("Rest for up to 3600 seconds.") }
    }

    func run() async throws {
        let report = SoakReport()
        do {
            try await withHub(options, reconnect: ReconnectPolicy()) { try await soak($0, report) }
        } catch {
            print(await report.summary)
            throw error
        }
        print(await report.summary)
    }

    private func soak(_ hub: MoveHub, _ report: SoakReport) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await Task.sleep(for: .seconds(minutes * 60)) }
            group.addTask {
                for await state in await hub.connectionStates() { await report.note(state) }
                try Task.checkCancellation()
                throw CommandFailure("The connection has ended and was not restored.")
            }
            group.addTask {
                while true {
                    try await Task.sleep(for: .seconds(60))
                    print(await report.summary)
                }
            }
            group.addTask {
                try await repeatedly("tilt", report) {
                    for try await _ in try await hub.tiltSensor.angles() { await report.count("tilt") }
                }
            }
            group.addTask {
                try await repeatedly("button", report) {
                    for try await _ in try await hub.buttonStates() { await report.count("button") }
                }
            }
            group.addTask {
                try await repeatedly("color", report) {
                    // Not an error: it may be unplugged on purpose.
                    guard let sensor = await hub.colorDistanceSensors.first else { return }
                    for try await _ in try await sensor.readings() { await report.count("color") }
                }
            }
            group.addTask {
                try await repeatedly("light and voltage", report) {
                    for color in [LegoColor.red, .green, .blue] {
                        try await hub.led.setColor(color)
                        _ = try await hub.voltageSensor.millivolts()
                        await report.count("light and voltage")
                        try await Task.sleep(for: .seconds(1))
                    }
                }
            }
            if let motor {
                group.addTask {
                    try await repeatedly("motor", report) {
                        for speed in [speed, -speed] {
                            try await move(motor, of: hub, speed)
                            await report.count("motor")
                            try await Task.sleep(for: .seconds(rest))
                        }
                    }
                }
            }
            // Time is up, or the connection has ended. Cancelling brakes the motor.
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    /// Never the same command again: a movement that failed is counted, and later another one begins.
    private func repeatedly(
        _ name: String, _ report: SoakReport, _ work: @escaping @Sendable () async throws -> Void
    ) async throws {
        while true {
            do {
                try await work()
            } catch {
                try Task.checkCancellation()
                await report.note(error, in: name)
            }
            try await Task.sleep(for: .seconds(2))
        }
    }

    private func move(_ selection: MotorCommand.Selection, of hub: MoveHub, _ speed: Int) async throws {
        let duration = Duration.seconds(2)
        switch selection {
        case .a: try await hub.motorA.run(for: duration, speed: speed, maxPower: 50)
        case .b: try await hub.motorB.run(for: duration, speed: speed, maxPower: 50)
        case .ab: try await hub.motorsAB.run(for: duration, speedA: speed, speedB: speed, maxPower: 50)
        case .external:
            guard let motor = await hub.externalMotors.first else { throw HubError.motorNotFound }
            try await motor.run(for: duration, speed: speed, maxPower: 50)
        }
    }
}

/// Counts successes and failures, and prints what is worth seeing at once.
actor SoakReport {
    private let start = ContinuousClock.now
    private var successes: [String: Int] = [:]
    private var failures: [String: Int] = [:]
    private var losses = 0
    private let output: @Sendable (String) -> Void

    init(output: @escaping @Sendable (String) -> Void = { print($0) }) { self.output = output }

    func count(_ name: String) { successes[name, default: 0] += 1 }

    func note(_ state: MoveHub.ConnectionState) {
        if state == .reconnecting { losses += 1 }
        output("\(time)  \(state)")
    }

    func note(_ error: any Error, in name: String) {
        // While there is no connection, every attempt fails. Once is enough.
        if error as? HubError == .notConnected { return }
        failures["\(name): \(error)", default: 0] += 1
        output("\(time)  \(name): \(error)")
    }

    var summary: String {
        var lines = ["\(time)  Connection lost \(losses) times."]
        lines += successes.sorted { $0.key < $1.key }.map { "    \($0.key): \($0.value)" }
        lines += failures.sorted { $0.key < $1.key }.map { "    FAILED \($0.value) times, \($0.key)" }
        return lines.joined(separator: "\n")
    }

    private var time: String { String(format: "%7.1f s", start.duration(to: .now) / .seconds(1)) }
}
