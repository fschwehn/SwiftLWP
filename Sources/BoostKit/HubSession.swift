import Foundation
import LWPCodec
import LWPTransport

/// Matches replies to requests and keeps track of what is attached.
///
/// Errors name only the type of the message that caused them (SPEC-A12), so only one request is sent at a time.
/// Requests that timed out are remembered until the hub answers them, or answers a later request of the same type.
///
/// If the link is lost, everything in flight fails and is never repeated. Only what `restore` does happens by itself.
actor HubSession {
    private enum Phase {
        case idle
        case connecting
        case open
        case lost
        /// The link is back, but not yet set up as before.
        case restoring
        case closed
    }

    private struct Request {
        var id: Int
        var message: Message
        var isReply: @Sendable (Message) -> Bool
        /// Nil once the caller has been cancelled.
        var continuation: CheckedContinuation<Message, any Error>?
    }

    /// How far a motor command has to get before its caller continues.
    enum Milestone: Sendable {
        /// The hub is executing it, or has it in its buffer.
        case accepted
        case completed
    }

    private struct Output {
        var port: PortID
        var milestone: Milestone
        /// Whether the motor has to be stopped if nobody waits for this command any more. Decision D2 in `plan.md`
        var needsBrake: Bool
        /// Sent by the session itself, for a command that nobody waits for any more.
        var isBrake = false
        /// Nil once the caller has been answered. The hub's feedback is still needed to follow the port.
        var continuation: CheckedContinuation<Void, any Error>?
        var isAbandoned = false
        /// Runs until the hub accepts the command.
        var timer: Task<Void, Never>?
    }

    /// Devices with equal keys have the same modes.
    private struct DeviceKey: Hashable {
        var type: IOType
        var kind: AttachedDevice.Kind

        init(_ device: AttachedDevice) {
            type = device.type
            kind = device.kind
        }
    }

    private struct Subscription {
        var port: PortID
        /// Another device on this port would have other modes.
        var device: DeviceKey
        var mode: UInt8
        /// Ends the stream if the value cannot be read.
        var deliver: @Sendable (Data) -> Void
        var fail: @Sendable (any Error) -> Void
    }

    /// Something that can be set up in only one way at a time.
    private enum Resource: Hashable {
        case port(PortID)
        case button
    }

    private let link: any HubLink
    private let requestTimeout: Duration
    private let sleep: @Sendable (Duration) async throws -> Void

    private var phase = Phase.idle {
        didSet { if connectionState != Self.connectionState(in: oldValue) { reportConnectionState() } }
    }
    private var stateContinuations: [Int: AsyncStream<MoveHub.ConnectionState>.Continuation] = [:]
    /// Counts the links that have ended, so that work for an old one does not touch the next.
    private var epoch = 0
    /// What was attached where a command was cut off by the loss of the link.
    private var motorsToBrake: [PortID: IOType] = [:]
    private var current: Request?
    /// Timed out, oldest first. Without continuations.
    private var late: [Request] = []
    private var timer: Task<Void, Never>?
    private var waiting: [Request] = []
    private var nextID = 0

    /// Motor commands that the hub is not done with, by ID. The IDs are in the order of sending.
    private var outputs: [Int: Output] = [:]
    private var trackers: [PortID: PortCommandTracker] = [:]
    private let (outbox, outboxContinuation) = AsyncStream.makeStream(of: (id: Int, message: Message).self)

    private(set) var devices: [PortID: AttachedDevice] = [:]
    /// As last confirmed by the hub.
    private(set) var inputFormats: [PortID: PortInputFormat] = [:]
    private var knownModes: [DeviceKey: [UInt8: ModeDescription]] = [:]
    private var knownModeNames: [DeviceKey: [UInt8: String]] = [:]

    private var subscriptions: [Int: Subscription] = [:]
    private var buttonSubscriptions: [Int: AsyncThrowingStream<Bool, any Error>.Continuation] = [:]
    /// Nil as long as the hub does not report changes.
    private var isButtonPressed: Bool?
    /// Ends when the most recent user of the resource is done with it.
    private var lastUses: [Resource: Task<Void, Never>] = [:]

    /// The hub answers within about 0.1 s.
    init(
        link: any HubLink, requestTimeout: Duration = .seconds(2),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.link = link
        self.requestTimeout = requestTimeout
        self.sleep = sleep
    }

    // MARK: Connection

    /// Returns the hub's name once all ports have been announced.
    func connect(to id: UUID?, timeout: Duration) async throws -> String {
        // A second listener would handle every message twice.
        guard case .idle = phase else { throw HubConnectionError.alreadyUsed }
        let events = link.events()
        phase = .connecting
        Task { [weak self] in
            for await event in events { await self?.handle(event) }
            await self?.linkDidClose(HubError.notConnected)
        }
        // One task sends all of them, so that they reach the hub in the order in which the trackers know them.
        Task { [weak self, outbox] in
            for await output in outbox { await self?.transmit(output.message, id: output.id) }
        }
        do {
            try await link.open(hub: id, timeout: timeout)
        } catch {
            linkDidClose(HubError.notConnected)
            throw error
        }
        do {
            let name = try await greet()
            // Unless the link has been lost again already.
            if case .connecting = phase { phase = .open }
            return name
        } catch {
            await link.disconnect()
            throw error
        }
    }

    /// Returns the hub's name once all ports have been announced.
    ///
    /// The hub switches off if it receives nothing (SPEC-A11), and it answers this only after announcing its ports
    /// (SPEC-A10).
    private func greet() async throws -> String {
        guard case .advertisingName(let name) = try await property(.advertisingName) else { return "" }
        return name
    }

    /// Waits for the brakes of cancelled commands first. Without a connection nobody could stop those motors.
    func disconnect() async {
        for id in outputs.keys.sorted() {
            guard let output = outputs[id], output.milestone == .accepted, output.continuation == nil,
                isUnanswered(id, on: output.port)
            else { continue }
            // Ends when the hub answers, or when its time is up.
            try? await withCheckedThrowingContinuation { outputs[id]?.continuation = $0 }
        }
        await link.disconnect()
        linkDidClose(HubError.notConnected)
    }

    private func handle(_ event: LinkEvent) {
        switch event.kind {
        case .received(_, .success(let message), _): handle(message)
        case .stateChanged(.reconnecting): linkWasLost()
        case .stateChanged(.connected):
            guard case .lost = phase else { break }
            phase = .restoring
            Task { await restore() }
        case .stateChanged(.disconnected(let error)):
            linkDidClose(error == .closed ? HubError.notConnected : .connectionLost)
        case .stateChanged(.scanning), .stateChanged(.connecting), .received(_, .failure, _), .sent: break
        }
    }

    /// Reported again for every failed attempt to reconnect.
    private func linkWasLost() {
        switch phase {
        case .connecting, .open, .restoring: break
        case .idle, .lost, .closed: return
        }
        for output in outputs.values where output.needsBrake || output.isBrake {
            motorsToBrake[output.port] = devices[output.port]?.type
        }
        failEverythingInFlight(HubError.connectionLost)
        phase = .lost
    }

    private func linkDidClose(_ error: HubError) {
        switch phase {
        case .idle, .closed: return
        case .connecting, .open, .lost, .restoring: break
        }
        failEverythingInFlight(error)
        outboxContinuation.finish()
        for subscription in subscriptions.values { subscription.fail(error) }
        subscriptions = [:]
        for continuation in buttonSubscriptions.values { continuation.finish(throwing: error) }
        buttonSubscriptions = [:]
        phase = .closed
    }

    private func failEverythingInFlight(_ error: HubError) {
        epoch += 1
        timer?.cancel()
        let requests = (current.map { [$0] } ?? []) + waiting
        current = nil
        waiting = []
        late = []
        for request in requests { request.continuation?.resume(throwing: error) }
        for id in outputs.keys.sorted() { finishOutput(id, with: .failure(error)) }
        trackers = [:]
        devices = [:]
        inputFormats = [:]
    }

    /// Sets the hub up as it was before the link was lost. What it remembers by itself is not known. SPEC-C9
    private func restore() async {
        let epoch = epoch
        do {
            _ = try await greet()
        } catch {
            guard epoch == self.epoch, !Self.isAboutTheLink(error) else { return }
            // Connected, but the hub does not talk to us.
            linkDidClose(HubError.connectionLost)
            await link.disconnect()
            return
        }
        guard epoch == self.epoch else { return }
        // Nobody waits for these motors any more, as if their commands had been cancelled. Decision D5 in
        // `plan.md`, SPEC-A34
        // Before anything else, so that a new command to the same motor is not affected.
        for (port, type) in motorsToBrake where devices[port]?.type == type { brake(port) }
        motorsToBrake = [:]

        for port in Set(subscriptions.values.map(\.port)) { await restoreSubscriptions(on: port, epoch) }
        await restoreButton(epoch)
        guard epoch == self.epoch else { return }
        phase = .open
    }

    private func restoreSubscriptions(on port: PortID, _ epoch: Int) async {
        try? await exclusively(.port(port)) { session in
            guard epoch == session.epoch else { return }
            let device = session.devices[port].map(DeviceKey.init)
            session.endSubscriptions(on: port, with: HubError.nothingAttached(port)) { $0.device != device }
            // All of them have the same mode.
            guard let mode = session.subscriptions.values.first(where: { $0.port == port })?.mode else { return }
            do {
                try await session.setInputFormat(
                    PortInputFormat(port: port, mode: mode, deltaInterval: 1, notificationsEnabled: true))
            } catch {
                guard epoch == session.epoch, !Self.isAboutTheLink(error) else { return }
                session.endSubscriptions(on: port, with: error) { _ in true }
            }
        }
    }

    private func restoreButton(_ epoch: Int) async {
        try? await exclusively(.button) { session in
            guard epoch == session.epoch, !session.buttonSubscriptions.isEmpty else { return }
            do {
                try await session.enableButtonUpdates()
            } catch {
                guard epoch == session.epoch, !Self.isAboutTheLink(error) else { return }
                for continuation in session.buttonSubscriptions.values { continuation.finish(throwing: error) }
                session.buttonSubscriptions = [:]
            }
        }
    }

    /// Such an error may arrive before the event that says so.
    private static func isAboutTheLink(_ error: any Error) -> Bool {
        error as? HubError == .connectionLost || error as? HubError == .notConnected
    }

    /// The link may be gone before this actor has heard of it.
    private static func translated(_ error: any Error) -> any Error {
        switch error as? HubConnectionError {
        case .connectionLost, .closedByHub, .bluetoothUnavailable: HubError.connectionLost
        case .notConnected, .closed: HubError.notConnected
        default: error
        }
    }

    // MARK: Connection state

    private static func connectionState(in phase: Phase) -> MoveHub.ConnectionState {
        switch phase {
        case .idle, .closed: .disconnected
        case .connecting: .connecting
        case .open: .connected
        case .lost, .restoring: .reconnecting
        }
    }

    var connectionState: MoveHub.ConnectionState { Self.connectionState(in: phase) }

    /// From the current one on.
    func connectionStates() -> AsyncStream<MoveHub.ConnectionState> {
        let (stream, continuation) = AsyncStream.makeStream(of: MoveHub.ConnectionState.self)
        continuation.yield(connectionState)
        if case .closed = phase {
            continuation.finish()
            return stream
        }
        let id = nextID
        nextID += 1
        stateContinuations[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.forgetStateContinuation(id) } }
        return stream
    }

    private func forgetStateContinuation(_ id: Int) { stateContinuations[id] = nil }

    private func reportConnectionState() {
        for continuation in stateContinuations.values { continuation.yield(connectionState) }
        guard case .closed = phase else { return }
        for continuation in stateContinuations.values { continuation.finish() }
        stateContinuations = [:]
    }

    /// For everything that callers ask for. While the link is being restored, the hub may not have announced its ports.
    private func requireOpen() throws {
        guard case .open = phase else { throw HubError.notConnected }
    }

    /// Why a device is missing.
    func missing(_ error: HubError) -> HubError {
        if case .open = phase { error } else { .notConnected }
    }

    // MARK: Requests

    /// Sends a message and waits for its reply. Further requests wait until this one is done.
    func request(_ message: Message, isReply: @escaping @Sendable (Message) -> Bool) async throws -> Message {
        switch phase {
        case .connecting, .open, .restoring: break
        case .idle, .lost, .closed: throw HubError.notConnected
        }
        let id = nextID
        nextID += 1
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                waiting.append(Request(id: id, message: message, isReply: isReply, continuation: $0))
                startNextRequest()
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func startNextRequest() {
        guard current == nil, !waiting.isEmpty else { return }
        let request = waiting.removeFirst()
        current = request
        timer = Task {
            do {
                // Before a lost link is replaced by a new one.
                try Task.checkCancellation()
                try await link.send(request.message)
                try await sleep(requestTimeout)
            } catch {
                // After a reply this task is cancelled, and the request is no longer the current one.
                finish(request.id, with: .failure(Self.translated(error)))
                return
            }
            timeOut(request.id)
        }
    }

    private func timeOut(_ id: Int) {
        guard let request = current, request.id == id else { return }
        // The hub may still answer, and its answer must not be taken for that of the next request.
        var unanswered = request
        unanswered.continuation = nil
        late.append(unanswered)
        finish(id, with: .failure(HubError.timedOut(request.message.type)))
    }

    private func finish(_ id: Int, with result: Result<Message, any Error>) {
        guard let request = current, request.id == id else { return }
        current = nil
        timer?.cancel()
        request.continuation?.resume(with: result)
        startNextRequest()
    }

    private func cancel(_ id: Int) {
        if let index = waiting.firstIndex(where: { $0.id == id }) {
            waiting.remove(at: index).continuation?.resume(throwing: CancellationError())
        } else if current?.id == id {
            // Stays current, so that its reply is not taken for that of the next request.
            current?.continuation?.resume(throwing: CancellationError())
            current?.continuation = nil
        }
    }

    // MARK: Incoming messages

    private func handle(_ message: Message) {
        switch message {
        case .hubAttachedIO(let event): update(event)
        case .portInputFormatSingle(let format): inputFormats[format.port] = format
        case .portOutputCommandFeedback(let feedback):
            for port in feedback.ports { update(port) }
        case .genericError(let error) where error.command == .portOutputCommand && error.code != .ack:
            rejectOldestOutput(error.code)
        case .portValueSingle(let value):
            // Without a format, these are left over from before a reconnect. Several ports in one message have never
            // been seen. SPEC-A26
            guard let mode = inputFormats[value.port]?.mode else { break }
            // Values that arrive before the hub confirms a new mode still belong to the old one. SPEC-A21
            for subscription in subscriptions.values
            where subscription.port == value.port && subscription.mode == mode {
                subscription.deliver(value.data)
            }
        case .hubProperties(.update(.button(let state))): updateButton(state)
        default: break
        }

        // The hub answers requests of one type in the order they were sent. SPEC-A12
        if let index = late.firstIndex(where: { Self.answers(message, $0) }) {
            late.remove(at: index)
            return
        }
        guard let current else { return }
        if case .genericError(let error) = message, error.command == current.message.type {
            if error.code != .ack {
                finish(current.id, with: .failure(HubError.rejected(error.command, error.code)))
            }
        } else if current.isReply(message) {
            // So the hub has already answered the earlier requests of this type, or never will.
            late.removeAll { $0.message.type == current.message.type }
            finish(current.id, with: .success(message))
        }
    }

    /// An acknowledgement does not end a request.
    private static func answers(_ message: Message, _ request: Request) -> Bool {
        if case .genericError(let error) = message {
            error.command == request.message.type && error.code != .ack
        } else {
            request.isReply(message)
        }
    }

    private func update(_ event: HubAttachedIO) {
        switch event {
        case .attached(let port, let type, let hardwareRevision, let softwareRevision):
            devices[port] = AttachedDevice(
                port: port, type: type,
                kind: .physical(hardwareRevision: hardwareRevision, softwareRevision: softwareRevision))
            inputFormats[port] = nil
        case .attachedVirtual(let port, let type, let portA, let portB):
            devices[port] = AttachedDevice(port: port, type: type, kind: .virtual(portA, portB))
            inputFormats[port] = nil
        case .detached(let port):
            devices[port] = nil
            inputFormats[port] = nil
            trackers[port] = nil
            for (id, output) in outputs where output.port == port {
                finishOutput(id, with: .failure(HubError.nothingAttached(port)))
            }
            endSubscriptions(on: port, with: HubError.nothingAttached(port)) { _ in true }
        case .unknown:
            break
        }
    }

    // MARK: Motor commands

    /// Sends a command and waits until it has reached the milestone. Never repeats it.
    ///
    /// Throws `MotorError.interrupted` if another command takes over, or if the motor is stalled (decision D3 in
    /// `plan.md`). If the task is cancelled, or the hub does not react, the motor is stopped if `needsBrake` is set.
    func perform(
        _ command: PortOutputCommand.Command, on port: PortID, immediately: Bool, until milestone: Milestone,
        needsBrake: Bool
    ) async throws {
        try Task.checkCancellation()
        try requireOpen()
        guard devices[port] != nil else { throw HubError.nothingAttached(port) }
        // The hub has room for one more command than the one in progress. Counting those it has not answered yet is
        // cautious: some of them may be over by the time this one arrives.
        if !immediately, trackers[port, default: PortCommandTracker()].commands.count >= 2 {
            throw MotorError.bufferFull
        }
        let id = nextID
        nextID += 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                enqueue(
                    command, id: id, immediately: immediately,
                    Output(port: port, milestone: milestone, needsBrake: needsBrake, continuation: $0))
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    private func enqueue(
        _ command: PortOutputCommand.Command, id: Int, immediately: Bool, _ output: Output
    ) {
        outputs[id] = output
        trackers[output.port, default: PortCommandTracker()].send(.init(id: id, isImmediate: immediately))
        let message = PortOutputCommand(
            port: output.port, execution: .init(immediately: immediately, feedback: true), command: command)
        outboxContinuation.yield((id, .portOutputCommand(message)))
    }

    private func transmit(_ message: Message, id: Int) async {
        // It may have failed while it was waiting here, for example with the link. It must not reach the next one.
        guard outputs[id] != nil else { return }
        do {
            try await link.send(message)
        } catch {
            if let port = outputs[id]?.port { trackers[port]?.remove(id) }
            finishOutput(id, with: .failure(Self.translated(error)))
            return
        }
        // The feedback may have been faster.
        guard let output = outputs[id], isUnanswered(id, on: output.port) else { return }
        outputs[id]?.timer = Task {
            do { try await sleep(requestTimeout) } catch { return }
            timeOutOutput(id)
        }
    }

    private func isUnanswered(_ id: Int, on port: PortID) -> Bool {
        trackers[port]?.unanswered.contains { $0.id == id } ?? false
    }

    /// The command may have reached the hub all the same.
    private func timeOutOutput(_ id: Int) {
        guard let output = outputs[id], isUnanswered(id, on: output.port) else { return }
        let isReplaced = trackers[output.port]?.isReplaced(id) ?? false
        trackers[output.port]?.remove(id)
        finishOutput(id, with: .failure(HubError.timedOut(.portOutputCommand)))
        if output.needsBrake, !isReplaced { brake(output.port) }
    }

    /// The error does not name the port. The oldest command without an answer is the best guess. SPEC-A12
    private func rejectOldestOutput(_ code: ErrorCode) {
        let unanswered = trackers.values.flatMap { $0.unanswered.map(\.id) }
        guard let id = unanswered.min(), let port = outputs[id]?.port else { return }
        trackers[port]?.remove(id)
        finishOutput(id, with: .failure(HubError.rejected(.portOutputCommand, code)))
    }

    private func update(_ feedback: PortOutputCommandFeedback.Port) {
        let port = feedback.port
        for outcome in trackers[port]?.receive(feedback.status) ?? [] {
            switch outcome.fate {
            case .completed: finishOutput(outcome.id, with: .success(()))
            case .discarded: finishOutput(outcome.id, with: .failure(MotorError.interrupted))
            }
        }
        for command in trackers[port]?.accepted ?? [] {
            outputs[command.id]?.timer?.cancel()
            outputs[command.id]?.timer = nil
            if outputs[command.id]?.milestone == .accepted {
                outputs[command.id]?.continuation?.resume()
                outputs[command.id]?.continuation = nil
            }
        }
        stopAbandonedCommand(on: port)
    }

    private func finishOutput(_ id: Int, with result: Result<Void, any Error>) {
        guard let output = outputs.removeValue(forKey: id) else { return }
        output.timer?.cancel()
        output.continuation?.resume(with: result)
    }

    /// Does nothing for a command that has already reached its milestone.
    private func abandon(_ id: Int) {
        guard let output = outputs[id], let continuation = output.continuation else { return }
        outputs[id]?.continuation = nil
        outputs[id]?.isAbandoned = true
        continuation.resume(throwing: CancellationError())
        stopAbandonedCommand(on: output.port)
    }

    /// A command in the buffer cannot be taken back by itself: any immediate command also stops the one in progress,
    /// which may belong to somebody else. So a buffered command is stopped as soon as it is its turn.
    private func stopAbandonedCommand(on port: PortID) {
        guard let tracker = trackers[port], let first = tracker.commands.first, let output = outputs[first.id],
            output.isAbandoned, output.needsBrake, !tracker.isReplaced(first.id)
        else { return }
        brake(port)
    }

    private func brake(_ port: PortID) {
        let id = nextID
        nextID += 1
        enqueue(
            .startPower(.brake), id: id, immediately: true,
            Output(port: port, milestone: .accepted, needsBrake: false, isBrake: true))
    }

    // MARK: Hub properties

    func property(_ property: HubProperty) async throws -> HubPropertyValue? {
        let reply = try await request(.hubProperties(.requestUpdate(property))) {
            if case .hubProperties(.update(let value)) = $0 { value.property == property } else { false }
        }
        guard case .hubProperties(.update(let value)) = reply else { return nil }
        return value
    }

    // MARK: Input

    /// Values of a sensor, from the current one on. If they are not consumed in time, only the latest is kept. The
    /// stream goes on after a reconnect.
    ///
    /// A port has one mode at a time, so this ends the streams of its other modes with `SensorError.interrupted`.
    func values<Value>(
        of mode: SensorMode<Value>, on port: PortID
    ) async throws -> AsyncThrowingStream<Value, any Error> {
        try await exclusively(.port(port)) { session in
            try session.requireOpen()
            let description = try await session.mode(named: mode.name, of: port)
            guard let device = session.devices[port] else { throw HubError.nothingAttached(port) }
            session.endSubscriptions(on: port, with: SensorError.interrupted) { $0.mode != description.number }

            let (stream, continuation) = AsyncThrowingStream.makeStream(
                of: Value.self, throwing: (any Error).self, bufferingPolicy: .bufferingNewest(1))
            // Before the setup, because the current value follows the hub's confirmation immediately.
            let id = session.add(
                Subscription(
                    port: port, device: DeviceKey(device), mode: description.number,
                    deliver: { data in
                        do {
                            continuation.yield(try mode.value(from: data, description))
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    },
                    fail: { continuation.finish(throwing: $0) }))
            continuation.onTermination = { [weak session] _ in Task { await session?.unsubscribe(id) } }
            do {
                // The hub sends the current value after every setup, even if nothing has changed (HW-1, HW-2).
                try await session.setInputFormat(
                    PortInputFormat(
                        port: port, mode: description.number, deltaInterval: 1, notificationsEnabled: true))
            } catch {
                session.subscriptions[id] = nil
                throw error
            }
            return stream
        }
    }

    /// Asks for the current value. Ends the streams of other modes, like `values`.
    func value<Value>(of mode: SensorMode<Value>, on port: PortID) async throws -> Value {
        try await exclusively(.port(port)) { session in
            try session.requireOpen()
            let description = try await session.mode(named: mode.name, of: port)
            try await session.select(description.number, on: port)
            let reply = try await session.request(
                .portInformationRequest(PortInformationRequest(port: port, type: .value))
            ) {
                if case .portValueSingle(let value) = $0 { value.port == port } else { false }
            }
            guard case .portValueSingle(let value) = reply else { throw SensorError.unreadableValue }
            return try mode.value(from: value.data, description)
        }
    }

    /// Sends a command that belongs to a mode, such as the colour of a light, once the port is in this mode. LWP 6.1
    /// warns that others may have no effect, and the light shows a colour only in its mode. SPEC-A31
    ///
    /// Ends the streams of other modes, like `values`.
    func write(_ command: PortOutputCommand.Command, on port: PortID) async throws {
        try await exclusively(.port(port)) { session in
            try session.requireOpen()
            if case .writeDirectModeData(let mode, _) = command { try await session.select(mode, on: port) }
            try await session.perform(command, on: port, immediately: true, until: .accepted, needsBrake: false)
        }
    }

    /// Whether the button is pressed, from the current state on.
    func buttonStates() async throws -> AsyncThrowingStream<Bool, any Error> {
        try await exclusively(.button) { session in
            try session.requireOpen()
            // Unlike with sensors every change matters, and there are few of them.
            let (stream, continuation) = AsyncThrowingStream.makeStream(of: Bool.self, throwing: (any Error).self)
            let id = session.nextID
            session.nextID += 1
            session.buttonSubscriptions[id] = continuation
            continuation.onTermination = { [weak session] _ in Task { await session?.unsubscribeFromButton(id) } }
            if let isPressed = session.isButtonPressed {
                continuation.yield(isPressed)
                return stream
            }
            do {
                try await session.enableButtonUpdates()
            } catch {
                session.buttonSubscriptions[id] = nil
                throw error
            }
            return stream
        }
    }

    /// Answered with the current state. SPEC-A20
    private func enableButtonUpdates() async throws {
        _ = try await request(.hubProperties(.enableUpdates(.button))) {
            if case .hubProperties(.update(.button)) = $0 { true } else { false }
        }
    }

    /// Runs the work once all earlier work with the same resource is done.
    private func exclusively<Result: Sendable>(
        _ resource: Resource, _ work: @escaping @Sendable (isolated HubSession) async throws -> Result
    ) async throws -> Result {
        let previous = lastUses[resource]
        let task = Task {
            await previous?.value
            try Task.checkCancellation()
            return try await work(self)
        }
        lastUses[resource] = Task { _ = await task.result }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func add(_ subscription: Subscription) -> Int {
        let id = nextID
        nextID += 1
        subscriptions[id] = subscription
        return id
    }

    private func endSubscriptions(on port: PortID, with error: any Error, where isAffected: (Subscription) -> Bool) {
        for (id, subscription) in subscriptions where subscription.port == port && isAffected(subscription) {
            subscriptions[id] = nil
            subscription.fail(error)
        }
    }

    private func unsubscribe(_ id: Int) async {
        guard let port = subscriptions.removeValue(forKey: id)?.port else { return }
        try? await exclusively(.port(port)) { session in
            // Somebody else may be using the port by now.
            guard !session.subscriptions.values.contains(where: { $0.port == port }),
                var format = session.inputFormats[port], format.notificationsEnabled
            else { return }
            format.notificationsEnabled = false
            try await session.setInputFormat(format)
        }
    }

    private func unsubscribeFromButton(_ id: Int) async {
        guard buttonSubscriptions.removeValue(forKey: id) != nil else { return }
        try? await exclusively(.button) { session in
            guard session.buttonSubscriptions.isEmpty else { return }
            session.isButtonPressed = nil
            // Not answered.
            try await session.link.send(.hubProperties(.disableUpdates(.button)))
        }
    }

    private func updateButton(_ state: ButtonState) {
        guard !buttonSubscriptions.isEmpty else { return }
        // The hub sends 2 right after 1. SPEC-A23
        let isPressed = state != .released
        guard isPressed != isButtonPressed else { return }
        isButtonPressed = isPressed
        for continuation in buttonSubscriptions.values { continuation.yield(isPressed) }
    }

    /// Does nothing if the port is in this mode already.
    private func select(_ mode: UInt8, on port: PortID) async throws {
        guard devices[port] != nil else { throw HubError.nothingAttached(port) }
        guard inputFormats[port]?.mode != mode else { return }
        endSubscriptions(on: port, with: SensorError.interrupted) { $0.mode != mode }
        try await setInputFormat(
            PortInputFormat(port: port, mode: mode, deltaInterval: 1, notificationsEnabled: false))
    }

    /// Returns once the hub has confirmed the format.
    private func setInputFormat(_ format: PortInputFormat) async throws {
        _ = try await request(.portInputFormatSetupSingle(format)) {
            if case .portInputFormatSingle(let reply) = $0 {
                reply.port == format.port && reply.mode == format.mode
            } else {
                false
            }
        }
    }

    // MARK: Port information

    /// Asks the hub for everything it knows about a port. Modes are remembered for other devices of the same kind.
    func describe(_ port: PortID) async throws -> PortDescription {
        try requireOpen()
        guard let device = devices[port] else { throw HubError.nothingAttached(port) }
        let info = try await modeInfo(of: port)

        var combinations: [ModeMask] = []
        if info.capabilities.contains(.combinable),
            case .possibleModeCombinations(_, let masks) = try await portInformation(
                .possibleModeCombinations, of: port)
        {
            combinations = Array(masks.prefix { $0.rawValue != 0 })
        }

        var modes: [ModeDescription] = []
        for mode in 0..<info.modeCount { modes.append(try await describe(mode, of: device, info)) }
        return PortDescription(
            device: device, capabilities: info.capabilities, combinations: combinations, modes: modes)
    }

    /// Asks only for as much as is needed to find the mode, because a sensor may have many.
    private func mode(named name: String, of port: PortID) async throws -> ModeDescription {
        guard let device = devices[port] else { throw HubError.nothingAttached(port) }
        let key = DeviceKey(device)
        if let known = knownModes[key]?.values.first(where: { $0.name == name }) { return known }

        let info = try await modeInfo(of: port)
        for mode in 0..<info.modeCount {
            if knownModeNames[key]?[mode] == nil,
                case .name(let found) = try await modeInformation(.name, of: mode, on: port)
            {
                knownModeNames[key, default: [:]][mode] = found
            }
            if knownModeNames[key]?[mode] == name { return try await describe(mode, of: device, info) }
        }
        throw SensorError.modeNotFound(name)
    }

    private struct ModeInfo {
        var capabilities: PortCapabilities
        var modeCount: UInt8
        var inputModes: ModeMask
        var outputModes: ModeMask
    }

    private func modeInfo(of port: PortID) async throws -> ModeInfo {
        guard
            case .modeInfo(_, let capabilities, let modeCount, let inputModes, let outputModes) =
                try await portInformation(.modeInfo, of: port)
        else { throw HubError.timedOut(.portInformationRequest) }
        return ModeInfo(
            capabilities: capabilities, modeCount: modeCount, inputModes: inputModes, outputModes: outputModes)
    }

    private func portInformation(_ type: PortInformationType, of port: PortID) async throws -> PortInformation? {
        let reply = try await request(.portInformationRequest(PortInformationRequest(port: port, type: type))) {
            if case .portInformation(let reply) = $0 { reply.port == port && reply.type == type } else { false }
        }
        guard case .portInformation(let information) = reply else { return nil }
        return information
    }

    private func modeInformation(
        _ type: ModeInformationType, of mode: UInt8, on port: PortID
    ) async throws -> ModeInformationValue? {
        let message = Message.portModeInformationRequest(PortModeInformationRequest(port: port, mode: mode, type: type))
        let reply = try await request(message) {
            if case .portModeInformation(let reply) = $0 {
                reply.port == port && reply.mode == mode && reply.value.type == type
            } else {
                false
            }
        }
        guard case .portModeInformation(let information) = reply else { return nil }
        return information.value
    }

    private func describe(
        _ mode: UInt8, of device: AttachedDevice, _ info: ModeInfo
    ) async throws -> ModeDescription {
        let key = DeviceKey(device)
        if let known = knownModes[key]?[mode] { return known }
        var description = ModeDescription(
            number: mode, isInput: info.inputModes.contains(mode), isOutput: info.outputModes.contains(mode), name: "",
            rawRange: ValueRange(min: 0, max: 0), percentRange: ValueRange(min: 0, max: 0),
            siRange: ValueRange(min: 0, max: 0), symbol: "", inputMapping: [], outputMapping: [],
            format: ValueFormat(dataSetCount: 0, type: .int8, figures: 0, decimals: 0))
        for type in [.name, .rawRange, .percentRange, .siRange, .symbol, .mapping, .valueFormat]
            as [ModeInformationType]
        {
            switch try await modeInformation(type, of: mode, on: device.port) {
            case .name(let name): description.name = name
            case .rawRange(let range): description.rawRange = range
            case .percentRange(let range): description.percentRange = range
            case .siRange(let range): description.siRange = range
            case .symbol(let symbol): description.symbol = symbol
            case .mapping(let input, let output):
                description.inputMapping = input
                description.outputMapping = output
            case .valueFormat(let format): description.format = format
            case .motorBias, .capabilityBits, .unknown, nil: break
            }
        }
        knownModes[key, default: [:]][mode] = description
        return description
    }
}
