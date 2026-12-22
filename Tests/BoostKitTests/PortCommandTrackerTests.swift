import LWPCodec
import Testing

@testable import BoostKit

@Suite struct PortCommandTrackerTests {
    typealias Status = PortOutputCommandFeedback.Status
    typealias Outcome = PortCommandTracker.Outcome

    enum State: Sendable { case idle, busyEmpty, busyFull }

    struct Row: Sendable, CustomTestStringConvertible {
        var state: State
        /// Sent, but not answered when the feedback arrives. Nil if the feedback has another reason.
        var isImmediate: Bool?
        var status: Status
        var outcomes: [Outcome]
        var acceptedAfterwards: [Int]

        init(_ state: State, _ isImmediate: Bool?, _ status: Status, _ outcomes: [Outcome], _ accepted: [Int]) {
            self.state = state
            self.isImmediate = isImmediate
            self.status = status
            self.outcomes = outcomes
            acceptedAfterwards = accepted
        }

        var testDescription: String { "\(state), \(status)" }
    }

    /// Command 0 is in progress in `busyEmpty`; in `busyFull` command 1 is in the buffer. Command 9 is new.
    private static func tracker(in state: State) -> PortCommandTracker {
        var tracker = PortCommandTracker()
        if state == .idle { return tracker }
        tracker.send(.init(id: 0, isImmediate: true))
        #expect(tracker.receive(.inProgress) == [])
        if state == .busyFull {
            tracker.send(.init(id: 1, isImmediate: false))
            #expect(tracker.receive(.busyFull) == [])
        }
        return tracker
    }

    private static func done(_ id: Int) -> Outcome { Outcome(id: id, fate: .completed) }
    private static func lost(_ id: Int) -> Outcome { Outcome(id: id, fate: .discarded) }

    /// All rows of the tables in LWP 4.1 and 4.2. SPEC-B2
    @Test(arguments: [
        Row(.idle, true, .inProgress, [], [9]),
        Row(.idle, true, [.idle, .completed], [done(9)], []),
        Row(.idle, false, .inProgress, [], [9]),
        Row(.busyEmpty, true, [.inProgress, .discarded], [lost(0)], [9]),
        Row(.busyEmpty, true, [.idle, .discarded, .completed], [lost(0), done(9)], []),
        Row(.busyEmpty, false, .busyFull, [], [0, 9]),
        Row(.busyEmpty, nil, [.idle, .completed], [done(0)], []),
        Row(.busyEmpty, nil, [.idle, .discarded], [lost(0)], []),
        Row(.busyFull, true, [.inProgress, .discarded], [lost(0), lost(1)], [9]),
        Row(.busyFull, true, [.idle, .discarded, .completed], [lost(0), lost(1), done(9)], []),
        Row(.busyFull, nil, [.inProgress, .completed], [done(0)], [1]),
        Row(.busyFull, nil, [.idle, .completed], [done(0), done(1)], []),
        Row(.busyFull, nil, [.idle, .discarded], [lost(0), lost(1)], []),
    ])
    func followsTheSpec(row: Row) {
        var tracker = Self.tracker(in: row.state)
        if let isImmediate = row.isImmediate { tracker.send(.init(id: 9, isImmediate: isImmediate)) }
        #expect(tracker.receive(row.status) == row.outcomes)
        #expect(tracker.accepted.map(\.id) == row.acceptedAfterwards)
        #expect(tracker.unanswered.isEmpty)
    }

    /// The running command ends while the next one is on its way.
    @Test(arguments: [true, false])
    func doesNotMistakeTheOldCommandForTheNewOne(isImmediate: Bool) {
        var tracker = Self.tracker(in: .busyEmpty)
        tracker.send(.init(id: 9, isImmediate: isImmediate))
        #expect(tracker.receive([.idle, .completed]) == [Self.done(0)])
        #expect(tracker.unanswered.map(\.id) == [9])
        #expect(tracker.receive(.inProgress) == [])
        #expect(tracker.accepted.map(\.id) == [9])
        #expect(tracker.receive([.idle, .completed]) == [Self.done(9)])
    }

    /// SPEC-A28
    @Test func neverClaimsSuccessForUndocumentedStatuses() {
        var tracker = Self.tracker(in: .busyFull)
        #expect(tracker.receive([]) == [])
        #expect(tracker.receive(.inProgress) == [])
        #expect(tracker.accepted.count == 2)
        #expect(tracker.receive(.idle) == [Self.lost(0), Self.lost(1)])
    }

    /// Any status in any state, including those with nothing to report on.
    @Test(arguments: UInt8.min...UInt8.max)
    func survivesEveryStatus(rawValue: UInt8) {
        for state in [State.idle, .busyEmpty, .busyFull] {
            for unanswered in 0...3 {
                var tracker = Self.tracker(in: state)
                for id in 0..<unanswered { tracker.send(.init(id: 10 + id, isImmediate: true)) }
                let before = tracker.commands.map(\.id)
                let outcomes = tracker.receive(Status(rawValue: rawValue))
                #expect(outcomes.map(\.id) + tracker.commands.map(\.id) == before)
                #expect(tracker.accepted.count + tracker.unanswered.count == tracker.commands.count)
            }
        }
    }

    @Test func removesCommands() {
        var tracker = Self.tracker(in: .busyFull)
        tracker.send(.init(id: 9, isImmediate: true))
        #expect(tracker.isReplaced(0))
        #expect(!tracker.isReplaced(9))
        tracker.remove(1)
        tracker.remove(77)
        #expect(tracker.accepted.map(\.id) == [0])
        tracker.remove(9)
        #expect(!tracker.isReplaced(0))
        #expect(tracker.unanswered.isEmpty)
    }
}
