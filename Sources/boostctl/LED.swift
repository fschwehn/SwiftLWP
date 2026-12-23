import ArgumentParser
import BoostKit
import LWPCodec

struct LED: AsyncParsableCommand {
    enum Light: Equatable {
        case color(LegoColor)
        case components(red: UInt8, green: UInt8, blue: UInt8)

        /// A name such as "lightBlue", or red, green and blue as in "255,128,0".
        init?(_ text: String) {
            if let color = LegoColor.known.first(where: { "\($0)".lowercased() == text.lowercased() }) {
                self = .color(color)
                return
            }
            let parts = text.split(separator: ",", omittingEmptySubsequences: false).map { UInt8($0) }
            guard parts.count == 3, let red = parts[0], let green = parts[1], let blue = parts[2] else { return nil }
            self = .components(red: red, green: green, blue: blue)
        }
    }

    static let configuration = CommandConfiguration(
        abstract: "Show colours on the hub's light, one after the other. Nothing moves.",
        discussion: """
            Example: boostctl led red lightBlue 255,128,0 black

            Colours are \(LegoColor.known.map { "\($0)" }.joined(separator: ", ")), or red, green and blue from 0 to \
            255. Black turns the light off.
            """)

    @Argument(help: "Names, or red,green,blue without spaces.")
    var colors: [String]

    @Option(help: "How long to show each colour, in seconds.")
    var seconds = 3.0

    @OptionGroup var options: ConnectionOptions

    func validate() throws {
        if let wrong = colors.first(where: { Light($0) == nil }) {
            throw ValidationError("\"\(wrong)\" is not a colour.")
        }
        guard (0...3600).contains(seconds) else { throw ValidationError("Give 0 to 3600 seconds.") }
    }

    func run() async throws {
        try await withHub(options) { hub in
            let led = try await hub.led
            for text in colors {
                switch Light(text) {
                case .color(let color): try await led.setColor(color)
                case .components(let red, let green, let blue):
                    try await led.setColor(red: red, green: green, blue: blue)
                case nil: continue
                }
                print(text)
                try await Task.sleep(for: .seconds(seconds))
            }
        }
    }
}
