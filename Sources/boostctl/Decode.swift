import ArgumentParser
import Foundation
import LWPCodec

struct Decode: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Decode one message given as hex. Works offline.",
        discussion: "Example: boostctl decode 0F-00-04-32-01-17-00-00-00-00-10-00-00-00-10"
    )

    @Argument(help: "The complete message including its length byte.")
    var hex: [String]

    func run() throws {
        guard let data = parseHexBytes(hex.joined(separator: " ")) else {
            throw ValidationError("Not a sequence of hex bytes.")
        }
        do {
            print(describe(try Message(decoding: data)))
        } catch {
            throw ValidationError("Not a valid message: \(error)")
        }
    }
}
