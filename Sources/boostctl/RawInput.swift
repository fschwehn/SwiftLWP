import Foundation
import LWPCodec

/// One line of input for `boostctl raw`.
enum RawInput: Equatable {
    case send(Data)
    case wait(seconds: Double)
    /// Printed and logged, to mark what follows.
    case note(String)
    /// Printed and logged, then waits for the Return key.
    case pause(String)
    /// Printed and logged, then waits for an answer, which is logged too.
    case ask(String)
    /// Finds the device of this type. What the script then sends to `scriptPort` goes to the port where it really is.
    case device(IOType, scriptPort: PortID, name: String)

    struct SyntaxError: Error, Equatable {
        var line: String
    }

    /// Returns nil for an empty line.
    init?(line: String) throws(SyntaxError) {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return nil }
        if line.hasPrefix("#") {
            self = .note(line.dropFirst().trimmingCharacters(in: .whitespaces))
            return
        }

        let words = line.split(separator: " ", maxSplits: 1)
        let argument = words.count > 1 ? words[1].trimmingCharacters(in: .whitespaces) : ""
        switch words[0].lowercased() {
        case "wait":
            guard let seconds = Double(argument), seconds.isFinite, seconds >= 0 else {
                throw SyntaxError(line: line)
            }
            self = .wait(seconds: seconds)
        case "pause":
            self = .pause(argument)
        case "ask":
            guard !argument.isEmpty else { throw SyntaxError(line: line) }
            self = .ask(argument)
        case "device":
            let parts = argument.split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count == 3, let type = UInt16(parts[0], radix: 16), let port = UInt8(parts[1], radix: 16) else {
                throw SyntaxError(line: line)
            }
            self = .device(IOType(rawValue: type), scriptPort: PortID(rawValue: port), name: parts[2])
        default:
            // Anything after a # is a comment.
            guard let data = parseHexBytes(String(line.prefix { $0 != "#" })) else { throw SyntaxError(line: line) }
            self = .send(data)
        }
    }

    /// Checks the whole script before anything is sent.
    static func parse(script: String) throws(SyntaxError) -> [RawInput] {
        var inputs: [RawInput] = []
        for line in script.split(whereSeparator: \.isNewline) {
            if let input = try RawInput(line: String(line)) { inputs.append(input) }
        }
        return inputs
    }
}
