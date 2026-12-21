import LWPCodec

/// Works out what became of the commands sent to one port. LWP 4.2, SDK-side state machine
///
/// Feedback describes the state of the port and names no command (SPEC-A6), so this only works if every command that
/// is sent to the port is recorded here, in order, and asks for feedback.
struct PortCommandTracker {
    enum Fate: Hashable, Sendable {
        case completed
        /// Interrupted while running, or removed from the buffer. Also what the hub reports for a stalled motor, as far
        /// as we know. SPEC-A6
        case discarded
    }

    struct Command: Hashable, Sendable {
        var id: Int
        var isImmediate: Bool
    }

    struct Outcome: Hashable, Sendable {
        var id: Int
        var fate: Fate
    }

    /// Oldest first. Those the hub has accepted come before the others.
    private(set) var commands: [Command] = []
    private var acceptedCount = 0

    /// The command in progress and the buffered one.
    var accepted: ArraySlice<Command> { commands.prefix(acceptedCount) }
    var unanswered: ArraySlice<Command> { commands.dropFirst(acceptedCount) }

    mutating func send(_ command: Command) {
        commands.append(command)
    }

    /// For a command that the hub has rejected or ignored.
    mutating func remove(_ id: Int) {
        guard let index = commands.firstIndex(where: { $0.id == id }) else { return }
        commands.remove(at: index)
        if index < acceptedCount { acceptedCount -= 1 }
    }

    /// Whether a later command is going to replace this one anyway.
    func isReplaced(_ id: Int) -> Bool {
        guard let index = commands.firstIndex(where: { $0.id == id }) else { return false }
        return commands[(index + 1)...].contains { $0.isImmediate }
    }

    /// Returns the commands that are over, oldest first. The others are in `accepted` or `unanswered`.
    ///
    /// Statuses missing from the table in the spec are read so that no command counts as completed without the hub
    /// saying so. SPEC-A28
    mutating func receive(_ status: PortOutputCommandFeedback.Status) -> [Outcome] {
        var outcomes: [Outcome] = []
        func end(_ count: Int, _ fate: Fate) {
            let count = max(0, min(count, commands.count))
            outcomes += commands.prefix(count).map { Outcome(id: $0.id, fate: fate) }
            commands.removeFirst(count)
            acceptedCount = max(0, acceptedCount - count)
        }

        if status.contains(.busyFull) {
            acceptedCount = min(2, commands.count)
            return []
        }
        let isBusy = status.contains(.inProgress)
        guard isBusy || status.contains(.idle) else { return [] }
        let isCompleted = status.contains(.completed)

        if status.contains(.discarded) {
            // If a command took over, the last one sent is not the one that was discarded.
            let hasSuccessor = isBusy || isCompleted
            end(acceptedCount > 0 ? acceptedCount : hasSuccessor ? min(1, commands.count - 1) : 1, .discarded)
            // The successor was so short that it is over already.
            if !isBusy, isCompleted { end(1, .completed) }
        } else if isCompleted {
            // Idle: both the running and the buffered command are done. Busy: the buffered one has started.
            end(isBusy ? min(1, commands.count - 1) : max(1, acceptedCount), .completed)
        } else if !isBusy {
            // The hub does not say what became of them, so do not claim success.
            end(acceptedCount, .discarded)
        }
        if isBusy { acceptedCount = max(acceptedCount, min(1, commands.count)) }
        return outcomes
    }
}
