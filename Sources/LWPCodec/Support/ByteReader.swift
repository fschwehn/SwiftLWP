import Foundation

/// Reads fields from received bytes in order. Never traps: running out of bytes throws.
struct ByteReader {
    private var remaining: ArraySlice<UInt8>

    /// Copies, so that a `Data` slice with a non-zero start index is safe.
    init(_ data: Data) {
        remaining = [UInt8](data)[...]
    }

    /// Little-endian, which the spec does not state in general. SPEC-A1
    mutating func integer<T: FixedWidthInteger>(_ type: T.Type = T.self) throws(LWPDecodingError) -> T {
        let field = try bytes(T.bitWidth / 8)
        var value: T = 0
        for byte in field.reversed() {
            // Shifting an 8-bit value by 8 yields 0, so this also holds for single bytes.
            value = (value << 8) | T(truncatingIfNeeded: byte)
        }
        return value
    }

    mutating func float() throws(LWPDecodingError) -> Float {
        Float(bitPattern: try integer())
    }

    mutating func bool() throws(LWPDecodingError) -> Bool {
        let byte = try integer(UInt8.self)
        guard byte <= 1 else { throw .invalidBool(byte) }
        return byte == 1
    }

    mutating func bytes(_ count: Int) throws(LWPDecodingError) -> [UInt8] {
        guard remaining.count >= count else {
            throw .truncated(needed: count, available: remaining.count)
        }
        defer { remaining = remaining.dropFirst(count) }
        return Array(remaining.prefix(count))
    }

    var isAtEnd: Bool { remaining.isEmpty }

    mutating func rest() -> Data {
        defer { remaining = [] }
        return Data(remaining)
    }

    /// Text up to the first NUL, if there is one. Invalid UTF-8 is replaced. SPEC-A17, SPEC-A22
    mutating func text() -> String {
        String(decoding: rest().prefix { $0 != 0 }, as: UTF8.self)
    }

    /// Call after the last field: leftover bytes mean that we misread the message.
    func finish() throws(LWPDecodingError) {
        guard remaining.isEmpty else { throw .trailingBytes(count: remaining.count) }
    }
}
