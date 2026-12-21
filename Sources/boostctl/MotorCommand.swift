import ArgumentParser
import BoostKit
import Foundation
import LWPCodec

struct MotorCommand: AsyncParsableCommand {
    enum Selection: String, ExpressibleByArgument, CaseIterable {
        case a, b, ab, external

        init?(argument: String) { self.init(rawValue: argument.lowercased()) }
    }

    enum End: String, ExpressibleByArgument, CaseIterable {
        case float, hold, brake

        var state: MotorEndState {
            switch self {
            case .float: .float
            case .hold: .hold
            case .brake: .brake
            }
        }
    }

    enum Movement: Equatable {
        case degrees(Int)
        case duration(Duration)
        case position(Int)
    }

    static let configuration = CommandConfiguration(
        commandName: "motor",
        abstract: "Turn a motor by an angle, for a time, or to a position. THE MODEL MOVES.",
        discussion: """
            Example: boostctl motor a --degrees 360 --speed -30

            Always has a target, because nobody could stop the motor after this command has ended. Positions count \
            from where the motor was when the hub was switched on.
            """)

    @Argument(help: "a, b, ab (both together) or external (the first one on port C or D).")
    var motor: Selection

    @Option(help: "Turn by this many degrees.")
    var degrees: Int?

    @Option(help: "Turn for this many seconds.")
    var seconds: Double?

    @Option(name: .customLong("to"), parsing: .unconditional, help: "Turn to this position in degrees.")
    var position: Int?

    @Option(parsing: .unconditional, help: "In percent. Negative values turn backwards, except with --to.")
    var speed = 30

    @Option(help: "In percent.")
    var maxPower = 50

    @Option(help: "What the motor does at the end.")
    var end = End.brake

    @Option(help: "Brake if the motor has not arrived after this many seconds.")
    var giveUp = 35.0

    @OptionGroup var options: ConnectionOptions

    func validate() throws {
        guard movement != nil else { throw ValidationError("Give one of --degrees, --seconds and --to.") }
        if let seconds, !(0...32.767).contains(seconds) {
            throw ValidationError("The hub can count up to 32.767 seconds.")
        }
        guard giveUp > 0 else { throw ValidationError("--give-up must be positive.") }
    }

    var movement: Movement? {
        switch (degrees, seconds, position) {
        case (let degrees?, nil, nil): .degrees(degrees)
        case (nil, let seconds?, nil): .duration(.seconds(seconds.isFinite ? seconds : 0))
        case (nil, nil, let position?): .position(position)
        default: nil
        }
    }

    func run() async throws {
        guard let movement else { return }
        try await withHub(options) { hub in
            let start = ContinuousClock.now
            let running = Task { try await move(hub, movement) }
            let watchdog = Task {
                try await Task.sleep(for: .seconds(giveUp))
                // This brakes the motor.
                running.cancel()
            }
            defer { watchdog.cancel() }
            do {
                try await running.value
            } catch is CancellationError {
                throw CommandFailure("The motor has not arrived in time.")
            }
            print(String(format: "Done after %.2f s.", start.duration(to: .now) / .seconds(1)))
        }
    }

    private func move(_ hub: MoveHub, _ movement: Movement) async throws {
        switch motor {
        case .a: try await run(hub.motorA, movement)
        case .b: try await run(hub.motorB, movement)
        case .ab: try await run(hub.motorsAB, movement)
        case .external:
            guard let motor = await hub.externalMotors.first else { throw HubError.motorNotFound }
            try await run(motor, movement)
        }
    }

    private func run(_ motor: Motor, _ movement: Movement) async throws {
        switch movement {
        case .degrees(let degrees):
            try await motor.run(degrees: degrees, speed: speed, maxPower: maxPower, endState: end.state)
        case .duration(let duration):
            try await motor.run(for: duration, speed: speed, maxPower: maxPower, endState: end.state)
        case .position(let position):
            try await motor.go(to: position, speed: speed, maxPower: maxPower, endState: end.state)
        }
    }

    private func run(_ motors: MotorPair, _ movement: Movement) async throws {
        switch movement {
        case .degrees(let degrees):
            try await motors.run(
                degrees: degrees, speedA: speed, speedB: speed, maxPower: maxPower, endState: end.state)
        case .duration(let duration):
            try await motors.run(
                for: duration, speedA: speed, speedB: speed, maxPower: maxPower, endState: end.state)
        case .position(let position):
            try await motors.go(
                toA: position, b: position, speed: speed, maxPower: maxPower, endState: end.state)
        }
    }
}
