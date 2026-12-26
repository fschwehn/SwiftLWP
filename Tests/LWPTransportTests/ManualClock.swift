import Synchronization

/// An injected clock: a sleep ends when the test says so, or when its task is cancelled.
final class ManualClock: Sendable {
    private struct Sleeper {
        var duration: Duration
        var continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var sleepers: [Int: Sleeper] = [:]
        var nextID = 0
    }

    private let state = Mutex(State())

    /// What is being waited for, shortest first.
    var pending: [Duration] { state.withLock { $0.sleepers.values.map(\.duration).sorted() } }

    func sleep(_ duration: Duration) async throws {
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { $0.sleepers[id] = Sleeper(duration: duration, continuation: continuation) }
                // The handler may have run before there was anything to cancel.
                if Task.isCancelled { cancel(id) }
            }
        } onCancel: {
            cancel(id)
        }
    }

    /// Waits until somebody sleeps for this long, and wakes them up.
    func finish(_ duration: Duration) async {
        while !Task.isCancelled {
            let sleeper = state.withLock { state in
                state.sleepers.first { $0.value.duration == duration }.flatMap {
                    state.sleepers.removeValue(forKey: $0.key)
                }
            }
            if let sleeper { return sleeper.continuation.resume() }
            await Task.yield()
        }
    }

    private func cancel(_ id: Int) {
        state.withLock { $0.sleepers.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
    }
}
