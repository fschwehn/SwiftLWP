import Foundation

/// Turns notifications into frames. We expect one frame per notification; the spec does not say whether the hub
/// may split long ones. SPEC-A16
struct FrameAssembler {
    struct Output: Equatable {
        var data: Data
        var notificationCount: Int
    }

    private var buffer = Data()
    private var bufferedCount = 0

    /// Frames of the wrong length are passed on as they are, so that decoding reports them.
    mutating func append(_ notification: Data) -> [Output] {
        let joined = buffer + notification
        let joinedCount = bufferedCount + 1

        if let length = Self.declaredLength(of: joined), joined.count < length {
            // Do not let one broken frame swallow the good ones after it.
            if bufferedCount > 0, Self.declaredLength(of: notification) == notification.count {
                return flush() + [Output(data: notification, notificationCount: 1)]
            }
            buffer = joined
            bufferedCount = joinedCount
            return []
        }
        if joined.count != Self.declaredLength(of: joined), bufferedCount > 0 {
            return flush() + append(notification)
        }
        buffer = Data()
        bufferedCount = 0
        return [Output(data: joined, notificationCount: joinedCount)]
    }

    private mutating func flush() -> [Output] {
        defer {
            buffer = Data()
            bufferedCount = 0
        }
        return [Output(data: buffer, notificationCount: bufferedCount)]
    }

    /// LWP 3.2, Message Length Encoding
    private static func declaredLength(of data: Data) -> Int? {
        guard let first = data.first else { return nil }
        guard first & 0x80 != 0 else { return Int(first) }
        guard let second = data.dropFirst().first else { return 2 }
        return Int(first & 0x7F) | Int(second) << 7
    }
}
