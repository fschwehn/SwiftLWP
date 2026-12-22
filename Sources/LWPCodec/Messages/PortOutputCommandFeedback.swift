import Foundation

/// LWP 3.38, Port Output Command Feedback
///
/// Describes the state of a port, not a certain command. SPEC-A6
public struct PortOutputCommandFeedback: Hashable, Sendable {
    public struct Status: OptionSet, Hashable, Sendable {
        public var rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        /// A command is in progress and the buffer is empty.
        public static let inProgress = Status(rawValue: 0x01)
        public static let completed = Status(rawValue: 0x02)
        public static let discarded = Status(rawValue: 0x04)
        public static let idle = Status(rawValue: 0x08)
        /// A command is in progress and another one is waiting in the buffer.
        public static let busyFull = Status(rawValue: 0x10)
    }

    public struct Port: Hashable, Sendable {
        public var port: PortID
        public var status: Status

        public init(port: PortID, status: Status) {
            self.port = port
            self.status = status
        }
    }

    /// At least one.
    public var ports: [Port]

    public init(ports: [Port]) {
        self.ports = ports
    }

    init(from reader: inout ByteReader) throws(LWPDecodingError) {
        ports = []
        repeat {
            ports.append(
                Port(port: PortID(rawValue: try reader.integer()), status: Status(rawValue: try reader.integer())))
        } while !reader.isAtEnd
    }

    func encode(to data: inout Data) {
        for port in ports { data.append(contentsOf: [port.port.rawValue, port.status.rawValue]) }
    }
}

extension PortOutputCommandFeedback.Status: CustomStringConvertible {
    public var description: String {
        let names = [
            (Self.idle, "idle"), (.inProgress, "inProgress"), (.busyFull, "busyFull"), (.completed, "completed"),
            (.discarded, "discarded"),
        ].filter { contains($0.0) }.map(\.1)
        return "[\(names.joined(separator: ", "))]"
    }
}
