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
            """)

    @Argument(help: "Messages to send, each in quotes.")
    var messages: [String] = []

    @Option(help: "Read the input from this file.", completion: .file())
    var script: String?

    @Option(help: "Record everything in this new file, as JSON Lines.", completion: .file())
    var log: String?

    @Option(help: "Connect to the hub with this identifier (see scan) instead of the first Move Hub.")
    var id: String?

    @Option(help: "How long to look for the hub, in seconds.")
    var timeout: Double = 30

    @Option(help: "Pause after each message, in seconds.")
    var gap: Double = 0.15

    @Option(help: "How long to keep listening after the last message, in seconds.")
    var listen: Double = 2

    @Flag(inversion: .prefixedNo, help: "Ask for the hub's name right after connecting.")
    var greeting = true

    @Flag(help: "Keep the hub's MAC address and name in output and log.")
    var showIdentity = false

    func validate() throws {
        guard timeout > 0, gap >= 0, listen >= 0 else { throw ValidationError("Durations must not be negative.") }
        guard messages.isEmpty || script == nil else {
            throw ValidationError("Give either messages or a script, not both.")
        }
        if let id, UUID(uuidString: id) == nil { throw ValidationError("The identifier is not a UUID.") }
    }

    func run() async throws {
        // Before connecting, so that a typing error costs no time with the hub.
        let inputs = try scriptedInputs()
        let transcript = try Transcript(logPath: log, redacts: !showIdentity)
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
    }

    private func runSession(
        _ inputs: [RawInput]?, on connection: HubConnection, _ transcript: Transcript
    ) async throws {
        print("Press the green button on the hub.")
        do {
            if greeting {
                try await connection.connect(to: id.flatMap(UUID.init), timeout: .seconds(timeout))
            } else {
                try await connection.connect(to: id.flatMap(UUID.init), timeout: .seconds(timeout), greeting: nil)
            }

            if let inputs {
                for input in inputs { try await perform(input, on: connection, transcript) }
            } else {
                try await readKeyboard(connection, transcript)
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

    private func readKeyboard(_ connection: HubConnection, _ transcript: Transcript) async throws {
        while let line = await readLineInBackground() {
            try Task.checkCancellation()
            do {
                if let input = try RawInput(line: line) { try await perform(input, on: connection, transcript) }
            } catch let error as RawInput.SyntaxError {
                print("Cannot read this line: \(error.line)")
            }
        }
    }

    private func perform(_ input: RawInput, on connection: HubConnection, _ transcript: Transcript) async throws {
        switch input {
        case .send(let data):
            try await connection.send(data)
            try await Task.sleep(for: .seconds(gap))
        case .wait(let seconds):
            try await Task.sleep(for: .seconds(seconds))
        case .note(let text):
            try await transcript.note(text)
        case .pause(let text):
            try await transcript.note("\(text)  [press Return]")
            // Without input there is nobody to confirm, for example that the wheels are off the ground.
            guard await readLineInBackground() != nil else { throw CommandFailure("Input ended at a pause.") }
            try Task.checkCancellation()
            try await transcript.note("continued")
        }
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
