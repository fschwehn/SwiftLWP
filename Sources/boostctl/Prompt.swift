import Foundation

/// How a script talks to the person running it. Has to stand out, and to say at a glance what is expected.
struct Prompt: Equatable {
    enum Kind { case pause, question }

    var kind: Kind
    /// In a script, `|` starts a new line. The first line is the headline.
    var text: String
    /// Position among all prompts of the script. Nil when typing by hand.
    var number: Int?
    var count: Int?

    func rendered(colored: Bool) -> String {
        let lines = text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let progress = if let number, let count { "[\(number)/\(count)] " } else { "" }
        let label = kind == .pause ? "READY?" : "QUESTION"
        let color = kind == .pause ? "33" : "36"

        func styled(_ text: String, _ codes: String) -> String {
            colored ? "\u{1B}[\(codes)m\(text)\u{1B}[0m" : text
        }
        var output = ["", styled(String(repeating: "=", count: 72), color)]
        output.append(styled("\(progress)\(label)  \(lines.first ?? "")", "1;\(color)"))
        output += lines.dropFirst().map { "    " + $0 }
        output.append("")
        output.append(
            styled(
                kind == .pause ? ">>> Press Return to start: " : ">>> Type your answer, then press Return: ",
                "1;\(color)"))
        return output.joined(separator: "\n")
    }

    /// Numbers for the prompts among the inputs, by index.
    static func prompts(in inputs: [RawInput]) -> [Int: Prompt] {
        var prompts: [(index: Int, prompt: Prompt)] = []
        for (index, input) in inputs.enumerated() {
            guard let prompt = Prompt(input) else { continue }
            prompts.append((index, prompt))
        }
        var result: [Int: Prompt] = [:]
        for (offset, entry) in prompts.enumerated() {
            var prompt = entry.prompt
            prompt.number = offset + 1
            prompt.count = prompts.count
            result[entry.index] = prompt
        }
        return result
    }
}

extension Prompt {
    init?(_ input: RawInput) {
        switch input {
        case .pause(let text): self.init(kind: .pause, text: text)
        case .ask(let text): self.init(kind: .question, text: text)
        case .send, .wait, .note, .device: return nil
        }
    }
}
