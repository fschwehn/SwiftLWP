import Foundation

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
