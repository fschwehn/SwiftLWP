import Foundation
import LWPCodec
import LWPTransport

/// A value as received, with the mode that was set up when it arrived. SPEC-A21
struct PortReading: Hashable, Sendable {
    var port: PortID
    var mode: UInt8
    var data: Data
}

/// Matches replies to requests and keeps track of what is attached.
///
/// Errors name only the type of the message that caused them (SPEC-A12), so only one request is sent at a time.
/// Requests that timed out are remembered until the hub answers them, or answers a later request of the same type.
actor HubSession {
    private struct Request {
        var id: Int
        var message: Message
        var isReply: @Sendable (Message) -> Bool
        /// Nil once the caller has been cancelled.
        var continuation: CheckedContinuation<Message, any Error>?
    }

    /// Devices with equal keys have the same modes.
    private struct DeviceKey: Hashable {
        var type: IOType
        var kind: AttachedDevice.Kind
    }

    private let link: any HubLink
    private let requestTimeout: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private nonisolated let readingBroadcaster = Broadcaster<PortReading>()

    private var hasStarted = false
    private var isOpen = false
    private var current: Request?
    /// Timed out, oldest first. Without continuations.
    private var late: [Request] = []
    private var timer: Task<Void, Never>?
    private var waiting: [Request] = []
    private var nextID = 0

    private(set) var devices: [PortID: AttachedDevice] = [:]
    /// As last confirmed by the hub.
    private(set) var inputFormats: [PortID: PortInputFormat] = [:]
    private var knownModes: [DeviceKey: [ModeDescription]] = [:]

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
        guard !hasStarted else { throw HubConnectionError.alreadyUsed }
        hasStarted = true
        let messages = link.messages()
        isOpen = true
        Task { [weak self] in
            for await message in messages { await self?.handle(message) }
            await self?.linkDidClose()
        }
        try await link.open(hub: id, timeout: timeout)
        do {
            // The hub switches off if it receives nothing (SPEC-A11), and it answers this only after announcing its
            // ports (SPEC-A10).
            guard case .advertisingName(let name) = try await property(.advertisingName) else { return "" }
            return name
        } catch {
            await link.disconnect()
            throw error
        }
    }

    func disconnect() async {
        await link.disconnect()
        linkDidClose()
    }

    private func linkDidClose() {
        guard isOpen else { return }
        isOpen = false
        timer?.cancel()
        let requests = (current.map { [$0] } ?? []) + waiting
        current = nil
        waiting = []
        late = []
        for request in requests { request.continuation?.resume(throwing: HubError.notConnected) }
        devices = [:]
        inputFormats = [:]
        readingBroadcaster.finish()
    }

    // MARK: Requests

    /// Sends a message and waits for its reply. Further requests wait until this one is done.
    func request(_ message: Message, isReply: @escaping @Sendable (Message) -> Bool) async throws -> Message {
        guard isOpen else { throw HubError.notConnected }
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
                try await link.send(request.message)
                try await sleep(requestTimeout)
            } catch {
                // After a reply this task is cancelled, and the request is no longer the current one.
                finish(request.id, with: .failure(error))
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
        case .portValueSingle(let value):
            // A hub starts in mode 0. Several ports in one message have never been seen. SPEC-A26
            let mode = inputFormats[value.port]?.mode ?? 0
            readingBroadcaster.send(PortReading(port: value.port, mode: mode, data: value.data))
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
        case .unknown:
            break
        }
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

    /// Readings of all ports, from now on. Ends when the connection does.
    nonisolated func readings() -> AsyncStream<PortReading> {
        readingBroadcaster.stream()
    }

    /// Returns once the hub has confirmed the format.
    func setInputFormat(_ format: PortInputFormat) async throws {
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
        guard let device = devices[port] else { throw HubError.nothingAttached(port) }
        guard
            case .modeInfo(_, let capabilities, let modeCount, let inputModes, let outputModes) =
                try await portInformation(.modeInfo, of: port)
        else { throw HubError.timedOut(.portInformationRequest) }

        var combinations: [ModeMask] = []
        if capabilities.contains(.combinable),
            case .possibleModeCombinations(_, let masks) = try await portInformation(
                .possibleModeCombinations, of: port)
        {
            combinations = Array(masks.prefix { $0.rawValue != 0 })
        }

        let key = DeviceKey(type: device.type, kind: device.kind)
        var modes = knownModes[key] ?? []
        if modes.count != Int(modeCount) {
            modes = []
            for mode in 0..<modeCount {
                modes.append(
                    try await describe(
                        mode, of: port, isInput: inputModes.contains(mode), isOutput: outputModes.contains(mode)))
            }
            knownModes[key] = modes
        }
        return PortDescription(device: device, capabilities: capabilities, combinations: combinations, modes: modes)
    }

    private func portInformation(_ type: PortInformationType, of port: PortID) async throws -> PortInformation? {
        let reply = try await request(.portInformationRequest(PortInformationRequest(port: port, type: type))) {
            if case .portInformation(let reply) = $0 { reply.port == port && reply.type == type } else { false }
        }
        guard case .portInformation(let information) = reply else { return nil }
        return information
    }

    private func describe(
        _ mode: UInt8, of port: PortID, isInput: Bool, isOutput: Bool
    ) async throws -> ModeDescription {
        var description = ModeDescription(
            number: mode, isInput: isInput, isOutput: isOutput, name: "", rawRange: ValueRange(min: 0, max: 0),
            percentRange: ValueRange(min: 0, max: 0), siRange: ValueRange(min: 0, max: 0), symbol: "",
            inputMapping: [], outputMapping: [],
            format: ValueFormat(dataSetCount: 0, type: .int8, figures: 0, decimals: 0))
        for type in [.name, .rawRange, .percentRange, .siRange, .symbol, .mapping, .valueFormat]
            as [ModeInformationType]
        {
            let message = Message.portModeInformationRequest(
                PortModeInformationRequest(port: port, mode: mode, type: type))
            let reply = try await request(message) {
                if case .portModeInformation(let reply) = $0 {
                    reply.port == port && reply.mode == mode && reply.value.type == type
                } else {
                    false
                }
            }
            guard case .portModeInformation(let information) = reply else { continue }
            switch information.value {
            case .name(let name): description.name = name
            case .rawRange(let range): description.rawRange = range
            case .percentRange(let range): description.percentRange = range
            case .siRange(let range): description.siRange = range
            case .symbol(let symbol): description.symbol = symbol
            case .mapping(let input, let output):
                description.inputMapping = input
                description.outputMapping = output
            case .valueFormat(let format): description.format = format
            case .motorBias, .capabilityBits, .unknown: break
            }
        }
        return description
    }
}
