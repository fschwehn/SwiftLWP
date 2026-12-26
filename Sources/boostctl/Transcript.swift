import Foundation
import LWPCodec
import LWPTransport

/// Prints what happens on a connection and optionally records it as JSON Lines, one object per line.
actor Transcript {
    struct Entry: Encodable, Equatable {
        enum Kind: String, Encodable {
            case start, state, sent, received, note
        }

        /// Seconds since the transcript was started.
        var time: Double
        var kind: Kind
        /// The frame as it was on the air, except for what `redact` removes.
        var hex: String?
        /// The decoded message, or a description.
        var text: String?
        /// Why the frame could not be decoded.
        var error: String?
        /// Only if the hub split the frame. SPEC-A16
        var notifications: Int?
        var redacted: Bool?
    }

    private let start: ContinuousClock.Instant
    private let file: FileHandle?
    private let redacts: Bool
    private let showsMessages: Bool
    private let output: @Sendable (String) -> Void
    private let encoder = JSONEncoder()

    /// Creates the log file. Throws if it exists, so that no capture is overwritten.
    /// - Parameter showsMessages: Whether messages are printed. They are always logged.
    init(
        logPath: String?, redacts: Bool, showsMessages: Bool = true, date: Date = .now,
        start: ContinuousClock.Instant = .now,
        output: @escaping @Sendable (String) -> Void = { print($0) }
    ) throws {
        self.start = start
        self.redacts = redacts
        self.showsMessages = showsMessages
        self.output = output
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if let logPath {
            let url = URL(filePath: logPath)
            try Data().write(to: url, options: .withoutOverwriting)
            file = try FileHandle(forWritingTo: url)
            let header = Entry(time: 0, kind: .start, text: "boostctl transcript, \(date.ISO8601Format())")
            try file?.write(contentsOf: encoder.encode(header) + Data("\n".utf8))
        } else {
            file = nil
        }
    }

    func note(_ text: String, at time: ContinuousClock.Instant = .now, isShown: Bool = true) throws {
        try add(Entry(time: seconds(at: time), kind: .note, text: text), isShown: isShown)
    }

    func record(_ event: LinkEvent) throws {
        let time = seconds(at: event.time)
        switch event.kind {
        case .stateChanged(let state):
            try add(Entry(time: time, kind: .state, text: stateText(state)))
        case .sent(let data):
            try add(frameEntry(data, time: time, kind: .sent, notifications: 1), isShown: showsMessages)
        case .received(let data, _, let notifications):
            try add(
                frameEntry(data, time: time, kind: .received, notifications: notifications), isShown: showsMessages)
        }
    }

    private func frameEntry(_ data: Data, time: Double, kind: Entry.Kind, notifications: Int) -> Entry {
        let shown = redacts ? redact(data) : data
        var entry = Entry(
            time: time, kind: kind, hex: hexString(shown), notifications: notifications == 1 ? nil : notifications,
            redacted: shown == data ? nil : true)
        // Decoded again from what is shown, so that the text cannot reveal what was redacted.
        do {
            entry.text = describe(try Message(decoding: shown))
        } catch {
            entry.error = "\(error)"
        }
        return entry
    }

    private func add(_ entry: Entry, isShown: Bool = true) throws {
        if isShown { output(Self.line(for: entry)) }
        if let file { try file.write(contentsOf: encoder.encode(entry) + Data("\n".utf8)) }
    }

    private func seconds(at time: ContinuousClock.Instant) -> Double {
        // Milliseconds are enough: a connection interval is longer than that.
        (start.duration(to: time) / .milliseconds(1)).rounded() / 1000
    }

    private func stateText(_ state: ConnectionState) -> String {
        switch state {
        case .scanning: "scanning"
        // Without name and identifier, which identify the hub.
        case .connecting(let hub): "connecting, \(hub.rssi) dBm"
        case .connected(let maxWriteLength): "connected, writes up to \(maxWriteLength) bytes"
        case .reconnecting(let attempt, let reason):
            "link down (\(reason ?? "no reason given")), attempt \(attempt) to reconnect follows"
        case .disconnected(let error): "disconnected: \(error)"
        }
    }

    static func line(for entry: Entry) -> String {
        let symbol =
            switch entry.kind {
            case .start, .state: "--"
            case .sent: "->"
            case .received: "<-"
            case .note: "##"
            }
        var parts = [String(format: "%8.3f", entry.time), symbol]
        if let hex = entry.hex { parts.append(hex) }
        if let text = entry.text { parts.append(entry.hex == nil ? text : "  " + text) }
        if let error = entry.error { parts.append("  !! \(error)") }
        if let notifications = entry.notifications { parts.append("  (in \(notifications) notifications)") }
        return parts.joined(separator: " ")
    }
}

func hexString(_ data: Data) -> String {
    data.map { String(format: "%02X", $0) }.joined(separator: " ")
}

/// The message as Swift prints it, without the module name in front of every type, and unknown payloads in full.
func describe(_ message: Message) -> String {
    if case .unknown(let type, let payload) = message { return "\(type): \(hexString(payload))" }
    return "\(message)".replacing("LWPCodec.", with: "")
}
