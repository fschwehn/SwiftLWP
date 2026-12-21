/// Why received bytes could not be decoded.
public enum LWPDecodingError: Error, Hashable, Sendable {
    /// A field needed `needed` bytes, but only `available` were left.
    case truncated(needed: Int, available: Int)
    /// The length in the header does not match the number of bytes received.
    case lengthMismatch(declared: Int, actual: Int)
    /// All fields were read, but bytes were left over.
    case trailingBytes(count: Int)
    /// A two-state field held something other than 0 or 1.
    case invalidBool(UInt8)
    /// A value has a data type that the spec does not define (LWP 3.26.2).
    case unknownDataSetType(UInt8)
    /// The spec says the hub ID is always 0 (LWP 3.1).
    case unexpectedHubID(UInt8)
}
