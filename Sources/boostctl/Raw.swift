import ArgumentParser
import Foundation
import LWPTransport

struct Raw: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Send messages given as hex and show everything the hub sends.",
        discussion: """
            Messages are complete, including length and hub ID, e.g. "05 00 01 03 05" to ask for the firmware \
            version. Without messages or a script, lines are read from the keyboard until Ctrl-D.

            Besides hex, scripts and the keyboard accept:
              # text      a note for the log
              wait 2.5    wait for this many seconds
              pause text  show the text and wait for Return
              ask text    show the text, wait for an answer and log it
              device 25 02 name   find the device of this type (hex), and send to its port whatever the script \
            sends to port 02. Stops if it is not plugged in.
            In pause and ask, | starts a new line.

            A script shows only its notes and prompts. The messages go to the log, and to the screen with \
            --show-messages.
            """)

    @Argument(help: "Messages to send, each in quotes.")
    var messages: [String] = []

    @Option(help: "Read the input from this file.", completion: .file())
    var script: String?

    @Flag(help: "With a script, also print every message.")
    var showMessages = false

    @OptionGroup var options: ConnectionOptions

    @Option(help: "Pause after each message, in seconds.")
    var gap: Double = 0.15

    @Option(help: "How long to keep listening after the last message, in seconds.")
    var listen: Double = 2

    @Flag(inversion: .prefixedNo, help: "Ask for the hub's name right after connecting.")
    var greeting = true

    func validate() throws {
        guard gap >= 0, listen >= 0 else { throw ValidationError("Durations must not be negative.") }
        guard messages.isEmpty || script == nil else {
            throw ValidationError("Give either messages or a script, not both.")
        }
    }

    func run() async throws {
        // Before connecting, so that a typing error costs no time with the hub.
        let inputs = try scriptedInputs()
        let transcript = try Transcript(
            logPath: options.log, redacts: !options.showIdentity, showsMessages: script == nil || showMessages)
        let connection = HubConnection()

        let events = connection.events()
        let session = Task { try await runSession(inputs, on: connection, transcript) }

        // The events end with the connection, so this returns once everything is on file.
        do {
            for await event in events { try await transcript.record(event) }
        } catch {
            // Nothing more would be shown or logged, so nothing more may be sent, least of all motor commands.
            printToStandardError("Cannot record the transcript (\(error)). Disconnecting.")
            session.cancel()
            await connection.disconnect()
            // The session is not awaited: it may be blocked reading the keyboard until Return is pressed.
            throw error
        }
        try await session.value
        if script != nil {
            print("\nFinished. " + (options.log.map { "The log is in \($0)." } ?? "Nothing was logged."))
        }
    }

    private func runSession(
        _ inputs: [RawInput]?, on connection: HubConnection, _ transcript: Transcript
    ) async throws {
        let devices = DeviceFinder()
        let messages = connection.messages()
        let listener = Task { for await message in messages { await devices.handle(message) } }
        defer { listener.cancel() }

        print("Press the green button on the hub.")
        do {
            if greeting {
                try await connection.connect(to: options.hubID, timeout: options.connectionTimeout)
            } else {
                try await connection.connect(to: options.hubID, timeout: options.connectionTimeout, greeting: nil)
            }

            if let inputs {
                let prompts = Prompt.prompts(in: inputs)
                for (index, input) in inputs.enumerated() {
                    try await perform(input, prompt: prompts[index], on: connection, devices, transcript)
                }
            } else {
                try await readKeyboard(connection, devices, transcript)
            }
            try await Task.sleep(for: .seconds(listen))
        } catch {
            // Whatever went wrong, the hub must not be left connected, possibly with a motor still running.
            await connection.disconnect()
            if let error = error as? HubConnectionError { throw CommandFailure(error) }
            throw error
        }
        await connection.disconnect()
    }

    private func scriptedInputs() throws -> [RawInput]? {
        let text: String
        if let script {
            text = try String(contentsOfFile: script, encoding: .utf8)
        } else if !messages.isEmpty {
            text = messages.joined(separator: "\n")
        } else {
            return nil
        }
        do {
            return try RawInput.parse(script: text)
        } catch {
            throw ValidationError("Cannot read this line: \(error.line)")
        }
    }

    private func readKeyboard(
        _ connection: HubConnection, _ devices: DeviceFinder, _ transcript: Transcript
    ) async throws {
        while let line = await readLineInBackground() {
            try Task.checkCancellation()
            do {
                if let input = try RawInput(line: line) {
                    try await perform(input, prompt: Prompt(input), on: connection, devices, transcript)
                }
            } catch let error as RawInput.SyntaxError {
                print("Cannot read this line: \(error.line)")
            }
        }
    }

    private func perform(
        _ input: RawInput, prompt: Prompt?, on connection: HubConnection, _ devices: DeviceFinder,
        _ transcript: Transcript
    ) async throws {
        switch input {
        case .send(let data):
            try await connection.send(await devices.redirect(data))
            try await Task.sleep(for: .seconds(gap))
        case .wait(let seconds):
            try await Task.sleep(for: .seconds(seconds))
        case .device(let type, let scriptPort, let name):
            // The hub announces its ports within 0.1 s of connecting. SPEC-A10
            for _ in 0..<20 where await devices.find(type, as: scriptPort) == nil {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard let port = await devices.find(type, as: scriptPort) else {
                throw CommandFailure("\(name) not found. Plug it in and start again.")
            }
            try await transcript.note("\(name) found on port \(port)")
        case .note(let text):
            try await transcript.note(text)
        case .pause(let text), .ask(let text):
            try await transcript.note(text, isShown: false)
            // Without input there is nobody to confirm, for example that the wheels are off the ground.
            guard let answer = await show(prompt ?? Prompt(kind: .pause, text: text)) else {
                throw CommandFailure("Input ended at a prompt.")
            }
            try Task.checkCancellation()
            if case .ask = input {
                try await transcript.note("answer: \(answer.isEmpty ? "(none)" : answer)", isShown: false)
            } else {
                try await transcript.note("continued", isShown: false)
            }
        }
    }

    private func show(_ prompt: Prompt) async -> String? {
        // A Return pressed too early must not confirm a prompt that nobody has read yet.
        if isatty(STDIN_FILENO) == 1 { tcflush(STDIN_FILENO, TCIFLUSH) }
        let isColored = isatty(STDOUT_FILENO) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
        print(prompt.rendered(colored: isColored), terminator: "")
        fflush(stdout)
        return await readLineInBackground()
    }
}

private func printToStandardError(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

/// `readLine` blocks, so it gets a thread outside the cooperative pool.
private func readLineInBackground() async -> String? {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(returning: readLine()) }
    }
}
