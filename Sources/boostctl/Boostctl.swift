import ArgumentParser

@main
struct Boostctl: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "boostctl",
        abstract: "Talk to a LEGO BOOST Move Hub, for testing SwiftLWP against real hardware.",
        subcommands: [
            Scan.self, Info.self, MotorCommand.self, LED.self, SensorStream.self, Soak.self, Raw.self, Decode.self,
        ]
    )
}
