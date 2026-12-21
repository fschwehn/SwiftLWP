import Foundation

extension Data {
    /// Little-endian, see `ByteReader.integer`. SPEC-A1
    mutating func append<T: FixedWidthInteger>(integer value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    /// UTF-8, followed by NUL bytes up to `count`. Longer text is not cut.
    mutating func append(text: String, paddedTo count: Int) {
        append(contentsOf: text.utf8)
        append(contentsOf: repeatElement(0, count: Swift.max(0, count - text.utf8.count)))
    }
}
