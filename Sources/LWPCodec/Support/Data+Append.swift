import Foundation

extension Data {
    /// Little-endian, see `ByteReader.integer`. SPEC-A1
    mutating func append<T: FixedWidthInteger>(integer value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
